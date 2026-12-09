#!/bin/bash
#
# Build, sign, notarize and package LyricBar for distribution outside the App Store,
# and write the Sparkle update feed (dist/appcast.xml) that goes up with the DMG.
#
#   Scripts/dist.sh [keychain-profile]      (default profile: lyricbar-notary)
#
# One-time setup. Storing the app-specific password in the keychain keeps it out
# of shell history:
#
#   xcrun notarytool store-credentials lyricbar-notary \
#     --apple-id <apple-id> --team-id TV42VPF482
#
# Apple requires all of the following for notarization, and every one of them is
# a step below rather than an assumption:
#
#   - a "Developer ID Application" certificate. NOT Apple Development and NOT
#     Apple Distribution; Apple's docs reject both by name.
#   - the Hardened Runtime (set in the target, verified here).
#   - a secure timestamp.
#   - no com.apple.security.get-task-allow entitlement.
#
# The update feed is signed with the Sparkle EdDSA key in the login keychain
# (Sparkle's generate_keys put it there). Only the public half is in the repo, in
# Support/Info.plist. macOS asks once to let generate_appcast read the key.
#
# The App Store and TestFlight are not alternatives for this app. App Sandbox is
# mandatory there, and the sandbox forbids "sending Apple Events to arbitrary
# apps" — which is precisely how LyricBar reads Spotify and Music.

set -euo pipefail

PROFILE="${1:-lyricbar-notary}"
TEAM_ID="TV42VPF482"
CERT="Developer ID Application"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist"
STAMP="$(date +%Y%m%d-%H%M%S)"
WORK="$OUT/$STAMP"
ARCHIVE="$WORK/LyricBar.xcarchive"
EXPORT="$WORK/export"
STAGE="$WORK/stage"
APP="$EXPORT/LyricBar.app"
PACKAGES="$OUT/SourcePackages"
SPARKLE_BIN="$PACKAGES/artifacts/sparkle/Sparkle/bin"
FEED="https://github.com/efeboy/lyricbar/releases/latest/download/appcast.xml"
UPDATES="$WORK/updates"

step() { printf '\n==> %s\n' "$1"; }

step "checking for a $CERT certificate"
# Capture once and match with a here-string. Piping into `grep -q` under
# `set -o pipefail` is a trap: grep exits on the first match, the writer takes
# SIGPIPE and returns 141, and the pipeline is reported as failed.
IDENTITIES="$(security find-identity -v -p codesigning)"
grep -q "$CERT" <<<"$IDENTITIES" \
  || { echo "no '$CERT' certificate in the keychain."; echo \
       "create one: Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application"; exit 1; }
grep "$CERT" <<<"$IDENTITIES"

# Sparkle offers an update only when the feed's build number (CFBundleVersion) is
# higher than the installed one; the version name is just for display. Checking
# both before the build saves a failed release after minutes of notarizing.
step "checking the version, build number and changelog"
SETTINGS="$(xcodebuild -project "$ROOT/LyricBar.xcodeproj" -scheme LyricBar -configuration Release -showBuildSettings)"
VERSION="$(awk '$1 == "MARKETING_VERSION" { print $3; exit }' <<<"$SETTINGS")"
BUILD="$(awk '$1 == "CURRENT_PROJECT_VERSION" { print $3; exit }' <<<"$SETTINGS")"
LIVE_BUILD="$(curl -fsSL "$FEED" 2>/dev/null | grep -o '<sparkle:version>[0-9]*' | grep -o '[0-9]*$' | sort -n | tail -1 || true)"
echo "version $VERSION, build $BUILD; live feed build: ${LIVE_BUILD:-none}"
if [[ -n "$LIVE_BUILD" && "$BUILD" -le "$LIVE_BUILD" ]]; then
  echo "FAIL: build $BUILD is not above the live feed's $LIVE_BUILD; raise CURRENT_PROJECT_VERSION"; exit 1
fi
NOTES="$(awk -v head="## $VERSION " 'index($0, head) == 1 { on = 1; next } on && /^## / { exit } on' "$ROOT/CHANGELOG.md")"
[[ -n "${NOTES//[[:space:]]/}" ]] \
  || { echo "FAIL: CHANGELOG.md has no entries under '## $VERSION — <date>'"; exit 1; }

