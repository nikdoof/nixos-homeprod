let
  nikdoof = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDQGRnDW4wwcXNH2V4tNZc4x4JR3diJ8I8Ul7NK9f7BP6L462J/aUNYE9WMrWzBWqYMKBg859hpg+mVyLhVuzc0ba1wlsxyb8IghQNvBjZNTmO8q4dnidncXNsHOddF4nzv4gC05s7A70eDRnGrwuJzEJe9sNE1gDzE4IG1YlZ/R7/XosGK6x6HrEkQTkeiN59rZj0bhnduoJ9wPWEk14aRm5ctgaKHWcGTwjKEC0YdBkUvgDBbUMv2JCbuqYV+HY6DH1m1fYHZqCtsXj0Vs7uN3Yi+IUSn1VSCjthne3cqw600kMbwc4LmJSwGYhE1GHURecBkSjvLlXPYf1ij5+D4N6vcKhSNbbwlVjhJaoPmYPDDTFxd5On7JByAE+VQkbBi5SUxIFO2hltHohWivtxdZf2etBKfgeWSn8MId6JAa8ql6RJ8xmRmja9KO+5qisJmvNc3zhxveVlvu2R/TQq5AF8QnsdzgxufWuwPE38aAE0HfWg6TPK37ZGgtEWrolE= NixOS agenix secrets key";
  users = [
    nikdoof
  ];

  afp-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDoO2RnmZOgSEIfziRh7FJsJPUZe5dLpFXysea5yvEnB";
  gw = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJve5C+8W/Q21qgECyrqnqEvdgah2t72P5A5sUAD8er6";
  hs-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEqU636TZeQGoqkmGUQpkHvs6/AB4cjFgBcmNFJIGWMQ";
  hyp-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKTI5LxG1wD5ee7rhYq9Kv9ArjkgooCODqqCFWh0hvNl";
  mx-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH2WGGEH1jk+Z0Q7zRMXF/ENZtEk8EtfWY3AYBinNtdr";
  ns-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEP/iQjTNADjLloMaSag8AKcLNbNVznEf9l3IYP5a2Y0";
  ns-02 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG+RugXVoPkhVGjW1UzClCSAHlWscbAXxcFvsxqTNM1f";
  ns-03 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK/gtx3VA425Cj0uny5e/L4goOcEdCuVuCBR1FXKyL0F";
  ns-04 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP9aRPW0HVteTbElr6NrcHiSHp1HhJIOUUy8r1c2y+9p";
  svc-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILPHbFY5oPMjAinz46BD8qHTuMgjymS3Vo+57h+iKKWu";
  svc-02 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMTivx90hHNKsMEV1mF/A7XUfkCVxKORubeK4N+uMVk0";
  web-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILBF2Kjr3uDks2Ga1Cm9ItmBuvYthNW0muBccotcIhmZ";
  hrm-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO5HAsjzk/Z2OF0Czs+rUT1KYyI6FsON1kIOwop+eJJ8";
  ai-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMe4OWz1fH3m0HQIcIjvJra1iNyo323Yw2XrT73+U2Kb";
  systems = [
    afp-01
    gw
    hs-01
    hyp-01
    mx-01
    ns-01
    ns-02
    ns-03
    ns-04
    svc-01
    svc-02
    web-01
    hrm-01
    ai-01
  ];
in
{
  "digitalOceanApiToken.age".publicKeys = users ++ systems;
  "maxmindLicenseKey.age".publicKeys = users ++ systems;

  "borgmaticEncryptionKey.age".publicKeys = users ++ systems;
  "borgmaticSSHKey.age".publicKeys = users ++ systems;

  "doofnetDhcpUpdateKeyRaw.age".publicKeys = users ++ [ gw ];
  "pppoeCredentials.age".publicKeys = users ++ [ gw ];
  "tailscaleAuthKey.age".publicKeys = users ++ [ gw ];

  # Alloy basic-auth credentials for metrics.doofnet.uk
  # metricsBasicAuthPassword: plaintext password read by Alloy on every host
  # metricsBasicAuthHtpasswd: htpasswd-format users file read by Traefik on svc-01
  "metricsBasicAuthPassword.age".publicKeys = users ++ systems;
  "metricsBasicAuthHtpasswd.age".publicKeys = users ++ [ svc-01 ];

  "copypartyMetricsPassword.age".publicKeys = users ++ [ svc-01 ];
  "swarmMirrorConfig.age".publicKeys = users ++ [ svc-01 ];
  "oauth2ClientSecret.age".publicKeys = users ++ [ svc-01 ];
  "pocketIdEncryptionKey.age".publicKeys = users ++ [ svc-01 ];
  "rusticalClientSecret.age".publicKeys = users ++ [ svc-01 ];
  "goToSocialEnvironment.age".publicKeys = users ++ [ svc-01 ];
  "minifluxEnvironment.age".publicKeys = users ++ [ svc-01 ];
  "linkdingEnvironment.age".publicKeys = users ++ [ svc-01 ];
  "scrumboyEnvironment.age".publicKeys = users ++ [ svc-01 ];
  "boohootodoEnvironment.age".publicKeys = users ++ [ svc-01 ];
  "paperlessClientSecret.age".publicKeys = users ++ [ svc-01 ];
  "gitSecrets.age".publicKeys = users ++ [ svc-01 ];
  "mastodonEnvironment.age".publicKeys = users ++ [ svc-01 ];

  "svc02NixSigningKey.age".publicKeys = users ++ [ svc-02 ];

  "unpollerPassword.age".publicKeys = users ++ [ svc-02 ];
  "alertManagerTelegramToken.age".publicKeys = users ++ [ svc-02 ];
  "hcloudExporterEnvironment.age".publicKeys = users ++ [ svc-02 ];
  "grafanaOidcClientSecret.age".publicKeys = users ++ [ svc-02 ];
  "aaispLogin.age".publicKeys = users ++ [ svc-02 ];

  "mx01DovecotPasswd.age".publicKeys = users ++ [ mx-01 ];
  "mx01DmarcReportsPassword.age".publicKeys = users ++ [ mx-01 ];

  "doofnetDnsUpdateKey.age".publicKeys = users ++ [ ns-01 ];
  "doofnetZoneTransferKey.age".publicKeys = users ++ [
    ns-01
    ns-02
    ns-03
    ns-04
  ];

  "githubApiToken.age".publicKeys = users ++ systems;
  "bigBallSportsApiKeyEnv.age".publicKeys = users ++ [ svc-01 ];

  "headscaleClientSecret.age".publicKeys = users ++ [ hs-01 ];

  "dropboxNotifyToken.age".publicKeys = users ++ [ afp-01 ];

  "hermesEnv.age".publicKeys = users ++ [ hrm-01 ];
  "hermesTelegramBotToken.age".publicKeys = users ++ [ hrm-01 ];
}
