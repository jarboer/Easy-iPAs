#!/bin/bash

# Copies the IPA build schemes and their scripts from this project into
# another Xcode project and rewrites them for it:
#
#   Scripts/airdrop-ipa.sh, Scripts/vault-ipa.sh, Scripts/AirDrop.swift,
#   Scripts/copy-ipa-schemes.sh (this script), .env.example
#   <project>.xcodeproj/xcshareddata/xcschemes/
#       AirDrop to iPhone.xcscheme, Save IPA to Vault.xcscheme.
#   <app scheme>.xcscheme (only if the project doesn't share one already)
#
#
# It also adds .env to the destination project's .gitignore, and copies this
# project's .env there if it has none (it holds this Mac's vault folder).
# If it already has a .env, it says whether that sets the vault folder, and
# prints the lines to paste in if it doesn't.
#
# Usage:  Scripts/copy-ipa-schemes.sh [options] <destination project's folder>
#
#   --project <path>  the .xcodeproj to use, if the folder has more than one
#   --target <name>   the app target, if the project has more than one
#   --scheme <name>   the app's scheme (default: the target's name)
#   --dry-run         show what it would do, change nothing
#   --force           overwrite files the destination project already has
#
#
# It finds the project, its iOS app target, the target's ID and the app's
# name by itself, for both project.pbxproj and Xcode 27's project.xcproj.
# Nothing is committed for you, review the changes made with git in the destination project.

set -uo pipefail

die() { echo "❌ $*" >&2; exit 1; }
note() { echo "   $*"; }

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 && NF { exit }' "$0"; exit "${1:-0}"; }

# --- Options --------------------------------------------------------------

DEST_DIR="" OPT_PROJECT="" OPT_TARGET="" OPT_SCHEME="" DRY=0 FORCE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --project) OPT_PROJECT="${2:-}"; shift 2 ;;
        --target)  OPT_TARGET="${2:-}"; shift 2 ;;
        --scheme)  OPT_SCHEME="${2:-}"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --force)   FORCE=1; shift ;;
        -h|--help) usage 0 ;;
        -*) echo "Unknown option $1" >&2; usage 1 ;;
        *) [ -z "$DEST_DIR" ] || die "Give only one project folder."; DEST_DIR="$1"; shift ;;
    esac
done
[ -n "$DEST_DIR" ] || usage 1

# --- This project (the source) --------------------------------------------

SRC_REPO="$(cd "$(dirname "$0")/.." && pwd)"
setting() { # setting <file> <NAME>: reads NAME="value" from a script's settings block
    sed -n "s/^$2=\"\\([^\"]*\\)\".*/\\1/p" "$1" | head -1
}
SRC_PROJECT="$(setting "$SRC_REPO/Scripts/airdrop-ipa.sh" PROJECT)"
SRC_SCHEME="$(setting "$SRC_REPO/Scripts/airdrop-ipa.sh" SCHEME)"
[ -n "$SRC_PROJECT" ] && [ -n "$SRC_SCHEME" ] \
    || die "Couldn't read PROJECT and SCHEME from $SRC_REPO/Scripts/airdrop-ipa.sh."
SRC_SCHEMES="$SRC_REPO/$SRC_PROJECT/xcshareddata/xcschemes"
for f in "$SRC_REPO/Scripts/airdrop-ipa.sh" "$SRC_REPO/Scripts/vault-ipa.sh" \
         "$SRC_REPO/Scripts/AirDrop.swift" "$SRC_REPO/.env.example" \
         "$SRC_SCHEMES/AirDrop to iPhone.xcscheme" "$SRC_SCHEMES/Save IPA to Vault.xcscheme" \
         "$SRC_SCHEMES/$SRC_SCHEME.xcscheme"; do
    [ -f "$f" ] || die "This project is missing $f."
done

# --- The other project (the destination) ----------------------------------

