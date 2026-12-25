#!/usr/bin/env bash
# Runs every test_*.gd in the project headless, up to 4 at a time.
#
#   tests/run_tests.sh [name filter]
#
# TEST_TIMEOUT sets the limit for one test in seconds (default 420: the loop tests drive for hours).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GODOT="${GODOT:-godot}"
export TEST_TIMEOUT="${TEST_TIMEOUT:-420}"
FILTER="${1:-}"
# Godot prints these and can still exit with code 0.
export BAD='SCRIPT ERROR|Parse Error|Failed to load script|handle_crash|Program crashed|^FAIL'

WORK="$(mktemp -d)"
export WORK
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/project" "$WORK/results"
tar -C "$REPO" --exclude=./.git --exclude=./.godot --exclude=./build -cf - . |
	tar -C "$WORK/project" -xf -

if ! timeout -k 10 600 "$GODOT" --headless --path "$WORK/project" --import > "$WORK/import.log" 2>&1 ||
	grep -qE "$BAD" "$WORK/import.log"; then
	grep -A2 -E "$BAD|ERROR" "$WORK/import.log" || tail -20 "$WORK/import.log"
	echo "FAILED: import"
	exit 1
fi

run_one() {
	local test="$1" id log started code why=""
	id="${test//\//_}"
	log="$WORK/results/$id.log"
	started=$SECONDS
	# A private data folder keeps saved files of parallel tests apart.
	XDG_DATA_HOME="$WORK/data/$id" timeout -k 10 "$TEST_TIMEOUT" \
		"$GODOT" --headless --path "$WORK/project" --script "res://$test" > "$log" 2>&1 < /dev/null
	code=$?
	if (( code == 124 || code == 137 )); then
		why="took longer than $TEST_TIMEOUT s"
	elif (( code != 0 )); then
		why="exit code $code"
	elif grep -qE "$BAD" "$log"; then
		why="error in output"
	elif ! grep -q PASS "$log"; then
		why="printed no PASS line"
	fi
	if [[ -n "$why" ]]; then
		touch "$WORK/results/$id.failed"
		printf -- '--- output of %s\n%s\nFAILED %s (%s)\n' "$test" "$(tail -60 "$log")" "$test" "$why"
	else
		printf 'ok     %s (%d checks, %d s)\n' "$test" "$(grep -c PASS "$log")" "$((SECONDS - started))"
	fi
}
export -f run_one

mapfile -t TESTS < <(cd "$WORK/project" && find . -name 'test_*.gd' -not -path './.godot/*' |
	sed 's|^\./||' | grep -F -- "$FILTER" | sort)
if (( ${#TESTS[@]} == 0 )); then
	echo "FAILED: no tests found"
	exit 1
fi
printf '%s\0' "${TESTS[@]}" | xargs -0 -P 4 -I{} bash -c 'run_one "$1"' _ {}

failed="$(find "$WORK/results" -name '*.failed' | wc -l)"
echo "$((${#TESTS[@]} - failed)) of ${#TESTS[@]} test files passed"
(( failed == 0 ))
