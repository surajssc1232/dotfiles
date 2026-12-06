# keyd: caps lock is Esc on tap and a vim-style nav layer on hold. The layer
# publisher writes the active layers to /run/keyd-layers for the quickshell bar.
{ pkgs, ... }:

{
  services = {
    input-remapper.enable = true;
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

  systemd.services = {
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
}
