pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Keybinds without the wait. `qs ipc call` starts a whole Qt program to say
// one word, some 30 ms before the shell even hears of the key; a line written
// to this pipe arrives in a couple. See scripts/fast-key.sh, which writes to
// it and falls back to the ipc call when it is not there.
Singleton {
	id: root

	readonly property string path: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-keys"

	// Only here so something builds the singleton at startup.
	function start(): void {}

	Process {
		running: true
		// Made afresh each time, so a reader left over from an earlier shell is
		// holding a different pipe and cannot swallow a key. Opened both ways:
		// it then never sees end-of-file between one key and the next.
		command: ["sh", "-c", 'rm -f "$1"; mkfifo -m 600 "$1" && exec cat <>"$1"', "sh", root.path]
		stdout: SplitParser {
			onRead: line => {
				if (line === "launcher") Launcher.toggle();
				else if (line === "clipboard") Clipboard.toggle();
			}
		}
	}
}
