#!/usr/bin/env bash
# nixos-rebuild, with the dynamic island watching.
#
#   rebuild                 switch to ~/dotfiles (or $NIXOS_FLAKE)
#   rebuild boot|test|...   another nixos-rebuild action
#   rebuild switch --upgrade   anything after the action goes to nixos-rebuild
#
# Nix's machine-readable log (--log-format internal-json) is written to
# $XDG_RUNTIME_DIR/quickshell-rebuild.json, which services/Rebuild.qml
# follows for live progress. The terminal gets a readable version of it.
set -o pipefail

here="$(dirname "$(readlink -f "$0")")"
dir="${XDG_RUNTIME_DIR:-/tmp}"
log="$dir/quickshell-rebuild.json"
action="${1:-switch}"
[ $# -gt 0 ] && shift
flake="${NIXOS_FLAKE:-$HOME/dotfiles}"

# The password first, so the island does not sit on "Evaluating" while
# sudo waits for it.
sudo -v || exit 1

printf '@qs start %s %s\n' "$(date +%s)" "$action" > "$log"

# However this ends (Ctrl-C and a closed terminal included) the log has to say
# so, or the island shows a rebuild running for ever.
finish() {
	code=$?
	gen=$(readlink /nix/var/nix/profiles/system | tr -cd '0-9')
	printf '@qs end %s %s %s\n' "$code" "$(date +%s)" "$gen" >> "$log"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 129' HUP
trap 'exit 143' TERM

sudo nixos-rebuild "$action" --flake "$flake" --log-format internal-json -v "$@" 2>&1 \
	| tee -a "$log" | python3 -u "$here/rebuild-pretty.py"
exit "${PIPESTATUS[0]}"
