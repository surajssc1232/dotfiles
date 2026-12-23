import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.services
import qs.widgets

// Battery level; click for time remaining and the CPU power profile.
Pill {
	id: root

	readonly property var battery: UPower.displayDevice
	readonly property int percent: battery ? Math.round(battery.percentage * 100) : 0
	readonly property bool charging: battery?.state === UPowerDeviceState.Charging
		|| battery?.state === UPowerDeviceState.FullyCharged

	readonly property int menuWidth: 240
	readonly property int rowHeight: 30

	// Hidden on desktops, where there is no battery to report.
	visible: battery?.isLaptopBattery ?? false

	interactive: true
	onClicked: layer.open = !layer.open

	// Mice, headsets and controllers report through UPower too, but their
	// icon names are battery levels rather than device types, so the type is
	// what gets mapped.
	function deviceIcon(type): string {
		switch (type) {
		case UPowerDeviceType.Mouse: return Config.icons.device["input-mouse"];
		case UPowerDeviceType.Keyboard: return Config.icons.device["input-keyboard"];
		case UPowerDeviceType.Headset: return Config.icons.device["audio-headset"];
		case UPowerDeviceType.Headphones: return Config.icons.device["audio-headphones"];
		case UPowerDeviceType.Speakers: return Config.icons.device["audio-speakers"];
		case UPowerDeviceType.GamingInput: return Config.icons.device["input-gaming"];
		case UPowerDeviceType.Phone: return Config.icons.device["phone"];
		case UPowerDeviceType.Tablet: return Config.icons.device["input-tablet"];
		default: return Config.icons.device["unknown"];
		}
	}

	// Seconds to a human phrase; UPower reports 0 when it has no estimate yet.
	function remaining(): string {
		if (!root.battery) return "";
		const secs = root.charging ? root.battery.timeToFull : root.battery.timeToEmpty;
		if (!secs || secs <= 0)
			return root.battery.state === UPowerDeviceState.FullyCharged ? "Full" : "Estimating…";

		// Rounded as a whole, so 1h 59m 40s is "2h 0m" and not "1h 60m".
		const total = Math.round(secs / 60);
		const hours = Math.floor(total / 60);
		const mins = total % 60;
		const time = hours > 0 ? hours + "h " + mins + "m" : mins + "m";
		return time + (root.charging ? " to full" : " left");
	}

	Label {
		text: root.charging
			? Config.icons.charging
			: Config.icons.battery[Math.min(4, Math.floor(root.percent / 20))]
		color: root.charging ? Config.green
			: root.percent <= 15 ? Config.red
			: root.percent <= 30 ? Config.yellow
			: Config.fg
	}

	Label {
		text: root.percent + "%"
	}

	// Only worth the space when it is not the default.
	Label {
		text: Power.icon(Power.profile)
		color: Power.profile === "performance" ? Config.red
			: Power.profile === "power-saver" ? Config.green
			: Config.fgDim
		font.pixelSize: Config.fontSize - 3
		visible: Power.available && Power.profile !== "balanced"
	}

	PopupLayer {
		id: layer

		anchorItem: root
		contentWidth: root.menuWidth
		contentHeight: body.implicitHeight + Config.inset * 2

		onOpenChanged: {
			Power.active = open;
			if (open) Power.refresh();
		}

		Panel {
			anchors.fill: parent

			ColumnLayout {
				id: body

				anchors.fill: parent
				anchors.margins: Config.inset
				spacing: 8

				Group {

					// ---- status ----
					RowLayout {
						Layout.fillWidth: true
						Layout.leftMargin: 8
						Layout.rightMargin: 8
						Layout.topMargin: 4
						spacing: 8

						Label {
							text: root.percent + "%"
							color: Config.accent
							font.pixelSize: Config.fontSize + 4
						}

						ColumnLayout {
							Layout.fillWidth: true
							Layout.minimumWidth: 0
							spacing: 0

							Label {
								Layout.fillWidth: true
								Layout.minimumWidth: 0
								text: root.charging ? "Charging" : "On battery"
								font.pixelSize: Config.fontSize - 2
								elide: Text.ElideRight
							}

							Label {
								Layout.fillWidth: true
								Layout.minimumWidth: 0
								text: root.remaining()
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 3
								elide: Text.ElideRight
							}
						}
					}

					// Worth showing: a worn battery explains a short runtime.
					Label {
						Layout.fillWidth: true
						Layout.leftMargin: 8
						visible: root.battery?.healthSupported ?? false
						text: "Health " + Math.round((root.battery?.healthPercentage ?? 0)) + "%"
						color: Config.fgDim
						font.pixelSize: Config.fontSize - 4
					}

					// ---- other batteries ----
					// Finding out a headset is flat by having it cut out mid-call
					// is the thing this exists to avoid.
					Repeater {
						model: UPower.devices.values.filter(d => d !== UPower.displayDevice
							&& d.isPresent && !d.isLaptopBattery && d.percentage > 0)

						RowLayout {
							required property var modelData

							Layout.fillWidth: true
							Layout.leftMargin: 8
							Layout.rightMargin: 8
							Layout.topMargin: 4
							spacing: 8

							Label {
								text: root.deviceIcon(modelData.type)
								color: Config.fgDim
								font.pixelSize: Config.fontSize - 2
							}

							Label {
								Layout.fillWidth: true
								Layout.minimumWidth: 0
								text: modelData.model || UPowerDeviceType.toString(modelData.type)
								color: Config.fg
								font.pixelSize: Config.fontSize - 2
								elide: Text.ElideRight
							}

							Label {
								readonly property int percent: Math.round(modelData.percentage * 100)

								text: percent + "%"
								color: percent <= 15 ? Config.red
									: percent <= 30 ? Config.yellow
									: Config.fgDim
								font.pixelSize: Config.fontSize - 2
							}
						}
					}
				}


				Group {
					visible: Power.available

					// ---- power profile ----
					Label {
						Layout.fillWidth: true
						Layout.leftMargin: 8
						visible: Power.available
						text: "Power profile"
						color: Config.accent
						font.pixelSize: Config.fontSize - 2
					}

					Repeater {
						model: Power.available ? Power.profiles : []

						MouseArea {
							id: entry

							required property var modelData
							readonly property bool current: modelData === Power.profile

							Layout.fillWidth: true
							Layout.preferredHeight: root.rowHeight

							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: Power.set(entry.modelData)

							Rectangle {
								anchors.fill: parent
								radius: Config.radius - 4
								color: entry.containsMouse ? Config.bgAlt : "transparent"
								border.width: entry.current ? 1 : 0
								border.color: Config.accent
							}

							RowLayout {
								anchors.fill: parent
								anchors.leftMargin: 8
								anchors.rightMargin: 8
								spacing: 8

								Label {
									text: Power.icon(entry.modelData)
									color: entry.current ? Config.accent : Config.fgDim
									font.pixelSize: Config.fontSize - 1
								}

								Label {
									Layout.fillWidth: true
									Layout.minimumWidth: 0
									text: Power.title(entry.modelData)
									elide: Text.ElideRight
									color: entry.current ? Config.accent : Config.fg
									font.pixelSize: Config.fontSize - 1
								}

								Label {
									text: Config.icons.check
									color: Config.accent
									visible: entry.current
									font.pixelSize: Config.fontSize - 3
								}
							}
						}
					}

					Label {
						Layout.fillWidth: true
						Layout.leftMargin: 8
						Layout.rightMargin: 8
						visible: Power.degraded !== ""
						text: "Degraded: " + Power.degraded
						color: Config.yellow
						font.pixelSize: Config.fontSize - 4
						wrapMode: Text.WordWrap
				}
				}
			}
		}
	}
}
