# System-wide packages, plus two small ddcutil helpers for an external monitor.
{ pkgs, ... }:

{
  environment = {
    systemPackages = with pkgs; [
      acpi
      yt-dlp
      pi-coding-agent
      (symlinkJoin {
        name = "chiaki-ng";
        paths = [ chiaki-ng ];
        nativeBuildInputs = [ makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/chiaki --unset QT_STYLE_OVERRIDE
        '';
      })
      foot
      nushell
      steam
      google-chrome
      uv
      (writeShellApplication {
        name = "monitor-switch";
        runtimeInputs = [ ddcutil libnotify ];
        text = ''
          laptop=0x12
          ps5=0x11

          current=$(ddcutil getvcp 60 --brief 2>/dev/null || true)
          if [[ $current == *x12* ]]; then
            target=$ps5
          else
            target=$laptop
          fi

          if ! ddcutil setvcp 60 "$target" --noverify; then
            notify-send "Monitor switch failed" "ddcutil could not set input $target"
            exit 1
          fi
        '';
      })
      (writeShellApplication {
        name = "monitor-brightness";
        runtimeInputs = [ ddcutil libnotify util-linux ];
        text = ''
          action=''${1:-}
          case "$action" in
            up) sign=1 ;;
            down) sign=-1 ;;
            get|set) ;;
            *) echo "usage: monitor-brightness up|down|get|set <value>" >&2; exit 1 ;;
          esac

          bus=""
          for connector in /sys/class/drm/card*-*; do
            case "$connector" in *eDP*|*LVDS*|*DSI*) continue ;; esac
            if [[ -e $connector/ddc && $(cat "$connector/status") == connected ]]; then
              bus=$(basename "$(readlink "$connector/ddc")")
              bus=''${bus#i2c-}
              break
            fi
          done

          if [[ -z $bus ]]; then
            if [[ $action == up || $action == down ]]; then
              notify-send "Monitor brightness" "No external monitor connected"
            fi
            exit 1
          fi

          case "$action" in
            get) exec ddcutil getvcp 10 --brief --bus "$bus" ;;
            set) exec ddcutil setvcp 10 "$2" --noverify --bus "$bus" ;;
          esac

          exec 9>"$XDG_RUNTIME_DIR/monitor-brightness.lock"
          flock -n 9 || exit 0

          reading=$(ddcutil getvcp 10 --brief --bus "$bus" 2>/dev/null || true)
          if [[ ! $reading =~ VCP\ 10\ C\ ([0-9]+)\ ([0-9]+) ]]; then
            notify-send "Monitor brightness failed" "ddcutil could not read the monitor"
            exit 1
          fi
          current=''${BASH_REMATCH[1]}
          max=''${BASH_REMATCH[2]}

          target=$(( current + sign * max * 5 / 100 ))
          (( target < 0 )) && target=0
          (( target > max )) && target=$max

          if ! ddcutil setvcp 10 "$target" --noverify --bus "$bus"; then
            notify-send "Monitor brightness failed" "ddcutil could not set brightness $target"
            exit 1
          fi

          qs ipc call osd monitorBrightness "$(( target * 100 / max ))" >/dev/null 2>&1 || true
        '';
      })
      streamlink
      efibootmgr
      efibooteditor
      ncdu
      nix-search-tv
      ffmpeg
      wineWow64Packages.waylandFull
      tealdeer
      nur.repos.Ev357.helium
      pkg-config
      ruff
      python3
      ninja
      swaybg
      umu-launcher
      meson
      wlsunset
      winetricks
      quickshell
      playerctl
      gcc
      gdb
      rustup
      wireplumber
      btop
      fastfetch
      brightnessctl
      keyd
      wl-clipboard
      heroic
      libnotify
      fzf
      unzip
      cmake
      jq
      lutris
      gnumake
      xwayland
      nixpkgs-fmt
      nemo
      pulseaudio
      lua
      ripgrep
      nil
      nixd
      unrar
      fd
      wf-recorder
      cava # audio visualizer around the island's album cover
      libva-utils
      pciutils
      mpv
      qbittorrent
      bat
      xwayland-satellite
    ];
  };
}
