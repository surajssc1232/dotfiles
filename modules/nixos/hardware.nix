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
    };
  };
}
