# Default apps for each file type, and launcher entries for leaf and AppImages.
{ pkgs, config, ... }:

{
  xdg = {
    mimeApps = {
      enable = true;
      defaultApplications = {
        "application/x-appimage"    = [ "appimage-run.desktop" ];
        "application/x-bittorrent" = [ "org.qbittorrent.qBittorrent.desktop" ];
        "x-scheme-handler/magnet"   = [ "org.qbittorrent.qBittorrent.desktop" ];
        "x-scheme-handler/http"     = [ "helium.desktop" ];
        "x-scheme-handler/https"    = [ "helium.desktop" ];
        "x-scheme-handler/about"    = [ "helium.desktop" ];
        "x-scheme-handler/unknown"  = [ "helium.desktop" ];
        "text/html"                 = [ "helium.desktop" ];
        "application/xhtml+xml"     = [ "helium.desktop" ];
        # Windows programs, with their runtimes: see nixos/gaming.nix.
        "application/x-msdownload"                      = [ "play.desktop" ];
        "application/vnd.microsoft.portable-executable" = [ "play.desktop" ];
        "application/x-ms-dos-executable"               = [ "play.desktop" ];
        "application/x-msi"                             = [ "play.desktop" ];
        "video/mp4"                 = [ "mpv.desktop" ];
        "video/x-matroska"          = [ "mpv.desktop" ];
        "video/webm"                = [ "mpv.desktop" ];
        "video/ogg"                 = [ "mpv.desktop" ];
        "video/quicktime"           = [ "mpv.desktop" ];
        "video/x-msvideo"           = [ "mpv.desktop" ];
        "video/x-flv"               = [ "mpv.desktop" ];
        # Newer shared-mime-info names: .mkv is reported as video/matroska
        # and .avi as video/avi, and without these xdg-open falls back to
        # whatever else claims them (Chrome, Stremio).
        "video/matroska"            = [ "mpv.desktop" ];
        "video/avi"                 = [ "mpv.desktop" ];
        "video/x-m4v"               = [ "mpv.desktop" ];
        "video/mpeg"                = [ "mpv.desktop" ];
        "video/x-ms-wmv"            = [ "mpv.desktop" ];
        "video/3gpp"                = [ "mpv.desktop" ];
        "video/mp2t"                = [ "mpv.desktop" ];
        "video/x-ogm+ogg"           = [ "mpv.desktop" ];
        "text/markdown"             = [ "leaf.desktop" ];
        "application/pdf"           = [ "leaf.desktop" ];
        "application/epub+zip"      = [ "leaf.desktop" ];
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = [ "leaf.desktop" ];
      };
    };

    desktopEntries.appimage-runner = {
      name = "AppImage Runner";
      comment = "Run AppImage packages via appimage-run";
      exec = "appimage-run %f";
      terminal = false;
      categories = [ "Utility" ];
      mimeType = [ "application/x-appimage" ];
      noDisplay = false; # show in launcher so users can see/launch it if needed
    };

    # leaf is a TUI and xdg-open ignores Terminal=true, so foot is launched
    # explicitly. leaf can't read .docx, so those are converted to a temporary
    # EPUB first. leaf itself comes from the nix profile (~/leaf flake).
    desktopEntries.leaf = {
      name = "Leaf";
      comment = "Read PDF, EPUB, Markdown and Word documents in the terminal";
      exec = let
        leaf-open = pkgs.writeShellScript "leaf-open" ''
          leaf=${config.home.homeDirectory}/.nix-profile/bin/leaf
          case "$1" in
            *.docx|*.DOCX)
              tmp=$(mktemp -d)
              trap 'rm -rf "$tmp"' EXIT
              name=$(basename "$1")
              epub="$tmp/''${name%.*}.epub"
              ${pkgs.pandoc}/bin/pandoc "$1" --epub-title-page=false -o "$epub" || { read -r; exit 1; }
              "$leaf" open "$epub"
              ;;
            *) exec "$leaf" open "$1" ;;
          esac
        '';
      in "${pkgs.foot}/bin/foot ${leaf-open} %f";
      terminal = false;
      categories = [ "Office" "Viewer" ];
      mimeType = [
        "text/markdown"
        "application/pdf"
        "application/epub+zip"
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      ];
    };
    
    configFile."mimeapps.list".force = true;
  };
}
