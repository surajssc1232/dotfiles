import QtQuick
import qs

// How every popup in the shell appears: the dynamic island's own grow. It
// starts as a narrow strip at one edge, widens and rises with a little
// overshoot, and folds back into that edge, quicker, on the way out.
//
// Used as a transform, paired with the matching fade:
//     transform: Grow { target: card; open: shown }
//     opacity: shown ? 1 : 0
//     Behavior on opacity { NumberAnimation { duration: shown ? Config.growFadeIn : Config.growFadeOut } }
//
// A panel that is created already open (one behind a LazyLoader) starts
// with `open: false` and flips it once built, so it still grows in.
Scale {
	id: g

	property Item target
	property bool open: true

	// The edge it grows out of, as a fraction of the target's size:
	// (0.5, 1) is the bottom centre, (0.5, 0) the top, (0.5, 0.5) the middle.
	property real anchorX: 0.5
	property real anchorY: 1

	// Off while a surface is being put into its starting state, so that
	// change is a jump rather than an animation.
	property bool animated: true

	// For a panel that is shown by being created or mapped: snaps shut, then
	// grows open on the next tick.
	function play() {
		g.animated = false;
		g.open = false;
		Qt.callLater(() => {
			g.animated = true;
			g.open = true;
		});
	}

	origin.x: (g.target?.width ?? 0) * g.anchorX
	origin.y: (g.target?.height ?? 0) * g.anchorY

	xScale: g.open ? 1 : Config.growFromX
	yScale: g.open ? 1 : Config.growFromY

	Behavior on xScale {
		enabled: g.animated
		NumberAnimation {
			duration: g.open ? Config.growIn : Config.growOut
			easing.type: g.open ? Easing.OutBack : Easing.InCubic
			easing.overshoot: Config.growOvershoot
		}
	}

	Behavior on yScale {
		enabled: g.animated
		NumberAnimation {
			duration: g.open ? Config.growIn : Config.growOut
			easing.type: g.open ? Easing.OutBack : Easing.InCubic
			easing.overshoot: Config.growOvershoot
		}
	}
}
