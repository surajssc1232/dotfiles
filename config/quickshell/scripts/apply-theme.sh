#!/usr/bin/env bash
# Pushes one palette out to foot, helium and neovim, then reloads the ones
# that are running. Called by Config.setTheme with the palette as arguments.
#   apply-theme.sh bg bgAlt border fg fgDim accent green yellow red blue
set -u
bg=${1#\#} bgAlt=${2#\#} border=${3#\#} fg=${4#\#} dim=${5#\#}
accent=${6#\#} green=${7#\#} yellow=${8#\#} red=${9#\#} blue=${10#\#}

# ---- foot: both sections identical so the USR1 switch always lands on it ----
foot_colors() {
	cat <<EOT
background=$bg
foreground=$fg
regular0=$border
regular1=$red
regular2=$green
regular3=$yellow
regular4=$blue
regular5=$accent
regular6=$blue
regular7=$fg
bright0=$dim
bright1=$red
bright2=$green
bright3=$yellow
bright4=$blue
bright5=$accent
bright6=$blue
bright7=$fg
selection-foreground=$bg
selection-background=$fg
EOT
}
mkdir -p ~/.config/foot ~/.config/niri
{ echo "[colors-dark]"; foot_colors; echo; echo "[colors-light]"; foot_colors; } > ~/.config/foot/theme.ini
# foot never reloads its config, so recolor open windows by writing OSC
# sequences to each one's pty (foot's children hold the slave end on stdin).
# The [100] on the background resets any leftover transparency to opaque.
printf -v osc '\033]10;#%s\033\\\033]11;[100]#%s\033\\\033]12;#%s\033\\\033]17;#%s\033\\\033]19;#%s\033\\' "$fg" "$bg" "$accent" "$fg" "$bg"
i=0
for c in $border $red $green $yellow $blue $accent $blue $fg $dim $red $green $yellow $blue $accent $blue $fg; do
	printf -v seq '\033]4;%d;#%s\033\\' "$i" "$c"; osc+=$seq; i=$((i + 1))
done
for fpid in $(pgrep -x foot); do
	for child in $(pgrep -P "$fpid"); do
		tty=$(readlink "/proc/$child/fd/0")
		case $tty in /dev/pts/*) printf '%s' "$osc" > "$tty" 2>/dev/null ;; esac
	done
done

# ---- helium (Chromium): theme extension rewritten on every change. Load
# ~/.local/share/helium-theme once via chrome://extensions -> Load unpacked,
# then hit its reload button (or restart) to pick up a new palette. ----
rgb() { printf '[%d,%d,%d]' "0x${1:0:2}" "0x${1:2:2}" "0x${1:4:2}"; }
hdir=~/.local/share/helium-theme
# Each part of an extension's version has to fit in 16 bits.
now=$(date +%s)
mkdir -p "$hdir"
cat > "$hdir/manifest.json" <<EOT
{
  "manifest_version": 3,
  "name": "Quickshell Theme",
  "version": "1.$((now / 65536)).$((now % 65536))",
  "theme": {
    "colors": {
      "frame": $(rgb "$bg"),
      "frame_inactive": $(rgb "$bg"),
      "frame_incognito": $(rgb "$bgAlt"),
      "frame_incognito_inactive": $(rgb "$bgAlt"),
      "toolbar": $(rgb "$bgAlt"),
      "toolbar_text": $(rgb "$fg"),
      "tab_text": $(rgb "$fg"),
      "tab_background_text": $(rgb "$dim"),
      "bookmark_text": $(rgb "$fg"),
      "button_background": $(rgb "$bgAlt"),
      "omnibox_background": $(rgb "$bg"),
      "omnibox_text": $(rgb "$fg"),
      "ntp_background": $(rgb "$bg"),
      "ntp_text": $(rgb "$fg"),
      "ntp_link": $(rgb "$accent"),
      "ntp_header": $(rgb "$bgAlt"),
      "background_tab": $(rgb "$bg"),
      "control_background": $(rgb "$bgAlt"),
      "toolbar_button_icon": $(rgb "$fg")
    },
    "properties": { "ntp_background_alignment": "center" }
  }
}
EOT

# ---- niri: window border and focus ring, in a file config.kdl includes.
# niri watches its config, includes too, so this applies straight away. ----
cat > ~/.config/niri/quickshell-colors.kdl <<EOT
// Written by quickshell's apply-theme.sh on every theme change.
layout {
    focus-ring {
        active-color "#$accent"
        inactive-color "#$border"
    }
    border {
        active-color "#$accent"
        inactive-color "#$border"
        urgent-color "#$red"
    }
}
EOT

# ---- neovim: palette for colors/quickshell.lua, then reload live instances ----
mkdir -p ~/.local/state/quickshell
cat > ~/.local/state/quickshell/palette.json <<EOT
{"bg":"#$bg","bgAlt":"#$bgAlt","border":"#$border","fg":"#$fg","dim":"#$dim","accent":"#$accent","green":"#$green","yellow":"#$yellow","red":"#$red","blue":"#$blue"}
EOT
for sock in "${XDG_RUNTIME_DIR:-/run/user/$UID}"/nvim.*.0; do
	[ -S "$sock" ] && nvim --server "$sock" --remote-send '<Cmd>colorscheme quickshell<CR>' >/dev/null 2>&1
done

# ---- helix: themes/quickshell.toml (config.toml sets theme = "quickshell"),
# then SIGUSR1 makes running instances reload their config and theme. ----
mkdir -p ~/.config/helix/themes
cat > ~/.config/helix/themes/quickshell.toml <<EOT
# Written by quickshell's apply-theme.sh on every theme change.
"ui.background" = {}
"ui.text" = "fg"
"ui.text.focus" = { fg = "fg", bg = "bgAlt" }
"ui.cursor" = { fg = "bg", bg = "dim" }
"ui.cursor.primary" = { fg = "bg", bg = "accent" }
"ui.cursor.match" = { fg = "yellow", modifiers = ["bold"] }
"ui.cursorline.primary" = { bg = "bgAlt" }
"ui.selection" = { bg = "border" }
"ui.linenr" = "dim"
"ui.linenr.selected" = "accent"
"ui.gutter" = {}
"ui.statusline" = { fg = "fg", bg = "bgAlt" }
"ui.statusline.inactive" = { fg = "dim", bg = "bgAlt" }
"ui.statusline.normal" = { fg = "bg", bg = "accent", modifiers = ["bold"] }
"ui.statusline.insert" = { fg = "bg", bg = "green", modifiers = ["bold"] }
"ui.statusline.select" = { fg = "bg", bg = "yellow", modifiers = ["bold"] }
"ui.popup" = { fg = "fg", bg = "bgAlt" }
"ui.window" = "border"
"ui.help" = { fg = "fg", bg = "bgAlt" }
"ui.menu" = { fg = "fg", bg = "bgAlt" }
"ui.menu.selected" = { fg = "bg", bg = "accent" }
"ui.bufferline" = { fg = "dim", bg = "bgAlt" }
"ui.bufferline.active" = { fg = "fg", bg = "bg", modifiers = ["bold"] }
"ui.virtual" = "border"
"ui.virtual.inlay-hint" = "dim"
"ui.virtual.ruler" = { bg = "bgAlt" }

"comment" = { fg = "dim", modifiers = ["italic"] }
"keyword" = "accent"
"keyword.control" = "red"
"function" = "blue"
"function.macro" = "red"
"type" = "yellow"
"constructor" = "yellow"
"constant" = "yellow"
"string" = "green"
"variable" = "fg"
"variable.builtin" = "red"
"variable.parameter" = "fg"
"variable.other.member" = "blue"
"attribute" = "yellow"
"operator" = "blue"
"punctuation" = "dim"
"namespace" = "accent"
"tag" = "red"
"label" = "accent"
"special" = "blue"

"markup.heading" = { fg = "accent", modifiers = ["bold"] }
"markup.bold" = { modifiers = ["bold"] }
"markup.italic" = { modifiers = ["italic"] }
"markup.link.url" = { fg = "blue", modifiers = ["underlined"] }
"markup.link.text" = "accent"
"markup.raw" = "green"
"markup.list" = "red"
"markup.quote" = "dim"

"diff.plus" = "green"
"diff.minus" = "red"
"diff.delta" = "yellow"

"error" = "red"
"warning" = "yellow"
"info" = "blue"
"hint" = "dim"
"diagnostic.error" = { underline = { color = "red", style = "curl" } }
"diagnostic.warning" = { underline = { color = "yellow", style = "curl" } }
"diagnostic.info" = { underline = { color = "blue", style = "curl" } }
"diagnostic.hint" = { underline = { color = "dim", style = "curl" } }

[palette]
bg = "#$bg"
bgAlt = "#$bgAlt"
border = "#$border"
fg = "#$fg"
dim = "#$dim"
accent = "#$accent"
green = "#$green"
yellow = "#$yellow"
red = "#$red"
blue = "#$blue"
EOT
pkill -USR1 -x '(\.)?hx(-wrapped)?' >/dev/null 2>&1
exit 0
