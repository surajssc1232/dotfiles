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
// While music plays, its cover spins in a circle on the left; hovering it
// opens the player (cover, track, seek, controls), and it folds back into
// the circle when the pointer leaves. Click it to play/pause, scroll for
// next/previous. While the island is tucked away the cover lets clicks
// through; push the pointer to the top edge to get at it.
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
		: root.mediaOpen ? "media"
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

	// The player's width, shared by the island's size and its content.
	readonly property int mediaWidth: 350

	readonly property bool isNotification: Island.flash?.kind === "notification"

	// A notification's own buttons, bar the default one (that is a click on
	// the notification itself).
	readonly property var flashActions: root.isNotification
		? (Island.flash?.notification?.actions ?? []).filter(a => a.identifier !== "default" && a.text).slice(0, 3)
		: []

	readonly property size target: {
		if (root.tucked) return Qt.size(120, 12);
		switch (root.mode) {
		case "expanded": return Qt.size(500, Island.page === "controls" ? 520 : 400);
		case "media": return Qt.size(root.mediaWidth, cardCol.implicitHeight + 28);
		case "osd": return Qt.size(290, 40);
		case "flash": return root.isNotification
			? Qt.size(420, root.flashActions.length ? 96 : 56) : Qt.size(320, 46);
		case "recording": return Qt.size(210, 36);
		case "rebuild": return Qt.size(350, 46);
		case "timer": return Qt.size(230, 36);
		case "stopwatch": return Qt.size(200, 36);
		default: return Qt.size(idleRow.implicitWidth + 36, 34);
		}
	}

	// Always on the overlay layer (a layer surface cannot be moved between
	// layers once mapped), so over a fullscreen window it hides itself unless
	// it has something to say: a resting clock never sits over a video, but
	// a volume change or an alert still shows.
	readonly property bool hot: root.mode === "expanded" || root.mode === "media" || root.mode === "osd"
		|| root.mode === "flash" || root.mode === "recording"
	readonly property bool fullscreen: ToplevelManager.activeToplevel?.fullscreen ?? false
	readonly property bool hidden: root.fullscreen && !root.hot

	// At the top centre, over the windows: it reserves no space, so windows
	// keep the whole screen.
	anchors.top: true
	exclusionMode: ExclusionMode.Ignore

	implicitWidth: 1000
	implicitHeight: 560

	color: "transparent"

	// ---- auto-hide ----
	// Tucks up out of sight once it has had nothing to show for a moment, and
	// drops back down for anything it has to say, or when the pointer is
	// pushed against the top edge above it.
	property int openPopups: 0
	readonly property bool hovering: hover.hovered || mediaHover.hovered || bubbleHover.hovered || edgeHover.hovered
	readonly property bool needed: !Config.islandAutoHide || root.hovering || root.openPopups > 0
		|| root.mode === "expanded" || root.mode === "media" || root.mode === "osd"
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
	// Tucked away, only a strip along the top edge, to bring it back: the
	// cover left spinning there is just a picture, so the browser tabs (or
	// whatever else is) under it can be clicked.
	mask: Region {
		item: root.hidden || root.tucked ? null : island

		Region { item: bubble.visible && !root.hidden && !root.tucked ? bubble : null }
		Region { item: mediaBubble.visible && !root.hidden && !root.tucked ? mediaBubble : null }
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

	// Lyrics are fetched and followed while something plays, so the player
	// card has them ready when it opens.
	Binding {
		target: Lyrics
		property: "wanted"
		value: true
		when: Config.lyrics && (Island.player?.isPlaying ?? false)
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
		// Shifted left while the bubble is out, so the pair stays centred.
		// Shifted while a bubble is out on either side, so the group stays centred.
		anchors.horizontalCenterOffset: ((mediaBubble.shown ? mediaBubble.width + 8 : 0)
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
				case "media":
					return;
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
				spacing: 8

				// Workspaces on this monitor; click one to go there.
				Row {
					visible: Niri.available
					spacing: 2

					Repeater {
						model: Niri.on(root.screen?.name ?? "")

						MouseArea {
							id: wsDot
							required property var modelData

							width: Math.max(18, wsLabel.implicitWidth + 10)
							height: 20
							cursorShape: Qt.PointingHandCursor
							hoverEnabled: true
							onClicked: Niri.focus(wsDot.modelData)

							Rectangle {
								anchors.fill: parent
								radius: height / 2
								color: wsDot.modelData.active ? Qt.alpha(Config.accent, 0.28)
									: wsDot.containsMouse ? Config.hover(Config.bg) : "transparent"
								border.width: wsDot.modelData.urgent ? 1 : 0
								border.color: Config.red
								Behavior on color { ColorAnimation { duration: Config.animFast } }
							}

							Label {
								id: wsLabel
								anchors.centerIn: parent
								text: wsDot.modelData.name || wsDot.modelData.idx
								color: wsDot.modelData.active ? Config.accent
									: wsDot.modelData.windows.length ? Config.fg : Config.fgDim
								font.bold: wsDot.modelData.active
								font.pixelSize: Config.fontSize - 2
							}
						}
					}
				}

				Dot { visible: Niri.available }

				Label {
					text: Qt.formatTime(clock.date, Config.clockFormat)
					font.bold: true
				}

				Dot {}

				Label {
					text: Qt.formatDate(clock.date, Config.dateFormat)
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 1
				}

				Dot { visible: Weather.valid }

				Label {
					visible: Weather.valid
					text: Weather.icon + " " + Math.round(Weather.temperature) + "°"
					color: Config.fg
					font.pixelSize: Config.fontSize - 1
				}

				Label {
					visible: Island.laptop
					text: (Island.charging ? Config.icons.charging + " " : "") + Island.batteryPercent + "%"
					color: Island.batteryPercent <= 15 && !Island.charging ? Config.red : Config.fgDim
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
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 1
					font.features: ({ "tnum": 1 })
				}
			}
		}

		// ---------- media ----------
		// Hovering the cover on the left turns the island itself into the
		// player, with the same morph as a notification arriving.
		Face {
			id: mediaCard
			on: root.mode === "media"
			readonly property var p: Island.player

			ColumnLayout {
				id: cardCol
				// Laid out at full width throughout, so nothing reflows while
				// the card is still growing.
				anchors.left: parent.left
				anchors.top: parent.top
				anchors.margins: 14
				width: root.mediaWidth - 28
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
							text: mediaCard.p?.identity ?? ""
							color: Config.accent
							font.pixelSize: Config.fontSize - 4
							font.capitalization: Font.AllUppercase
							font.letterSpacing: 1
							elide: Text.ElideRight
						}

						Label {
							Layout.fillWidth: true
							text: mediaCard.p?.trackTitle || "Unknown"
							font.bold: true
							wrapMode: Text.Wrap
							maximumLineCount: 2
							elide: Text.ElideRight
						}

						Label {
							Layout.fillWidth: true
							text: mediaCard.p?.trackArtist ?? ""
							visible: text !== ""
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 2
							elide: Text.ElideRight
						}

						Item { Layout.fillHeight: true }

						Bars {
							Layout.preferredWidth: 40
							Layout.preferredHeight: 14
							playing: mediaCard.p?.isPlaying ?? false
							count: 7
						}
					}
				}

				ColumnLayout {
					Layout.fillWidth: true
					spacing: 1
					visible: mediaCard.p?.lengthSupported ?? false

					Slider {
						Layout.fillWidth: true
						value: mediaCard.p && mediaCard.p.length > 0 ? mediaCard.p.position / mediaCard.p.length : 0
						enabled: mediaCard.p?.canSeek ?? false
						onMoved: v => { if (mediaCard.p) mediaCard.p.position = v * mediaCard.p.length; }
					}

					RowLayout {
						Layout.fillWidth: true

						Label {
							text: Island.format((mediaCard.p?.position ?? 0) * 1000)
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 4
							font.features: ({ "tnum": 1 })
						}

						Item { Layout.fillWidth: true }

						Label {
							text: "-" + Island.format(((mediaCard.p?.length ?? 0) - (mediaCard.p?.position ?? 0)) * 1000)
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
						active: mediaCard.p?.shuffle ?? false
						enabled: mediaCard.p?.shuffleSupported ?? false
						onClicked: mediaCard.p.shuffle = !mediaCard.p.shuffle
					}

					Round {
						icon: Config.icons.prev
						size: 34
						enabled: mediaCard.p?.canGoPrevious ?? false
						onClicked: mediaCard.p.previous()
					}

					Round {
						icon: mediaCard.p?.isPlaying ? Config.icons.pause : Config.icons.play
						size: 42
						filled: true
						enabled: mediaCard.p?.canTogglePlaying ?? false
						onClicked: mediaCard.p.togglePlaying()
					}

					Round {
						icon: Config.icons.next
						size: 34
						enabled: mediaCard.p?.canGoNext ?? false
						onClicked: mediaCard.p.next()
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

		// ---------- flash ----------
		Face {
			on: root.mode === "flash"

			RowLayout {
				anchors.left: parent.left
				anchors.right: parent.right
				anchors.top: parent.top
				height: root.isNotification ? 56 : parent.height
				anchors.leftMargin: root.isNotification ? 9 : 14
				anchors.rightMargin: 18
				spacing: 10

				Rectangle {
					Layout.preferredWidth: root.isNotification ? 38 : 26
					Layout.preferredHeight: Layout.preferredWidth
					radius: width / 2
					color: Qt.alpha(flashTint.color, 0.18)
					clip: true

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
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: 0

					Label {
						width: parent.width
						text: Island.flash?.title ?? ""
						font.bold: true
						font.pixelSize: Config.fontSize - (root.isNotification ? 0 : 1)
						elide: Text.ElideRight
					}

					Label {
						width: parent.width
						text: Island.flash?.detail ?? ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 3
						elide: Text.ElideRight
						maximumLineCount: 1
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
				anchors.leftMargin: 56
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
			fadeDelay: 120

			ColumnLayout {
				anchors.fill: parent
				anchors.margins: 16
				spacing: 12

				// Tabs and close.
				RowLayout {
					Layout.fillWidth: true
					spacing: 6

					Repeater {
						model: [
							{ id: "home", icon: "\uf015", name: "Home" },
							{ id: "controls", icon: Config.icons.mixer, name: "Controls" },
							{ id: "timer", icon: Config.icons.clockFace, name: "Timer" },
							{ id: "system", icon: Config.icons.cpu, name: "System" }
						]

						delegate: Chip {
							required property var modelData
							icon: modelData.icon
							text: Island.page === modelData.id ? modelData.name : ""
							active: Island.page === modelData.id
							onClicked: Island.page = modelData.id
						}
					}

					Item { Layout.fillWidth: true }

					Chip {
						icon: Config.icons.lock
						onClicked: root.lock()
					}

					Chip {
						icon: Config.icons.power
						onClicked: root.openSession()
					}

					Chip {
						icon: Config.icons.close
						onClicked: Island.expanded = false
					}
				}

				// Pages, cross-faded.
				Item {
					Layout.fillWidth: true
					Layout.fillHeight: true

					HomePage { on: Island.page === "home" }
					ControlsPage { on: Island.page === "controls" }
					TimerPage { on: Island.page === "timer" }
					SystemPage { on: Island.page === "system" }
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
	// Media: a spinning cover on the left while something plays, and the
	// player itself while the pointer is over it
	// ================================================================
	// The visualizer: bars around the cover that move with the music,
	// mirrored left and right, low notes at the top. Behind the cover.
	Canvas {
		id: ring

		readonly property real inner: mediaBubble.width / 2 + 2
		readonly property real reach: 10

		width: (inner + reach) * 2 + 4
		height: width
		x: mediaBubble.x + mediaBubble.width / 2 - width / 2
		y: mediaBubble.y + mediaBubble.height / 2 - height / 2
		scale: mediaBubble.scale
		opacity: mediaBubble.opacity
		visible: mediaBubble.visible && Visualizer.levels.length > 0

		Connections {
			target: Visualizer
			function onLevelsChanged() { ring.requestPaint(); }
		}

		onPaint: {
			const ctx = getContext("2d");
			ctx.reset();
			const l = Visualizer.levels;
			const n = l.length;
			if (!n) return;
			const cx = width / 2, cy = height / 2;
			const total = n * 2;
			ctx.lineCap = "round";
			ctx.lineWidth = 2.4;
			for (let i = 0; i < total; i++) {
				// Band i on the right half, mirrored on the left.
				const band = i < n ? i : total - 1 - i;
				const v = Math.min(1, l[band]);
				const a = -Math.PI / 2 + (i + 0.5) / total * Math.PI * 2;
				const r0 = ring.inner;
				const r1 = r0 + 1.5 + v * ring.reach;
				ctx.strokeStyle = Qt.alpha(Config.accent, 0.35 + v * 0.65);
				ctx.beginPath();
				ctx.moveTo(cx + Math.cos(a) * r0, cy + Math.sin(a) * r0);
				ctx.lineTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1);
				ctx.stroke();
			}
		}
	}

	Rectangle {
		id: mediaBubble

		// Stays while its player is open, so pausing from it does not pull
		// the player away from under the pointer.
		readonly property bool shown: !!Island.player && ((Island.player.isPlaying ?? false) || root.mediaOpen)
			&& root.mode !== "expanded"

		// Beside the island; while the island is tucked away, alone at the
		// top centre. It moves between the two with the island's morph, and
		// follows the island exactly the rest of the time.
		// While moving, it heads for where the island will end up, not where
		// the growing island is at that moment.
		x: root.tucked ? (parent.width - width) / 2
			: mediaBubble.moving ? parent.width / 2 + island.anchors.horizontalCenterOffset - root.target.width / 2 - width - 8
			: island.x - width - 8
		y: root.tucked ? 12 : Config.barMargin
		property bool moving: false
		Behavior on x {
			enabled: mediaBubble.moving
			NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
		}
		Behavior on y {
			enabled: mediaBubble.moving
			NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
		}
		Timer {
			id: bubbleMove
			interval: Config.growIn
			onTriggered: mediaBubble.moving = false
		}
		Connections {
			target: root
			function onTuckedChanged() {
				mediaBubble.moving = true;
				bubbleMove.restart();
			}
		}
		width: 38
		height: 38
		radius: width / 2
		color: Config.bg
		border.width: 1
		border.color: root.mediaOpen ? Config.accent : Config.border

		visible: opacity > 0
		opacity: shown && !root.hidden ? 1 : 0
		scale: shown ? 1 : 0.4
		Behavior on opacity { NumberAnimation { duration: mediaBubble.shown ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic } }
		Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on border.color { ColorAnimation { duration: Config.animFast } }

		Cover {
			anchors.centerIn: parent
			width: parent.width - 6
			height: width
			radius: width / 2
			spin: Island.player?.isPlaying ?? false
			// Thumps with the bass.
			scale: 1 + Visualizer.bass * 0.08
		}

		HoverHandler { id: mediaHover }

		MouseArea {
			anchors.fill: parent
			cursorShape: Qt.PointingHandCursor
			onClicked: if (Island.player?.canTogglePlaying) Island.player.togglePlaying()
			onWheel: wheel => {
				const p = Island.player;
				if (!p) return;
				if (wheel.angleDelta.y < 0 && p.canGoNext) p.next();
				else if (wheel.angleDelta.y > 0 && p.canGoPrevious) p.previous();
			}
		}
	}

	// ---- lyrics beside the cover ----
	// While the island is tucked away and the cover sits alone at the top
	// centre: the line being sung, under it, as faint text with a shadow.
	Item {
		id: tuckedLyric

		readonly property string line: Config.lyrics && Lyrics.lines.length
			? (Lyrics.lines[Lyrics.index]?.text ?? "") : ""
		readonly property bool wanted: root.tucked && mediaBubble.shown && !root.hidden && line !== ""

		// Centred under the cover, clear of the visualizer ring.
		width: Math.min(lyricText.implicitWidth, parent.width - 16)
		x: mediaBubble.x + mediaBubble.width / 2 - width / 2
		y: mediaBubble.y + mediaBubble.height + 14
		height: lyricText.implicitHeight

		visible: opacity > 0
		// Kept quiet, so it reads as a caption rather than a headline.
		opacity: wanted ? 0.6 : 0
		Behavior on opacity { NumberAnimation { duration: tuckedLyric.wanted ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic } }

		layer.enabled: true
		layer.effect: MultiEffect {
			shadowEnabled: true
			shadowColor: "#000000"
			shadowOpacity: 1
			shadowBlur: 0.9
			blurMax: 24
			shadowScale: 1.04
			shadowVerticalOffset: 2
		}

		Label {
			id: lyricText
			width: parent.width
			text: tuckedLyric.line
			color: "white"
			font.pixelSize: Config.fontSize
			font.bold: true
			elide: Text.ElideRight
			transformOrigin: Item.Center

			horizontalAlignment: Text.AlignHCenter
			// Each new line arrives the island's way.
			onTextChanged: lyricIn.restart()
			ParallelAnimation {
				id: lyricIn
				NumberAnimation { target: lyricText; property: "opacity"; from: 0; to: 1; duration: Config.growFadeIn; easing.type: Easing.OutCubic }
				NumberAnimation { target: lyricText; property: "scale"; from: 0.92; to: 1; duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
			}
		}
	}

	// Open while the pointer is on the cover or the card, and a moment after
	// it leaves, so crossing the gap between them does not close it.
	readonly property bool mediaWanted: mediaBubble.shown
		&& (mediaHover.hovered || (root.mediaOpen && hover.hovered))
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

		Scroller {
			spacing: 10

			// Clock and weather.
			RowLayout {
				Layout.fillWidth: true
				spacing: 12

				// Clock: opens the calendar.
				MouseArea {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					implicitHeight: clockCol.implicitHeight
					cursorShape: Qt.PointingHandCursor
					onClicked: root.openCalendar()

					Column {
						id: clockCol
						width: parent.width
						spacing: 0

						Label {
							text: Qt.formatTime(clock.date, "hh:mm")
							font.pixelSize: 44
							font.bold: true
							font.features: ({ "tnum": 1 })
						}

						Label {
							text: Qt.formatDate(clock.date, "dddd, d MMMM") + "  " + Config.icons.chevronRight
							color: Config.fgDim
						}

						// The focused window, as the bar's title showed it.
						Label {
							width: parent.width
							readonly property var focusedWin: ToplevelManager.activeToplevel
							text: Config.icons.window + "  " + (focusedWin ? (focusedWin.title || focusedWin.appId || "") : "Desktop")
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 3
							elide: Text.ElideRight
							topPadding: 4
						}
					}
				}

				// Weather: opens the full weather panel.
				Card {
					Layout.preferredWidth: 190
					Layout.preferredHeight: 78
					visible: Weather.valid
					clickable: true
					onClicked: root.openWeather()

					RowLayout {
						anchors.fill: parent
						anchors.margins: 10
						spacing: 10

						Label {
							text: Weather.icon
							font.pixelSize: 30
							color: Config.yellow
						}

						Column {
							Layout.fillWidth: true
							Layout.minimumWidth: 0

							Label {
								text: Math.round(Weather.temperature) + "°"
									+ (Weather.forecast.length
										? "  " + Math.round(Weather.forecast[0].max) + "° / " + Math.round(Weather.forecast[0].min) + "°"
										: "")
								font.bold: true
							}

							Label {
								width: parent.width
								text: Weather.summary
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 2
								elide: Text.ElideRight
							}

							Label {
								width: parent.width
								text: Weather.place
								visible: text !== ""
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
								elide: Text.ElideRight
							}
						}
					}
				}
			}

			// Today's events: opens the calendar.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 52
				clickable: true
				onClicked: root.openCalendar()

				RowLayout {
					anchors.fill: parent
					anchors.margins: 10
					spacing: 10

					Badge { icon: Config.icons.calendar; tint: Config.blue }

					Column {
						Layout.fillWidth: true
						Layout.minimumWidth: 0

						Label {
							width: parent.width
							text: today.length ? today[0].title : "Nothing else today"
							font.pixelSize: Config.fontSize - 1
							elide: Text.ElideRight
						}

						Label {
							width: parent.width
							text: today.length
								? (today[0].time || "All day") + (today.length > 1 ? "  ·  +" + (today.length - 1) + " more" : "")
								: "No upcoming events"
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 3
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
				Layout.preferredHeight: 52
				clickable: true
				onClicked: {
					Island.expanded = false;
					Launcher.show("*");
				}

				RowLayout {
					anchors.fill: parent
					anchors.margins: 10
					spacing: 10

					Badge { icon: Config.icons.todo; tint: Config.green }

					Column {
						Layout.fillWidth: true
						Layout.minimumWidth: 0

						Label {
							width: parent.width
							text: todoCard.next?.text ?? "Nothing to do"
							textFormat: Text.PlainText
							font.pixelSize: Config.fontSize - 1
							elide: Text.ElideRight
						}

						Label {
							width: parent.width
							text: !todoCard.next ? "Click to add a to-do or reminder"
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
						onClicked: Reminders.toggle(todoCard.next.id)
					}
				}
			}

			// Latest notification.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 52
				clickable: true
				onClicked: root.openNotifs()

				RowLayout {
					anchors.fill: parent
					anchors.margins: 10
					spacing: 10

					Badge { icon: Notifs.dnd ? Config.icons.bellOff : Config.icons.bell; tint: Config.accent }

					Column {
						Layout.fillWidth: true
						Layout.minimumWidth: 0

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

			Item { Layout.fillHeight: true }
		}
	}

	// Everything the old control centre had, in the island's own tiles. A
	// tile with an arrow has a menu: the arrow or a right-click opens it.
	component ControlsPage: Face {
		Scroller {
			spacing: 10

			GridLayout {
				Layout.fillWidth: true
				columns: 5
				rowSpacing: 8
				columnSpacing: 8

				// ---- connections ----
				Toggle {
					icon: Network.wifiEnabled ? Config.icons.wifi : Config.icons.wifiOff
					text: Network.connected ? Network.activeSsid : "Wi-Fi"
					on: Network.wifiEnabled
					hasMore: true
					onClicked: Network.setWifiEnabled(!Network.wifiEnabled)
					onMore: root.openWifi()
				}

				Toggle {
					icon: Config.icons.bluetooth
					text: Bt.connectedDevices.length ? Bt.label(Bt.connectedDevices[0]) : "Bluetooth"
					on: Bt.enabled
					enabled: Bt.available
					hasMore: true
					onClicked: Bt.setEnabled(!Bt.enabled)
					onMore: root.openBluetooth()
				}

				Toggle {
					icon: Config.icons.plane
					text: "Airplane"
					on: Island.airplane
					onClicked: Island.toggleAirplane()
				}

				Toggle {
					icon: Notifs.dnd ? Config.icons.bellOff : Config.icons.bell
					text: "Silent"
					on: Notifs.dnd
					hasMore: true
					onClicked: Notifs.toggleDnd()
					onMore: root.openNotifs()
				}

				Toggle {
					icon: Config.icons.nightLight
					text: (NightLight.auto ? "Auto " : "")
						+ (NightLight.enabled ? NightLight.temperature + "K" : NightLight.auto ? "off" : "Night")
					on: NightLight.enabled
					onClicked: NightLight.toggle()

					// Right-click: on from sunset to sunrise by itself.
					TapHandler {
						acceptedButtons: Qt.RightButton
						onTapped: NightLight.setAuto(!NightLight.auto)
					}
				}

				// ---- system ----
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
					icon: Power.icon(Power.profile)
					text: Power.available ? Power.title(Power.profile) : "Power"
					on: Power.profile === "performance"
					enabled: Power.available && Power.profiles.length > 0
					hasMore: true
					onClicked: root.openPower()
					onMore: root.openPower()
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
					icon: Config.icons.lyrics
					text: "Lyrics"
					on: Lyrics.shown
					enabled: Config.lyrics
					onClicked: Lyrics.toggle()
				}

				// ---- desktop ----
				Toggle {
					icon: Config.icons.image
					text: "Wallpaper"
					hasMore: true
					onClicked: root.openWallpaper()
					onMore: root.openWallpaper()
				}

				Toggle {
					icon: Config.icons.palette
					text: Config.theme.name ?? "Colors"
					hasMore: true
					onClicked: root.openThemes()
					onMore: root.openThemes()
				}

				Toggle {
					icon: Config.icons.cpu
					text: "Processes"
					hasMore: true
					onClicked: root.openProcesses()
					onMore: root.openProcesses()
				}

				Toggle {
					icon: Config.icons.clipboard
					text: "Clipboard"
					onClicked: {
						Island.expanded = false;
						Clipboard.show();
					}
				}

				Toggle {
					icon: Config.icons.apps
					text: "Icons"
					on: Desktop.enabled
					onClicked: Desktop.toggle()
				}
			}

			// ---- sliders ----
			SliderRow {
				icon: root.sinkAudio?.muted ? Config.icons.volMute : Config.icons.volHigh
				value: (root.sinkAudio?.volume ?? 0) / Config.volumeMax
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

			SliderRow {
				icon: root.sourceAudio?.muted ? Config.icons.micOff : Config.icons.mic
				value: root.sourceAudio?.volume ?? 0
				readout: Math.round((root.sourceAudio?.volume ?? 0) * 100) + "%"
				hasMore: true
				onIconClicked: if (root.sourceAudio) root.sourceAudio.muted = !root.sourceAudio.muted
				onMore: root.openMixer()
				onMoved: v => { if (root.sourceAudio) root.sourceAudio.volume = v; }
			}

			SliderRow {
				visible: Brightness.available
				icon: Config.icons.brightness
				value: Brightness.percent / 100
				readout: Brightness.percent + "%"
				onMoved: v => Brightness.set(v * 100)
			}

			SliderRow {
				visible: MonitorBrightness.available
				icon: Config.icons.display
				value: MonitorBrightness.percent / 100
				readout: MonitorBrightness.percent + "%"
				onMoved: v => MonitorBrightness.set(v * 100)
			}

			// Night light warmth. Dragging it is asking for night light, so it
			// turns it on; the icon switches it off again.
			SliderRow {
				readonly property int span: Config.nightTempMax - Config.nightTempMin
				icon: Config.icons.nightLight
				value: (Config.nightTempMax - NightLight.temperature) / span
				readout: NightLight.enabled ? NightLight.temperature + "K" : "off"
				onIconClicked: NightLight.toggle()
				onMoved: v => {
					NightLight.setTemperature(Config.nightTempMax - v * span);
					NightLight.setEnabled(true);
				}
			}

			Item { Layout.fillHeight: true }
		}
	}

	component TimerPage: Face {
		RowLayout {
			anchors.fill: parent
			spacing: 14

			// Countdown.
			Card {
				Layout.fillWidth: true
				Layout.fillHeight: true

				ColumnLayout {
					anchors.fill: parent
					anchors.margins: 12
					spacing: 8

					Label {
						text: Island.pomodoro
							? (Island.pomodoroBreak ? "Break" : "Focus") + "  ·  " + Island.pomodoroRounds + " done"
							: "Timer"
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 2
					}

					Item {
						Layout.fillWidth: true
						Layout.preferredHeight: 116

						Ring {
							anchors.centerIn: parent
							width: 112
							height: 112
							value: Island.timerProgress
							tint: Island.pomodoro && Island.pomodoroBreak ? Config.green : Config.accent
							thickness: 6
						}

						Label {
							anchors.centerIn: parent
							text: Island.format(Island.timerRemaining)
							font.pixelSize: Island.timerRemaining >= 3600000 ? 18 : 24
							font.bold: true
							font.features: ({ "tnum": 1 })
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

					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						spacing: 6

						Repeater {
							model: [1, 5, 10, 25, 60]
							delegate: Chip {
								required property int modelData
								text: modelData + "m"
								onClicked: {
									Island.pomodoro = false;
									Island.timerStart(modelData * 60000);
								}
							}
						}
					}

					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						spacing: 10

						Round {
							icon: Config.icons.plus
							size: 34
							onClicked: Island.timerAdd(60000)
						}

						Round {
							icon: Island.timerRunning ? Config.icons.pause : Config.icons.play
							size: 42
							filled: true
							enabled: Island.timerActive
							onClicked: Island.timerToggle()
						}

						Round {
							icon: Config.icons.refresh
							size: 34
							enabled: Island.timerActive || Island.pomodoro
							onClicked: Island.timerReset()
						}

						Round {
							icon: "\uf06d"   // fire: focus rounds
							size: 34
							active: Island.pomodoro
							onClicked: Island.pomodoro ? Island.timerReset() : Island.pomodoroStart()
						}
					}
				}
			}

			// Stopwatch.
			Card {
				Layout.preferredWidth: 190
				Layout.fillHeight: true

				ColumnLayout {
					anchors.fill: parent
					anchors.margins: 12
					spacing: 8

					Label {
						text: "Stopwatch"
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 2
					}

					Label {
						Layout.alignment: Qt.AlignHCenter
						text: Island.formatPrecise(Island.swElapsed)
						font.pixelSize: 26
						font.bold: true
						font.features: ({ "tnum": 1 })
					}

					RowLayout {
						Layout.alignment: Qt.AlignHCenter
						spacing: 10

						Round {
							icon: Config.icons.pin
							size: 34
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
							enabled: Island.swActive
							onClicked: Island.swReset()
						}
					}

					ListView {
						Layout.fillWidth: true
						Layout.fillHeight: true
						clip: true
						model: Island.laps
						spacing: 2

						delegate: RowLayout {
							required property int index
							required property int modelData
							width: ListView.view.width

							Label {
								text: "Lap " + (Island.laps.length - index)
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
							}

							Item { Layout.fillWidth: true }

							Label {
								text: Island.formatPrecise(modelData)
								font.pixelSize: Config.fontSize - 3
								font.features: ({ "tnum": 1 })
							}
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

		Scroller {
			spacing: 10

			GridLayout {
				Layout.fillWidth: true
				Layout.fillHeight: true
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
					icon: Config.icons.charging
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
		interactive: contentHeight > height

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

		anchors.fill: parent
		visible: opacity > 0.01
		opacity: on ? 1 : 0
		scale: on ? 1 : 0.92

		Behavior on opacity {
			SequentialAnimation {
				PauseAnimation { duration: on ? fadeDelay : 0 }
				NumberAnimation { duration: on ? 220 : 110; easing.type: Easing.OutCubic }
			}
		}

		Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
	}

	component Dot: Rectangle {
		Layout.preferredWidth: 3
		Layout.preferredHeight: 3
		radius: 1.5
		color: Config.fgDim
	}

	// Album art, or a note on a tinted disc. Spins slowly like a record when
	// asked to.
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

		RotationAnimation on rotation {
			running: cover.spin && cover.radius >= cover.width / 2 - 1
			loops: Animation.Infinite
			from: 0
			to: 360
			duration: 12000
		}
	}

	// A small equaliser: bars bouncing while playing, flat while paused.
	component Bars: Row {
		id: bars
		property bool playing: false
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
				readonly property var live: Visualizer.levels
				height: bars.height * (bars.playing && live.length
					? Math.max(0.15, Math.min(1, live[Math.floor(bar.index * live.length / bars.count)]))
					: level)
				y: bars.height - height
				radius: width / 2
				color: Config.accent

				property real level: 0.2

				SequentialAnimation on level {
					running: bars.playing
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

		implicitHeight: 6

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

	component SliderRow: RowLayout {
		id: sr
		property string icon
		property real value
		property string readout
		signal moved(real v)
		signal iconClicked()
		signal more()
		property bool hasMore: false

		Layout.fillWidth: true
		spacing: 12

		MouseArea {
			Layout.preferredWidth: 30
			Layout.preferredHeight: 30
			cursorShape: Qt.PointingHandCursor
			acceptedButtons: Qt.LeftButton | Qt.RightButton
			onClicked: mouse => mouse.button === Qt.RightButton ? sr.more() : sr.iconClicked()

			Rectangle {
				anchors.fill: parent
				radius: 15
				color: Qt.alpha(Config.accent, 0.16)
			}

			Label {
				anchors.centerIn: parent
				text: sr.icon
				color: Config.accent
				font.pixelSize: Config.fontSize - 1
			}
		}

		Slider {
			Layout.fillWidth: true
			value: sr.value
			onMoved: v => sr.moved(v)
		}

		Label {
			Layout.preferredWidth: 42
			horizontalAlignment: Text.AlignRight
			text: sr.readout
			color: Config.fgDim
			font.pixelSize: Config.fontSize - 2
			font.features: ({ "tnum": 1 })
		}

		// Its menu, for a slider that has one (the mixer, for sound).
		MouseArea {
			Layout.preferredWidth: 26
			Layout.preferredHeight: 26
			visible: sr.hasMore
			hoverEnabled: true
			cursorShape: Qt.PointingHandCursor
			onClicked: sr.more()

			Rectangle {
				anchors.fill: parent
				radius: width / 2
				color: parent.containsMouse ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
			}

			Label {
				anchors.centerIn: parent
				text: Config.icons.chevronRight
				color: Config.fgDim
				font.pixelSize: Config.fontSize - 5
			}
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
		Layout.fillHeight: true
		Layout.preferredHeight: 128

		Canvas {
			id: spark
			anchors.fill: parent
			anchors.topMargin: 34
			anchors.bottomMargin: 6
			anchors.leftMargin: 4
			anchors.rightMargin: 4

			Connections {
				target: g
				function onSeriesChanged() { spark.requestPaint(); }
				function onTintChanged() { spark.requestPaint(); }
			}

			onPaint: {
				const ctx = getContext("2d");
				ctx.reset();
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
				ctx.fillStyle = Qt.alpha(g.tint, 0.18);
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
			anchors.margins: 10
			spacing: 6

			Label { text: g.icon; color: g.tint; font.pixelSize: Config.fontSize - 2 }
			Label { text: g.name; color: Config.fgDim; font.pixelSize: Config.fontSize - 2 }
			Item { Layout.fillWidth: true }
			Label { text: g.readout; font.bold: true; font.pixelSize: Config.fontSize - 1; font.features: ({ "tnum": 1 }) }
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

		implicitHeight: 28
		implicitWidth: chipRow.implicitWidth + 20
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor

		Behavior on implicitWidth { NumberAnimation { duration: Config.animMed; easing.type: Easing.OutCubic } }

		Rectangle {
			anchors.fill: parent
			radius: height / 2
			color: chip.active ? Config.accent
				: chip.containsMouse ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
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
				: rb.containsMouse ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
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

	// Square quick-setting tile.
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
		Layout.preferredHeight: 62
		hoverEnabled: true
		cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
		opacity: enabled ? 1 : 0.4

		readonly property color fill: tg.danger ? Config.red : tg.on ? Config.accent : Config.surfaceGroup
		readonly property color ink: tg.on || tg.danger ? Config.bg : Config.fg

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
				color: tg.ink
				opacity: 0.85
				font.pixelSize: Config.fontSize - 4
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
