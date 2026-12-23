# The shared desktop: everything that is not tied to one machine or one
# person. Machine-specific settings live in hosts/<name>/default.nix.
#
# This is a function of the dotfiles flake's own inputs (nur and friends), so
# it still works when imported from someone else's flake.
dotsInputs:

{ lib, pkgs, config, ... }:

let
  cfg = config.dots;
in
{
  imports = [
    (import ./nix.nix dotsInputs)
    ./boot.nix
    ./desktop.nix
    ./gaming.nix
    ./hardware.nix
    ./keyboard.nix
    ./programs.nix
    ./packages.nix
  ];

  options.dots = {
    user = lib.mkOption {
      type = lib.types.str;
      description = "Login name of the main user. Created if it does not exist.";
    };
    configSource = lib.mkOption {
      type = lib.types.enum [ "symlink" "store" "none" ];
      default = "symlink";
      description = ''
        How ~/.config/<app> folders (niri, fish, foot, quickshell, ...) are set up.
        symlink: link to the cloned repo at dots.repoPath, so edits are live.
        store:   read-only copies from the flake (no clone needed).
        none:    leave ~/.config alone.
      '';
    };
    repoPath = lib.mkOption {
      type = lib.types.str;
      default = "/home/${cfg.user}/dotfiles";
      description = "Where the dotfiles repo is cloned (used by configSource = symlink).";
    };
    intelGpu = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Add Intel VA-API drivers and load i915 early.";
    };
    autoLogin = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Start niri for dots.user at boot (the session starts locked).";
    };
  };


  config = {
    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

    users.defaultUserShell = pkgs.fish;

    virtualisation.docker = {
      enable = true;
      # Started by the first docker command instead of at boot: about 130 MB
      # that is otherwise spent on nothing.
      enableOnBoot = false;
    };

    documentation = {
      enable = true;
      man = {
        enable = true;
        man-db.enable = true;
      };
      dev.enable = true;
    };

    users.users.${cfg.user} = {
      isNormalUser = true;
      description = lib.mkDefault cfg.user;
      extraGroups = [
        "networkmanager"
        "wheel"
        "audio"
        "input"
        "docker"
        "i2c"
      ];
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "backup";
      users.${cfg.user}.imports = [ ../home ];
    };

    networking.networkmanager.enable = true;

    networking.firewall.allowedUDPPortRanges = [ { from = 9303; to = 9310; } ];

    services = {
      resolved.enable = true;
      openssh.enable = false;
    };

    systemd.services = {
      NetworkManager-wait-online.enable = false;
    };
  };
}
