#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Vitalik Makhnev
# SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0
"""Sign the final DMG's update metadata with the edition's release key."""

import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from release_metadata import read_metadata

OPENSSL = "/usr/bin/openssl"
MANIFEST_NAME = "LanguageSwitcher-update.json"
MAX_DMG_BYTES = 100_000_000
MAX_ENVELOPE_BYTES = 16_384


def release_payload(app, dmg, tag):
    version, build = read_metadata(app, tag)
    digest = hashlib.sha256()
    size = 0
    with dmg.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            size += len(chunk)
            if size > MAX_DMG_BYTES:
                raise ValueError(f"Update DMG exceeds {MAX_DMG_BYTES} bytes: {dmg.name}")
            digest.update(chunk)
    if not size:
        raise ValueError(f"Update DMG is empty: {dmg.name}")
    return {
        "format": 1,
        "version": version,
        "build": build,
        "dmg": {"bytes": size, "sha256": digest.hexdigest()},
    }


def sign_and_verify(manifest, key, certificate):
    signature = subprocess.run(
        [OPENSSL, "dgst", "-sha256", "-sign", str(key), "-sigopt", "rsa_padding_mode:pkcs1"],
        input=manifest, stdout=subprocess.PIPE, check=True,
    ).stdout
    with TemporaryDirectory() as directory:
        root = Path(directory)
        public_key = root / "release-public-key.pem"
        signature_file = root / "manifest.signature"
        public_key.write_bytes(subprocess.check_output(
            [OPENSSL, "x509", "-in", str(certificate), "-pubkey", "-noout"],
        ))
        signature_file.write_bytes(signature)
        subprocess.run(
            [OPENSSL, "dgst", "-sha256", "-verify", str(public_key), "-signature", str(signature_file),
             "-sigopt", "rsa_padding_mode:pkcs1"],
            input=manifest, check=True,
        )
    return signature


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--dmg", type=Path, required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--key", type=Path, required=True)
    parser.add_argument("--certificate", type=Path, required=True)
    args = parser.parse_args()

    try:
        payload = release_payload(args.app, args.dmg, args.tag)
        manifest = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
        signature = sign_and_verify(manifest, args.key, args.certificate)
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Could not sign update manifest: {error}\n")
    envelope = {
        "manifest": base64.b64encode(manifest).decode("ascii"),
        "signature": base64.b64encode(signature).decode("ascii"),
    }
    encoded = (json.dumps(envelope) + "\n").encode("utf-8")
    if len(encoded) > MAX_ENVELOPE_BYTES:
        parser.exit(1, f"Update manifest exceeds {MAX_ENVELOPE_BYTES} bytes.\n")
    args.dmg.with_name(MANIFEST_NAME).write_bytes(encoded)


if __name__ == "__main__":
    main()
