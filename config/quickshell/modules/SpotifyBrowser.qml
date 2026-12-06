import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import qs
import qs.services
import qs.widgets

// The Spotify card opened out: now playing on the left, the library on the
// right with search at its top. Built only while open (SpotifyCard holds it
// in a LazyLoader), lists are virtualised and covers decoded at 48 px, so the
// cost is paid only while you are looking at it.
//
// Talks to the Web API through scripts/spotify-api.py, one short-lived
// process per request; nothing stays running when this closes.
PanelWindow {
	id: root

	required property var card          // the SpotifyCard that opened us
	readonly property var player: Spotify.player
	readonly property color green: "#1db954"
	readonly property string script: Quickshell.shellPath("scripts/spotify-api.py")

	// ---- account ----
	property bool checked: false
	property bool logged: false
	property string userName: ""
	property string product: ""
	property bool loggingIn: false

	// ---- view ----
	property string tab: "playlists"    // search playlists liked recent top albums artists queue
	property string topKind: "tracks"
	property string topRange: "short_term"
	property var items: []
	property bool loading: false
	property string error: ""
	property var detail: null           // { title, sub, desc, img, uri, items } for playlist / album / artist
	property var stack: []              // previous details, for Back
	property string toast: ""

	// ---- now playing extras from the API ----
	property bool liked: false
	property string apiShuffle: ""
	property string apiRepeat: "off"
	property string deviceName: ""
	property int popularity: 0
	property string nowId: ""

	readonly property var shown: root.detail ? root.detail.items : root.items

	screen: card.screen
	// Grows up from where the card sits, above the system graphs.
	anchors { left: true; bottom: true }
	margins {
		left: Spotify.left
		bottom: Spotify.bottom
	}
	implicitWidth: 780
	implicitHeight: Math.min(620, (screen?.height ?? 900) - Spotify.bottom - Config.barHeight - Config.barMargin * 3 - 8)
	exclusionMode: ExclusionMode.Ignore
	color: "transparent"
	WlrLayershell.layer: WlrLayer.Top
	WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
	WlrLayershell.namespace: "spotify-browser"

	// ---- process plumbing ----
	Component {
		id: request
		Process {
			property var done
			stdout: StdioCollector {
				onStreamFinished: {
					let r;
					try { r = JSON.parse(text); } catch (e) { r = { ok: false, error: "bad reply" }; }
					parent.done?.(r);
					parent.destroy();
				}
			}
		}
	}

	function api(args: var, done) {
		const p = request.createObject(root, { command: ["python3", "-I", root.script].concat(args) });
		p.done = done;
		p.running = true;
	}

	function say(msg: string) { root.toast = msg; toastTimer.restart(); }
	Timer { id: toastTimer; interval: 2200; onTriggered: root.toast = "" }

	function checkLogin() {
		api(["status"], r => {
			root.checked = true;
			root.logged = r.ok && r.logged;
			root.userName = r.name ?? "";
			root.product = r.product ?? "";
			if (!r.ok) root.error = r.error;
			if (root.logged) { root.load(); root.refreshNow(); }
		});
	}

	function login(clientId: string) {
		if (clientId.trim() === "") return;
		root.loggingIn = true;
		api(["login", clientId.trim()], r => {
			root.loggingIn = false;
			if (!r.ok) root.error = r.error;
			root.checkLogin();
		});
	}

	function load() {
		root.detail = null;
		root.stack = [];
		root.error = "";
		let args;
		if (root.tab === "lyrics") { root.items = []; return; }
		switch (root.tab) {
		case "search":
			if (search.text.trim() === "") { root.items = []; return; }
			args = ["search", search.text.trim()]; break;
		case "top": args = ["top", root.topKind, root.topRange]; break;
		default: args = [root.tab];
		}
		root.loading = true;
		const want = root.tab;
		api(args, r => {
			if (root.tab !== want) return;
			root.loading = false;
			if (r.ok) root.items = r.items; else root.error = r.error;
			list.positionViewAtBeginning();
		});
	}

	function open(item) {
		if (item.kind === "track") { root.play(item); return; }
		root.loading = true;
		api([item.kind, item.id], r => {
			root.loading = false;
			if (!r.ok) { root.error = r.error; return; }
			if (root.detail) root.stack = root.stack.concat([root.detail]);
			root.detail = r;
			list.positionViewAtBeginning();
		});
	}

	function back() {
		if (root.stack.length) {
			root.detail = root.stack[root.stack.length - 1];
			root.stack = root.stack.slice(0, -1);
		} else root.detail = null;
	}

	function play(item) {
		const ctx = item.kind === "track" ? (item.ctx || root.detail?.uri || "") : "";
		const args = ctx && !ctx.startsWith("spotify:artist") ? ["play", item.uri, ctx] : ["play", item.uri];
		api(args, r => r.ok ? root.say("Playing " + item.name) : root.say(r.error));
	}

	function enqueue(item) {
		if (item.kind !== "track") { root.play(item); return; }
		api(["enqueue", item.uri], r => r.ok ? root.say("Queued " + item.name) : root.say(r.error));
	}

	function refreshNow() {
		if (!root.logged) return;
		api(["now"], r => {
			if (!r.ok) return;
			root.apiShuffle = r.shuffle ? "on" : "off";
			root.apiRepeat = r.repeat ?? "off";
			root.deviceName = r.device ?? "";
			root.popularity = r.popularity ?? 0;
			if (r.id && r.id !== root.nowId) {
				root.nowId = r.id;
				api(["saved", r.id], s => root.liked = s.ok && s.saved);
			}
			if (root.tab === "queue" && !root.detail) root.load();
		});
	}

	// Track changes: refresh the API view a beat later, once Spotify knows.
	Connections {
		target: root.player
		function onTrackTitleChanged() { nowTimer.restart(); }
	}
	Timer { id: nowTimer; interval: 1200; onTriggered: root.refreshNow() }

	Component.onCompleted: root.checkLogin()

	// Lyrics are fetched only while their tab is open.
	Binding { target: Lyrics; property: "wanted"; value: root.tab === "lyrics" }
	Component.onDestruction: Lyrics.wanted = false

	Shortcut { sequence: "Escape"; onActivated: root.detail ? root.back() : root.card.browsing = false }
	Shortcut { sequence: "Ctrl+F"; onActivated: search.forceActiveFocus() }

	function clock(ms: real): string {
		const s = Math.max(0, Math.floor(ms / 1000));
		return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
	}

	Panel {
		id: frame

		anchors.fill: parent
		clip: true
		border.color: Qt.tint(Config.border, Qt.alpha(root.green, 0.35))

		// Same free blur as the card: artwork decoded at 12 px.
		Image {
			anchors.fill: parent
			source: root.player?.trackArtUrl ?? ""
			sourceSize: Qt.size(12, 12)
			fillMode: Image.PreserveAspectCrop
			opacity: 0.25
			cache: false
			asynchronous: true
		}
		Rectangle {
			anchors.fill: parent
			radius: frame.radius
			color: Qt.alpha(Config.surface, 0.72)
		}

		RowLayout {
			anchors.fill: parent
			anchors.margins: Config.padding + 4
			spacing: 16

			// ================= now playing =================
			ColumnLayout {
				Layout.preferredWidth: 250
				Layout.fillHeight: true
				spacing: 10

				RowLayout {
					Layout.fillWidth: true
					Label { text: ""; color: root.green; font.pixelSize: 18 }
					Label { text: "Spotify"; font.bold: true }
					Item { Layout.fillWidth: true }
					IconButton {   // collapse back to the card
						icon: ""
						onTriggered: root.card.browsing = false
					}
				}

				Rectangle {
					Layout.preferredWidth: 250
					Layout.preferredHeight: 250
					radius: Config.radius - 2
					color: Config.bgAlt
					clip: true
					Image {
						anchors.fill: parent
						source: root.player?.trackArtUrl ?? ""
						sourceSize: Qt.size(250, 250)
						fillMode: Image.PreserveAspectCrop
						asynchronous: true
						cache: false
					}
				}

				RowLayout {
					Layout.fillWidth: true
					ColumnLayout {
						Layout.fillWidth: true
						Layout.minimumWidth: 0
						spacing: 1
						Label {
							Layout.fillWidth: true
							text: root.player?.trackTitle ?? ""
							font.bold: true
							font.pixelSize: Config.fontSize + 2
							elide: Text.ElideRight
						}
						Label {
							Layout.fillWidth: true
							text: root.player?.trackArtist ?? ""
							color: Config.fgDim
							elide: Text.ElideRight
						}
						Label {
							Layout.fillWidth: true
							text: root.player?.trackAlbum ?? ""
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 3
							elide: Text.ElideRight
						}
					}
					IconButton {   // like / unlike
						visible: root.logged && root.nowId !== ""
						icon: root.liked ? "" : ""
						active: root.liked
						size: 18
						onTriggered: {
							const was = root.liked;
							root.liked = !was;
							root.api([was ? "unsave" : "save", root.nowId], r => {
								if (!r.ok) { root.liked = was; root.say(r.error); }
								else root.say(was ? "Removed from Liked Songs" : "Added to Liked Songs");
							});
						}
					}
				}

				// progress
				Item {
					id: bar
					Layout.fillWidth: true
					Layout.preferredHeight: 12
					readonly property real len: root.card.length
					readonly property real frac: Math.min(1, root.card.position / Math.max(1, len))
					Rectangle {
						anchors.verticalCenter: parent.verticalCenter
						width: parent.width; height: 4; radius: 2
						color: Config.bgAlt
						Rectangle {
							width: parent.width * bar.frac; height: 4; radius: 2
							color: root.green
							Behavior on width { NumberAnimation { duration: 1000 } }
						}
					}
					MouseArea {
						anchors.fill: parent
						enabled: root.player?.canSeek ?? false
						cursorShape: Qt.PointingHandCursor
						onClicked: mouse => root.player.position = bar.len * mouse.x / width
					}
				}
				RowLayout {
					Layout.fillWidth: true
					Label { text: root.card.clock(root.card.position); color: Config.fgDim; font.pixelSize: Config.fontSize - 3 }
					Item { Layout.fillWidth: true }
					Label { text: root.card.clock(root.card.length); color: Config.fgDim; font.pixelSize: Config.fontSize - 3 }
				}

				RowLayout {
					Layout.alignment: Qt.AlignHCenter
					spacing: 4
					IconButton {
						icon: ""
						visible: root.logged
						active: root.apiShuffle === "on"
						onTriggered: {
							const s = root.apiShuffle === "on" ? "false" : "true";
							root.apiShuffle = s === "true" ? "on" : "off";
							root.api(["shuffle", s], r => { if (!r.ok) root.say(r.error); });
						}
					}
					IconButton { icon: Config.icons.prev; onTriggered: root.player?.previous() }
					IconButton {
						icon: root.card.playing ? Config.icons.pause : Config.icons.play
						big: true
						onTriggered: root.player?.togglePlaying()
					}
					IconButton { icon: Config.icons.next; onTriggered: root.player?.next() }
					IconButton {
						icon: Config.icons.repeat
						visible: root.logged
						active: root.apiRepeat !== "off"
						badge: root.apiRepeat === "track" ? "1" : ""
						onTriggered: {
							const next = { off: "context", context: "track", track: "off" }[root.apiRepeat] ?? "off";
							root.apiRepeat = next;
							root.api(["repeat", next], r => { if (!r.ok) root.say(r.error); });
						}
					}
				}

				Label {
					Layout.fillWidth: true
					visible: root.logged
					horizontalAlignment: Text.AlignHCenter
					text: (root.deviceName ? "  " + root.deviceName : "")
						+ (root.popularity ? "    " + root.popularity + "/100" : "")
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 4
					elide: Text.ElideRight
				}

				// Lyric line, when the overlay has synced lyrics.
				Label {
					Layout.fillWidth: true
					visible: Lyrics.shown && Lyrics.synced && text !== ""
					text: Lyrics.lines[Lyrics.index]?.text ?? ""
					color: root.green
					font.italic: true
					wrapMode: Text.WordWrap
					horizontalAlignment: Text.AlignHCenter
					maximumLineCount: 2
					elide: Text.ElideRight
				}

				Item { Layout.fillHeight: true }

				Label {
					Layout.fillWidth: true
					text: root.logged ? "  " + root.userName + (root.product ? " · " + root.product : "")
						: ""
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 4
					elide: Text.ElideRight
				}
			}

			Rectangle { Layout.fillHeight: true; Layout.preferredWidth: 1; color: Config.border }

			// ================= library =================
			ColumnLayout {
				Layout.fillWidth: true
				Layout.fillHeight: true
				spacing: 10
				visible: root.logged || root.tab === "lyrics"

				// search, typed right here
				Rectangle {
					Layout.fillWidth: true
					Layout.preferredHeight: 36
					radius: 18
					color: Config.bgAlt
					border.width: search.activeFocus ? 1 : 0
					border.color: root.green

					RowLayout {
						anchors.fill: parent
						anchors.leftMargin: 14
						anchors.rightMargin: 10
						spacing: 8
						Label { text: ""; color: search.activeFocus ? root.green : Config.fgDim }
						TextInput {
							id: search
							Layout.fillWidth: true
							color: Config.fg
							font.family: Config.font
							font.pixelSize: Config.fontSize
							clip: true
							selectByMouse: true
							onTextEdited: debounce.restart()
							onAccepted: { debounce.stop(); root.tab = "search"; root.load(); }
							Keys.onEscapePressed: { if (text) text = ""; else focus = false; }
							Label {
								anchors.verticalCenter: parent.verticalCenter
								text: "Songs, artists, albums, playlists…"
								color: Config.fgDim
								visible: search.text === ""
							}
						}
						IconButton {
							visible: search.text !== ""
							icon: ""
							size: 12
							onTriggered: { search.text = ""; if (root.tab === "search") root.items = []; }
						}
					}
					// Search as you type, but not a request per key.
					Timer {
						id: debounce
						interval: 400
						onTriggered: if (search.text.trim().length > 1) { root.tab = "search"; root.load(); }
					}
				}

				// tabs
				Flow {
					Layout.fillWidth: true
					spacing: 6
					Repeater {
						model: [
							["playlists", "", "Playlists"],
							["liked", "", "Liked"],
							["recent", "", "Recent"],
							["top", "", "Top"],
							["albums", "", "Albums"],
							["artists", "", "Artists"],
							["queue", "", "Queue"],
						].concat(search.text !== "" ? [["search", "", "Results"]] : [])
						Rectangle {
							required property var modelData
							readonly property bool on: root.tab === modelData[0] && !root.detail
							width: chip.implicitWidth + 20
							height: 26
							radius: 13
							color: on ? root.green : (chipMouse.containsMouse ? Config.hover(Config.bgAlt) : Config.bgAlt)
							Label {
								id: chip
								anchors.centerIn: parent
								text: modelData[1] + "  " + modelData[2]
								color: parent.on ? "#000000" : Config.fg
								font.pixelSize: Config.fontSize - 2
							}
							MouseArea {
								id: chipMouse
								anchors.fill: parent
								hoverEnabled: true
								cursorShape: Qt.PointingHandCursor
								onClicked: { root.tab = modelData[0]; root.load(); }
							}
						}
					}
				}

				// top: what and over when
				Row {
					visible: root.tab === "top" && !root.detail
					spacing: 6
					Repeater {
						model: [["tracks", "Tracks"], ["artists", "Artists"], ["|", ""],
							["short_term", "4 weeks"], ["medium_term", "6 months"], ["long_term", "All time"]]
						Item {
							required property var modelData
							readonly property bool isRange: modelData[0].endsWith("_term")
							readonly property bool on: isRange ? root.topRange === modelData[0] : root.topKind === modelData[0]
							width: modelData[0] === "|" ? 8 : t.implicitWidth + 14
							height: 22
							Label {
								id: t
								anchors.centerIn: parent
								text: modelData[1]
								color: parent.on ? root.green : Config.fgDim
								font.pixelSize: Config.fontSize - 3
								font.underline: parent.on
							}
							MouseArea {
								anchors.fill: parent
								enabled: modelData[0] !== "|"
								cursorShape: Qt.PointingHandCursor
								onClicked: {
									if (parent.isRange) root.topRange = modelData[0]; else root.topKind = modelData[0];
									root.load();
								}
							}
						}
					}
				}

				// detail header (playlist / album / artist)
				RowLayout {
					Layout.fillWidth: true
					visible: root.detail !== null
					spacing: 12
					IconButton { icon: ""; onTriggered: root.back() }
					Rectangle {
						Layout.preferredWidth: 64; Layout.preferredHeight: 64
						radius: 6; color: Config.bgAlt; clip: true
						Image {
							anchors.fill: parent
							source: root.detail?.img ?? ""
							sourceSize: Qt.size(64, 64)
							fillMode: Image.PreserveAspectCrop
							asynchronous: true
							cache: false
						}
					}
					ColumnLayout {
						Layout.fillWidth: true
						Layout.minimumWidth: 0
						spacing: 1
						Label { Layout.fillWidth: true; text: root.detail?.title ?? ""; font.bold: true; font.pixelSize: Config.fontSize + 3; elide: Text.ElideRight }
						Label { Layout.fillWidth: true; text: root.detail?.sub ?? ""; color: Config.fgDim; elide: Text.ElideRight }
						Label {
							Layout.fillWidth: true
							text: (root.detail?.desc ?? "").replace(/<[^>]*>/g, "")
							color: Config.fgDim
							font.pixelSize: Config.fontSize - 3
							elide: Text.ElideRight
							visible: text !== ""
						}
					}
					Rectangle {   // play the whole thing
						Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 20
						color: root.green
						Label { anchors.centerIn: parent; text: Config.icons.play; color: "#000000" }
						MouseArea {
							anchors.fill: parent
							cursorShape: Qt.PointingHandCursor
							onClicked: root.api(["play", root.detail.uri], r => r.ok ? root.say("Playing " + root.detail.title) : root.say(r.error))
						}
					}
				}

				// the list
				Item {
					Layout.fillWidth: true
					Layout.fillHeight: true

					ListView {
						id: lyricView
						anchors.fill: parent
						visible: root.tab === "lyrics" && !root.detail
						clip: true
						model: visible ? Lyrics.lines : []
						spacing: 6
						cacheBuffer: 0
						highlightRangeMode: ListView.ApplyRange
						preferredHighlightBegin: height / 2 - 20
						preferredHighlightEnd: height / 2 + 20
						highlightMoveDuration: 400
						currentIndex: Lyrics.synced ? Lyrics.index : -1
						delegate: Label {
							required property var modelData
							required property int index
							readonly property bool now: Lyrics.synced && index === Lyrics.index
							width: lyricView.width - 8
							text: modelData.text || "♪"
							wrapMode: Text.WordWrap
							horizontalAlignment: Text.AlignHCenter
							font.pixelSize: now ? Config.fontSize + 5 : Config.fontSize + 1
							font.bold: now
							color: now ? root.green : (Lyrics.synced && index < Lyrics.index ? Config.fgDim : Config.fg)
							opacity: now || !Lyrics.synced ? 1 : 0.6
							Behavior on font.pixelSize { NumberAnimation { duration: 200 } }
							MouseArea {   // click a timed line to jump there
								anchors.fill: parent
								enabled: Lyrics.synced && modelData.time >= 0 && (root.player?.canSeek ?? false)
								cursorShape: Qt.PointingHandCursor
								onClicked: root.player.position = Math.max(0, modelData.time - Lyrics.offset)
							}
						}
					}
					Label {
						anchors.centerIn: parent
						visible: root.tab === "lyrics" && !root.detail && Lyrics.lines.length === 0
						text: !Config.lyrics ? "Lyrics are turned off in Config.qml"
							: ({ searching: "Finding lyrics…", instrumental: "♪ Instrumental", missing: "No lyrics found for this track",
								error: "Couldn't reach lrclib.net" })[Lyrics.status] ?? "Waiting for the track…"
						color: Config.fgDim
					}

					ListView {
						id: list
						anchors.fill: parent
						visible: !(root.tab === "lyrics" && !root.detail)
						clip: true
						model: root.shown
						spacing: 2
						cacheBuffer: 0
						boundsBehavior: Flickable.StopAtBounds
						reuseItems: true

						delegate: Rectangle {
							id: row
							required property var modelData
							required property int index
							readonly property bool playingNow: modelData.kind === "track" && modelData.id === root.nowId
							width: list.width - 8
							height: 52
							radius: 6
							color: rowMouse.containsMouse ? Config.hover(Config.bgAlt) : (playingNow ? Qt.alpha(root.green, 0.12) : "transparent")

							RowLayout {
								anchors.fill: parent
								anchors.leftMargin: 6
								anchors.rightMargin: 8
								spacing: 10

								Label {
									Layout.preferredWidth: 22
									horizontalAlignment: Text.AlignRight
									text: row.playingNow ? "" : (row.modelData.kind === "track" ? row.index + 1 : "")
									color: row.playingNow ? root.green : Config.fgDim
									font.pixelSize: Config.fontSize - 3
									visible: root.detail !== null || root.tab !== "search"
								}
								Rectangle {
									Layout.preferredWidth: 40; Layout.preferredHeight: 40
									radius: row.modelData.kind === "artist" ? 20 : 4
									color: Config.bgAlt
									clip: true
									Image {
										anchors.fill: parent
										source: row.modelData.img ?? ""
										sourceSize: Qt.size(48, 48)
										fillMode: Image.PreserveAspectCrop
										asynchronous: true
										cache: false
									}
								}
								ColumnLayout {
									Layout.fillWidth: true
									Layout.minimumWidth: 0
									spacing: 0
									Label {
										Layout.fillWidth: true
										text: (row.modelData.explicit ? " " : "") + row.modelData.name
										color: row.playingNow ? root.green : Config.fg
										elide: Text.ElideRight
									}
									Label {
										Layout.fillWidth: true
										text: {
											const k = { track: "", album: "Album · ", artist: "Artist · ", playlist: "Playlist · " }[row.modelData.kind] ?? "";
											return k + row.modelData.sub + (row.modelData.extra ? "  ·  " + row.modelData.extra : "");
										}
										color: Config.fgDim
										font.pixelSize: Config.fontSize - 3
										elide: Text.ElideRight
									}
								}
								Label {
									visible: row.modelData.kind === "track"
									text: root.clock(row.modelData.ms ?? 0)
									color: Config.fgDim
									font.pixelSize: Config.fontSize - 3
								}
								IconButton {   // add to queue
									visible: rowMouse.containsMouse && row.modelData.kind === "track"
									icon: ""
									size: 12
									onTriggered: root.enqueue(row.modelData)
								}
								Label {
									visible: row.modelData.kind !== "track"
									text: ""
									color: Config.fgDim
									font.pixelSize: 11
								}
							}

							MouseArea {
								id: rowMouse
								anchors.fill: parent
								z: -1
								hoverEnabled: true
								acceptedButtons: Qt.LeftButton | Qt.RightButton
								cursorShape: Qt.PointingHandCursor
								onClicked: mouse => mouse.button === Qt.RightButton ? root.enqueue(row.modelData) : root.open(row.modelData)
							}
						}
					}

					Label {
						anchors.centerIn: parent
						visible: !root.loading && root.shown.length === 0 && root.tab !== "lyrics"
						text: root.error !== "" ? root.error
							: root.tab === "search" ? "Type to search Spotify" : "Nothing here"
						color: root.error !== "" ? Config.red : Config.fgDim
					}
					Label {
						anchors.centerIn: parent
						visible: root.loading
						text: "Loading…"
						color: Config.fgDim
					}
				}

				Label {
					Layout.fillWidth: true
					text: "Click to play · right-click or + to queue · Ctrl+F search · Esc back"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 5
					horizontalAlignment: Text.AlignHCenter
				}
			}

			// ================= one-time setup =================
			ColumnLayout {
				Layout.fillWidth: true
				Layout.fillHeight: true
				visible: !root.logged && root.tab !== "lyrics"
				spacing: 12

				Item { Layout.fillHeight: true }
				Label { text: "  Connect Spotify"; color: root.green; font.pixelSize: Config.fontSize + 6; font.bold: true }
				Label {
					Layout.fillWidth: true
					wrapMode: Text.WordWrap
					color: Config.fgDim
					text: !root.checked ? "Checking…"
						: "Search, playlists, Liked Songs, history and top charts come from Spotify's Web API, which needs your own free app key:\n\n"
						+ "1.  Open developer.spotify.com/dashboard → Create app\n"
						+ "2.  Redirect URI:  http://127.0.0.1:8898/callback\n"
						+ "3.  Tick \"Web API\", save, and copy the Client ID\n"
						+ "4.  Paste it below and press Enter, then approve in the browser"
				}
				Rectangle {
					Layout.fillWidth: true
					Layout.preferredHeight: 36
					radius: 18
					color: Config.bgAlt
					border.width: 1
					border.color: clientId.activeFocus ? root.green : Config.border
					TextInput {
						id: clientId
						anchors.fill: parent
						anchors.leftMargin: 14
						anchors.rightMargin: 14
						verticalAlignment: TextInput.AlignVCenter
						color: Config.fg
						font.family: Config.font
						font.pixelSize: Config.fontSize
						clip: true
						enabled: !root.loggingIn
						onAccepted: root.login(text)
						Label {
							anchors.verticalCenter: parent.verticalCenter
							text: root.loggingIn ? "Waiting for the browser…" : "Client ID"
							color: Config.fgDim
							visible: clientId.text === "" || root.loggingIn
						}
					}
				}
				Label {
					text: "\uf130  Just show lyrics for now"
					color: root.green
					font.underline: true
					MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.tab = "lyrics" }
				}
				Label {
					visible: root.error !== ""
					text: root.error
					color: Config.red
					font.pixelSize: Config.fontSize - 2
				}
				Item { Layout.fillHeight: true }
			}
		}

		// toast
		Rectangle {
			anchors.horizontalCenter: parent.horizontalCenter
			anchors.bottom: parent.bottom
			anchors.bottomMargin: 34
			visible: root.toast !== ""
			width: toastLabel.implicitWidth + 24
			height: 28
			radius: 14
			color: Config.bgAlt
			border.color: root.green
			Label { id: toastLabel; anchors.centerIn: parent; text: root.toast; font.pixelSize: Config.fontSize - 2 }
		}
	}

	component IconButton: MouseArea {
		id: btn
		property string icon
		property bool big: false
		property bool active: false
		property int size: 14
		property string badge: ""
		signal triggered()

		implicitWidth: big ? 46 : 32
		implicitHeight: big ? 46 : 32
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		onClicked: triggered()
		scale: pressed ? 0.88 : 1
		Behavior on scale { NumberAnimation { duration: Config.animFast } }

		Rectangle {
			anchors.fill: parent
			radius: width / 2
			color: btn.big ? root.green : (btn.containsMouse ? Config.hover(Config.bgAlt) : "transparent")
		}
		Label {
			anchors.centerIn: parent
			text: btn.icon
			font.pixelSize: btn.big ? 18 : btn.size
			color: btn.big ? "#000000" : (btn.active ? root.green : Config.fg)
		}
		Label {
			visible: btn.badge !== ""
			anchors.right: parent.right
			anchors.top: parent.top
			anchors.margins: 3
			text: btn.badge
			color: root.green
			font.pixelSize: 8
			font.bold: true
		}
	}
}
