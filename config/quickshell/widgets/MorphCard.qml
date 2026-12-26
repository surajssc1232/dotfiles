import QtQuick
import qs

// A Panel that opens and closes with the quick pop every popup has. Used like a Panel,
// plus `open`; keep the window mapped while `showing`.
Morph {
	id: c

	default property alias body: panel.data

	data: [
		Panel {
			id: panel
			anchors.fill: parent
		}
	]
}
