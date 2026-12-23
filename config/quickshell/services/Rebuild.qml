pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// A NixOS rebuild, live, for the dynamic island.
//
// scripts/rebuild.sh (the `rebuild` command) runs nixos-rebuild with Nix's
// machine-readable log and writes it to $XDG_RUNTIME_DIR; this follows that
// file and works out the phase, the build and download counts, what is
// being built right now, and how it ended. A plain `nixos-rebuild` run in a
// terminal is noticed too, from its process, though without the detail.
Singleton {
	id: root

	readonly property string logPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/quickshell-rebuild.json"
	readonly property string scripts: Quickshell.shellDir + "/scripts"

	// ---- state ----
	property bool running: false       // a `rebuild` run in progress
	property bool untracked: false     // a bare nixos-rebuild, seen by its process
	readonly property bool active: root.running || root.untracked

	property string action: "switch"
	property string phase: ""          // Evaluating, Building, Fetching, Activating, Bootloader
	property real startedAt: 0         // ms

	property int buildsDone: 0
	property int buildsExpected: 0
	property int fetchDone: 0
	property int fetchExpected: 0

	// What is being built or fetched right now, newest first.
	property string current: ""
	property string lastError: ""

	readonly property int stepsDone: root.buildsDone + root.fetchDone
	readonly property int stepsExpected: root.buildsExpected + root.fetchExpected

	// 0..1, or -1 while there is nothing to count yet (evaluating).
	readonly property real progress: !root.running ? -1
		: root.phase === "Activating" || root.phase === "Bootloader" ? 1
		: root.stepsExpected > 0 ? Math.min(1, root.stepsDone / root.stepsExpected) : -1

	// Ticks once a second while active, for the elapsed time and estimate.
	property real now: Date.now()

	Timer {
		interval: 1000
		repeat: true
		running: root.active
		onTriggered: root.now = Date.now()
	}

	readonly property real elapsed: root.startedAt > 0 ? Math.max(0, root.now - root.startedAt) : 0

	// A rough time left, once enough is done to judge by.
	readonly property real remaining: root.progress > 0.08 && root.progress < 1
		? root.elapsed * (1 - root.progress) / root.progress : -1

	// Short form of a time: 45s, 3m 12s, 1h 4m.
	function span(ms: real): string {
		const s = Math.round(ms / 1000);
		if (s < 60) return s + "s";
		if (s < 3600) return Math.floor(s / 60) + "m " + (s % 60) + "s";
		return Math.floor(s / 3600) + "h " + Math.floor(s / 60) % 60 + "m";
	}

	// The headline: "Building 12 / 48", "Evaluating", ...
	readonly property string headline: {
		if (!root.running) return "Rebuilding";
		if (root.phase === "Building" || root.phase === "Fetching") {
			if (root.stepsExpected > 0)
				return root.phase + "  " + root.stepsDone + " / " + root.stepsExpected;
		}
		return root.phase || "Starting";
	}

	// Ended: ok, the generation now current, how long it took, and why not.
	signal finished(bool ok, int generation, real took, string error)

	// ---- the log ----
	property var names: ({})            // activity id -> short name
	property var live: []               // ids of builds / fetches in progress
	readonly property real bootedAt: Date.now()

	function reset(action: string, at: real) {
		root.action = action;
		root.phase = "Evaluating";
		root.startedAt = at;
		root.buildsDone = 0;
		root.buildsExpected = 0;
		root.fetchDone = 0;
		root.fetchExpected = 0;
		root.current = "";
		root.lastError = "";
		root.names = {};
		root.live = [];
		root.now = Date.now();
	}

	function short(path: string): string {
		return path.replace(/^\/nix\/store\/[a-z0-9]{32}-/, "").replace(/\.drv$/, "");
	}

	function strip(text: string): string {
		return text.replace(/\x1b\[[0-9;]*[A-Za-z]/g, "").trim();
	}

	function newest() {
		const ids = root.live;
		root.current = ids.length ? (root.names[ids[ids.length - 1]] ?? "") : "";
	}

	function read(line: string) {
		if (line.startsWith("@qs start ")) {
			const p = line.split(" ");
			root.reset(p[3] ?? "switch", parseInt(p[2]) * 1000);
			root.running = true;
			return;
		}

		if (line.startsWith("@qs end ")) {
			const p = line.split(" ");
			const code = parseInt(p[2]);
			const at = parseInt(p[3]) * 1000;
			const gen = parseInt(p[4]) || 0;
			const wasRunning = root.running;
			root.running = false;
			// An old run replayed from the file when the shell starts: no news.
			if (wasRunning && at >= root.bootedAt - 5000)
				root.finished(code === 0, gen, at - root.startedAt, root.lastError);
			return;
		}

		if (!root.running) return;

		if (!line.startsWith("@nix ")) {
			// nixos-rebuild's own words mark the later phases.
			const l = line.toLowerCase();
			if (l.includes("activating the configuration")) root.phase = "Activating";
			else if (l.includes("bootloader") || l.includes("updating grub") || l.includes("systemd-boot")) {
				if (root.phase !== "Activating") root.phase = "Bootloader";
			}
			return;
		}

		// Build output lines are most of the log and say nothing about
		// progress; skip them before parsing.
		if (line.includes('"type":101,') && line.includes('"action":"result"')) return;

		let e;
		try { e = JSON.parse(line.slice(5)); } catch (err) { return; }

		switch (e.action) {
		case "start": {
			const f = e.fields ?? [];
			if (e.type === 105 && f.length) {          // a build
				root.names[e.id] = root.short(f[0]);
				root.live = [...root.live, e.id];
				root.phase = "Building";
				root.newest();
			} else if (e.type === 108 && f.length) {   // a download from the cache
				root.names[e.id] = root.short(f[0]);
				root.live = [...root.live, e.id];
				if (root.phase === "Evaluating") root.phase = "Fetching";
				root.newest();
			} else if (e.type === 104) {
				root.names[e.id] = "#builds";
			} else if (e.type === 103) {
				root.names[e.id] = "#copies";
			}
			break;
		}
		case "stop": {
			const i = root.live.indexOf(e.id);
			if (i !== -1) {
				root.live = root.live.filter(x => x !== e.id);
				root.newest();
			}
			break;
		}
		case "result": {
			const f = e.fields ?? [];
			if (e.type === 105) {                     // progress: done, expected, running, failed
				const tag = root.names[e.id];
				if (tag === "#builds") {
					root.buildsDone = f[0] ?? 0;
					root.buildsExpected = Math.max(root.buildsExpected, f[1] ?? 0);
				} else if (tag === "#copies") {
					root.fetchDone = f[0] ?? 0;
					root.fetchExpected = Math.max(root.fetchExpected, f[1] ?? 0);
				}
			} else if (e.type === 106) {              // expected: activity type, count
				if (f[0] === 105) root.buildsExpected = Math.max(root.buildsExpected, f[1] ?? 0);
				else if (f[0] === 108) root.fetchExpected = Math.max(root.fetchExpected, f[1] ?? 0);
			}
			break;
		}
		case "msg":
			if ((e.level ?? 9) === 0 && e.msg) {
				const first = root.strip(e.msg).split("\n").find(s => s.trim() !== "") ?? "";
				if (!root.lastError) root.lastError = first.replace(/^error:\s*/, "");
			}
			break;
		}
	}

	// Follows the log for as long as the shell runs; tail waits quietly
	// while there is nothing new.
	Process {
		running: true
		command: ["sh", "-c", 'touch "$1"; exec tail -n +1 -F "$1" 2>/dev/null', "sh", root.logPath]
		stdout: SplitParser {
			onRead: line => root.read(line)
		}
	}

	// A nixos-rebuild started some other way: no detail, but still shown.
	Process {
		id: probe
		// Anchored to the program itself: a terminal or an editor with the
		// words "nixos-rebuild" somewhere on its command line is not one.
		command: ["pgrep", "-f",
			"^([^ ]*/)?((sudo|bash|sh|python[0-9.]*) (-[^ ]+ )*)?([^ ]*/)?\\.?nixos-rebuild(-ng)?(-wrapped)?( |$)"]
		onExited: code => root.untracked = code === 0 && !root.running
	}

	Timer {
		interval: 3000
		repeat: true
		running: true
		onTriggered: if (!root.running) probe.running = true
	}

	onUntrackedChanged: if (root.untracked) root.startedAt = Date.now()
	// A tracked run takes over from a guess made from the process list.
	onRunningChanged: if (root.running) root.untracked = false

	// The whole log, readable, in a terminal.
	function openLog() {
		Quickshell.execDetached({ command: ["foot", "--app-id=nix-status", "sh", "-c",
			'python3 "$1/rebuild-pretty.py" < "$2" | less -R +G', "sh", root.scripts, root.logPath] });
	}

	// `rebuild`, in a terminal, from the island.
	function start() {
		Quickshell.execDetached({ command: ["foot", "--app-id=nix-status", "sh", "-c",
			'"$1/rebuild.sh"; echo; printf "Done, press Enter to close"; read _', "sh", root.scripts] });
	}

	IpcHandler {
		target: "rebuild"

		function start(): void { root.start(); }
		function log(): void { root.openLog(); }
		function status(): string {
			return root.active ? root.headline + " " + root.stepsDone + "/" + root.stepsExpected : "idle";
		}
	}
}
