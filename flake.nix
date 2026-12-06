{
  description = "Suraj's dotfiles: NixOS + niri + quickshell desktop";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    # Separate pin so claude-code can be updated without touching the system.
    nixpkgs-claude.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    rex.url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, ... }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Every folder in hosts/ is one machine. The installer adds new ones.
      hosts = builtins.attrNames
        (nixpkgs.lib.filterAttrs (_: type: type == "directory")
          (builtins.readDir ./hosts));

      mkHost = name: nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs system; };
        modules = [
          self.nixosModules.default
          ./hosts/${name}
          { networking.hostName = nixpkgs.lib.mkDefault name; }
        ];
      };
    in
    {
      # The whole desktop as one module: system settings, packages, and the
      # home-manager setup for `dots.user`. See template/flake.nix for use.
      nixosModules.default = {
        imports = [
          (import ./modules/nixos inputs)
          home-manager.nixosModules.home-manager
        ];
      };

      # Only the user-level part (shell, editors, theming, config folders).
      homeManagerModules.default = ./modules/home;

      nixosConfigurations = nixpkgs.lib.genAttrs hosts mkHost;

      templates.default = {
        path = ./template;
        description = "A NixOS flake that uses these dotfiles as an input";
      };

      # nix run github:surajssc1232/dotfiles
      apps.${system}.default = {
        type = "app";
        program = "${pkgs.writeShellApplication {
          name = "dotfiles-install";
          runtimeInputs = with pkgs; [ git coreutils gnused nixos-install-tools ];
          text = builtins.readFile ./scripts/install.sh;
        }}/bin/dotfiles-install";
      };
    };
}
