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

Luneta runs as one copy at a time, because copies share one image folder and the Control-Option-A shortcut.
Quit any other copy, for example an older build, before you open a new build.
Otherwise the new copy says where the other copy runs from and quits.

## Test

```sh
swift test
```

GitHub Actions runs `swift test` and `scripts/build-app.sh` on every pull request.
Still run `swift test` on your Mac before you open a pull request.

`swift test --filter UpdateTests` checks updater configuration, menu availability and the missing-key guard.
The keyless startup test accepts `LUNETA_TEST_UPDATE_FEED_URL` for a local request recorder.
Run that test in two fresh processes against the recorder to check first and second startup without a key.
This covers updater startup, not full application launch or signed installation.
Those acceptance checks still require the owner's key and signed fixtures before release.

## Pull requests

- Keep one change per pull request.
- Say why the change is needed, not only what it does.
- Add or update a test for any change in behaviour that a unit test can check.
- Update `README.md` when the change alters what a user sees or does.

## Privacy

Luneta does not upload screenshots, notes or comments.
The main process runs in the App Sandbox without network access.
Sparkle's downloader helper can connect to GitHub and its download providers for updates the user requests.
The prebuilt downloader helper is not sandboxed, so its network access is not technically restricted to GitHub.
Keep automatic checks, automatic installation, system profiling and web release notes disabled.
Do not send session content, paths or custom feed parameters to the updater.
The empty `SUPublicEDKey` value in `Resources/Info.plist` keeps the updater uncreated and both commands disabled until the owner supplies the key.
After the owner fills that value, validate signed updates and installation before publishing an updater-enabled release.
The updater configuration follows [Sparkle's customization guide](https://sparkle-project.org/documentation/customization/).
The helper configuration follows [Sparkle's sandbox guide](https://sparkle-project.org/documentation/sandboxing/).
A change that adds a network call, or that adds the network entitlement to `Resources/Luneta.entitlements`, must say so in the pull request description.

Pull requests and issues are public.
Do not attach screenshots or recordings that show private content.

## Reporting bugs and vulnerabilities

Report bugs and feature ideas with the issue forms on GitHub.
Report vulnerabilities privately, as `SECURITY.md` describes.

## Licence

Luneta is under the MIT licence in `LICENSE`.
By contributing, you agree that your contribution is under the same licence.
