pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Live audio levels, for the visualizer ring around the island's album
// cover. Runs cava on what is playing (PipeWire) while a player is open,
// and not at all otherwise.
//
// cava comes from the system packages; until those are rebuilt with it,
// nix-shell fetches it.
Singleton {
	id: root

	// How many bands; the ring mirrors them, so it shows twice as many bars.
	readonly property int bands: 18

	// 0..1 per band, low to high frequencies.
	property var levels: []

	// Once per reading, changed or not: what moves with the music (the turning
	// cover) steps on this, so all of it is drawn in the same frames.
	signal frame()
	property string lastLine: ""

	// The low end, for a pulse on the beat.
	readonly property real bass: {
		const l = root.levels;
		if (!l.length) return 0;
		return (l[0] + l[1] + l[2]) / 3;
	}

	// Kept running while a player is open, paused or not, so the ring is
	// already live the moment music starts (cava takes a second to start).
	// Paused, it just reads silence.
	readonly property bool active: !!Island.player

	onActiveChanged: if (!root.active) root.levels = []

	readonly property string config: [
		"[general]",
		"framerate = 60",
		"bars = " + root.bands,
		"autosens = 1",
		"[input]",
		"method = pipewire",
		"source = auto",
		"[output]",
		"method = raw",
		"raw_target = /dev/stdout",
		"data_format = ascii",
		"ascii_max_range = 100",
		"bar_delimiter = 59",
		"frame_delimiter = 10",
		"[smoothing]",
		"noise_reduction = 60",
		"monstercat = 1"
	].join("\n")

	Process {
		id: cava

		running: root.active
		command: ["sh", "-c",
			'dir="${XDG_RUNTIME_DIR:-/tmp}"; conf="$dir/quickshell-cava.conf"; printf "%s\\n" "$1" > "$conf"; '
			// Installed: use it. Not yet: ask nix-shell where it is once and
			// remember that, rather than waiting on nix every time.
			+ 'if command -v cava >/dev/null; then exec cava -p "$conf"; fi; '
			+ 'bin=$(cat "$dir/quickshell-cava.path" 2>/dev/null); '
			+ 'if [ ! -x "$bin" ]; then bin=$(nix-shell -p cava --run "command -v cava") && printf "%s" "$bin" > "$dir/quickshell-cava.path"; fi; '
			+ 'exec "$bin" -p "$conf"',
			"sh", root.config]

		stdout: SplitParser {
			onRead: line => {
				root.frame();
				// Silence, mostly: nothing to redraw.
				if (line === root.lastLine && root.levels.length) return;
				root.lastLine = line;
				const parts = line.split(";");
				const out = [];
				for (let i = 0; i < root.bands; i++) out.push((parseInt(parts[i]) || 0) / 100);
				root.levels = out;
			}
		}
	}
}
