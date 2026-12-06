import QtQuick
import qs
import qs.widgets

// One row of the Spotify browser's right-click menu.
MouseArea {
	id: mrow
	property string icon
	property string label
	property bool more: false
	signal triggered()
	width: parent?.width ?? 228
	height: 30
	hoverEnabled: true
	cursorShape: Qt.PointingHandCursor
	onClicked: triggered()
	Rectangle {
		anchors.fill: parent
		radius: 5
		color: mrow.containsMouse ? Config.hover(Config.bgAlt) : "transparent"
	}
	Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: mrow.icon; color: mrow.containsMouse ? "#1db954" : Config.fgDim; font.pixelSize: 12 }
	Label {
		x: 34; width: parent.width - 50
		anchors.verticalCenter: parent.verticalCenter
		text: mrow.label
		elide: Text.ElideRight
		font.pixelSize: Config.fontSize - 1
	}
	Label { visible: mrow.more; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: "\uf054"; color: Config.fgDim; font.pixelSize: 10 }
}
