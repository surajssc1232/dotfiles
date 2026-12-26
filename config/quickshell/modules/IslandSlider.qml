import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets

// The island's thick slider: icon and reading sit on the bar itself, so the
// whole height is there to grab. Click the icon to mute or switch it off;
// drag, click or scroll anywhere else to set it.
Item {
	id: sl

	property string icon
	property real value: 0
	property string readout
	// Greyed, for something muted or switched off.
	property bool muted: false
	// Where a mark goes, as a share of the bar (100% on a volume that can go
	// past it); 0 for none.
	property real mark: 0
	property bool hasMore: false

	signal moved(real v)
	signal iconClicked()
	signal more()

	readonly property real shown: drag.pressed ? drag.live : Math.max(0, Math.min(1, sl.value))
	readonly property color ink: sl.muted ? Config.fgDim : Config.accent

	Layout.fillWidth: true
	Layout.preferredWidth: 1
	Layout.preferredHeight: 36

	Rectangle {
		id: track
		anchors.fill: parent
		radius: 12
		color: drag.containsMouse || drag.pressed ? Config.hover(Config.surfaceGroup) : Config.surfaceGroup
		Behavior on color { ColorAnimation { duration: Config.animFast } }

		// Never narrower than the icon, which it is the backing of.
		Rectangle {
			id: fill
			height: parent.height
			radius: parent.radius
			width: sl.height + sl.shown * (sl.width - sl.height)
			color: Qt.tint(Config.surfaceGroup, Qt.alpha(sl.ink, sl.muted ? 0.15 : 0.38))
			Behavior on color { ColorAnimation { duration: Config.animFast } }

			// The edge that is dragged.
			Rectangle {
				anchors.right: parent.right
				anchors.rightMargin: 5
				anchors.verticalCenter: parent.verticalCenter
				width: 3
				height: drag.pressed ? 20 : 14
				radius: 1.5
				color: sl.ink
				// Out of the way while it would run through the reading.
				visible: sl.shown > 0.04 && (fill.width < reading.x - 2 || fill.width > reading.x + reading.width + 8)
				Behavior on height { NumberAnimation { duration: Config.animFast } }
			}
		}

		Rectangle {
			visible: sl.mark > 0
			x: sl.height + sl.mark * (sl.width - sl.height) - 6.5
			anchors.verticalCenter: parent.verticalCenter
			width: 2
			height: 6
			radius: 1
			color: Qt.alpha(Config.fg, 0.35)
		}
	}

	MouseArea {
		id: drag
		anchors.fill: parent
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		property real live: 0

		function at(x: real): real {
			return Math.max(0, Math.min(1, (x - sl.height + 6) / (sl.width - sl.height)));
		}

		onPressed: mouse => { live = at(mouse.x); sl.moved(live); }
		onPositionChanged: mouse => { if (pressed) { live = at(mouse.x); sl.moved(live); } }
		onWheel: wheel => sl.moved(Math.max(0, Math.min(1, sl.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))))
	}

	MouseArea {
		width: sl.height
		height: sl.height
		cursorShape: Qt.PointingHandCursor
		acceptedButtons: Qt.LeftButton | Qt.RightButton
		onClicked: mouse => mouse.button === Qt.RightButton && sl.hasMore ? sl.more() : sl.iconClicked()

		Label {
			anchors.centerIn: parent
			text: sl.icon
			color: sl.muted ? Config.fgDim : Config.fg
			font.pixelSize: Config.fontSize
		}
	}

	Label {
		id: reading
		anchors.right: parent.right
		anchors.rightMargin: sl.hasMore ? 38 : 14
		anchors.verticalCenter: parent.verticalCenter
		text: sl.readout
		color: sl.muted ? Config.fgDim : Config.fg
		font.pixelSize: Config.fontSize - 2
		font.features: ({ "tnum": 1 })
	}

	// Its menu, for a slider that has one (the mixer, for sound).
	MouseArea {
		anchors.right: parent.right
		anchors.rightMargin: 5
		anchors.verticalCenter: parent.verticalCenter
		width: 26
		height: 26
		visible: sl.hasMore
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		onClicked: sl.more()

		Rectangle {
			anchors.fill: parent
			radius: 8
			color: parent.containsMouse ? Qt.alpha(Config.fg, 0.14) : "transparent"
		}

		Label {
			anchors.centerIn: parent
			text: Config.icons.chevronRight
			color: Config.fgDim
			font.pixelSize: Config.fontSize - 4
		}
	}
}
