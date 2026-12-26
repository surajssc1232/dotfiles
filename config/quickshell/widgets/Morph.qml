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

	// 0 closed, 1 open, already eased; for whatever moves along (a backdrop).
	// Both ways are fastest at the start, so a key press is answered at once:
	// closing is not the opening played backwards, which would begin with its
	// slow end and look like a delay.
	property real t: 0

	// Where opening starts from, so the very first frame shows the popup.
	readonly property real head: 0.65

	// True while anything of it is still on screen, closing included.
	readonly property bool showing: m.open || m.t > 0

	function sync(): void {
		if (m.t === (m.open ? 1 : 0)) return;
		// Opens already well on its way: the very first frame on screen has to
		// show the popup, not an empty window that has yet to start.
		if (m.open) m.t = Math.max(m.t, m.head);
		clock.reset();
		clock.start();
	}

	onOpenChanged: m.sync()
	Component.onCompleted: m.sync()

	opacity: m.t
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
			if (m.open && m.t === m.head && clock.currentFrame < 2) return;
			// The first tick reports no time passed; count it as a frame.
			const step = Math.max(0.008, Math.min(clock.frameTime, 0.017)) * 1000;
			if (m.open) {
				const left = Math.cbrt(1 - m.t) - step / Config.popupIn;
				m.t = left > 0 ? 1 - left * left * left : 1;
			} else {
				const left = Math.cbrt(m.t) - step / Config.popupOut;
				m.t = left > 0 ? left * left * left : 0;
			}
			if (m.t === (m.open ? 1 : 0)) clock.stop();
		}
	}
}
