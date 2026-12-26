#!/usr/bin/env bash
# Archives StrikeAR in Release, signs it and exports build/export/StrikeAR.ipa.
#
# Needs these environment variables (values are never printed):
#   APPLE_TEAM_ID
#   IOS_DISTRIBUTION_CERTIFICATE_BASE64     .p12 with certificate and private key
#   IOS_DISTRIBUTION_CERTIFICATE_PASSWORD
#   IOS_PROVISIONING_PROFILE_BASE64
#   KEYCHAIN_PASSWORD                       any random string, for the temporary keychain
# Optional:
#   STRIKE_BUNDLE_ID                        defaults to com.ks.strikear
#   BUILD_NUMBER                            defaults to 1
#
# The export method follows from the provisioning profile. See Documentation/SIGNING.md.
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || fail "Signing needs macOS with Xcode. Use the 'Signed IPA' workflow instead."
for name in APPLE_TEAM_ID IOS_DISTRIBUTION_CERTIFICATE_BASE64 IOS_DISTRIBUTION_CERTIFICATE_PASSWORD \
            IOS_PROVISIONING_PROFILE_BASE64 KEYCHAIN_PASSWORD; do
  [[ -n "${!name:-}" ]] || fail "$name is not set. See Documentation/SIGNING.md."
done
BUNDLE_ID="${STRIKE_BUNDLE_ID:-com.ks.strikear}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]] || fail "The bundle ID contains invalid characters."
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || fail "BUILD_NUMBER must be a whole number."

WORK="$(mktemp -d)"
KEYCHAIN="$WORK/signing.keychain-db"
PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
INSTALLED_PROFILE=""
OLD_KEYCHAINS=()
while IFS= read -r line; do
  line="${line#*\"}"
  OLD_KEYCHAINS+=("${line%\"*}")
done < <(security list-keychains -d user)

