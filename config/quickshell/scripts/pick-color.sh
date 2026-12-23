#!/usr/bin/env sh
# Pick a colour off the screen and put its hex code on the clipboard.
hex=$(niri msg --json pick-color | jq -r '
	if . == null or .rgb == null then empty else
	.rgb | map(. * 255 | round | [(. / 16 | floor), . % 16]
		| map("0123456789abcdef"[.:. + 1]) | add) | "#" + add end')
# Escape was pressed.
[ -n "$hex" ] || exit 0
printf %s "$hex" | wl-copy
notify-send -a "Colour picker" "$hex" "Copied to the clipboard"
