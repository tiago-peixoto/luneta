import base64
import hashlib
import importlib.util
import json
import os
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


checks = load("checks", "release-checks.py")
server = load("server", "serve-update-fixtures.py")
PUBLIC_KEY = "eRFPLZuNM6m8bltmtpPX4fzKbufI1z6rKJHtgIIsllk="


class ReleaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scratch = tempfile.TemporaryDirectory()
        cls.verifier = Path(cls.scratch.name) / "verify"
        subprocess.run(["swiftc", str(ROOT / "scripts/verify-update-signature.swift"), "-o", str(cls.verifier)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.scratch.cleanup()

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)

    def test_real_public_feed_signature_and_tampering(self):
        source = Path(__file__).parent / "fixtures/sparkle-signed-appcast.xml"
        self.assertTrue(checks.signed_feed(source, PUBLIC_KEY, self.verifier))
        for data in (source.read_bytes().replace(b"Changelog", b"Changel0g"),
                     source.read_bytes() + b" ", source.read_bytes().replace(b"length: 2763", b"length: 2762")):
            with self.subTest(data_length=len(data)):
                altered = self.directory / "altered.xml"
                altered.write_bytes(data)
                with self.assertRaises((ValueError, subprocess.CalledProcessError)):
                    checks.signed_feed(altered, PUBLIC_KEY, self.verifier)

    def test_wrong_public_key_rejected(self):
        source = Path(__file__).parent / "fixtures/sparkle-signed-appcast.xml"
        with self.assertRaises(subprocess.CalledProcessError):
            checks.signed_feed(source, base64.b64encode(bytes(32)).decode(), self.verifier)

    def test_archive_signature_public_rfc8032_vector(self):
        # RFC 8032 section 7.1, TEST 2: public key, message, and signature only.
        key = bytes.fromhex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")
        signature = bytes.fromhex("92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da"
                                  "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")
        archive = self.directory / "archive"
        archive.write_bytes(bytes.fromhex("72"))
        checks.verify(self.verifier, base64.b64encode(key).decode(), base64.b64encode(signature).decode(), archive, 1)
        archive.write_bytes(bytes.fromhex("73"))
        with self.assertRaises(subprocess.CalledProcessError):
            checks.verify(self.verifier, base64.b64encode(key).decode(), base64.b64encode(signature).decode(), archive, 1)

    def test_signing_guard_rejects_missing_secret_and_pull_request(self):
        for event, ref, expected in (("push", "refs/tags/v1.0.0", "SPARKLE_PRIVATE_KEY is absent"),
                                     ("pull_request", "refs/pull/1/merge", "only in the tag-triggered")):
            env = {"PATH": os.environ["PATH"], "GITHUB_EVENT_NAME": event, "GITHUB_REF": ref}
            result = subprocess.run([str(ROOT / "scripts/generate-appcast.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn(expected, result.stderr)

    def test_build_numbers_reject_invalid_input(self):
        self.assertEqual(checks.build_number("12"), 12)
        for value in (None, "", "0", "-1", "1.2", "abc", "01"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                checks.build_number(value)

    def test_no_public_release_bootstrap_and_legacy_fallback(self):
        self.assertEqual(checks.previous_build(None, PUBLIC_KEY, self.verifier), 0)
        release = {"tag_name": "v0.1.0", "assets": []}
        with patch.object(checks, "run", return_value=plistlib.dumps({"CFBundleVersion": "4"})):
            self.assertEqual(checks.previous_build(release, PUBLIC_KEY, self.verifier), 4)
        for info in ({"CFBundleVersion": "4", "SURequireSignedFeed": True}, {}):
            with patch.object(checks, "run", return_value=plistlib.dumps(info)), self.assertRaises(ValueError):
                checks.previous_build(release, PUBLIC_KEY, self.verifier)

    def test_listing_failure_does_not_become_bootstrap(self):
        with patch.object(checks, "run", side_effect=subprocess.CalledProcessError(1, "gh")):
            with self.assertRaises(subprocess.CalledProcessError):
                checks.latest_release()
        with patch.object(checks, "run", return_value=json.dumps([[{"draft": True, "prerelease": False}]]).encode()):
            self.assertIsNone(checks.latest_release())

    def test_build_must_strictly_increase(self):
        for current, previous, allowed in (("5", 4, True), ("4", 4, False), ("3", 4, False)):
            with self.subTest(current=current), patch.object(checks, "latest_release"), patch.object(checks, "previous_build", return_value=previous):
                info = {"CFBundleVersion": current, "SUPublicEDKey": PUBLIC_KEY}
                if allowed:
                    checks.check_newer(info, self.verifier)
                else:
                    with self.assertRaisesRegex(ValueError, "must exceed"):
                        checks.check_newer(info, self.verifier)

    def artifact_fixture(self):
        info = {"CFBundleVersion": "2", "CFBundleShortVersionString": "0.2.0",
                "LSMinimumSystemVersion": "15.0", "SUPublicEDKey": PUBLIC_KEY}
        xml = f'''<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
<title>Version 0.2.0</title><sparkle:version>2</sparkle:version>
<sparkle:shortVersionString>0.2.0</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
<enclosure url="{checks.DOWNLOAD}v0.2.0/Luneta.dmg" length="7" sparkle:edSignature="{'A' * 86}=="/>
</item></channel></rss>'''.encode()
        (self.directory / "Luneta.dmg").write_bytes(b"archive")
        checksum = hashlib.sha256(b"archive").hexdigest()
        (self.directory / "Luneta.dmg.sha256").write_text(f"{checksum}  Luneta.dmg\n")
        return info, xml

    def write_feed(self, xml):
        (self.directory / "appcast.xml").write_bytes(xml + b'<!-- sparkle-signatures:\nedSignature: ' +
            b'A' * 86 + b'==\nlength: ' + str(len(xml)).encode() + b'\n-->\n')

    def test_artifact_metadata_contract(self):
        info, xml = self.artifact_fixture()
        # Signature verification has real public-vector tests above; isolate the metadata contract here.
        with patch.object(checks, "verify"):
            self.write_feed(xml)
            checks.check_artifacts(info, "v0.2.0", self.directory, self.verifier)
            for before, after in ((b">2<", b">1<"), (b">0.2.0<", b">0.1.0<"),
                                  (b">15.0<", b">16.0<"), (b">arm64<", b">x86_64<"),
                                  (b'length="7"', b'length="8"'), (b"/v0.2.0/", b"/latest/"),
                                  (b"</item>", b"<sparkle:deltas/></item>")):
                with self.subTest(change=after), self.assertRaises(ValueError):
                    self.write_feed(xml.replace(before, after))
                    checks.check_artifacts(info, "v0.2.0", self.directory, self.verifier)
            self.write_feed(xml)
            (self.directory / "Luneta.dmg.sha256").write_text("incorrect\n")
            with self.assertRaisesRegex(ValueError, "checksum"):
                checks.check_artifacts(info, "v0.2.0", self.directory, self.verifier)

    def test_remote_assets_must_match_and_publication_must_be_latest(self):
        info, xml = self.artifact_fixture()
        self.write_feed(xml)
        release = {"tag_name": "v0.2.0", "draft": False, "prerelease": False,
                   "assets": [{"name": name} for name in checks.ASSETS]}

        def download(url, path):
            path.write_bytes((self.directory / path.name).read_bytes())

        with patch.object(checks, "releases", return_value=[release]), patch.object(checks, "fetch", side_effect=download), patch.object(checks, "verify"):
            with patch.object(checks, "latest_release", return_value={"tag_name": "v0.2.0"}):
                checks.check_remote(info, "v0.2.0", self.directory, self.verifier, True)
            for latest in (None, {"tag_name": "v0.3.0"}):
                with patch.object(checks, "latest_release", return_value=latest), self.assertRaisesRegex(ValueError, "latest"):
                    checks.check_remote(info, "v0.2.0", self.directory, self.verifier, True)
            with patch.object(checks, "latest_release", return_value={"tag_name": "v0.2.0"}), patch.object(checks, "fetch", side_effect=lambda url, path: path.write_bytes(b"wrong")):
                with self.assertRaisesRegex(ValueError, "bytes differ"):
                    checks.check_remote(info, "v0.2.0", self.directory, self.verifier, True)
            release["assets"].pop()
            with self.assertRaisesRegex(ValueError, "three update assets"):
                checks.check_remote(info, "v0.2.0", self.directory, self.verifier, True)

    def test_draft_release_is_found_through_the_release_list(self):
        info, xml = self.artifact_fixture()
        self.write_feed(xml)
        draft = {"tag_name": "v0.2.0", "draft": True, "prerelease": False,
                 "assets": [{"name": name} for name in checks.ASSETS]}
        listing = json.dumps([[{"tag_name": "v0.1.0", "draft": False, "prerelease": False, "assets": []}, draft]]).encode()

        def run(*args):
            if args[:2] == ("gh", "api"):
                return listing
            directory = Path(args[args.index("--dir") + 1])
            for name in checks.ASSETS:
                (directory / name).write_bytes((self.directory / name).read_bytes())
            return b""

        with patch.object(checks, "run", side_effect=run), patch.object(checks, "verify"):
            checks.check_remote(info, "v0.2.0", self.directory, self.verifier, False)
            with self.assertRaisesRegex(ValueError, "publication state"):
                checks.check_remote(info, "v0.2.0", self.directory, self.verifier, True)
            with self.assertRaisesRegex(ValueError, "exactly one release"):
                checks.check_remote(info, "v0.3.0", self.directory, self.verifier, False)

    def test_fixture_cases_preserve_originals(self):
        feed, archive = b"<title>Update</title>", b"archive"
        self.assertEqual(server.response_bytes("valid", "/appcast.xml", feed, archive), (200, feed))
        self.assertNotEqual(server.response_bytes("altered-feed", "/appcast.xml", feed, archive)[1], feed)
        changed = server.response_bytes("altered-archive", "/Luneta.dmg", feed, archive)[1]
        self.assertNotEqual(changed, archive)
        self.assertEqual(len(changed), len(archive))
        self.assertEqual(server.response_bytes("offline", "/appcast.xml", feed, archive)[0], 503)
        self.assertEqual(server.response_bytes("valid", "/unknown", feed, archive)[0], 404)


if __name__ == "__main__":
    unittest.main()
