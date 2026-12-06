# Nix daemon settings, garbage collection, nixpkgs config and overlays.
dotsInputs:

{ pkgs, config, ... }:

let
  cfg = config.dots;
in
{
  nix = {
    settings = {
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
      ];
      trusted-users = [
        "root"
        cfg.user
        "@wheel"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      http-connections = 25;
      # Phone-hotspot DNS can take longer than 5s to answer, which made every
      # rebuild print "Resolving timed out" retries.
      connect-timeout = 15;
      # Uncommitted edits in ~/dotfiles are normal between rebuilds.
      warn-dirty = false;
      download-attempts = 3;
      auto-optimise-store = true;
      experimental-features = [
        "nix-command"
        "flakes"
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 3d";
    };
    optimise = {
      automatic = true;
      dates = [ "weekly" ];
    };
  };

  nixpkgs = {
    config = {
      allowUnfree = true;
      packageOverrides = pkgs: {
        bottles = pkgs.bottles.override {
          removeWarningPopup = true;
        };
      };
    };
    overlays = [
      dotsInputs.nur.overlays.default # This exposes all NUR repos

      # umu-launcher 1.4.0 fix
      (final: prev: {
        umu-launcher-unwrapped = prev.umu-launcher-unwrapped.overridePythonAttrs (old: {
          postPatch = (old.postPatch or "") + ''
            sed -i 's/^\(\s*\)asset_max: int = 2$/\1asset_max: int = 2\n\1_skip_arch = "aarch64" if os.uname().machine == "x86_64" else "x86_64"\n\1assets = [a for a in assets if _skip_arch not in a["name"]]/' umu/umu_proton.py
            grep -q _skip_arch umu/umu_proton.py
          '';
        });
      })
    ];
  };
}
