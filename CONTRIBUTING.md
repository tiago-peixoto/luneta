# Contributing to Luneta

Thank you for helping.
This guide covers how to build Luneta, how to test it, and what a pull request needs.

## Requirements

- macOS 15 or later.
- Xcode 26 or later, which has Swift 6 and the `actool` that compiles `Resources/Luneta.icon`.

## Build and run

```sh
scripts/build-app.sh   # builds and signs build/Luneta.app
open build/Luneta.app
```

`scripts/build-app.sh` signs with the first Apple Development certificate in your keychain.
Without one, it signs ad hoc, and macOS asks for the Screen Recording permission again after each rebuild.
Set `CODE_SIGN_IDENTITY=-` to select ad hoc signing explicitly, as the public release workflow does.
The build embeds Sparkle and verifies the signatures of the application and its nested helpers.

### The Mac App Store build

```sh
scripts/build-app.sh store   # builds and signs build/store/Luneta.app
```

This build leaves out what the store refuses: Sparkle and the sandbox exceptions.
It also leaves out **Quit and reopen**, as a caution.
App Review Guideline 2.4.5(iii) forbids processes that keep running without consent after the person quits the app.
A click on that button may count as consent, but this build avoids the question.
It asks for an image folder on first launch, because its sandbox opens only folders the person picks.
Code for the direct download alone goes inside `#if DirectDownload`, a package trait (a named build option) that is on by default.
The store build turns that trait off with `--disable-default-traits`.
It uses `Resources/Store-Info.plist` and `Resources/Store.entitlements`, so change shared `Info.plist` values in both files.
`scripts/check-store-app.sh` fails the build when the app breaks a store rule, for example when an updater or a sandbox exception is back.
The comment at the top of that script says what else it checks.
`scripts/build-app.sh store` signs for this Mac only, not for the store.

### Package for the Mac App Store

Copy both full names from `security find-identity -v` and use the [Mac App Store Connect profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/) for `dev.luneta.Luneta`.

```sh
export STORE_APP_IDENTITY='Apple Distribution: Example (TEAMID)'
export STORE_INSTALLER_IDENTITY='3rd Party Mac Developer Installer: Example (TEAMID)'
export STORE_PROFILE='/path/to/Luneta.provisionprofile'
scripts/build-app.sh package
```

The script checks the [signed app](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac) and the [installer package](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) locally.
It writes `build/store/Luneta.pkg` without uploading it.
TestFlight requires a profile, so the script signs the app with the application and team identifiers from that profile ([TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)).

### One copy at a time

Luneta runs as one copy at a time, because copies share one image folder and the Control-Option-A shortcut.
Quit any other copy, for example an older build, before you open a new build.
Otherwise the new copy says where the other copy runs from and quits.

## Test

```sh
swift test
swift test --disable-default-traits --scratch-path .build/store   # the store build
```

GitHub Actions runs both commands, the release-check tests in `Tests/ReleaseTests` and both builds on every pull request.
Still run both commands on your Mac before you open a pull request.

`swift test --filter UpdateTests` checks updater configuration, menu availability and the missing-key guard.
These tests do not cover full application launch or signed installation.
Those acceptance checks still require signed fixtures before release.
See [signed updates and releases](docs/releases.md) for the owner-only secret procedure, publication checks, and installation acceptance.

## Pull requests

- Keep one change per pull request.
- Say why the change is needed, not only what it does.
- Add or update a test for any change in behaviour that a unit test can check.
- Update `README.md` when the change alters what a user sees or does.

## Privacy

Luneta does not upload screenshots, notes or comments.
The main process runs in the App Sandbox without network access.
The rest of this section is about the direct download, because the store build has no updater.
Sparkle's downloader helper can connect to GitHub and its download providers for updates the user requests.
The prebuilt downloader helper is not sandboxed, so its network access is not technically restricted to GitHub.
Keep automatic checks, automatic installation, system profiling and web release notes disabled.
Do not send session content, paths or custom feed parameters to the updater.
The `SUPublicEDKey` value in `Resources/Info.plist` contains the owner's public update key and enables updater creation.
Validate signed updates and installation before publishing an updater-enabled release.
The updater configuration follows [Sparkle's customization guide](https://sparkle-project.org/documentation/customization/).
The helper configuration follows [Sparkle's sandbox guide](https://sparkle-project.org/documentation/sandboxing/).
A change that adds a network call, or that adds the network entitlement to either entitlements file, must say so in the pull request description.

Pull requests and issues are public.
Do not attach screenshots or recordings that show private content.

## Reporting bugs and vulnerabilities

Report bugs and feature ideas with the issue forms on GitHub.
Report vulnerabilities privately, as `SECURITY.md` describes.

## Licence

Luneta is under the MIT licence in `LICENSE`.
By contributing, you agree that your contribution is under the same licence.
