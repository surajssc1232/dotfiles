import QtQuick
import qs

// Themed surface for menu content, opaque to clicks. Drawn like the open
// dynamic island, so every popup looks like part of it.
Rectangle {
	radius: Config.panelRadius
	color: Config.bg
	border.width: 1
	border.color: Config.border

	MouseArea {
		anchors.fill: parent
		acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
		z: -1
	}
}
