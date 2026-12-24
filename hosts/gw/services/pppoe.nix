_: {
  # Deploy credentials to the path pppd reads at startup.
  # File format: "username" * "password"
  age.secrets.pppoeCredentials = {
    file = ../../../secrets/pppoeCredentials.age;
    path = "/etc/ppp/pap-secrets";
    owner = "root";
    mode = "0600";
  };

  services.pppd = {
    enable = true;
    peers.aaisp = {
      autostart = true;
      enable = true;
      config = ''
        plugin pppoe.so vlan-wan
        user "aw143@a.2"

        noipdefault
        defaultroute
        hide-password
        lcp-echo-interval 10
        lcp-echo-failure 6
        noauth
        persist
        maxfail 0
        mtu 1500
        noaccomp
        nopcomp
        asyncmap 0x00000000
        +ipv6
        ipv6cp-use-ipaddr
      '';
    };
  };

  # pppd is tied to the vlan-wan device lifecycle: bindsTo stops pppd when the
  # device disappears and restarts it when the device returns.
  systemd.services."pppd-aaisp".after = [ "sys-subsystem-net-devices-vlan\\x2dwan.device" ];
  systemd.services."pppd-aaisp".bindsTo = [ "sys-subsystem-net-devices-vlan\\x2dwan.device" ];
}
