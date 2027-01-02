#!/bin/sh
# Fails when a built app holds something the Mac App Store refuses in Luneta, an updater or a sandbox exception,
# or code that reopens Luneta. Also fails on a wrong bundle id, a malformed version, a missing arm64 executable,
# or signed identifiers that differ from the embedded provisioning profile, when there is one.
# Usage: scripts/check-store-app.sh path/to/Luneta.app
# Rule (iii) forbids processes that keep running without consent after the person quits. A click may count as consent,
# but the store build takes the cautious reading and starts no process.
# Rules: App Review Guidelines 2.4.5 (i), (iii) and (vii), https://developer.apple.com/app-store/review/guidelines/
set -eu
# In a UTF-8 locale grep skips lines with a broken character, which is how strings prints "Check for Updates…".
export LC_ALL=C
app=$1
binary=Contents/MacOS/Luneta
failed=0
# refuse WHAT PATTERN TEXT
refuse() {
    if found=$(printf '%s\n' "$3" | grep -E -- "$2"); then
        printf 'Store build has %s:\n%s\n' "$1" "$(printf '%s\n' "$found" | head -n 5)" >&2
        failed=1
    fi
}

check_field() {
    actual=$(plutil -extract "$1" raw -expect string "$app/Contents/Info.plist")
    if ! printf '%s\n' "$actual" | grep -Eq "$2"; then
        echo "Invalid store $1: $actual" >&2
        exit 1
    fi
}

check_field CFBundleIdentifier '^dev\.luneta\.Luneta$'
check_field CFBundleShortVersionString '^[0-9]+\.[0-9]+\.[0-9]+$'
check_field CFBundleVersion '^[1-9][0-9]*$'
lipo "$app/$binary" -verify_arch arm64 || { echo 'Missing arm64 executable' >&2; exit 1; }

files=$(cd "$app" && find . -mindepth 1)
code=$(cd "$app" && find . -type f -perm +111 ! -path "./$binary")
info=$(plutil -convert xml1 -o - "$app/Contents/Info.plist")
entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null)
loads=$(otool -l "$app/$binary")
strings=$(strings - "$app/$binary")

refuse 'updater or framework files' 'Sparkle|/Frameworks|/XPCServices' "$files"
refuse 'executables besides the app' '.' "$code"
refuse 'updater keys in Info.plist' '<key>SU' "$info"
refuse 'sandbox exceptions' 'temporary-exception' "$entitlements"
refuse 'a link to an embedded framework' 'Sparkle|@executable_path/../Frameworks' "$loads"
refuse 'updater or relaunch code' 'Check for Updates|SPUStandardUpdater|/usr/bin/open' "$strings"
case "$entitlements" in
    *'<key>com.apple.security.app-sandbox</key><true/>'*) ;;
    *) echo 'Store build is not sandboxed' >&2; failed=1 ;;
esac
if [ -f "$app/Contents/embedded.provisionprofile" ]; then
    profile=$(security cms -D -i "$app/Contents/embedded.provisionprofile")
    for key in com.apple.application-identifier com.apple.developer.team-identifier; do
        path=$(printf '%s' "$key" | sed 's/\./\\./g')
        if ! allowed=$(printf '%s' "$profile" | plutil -extract "Entitlements.$path" raw -expect string -) ||
            ! signed=$(printf '%s' "$entitlements" | plutil -extract "$path" raw -expect string -) ||
            [ "$signed" != "$allowed" ]; then
            echo "Signed $key does not match the embedded profile" >&2
            failed=1
        fi
    done
fi
[ "$failed" = 0 ] || exit 1
echo "Store checks passed: $app"
