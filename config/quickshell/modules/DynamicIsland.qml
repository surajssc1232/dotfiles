import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import Quickshell.Io
import qs
import qs.services
import qs.widgets

// A pill at the bottom centre of the screen that changes shape with what is
// going on, and opens into a small dashboard when clicked.
//
// Collapsed, it shows the most important thing happening, in this order:
//   volume / brightness change  >  an announcement (notification, timer done,
//   charger, Bluetooth device, track change)  >  screen recording  >
//   countdown  >  stopwatch  >  clock and weather.
// A second activity, if there is one, rides alongside in a small bubble.
// While music plays, its cover spins in a pill of its own to the left of the
// island; hovering that grows it into the player (cover, track, seek,
// controls) until the pointer leaves. Nothing of it shows while the island is
// tucked away.
//
// Expanded, it has four pages: home, controls, timer and system.
// Nothing of the old top bar is shown twice: what the island already shows
// opens that bar menu, upward out of the island —
//   clock / events -> calendar        weather card -> weather panel
//   battery / power profile -> power  Wi-Fi -> network list
//   Bluetooth -> devices              volume, mic, mixer -> mixer
//   notifications / Silent -> centre  CPU, RAM -> storage
//   NixOS -> generations              cog by the tabs -> control centre
// Tiles that have a menu show a small arrow; right-click opens it too.
//
// Collapsed: click opens it, right-click plays/pauses, scroll changes volume;
// the workspace numbers on the resting pill switch workspace.
// Expanded: it closes once the pointer has been away from it for a moment.
PanelWindow {
	id: root

	required property var modelData
	screen: modelData

	// ---- what is shown ----
	readonly property string mode: Island.expanded ? "expanded"
		: Osd.shown ? "osd"
		: Island.flash ? "flash"
		: Recorder.recording && root.fresh === "recording" ? "recording"
		: Rebuild.active && root.fresh === "rebuild" ? "rebuild"
		: Island.timerActive && root.fresh === "timer" ? "timer"
		: Island.swRunning && root.fresh === "stopwatch" ? "stopwatch"
		: "idle"

	// An activity (recording, rebuild, timer, stopwatch) takes over the
	// whole island for its first two seconds, then steps aside into the
	// small circle beside it, so the island goes back to normal and tucks
	// away as usual.
	property string fresh: ""

	function arrive(kind: string, on: bool) {
		if (on) {
			root.fresh = kind;
			freshTimer.restart();
		} else if (root.fresh === kind) {
			root.fresh = "";
		}
	}

	Timer {
		id: freshTimer
		interval: 2000
		onTriggered: root.fresh = ""
	}

	Connections {
		target: Recorder
		function onRecordingChanged() { root.arrive("recording", Recorder.recording); }
	}

	Connections {
		target: Rebuild
		function onActiveChanged() { root.arrive("rebuild", Rebuild.active); }
	}

	Connections {
		target: Island
		function onTimerRunningChanged() { root.arrive("timer", Island.timerRunning); }
		function onSwRunningChanged() { root.arrive("stopwatch", Island.swRunning); }
	}

	// The runner-up, for the side bubble. Only real activities qualify; the
	// clock never does.
	readonly property string secondary: {
		if (root.mode === "expanded") return "";
		const order = ["recording", "rebuild", "timer", "stopwatch"];
		const live = {
			recording: Recorder.recording,
			rebuild: Rebuild.active,
			timer: Island.timerActive,
			stopwatch: Island.swRunning,
		};
		const start = order.indexOf(root.mode);
		for (let i = 0; i < order.length; i++) {
			const k = order[i];
			if (k !== root.mode && live[k] && (start === -1 || i > start)) return k;
		}
		return "";
	}

	// The player's width.
	readonly property int mediaWidth: 350

	readonly property bool isNotification: Island.flash?.kind === "notification"

	// A notification's own buttons, bar the default one (that is a click on
	// the notification itself).
	readonly property var flashActions: root.isNotification
		? (Island.flash?.notification?.actions ?? []).filter(a => a.identifier !== "default" && a.text).slice(0, 3)
		: []

	// A flash is laid out at its final width from the start, so its text
	// does not rewrap while the island is still growing.
	readonly property int flashWidth: root.isNotification ? 420 : 320

	// The open island is as tall as the page it shows, up to what the window
	// has room for; past that the page scrolls. The fixed heights only stand
	// in until a page has been built.
	readonly property int openWidth: 520
	readonly property int chrome: 16 + 36 + 14 + 16   // margins, tabs and the gap under them
	readonly property int pageRoom: 548 - root.chrome
	readonly property int pageHeight: {
		const loader = ({ home: homeLoader, controls: controlsLoader, timer: timerLoader, system: systemLoader })[Island.page];
		const fallback = ({ home: 330, controls: 384, timer: 300, system: 296 })[Island.page];
		return Math.min(root.pageRoom, loader && loader.implicitHeight > 0 ? Math.ceil(loader.implicitHeight) : fallback);
	}

	readonly property size target: {
		if (root.tucked) return Qt.size(120, 12);
		switch (root.mode) {
		case "expanded": return Qt.size(root.openWidth, root.chrome + root.pageHeight);
		case "osd": return Qt.size(290, 40);
		case "flash": return Qt.size(root.flashWidth, !root.isNotification ? 46
			: Math.max(58, flashText.implicitHeight + 20) + (root.flashActions.length ? 38 : 0));
		case "recording": return Qt.size(210, 36);
		case "rebuild": return Qt.size(350, 46);
		case "timer": return Qt.size(230, 36);
		case "stopwatch": return Qt.size(200, 36);
		default: return Qt.size(idleRow.implicitWidth + 28, 34);
		}
	}

	// Always on the overlay layer (a layer surface cannot be moved between
	// layers once mapped), so over a fullscreen window it hides itself unless
	// it has something to say: a resting clock never sits over a video, but
	// a volume change or an alert still shows.
	readonly property bool hot: root.mode === "expanded" || root.mode === "osd"
		|| root.mode === "flash" || root.mode === "recording"
	readonly property bool fullscreen: ToplevelManager.activeToplevel?.fullscreen ?? false
	readonly property bool hidden: root.fullscreen && !root.hot

	// At the top centre, over the windows: it reserves no space, so windows
	// keep the whole screen.
	anchors.top: true
	exclusionMode: ExclusionMode.Ignore

	// Wide enough for the player beside the island.
	implicitWidth: 1200
	implicitHeight: 600

	color: "transparent"

	// ---- auto-hide ----
	// Tucks up out of sight once it has had nothing to show for a moment, and
	// drops back down for anything it has to say, or when the pointer is
	// pushed against the top edge above it.
	property int openPopups: 0
	readonly property bool hovering: hover.hovered || mediaHover.hovered || bubbleHover.hovered || edgeHover.hovered
	readonly property bool needed: !Config.islandAutoHide || root.hovering || root.openPopups > 0
		|| root.mode === "expanded" || root.mediaOpen || root.mode === "osd"
		|| root.mode === "flash" || root.mode === "recording" || root.mode === "rebuild"
	property bool tucked: false

	onNeededChanged: {
		if (root.needed) {
			tuckTimer.stop();
			root.tucked = false;
		} else {
			tuckTimer.restart();
		}
	}

	Timer {
		id: tuckTimer
		interval: Config.islandHideDelay
		running: !root.needed
		onTriggered: root.tucked = !root.needed
	}

	// ---- for the bar pills' menus (widgets/PopupLayer.qml) ----
	// They drop down under the island, centred on it.
	readonly property bool opensUp: false
	readonly property real originX: ((root.screen?.width ?? 1920) - root.width) / 2
	readonly property real originY: 0

	function popupOpened(open: bool) {
		root.openPopups = Math.max(0, root.openPopups + (open ? 1 : -1));
		if (open) Island.expanded = false;
	}

	// ---- the bar's menus, opened from what the island shows ----
	function openCalendar() { dockClock.clicked(null); }
	function openWeather() { dockWeather.clicked(null); }
	function openPower() { dockBattery.clicked(null); }
	function openNix() { dockNix.clicked(null); }
	function openWallpaper() { wallLayer.open = !wallLayer.open; }
	function openThemes() { themeLayer.open = !themeLayer.open; }
	function openProcesses() { procLayer.open = !procLayer.open; }
	function openRecorder() { recLayer.open = !recLayer.open; }
	function openSession() { sessionLayer.open = !sessionLayer.open; }
	function lock() {
		Island.expanded = false;
		Lock.lock();
	}

	// ---- recording, as the control centre started it ----
	// A short delay lets the island fold away first, so the first frames are
	// not of it. "select" asks slurp for a region.
	function startRecording(geometry: string) {
		Island.expanded = false;
		if (geometry === "select") regionDelay.restart();
		else fullDelay.restart();
	}

	Timer {
		id: fullDelay
		interval: 250
		onTriggered: Recorder.start("")
	}

	Timer {
		id: regionDelay
		interval: 250
		onTriggered: {
			// Dimmed rather than slurp's near-invisible white wash, bordered in
			// the accent. stdin is /dev/null: otherwise slurp waits for a list
			// of boxes on it before showing anything.
			const accent = String(Config.accent).replace("#", "").slice(-6);
			picker.command = ["sh", "-c", 'exec slurp "$@" < /dev/null', "sh", "-d",
				"-b", "#00000088", "-c", "#" + accent + "ff", "-s", "#00000000",
				"-w", "2", "-f", "%x,%y %wx%h"];
			picker.running = true;
		}
	}

	Process {
		id: picker

		stdout: StdioCollector { id: pickerOut }
		stderr: StdioCollector { id: pickerErr }

		// Escape in slurp is "selection cancelled", not an error.
		onExited: code => {
			const geometry = pickerOut.text.trim();
			if (code === 0 && geometry) {
				Recorder.start(geometry);
				return;
			}
			const why = pickerErr.text.trim();
			if (!why || /cancel/i.test(why)) return;
			Quickshell.execDetached({
				command: ["notify-send", "-a", "Recorder", "-u", "critical", "Region selection failed", why]
			});
		}
	}
	function openMixer() { Audio.mixerToggleRequested(); }
	function openNotifs() { Notifs.centerToggled(); }
	function openWifi() { wifiLayer.open = !wifiLayer.open; }
	function openBluetooth() { btLayer.open = !btLayer.open; }
	function openStorage() {
		Island.expanded = false;
		Storage.toggle();
	}

	// qs ipc call island menu <name>. Answered by the focused monitor's
	// island only, so one call opens one menu.
	Connections {
		target: Island
		function onMenuRequested(name: string) {
			const output = Niri.workspaces.find(w => w.is_focused)?.output ?? "";
			const focused = Quickshell.screens.find(s => s.name === output) ?? Quickshell.screens[0];
			if (root.screen !== focused) return;
			const open = {
				calendar: root.openCalendar, weather: root.openWeather, power: root.openPower,
				wifi: root.openWifi, bluetooth: root.openBluetooth, mixer: root.openMixer,
				notifications: root.openNotifs, storage: root.openStorage, nix: root.openNix,
				settings: () => Island.open("controls"), wallpaper: root.openWallpaper,
				themes: root.openThemes, processes: root.openProcesses, recorder: root.openRecorder,
				record: () => Recorder.recording ? Recorder.stop() : root.startRecording(""),
				session: root.openSession
			}[name];
			if (open) open();
		}
	}

	// The bar pills that own those menus. Never seen and never clicked
	// directly (disabled, and under the island): they sit at the island's
	// centre so every menu opens centred above it. The control centre's,
	// mixer's and notification centre's keybinds reach them here too.
	Item {
		id: dock

		anchors.horizontalCenter: parent.horizontalCenter
		anchors.top: parent.top
		anchors.topMargin: Config.barMargin
		width: 1
		height: Config.islandHeight
		opacity: 0
		enabled: false

		Clock { id: dockClock; anchors.centerIn: parent }
		IslandWeather { id: dockWeather; anchors.centerIn: parent }
		Battery { id: dockBattery; anchors.centerIn: parent }
		Volume { anchors.centerIn: parent }
		NotificationCenter { anchors.centerIn: parent }
		NixPill { id: dockNix; anchors.centerIn: parent }
		Resources { anchors.centerIn: parent }

		// Wi-Fi and Bluetooth have no pill of their own; their lists live in
		// the control centre, and are shown here on their own as well.
		PopupLayer {
			id: wifiLayer

			anchorItem: dock
			contentWidth: 400
			contentHeight: wifiPane.implicitHeight + Config.inset * 2
			// For the password field.
			keyboardFocus: wifiLayer.open

			Panel {
				anchors.fill: parent
				focus: true
				Keys.onEscapePressed: wifiLayer.open = false

				WifiPanel {
					id: wifiPane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: wifiLayer.open
				}
			}
		}

		PopupLayer {
			id: btLayer

			anchorItem: dock
			contentWidth: 400
			contentHeight: btPane.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				BluetoothPanel {
					id: btPane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: btLayer.open
				}
			}
		}

		// The control centre's other panes, each on its own now.
		PopupLayer {
			id: wallLayer

			anchorItem: dock
			contentWidth: 440
			contentHeight: wallPane.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				WallpaperPanel {
					id: wallPane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: wallLayer.open
				}
			}
		}

		PopupLayer {
			id: themeLayer

			anchorItem: dock
			contentWidth: 440
			contentHeight: themePane.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				ThemePanel {
					id: themePane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: themeLayer.open
				}
			}
		}

		PopupLayer {
			id: procLayer

			anchorItem: dock
			contentWidth: 460
			contentHeight: procPane.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				ProcessList {
					id: procPane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: procLayer.open
					framed: false
					rows: 10
				}
			}
		}

		PopupLayer {
			id: recLayer

			anchorItem: dock
			contentWidth: 400
			contentHeight: recPane.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				RecorderPanel {
					id: recPane
					anchors.fill: parent
					anchors.margins: Config.inset
					active: recLayer.open
					onRequested: geometry => {
						recLayer.open = false;
						root.startRecording(geometry);
					}
				}
			}
		}

		// Suspend, log out, restart, shut down. All but suspend ask once
		// more before acting: none of them should be one stray click away.
		PopupLayer {
			id: sessionLayer

			anchorItem: dock
			contentWidth: sessionRow.implicitWidth + Config.inset * 2
			contentHeight: sessionRow.implicitHeight + Config.inset * 2

			Panel {
				anchors.fill: parent

				RowLayout {
					id: sessionRow
					anchors.centerIn: parent
					spacing: 8

					SessionButton {
						icon: Config.icons.sleep
						name: "Suspend"
						onConfirmed: Quickshell.execDetached({ command: ["systemctl", "suspend"] })
					}

					SessionButton {
						icon: Config.icons.lock
						name: "Lock"
						onConfirmed: root.lock()
					}

					// Ends the systemd session rather than killing the compositor;
					// terminate-user is the fallback when no session id is set.
					SessionButton {
						icon: Config.icons.logout
						name: "Log out"
						confirm: true
						onConfirmed: Quickshell.execDetached({ command: ["sh", "-c",
							'loginctl terminate-session "${XDG_SESSION_ID:-}" || loginctl terminate-user "$USER"'] })
					}

					SessionButton {
						icon: Config.icons.refresh
						name: "Restart"
						confirm: true
						onConfirmed: Quickshell.execDetached({ command: ["systemctl", "reboot"] })
					}

					SessionButton {
						icon: Config.icons.power
						name: "Shut down"
						confirm: true
						risky: true
						onConfirmed: Quickshell.execDetached({ command: ["systemctl", "poweroff"] })
					}
				}
			}
		}
	}

	WlrLayershell.layer: WlrLayer.Overlay
	WlrLayershell.namespace: "quickshell-island"

	// Only the pill (and the bubble) take input; the rest of this large
	// surface lets clicks through to whatever is underneath.
	// Tucked away, only a strip along the top edge, to bring it back.
	mask: Region {
		item: root.hidden || root.tucked ? null : island

		Region { item: bubble.visible && !root.hidden && !root.tucked ? bubble : null }
		Region { item: mediaPill.shown ? mediaPill : null }
		Region { item: root.tucked && !root.hidden ? edge : null }
	}

	// The strip along the top edge that brings it back.
	Item {
		id: edge
		anchors.top: parent.top
		anchors.horizontalCenter: parent.horizontalCenter
		width: 360
		height: 3
		HoverHandler { id: edgeHover }
	}

	// ---- resting clock ----
	// While the island is tucked away: the time and temperature in the top
	// right of the screen, as bare text with a soft shadow, over the windows and
	// taking no input. Gone under fullscreen windows.
	PanelWindow {
		screen: root.screen
		anchors.top: true
		anchors.right: true
		margins.top: 8
		margins.right: 18
		exclusionMode: ExclusionMode.Ignore
		implicitWidth: restCol.implicitWidth + 24
		implicitHeight: restCol.implicitHeight + 24
		color: "transparent"
		mask: Region {}
		WlrLayershell.layer: WlrLayer.Top
		WlrLayershell.namespace: "quickshell-island-clock"

		Item {
			anchors.fill: parent
			opacity: root.tucked && !root.fullscreen ? 1 : 0
			Behavior on opacity { NumberAnimation { duration: root.tucked ? 400 : 160; easing.type: Easing.OutCubic } }

			layer.enabled: true
			layer.effect: MultiEffect {
				shadowEnabled: true
				shadowColor: "#000000"
				shadowOpacity: 1
				shadowBlur: 0.9
				blurMax: 24
				shadowScale: 1.04
				shadowVerticalOffset: 2
				shadowHorizontalOffset: 0
			}

			Row {
				id: restCol
				x: 12
				y: 12
				spacing: 12

				Label {
					text: Qt.formatTime(clock.date, Config.clockFormat)
					color: "white"
					font.bold: true
					font.pixelSize: Config.fontSize + 6
				}

				Label {
					anchors.baseline: parent.children[0].baseline
					visible: Weather.valid
					text: Math.round(Weather.temperature) + "°"
					color: Qt.alpha("white", 0.85)
					font.pixelSize: Config.fontSize + 2
				}
			}

		}
	}

	// Keep-awake, held by the first screen's island only.
	IdleInhibitor {
		window: root
		enabled: Island.caffeine && root.screen === Quickshell.screens[0]
	}

	// Polls only while it can be seen.
	Binding {
		target: Brightness
		property: "active"
		value: true
		when: Island.expanded && Island.page === "controls"
	}

	Binding {
		target: MonitorBrightness
		property: "active"
		value: true
		when: Island.expanded && Island.page === "controls"
	}

	Binding {
		target: Power
		property: "active"
		value: true
		when: Island.expanded && (Island.page === "controls" || Island.page === "system")
	}

	// The dashboard's pages are built when the island first comes down, a
	// little at a time so nothing stutters, and let go of once it has been
	// away for a while.
	property bool pagesLoaded: false
	readonly property bool pagesWanted: !root.tucked && root.hovering || Island.expanded
	onPagesWantedChanged: {
		if (root.pagesWanted) {
			pagesDrop.stop();
			root.pagesLoaded = true;
		} else {
			pagesDrop.restart();
		}
	}

	Timer {
		id: pagesDrop
		interval: 60000
		onTriggered: root.pagesLoaded = false
	}

	onModeChanged: if (root.mode === "expanded" && Island.page === "controls") Network.refresh()

	// Closes after the pointer has left the open island for a moment.
	Timer {
		id: closer
		interval: 700
		onTriggered: Island.expanded = false
	}

	// How long the machine has been up, for the System page.
	property string uptime: ""

	FileView {
		id: uptimeFile
		path: "/proc/uptime"
		// reload() is asynchronous otherwise, and text() still the old reading.
		blockLoading: true
		printErrors: false
	}

	Timer {
		interval: 60000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			uptimeFile.reload();
			const secs = parseFloat(uptimeFile.text()) || 0;
			const days = Math.floor(secs / 86400);
			const hours = Math.floor(secs / 3600) % 24;
			const mins = Math.floor(secs / 60) % 60;
			root.uptime = secs <= 0 ? ""
				: days > 0 ? days + "d " + hours + "h"
				: hours > 0 ? hours + "h " + mins + "m" : mins + "m";
		}
	}

	SystemClock {
		id: clock
		precision: SystemClock.Seconds
	}

	readonly property var sinkAudio: Audio.sink?.audio ?? null
	readonly property var sourceAudio: Audio.source?.audio ?? null

	function nudgeVolume(dir: int) {
		if (!root.sinkAudio) return;
		root.sinkAudio.muted = false;
		root.sinkAudio.volume = Math.max(0, Math.min(Config.volumeMax, root.sinkAudio.volume + dir * 0.05));
	}

	// ================================================================
	// Media
	// ================================================================
	readonly property bool mediaShown: !!Island.player && ((Island.player.isPlaying ?? false) || root.mediaOpen)

	// Open while the pointer is on the media pill, or the player it became. Not
	// while the island is still dropping down: only the island answers the
	// top edge.
	readonly property bool mediaWanted: root.mediaShown
		&& mediaPill.shown && mediaHover.hovered && !arriving.running
	property bool mediaOpen: false
	onMediaWantedChanged: {
		if (root.mediaWanted) {
			mediaCloser.stop();
			root.mediaOpen = true;
		} else {
			mediaCloser.restart();
		}
	}

	Timer {
		id: mediaCloser
		interval: 280
		onTriggered: root.mediaOpen = root.mediaWanted
	}

	Timer {
		id: arriving
		interval: Config.growIn
	}
	onTuckedChanged: if (!root.tucked) arriving.restart()

	Rectangle {
		id: mediaPill

		readonly property int restWidth: 74
		readonly property bool shown: root.mediaShown && !root.tucked && !root.fullscreen
			&& root.mode !== "expanded"

		// Left of the island. Its right edge is what stays put as it grows, so
		// the player opens away from the island, and is held where it is while
		// open, whatever the island does.
		property real rightEdge: 0
		x: rightEdge - width
		Binding {
			target: mediaPill
			property: "rightEdge"
			value: island.x - 8
			when: !root.mediaOpen
			restoreMode: Binding.RestoreNone
		}
		anchors.top: island.top

		width: root.mediaOpen ? root.mediaWidth : restWidth
		height: root.mediaOpen ? cardCol.implicitHeight + 28 : 34
		radius: root.mediaOpen ? Config.panelRadius : height / 2
		color: Config.bg
		border.width: 1
		border.color: Config.border
		clip: true

		visible: opacity > 0
		opacity: shown ? 1 : 0
		scale: shown ? 1 : 0.4
		Behavior on opacity { NumberAnimation { duration: mediaPill.shown ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic } }
		Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on width { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on height { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on radius { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
		Behavior on color { ColorAnimation { duration: Config.themeFade } }

		HoverHandler { id: mediaHover }

		// Resting: the cover and the music.
		Face {
			on: !root.mediaOpen

			Cover {
				x: parent.width - mediaPill.restWidth + 5
				y: 4
				width: 26
				height: 26
				radius: 13
				spin: mediaPill.shown && !root.mediaOpen && (Island.player?.isPlaying ?? false)
			}

			Bars {
				x: parent.width - mediaPill.restWidth + 40
				y: 10
				width: 20
				height: 14
				playing: Island.player?.isPlaying ?? false
				awake: mediaPill.shown
			}
		}

		// Hovered: the player.
		Face {
			on: root.mediaOpen

			Loader {
				id: cardCol
				sourceComponent: playerCardComponent
				// Laid out at full width throughout, so nothing reflows while
				// the card is still growing.
				anchors.right: parent.right
				anchors.top: parent.top
				anchors.margins: 14
				width: root.mediaWidth - 28
			}
		}
	}

	// ================================================================
	// The pill
	// ================================================================
	Rectangle {
		id: island

		// Slides up off the top while tucked, and drops back with the
		// island's overshoot.
		anchors.top: parent.top
		// Tucked, it folds into a sliver above the top edge; it comes back
		// with its own morph, growing out of that sliver like any change of
		// what it shows.
		anchors.topMargin: root.tucked ? -16 : Config.barMargin
		Behavior on anchors.topMargin {
			NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
		}
		anchors.horizontalCenter: parent.horizontalCenter
		// Shifted while the bubble or the media pill is out, so the group
		// stays centred. The player growing out of the pill does not move it.
		anchors.horizontalCenterOffset: ((mediaPill.shown ? mediaPill.restWidth + 8 : 0)
			- (bubble.shown ? bubble.width + 8 : 0)) / 2

		width: root.target.width
		height: root.target.height
		// A pill while it is a single line; the popups' corners once it is a
		// card (the dashboard, the player, a notification with buttons).
		radius: root.target.height > 48 ? Config.panelRadius : height / 2

		opacity: root.hidden ? 0 : 1
		visible: opacity > 0
		Behavior on opacity { NumberAnimation { duration: 180 } }
		color: Config.bg
		border.width: 1
		border.color: root.mode === "flash" && Island.flash?.kind === "timer" ? Config.accent : Config.border
		clip: true

		// Grows with a little overshoot, the way the real thing does.
		Behavior on width { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on height { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on radius { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
		Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
		Behavior on color { ColorAnimation { duration: Config.themeFade } }
		Behavior on border.color { ColorAnimation { duration: Config.animMed } }

		// A soft pulse on a finished timer.
		SequentialAnimation on border.width {
			running: root.mode === "flash" && Island.flashSticky
			loops: Animation.Infinite
			alwaysRunToEnd: true
			NumberAnimation { to: 3; duration: 500; easing.type: Easing.InOutSine }
			NumberAnimation { to: 1; duration: 500; easing.type: Easing.InOutSine }
		}

		HoverHandler {
			id: hover
			onHoveredChanged: {
				if (hover.hovered) closer.stop();
				else if (Island.expanded) closer.restart();
			}
		}

		// Collapsed-state input. Sits under the expanded page, which brings
		// its own controls.
		MouseArea {
			anchors.fill: parent
			enabled: root.mode !== "expanded"
			acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
			cursorShape: Qt.PointingHandCursor

			onClicked: mouse => {
				if (mouse.button === Qt.RightButton) {
					if (Island.player?.canTogglePlaying) Island.player.togglePlaying();
					return;
				}
				if (mouse.button === Qt.MiddleButton) {
					if (root.sinkAudio) root.sinkAudio.muted = !root.sinkAudio.muted;
					return;
				}
				switch (root.mode) {
				case "rebuild":
					Rebuild.openLog();
					return;
				case "recording":
					Recorder.stop();
					return;
				case "flash":
					if (Island.flash.kind === "rebuild") Rebuild.openLog();
					if (Island.flash.kind === "notification") {
						const n = Island.flash.notification;
						const def = (n?.actions ?? []).find(a => a.identifier === "default");
						if (def) def.invoke();
						else root.openNotifs();
					}
					else if (Island.flash.kind === "timer" && Island.flashSticky) {
						Island.dismissFlash();
						return;
					}
					Island.dismissFlash();
					return;
				case "timer":
				case "stopwatch":
					Island.open("timer");
					return;
				default:
					Island.toggle();
				}
			}

			onWheel: wheel => root.nudgeVolume(wheel.angleDelta.y > 0 ? 1 : -1)
		}

		// ---------- idle: clock, date, weather, status ----------
		Face {
			on: root.mode === "idle"

			RowLayout {
				id: idleRow
				anchors.centerIn: parent
				spacing: 11

				// Workspaces on this monitor; click one to go there.
				Row {
					visible: Niri.available
					spacing: 2

					Repeater {
						model: Niri.on(root.screen?.name ?? "")

						MouseArea {
							id: wsDot
							required property var modelData

							// The one in use is wider, so it stands out by
							// shape as well as colour.
							width: Math.max(wsDot.modelData.active ? 30 : 20, wsLabel.implicitWidth + 12)
							height: 22
							Behavior on width { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
							cursorShape: Qt.PointingHandCursor
							hoverEnabled: true
							onClicked: Niri.focus(wsDot.modelData)

							Rectangle {
								anchors.fill: parent
								radius: height / 2
								color: wsDot.modelData.active ? Config.accent
									: wsDot.containsMouse ? Config.hover(Config.bg) : "transparent"
								border.width: wsDot.modelData.urgent ? 1 : 0
								border.color: Config.red
								Behavior on color { ColorAnimation { duration: Config.animFast } }
							}

							Label {
								id: wsLabel
								anchors.centerIn: parent
								text: wsDot.modelData.name || wsDot.modelData.idx
								color: wsDot.modelData.active ? Config.bg
									: wsDot.modelData.windows.length ? Config.fg : Qt.alpha(Config.fgDim, 0.55)
								font.bold: wsDot.modelData.active
								font.pixelSize: Config.fontSize - 2
							}
						}
					}
				}

				IslandDivider { visible: Niri.available }

				Label {
					text: Qt.formatTime(clock.date, Config.clockFormat)
					font.bold: true
					font.pixelSize: Config.fontSize + 1
					font.features: ({ "tnum": 1 })
				}

				Label {
					text: Qt.formatDate(clock.date, Config.dateFormat)
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 1
				}

				IslandDivider { visible: Weather.valid || Island.laptop }

				Label {
					visible: Weather.valid
					text: Weather.icon + " " + Math.round(Weather.temperature) + "°"
					color: Config.fg
					font.pixelSize: Config.fontSize - 1
				}

				Label {
					visible: Island.laptop
					text: (Island.charging ? Config.icons.charging
						: Config.icons.battery[Math.min(4, Math.floor(Island.batteryPercent / 21))]) + " " + Island.batteryPercent + "%"
					color: Island.charging ? Config.green : Island.batteryPercent <= 15 ? Config.red : Config.fgDim
					font.pixelSize: Config.fontSize - 1
				}

				Label {
					visible: Notifs.dnd
					text: Config.icons.bellOff
					color: Config.yellow
					font.pixelSize: Config.fontSize - 2
				}

				Label {
					visible: Island.caffeine
					text: ""   // coffee
					color: Config.accent
					font.pixelSize: Config.fontSize - 2
				}
			}
		}

		// ---------- osd ----------
		Face {
			on: root.mode === "osd"

			readonly property bool volume: Osd.kind === "volume"
			readonly property bool muted: Osd.kind === "volume" ? (root.sinkAudio?.muted ?? false)
				: Osd.kind === "mic" ? (root.sourceAudio?.muted ?? false) : false
			readonly property real fraction: {
				switch (Osd.kind) {
				case "volume": return muted ? 0 : (root.sinkAudio?.volume ?? 0);
				case "brightness": return Brightness.percent / 100;
				case "monitor": return MonitorBrightness.percent / 100;
				case "mic": return muted ? 0 : 1;
				default: return 0;
				}
			}

			id: osdFace

			RowLayout {
				anchors.fill: parent
				anchors.leftMargin: 16
				anchors.rightMargin: 16
				spacing: 12

				Label {
					Layout.preferredWidth: 18
					horizontalAlignment: Text.AlignHCenter
					text: {
						switch (Osd.kind) {
						case "volume":
							return osdFace.muted ? Config.icons.volMute
								: osdFace.fraction > 0.5 ? Config.icons.volHigh : Config.icons.volLow;
						case "mic": return osdFace.muted ? Config.icons.micOff : Config.icons.mic;
						default: return Config.icons.brightness;
						}
					}
					color: osdFace.muted ? Config.red : Config.accent
				}

				Meter {
					Layout.fillWidth: true
					value: osdFace.fraction
					over: osdFace.volume && osdFace.fraction > 1
				}

				Label {
					Layout.preferredWidth: 40
					horizontalAlignment: Text.AlignRight
					text: Osd.kind === "mic" ? (osdFace.muted ? "off" : "on")
						: osdFace.muted ? "mute" : Math.round(osdFace.fraction * 100) + "%"
					color: osdFace.muted ? Config.fgDim : Config.fg
					font.bold: true
					font.pixelSize: Config.fontSize - 1
					font.features: ({ "tnum": 1 })
				}
			}
		}

		// ---------- flash ----------
		Face {
			on: root.mode === "flash"

			RowLayout {
				x: root.isNotification ? 10 : 12
				width: root.flashWidth - x - 18
				height: root.isNotification ? Math.max(58, flashText.implicitHeight + 20) : 46
				spacing: 12

				ClippingRectangle {
					Layout.preferredWidth: root.isNotification ? 38 : 28
					Layout.preferredHeight: Layout.preferredWidth
					radius: root.isNotification ? 12 : width / 2
					color: Qt.alpha(flashTint.color, 0.18)

					Image {
						id: flashImage
						anchors.fill: parent
						anchors.margins: Island.flash?.notification ? 0 : 4
						source: Island.flash?.image ?? ""
						fillMode: Image.PreserveAspectCrop
						sourceSize: Qt.size(76, 76)
						asynchronous: true
						visible: status === Image.Ready
					}

					Label {
						id: flashTint
						anchors.centerIn: parent
						visible: !flashImage.visible
						text: root.isNotification ? Config.icons.bell : (Island.flash?.icon ?? "")
						color: {
							switch (Island.flash?.kind) {
							case "timer": return Config.accent;
							case "charging": return Config.green;
							case "rebuilt": return Config.green;
							case "rebuild": return Config.red;
							case "battery": return Config.yellow;
							case "bluetooth": return Config.blue;
							default: return Config.accent;
							}
						}
						font.pixelSize: Config.fontSize + 1
					}
				}

				Column {
					id: flashText
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: root.isNotification ? 2 : 0

					// The title, and who sent it.
					Item {
						width: parent.width
						height: flashTitle.implicitHeight

						Label {
							id: flashTitle
							anchors.left: parent.left
							anchors.right: flashApp.left
							anchors.rightMargin: flashApp.named ? 10 : 0
							text: Island.flash?.title ?? ""
							font.bold: true
							font.pixelSize: Config.fontSize - (root.isNotification ? 0 : 1)
							elide: Text.ElideRight
						}

						// Measured apart from the label: one that elides cannot
						// size itself from its own implicitWidth.
						TextMetrics {
							id: appSize
							font: flashApp.font
							text: flashApp.text
						}

						Label {
							id: flashApp
							anchors.right: parent.right
							anchors.baseline: flashTitle.baseline
							// Not read back from `visible`, which is also false
							// while the whole face is still faded out.
							readonly property bool named: root.isNotification && text !== "" && text !== flashTitle.text
							width: named ? Math.min(110, Math.ceil(appSize.advanceWidth) + 2) : 0
							visible: named
							text: Island.flash?.notification?.appName ?? ""
							textFormat: Text.PlainText
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 4
							elide: Text.ElideRight
						}
					}

					Label {
						width: parent.width
						text: Island.flash?.detail ?? ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - (root.isNotification ? 2 : 3)
						wrapMode: root.isNotification ? Text.Wrap : Text.NoWrap
						elide: Text.ElideRight
						maximumLineCount: root.isNotification ? 2 : 1
					}
				}

				Label {
					visible: Island.flashSticky
					text: "dismiss"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 4
				}
			}

			// The buttons the sending app offered ("Reply", "Open", …).
			Row {
				anchors.bottom: parent.bottom
				anchors.bottomMargin: 10
				anchors.left: parent.left
				anchors.leftMargin: 60
				spacing: 6
				visible: root.flashActions.length > 0

				Repeater {
					model: root.flashActions

					Chip {
						required property var modelData
						text: modelData.text
						onClicked: {
							modelData.invoke();
							Island.dismissFlash();
						}
					}
				}
			}
		}

		// ---------- recording ----------
		Face {
			on: root.mode === "recording"

			RowLayout {
				anchors.centerIn: parent
				spacing: 10

				Rectangle {
					Layout.preferredWidth: 10
					Layout.preferredHeight: 10
					radius: 5
					color: Config.red

					SequentialAnimation on opacity {
						running: Recorder.recording
						loops: Animation.Infinite
						NumberAnimation { to: 0.25; duration: 700; easing.type: Easing.InOutSine }
						NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
					}
				}

				Label {
					text: Recorder.finishing ? "Saving…" : "REC  " + Recorder.clock()
					font.bold: true
					font.features: ({ "tnum": 1 })
				}

				Label {
					text: Config.icons.stop
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 3
				}
			}
		}

		// ---------- NixOS rebuild ----------
		// A live activity: a progress ring with the NixOS logo turning
		// inside it, the phase and counts, what is being built right now,
		// and how far along it is. Click for the full log.
		Face {
			on: root.mode === "rebuild"

			RowLayout {
				anchors.fill: parent
				anchors.leftMargin: 8
				anchors.rightMargin: 16
				spacing: 10

				Item {
					Layout.preferredWidth: 32
					Layout.preferredHeight: 32

					Ring {
						id: rebuildRing
						anchors.fill: parent
						readonly property bool unknown: Rebuild.progress < 0
						// Unknown, it is a turning arc; known, it fills.
						value: unknown ? 0.28 : Rebuild.progress
						tint: Rebuild.phase === "Activating" || Rebuild.phase === "Bootloader" ? Config.green : Config.blue
						thickness: 3

						RotationAnimation on rotation {
							running: rebuildRing.unknown && root.mode === "rebuild"
							from: 0
							to: 360
							duration: 1100
							loops: Animation.Infinite
						}
						onUnknownChanged: if (!unknown) rotation = 0

						Behavior on value {
							enabled: !rebuildRing.unknown
							NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
						}
					}

					Label {
						anchors.centerIn: parent
						text: Config.distroIcon
						color: Config.blue
						font.pixelSize: Config.fontSize

						RotationAnimation on rotation {
							running: root.mode === "rebuild"
							from: 0
							to: 360
							duration: 6000
							loops: Animation.Infinite
						}
					}
				}

				ColumnLayout {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: 0

					Label {
						Layout.fillWidth: true
						text: Rebuild.headline
						font.bold: true
						font.pixelSize: Config.fontSize - 1
						font.features: ({ "tnum": 1 })
						elide: Text.ElideRight
					}

					Label {
						Layout.fillWidth: true
						text: Rebuild.current
							|| (Rebuild.running ? "nixos-rebuild " + Rebuild.action : "nixos-rebuild in a terminal")
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						elide: Text.ElideMiddle
					}
				}

				ColumnLayout {
					spacing: 0

					Label {
						Layout.alignment: Qt.AlignRight
						text: Rebuild.progress >= 0 ? Math.round(Rebuild.progress * 100) + "%" : Rebuild.span(Rebuild.elapsed)
						font.bold: true
						font.pixelSize: Config.fontSize - 1
						font.features: ({ "tnum": 1 })
					}

					Label {
						Layout.alignment: Qt.AlignRight
						text: Rebuild.remaining > 0 ? "~" + Rebuild.span(Rebuild.remaining) + " left"
							: Rebuild.progress >= 0 ? Rebuild.span(Rebuild.elapsed) : ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						font.features: ({ "tnum": 1 })
					}
				}
			}
		}

		// ---------- countdown ----------
		Face {
			on: root.mode === "timer"

			RowLayout {
				anchors.centerIn: parent
				spacing: 10

				Ring {
					Layout.preferredWidth: 22
					Layout.preferredHeight: 22
					value: Island.timerProgress
					tint: Island.pomodoro && Island.pomodoroBreak ? Config.green : Config.accent
					thickness: 3
				}

				Label {
					text: Island.pomodoro ? (Island.pomodoroBreak ? "Break" : "Focus") : "Timer"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 1
				}

				Label {
					text: Island.format(Island.timerRemaining)
					font.bold: true
					font.features: ({ "tnum": 1 })
					opacity: Island.timerRunning ? 1 : 0.55
				}
			}
		}

		// ---------- stopwatch ----------
		Face {
			on: root.mode === "stopwatch"

			RowLayout {
				anchors.centerIn: parent
				spacing: 10

				Label {
					text: Config.icons.timer
					color: Config.accent
				}

				Label {
					text: Island.formatPrecise(Island.swElapsed)
					font.bold: true
					font.features: ({ "tnum": 1 })
				}
			}
		}

		// ---------- expanded ----------
		Face {
			id: expandedFace
			on: root.mode === "expanded"
			// Fades in a beat after the pill has started growing, so the
			// content does not squash into the small shape.
			fadeDelay: 0

			ColumnLayout {
				anchors.fill: parent
				anchors.margins: 16
				spacing: 14

				// Tabs, then lock, power and close.
				RowLayout {
					Layout.fillWidth: true
					Layout.fillHeight: false
					spacing: 6

					// One track with a highlight that slides to the page in
					// use. Scrolling over it steps through the pages.
					Rectangle {
						id: tabs
						readonly property int current: Island.pages.indexOf(Island.page)
						readonly property real cell: (width - 6) / Island.pages.length

						Layout.fillWidth: true
						Layout.preferredHeight: 36
						radius: height / 2
						color: Config.surfaceGroup

						Rectangle {
							x: 3 + tabs.current * tabs.cell
							y: 3
							width: tabs.cell
							height: parent.height - 6
							radius: height / 2
							color: Config.accent
							Behavior on x { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
						}

						Row {
							x: 3
							y: 3
							height: parent.height - 6

							Repeater {
								model: [
									{ id: "home", icon: "\uf015", name: "Home" },
									{ id: "controls", icon: Config.icons.mixer, name: "Controls" },
									{ id: "timer", icon: Config.icons.clockFace, name: "Timer" },
									{ id: "system", icon: Config.icons.cpu, name: "System" }
								]

								delegate: MouseArea {
									id: tab
									required property var modelData
									readonly property bool current: Island.page === modelData.id
									readonly property color ink: tab.current ? Config.bg
										: tab.containsMouse ? Config.fg : Config.fgDim

									width: tabs.cell
									height: parent.height
									hoverEnabled: true
									cursorShape: Qt.PointingHandCursor
									onClicked: Island.page = tab.modelData.id

									Row {
										anchors.centerIn: parent
										spacing: 6

										Label {
											anchors.verticalCenter: parent.verticalCenter
											text: tab.modelData.icon
											color: tab.ink
											font.pixelSize: Config.fontSize - 2
										}

										Label {
											anchors.verticalCenter: parent.verticalCenter
											text: tab.modelData.name
											color: tab.ink
											font.bold: tab.current
											font.pixelSize: Config.fontSize - 2
										}
									}
								}
							}
						}

						// One page per wheel notch, however finely a touchpad
						// reports it.
						WheelHandler {
							property real turned: 0
							acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
							onWheel: event => {
								turned += event.angleDelta.y;
								if (Math.abs(turned) < 120) return;
								const next = tabs.current + (turned > 0 ? -1 : 1);
								turned = 0;
								if (next >= 0 && next < Island.pages.length) Island.page = Island.pages[next];
							}
						}
					}

					Round {
						icon: Config.icons.lock
						size: 32
						onClicked: root.lock()
					}

					Round {
						icon: Config.icons.power
						size: 32
						onClicked: root.openSession()
					}

					Round {
						icon: Config.icons.close
						size: 32
						onClicked: Island.expanded = false
					}
				}

				// Pages, sliding past each other.
				Item {
					Layout.fillWidth: true
					Layout.fillHeight: true

					Loader { id: homeLoader; anchors.fill: parent; asynchronous: true; active: root.pagesLoaded; sourceComponent: Component { HomePage { index: 0; on: Island.page === "home" } } }
					Loader { id: controlsLoader; anchors.fill: parent; asynchronous: true; active: root.pagesLoaded; sourceComponent: Component { ControlsPage { index: 1; on: Island.page === "controls" } } }
					Loader { id: timerLoader; anchors.fill: parent; asynchronous: true; active: root.pagesLoaded; sourceComponent: Component { TimerPage { index: 2; on: Island.page === "timer" } } }
					Loader { id: systemLoader; anchors.fill: parent; asynchronous: true; active: root.pagesLoaded; sourceComponent: Component { SystemPage { index: 3; on: Island.page === "system" } } }
				}
			}
		}
	}

	// ================================================================
	// The bubble: a second activity, beside the pill
	// ================================================================
	Rectangle {
		id: bubble

		readonly property bool shown: root.secondary !== ""
		// Remembered through the fade-out, so the icon does not blank first.
		property string kind: ""
		onShownChanged: if (shown) kind = root.secondary
		Connections {
			target: root
			function onSecondaryChanged() { if (root.secondary !== "") bubble.kind = root.secondary; }
		}

		HoverHandler { id: bubbleHover }

		anchors.top: island.top
		anchors.left: island.right
		anchors.leftMargin: 8
		// Its own fixed size: following the island's height made it balloon
		// when the island opened into the player or a notification.
		width: 36
		height: 36
		radius: height / 2
		color: Config.bg
		border.width: 1
		border.color: Config.border

		visible: opacity > 0
		opacity: shown && !root.hidden && !root.tucked ? 1 : 0
		scale: shown ? 1 : 0.4
		Behavior on opacity { NumberAnimation { duration: bubble.shown ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic } }
		Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }

		Ring {
			anchors.centerIn: parent
			width: parent.width - 10
			height: width
			visible: bubble.kind === "timer"
			value: Island.timerProgress
			tint: Island.pomodoro && Island.pomodoroBreak ? Config.green : Config.accent
			thickness: 2.5
		}

		Ring {
			anchors.centerIn: parent
			width: parent.width - 10
			height: width
			visible: bubble.kind === "rebuild"
			value: Rebuild.progress < 0 ? 0 : Rebuild.progress
			tint: Config.blue
			thickness: 2.5
		}

		Label {
			anchors.centerIn: parent
			visible: bubble.kind === "rebuild"
			text: Config.distroIcon
			color: Config.blue
			font.pixelSize: Config.fontSize - 3
		}

		Rectangle {
			anchors.centerIn: parent
			visible: bubble.kind === "recording"
			width: 10
			height: 10
			radius: 5
			color: Config.red
		}

		Label {
			anchors.centerIn: parent
			visible: bubble.kind === "stopwatch" || bubble.kind === "timer"
			text: bubble.kind === "timer"
				? Math.ceil(Island.timerRemaining / 60000) + ""
				: Config.icons.timer
			color: Config.fg
			font.pixelSize: Config.fontSize - 3
			font.bold: true
		}

		MouseArea {
			anchors.fill: parent
			cursorShape: Qt.PointingHandCursor
			onClicked: {
				if (bubble.kind === "recording") Recorder.stop();
				else if (bubble.kind === "rebuild") Rebuild.openLog();
				else Island.open("timer");
			}
		}
	}


	// ================================================================
	// Pages
	// ================================================================

	component HomePage: Face {
		readonly property var today: {
			const key = Events.key(clock.date);
			const hhmm = Qt.formatTime(clock.date, "hh:mm");
			return Events.on(key).filter(e => !e.time || e.time >= hhmm);
		}
		readonly property var latest: Notifs.entries[0] ?? null

		implicitHeight: scroller.contentHeight

		Scroller {
			id: scroller
			spacing: 10

			// Clock and date: opens the calendar.
			MouseArea {
				Layout.fillWidth: true
				Layout.preferredHeight: 58
				cursorShape: Qt.PointingHandCursor
				onClicked: root.openCalendar()

				Label {
					id: bigClock
					anchors.left: parent.left
					anchors.leftMargin: 4
					anchors.verticalCenter: parent.verticalCenter
					text: Qt.formatTime(clock.date, Config.clockFormat)
					font.pixelSize: 52
					font.bold: true
					font.letterSpacing: -1
					font.features: ({ "tnum": 1 })
				}

				Column {
					anchors.left: bigClock.right
					anchors.leftMargin: 24
					anchors.right: parent.right
					anchors.rightMargin: 4
					anchors.verticalCenter: parent.verticalCenter
					spacing: 1

					Label {
						width: parent.width
						horizontalAlignment: Text.AlignRight
						text: Qt.formatDate(clock.date, "dddd")
						color: Config.accent
						font.bold: true
						font.pixelSize: Config.fontSize + 2
					}

					Label {
						width: parent.width
						horizontalAlignment: Text.AlignRight
						text: Qt.formatDate(clock.date, "d MMMM yyyy")
					}

					// The focused window, as the bar's title showed it.
					Label {
						width: parent.width
						horizontalAlignment: Text.AlignRight
						readonly property var focusedWin: ToplevelManager.activeToplevel
						text: focusedWin ? (focusedWin.title || focusedWin.appId || "") : "Desktop"
						textFormat: Text.PlainText
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 3
						elide: Text.ElideRight
						maximumLineCount: 1
					}
				}
			}

			// Weather now and over the next hours: opens the full panel.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 86
				visible: Weather.valid
				clickable: true
				onClicked: root.openWeather()

				RowLayout {
					anchors.fill: parent
					anchors.leftMargin: 14
					anchors.rightMargin: 10
					spacing: 14

					Label {
						text: Weather.icon
						font.pixelSize: 34
						color: Config.yellow
					}

					Column {
						Layout.fillWidth: true
						Layout.minimumWidth: 0
						spacing: 1

						Row {
							spacing: 8

							Label {
								id: tempNow
								text: Math.round(Weather.temperature) + "°"
								font.bold: true
								font.pixelSize: Config.fontSize + 9
							}

							Label {
								anchors.baseline: tempNow.baseline
								visible: Weather.forecast.length > 0
								text: Weather.forecast.length
									? Math.round(Weather.forecast[0].max) + "° / " + Math.round(Weather.forecast[0].min) + "°" : ""
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 2
							}
						}

						Label {
							width: parent.width
							text: [Weather.summary, Weather.place].filter(t => t).join("  ·  ")
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 2
							elide: Text.ElideRight
						}
					}

					Row {
						Repeater {
							// Every other hour, which reaches further ahead.
							model: Weather.hourly.filter((h, i) => i % 2 === 1).slice(0, 5)

							Column {
								required property var modelData
								width: 44
								spacing: 5

								Label {
									anchors.horizontalCenter: parent.horizontalCenter
									text: String(modelData.hour).slice(0, 5)
									color: Config.fgDim
									font.pixelSize: Config.fontSize - 4
								}

								Label {
									anchors.horizontalCenter: parent.horizontalCenter
									text: Weather.iconFor(modelData.code)
									font.pixelSize: Config.fontSize + 2
								}

								Label {
									anchors.horizontalCenter: parent.horizontalCenter
									text: Math.round(modelData.temp) + "°"
									font.bold: true
									font.pixelSize: Config.fontSize - 2
								}
							}
						}
					}
				}
			}

			// Today's events and the next to-do, side by side.
			RowLayout {
				Layout.fillWidth: true
				spacing: 10

				// Opens the calendar.
				Card {
					Layout.fillWidth: true
					Layout.preferredWidth: 1
					Layout.preferredHeight: 56
					clickable: true
					onClicked: root.openCalendar()

					RowLayout {
						anchors.fill: parent
						anchors.margins: 11
						spacing: 11

						Badge { icon: Config.icons.calendar; tint: Config.blue }

						Column {
							Layout.fillWidth: true
							Layout.minimumWidth: 0
							spacing: 1

							Label {
								width: parent.width
								text: today.length ? today[0].title : "No events"
								textFormat: Text.PlainText
								font.pixelSize: Config.fontSize - 1
								elide: Text.ElideRight
							}

							Label {
								width: parent.width
								text: today.length
									? (today[0].time || "All day") + (today.length > 1 ? "  ·  +" + (today.length - 1) + " more" : "")
									: "Free for today"
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
								elide: Text.ElideRight
							}
						}
					}
				}

				// To-dos: the next one, with a button to tick it off. Opens the
				// launcher's list of them.
				Card {
					id: todoCard
					readonly property var next: Reminders.open[0] ?? null

					Layout.fillWidth: true
					Layout.preferredWidth: 1
					Layout.preferredHeight: 56
					clickable: true
					onClicked: {
						Island.expanded = false;
						Launcher.show("*");
					}

					RowLayout {
						anchors.fill: parent
						anchors.margins: 11
						spacing: 11

						Badge { icon: Config.icons.todo; tint: Config.green }

						Column {
							Layout.fillWidth: true
							Layout.minimumWidth: 0
							spacing: 1

							Label {
								width: parent.width
								text: todoCard.next?.text ?? "Nothing to do"
								textFormat: Text.PlainText
								font.pixelSize: Config.fontSize - 1
								elide: Text.ElideRight
							}

							Label {
								width: parent.width
								text: !todoCard.next ? "Add a to-do"
									: [Reminders.when(todoCard.next.at),
										Reminders.open.length > 1 ? "+" + (Reminders.open.length - 1) + " more" : ""]
										.filter(s => s).join("  ·  ") || "To-do"
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
								elide: Text.ElideRight
							}
						}

						Round {
							visible: todoCard.next !== null
							icon: Config.icons.check
							size: 28
							base: Config.hover(Config.surfaceGroup)
							onClicked: Reminders.toggle(todoCard.next.id)
						}
					}
				}
			}

			// Latest notification.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 56
				clickable: true
				onClicked: root.openNotifs()

				RowLayout {
					anchors.fill: parent
					anchors.margins: 11
					spacing: 11

					Badge { icon: Notifs.dnd ? Config.icons.bellOff : Config.icons.bell; tint: Config.accent }

					Column {
						Layout.fillWidth: true
						Layout.minimumWidth: 0
						spacing: 1

						Label {
							width: parent.width
							text: latest ? (latest.summary || latest.appName || "Notification") : "No notifications"
							font.pixelSize: Config.fontSize - 1
							elide: Text.ElideRight
						}

						Label {
							width: parent.width
							text: latest ? (latest.appName || "") + "  ·  " + Notifs.ago(latest)
								+ (Notifs.count > 1 ? "  ·  " + Notifs.count + " total" : "")
								: "You're all caught up"
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 3
							elide: Text.ElideRight
						}
					}

					Label {
						text: Config.icons.chevronRight
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
					}
				}
			}

			// Status strip.
			RowLayout {
				Layout.fillWidth: true
				spacing: 8

				Stat {
					visible: Island.laptop
					icon: Island.charging ? Config.icons.charging
						: Config.icons.battery[Math.min(4, Math.floor(Island.batteryPercent / 21))]
					text: Island.batteryPercent + "%"
					tint: Island.batteryPercent <= 15 && !Island.charging ? Config.red : Config.green
					onClicked: root.openPower()
				}

				Stat {
					icon: Network.connected ? Config.icons.wifi : Config.icons.wifiOff
					text: Network.connected ? Network.activeSsid : "Offline"
					tint: Config.blue
					onClicked: root.openWifi()
				}

				Stat {
					visible: Bt.available
					icon: Config.icons.bluetooth
					text: !Bt.enabled ? "Off"
						: Bt.connectedDevices.length === 0 ? "No devices"
						: Bt.connectedDevices.length === 1 ? Bt.label(Bt.connectedDevices[0])
						: Bt.connectedDevices.length + " devices"
					tint: Config.blue
					onClicked: root.openBluetooth()
				}

				Item { Layout.fillWidth: true }

				// The tray, as the bar had it: click to activate, middle-click
				// for the secondary action, right-click for its menu.
				Repeater {
					model: SystemTray.items

					MouseArea {
						id: trayEntry
						required property SystemTrayItem modelData

						Layout.preferredWidth: 26
						Layout.preferredHeight: 26
						acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
						hoverEnabled: true
						cursorShape: Qt.PointingHandCursor

						onClicked: event => {
							if (event.button === Qt.LeftButton) modelData.activate();
							else if (event.button === Qt.MiddleButton) modelData.secondaryActivate();
							else if (modelData.hasMenu) trayMenu.open();
						}

						Rectangle {
							anchors.fill: parent
							radius: 13
							color: trayEntry.containsMouse ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
						}

						IconImage {
							anchors.centerIn: parent
							width: 16
							height: 16
							source: trayEntry.modelData.icon
						}

						QsMenuAnchor {
							id: trayMenu
							menu: trayEntry.modelData.menu
							anchor.item: trayEntry
							anchor.rect.y: -Config.barMargin
							anchor.gravity: Edges.Top | Edges.Left
						}
					}
				}
			}
		}
	}

	// Everything the old control centre had, in the island's own tiles. A
	// tile with an arrow has a menu: the arrow or a right-click opens it.
	component ControlsPage: Face {
		implicitHeight: scroller.contentHeight

		Scroller {
			id: scroller
			spacing: 10

			// ---- connections and modes, with what each is doing ----
			GridLayout {
				Layout.fillWidth: true
				columns: 2
				rowSpacing: 8
				columnSpacing: 8

				IslandTile {
					icon: Network.wifiEnabled ? Config.icons.wifi : Config.icons.wifiOff
					title: "Wi-Fi"
					status: !Network.wifiEnabled ? "Off" : Network.connected ? Network.activeSsid : "Not connected"
					on: Network.wifiEnabled
					onClicked: Network.setWifiEnabled(!Network.wifiEnabled)
					onMore: root.openWifi()
				}

				IslandTile {
					icon: Config.icons.bluetooth
					title: "Bluetooth"
					status: !Bt.enabled ? "Off"
						: Bt.connectedDevices.length === 0 ? "No devices"
						: Bt.connectedDevices.length === 1 ? Bt.label(Bt.connectedDevices[0])
						: Bt.connectedDevices.length + " devices"
					on: Bt.enabled
					enabled: Bt.available
					onClicked: Bt.setEnabled(!Bt.enabled)
					onMore: root.openBluetooth()
				}

				IslandTile {
					icon: Notifs.dnd ? Config.icons.bellOff : Config.icons.bell
					title: "Silent"
					status: Notifs.dnd ? "Notifications held" : "Off"
					on: Notifs.dnd
					onClicked: Notifs.toggleDnd()
					onMore: root.openNotifs()
				}

				IslandTile {
					icon: Power.icon(Power.profile)
					title: "Power"
					status: Power.available ? Power.title(Power.profile) : "Unavailable"
					on: Power.profile === "performance"
					enabled: Power.available && Power.profiles.length > 0
					onClicked: root.openPower()
					onMore: root.openPower()
				}
			}

			// ---- the rest: switches above, things to open below ----
			GridLayout {
				Layout.fillWidth: true
				columns: 6
				rowSpacing: 8
				columnSpacing: 8

				Toggle {
					icon: Config.icons.plane
					text: "Airplane"
					on: Island.airplane
					onClicked: Island.toggleAirplane()
				}

				Toggle {
					icon: Config.icons.nightLight
					text: NightLight.auto ? "Auto" : "Night"
					on: NightLight.enabled
					onClicked: NightLight.toggle()

					// Right-click: on from sunset to sunrise by itself.
					TapHandler {
						acceptedButtons: Qt.RightButton
						onTapped: NightLight.setAuto(!NightLight.auto)
					}
				}

				Toggle {
					icon: "\uf0f4"   // coffee
					text: "Awake"
					on: Island.caffeine
					onClicked: Island.caffeine = !Island.caffeine
				}

				Toggle {
					icon: root.sourceAudio?.muted ? Config.icons.micOff : Config.icons.mic
					text: root.sourceAudio?.muted ? "Mic off" : "Mic"
					on: !(root.sourceAudio?.muted ?? true)
					hasMore: true
					onClicked: if (root.sourceAudio) root.sourceAudio.muted = !root.sourceAudio.muted
					onMore: root.openMixer()
				}

				Toggle {
					icon: Config.icons.music
					text: "Lyrics"
					on: Lyrics.shown
					enabled: Config.lyrics
					onClicked: Lyrics.toggle()
				}

				Toggle {
					icon: Config.icons.apps
					text: "Icons"
					on: Desktop.enabled
					onClicked: Desktop.toggle()
				}

				// Click records the whole screen (or stops); the arrow picks
				// a region and the audio first.
				Toggle {
					icon: Recorder.recording ? Config.icons.stop : Config.icons.video
					text: Recorder.recording ? Recorder.clock() : "Record"
					on: Recorder.recording
					danger: Recorder.recording
					hasMore: !Recorder.recording
					onClicked: Recorder.recording ? Recorder.stop() : root.startRecording("")
					onMore: root.openRecorder()
				}

				Toggle {
					icon: Config.icons.image
					text: "Wallpaper"
					onClicked: root.openWallpaper()
				}

				Toggle {
					icon: Config.icons.palette
					text: "Theme"
					onClicked: root.openThemes()
				}

				Toggle {
					icon: Config.icons.cpu
					text: "Processes"
					onClicked: root.openProcesses()
				}

				Toggle {
					icon: Config.icons.clipboard
					text: "Clipboard"
					onClicked: {
						Island.expanded = false;
						Clipboard.show();
					}
				}

				// Closes first, so the island is not in the way of the colour.
				Toggle {
					icon: Config.icons.eyedropper
					text: "Pick"
					onClicked: {
						Island.expanded = false;
						Quickshell.execDetached({ command: [Quickshell.shellPath("scripts/pick-color.sh")] });
					}
				}
			}

			// ---- sliders ----
			GridLayout {
				Layout.fillWidth: true
				columns: 2
				rowSpacing: 8
				columnSpacing: 8

				IslandSlider {
					icon: root.sinkAudio?.muted ? Config.icons.volMute : Config.icons.volHigh
					value: (root.sinkAudio?.volume ?? 0) / Config.volumeMax
					mark: 1 / Config.volumeMax
					muted: root.sinkAudio?.muted ?? false
					Layout.columnSpan: 2
					readout: root.sinkAudio?.muted ? "mute" : Math.round((root.sinkAudio?.volume ?? 0) * 100) + "%"
					hasMore: true
					onIconClicked: if (root.sinkAudio) root.sinkAudio.muted = !root.sinkAudio.muted
					onMore: root.openMixer()
					onMoved: v => {
						if (!root.sinkAudio) return;
						root.sinkAudio.muted = false;
						root.sinkAudio.volume = v * Config.volumeMax;
					}
				}

				IslandSlider {
					icon: root.sourceAudio?.muted ? Config.icons.micOff : Config.icons.mic
					value: root.sourceAudio?.volume ?? 0
					muted: root.sourceAudio?.muted ?? false
					readout: Math.round((root.sourceAudio?.volume ?? 0) * 100) + "%"
					hasMore: true
					onIconClicked: if (root.sourceAudio) root.sourceAudio.muted = !root.sourceAudio.muted
					onMore: root.openMixer()
					onMoved: v => { if (root.sourceAudio) root.sourceAudio.volume = v; }
				}

				IslandSlider {
					visible: Brightness.available
					icon: Config.icons.brightness
					value: Brightness.percent / 100
					readout: Brightness.percent + "%"
					onMoved: v => Brightness.set(v * 100)
				}

				IslandSlider {
					visible: MonitorBrightness.available
					icon: Config.icons.display
					value: MonitorBrightness.percent / 100
					readout: MonitorBrightness.percent + "%"
					onMoved: v => MonitorBrightness.set(v * 100)
				}

				// Night light warmth. Dragging it is asking for night light, so it
				// turns it on; the icon switches it off again.
				IslandSlider {
					readonly property int span: Config.nightTempMax - Config.nightTempMin
					icon: Config.icons.nightLight
					value: (Config.nightTempMax - NightLight.temperature) / span
					muted: !NightLight.enabled
					readout: NightLight.enabled ? NightLight.temperature + "K" : "off"
					onIconClicked: NightLight.toggle()
					onMoved: v => {
						NightLight.setTemperature(Config.nightTempMax - v * span);
						NightLight.setEnabled(true);
					}
				}
			}
		}
	}

	component TimerPage: Face {
		id: timerPage
		readonly property color raised: Config.hover(Config.surfaceGroup)

		implicitHeight: 306

		RowLayout {
			anchors.fill: parent
			spacing: 10

			// Countdown.
			Card {
				Layout.fillWidth: true
				Layout.fillHeight: true

				ColumnLayout {
					anchors.fill: parent
					anchors.margins: 12
					spacing: 10

					RowLayout {
						Layout.fillWidth: true

						Label {
							Layout.leftMargin: 2
							text: "Timer"
							font.bold: true
							font.pixelSize: Config.fontSize - 1
						}

						Item { Layout.fillWidth: true }

						// Rounds of work with breaks between them.
						Chip {
							icon: "\uf06d"   // fire
							text: Island.pomodoro ? Island.pomodoroRounds + " done" : "Focus"
							active: Island.pomodoro
							base: timerPage.raised
							onClicked: Island.pomodoro ? Island.timerReset() : Island.pomodoroStart()
						}
					}

					Item {
						Layout.fillWidth: true
						Layout.fillHeight: true

						Ring {
							anchors.centerIn: parent
							width: 132
							height: 132
							value: Island.timerProgress
							tint: Island.pomodoro && Island.pomodoroBreak ? Config.green : Config.accent
							thickness: 7
						}

						Column {
							anchors.centerIn: parent
							spacing: 1

							Label {
								anchors.horizontalCenter: parent.horizontalCenter
								text: Island.format(Island.timerRemaining)
								font.pixelSize: Island.timerRemaining >= 3600000 ? 20 : 28
								font.bold: true
								font.features: ({ "tnum": 1 })
							}

							Label {
								anchors.horizontalCenter: parent.horizontalCenter
								text: Island.timerRunning
										? (Island.pomodoro ? (Island.pomodoroBreak ? "break" : "focus")
											: "ends " + Qt.formatTime(new Date(Island.timerEnd), Config.clockFormat))
									: Island.timerActive ? "paused" : "pick a time"
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
							}
						}

						// Scrolling the dial adds or removes a minute.
						MouseArea {
							anchors.fill: parent
							acceptedButtons: Qt.NoButton
							onWheel: wheel => {
								if (wheel.angleDelta.y > 0) Island.timerAdd(60000);
								else if (Island.timerRemaining > 60000) Island.timerAdd(-60000);
							}
						}
					}

					// Lengths to start from; once one is going, its controls.
					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						Layout.preferredHeight: 42
						visible: !Island.timerActive
						spacing: 6

						Repeater {
							model: [1, 5, 10, 25, 60]
							delegate: Chip {
								required property int modelData
								text: modelData + "m"
								base: timerPage.raised
								onClicked: {
									Island.pomodoro = false;
									Island.timerStart(modelData * 60000);
								}
							}
						}
					}

					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						Layout.preferredHeight: 42
						visible: Island.timerActive
						spacing: 12

						Round {
							icon: Config.icons.plus
							size: 34
							base: timerPage.raised
							onClicked: Island.timerAdd(60000)
						}

						Round {
							icon: Island.timerRunning ? Config.icons.pause : Config.icons.play
							size: 42
							filled: true
							onClicked: Island.timerToggle()
						}

						Round {
							icon: Config.icons.stop
							size: 34
							base: timerPage.raised
							onClicked: Island.timerReset()
						}
					}
				}
			}

			// Stopwatch.
			Card {
				Layout.preferredWidth: 204
				Layout.fillHeight: true

				ColumnLayout {
					anchors.fill: parent
					anchors.margins: 12
					spacing: 10

					Label {
						Layout.leftMargin: 2
						Layout.preferredHeight: 28
						text: "Stopwatch"
						font.bold: true
						font.pixelSize: Config.fontSize - 1
					}

					// Centred until there are laps, which then take the room.
					Label {
						Layout.fillWidth: true
						Layout.fillHeight: Island.laps.length === 0
						horizontalAlignment: Text.AlignHCenter
						text: Island.formatPrecise(Island.swElapsed)
						font.pixelSize: Island.swElapsed >= 3600000 ? 24 : 30
						font.bold: true
						font.features: ({ "tnum": 1 })
					}

					ListView {
						Layout.fillWidth: true
						Layout.fillHeight: true
						visible: Island.laps.length > 0
						clip: true
						model: Island.laps
						spacing: 4
						boundsBehavior: Flickable.StopAtBounds

						delegate: RowLayout {
							required property int index
							required property int modelData
							width: ListView.view.width

							Label {
								text: "Lap " + (Island.laps.length - index)
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 2
							}

							Item { Layout.fillWidth: true }

							Label {
								text: Island.formatPrecise(modelData)
								font.pixelSize: Config.fontSize - 2
								font.features: ({ "tnum": 1 })
							}
						}
					}

					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						Layout.preferredHeight: 42
						spacing: 12

						Round {
							icon: "\uf024"   // flag: a lap
							size: 34
							base: timerPage.raised
							enabled: Island.swRunning
							onClicked: Island.swLap()
						}

						Round {
							icon: Island.swRunning ? Config.icons.pause : Config.icons.play
							size: 42
							filled: true
							onClicked: Island.swToggle()
						}

						Round {
							icon: Config.icons.refresh
							size: 34
							base: timerPage.raised
							enabled: Island.swActive
							onClicked: Island.swReset()
						}
					}
				}
			}
		}
	}

	component SystemPage: Face {
		readonly property real cpuNow: SysStats.cpu.length ? SysStats.cpu[SysStats.cpu.length - 1] : 0
		readonly property real memNow: SysStats.mem.length ? SysStats.mem[SysStats.mem.length - 1] : 0
		readonly property real downNow: SysStats.down.length ? SysStats.down[SysStats.down.length - 1] : 0
		readonly property real upNow: SysStats.up.length ? SysStats.up[SysStats.up.length - 1] : 0

		implicitHeight: scroller.contentHeight

		Scroller {
			id: scroller
			spacing: 10

			GridLayout {
				Layout.fillWidth: true
				columns: 2
				rowSpacing: 10
				columnSpacing: 10

				Graph {
					icon: Config.icons.cpu
					name: "CPU"
					clickable: true
					onClicked: root.openStorage()
					readout: Math.round(cpuNow) + "%"
					series: SysStats.cpu
					max: 100
					tint: Config.accent
				}

				Graph {
					icon: Config.icons.ram
					name: "Memory"
					clickable: true
					onClicked: root.openStorage()
					readout: Math.round(memNow) + "%"
					series: SysStats.mem
					max: 100
					tint: Config.green
				}

				Graph {
					icon: Config.icons.down
					name: "Download"
					readout: SysStats.human(downNow) + "/s"
					series: SysStats.down
					max: 0
					tint: Config.blue
				}

				Graph {
					icon: Config.icons.up
					name: "Upload"
					readout: SysStats.human(upNow) + "/s"
					series: SysStats.up
					max: 0
					tint: Config.yellow
				}
			}

			RowLayout {
				Layout.fillWidth: true
				spacing: 8

				Stat {
					visible: Island.laptop
					icon: Island.charging ? Config.icons.charging
						: Config.icons.battery[Math.min(4, Math.floor(Island.batteryPercent / 21))]
					text: {
						const b = Island.battery;
						let s = Island.batteryPercent + "%";
						if (!b) return s;
						const secs = Island.charging ? b.timeToFull : b.timeToEmpty;
						if (secs > 0) s += "  ·  " + Math.floor(secs / 3600) + "h " + Math.floor(secs / 60) % 60 + "m"
							+ (Island.charging ? " to full" : " left");
						return s;
					}
					tint: Config.green
					onClicked: root.openPower()
				}

				Stat {
					visible: SysStats.watts >= 0
					icon: Config.icons.plug
					text: SysStats.watts.toFixed(1) + " W"
					tint: Config.yellow
				}

				Stat {
					visible: Power.available
					icon: Power.icon(Power.profile)
					text: Power.title(Power.profile)
					tint: Config.accent
					onClicked: root.openPower()
				}

				Item { Layout.fillWidth: true }

				Stat {
					visible: root.uptime !== ""
					icon: Config.icons.clockFace
					text: "up " + root.uptime
					tint: Config.fgDim
				}

				// NixOS generation, as the bar's pill had it.
				Stat {
					icon: Config.distroIcon
					text: "#" + NixStatus.generation + (NixStatus.pending ? "  ·  rebuild" : "")
					tint: NixStatus.pending ? Config.yellow : Config.accent
					onClicked: root.openNix()
				}
			}
		}
	}

	// ================================================================
	// Building blocks
	// ================================================================

	// A page's column that scrolls once it is taller than the island, with a
	// thin indicator on the right while there is more to see.
	component Scroller: Flickable {
		id: sc
		default property alias content: scCol.data
		property alias spacing: scCol.spacing

		anchors.fill: parent
		contentWidth: width
		contentHeight: scCol.implicitHeight
		clip: true
		boundsBehavior: Flickable.StopAtBounds
		// Against the room there is, not the height right now: that is still
		// growing while the island opens.
		interactive: contentHeight > root.pageRoom

		ColumnLayout {
			id: scCol
			width: sc.width - (sc.interactive ? 8 : 0)
			spacing: 10
		}

		Rectangle {
			visible: sc.interactive
			x: sc.width - 3
			y: sc.contentY + sc.visibleArea.yPosition * sc.height
			width: 3
			height: Math.max(20, sc.visibleArea.heightRatio * sc.height)
			radius: 1.5
			color: Qt.alpha(Config.fg, 0.3)
		}
	}

	// One layer of the pill, faded in and out with `on`.
	component Face: Item {
		property bool on: false
		property int fadeDelay: 0
		// Set on the dashboard's pages: their place in the tabs. A page then
		// waits on the side its tab is on and slides in from there.
		property int index: -1
		readonly property real aside: on || index < 0 ? 0
			: index < Island.pages.indexOf(Island.page) ? -40 : 40

		anchors.fill: parent
		visible: opacity > 0.01
		opacity: on ? 1 : 0
		scale: on || index >= 0 ? 1 : 0.92
		transform: Translate {
			x: aside
			Behavior on x { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
		}

		Behavior on opacity {
			SequentialAnimation {
				PauseAnimation { duration: on ? fadeDelay : 0 }
				NumberAnimation { duration: on ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic }
			}
		}

		Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
	}

	// Album art, or a note on a tinted disc. Spins slowly like a record when
	// asked to.
	// The player: cover, track, seek and controls. In the island, and in the
	// corner while the island is tucked away.
	Component {
		id: playerCardComponent

		ColumnLayout {
			id: playerCard
			readonly property var p: Island.player
			spacing: 10

			RowLayout {
				Layout.fillWidth: true
				spacing: 12

				Cover {
					Layout.preferredWidth: 76
					Layout.preferredHeight: 76
					radius: 14
				}

				ColumnLayout {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: 1

					Label {
						Layout.fillWidth: true
						text: playerCard.p?.identity ?? ""
						color: Config.accent
						font.pixelSize: Config.fontSize - 4
						font.capitalization: Font.AllUppercase
						font.letterSpacing: 1
						elide: Text.ElideRight
					}

					Label {
						Layout.fillWidth: true
						text: playerCard.p?.trackTitle || "Unknown"
						font.bold: true
						wrapMode: Text.Wrap
						maximumLineCount: 2
						elide: Text.ElideRight
					}

					Label {
						Layout.fillWidth: true
						text: playerCard.p?.trackArtist ?? ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 2
						elide: Text.ElideRight
					}

					Item { Layout.fillHeight: true }

					Bars {
						Layout.preferredWidth: 40
						Layout.preferredHeight: 14
						playing: playerCard.p?.isPlaying ?? false
						count: 7
					}
				}
			}

			ColumnLayout {
				Layout.fillWidth: true
				spacing: 1
				visible: playerCard.p?.lengthSupported ?? false

				Slider {
					Layout.fillWidth: true
					value: playerCard.p && playerCard.p.length > 0 ? playerCard.p.position / playerCard.p.length : 0
					enabled: playerCard.p?.canSeek ?? false
					onMoved: v => { if (playerCard.p) playerCard.p.position = v * playerCard.p.length; }
				}

				RowLayout {
					Layout.fillWidth: true

					Label {
						text: Island.format((playerCard.p?.position ?? 0) * 1000)
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						font.features: ({ "tnum": 1 })
					}

					Item { Layout.fillWidth: true }

					Label {
						text: "-" + Island.format(((playerCard.p?.length ?? 0) - (playerCard.p?.position ?? 0)) * 1000)
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						font.features: ({ "tnum": 1 })
					}
				}
			}

			RowLayout {
				Layout.alignment: Qt.AlignHCenter
				spacing: 12

				Round {
					icon: "\uf074"   // shuffle
					size: 30
					active: playerCard.p?.shuffle ?? false
					enabled: playerCard.p?.shuffleSupported ?? false
					onClicked: playerCard.p.shuffle = !playerCard.p.shuffle
				}

				Round {
					icon: Config.icons.prev
					size: 34
					enabled: playerCard.p?.canGoPrevious ?? false
					onClicked: playerCard.p.previous()
				}

				Round {
					icon: playerCard.p?.isPlaying ? Config.icons.pause : Config.icons.play
					size: 42
					filled: true
					enabled: playerCard.p?.canTogglePlaying ?? false
					onClicked: playerCard.p.togglePlaying()
				}

				Round {
					icon: Config.icons.next
					size: 34
					enabled: playerCard.p?.canGoNext ?? false
					onClicked: playerCard.p.next()
				}

				Round {
					icon: Config.icons.lyrics
					size: 30
					active: Lyrics.shown
					enabled: Config.lyrics
					onClicked: Lyrics.toggle()
				}
			}
		}
	}

	component Cover: ClippingRectangle {
		id: cover
		property bool spin: false

		color: Config.surfaceGroup

		Label {
			anchors.centerIn: parent
			visible: art.status !== Image.Ready
			text: Config.icons.music
			color: Config.accent
			font.pixelSize: Math.max(10, cover.height * 0.4)
		}

		Image {
			id: art
			anchors.fill: parent
			source: Island.player?.trackArtUrl ?? ""
			fillMode: Image.PreserveAspectCrop
			asynchronous: true
			sourceSize: Qt.size(240, 240)
			visible: status === Image.Ready
		}

		// Turned a step with each audio reading rather than by an animation of
		// its own, which would redraw at the monitor's full rate all day.
		property real last: 0
		Connections {
			target: Visualizer
			enabled: cover.spin
			function onFrame() {
				const now = Date.now();
				const step = Math.min(100, now - cover.last);
				cover.last = now;
				cover.rotation = (cover.rotation + step * 0.03) % 360;
			}
		}
	}

	component Bars: Row {
		id: bars
		property bool playing: false
		// Off while it is out of sight, so it costs nothing there.
		property bool awake: true
		property int count: 5

		spacing: 2

		Repeater {
			model: bars.count

			Rectangle {
				id: bar
				required property int index
				width: (bars.width - (bars.count - 1) * bars.spacing) / bars.count
				// The real music while the visualizer is running, a gentle
				// made-up bounce otherwise.
				readonly property var live: bars.visible && bars.awake ? Visualizer.levels : []
				height: bars.height * (bars.playing && live.length
					? Math.max(0.15, Math.min(1, live[Math.floor(bar.index * live.length / bars.count)]))
					: level)
				y: bars.height - height
				radius: width / 2
				color: Config.accent

				property real level: 0.2

				SequentialAnimation on level {
					// Only when there is no real music to follow.
					running: bars.playing && bars.visible && bars.awake && !bar.live.length
					loops: Animation.Infinite
					NumberAnimation { to: 0.3 + ((bar.index * 37) % 7) / 10; duration: 260 + bar.index * 47; easing.type: Easing.InOutSine }
					NumberAnimation { to: 0.15 + ((bar.index * 13) % 5) / 10; duration: 220 + bar.index * 31; easing.type: Easing.InOutSine }
					NumberAnimation { to: 0.6 + ((bar.index * 5) % 4) / 10; duration: 300 + bar.index * 23; easing.type: Easing.InOutSine }
				}

				Behavior on level {
					enabled: !bars.playing
					NumberAnimation { duration: 300 }
				}

				Connections {
					target: bars
					function onPlayingChanged() { if (!bars.playing) bar.level = 0.2; }
				}
			}
		}
	}

	// Long titles scroll back and forth instead of being cut off.
	component Marquee: Item {
		id: mq
		property alias text: inner.text
		property alias font: inner.font

		implicitHeight: inner.implicitHeight
		clip: true

		Label {
			id: inner
			readonly property real overflow: Math.max(0, implicitWidth - mq.width)
			x: 0

			SequentialAnimation on x {
				running: inner.overflow > 0 && mq.visible
				loops: Animation.Infinite
				PauseAnimation { duration: 1800 }
				NumberAnimation { to: -inner.overflow; duration: inner.overflow * 30; easing.type: Easing.InOutSine }
				PauseAnimation { duration: 1200 }
				NumberAnimation { to: 0; duration: inner.overflow * 30; easing.type: Easing.InOutSine }
			}

			onTextChanged: x = 0
		}
	}

	// Read-only level bar, for the OSD.
	component Meter: Item {
		property real value: 0
		property bool over: false

		implicitHeight: 8

		Rectangle {
			anchors.fill: parent
			radius: height / 2
			color: Config.surfaceGroup
		}

		Rectangle {
			height: parent.height
			radius: height / 2
			width: parent.width * Math.min(1, value)
			color: over ? Config.yellow : Config.accent
			Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
		}
	}

	// Draggable bar.
	component Slider: Item {
		id: sl
		property real value: 0
		signal moved(real v)

		implicitHeight: 18
		opacity: enabled ? 1 : 0.4

		readonly property real shown: drag.pressed ? drag.live : Math.max(0, Math.min(1, value))

		Rectangle {
			anchors.verticalCenter: parent.verticalCenter
			width: parent.width
			height: drag.containsMouse || drag.pressed ? 8 : 6
			radius: height / 2
			color: Config.surfaceGroup
			Behavior on height { NumberAnimation { duration: Config.animFast } }

			Rectangle {
				height: parent.height
				radius: height / 2
				width: Math.max(height, parent.width * sl.shown)
				color: Config.accent
			}
		}

		Rectangle {
			x: sl.shown * (sl.width - width)
			anchors.verticalCenter: parent.verticalCenter
			width: 14
			height: 14
			radius: 7
			color: Config.fg
			visible: drag.containsMouse || drag.pressed
		}

		MouseArea {
			id: drag
			anchors.fill: parent
			hoverEnabled: true
			cursorShape: Qt.PointingHandCursor
			property real live: 0

			function at(x: real): real { return Math.max(0, Math.min(1, x / width)); }

			onPressed: mouse => { live = at(mouse.x); sl.moved(live); }
			onPositionChanged: mouse => { if (pressed) { live = at(mouse.x); sl.moved(live); } }
			onWheel: wheel => sl.moved(Math.max(0, Math.min(1, sl.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))))
		}
	}

	// Circular progress.
	component Ring: Canvas {
		id: ring
		property real value: 0
		property color tint: Config.accent
		property real thickness: 4

		onValueChanged: requestPaint()
		onTintChanged: requestPaint()
		onWidthChanged: requestPaint()

		onPaint: {
			const ctx = getContext("2d");
			ctx.reset();
			const r = Math.min(width, height) / 2 - thickness / 2;
			if (r <= 0) return;
			ctx.lineWidth = thickness;
			ctx.lineCap = "round";
			ctx.strokeStyle = Qt.alpha(Config.fg, 0.12);
			ctx.beginPath();
			ctx.arc(width / 2, height / 2, r, 0, Math.PI * 2);
			ctx.stroke();
			if (value > 0) {
				ctx.strokeStyle = tint;
				ctx.beginPath();
				ctx.arc(width / 2, height / 2, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.min(1, value));
				ctx.stroke();
			}
		}
	}

	// Sparkline tile.
	component Graph: Card {
		id: g
		property string icon
		property string name
		property string readout
		property var series: []
		property real max: 100      // 0 = scale to the largest sample
		property color tint: Config.accent

		Layout.fillWidth: true
		Layout.preferredWidth: 1
		Layout.preferredHeight: 124

		Canvas {
			id: spark
			anchors.fill: parent
			anchors.topMargin: 46
			anchors.bottomMargin: 10
			anchors.leftMargin: 12
			anchors.rightMargin: 12

			Connections {
				target: g
				function onSeriesChanged() { spark.requestPaint(); }
				function onTintChanged() { spark.requestPaint(); }
			}

			onPaint: {
				const ctx = getContext("2d");
				ctx.reset();

				// Faint lines at the bottom, half way and the top.
				ctx.strokeStyle = Qt.alpha(Config.fg, 0.07);
				ctx.lineWidth = 1;
				for (const part of [0, 0.5, 1]) {
					const ly = Math.round((height - 1) * part) + 0.5;
					ctx.beginPath();
					ctx.moveTo(0, ly);
					ctx.lineTo(width, ly);
					ctx.stroke();
				}

				const s = g.series;
				if (!s || s.length < 2) return;
				const top = g.max > 0 ? g.max : Math.max(1024, ...s);
				const step = width / (SysStats.length - 1);
				const x0 = width - (s.length - 1) * step;
				const y = v => height - (v / top) * (height - 2) - 1;

				ctx.beginPath();
				ctx.moveTo(x0, height);
				for (let i = 0; i < s.length; i++) ctx.lineTo(x0 + i * step, y(s[i]));
				ctx.lineTo(width, height);
				ctx.closePath();
				const wash = ctx.createLinearGradient(0, 0, 0, height);
				wash.addColorStop(0, Qt.alpha(g.tint, 0.38));
				wash.addColorStop(1, Qt.alpha(g.tint, 0.04));
				ctx.fillStyle = wash;
				ctx.fill();

				ctx.beginPath();
				for (let i = 0; i < s.length; i++) {
					if (i === 0) ctx.moveTo(x0, y(s[0]));
					else ctx.lineTo(x0 + i * step, y(s[i]));
				}
				ctx.lineWidth = 1.5;
				ctx.strokeStyle = g.tint;
				ctx.stroke();
			}
		}

		RowLayout {
			anchors.top: parent.top
			anchors.left: parent.left
			anchors.right: parent.right
			anchors.margins: 12
			spacing: 7

			Label { text: g.icon; color: g.tint; font.pixelSize: Config.fontSize - 1 }
			Label { text: g.name; color: Config.fgDim; font.pixelSize: Config.fontSize - 1 }
			Item { Layout.fillWidth: true }
			Label { text: g.readout; font.bold: true; font.pixelSize: Config.fontSize + 3; font.features: ({ "tnum": 1 }) }
		}
	}

	// Rounded tile, optionally clickable.
	component Card: Rectangle {
		id: card
		signal clicked()
		property bool clickable: false
		default property alias content: inner.data

		radius: 14
		color: tap.containsMouse && card.clickable ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
		Behavior on color { ColorAnimation { duration: Config.animFast } }

		MouseArea {
			id: tap
			anchors.fill: parent
			hoverEnabled: card.clickable
			cursorShape: card.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
			onClicked: card.clicked()
		}

		Item {
			id: inner
			anchors.fill: parent
		}
	}

	component Badge: Rectangle {
		property string icon
		property color tint: Config.accent

		Layout.preferredWidth: 32
		Layout.preferredHeight: 32
		radius: 10
		color: Qt.alpha(tint, 0.18)

		Label {
			anchors.centerIn: parent
			text: parent.icon
			color: parent.tint
		}
	}

	// Small chip; one with an onClicked handler opens the menu behind it.
	component Stat: Rectangle {
		id: st
		property string icon
		property string text
		property color tint: Config.accent
		signal clicked()

		Layout.preferredHeight: 26
		Layout.preferredWidth: Math.min(180, statRow.implicitWidth + 20)
		radius: 13
		color: stTap.containsMouse ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
		Behavior on color { ColorAnimation { duration: Config.animFast } }

		MouseArea {
			id: stTap
			anchors.fill: parent
			hoverEnabled: true
			cursorShape: Qt.PointingHandCursor
			onClicked: st.clicked()
		}

		RowLayout {
			id: statRow
			anchors.fill: parent
			anchors.leftMargin: 10
			anchors.rightMargin: 10
			spacing: 6

			Label { text: st.icon; color: st.tint; font.pixelSize: Config.fontSize - 2 }
			Label {
				Layout.fillWidth: true
				Layout.minimumWidth: 0
				text: st.text
				font.pixelSize: Config.fontSize - 2
				elide: Text.ElideRight
			}
		}
	}

	// Pill button: icon, optional text.
	component Chip: MouseArea {
		id: chip
		property string icon
		property string text
		property bool active: false
		// What it is drawn on decides its own colour: lighter on a card, where
		// the card's own would leave it invisible.
		property color base: Config.surfaceGroup

		implicitHeight: 28
		implicitWidth: chipRow.implicitWidth + 20
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor

		Behavior on implicitWidth { NumberAnimation { duration: Config.animMed; easing.type: Easing.OutCubic } }

		Rectangle {
			anchors.fill: parent
			radius: height / 2
			color: chip.active ? Config.accent
				: chip.containsMouse ? Config.hover(chip.base) : chip.base
			Behavior on color { ColorAnimation { duration: Config.animFast } }
		}

		Row {
			id: chipRow
			anchors.centerIn: parent
			spacing: 6

			Label {
				visible: chip.icon !== ""
				text: chip.icon
				color: chip.active ? Config.bg : Config.fg
				font.pixelSize: Config.fontSize - 1
			}

			Label {
				visible: chip.text !== ""
				text: chip.text
				color: chip.active ? Config.bg : Config.fg
				font.pixelSize: Config.fontSize - 2
				font.bold: chip.active
			}
		}
	}

	// Round icon button.
	component Round: MouseArea {
		id: rb
		property string icon
		property int size: 36
		property bool filled: false
		property bool active: false
		// As for Chip: lighter when it sits on a card.
		property color base: Config.surfaceGroup

		implicitWidth: size
		implicitHeight: size
		hoverEnabled: true
		cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
		opacity: enabled ? 1 : 0.35

		Rectangle {
			anchors.fill: parent
			radius: width / 2
			scale: rb.pressed ? 0.9 : 1
			color: rb.filled ? Config.accent
				: rb.active ? Qt.alpha(Config.accent, 0.25)
				: rb.containsMouse ? Config.hover(rb.base) : rb.base
			Behavior on scale { NumberAnimation { duration: Config.animFast } }
			Behavior on color { ColorAnimation { duration: Config.animFast } }
		}

		Label {
			anchors.centerIn: parent
			text: rb.icon
			color: rb.filled ? Config.bg : rb.active ? Config.accent : Config.fg
			font.pixelSize: rb.size * 0.36
		}
	}

	// One way of ending the session. A `confirm` one turns into "Confirm?"
	// on the first click and acts on the second, and forgets after a moment.
	component SessionButton: MouseArea {
		id: sb
		property string icon
		property string name
		property bool confirm: false
		property bool risky: false
		property bool armed: false
		signal confirmed()

		implicitWidth: 86
		implicitHeight: 74
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor

		onClicked: {
			if (sb.confirm && !sb.armed) {
				sb.armed = true;
				disarm.restart();
				return;
			}
			sb.armed = false;
			sb.confirmed();
		}

		Timer {
			id: disarm
			interval: 3000
			onTriggered: sb.armed = false
		}

		readonly property color fill: sb.armed ? (sb.risky ? Config.red : Config.accent) : Config.surfaceGroup
		readonly property color ink: sb.armed ? Config.bg : sb.risky ? Config.red : Config.fg

		Rectangle {
			anchors.fill: parent
			radius: Config.radius
			scale: sb.pressed ? 0.95 : 1
			color: sb.containsMouse ? Config.hover(sb.fill) : sb.fill
			Behavior on color { ColorAnimation { duration: Config.animFast } }
			Behavior on scale { NumberAnimation { duration: Config.animFast } }
		}

		Column {
			anchors.centerIn: parent
			spacing: 6

			Label {
				anchors.horizontalCenter: parent.horizontalCenter
				text: sb.icon
				color: sb.ink
				font.pixelSize: Config.fontSize + 5
			}

			Label {
				anchors.horizontalCenter: parent.horizontalCenter
				text: sb.armed ? "Confirm?" : sb.name
				color: sb.ink
				font.pixelSize: Config.fontSize - 3
			}
		}
	}

	// Small quick-setting tile; the wide ones are IslandTile.qml.
	component Toggle: MouseArea {
		id: tg
		property string icon
		property string text
		property bool on: false
		property bool danger: false

		// Has a menu behind it: an arrow in the corner opens it, as does a
		// right-click anywhere on the tile.
		property bool hasMore: false
		signal more()

		TapHandler {
			acceptedButtons: Qt.RightButton
			enabled: tg.hasMore
			onTapped: tg.more()
		}

		Layout.fillWidth: true
		Layout.preferredWidth: 1
		Layout.preferredHeight: 58
		hoverEnabled: true
		cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
		opacity: enabled ? 1 : 0.4

		readonly property color fill: tg.danger ? Config.red
			: tg.on ? Qt.tint(Config.surfaceGroup, Qt.alpha(Config.accent, 0.22)) : Config.surfaceGroup
		readonly property color ink: tg.danger ? Config.bg : tg.on ? Config.accent : Config.fg

		Rectangle {
			anchors.fill: parent
			radius: 14
			scale: tg.pressed ? 0.95 : 1
			color: tg.containsMouse ? Config.hover(tg.fill) : tg.fill
			Behavior on color { ColorAnimation { duration: Config.animFast } }
			Behavior on scale { NumberAnimation { duration: Config.animFast } }
		}

		Column {
			anchors.centerIn: parent
			width: parent.width - 8
			spacing: 4

			Label {
				anchors.horizontalCenter: parent.horizontalCenter
				text: tg.icon
				color: tg.ink
				font.pixelSize: Config.fontSize + 3
			}

			Label {
				width: parent.width
				horizontalAlignment: Text.AlignHCenter
				text: tg.text
				color: tg.danger ? Config.bg : tg.on ? Config.fg : Config.fgDim
				font.pixelSize: Config.fontSize - 3
				elide: Text.ElideRight
			}
		}

		MouseArea {
			anchors.top: parent.top
			anchors.right: parent.right
			width: 22
			height: 22
			visible: tg.hasMore
			hoverEnabled: true
			cursorShape: Qt.PointingHandCursor
			onClicked: tg.more()

			Rectangle {
				anchors.fill: parent
				anchors.margins: 3
				radius: width / 2
				color: parent.containsMouse ? Qt.alpha(tg.ink, 0.15) : "transparent"
			}

			Label {
				anchors.centerIn: parent
				text: Config.icons.chevronRight
				color: tg.ink
				opacity: 0.7
				font.pixelSize: Config.fontSize - 6
			}
		}
	}
}
