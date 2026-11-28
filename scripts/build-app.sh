#!/bin/sh
# Builds build/Luneta.app: a release binary signed with the App Sandbox entitlement.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
app="$root/build/Luneta.app"

swift build --package-path "$root" -c release --product Luneta
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --package-path "$root" -c release --show-bin-path)/Luneta" "$app/Contents/MacOS/Luneta"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
# Assets.car carries the layered icon for macOS 26; Luneta.icns is the fallback for macOS 15.
mkdir -p "$app/Contents/Resources"
xcrun actool "$root/Resources/Luneta.icon" --compile "$app/Contents/Resources" --platform macosx \
    --minimum-deployment-target 15.0 --app-icon Luneta \
    --output-partial-info-plist "$root/build/icon-info.plist" --output-format human-readable-text --errors --warnings
# macOS records the Screen Recording grant against the signature's designated requirement.
# For an ad-hoc signature that is the exact binary hash, so every rebuild loses the grant.
# For a certificate it is the bundle id plus the certificate, which rebuilds keep.
identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development/ { print $2; exit }')
codesign --force --sign "${identity:--}" --entitlements "$root/Resources/Luneta.entitlements" "$app"
echo "Signed with: ${identity:-ad hoc (no Apple Development certificate found)}"
echo "$app"
