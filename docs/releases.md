# Signed updates and releases

Luneta publishes a signed update feed, called an appcast, with each stable release.
The owner publishes the draft only after reviewing all three assets and completing installation acceptance.
The first updater-enabled release requires one manual installation for existing users.

## Owner-only signing key

The owner already generated the dedicated key under account `luneta-updates`.
Its private part remains in the owner's login Keychain.
Keep that key across releases.
The public part belongs in `SUPublicEDKey` in `Resources/Info.plist`.
Never substitute Sparkle's example key.

Only the owner performs these steps:

1. Download [Sparkle 2.10.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.1).
2. Review `.github/workflows/release.yml` and `scripts/generate-appcast.sh` before provisioning the secret.
3. Create a private temporary directory outside the repository with owner-only permissions.
4. Export the existing key using the command below in a private terminal.
5. Handle any Keychain prompt personally.
6. Open [Luneta's Actions secrets settings](https://github.com/tiago-peixoto/luneta/settings/secrets/actions).
7. Create the repository secret `SPARKLE_PRIVATE_KEY` from the exported file's contents.
8. Keep an encrypted recovery copy in an owner-controlled backup.
9. Remove the temporary unencrypted export after verifying the secret and backup.

```sh
./bin/generate_keys --account luneta-updates -x /ABSOLUTE/PRIVATE/DIRECTORY/luneta-updates.key
```

Do not run key generation again for routine releases.
Do not put the export in source control, chat, reports, screenshots, logs, or build artifacts.
Workers must never create, export, retrieve, inspect, or request the private key or secret value.
Losing this key can require a manual reinstall because public Luneta builds use ad hoc signing.
Ad hoc signing checks binary integrity without providing an Apple-certified developer identity.

The workflow checks for the secret before building or signing anything.
Only the tag-triggered release job receives it.
The generation step passes it through standard input using `--ed-key-file -` with shell tracing disabled.
The generator receives no key argument or key file, and its environment excludes the secret.
Pull request tests use public signatures and never invoke the generator with a key.

## Prepare a draft

1. Finish the owner acceptance record below before the first updater-enabled publication.
2. Set `CFBundleShortVersionString` to the release version in `Resources/Info.plist`.
3. Increase `CFBundleVersion` to a positive integer greater than the latest published build.
4. Review and merge the release changes through the normal pull request process.
5. Create and push the matching stable `vMAJOR.MINOR.PATCH` tag from the reviewed commit.
6. Wait for the tag-triggered Release workflow to finish.
7. Open the draft on [Luneta's releases page](https://github.com/tiago-peixoto/luneta/releases).
8. Confirm that it contains `Luneta.dmg`, `Luneta.dmg.sha256`, and `appcast.xml`.

These are owner release instructions, not authorization for a worker to create a tag, build, or release.
GitHub runs one release job at a time and keeps at most one more run pending.
When a newer tag arrives, GitHub cancels the older pending run, so the owner must re-run that tag's workflow.
The workflow creates a new draft and never overwrites an existing release.
A failed run after draft creation can leave a partial draft, which the owner must review before retrying.

Before the first publication, the build comparison starts at zero when no stable release exists.
For a legacy release without a feed, it reads `CFBundleVersion` from that tag's `Resources/Info.plist`.
Once a published tag requires signed feeds, a missing feed fails instead of falling back.
Published feeds must have valid signatures and positive integer build numbers.
Authentication, network, and parsing failures also stop the workflow.

The workflow verifies the ad hoc application, nested signatures, helpers, sandbox settings, architecture, and Sparkle version.
It checks the feed signature, archive signature, archive length, checksum, versions, download URL, and compatibility requirements.
The workflow downloads the draft assets and compares them with the locally validated bytes.
All signature verification uses only the public key.

The generator comes from the exact Sparkle 2.10.1 package resolved by the application build.
A fresh input directory contains only the finished DMG, a disk image containing Luneta.
The feed contains one full update, with delta updates and web release notes disabled.
The current compatibility floor remains macOS 15.0 on Apple silicon.
Before changing that floor, extend the feed to retain the last compatible release.
The current checks deliberately reject such a change.
Never edit the generated appcast by hand.

## Publish and check the public addresses

Only the owner publishes releases.
Workflow serialization does not serialize manual publication of drafts.
Publish drafts in increasing build order, and never make an older draft the latest release.
Treat published assets as immutable.
A corrected application needs a new version, build number, tag, and signatures.

1. Download all three draft assets into an empty local directory.
2. Mount the DMG and use its `Luneta.app` for the checks below.
3. Compile the public-key verifier from the reviewed release commit.
4. Run `preflight` immediately before publication to compare against the current latest build.
5. Run `draft` to verify the assets against the draft on GitHub.
6. Publish the draft as the latest stable release in GitHub.
7. Run `published` to verify the public feed address and its archive bytes.

Use the actual tag, application path, and downloaded asset directory:

```sh
swiftc scripts/verify-update-signature.swift -o /tmp/luneta-verify-update-signature
python3 scripts/release-checks.py preflight --tag vVERSION \
  --app /Volumes/Luneta/Luneta.app --verifier /tmp/luneta-verify-update-signature
python3 scripts/release-checks.py draft --tag vVERSION \
  --app /Volumes/Luneta/Luneta.app --verifier /tmp/luneta-verify-update-signature --assets /ABSOLUTE/ASSETS
python3 scripts/release-checks.py published --tag vVERSION \
  --app /Volumes/Luneta/Luneta.app --verifier /tmp/luneta-verify-update-signature --assets /ABSOLUTE/ASSETS
```

These read-only checks require an authenticated GitHub CLI, named `gh`, for private drafts and release metadata.
The `published` check fetches public assets without authentication.
It requires the tag to be the latest stable release.
It verifies that `https://github.com/tiago-peixoto/luneta/releases/latest/download/appcast.xml` resolves to the reviewed feed bytes.
The archive address must name the release tag, never `latest`.
If publication verification fails, stop announcing the update and investigate without replacing published bytes.

## Owner installation acceptance

Workers prepare the procedure and server, but the owner supplies signed fixtures and operates the application and macOS dialogs.
No worker creates a temporary signing key to bypass this boundary.
The fixture server never launches, installs, or signs an application.

Prepare two public-style ad hoc builds with increasing `CFBundleVersion` and the same owner public key.
Use the same Sparkle version and updater settings as production.
Set the acceptance builds' `SUFeedURL` to `http://127.0.0.1:8765/appcast.xml` before signing their bundles.
Keep these fixture builds separate from public release artifacts.
The owner signs the newer archive and feed using Sparkle 2.10.1 with `--download-url-prefix http://127.0.0.1:8765/`.
The owner also prepares a signed fixture for the installed build to test the up-to-date response.
Each fixture directory contains `appcast.xml` and `Luneta.dmg`.
Do not change a signed fixture's URLs afterward.

The owner installs the older fixture at `/Applications/Luneta.app` and saves a session containing screenshots, notes, comments, and a chosen folder.
Record a backup and a digest of the session files before each installation test.
Record the macOS version, both build numbers, ad hoc signature checks, and initial quarantine attributes.
Run the following server with the fixture directory and the installed application's public configuration:

```sh
python3 scripts/serve-update-fixtures.py --fixtures /ABSOLUTE/OWNER-SIGNED-FIXTURES \
  --public-key-plist /Applications/Luneta.app/Contents/Info.plist \
  --verifier /tmp/luneta-verify-update-signature --case valid
```

The server verifies both signatures before serving anything.
It binds only to `127.0.0.1` and logs every request to the terminal.
Stop it with Control-C between cases.
The altered cases change response bytes in memory and leave the original fixtures intact.
Use the same older installed build for each rejection test.
Perform the valid installation last, or restore the older fixture before repeating.

| Case | Owner action | Required observation |
| --- | --- | --- |
| First launch, second launch, idle | Start the server, launch twice, then annotate without checking for updates. | No update request and no automatic-check question. |
| Up to date | Serve the fixture matching the installed build with `--case valid`, then check manually. | Standard up-to-date result and no session change. |
| Offline | Stop the server and check manually. | Recoverable connection error and usable annotation. |
| Server failure | Serve with `--case offline` and check manually. | Recoverable HTTP 503 error and usable annotation. |
| Altered feed | Serve with `--case altered-feed` and check manually. | Rejection before showing update information, with no archive request. |
| Altered archive | Serve with `--case altered-archive`, then choose installation. | Signature rejection before extraction or replacement. |
| Duplicate check and overlay | Check while annotating, then try checking again. | Annotation stops, updater stays visible, and duplicate commands remain safe. |
| Valid newer build | Serve the newer fixture with `--case valid`, then install manually. | Download, verification, installation, relaunch, and preserved session contents. |
| Permissions after update | Capture again and open the saved folder after relaunch. | Record actual first-open, Screen Recording, and folder-access behavior. |

Repeat on macOS 15 and the current supported macOS release.
The owner handles every privacy, permission, and Keychain prompt personally.
Do not promise that a warning disappears until the record proves it.
Local fixtures establish installation behavior, while the separate publication check establishes GitHub delivery.

Save an owner-controlled acceptance record with these fields:

```text
Date and operator:
macOS version:
Older and newer commits, versions, build numbers:
Fixture archive SHA-256 hashes:
Initial quarantine attributes and signature verification results:
Each case: pass/fail, visible result, request log, session comparison:
Relaunch and installed build number:
First-open warning, Screen Recording, and folder-access outcomes:
Public latest-feed and tagged-archive checks:
Remaining failures and release decision:
```

## Validation and references

Run `python3 -m unittest discover -s Tests/ReleaseTests -v` on macOS for release-check tests.
They exercise public signature verification, tampering, build comparisons, missing secrets, metadata checks, and fixture responses.
They do not establish that an owner-signed Luneta update installs successfully.

[Sparkle's setup guide](https://sparkle-project.org/documentation/) documents build comparison, package tools, and automatic feed signing with `SURequireSignedFeed`.
[Publishing updates](https://sparkle-project.org/documentation/publishing/) documents archive signatures, disk images, and compatibility fields.
[Security settings](https://sparkle-project.org/documentation/customization/#security-settings) documents signed-feed verification and its failure expiration policy.
[Sparkle 2.10.1's generator](https://github.com/sparkle-project/Sparkle/blob/2.10.1/generate_appcast/main.swift) defines the options confirmed with `generate_appcast --help`.
[The signing implementation](https://github.com/sparkle-project/Sparkle/blob/2.10.1/common_cli/Signing.swift) defines the appended signature block checked without private keys.
[Apple's public-key API](https://developer.apple.com/documentation/cryptokit/curve25519/signing/publickey) documents Ed25519 signature verification.
[GitHub's release links](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) documents the stable latest-asset address.
