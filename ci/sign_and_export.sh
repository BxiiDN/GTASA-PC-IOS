#!/usr/bin/env bash
# Signs and exports with YOUR Apple Developer certificate and provisioning
# profile, supplied as encrypted GitHub Actions secrets. Nothing is bypassed:
# the IPA installs only on devices/profiles Apple's rules allow for the method.
set -euo pipefail
: "${BUILD_CERTIFICATE_BASE64:?}" "${BUILD_PROVISION_PROFILE_BASE64:?}" "${TEAM_ID:?}"
KC="$RUNNER_TEMP/rx-signing.keychain-db"
KCPW="${KEYCHAIN_PASSWORD:-$(uuidgen)}"
CERT="$RUNNER_TEMP/cert.p12"; PROF="$RUNNER_TEMP/profile.mobileprovision"
echo "$BUILD_CERTIFICATE_BASE64" | base64 --decode > "$CERT"
echo "$BUILD_PROVISION_PROFILE_BASE64" | base64 --decode > "$PROF"
security create-keychain -p "$KCPW" "$KC"
security set-keychain-settings -lut 21600 "$KC"
security unlock-keychain -p "$KCPW" "$KC"
security import "$CERT" -P "${P12_PASSWORD:-}" -A -t cert -f pkcs12 -k "$KC"
security set-key-partition-list -S apple-tool:,apple: -k "$KCPW" "$KC" >/dev/null
security list-keychain -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
PLIST="$RUNNER_TEMP/profile.plist"
security cms -D -i "$PROF" > "$PLIST"
UUID=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$PLIST")
NAME=$(/usr/libexec/PlistBuddy -c 'Print :Name' "$PLIST")
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$PLIST" | cut -d. -f2-)
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
cp "$PROF" "$HOME/Library/MobileDevice/Provisioning Profiles/$UUID.mobileprovision"
echo "profile: $NAME ($UUID) for $BUNDLE, method $EXPORT_METHOD"
if [[ "$BUNDLE" != "*" && "$BUNDLE" != "io.github.bxiidn.gtasapc" ]]; then
  echo "Profile bundle id $BUNDLE differs; building with it."
fi
IDENTITY=$([[ "$EXPORT_METHOD" == "development" || "$EXPORT_METHOD" == "debugging" ]] && echo "Apple Development" || echo "Apple Distribution")
APPID=$([[ "$BUNDLE" == "*" ]] && echo io.github.bxiidn.gtasapc || echo "$BUNDLE")
xcodebuild -project ios/GTASAPC.xcodeproj -scheme GTASAPC -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/GTASAPC-signed.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual PRODUCT_BUNDLE_IDENTIFIER="$APPID" \
  PROVISIONING_PROFILE_SPECIFIER="$UUID" CODE_SIGN_IDENTITY="$IDENTITY" \
  OTHER_CODE_SIGN_FLAGS="--keychain $KC" RX_GIT_COMMIT=${GITHUB_SHA::12} archive | (command -v xcbeautify >/dev/null && xcbeautify --quiet || cat)
cat > "$RUNNER_TEMP/ExportOptions.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>$EXPORT_METHOD</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>provisioningProfiles</key><dict><key>$APPID</key><string>$UUID</string></dict>
  <key>compileBitcode</key><false/>
</dict></plist>
PL
xcodebuild -exportArchive -archivePath build/GTASAPC-signed.xcarchive \
  -exportPath build/export -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist"
codesign -dvv build/GTASAPC-signed.xcarchive/Products/Applications/GTASAPC.app 2>&1 | grep -E "Authority|TeamIdentifier"
ls -la build/export
rm -f "$CERT" "$PROF"