mkdir -p "$WORK"

# Keep Spotlight out of the output tree. Every run leaves a LyricBar.app in
# export/ and another in stage/, and an indexed bundle is one Spotlight can
# offer the user in place of the real install — which is exactly how a fixed
# bug went on being reported for hours. `.metadata_never_index` is Apple's
# marker for "do not index this directory tree"; it only takes effect for
# content indexed after it exists, hence creating it before the archive.
touch "$OUT/.metadata_never_index"

# archive, NOT build. `xcodebuild build` signs with the development certificate,
# leaves get-task-allow in place, and emits a single-architecture binary despite
# ARCHS listing both. Only the archive/export workflow produces a distributable.
step "archiving (universal, Release)"
xcodebuild -project "$ROOT/LyricBar.xcodeproj" -scheme LyricBar -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
  -clonedSourcePackagesDirPath "$PACKAGES" archive

step "exporting with Developer ID"
cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$TEAM_ID</string>
    <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" -exportPath "$EXPORT"

step "verifying the exported app against Apple's notarization requirements"
SIG="$(codesign -dvvv "$APP" 2>&1)"
ENTS="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -p -)"
grep -q "Authority=$CERT" <<<"$SIG"  || { echo "FAIL: not signed with $CERT"; exit 1; }
grep -q "flags=.*runtime" <<<"$SIG"  || { echo "FAIL: Hardened Runtime is not enabled"; exit 1; }
grep -q "^Timestamp=" <<<"$SIG"      || { echo "FAIL: no secure timestamp"; exit 1; }
if grep -q '"com.apple.security.get-task-allow" => 1' <<<"$ENTS"; then
  echo "FAIL: get-task-allow is present, notarization would be rejected"; exit 1
fi
ARCHS="$(lipo -archs "$APP/Contents/MacOS/LyricBar")"
echo "signed, hardened, timestamped, no get-task-allow; architectures: $ARCHS"
case "$ARCHS" in *x86_64*arm64*|*arm64*x86_64*) ;; *) echo "WARNING: not universal ($ARCHS)";; esac
codesign --verify --deep --strict "$APP" || { echo "FAIL: a nested component (Sparkle's helpers) is not validly signed"; exit 1; }

# Notarize the app first and staple it, so the copy placed inside the disk image
# already carries its own ticket. A stapled app validates with no network.
step "notarizing the app"
ditto -c -k --keepParent "$APP" "$WORK/app-submit.zip"
xcrun notarytool submit "$WORK/app-submit.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"

step "building the disk image"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/LyricBar.app"
ln -s /Applications "$STAGE/Applications"
DMG="$OUT/LyricBar-$VERSION.dmg"
hdiutil create -volname "LyricBar" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --sign "$CERT: EFE YEKTA KAYA ($TEAM_ID)" --timestamp "$DMG"

# The disk image is notarized and stapled in its own right, so Gatekeeper clears
# it before the user ever mounts it.
step "notarizing the disk image"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

step "verifying the finished disk image as a downloader receives it"
xcrun stapler validate "$DMG"
spctl -a -vvv -t open --context context:primary-signature "$DMG"

# The feed points at the DMG on the vX.Y release and embeds this version's
# changelog section as the notes Sparkle shows. The feed's URL is the latest
# release's asset, so a release without appcast.xml silently stops updates.
step "writing the Sparkle update feed"
mkdir -p "$UPDATES"
cp "$DMG" "$UPDATES/"
printf '%s\n' "$NOTES" > "$UPDATES/LyricBar-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" --embed-release-notes \
  --download-url-prefix "https://github.com/efeboy/lyricbar/releases/download/v$VERSION/" "$UPDATES"
cp "$UPDATES/appcast.xml" "$OUT/appcast.xml"
grep -q "<sparkle:version>$BUILD</sparkle:version>" "$OUT/appcast.xml" \
  || { echo "FAIL: the feed does not list build $BUILD"; exit 1; }

printf '\nready to distribute: %s (%s) and %s\n' "$DMG" "$(du -h "$DMG" | cut -f1)" "$OUT/appcast.xml"
