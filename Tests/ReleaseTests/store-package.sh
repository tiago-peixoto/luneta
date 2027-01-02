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
[ "$*" = 'find-identity -v' ] || exit 1
echo "$TEST_IDENTITIES"
EOF
chmod +x "$scratch/security"
PATH="$scratch:$PATH" TEST_IDENTITIES='' expect_failure 'Missing Apple Distribution' "$build" package
PATH="$scratch:$PATH" TEST_IDENTITIES="  1) 0000000000000000000000000000000000000000 \"$STORE_APP_IDENTITY\"" \
    expect_failure 'Missing Mac Installer Distribution' "$build" package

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
