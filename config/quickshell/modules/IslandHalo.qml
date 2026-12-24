import QtQuick
import qs
import qs.services

// The visualizer: bars around the cover that move with the music,
// mirrored left and right, low notes at the top. Behind the cover.
//
// Plain rectangles rather than a Canvas: the GPU draws them all in one go,
// where a canvas is painted on the CPU and uploaded again for every frame.
Item {
	id: ring

	// The round cover it goes around, a sibling.
	required property Item disc
	property bool shown: true

	readonly property real inner: ring.disc.width / 2 + 2
	readonly property real reach: 10
	readonly property int count: Visualizer.bands * 2
	readonly property color tint: Config.accent

	width: (inner + reach) * 2 + 4
	height: width
	x: ring.disc.x + ring.disc.width / 2 - width / 2
	y: ring.disc.y + ring.disc.height / 2 - height / 2
	scale: ring.disc.scale
	visible: opacity > 0 && Visualizer.levels.length > 0
	opacity: ring.shown ? 1 : 0
	Behavior on opacity { NumberAnimation { duration: ring.shown ? Config.growFadeIn : Config.growFadeOut; easing.type: Easing.OutCubic } }

	Repeater {
		model: ring.count

		// A spoke from the centre, turned to its place.
		Item {
			id: spoke

			required property int index
			// Band i on the right half, mirrored on the left.
			readonly property int band: index < Visualizer.bands ? index : ring.count - 1 - index
			// Standing still while it cannot be seen.
			readonly property real level: ring.visible ? Math.min(1, Visualizer.levels[band] ?? 0) : 0

			x: ring.width / 2
			y: ring.height / 2
			rotation: (index + 0.5) / ring.count * 360

			Rectangle {
				x: -width / 2
				y: -ring.inner - height + 1.2
				width: 2.4
				height: 3.9 + spoke.level * ring.reach
				radius: 1.2
				antialiasing: true
				color: Qt.rgba(ring.tint.r, ring.tint.g, ring.tint.b, 0.35 + spoke.level * 0.65)
			}
		}
	}
}
