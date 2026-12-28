#!/usr/bin/env python3
"""Deliver one short-lived pairing through Mugshot's development app sandbox."""
import argparse
import base64
from pathlib import Path
import json
import os
import re
import subprocess
import tempfile
import time
from uuid import UUID, uuid4

DEV = "co.mugshot.app.dev"
DOMAIN = ["--domain-type", "appDataContainer", "--domain-identifier", DEV]


def destination(identifier):
    if not isinstance(identifier, UUID):
        raise ValueError("The handoff requires a new UUID.")
    return f"Library/Caches/MugshotReader-{str(identifier).upper()}.pair"


def minimum_build(data):
    fields = {"session", "posts", "expires"}
    if set(data) == fields and isinstance(data["posts"], list) and 1 <= len(data["posts"]) <= 24:
        return 42
    if set(data) == fields | {"shared"} and data["posts"] == []:
        shared = data["shared"]
        if isinstance(shared, dict) and set(shared) == {"key", "lookupKey"}:
            keys = {base64.b64decode(encoded, validate=True) for encoded in shared.values()}
            if len(keys) == 2 and all(len(key) == 32 for key in keys):
                return 43
    raise ValueError("Unsupported development pairing.")


def install(device, pair, resume=None):
    if not re.fullmatch(r"[a-fA-F0-9-]{20,42}", device):
        raise ValueError("Pass the paired device identifier from devicectl.")
    if (not pair.is_file() or pair.is_symlink() or pair.stat().st_mode & 0o077
            or pair.stat().st_size > 32768):
        raise ValueError("Use the private pairing created by the running reader.")
    content = pair.read_bytes()
    data = json.loads(content)
    minimum = minimum_build(data)
    if not 0 < data["expires"] - time.time() <= 21600:
        raise ValueError("Start a new development reader first.")
    UUID(data["session"])
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)

        def run(*arguments):
            output = tmp / "status.json"
            output.unlink(missing_ok=True)
            result = subprocess.run(["xcrun", "devicectl", "device", *arguments[:2], "--device", device,
                                     "--timeout", "45", "--json-output", output, *arguments[2:]],
                                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.PIPE, timeout=55)
            if result.returncode or not output.is_file():
                if re.search(rb"\b(?:locked|passcode)\b", result.stderr, re.I):
                    raise ValueError("Apple requires the paired phone to be unlocked.")
                raise ValueError(f"Device {arguments[0]} {arguments[1]} failed. Check the connection and lock state.")
            return json.loads(output.read_bytes())["result"]

        apps = run("info", "apps", "--bundle-id", DEV)["apps"]
        if (len(apps) != 1 or apps[0]["bundleIdentifier"] != DEV or not apps[0]["builtByDeveloper"]
                or int(apps[0]["bundleVersion"]) < minimum):
            raise ValueError("Install the paired development build first.")
        # CoreDevice only exposes Library, Documents and tmp. The Mac never
        # selects an app-group owner or needs their account identifier.
        identifier = uuid4() if resume is None else resume
        path = destination(identifier)
        if resume is None:
            source = tmp / "input"
            source.write_bytes(content)
            run("copy", "to", *DOMAIN, "--source", source, "--destination", path)
        run("copy", "from", *DOMAIN, "--source", path, "--destination", tmp / "copy")
        if (tmp / "copy").read_bytes() != content:
            raise ValueError("The staging file did not verify.")
        print("Verified delivery to the development app. Starting Mugshot.", flush=True)
        try:
            run("process", "launch", "--activate", "--terminate-existing", DEV,
                "--connect-social-reader=" + str(identifier).upper())
        except ValueError as error:
            if type(error) is not ValueError:
                raise
            raise ValueError(f"{error} Retry this command with --resume {str(identifier).upper()}") from error
        print("Check the foreground reader for a successful connection.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--pair", type=Path, required=True)
    parser.add_argument("--resume", type=UUID, help="Verify a staged handoff again after a failed launch")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        install(args.device, args.pair, args.resume)
    except (ValueError, OSError, KeyError, TypeError, subprocess.TimeoutExpired) as error:
        parser.error(str(error) if type(error) is ValueError else "Could not verify a development pairing.")