[ -d "$DEST_DIR" ] || die "There's no folder at $DEST_DIR."
DEST_DIR="$(cd "$DEST_DIR" && pwd)"
DEST_REPO="$(git -C "$DEST_DIR" rev-parse --show-toplevel 2>/dev/null || echo "$DEST_DIR")"
[ "$DEST_REPO" != "$SRC_REPO" ] || die "That's this project. Point it at another one."

# Find the .xcodeproj, relative to the repo root.
if [ -n "$OPT_PROJECT" ]; then
    case "$OPT_PROJECT" in /*) P="$OPT_PROJECT" ;; *) P="$DEST_DIR/$OPT_PROJECT" ;; esac
    [ -d "$P" ] && [ "${P%.xcodeproj}" != "$P" ] || die "$OPT_PROJECT isn't an .xcodeproj."
    P="$(cd "$P" && pwd)"
    case "$P" in "$DEST_REPO"/*) ;; *) die "$OPT_PROJECT isn't inside $DEST_REPO." ;; esac
    PROJECT="${P#"$DEST_REPO"/}"
else
    FOUND="$(cd "$DEST_REPO" && find . -maxdepth 3 \
        \( -name .git -o -name build -o -name .build -o -name DerivedData -o -name Pods \
           -o -name Backups -o -name '*.xcodeproj' -o -name '*.xcworkspace' \) -prune \
        -name '*.xcodeproj' -print | sed 's|^\./||' | sort)"
    COUNT="$(printf '%s' "$FOUND" | grep -c . || true)"
    [ "$COUNT" -gt 0 ] || die "No .xcodeproj in $DEST_REPO (looked 3 folders deep). Use --project."
    [ "$COUNT" -eq 1 ] || die "Found $COUNT projects; pick one with --project:
$(echo "$FOUND" | sed 's/^/     /')"
    PROJECT="$FOUND"
fi
PROJ_PATH="$DEST_REPO/$PROJECT"
PROJ_FILE_NAME="$(basename "$PROJECT")"

# From the project's folder ($SRCROOT in a scheme) back up to the repo root.
PROJ_PARENT="$(dirname "$PROJECT")"
UP='$SRCROOT'
if [ "$PROJ_PARENT" != "." ]; then
    IFS='/' read -r -a PARTS <<< "$PROJ_PARENT"
    for _ in "${PARTS[@]}"; do UP="$UP/.."; done
fi

# Find the iOS app target and its product name.
echo "▶︎ Reading $PROJECT"
SETTINGS="$(mktemp -t ipa-schemes)"
trap 'rm -f "$SETTINGS"' EXIT
xcodebuild -showBuildSettings -json -alltargets -project "$PROJ_PATH" >"$SETTINGS" 2>/dev/null \
    || die "xcodebuild couldn't read $PROJECT. Does it open in Xcode?"
get() { plutil -extract "$1" raw -o - "$SETTINGS" 2>/dev/null; }

APPS=""   # lines of: target|product name|platforms
n=0
while T="$(get "$n.target")"; do
    if [ "$(get "$n.buildSettings.PRODUCT_TYPE")" = "com.apple.product-type.application" ] \
       && ! printf '%s\n' "$APPS" | grep -q "^$T|"; then
        APPS="$APPS$T|$(get "$n.buildSettings.PRODUCT_NAME")|$(get "$n.buildSettings.SUPPORTED_PLATFORMS")
"
    fi
    n=$((n + 1))
done
APPS="$(printf '%s' "$APPS" | grep . || true)"
[ -n "$APPS" ] || die "$PROJECT has no app target."

if [ -n "$OPT_TARGET" ]; then
    LINE="$(printf '%s\n' "$APPS" | grep "^$OPT_TARGET|" || true)"
    [ -n "$LINE" ] || die "$OPT_TARGET isn't an app target. App targets:
$(printf '%s\n' "$APPS" | cut -d'|' -f1 | sed 's/^/     /')"
else
    [ "$(printf '%s\n' "$APPS" | grep -c .)" -eq 1 ] || die "Several app targets; pick one with --target:
$(printf '%s\n' "$APPS" | cut -d'|' -f1 | sed 's/^/     /')"
    LINE="$APPS"
fi
TARGET="$(echo "$LINE" | cut -d'|' -f1)"
APP_NAME="$(echo "$LINE" | cut -d'|' -f2)"
case " $(echo "$LINE" | cut -d'|' -f3) " in
    *" iphoneos "*) ;;
    *) die "$TARGET doesn't build for iOS, so it can't make an .ipa." ;;
esac
SCHEME="${OPT_SCHEME:-$TARGET}"

# The target's ID, which schemes use to point at it.
if [ -f "$PROJ_PATH/project.xcproj" ]; then
    TARGET_ID="$(awk -v t="$TARGET" '
        /"targets": \[/ { inTargets = 1 }
        inTargets && index($0, "\"name\": \"" t "\",") { found = 1; next }
        found && /"name": / { found = 0 }
        found && /"id": "/ { s = $0; sub(/.*"id": "/, "", s); sub(/".*/, "", s); print s; exit }
    ' "$PROJ_PATH/project.xcproj")"
