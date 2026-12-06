# Dark Adwaita everywhere: GTK, Qt, cursor and icons.
{ pkgs, lib, ... }:

{
  home = {
    sessionVariables = {
      QT_STYLE_OVERRIDE = lib.mkForce "adwaita-dark";
      QT_QPA_PLATFORMTHEME = lib.mkForce "adwaita";
    };

    pointerCursor = {
      enable = true;
      name = "capitaine-cursors-white";
      package = pkgs.capitaine-cursors;
      size = 24;
      gtk.enable = true;
      x11.enable = true;
    };
  };

  gtk = {
    enable = true;
    theme = {
      package = pkgs.gnome-themes-extra;
      name = "Adwaita-dark";
    };
    iconTheme = {
      package = pkgs.tela-icon-theme;
      name = "Tela-grey-dark";
    };
    # Silences the 26.05 GTK4 theme warning completely
    gtk4.theme = null; 
    gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
  };

  qt = {
    enable = true;
    platformTheme.name = "adwaita";
    style = {
      name = "adwaita-dark";
      package = pkgs.adwaita-qt6;
    };
  };

  dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";
}
