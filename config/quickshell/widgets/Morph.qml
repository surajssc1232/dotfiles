import QtQuick
import qs

// How every popup shows and hides: a quick pop. It is there at once, slightly
// small, and settles to full size as it fades in. Only opacity and a scale
// move, never the layout, and nothing is clipped, so it costs next to nothing.
//
// Fill the popup's box with it and put the content inside. Keep the window
// mapped while `showing`. widgets/MorphCard.qml is this with a Panel.
Item {
	id: m

	property bool open: false

	// How far along, in time; `t` is the same eased, 0 closed and 1 open, for
	// whatever moves along (a backdrop).
	property real p: 0
	readonly property real t: 1 - Math.pow(1 - m.p, 3)

	// True while anything of it is still on screen, closing included.
	readonly property bool showing: m.open || m.p > 0

	function sync(): void {
		if (m.p === (m.open ? 1 : 0)) return;
		clock.reset();
		clock.start();
	}

	onOpenChanged: m.sync()
	Component.onCompleted: m.sync()

	opacity: Math.min(1, m.t * 1.6)
	transform: Scale {
		origin.x: m.width / 2
		origin.y: 0
		xScale: Config.popupFrom + (1 - Config.popupFrom) * m.t
		yScale: xScale
	}

	// Stepped by hand rather than by a NumberAnimation: mapping the window and
	// building its first frame takes longer than the animation can spare, and
	// one running on wall time is over before anything is on screen. Here a
	// slow frame delays the motion instead of skipping it.
	FrameAnimation {
		id: clock
		onTriggered: {
			if (m.open && m.p === 0 && clock.currentFrame < 2) return;
			const step = Math.min(clock.frameTime, 0.017) * 1000;
			m.p = m.open ? Math.min(1, m.p + step / Config.popupIn)
				: Math.max(0, m.p - step / Config.popupOut);
			if (m.p === (m.open ? 1 : 0)) clock.stop();
		}
	}
}
