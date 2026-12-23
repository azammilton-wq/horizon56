#!/usr/bin/env bash
# Renders pictures of the game in software, for a look without a phone.
#
#   tools/build/render_views.sh <output folder>
#
# Needs xvfb-run and Mesa. The speed says nothing about a phone, but the draw
# call and triangle counts it prints are real.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GODOT="${GODOT:-godot}"
[[ $# == 1 ]] || { echo "usage: $0 <output folder>" >&2; exit 1; }
mkdir -p "$1"
OUT="$(cd "$1" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/project"
tar -C "$REPO" --exclude=./.git --exclude=./.godot --exclude=./build -cf - . | tar -C "$WORK/project" -xf -
"$GODOT" --headless --path "$WORK/project" --import > "$WORK/import.log" 2>&1 || { cat "$WORK/import.log"; exit 1; }
XDG_DATA_HOME="$WORK/data" timeout -k 10 600 xvfb-run -a -s "-screen 0 1600x900x24" \
	"$GODOT" --path "$WORK/project" --rendering-driver opengl3 --audio-driver Dummy \
	--script res://tools/build/render_views.gd -- "$OUT"
