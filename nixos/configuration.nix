{ lib
, pkgs
, inputs
, ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./plymouth-title.nix
  ];

  networking.hostName = "nixos";
  time.timeZone = "Asia/Kolkata";
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_IN";
    LC_IDENTIFICATION = "en_IN";
    LC_MEASUREMENT = "en_IN";
    LC_MONETARY = "en_IN";
    LC_NAME = "en_IN";
    LC_NUMERIC = "en_IN";
    LC_PAPER = "en_IN";
    LC_TELEPHONE = "en_IN";
    LC_TIME = "en_IN";
  };

  # Ensure UTF-8 support is available
  i18n.supportedLocales = [
    "en_US.UTF-8/UTF-8"
    "en_IN/UTF-8"
  ];

  # 8GB RAM with no swap means any memory spike (Unreal Engine games under
  # Wine/DXVK routinely produce these) gets hard-killed by the OOM killer
  # instead of gracefully paging out. zram gives cheap headroom with no
  # disk space needed.
  zramSwap = {
    enable = true;
    memoryPercent = 100;
  };

  programs = {
    git = {
      enable = true;
      config = {
        credential.helper = "cache";
      };
    };
    localsend.enable = true;
    appimage = {
      enable = true;
      binfmt = true;
      # extra libs some AppImages expect from the host (e.g. Epic Games Launcher needs libgpg-error)
      package = pkgs.appimage-run.override {
        extraPkgs = pkgs: [ pkgs.libgpg-error ];
      };
    };
    fish.enable = true;
    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        openssl
        curl
        glibc
        libgcc

        # X11 / GL / Vulkan, needed for prebuilt Wine/Proton builds (Heroic,
        # Lutris) to load their graphics driver via dlopen at runtime.
        libx11
        libxext
        libxrandr
        libxinerama
        libxcursor
        libxi
        libxfixes
        libxrender
        libxcomposite
        libxdamage
        libxcb
        libGL
        libglvnd
        vulkan-loader
      ];
    };
    tmux = {
      enable = true;
      terminal = "tmux-256color";
      clock24 = true; # Use 24-hour format
      escapeTime = 0;

      extraConfig = ''
        # Status bar configuration
        set -g status-position top
        set -g status-interval 1  # Update every second

        # Right side: battery and clock
        set -g status-right-length 50
        set -g status-right "#[fg=yellow]#(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null || cat /sys/class/power_supply/BAT1/capacity 2>/dev/null || echo N/A)%% #[fg=white]| #[fg=green]%H:%M:%S #[fg=white]| #[fg=blue]%Y-%m-%d"

        # Left side: session name
        set -g status-left ""
        set -g status-left-length 0


        # Make status bar transparent
        set -g status-style bg=default,fg=white

        # Make pane borders transparent
        set -g pane-border-style fg=default
        set -g pane-active-border-style fg=cyan

        # Make window status transparent
        setw -g window-status-style bg=default,fg=white
        setw -g window-status-current-style bg=default,fg=cyan,bold

        # Prefix key configuration (commented out as in your config)
        # unbind C-b
        # set -g prefix C-a
        # bind M-a send-prefix

        # Create new window with Alt+c
        unbind C-c
        bind -n M-c new-window

        # Split panes using Alt+| and Alt+- without prefix
        bind -n M-\\ split-window -h  # Alt+\ (which appears as |)
        bind -n M-- split-window -v   # Alt+-

        # Switch panes using arrow keys without prefix
        bind -n M-Left select-pane -L
        bind -n M-Right select-pane -R
        bind -n M-Up select-pane -U
        bind -n M-Down select-pane -D

        # Switch windows using Shift+arrow without prefix
        bind -n S-Left previous-window
        bind -n S-Right next-window

        # Current pane close with Alt+x without prefix
        bind -n M-x kill-pane
      '';
    };
    gamemode.enable = true;
    niri.enable = true;
    zoxide = {
      enable = true;
      flags = [
        "--no-cmd"
        "--cmd j"
      ];
    };
  };

  users.defaultUserShell = pkgs.fish;
  virtualisation.docker.enable = true;

  nix = {
    settings = {
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
      ];
      trusted-users = [
        "root"
        "suraj"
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

  hardware = {
    xpadneo.enable = true;
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        intel-media-driver # For Tiger Lake and newer Intel GPUs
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

  documentation = {
    enable = true;
    man = {
      enable = true;
      man-db.enable = true;
    };
    dev.enable = true;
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
      inputs.nur.overlays.default # This exposes all NUR repos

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

  # Bootloader section
  boot = {
    loader = {
      systemd-boot.enable = false;
      grub.enable = false;
      efi.canTouchEfiVariables = false;
      timeout = 0;
      limine = {
        enable = true;
        style.backdrop = "282828";
        style.wallpapers = [ ];
        efiSupport = true;
        efiInstallAsRemovable = true;
        maxGenerations = 3;
      };
    };
    kernelParams = [
      "video=1920x1080"
      "quiet"
      "loglevel=0"
      "systemd.show_status=false"
      "rd.udev.log_level=0"
      "vt.global_cursor_default=0"
      "rd.systemd.show_status=false"
      "usbcore.autosuspend=-1"
      "splash"
    ];
    consoleLogLevel = 0;
    initrd.kernelModules = [ "i915" ];
    plymouth = {
      enable = true;
    };
  };

  services = {
    libinput.enable = true;
    displayManager.defaultSession = "niri";
    rex.enable = true;
    greetd = {
      enable = true;
      settings.initial_session = {
        command = "env QS_LOCK_ON_START=1 systemd-cat -t niri-session niri-session";
        user = "suraj";
      };
      settings.default_session = {
        command = "${pkgs.niri}/bin/niri -c /etc/greeter/niri.kdl";
        user = "greeter";
      };
    };
    gvfs.enable = true;
    flatpak.enable = true;
    postgresql = {
      enable = true;
      ensureDatabases = [ "taskdb" "suraj" ];
      ensureUsers = [{
        name = "suraj";
        ensureDBOwnership = true;
      }];
    };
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
    resolved.enable = true;
    xserver = {
      enable = true;
      excludePackages = [ pkgs.xorg-server ];
      xkb = {
        layout = "us";
        variant = "";
      };
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };
    dbus = {
      enable = true;
      packages = [ pkgs.playerctl ];
    };
    power-profiles-daemon.enable = true;
    openssh.enable = false;
    input-remapper.enable = true;
    udev = {
      packages = [ pkgs.game-devices-udev-rules ];
      extraRules = ''
        ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="8087", ATTR{idProduct}=="0aaa", ATTR{power/wakeup}="enabled"
      '';
    };
    keyd =
      let
        main = {
          capslock = "overload(vim, esc)";
          esc = "capslock";
          rightalt = "toggle(vim)";
          "leftshift+leftmeta+f23" = "toggle(vim)";
        };
        layers = {
          vim = {
            h = "left";
            "[" = "{";
            "]" = "}";
            j = "down";
            k = "up";
            "C-w" = "C-w";
            "'" = ''"'';
            ";" = ":";
            "9" = "(";
            "0" = ")";
            "8" = "*";
            "\\" = "|";
            "," = "<";
            "." = ">";
            "C-l" = "C-l";
            l = "right";
            u = "esc";
            o = "A-left";
            p = "A-right";
            q = "C-f1";
            w = "C-f2";
            e = "C-f3";
          };
          bloodyroar = {
            i = "up";
            j = "left";
            k = "down";
            l = "right";
          };
        };
      in
      {
        enable = true;
        keyboards = {
          default = {
            ids = [ "*" ];
            settings = layers // { inherit main; };
          };
          wireless = {
            ids = [ "k:32c2:0018" "k:32c2:6621" ];
            settings = layers // {
              main = main // {
                f1 = "config";
                f2 = "volumedown";
                f3 = "volumeup";
                f4 = "mute";
                f5 = "previoussong";
                f6 = "nextsong";
                f7 = "playpause";
                f8 = "stopcd";
                f9 = "homepage";
                f10 = "mail";
                f11 = "file";
                f12 = "calc";
                config = "f1";
                volumedown = "f2";
                volumeup = "f3";
                mute = "f4";
                previoussong = "f5";
                nextsong = "f6";
                playpause = "f7";
                stopcd = "f8";
                homepage = "f9";
                mail = "f10";
                file = "f11";
                calc = "f12";
              };
              control = {
                capslock = "toggle(fkeys)";
              };
              fkeys = {
                f1 = "f1";
                f2 = "f2";
                f3 = "f3";
                f4 = "f4";
                f5 = "f5";
                f6 = "f6";
                f7 = "f7";
                f8 = "f8";
                f9 = "f9";
                f10 = "f10";
                f11 = "f11";
                f12 = "f12";
              };
            };
          };
        };
      };
  };

  security.pam.services.swaylock.enableGnomeKeyring = true;

  environment = {
    etc = {
      "greeter/niri.kdl".source = ./greeter/niri.kdl;
      "greeter/shell.qml".source = ./greeter/shell.qml;
    };
    sessionVariables = {
      LIBVA_DRIVER_NAME = "iHD";
      EDITOR = "hx";
      BROWSER = "helium";
    };
    variables = {
      XDG_SOUND_THEME = "freedesktop";
    };
    pathsToLink = [ "/share/sounds" ];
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
      (import inputs.nixpkgs-claude { system = pkgs.stdenv.hostPlatform.system; config.allowUnfree = true; }).claude-code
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
      libva-utils
      pciutils
      mpv
      qbittorrent
      bat
      xwayland-satellite
    ];
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/quickshell-greeter 0755 suraj users -"
  ];

  systemd.services = {
    greetd.serviceConfig.Type = lib.mkForce "simple";
    NetworkManager-wait-online.enable = false;
    wowlan = {
      description = "Enable Wake-on-WLAN";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "oneshot";
      serviceConfig.ExecStart = "${pkgs.iw}/bin/iw phy0 wowlan enable magic-packet";
    };
    plymouth-quit.serviceConfig.ExecStart = [
      ""
      "-${pkgs.plymouth}/bin/plymouth quit --retain-splash"
    ];
    clear-console-text = {
      description = "Blank tty1 so VT hand-offs never show old boot text";
      wantedBy = [ "greetd.service" ];
      before = [ "greetd.service" ];
      after = [ "plymouth-quit.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "clear-tty1" ''
          printf '\033[2J\033[3J\033[H' > /dev/tty1 || true
        '';
      };
    };
    keyd-layer-publisher = {
      description = "Publish keyd layer state for the status bar";
      after = [ "keyd.service" ];
      bindsTo = [ "keyd.service" ];
      wantedBy = [ "multi-user.target" "keyd.service" ];
      serviceConfig = {
        Restart = "always";
        RestartSec = 1;
        ExecStart = pkgs.writeShellScript "keyd-layer-publish" ''
          set -u
          out="''${KEYD_LAYER_FILE:-/run/keyd-layers}"
          umask 022
          : > "$out"

          declare -A count=()
          order=""

          ${pkgs.keyd}/bin/keyd listen | while IFS= read -r line; do
            case "$line" in
              /*) continue ;;
              +*) layer="''${line#+}" ;;
              -*) layer="''${line#-}" ;;
              *) continue ;;
            esac

            case " shift control alt altgr meta " in
              *" $layer "*) continue ;;
            esac

            n=''${count[$layer]:-0}
            case "$line" in
              +*) n=$((n + 1)) ;;
              -*) n=$((n > 0 ? n - 1 : 0)) ;;
            esac
            count[$layer]=$n

            case " $order " in
              *" $layer "*) ;;
              *) order="''${order:+$order }$layer" ;;
            esac

            active=""
            for l in $order; do
              [ "''${count[$l]}" -gt 0 ] && active="''${active:+$active }$l"
            done
            order="$active"

            printf '%s\n' "$active" > "$out.tmp" && mv -f "$out.tmp" "$out"
          done
        '';
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f /run/keyd-layers";
      };
    };
  };

  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit authentication agent";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
    };
  };

  powerManagement.powertop.enable = false;
  powerManagement.powerDownCommands = ''
    ${pkgs.writeShellScript "power-down-wakeup" ''
      for d in /sys/bus/usb/devices/*; do
        case "$(cat "$d/idVendor" 2>/dev/null):$(cat "$d/idProduct" 2>/dev/null)" in
          8087:0aaa|1d6b:0002|1d6b:0003|3554:fc03|32c2:0018)
            echo enabled > "$d/power/wakeup" ;;
        esac
      done
    ''}
  '';

  fonts = {
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      nerd-fonts.fira-code
      nerd-fonts.iosevka-term
      nerd-fonts.iosevka-term-slab
      nerd-fonts.shure-tech-mono
      gohufont
    ];
    fontconfig.enable = true;
  };

  fileSystems."/home/suraj/D:" = {
    device = "/dev/disk/by-uuid/582d78bd-435f-4bca-8c4b-4bee046b5725";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  users.users.suraj = {
    isNormalUser = true;
    description = "suraj";
    extraGroups = [
      "networkmanager"
      "wheel"
      "audio"
      "input"
      "docker"
      "i2c"
    ];
  };

  networking.networkmanager.enable = true;
  networking.firewall.allowedUDPPortRanges = [ { from = 9303; to = 9310; } ];

  xdg = {
    terminal-exec = {
      enable = true;
      settings.default = [ "foot.desktop" ];
    };
    portal.enable = true;
  };

  system.stateVersion = "25.05";
}
