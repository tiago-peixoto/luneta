#!/bin/sh
# Builds build/Luneta.app: a release binary signed with the App Sandbox entitlement.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
app="$root/build/Luneta.app"

swift build --package-path "$root" -c release --product Luneta
sparkle="$root/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [ ! -d "$sparkle" ]; then
    echo "Missing Sparkle framework at expected package artifact path: $sparkle" >&2
    exit 1
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --package-path "$root" -c release --show-bin-path)/Luneta" "$app/Contents/MacOS/Luneta"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
# Assets.car carries the layered icon for macOS 26; Luneta.icns is the fallback for macOS 15.
mkdir -p "$app/Contents/Resources"
xcrun actool "$root/Resources/Luneta.icon" --compile "$app/Contents/Resources" --platform macosx \
    --minimum-deployment-target 15.0 --app-icon Luneta \
    --output-partial-info-plist "$root/build/icon-info.plist" --output-format human-readable-text --errors --warnings
framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle" "$framework"
# macOS records the Screen Recording grant against the signature's designated requirement.
# For an ad-hoc signature that is the exact binary hash, so every rebuild loses the grant.
# For a certificate it is the bundle id plus the certificate, which rebuilds keep.
identity=${CODE_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development/ { print $2; exit }')
fi
identity=${identity:--}
# Recursive signing would apply the downloader's entitlements to the other helpers.
codesign --force --sign "$identity" -o runtime "$framework/Versions/B/XPCServices/Installer.xpc"
codesign --force --sign "$identity" -o runtime --preserve-metadata=entitlements "$framework/Versions/B/XPCServices/Downloader.xpc"
codesign --force --sign "$identity" -o runtime "$framework/Versions/B/Autoupdate"
codesign --force --sign "$identity" -o runtime "$framework/Versions/B/Updater.app"
codesign --force --sign "$identity" -o runtime "$framework"
codesign --force --sign "$identity" --entitlements "$root/Resources/Luneta.entitlements" "$app"
codesign --verify --deep --strict "$app"
echo "Signed with: $identity"
echo "$app"
