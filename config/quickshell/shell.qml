//@ pragma UseQApplication

import QtQml
import Quickshell
import qs
import qs.modules
import qs.widgets
// Qualified: qs.services and qs.modules both define Launcher and Osd, and an
// unqualified import makes "Launcher {}" below resolve to the singleton.
import qs.services as Services

ShellRoot {
	// Re-read the config whenever a file under it is saved, rather than only
	// at startup. Without this an edit sits inert until "Reload the shell" is
	// run by hand, which is a long way to chase a typo. A save that lands on a
	// half-written file still only costs a failed reload: the running config
	// stays up and the error arrives as a popup.
	Component.onCompleted: {
		Quickshell.watchFiles = true;

		// Singletons are built on first use, and a service with no widget of
		// its own is used by nobody — without this call the battery warnings
		// would never run at all, silently.
		Services.BatteryAlert.check();
		Services.Units.refresh();
		Services.Reminders.start();
		Services.FastKeys.start();

		// The system page's graphs, so they have a past when it is opened.
		Services.SysStats.start();

		// Weather is built on first use like every other singleton, and the
		// bar pill is its only user. Naming it here means it starts fetching
		// at login rather than when something first looks at it.
		Services.Weather.refresh();

		// Restores the tint and follows sunset. The dashboard page that shows
		// it is only built when opened, so it cannot be left to that.
		Services.NightLight.minutes("", 0);

		// Writes niri's floating-app rules, which config.kdl includes, so the
		// file is there from login on even if the launcher is never opened.
		Services.Floating.write();
	}

	// Painted under everything else, one per monitor.
	Variants {
		model: Quickshell.screens

		WallpaperLayer {}
	}

	// System monitor and media controls, sliding in from the right edge on hover.
	Variants {
		model: Quickshell.screens

		ProcessSidebar {}
	}

	// One bar per connected monitor, created and destroyed as they come and go.
	LazyLoader {
		active: Config.topBar

		Variants {
			model: Quickshell.screens

			Bar {}
		}
	}

	// Toast stack, also per monitor.
	// Off while the dynamic island is on: it shows notifications itself.
	LazyLoader {
		active: !Config.island

		Variants {
			model: Quickshell.screens

			NotificationPopups {}
		}
	}

	// Capture surface, mapped only while a screenshot is being taken.
	// Built only while in use; nothing of it is in memory otherwise.
	LazyLoader {
		active: Services.Shot.capturing

		Variants {
			model: Quickshell.screens

			ScreenshotOverlay {}
		}
	}

	// Application launcher, mapped only while open.
	Variants {
		model: Quickshell.screens

		Launcher {}
	}

	// Clipboard history, mapped only while open.
	// Built only while in use; nothing of it is in memory otherwise.
	Linger { id: clipboardLinger; on: Services.Clipboard.shown }
	LazyLoader {
		active: clipboardLinger.active

		Variants {
			model: Quickshell.screens

			ClipboardPanel {}
		}
	}

	// Storage review, opened from the resources pill; mapped only while open.
	// Built only while in use; nothing of it is in memory otherwise.
	Linger { id: storageLinger; on: Services.Storage.shown }
	LazyLoader {
		active: storageLinger.active

		Variants {
			model: Quickshell.screens

			StoragePanel {}
		}
	}

	// Right-click menu for the desktop icons, mapped only while open.
	// Built only while in use; nothing of it is in memory otherwise.
	Linger { id: desktopLinger; on: Services.Desktop.menuOpen }
	LazyLoader {
		active: desktopLinger.active

		Variants {
			model: Quickshell.screens

			DesktopMenu {}
		}
	}

	// Alt-Tab overlay, mapped only while switching.
	// Built only while in use; nothing of it is in memory otherwise.
	LazyLoader {
		active: Services.Windows.open

		Variants {
			model: Quickshell.screens

			Switcher {}
		}
	}

	// Dynamic island, bottom centre: activity, media, timers and a
	// small dashboard. Built only while Config.island is on.
	LazyLoader {
		active: Config.island

		Variants {
			model: Quickshell.screens

			DynamicIsland {}
		}
	}

	// Volume and backlight readout, mapped only while showing.
	Variants {
		model: Quickshell.screens

		Osd {}
	}

	// Timed lyrics for what is playing, mapped only while toggled on.
	LazyLoader {
		active: Services.Lyrics.shown || Services.Lyrics.timing

		Variants {
			model: Quickshell.screens

			LyricsOverlay {}
		}
	}

	// Held keyd layer, bottom-right, shown above fullscreen windows too.
	Variants {
		model: Quickshell.screens

		LayerNotch {}
	}

	// Scratchpad, toggled with Mod+Shift+N.
	Variants {
		model: Quickshell.screens

		NotesPad {}
	}

	// Asked once a recording finishes.
	Variants {
		model: Quickshell.screens

		RecorderPrompt {}
	}

	// Bluetooth pairing requests: accept, compare or type a code, or a PIN.
	// Built only while a request is pending; nothing of it is in memory otherwise.
	Linger { id: btLinger; on: Services.Bt.request !== null }
	LazyLoader {
		active: btLinger.active

		Variants {
			model: Quickshell.screens

			BluetoothPrompt {}
		}
	}

	// Session lock. Not per-monitor: a lock owns every output at once and
	// makes its own surface for each, including any plugged in while locked.
	LockScreen {}
}
