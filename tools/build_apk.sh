#!/usr/bin/env bash
# Builds and checks a signed release APK.
#
#   tools/build_apk.sh <version code> [version name]
#
# Needs METRO_KEYSTORE, METRO_KEY_ALIAS and METRO_KEYSTORE_PASSWORD in the
# environment. The version name defaults to config/version in project.godot.
# ANDROID_HOME, JAVA_HOME and GODOT can point at other installs.
set -euo pipefail

die() { echo "BUILD FAILED: $*" >&2; exit 1; }

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-godot}"
SDK="${ANDROID_HOME:-/opt/android}"
JAVA_HOME="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")}"
export JAVA_HOME

VERSION_CODE="${1:-}"
[[ "$VERSION_CODE" =~ ^[1-9][0-9]*$ ]] || die "usage: tools/build_apk.sh <version code> [version name]"
VERSION_NAME="${2:-$(sed -n 's/^config\/version="\(.*\)"$/\1/p' "$REPO/project.godot")}"
[[ "$VERSION_NAME" =~ ^[0-9A-Za-z._-]+$ ]] || die "bad version name '$VERSION_NAME'"
for name in METRO_KEYSTORE METRO_KEY_ALIAS METRO_KEYSTORE_PASSWORD; do
	[[ -n "${!name:-}" ]] || die "$name is not set"
done
[[ -f "$METRO_KEYSTORE" ]] || die "keystore not found: $METRO_KEYSTORE"
BUILD_TOOLS="$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)"
[[ -x "$BUILD_TOOLS/apksigner" && -x "$BUILD_TOOLS/aapt2" ]] || die "no Android build tools in $SDK"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PROJECT="$WORK/project"
OUT="$REPO/build/MetroChalok-$VERSION_NAME.apk"

mkdir "$PROJECT"
tar -C "$REPO" --exclude=./.git --exclude=./.godot --exclude=./build --exclude=./tests \
	--exclude=./tools --exclude=./docs --exclude='test_*' -cf - . | tar -C "$PROJECT" -xf -
sed -i -e "s/^version\/code=.*/version\/code=$VERSION_CODE/" \
	-e "s/^version\/name=.*/version\/name=\"$VERSION_NAME\"/" "$PROJECT/export_presets.cfg"
sed -i -e "s/^config\/version=.*/config\/version=\"$VERSION_NAME\"/" "$PROJECT/project.godot"

# Godot reads the SDK and Java paths from its editor settings only, so it gets
# a private settings folder and the user's own settings stay untouched.
export XDG_CONFIG_HOME="$WORK/config"
mkdir -p "$XDG_CONFIG_HOME/godot"
cat > "$XDG_CONFIG_HOME/godot/editor_settings-4.8.tres" <<EOF
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "$JAVA_HOME"
export/android/android_sdk_path = "$SDK"
EOF

export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$METRO_KEYSTORE"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$METRO_KEY_ALIAS"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$METRO_KEYSTORE_PASSWORD"

run_godot() { # <log> <arguments...>
	local log="$1"
	shift
	if ! timeout -k 10 600 "$GODOT" "$@" > "$log" 2>&1 ||
		grep -vE '^ERROR: [0-9]+ resources still in use at exit' "$log" |
			grep -qE 'SCRIPT ERROR|Parse Error|^ERROR:'; then
		tail -40 "$log" >&2
		return 1
	fi
}

echo "Importing"
run_godot "$WORK/import.log" --headless --path "$PROJECT" --import || die "import"
echo "Exporting"
APK="$WORK/game.apk"
run_godot "$WORK/export.log" --headless --path "$PROJECT" --export-release Android "$APK" || die "export"
[[ -s "$APK" ]] || die "Godot made no APK"

echo "Checking"
"$BUILD_TOOLS/apksigner" verify --print-certs "$APK" > "$WORK/certs.txt" 2>"$WORK/certs.err" ||
	{ cat "$WORK/certs.err" >&2; die "signature"; }
apk_sha="$(sed -n 's/^.*certificate SHA-256 digest: //p' "$WORK/certs.txt" | head -1)"
key_sha="$(METRO_PW="$METRO_KEYSTORE_PASSWORD" "$JAVA_HOME/bin/keytool" -exportcert \
	-keystore "$METRO_KEYSTORE" -alias "$METRO_KEY_ALIAS" -storepass:env METRO_PW 2>/dev/null |
	sha256sum | cut -d' ' -f1)"
[[ -n "$apk_sha" && "$apk_sha" == "$key_sha" ]] || die "signed with the wrong key ($apk_sha)"

"$BUILD_TOOLS/aapt2" dump badging "$APK" > "$WORK/badging.txt"
expect() { # <what> <wanted> <found>
	[[ "$2" == "$3" ]] || die "$1 is '$3', expected '$2'"
}
field() { sed -n "s/^package:.* $1='\([^']*\)'.*/\1/p" "$WORK/badging.txt"; }
min_sdk="$(sed -nE "s/^(sdkVersion|minSdkVersion):'([0-9]+)'/\2/p" "$WORK/badging.txt")"
target_sdk="$(sed -n "s/^targetSdkVersion:'\([0-9]*\)'/\1/p" "$WORK/badging.txt")"
expect "package" "com.metrochalok.game" "$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" "$WORK/badging.txt")"
expect "version code" "$VERSION_CODE" "$(field versionCode)"
expect "version name" "$VERSION_NAME" "$(field versionName)"
expect "minimum SDK" "24" "$min_sdk"
expect "target SDK" "36" "$target_sdk"
expect "ABIs" "arm64-v8a armeabi-v7a" \
	"$(sed -n 's/^native-code: //p' "$WORK/badging.txt" | tr -d "'" | xargs -n1 | sort | xargs)"
expect "permissions" "android.permission.VIBRATE" "$(sed -n "s/^uses-permission[^:]*: name='\([^']*\)'.*/\1/p" "$WORK/badging.txt" | xargs)"
if grep -q '^application-debuggable' "$WORK/badging.txt"; then die "APK is debuggable"; fi

unzip -Z1 "$APK" > "$WORK/files.txt"
for file in data/route.json data/city.bin ui/art/controls.json; do
	grep -qx "assets/$file" "$WORK/files.txt" || die "$file is missing"
done
grep -q '/CREDITS.txt$' "$WORK/files.txt" || die "the credits are missing"
if grep -E '^assets/(tests|tools|docs|build)/|/test_[^/]*$|\.keystore$' "$WORK/files.txt"; then
	die "files above must not be in the APK"
fi
size="$(stat -c %s "$APK")"
max_mb="${MAX_APK_MB:-400}"
(( size > 10000000 && size <= max_mb * 1048576 )) || die "size is $size bytes, limit is $max_mb MB"

# The packed game, run from the files inside the APK, must start without errors.
# It gets time to load fully. Sounds that still play when it closes are reported as
# resources in use, now and then. That one message is not a fault of the game.
mkdir "$WORK/packed"
unzip -q "$APK" 'assets/*' -d "$WORK/packed"
XDG_DATA_HOME="$WORK/data" run_godot "$WORK/packed.log" --headless \
	--path "$WORK/packed/assets" --quit-after 600 || die "packed game does not start"

mkdir -p "$REPO/build"
mv "$APK" "$OUT"
echo "OK $OUT"
echo "   version $VERSION_NAME ($VERSION_CODE), $((size / 1048576)) MB, SDK $min_sdk to $target_sdk, arm64-v8a armeabi-v7a, permission VIBRATE only"
