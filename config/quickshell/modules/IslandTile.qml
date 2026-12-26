import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets

// The wide quick-setting tile on the island's Controls page: a round badge
// that fills while the thing is on, its name, and what it is doing right now.
// The arrow, or a right-click, opens the menu behind it.
MouseArea {
	id: tile

	property string icon
	property string title
	property string status
	property bool on: false
	property bool hasMore: true
	signal more()

	Layout.fillWidth: true
	Layout.preferredWidth: 1
	Layout.preferredHeight: 54
	hoverEnabled: true
	cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
	opacity: enabled ? 1 : 0.4

	TapHandler {
		acceptedButtons: Qt.RightButton
		enabled: tile.hasMore
		onTapped: tile.more()
	}

	readonly property color fill: tile.on
		? Qt.tint(Config.surfaceGroup, Qt.alpha(Config.accent, 0.12)) : Config.surfaceGroup

	Rectangle {
		anchors.fill: parent
		radius: Config.radius
		scale: tile.pressed ? 0.97 : 1
		color: tile.containsMouse ? Config.hover(tile.fill) : tile.fill
		Behavior on color { ColorAnimation { duration: Config.animFast } }
		Behavior on scale { NumberAnimation { duration: Config.animFast } }
	}

	RowLayout {
		anchors.fill: parent
		anchors.leftMargin: 10
		anchors.rightMargin: 6
		spacing: 10

		Rectangle {
			Layout.preferredWidth: 34
			Layout.preferredHeight: 34
			radius: 17
			color: tile.on ? Config.accent : Config.hover(Config.surfaceGroup)
			Behavior on color { ColorAnimation { duration: Config.animFast } }

			Label {
				anchors.centerIn: parent
				text: tile.icon
				color: tile.on ? Config.bg : Config.fg
				font.pixelSize: Config.fontSize + 2
			}
		}

		Column {
			Layout.fillWidth: true
			Layout.minimumWidth: 0
			spacing: 1

			Label {
				width: parent.width
				text: tile.title
				font.bold: true
				font.pixelSize: Config.fontSize - 1
				elide: Text.ElideRight
			}

			Label {
				width: parent.width
				text: tile.status
				color: Config.fgDim
				font.pixelSize: Config.fontSize - 3
				elide: Text.ElideRight
			}
		}

		MouseArea {
			Layout.preferredWidth: 28
			Layout.preferredHeight: 28
			visible: tile.hasMore
			hoverEnabled: true
			cursorShape: Qt.PointingHandCursor
			onClicked: tile.more()

			Rectangle {
				anchors.fill: parent
				radius: width / 2
				color: parent.containsMouse ? Qt.alpha(Config.fg, 0.12) : "transparent"
			}

			Label {
				anchors.centerIn: parent
				text: Config.icons.chevronRight
				color: Config.fgDim
				font.pixelSize: Config.fontSize - 4
			}
		}
	}
}
