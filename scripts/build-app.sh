#!/bin/sh
# Builds build/Luneta.app: a release binary, ad-hoc signed with the App Sandbox entitlement.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
app="$root/build/Luneta.app"

swift build --package-path "$root" -c release --product Luneta
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --package-path "$root" -c release --show-bin-path)/Luneta" "$app/Contents/MacOS/Luneta"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
codesign --force --sign - --entitlements "$root/Resources/Luneta.entitlements" "$app"
echo "$app"
