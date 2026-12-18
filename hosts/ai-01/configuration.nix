{ pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "ai-01";
  networking.useDHCP = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  environment.systemPackages = with pkgs; [
    cmake
    curl
    gcc
    git
    gnumake
    python3
    ripgrep
    tmux
    uv
  ];

  system.stateVersion = "26.11";
}
