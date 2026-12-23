import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs
import qs.widgets

Pill {
	id: root

	visible: SystemTray.items.values.length > 0

	Repeater {
		model: SystemTray.items

		MouseArea {
			id: entry
			required property SystemTrayItem modelData

			Layout.preferredWidth: Config.fontSize + 4
			Layout.preferredHeight: Config.fontSize + 4

			acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
			hoverEnabled: true

			onClicked: event => {
				// Some items have nothing but a menu; activating them does nothing.
				if (event.button === Qt.LeftButton && !modelData.onlyMenu) modelData.activate();
				else if (event.button === Qt.MiddleButton) modelData.secondaryActivate();
				else if (modelData.hasMenu) menuAnchor.open();
			}

			IconImage {
				anchors.fill: parent
				source: entry.modelData.icon
			}

			QsMenuAnchor {
				id: menuAnchor
				menu: entry.modelData.menu
				anchor.item: entry
				// Opens up out of the island at the bottom, down out of a top bar.
				anchor.rect.y: Config.barAtBottom ? -Config.barMargin : entry.height + Config.barMargin
				anchor.gravity: Config.barAtBottom ? (Edges.Top | Edges.Right) : (Edges.Bottom | Edges.Right)
			}
		}
	}
}
