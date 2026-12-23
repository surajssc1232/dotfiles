pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Your own running processes, for the launcher's # mode. Read only while that
// mode is up. Other users' are left out: they could not be ended from here.
Singleton {
	id: root

	property bool active: false
	onActiveChanged: if (root.active) root.refresh()

	// [{ pid, name, args, cpu, kb }], biggest first.
	property var list: []

	// Ending one of these ends the session, which is not what picking a row
	// out of a list should be able to do.
	readonly property var vital: /^(niri|\.?quickshell|systemd|\(sd-pam|dbus)/

	function refresh() {
		scanner.running = true;
	}

	function end(pid: int, force: bool) {
		killer.command = ["kill", force ? "-KILL" : "-TERM", String(pid)];
		killer.running = true;
	}

	Process {
		id: scanner

		command: ["sh", "-c", "ps -u \"$(id -u)\" -o pid=,pcpu=,rss=,comm:20=,args= --sort=-rss"]

		stdout: StdioCollector {
			onStreamFinished: {
				const out = [];
				for (const line of this.text.split("\n")) {
					const m = line.trim().match(/^(\d+)\s+([\d.]+)\s+(\d+) (.{20}) (.*)$/);
					if (!m) continue;
					const comm = m[4].trim();
					if (root.vital.test(comm) || comm === "ps") continue;
					out.push({ pid: parseInt(m[1]), cpu: parseFloat(m[2]), kb: parseInt(m[3]), 
						// NixOS wrappers run as ".name-wrapped", cut to 15 letters.
						name: comm.replace(/^\.(.+?)(-w[a-z]*)?$/, "$1"), 
						// The program and its first two words, without folders:
						// enough to tell scripts apart. Not the whole line,
						// which matches things that only mention a name.
						args: m[5].trim().split(/\s+/).slice(0, 3)
							.map(w => w.slice(w.lastIndexOf("/") + 1)).join(" ").slice(0, 60) });
				}
				root.list = out;
			}
		}
	}

	Process {
		id: killer
		onExited: again.restart()
	}

	// A moment for it to go before looking again.
	Timer {
		id: again
		interval: 400
		onTriggered: root.refresh()
	}

	Timer {
		interval: 3000
		repeat: true
		running: root.active
		onTriggered: root.refresh()
	}
}
