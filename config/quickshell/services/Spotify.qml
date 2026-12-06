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
		const helium = Mpris.players.values.filter(p => (p.identity ?? "").toLowerCase().includes("helium"));
		// Stick with the one already found while it exists: between tracks
		// Chromium briefly reports an empty title, which must not drop it.
		if (helium.indexOf(root.confirmed) !== -1) return root.confirmed;
		const hit = helium.find(p => root.looksLikeSpotify(p));
		if (hit) return hit;
		return helium.indexOf(root.confirmed) !== -1 ? root.confirmed : null;
	}
	onPlayerChanged: if (player && player !== confirmed) Qt.callLater(() => root.confirmed = root.player)

	// Account state, kept here so it survives the panel being rebuilt.
	property bool loginChecked: false
	property bool logged: false
	property string userName: ""
	property string product: ""

	// Whether the card is opened out; remembered across restarts.
	property bool expanded: Persist.get("spotifyExpanded", false)
	onExpandedChanged: Persist.set("spotifyExpanded", expanded)

	readonly property bool active: player !== null && (player.trackTitle ?? "") !== ""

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
