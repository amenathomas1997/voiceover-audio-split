#!/bin/zsh
# Builds an installer for the VoiceOver Audio Split app: build/VoiceOver Audio Split.pkg
# It puts the app in the Applications folder (macOS asks for an administrator
# password, as for any app installed there), removes the older script version
# if it's installed, and opens the app.
#
#   ./build.sh            build the installer
#   ./build.sh install    build it and install it on this Mac
#   NOTARY_PROFILE=VoiceOverAudioSplit ./build.sh publish
#                         build, notarize and publish it as a GitHub release, which the
#                         app's Check for Updates finds (needs the gh command, signed in)
#
# Needs Xcode. Signing:
#   * With "Developer ID Application" and "Developer ID Installer" certificates in
#     your keychain (Xcode > Settings > Accounts > Manage Certificates), they're used
#     automatically, and the installer opens on any Mac.
#   * Without them, the app gets a local signature: the installer works on the Mac
#     that built it, but other Macs block it.
#   * To notarize as well, save your notary details once with
#       xcrun notarytool store-credentials VoiceOverAudioSplit
#     and build with NOTARY_PROFILE=VoiceOverAudioSplit ./build.sh
# Or choose identities yourself with DEVELOPER_ID_APP and DEVELOPER_ID_INSTALLER.
set -euo pipefail
cd "${0:A:h}"

if [[ $EUID -eq 0 ]]; then
  echo "Run ./build.sh without sudo. It asks for your password itself when installing." >&2
  echo "(Built with sudo, files belong to the administrator account and can't be rebuilt.)" >&2
  exit 1
fi
BUILD="${BUILD_DIR:-build}"
mkdir -p "$BUILD"
if [[ ! -w "$BUILD" ]]; then
  echo "The $BUILD folder belongs to another account, probably from running with sudo." >&2
  echo "Remove it once with: sudo rm -rf \"$PWD/$BUILD\"" >&2
  exit 1
fi

# A locked screen closes the keychain: signing stalls for minutes and notarizing fails
# ("No Keychain password item found"). So a release is not started on a locked Mac.
if [[ -n "${NOTARY_PROFILE:-}" || "${1:-}" == "publish" ]]; then
  if [[ "$(ioreg -n Root -d1 2>/dev/null || true)" == *'"CGSSessionScreenIsLocked"=Yes'* ]]; then
    echo "The Mac's screen is locked, so the keychain with the signing and notary details is closed." >&2
    echo "Unlock the Mac, keep it open and unlocked, and run this again." >&2
    exit 1
  fi
fi

# What is published is what was committed: an edit left in the folder would be built, signed
# and offered to everyone, with the release's tag on a commit that doesn't have it.
if [[ "${1:-}" == "publish" ]]; then
  UNCOMMITTED="$(git status --porcelain --untracked-files=no; git status --porcelain -- App Installer)"
  if [[ -n "$UNCOMMITTED" ]]; then
    echo "These changes are not committed, so nothing was built:" >&2
    echo "$UNCOMMITTED" | sort -u >&2
    exit 1
  fi
  # (Not through a pipe into "grep -q", which stops reading at the first line: with pipefail
  # that counted as a failure, and long notes as none.)
  NOTES="$(awk '/^## Next/{on=1; next} /^## /{on=0} on' CHANGELOG.md)"
  if ! grep -q '[^[:space:]]' <<< "$NOTES"; then
    echo "CHANGELOG.md has no notes under \"## Next\", so the release would go out without any." >&2
    exit 1
  fi
fi

APP_NAME="VoiceOver Audio Split"
PROJECT="App/VoiceOverAudioSplit.xcodeproj"
ENTITLEMENTS="App/Resources/VoiceOverAudioSplit.entitlements"
PAYLOAD="$BUILD/app-payload"
PKG="$BUILD/$APP_NAME.pkg"

identity() {
  security find-identity -v -p "${2:-codesigning}" 2>/dev/null | sed -n "s/.*\"\\($1: .*\\)\"/\\1/p" | head -1
}
APP_ID="${DEVELOPER_ID_APP:-$(identity "Developer ID Application")}"
INSTALLER_ID="${DEVELOPER_ID_INSTALLER:-$(identity "Developer ID Installer" basic)}"

# xcodebuild needs Xcode itself; the Command Line Tools alone aren't enough.
if ! XCODE_ERROR=$(xcodebuild -version 2>&1 >/dev/null); then
  if [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
    echo "This needs Xcode, and your Mac is set to use the Command Line Tools instead." >&2
    XCODE_APP=$(find /Applications "$HOME/Applications" -maxdepth 1 -name 'Xcode*.app' 2>/dev/null | head -1)
    if [[ -n "$XCODE_APP" ]]; then
      echo "Switch to Xcode once with:  sudo xcode-select -s \"$XCODE_APP/Contents/Developer\"" >&2
    else
      echo "Install Xcode from the App Store, open it once, then run this again." >&2
    fi
  else
    echo "Xcode isn't ready to build:" >&2
    echo "$XCODE_ERROR" >&2
    echo "If it mentions the license, run:  sudo xcodebuild -license accept" >&2
    echo "If Xcode was just installed or updated, run:  xcodebuild -runFirstLaunch" >&2
  fi
  exit 1
fi

rm -rf "$PAYLOAD" "$BUILD/app-component.pkg" "$BUILD/app-distribution.xml" "$PKG"
mkdir -p "$PAYLOAD/Applications"

echo "Building $APP_NAME…"
xcodebuild -project "$PROJECT" -scheme VoiceOverAudioSplit -configuration Release \
  -derivedDataPath "$BUILD/app" -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) DIRECT_DOWNLOAD' build -quiet
