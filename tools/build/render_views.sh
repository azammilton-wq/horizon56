#!/usr/bin/env bash
# Renders pictures of the game in software, for a look without a phone.
#
#   tools/build/render_views.sh <output folder> [low|medium|high|ultra] [WxH]
#
# Saves every screen of the display and views along the line. ULTRA takes many
# minutes and only gets the views. Needs xvfb-run and Mesa.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GODOT="${GODOT:-godot}"
LEVELS=(low medium high ultra)
[[ $# -ge 1 && $# -le 3 ]] || { echo "usage: $0 <output folder> [low|medium|high|ultra] [WxH]" >&2; exit 1; }
LEVEL="${2:-medium}"
SIZE="${3:-2400x1080}"
NUMBER=-1
for i in "${!LEVELS[@]}"; do [[ "${LEVELS[$i]}" != "$LEVEL" ]] || NUMBER=$i; done
(( NUMBER >= 0 )) || { echo "unknown level '$LEVEL'" >&2; exit 2; }
METHOD=gl_compatibility
[[ "$LEVEL" != ultra ]] || METHOD=forward_plus

mkdir -p "$1"
OUT="$(cd "$1" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/project" "$WORK/data/godot/app_userdata/Metro Chalok"
tar -C "$REPO" --exclude=./.git --exclude=./.godot --exclude=./build -cf - . | tar -C "$WORK/project" -xf -
printf '[metro]\n\nlevel=%d\n\n[rendering]\n\nrenderer/rendering_method="%s"\n' "$NUMBER" "$METHOD" \
	> "$WORK/data/godot/app_userdata/Metro Chalok/graphics.cfg"
"$GODOT" --headless --path "$WORK/project" --import > "$WORK/import.log" 2>&1 || { cat "$WORK/import.log"; exit 1; }

draw() { # <script> <arguments...>
	XDG_DATA_HOME="$WORK/data" timeout -k 10 "${RENDER_TIMEOUT:-7200}" xvfb-run -a -s "-screen 0 2500x1200x24" \
		"$GODOT" --path "$WORK/project" --rendering-method "$METHOD" --audio-driver Dummy --resolution "$SIZE" \
		--script "res://tools/build/$1" -- "$OUT" "${@:2}"
}
[[ "$LEVEL" == ultra ]] || draw render_ui.gd
draw render_line.gd 200:0 200:1 450:0 1420:2 2620:1 3640:0 5300:1
