#!/usr/bin/env python3
"""Validate release inputs and downloaded assets without accessing private keys."""
import argparse
import base64
import hashlib
import json
import plistlib
import re
import subprocess
import tempfile
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

REPO = "tiago-peixoto/luneta"
DOWNLOAD = f"https://github.com/{REPO}/releases/download/"
FEED = f"https://github.com/{REPO}/releases/latest/download/appcast.xml"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
ASSETS = {"Luneta.dmg", "Luneta.dmg.sha256", "appcast.xml"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args):
    return subprocess.check_output(args)


def build_number(value):
    require(isinstance(value, str) and re.fullmatch(r"[1-9][0-9]*", value),
            "CFBundleVersion must be a positive integer")
    return int(value)


def public_key(info):
    key = info.get("SUPublicEDKey", "")
    require(len(base64.b64decode(key, validate=True)) == 32, "SUPublicEDKey must contain the owner's public key")
    return key


def verify(verifier, key, signature, path, length):
    require(len(base64.b64decode(signature, validate=True)) == 64, "Invalid Ed25519 signature encoding")
    subprocess.run([str(verifier), key, signature, str(path), str(length)], check=True)


def signed_feed(path, key, verifier):
    data = path.read_bytes()
    # Sparkle 2.10.1 common_cli/Signing.swift appends this block to the signed bytes.
    block = re.search(rb'<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/=]+)\nlength: ([0-9]+)\n-->\n\Z', data)
    require(block is not None, "Missing Sparkle feed signature block")
    require(int(block[2]) == block.start(), "Feed signed length does not match its bytes")
    verify(verifier, key, block[1].decode(), path, block.start())
    root = ET.fromstring(data[:block.start()])
    items = root.findall("./channel/item")
    require(root.tag == "rss" and items, "Appcast has no update items")
    return items


def check_bundle(app, tag):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(tag == "v" + info["CFBundleShortVersionString"], "Tag does not match CFBundleShortVersionString")
    require(re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag), "Only stable vMAJOR.MINOR.PATCH tags are supported")
    build_number(info["CFBundleVersion"])
    public_key(info)
    require(info["CFBundleIdentifier"] == "dev.luneta.Luneta", "Unexpected bundle identifier")
    require(info.get("SUFeedURL") == FEED, "Unexpected SUFeedURL")
    require(info.get("LSMinimumSystemVersion") == "15.0", "Support changes require retaining compatible feed history")
    for name in ("SUEnableInstallerLauncherService", "SUEnableDownloaderService",
                 "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed"):
        require(info.get(name) is True, f"{name} must be enabled")
    for name in ("SUEnableAutomaticChecks", "SUAutomaticallyUpdate", "SUAllowsAutomaticUpdates",
                 "SUEnableSystemProfiling", "SUShowReleaseNotes"):
        require(info.get(name) is False, f"{name} must be disabled")
    require(info.get("SUSignedFeedFailureExpirationInterval") == 0, "Signed feed fallback must remain disabled")
    run("codesign", "--verify", "--deep", "--strict", str(app))
    signature = subprocess.run(["codesign", "-dv", str(app)], capture_output=True, check=True)
    require(b"Signature=adhoc" in signature.stderr.splitlines(), "Public application must be signed ad hoc")
    entitlements = plistlib.loads(run("codesign", "-d", "--entitlements", "-", "--xml", str(app)))
    require(entitlements.get("com.apple.security.app-sandbox") is True, "Main application must be sandboxed")
    require("com.apple.security.network.client" not in entitlements, "Main application must not have network access")
    require(set(entitlements.get("com.apple.security.temporary-exception.mach-lookup.global-name", [])) ==
            {"dev.luneta.Luneta-spks", "dev.luneta.Luneta-spki"}, "Missing Sparkle helper communication entitlements")
    framework = app / "Contents/Frameworks/Sparkle.framework/Versions/B"
    framework_info = plistlib.loads((framework / "Resources/Info.plist").read_bytes())
    require(framework_info["CFBundleShortVersionString"] == "2.10.1", "Sparkle must remain pinned to 2.10.1")
    for helper in ("Installer", "Downloader"):
        require((framework / f"XPCServices/{helper}.xpc/Contents/MacOS/{helper}").is_file(), f"Missing {helper} helper")
    executable = str(app / "Contents/MacOS/Luneta")
    require(run("lipo", "-archs", executable).strip() == b"arm64", "Release must contain only arm64 code")
    require(b"@rpath/Sparkle.framework/Versions/B/Sparkle" in run("otool", "-L", executable), "Missing Sparkle linkage")
    require(b"@executable_path/../Frameworks" in run("otool", "-l", executable), "Missing framework runtime search path")
    return info


def gh_json(endpoint):
    return json.loads(run("gh", "api", endpoint))


def releases():
    pages = json.loads(run("gh", "api", f"repos/{REPO}/releases?per_page=100", "--paginate", "--slurp"))
    return [release for page in pages for release in page]


