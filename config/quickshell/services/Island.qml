pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import Quickshell.Services.Notifications
import qs
import qs.services

// State behind the dynamic island at the bottom of the screen
// (modules/DynamicIsland.qml): the short-lived "flashes" it announces, the
// countdown timer and stopwatch that live in it, and the player it follows.
//
// Kept apart from the module because there is one island per monitor but
// only one timer, and every copy has to agree on what it is showing.
Singleton {
	id: root

	// ---- open / closed ----
	// Shared by every monitor's island: opening it on one opens it on each,
	// which is what you expect from a single "thing" with one keybind.
	property bool expanded: false
	property string page: "home"

	readonly property var pages: ["home", "controls", "timer", "system"]

	function toggle() {
		if (!root.expanded) root.page = "home";
		root.expanded = !root.expanded;
	}

	function open(page: string) {
		if (root.pages.indexOf(page) !== -1) root.page = page;
		root.expanded = true;
	}

	// ---- media ----
	// The player that is playing, else one paused on something — the same
	// pick as the bar's media pill, so the two never disagree.
	readonly property var player: {
		const all = Mpris.players.values;
		return all.find(p => p.isPlaying)
			?? all.find(p => p.playbackState === MprisPlaybackState.Paused && p.trackTitle !== "")
			?? null;
	}

	// MPRIS only reports position when asked; poll it while something plays
	// so progress bars move.
	Timer {
		interval: 1000
		repeat: true
		running: root.player?.isPlaying ?? false
		onTriggered: root.player?.positionChanged()
	}

	// ---- flashes ----
	// One short announcement at a time: { kind, icon, title, detail, tint }.
	// `sticky` ones (a finished timer) stay until clicked.
	property var flash: null
	property bool flashSticky: false

	function announce(kind: string, icon: string, title: string, detail: string, ms: int) {
		root.flash = ({ kind: kind, icon: icon, title: title, detail: detail });
		root.flashSticky = ms <= 0;
		flashTimer.stop();
		if (ms > 0) {
			flashTimer.interval = ms;
			flashTimer.start();
		}
	}

	function dismissFlash() {
		flashTimer.stop();
		root.flash = null;
		root.flashSticky = false;
	}

	Timer {
		id: flashTimer
		onTriggered: root.flash = null
	}

	// New notifications. Notifs.popups is newest first; anything not seen
	// before at its head is new. DND already keeps it out of popups.
	property real lastNotifAt: 0

	Connections {
		target: Notifs
		function onPopupsChanged() {
			const head = Notifs.popups[0] ?? null;
			// Popups also change when one times out, leaving an older one at
			// the head; only something that arrived after the last announced
			// one counts.
			const at = head ? Notifs.timeOf(head) : 0;
			if (!head || at <= root.lastNotifAt) return;
			root.lastNotifAt = at;

			// The island is where notifications show now (the corner toasts
			// are off while it is on). Critical ones wait to be clicked;
			// the rest stay as long as their sender asked, within reason.
			const critical = head.urgency === NotificationUrgency.Critical;
			const asked = head.expireTimeout > 0 ? head.expireTimeout : 0;
			root.announce("notification", "", head.summary || head.appName || "Notification",
				head.summary ? Notifs.plain(head.body ?? "").replace(/\s+/g, " ") : "",
				critical ? 0 : Math.max(4500, Math.min(asked, 10000)));

			// Off the toast list straight away: nothing else draws it, and
			// the history keeps it for the notification centre.
			Notifs.hidePopup(head);
			// Picture for the flash: the notification's own image, else its
			// app's icon.
			let image = head.image ?? "";
			if (image.startsWith("image://icon/")) {
				const name = image.substring(13);
				image = name.startsWith("/") ? Config.fileUrl(name)
					: name.startsWith("file://") ? name : Quickshell.iconPath(name, true);
			}
			if (!image && head.appIcon) image = Quickshell.iconPath(head.appIcon, true);
			root.flash = Object.assign({}, root.flash, { image: image, notification: head });
		}
	}

	// Plugged in / unplugged.
	readonly property var battery: UPower.displayDevice
	readonly property bool laptop: root.battery?.isLaptopBattery ?? false
	readonly property int batteryPercent: root.battery ? Math.round(root.battery.percentage * 100) : 0
	// Whether the charger is in, not the battery's own state: a full battery on
	// AC keeps flicking to "discharging" for a few seconds as it tops up.
	readonly property bool charging: root.laptop && !UPower.onBattery

	property bool chargingSeen: false
	property bool chargingReady: false

	onChargingChanged: chargingSettle.restart()

	// Announce only a state that has held, so a loose plug doesn't spam.
	Timer {
		id: chargingSettle
		interval: 1500
		onTriggered: root.announceCharging()
	}

	function announceCharging() {
		if (!root.laptop || !root.chargingReady || root.charging === root.chargingSeen) return;
		root.chargingSeen = root.charging;
		root.announce(root.charging ? "charging" : "battery", Config.icons.charging,
			root.charging ? "Charging" : "On battery", root.batteryPercent + "%", 2500);
	}

	// Bluetooth devices coming and going.
	property var btKnown: []

	Connections {
		target: Bt
		function onConnectedDevicesChanged() {
			const now = Bt.connectedDevices.map(d => d.address);
			if (root.chargingReady) {
				const fresh = Bt.connectedDevices.find(d => root.btKnown.indexOf(d.address) === -1);
				const gone = root.btKnown.find(a => now.indexOf(a) === -1);
				if (fresh) {
					const bat = fresh.batteryAvailable ? Math.round(fresh.battery * 100) + "% battery" : "Connected";
					root.announce("bluetooth", Bt.icon(fresh), Bt.label(fresh), bat, 3000);
				} else if (gone) {
					root.announce("bluetooth", Config.icons.bluetooth, "Disconnected", "", 2000);
				}
			}
			root.btKnown = now;
		}
	}

	// Track changes, only while the island is collapsed and not already busy:
	// the expanded card shows it anyway.
	property string lastTrack: ""

	Connections {
		target: root.player
		ignoreUnknownSignals: true
		function onTrackTitleChanged() { root.trackChanged(); }
	}

	function trackChanged() {
		const p = root.player;
		if (!p || !p.trackTitle) return;
		const key = p.trackTitle + "\u0001" + (p.trackArtist ?? "");
		if (key === root.lastTrack) return;
		const first = root.lastTrack === "";
		root.lastTrack = key;
		if (!first && root.chargingReady && !root.expanded && !root.flash)
			root.announce("track", Config.icons.music, p.trackTitle, p.trackArtist ?? "", 2500);
	}

	// Nothing is announced for the first moments after startup, when every
	// device and player "appears" at once.
	Timer {
		interval: 3000
		running: true
		onTriggered: {
			root.chargingSeen = root.charging;
			root.btKnown = Bt.connectedDevices.map(d => d.address);
			const p = root.player;
			if (p && p.trackTitle) root.lastTrack = p.trackTitle + "\u0001" + (p.trackArtist ?? "");
			root.chargingReady = true;
		}
	}

	// ---- countdown timer ----
	property int timerTotal: 0          // ms the current countdown was set to
	property real timerEnd: 0           // epoch ms it ends at, while running
	property int timerLeft: 0           // ms remaining, kept while paused
	property bool timerRunning: false
	readonly property bool timerActive: root.timerRunning || root.timerLeft > 0

	// Pomodoro: work and break alternate; the count is of finished work rounds.
	property bool pomodoro: false
	property bool pomodoroBreak: false
	property int pomodoroRounds: 0
	readonly property int pomodoroWork: 25 * 60000
	readonly property int pomodoroShort: 5 * 60000
	readonly property int pomodoroLong: 15 * 60000

	property real now: Date.now()

	function timerStart(ms: int) {
		if (ms <= 0) return;
		root.timerTotal = ms;
		root.timerLeft = ms;
		root.timerEnd = Date.now() + ms;
		root.timerRunning = true;
		root.now = Date.now();
	}

	function timerAdd(ms: int) {
		if (!root.timerActive) {
			root.pomodoro = false;
			root.timerStart(ms);
			return;
		}
		root.timerTotal += ms;
		root.timerLeft += ms;
		if (root.timerRunning) root.timerEnd += ms;
	}

	function timerToggle() {
		if (root.timerRunning) {
			root.timerLeft = Math.max(0, root.timerEnd - Date.now());
			root.timerRunning = false;
		} else if (root.timerLeft > 0) {
			root.now = Date.now();
			root.timerEnd = root.now + root.timerLeft;
			root.timerRunning = true;
		}
	}

	function timerReset() {
		root.timerRunning = false;
		root.timerLeft = 0;
		root.timerTotal = 0;
		root.pomodoro = false;
		root.pomodoroBreak = false;
		root.pomodoroRounds = 0;
		if (root.flash?.kind === "timer") root.dismissFlash();
	}

	function pomodoroStart() {
		root.pomodoro = true;
		root.pomodoroBreak = false;
		root.pomodoroRounds = 0;
		root.timerStart(root.pomodoroWork);
	}

	readonly property int timerRemaining: root.timerRunning
		? Math.max(0, root.timerEnd - root.now) : root.timerLeft
	readonly property real timerProgress: root.timerTotal > 0
		? 1 - root.timerRemaining / root.timerTotal : 0

	function timerDone() {
		root.timerRunning = false;
		root.timerLeft = 0;
		chime.running = true;

		if (root.pomodoro) {
			if (!root.pomodoroBreak) root.pomodoroRounds++;
			root.pomodoroBreak = !root.pomodoroBreak;
			const next = !root.pomodoroBreak ? root.pomodoroWork
				: root.pomodoroRounds % 4 === 0 ? root.pomodoroLong : root.pomodoroShort;
			root.announce("timer", Config.icons.timer,
				root.pomodoroBreak ? "Break time" : "Back to work",
				root.pomodoroBreak ? "Round " + root.pomodoroRounds + " done" : "", 4000);
			root.timerStart(next);
			return;
		}

		root.announce("timer", Config.icons.clockFace, "Time's up",
			root.format(root.timerTotal) + " timer", 0);
	}

	// ---- stopwatch ----
	property bool swRunning: false
	property real swStart: 0
	property int swAccum: 0
	property var laps: []
	readonly property int swElapsed: root.swAccum + (root.swRunning ? root.now - root.swStart : 0)
	readonly property bool swActive: root.swRunning || root.swAccum > 0

	function swToggle() {
		if (root.swRunning) {
			root.swAccum += Date.now() - root.swStart;
			root.swRunning = false;
		} else {
			root.swStart = Date.now();
			root.swRunning = true;
			root.now = Date.now();
		}
	}

	function swLap() {
		if (!root.swActive) return;
		root.laps = [root.swElapsed, ...root.laps].slice(0, 20);
	}

	function swReset() {
		root.swRunning = false;
		root.swAccum = 0;
		root.laps = [];
	}

	Timer {
		interval: 100
		repeat: true
		running: root.timerRunning || root.swRunning
		onTriggered: {
			root.now = Date.now();
			if (root.timerRunning && root.now >= root.timerEnd) root.timerDone();
		}
	}

	// m:ss, or h:mm:ss past an hour.
	function format(ms: real): string {
		const total = Math.ceil(Math.max(0, ms) / 1000);
		const h = Math.floor(total / 3600);
		const m = Math.floor(total / 60) % 60;
		const s = total % 60;
		const pad = n => n < 10 ? "0" + n : "" + n;
		return h > 0 ? h + ":" + pad(m) + ":" + pad(s) : m + ":" + pad(s);
	}

	// m:ss.d for the stopwatch.
	function formatPrecise(ms: real): string {
		const t = Math.max(0, ms);
		const tenth = Math.floor(t / 100) % 10;
		const total = Math.floor(t / 1000);
		const h = Math.floor(total / 3600);
		const m = Math.floor(total / 60) % 60;
		const s = total % 60;
		const pad = n => n < 10 ? "0" + n : "" + n;
		return (h > 0 ? h + ":" + pad(m) : "" + m) + ":" + pad(s) + "." + tenth;
	}

	function ring() { chime.running = true; }

	Process {
		id: chime
		command: ["pw-play", "/run/current-system/sw/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"]
	}

	// ---- NixOS rebuilds ----
	// How a rebuild ended. A failure stays until it is clicked (which opens
	// the log); a success says which generation is now running.
	Connections {
		target: Rebuild

		function onFinished(ok, generation, took, error) {
			if (ok) {
				root.announce("rebuilt", Config.distroIcon,
					Rebuild.action === "switch" || Rebuild.action === "test"
						? "Switched to generation " + generation : "Built generation " + generation,
					"nixos-rebuild " + Rebuild.action + " \u00b7 " + Rebuild.span(took), 6000);
			} else {
				root.announce("rebuild", Config.icons.close, "Rebuild failed",
					(error || "see the log") + "  \u00b7 click for the log", 0);
			}
			NixStatus.refresh();
		}

		// A bare nixos-rebuild: no detail on how it went, only that it ended.
		function onUntrackedChanged() {
			if (Rebuild.untracked || Rebuild.running) return;
			NixStatus.refresh();
			root.announce("rebuilt", Config.distroIcon, "nixos-rebuild finished", "", 4000);
		}
	}

	// ---- airplane mode ----
	// Not a mode of its own: it is every radio being off, however that came
	// about, so the tile cannot disagree with the Wi-Fi and Bluetooth ones.
	readonly property bool airplane: !Network.wifiEnabled && !(Bt.present && Bt.enabled)

	// What it switched off, so leaving brings back those and not a radio that
	// was already off for some other reason.
	property bool airWifi: false
	property bool airBt: false

	function toggleAirplane() {
		if (root.airplane) {
			if (root.airWifi || !root.airBt) Network.setWifiEnabled(true);
			if (root.airBt) Bt.setEnabled(true);
			root.airWifi = false;
			root.airBt = false;
			return;
		}
		root.airWifi = Network.wifiEnabled;
		root.airBt = Bt.present && Bt.enabled;
		if (root.airWifi) Network.setWifiEnabled(false);
		if (root.airBt) Bt.setEnabled(false);
	}

	// ---- keep awake ----
	// Read by the island, which owns the window an inhibitor has to hang off.
	property bool caffeine: false

	// Asks the island to open one of the bar's menus: calendar, weather,
	// power, wifi, bluetooth, mixer, notifications, storage, nix, settings.
	signal menuRequested(string name)

	// ---- ipc ----
	// qs ipc call island toggle | open media | timer 300 | stopwatch | pomodoro
	// The control centre's keybind. Its contents now live on the island's
	// Controls page, so that is what it opens.
	IpcHandler {
		target: "settings"

		function toggle(): void {
			if (root.expanded && root.page === "controls") root.expanded = false;
			else root.open("controls");
		}
		function open(): void { root.open("controls"); }
		function close(): void { root.expanded = false; }
		function isOpen(): bool { return root.expanded && root.page === "controls"; }
	}

	IpcHandler {
		target: "island"

		function toggle(): void { root.toggle(); }
		function menu(name: string): void { root.menuRequested(name); }
		function open(page: string): void { root.open(page); }
		function close(): void { root.expanded = false; }
		function timer(seconds: int): void { root.pomodoro = false; root.timerStart(seconds * 1000); }
		function pause(): void { root.timerToggle(); }
		function reset(): void { root.timerReset(); }
		function stopwatch(): void { root.swToggle(); }
		function lap(): void { root.swLap(); }
		function stopwatchReset(): void { root.swReset(); }
		function pomodoro(): void { root.pomodoroStart(); }
		function caffeine(): void { root.caffeine = !root.caffeine; }
	}
}