cleanup() {
  [[ ${#OLD_KEYCHAINS[@]} -eq 0 ]] || security list-keychains -d user -s "${OLD_KEYCHAINS[@]}" || true
  [[ ! -f "$KEYCHAIN" ]] || security delete-keychain "$KEYCHAIN" || true
  [[ -z "$INSTALLED_PROFILE" ]] || rm -f "$INSTALLED_PROFILE"
  rm -rf "$WORK"
}
trap cleanup EXIT

read_plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }

# --- Provisioning profile -------------------------------------------------------------
printf '%s' "$IOS_PROVISIONING_PROFILE_BASE64" | base64 -D > "$WORK/profile.mobileprovision" \
  || fail "IOS_PROVISIONING_PROFILE_BASE64 is not valid base64."
security cms -D -i "$WORK/profile.mobileprovision" -o "$WORK/profile.plist" 2>/dev/null \
  || fail "The provisioning profile cannot be read."

PROFILE_UUID="$(read_plist "$WORK/profile.plist" UUID)" || fail "The provisioning profile has no UUID."
PROFILE_TEAM="$(read_plist "$WORK/profile.plist" TeamIdentifier:0)" || fail "The provisioning profile has no team."
PROFILE_APP_ID="$(read_plist "$WORK/profile.plist" Entitlements:application-identifier)" \
  || fail "The provisioning profile is not for an iOS app."
[[ "$PROFILE_TEAM" == "$APPLE_TEAM_ID" ]] || fail "The provisioning profile belongs to a different team than APPLE_TEAM_ID."
# Unquoted on purpose: wildcard profiles contain a *.
# shellcheck disable=SC2053
[[ "$APPLE_TEAM_ID.$BUNDLE_ID" == $PROFILE_APP_ID ]] || fail "The provisioning profile does not cover bundle ID $BUNDLE_ID."

EXPIRES="$(plutil -extract ExpirationDate raw -o - "$WORK/profile.plist")"
[[ "$EXPIRES" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]] || fail "The provisioning profile expired on $EXPIRES."

if [[ "$(read_plist "$WORK/profile.plist" ProvisionsAllDevices)" == "true" ]]; then
  METHOD="enterprise"
elif ! read_plist "$WORK/profile.plist" ProvisionedDevices > /dev/null; then
  METHOD="app-store-connect"
elif [[ "$(read_plist "$WORK/profile.plist" Entitlements:get-task-allow)" == "true" ]]; then
  METHOD="debugging"
else
  METHOD="release-testing"
fi
echo "Profile is valid until $EXPIRES; export method: $METHOD"

# --- Temporary keychain ---------------------------------------------------------------
printf '%s' "$IOS_DISTRIBUTION_CERTIFICATE_BASE64" | base64 -D > "$WORK/certificate.p12" \
  || fail "IOS_DISTRIBUTION_CERTIFICATE_BASE64 is not valid base64."
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 7200 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$WORK/certificate.p12" -k "$KEYCHAIN" -f pkcs12 \
  -P "$IOS_DISTRIBUTION_CERTIFICATE_PASSWORD" -T /usr/bin/codesign > /dev/null 2>&1 \
  || fail "The certificate cannot be imported. Check IOS_DISTRIBUTION_CERTIFICATE_PASSWORD."
rm -f "$WORK/certificate.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" > /dev/null 2>&1
security list-keychains -d user -s "$KEYCHAIN" ${OLD_KEYCHAINS[@]+"${OLD_KEYCHAINS[@]}"}

# Sign with exactly the certificate the profile lists.
IDENTITY=""
IDENTITIES="$(security find-identity -v -p codesigning "$KEYCHAIN" | grep -oE '[0-9A-F]{40}' | sort -u || true)"
[[ -n "$IDENTITIES" ]] || fail "The .p12 has no valid signing identity. It may be expired or exported without its private key."
index=0
while ENCODED="$(plutil -extract "DeveloperCertificates.$index" raw -o - "$WORK/profile.plist" 2>/dev/null)"; do
  FINGERPRINT="$(printf '%s' "$ENCODED" | base64 -D | shasum -a 1 | cut -d' ' -f1 | tr '[:lower:]' '[:upper:]')"
  if grep -qx "$FINGERPRINT" <<< "$IDENTITIES"; then IDENTITY="$FINGERPRINT"; break; fi
  index=$((index + 1))
done
[[ -n "$IDENTITY" ]] || fail "The provisioning profile does not include this certificate. Regenerate the profile with it selected."

mkdir -p "$PROFILE_DIR"
if [[ ! -f "$PROFILE_DIR/$PROFILE_UUID.mobileprovision" ]]; then
  INSTALLED_PROFILE="$PROFILE_DIR/$PROFILE_UUID.mobileprovision"
  cp "$WORK/profile.mobileprovision" "$INSTALLED_PROFILE"
fi

# --- Archive and export ---------------------------------------------------------------
rm -rf build/StrikeAR.xcarchive build/export
mkdir -p build
xcodebuild archive -project StrikeAR.xcodeproj -scheme StrikeAR -configuration Release \
  -destination "generic/platform=iOS" -archivePath build/StrikeAR.xcarchive \
  -derivedDataPath build/DerivedData \
  STRIKE_BUNDLE_ID="$BUNDLE_ID" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_IDENTITY="$IDENTITY" \
  STRIKE_PROFILE="$PROFILE_UUID" OTHER_CODE_SIGN_FLAGS="--keychain $KEYCHAIN"

OPTIONS="$WORK/ExportOptions.plist"
plutil -create xml1 "$OPTIONS"
plutil -insert method -string "$METHOD" "$OPTIONS"
plutil -insert destination -string export "$OPTIONS"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$OPTIONS"
plutil -insert signingStyle -string manual "$OPTIONS"
plutil -insert signingCertificate -string "$IDENTITY" "$OPTIONS"
plutil -insert stripSwiftSymbols -bool true "$OPTIONS"
plutil -insert provisioningProfiles -dictionary "$OPTIONS"
/usr/libexec/PlistBuddy -c "Add :provisioningProfiles:$BUNDLE_ID string $PROFILE_UUID" "$OPTIONS"
xcodebuild -exportArchive -archivePath build/StrikeAR.xcarchive -exportPath build/export \
  -exportOptionsPlist "$OPTIONS"

# --- Verify what was exported ---------------------------------------------------------
IPA="build/export/StrikeAR.ipa"
[[ -f "$IPA" ]] || fail "The export produced no IPA."
unzip -q "$IPA" -d "$WORK/ipa"
APP="$WORK/ipa/Payload/StrikeAR.app"
codesign --verify --deep --strict "$APP" || fail "The exported app's signature is invalid."
SIGNED_TEAM="$(codesign -d --verbose=2 "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[[ "$SIGNED_TEAM" == "$APPLE_TEAM_ID" ]] || fail "The exported app is signed by a different team."
[[ "$(read_plist "$APP/Info.plist" CFBundleIdentifier)" == "$BUNDLE_ID" ]] || fail "The exported app has the wrong bundle ID."
security cms -D -i "$APP/embedded.mobileprovision" -o "$WORK/embedded.plist" 2>/dev/null \
  || fail "The exported app has no embedded provisioning profile."
[[ "$(read_plist "$WORK/embedded.plist" UUID)" == "$PROFILE_UUID" ]] || fail "The exported app embeds a different profile."

echo "Signature and embedded profile verified."
[[ "$METHOD" != "release-testing" && "$METHOD" != "debugging" ]] || echo "Installs only on the devices registered in the profile."
[[ "$METHOD" != "app-store-connect" ]] || echo "For TestFlight/App Store upload only; it cannot be installed directly."
(cd build/export && shasum -a 256 StrikeAR.ipa | tee StrikeAR.ipa.sha256)
