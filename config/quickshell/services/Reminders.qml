pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services

// To-dos, some of which have a time and speak up when it comes.
//
// Typed in one go in the launcher's * mode: "buy milk", "call mum 5pm",
// "in 20m check the oven", "dentist tomorrow 9:30". Everything stays on this
// machine, in the state directory.
Singleton {
	id: root

	// [{ id, text, at (ms, 0 = no time), done (ms, 0 = open), fired }]
	property var items: []

	property real now: Date.now()

	// Open ones: those with a time first, soonest at the top.
	readonly property var open: root.items.filter(i => !i.done)
		.sort((a, b) => (a.at || Infinity) - (b.at || Infinity) || a.id - b.id)
	readonly property var finished: root.items.filter(i => i.done)
		.sort((a, b) => b.done - a.done)

	readonly property var days: ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

	// "1h30m", "90 min", "45s" in ms; 0 if it is not a length of time.
	function duration(text: string): real {
		const t = text.trim().toLowerCase();
		const part = /(\d+(?:\.\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)(?![a-z])/g;
		// "1h30m" has no gap between its parts; the lookahead needs one.
		const spaced = t.replace(/([a-z])(\d)/g, "$1 $2");
		if (spaced.replace(part, "").trim() !== "") return 0;
		let total = 0;
		let m;
		part.lastIndex = 0;
		while ((m = part.exec(spaced)) !== null)
			total += parseFloat(m[1]) * (m[2][0] === "h" ? 3600000 : m[2][0] === "m" ? 60000 : 1000);
		return total;
	}

	// Splits what was typed into the thing to do and when: { text, at }.
	function parse(typed: string, from: real): var {
		let text = typed.trim().replace(/^remind(\s+me)?(\s+to)?\s+/i, "").replace(/^todo\s+/i, "");
		const tidy = t => t.replace(/\s+/g, " ").replace(/^to\s+/i, "").trim();
		const unit = "(?:hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)";
		const len = "\\d+(?:\\.\\d+)?\\s*" + unit + "(?:\\s*\\d+\\s*" + unit + ")*";

		// "in 20m ...", "... in 1h30m", or a length of time to start with.
		const rel = text.match(new RegExp("(?:^|\\s)in\\s+(" + len + ")(?=\\s|$)", "i"))
			?? text.match(new RegExp("^(" + len + ")(?=\\s|$)", "i"));
		if (rel) {
			const ms = root.duration(rel[1]);
			if (ms > 0) return { text: tidy(text.replace(rel[0], " ")), at: from + ms };
		}

		// A day by name. Short forms only after "on": "sat" and "sun" are words.
		let day = -1;            // days from today
		const base = new Date(from);
		const dm = text.match(/(?:^|\s)(today|tonight|tomorrow|(?:on\s+)?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)|on\s+(?:sun|mon|tue|wed|thu|fri|sat))(?=\s|$)/i);
		const word = dm ? dm[1].toLowerCase().replace(/^on\s+/, "") : "";
		if (dm) {
			if (word === "today" || word === "tonight") day = 0;
			else if (word === "tomorrow") day = 1;
			else day = (root.days.findIndex(d => d.startsWith(word)) - base.getDay() + 7) % 7;
		}

		// 17:30, 5pm, 5:30 pm, or "at 5".
		let hour = -1;
		let minute = 0;
		const tm = text.match(/(?:^|\s)(?:at\s+)?(\d{1,2}):(\d{2})\s*(am|pm)?(?=\s|$)/i)
			?? text.match(/(?:^|\s)(?:at\s+)?(\d{1,2})()\s*(am|pm)(?=\s|$)/i)
			?? text.match(/(?:^|\s)at\s+(\d{1,2})()()(?=\s|$)/i);
		if (tm) {
			let h = parseInt(tm[1]);
			const min = tm[2] ? parseInt(tm[2]) : 0;
			const half = (tm[3] ?? "").toLowerCase();
			if (h < 24 && min < 60 && !(half && (h < 1 || h > 12))) {
				if (half) h = h % 12 + (half === "pm" ? 12 : 0);
				// A bare "at 5" is the next five o'clock, or on another day
				// the one people are up for.
				else if (!tm[2] && h >= 1 && h < 12) {
					const today = new Date(from).setHours(h, 0, 0, 0);
					if (day > 0 ? h < 7 : (today <= from && today + 43200000 > from)) h += 12;
				}
				hour = h;
				minute = min;
			}
		}

		if (day === -1 && hour === -1) return { text: tidy(text), at: 0 };

		if (dm) text = text.replace(dm[0], " ");
		if (hour !== -1) text = text.replace(tm[0], " ");
		else { hour = word === "tonight" ? 20 : 9; }

		const on = add => new Date(base.getFullYear(), base.getMonth(), base.getDate() + add, hour, minute).getTime();
		let at = on(Math.max(0, day));
		// Already gone by: the same time tomorrow, or a week on for a weekday.
		if (at <= from) at = on(day === -1 || word === "today" || word === "tonight" ? 1 : day + 7);
		return { text: tidy(text), at: at };
	}

	function add(typed: string): bool {
		const p = root.parse(typed, Date.now());
		if (!p.text && !p.at) return false;
		const id = root.items.reduce((max, i) => Math.max(max, i.id), 0) + 1;
		root.items = root.items.concat([{ id: id, text: p.text || "Reminder", at: p.at, done: 0, fired: false }]);
		root.save();
		return true;
	}

	function toggle(id: int) {
		root.items = root.items.map(i => i.id !== id ? i
			: Object.assign({}, i, { done: i.done ? 0 : Date.now() }));
		root.save();
	}

	function remove(id: int) {
		root.items = root.items.filter(i => i.id !== id);
		root.save();
	}

	// "in 20 min", "today 17:00", "tomorrow 09:00", "Fri 14:30", "3 Jan 09:00".
	function when(at: real): string {
		if (!at) return "";
		const left = at - root.now;
		const time = Qt.formatTime(new Date(at), "hh:mm");
		if (left <= 0 && left > -60000) return "now";
		if (left > 0 && left < 3600000) return "in " + Math.max(1, Math.round(left / 60000)) + " min";
		const midnight = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
		const gap = Math.round((midnight(new Date(at)) - midnight(new Date(root.now))) / 86400000);
		const label = gap === 0 ? "today" : gap === 1 ? "tomorrow" : gap === -1 ? "yesterday"
			: gap > 1 && gap < 7 ? Qt.formatDate(new Date(at), "ddd") : Qt.formatDate(new Date(at), "d MMM");
		return (left < 0 ? "was due " : "") + label + " " + time;
	}

	function save() {
		store.setText(JSON.stringify(root.items));
		root.now = Date.now();
		if (root.ready) root.tick();
	}

	// ---- speaking up ----
	property bool ready: false

	function tick() {
		root.now = Date.now();
		const due = root.items.filter(i => i.at && !i.done && !i.fired && i.at <= root.now);
		if (due.length > 0) {
			const ids = due.map(i => i.id);
			root.items = root.items.map(i => ids.indexOf(i.id) === -1 ? i : Object.assign({}, i, { fired: true }));
			store.setText(JSON.stringify(root.items));
			for (const item of due) root.fire(item);
		}

		// Whichever comes first: the next one due, or half a minute. Not one
		// long timer, because those do not count time spent asleep.
		const next = root.items.filter(i => i.at && !i.done && !i.fired)
			.reduce((min, i) => Math.min(min, i.at), Infinity);
		clock.interval = Math.max(200, Math.min(30000, next - root.now));
		clock.restart();
	}

	function fire(item) {
		Island.ring();
		const late = root.now - item.at > 120000;
		// Asked for by you, so do-not-disturb does not swallow it.
		if (Notifs.dnd) {
			Island.announce("timer", Config.icons.bell, item.text, late ? root.when(item.at) : "Reminder", 0);
			return;
		}
		Quickshell.execDetached({ command: ["notify-send", "-a", "Reminders", "-u", "critical",
			"--", item.text, "Reminder" + (late ? ", " + root.when(item.at) : "")] });
	}

	Timer {
		id: clock
		onTriggered: root.tick()
	}

	// Anything missed while the machine was off waits for the shell, and the
	// notification server in it, to be up.
	Timer {
		interval: 5000
		running: true
		onTriggered: {
			root.ready = true;
			root.tick();
		}
	}

	// Named from shell.qml so this exists from login on.
	function start() {}

	FileView {
		id: store

		path: Quickshell.statePath("reminders")
		blockLoading: true
		printErrors: false
	}

	Component.onCompleted: {
		try {
			const saved = JSON.parse(store.text().trim() || "[]");
			// Finished ones are kept for a day, in case that was a mistake.
			if (Array.isArray(saved))
				root.items = saved.filter(i => !i.done || Date.now() - i.done < 86400000);
		} catch (err) {
			root.items = [];
		}
	}

	// qs ipc call reminders add "call mum 5pm" | list | remove 3
	IpcHandler {
		target: "reminders"

		function add(text: string): bool { return root.add(text); }
		function remove(id: int): void { root.remove(id); }
		function list(): string {
			return root.open.map(i => i.id + "  " + i.text + (i.at ? "  (" + root.when(i.at) + ")" : "")).join("\n");
		}
	}
}
