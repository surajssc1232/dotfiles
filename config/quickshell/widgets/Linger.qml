import QtQuick
import Quickshell
import qs

// For a popup behind a LazyLoader: `active` follows `on`, but lets go only
// once the popup has had time to fade out.
Scope {
	id: l

	property bool on: false
	property bool active: false

	function sync(): void {
		if (l.on) {
			gone.stop();
			l.active = true;
		} else if (l.active) {
			gone.restart();
		}
	}

	onOnChanged: l.sync()
	Component.onCompleted: l.sync()

	Timer {
		id: gone
		interval: Config.popupOut + 80
		onTriggered: l.active = false
	}
}
