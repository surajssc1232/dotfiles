import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs
import qs.widgets

// What is playing, as a pill beside the weather: the title and the three
// transport keys. No artwork and no progress, so nothing here ticks while a
// track plays; the full card lives in the sidebar. Hidden with no player.
//
// The pill itself: middle-click plays or pauses, the wheel skips tracks.
Pill {
	id: root

	// The player that is playing, else one that is paused on something.
	readonly property var player: {
		const all = Mpris.players.values;
		return all.find(p => p.isPlaying)
			?? all.find(p => p.playbackState === MprisPlaybackState.Paused && p.trackTitle !== "")
			?? null;
	}

	visible: root.player !== null
	interactive: true
	acceptedButtons: Qt.MiddleButton
	onClicked: if (root.player?.canTogglePlaying) root.player.togglePlaying()
	onWheel: wheel => {
		if (!root.player) return;
		if (wheel.angleDelta.y < 0 && root.player.canGoNext) root.player.next();
		else if (wheel.angleDelta.y > 0 && root.player.canGoPrevious) root.player.previous();
	}

	Label {
		text: Config.icons.music
		color: root.player?.isPlaying ? Config.accent : Config.fgDim
		font.pixelSize: Config.fontSize - 2
	}

	Label {
		// Capped so a long title cannot push the clock group around.
		Layout.maximumWidth: 180
		text: {
			const title = root.player?.trackTitle || root.player?.identity || "";
			const artist = root.player?.trackArtist ?? "";
			return artist ? title + " · " + artist : title;
		}
		color: root.player?.isPlaying ? Config.fg : Config.fgDim
		font.pixelSize: Config.fontSize - 1
		elide: Text.ElideRight
	}

	RowLayout {
		spacing: 0

		Key {
			icon: Config.icons.prev
			enabled: root.player?.canGoPrevious ?? false
			onClicked: root.player.previous()
		}

		Key {
			icon: root.player?.isPlaying ? Config.icons.pause : Config.icons.play
			enabled: root.player?.canTogglePlaying ?? false
			onClicked: root.player.togglePlaying()
		}

		Key {
			icon: Config.icons.next
			enabled: root.player?.canGoNext ?? false
			onClicked: root.player.next()
		}
	}

	component Key: MouseArea {
		id: key

		property string icon

		implicitWidth: 20
		implicitHeight: 20

		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		opacity: enabled ? 1 : 0.35

		Rectangle {
			anchors.fill: parent
			radius: Config.radius - 4
			color: key.containsMouse ? Qt.alpha(Config.accent, 0.18) : "transparent"
			scale: key.pressed ? 0.9 : 1

			Behavior on scale {
				NumberAnimation { duration: Config.animFast; easing.type: Easing.OutCubic }
			}
		}

		Label {
			anchors.centerIn: parent
			text: key.icon
			color: key.containsMouse ? Config.accent : Config.fg
			font.pixelSize: Config.fontSize - 3
		}
	}
}
