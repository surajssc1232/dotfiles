import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services

// A full-screen transparent layer that hosts one bar popup.
//
// PopupWindow (an xdg popup) has no dismiss handling on wlroots compositors,
// and a separate click-catcher surface would stack unpredictably against it.
// Drawing the menu into one overlay surface instead makes "click anywhere
// else to close" fall out for free, and lets the content resize freely —
// which an already-mapped popup window cannot do.
PanelWindow {
	id: root

	// Bar item the content is centred under.
	property Item anchorItem
	property int contentWidth: 0
	property int contentHeight: 0
	property bool open: false

	// Layer-shell surfaces get no keyboard unless they ask for it. Menus that
	// contain a text field turn this on for as long as the field is up.
	property bool keyboardFocus: false

	default property alias content: container.data

	// The window the anchor sits in. One that is not a full-width top bar
	// says where it is on screen (originX/originY) and whether menus should
	// open upward out of it (opensUp); the bar says nothing and gets the
	// old placement.
	readonly property var host: anchorItem?.QsWindow?.window ?? null
	readonly property real originX: host?.originX ?? Config.barMargin
	readonly property bool upward: host?.opensUp ?? false

	// Kept mapped until the closing animation has played out.
	visible: open || container.opacity > 0
	screen: anchorItem?.QsWindow?.window?.screen ?? null

	anchors {
		top: true
		left: true
		right: true
		bottom: true
	}

	// Ignore, and *without* also setting exclusiveZone: assigning that
	// property flips the mode back to Normal, which lets the bar's own
	// reserved strip shrink this layer and drop the menu ~40px too low.
	exclusionMode: ExclusionMode.Ignore
	color: "transparent"
	// Open popups stay up behind the launcher and clipboard, which take the
	// keyboard while they are showing.
	readonly property bool covered: Launcher.open || Clipboard.shown
	focusable: keyboardFocus && !covered
	WlrLayershell.layer: covered ? WlrLayer.Top : WlrLayer.Overlay

	Shortcut {
		sequence: "Escape"
		enabled: root.open && root.keyboardFocus
		onActivated: root.open = false
	}

	// Sits below the content, so anything not on a menu closes it.
	MouseArea {
		anchors.fill: parent
		enabled: root.open
		acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
		onPressed: root.open = false
	}

	Item {
		id: container

		width: root.contentWidth
		height: root.contentHeight

		// Just below the floating bar, or — out of the island at the bottom —
		// just above the item that opened it, growing upward.
		y: root.upward ? anchoredBottom - height : Config.barMargin * 2 + Config.barHeight
		property int anchoredBottom: root.height

		// Centred under the anchor, then pulled back inside the screen if a
		// wide menu near an edge would otherwise hang off it. Computed once per
		// open: bar items resize as their content changes (a new notification
		// bumps the bell's count), and a menu that follows would slide around
		// under the cursor.
		property int anchoredX: Config.barMargin

		function place(): void {
			if (!root.anchorItem) {
				anchoredX = Config.barMargin;
				return;
			}
			const p = root.anchorItem.mapToItem(null, 0, 0);
			const centred = root.originX + p.x + (root.anchorItem.width - width) / 2;
			// A host can name the line menus sit on (the island: just above
			// its resting pill, since it folds away as a menu opens).
			if (root.upward)
				anchoredBottom = Math.round(root.host.popupBottom
					?? root.host.originY + p.y - Config.barMargin - 4);
			anchoredX = Math.round(Math.max(Config.barMargin,
				Math.min(centred, root.width - width - Config.barMargin)));
		}

		x: anchoredX

		// Pops out of the bar: grows from its top edge with a slight
		// overshoot, and shrinks back into it, quicker, on the way out.
		transformOrigin: root.upward ? Item.Bottom : Item.Top
		opacity: root.open ? 1 : 0
		scale: root.open ? 1 : 0.94
		enabled: root.open

		// Panes opening inside the menu change its height; follow that
		// instead of snapping, so the panel grows with what it now holds.
		Behavior on height {
			NumberAnimation { duration: Config.animMed; easing.type: Easing.OutQuint }
		}
		Behavior on opacity {
			NumberAnimation { duration: root.open ? 200 : 140; easing.type: Easing.OutCubic }
		}
		// No overshoot: a bounce on a large surface re-rasterises its text
		// every frame and reads as judder rather than spring.
		Behavior on scale {
			NumberAnimation {
				duration: root.open ? 260 : 160
				easing.type: root.open ? Easing.OutQuint : Easing.InOutCubic
			}
		}
	}
	// The layer is not sized yet at the moment it opens, so place again once it is.
	onOpenChanged: {
		if (open) container.place();
		// Lets the host react: the island closes its dashboard so the menu
		// has the screen to itself.
		if (root.host?.popupOpened) root.host.popupOpened(open);
	}
	onWidthChanged: if (open) container.place()
}
