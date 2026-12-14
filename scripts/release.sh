#!/bin/bash
# Builds Clever Calendar, packages it as a DMG, and publishes a GitHub release that the app's
# Sparkle updater picks up.
#
# Usage: scripts/release.sh <version> [--no-publish]
#   e.g. scripts/release.sh 0.2.0
#
# --no-publish builds and signs everything into build/release/ but doesn't tag or upload.
#
# Optional environment (without these the app is signed with your Apple Development
# certificate: fine for you, but other Macs will show a Gatekeeper warning):
#   DEVELOPER_ID_IDENTITY  e.g. "Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE         a `xcrun notarytool store-credentials` keychain profile name
#
# Instead of exporting those, put them in scripts/release.local.env (gitignored); see
# scripts/release.env.example.
#
# One-time setup: the Sparkle EdDSA signing key must be in your login keychain under the
# account "clevercalendar" (generate_keys --account clevercalendar). Its public half is
# SUPublicEDKey in project.yml. Losing the private key means existing installs can't update.
set -euo pipefail

VERSION="${1:-}"
PUBLISH=1
[[ "${2:-}" == "--no-publish" ]] && PUBLISH=0
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 <major.minor.patch> [--no-publish]" >&2; exit 64
fi

REPO="tsouthen/clever-calendar-swift"
TAG="v$VERSION"
APP_NAME="Clever Calendar"
SPARKLE_ACCOUNT="clevercalendar"

cd "$(dirname "$0")/.."
ROOT="$PWD"
# shellcheck disable=SC1091
[[ -f scripts/release.local.env ]] && source scripts/release.local.env
OUT="$ROOT/build/release"
DERIVED="$ROOT/build/DerivedData"
DMG="$OUT/CleverCalendar-$VERSION.dmg"

if (( PUBLISH )); then
  [[ -z "$(git status --porcelain)" ]] || { echo "Working tree isn't clean; commit or stash first." >&2; exit 1; }
  git fetch -q origin
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || { echo "HEAD isn't origin/main; push first (releases are tagged from main)." >&2; exit 1; }
  gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 && { echo "Release $TAG already exists." >&2; exit 1; }
fi

# Sparkle needs every release to have a larger build number than the last.
BUILD="$(date +%Y%m%d%H%M)"
IDENTITY="${DEVELOPER_ID_IDENTITY:-Apple Development}"

rm -rf "$OUT"; mkdir -p "$OUT"
xcodegen generate >/dev/null

echo "==> Archiving $VERSION ($BUILD) signed as: $IDENTITY"
xcodebuild archive \
  -project CleverCalendar.xcodeproj -scheme CleverCalendar -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$OUT/CleverCalendar.xcarchive" -derivedDataPath "$DERIVED" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  CODE_SIGN_IDENTITY="$IDENTITY" OTHER_CODE_SIGN_FLAGS="--timestamp" \
  -quiet

APP="$OUT/CleverCalendar.xcarchive/Products/Applications/$APP_NAME.app"

# Sparkle's nested helpers ship ad-hoc signed and Xcode doesn't re-sign everything inside the
# framework. Sign inside-out with our identity (required for notarization), then the app.
# Downloader.xpc is unnecessary because the app has the network-client entitlement.
SPK="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
rm -rf "$SPK/XPCServices/Downloader.xpc"
for item in "$SPK/XPCServices/Installer.xpc" "$SPK/Autoupdate" "$SPK/Updater.app" "$APP/Contents/Frameworks/Sparkle.framework"; do
  codesign --force --sign "$IDENTITY" --timestamp --options runtime "$item"
done
codesign --force --sign "$IDENTITY" --timestamp --options runtime --preserve-metadata=entitlements "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Building DMG"
STAGE="$OUT/dmg"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"

if [[ -n "${DEVELOPER_ID_IDENTITY:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
  echo "==> Notarizing (this takes a few minutes)"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
else
  echo "WARNING: not notarized. Other Macs will warn on first launch (right-click > Open)." >&2
fi

echo "==> Signing for Sparkle and writing appcast"
SPARKLE_BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"
SIGNATURE="$("$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" "$DMG")"   # sparkle:edSignature="…" length="…"
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$APP_NAME</title>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases/tag/$TAG</sparkle:fullReleaseNotesLink>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/$(basename "$DMG")" type="application/octet-stream" $SIGNATURE />
    </item>
  </channel>
</rss>
XML

if (( PUBLISH )); then
  # Record the version in project.yml so Xcode builds match, then tag that commit. Done after
  # the build succeeds so a failed build leaves nothing behind.
  if ! grep -q "MARKETING_VERSION: \"$VERSION\"" project.yml; then
    sed -i '' -E "s/(MARKETING_VERSION: )\"[^\"]*\"/\1\"$VERSION\"/" project.yml
    git commit -q -am "Release $VERSION"
    git push -q origin HEAD:main
  fi
  echo "==> Publishing $TAG"
  gh release create "$TAG" "$DMG" "$OUT/appcast.xml" --repo "$REPO" --target main \
    --title "$APP_NAME $VERSION" --generate-notes
  echo "Released: https://github.com/$REPO/releases/tag/$TAG"
else
  echo "Built (not published): $DMG"
fi
