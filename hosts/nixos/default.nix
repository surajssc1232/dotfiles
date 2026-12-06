# Suraj's laptop. Everything here is specific to this machine or this person;
# the shared desktop is in modules/.
{ lib, pkgs, inputs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    inputs.rex.nixosModules.default
  ];

  dots = {
    user = "suraj";
    intelGpu = true;
    # ~/.config here holds the live copies that dotfiles-sync pushes back to
    # the repo, so home-manager leaves those folders alone.
    configSource = "none";
  };

  networking.hostName = "nixos";
  time.timeZone = "Asia/Kolkata";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_IN";
    LC_IDENTIFICATION = "en_IN";
    LC_MEASUREMENT = "en_IN";
    LC_MONETARY = "en_IN";
    LC_NAME = "en_IN";
    LC_NUMERIC = "en_IN";
    LC_PAPER = "en_IN";
    LC_TELEPHONE = "en_IN";
    LC_TIME = "en_IN";
  };
  i18n.supportedLocales = [
    "en_US.UTF-8/UTF-8"
    "en_IN/UTF-8"
  ];

  boot.loader = {
    systemd-boot.enable = false;
    grub.enable = false;
    efi.canTouchEfiVariables = false;
    timeout = 0;
    limine = {
      enable = true;
      style.backdrop = "282828";
      style.wallpapers = [ ];
      efiSupport = true;
      efiInstallAsRemovable = true;
      maxGenerations = 3;
    };
  };
  boot.kernelParams = [
    "video=1920x1080"
    "usbcore.autosuspend=-1"
  ];

  services.rex.enable = true;

  services.postgresql = {
    enable = true;
    ensureDatabases = [ "taskdb" "suraj" ];
    ensureUsers = [{
      name = "suraj";
      ensureDBOwnership = true;
    }];
  };

  environment.systemPackages = [
    (import inputs.nixpkgs-claude { system = pkgs.stdenv.hostPlatform.system; config.allowUnfree = true; }).claude-code
  ];

  # Bluetooth adapter can wake the laptop.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="8087", ATTR{idProduct}=="0aaa", ATTR{power/wakeup}="enabled"
  '';

  systemd.services.wowlan = {
    description = "Enable Wake-on-WLAN";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = "${pkgs.iw}/bin/iw phy0 wowlan enable magic-packet";
  };

  powerManagement.powerDownCommands = ''
    ${pkgs.writeShellScript "power-down-wakeup" ''
      for d in /sys/bus/usb/devices/*; do
        case "$(cat "$d/idVendor" 2>/dev/null):$(cat "$d/idProduct" 2>/dev/null)" in
          8087:0aaa|1d6b:0002|1d6b:0003|3554:fc03|32c2:0018)
            echo enabled > "$d/power/wakeup" ;;
        esac
      done
    ''}
  '';

  fileSystems."/home/suraj/D:" = {
    device = "/dev/disk/by-uuid/582d78bd-435f-4bca-8c4b-4bee046b5725";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  # Commits and pushes ~/.config changes back to GitHub every 15 minutes.
  home-manager.users.suraj.imports = [ ../../modules/home/dotfiles-sync.nix ];

  system.stateVersion = "25.05";
}
