_: {
  networking.firewall.enable = false;
  networking.nftables.enable = true;
  networking.nftables.ruleset = ''
    table inet filter {

      # Internal IPv4 address space (RFC1918 + hosted public /29)
      set local4 {
        type ipv4_addr
        flags interval
        elements = { 10.0.0.0/8, 217.169.25.8/29 }
      }

      # Internal IPv6 address space (assigned /48 + ULA fc00::/7)
      set local6 {
        type ipv6_addr
        flags interval
        elements = { 2001:8b0:bd9::/48, fc00::/7 }
      }

      # Public secondary nameservers (ns-03/ns-04 on AWS, zone transfer / NOTIFY)
      set pub_ns4 {
        type ipv4_addr
        elements = { 52.19.64.4, 16.60.149.205 }
      }

      # Internal recursive resolvers (ns1 + ns2 on vlan-private)
      set ns4 {
        type ipv4_addr
        elements = { 10.101.1.2, 10.101.1.3 }
      }

      set ns6 {
        type ipv6_addr
        elements = { 2001:8b0:bd9:101::2, 2001:8b0:bd9:101::3 }
      }

      # Ports the hosted VLAN is permitted to use outbound
      set hosted_out_tcp {
        type inet_service
        elements = { 22, 23, 25, 53, 70, 79, 80, 123, 443, 1965 }
      }

      set hosted_out_udp {
        type inet_service
        elements = { 53, 123 }
      }

      # Named counters — exported to Prometheus via the nftables textfile collector.
      counter fw_wan_input_drop   { comment "WAN packets dropped in input chain (ppp0 input)" }
      counter fw_wan_forward_drop { comment "WAN inbound packets dropped (ppp0 forward chain)" }
      counter fw_hosted_unmatched { comment "Hosted VLAN outbound packets that fell through accept rules" }
      counter fw_synflood_drop    { comment "Inbound TCP SYNs dropped by per-source rate limit" }
      counter fw_forward_drop     { comment "All other forward chain drops (logged)" }

      # Shared TCP flag validation — drops malformed packets used in scanning/fingerprinting.
      # Called from both input and forward chains to avoid duplication.
      chain tcp_flag_check {
        tcp flags & (fin|syn|rst|psh|ack|urg) == 0x0 drop
        tcp flags & (fin|syn) == (fin|syn) drop
        tcp flags & (syn|rst) == (syn|rst) drop
        tcp flags & (fin|rst) == (fin|rst) drop
        tcp flags & (fin|ack) == fin drop
        tcp flags & (urg|ack) == urg drop
        tcp flags & (psh|ack) == psh drop
      }

      # Lab VLAN policy — block lateral movement to private and HA, otherwise allow.
      # Encapsulated in a sub-chain so a future "vlan-lab accept"-style rule cannot
      # accidentally precede the drops and open lateral movement.
      chain forward_lab {
        oifname "vlan-private" drop
        oifname "vlan-ha"      drop
        accept
      }

      # HA/IoT VLAN policy — block all internet-bound traffic. Falls through to the
      # main forward chain (no terminal accept) so DNS / mDNS rules above still apply.
      chain forward_ha {
        oifname "ppp0" drop
      }

      chain input {
        type filter hook input priority 0; policy drop;

        iif lo accept

        # Drop RFC1918 and other bogon source addresses arriving from WAN (anti-spoofing)
        # Note: fe80::/10 (link-local) is intentionally permitted for DHCPv6 relay on ppp0
        iifname "ppp0" ip  saddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 127.0.0.0/8, 169.254.0.0/16 } drop
        iifname "ppp0" ip6 saddr { ::1/128, fc00::/7 } drop

        ct state established,related accept
        ct state invalid drop

        jump tcp_flag_check

        # ICMPv4
        ip protocol icmp icmp type { echo-request, destination-unreachable, time-exceeded } \
          limit rate 10/second accept

        # ICMPv6 errors are required for diagnostics and Path MTU Discovery.
        # Keep them unthrottled so bursts cannot black-hole IPv6 traffic.
        meta l4proto ipv6-icmp icmpv6 type {
          destination-unreachable, packet-too-big,
          time-exceeded, parameter-problem
        } accept

        # Neighbor Discovery and MLD are essential on internal links. Keep
        # them off the WAN and out of the echo-request rate-limit bucket.
        # The ISP RA is the exception: ppp0's networkd client needs it for IPv6.
        iifname "ppp0" ip6 saddr fe80::/10 ip6 hoplimit 255 \
          meta l4proto ipv6-icmp icmpv6 type nd-router-advert accept
        iifname { "vlan-private", "vlan-public", "vlan-lab", "vlan-ha", "vlan-hosted" } \
          meta l4proto ipv6-icmp icmpv6 type {
            nd-router-solicit, nd-router-advert,
            nd-neighbor-solicit, nd-neighbor-advert,
            mld-listener-query, mld-listener-report, mld-listener-done,
            mld2-listener-report
          } accept

        # Rate-limit only diagnostic echo traffic, not IPv6 control traffic.
        meta l4proto ipv6-icmp icmpv6 type { echo-request, echo-reply } \
          limit rate 10/second accept

        # DHCPv4 server
        iifname { "vlan-private", "vlan-public", "vlan-lab", "vlan-hosted" } \
          ip protocol udp udp dport 67 accept

        # DHCPv6 server
        iifname { "vlan-private", "vlan-public", "vlan-lab", "vlan-hosted", "vlan-ha" } udp dport 547 accept

        # DHCPv6 client on WAN — only accept replies from link-local relay on port 547
        iifname "ppp0" ip6 saddr fe80::/10 udp sport 547 udp dport 546 accept

        # DNS - public secondary nameservers inbound (zone transfer / NOTIFY)
        ip saddr @pub_ns4 tcp dport 53 accept

        # DNS - hosted VLAN relay (unbound forwards to ns-01/ns-02)
        iifname "vlan-hosted" udp dport 53 accept
        iifname "vlan-hosted" tcp dport 53 accept

        # NTP
        ip  saddr @local4 udp dport 123 accept
        ip6 saddr @local6 udp dport 123 accept

        # SSH — vlan-private and tailscale0 are trusted networks.
        # enp2s0 is the fallback management port (same L3 as vlan-private);
        # require the source to be on the management subnet as defense in depth
        # in case the port is ever patched into an untagged network by mistake.
        iifname { "vlan-private", "tailscale0" }            tcp dport 22 accept
        iifname "enp2s0" ip  saddr 10.101.0.0/16            tcp dport 22 accept
        iifname "enp2s0" ip6 saddr 2001:8b0:bd9:101::/64    tcp dport 22 accept
        iifname "enp2s0" ip6 saddr fe80::/10                tcp dport 22 accept

        # mDNS
        iifname { "vlan-private", "vlan-lab", "vlan-ha" } udp dport 5353 accept

        # UPnP SSDP
        iifname { "vlan-private", "vlan-public" } udp dport 1900 accept

        # NAT-PMP / PCP
        iifname { "vlan-private", "vlan-public" } udp dport 5351 accept

        # Tailscale - accept on all interfaces
        udp dport 41641 accept

        # WAN input drops
        iifname "ppp0" counter name fw_wan_input_drop drop
      }

      chain forward {
        type filter hook forward priority 0; policy drop;

        ct state established,related accept
        ct state invalid drop

        # MSS clamping — clamp TCP MSS to path MTU to prevent fragmentation on PPPoE
        tcp flags & syn == syn tcp option maxseg size set rt mtu

        jump tcp_flag_check

        # SYN-flood mitigation — per-source rate limit on new TCP connections from WAN.
        # Protects DNATed services (svc-01, ns-01, qbittorrent) from filling conntrack
        # before the backend host sees the packets.
        iifname "ppp0" tcp flags syn ct state new \
          meter syn_flood4 size 65535 { ip  saddr limit rate over 50/second burst 100 packets } \
          counter name fw_synflood_drop drop
        iifname "ppp0" tcp flags syn ct state new \
          meter syn_flood6 size 65535 { ip6 saddr limit rate over 50/second burst 100 packets } \
          counter name fw_synflood_drop drop

        # ICMPv6 — transit types only; NDP and MLD are link-local and must not be forwarded.
        # PMTUD-critical types (packet-too-big, parameter-problem) are not rate limited
        # because dropping them silently breaks IPv6 connectivity for many hosts at once.
        meta l4proto ipv6-icmp icmpv6 type { packet-too-big, parameter-problem } accept
        meta l4proto ipv6-icmp icmpv6 type {
          destination-unreachable, time-exceeded,
          echo-request, echo-reply
        } limit rate 100/second accept

        # Allow DNATs
        ct status dnat accept

        # DNS
        iifname { "vlan-public", "vlan-hosted", "vlan-ha" } ip  daddr @ns4 udp dport 53 accept
        iifname { "vlan-public", "vlan-hosted", "vlan-ha" } ip  daddr @ns4 tcp dport 53 accept
        iifname { "vlan-public", "vlan-hosted", "vlan-ha" } ip6 daddr @ns6 udp dport 53 accept
        iifname { "vlan-public", "vlan-hosted", "vlan-ha" } ip6 daddr @ns6 tcp dport 53 accept
        # Lab DNS is the sole exception to the Lab -> private isolation below.
        iifname "vlan-lab" ip  daddr @ns4 udp dport 53 accept
        iifname "vlan-lab" ip  daddr @ns4 tcp dport 53 accept
        iifname "vlan-lab" ip6 daddr @ns6 udp dport 53 accept
        iifname "vlan-lab" ip6 daddr @ns6 tcp dport 53 accept

        # HA/IoT VLAN (IPv6 only) — sub-chain drops internet-bound traffic, returns otherwise
        # so the mDNS rule below still applies.
        iifname "vlan-ha" jump forward_ha

        # mDNS (Bonjour/Avahi) between private, lab, and HA VLANs
        iifname { "vlan-private", "vlan-lab", "vlan-ha" } \
          oifname { "vlan-private", "vlan-lab", "vlan-ha" } \
          udp dport 5353 accept

        # Private VLAN — full outbound access including to hosted
        iifname "vlan-private" accept

        # Lab VLAN — sub-chain blocks lateral movement to private and HA, accepts otherwise
        iifname "vlan-lab" jump forward_lab

        # Tailscale
        iifname "tailscale0" accept

        # Public VLAN
        iifname "vlan-public" oifname "ppp0"                                    accept
        iifname "vlan-public" oifname "vlan-hosted" tcp dport { 80, 443 }       accept
        iifname "vlan-public" oifname "vlan-hosted"                             drop
        iifname "vlan-public" ip  daddr 10.101.3.20  tcp dport 443              accept

        # Hosted VLAN
        iifname "vlan-hosted" oifname "ppp0" tcp dport @hosted_out_tcp          accept
        iifname "vlan-hosted" oifname "ppp0" udp dport @hosted_out_udp          accept
        iifname "vlan-hosted" ip daddr 10.101.3.20  tcp dport 443               accept
        iifname "vlan-hosted" ip daddr 10.101.3.21  tcp dport { 443, 9090 }     accept
        iifname "vlan-hosted" udp dport 41641                                   accept
        # Count hosted VLAN packets that fell through all accept rules
        iifname "vlan-hosted" counter name fw_hosted_unmatched

        # WAN -> Hosted VLAN (inbound to publicly routed /29, no NAT).
        # Restricted to the actual hosted prefixes so a misrouted packet can't slip through.
        iifname "ppp0" oifname "vlan-hosted" ip  daddr 217.169.25.8/29       accept
        iifname "ppp0" oifname "vlan-hosted" ip6 daddr 2001:8b0:bd9:106::/64 accept

        # Note: inbound BitTorrent to nas-03 (port 51413) is IPv4 only and
        # flows through the prerouting DNAT + `ct status dnat accept` path
        # above. No explicit IPv6 forward rule — nas-03 has no static IPv6.

        # WAN inbound drops - count without logging (suppress noise)
        iifname "ppp0" counter name fw_wan_forward_drop drop

        # Count every remaining (internal) drop so Prometheus sees the true
        # rate, then log a rate-limited sample for debugging so a compromised
        # internal host can't flood journald.
        counter name fw_forward_drop
        limit rate 10/second burst 20 packets log prefix "nft-forward-drop: " flags all
      }
    }

    # IPv4 NAT only
    table ip nat {

      chain prerouting {
        type nat hook prerouting priority -100;

        # Hosted /29 is publicly routed - skip all NAT rules
        iifname "ppp0" ip daddr 217.169.25.8/29 return

        # ppp0 NAT rules (81.187.48.147)

        # HTTPS -> svc-01
        iifname "ppp0" fib daddr . iif type local tcp dport 443 dnat to 10.101.3.20:8443
        iifname "ppp0" fib daddr . iif type local udp dport 443 dnat to 10.101.3.20:8443

        # DNS -> ns-01 (for public secondary nameservers: zone transfer + NOTIFY)
        iifname "ppp0" fib daddr . iif type local ip saddr { 52.19.64.4, 16.60.149.205 } tcp dport 53 dnat to 10.101.1.2
        iifname "ppp0" fib daddr . iif type local ip saddr { 52.19.64.4, 16.60.149.205 } udp dport 53 dnat to 10.101.1.2

        # BitTorrent -> QBittorrent
        iifname "ppp0" fib daddr . iif type local tcp dport 51413 dnat to 10.101.3.16
        iifname "ppp0" fib daddr . iif type local udp dport 51413 dnat to 10.101.3.16

        # AARP -> JRouter
        iifname "ppp0" fib daddr . iif type local udp dport 387 dnat to 10.101.3.21
      }

      chain postrouting {
        type nat hook postrouting priority 100;

        # NAT IPv4 out of WAN — LAN clients and Tailscale exit node clients
        # 217.169.25.8/29 (hosted) is excluded (publicly routed, no NAT).
        # 100.64.0.0/10 is the Headscale-assigned Tailscale prefix.
        oifname "ppp0" ip saddr { 10.0.0.0/8, 100.64.0.0/10 } masquerade
      }
    }

    # IPv6 NAT for Tailscale exit node clients
    # fd7a:115c:a1e0::/48 is the Headscale-assigned IPv6 Tailscale prefix.
    table ip6 nat {
      chain postrouting {
        type nat hook postrouting priority 100;
        oifname "ppp0" ip6 saddr fd7a:115c:a1e0::/48 masquerade
      }
    }
  '';
}
