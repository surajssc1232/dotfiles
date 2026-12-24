import QtQuick
import Quickshell.Widgets
import qs

// The dynamic island's morph, for every popup: what you see when a
// notification or the player opens in the island. A pill grows into the
// full card with the island's overshoot and rounds its corners. The content
// is laid out at full size from the start, revealed as the card grows, and
// fades and settles in like the island's own faces. On close it folds back
// into the pill and fades away.
//
// Fill the popup's full-size box with it and put the content inside.
Item {
	id: m

	property bool open: false

	// The edge that stays put while it grows: (0.5, 1) is the bottom centre,
	// the island's own; (0.5, 0) the top.
	property real anchorX: 0.5
	property real anchorY: 1

	// The pill it starts from and folds back into.
	property real fromWidth: Math.min(m.width, 180)
	property real fromHeight: Math.min(m.height, Config.islandHeight)

	// True while anything of it is still on screen, closing included.
	readonly property bool showing: m.open || folding.running

	// Down to the pill and gone, which is a little before the timer ends.
	readonly property bool folded: !shell.visible

	// Runs for as long as the fold back into the pill takes.
	Timer {
		id: folding
		interval: Config.growIn
	}
	onOpenChanged: if (!m.open) folding.restart()

	default property alias content: inner.data

	ClippingRectangle {
		id: shell

		width: m.open ? m.width : m.fromWidth
		height: m.open ? m.height : m.fromHeight
		x: (m.width - width) * m.anchorX
		y: (m.height - height) * m.anchorY
		radius: Math.min(Config.panelRadius, height / 2)
		color: Config.bg

		// Solid from the first frame, like the island itself: it is the size
		// that changes, not the opacity. Gone once it has folded away.
		// Gone the moment it is back down to the pill on closing, so the pill
		// does not linger on screen after the card has folded away.
		visible: m.open || (folding.running && shell.width > m.fromWidth + 4)

		Behavior on width { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }
		Behavior on height { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutBack; easing.overshoot: Config.growOvershoot } }

		// The content, held still in full-size coordinates while the card
		// grows around it.
		Item {
			id: inner

			x: -shell.x
			y: -shell.y
			width: m.width
			height: m.height

			// The island's faces: fade and settle from slightly small.
			opacity: m.open ? 1 : 0
			scale: m.open ? 1 : 0.92

			Behavior on opacity { NumberAnimation { duration: m.open ? 220 : 110; easing.type: Easing.OutCubic } }
			Behavior on scale { NumberAnimation { duration: Config.growIn; easing.type: Easing.OutCubic } }
		}

		// The border on top, so it follows the morphing outline.
		Rectangle {
			anchors.fill: parent
			radius: shell.radius
			color: "transparent"
			border.width: 1
			border.color: Config.border
		}
	}
}
