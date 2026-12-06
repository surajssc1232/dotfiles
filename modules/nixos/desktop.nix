# The niri session: greeter, auto-login, audio, portals, fonts.
{ lib, pkgs, config, ... }:

let
  cfg = config.dots;
in
{
  services = {
    displayManager.defaultSession = "niri";
    greetd = {
      enable = true;
      settings.initial_session = lib.mkIf cfg.autoLogin {
        command = "env QS_LOCK_ON_START=1 systemd-cat -t niri-session niri-session";
        user = cfg.user;
      };
      settings.default_session = {
        command = "${pkgs.niri}/bin/niri -c /etc/greeter/niri.kdl";
        user = "greeter";
      };
    };
    gvfs.enable = true;
    flatpak.enable = true;
    xserver = {
      enable = true;
      excludePackages = [ pkgs.xorg-server ];
      xkb = {
        layout = "us";
        variant = "";
      };
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };
    dbus = {
      enable = true;
      packages = [ pkgs.playerctl ];
    };
  };

  security.pam.services.swaylock.enableGnomeKeyring = true;

  systemd.tmpfiles.rules = [
    "d /var/lib/quickshell-greeter 0755 ${cfg.user} users -"
  ];

  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit authentication agent";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
    };
  };

  fonts = {
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      nerd-fonts.fira-code
      nerd-fonts.iosevka-term
      nerd-fonts.iosevka-term-slab
      nerd-fonts.shure-tech-mono
      gohufont
    ];
    fontconfig.enable = true;
  };

  xdg = {
    terminal-exec = {
      enable = true;
      settings.default = [ "foot.desktop" ];
    };
    portal.enable = true;
  };

  environment = {
    etc = {
      "greeter/niri.kdl".source = ./greeter/niri.kdl;
      "greeter/shell.qml".source = ./greeter/shell.qml;
    };
    sessionVariables = {
      LIBVA_DRIVER_NAME = lib.mkIf cfg.intelGpu "iHD";
      EDITOR = "hx";
      BROWSER = "helium";
    };
    variables = {
      XDG_SOUND_THEME = "freedesktop";
    };
    pathsToLink = [ "/share/sounds" ];
  };

  systemd.services = {
    greetd.serviceConfig.Type = lib.mkForce "simple";
  };
}
