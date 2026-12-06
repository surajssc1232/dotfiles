import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Wayland
import qs
import qs.services
import qs.widgets

// Spotify (in Helium) as a desktop card, top right under the bar.
//
// Built only while Services.Spotify.active — shell.qml wraps it in a
// LazyLoader — so with Spotify closed it costs nothing at all.
//
// Mouse:
//   click art          expand / shrink the artwork
//   right click        compact / detailed
//   wheel on card      volume (if the page exposes it)
//   wheel on progress  seek ±5 s
//   drag progress      scrub, with a time preview while hovering
PanelWindow {
	id: root

	required property var modelData
	screen: modelData

	readonly property var player: Spotify.player
	readonly property color green: "#1db954"

	readonly property real length: root.player?.lengthSupported ? root.player.length : 0
	readonly property real position: root.player?.positionSupported ? root.player.position : 0
	readonly property bool playing: root.player?.isPlaying ?? false

	property bool expanded: false
	property bool compact: Persist.get("spotifyCompact", true)

	// ---- session stats, kept only in memory ----
	property int tracksPlayed: 0
	property real listened: 0          // seconds actually playing
	property string lastKey: ""
	readonly property string key: (root.player?.trackArtist ?? "") + "\u0001" + (root.player?.trackTitle ?? "")
	onKeyChanged: if (root.key !== root.lastKey && root.player?.trackTitle) { root.lastKey = root.key; root.tracksPlayed++; }

	function clock(seconds: real): string {
		const s = Math.max(0, Math.floor(seconds));
		const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, r = String(s % 60).padStart(2, "0");
		return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + r : m + ":" + r;
	}

	function endsAt(): string {
		if (root.length <= 0) return "";
		const d = new Date(Date.now() + (root.length - root.position) * 1000);
		return Qt.formatTime(d, Config.clockFormat);
	}

	// Unmapped while the big panel stands in for it; its buffers go with it.
	visible: !root.browsing
	// Bottom left, just above the RAM / network graphs.
	anchors { left: true; bottom: true }
	margins {
		left: Spotify.left
		bottom: Spotify.bottom
	}
	// Only as large as the card itself, not a full-height strip.
	implicitWidth: 360
	// Fixed while the card animates inside it: resizing a layer surface on
	// every frame is what made the compact / detailed switch stutter. It only
	// jumps (once, not per frame) when the big artwork opens.
	implicitHeight: root.expanded ? 820 : 440
	mask: Region { item: card }
	exclusionMode: ExclusionMode.Ignore
	color: "transparent"
	WlrLayershell.layer: WlrLayer.Bottom
	WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

	// Chromium does not push position; poll it, only while playing.
	Timer {
		interval: 1000
		repeat: true
		running: root.playing
		onTriggered: { root.player?.positionChanged(); root.listened += 1; }
	}

	Panel {
		id: card

		anchors.bottom: parent.bottom
		anchors.left: parent.left
		width: 360

		height: body.implicitHeight + Config.padding * 2
		clip: true
		border.color: Qt.tint(Config.border, Qt.alpha(root.green, 0.35))
		Behavior on height { NumberAnimation { duration: Config.animMed; easing.type: Easing.OutCubic } }

		// Ambient backdrop: the artwork decoded at 12 px and stretched, which
		// blurs it for free — no shader, no offscreen buffer.
		Image {
			anchors.fill: parent
			source: root.browsing ? "" : (root.player?.trackArtUrl ?? "")
			sourceSize: Qt.size(12, 12)
			fillMode: Image.PreserveAspectCrop
			smooth: true
			asynchronous: true
			opacity: 0.30
			cache: false
		}
		Rectangle {
			anchors.fill: parent
			radius: card.radius
			gradient: Gradient {
				GradientStop { position: 0; color: Qt.alpha(Config.surface, 0.35) }
				GradientStop { position: 1; color: Qt.alpha(Config.surface, 0.85) }
			}
		}

		MouseArea {
			anchors.fill: parent
			acceptedButtons: Qt.RightButton
			onClicked: { root.compact = !root.compact; Persist.set("spotifyCompact", root.compact); }
			onWheel: wheel => {
				const p = root.player;
				if (!p?.volumeSupported || !p.canControl) return;
				p.volume = Math.max(0, Math.min(1, p.volume + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)));
			}
		}

		ColumnLayout {
			id: body

			x: Config.padding
			y: Config.padding
			width: card.width - Config.padding * 2
			spacing: 10

			// ---- header ----
			RowLayout {
				Layout.fillWidth: true
				spacing: 8

				Label { text: ""; color: root.green; font.pixelSize: 16 }   // nf-fa-spotify
				Label {
					text: "Spotify"
					font.bold: true
					font.pixelSize: Config.fontSize - 1
				}
				Label {
					text: "· " + (root.player?.identity ?? "Helium")
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 3
				}
				Item { Layout.fillWidth: true }

				// Equaliser: four bars, animating only while playing.
				Row {
					spacing: 2
					Layout.preferredHeight: 14
					Repeater {
						model: 4
						Rectangle {
							required property int index
							width: 3
							radius: 1.5
							anchors.bottom: parent.bottom
							color: root.green
							height: 4
							SequentialAnimation on height {
								running: root.playing
								loops: Animation.Infinite
								NumberAnimation { to: 14; duration: 260 + index * 90; easing.type: Easing.InOutSine }
								NumberAnimation { to: 3; duration: 300 + index * 70; easing.type: Easing.InOutSine }
							}
						}
					}
				}
				Label {
					text: !root.player ? "IDLE" : root.playing ? "PLAYING" : "PAUSED"
					color: !root.player ? Config.fgDim : root.playing ? root.green : Config.yellow
					font.pixelSize: Config.fontSize - 4
					font.bold: true
				}
				MouseArea {
					implicitWidth: 24; implicitHeight: 20
					cursorShape: Qt.PointingHandCursor
					onClicked: root.browsing = true
					Label {
						anchors.centerIn: parent
						text: "\uf065"   // expand
						color: parent.containsMouse ? root.green : Config.fgDim
						font.pixelSize: 12
					}
					hoverEnabled: true
				}
			}

			// ---- large artwork ----
			Rectangle {
				Layout.fillWidth: true
				Layout.preferredHeight: root.expanded ? width : 0
				Layout.bottomMargin: root.expanded ? 0 : -10
				radius: Config.radius - 4
				color: Config.bgAlt
				clip: true
				visible: Layout.preferredHeight > 0
				Behavior on Layout.preferredHeight {
					NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
				}
				Image {
					anchors.fill: parent
					// Decoded only while expanded, and no larger than shown.
					source: root.expanded ? (root.player?.trackArtUrl ?? "") : ""
					sourceSize: Qt.size(340, 340)
					fillMode: Image.PreserveAspectCrop
					asynchronous: true
					cache: false
				}
				MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.expanded = false }
			}

			// ---- track ----
			RowLayout {
				Layout.fillWidth: true
				spacing: 12

				Rectangle {
					visible: !root.expanded
					Layout.preferredWidth: root.compact ? 48 : 84
					Layout.preferredHeight: Layout.preferredWidth
					radius: Config.radius - 4
					color: Config.bgAlt
					clip: true

					Image {
						id: thumb
						anchors.fill: parent
						source: root.browsing ? "" : (root.player?.trackArtUrl ?? "")
						sourceSize: Qt.size(96, 96)
						fillMode: Image.PreserveAspectCrop
						asynchronous: true
						cache: false
						// Fade on track change.
						onSourceChanged: { opacity = 0; }
						onStatusChanged: if (status === Image.Ready) opacity = 1
						Behavior on opacity { NumberAnimation { duration: 300 } }
					}
					Label {
						anchors.centerIn: parent
						text: Config.icons.music
						color: Config.fgDim
						font.pixelSize: 24
						visible: thumb.status !== Image.Ready
					}
					MouseArea {
						anchors.fill: parent
						cursorShape: Qt.PointingHandCursor
						onClicked: root.player ? root.expanded = true
							: Quickshell.execDetached(["helium", "https://open.spotify.com"])
					}
				}

				ColumnLayout {
					Layout.fillWidth: true
					Layout.minimumWidth: 0
					spacing: 2

					Label {
						Layout.fillWidth: true
						text: root.player ? (root.player.trackTitle || "Unknown title") : "Nothing playing"
						font.pixelSize: Config.fontSize + 3
						font.bold: true
						elide: Text.ElideRight
					}
					Label {
						Layout.fillWidth: true
						text: "  " + (root.player?.trackArtist || "Unknown artist")
						color: Config.fg
						opacity: 0.85
						elide: Text.ElideRight
					}
					Label {
						Layout.fillWidth: true
						text: "  " + (root.player?.trackAlbum ?? "")
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 2
						elide: Text.ElideRight
						visible: !root.compact && (root.player?.trackAlbum ?? "") !== ""
					}
					Label {
						Layout.fillWidth: true
						visible: !root.compact && root.length > 0
						text: "  " + root.clock(root.length) + (root.playing ? "  ·  ends " + root.endsAt() : "")
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 3
					}
				}
			}

			// ---- live lyric line (only when the lyrics overlay has them) ----
			Label {
				Layout.fillWidth: true
				visible: !root.compact && Lyrics.shown && Lyrics.synced && text !== ""
				text: Lyrics.lines[Lyrics.index]?.text ?? ""
				color: root.green
				font.italic: true
				horizontalAlignment: Text.AlignHCenter
				wrapMode: Text.WordWrap
				maximumLineCount: 2
				elide: Text.ElideRight
			}

			// ---- progress ----
			ColumnLayout {
				Layout.fillWidth: true
				spacing: 4
				visible: root.length > 0

				Item {
					id: bar

					Layout.fillWidth: true
					Layout.preferredHeight: 14
					readonly property real shown: seek.pressed ? seek.mouseX / width : Math.min(1, root.position / Math.max(1, root.length))

					Rectangle {
						anchors.verticalCenter: parent.verticalCenter
						width: parent.width
						height: seek.containsMouse ? 6 : 4
						radius: height / 2
						color: Config.bgAlt
						Behavior on height { NumberAnimation { duration: Config.animFast } }

						Rectangle {
							width: parent.width * Math.max(0, Math.min(1, bar.shown))
							height: parent.height
							radius: parent.radius
							color: root.green
							Behavior on width {
								enabled: !seek.pressed
								NumberAnimation { duration: 1000; easing.type: Easing.Linear }
							}
						}
					}
					Rectangle {   // knob
						visible: seek.containsMouse || seek.pressed
						width: 12; height: 12; radius: 6
						color: Config.fg
						anchors.verticalCenter: parent.verticalCenter
						x: bar.width * Math.max(0, Math.min(1, bar.shown)) - 6
					}
					Rectangle {   // hover time preview
						visible: seek.containsMouse
						y: -22
						x: Math.max(0, Math.min(bar.width - width, seek.mouseX - width / 2))
						width: tip.implicitWidth + 10; height: 18; radius: 4
						color: Config.bgAlt
						Label {
							id: tip
							anchors.centerIn: parent
							text: root.clock(root.length * Math.max(0, Math.min(1, seek.mouseX / bar.width)))
							font.pixelSize: Config.fontSize - 4
						}
					}
					MouseArea {
						id: seek
						anchors.fill: parent
						hoverEnabled: true
						enabled: root.player?.canSeek ?? false
						cursorShape: Qt.PointingHandCursor
						onReleased: mouse => {
							root.player.position = root.length * Math.max(0, Math.min(1, mouse.x / bar.width));
						}
						onWheel: wheel => {
							const d = wheel.angleDelta.y > 0 ? 5 : -5;
							root.player.position = Math.max(0, Math.min(root.length - 1, root.position + d));
						}
					}
				}

				RowLayout {
					Layout.fillWidth: true
					Label { text: root.clock(root.position); color: Config.fgDim; font.pixelSize: Config.fontSize - 3 }
					Item { Layout.fillWidth: true }
					Label {
						text: Math.round(100 * root.position / Math.max(1, root.length)) + "%"
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
						visible: !root.compact
					}
					Item { Layout.fillWidth: true }
					Label { text: "-" + root.clock(root.length - root.position); color: Config.fgDim; font.pixelSize: Config.fontSize - 3 }
				}
			}

			// ---- controls ----
			RowLayout {
				Layout.alignment: Qt.AlignHCenter
				spacing: 6

				Control {
					icon: ""   // shuffle
					visible: root.player?.shuffleSupported ?? false
					active: root.player?.shuffle ?? false
					onTriggered: root.player.shuffle = !root.player.shuffle
				}
				Control {
					icon: Config.icons.prev
					enabled: root.player?.canGoPrevious ?? false
					onTriggered: root.player.previous()
				}
				Control {
					icon: root.playing ? Config.icons.pause : Config.icons.play
					enabled: root.player?.canTogglePlaying ?? false
					big: true
					onTriggered: root.player.togglePlaying()
				}
				Control {
					icon: Config.icons.next
					enabled: root.player?.canGoNext ?? false
					onTriggered: root.player.next()
				}
				Control {
					icon: Config.icons.repeat
					visible: root.player?.loopSupported ?? false
					active: (root.player?.loopState ?? MprisLoopState.None) !== MprisLoopState.None
					onTriggered: root.player.loopState = root.player.loopState === MprisLoopState.None
						? MprisLoopState.Playlist
						: root.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
				}
				Control {
					icon: Config.icons.lyrics
					visible: Config.lyrics && !root.compact
					active: Lyrics.shown
					onTriggered: Lyrics.toggle()
				}
				Control {
					icon: ""   // open the tab
					visible: (root.player?.canRaise ?? false) && !root.compact
					onTriggered: root.player.raise()
				}
			}

			// ---- volume (only if the page exposes it) ----
			RowLayout {
				Layout.fillWidth: true
				spacing: 8
				visible: !root.compact && (root.player?.volumeSupported ?? false)

				Label { text: ""; color: Config.fgDim }
				Item {
					Layout.fillWidth: true
					Layout.preferredHeight: 12
					Rectangle {
						anchors.verticalCenter: parent.verticalCenter
						width: parent.width; height: 4; radius: 2
						color: Config.bgAlt
						Rectangle {
							width: parent.width * (root.player?.volume ?? 0)
							height: 4; radius: 2
							color: Config.fg
						}
					}
					MouseArea {
						anchors.fill: parent
						cursorShape: Qt.PointingHandCursor
						onPressed: mouse => root.player.volume = Math.max(0, Math.min(1, mouse.x / width))
						onPositionChanged: mouse => { if (pressed) root.player.volume = Math.max(0, Math.min(1, mouse.x / width)); }
					}
				}
				Label {
					text: Math.round((root.player?.volume ?? 0) * 100) + "%"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 3
				}
			}

			// ---- session ----
			Label {
				Layout.fillWidth: true
				visible: !root.compact
				horizontalAlignment: Text.AlignHCenter
				text: root.tracksPlayed + (root.tracksPlayed === 1 ? " track" : " tracks")
					+ " · " + root.clock(root.listened) + " listened this session"
				color: Config.fgDim
				font.pixelSize: Config.fontSize - 4
			}
		}
	}

	component Control: MouseArea {
		id: control

		property string icon
		property bool big: false
		property bool active: false
		signal triggered()

		implicitWidth: big ? 46 : 36
		implicitHeight: big ? 46 : 36
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		opacity: enabled ? 1 : 0.35
		onClicked: if (enabled) triggered()
		scale: pressed ? 0.88 : 1
		Behavior on scale { NumberAnimation { duration: Config.animFast } }

		Rectangle {
			anchors.fill: parent
			radius: width / 2
			color: control.big ? root.green : (control.containsMouse ? Config.hover(Config.bgAlt) : "transparent")
		}
		Label {
			anchors.centerIn: parent
			text: control.icon
			font.pixelSize: control.big ? 18 : 14
			color: control.big ? "#000000" : (control.active ? root.green : Config.fg)
		}
		Rectangle {   // active dot
			visible: control.active && !control.big
			width: 4; height: 4; radius: 2
			color: root.green
			anchors.horizontalCenter: parent.horizontalCenter
			anchors.bottom: parent.bottom
		}
	}

	property bool browsing: Spotify.expanded
	onBrowsingChanged: Spotify.expanded = browsing
	readonly property real cardHeight: card.height

	// While opened out: a click anywhere on the bare desktop folds it back.
	// Same layer as the panel and created first, so it sits just beneath it
	// and under every window.
	LazyLoader {
		active: root.browsing

		PanelWindow {
			screen: root.screen
			anchors { top: true; bottom: true; left: true; right: true }
			exclusionMode: ExclusionMode.Ignore
			color: "transparent"
			WlrLayershell.layer: WlrLayer.Bottom
			WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
			WlrLayershell.namespace: "spotify-catcher"

			MouseArea {
				anchors.fill: parent
				acceptedButtons: Qt.LeftButton | Qt.RightButton
				onClicked: browserLoader.item?.close()
			}
		}
	}

	LazyLoader {
		id: browserLoader
		active: root.browsing

		SpotifyBrowser { card: root }
	}
}
