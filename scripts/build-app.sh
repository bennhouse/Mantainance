#!/bin/zsh
# Builds Maintenance with SwiftPM, assembles build/Maintenance.app, signs it and installs it
# in /Applications, next to Scene, TextHunter and ScreenControl.
# Use the installed copy, not build/Maintenance.app: that one is rebuilt in place, and macOS stops
# recognising a running app whose files changed underneath it (Full Disk Access then reads as off).
#   scripts/build-app.sh               build, sign, install, relaunch
#   NO_INSTALL=1 scripts/build-app.sh  only build/Maintenance.app
#   UNIVERSAL=1 ...                    Apple Silicon + Intel binary (for releases)
#
# Signing uses the local identity in signing/ (not in the repository; create it once with
# scripts/setup-signing.sh), so Full Disk Access and Finder Automation survive rebuilds.
# Without it the app is signed ad hoc and macOS asks for those permissions again after each build.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Maintenance"
ID="local.maintenance.Maintenance"

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    swift build -c release --triple arm64-apple-macosx15.0
    swift build -c release --triple x86_64-apple-macosx15.0
    mkdir -p build
    lipo -create -output "build/$NAME-bin" \
        ".build/arm64-apple-macosx/release/$NAME" \
        ".build/x86_64-apple-macosx/release/$NAME"
    BIN="build/$NAME-bin"
else
    swift build -c release
    BIN=".build/release/$NAME"
fi

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"

KC="$PWD/signing/maintenance.keychain-db"
if [[ "${ADHOC:-0}" != "1" && -f "$KC" ]] && security unlock-keychain -p maintenance "$KC" 2>/dev/null; then
    # codesign only finds identities in keychains on the search list: add ours for the duration.
    OLD=("${(@f)$(security list-keychains -d user | sed 's/^ *"//; s/"$//')}")
    security list-keychains -d user -s "${OLD[@]}" "$KC"
    codesign --force --keychain "$KC" --sign "Maintenance Local Signing" --identifier "$ID" "$APP" || STATUS=$?
    security list-keychains -d user -s "${OLD[@]}"
    [[ -z "${STATUS:-}" ]] || exit $STATUS
else
    echo "note: no local signing identity (scripts/setup-signing.sh); signing ad hoc." >&2
    codesign --force --sign - --identifier "$ID" "$APP"
fi
codesign --verify --strict "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated || true

if [[ "${NO_INSTALL:-0}" != "1" ]]; then
    osascript -e "tell application id \"$ID\" to quit" 2>/dev/null || true
    sleep 0.5
    DEST="/Applications/$NAME.app"
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched $DEST"
else
    echo "Built $PWD/$APP ($(lipo -archs "$APP/Contents/MacOS/$NAME"))"
fi
