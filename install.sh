#!/bin/bash
# One-shot installer for the Hop fork.
# Downloads the latest fork release artifact from espetro/hop, verifies the
# signature, and installs to ~/Applications/Hop.app (or Hop Dev.app).
# Usage: ./install.sh [--dev] [--version <tag>] [--dry-run]
set -euo pipefail

REPO="espetro/hop"
INSTALL_DEV=0
VERSION=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dev) INSTALL_DEV=1; shift ;;
        --version) VERSION="${2:-}"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

if [[ $INSTALL_DEV -eq 1 ]]; then
    APP_NAME="Hop Dev"
    BUNDLE_ID="com.antonshakirov.minimo.dev"
else
    APP_NAME="Hop"
    BUNDLE_ID="com.antonshakirov.minimo"
fi

TARGET="$HOME/Applications/$APP_NAME.app"

# Fetch latest release from the fork. gh release list has no assets field;
# gh release view does, and accepts an explicit tag.
if [[ -z "$VERSION" ]]; then
    echo "Fetching latest release from $REPO..."
    TAG=$(gh release list --repo "$REPO" --limit 1 --json tagName --jq '.[0].tagName')
else
    TAG="$VERSION"
fi

RELEASE_JSON=$(gh release view "$TAG" --repo "$REPO" --json assets --jq '.')

# fork-release.sh uploads the dev bundle as Hop-<tag>.zip; a release cut from
# --prod would upload "Hop-<tag>.zip" too. Accept either Hop Dev-<tag>.zip
# (legacy) or Hop-<tag>.zip so the installer tracks whatever the last release
# shipped.
if [[ $INSTALL_DEV -eq 1 ]]; then
    ASSET_NAME="Hop Dev-${TAG}.zip"
    ASSET_URL=$(echo "$RELEASE_JSON" | jq -r ".assets[] | select(.name == \"$ASSET_NAME\") | .url")
    if [[ -z "$ASSET_URL" || "$ASSET_URL" == "null" ]]; then
        ASSET_NAME="Hop-${TAG}.zip"
        ASSET_URL=$(echo "$RELEASE_JSON" | jq -r ".assets[] | select(.name == \"$ASSET_NAME\") | .url")
    fi
else
    ASSET_NAME="Hop-${TAG}.zip"
    ASSET_URL=$(echo "$RELEASE_JSON" | jq -r ".assets[] | select(.name == \"$ASSET_NAME\") | .url")
fi

if [[ -z "$ASSET_URL" || "$ASSET_URL" == "null" ]]; then
    echo "❌ Asset $ASSET_NAME not found in release $TAG"
    exit 1
fi

echo "Downloading $ASSET_NAME from $TAG..."
if [[ $DRY_RUN -eq 1 ]]; then
    echo "dry-run: would download $ASSET_URL"
    echo "dry-run: would install to $TARGET"
    exit 0
fi

TMPDIR_WORK=$(mktemp -d)
trap 'rm -rf "$TMPDIR_WORK"' EXIT
ZIP="$TMPDIR_WORK/$ASSET_NAME"
curl -L -o "$ZIP" "$ASSET_URL"

# Verify SHA-256 when the release asset digest is available. gh exposes it as
# a digest field on the asset JSON; a missing field means an older release
# that pre-dates the digest API and falls through to codesign verification.
EXPECTED_SHA=$(echo "$RELEASE_JSON" | jq -r ".assets[] | select(.name == \"$ASSET_NAME\") | .digest // empty" | sed -n 's/^sha256://p')
if [[ -n "$EXPECTED_SHA" ]]; then
    ACTUAL_SHA=$(shasum -a 256 "$ZIP" | awk '{print $1}')
    if [[ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]]; then
        echo "❌ SHA-256 mismatch: expected $EXPECTED_SHA, got $ACTUAL_SHA"
        exit 1
    fi
    echo "SHA-256 verified"
fi

echo "Extracting..."
ditto -x -k "$ZIP" "$TMPDIR_WORK"

SRC_APP="$TMPDIR_WORK/$APP_NAME.app"
if [[ ! -d "$SRC_APP" ]]; then
    echo "❌ $APP_NAME.app not found in archive"
    exit 1
fi

# Verify the bundle id matches the requested flavor before installing, so a
# prod install never clobbers a dev bundle or vice versa.
SRC_BUNDLE_ID=$(plutil -extract CFBundleIdentifier raw "$SRC_APP/Contents/Info.plist" 2>/dev/null || echo "")
if [[ "$SRC_BUNDLE_ID" != "$BUNDLE_ID" ]]; then
    echo "❌ archive bundle id $SRC_BUNDLE_ID does not match $BUNDLE_ID"
    exit 1
fi

# Verify codesign. The fork builds ad hoc signed, so this catches corruption
# and tampering rather than Gatekeeper trust.
codesign --verify --deep --strict "$SRC_APP" || { echo "❌ Code signature verification failed"; exit 1; }

# Backup existing
if [[ -d "$TARGET" ]]; then
    BACKUP="$HOME/Applications/$APP_NAME-backup-$(date +%Y%m%d-%H%M%S).app"
    echo "Backing up existing $TARGET to $BACKUP"
    mv "$TARGET" "$BACKUP"
fi

# Install
mkdir -p "$HOME/Applications"
cp -R "$SRC_APP" "$TARGET"
echo "✅ Installed $APP_NAME.app to $TARGET"

# Register dev removal handler if dev build. Mirrors the --install-agent step
# that scripts/build-app.sh runs after a local install.
if [[ $INSTALL_DEV -eq 1 ]]; then
    "$TARGET/Contents/MacOS/hopctl" tool install --path "$TARGET" --sha256 "" 2>/dev/null || true
fi

# Launch
open "$TARGET"