elif [ -f "$PROJ_PATH/project.pbxproj" ]; then
    TARGET_ID="$(awk -v t="$TARGET" '
        want && /isa = PBXNativeTarget;/ { print id; exit }
        { want = 0 }
        index($0, "/* " t " */ = {") { id = $1; want = 1 }
    ' "$PROJ_PATH/project.pbxproj")"
else
    die "$PROJECT has neither project.xcproj nor project.pbxproj."
fi
[ -n "$TARGET_ID" ] || die "Couldn't find the ID of target $TARGET in $PROJECT."

for v in "$PROJECT" "$SCHEME" "$APP_NAME"; do
    case "$v" in *'"'*|*'$'*|*'`'*|*'\'*) die "Names with \" \$ \` or \\ aren't supported: $v" ;; esac
done

echo "   Project:  $PROJECT"
echo "   Target:   $TARGET (ID $TARGET_ID)"
echo "   App:      $APP_NAME.app"
echo "   Scheme:   $SCHEME"
echo "   Schemes cd to $UP"

# --- Plan -----------------------------------------------------------------

DEST_SCHEMES="$PROJ_PATH/xcshareddata/xcschemes"
APP_SCHEME_FILE="$DEST_SCHEMES/$SCHEME.xcscheme"
MAKE_APP_SCHEME=1
if [ -f "$APP_SCHEME_FILE" ]; then
    MAKE_APP_SCHEME=0
    note "Keeping its own shared scheme \"$SCHEME\"."
fi

OUTPUTS=(
    "Scripts/airdrop-ipa.sh"
    "Scripts/vault-ipa.sh"
    "Scripts/AirDrop.swift"
    "Scripts/copy-ipa-schemes.sh"
    ".env.example"
    "$PROJECT/xcshareddata/xcschemes/AirDrop to iPhone.xcscheme"
    "$PROJECT/xcshareddata/xcschemes/Save IPA to Vault.xcscheme"
)
[ "$MAKE_APP_SCHEME" -eq 1 ] && OUTPUTS+=("$PROJECT/xcshareddata/xcschemes/$SCHEME.xcscheme")

EXISTING=()
for f in "${OUTPUTS[@]}"; do [ -e "$DEST_REPO/$f" ] && EXISTING+=("$f"); done
if [ "${#EXISTING[@]}" -gt 0 ] && [ "$FORCE" -eq 0 ] && [ "$DRY" -eq 0 ]; then
    die "$(basename "$DEST_REPO") already has these; rerun with --force to overwrite them:
$(printf '     %s\n' "${EXISTING[@]}")"
fi

echo "▶︎ Files for $(basename "$DEST_REPO")"
for f in "${OUTPUTS[@]}"; do
    if [ -e "$DEST_REPO/$f" ]; then note "overwrite  $f"; else note "add        $f"; fi
