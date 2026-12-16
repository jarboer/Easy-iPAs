#!/bin/bash

# Builds an unsigned .ipa on this Mac, zips it, and opens the AirDrop
# window so the .zip can be sent to an iPhone's Files app (then installed via SideStore or LiveContainer).
#
#
# In Xcode: choose the "AirDrop to iPhone" scheme and press Build (⌘B), running (⌘R) also preforms the actions.
#
# The scheme runs this script after its build. Progress is shown as
# notifications, and the AirDrop window opens when the .ipa is ready.
#
#
# From Terminal:  Scripts/airdrop-ipa.sh               build + AirDrop
#                 Scripts/airdrop-ipa.sh --no-airdrop  build only, show the .zip in Finder
#
# It builds a Release app with signing off, in its own build folder, so it
# never touches Xcode's normal build or the project's signing settings.

set -uo pipefail

# This project's settings. Scripts/copy-ipa-schemes.sh rewrites these lines
# when it copies the scripts into another project.
PROJECT="Easy iPAs.xcodeproj"   # path from the repo root
SCHEME="Easy iPAs"
APP_NAME="Easy iPAs"            # the built .app's name, without ".app"

REPO="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HOME/Library/Developer/Xcode/DerivedData/${APP_NAME// /_}-AirDrop"
LOG="$HOME/Library/Logs/${APP_NAME// /_}-AirDrop.log"
AIRDROP=1
[ "${1:-}" = "--no-airdrop" ] && AIRDROP=0

mkdir -p "$WORK/ipa" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

notify() {
    osascript -e "display notification \"$1\" with title \"$APP_NAME\"" >/dev/null 2>&1 || true
}

fail() {
    echo "❌ $1"
    notify "$1"
    osascript >/dev/null 2>&1 <<EOF
set answer to button returned of (display dialog "$1" & return & return & "The details are in the log." with title "$APP_NAME AirDrop build" buttons {"Close", "Show Log"} default button "Show Log" with icon caution)
if answer is "Show Log" then do shell script "open -a Console " & quoted form of "$LOG"
EOF
    exit 1
}

cd "$REPO" || fail "Couldn't find the project folder."

BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo local)"
SHA="$(git rev-parse --short=7 HEAD 2>/dev/null || echo 0000000)"
NAME="$APP_NAME-${BRANCH//\//-}-${SHA}-local"
IPA="$WORK/ipa/$NAME.ipa"

echo "▶︎ Building $NAME with $(xcodebuild -version | head -1)"
notify "Building the iPhone app… (about a minute)"

xcodebuild build \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$WORK/DerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    || fail "The iPhone build failed."

APP="$WORK/DerivedData/Build/Products/Release-iphoneos/$APP_NAME.app"
[ -d "$APP" ] || fail "The build finished but $APP_NAME.app wasn't there."

echo "▶︎ Packaging $IPA"
rm -rf "$WORK/ipa/"*.ipa "$WORK/Payload"
mkdir -p "$WORK/Payload"
cp -R "$APP" "$WORK/Payload/" || fail "Couldn't copy the app into the .ipa."
(cd "$WORK" && zip -qry "$IPA" Payload) || fail "Couldn't zip the .ipa."
rm -rf "$WORK/Payload"

# AirDrop the .ipa inside a .zip. A plain .ipa file makes iOS try to install it (and fail, since it's unsigned);
# whereas a .zip file is saved to the Files app, ready for Sideloading.
ZIP="$WORK/ipa/$NAME.zip"
rm -f "$WORK/ipa/"*.zip
(cd "$WORK/ipa" && zip -qy "$ZIP" "$NAME.ipa") || fail "Couldn't zip the .ipa."
ls -lh "$WORK/ipa"

if [ "$AIRDROP" -eq 0 ]; then
    open -R "$ZIP"
    notify "Built $NAME.zip"
    exit 0
fi

# Compile the AirDrop helper once (and again whenever it changes).
HELPER="$WORK/airdrop-helper"
if [ ! -x "$HELPER" ] || [ "$REPO/Scripts/AirDrop.swift" -nt "$HELPER" ]; then
    echo "▶︎ Compiling the AirDrop helper"
    xcrun --sdk macosx swiftc -O "$REPO/Scripts/AirDrop.swift" -o "$HELPER" \
        || { open -R "$ZIP"; fail "Built the .zip, but couldn't open AirDrop. It's selected in Finder: right-click it, click Share -> AirDrop."; }
fi

echo "▶︎ Opening AirDrop"
"$HELPER" "$ZIP"
case $? in
    0) echo "✅ Sent"; notify "Sent $NAME.zip" ;;
    3) echo "AirDrop window closed without sending." ;;
    *) open -R "$ZIP"
       fail "Built the .zip, but AirDrop didn't open. It's selected in Finder: right-click it, click Share -> AirDrop." ;;
esac
