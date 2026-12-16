#!/bin/sh
# Builds a release, checks it the way a user would get it, and creates it on GitHub as a
# draft. Nothing is public until you click Publish on the draft.
#   Tools/release.sh            from main, in sync with GitHub
#   Tools/release.sh --dry-run  all checks and the zip, but no GitHub release (any branch)
# The version comes from MARKETING_VERSION, so the tag, the zip name and the app always agree.
# shortcut: not notarized, so users still see the Gatekeeper prompt; fixing that needs a paid
# Apple Developer account and a notarytool step here.
set -eu
cd "$(dirname "$0")/.."

DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

fail() { echo "✗ $*" >&2; exit 1; }
ok() { echo "✓ $*"; }

# 1. Version, from the project
VERSIONS=$(grep -o 'MARKETING_VERSION = [^;]*' MawaqitPrayerTime.xcodeproj/project.pbxproj | sed 's/.*= //' | sort -u)
[ "$(printf '%s\n' "$VERSIONS" | wc -l | tr -d ' ')" = 1 ] ||
    fail "Debug and Release have different MARKETING_VERSIONs: $(echo $VERSIONS)"
VERSION=$VERSIONS
TAG="v$VERSION"

# 2. Release exactly what is on GitHub's main
[ -z "$(git status --porcelain)" ] || fail "There are uncommitted changes. Commit or stash them first."
if [ "$DRY_RUN" = 0 ]; then
    BRANCH=$(git rev-parse --abbrev-ref HEAD)
    [ "$BRANCH" = main ] || fail "Releases are made from main (you're on $BRANCH)."
    git fetch -q origin main
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
        fail "Your main differs from GitHub's. Pull or push first."
fi

# 3. The version must be new, or installed copies would offer an "update" to the same version
LATEST=$(gh release view --json tagName --jq .tagName 2>/dev/null || echo v0)
python3 -I - "$VERSION" "$LATEST" <<'PY' || fail "Version $VERSION isn't newer than the published $LATEST. Raise MARKETING_VERSION."
import sys
def numbers(v):
    return [int(part) for part in v.lstrip("v").split(".")]
new, old = numbers(sys.argv[1]), numbers(sys.argv[2])
size = max(len(new), len(old))
sys.exit(0 if new + [0] * (size - len(new)) > old + [0] * (size - len(old)) else 1)
PY
if gh release view "$TAG" >/dev/null 2>&1; then
    fail "A release $TAG already exists (it may be a draft)."
fi
ok "Version $VERSION (latest published: $LATEST)"

# 4. Tests, and Mawaqit's live pages
Tools/test.sh >/dev/null 2>&1 || fail "Unit tests failed. Run Tools/test.sh to see why."
ok "Unit tests pass"
Tools/check-live.sh >/dev/null || fail "Mawaqit's live pages can't be read. Run Tools/check-live.sh to see why."
ok "Mawaqit's live pages are readable"

# 5. Build and check the app
BUILD_OUTPUT=$(Tools/build.sh Release) || fail "The Release build failed. Run Tools/build.sh to see why."
APP=$(printf '%s\n' "$BUILD_OUTPUT" | tail -n 1)
BUILT=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)
[ "$BUILT" = "$VERSION" ] || fail "The built app says version $BUILT, expected $VERSION."
ARCHS=$(lipo -archs "$APP/Contents/MacOS/MawaqitPrayerTime")
case " $ARCHS " in
    *" arm64 "*) case " $ARCHS " in *" x86_64 "*) ;; *) fail "The app only runs on $ARCHS, but the README promises Intel too." ;; esac ;;
    *) fail "The app only runs on $ARCHS, but the README promises Apple Silicon too." ;;
esac
codesign --verify --deep --strict "$APP" || fail "The built app's signature is invalid."
ok "Built $VERSION for $ARCHS"

# 6. Zip it, then unzip and check it again, as a user would get it
OUT="$HOME/Library/Caches/MawaqitPrayerTime/release"
ZIP="$OUT/MawaqitPrayerTime-$VERSION.zip"
rm -rf "$OUT"
mkdir -p "$OUT/unzipped"
ditto -c -k --keepParent "$APP" "$ZIP"  # ditto keeps the signature intact; zip -r can break it
ditto -x -k "$ZIP" "$OUT/unzipped"
codesign --verify --deep --strict "$OUT/unzipped/MawaqitPrayerTime.app" ||
    fail "The app inside the zip fails its signature check."
ok "Zip checked: $ZIP"

# 7. Draft release
if [ "$DRY_RUN" = 1 ]; then
    ok "Dry run: no GitHub release created."
    exit 0
fi
gh release create "$TAG" "$ZIP" --draft --target main --title "Mawaqit Prayer Time $VERSION" --generate-notes
ok "Draft $TAG created. Review its notes on GitHub, then click Publish. Installed copies offer it within a day."