done

ENV_IGNORED=1
if git -C "$DEST_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$DEST_REPO" check-ignore -q .env || ENV_IGNORED=0
else
    grep -qxF .env "$DEST_REPO/.gitignore" 2>/dev/null || ENV_IGNORED=0
fi
[ "$ENV_IGNORED" -eq 0 ] && note "append     .env to .gitignore"
COPY_ENV=0
if [ -f "$SRC_REPO/.env" ] && [ ! -e "$DEST_REPO/.env" ]; then
    COPY_ENV=1; note "add        .env (copied from this project, not committed)"
elif [ -e "$DEST_REPO/.env" ]; then
    note "keep       .env (it already has one; see the note at the end)"
fi

# vault_value <file>: the VAULT_IPA_DIR value set in an env file, without quotes.
vault_value() {
    sed -n -E 's/^[[:space:]]*(export[[:space:]]+)?VAULT_IPA_DIR=(.*)$/\2/p' "$1" 2>/dev/null | tail -1 \
        | sed -E 's/[[:space:]]+#.*$//; s/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/'
}

# vault_lines <file>: the VAULT_IPA_DIR line and the comment lines just above it.
vault_lines() {
    awk '
        /^[[:space:]]*#/ { c = c $0 "\n"; next }
        /^[[:space:]]*(export[[:space:]]+)?VAULT_IPA_DIR=/ { printf "%s%s\n", c, $0; exit }
        { c = "" }
    ' "$1" 2>/dev/null
}

# The other project already has an .env file, so it wasn't replaced: display whether it already
# sets the vault folder, or give the lines to paste in if it doesn't.
env_note() {
    [ "$COPY_ENV" -eq 0 ] && [ -e "$DEST_REPO/.env" ] || return 0
    local have want lines
    have="$(vault_value "$DEST_REPO/.env")"
    want="$(vault_value "$SRC_REPO/.env")"
    echo
    if [ -n "$have" ]; then
        echo "ℹ️  $(basename "$DEST_REPO") already has a .env, and it sets the vault folder to:"
        echo "      $have"
        if [ -n "$want" ] && [ "$want" != "$have" ]; then
            echo "   This project uses a different one:"
            echo "      $want"
        fi
        echo "   Check it's where you want \"Save IPA to Vault\" to save:"
        echo "      $DEST_REPO/.env"
        return 0
    fi
    lines="$(vault_lines "$SRC_REPO/.env")"
    [ -n "$want" ] && [ -n "$lines" ] || lines="$(vault_lines "$SRC_REPO/.env.example")"
    echo "⚠️  $(basename "$DEST_REPO") already has an .env file, so it was left alone, but it doesn't"
    echo "   set the vault folder. \"Save IPA to Vault\" won't work until it includes \"DEST_REPO\"."
    echo "   Add these lines to $DEST_REPO/.env:"
    [ -n "$want" ] || echo "   (Change the path to your vault folder first.)"
    echo
    echo "------------------------------- copy below -------------------------------"
    printf '%s\n' "$lines"
    echo "------------------------------- copy above -------------------------------"
}

if [ "$DRY" -eq 1 ]; then echo "Dry run: nothing changed."; env_note; exit 0; fi

# --- Write ----------------------------------------------------------------

mkdir -p "$DEST_REPO/Scripts" "$DEST_SCHEMES" || die "Couldn't create the folders."

