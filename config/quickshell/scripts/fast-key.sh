#!/bin/sh
# Toggles a panel (launcher or clipboard) through the shell's key pipe, which
# is far quicker than starting `qs`. See services/FastKeys.qml.
pipe="$XDG_RUNTIME_DIR/quickshell-keys"
if [ -p "$pipe" ]; then
	echo "$1" 1<>"$pipe"
else
	exec qs ipc call "$1" toggle
fi
