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
	property bool loggingIn: false

	// ---- view ----
	property string tab: "home"      // explore search playlists liked recent top albums artists queue lyrics
	property string genre: ""
	property bool allGenres: false     // explore: every genre shown, wrapped           // explore: "" is new releases
	property var genres: []             // explore: yours first, then popular ones
	readonly property var popularGenres: ["pop", "hip hop", "lofi", "rock", "indie", "r&b", "edm", "jazz",
		"classical", "k-pop", "bollywood", "punjabi", "metal", "acoustic", "chill", "workout"]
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
	property var nowLinks: ({})         // artist_id, album_id, ctx_kind, ctx_id, ctx_name

	readonly property var shown: root.detail ? root.detail.items : root.items

	screen: card.screen
	// Grows up from where the card sits, above the system graphs.
	// One full-screen surface: the panel sits bottom left in it, and the
	// rest of it is the "click here to fold it back" area. A separate catcher
	// window could end up stacked above the panel and eat every click.
	anchors { left: true; right: true; top: true; bottom: true }
	readonly property int panelWidth: 780
	readonly property int panelHeight: Math.min(620, height - Spotify.bottom - Config.barHeight - Config.barMargin * 3 - 8)
	exclusionMode: ExclusionMode.Ignore
	color: "transparent"
	WlrLayershell.layer: WlrLayer.Bottom
	WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
	WlrLayershell.namespace: "spotify-browser"

	// ---- process plumbing ----
	Component {
		id: request
		Process {
			id: proc
			property var done
			stdout: StdioCollector {
				onStreamFinished: {
					let r;
					try { r = JSON.parse(text); } catch (e) { r = { ok: false, error: "bad reply" }; }
					// The hidden player isn't signed in yet: open its one-time login window.
					if (r.error === "player_login") {
						Quickshell.execDetached([Quickshell.shellDir + "/scripts/spotify-player.sh", "login"]);
						r.error = "Sign in to Spotify in the window that opened (only needed once), close it, then press play again";
						toastTimer.interval = 8000;
					}
					proc.done?.(r);
					proc.destroy();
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
	Timer { id: toastTimer; interval: 2200; onTriggered: { root.toast = ""; interval = 2200; } }

	function checkLogin() {
		api(["status"], r => {
			Spotify.loginChecked = true;
			Spotify.logged = r.ok && r.logged;
			Spotify.userName = r.name ?? "";
			Spotify.product = r.product ?? "";
			if (!r.ok && !Spotify.logged) root.error = r.error;
			if (Spotify.logged) { root.load(); root.refreshNow(); }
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
		case "home":
			root.loading = Spotify.homeSections.length === 0;
			api(["home"], r => {
				root.loading = false;
				if (r.ok) Spotify.homeSections = r.sections;
				else if (!Spotify.homeSections.length) root.error = r.error;
			});
			root.items = [];
			return;
		case "explore": args = root.genre === "" ? ["explore"] : ["genre", root.genre]; break;
		default: args = [root.tab];
		}
		root.loading = true;
		const want = root.tab;
		api(args, r => {
			if (root.tab !== want) return;
			root.loading = false;
			if (r.ok && r.genres) root.genres = r.genres.concat(root.popularGenres.filter(g => r.genres.indexOf(g) === -1));
			if (r.ok) root.items = want === "queue" ? root.tidyQueue(Spotify.filterQueue(r.items)) : r.items;
			else root.error = r.error;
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
		// A lone song gets a radio queue built behind it, which takes a moment.
		if (args.length === 2 && item.kind === "track") root.say("Starting radio from " + item.name + "…");
		else root.say("Starting " + item.name + "…");
		api(args, r => {
			root.say(r.ok ? (args.length === 2 && item.kind === "track" ? "Radio: " + item.name + " + 30 similar songs" : "Playing " + item.name) : r.error);
			nowTimer.restart();
		});
	}

	// Spotify offers no way to delete from the queue, so a removed song is
	// hidden here and skipped by Spotify.qml when it comes up.
	// On repeat-one Spotify reports the playing song ~20 times as "the
	// queue"; show it once, flagged, instead of a wall of copies.
	function tidyQueue(items): var {
		if (root.apiRepeat !== "track" || items.length === 0) return items;
		const now = items[0];
		const rest = items.slice(1).filter(i => i.id !== now.id);
		return [Object.assign({}, now, { extra: "\uf01e Repeating this song" })].concat(rest);
	}

	function unqueue(item) {
		Spotify.removeFromQueue(item.name, item.sub);
		root.items = root.items.filter(i => i !== item);
		root.say("Removed " + item.name + " from queue");
	}

	function enqueue(item) {
		if (item.kind !== "track") { root.play(item); return; }
		api(["enqueue", item.uri], r => r.ok ? root.say("Queued " + item.name) : root.say(r.error));
	}

	// ---- right-click menu ----
	property var menuItem: null
	property real menuX: 0
	property real menuY: 0
	property int menuSaved: -1          // -1 unknown, 0 no, 1 yes
	property bool menuPlaylists: false  // showing the "add to playlist" list
	property var mine: null             // your own playlists, fetched once

	function openMenu(item, x: real, y: real) {
		root.menuItem = item;
		root.menuX = x;
		root.menuY = y;
		root.menuSaved = -1;
		root.menuPlaylists = false;
		if (item.kind === "track" && item.id)
			api(["saved", item.id], r => { if (root.menuItem === item) root.menuSaved = r.ok && r.saved ? 1 : 0; });
	}

	// The playing track, shaped like a list row.
	function nowItem(): var {
		return {
			kind: "track", id: root.nowId, uri: "spotify:track:" + root.nowId,
			name: root.player?.trackTitle ?? "", sub: root.player?.trackArtist ?? "",
			album_id: root.nowLinks.album_id ?? "", artist_id: root.nowLinks.artist_id ?? "",
			url: "https://open.spotify.com/track/" + root.nowId,
			ctx: root.nowLinks.context ?? ""
		};
	}

	function closeMenu() { root.menuItem = null; root.menuPlaylists = false; }

	function menuActions(item): var {
		if (!item) return [];
		const a = [];
		if (item.kind === "track") {
			a.push(["\uf04b", "Play", () => root.play(item)]);
			if (item.qpos)
				a.push(["\uf00d", "Remove from queue", () => root.unqueue(item)]);
			if (item.qpos)
				a.push(["\uf051", "Skip to here", () => root.api(["skip", String(item.qpos)], r => {
					root.say(r.ok ? "Skipped to " + item.name : r.error);
					nowTimer.restart();
				})]);
			a.push(["\uf03a", "Add to queue", () => root.enqueue(item)]);
			a.push([root.menuSaved === 1 ? "\uf004" : "\uf08a",
				root.menuSaved === 1 ? "Remove from Liked Songs" : "Save to Liked Songs",
				() => {
					const was = root.menuSaved === 1;
					api([was ? "unsave" : "save", item.id], r => {
						root.say(r.ok ? (was ? "Removed from Liked Songs" : "Saved to Liked Songs") : r.error);
						if (r.ok && item.id === root.nowId) root.liked = !was;
					});
				}]);
			a.push(["\uf067", "Add to playlist…", () => root.showPlaylists(), true]);
			if (item.album_id) a.push(["\uf51f", "Go to album", () => root.open({ kind: "album", id: item.album_id })]);
			if (item.artist_id) a.push(["\uf007", "Go to artist", () => root.open({ kind: "artist", id: item.artist_id })]);
		} else {
			a.push(["\uf04b", "Play", () => root.api(["play", item.uri], r => root.say(r.ok ? "Playing " + item.name : r.error))]);
			a.push(["\uf07c", "Open", () => root.open(item)]);
			if (item.kind === "album" && item.artist_id)
				a.push(["\uf007", "Go to artist", () => root.open({ kind: "artist", id: item.artist_id })]);
		}
		if (item.url) {
			a.push(["\uf0c5", "Copy link", () => { Quickshell.execDetached(["wl-copy", item.url]); root.say("Link copied"); }]);
			a.push(["\uf35d", "Open in Helium", () => Quickshell.execDetached(["helium", item.url])]);
		}
		return a;
	}

	function showPlaylists() {
		root.menuPlaylists = true;
		if (root.mine === null)
			api(["mine"], r => root.mine = r.ok ? r.items : []);
	}

	function addTo(pl) {
		const item = root.menuItem;
		root.closeMenu();
		api(["addto", pl.id, item.uri], r => root.say(r.ok ? "Added to " + pl.name
			: (/scope/i.test(r.error) ? "Reconnect needed for playlists: click your name at the bottom left" : r.error)));
	}

	function refreshNow() {
		if (!Spotify.logged) return;
		api(["now"], r => {
			if (!r.ok) return;
			root.apiShuffle = r.shuffle ? "on" : "off";
			root.apiRepeat = r.repeat ?? "off";
			root.deviceName = r.device ?? "";
			root.popularity = r.popularity ?? 0;
			root.nowLinks = r;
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

	// Opening and closing: the panel grows out of the card's own rectangle.
	property real t: 0
	NumberAnimation on t { id: openAnim; from: 0; to: 1; duration: 380; easing.type: Easing.OutCubic; running: false }
	// Start once the panel has been built and drawn a first frame, so the
	// construction does not eat the opening frames.
	Timer { interval: 32; running: true; onTriggered: openAnim.start() }
	NumberAnimation {
		id: closeAnim
		target: root; property: "t"; to: 0
		duration: 260; easing.type: Easing.InCubic
		onFinished: root.card.browsing = false
	}
	function close() { if (!closeAnim.running) { openAnim.stop(); closeAnim.start(); } }

	Component.onCompleted: root.checkLogin()

	// Lyrics are fetched only while their tab is open.
	Binding { target: Lyrics; property: "wanted"; value: root.tab === "lyrics" }
	Component.onDestruction: Lyrics.wanted = false

	Shortcut { sequence: "Escape"; onActivated: root.menuItem ? root.closeMenu() : root.detail ? root.back() : root.close() }
	Shortcut { sequence: "Ctrl+F"; onActivated: search.forceActiveFocus() }

	function clock(ms: real): string {
		const s = Math.max(0, Math.floor(ms / 1000));
		return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
	}

	// niri focuses whatever is under the pointer, so losing focus only means
	// the mouse moved away: close the right-click menu then, nothing more.
	// Collapsing is on a click, handled by the catcher in SpotifyCard.
	readonly property bool focused: frame.Window.active
	onFocusedChanged: if (!root.focused) root.closeMenu()

	// Bare desktop around the panel: a click there folds it back.
	MouseArea {
		anchors.fill: parent
		acceptedButtons: Qt.LeftButton | Qt.RightButton
		onClicked: root.menuItem ? root.closeMenu() : root.close()
	}

	Panel {
		id: frame

		x: Spotify.left
		y: root.height - Spotify.bottom - height
		width: 360 + (root.panelWidth - 360) * root.t
		height: root.card.cardHeight + (root.panelHeight - root.card.cardHeight) * root.t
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
			// Laid out at full size from the start so nothing reflows while
			// the box grows; the frame's clip reveals it.
			x: Config.padding + 4
			y: frame.height - height - Config.padding - 4
			width: root.panelWidth - (Config.padding + 4) * 2
			height: root.panelHeight - (Config.padding + 4) * 2
			opacity: Math.max(0, (root.t - 0.35) / 0.65)
			spacing: 16

			// ================= now playing =================
			ColumnLayout {
				id: nowCol
				Layout.preferredWidth: 250
				Layout.fillHeight: true
				spacing: 10

				// Right-click anywhere here: the same menu as a song in a list,
				// for what is playing now.
				TapHandler {
					acceptedButtons: Qt.RightButton
					enabled: Spotify.logged && root.nowId !== ""
					onTapped: point => {
						const p = nowCol.mapToItem(frame, point.position.x, point.position.y);
						root.openMenu(root.nowItem(), p.x, p.y);
					}
				}

				RowLayout {
					Layout.fillWidth: true
					Label { text: ""; color: root.green; font.pixelSize: 18 }
					Label { text: "Spotify"; font.bold: true }
					Item { Layout.fillWidth: true }
					IconButton {   // collapse back to the card
						icon: ""
						onTriggered: root.close()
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
						SpotifyLink {
							onActivated: t => root.open(t)
							text: root.player?.trackArtist ?? ""
							target: root.nowLinks.artist_id ? { kind: "artist", id: root.nowLinks.artist_id } : null
						}
						SpotifyLink {
							onActivated: t => root.open(t)
							text: root.player?.trackAlbum ?? ""
							small: true
							target: root.nowLinks.album_id ? { kind: "album", id: root.nowLinks.album_id } : null
						}
					}
					IconButton {   // like / unlike
						visible: Spotify.logged && root.nowId !== ""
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

				// Where this is playing from: the playlist, album or artist.
				Rectangle {
					Layout.fillWidth: true
					Layout.preferredHeight: 30
					visible: !!root.nowLinks.ctx_name
					radius: 15
					color: fromMouse.containsMouse ? Config.hover(Config.bgAlt) : Config.bgAlt
					Label {
						anchors.fill: parent
						anchors.leftMargin: 12
						anchors.rightMargin: 12
						text: (({ playlist: "\uf0cb", album: "\uf51f", artist: "\uf007", liked: "\uf004" })[root.nowLinks.ctx_kind] ?? "\uf001") + "  Playing from "
							+ root.nowLinks.ctx_name + "  \uf054"
						color: fromMouse.containsMouse ? root.green : Config.fg
						font.pixelSize: Config.fontSize - 3
						elide: Text.ElideRight
					}
					MouseArea {
						id: fromMouse
						anchors.fill: parent
						hoverEnabled: true
						cursorShape: Qt.PointingHandCursor
						onClicked: root.nowLinks.ctx_kind === "liked"
							? (root.tab = "liked", root.load())
							: root.open({ kind: root.nowLinks.ctx_kind, id: root.nowLinks.ctx_id })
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
						visible: Spotify.logged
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
						visible: Spotify.logged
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
					visible: Spotify.logged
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
					text: Spotify.logged ? "  " + Spotify.userName + (Spotify.product ? " · " + Spotify.product : "")
						: ""
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 4
					elide: Text.ElideRight
					MouseArea {
						anchors.fill: parent
						cursorShape: Qt.PointingHandCursor
						// Log out so the setup screen asks again, for new permissions.
						onClicked: root.api(["logout"], () => { Spotify.logged = false; root.say("Logged out — paste the Client ID again"); })
					}
				}
			}

			Rectangle { Layout.fillHeight: true; Layout.preferredWidth: 1; color: Config.border }

			// ================= library =================
			ColumnLayout {
				Layout.fillWidth: true
				Layout.fillHeight: true
				spacing: 10
				visible: Spotify.logged || root.tab === "lyrics"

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
							["home", "\uf015", "Home"],
							["explore", "\uf14e", "Explore"],
							["playlists", "", "Playlists"],
							["liked", "", "Liked"],
							["recent", "", "Recent"],
							["top", "", "Top"],
							["albums", "", "Albums"],
							["artists", "", "Artists"],
							["queue", "", "Queue"],
							["lyrics", "\uf130", "Lyrics"],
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

				// explore: new releases, or a genre. One row that fits, and a
				// "More" button that opens every genre wrapped underneath.
				RowLayout {
					Layout.fillWidth: true
					visible: root.tab === "explore" && !root.detail
					spacing: 6

					Item {
						Layout.fillWidth: true
						Layout.alignment: Qt.AlignTop
						implicitHeight: root.allGenres ? genreFlow.implicitHeight : 24
						clip: true
						Behavior on implicitHeight { NumberAnimation { duration: Config.animMed; easing.type: Easing.OutCubic } }

						Flow {
							id: genreFlow
							width: parent.width
							spacing: 6
							Repeater {
								model: [""].concat(root.genres.length ? root.genres : root.popularGenres)
								Rectangle {
									required property var modelData
									required property int index
									readonly property bool on: root.genre === modelData
									// Your own genres get a dot before them.
									readonly property bool yours: index > 0 && index <= root.genres.length
										&& root.popularGenres.indexOf(modelData) === -1
									width: gl.implicitWidth + 18
									height: 24
									radius: 12
									color: on ? root.green : (gm.containsMouse ? Config.hover(Config.bgAlt) : "transparent")
									border.width: on ? 0 : 1
									border.color: Config.border
									Label {
										id: gl
										anchors.centerIn: parent
										text: modelData === "" ? "\uf005  Following" : (parent.yours ? "• " : "") + modelData
										color: parent.on ? "#000000" : Config.fg
										font.pixelSize: Config.fontSize - 3
									}
									MouseArea {
										id: gm
										anchors.fill: parent
										hoverEnabled: true
										cursorShape: Qt.PointingHandCursor
										onClicked: { root.genre = modelData; root.allGenres = false; root.load(); }
									}
								}
							}
						}
					}

					Rectangle {
						Layout.alignment: Qt.AlignTop
						implicitWidth: ml.implicitWidth + 18
						implicitHeight: 24
						radius: 12
						color: mm.containsMouse ? Config.hover(Config.bgAlt) : Config.bgAlt
						Label {
							id: ml
							anchors.centerIn: parent
							text: root.allGenres ? "\uf077  Less" : "\uf078  More"
							color: root.green
							font.pixelSize: Config.fontSize - 3
						}
						MouseArea {
							id: mm
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: root.allGenres = !root.allGenres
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

					// ---- Home: sections of cards, like Spotify's own ----
					ListView {
						id: homeView
						anchors.fill: parent
						visible: root.tab === "home" && !root.detail
						clip: true
						spacing: 14
						cacheBuffer: 0
						boundsBehavior: Flickable.StopAtBounds
						model: visible ? Spotify.homeSections : []

						delegate: Column {
							id: section
							required property var modelData
							width: homeView.width - 8
							spacing: 8

							Item {
								width: section.width
								height: 26
								Label {
									anchors.verticalCenter: parent.verticalCenter
									text: section.modelData.title
									font.bold: true
									font.pixelSize: Config.fontSize + 2
								}
								// ‹ › to page a row of cards sideways.
								Row {
									anchors.right: parent.right
									anchors.verticalCenter: parent.verticalCenter
									spacing: 6
									visible: section.modelData.style === "row" && cards.contentWidth > cards.width
									Repeater {
										model: [-1, 1]
										Rectangle {
											required property int modelData
											readonly property bool can: modelData < 0 ? !cards.atXBeginning : !cards.atXEnd
											width: 26; height: 26; radius: 13
											color: arrowMouse.containsMouse && can ? Config.hover(Config.bgAlt) : Config.bgAlt
											opacity: can ? 1 : 0.35
											Label {
												anchors.centerIn: parent
												text: parent.modelData < 0 ? "\uf053" : "\uf054"
												font.pixelSize: 11
											}
											MouseArea {
												id: arrowMouse
												anchors.fill: parent
												hoverEnabled: true
												enabled: parent.can
												cursorShape: Qt.PointingHandCursor
												onClicked: cards.page(parent.modelData)
											}
										}
									}
								}
							}

							// "Jump back in": two columns of compact tiles.
							Grid {
								visible: section.modelData.style === "grid"
								columns: 2
								spacing: 6
								Repeater {
									model: section.modelData.style === "grid" ? section.modelData.items : []
									Rectangle {
										id: tile
										required property var modelData
										width: (section.width - 6) / 2
										height: 44
										radius: 6
										color: tileMouse.containsMouse ? Config.hover(Config.bgAlt) : Config.bgAlt
										Row {
											spacing: 10
											Image {
												width: 44; height: 44
												source: tile.modelData.img
												sourceSize: Qt.size(48, 48)
												fillMode: Image.PreserveAspectCrop
												asynchronous: true
												cache: false
											}
											Label {
												anchors.verticalCenter: parent.verticalCenter
												width: tile.width - 64
												text: tile.modelData.name
												font.bold: true
												font.pixelSize: Config.fontSize - 2
												elide: Text.ElideRight
											}
										}
										MouseArea {
											id: tileMouse
											anchors.fill: parent
											hoverEnabled: true
											acceptedButtons: Qt.LeftButton | Qt.RightButton
											cursorShape: Qt.PointingHandCursor
											onClicked: mouse => {
												if (mouse.button === Qt.RightButton) {
													const p = tile.mapToItem(frame, mouse.x, mouse.y);
													root.openMenu(tile.modelData, p.x, p.y);
												} else root.open(tile.modelData);
											}
										}
									}
								}
							}

							// Everything else: a sideways row of cards.
							ListView {
								id: cards
								visible: section.modelData.style === "row"
								width: section.width
								height: visible ? 168 : 0
								orientation: ListView.Horizontal
								spacing: 12

								// Slide most of a view's width along, smoothly.
								function page(dir: int) {
									slide.to = Math.max(0, Math.min(contentWidth - width, contentX + dir * width * 0.8));
									slide.restart();
								}
								NumberAnimation {
									id: slide
									target: cards
									property: "contentX"
									duration: 320
									easing.type: Easing.OutCubic
								}
								clip: true
								cacheBuffer: 0
								boundsBehavior: Flickable.StopAtBounds
								model: visible ? section.modelData.items : []
								// The wheel scrolls sideways here.
								WheelHandler {
									acceptedDevices: PointerDevice.Mouse
									onWheel: event => cards.flick(event.angleDelta.y * 8, 0)
								}

								delegate: Item {
									id: cardItem
									required property var modelData
									width: 116
									height: 168

									Rectangle {
										id: art
										width: 116; height: 116
										radius: cardItem.modelData.kind === "artist" ? 58 : 6
										color: Config.bgAlt
										clip: true
										Image {
											anchors.fill: parent
											source: cardItem.modelData.img
											sourceSize: Qt.size(120, 120)
											fillMode: Image.PreserveAspectCrop
											asynchronous: true
											cache: false
										}
										// Play button on hover.
										Rectangle {
											visible: cardMouse.containsMouse
											anchors.right: parent.right
											anchors.bottom: parent.bottom
											anchors.margins: 6
											width: 32; height: 32; radius: 16
											color: root.green
											Label { anchors.centerIn: parent; text: Config.icons.play; color: "#000000"; font.pixelSize: 12 }
										}
									}
									Label {
										anchors.top: art.bottom
										anchors.topMargin: 6
										width: parent.width
										text: cardItem.modelData.name
										font.pixelSize: Config.fontSize - 2
										elide: Text.ElideRight
									}
									Label {
										anchors.top: art.bottom
										anchors.topMargin: 24
										width: parent.width
										text: cardItem.modelData.sub
										color: Config.fgDim
										font.pixelSize: Config.fontSize - 4
										elide: Text.ElideRight
									}
									MouseArea {
										id: cardMouse
										anchors.fill: parent
										hoverEnabled: true
										acceptedButtons: Qt.LeftButton | Qt.RightButton
										cursorShape: Qt.PointingHandCursor
										onClicked: mouse => {
											if (mouse.button === Qt.RightButton) {
												const p = cardItem.mapToItem(frame, mouse.x, mouse.y);
												root.openMenu(cardItem.modelData, p.x, p.y);
											} else root.open(cardItem.modelData);
										}
									}
								}
							}
						}
					}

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
							// Laid out narrower by the same factor it is scaled up,
							// so the enlarged line still wraps inside the panel.
							width: (lyricView.width - 8) / scale
							x: (lyricView.width - 8 - width) / 2
							text: modelData.text || "♪"
							wrapMode: Text.WordWrap
							horizontalAlignment: Text.AlignHCenter
							// Grown by scale, not font size: a size change re-lays
							// the text out on every frame of the animation.
							font.pixelSize: Config.fontSize + 1
							font.bold: now
							scale: now ? 1.2 : 1
							transformOrigin: Item.Center
							Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
							color: now ? root.green : (Lyrics.synced && index < Lyrics.index ? Config.fgDim : Config.fg)
							opacity: now || !Lyrics.synced ? 1 : 0.6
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
						visible: !((root.tab === "lyrics" || root.tab === "home") && !root.detail)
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
								&& (!modelData.qpos || modelData.now === true)
							property bool justQueued: false
							onModelDataChanged: justQueued = false
							Timer { id: queuedTimer; interval: 1600; onTriggered: row.justQueued = false }
							width: list.width - 8
							height: 52
							radius: 6
							HoverHandler { id: rowHover }
							color: rowHover.hovered ? Config.hover(Config.bgAlt) : (playingNow ? Qt.alpha(root.green, 0.12) : "transparent")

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
										text: (row.modelData.explicit ? "\u24ba " : "") + row.modelData.name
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
								IconButton {   // add to queue, or in the Queue tab remove from it
									readonly property bool inQueue: !!row.modelData.qpos
									visible: (rowHover.hovered || row.justQueued) && row.modelData.kind === "track"
									icon: inQueue ? "\uf00d" : (row.justQueued ? "\uf00c" : "\uf067")
									active: row.justQueued
									size: 12
									onTriggered: {
										if (inQueue) { root.unqueue(row.modelData); return; }
										root.enqueue(row.modelData);
										row.justQueued = true;
										queuedTimer.restart();
									}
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
								acceptedButtons: Qt.LeftButton | Qt.RightButton
								cursorShape: Qt.PointingHandCursor
								onClicked: mouse => {
									if (mouse.button === Qt.RightButton) {
										const p = row.mapToItem(frame, mouse.x, mouse.y);
										root.openMenu(row.modelData, p.x, p.y);
									} else root.open(row.modelData);
								}
							}
						}
					}

					Label {
						anchors.centerIn: parent
						visible: !root.loading && root.shown.length === 0 && root.tab !== "lyrics" && root.tab !== "home"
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
					text: "Click to play · right-click for options · + to queue · Ctrl+F search · Esc back"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 5
					horizontalAlignment: Text.AlignHCenter
				}
			}

			// ================= one-time setup =================
			ColumnLayout {
				Layout.fillWidth: true
				Layout.fillHeight: true
				visible: Spotify.loginChecked && !Spotify.logged && root.tab !== "lyrics"
				spacing: 12

				Item { Layout.fillHeight: true }
				Label { text: "  Connect Spotify"; color: root.green; font.pixelSize: Config.fontSize + 6; font.bold: true }
				Label {
					Layout.fillWidth: true
					wrapMode: Text.WordWrap
					color: Config.fgDim
					text: !Spotify.loginChecked ? "Checking…"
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

		// Click anywhere else to close the menu.
		MouseArea {
			anchors.fill: parent
			visible: root.menuItem !== null
			acceptedButtons: Qt.LeftButton | Qt.RightButton
			onClicked: root.closeMenu()
		}

		Rectangle {
			id: menu
			visible: root.menuItem !== null
			width: 240
			height: menuCol.implicitHeight + 12
			x: Math.min(root.menuX, frame.width - width - 8)
			y: Math.min(root.menuY, frame.height - height - 8)
			radius: 8
			color: Config.surface
			border.width: 1
			border.color: Config.border
			scale: visible ? 1 : 0.9
			Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

			Column {
				id: menuCol
				x: 6; y: 6
				width: parent.width - 12

				Label {   // which item this is for
					width: parent.width
					leftPadding: 8
					topPadding: 2
					bottomPadding: 6
					text: root.menuPlaylists ? "\uf060  Add to playlist" : (root.menuItem?.name ?? "")
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 3
					elide: Text.ElideRight
					MouseArea { anchors.fill: parent; enabled: root.menuPlaylists; onClicked: root.menuPlaylists = false }
				}

				Repeater {
					model: root.menuPlaylists ? [] : root.menuActions(root.menuItem)
					SpotifyMenuRow {
						required property var modelData
						icon: modelData[0]
						label: modelData[1]
						more: modelData[3] ?? false
						onTriggered: {
							const keep = modelData[3] ?? false;
							modelData[2]();
							if (!keep) root.closeMenu();
						}
					}
				}

				ListView {
					visible: root.menuPlaylists
					width: parent.width
					height: Math.min(contentHeight, 260)
					clip: true
					model: root.menuPlaylists ? (root.mine ?? []) : []
					delegate: SpotifyMenuRow {
						required property var modelData
						width: ListView.view.width
						icon: "\uf0cb"
						label: modelData.name
						onTriggered: root.addTo(modelData)
					}
				}
				Label {
					visible: root.menuPlaylists && (root.mine === null || root.mine.length === 0)
					leftPadding: 8
					text: root.mine === null ? "Loading…" : "You have no playlists of your own"
					color: Config.fgDim
					font.pixelSize: Config.fontSize - 2
				}
			}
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
