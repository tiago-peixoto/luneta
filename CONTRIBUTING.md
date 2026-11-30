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

## Pull requests

- Keep one change per pull request.
- Say why the change is needed, not only what it does.
- Add or update a test for any change in behaviour that a unit test can check.
- Update `README.md` when the change alters what a user sees or does.

## Privacy

Luneta makes no network calls.
The App Sandbox runs it without the network entitlement, so macOS refuses any outgoing connection.
A change that adds a network call, or that adds the network entitlement to `Resources/Luneta.entitlements`, must say so in the pull request description.

Pull requests and issues are public.
Do not attach screenshots or recordings that show private content.

## Reporting bugs and vulnerabilities

Report bugs and feature ideas with the issue forms on GitHub.
Report vulnerabilities privately, as `SECURITY.md` describes.

## Licence

Luneta is under the MIT licence in `LICENSE`.
By contributing, you agree that your contribution is under the same licence.
