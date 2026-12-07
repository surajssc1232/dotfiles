#!/usr/bin/env bash
# Invisible Spotify player: Spotify's Web Playback SDK on a blank local page in
# a windowless, trimmed-down Helium. It shows up in Spotify as "Quickshell",
# starts on demand from the widget and quits itself after 10 idle minutes.
#   start | stop | status
DIR="$(cd "$(dirname "$0")" && pwd)"
P="$HOME/.local/state/quickshell/spotify-player"
PORT=8899
PID="$HOME/.local/state/quickshell/spotify-player.pid"
kill_server() { [ -f "$PID" ] && kill "$(cat "$PID")" 2>/dev/null; rm -f "$PID"; }
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36"
mkdir -p "$P"
# The DRM module Spotify needs; copy it from the main Helium profile.
[ -d "$P/WidevineCdm" ] || cp -r "$HOME/.config/net.imput.helium/WidevineCdm" "$P/" 2>/dev/null

running() { pgrep -f -- "--user-data-dir=$P" >/dev/null; }

case "$1" in
start)
    running && { echo running; exit 0; }
    kill_server
    setsid -f python3 -I "$DIR/spotify-api.py" serve >/dev/null 2>&1
    for _ in $(seq 20); do (exec 3<>/dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.1; done
    # Trimmed for RAM: no extensions, no GPU, one renderer, small JS heap.
    setsid -f helium --headless=new --user-data-dir="$P" --user-agent="$UA" \
        --autoplay-policy=no-user-gesture-required --disable-background-media-suspend \
        --disable-extensions --disable-component-extensions-with-background-pages \
        --disable-gpu --disable-software-rasterizer --renderer-process-limit=1 --process-per-site \
        --disable-site-isolation-trials --disable-features=site-per-process,IsolateOrigins,Translate,OptimizationHints,MediaRouter,BackForwardCache \
        --disable-background-networking --disable-sync --no-first-run \
        --js-flags="--max-old-space-size=96" --window-size=200,200 \
        "http://127.0.0.1:$PORT/" >/dev/null 2>&1
    echo started ;;
stop)
    pkill -f -- "--user-data-dir=$P"
    kill_server
    echo stopped ;;
status)
    running && echo running || echo stopped ;;
*)
    echo "usage: $0 start|stop|status" >&2; exit 2 ;;
esac
