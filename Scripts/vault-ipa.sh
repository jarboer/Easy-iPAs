#!/bin/bash

# Builds an unsigned .ipa on this Mac and saves it to the vault (User's NAS) folder:
#   $VAULT_IPA_DIR/<app name>/<app name>-<branch>-<sha>-local.ipa
# VAULT_IPA_DIR is set in an .env file at the repo's root (make a copy .env.example to create your own).
# The <app name> folder is created if it isn't already there.
#
#
# In Xcode: choose the "Save IPA to Vault" scheme and press Build (⌘B), running (⌘R) also preforms the actions.
#
# The scheme runs this script after its build. Progress is shown as
# notifications, and Finder opens to the .ipa's folder once completed.
#
#
# From Terminal:  Scripts/vault-ipa.sh ["App Name"]   (defaults to APP_NAME below)
#
# It builds the same way as Scripts/airdrop-ipa.sh (Release, signing off), in
# its own build folder so it never touches Xcode's normal build.

set -uo pipefail

# This project's settings. Scripts/copy-ipa-schemes.sh rewrites these lines
# when it copies the scripts into another project.
PROJECT="Easy iPAs.xcodeproj"   # path from the repo root
SCHEME="Easy iPAs"
APP_NAME="Easy iPAs"            # the built .app's name, without ".app"

APP_NAME="${1:-$APP_NAME}"

REPO="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HOME/Library/Developer/Xcode/DerivedData/${APP_NAME// /_}-Vault"
LOG="$HOME/Library/Logs/${APP_NAME// /_}-Vault.log"

mkdir -p "$WORK" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

notify() {
    osascript -e "display notification \"$1\" with title \"$APP_NAME\"" >/dev/null 2>&1 || true
}

fail() {
    echo "❌ $1"
    notify "$1"
    osascript >/dev/null 2>&1 <<EOS
set answer to button returned of (display dialog "$1" & return & return & "The details are in the log." with title "$APP_NAME vault build" buttons {"Close", "Show Log"} default button "Show Log" with icon caution)
if answer is "Show Log" then do shell script "open -a Console " & quoted form of "$LOG"
EOS
    exit 1
}

cd "$REPO" || fail "Couldn't find the project folder."

# The vault folder comes from .env file.
ENV_FILE="$REPO/.env"
[ -f "$ENV_FILE" ] || fail "There's no .env file. Make a copy of .env.example as .env and then set VAULT_IPA_DIR."
# shellcheck source=/dev/null
. "$ENV_FILE" || fail "Couldn't read $ENV_FILE."
VAULT_IPA_DIR="${VAULT_IPA_DIR:-}"
[ -n "$VAULT_IPA_DIR" ] || fail "VAULT_IPA_DIR isn't set in .env."
DEST="$VAULT_IPA_DIR/$APP_NAME"

# Check the drive before spending a minute on the build.
case "$VAULT_IPA_DIR" in
    /Volumes/*)
        VOLUME="/Volumes/$(echo "${VAULT_IPA_DIR#/Volumes/}" | cut -d/ -f1)"
        DRIVE="$(basename "$VOLUME")"
        [ -d "$VOLUME" ] || fail "$DRIVE isn't plugged in, so there's nowhere to save the .ipa." ;;
    *)
        DRIVE="$(basename "$VAULT_IPA_DIR")" ;;
esac
mkdir -p "$DEST" || fail "Couldn't create the folder $DEST."

BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo local)"
SHA="$(git rev-parse --short=7 HEAD 2>/dev/null || echo 0000000)"
NAME="$APP_NAME-${BRANCH//\//-}-${SHA}-local"
IPA="$DEST/$NAME.ipa"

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

APP="$(ls -d "$WORK/DerivedData/Build/Products/Release-iphoneos/"*.app 2>/dev/null | head -1)"
[ -d "$APP" ] || fail "The build finished but the .app wasn't there."

echo "▶︎ Packaging $IPA"
rm -rf "$WORK/Payload"
mkdir -p "$WORK/Payload"
cp -R "$APP" "$WORK/Payload/" || fail "Couldn't copy the app into the .ipa."
rm -f "$IPA"
(cd "$WORK" && zip -qry "$IPA" Payload) || fail "Couldn't save the .ipa to $DEST."
rm -rf "$WORK/Payload"
ls -lh "$IPA"

echo "✅ Saved $IPA"
notify "Saved $NAME.ipa to $DRIVE"
open -R "$IPA"