def latest_release():
    published = [r for r in releases() if not r["draft"] and not r["prerelease"]]
    if not published:
        return None
    return gh_json(f"repos/{REPO}/releases/latest")


def fetch(url, path):
    require(url.startswith("https://"), "Release downloads must use HTTPS")
    with urllib.request.urlopen(url, timeout=60) as response:
        with path.open("wb") as output:
            while chunk := response.read(1024 * 1024):
                output.write(chunk)


def previous_build(release, key, verifier):
    if release is None:
        return 0
    names = [asset["name"] for asset in release["assets"]]
    if "appcast.xml" in names:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            fetch(DOWNLOAD + urllib.parse.quote(release["tag_name"], safe="") + "/appcast.xml", path)
            return max(build_number(item.findtext(SPARKLE + "version")) for item in signed_feed(path, key, verifier))
    tag = urllib.parse.quote(release["tag_name"], safe="")
    info = plistlib.loads(run("gh", "api", f"repos/{REPO}/contents/Resources/Info.plist?ref={tag}",
                             "--header", "Accept: application/vnd.github.raw+json"))
    require(not info.get("SURequireSignedFeed"), "Published updater release is missing appcast.xml; refusing bootstrap fallback")
    return build_number(info.get("CFBundleVersion"))


def check_newer(info, verifier):
    previous = previous_build(latest_release(), public_key(info), verifier)
    require(build_number(info["CFBundleVersion"]) > previous,
            f"CFBundleVersion must exceed latest published build {previous}")
    print(f"Build {info['CFBundleVersion']} exceeds published build {previous}")


def check_artifacts(info, tag, directory, verifier):
    items = signed_feed(directory / "appcast.xml", public_key(info), verifier)
    require(len(items) == 1, "Expected exactly one full update")
    item = items[0]
    for name, value in (("version", info["CFBundleVersion"]),
                        ("shortVersionString", info["CFBundleShortVersionString"]),
                        ("minimumSystemVersion", info["LSMinimumSystemVersion"]),
                        ("hardwareRequirements", "arm64")):
        require(item.findtext(SPARKLE + name) == value, f"Appcast {name} does not match the application")
    require(item.find(SPARKLE + "deltas") is None, "Delta updates are disabled")
    require(item.find(SPARKLE + "releaseNotesLink") is None and item.find("description") is None,
            "Web release notes are disabled")
    enclosures = item.findall("enclosure")
    require(len(enclosures) == 1, "Expected one update archive")
    enclosure = enclosures[0]
    require(enclosure.get("url") == DOWNLOAD + tag + "/Luneta.dmg", "Archive URL must name this immutable tagged release")
    archive = directory / "Luneta.dmg"
    length = archive.stat().st_size
    require(length > 0 and enclosure.get("length") == str(length), "Archive length does not match")
    verify(verifier, public_key(info), enclosure.get(SPARKLE + "edSignature", ""), archive, length)
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    require((directory / "Luneta.dmg.sha256").read_text() == f"{checksum}  Luneta.dmg\n", "Archive checksum does not match")


def check_remote(info, tag, directory, verifier, published):
    matches = [release for release in releases() if release["tag_name"] == tag]
    require(len(matches) == 1, "Expected exactly one release for the tag")
    release = matches[0]
    require(release["draft"] is not published and not release["prerelease"], "Unexpected release publication state")
    require({asset["name"] for asset in release["assets"]} == ASSETS, "Release must contain exactly the three update assets")
    with tempfile.TemporaryDirectory() as temporary:
        downloaded = Path(temporary)
        if published:
            latest = latest_release()
            require(latest is not None and latest["tag_name"] == tag, "Release is not the latest stable release")
            for name in ASSETS:
                fetch(FEED if name == "appcast.xml" else DOWNLOAD + tag + "/" + name, downloaded / name)
        else:
            run("gh", "release", "download", tag, "--repo", REPO, "--dir", str(downloaded))
        for name in ASSETS:
            require((downloaded / name).read_bytes() == (directory / name).read_bytes(), f"Published or uploaded bytes differ: {name}")
        check_artifacts(info, tag, downloaded, verifier)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("preflight", "artifacts", "draft", "published"))
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--verifier", type=Path, required=True)
    parser.add_argument("--assets", type=Path)
    args = parser.parse_args()
    try:
        info = check_bundle(args.app, args.tag)
        if args.mode == "preflight":
            check_newer(info, args.verifier)
        else:
            require(args.assets is not None, "--assets is required")
            check_artifacts(info, args.tag, args.assets, args.verifier)
            if args.mode in ("draft", "published"):
                check_remote(info, args.tag, args.assets, args.verifier, args.mode == "published")
        print(f"Release {args.mode} checks passed")
    except (ValueError, KeyError, OSError, ET.ParseError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Release check failed: {error}\n")


if __name__ == "__main__":
    main()
