#!/bin/sh
# Builds a release app signed with the App Sandbox entitlement:
#   scripts/build-app.sh          build/Luneta.app, the direct download, which updates itself with Sparkle
#   scripts/build-app.sh store    build/store/Luneta.app, the Mac App Store build, signed for this Mac only
#   scripts/build-app.sh package  build/store/Luneta.pkg, signed for the Mac App Store
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
variant=${1:-direct}
case "$variant" in
    direct)
        app="$root/build/Luneta.app"
        info=Info.plist
        entitlements="$root/Resources/Luneta.entitlements"
        set --
        ;;
    store|package)
        app="$root/build/store/Luneta.app"
        info=Store-Info.plist
        entitlements="$root/Resources/Store.entitlements"
        # Its own scratch folder, so switching variants does not rebuild everything.
        set -- --disable-default-traits --scratch-path "$root/.build/store"
        ;;
    *)
        echo "Usage: $0 [direct|store|package]" >&2
        exit 2
        ;;
esac

fail() { echo "$1" >&2; exit 1; }

if [ "$variant" = package ]; then
    certificates=https://developer.apple.com/account/resources/certificates/add
    profiles=https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/
    case ${STORE_APP_IDENTITY:-} in
        'Apple Distribution: '?*) ;;
        *) fail "Set STORE_APP_IDENTITY to the full Apple Distribution name. See $certificates" ;;
    esac
    case ${STORE_INSTALLER_IDENTITY:-} in
        '3rd Party Mac Developer Installer: '?*) ;;
        *) fail "Set STORE_INSTALLER_IDENTITY to the full Mac Installer Distribution name. See $certificates" ;;
    esac
    [ -f "${STORE_PROFILE:-}" ] || fail "Set STORE_PROFILE to a Mac App Store Connect provisioning profile. See $profiles"

    identities=$(security find-identity -v)
    printf '%s\n' "$identities" | grep -Fq "\"$STORE_APP_IDENTITY\"" ||
        fail "Missing Apple Distribution identity: $STORE_APP_IDENTITY. See $certificates"
    printf '%s\n' "$identities" | grep -Fq "\"$STORE_INSTALLER_IDENTITY\"" ||
        fail "Missing Mac Installer Distribution identity: $STORE_INSTALLER_IDENTITY. See $certificates"

    mkdir -p "$root/build/store"
    staging=$(mktemp -d "$root/build/store/package.XXXXXX")
    trap 'rm -rf "$staging"' EXIT
    app="$staging/Luneta.app"
    cat "$STORE_PROFILE" >"$staging/embedded.provisionprofile"
    chmod 644 "$staging/embedded.provisionprofile"
    profile="$staging/profile.plist"
    security cms -D -i "$staging/embedded.provisionprofile" -o "$profile" || fail "Invalid STORE_PROFILE. See $profiles"
    app_id=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$profile") ||
        fail "Wrong STORE_PROFILE for dev.luneta.Luneta. See $profiles"
    team_id=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.team-identifier' "$profile") ||
        fail "Wrong STORE_PROFILE for dev.luneta.Luneta. See $profiles"
    prefix=$(plutil -extract ApplicationIdentifierPrefix.0 raw "$profile") ||
        fail "Wrong STORE_PROFILE for dev.luneta.Luneta. See $profiles"
    [ "$app_id" = "$prefix.dev.luneta.Luneta" ] || fail "Wrong STORE_PROFILE for dev.luneta.Luneta. See $profiles"
    expires=$(plutil -extract ExpirationDate raw -expect date "$profile") ||
        fail "Invalid STORE_PROFILE. See $profiles"
    [ "$(date -juf '%Y-%m-%dT%H:%M:%SZ' "$expires" +%s)" -gt "$(date +%s)" ] || fail "Expired STORE_PROFILE. See $profiles"
    # A renewal can leave two valid certificates with the same name. Pin the one in the profile.
    identity=$(plutil -extract DeveloperCertificates.0 raw "$profile" | base64 -D | shasum | awk '{print toupper($1)}')
    printf '%s\n' "$identities" | grep -Fq "$identity \"$STORE_APP_IDENTITY\"" ||
        fail "STORE_PROFILE does not match STORE_APP_IDENTITY. See $profiles"
    cp "$entitlements" "$staging/Store.entitlements"
    entitlements="$staging/Store.entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $app_id" \
        -c "Add :com.apple.developer.team-identifier string $team_id" "$entitlements"
fi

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
if [ "$variant" = package ]; then
    cp "$staging/embedded.provisionprofile" "$app/Contents/"
else
    identity=${CODE_SIGN_IDENTITY:-}
    if [ -z "$identity" ]; then
        identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development/ { print $2; exit }')
    fi
    identity=${identity:--}
fi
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
codesign --force --sign "$identity" --entitlements "$entitlements" "$app"
codesign --verify --deep --strict "$app"
if [ "$variant" != direct ]; then "$root/scripts/check-store-app.sh" "$app"; fi
echo "Signed with: $identity"
if [ "$variant" = package ]; then
    productbuild --sign "$STORE_INSTALLER_IDENTITY" --component "$app" /Applications "$staging/Luneta.pkg"
    pkgutil --check-signature "$staging/Luneta.pkg"
    mv "$staging/Luneta.pkg" "$root/build/store/Luneta.pkg"
    echo "$root/build/store/Luneta.pkg"
else
    echo "$app"
fi