cp -R "$BUILD/app/Build/Products/Release/$APP_NAME.app" "$PAYLOAD/Applications/"
APP="$PAYLOAD/Applications/$APP_NAME.app"
# Finder information and other extended attributes (common in Documents or iCloud
# folders) make codesign fail with "resource fork, Finder information, or similar detritus".
xattr -cr "$APP"
# For example 1.0.202610231930: the version, then the build number, so each build counts as newer.
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist").$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")"

if [[ -n "$APP_ID" ]]; then
  echo "Signing with $APP_ID"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$APP_ID" "$APP"
else
  echo "No Developer ID Application certificate: signing for this Mac only."
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign - "$APP"
fi
codesign --verify --strict "$APP"

# Install exactly where we put it. Without this, the installer "updates" any other
# copy with the same app ID it finds (such as one in Xcode's build folder) instead,
# and nothing appears in Applications.
pkgbuild --analyze --root "$PAYLOAD" "$BUILD/app-components.plist" >/dev/null
python3 -c '
import plistlib, sys
path = sys.argv[1]
items = plistlib.load(open(path, "rb"))
for item in items:
    item["BundleIsRelocatable"] = False
    item["BundleOverwriteAction"] = "upgrade"
plistlib.dump(items, open(path, "wb"))' "$BUILD/app-components.plist"

pkgbuild --root "$PAYLOAD" --component-plist "$BUILD/app-components.plist" \
  --scripts Installer/scripts --identifier com.fullcircleat.VoiceOverAudioSplit.pkg \
  --version "$VERSION" --install-location / "$BUILD/app-component.pkg" >/dev/null

cat > "$BUILD/app-distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>$APP_NAME</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <volume-check>
    <allowed-os-versions><os-version min="14.2"/></allowed-os-versions>
  </volume-check>
  <choices-outline><line choice="default"/></choices-outline>
  <choice id="default" title="$APP_NAME"><pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg"/></choice>
  <pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg" version="$VERSION">app-component.pkg</pkg-ref>
</installer-gui-script>
EOF

productbuild_args=(--distribution "$BUILD/app-distribution.xml" --resources Installer/resources --package-path "$BUILD")
if [[ -n "$INSTALLER_ID" ]]; then
  echo "Signing the installer with $INSTALLER_ID"
  productbuild_args+=(--sign "$INSTALLER_ID")
fi
productbuild "${productbuild_args[@]}" "$PKG" >/dev/null

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  if [[ -z "$APP_ID" || -z "$INSTALLER_ID" ]]; then
    echo "Notarizing needs both Developer ID certificates." >&2
    exit 1
  fi
  xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$PKG"
fi
echo "Built $PKG"
if [[ -z "$APP_ID" || -z "$INSTALLER_ID" ]]; then
  echo "Note: not signed with a Developer ID, so it only installs cleanly on this Mac."
fi

if [[ "${1:-}" == "install" ]]; then
  sudo installer -pkg "$PKG" -target /
fi

# A GitHub release, in the form Check for Updates looks for: the installer is always
# named VoiceOver-Audio-Split.pkg, and the notes end with "Build" and the build number.
if [[ "${1:-}" == "publish" ]]; then
  if [[ -z "${NOTARY_PROFILE:-}" ]]; then
    echo "Publishing needs a notarized installer: run with NOTARY_PROFILE=VoiceOverAudioSplit." >&2
    exit 1
  fi
  command -v gh >/dev/null || { echo "Publishing needs the gh command (brew install gh), signed in with gh auth login." >&2; exit 1; }
  INFO="$APP/Contents/Info.plist"
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO")
  BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$INFO")
  TAG="v$VERSION"
  gh release view "$TAG" >/dev/null 2>&1 && TAG="v$VERSION-build$BUILD_NUMBER"
  PUBLISH="$BUILD/publish"
  rm -rf "$PUBLISH" && mkdir -p "$PUBLISH"
  cp "$PKG" "$PUBLISH/VoiceOver-Audio-Split.pkg"
  # The notes: the changelog's "Next" section, then the build number.
  awk '/^## Next/{on=1; next} /^## /{on=0} on' CHANGELOG.md > "$PUBLISH/notes.md"
  printf '\nSHA-256 of the installer: `%s`\n\nBuild %s\n' "$(shasum -a 256 "$PKG" | cut -d' ' -f1)" "$BUILD_NUMBER" >> "$PUBLISH/notes.md"
  gh release create "$TAG" "$PUBLISH/VoiceOver-Audio-Split.pkg" --target "$(git rev-parse HEAD)" \
    --title "VoiceOver Audio Split $VERSION" --notes-file "$PUBLISH/notes.md"
  echo "Published $TAG. Check for Updates in the app now offers it."
fi
