import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets

// Text in the Spotify browser that opens an artist or album when clicked.
Label {
	id: link

	property var target: null
	property bool small: false
	signal activated(var target)

	Layout.fillWidth: true
	color: link.target && linkMouse.containsMouse ? "#1db954" : Config.fgDim
	font.pixelSize: small ? Config.fontSize - 3 : Config.fontSize
	font.underline: link.target !== null && linkMouse.containsMouse
	elide: Text.ElideRight

	MouseArea {
		id: linkMouse
		anchors.fill: parent
		enabled: link.target !== null
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		onClicked: link.activated(link.target)
	}
}
