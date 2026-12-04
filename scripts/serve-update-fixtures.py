#!/usr/bin/env python3
"""Serve owner-signed fixtures on loopback; never install, launch, or sign an app."""
import argparse
import importlib.util
import plistlib
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

spec = importlib.util.spec_from_file_location("release_checks", Path(__file__).with_name("release-checks.py"))
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)


def response_bytes(case, path, feed, archive):
    if case == "offline":
        return 503, b"Fixture service unavailable\n"
    if path == "/appcast.xml":
        if case == "altered-feed":
            feed = feed.replace(b"<title>", b"<title>Altered ", 1)
        return 200, feed
    if path == "/Luneta.dmg":
        if case == "altered-archive":
            archive = bytes([archive[0] ^ 1]) + archive[1:]
        return 200, archive
    return 404, b"Not found\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures", type=Path, required=True)
    parser.add_argument("--public-key-plist", type=Path, required=True)
    parser.add_argument("--verifier", type=Path, required=True)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--case", choices=("valid", "altered-feed", "altered-archive", "offline"), default="valid")
    args = parser.parse_args()
    info = plistlib.loads(args.public_key_plist.read_bytes())
    key = checks.public_key(info)
    feed_path = args.fixtures / "appcast.xml"
    archive_path = args.fixtures / "Luneta.dmg"
    items = checks.signed_feed(feed_path, key, args.verifier)
    checks.require(len(items) == 1, "Fixture must contain one update")
    enclosure = items[0].find("enclosure")
    checks.require(enclosure is not None, "Fixture has no archive")
    checks.require(enclosure.get("url") == f"http://127.0.0.1:{args.port}/Luneta.dmg", "Fixture must use this loopback archive URL")
    length = archive_path.stat().st_size
    checks.require(length > 0 and enclosure.get("length") == str(length), "Fixture archive length mismatch")
    checks.verify(args.verifier, key, enclosure.get(checks.SPARKLE + "edSignature", ""), archive_path, length)
    feed, archive = feed_path.read_bytes(), archive_path.read_bytes()
    checks.require(b"<title>" in feed, "Fixture needs a title for the alteration test")

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            status, body = response_bytes(args.case, self.path, feed, archive)
            self.send_response(status)
            self.send_header("Content-Type", "application/xml" if self.path == "/appcast.xml" else "application/octet-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    print(f"Serving {args.case} at http://127.0.0.1:{args.port}/appcast.xml; Control-C stops the server", flush=True)
    with HTTPServer(("127.0.0.1", args.port), Handler) as server:
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
