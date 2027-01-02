{
  config,
  lib,
  pkgs,
  ...
}:
let
  firewall = import ../../lib/firewall.nix { inherit lib; };
in
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "ai-01";
  networking.useDHCP = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Intel Kaby Lake UHD Graphics 630 (i915), verified on ai-01.
  hardware.graphics = {
    enable = true;
    extraPackages = [ pkgs.intel-media-driver ];
  };

  virtualisation.docker.enable = true;
  # T3 Code is installed and updated manually; provide the shared libraries its
  # bundled headless Chromium needs through NixOS's compatibility loader.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      alsa-lib
      at-spi2-core
      dbus
      expat
      glib
      libgbm
      libxcb
      libxkbcommon
      libXcomposite
      libXdamage
      libXext
      libXfixes
      libx11
      libxrandr
      nspr
      nss
    ];
  };
  fonts.packages = with pkgs; [
    liberation_ttf
    noto-fonts
    noto-fonts-color-emoji
  ];
  services.tailscale = {
    enable = true;
    extraUpFlags = [ "--login-server=https://hs.doofnet.uk" ];
  };

  users.users.t3 = {
    isNormalUser = true;
    description = "T3 Code user";
    extraGroups = [
      "docker"
      "render"
    ];
    linger = true;
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = config.users.users.nikdoof.openssh.authorizedKeys.keys;
  };

  environment.extraInit = ''
    if [ "$USER" = "t3" ]; then
      export PATH="$HOME/.bun/bin:$PATH"
    fi
  '';

  age.secrets.digitalOceanApiToken = {
    file = ../../secrets/digitalOceanApiToken.age;
    owner = "acme";
  };

  security.acme.certs."ai-01.int.doofnet.uk" = {
    dnsProvider = "digitalocean";
    dnsResolver = "1.1.1.1:53";
    group = "nginx";
    environmentFile = pkgs.writeText "acme-env" ''
      DO_AUTH_TOKEN_FILE=${config.age.secrets.digitalOceanApiToken.path}
    '';
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    virtualHosts."ai-01.int.doofnet.uk" = {
      onlySSL = true;
      useACMEHost = "ai-01.int.doofnet.uk";
      listen = [
        {
          addr = "0.0.0.0";
          port = 3773;
          ssl = true;
        }
        {
          addr = "[::]";
          port = 3773;
          ssl = true;
        }
      ];
      locations."/" = {
        recommendedProxySettings = false;
        proxyPass = "http://127.0.0.1:3774";
        proxyWebsockets = true;
        extraConfig = ''
          # T3 reconstructs its public origin from Host and X-Forwarded-Proto.
          proxy_set_header Host ai-01.int.doofnet.uk:3773;
          proxy_set_header Origin $http_origin;
          proxy_set_header X-Forwarded-Host ai-01.int.doofnet.uk:3773;
          # T3's DPoP validation expects "https" on WebSocket upgrades too;
          # some clients/proxies otherwise forward "wss".
          proxy_set_header X-Forwarded-Proto https;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Server $hostname;
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
          proxy_buffering off;
        '';
      };
    };
  };

  environment.etc."t3-gitconfig".text = ''
    [user]
    	name = Andrew Williams
    	email = andy@tensixtyone.com

    [credential "https://github.com"]
        helper = !gh auth git-credential
  '';

  systemd.tmpfiles.rules = [ "L+ /home/t3/.gitconfig - - - - /etc/t3-gitconfig" ];

  networking.firewall = lib.mkMerge [
    { allowedTCPPorts = [ 3773 ]; }
    (firewall.allowTCPRangeFrom 8000 9000 "10.0.0.0/8" "ai-01-dev-range")
  ];

  # T3 Code's installer places its user-managed CLI in ~/.local/bin.
  environment.localBinInPath = true;

  environment.systemPackages = with pkgs; [
    bc
    bun
    cargo
    ccusage
    cloc
    cmake
    curl
    dart-sass
    direnv
    dnsutils
    docker-compose
    fd
    ffmpeg-full
    file
    gcc
    gh
    git
    gnumake
    go
    imagemagick
    jq
    just
    nodejs
    opentofu
    openssl
    perf
    playwright
    python3
    ripgrep
    rustc
    sqlite
    strace
    tmux
    tokei
    unzip
    uv
    wget
    yt-dlp
    zip
    zstd
  ];

  system.stateVersion = "26.11";
}
