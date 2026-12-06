# Quiet boot: plymouth splash, no console text before the greeter.
{ lib, pkgs, config, ... }:

let
  cfg = config.dots;
in
{
  imports = [ ./plymouth.nix ];

  boot = {
    kernelParams = [
      "quiet"
      "loglevel=0"
      "systemd.show_status=false"
      "rd.udev.log_level=0"
      "vt.global_cursor_default=0"
      "rd.systemd.show_status=false"
      "splash"
    ];
    consoleLogLevel = 0;
    initrd.kernelModules = lib.optionals cfg.intelGpu [ "i915" ];
    plymouth = {
      enable = true;
    };
  };

  systemd.services = {
    plymouth-quit.serviceConfig.ExecStart = [
      ""
      "-${pkgs.plymouth}/bin/plymouth quit --retain-splash"
    ];
    clear-console-text = {
      description = "Blank tty1 so VT hand-offs never show old boot text";
      wantedBy = [ "greetd.service" ];
      before = [ "greetd.service" ];
      after = [ "plymouth-quit.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "clear-tty1" ''
          printf '\033[2J\033[3J\033[H' > /dev/tty1 || true
        '';
      };
    };
  };
}
