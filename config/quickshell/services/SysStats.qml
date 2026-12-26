pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Rolling CPU, memory, network history and power draw for the desktop graphs.
// One sample a second, the last `length` kept. Started with the shell (see
// shell.qml), so the graphs already have a past when they are first opened.
Singleton {
	id: root

	readonly property int length: 60

	property alias cpu: kept.cpu      // percent
	property alias mem: kept.mem      // percent
	property alias down: kept.down    // bytes/s
	property alias up: kept.up        // bytes/s
	property real watts: -1   // CPU package draw (RAPL); -1 = unreadable

	// Carried over when the shell reloads, so the graphs do not start over.
	// list<real>, not var: a JS array belongs to the engine being thrown away.
	PersistentProperties {
		id: kept

		reloadableId: "sysStats"
		property list<real> cpu: []
		property list<real> mem: []
		property list<real> down: []
		property list<real> up: []
	}

	// Only here so something builds the singleton at startup.
	function start(): void {}

	property real lastIdle: 0
	property real lastTotal: 0
	property real lastRx: -1
	property real lastTx: -1
	property real lastEnergy: -1

	// One new array per sample (not concat + slice): this runs every second
	// forever, so it is most of the shell's garbage.
	function push(list, value) {
		const next = list.slice(Math.max(0, list.length + 1 - root.length));
		next.push(value);
		return next;
	}

	function human(bytes: real): string {
		const units = ["B", "K", "M", "G"];
		let i = 0;
		while (bytes >= 1024 && i < units.length - 1) { bytes /= 1024; i++; }
		return (bytes < 10 && i > 0 ? bytes.toFixed(1) : Math.round(bytes)) + units[i];
	}

	Timer {
		interval: 1000
		running: true
		repeat: true
		triggeredOnStart: true
		onTriggered: root.sample()
	}

	// Read directly rather than through a shell: this runs every second for as
	// long as the shell does, and starting processes would be most of its cost.
	FileView { id: statFile; path: "/proc/stat"; blockAllReads: true; printErrors: false }
	FileView { id: memFile; path: "/proc/meminfo"; blockAllReads: true; printErrors: false }
	FileView { id: netFile; path: "/proc/net/dev"; blockAllReads: true; printErrors: false }
	FileView { id: energyFile; path: "/sys/class/powercap/intel-rapl:0/energy_uj"; blockAllReads: true; printErrors: false }

	// Null for a moment while the shell is being torn down for a reload.
	function read(file: FileView): string {
		if (!file) return "";
		file.reload();
		return file.text();
	}

	function sample(): void {
		const top = (file, n) => root.read(file).split("\n").slice(0, n);
		root.parse([
			...top(statFile, 1), ...top(memFile, 3),
			...root.read(netFile).trim().split("\n").slice(2),
			"E " + root.read(energyFile).trim()
		].join("\n"));
	}

	function parse(out: string) {
		const lines = out.trim().split("\n");
		if (lines.length < 4) return;

		const cols = lines[0].split(/\s+/).slice(1).map(Number);
		const idle = cols[3] + (cols[4] ?? 0);
		const total = cols.reduce((a, b) => a + b, 0);
		if (root.lastTotal > 0 && total > root.lastTotal)
			root.cpu = root.push(root.cpu,
				Math.round((1 - (idle - root.lastIdle) / (total - root.lastTotal)) * 100));
		root.lastIdle = idle;
		root.lastTotal = total;

		const num = l => Number(l.split(/\s+/)[1]);
		const memTotal = num(lines[1]);
		if (memTotal > 0) root.mem = root.push(root.mem, Math.round((1 - num(lines[3]) / memTotal) * 100));

		// Every interface but loopback and virtual bridges.
		let rx = 0, tx = 0;
		for (const l of lines.slice(4)) {
			const [name, rest] = l.split(":");
			const iface = (name ?? "").trim();
			if (!rest || iface === "lo" || /^(veth|docker|br-|virbr)/.test(iface)) continue;
			const f = rest.trim().split(/\s+/).map(Number);
			rx += f[0];
			tx += f[8];
		}
		if (root.lastRx >= 0) {
			root.down = root.push(root.down, Math.max(0, rx - root.lastRx));
			root.up = root.push(root.up, Math.max(0, tx - root.lastTx));
		}
		root.lastRx = rx;
		root.lastTx = tx;

		// CPU package energy in microjoules; the delta over one second is
		// watts. (psys would be whole-platform, but on this laptop it reads
		// below the package, so it is not trustworthy.)
		// The counter wraps, so a backwards step just skips a sample.
		const e = Number((lines.find(l => l.startsWith("E ")) ?? "").slice(2).trim() || NaN);
		if (isNaN(e)) root.watts = -1;
		else if (root.lastEnergy >= 0 && e >= root.lastEnergy) root.watts = (e - root.lastEnergy) / 1e6;
		root.lastEnergy = isNaN(e) ? -1 : e;
	}
}

