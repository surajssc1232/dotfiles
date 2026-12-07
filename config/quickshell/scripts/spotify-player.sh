#!/usr/bin/env bash
# Invisible Spotify player: the Spotify web player running in a headless
# Helium with its own profile, so music plays without opening a browser.
#   start  - launch it in the background (no window) if it isn't running
#   login  - open a small window once to sign in to Spotify in this profile
#   stop   - quit it
#   status - "running" or "stopped"
P="$HOME/.local/state/quickshell/spotify-player"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36"
mkdir -p "$P"
# The DRM module Spotify needs; copy it from the main Helium profile.
[ -d "$P/WidevineCdm" ] || cp -r "$HOME/.config/net.imput.helium/WidevineCdm" "$P/" 2>/dev/null

running() { pgrep -f -- "--user-data-dir=$P" >/dev/null; }

case "$1" in
start)
    running && { echo running; exit 0; }
    setsid -f helium --headless=new --user-data-dir="$P" --user-agent="$UA" \
        --autoplay-policy=no-user-gesture-required --disable-background-media-suspend \
        "https://open.spotify.com/" >/dev/null 2>&1
    echo started ;;
login)
    running && pkill -f -- "--user-data-dir=$P --headless"
    setsid -f helium --user-data-dir="$P" --user-agent="$UA" \
        --app="https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F" >/dev/null 2>&1
    echo login ;;
stop)
    pkill -f -- "--user-data-dir=$P" && echo stopped ;;
status)
    running && echo running || echo stopped ;;
*)
    echo "usage: $0 start|login|stop|status" >&2; exit 2 ;;
esac
