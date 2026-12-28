#!/bin/zsh
# Builds a signed, notarized Plugin Studio DMG, ready to upload.
#
#   scripts/release.sh
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate with its private key in the login keychain;
#   - notarization credentials stored in the keychain:
#       xcrun notarytool store-credentials "PluginStudio" --apple-id <email> --team-id <team>
#
# No secrets live in this script. Override the defaults with environment variables:
#   NOTARY_PROFILE (default PluginStudio), TEAM_ID (default B3WMEF9R8D).
#
# Output goes to build/release/ (ignored by git): the .dmg and its .sha256.

set -euo pipefail

NOTARY_PROFILE=${NOTARY_PROFILE:-PluginStudio}
TEAM_ID=${TEAM_ID:-B3WMEF9R8D}
APP_NAME="Plugin Studio"
SCHEME="MPC UI Studio"

ROOT=${0:A:h:h}
OUT="$ROOT/build/release"
ARCHIVE="$OUT/PluginStudio.xcarchive"
EXPORT="$OUT/export"
APP="$EXPORT/$APP_NAME.app"

step() { print -P "\n%F{cyan}==> $1%f" }
fail() { print -P "%F{red}✗ $1%f" >&2; exit 1 }

# Submit a file for notarization and wait; show Apple's log when it is not accepted.
notarize() {
    local file=$1 result id
    result=$(xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist)
    id=$(/usr/libexec/PlistBuddy -c "Print :id" /dev/stdin <<< "$result")
    if [[ $(/usr/libexec/PlistBuddy -c "Print :status" /dev/stdin <<< "$result") != "Accepted" ]]; then
        xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fail "Notarization of ${file:t} was not accepted (submission $id)."
    fi
    print "Accepted (submission $id)."
}

step "Checking the signing identity and notarization credentials"
# The SHA-1 of the first valid Developer ID Application identity for the team (used to sign the DMG).
IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID Application: .*($TEAM_ID)" | head -1 | awk '{print $2}')
[[ -n $IDENTITY ]] || fail "No valid 'Developer ID Application' certificate for team $TEAM_ID in the keychain."
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" > /dev/null \
    || fail "No notarization credentials named '$NOTARY_PROFILE'. Run: xcrun notarytool store-credentials \"$NOTARY_PROFILE\" ..."

rm -rf "$OUT"
mkdir -p "$OUT"

step "Archiving (Release)"
xcodebuild archive -quiet \
    -project "$ROOT/MPC UI Studio.xcodeproj" -scheme "$SCHEME" -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$ARCHIVE"

step "Exporting with Developer ID"
cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$TEAM_ID</string>
    <key>signingStyle</key><string>automatic</string>
    <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -quiet -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$EXPORT"
[[ -d "$APP" ]] || fail "Export did not produce $APP_NAME.app."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
DMG="$OUT/Plugin-Studio-$VERSION.dmg"

step "Verifying the app signature"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv "$APP" 2>&1 | grep -E "^Authority=Developer ID Application|flags=.*runtime" \
    || fail "The app is not signed with Developer ID and the hardened runtime."
ENTITLEMENTS=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)
[[ $ENTITLEMENTS != *get-task-allow* ]] || fail "The app still has the get-task-allow entitlement."
print "Entitlements:"; codesign -d --entitlements - "$APP" 2>/dev/null | sed 's/^/  /'

step "Notarizing the app"
ditto -c -k --keepParent "$APP" "$OUT/app.zip"
notarize "$OUT/app.zip"
xcrun stapler staple "$APP"
rm "$OUT/app.zip"

step "Building the DMG"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"
codesign --sign "$IDENTITY" --timestamp "$DMG"

step "Notarizing the DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

step "Gatekeeper check"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
spctl --assess --type execute --verbose=2 "$APP"

step "Checksum"
( cd "$OUT" && shasum -a 256 "${DMG:t}" | tee "${DMG:t}.sha256" )

print -P "\n%F{green}✓ Plugin Studio $VERSION ($BUILD) is signed, notarized and stapled:%f\n  $DMG"
