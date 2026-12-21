import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import qs.widgets

// A pill at the bottom centre of the screen that changes shape with what is
// going on, and opens into a small dashboard when clicked.
//
// Collapsed, it shows the most important thing happening, in this order:
//   volume / brightness change  >  an announcement (notification, timer done,
//   charger, Bluetooth device, track change)  >  screen recording  >
//   countdown  >  stopwatch  >  music  >  clock and weather.
// A second activity, if there is one, rides alongside in a small bubble.
//
// Expanded, it has six pages: home, bar, media, controls, timer and system.
// "Bar" carries every pill of the old top bar — workspaces, window title,
// clock and calendar, weather, resources, network, NixOS, tray, notification
// centre, volume and mixer, battery, control centre — each with its own menu,
// which opens upward out of the island.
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
		: Recorder.recording ? "recording"
		: Island.timerActive ? "timer"
		: Island.swRunning ? "stopwatch"
		: Island.player?.isPlaying ? "media"
		: "idle"

	// The runner-up, for the side bubble. Only real activities qualify; the
	// clock never does.
	readonly property string secondary: {
		if (root.mode === "expanded") return "";
		const order = ["recording", "timer", "stopwatch", "media"];
		const live = {
			recording: Recorder.recording,
			timer: Island.timerActive,
			stopwatch: Island.swRunning,
			media: Island.player?.isPlaying ?? false
		};
		const start = order.indexOf(root.mode);
		for (let i = 0; i < order.length; i++) {
			const k = order[i];
			if (k !== root.mode && live[k] && (start === -1 || i > start)) return k;
		}
		return "";
	}

	readonly property bool isNotification: Island.flash?.kind === "notification"

	readonly property size target: {
		switch (root.mode) {
		case "expanded": return Qt.size(500, 400);
		case "osd": return Qt.size(290, 40);
		case "flash": return root.isNotification ? Qt.size(400, 56) : Qt.size(320, 46);
		case "recording": return Qt.size(210, 36);
		case "timer": return Qt.size(230, 36);
		case "stopwatch": return Qt.size(200, 36);
		case "media": return Qt.size(340, 40);
		default: return Qt.size(idleRow.implicitWidth + 36, 34);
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

	anchors.bottom: true
	margins.bottom: Config.barMargin + 2

	implicitWidth: 620
	implicitHeight: 420

	color: "transparent"
	// Windows stay clear of the resting pill, as they did of the top bar.
	// The compositor's own outer gap is taken off so the two do not stack.
	exclusiveZone: Math.max(0, Config.bottomInset - Config.compositorGap)

	// ---- for the bar pills' menus (widgets/PopupLayer.qml) ----
	// They open upward, centred on their pill, and sit just above the resting
	// pill: the dashboard folds away as one opens, so it has the room.
	readonly property bool opensUp: true
	readonly property real originX: ((root.screen?.width ?? 1920) - root.width) / 2
	readonly property real originY: (root.screen?.height ?? 1080) - root.margins.bottom - root.height
	readonly property real popupBottom: (root.screen?.height ?? 1080) - Config.bottomInset - 2

	function popupOpened(open: bool) {
		if (open) Island.expanded = false;
	}
	WlrLayershell.layer: WlrLayer.Overlay
	WlrLayershell.namespace: "quickshell-island"

	// Only the pill (and the bubble) take input; the rest of this large
	// surface lets clicks through to whatever is underneath.
	mask: Region {
		item: root.hidden ? null : island

		Region { item: bubble.visible && !root.hidden ? bubble : null }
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

		anchors.bottom: parent.bottom
		anchors.horizontalCenter: parent.horizontalCenter
		// Shifted left while the bubble is out, so the pair stays centred.
		anchors.horizontalCenterOffset: bubble.shown ? -(bubble.width + 8) / 2 : 0

		width: root.target.width
		height: root.target.height
		radius: root.mode === "expanded" ? 26 : height / 2

		opacity: root.hidden ? 0 : 1
		visible: opacity > 0
		Behavior on opacity { NumberAnimation { duration: 180 } }
		color: Config.bg
		border.width: 1
		border.color: root.mode === "flash" && Island.flash?.kind === "timer" ? Config.accent : Config.border
		clip: true

		// Grows with a little overshoot, the way the real thing does.
		Behavior on width { NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
		Behavior on height { NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
		Behavior on radius { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
		Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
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
				case "recording":
					Recorder.stop();
					return;
				case "flash":
					if (Island.flash.kind === "notification") Notifs.centerToggled();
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
				case "media":
					Island.open("media");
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

		// ---------- media ----------
		Face {
			on: root.mode === "media"

			RowLayout {
				anchors.fill: parent
				anchors.leftMargin: 7
				anchors.rightMargin: 14
				spacing: 10

				Cover {
					Layout.preferredWidth: 28
					Layout.preferredHeight: 28
					radius: 14
					spin: Island.player?.isPlaying ?? false
				}

				Column {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: -1

					Marquee {
						width: parent.width
						text: Island.player?.trackTitle || Island.player?.identity || ""
						font.bold: true
						font.pixelSize: Config.fontSize - 1
					}

					Label {
						width: parent.width
						text: Island.player?.trackArtist ?? ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						elide: Text.ElideRight
					}
				}

				Bars {
					Layout.preferredWidth: 26
					Layout.preferredHeight: 18
					playing: Island.player?.isPlaying ?? false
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

		// ---------- flash ----------
		Face {
			on: root.mode === "flash"

			RowLayout {
				anchors.fill: parent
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
							{ id: "bar", icon: "\uf0c9", name: "Bar" },
							{ id: "media", icon: Config.icons.music, name: "Media" },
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
						icon: Config.icons.close
						onClicked: Island.expanded = false
					}
				}

				// Pages, cross-faded.
				Item {
					Layout.fillWidth: true
					Layout.fillHeight: true

					HomePage { on: Island.page === "home" }
					BarPage { on: Island.page === "bar" }
					MediaPage { on: Island.page === "media" }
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

		anchors.bottom: parent.bottom
		anchors.left: island.right
		anchors.leftMargin: 8
		width: island.height
		height: island.height
		radius: height / 2
		color: Config.bg
		border.width: 1
		border.color: Config.border

		visible: opacity > 0
		opacity: shown && !root.hidden ? 1 : 0
		scale: shown ? 1 : 0.4
		Behavior on opacity { NumberAnimation { duration: 220 } }
		Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }

		Ring {
			anchors.centerIn: parent
			width: parent.width - 10
			height: width
			visible: bubble.kind === "timer"
			value: Island.timerProgress
			tint: Island.pomodoro && Island.pomodoroBreak ? Config.green : Config.accent
			thickness: 2.5
		}

		Rectangle {
			anchors.centerIn: parent
			visible: bubble.kind === "recording"
			width: 10
			height: 10
			radius: 5
			color: Config.red
		}

		Cover {
			anchors.centerIn: parent
			visible: bubble.kind === "media"
			width: parent.width - 10
			height: width
			radius: width / 2
			spin: Island.player?.isPlaying ?? false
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
				else Island.open(bubble.kind === "media" ? "media" : "timer");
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

		ColumnLayout {
			anchors.fill: parent
			spacing: 10

			// Clock and weather.
			RowLayout {
				Layout.fillWidth: true
				spacing: 12

				Column {
					Layout.fillWidth: true
					spacing: 0

					Label {
						text: Qt.formatTime(clock.date, "hh:mm")
						font.pixelSize: 44
						font.bold: true
						font.features: ({ "tnum": 1 })
					}

					Label {
						text: Qt.formatDate(clock.date, "dddd, d MMMM")
						color: Config.fgDim
					}
				}

				Card {
					Layout.preferredWidth: 190
					Layout.preferredHeight: 78
					visible: Weather.valid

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

			// Today's events.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 52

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

			// Latest notification.
			Card {
				Layout.fillWidth: true
				Layout.preferredHeight: 52
				clickable: true
				onClicked: {
					Island.expanded = false;
					Notifs.centerToggled();
				}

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
				}

				Stat {
					icon: Network.connected ? Config.icons.wifi : Config.icons.wifiOff
					text: Network.connected ? Network.activeSsid : "Offline"
					tint: Config.blue
				}

				Stat {
					visible: Bt.connectedDevices.length > 0
					icon: Config.icons.bluetooth
					text: Bt.connectedDevices.length === 1 ? Bt.label(Bt.connectedDevices[0]) : Bt.connectedDevices.length + " devices"
					tint: Config.blue
				}

				Item { Layout.fillWidth: true }
			}

			Item { Layout.fillHeight: true }
		}
	}

	// Everything the top bar had, as the very same pills: each keeps its
	// click, scroll and menu, and the menus open upward out of the island.
	component BarPage: Face {
		ColumnLayout {
			anchors.fill: parent
			spacing: 10

			Section {
				title: "Workspaces"

				Workspaces {}

				WindowTitle {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					Layout.leftMargin: 4
					font.pixelSize: Config.fontSize - 1
				}
			}

			Section {
				title: "Time & weather"

				Clock {}
				IslandWeather {}
				RecordIndicator {}
			}

			Section {
				title: "System"

				Resources {}
				NetSpeed {}
				NixPill {}
			}

			RowLayout {
				Layout.fillWidth: true
				spacing: 10

				Section {
					title: "Tray"

					SysTray {}
					NotificationCenter {}
				}

				Section {
					title: "Quick"

					Volume {}
					Battery {}
					Settings {}
				}
			}

			Item { Layout.fillHeight: true }
		}
	}

	// A labelled card holding a row of bar pills.
	component Section: Rectangle {
		id: sec
		property string title
		default property alias content: secRow.data

		Layout.fillWidth: true
		implicitHeight: secCol.implicitHeight + 16
		radius: 14
		color: Config.surfaceGroup

		ColumnLayout {
			id: secCol
			anchors.fill: parent
			anchors.margins: 8
			anchors.leftMargin: 10
			spacing: 4

			Label {
				text: sec.title
				color: Config.fgDim
				font.pixelSize: Config.fontSize - 4
				font.capitalization: Font.AllUppercase
				font.letterSpacing: 1
			}

			RowLayout {
				id: secRow
				Layout.fillWidth: true
				spacing: 6
			}
		}
	}

	component MediaPage: Face {
		readonly property var p: Island.player

		Label {
			anchors.centerIn: parent
			visible: !p
			text: Config.icons.music + "   Nothing playing"
			color: Config.fgDim
		}

		ColumnLayout {
			anchors.fill: parent
			visible: p !== null
			spacing: 12

			RowLayout {
				Layout.fillWidth: true
				spacing: 14

				Cover {
					Layout.preferredWidth: 120
					Layout.preferredHeight: 120
					radius: 16
				}

				ColumnLayout {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: 2

					Label {
						Layout.fillWidth: true
						text: p?.identity ?? ""
						color: Config.accent
						font.pixelSize: Config.fontSize - 3
						font.capitalization: Font.AllUppercase
						font.letterSpacing: 1
					}

					Label {
						Layout.fillWidth: true
						text: p?.trackTitle || "Unknown"
						font.pixelSize: Config.fontSize + 4
						font.bold: true
						wrapMode: Text.Wrap
						maximumLineCount: 2
						elide: Text.ElideRight
					}

					Label {
						Layout.fillWidth: true
						text: p?.trackArtist ?? ""
						color: Config.fg
						elide: Text.ElideRight
					}

					Label {
						Layout.fillWidth: true
						text: p?.trackAlbum ?? ""
						visible: text !== ""
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 2
						elide: Text.ElideRight
					}

					Item { Layout.fillHeight: true }

					Bars {
						Layout.preferredWidth: 60
						Layout.preferredHeight: 20
						playing: p?.isPlaying ?? false
						count: 9
					}
				}
			}

			// Progress, seekable.
			ColumnLayout {
				Layout.fillWidth: true
				spacing: 2
				visible: p?.lengthSupported ?? false

				Slider {
					Layout.fillWidth: true
					value: p && p.length > 0 ? p.position / p.length : 0
					enabled: p?.canSeek ?? false
					onMoved: v => { if (p) p.position = v * p.length; }
				}

				RowLayout {
					Layout.fillWidth: true

					Label {
						text: Island.format((p?.position ?? 0) * 1000)
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 3
						font.features: ({ "tnum": 1 })
					}

					Item { Layout.fillWidth: true }

					Label {
						text: "-" + Island.format(((p?.length ?? 0) - (p?.position ?? 0)) * 1000)
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 3
						font.features: ({ "tnum": 1 })
					}
				}
			}

			// Transport.
			RowLayout {
				Layout.alignment: Qt.AlignHCenter
				spacing: 14

				Round {
					icon: ""   // shuffle
					size: 34
					active: p?.shuffle ?? false
					enabled: p?.shuffleSupported ?? false
					onClicked: p.shuffle = !p.shuffle
				}

				Round {
					icon: Config.icons.prev
					size: 40
					enabled: p?.canGoPrevious ?? false
					onClicked: p.previous()
				}

				Round {
					icon: p?.isPlaying ? Config.icons.pause : Config.icons.play
					size: 50
					filled: true
					enabled: p?.canTogglePlaying ?? false
					onClicked: p.togglePlaying()
				}

				Round {
					icon: Config.icons.next
					size: 40
					enabled: p?.canGoNext ?? false
					onClicked: p.next()
				}

				Round {
					icon: Config.icons.lyrics
					size: 34
					active: Lyrics.shown
					enabled: Config.lyrics
					onClicked: Lyrics.toggle()
				}
			}

			Item { Layout.fillHeight: true }
		}
	}

	component ControlsPage: Face {
		ColumnLayout {
			anchors.fill: parent
			spacing: 10

			GridLayout {
				Layout.fillWidth: true
				columns: 5
				rowSpacing: 8
				columnSpacing: 8

				Toggle {
					icon: Network.wifiEnabled ? Config.icons.wifi : Config.icons.wifiOff
					text: Network.connected ? Network.activeSsid : "Wi-Fi"
					on: Network.wifiEnabled
					onClicked: Network.setWifiEnabled(!Network.wifiEnabled)
				}

				Toggle {
					icon: Config.icons.bluetooth
					text: Bt.connectedDevices.length ? Bt.label(Bt.connectedDevices[0]) : "Bluetooth"
					on: Bt.enabled
					enabled: Bt.available
					onClicked: Bt.setEnabled(!Bt.enabled)
				}

				Toggle {
					icon: Notifs.dnd ? Config.icons.bellOff : Config.icons.bell
					text: "Silent"
					on: Notifs.dnd
					onClicked: Notifs.toggleDnd()
				}

				Toggle {
					icon: Config.icons.nightLight
					text: NightLight.enabled ? NightLight.temperature + "K" : "Night"
					on: NightLight.enabled
					onClicked: NightLight.toggle()
				}

				Toggle {
					icon: ""   // coffee
					text: "Awake"
					on: Island.caffeine
					onClicked: Island.caffeine = !Island.caffeine
				}

				Toggle {
					icon: root.sourceAudio?.muted ? Config.icons.micOff : Config.icons.mic
					text: root.sourceAudio?.muted ? "Mic off" : "Mic"
					on: !(root.sourceAudio?.muted ?? true)
					onClicked: if (root.sourceAudio) root.sourceAudio.muted = !root.sourceAudio.muted
				}

				Toggle {
					icon: Recorder.recording ? Config.icons.stop : Config.icons.record
					text: Recorder.recording ? Recorder.clock() : "Record"
					on: Recorder.recording
					danger: Recorder.recording
					onClicked: Recorder.recording ? Recorder.stop() : Recorder.start("")
				}

				Toggle {
					icon: Config.icons.lyrics
					text: "Lyrics"
					on: Lyrics.shown
					enabled: Config.lyrics
					onClicked: Lyrics.toggle()
				}

				Toggle {
					icon: Power.icon(Power.profile)
					text: Power.available ? Power.title(Power.profile) : "Power"
					on: Power.profile === "performance"
					enabled: Power.available && Power.profiles.length > 0
					onClicked: {
						const list = Power.profiles;
						Power.set(list[(list.indexOf(Power.profile) + 1) % list.length]);
					}
				}

				Toggle {
					icon: Config.icons.mixer
					text: "Mixer"
					onClicked: {
						Island.expanded = false;
						Audio.mixerToggleRequested();
					}
				}
			}

			// Sliders.
			SliderRow {
				icon: root.sinkAudio?.muted ? Config.icons.volMute : Config.icons.volHigh
				value: (root.sinkAudio?.volume ?? 0) / Config.volumeMax
				readout: root.sinkAudio?.muted ? "mute" : Math.round((root.sinkAudio?.volume ?? 0) * 100) + "%"
				onIconClicked: if (root.sinkAudio) root.sinkAudio.muted = !root.sinkAudio.muted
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
				onIconClicked: if (root.sourceAudio) root.sourceAudio.muted = !root.sourceAudio.muted
				onMoved: v => { if (root.sourceAudio) root.sourceAudio.volume = v; }
			}

			SliderRow {
				visible: Brightness.available
				icon: Config.icons.brightness
				value: Brightness.percent / 100
				readout: Brightness.percent + "%"
				onMoved: v => Brightness.set(v * 100)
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

		ColumnLayout {
			anchors.fill: parent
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
					readout: Math.round(cpuNow) + "%"
					series: SysStats.cpu
					max: 100
					tint: Config.accent
				}

				Graph {
					icon: Config.icons.ram
					name: "Memory"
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
				}

				Item { Layout.fillWidth: true }
			}
		}
	}

	// ================================================================
	// Building blocks
	// ================================================================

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

		Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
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
				height: bars.height * level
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

		Layout.fillWidth: true
		spacing: 12

		MouseArea {
			Layout.preferredWidth: 30
			Layout.preferredHeight: 30
			cursorShape: Qt.PointingHandCursor
			onClicked: sr.iconClicked()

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

	component Stat: Rectangle {
		id: st
		property string icon
		property string text
		property color tint: Config.accent

		Layout.preferredHeight: 26
		Layout.preferredWidth: Math.min(180, statRow.implicitWidth + 20)
		radius: 13
		color: Config.surfaceGroup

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

	// Square quick-setting tile.
	component Toggle: MouseArea {
		id: tg
		property string icon
		property string text
		property bool on: false
		property bool danger: false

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
	}
}
