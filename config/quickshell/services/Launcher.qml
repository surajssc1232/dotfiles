pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services

// Application launcher: the catalogue, the ranking, and what Enter does.
//
// Nothing here draws; modules/Launcher.qml is the surface. Keeping the two
// apart means the ranking can be exercised from the bar or over IPC without a
// window on screen, which is the only practical way to tune it.
//
// A leading punctuation character picks a mode, the way fuzzel's sibling tools
// do it — see `mode` below. Everything else is an application search.
Singleton {
	id: root

	property bool open: false
	property string query: ""
	property int index: 0

	// How many entries a use is worth, and the ceiling on that bonus. High
	// enough that the app you always mean wins a tie, low enough that it can
	// never beat a name that actually starts with what you typed.
	readonly property int useWeight: 10
	readonly property int useCeiling: 12

	readonly property string mode: {
		const q = root.query;
		if (q.startsWith(">")) return "run";
		if (q.startsWith("=")) return "calc";
		if (q.startsWith("@")) return "window";
		if (q.startsWith("!")) return "command";
		if (q.startsWith(";")) return "clip";
		if (q.startsWith("/")) return "file";
		if (q.startsWith(":")) return "emoji";
		if (q.startsWith("%")) return "unit";
		if (q.startsWith("&")) return "bt";
		if (q.startsWith("+")) return "controls";
		if (q.startsWith("*")) return "todo";
		if (q.startsWith("#")) return "proc";
		if (q.startsWith("?")) return "help";
		return "app";
	}

	// The query with its mode prefix removed.
	readonly property string term:
		(root.mode === "app" ? root.query : root.query.slice(1)).trim()

	readonly property var modeLabel: ({
		app: "Applications", run: "Run", calc: "Calculator",
		window: "Windows", command: "Commands", clip: "Clipboard",
		file: "Files", emoji: "Emoji", unit: "Failed units",
		bt: "Bluetooth", controls: "Controls", help: "Modes",
		todo: "To-dos", proc: "Processes"
	})

	readonly property var modeIcon: ({
		app: Config.icons.apps, run: Config.icons.rocket,
		calc: Config.icons.calculator, window: Config.icons.window,
		command: Config.icons.settings, clip: Config.icons.clipboard,
		file: Config.icons.inbox, emoji: Config.icons.emoji,
		unit: Config.icons.settings, bt: Config.icons.bluetooth,
		controls: Config.icons.mixer, help: Config.icons.question,
		todo: Config.icons.todo, proc: Config.icons.cpu
	})

	readonly property var modePlaceholder: ({
		app: "Search applications", run: "Command to run",
		calc: "Expression", window: "Open windows",
		command: "Shell commands", clip: "Clipboard history",
		file: "Find a file under ~", emoji: "Search emoji by name",
		unit: "Failed systemd units", bt: "Device, or on / off / scan",
		controls: "Volume, mic and brightness", help: "Modes",
		todo: "buy milk · call mum 5pm · in 20m check the oven", proc: "Process to end"
	})

	// What the delegate should highlight in each row. Only the modes that
	// actually match against the row's name have anything to mark up.
	readonly property string highlightTerm:
		["app", "command", "clip", "file", "run", "emoji", "unit", "bt", "controls", "proc"]
			.indexOf(root.mode) !== -1
			? root.term.toLowerCase() : ""

	// Keeps the clipboard watcher alive. Quickshell only builds a singleton
	// once something refers to it, and a history that starts recording the
	// first time you go looking for it is not a history.
	readonly property int clipCount: Clipboard.entries.length

	// The file mode's search term, pushed down rather than pulled: the search
	// starts a process, and it must not run while some other mode is typed in.
	Binding {
		target: FileSearch
		property: "query"
		value: root.mode === "file" ? root.term : ""
	}

	Binding {
		target: Procs
		property: "active"
		value: root.open && root.mode === "proc"
	}

	// ---- catalogue ----
	//
	// Rebuilt only when the set of installed applications changes, with every
	// searchable field folded to lower case up front: the alternative is
	// lower-casing five fields per app on every keystroke, which at a few
	// hundred entries is enough to be felt while typing.
	readonly property var appCatalog: {
		const out = [];
		const seen = ({});

		for (const e of DesktopEntries.applications.values) {
			if (!e || e.noDisplay) continue;
			// The same app is often installed both system-wide and in the
			// user profile; the id is what makes those one entry.
			if (seen[e.id]) continue;
			seen[e.id] = true;

			const keywords = (e.keywords ?? []).join(" ");
			out.push({
				kind: "app",
				key: e.id,
				name: e.name,
				detail: e.genericName || e.comment || "",
				iconName: e.icon ?? "",
				glyph: Config.icons.apps,
				entry: e,
				hay: ({
					name: (e.name ?? "").toLowerCase(),
					generic: (e.genericName ?? "").toLowerCase(),
					keywords: keywords.toLowerCase(),
					comment: (e.comment ?? "").toLowerCase(),
					id: (e.id ?? "").toLowerCase()
				})
			});

			// Desktop actions — "New Window", "New Private Window" and so on.
			// They are only reachable once something has been typed, so an
			// empty launcher still lists one row per application.
			for (const a of (e.actions ?? [])) {
				out.push({
					kind: "action",
					key: e.id + ":" + a.id,
					name: a.name,
					detail: e.name,
					iconName: a.icon || e.icon || "",
					glyph: Config.icons.arrowRight,
					action: a,
					entry: e,
					hay: ({
						name: (e.name + " " + a.name).toLowerCase(),
						generic: (a.name ?? "").toLowerCase(),
						keywords: "", comment: "",
						id: (e.id ?? "").toLowerCase()
					})
				});
			}
		}
		return out;
	}

	// The shell's own commands, searchable next to the applications. Cheap to
	// rebuild, and it has to be: the names change as things are toggled, so
	// this list is rebuilt every time one of them flips.
	readonly property var commandCatalog: LauncherActions.all.map(a => root.commandRow(a, true))

	// `strict` only holds in a plain search; behind ! asking for a session
	// action is the whole point of what was typed, so it matches like any row.
	function commandRow(a, strict: bool): var {
		const key = "cmd:" + a.id;
		return {
			kind: "command",
			key: key,
			name: a.name,
			detail: root.confirmKey === key
				? "press enter again to " + a.name.toLowerCase()
				: a.detail,
			iconName: "",
			glyph: a.glyph,
			act: a,
			strict: strict && !!a.strict,
			hay: ({
				name: a.name.toLowerCase(),
				generic: (a.detail ?? "").toLowerCase(),
				keywords: ((a.keywords ?? "") + " shell setting toggle").toLowerCase(),
				comment: "",
				id: a.id.toLowerCase()
			})
		};
	}

	// A `confirm` action armed by its first Enter. Any movement disarms it.
	property string confirmKey: ""

	// Volume and brightness, as rows that are their own control: Left and
	// Right move them, the wheel and a drag on the bar do too. The row carries
	// no level of its own — the delegate reads that live — or every notch would
	// rebuild the list. Only which controls exist is part of the model.
	readonly property var sliderCatalog: {
		const out = [];
		if (Audio.sink) {
			out.push({
				kind: "slider", key: "slider:volume", control: "volume",
				name: "Volume", detail: Audio.label(Audio.sink) + " · enter mutes",
				iconName: "", glyph: Config.icons.volHigh,
				hay: ({
					name: "volume", generic: "sound audio speaker",
					keywords: "mute loud quiet output", comment: "", id: "volume"
				})
			});
		}
		if (Audio.source) {
			out.push({
				kind: "slider", key: "slider:mic", control: "mic",
				name: "Microphone", detail: Audio.label(Audio.source) + " · enter mutes",
				iconName: "", glyph: Config.icons.mic,
				hay: ({
					name: "microphone", generic: "mic input volume",
					keywords: "mute record capture", comment: "", id: "mic"
				})
			});
		}
		if (Brightness.available) {
			out.push({
				kind: "slider", key: "slider:brightness", control: "brightness",
				name: "Brightness", detail: "Display backlight",
				iconName: "", glyph: Config.icons.brightness,
				hay: ({
					name: "brightness", generic: "screen display backlight",
					keywords: "dim bright", comment: "", id: "brightness"
				})
			});
		}
		return out;
	}

	readonly property var catalog: root.appCatalog
		.concat(root.commandCatalog).concat(root.sliderCatalog)

	// ---- scoring ----
	//
	// Every match is ranked, never merely filtered: a launcher that returns
	// the right application in seventh place is a launcher you stop trusting.
	// The tiers below are ordered by how deliberate the match looks — a name
	// you typed the start of beats one you typed the middle of, which beats a
	// subsequence scattered through it.
	function fieldScore(hay: string, needle: string, fuzzy: bool): int {
		if (!hay) return -1;

		const at = hay.indexOf(needle);
		if (at === 0) return hay.length === needle.length ? 1000 : 900;
		if (at > 0) {
			const before = hay.charAt(at - 1);
			// A match starting a later word is nearly as good as one starting
			// the name: "code" in "Visual Studio Code" is not a coincidence.
			if (/[\s\-_.:/()]/.test(before)) return 800;
			return 700 - Math.min(at, 80);
		}
		return fuzzy ? root.subsequence(hay, needle) : -1;
	}

	// Characters in order but not adjacent: "frfx" for Firefox. Scored well
	// below any substring hit, and rewarded for runs and for landing on word
	// starts, so "gimp" prefers GIMP over a stray path through some other name.
	function subsequence(hay: string, needle: string): int {
		let at = 0;
		let first = -1;
		let last = -2;
		let points = 0;

		for (let i = 0; i < needle.length; i++) {
			const found = hay.indexOf(needle.charAt(i), at);
			if (found === -1) return -1;
			if (first === -1) first = found;

			if (found === last + 1) points += 14;
			else if (found === 0 || /[\s\-_.:/()]/.test(hay.charAt(found - 1))) points += 10;
			else points += 2;

			last = found;
			at = found + 1;
		}

		// Letters scattered across half a name are a coincidence; letters that
		// arrive together are a match. Charged per character of gap, because a
		// flat cap made every long name score the same.
		const span = last - first + 1;
		return 300 + points - Math.min((span - needle.length) * 4, 200);
	}

	// Weighted across the fields, best field wins. The penalties are what stop
	// a comment match from ever outranking a name match.
	function score(row, needle: string): int {
		const h = row.hay;

		// Only a deliberate word start, three letters or more, and never
		// boosted by use: suspending yesterday must not make "su" suspend today.
		if (row.strict) {
			if (needle.length < 3) return -1;
			const words = (h.name + " " + h.keywords).split(/\s+/);
			const phrase = h.name.startsWith(needle) || h.keywords.indexOf(needle) !== -1
				&& /\s/.test(needle);
			if (!phrase && !words.some(w => w.startsWith(needle))) return -1;
			return (h.name.startsWith(needle) ? 900 : 780) - 20;
		}

		let best = root.fieldScore(h.name, needle, true);
		best = Math.max(best, root.fieldScore(h.generic, needle, true) - 120);
		best = Math.max(best, root.fieldScore(h.id, needle, true) - 200);

		// Keywords and descriptions are matched literally only. Allowing a
		// subsequence through a whole sentence of prose meant "fire" pulled in
		// eight unrelated applications and no browser — the letters are always
		// in there somewhere if the text is long enough.
		best = Math.max(best, root.fieldScore(h.keywords, needle, false) - 180);
		best = Math.max(best, root.fieldScore(h.comment, needle, false) - 300);

		if (best < 0) return -1;
		// An action is a variant of its application, so it sits just under it
		// rather than pushing the application itself down the list.
		if (row.kind === "action") best -= 60;
		// A shell command loses a tie with an application. You reach for this
		// launcher to start something far more often than to flip a switch.
		if (row.kind === "command" || row.kind === "slider") best -= 20;
		return best + root.useBonus(row.key);
	}

	function useBonus(key: string): int {
		const n = root.history[key]?.n ?? 0;
		return Math.min(n, root.useCeiling) * root.useWeight;
	}

	// ---- results ----
	readonly property var results: {
		const needle = root.term.toLowerCase();

		if (root.mode === "help") return root.helpRows();
		if (root.mode === "calc") return root.calcRows(root.term);
		if (root.mode === "run") return root.runRows(root.term);
		if (root.mode === "window") return root.windowRows(needle);
		if (root.mode === "clip") return root.clipRows(needle);
		if (root.mode === "file") return root.fileRows();
		if (root.mode === "command") return root.commandRows(needle);
		if (root.mode === "emoji") return root.emojiRows(needle);
		if (root.mode === "unit") return root.unitRows(needle);
		if (root.mode === "bt") return root.btRows(needle);
		if (root.mode === "todo") return root.todoRows(root.term);
		if (root.mode === "proc") return root.procRows(needle);
		if (root.mode === "controls") return root.sliderCatalog
			.filter(r => !needle || root.score(r, needle) >= 0);

		// Nothing typed: the applications you actually use, most first. This
		// is the state the launcher spends most of its life in, so it is worth
		// it being useful rather than alphabetical.
		if (!needle) {
			return root.catalog
				.filter(r => r.kind === "app")
				.sort((a, b) => (root.history[b.key]?.n ?? 0) - (root.history[a.key]?.n ?? 0)
					|| a.name.localeCompare(b.name));
		}

		const hits = [];
		for (const row of root.catalog) {
			const s = root.score(row, needle);
			if (s >= 0) hits.push({ row: row, score: s });
		}
		hits.sort((a, b) => b.score - a.score || a.row.name.localeCompare(b.row.name));
		const rows = hits.map(h => h.row);

		// An expression answers itself, without needing the = prefix. Guarded
		// on there being both a digit and an operator, so "7zip" stays an
		// application search and does not sprout a result of 7.
		if (/[0-9]/.test(needle) && /[-+*/^%]/.test(needle)) {
			const value = root.calc(root.term);
			if (value !== null) rows.unshift(root.calcRows(root.term)[0]);
		}

		rows.unshift(...root.convertRows(root.term));
		rows.unshift(...root.phraseRows(root.term));

		// Never a dead end: if nothing here matches, the thing you typed is
		// probably somewhere else.
		if (rows.length === 0) rows.push(...root.webRows(root.term));
		// Otherwise the web is still one arrow-press away at the bottom, so a
		// stray fuzzy app match never hides it. A site shortcut goes first.
		else {
			const sp = root.term.indexOf(" ");
			if (sp > 0 && root.own(root.webSites, root.term.slice(0, sp).toLowerCase()) && root.term.slice(sp + 1).trim())
				rows.unshift(...root.webRows(root.term).filter(r => r.key.startsWith("site:")));
			if (root.term.length >= 2) rows.push(root.webRow(root.term));
		}

		return rows;
	}

	readonly property var selected: root.results[root.index] ?? null

	// The row the cursor is on, remembered by key rather than by position.
	//
	// A command entry rebuilds itself whenever the state it describes changes,
	// and several of them change on their own while the menu is open: the
	// recording clock ticks once a second, notification counts move, Wi-Fi
	// flips, the clipboard fills. Every one of those rebuilds `results`.
	// Resetting to 0 on any change would walk the selection back to the top
	// under the user's hands — hold ! open while recording and the cursor
	// jumps to "Lock screen" every second.
	property string anchorKey: ""
	property string anchorTerm: ""
	property string anchorMode: ""

	onIndexChanged: {
		root.anchorKey = root.results[root.index]?.key ?? "";
		root.btForgetArmed = "";
		root.confirmKey = "";
	}

	onResultsChanged: {
		// A new query really does invalidate the position: a selection made
		// three characters ago silently points at a different app.
		if (root.term !== root.anchorTerm || root.mode !== root.anchorMode) {
			root.anchorTerm = root.term;
			root.anchorMode = root.mode;
			root.index = 0;
			root.anchorKey = root.results[0]?.key ?? "";
			return;
		}

		// Same query, refreshed data: stay on the row the user picked, even if
		// it moved. Only fall back to the top if it is genuinely gone.
		const at = root.anchorKey
			? root.results.findIndex(r => r.key === root.anchorKey)
			: -1;
		root.index = at === -1 ? 0 : at;
	}

	// One row per mode, and committing one types its prefix for you.
	function helpRows(): var {
		return [
			{ kind: "help", key: "?app", name: "Applications", detail: "type anything",
			  glyph: Config.icons.apps, iconName: "", prefix: "" },
			{ kind: "help", key: "?run", name: "Run a command", detail: "> prefix",
			  glyph: Config.icons.rocket, iconName: "", prefix: ">" },
			{ kind: "help", key: "?calc", name: "Calculator", detail: "= prefix",
			  glyph: Config.icons.calculator, iconName: "", prefix: "=" },
			{ kind: "help", key: "?win", name: "Open windows", detail: "@ prefix",
			  glyph: Config.icons.window, iconName: "", prefix: "@" },
			{ kind: "help", key: "?cmd", name: "Shell commands", detail: "! prefix",
			  glyph: Config.icons.settings, iconName: "", prefix: "!" },
			{ kind: "help", key: "?clip", name: "Clipboard history", detail: "; prefix",
			  glyph: Config.icons.clipboard, iconName: "", prefix: ";" },
			{ kind: "help", key: "?file", name: "Files", detail: "/ prefix",
			  glyph: Config.icons.inbox, iconName: "", prefix: "/" },
			{ kind: "help", key: "?emoji", name: "Emoji", detail: ": prefix",
			  glyph: Config.icons.emoji, iconName: "", prefix: ":" },
			{ kind: "help", key: "?unit", name: "Failed units", detail: "% prefix",
			  glyph: Config.icons.settings, iconName: "", prefix: "%" },
			{ kind: "help", key: "?bt", name: "Bluetooth", detail: "& prefix",
			  glyph: Config.icons.bluetooth, iconName: "", prefix: "&" },
			{ kind: "help", key: "?controls", name: "Volume, mic and brightness", detail: "+ prefix",
			  glyph: Config.icons.mixer, iconName: "", prefix: "+" },
			{ kind: "help", key: "?todo", name: "To-dos and reminders", detail: "* prefix",
			  glyph: Config.icons.todo, iconName: "", prefix: "*" },
			{ kind: "help", key: "?proc", name: "End a process", detail: "# prefix",
			  glyph: Config.icons.cpu, iconName: "", prefix: "#" }
		];
	}

	// ---- to-dos, timers, conversions, processes ----

	function addRow(typed: string): var {
		const p = Reminders.parse(typed, Date.now());
		return {
			kind: "todoAdd", key: "todo:add", name: p.text || "Reminder",
			detail: p.at ? "Enter adds a reminder for "
				+ Qt.formatDateTime(new Date(p.at), "ddd d MMM, hh:mm") : "Enter adds this to your to-dos",
			iconName: "", glyph: p.at ? Config.icons.bell : Config.icons.plus, text: typed
		};
	}

	function todoRows(typed: string): var {
		const rows = typed ? [root.addRow(typed)] : [];
		const needle = typed.toLowerCase();
		for (const i of Reminders.open.concat(Reminders.finished)) {
			if (needle && i.text.toLowerCase().indexOf(needle) === -1) continue;
			rows.push({
				kind: "todo", key: "todo:" + i.id, id: i.id, name: i.text,
				detail: i.done ? "Done · enter brings it back · del removes"
					: (i.at ? Reminders.when(i.at) + " · " : "") + "enter ticks it off · del removes",
				iconName: "", glyph: i.done ? Config.icons.check : i.at ? Config.icons.bell : Config.icons.todo
			});
		}
		if (rows.length === 0) rows.push({
			kind: "info", key: "todo:none", name: "Nothing to do",
			detail: "Type something, with a time if you want reminding", iconName: "", glyph: Config.icons.check
		});
		return rows;
	}

	// Whole phrases a plain search understands. Kept off the web: see isLocal.
	function isLocal(typed: string): bool {
		return /^(todo|remind(\s+me)?|timer)\s/i.test(typed + " ");
	}

	function phraseRows(typed: string): var {
		if (/^(todo|remind(\s+me)?)\s+\S/i.test(typed)) return [root.addRow(typed)];
		const m = typed.match(/^timer\s+(.+)$/i);
		// A bare number is minutes.
		const ms = m ? Reminders.duration(/^\d+$/.test(m[1]) ? m[1] + "m" : m[1]) : 0;
		return ms > 0 && ms < 86400000 ? [{
			kind: "timer", key: "timer", name: Island.format(ms) + " timer",
			detail: "Enter starts it on the island", iconName: "", glyph: Config.icons.timer, ms: ms
		}] : [];
	}

	function convertRows(typed: string): var {
		const c = Convert.convert(typed);
		return c ? [{
			kind: "calc", key: "convert", name: root.formatNumber(c.value) + " " + c.unit,
			detail: "Enter copies the number", iconName: "", glyph: Config.icons.swap, value: c.value
		}] : [];
	}

	function procRows(needle: string): var {
		const rows = [];
		for (const p of Procs.list) {
			if (needle && (p.name + " " + p.args).toLowerCase().indexOf(needle) === -1 && String(p.pid) !== needle) continue;
			const key = "proc:" + p.pid;
			rows.push({
				kind: "proc", key: key, pid: p.pid, name: p.name,
				detail: root.confirmKey === key ? "press enter again to end it"
					: root.confirmKey === "force:" + key ? "press del again to force it to stop"
					: Math.round(p.kb / 1024) + " MB · " + p.cpu + "% CPU · " + p.pid + " · enter ends, del forces"
						// A script runs under its interpreter's name; say which.
						+ (/^(bash|sh|fish|python|node|coreutils|MainThread)/.test(p.name) ? " · " + p.args : ""),
				iconName: "", glyph: Config.icons.cpu
			});
			if (rows.length === 60) break;
		}
		if (rows.length === 0) rows.push({
			kind: "info", key: "proc:none", name: needle ? "Nothing running by that name" : "Reading…",
			detail: "Only your own processes are listed", iconName: "", glyph: Config.icons.cpu
		});
		return rows;
	}

	// The ! mode searches the same commands as a plain search, plus the ones
	// that end the session — those are only ever reached deliberately.
	function commandRows(needle: string): var {
		const rows = LauncherActions.withSession.map(a => root.commandRow(a, false));

		if (!needle) return rows;

		const hits = [];
		for (const row of rows) {
			const s = root.score(row, needle);
			if (s >= 0) hits.push({ row: row, score: s });
		}
		hits.sort((a, b) => b.score - a.score || a.row.name.localeCompare(b.row.name));
		return hits.map(h => h.row);
	}

	// Recency order, plain substring. Clipboard entries are arbitrary text —
	// ranking them by name shape would be ranking noise.
	function clipRows(needle: string): var {
		const rows = [];

		// In the order things were copied, images and text together.
		for (const entry of Clipboard.history) {
			if (entry.kind === "image") {
				const name = FileSearch.name(entry.path);
				if (needle && name.toLowerCase().indexOf(needle) === -1) continue;
				rows.push({
					kind: "clipImage", key: "clipimg:" + rows.length,
					name: "Image",
					detail: Qt.formatDateTime(new Date(entry.at), "d MMM hh:mm"),
					iconName: "", glyph: Config.icons.image,
					thumb: entry.path, path: entry.path
				});
			} else {
				const text = entry.text;
				if (needle && text.toLowerCase().indexOf(needle) === -1) continue;
				rows.push({
					kind: "clip", key: "clip:" + rows.length,
					name: Clipboard.preview(text),
					detail: Clipboard.describe(text),
					iconName: "", glyph: Config.icons.clipboard,
					text: text
				});
			}
		}
		return rows;
	}

	// Known devices first, connected at the top — the point of this mode is
	// reconnecting a headset without opening a panel and aiming at a row —
	// then whatever a scan has turned up, then the adapter's own actions.
	//
	// Typing filters on name or address; "on", "off", "scan" and "stop" reach
	// the action rows, so "& off" is a complete sentence.
	function btRows(needle: string): var {
		const info = (key, name, detail) => ({
			kind: "info", key: "bt:" + key, name: name, detail: detail,
			iconName: "", glyph: Config.icons.bluetooth
		});
		const action = (act, name, detail, words) => ({
			kind: "btAction", key: "bt:act:" + act, btAct: act,
			name: name, detail: detail, words: words,
			iconName: "", glyph: Config.icons.bluetooth
		});

		if (!Bt.available) {
			return Bt.present
				? [info("wait", "Looking for the Bluetooth adapter…", "BlueZ is still starting")]
				: [info("none", "No Bluetooth adapter", "Nothing to connect to — is bluetooth.service running?")];
		}

		if (Bt.blocked) {
			return [action("unblock", "Unblock Bluetooth",
				"Blocked by rfkill (the wireless key) · enter unblocks", "unblock on")];
		}

		if (Bt.busy) {
			return [info("busy", Bt.enabled ? "Turning Bluetooth off…" : "Turning Bluetooth on…", "One moment")];
		}

		if (!Bt.enabled) {
			return [action("on", "Turn Bluetooth on", "The adapter is switched off · enter turns it on", "on enable")];
		}

		const matches = device => !needle
			|| Bt.label(device).toLowerCase().indexOf(needle) !== -1
			|| device.address.toLowerCase().indexOf(needle) !== -1;

		const deviceRow = (device, hint) => {
			const armed = root.btForgetArmed === device.address;
			const status = Bt.status(device);
			return {
				kind: "bt", key: "bt:" + device.address,
				name: Bt.label(device),
				detail: armed
					? "press del again to forget this device"
					: (status ? status + " · " : "") + hint,
				iconName: "", glyph: Bt.icon(device),
				device: device
			};
		};

		const rows = [];

		for (const device of Bt.devices) {
			if (!Bt.isKnown(device) || !matches(device)) continue;
			const hint = Bt.inFlight(device) ? "please wait"
				: device.connected ? "enter disconnects · del forgets"
				: "enter connects · del forgets";
			rows.push(deviceRow(device, hint));
		}

		// Discoveries without a name are mostly phones and beacons broadcasting
		// rotating addresses; they only clutter the list unless searched for.
		if (Bt.discovering) {
			for (const device of Bt.all) {
				if (Bt.isKnown(device) || !matches(device)) continue;
				if (!device.name && !device.deviceName && !needle) continue;
				rows.push(deviceRow(device, Bt.inFlight(device) ? "please wait" : "new · enter pairs"));
			}
		}

		if (needle && rows.length === 0) {
			rows.push(info("nomatch", "No device matches \u201c" + root.term + "\u201d",
				Bt.discovering ? "Still searching — make sure it is in pairing mode"
					: "Search to find devices that are not paired yet"));
		} else if (rows.length === 0) {
			rows.push(info("empty", Bt.discovering ? "Searching…" : "No paired devices",
				Bt.discovering ? "Put the device in pairing mode — its light usually blinks fast"
					: "Search below to pair one"));
		}

		const actions = [
			Bt.discovering
				? action("stop", "Stop searching", "Scanning stops by itself when you leave this mode", "stop scan search")
				: action("scan", "Search for new devices", "Lists nearby devices in pairing mode", "scan search find pair new"),
			action("off", "Turn Bluetooth off", "Disconnects everything", "off disable")
		];
		for (const row of actions) {
			if (!needle || row.name.toLowerCase().indexOf(needle) !== -1
					|| row.words.split(" ").some(w => w.startsWith(needle)))
				rows.push(row);
		}

		return rows;
	}

	// Delete on a device row asks first, because forgetting means pairing it
	// all over again. Any movement disarms it.
	property string btForgetArmed: ""
	onQueryChanged: {
		root.btForgetArmed = "";
		root.confirmKey = "";
	}

	// Enter on a paired, disconnected device keeps the launcher up until it
	// either connects (and the launcher closes) or fails (and the row says so).
	property string btWaiting: ""

	Connections {
		target: Bt

		function onConnectedDevicesChanged() {
			if (root.btWaiting !== ""
					&& Bt.connectedDevices.some(d => d.address === root.btWaiting)) {
				root.btWaiting = "";
				root.close();
			}
		}

		function onFailuresChanged() {
			if (root.btWaiting !== "" && Bt.failures[root.btWaiting])
				root.btWaiting = "";
		}
	}

	// Scanning is tied to being in this mode, never left running behind it.
	onModeChanged: if (root.mode !== "bt") Bt.stopDiscovery()

	// Enter restarts; Delete opens the journal, because "why did it fail" is
	// the question you actually have.
	function unitRows(needle: string): var {
		const rows = [];
		for (const entry of Units.failed) {
			if (needle && entry.unit.toLowerCase().indexOf(needle) === -1) continue;
			rows.push({
				kind: "unit", key: "unit:" + entry.scope + ":" + entry.unit,
				name: entry.unit,
				detail: entry.scope + " · " + (entry.description || "failed")
					+ " · enter restarts, del shows the log",
				iconName: "", glyph: Config.icons.warning,
				entry: entry
			});
		}

		if (rows.length === 0) {
			rows.push({
				kind: "info", key: "unit:none",
				name: "Nothing has failed",
				detail: "All system and user units are healthy",
				iconName: "", glyph: Config.icons.check
			});
		}

		return rows;
	}

	// The glyph itself is the row's icon, so the list reads as emoji rather
	// than as a list of their names.
	function emojiRows(needle: string): var {
		return Emoji.search(needle, 60).map((e, i) => ({
			kind: "emoji", key: "emoji:" + i,
			name: e.name,
			detail: "Copy " + e.char,
			iconName: "", glyph: e.char,
			text: e.char
		}));
	}

	// Recently used files until something is typed, then an fd search.
	function fileRows(): var {
		const paths = root.term ? FileSearch.results : FileSearch.recent;
		return paths.map((path, i) => ({
			kind: "file", key: "file:" + i,
			name: FileSearch.name(path),
			detail: FileSearch.directory(path),
			iconName: "", glyph: Config.icons.inbox,
			path: path
		}));
	}

	// A lookup by something typed. Plain indexing also finds what every object
	// carries, so "constructor" would come back as a function.
	function own(map, key: string): var {
		return Object.prototype.hasOwnProperty.call(map, key) ? map[key] : null;
	}

	// A bare domain is an address; anything else is a search.
	function webRows(term: string): var {
		if (!term) return [];

		const rows = [];

		// A local file, as a file:// URL or a plain absolute path, opens in
		// whatever the system uses for that type, not in a browser.
		// Only the URL carries escapes; a % in a path is just a %.
		const link = term.match(/^file:\/\/(\/.*)$/i);
		const local = link ?? term.match(/^(~?\/.*)$/);
		if (local) {
			let path = local[1];
			if (link) { try { path = decodeURIComponent(path); } catch (err) {} }
			else path = path.replace(/^~/, Quickshell.env("HOME"));
			rows.push({ kind: "file", key: "localfile", name: path.slice(path.lastIndexOf("/") + 1) || path,
				detail: "Open with the default app", iconName: "", glyph: Config.icons.arrowRight, path: path });
			return rows;
		}

		// "movie.mp4" is shaped like a domain but is a file; a bare name
		// ending in a file extension is not offered as a web address.
		const fileLike = /^[^\s/:]+\.(mp4|mkv|webm|avi|mov|mp3|flac|wav|ogg|m4a|png|jpe?g|gif|webp|svg|pdf|txt|md|zip|tar|gz|xz|7z|iso|docx?|xlsx?|pptx?|odt|csv|json|sh|py|js|ts|rs|go|c|h|cpp|qml|nix|toml|ya?ml|log|exe|deb|rpm|appimage)$/i.test(term);
		if (!fileLike && /^([a-z][a-z0-9+.-]*:\/\/|[\w-]+(\.[\w-]+)+(\/|$))/i.test(term)) {
			const url = term.indexOf("://") === -1 ? "https://" + term : term;
			rows.push({ kind: "url", key: "url", name: term, detail: "Open in the browser",
				iconName: "", glyph: Config.icons.arrowRight, url: url });
		}

		// A site shortcut: "yt lofi", "gh quickshell", "w kyoto". Offered
		// first, since naming the site is about as deliberate as it gets.
		const sp = term.indexOf(" ");
		const site = sp > 0 ? root.own(root.webSites, term.slice(0, sp).toLowerCase()) : null;
		const rest = sp > 0 ? term.slice(sp + 1).trim() : "";
		if (site && rest) {
			rows.push({
				kind: "url", key: "site:" + term.slice(0, sp).toLowerCase(), name: rest,
				detail: "Search " + site.name, iconName: "", glyph: Config.icons.search,
				url: site.url + encodeURIComponent(rest)
			});
		}

		rows.push(root.webRow(term));
		return rows;
	}

	function webRow(term: string): var {
		const fixed = root.webFixTerm === term ? root.webFix : "";
		const q = fixed || term;
		return {
			kind: "url", key: "web", name: term,
			detail: fixed ? "Search the web for \u201c" + fixed + "\u201d" : "Search the web",
			iconName: "", glyph: Config.icons.search,
			url: "https://www.google.com/search?q=" + encodeURIComponent(q)
		};
	}

	// Prefix word -> site search. The word plus a space triggers it.
	readonly property var webSites: ({
		yt: { name: "YouTube", url: "https://www.youtube.com/results?search_query=" },
		gh: { name: "GitHub", url: "https://github.com/search?type=repositories&q=" },
		w: { name: "Wikipedia", url: "https://en.wikipedia.org/w/index.php?search=" },
		r: { name: "Reddit", url: "https://www.google.com/search?q=site%3Areddit.com+" },
		aw: { name: "Arch Wiki", url: "https://wiki.archlinux.org/index.php?search=" },
		nix: { name: "Nix packages", url: "https://search.nixos.org/packages?query=" },
		maps: { name: "Maps", url: "https://www.google.com/maps/search/" },
		img: { name: "Images", url: "https://www.google.com/search?tbm=isch&q=" },
		ddg: { name: "DuckDuckGo", url: "https://duckduckgo.com/?q=" }
	})

	// ---- spelling fix ----
	//
	// The search engine's top suggestion, used only when it is the same query
	// with a word or two respelled ("mening" -> "meaning"), never when it adds
	// words of its own. Not shown as rows; it just feeds the search and preview.
	property string webFix: ""
	property string webFixTerm: ""

	function fetchFix(term: string, seq: int, done) {
		root.getJson("https://duckduckgo.com/ac/?type=list&q=" + encodeURIComponent(term), r => {
			if (seq !== root.webSeq) return;
			const list = Array.isArray(r?.[1]) ? r[1].filter(x => typeof x === "string") : [];
			const a = term.toLowerCase().trim().split(/\s+/);
			let fix = "";
			if (!list.some(x => x.toLowerCase() === a.join(" "))) {
				for (const cand of list) {
					const b = cand.toLowerCase().trim().split(/\s+/);
					if (b.length !== a.length) continue;
					let changed = 0, ok = true;
					for (let i = 0; i < a.length && ok; i++) {
						if (a[i] === b[i]) continue;
						changed++;
						ok = root.editDistance(a[i], b[i]) <= (a[i].length > 5 ? 2 : 1);
					}
					if (ok && changed > 0) { fix = cand; break; }
				}
			}
			if (fix) { root.webFix = fix; root.webFixTerm = term; done(fix); return; }
			root.fixWords(term, seq, done);
		});
	}

	// Long queries get no useful whole-query suggestion, so each longer word is
	// checked alone: a word nothing is suggested to start with ("ython") takes
	// the most suggested first word, if it is a near spelling ("python").
	function fixWords(term: string, seq: int, done) {
		const words = term.trim().split(/\s+/);
		const check = [];
		words.forEach((w, i) => { if (/^[a-z]{4,}$/i.test(w) && check.length < 6) check.push(i); });
		if (check.length === 0) { done(term); return; }

		let pending = check.length;
		const out = words.slice();
		for (const i of check) {
			const w = words[i].toLowerCase();
			root.getJson("https://duckduckgo.com/ac/?type=list&q=" + encodeURIComponent(w), r => {
				if (seq !== root.webSeq) return;
				const list = Array.isArray(r?.[1]) ? r[1].filter(x => typeof x === "string") : [];
				const firsts = list.map(x => x.toLowerCase().split(/\s+/)[0]);
				if (firsts.length > 0 && !firsts.some(f => f.startsWith(w))) {
					const count = ({});
					let best = "";
					for (const f of firsts) {
						count[f] = (count[f] ?? 0) + 1;
						if (!best || count[f] > count[best]) best = f;
					}
					if (best && root.editDistance(w, best) <= (w.length > 5 ? 2 : 1) + 0) out[i] = best;
				}
				if (--pending > 0) return;
				const fixed = out.join(" ");
				if (fixed.toLowerCase() !== term.toLowerCase()) {
					root.webFix = fixed;
					root.webFixTerm = term;
				}
				done(fixed);
			});
		}
	}

	// Optimal string alignment: a swapped pair ("pyhton") is one edit.
	function editDistance(x: string, y: string): int {
		const d = [];
		for (let i = 0; i <= x.length; i++) { d.push([i]); }
		for (let j = 1; j <= y.length; j++) d[0].push(j);
		for (let i = 1; i <= x.length; i++)
			for (let j = 1; j <= y.length; j++) {
				const c = x.charAt(i - 1) === y.charAt(j - 1) ? 0 : 1;
				let v = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + c);
				if (i > 1 && j > 1 && x.charAt(i - 1) === y.charAt(j - 2) && x.charAt(i - 2) === y.charAt(j - 1))
					v = Math.min(v, d[i - 2][j - 2] + 1);
				d[i][j] = v;
			}
		return d[x.length][y.length];
	}

	// ---- web preview ----
	//
	// A short summary (and picture, when there is one) for the web row, so the
	// answer is on screen without opening a browser. DuckDuckGo's HTML
	// results, because Google has no keyless API. Debounced, and
	// stamped so a slow reply for an older query cannot overwrite a newer one.
	property var webInfo: null
	property int webSeq: 0

	onTermChanged: {
		root.webSeq++;
		root.webInfo = null;
		root.stopQa();
		qaTimeout.stop();
		root.webTop = null;
		root.webFix = "";
		root.webFixTerm = "";
		if (root.mode === "app" && root.term.length >= 3 && !root.isLocal(root.term)) webTimer.restart();
		else webTimer.stop();
	}

	// Arrowing down onto the web row fetches its preview then, rather than
	// only when it happened to be on top while typing.
	onSelectedChanged: {
		if (root.selected?.key === "web" && root.webInfo === null
				&& root.mode === "app" && root.term.length >= 3 && !webTimer.running && !root.isLocal(root.term))
			webTimer.restart();
	}

	Timer {
		id: webTimer
		interval: 150
		onTriggered: root.fetchWeb(root.term, root.webSeq)
	}

	function stripTags(t: string): string {
		return t.replace(/<[^>]+>/g, "")
			.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#x27;|&#39;/g, "'")
			.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/\s+/g, " ").trim();
	}

	// The word a "meaning of X" style query is asking about, or "".
	function definitionWord(term: string): string {
		const t = term.trim().replace(/\?$/, "");
		const m = t.match(/^(?:what(?:'s|\s+is|\s+does)\s+(?:the\s+)?(?:meaning|definition)\s+of|(?:meaning|definition)\s+of|define|what\s+does)\s+(.+?)(?:\s+mean)?$/i)
			?? t.match(/^(\S+)\s+(?:meaning|definition|means?)$/i);
		const word = m ? m[1].trim().toLowerCase() : "";
		return /^[a-z][a-z' -]{0,30}$/.test(word) ? word : "";
	}

	// A dictionary card, the way a search engine answers "define x": the word,
	// then each part of speech with its first meanings and one example.
	function fetchDefinition(word: string, seq: int, fallback) {
		const xhr = new XMLHttpRequest();
		xhr.onreadystatechange = () => {
			if (xhr.readyState !== XMLHttpRequest.DONE || seq !== root.webSeq) return;
			let entries = null;
			try { entries = xhr.status === 200 ? JSON.parse(xhr.responseText).en : null; }
			catch (e) { entries = null; }
			if (!entries || entries.length === 0) { fallback(); return; }

			const rows = [];
			let height = 34;
			for (const e of entries.slice(0, 2)) {
				rows.push({ kind: "pos", text: e.partOfSpeech.toLowerCase() });
				height += 22;
				let n = 0;
				for (const d of e.definitions) {
					const text = root.stripTags(d.definition ?? "");
					if (text === "") continue;
					rows.push({ kind: "def", text: text });
					height += 38;
					const ex = root.stripTags(d.examples?.[0] ?? "");
					if (n === 0 && ex !== "") { rows.push({ kind: "ex", text: ex }); height += 22; }
					if (++n >= 2) break;
				}
			}
			root.webInfo = { heading: word, rows: rows, height: height };
		};
		xhr.open("GET", "https://en.wiktionary.org/api/rest_v1/page/definition/" + encodeURIComponent(word));
		xhr.send();
	}

	function getJson(url: string, done) {
		const xhr = new XMLHttpRequest();
		xhr.onreadystatechange = () => {
			if (xhr.readyState !== XMLHttpRequest.DONE) return;
			try { done(xhr.status === 200 ? JSON.parse(xhr.responseText) : null); }
			catch (e) { done(null); }
		};
		xhr.open("GET", url);
		xhr.send();
	}

	// Always a card, in this order: a dictionary entry for "meaning of x", an
	// encyclopedia summary when an article really covers the whole question,
	// and otherwise the top web result written up as a card.
	function fetchWeb(term: string, seq: int) {
		if (root.selected?.key !== "web") return;
		root.fetchFix(term, seq, q => {
			root.fetchHits(q, seq);
			const next = () => root.fetchEntity(q, seq, () => root.fetchTopResult(q, seq));
			const word = root.definitionWord(q);
			if (word !== "") root.fetchDefinition(word, seq, next);
			else next();
		});
	}

	function fetchEntity(term: string, seq: int, fallback) {
		// "How many", "total", "distance" ... want a figure, not an article.
		if (/\b(how|total|number|many|much|distance|price|cost|population|height|age|when|which|best|vs|versus|near)\b/i.test(term)) {
			fallback();
			return;
		}
		const topic = term.toLowerCase().replace(/\?$/, "")
			.replace(/^(?:(?:who|what|where|when)(?:'s|\s+(?:is|was|are|were))?\s+(?:the\s+|a\s+|an\s+)?|tell\s+me\s+about\s+|about\s+)/, "").trim();
		const stop = ["the", "a", "an", "of", "in", "on", "to", "from", "and", "is", "for"];
		const tokens = topic.split(/[^a-z0-9]+/).filter(t => t !== "" && stop.indexOf(t) === -1);
		if (tokens.length === 0) { fallback(); return; }

		const api = "https://en.wikipedia.org/";
		root.getJson(api + "w/rest.php/v1/search/page?limit=1&q=" + encodeURIComponent(topic), r => {
			if (seq !== root.webSeq) return;
			const page = r?.pages?.[0];
			const haystack = ((page?.title ?? "") + " " + (page?.description ?? "")).toLowerCase();
			if (!page || !tokens.every(t => haystack.indexOf(t) !== -1)) { fallback(); return; }

			root.getJson(api + "api/rest_v1/page/summary/" + encodeURIComponent(page.key), d => {
				if (seq !== root.webSeq) return;
				if (!d?.extract) { fallback(); return; }
				root.webInfo = {
					heading: d.title, image: d.thumbnail?.source ?? "", height: 150,
					rows: [
						{ kind: "body", text: d.extract, lines: 5 },
						{ kind: "source", text: "Wikipedia" }
					]
				};
			});
		});
	}

	// The last tier: the claude CLI on Haiku, handed the top search snippets so
	// the answer comes from the web results rather than from memory. Uses the
	// existing login, so there is no key to manage.
	function fetchTopResult(term: string, seq: int) {
		// Same heading the answer will have, so the card fills in rather
		// than being swapped for a different one.
		const q = term.replace(/\?$/, "");
		root.showAnswer(term, "");
		root.fetchHits(term, seq, hits => {
			// The results are context for Claude only; they are not shown.
			root.askModel(term, hits, seq);
			root.showAnswer(term, "");
		});
	}

	// DuckDuckGo results, fetched once per query and shared: started as soon as
	// the query is known so they are ready when the earlier tiers fall through.
	property var hitsCache: ({})
	function fetchHits(term: string, seq: int, done) {
		const key = term.toLowerCase();
		let c = root.own(root.hitsCache, key);
		if (c) {
			if (done) { if (c.hits) done(c.hits); else c.waiters.push({ seq: seq, done: done }); }
			return;
		}
		c = { hits: null, waiters: done ? [{ seq: seq, done: done }] : [] };
		const next = ({});
		for (const k in root.hitsCache) next[k] = root.hitsCache[k];
		next[key] = c;
		root.hitsCache = next;

		const xhr = new XMLHttpRequest();
		xhr.onreadystatechange = () => {
			if (xhr.readyState !== XMLHttpRequest.DONE) return;
			const re = /class="result__a"[^>]*>([\s\S]*?)<\/a>[\s\S]*?class="result__snippet"[^>]*>([\s\S]*?)<\/a>/g;
			const hits = [];
			let m;
			if (xhr.status === 200)
				while ((m = re.exec(xhr.responseText)) !== null && hits.length < 5)
					hits.push({ title: root.stripTags(m[1]), text: root.stripTags(m[2]) });
			c.hits = hits;
			if (hits.length === 0) {
				// Do not cache a failure.
				const n = ({});
				for (const k in root.hitsCache) if (k !== key) n[k] = root.hitsCache[k];
				root.hitsCache = n;
			}
			for (const w of c.waiters) if (w.seq === root.webSeq) w.done(hits);
			c.waiters = [];
		};
		xhr.open("GET", "https://html.duckduckgo.com/html/?q=" + encodeURIComponent(term));
		xhr.setRequestHeader("User-Agent", "Mozilla/5.0");
		xhr.send();
	}

	property int askSeq: -1
	property string askTerm: ""

	// Killing a run still fires onExited, later, after the next run has
	// started; without this flag that exit read as "no answer" for the new one.
	property bool qaStopping: false
	function stopQa() {
		if (qaProc.running) { root.qaStopping = true; qaProc.running = false; }
	}

	function askModel(term: string, hits, seq: int) {
		root.stopQa();
		root.askSeq = seq;
		root.askTerm = term;
		root.askText = "";
		const cached = root.own(root.answers, term.toLowerCase());
		if (cached) { root.showAnswer(term, cached); return; }

		const context = hits.map(h => "- " + h.title + ": " + h.text).join("\n");
		qaProc.command = [
			"claude", "-p",
			"--model", "haiku", "--strict-mcp-config", "--disable-slash-commands",
			"--tools", "", "--no-session-persistence", "--setting-sources", "",
			"--output-format", "stream-json", "--verbose", "--include-partial-messages",
			"--system-prompt",
			"Answer the question in one to three short plain sentences, key fact first. The question may contain typos; answer what was meant. Use the web results when they help and your own knowledge to fill gaps, without commenting on the results or where facts came from. No preamble. Plain text, except: when code helps, give short complete examples in fenced code blocks with a language tag (```python), one block per language, indented properly. Wrap inline identifiers in single backticks. No other markdown: no headings, bold or lists.",
			"Question: " + term + "\n\nWeb results:\n" + context
		];
		qaProc.running = true;
		qaTimeout.restart();
	}

	// A process that never starts (or hangs) must not leave the card on
	// "Finding an answer..." forever.
	Timer {
		id: qaTimeout
		interval: 20000
		onTriggered: {
			if (root.askSeq !== root.webSeq || root.askText.trim() !== "") return;
			root.stopQa();
			root.showAnswer(root.askTerm, "", "Claude timed out");
		}
	}

	property string askText: ""
	property var answers: ({})

	property var webTop: null

	// The result that covers most of the query's words, ties to the higher
	// rank; none at all if even the best one misses half of them.
	function bestHit(term: string, hits): var {
		const stop = ["the", "a", "an", "of", "in", "on", "to", "and", "is", "for", "how", "do",
			"we", "i", "you", "what", "why", "does", "can", "with", "it", "are", "be"];
		const tokens = term.toLowerCase().split(/[^a-z0-9+#]+/).filter(t => t && stop.indexOf(t) === -1);
		if (tokens.length === 0) return hits[0] ?? null;
		let best = null, bestScore = -1;
		for (const h of hits) {
			const hay = (h.title + " " + h.text).toLowerCase();
			const n = tokens.filter(t => hay.indexOf(t) !== -1).length;
			if (n > bestScore) { best = h; bestScore = n; }
		}
		return bestScore * 2 >= tokens.length ? best : null;
	}
	property string askModelName: ""

	// "claude-haiku-4-5-20251001" -> "Claude Haiku 4.5"
	function prettyModel(id: string): string {
		const m = (id || "").replace(/^claude-/, "").replace(/-\d{8}$/, "").split("-");
		if (!m[0]) return "Claude";
		const name = m[0].charAt(0).toUpperCase() + m[0].slice(1);
		const ver = m.slice(1).join(".");
		return "Claude " + name + (ver ? " " + ver : "");
	}

	// Claude's answer, or an animated "thinking" line until it starts. The
	// answer is split into prose and fenced code; the card sizes itself.
	function showAnswer(term: string, answer: string, status) {
		const q = term.replace(/\?$/, "");
		const model = root.prettyModel(root.askModelName);
		const rows = [];
		if (answer) {
			rows.push(...root.answerRows(answer));
			rows.push({ kind: "source", text: status ?? model });
		} else if (status) {
			rows.push({ kind: "source", text: status });
		} else {
			rows.push({ kind: "loading", text: model + " is thinking" });
		}
		root.webInfo = {
			heading: q.charAt(0).toUpperCase() + q.slice(1), image: "",
			height: 0, fit: true, rows: rows
		};
	}

	// Prose and ```lang fenced blocks. A block still being streamed (no closing
	// fence yet) is drawn as code already, so it does not flash as prose.
	function answerRows(text: string): var {
		const rows = [];
		const re = /```([\w+#.-]*)[ \t]*\n?([\s\S]*?)(```|$)/g;
		let at = 0, m;
		while ((m = re.exec(text)) !== null) {
			if (m.index === re.lastIndex) { re.lastIndex++; continue; }
			root.pushProse(rows, text.slice(at, m.index));
			const code = m[2].replace(/\n+$/, "");
			if (code !== "" || m[1] !== "")
				rows.push({ kind: "code", lang: (m[1] || "code").toLowerCase(), code: code,
					html: root.highlightCode(code, (m[1] || "").toLowerCase()) });
			at = re.lastIndex;
			if (m[3] === "") break;
		}
		root.pushProse(rows, text.slice(at));
		return rows;
	}

	function pushProse(rows, t: string) {
		t = t.replace(/^\s+|\s+$/g, "");
		if (t === "") return;
		// Inline `code` in the accent colour, everything else escaped.
		const html = root.escapeMarkup(t)
			.replace(/`([^`\n]+)`/g, '<font color="' + Config.accent + '">$1</font>')
			.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
			.replace(/\n/g, "<br>");
		rows.push({ kind: "rich", text: html, lines: 40 });
	}

	// ---- code highlighting ----
	//
	// A small tokenizer, not a parser: comments, strings, numbers, keywords,
	// types (Capitalised), function calls and punctuation. Enough to read a
	// short answer at a glance in any of the common languages.
	readonly property var codeKeywords: ({
		common: "if else for while return break continue in as import from use fn def class struct enum impl trait pub let mut const static var function new this self Self super match case switch default try catch finally except raise throw async await yield with lambda not and or is pass del global nonlocal mod crate where type interface extends implements package func go defer chan select range map loop unsafe ref move dyn int float bool str char void true false True False None null nil undefined echo then fi do done elif esac local export i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 long short double unsigned",
	})

	readonly property var codeKeywordSet: {
		const set = ({});
		for (const w of root.codeKeywords.common.split(" ")) set[w] = true;
		return set;
	}

	function highlightCode(code: string, lang: string): string {
		const col = {
			comment: Config.fgDim, string: Config.green, number: Config.red,
			keyword: Config.accent, type: Config.yellow, call: Config.blue, punct: Config.fgDim
		};
		const hashComment = /^(python|py|sh|bash|zsh|fish|shell|ruby|rb|nix|toml|ya?ml|perl|r|makefile|dockerfile|)$/.test(lang);
		const slashComment = !/^(python|py|sh|bash|zsh|fish|shell|ruby|rb|toml|ya?ml)$/.test(lang);
		const parts = [];
		if (slashComment) parts.push("\\/\\/[^\\n]*", "\\/\\*[\\s\\S]*?\\*\\/");
		if (hashComment) parts.push("#[^\\n]*");
		parts.push('"""[\\s\\S]*?"""', '"(?:\\\\.|[^"\\\\\\n])*"', "'(?:\\\\.|[^'\\\\\\n])*'", "`[^`]*`",
			"\\b\\d[\\d_]*(?:\\.\\d+)?(?:e[+-]?\\d+)?[a-z0-9]*\\b|\\b0x[0-9a-f]+\\b",
			"[A-Za-z_][A-Za-z0-9_]*!?", "[()\\[\\]{}<>;:,.=+\\-*/%&|^!?@]");
		const re = new RegExp(parts.join("|"), "gi");

		const wrap = (t, c) => '<font color="' + c + '">' + root.escapeMarkup(t) + "</font>";
		let out = "", at = 0, m;
		while ((m = re.exec(code)) !== null) {
			out += root.escapeMarkup(code.slice(at, m.index));
			const t = m[0];
			const ch = t.charAt(0);
			const after = code.slice(re.lastIndex).match(/^\s*(.)/)?.[1] ?? "";
			if (t.startsWith("//") || t.startsWith("/*") || (ch === "#" && hashComment)) out += wrap(t, col.comment);
			else if (ch === '"' || ch === "'" || ch === "`") out += wrap(t, col.string);
			else if (/[0-9]/.test(ch)) out += wrap(t, col.number);
			else if (/[A-Za-z_]/.test(ch)) {
				if (root.codeKeywordSet[t]) out += wrap(t, col.keyword);
				else if (t.endsWith("!") || after === "(") out += wrap(t, col.call);
				else if (/^[A-Z][a-z0-9]/.test(t) || /^[A-Z]$/.test(t)) out += wrap(t, col.type);
				else out += root.escapeMarkup(t);
			}
			else out += wrap(t, col.punct);
			at = re.lastIndex;
		}
		out += root.escapeMarkup(code.slice(at));
		// Keep indentation and line breaks under rich text.
		return out.replace(/\t/g, "    ").replace(/ /g, "&nbsp;").replace(/\n/g, "<br>")
			.replace(/<font&nbsp;color=/g, "<font color=");
	}

	// The reply is streamed, so words appear as they are written instead of
	// the card sitting empty until the whole answer is done.
	Process {
		id: qaProc
		workingDirectory: "/tmp"

		stdout: SplitParser {
			onRead: line => {
				if (root.askSeq !== root.webSeq) return;
				let ev = null;
				try { ev = JSON.parse(line); } catch (e) { return; }
				const mid = ev?.event?.message?.model ?? ev?.message?.model;
				if (mid && mid !== root.askModelName) {
					root.askModelName = mid;
					if (root.askText === "") root.showAnswer(root.askTerm, "");
				}
				const d = ev?.event?.delta;
				if (ev?.type !== "stream_event" || d?.type !== "text_delta") return;
				root.askText += d.text;
				root.showAnswer(root.askTerm, root.askText.trim());
			}
		}

		onExited: {
			if (root.qaStopping) { root.qaStopping = false; return; }
			qaTimeout.stop();
			if (root.askSeq !== root.webSeq) return;
			if (root.askText.trim() === "") {
				// Nothing came back: quota, no network or not logged in.
				root.showAnswer(root.askTerm, "", "No answer from Claude");
				return;
			}
			const next = ({});
			for (const k in root.answers) next[k] = root.answers[k];
			next[root.askTerm.toLowerCase()] = root.askText.trim();
			root.answers = next;
		}
	}

	// What you typed, then the two ways to run it, then everything you have
	// run before that still matches. Typing nothing lists the history alone,
	// which makes `>` on its own a usable list rather than an empty box.
	function runRows(cmd: string): var {
		const rows = [];

		if (cmd) {
			rows.push({ kind: "run", key: "run:" + cmd, name: cmd, detail: "Run",
				glyph: Config.icons.rocket, iconName: "", command: cmd });
			rows.push({ kind: "term", key: "term:" + cmd, name: cmd,
				detail: "Run in " + Config.terminal[0],
				glyph: Config.icons.terminal, iconName: "", command: cmd });
		}

		// Plain substring, in recency order. Commands are not prose and you
		// usually remember how one started, so ranking them the way
		// applications are ranked only makes the order harder to predict.
		const needle = cmd.toLowerCase();
		for (const past of root.commands) {
			if (past === cmd) continue;
			if (needle && past.toLowerCase().indexOf(needle) === -1) continue;
			rows.push({ kind: "run", key: "run:" + past, name: past,
				detail: "Recent", glyph: Config.icons.history,
				iconName: "", command: past });
		}

		return rows;
	}

	function windowRows(needle: string): var {
		return Windows.windows
			.filter(w => !needle
				|| (w.title ?? "").toLowerCase().indexOf(needle) !== -1
				|| (w.appId ?? "").toLowerCase().indexOf(needle) !== -1)
			.map((w, i) => ({
				kind: "window", key: "win" + i,
				name: w.title || w.appId || "Untitled",
				detail: w.appId ?? "",
				glyph: Config.icons.window,
				iconName: w.appId ?? "",
				window: w
			}));
	}

	function calcRows(expr: string): var {
		if (!expr) return [];

		const converted = root.convertRows(expr);
		if (converted.length) return converted;

		const value = root.calc(expr);
		if (value === null)
			return [{ kind: "calcError", key: "calc", name: "…", iconName: "",
				detail: "Not a complete expression", glyph: Config.icons.calculator }];

		return [{ kind: "calc", key: "calc", name: root.formatNumber(value),
			detail: "Enter copies to the clipboard", iconName: "",
			glyph: Config.icons.calculator, value: value }];
	}

	// ---- sliders ----
	//
	// Read by the delegate inside its bindings, so the bar and readout follow
	// the device — including changes made from the keys or the bar.
	function sliderValue(control: string): real {
		if (control === "volume") return Audio.sink?.audio?.volume ?? 0;
		if (control === "mic") return Audio.source?.audio?.volume ?? 0;
		if (control === "brightness") return Brightness.percent / 100;
		return 0;
	}

	function sliderMuted(control: string): bool {
		const node = root.sliderNode(control);
		return node?.audio?.muted ?? false;
	}

	// The Pipewire node behind an audio slider; null for brightness.
	function sliderNode(control: string): var {
		if (control === "volume") return Audio.sink;
		if (control === "mic") return Audio.source;
		return null;
	}

	function sliderReadout(control: string): string {
		if (root.sliderMuted(control)) return "muted";
		return Math.round(root.sliderValue(control) * 100) + "%";
	}

	function sliderGlyph(control: string): string {
		if (control === "brightness") return Config.icons.brightness;
		if (control === "mic")
			return root.sliderMuted(control) ? Config.icons.micOff : Config.icons.mic;
		if (root.sliderMuted(control)) return Config.icons.volMute;
		return root.sliderValue(control) > 0.5 ? Config.icons.volHigh : Config.icons.volLow;
	}

	// Only the output goes past 100%; the bar still reads full from there on,
	// as it does on the tile in the control centre, and the readout has the rest.
	function sliderMax(control: string): real {
		return control === "volume" ? Config.volumeMax : 1;
	}

	function setSlider(control: string, value: real) {
		const v = Math.max(0, Math.min(root.sliderMax(control), value));
		if (control === "volume" || control === "mic") {
			const audio = root.sliderNode(control)?.audio;
			if (!audio) return;
			audio.muted = false;
			audio.volume = v;
		} else if (control === "brightness") {
			Brightness.set(Math.max(1, v * 100));
		}
	}

	// One step, snapped to the 5% grid so repeated presses land on round
	// numbers — the same rule SliderTile keeps. A sink sitting above the
	// slider's top is left alone when asked to go up, rather than snapped down.
	function nudge(control: string, dir: int) {
		const step = 0.05;
		const now = root.sliderValue(control);
		const max = root.sliderMax(control);
		if (dir > 0 && now >= max) return;
		const base = Math.min(max, now);
		root.setSlider(control, Math.round((base + dir * step) / step) * step);
	}

	// ---- calculator ----
	//
	// A hand-written parser rather than eval: the input is whatever is in the
	// search field, so it is never handed to anything that could run code.
	// Returns null for anything that does not parse, which is the normal state
	// while an expression is still being typed.
	function calc(src: string): var {
		const s = src.toLowerCase().replace(/\s+/g, "").replace(/,/g, "");
		if (!s) return null;

		let i = 0;

		const constants = ({ pi: Math.PI, e: Math.E, tau: Math.PI * 2 });
		const functions = ({
			sqrt: Math.sqrt, cbrt: Math.cbrt, abs: Math.abs, round: Math.round,
			floor: Math.floor, ceil: Math.ceil, sin: Math.sin, cos: Math.cos,
			tan: Math.tan, asin: Math.asin, acos: Math.acos, atan: Math.atan,
			exp: Math.exp, log: Math.log10, log2: Math.log2, ln: Math.log,
			sign: Math.sign
		});

		function fail() { throw new Error("parse"); }

		function expr() {
			let left = term();
			while (i < s.length) {
				const c = s.charAt(i);
				if (c === "+") { i++; left += term(); }
				else if (c === "-") { i++; left -= term(); }
				else break;
			}
			return left;
		}

		function term() {
			let left = unary();
			while (i < s.length) {
				const c = s.charAt(i);
				// x doubles as a multiplication sign; it is what people type.
				if (c === "*" || c === "x") { i++; left *= unary(); }
				else if (c === "/") { i++; left /= unary(); }
				else if (c === "%") { i++; left %= unary(); }
				else break;
			}
			return left;
		}

		function unary() {
			if (s.charAt(i) === "-") { i++; return -unary(); }
			if (s.charAt(i) === "+") { i++; return unary(); }
			return power();
		}

		// Right-associative, so 2^3^2 is 512 rather than 64.
		function power() {
			const base = atom();
			if (s.charAt(i) === "^") { i++; return Math.pow(base, unary()); }
			return base;
		}

		function atom() {
			if (i >= s.length) fail();

			if (s.charAt(i) === "(") {
				i++;
				const v = expr();
				if (s.charAt(i) !== ")") fail();
				i++;
				return v;
			}

			const number = /^[0-9]*\.?[0-9]+/.exec(s.slice(i));
			if (number) {
				i += number[0].length;
				return parseFloat(number[0]);
			}

			const word = /^[a-z][a-z0-9]*/.exec(s.slice(i));
			if (word) {
				const name = word[0];
				i += name.length;
				if (functions[name]) {
					if (s.charAt(i) !== "(") fail();
					i++;
					const v = functions[name](expr());
					if (s.charAt(i) !== ")") fail();
					i++;
					return v;
				}
				if (name in constants) return constants[name];
			}

			fail();
		}

		try {
			const value = expr();
			// Trailing junk means the expression is not finished, not that it
			// evaluated to what was parsed so far.
			if (i !== s.length) return null;
			if (!isFinite(value)) return null;
			return value;
		} catch (err) {
			return null;
		}
	}

	// ---- match highlighting ----
	//
	// Re-derived from the name rather than threaded out of the scorer, which
	// keeps the scorer to one job. A row that matched on a keyword highlights
	// nothing, which is honest: there is nothing in the name to point at.
	function escapeMarkup(text: string): string {
		return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
	}

	function highlight(text: string, needle: string, color: string): string {
		if (!needle || !text) return root.escapeMarkup(text ?? "");

		const open = '<font color="' + color + '"><b>';
		const shut = "</b></font>";
		const lower = text.toLowerCase();

		const at = lower.indexOf(needle);
		if (at !== -1) {
			return root.escapeMarkup(text.slice(0, at))
				+ open + root.escapeMarkup(text.slice(at, at + needle.length)) + shut
				+ root.escapeMarkup(text.slice(at + needle.length));
		}

		// The same walk the subsequence scorer does, marking what it lands on.
		let out = "";
		let i = 0;
		for (let c = 0; c < text.length; c++) {
			const ch = text.charAt(c);
			if (i < needle.length && ch.toLowerCase() === needle.charAt(i)) {
				out += open + root.escapeMarkup(ch) + shut;
				i++;
			} else {
				out += root.escapeMarkup(ch);
			}
		}
		return i === needle.length ? out : root.escapeMarkup(text);
	}

	function formatNumber(value: real): string {
		if (Number.isInteger(value)) return value.toString();
		// Floating point noise — 0.1 + 0.2 — is not a result anyone wants to
		// read, and ten places is well past any real precision here.
		return parseFloat(value.toFixed(10)).toString();
	}

	// ---- opening and closing ----
	function show(prefix: string) {
		// The bookmark file changes constantly and is only read on demand.
		FileSearch.refreshRecent();
		// Brightness is only polled while the control centre is up; the
		// backlight keys may have moved it since.
		Brightness.refresh();
		forget.stop();
		root.query = prefix ?? "";
		root.index = 0;
		root.open = true;
	}

	function toggle() {
		if (root.open) root.close();
		else root.show("");
	}

	function close() {
		root.open = false;
		root.btWaiting = "";
		root.confirmKey = "";
		Bt.stopDiscovery();
		forget.restart();
	}

	// Cleared on the way out rather than on the way in: clearing at open
	// time leaves one frame showing the last search before the new one. But
	// only once the card has faded out, or the list changes under it.
	Timer {
		id: forget
		interval: Config.popupOut + 40
		onTriggered: {
			root.query = "";
			root.index = 0;
		}
	}

	// Icon theme lookups are synchronous and walk the theme directories, so
	// the same name is resolved once and remembered. A list being scrolled
	// rebuilds its rows constantly, and paying that cost per row per frame is
	// what made scrolling stutter.
	property var iconCache: ({})

	function icon(name: string): string {
		if (!name) return "";

		const hit = root.iconCache[name];
		if (hit !== undefined) return hit;

		const path = Quickshell.iconPath(name, true);
		root.iconCache[name] = path;
		return path;
	}

	function step(delta: int) {
		const n = root.results.length;
		if (n === 0) return;
		root.index = ((root.index + delta) % n + n) % n;
	}

	// Bounded, for PageUp/PageDown and Home/End, where wrapping would be
	// disorienting rather than helpful.
	function moveTo(target: int) {
		const n = root.results.length;
		if (n === 0) return;
		root.index = Math.max(0, Math.min(n - 1, target));
	}

	// Ctrl+Enter, Shift+Enter and Ctrl+T on a file row: show it in the file
	// manager, copy its path, open a terminal in its folder. Other rows ignore
	// them, so the keys are inert outside the / mode.
	function fileAction(what: string) {
		const row = root.selected;
		if (!row || row.kind !== "file" || !row.path) return;

		const path = row.path;
		root.close();

		if (what === "reveal") FileSearch.reveal(path);
		else if (what === "copy") Clipboard.copy(path);
		else if (what === "terminal") root.detach(Config.terminal.slice(), FileSearch.folder(path));
	}

	function commit() {
		const row = root.selected;
		if (!row) return;

		// A mode row only rewrites the query; there is nothing to launch.
		if (row.kind === "help") {
			root.query = row.prefix;
			root.index = 0;
			return;
		}

		if (row.kind === "calcError" || row.kind === "info") return;

		// Stays open: a slider is adjusted, not launched. Enter mutes the
		// one control where that means anything.
		if (row.kind === "slider") {
			const audio = root.sliderNode(row.control)?.audio;
			if (audio) audio.muted = !audio.muted;
			return;
		}

		// Both stay open, for the next one.
		if (row.kind === "todoAdd") {
			Reminders.add(row.text);
			root.query = "*";
			root.index = 0;
			return;
		}

		if (row.kind === "todo") {
			Reminders.toggle(row.id);
			return;
		}

		if (row.kind === "proc") {
			if (root.confirmKey !== row.key) { root.confirmKey = row.key; return; }
			root.confirmKey = "";
			Procs.end(row.pid, false);
			return;
		}

		if (row.kind === "timer") {
			Island.pomodoro = false;
			Island.timerStart(row.ms);
			root.close();
			return;
		}

		if (row.kind === "unit") {
			Units.restart(row.entry);
			root.close();
			return;
		}

		if (row.kind === "bt") {
			const device = row.device;
			if (Bt.inFlight(device)) return;
			const pairing = !Bt.isKnown(device);
			const connecting = !pairing && !device.connected;
			Bt.activate(device);
			if (connecting) {
				root.btWaiting = device.address;
				return;
			}
			// Pairing may need a code or a yes, and that prompt cannot take the
			// keyboard while the launcher holds it.
			root.close();
			return;
		}

		// Adapter actions leave the launcher open: they are steps towards
		// picking a device, not the thing you came to do.
		if (row.kind === "btAction") {
			if (row.btAct === "unblock") Bt.unblock();
			else if (row.btAct === "on") Bt.setEnabled(true);
			else if (row.btAct === "scan") Bt.setDiscovering(true);
			else if (row.btAct === "stop") Bt.stopDiscovery();
			else if (row.btAct === "off") {
				Bt.setEnabled(false);
				root.close();
			}
			// The query was likely "& on" or "& scan"; the list it unlocks is
			// what you want to see next.
			root.query = "&";
			root.index = 0;
			return;
		}

		if (row.kind === "calc") {
			Clipboard.copy(root.formatNumber(row.value));
			root.close();
			return;
		}

		if (row.kind === "clipImage") {
			Clipboard.copyImage(row.path);
			root.close();
			return;
		}

		if (row.kind === "clip" || row.kind === "emoji") {
			Clipboard.copy(row.text);
			root.close();
			return;
		}

		// Focus is the exception to closing first: while this shell holds the
		// keyboard the compositor refuses to activate anything, and once the
		// surface is gone the request comes from an unfocused client and is
		// refused again. Only a request issued in the same breath as giving
		// the keyboard back is honoured — the same rule Windows.finish keeps.
		if (row.kind === "window") {
			row.window.activate();
			root.close();
			return;
		}

		// Log out, restart and power off are not undoable; the first Enter
		// only asks.
		if (row.kind === "command" && row.act?.confirm && root.confirmKey !== row.key) {
			root.confirmKey = row.key;
			return;
		}
		root.confirmKey = "";

		// Everything else starts a process, and that wants the keyboard handed
		// back first, so the new window is what the compositor focuses.
		const kind = row.kind;
		const entry = row.entry ?? null;
		const action = row.action ?? null;
		const command = row.command ?? "";
		const act = row.act ?? null;
		const path = row.path ?? "";
		const url = row.url ?? "";

		// Commands keep their own history; folding them into the application
		// frecency map would fill it with one key per command ever typed.
		if (kind === "run" || kind === "term") root.rememberCommand(command);
		else root.remember(row.key);

		root.close();

		if (kind === "app" && entry) root.launch(entry, entry);
		else if (kind === "action" && action) root.launch(entry, action);
		else if (kind === "run") root.spawn(command);
		else if (kind === "term") root.spawnInTerminal(command);
		else if (kind === "command" && act) act.run();
		else if (kind === "file") FileSearch.open(path);
		else if (kind === "url") Quickshell.execDetached({ command: ["helium", url] });
	}

	// Delete removes the selected row from whichever history it came out of.
	// Only history can be deleted — there is nothing sensible to do to an
	// application, and pressing Delete over one should not feel dangerous.
	function deleteSelected() {
		const row = root.selected;
		if (!row) return;

		if (row.kind === "clip") Clipboard.remove(row.text);
		else if (row.kind === "clipImage") Clipboard.removeImage(row.path);
		else if (row.kind === "todo") Reminders.remove(row.id);
		else if (row.kind === "proc") {
			const armed = "force:" + row.key;
			if (root.confirmKey === armed) Procs.end(row.pid, true);
			root.confirmKey = root.confirmKey === armed ? "" : armed;
		}
		else if (row.kind === "unit") Units.journal(row.entry);
		else if (row.kind === "bt" && Bt.isKnown(row.device)) {
			if (root.btForgetArmed === row.device.address) {
				row.device.forget();
				root.btForgetArmed = "";
			} else {
				root.btForgetArmed = row.device.address;
			}
		}
		else if (row.kind === "run" && row.detail === "Recent")
			root.forgetCommand(row.command);
	}

	// `what` is the entry or one of its actions; `entry` is always the entry,
	// because that is where Terminal= lives.
	//
	// A Terminal=true entry — btop, htop, an editor — has no window of its own.
	// DesktopEntry.execute() has no terminal to put it in, so it starts, finds
	// no tty and vanishes: the launcher looks like it did nothing at all.
	// Those get the configured terminal wrapped around them instead.
	function launch(entry, what) {
		if (!entry || !entry.runInTerminal) {
			what.execute();
			return;
		}

		const argv = Config.terminal.slice();
		for (const arg of what.command) argv.push(arg);

		root.detach(argv, entry.workingDirectory);
	}

	// setsid detaches, so what is started outlives this shell being restarted —
	// without it every launched program is a child of quickshell and dies with
	// it. DesktopEntry.execute() already does its own detaching, which is why
	// only the paths that go through Process come through here.
	function detach(argv, directory) {
		// The shell runs with QV4_FORCE_INTERPRETER (see niri's config.kdl);
		// apps started from here should get Qt's normal JIT.
		Quickshell.execDetached({
			command: argv,
			environment: { QV4_FORCE_INTERPRETER: null },
			workingDirectory: directory || Quickshell.env("HOME")
		});
	}

	function spawn(command: string) {
		root.detach(["sh", "-c", command], "");
	}

	function spawnInTerminal(command: string) {
		// The shell is held open on exit: a command that fails instantly is
		// otherwise a terminal that flashes and vanishes with the error in it.
		const wrapped = command
			// A new line rather than a ;, which a command ending in & or in a
			// comment would trip over.
			+ '\nprintf "\\n[exit %s] press enter" "$?"; read _';
		root.detach(Config.terminal.concat(["sh", "-c", wrapped]), "");
	}

	// ---- usage history ----
	//
	// Frequency only, deliberately: recency makes the top of an empty launcher
	// reshuffle every time it is opened, and a list that moves is a list you
	// have to read instead of aim at.
	property var history: ({})

	function remember(key: string) {
		const next = ({});
		for (const k in root.history) next[k] = root.history[k];
		next[key] = ({ n: (next[key]?.n ?? 0) + 1 });
		root.history = next;
		historyFile.setText(JSON.stringify(next));
	}

	function forgetCommand(cmd: string) {
		root.commands = root.commands.filter(c => c !== cmd);
		commandsFile.setText(JSON.stringify(root.commands));
	}

	function forget() {
		root.history = ({});
		historyFile.setText("{}");
		root.commands = [];
		commandsFile.setText("[]");
	}

	// ---- command history ----
	//
	// Most recent first, and capped: this is a convenience, not a shell
	// history, and a list long enough to scroll is one you stop reading.
	property var commands: []

	readonly property int commandLimit: 50

	function rememberCommand(cmd: string) {
		if (!cmd) return;
		root.commands = [cmd]
			.concat(root.commands.filter(c => c !== cmd))
			.slice(0, root.commandLimit);
		commandsFile.setText(JSON.stringify(root.commands));
	}

	FileView {
		id: commandsFile

		path: Quickshell.statePath("launcher-commands")
		blockLoading: true
		printErrors: false
	}

	FileView {
		id: historyFile

		path: Quickshell.statePath("launcher-history")
		blockLoading: true
		printErrors: false
	}

	Component.onCompleted: {
		try {
			const saved = JSON.parse(historyFile.text().trim() || "{}");
			if (saved && typeof saved === "object") root.history = saved;
		} catch (err) {
			// A corrupt history is not worth refusing to start over.
			root.history = ({});
		}

		try {
			const saved = JSON.parse(commandsFile.text().trim() || "[]");
			if (Array.isArray(saved)) root.commands = saved;
		} catch (err) {
			root.commands = [];
		}
	}

	IpcHandler {
		target: "launcher"

		function toggle(): void {
			root.toggle();
		}

		function open(): void {
			root.show("");
		}

		// Opens straight into a mode: `qs ipc call launcher mode =`.
		function mode(prefix: string): void {
			root.show(prefix);
		}

		function close(): void {
			root.close();
		}

		function forget(): void {
			root.forget();
		}
	}
}
