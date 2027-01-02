#!/bin/sh
# Builds a release app signed with the App Sandbox entitlement:
#   scripts/build-app.sh          build/Luneta.app, the direct download, which updates itself with Sparkle
#   scripts/build-app.sh store    build/store/Luneta.app, the Mac App Store build, signed for this Mac only
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
variant=${1:-direct}
case "$variant" in
    direct)
        app="$root/build/Luneta.app"
        info=Info.plist
        entitlements=Luneta.entitlements
        set --
        ;;
    store)
        app="$root/build/store/Luneta.app"
        info=Store-Info.plist
        entitlements=Store.entitlements
        # Its own scratch folder, so switching variants does not rebuild everything.
        set -- --disable-default-traits --scratch-path "$root/.build/store"
        ;;
    *)
        echo "Usage: $0 [direct|store]" >&2
        exit 2
        ;;
esac

swift build --package-path "$root" "$@" -c release --product Luneta
sparkle="$root/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [ "$variant" = direct ] && [ ! -d "$sparkle" ]; then
    echo "Missing Sparkle framework at expected package artifact path: $sparkle" >&2
    exit 1
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --package-path "$root" "$@" -c release --show-bin-path)/Luneta" "$app/Contents/MacOS/Luneta"
cp "$root/Resources/$info" "$app/Contents/Info.plist"
# Assets.car carries the layered icon for macOS 26; Luneta.icns is the fallback for macOS 15.
mkdir -p "$app/Contents/Resources"
xcrun actool "$root/Resources/Luneta.icon" --compile "$app/Contents/Resources" --platform macosx \
    --minimum-deployment-target 15.0 --app-icon Luneta \
    --output-partial-info-plist "$(dirname "$app")/icon-info.plist" --output-format human-readable-text --errors --warnings
# macOS records the Screen Recording grant against the signature's designated requirement.
# For an ad-hoc signature that is the exact binary hash, so every rebuild loses the grant.
# For a certificate it is the bundle id plus the certificate, which rebuilds keep.
identity=${CODE_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development/ { print $2; exit }')
fi
identity=${identity:--}
if [ "$variant" = direct ]; then
    framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks"
    ditto "$sparkle" "$framework"
    # Recursive signing would apply the downloader's entitlements to the other helpers.
    codesign --force --sign "$identity" -o runtime "$framework/Versions/B/XPCServices/Installer.xpc"
    codesign --force --sign "$identity" -o runtime --preserve-metadata=entitlements "$framework/Versions/B/XPCServices/Downloader.xpc"
    codesign --force --sign "$identity" -o runtime "$framework/Versions/B/Autoupdate"
    codesign --force --sign "$identity" -o runtime "$framework/Versions/B/Updater.app"
    codesign --force --sign "$identity" -o runtime "$framework"
fi
codesign --force --sign "$identity" --entitlements "$root/Resources/$entitlements" "$app"
codesign --verify --deep --strict "$app"
if [ "$variant" = store ]; then "$root/scripts/check-store-app.sh" "$app"; fi
echo "Signed with: $identity"
echo "$app"
