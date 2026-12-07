#!/bin/zsh
# Fork release: ./scripts/fork-release.sh [--install]
# Tags <version>-<yyyymmdd>-<iteration> on the fork, builds the app (dev
# bundle id for its own settings and permissions, but presented as plain
# "Hop" — HOP_DEV_APP_NAME — release-optimized, ad hoc signed: this machine
# has no Developer ID, so the hardware service and network filter are not
# embedded), zips it as the release artifact, pushes the tag, and creates
# the GitHub release on the fork. --install also refreshes
# ~/Applications/Hop.app with the build (the first install keeps the
# previous app as Hop-upstream-backup.app).
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0
[[ "${1:-}" == "--install" ]] && INSTALL=1

BASE="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
DAY="$(date +%Y%m%d)"
LAST="$(git tag -l "${BASE}-${DAY}-*" | sed "s/.*-//" | sort -n | tail -1)"
ITER=$(( ${LAST:-0} + 1 ))
TAG="${BASE}-${DAY}-${ITER}"
echo "tag: $TAG"

git rev-parse --verify --quiet "refs/tags/$TAG" >/dev/null && { echo "tag $TAG exists"; exit 1; }

# Release-optimized dev build (~40s at -Osize per the spec's measurement),
# ad hoc signed, this machine only. Never --install here: the upstream install
# path guards /Applications and demands notarisation the fork cannot do.
HOP_DEV_APP_NAME=Hop HOP_RELEASE_BUILD=1 HOP_BUILD_OUTPUT=dist ./scripts/build-app.sh --dev

APP="dist/Hop.app"
[[ -d "$APP" ]] || { echo "❌ $APP not produced"; exit 1; }
ZIP="dist/Hop-${TAG}.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "artifact: $ZIP"

git tag -a "$TAG" -m "fork release $TAG"
git push origin "$TAG"

NOTES="dist/release-notes-${TAG}.md"
{
    echo "Fork build $TAG, ad hoc signed (no Developer ID on this machine): the hardware service and network filter are not embedded, and macOS permissions are per-bundle — the dev bundle id means they are granted separately from the upstream app."
    echo
    echo '```'
    git log --oneline upstream/main..HEAD -- 2>/dev/null | head -30 || git log --oneline -10
    echo '```'
} > "$NOTES"
gh release create "$TAG" --repo espetro/hop --title "Hop fork $TAG" --notes-file "$NOTES" "$ZIP" 2>&1 | grep -v '^hint' | head -2

if [[ $INSTALL == 1 ]]; then
    TARGET="$HOME/Applications/Hop.app"
    BACKUP="$HOME/Applications/Hop-upstream-backup.app"
    if [[ -d "$TARGET" && ! -d "$BACKUP" ]]; then
        mv "$TARGET" "$BACKUP"
        echo "previous install kept at $BACKUP"
    elif [[ -d "$TARGET" ]]; then
        rm -rf "$TARGET"
    fi
    cp -R "$APP" "$TARGET"
    echo "installed: $TARGET"
fi