# Scripts: copy, then rewrite their settings block.
for s in airdrop-ipa.sh vault-ipa.sh; do
    out="$DEST_REPO/Scripts/$s"
    cp "$SRC_REPO/Scripts/$s" "$out" || die "Couldn't copy $s."
    NEW_PROJECT="$PROJECT" NEW_SCHEME="$SCHEME" NEW_APP="$APP_NAME" perl -pi -e '
        s/^PROJECT="[^"]*"/PROJECT="$ENV{NEW_PROJECT}"/;
        s/^SCHEME="[^"]*"/SCHEME="$ENV{NEW_SCHEME}"/;
        s/^APP_NAME="[^"]*"/APP_NAME="$ENV{NEW_APP}"/;
    ' "$out"
    [ "$(setting "$out" PROJECT)" = "$PROJECT" ] && [ "$(setting "$out" SCHEME)" = "$SCHEME" ] \
        && [ "$(setting "$out" APP_NAME)" = "$APP_NAME" ] \
        || die "Couldn't rewrite the settings in Scripts/$s."
    chmod +x "$out"
done
cp "$SRC_REPO/Scripts/AirDrop.swift" "$DEST_REPO/Scripts/" || die "Couldn't copy AirDrop.swift."
cp "$0" "$DEST_REPO/Scripts/copy-ipa-schemes.sh" && chmod +x "$DEST_REPO/Scripts/copy-ipa-schemes.sh" \
    || die "Couldn't copy copy-ipa-schemes.sh."
cp "$SRC_REPO/.env.example" "$DEST_REPO/.env.example" || die "Couldn't copy .env.example."

# Schemes: point every BuildableReference at the new target, and the
# post-build actions' "cd" at the new repo root.
xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
convert_scheme() { # convert_scheme <source file> <destination file>
    X_ID="$TARGET_ID" X_APP="$(xml "$APP_NAME.app")" X_TARGET="$(xml "$TARGET")" \
    X_CONTAINER="$(xml "container:$PROJ_FILE_NAME")" X_UP="$UP" perl -pe '
        s/BlueprintIdentifier = "[^"]*"/BlueprintIdentifier = "$ENV{X_ID}"/;
        s/BuildableName = "[^"]*"/BuildableName = "$ENV{X_APP}"/;
        s/BlueprintName = "[^"]*"/BlueprintName = "$ENV{X_TARGET}"/;
        s/ReferencedContainer = "[^"]*"/ReferencedContainer = "$ENV{X_CONTAINER}"/;
        s/cd &quot;\$SRCROOT[^&]*&quot;/cd &quot;$ENV{X_UP}&quot;/g;
    ' "$1" >"$2" || die "Couldn't write $2."
    xmllint --noout "$2" 2>/dev/null || die "$2 isn't valid XML after converting."
}
convert_scheme "$SRC_SCHEMES/AirDrop to iPhone.xcscheme" "$DEST_SCHEMES/AirDrop to iPhone.xcscheme"
convert_scheme "$SRC_SCHEMES/Save IPA to Vault.xcscheme" "$DEST_SCHEMES/Save IPA to Vault.xcscheme"
[ "$MAKE_APP_SCHEME" -eq 1 ] && convert_scheme "$SRC_SCHEMES/$SRC_SCHEME.xcscheme" "$APP_SCHEME_FILE"

# Keep .env file out of git.
if [ "$ENV_IGNORED" -eq 0 ]; then
    { [ -s "$DEST_REPO/.gitignore" ] && [ -n "$(tail -c1 "$DEST_REPO/.gitignore")" ] && echo
      printf '\n# Local settings (see .env.example)\n.env\n'; } >>"$DEST_REPO/.gitignore"
fi
[ "$COPY_ENV" -eq 1 ] && cp "$SRC_REPO/.env" "$DEST_REPO/.env"

# Check that Xcode sees the schemes.
LIST="$(xcodebuild -list -project "$PROJ_PATH" 2>/dev/null)"
for s in "AirDrop to iPhone" "Save IPA to Vault" "$SCHEME"; do
    printf '%s\n' "$LIST" | grep -qxF "        $s" || die "Xcode doesn't list the scheme \"$s\"."
done

echo "✅ Done. In $(basename "$DEST_REPO"), pick \"AirDrop to iPhone\" or \"Save IPA to Vault\" and build."
echo "   Nothing is committed; review with: git -C \"$DEST_REPO\" status"
env_note
