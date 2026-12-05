{
  config,
  ...
}:
let
  fqdn = with config.networking; "${hostName}.${domain}";
  logFolder = "/var/log/traefik";
in
{
  age.secrets = {
    digitaloceanApiToken = {
      file = ../secrets/digitalOceanApiToken.age;
      owner = "traefik";
    };
  };

  systemd.services.traefik = {
    environment = {
      DO_AUTH_TOKEN_FILE = config.age.secrets.digitaloceanApiToken.path;
    };
  };

  services.traefik = {
    enable = true;

    staticConfigOptions = {
      api = true;

      entryPoints = {
        web = {
          address = ":80";
          asDefault = true;
          http.redirections.entrypoint = {
            to = "websecure";
            scheme = "https";
          };
        };

        websecure = {
          address = ":443";
          asDefault = true;
          http.tls.certResolver = "letsencrypt";
        };

        metrics = {
          address = ":9871";
        };
      };

      metrics = {
        prometheus = {
          entryPoint = "metrics";
        };
      };

      log = {
        level = "INFO";
        filePath = "${logFolder}/traefik.log";
        format = "json";
      };

      accessLog = {
        format = "json";
        filePath = "${logFolder}/access.log";
      };

      certificatesResolvers = {
        letsencrypt = {
          acme = {
            email = "postmaster@${config.networking.domain}";
            storage = "${config.services.traefik.dataDir}/acme.json";
            keyType = "EC384";
            dnsChallenge = {
              provider = "digitalocean";
              resolvers = [
                "ns1.digitalocean.com:53"
                "ns2.digitalocean.com:53"
                "ns3.digitalocean.com:53"
              ];
              delayBeforeCheck = "300s";
            };
          };
        };
      };
    };

    dynamicConfigOptions = {
      http = {
        routers = {
          api = {
            rule = "Host(`${fqdn}`)";
            service = "api@internal";
          };
        };

        serversTransports = {
          insecureTransport = {
            insecureSkipVerify = true;
          };
        };
      };
    };
  };

  # Override the upstream Traefik module's tmpfiles rule (which sets 0700) so
  # that Alloy can traverse the directory and read log files via its traefik
  # SupplementaryGroup. Using systemd.tmpfiles.settings rather than
  # systemd.tmpfiles.rules because settings generates a separate tmpfiles.d
  # file that is processed before nixos.conf alphabetically, cleanly winning
  # over the upstream entry without clobbering other modules' rules.
  systemd.tmpfiles.settings."000-traefik-logs"."${logFolder}".d = {
    mode = "0750";
    user = "traefik";
    group = "traefik";
  };

  environment.etc."alloy/conf.d/01-traefik.alloy".text = ''
    local.file_match "traefik" {
      path_targets = [
        {"__path__" = "${logFolder}/traefik.log", "job" = "traefik", "host" = "${config.networking.hostName}", "log_type" = "server"},
        {"__path__" = "${logFolder}/access.log", "job" = "traefik", "host" = "${config.networking.hostName}", "log_type" = "access"},
      ]
      sync_period = "5s"
    }

    loki.source.file "traefik" {
      targets    = local.file_match.traefik.targets
      forward_to = [loki.write.default.receiver]
    }

    prometheus.scrape "traefik" {
      targets    = [{"__address__" = "localhost:9871"}]
      forward_to = [prometheus.remote_write.default.receiver]
      job_name   = "traefik"
    }
  '';

  # traefik group grants Alloy read access to the data dir (logs, NOT acme.json secrets  -
  # those are 0600 within the dir). Lists merge with any other module adding to these.
  systemd.services.alloy.serviceConfig.SupplementaryGroups = [ "traefik" ];
  systemd.services.alloy.serviceConfig.ReadOnlyPaths = [ logFolder ];

  services.logrotate.settings.traefik = {
    files = [
      "${logFolder}/traefik.log"
      "${logFolder}/access.log"
    ];
    frequency = "daily";
    rotate = 14;
    compress = true;
    delaycompress = true;
    missingok = true;
    notifempty = true;
    postrotate = "systemctl kill --kill-who=main -s SIGUSR1 traefik.service || true";
  };

  # Open ports in the firewall.
  networking.firewall = {
    allowedTCPPorts = [
      80
      443
    ];
  };
}
