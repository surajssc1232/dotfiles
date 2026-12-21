import QtQuick
import qs

// The island's morph for a panel that draws its own card: the shape the
// card is cut to while it grows. It goes inside the card and fills it, and
// the card shows through it:
//
//     layer.enabled: !morph.settled
//     layer.effect: MultiEffect {
//         maskEnabled: true; maskSource: morph
//         maskThresholdMin: 0.5; maskSpreadAtMin: 1
//     }
//     MorphMask { id: morph; open: shown }
//
// A panel shown by being created or mapped calls play() each time instead.
Item {
	id: m

	property bool open: true
	property real anchorX: 0.5
	property real anchorY: 1
	property real fromWidth: Math.min(m.width, 180)
	property real fromHeight: Math.min(m.height, Config.islandHeight)
	property bool animated: true

	// Fully open: nothing left to cut.
	readonly property bool settled: m.open && shape.width >= m.width && shape.height >= m.height

	function play() {
		m.animated = false;
		m.open = false;
		Qt.callLater(() => {
			m.animated = true;
			m.open = true;
		});
	}

	anchors.fill: parent
	visible: false
	layer.enabled: true

	Rectangle {
		id: shape

		width: m.open ? m.width : m.fromWidth
		height: m.open ? m.height : m.fromHeight
		x: (m.width - width) * m.anchorX
		y: (m.height - height) * m.anchorY
		radius: Math.min(Config.panelRadius, height / 2)
		color: "black"

		Behavior on width {
			enabled: m.animated
			NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
		}
		Behavior on height {
			enabled: m.animated
			NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot }
		}
	}
}
