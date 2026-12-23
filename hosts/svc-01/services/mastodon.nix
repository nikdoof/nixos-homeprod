{
  config,
  lib,
  pkgs,
  ...
}:
let

  mastodonVersion = "4.7.10";
  mastodonImage = "ghcr.io/mastodon/mastodon:v${mastodonVersion}";
  mastodonStreamingImage = "ghcr.io/mastodon/mastodon-streaming:v${mastodonVersion}";

  mastodon_config = {
    ALLOWED_PRIVATE_ADDRESSES = "10.0.0.0/8";
    DB_HOST = "10.88.0.1";
    DEFAULT_LOCALE = "en";
    ES_ENABLED = "false";
    IP_RETENTION_PERIOD = "31556952";
    LOCAL_DOMAIN = "incognitus.net";
    REDIS_URL = "redis://valkey:6379";
    S3_ENABLED = "false";
    SESSION_RETENTION_PERIOD = "31556952";
    SMTP_FROM_ADDRESS = "Incognitus Mastodon <notifications@mastodon.incognitus.net>";
    SMTP_PORT = "25";
    SMTP_SERVER = "mx-01.doofnet.uk";
    TZ = "UTC";
    WEB_DOMAIN = "mastodon.incognitus.net";
  };

  mastodon_volumes = [
    "/srv/data/mastodon/system:/opt/mastodon/public/system"
  ];

  mastodonEnvironmentArgs = lib.concatStringsSep " " (
    lib.mapAttrsToList (name: value: "--env ${lib.escapeShellArg "${name}=${value}"}") mastodon_config
  );
  mastodonVolumeArgs = lib.concatStringsSep " " (
    map (volume: "--volume ${lib.escapeShellArg volume}") mastodon_volumes
  );

  migrateDatabase = pkgs.writeShellScript "mastodon-db-migrate" ''
    exec ${pkgs.podman}/bin/podman run --rm --pull=always \
      --env-file=${config.age.secrets.mastodonEnvironment.path} \
      ${mastodonEnvironmentArgs} \
      ${mastodonVolumeArgs} \
      ${mastodonImage} \
      bundle exec rails db:migrate
  '';

in
{
  age.secrets = {
    mastodonEnvironment = {
      file = ../../../secrets/mastodonEnvironment.age;
    };
  };

  # Mastodon
  virtualisation.oci-containers.containers = {
    mastodon = {
      labels = {
        "traefik.enable" = "true";
        "traefik.http.routers.mastodon.rule" = "Host(`mastodon.incognitus.net`)";
        "traefik.http.services.mastodon.loadbalancer.server.port" = "3000";
        "traefik.http.routers.mastodon.entrypoints" = "websecure,extwebsecure";
      };
      image = mastodonImage;
      cmd = [
        "bash"
        "-c"
        "rm -f /mastodon/tmp/pids/server.pid; exec bundle exec rails s -p 3000"
      ];
      environment = mastodon_config;
      environmentFiles = [
        config.age.secrets.mastodonEnvironment.path
      ];
      volumes = mastodon_volumes;
    };

    mastodon-streaming = {
      labels = {
        "traefik.enable" = "true";
        "traefik.http.routers.mastodon-streaming.rule" =
          "Host(`mastodon.incognitus.net`) && Path(`/api/v1/streaming/`)";
        "traefik.http.services.mastodon-streaming.loadbalancer.server.port" = "4000";
        "traefik.http.routers.mastodon-streaming.entrypoints" = "websecure,extwebsecure";
      };
      image = mastodonStreamingImage;
      cmd = [
        "node"
        "./streaming/index.js"
      ];
      environment = mastodon_config;
      environmentFiles = [
        config.age.secrets.mastodonEnvironment.path
      ];
    };

    mastodon-sidekiq = {
      image = mastodonImage;
      cmd = [
        "bundle"
        "exec"
        "sidekiq"
      ];
      environment = mastodon_config;
      environmentFiles = [
        config.age.secrets.mastodonEnvironment.path
      ];
      volumes = mastodon_volumes;
    };
  };

  # Run one migration container before any upgraded Mastodon service starts.
  # As a oneshot without RemainAfterExit, it runs once per systemd start
  # transaction and a failure blocks all three application containers.
  systemd.services = {
    mastodon-db-migrate = {
      requires = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = toString migrateDatabase;
      };
    };

    "podman-mastodon" = {
      requires = [ "mastodon-db-migrate.service" ];
      after = [ "mastodon-db-migrate.service" ];
    };

    "podman-mastodon-sidekiq" = {
      requires = [ "mastodon-db-migrate.service" ];
      after = [ "mastodon-db-migrate.service" ];
    };

    "podman-mastodon-streaming" = {
      requires = [ "mastodon-db-migrate.service" ];
      after = [ "mastodon-db-migrate.service" ];
    };
  };

  services.postgresql = {
    ensureDatabases = [
      "mastodon"
    ];
    ensureUsers = lib.mkAfter [
      {
        name = "mastodon";
        ensureDBOwnership = true;
        ensureClauses = {
          createrole = true;
          createdb = true;
          login = true;
          #password = "SCRAM-SHA-256$4096:ccdHuoEyjh5gKX550FCOdQ==$jAm1/d9IRySXwdsb2uby5F71ZY9gFkOK/Sc77W9klBI=:6tN57xZCQIwPtZk9DwmRkjpPa8jVTBTFQj+T7V3HlLc=";
        };
      }
    ];
  };

}
