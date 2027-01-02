#!/bin/sh
# Run after scripts/build-app.sh store.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

expect_failure() {
    expected=$1
    shift
    if "$@" >"$scratch/log" 2>&1 || ! grep -Fq "$expected" "$scratch/log"; then
        cat "$scratch/log" >&2
        echo "Expected failure mentioning $expected" >&2
        exit 1
    fi
}

unset STORE_APP_IDENTITY STORE_INSTALLER_IDENTITY STORE_PROFILE
export CODE_SIGN_IDENTITY=-
build="$root/scripts/build-app.sh"
expect_failure STORE_APP_IDENTITY "$build" package
export STORE_APP_IDENTITY='Apple Distribution: Example (TEST)'
expect_failure STORE_INSTALLER_IDENTITY "$build" package
export STORE_INSTALLER_IDENTITY='3rd Party Mac Developer Installer: Example (TEST)'
expect_failure STORE_PROFILE "$build" package
export STORE_PROFILE="$scratch/fixture.provisionprofile"
touch "$STORE_PROFILE"
cat >"$scratch/security" <<'EOF'
#!/bin/sh
[ "$*" = 'find-identity -v' ] || exec /usr/bin/security "$@"
echo "$TEST_IDENTITIES"
EOF
chmod +x "$scratch/security"
PATH="$scratch:$PATH" TEST_IDENTITIES='' expect_failure 'Missing Apple Distribution' "$build" package
PATH="$scratch:$PATH" TEST_IDENTITIES="  1) 0000000000000000000000000000000000000000 \"$STORE_APP_IDENTITY\"" \
    expect_failure 'Missing Mac Installer Distribution' "$build" package

openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=Test -keyout "$scratch/key" -out "$scratch/cert" 2>/dev/null
write_profile() {
    cat >"$scratch/profile.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>ApplicationIdentifierPrefix</key><array><string>PREFIX</string></array>
<key>Entitlements</key><dict>
<key>$1</key><string>PREFIX.dev.luneta.Luneta</string>
<key>$2</key><string>TEAM</string>
</dict>
</dict></plist>
EOF
    openssl smime -sign -binary -nodetach -outform DER -signer "$scratch/cert" -inkey "$scratch/key" \
        -in "$scratch/profile.plist" -out "$STORE_PROFILE"
}
both_identities="\"$STORE_APP_IDENTITY\" \"$STORE_INSTALLER_IDENTITY\""
write_profile application-identifier com.apple.developer.team-identifier
PATH="$scratch:$PATH" TEST_IDENTITIES=$both_identities expect_failure 'Wrong STORE_PROFILE' "$build" package
write_profile com.apple.application-identifier unrelated
PATH="$scratch:$PATH" TEST_IDENTITIES=$both_identities expect_failure 'Wrong STORE_PROFILE' "$build" package
write_profile com.apple.application-identifier com.apple.developer.team-identifier
PATH="$scratch:$PATH" TEST_IDENTITIES=$both_identities expect_failure 'Invalid STORE_PROFILE' "$build" package

app="$scratch/Luneta.app"
ditto "$root/build/store/Luneta.app" "$app"
check="$root/scripts/check-store-app.sh"
"$check" "$app"
for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "$key" -string invalid "$app/Contents/Info.plist"
    expect_failure "$key" "$check" "$app"
    cp "$root/Resources/Store-Info.plist" "$app/Contents/Info.plist"
done
mkdir "$app/Contents/Sparkle.framework"
expect_failure 'updater or framework files' "$check" "$app"
rmdir "$app/Contents/Sparkle.framework"
codesign --force --sign - "$app"
expect_failure 'not sandboxed' "$check" "$app"

cp "$STORE_PROFILE" "$app/Contents/embedded.provisionprofile"
sign_with_ids() {
    cp "$root/Resources/Store.entitlements" "$scratch/entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $1" \
        -c "Add :com.apple.developer.team-identifier string $2" "$scratch/entitlements"
    codesign --force --sign - --entitlements "$scratch/entitlements" "$app"
}
sign_with_ids PREFIX.dev.luneta.Luneta TEAM
"$check" "$app"
sign_with_ids PREFIX.dev.luneta.Other TEAM
expect_failure 'Signed com.apple.application-identifier' "$check" "$app"
sign_with_ids PREFIX.dev.luneta.Luneta OTHER
expect_failure 'Signed com.apple.developer.team-identifier' "$check" "$app"
codesign --force --sign - --entitlements "$root/Resources/Store.entitlements" "$app"
expect_failure 'Signed com.apple.application-identifier' "$check" "$app"
