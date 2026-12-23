#!/usr/bin/env bash
# Draws the whole scene at every station and midway, in all three views, and
# fails when a view goes over the draw call or triangle limit in budget.gd.
#
#   tests/run_budget.sh [low|medium|high|ultra] [place ...]
#
# A place is a station name, or "before " and a station name for the midpoint.
# Needs xvfb-run and Mesa. ULTRA (the default) is drawn in software here, which
# takes many minutes, so this is not part of run_tests.sh.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-godot}"
LEVELS=(low medium high ultra)
LEVEL="${1:-ultra}"
shift || true
NUMBER=-1
for i in "${!LEVELS[@]}"; do [[ "${LEVELS[$i]}" != "$LEVEL" ]] || NUMBER=$i; done
(( NUMBER >= 0 )) || { echo "unknown level '$LEVEL'" >&2; exit 2; }
METHOD=gl_compatibility
[[ "$LEVEL" != ultra ]] || METHOD=forward_plus

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/project" "$WORK/data/godot/app_userdata/Metro Chalok"
tar -C "$REPO" --exclude=./.git --exclude=./.godot --exclude=./build -cf - . | tar -C "$WORK/project" -xf -
printf '[metro]\n\nlevel=%d\n\n[rendering]\n\nrenderer/rendering_method="%s"\n' "$NUMBER" "$METHOD" \
	> "$WORK/data/godot/app_userdata/Metro Chalok/graphics.cfg"
"$GODOT" --headless --path "$WORK/project" --import > "$WORK/import.log" 2>&1 || { cat "$WORK/import.log"; exit 1; }
XDG_DATA_HOME="$WORK/data" timeout -k 10 "${BUDGET_TIMEOUT:-7200}" xvfb-run -a -s "-screen 0 800x600x24" \
	"$GODOT" --path "$WORK/project" --rendering-method "$METHOD" --audio-driver Dummy --resolution 640x288 \
	--script res://tests/budget.gd -- "$@" | grep --line-buffered -E "^(PASS|WARN|FAIL|level|most|note)"
