# play: run any Windows game or installer, with the runtimes it expects
# already there. Double-clicking an .exe comes here (see gaming.nix).
#
#   play Game.exe [args]    run it, setting the runtimes up first if needed
#   play setup              install the runtimes now, or retry failed ones
#   play update             fetch the newest GE-Proton
#   play winecfg            Wine's settings, for the same prefix
#
# Everything shares one prefix, so an installer and the game it installed see
# each other. PLAY_PREFIX=~/Games/other keeps one game to itself.

prefix="${PLAY_PREFIX:-$HOME/Games/play}"
logs="${XDG_CACHE_HOME:-$HOME/.cache}/play"
done_list="$prefix/.play-runtimes"

# What games ask for: Visual C++ of every age, the DirectX helper libraries,
# old audio and input, PhysX, OpenAL and .NET. Direct3D itself is Proton's, and
# so is the rest of Visual C++ 2008, which its own installer cannot replace.
runtimes=(
  vcrun2022 vcrun2013 vcrun2012 vcrun2010 mfc90 vcrun2005
  d3dx9 d3dx10 d3dx11_42 d3dx11_43 d3dcompiler_42 d3dcompiler_43 d3dcompiler_47
  xact xact_x64 xinput physx openal dotnetdesktop8
)

say() { notify-send -a Games "$@" 2>/dev/null || true; }

mkdir -p "$prefix" "$logs"
export WINEPREFIX="$prefix" GAMEID="${GAMEID:-umu-default}"

# The newest GE-Proton already here; umu downloads one if there is none.
if [ -z "${PROTONPATH:-}" ]; then
  PROTONPATH=$(find "$HOME/.local/share/Steam/compatibilitytools.d" -maxdepth 1 -name 'GE-Proton*' 2>/dev/null \
    | sort -V | tail -n 1)
  export PROTONPATH="${PROTONPATH:-GE-Proton}"
fi

missing() {
  touch "$done_list"
  for r in "${runtimes[@]}"; do
    grep -qx "$r" "$done_list" || echo "$r"
  done
}

setup() {
  # Two games started at once must not both install.
  exec 9> "$prefix/.play-lock"
  flock 9
  mapfile -t todo < <(missing)
  [ ${#todo[@]} -eq 0 ] && { exec 9>&-; return 0; }

  say "Getting games ready" "Installing ${#todo[@]} runtimes. This happens once and takes a few minutes."
  failed=()
  for r in "${todo[@]}"; do
    echo "==> $r"
    # One at a time, so one that fails does not take the rest with it.
    if umu-run winetricks "$r" > "$logs/setup-$r.log" 2>&1 9>&-; then
      echo "$r" >> "$done_list"
    else
      echo "    failed, see $logs/setup-$r.log"
      failed+=("$r")
    fi
  done
  exec 9>&-
  if [ ${#failed[@]} -eq 0 ]; then
    say "Games are ready" "All runtimes are installed."
  else
    say "Some runtimes did not install" "${failed[*]}. Try again with: play setup"
  fi
}

case "${1:-}" in
  "" | -h | --help)
    echo "usage: play Game.exe [args] | setup | update | winecfg"
    exit 0 ;;
  setup)
    setup
    left=$(missing)
    [ -z "$left" ] || { echo "Not installed: $(echo "$left" | tr '\n' ' ')"; exit 1; }
    exit 0 ;;
  update)
    PROTONPATH=GE-Proton exec umu-run wineboot -u ;;
  winecfg)
    exec umu-run winecfg ;;
esac

[ -f "$1" ] || { say "Cannot run that" "$1 is not a file"; echo "play: $1: no such file" >&2; exit 1; }
file=$(realpath -- "$1")
shift
name=$(basename "$file")

# Only the first time: later failures are for "play setup", not every launch.
[ -s "$done_list" ] || setup

log="$logs/$name.log"
# Games look for their files next to themselves.
dir=$(dirname "$file")
cd "$dir"
# Folders outside home (another drive, /mnt) are not visible to Proton unless
# shared. The list is split on colons, so a path with one cannot be on it;
# "~/D:" is under home and needs no help.
case "$dir" in
  *:*) ;;
  *) export PRESSURE_VESSEL_FILESYSTEMS_RW="$dir${PRESSURE_VESSEL_FILESYSTEMS_RW:+:$PRESSURE_VESSEL_FILESYSTEMS_RW}" ;;
esac
# Quiet, except about libraries that could not be found.
export WINEDEBUG="${WINEDEBUG:--all,err+module}"

# GameMode for as long as this runs. Asked for from outside: gamemoderun
# preloads a library that crashes Proton's container.
if command -v gamemoded > /dev/null; then
  gamemoded -r > /dev/null 2>&1 &
  trap 'kill %1 2>/dev/null || true' EXIT
fi

code=0
case "${name,,}" in
  *.msi) umu-run msiexec /i "$name" "$@" > "$log" 2>&1 || code=$? ;;
  *.bat | *.cmd) umu-run cmd /c "$name" "$@" > "$log" 2>&1 || code=$? ;;
  *) umu-run "$file" "$@" > "$log" 2>&1 || code=$? ;;
esac

# Say which one, instead of a window that never appears.
lost=$(grep -aoP 'Library \K[^ ]+(?= \(which is needed by)' "$log" | sort -uf | head -n 4 | paste -sd ' ' || true)
if [ "$code" -ne 0 ] && [ -n "$lost" ]; then
  say -u critical "$name is missing a file" "$lost. If it came with the game, check the game's files; otherwise see $log"
fi
if grep -aq "bwrap: Can't chdir" "$log"; then
  say -u critical "Cannot run $name from there" "Proton cannot see $dir. Move the game somewhere under your home folder."
fi
exit "$code"
