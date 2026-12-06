# Written by install.sh for a new machine. Edit freely; this file is yours.
{ ... }:

{
  imports = [ ./hardware-configuration.nix ];

  dots = {
    user = "@user@";
    # Uncomment on Intel graphics (VA-API video decoding).
    # intelGpu = true;
  };

  time.timeZone = "@timezone@";

@bootloader@

  # Set at first install; do not change it on upgrades.
  system.stateVersion = "@stateVersion@";
}
