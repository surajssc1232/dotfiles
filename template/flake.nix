# Your own NixOS flake, with Suraj's dotfiles as an input.
#
#   nix flake init -t github:surajssc1232/dotfiles
#   cp /etc/nixos/hardware-configuration.nix .
#   # edit the settings below, then:
#   git init && git add -A
#   sudo nixos-rebuild switch --flake .#my-pc
#
# `nix flake update` pulls in the latest dotfiles.
{
  inputs = {
    dotfiles.url = "github:surajssc1232/dotfiles";
    nixpkgs.follows = "dotfiles/nixpkgs";
  };

  outputs = { nixpkgs, dotfiles, ... }: {
    nixosConfigurations.my-pc = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        dotfiles.nixosModules.default
        ./hardware-configuration.nix
        {
          dots.user = "alice";            # your login name
          # Configs come from the flake as read-only files. Clone the repo to
          # ~/dotfiles and use "symlink" if you want to edit them live.
          dots.configSource = "store";
          # dots.intelGpu = true;

          networking.hostName = "my-pc";
          time.timeZone = "UTC";
          boot.loader.systemd-boot.enable = true;
          boot.loader.efi.canTouchEfiVariables = true;
          system.stateVersion = "25.11";  # the NixOS version you installed
        }
      ];
    };
  };
}
