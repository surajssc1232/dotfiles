# Graphics, bluetooth, power, lid handling and memory.
{ lib, pkgs, config, ... }:

let
  cfg = config.dots;
in
{
  # 8GB RAM with no swap means any memory spike (Unreal Engine games under
  # Wine/DXVK routinely produce these) gets hard-killed by the OOM killer
  # instead of gracefully paging out. zram gives cheap headroom with no
  # disk space needed.
  zramSwap = {
    enable = true;
    memoryPercent = 100;
  };

  # Tuned for swap that is compressed RAM and not a disk: move idle memory
  # there early, a page at a time, and keep more free for sudden demand.
  boot.kernel.sysctl = {
    "vm.swappiness" = 180;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
  };

  hardware = {
    xpadneo.enable = true;
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; lib.optionals cfg.intelGpu [
        intel-media-driver # For Tiger Lake and newer Intel GPUs
      ] ++ [
        vulkan-loader
        vulkan-validation-layers
        libvdpau-va-gl
      ];
    };
    i2c.enable = true;
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Experimental = true;
          FastConnectable = true;
        };
        Policy = {
          AutoEnable = true;
        };
      };
    };
  };

  powerManagement.powertop.enable = false;

  services = {
    libinput.enable = true;
    logind.settings = {
      Login = {
        HandlePowerKey = lib.mkForce "suspend";
        HandleLidSwitch = lib.mkForce "suspend";
        HandleLidSwitchExternalPower = lib.mkForce "ignore";
        HandleLidSwitchDocked = lib.mkForce "ignore";
        LidSwitchIgnoreInhibited = lib.mkForce "yes";
      };
    };
    upower = {
      enable = true;
      ignoreLid = true;
    };
    power-profiles-daemon.enable = true;
    udev = {
      packages = [ pkgs.game-devices-udev-rules ];
      # Let wheel read the RAPL energy counters, for the shell's desktop
      # power readout. Root-only by default (power side-channel), so this
      # stays group-limited rather than world-readable.
      extraRules = ''
        SUBSYSTEM=="powercap", ACTION=="add", RUN+="${pkgs.coreutils}/bin/chgrp wheel /sys%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod g+r /sys%p/energy_uj"
      '';
    };
  };
}
