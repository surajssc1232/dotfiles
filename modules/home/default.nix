{ pkgs, lib, config, osConfig ? { }, ... }:

let
  # Settings come from the NixOS `dots` options when used through
  # nixosModules.default; standalone home-manager gets the defaults.
  dots = osConfig.dots or { };
  configSource = dots.configSource or "store";
  repoPath = dots.repoPath or "${config.home.homeDirectory}/dotfiles";

  # Folders in config/ that map 1:1 to ~/.config/<name>.
  # helix is handled by helix.nix. gtk-3.0 is linked file by file because
  # home-manager writes its own settings.ini in there.
  configDirs = [ "fish" "foot" "fuzzel" "niri" "nushell" "quickshell" ];
  configFiles = [ "gtk-3.0/gtk.css" "gtk-3.0/colors.css" "gtk-3.0/dank-colors.css" ];

  linkDir = name:
    if configSource == "symlink" then {
      source = config.lib.file.mkOutOfStoreSymlink "${repoPath}/config/${name}";
    } else {
      source = ../../config + "/${name}";
      recursive = builtins.pathExists (../../config + "/${name}/.");
    };
in
{
  imports = [
    ./theming.nix
    ./apps.nix
    ./nvim.nix
    ./helix.nix
    # ./spotifyd.nix  # spotifyd 0.4.2 cannot play: Spotify rejects its audio keys
  ];

  home = {
    username = lib.mkDefault (dots.user or "user");
    homeDirectory = lib.mkDefault "/home/${config.home.username}";
    stateVersion = lib.mkDefault "25.05";
    
    packages = with pkgs; [
      adwaita-qt
      adwaita-qt6
      # Mod+Z in niri: pick a font for foot and fuzzel.
      (writeShellApplication {
        name = "fontpicker";
        runtimeInputs = [ fontconfig fuzzel gnused libnotify ];
        text = builtins.readFile ../../scripts/fontpicker.sh;
      })
    ];
  };

  xdg.configFile = {
    "gtk-3.0/settings.ini".force = true;
  } // lib.optionalAttrs (configSource != "none")
    (lib.genAttrs (configDirs ++ configFiles) linkDir);
}
