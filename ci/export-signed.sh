#!/bin/bash
# Imports signing material into a throwaway keychain, then archives and exports an IPA.
# Called only by GitHub Actions; every secret arrives as an environment variable.
set -euo pipefail

keychain="$RUNNER_TEMP/signing.keychain-db"
keychain_password=$(uuidgen)
mkdir -p build/logs

printf '%s' "$CERTIFICATE" | base64 -D > "$RUNNER_TEMP/certificate.p12"
printf '%s' "$PROFILE" | base64 -D > "$RUNNER_TEMP/profile.mobileprovision"

security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$RUNNER_TEMP/certificate.p12" -P "$CERTIFICATE_PASSWORD" -f pkcs12 -k "$keychain" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain" login.keychain-db

plist="$RUNNER_TEMP/profile.plist"
security cms -D -i "$RUNNER_TEMP/profile.mobileprovision" > "$plist"
uuid=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$plist")
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
cp "$RUNNER_TEMP/profile.mobileprovision" "$profiles/$uuid.mobileprovision"

# Development profiles allow a debugger; ad hoc profiles do not.
if [ "$(/usr/libexec/PlistBuddy -c 'Print Entitlements:get-task-allow' "$plist")" = true ]; then
  method=debugging identity="Apple Development"
else
  method=release-testing identity="Apple Distribution"
fi

xcodebuild archive -project SpatialOS.xcodeproj -scheme SpatialOS -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/SpatialOS.xcarchive \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$TEAM_ID" \
  PROVISIONING_PROFILE_SPECIFIER="$uuid" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" | tee build/logs/archive.log

options="$RUNNER_TEMP/export.plist"
rm -f "$options"
for entry in "method string $method" "teamID string $TEAM_ID" "signingStyle string manual" \
  "signingCertificate string $identity" "provisioningProfiles dict" \
  "provisioningProfiles:$BUNDLE_ID string $uuid"; do
  /usr/libexec/PlistBuddy -c "Add :$entry" "$options" > /dev/null
done
xcodebuild -exportArchive -archivePath build/SpatialOS.xcarchive -exportPath build/export \
  -exportOptionsPlist "$options" | tee build/logs/export.log
