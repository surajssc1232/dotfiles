pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Wayland

// Spotify playing in the Helium browser.
//
// Chromium's MPRIS bridge reports only "Helium" as the identity and hides the
// page URL, so Spotify is recognised by what it does differently:
//   - a Helium window title mentions Spotify, or is Spotify's "Title • Artist"
//     tab title for the current track, or
//   - the track carries an album (Spotify's media session always sets one;
//     YouTube and most other sites leave it empty).
// Once a player has been recognised it stays recognised until it goes away,
// so switching tabs does not make the card flicker.
Singleton {
	id: root

	property var confirmed: null

	// Where the card sits: bottom left, just above the system graphs.
	// WallpaperLayer reports the graphs' height here.
	property int graphsHeight: 0
	readonly property int left: 28
	readonly property int bottom: 28 + graphsHeight + 12

	readonly property var player: {
		const all = Mpris.players.values;
		// spotifyd, the browserless player, wins whenever it has a track.
		const daemon = all.find(p => root.isDaemon(p) && (p.trackTitle ?? "") !== "");
		if (daemon) return daemon;
		const helium = all.filter(p => (p.identity ?? "").toLowerCase().includes("helium"));
		// Stick with the one already found while it exists: between tracks
		// Chromium briefly reports an empty title, which must not drop it.
		if (helium.indexOf(root.confirmed) !== -1) return root.confirmed;
		const hit = helium.find(p => root.looksLikeSpotify(p));
		if (hit) return hit;
		return helium.indexOf(root.confirmed) !== -1 ? root.confirmed : null;
	}
	onPlayerChanged: if (player && player !== confirmed) Qt.callLater(() => root.confirmed = root.player)

	// ---- removed-from-queue ----
	// [{ key, left }]: how many upcoming plays of a song to skip.
	property var skips: []

	function songKey(title, artist): string {
		return ((title ?? "") + "\u0001" + (artist ?? "").split(",")[0].trim()).toLowerCase();
	}

	function removeFromQueue(title, artist) {
		const k = root.songKey(title, artist);
		const s = root.skips.slice();
		const e = s.find(x => x.key === k);
		if (e) e.left++; else s.push({ key: k, left: 1 });
		root.skips = s;
	}

	// The queue as Spotify reports it, minus what has been removed here.
	function filterQueue(items): var {
		const left = {};
		for (const e of root.skips) left[e.key] = e.left;
		return items.filter(it => {
			if (!it.qpos) return true;
			const k = root.songKey(it.name, it.sub);
			if (left[k] > 0) { left[k]--; return false; }
			return true;
		});
	}

	Connections {
		target: root.player
		function onTrackTitleChanged() { skipCheck.restart(); }
	}
	// A beat later, once artist and title have both arrived.
	Timer {
		id: skipCheck
		interval: 300
		onTriggered: {
			const p = root.player;
			if (!p || root.skips.length === 0) return;
			const k = root.songKey(p.trackTitle, p.trackArtist);
			const i = root.skips.findIndex(x => x.key === k);
			if (i === -1) return;
			const s = root.skips.slice();
			if (--s[i].left <= 0) s.splice(i, 1);
			root.skips = s;
			p.next();
		}
	}

	// The Home tab's sections, kept between openings so it shows at once
	// while a fresh copy loads.
	property var homeSections: []

	// Account state, kept here so it survives the panel being rebuilt.
	property bool loginChecked: false
	property bool logged: false
	property string userName: ""
	property string product: ""

	// Whether the card is opened out; remembered across restarts.
	property bool expanded: Persist.get("spotifyExpanded", false)
	onExpandedChanged: Persist.set("spotifyExpanded", expanded)

	readonly property bool active: player !== null && (player.trackTitle ?? "") !== ""

	function isDaemon(p): bool {
		return (p?.identity ?? "").toLowerCase().includes("spotifyd")
			|| (p?.dbusName ?? "").toLowerCase().includes("spotifyd");
	}

	function looksLikeSpotify(p): bool {
		if (!p || !p.trackTitle) return false;
		const bullet = (p.trackTitle + " • ").toLowerCase();
		for (const w of ToplevelManager.toplevels.values) {
			if (!(w.appId ?? "").toLowerCase().includes("helium")) continue;
			const t = (w.title ?? "").toLowerCase();
			if (t.includes("spotify") || t.startsWith(bullet)) return true;
		}
		return (p.trackAlbum ?? "") !== "";
	}
}
