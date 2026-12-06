#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Vitalik Makhnev
# SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0
"""Verify that a release tag, built app and published build numbers agree."""

import argparse
from pathlib import Path
import plistlib
import re
import subprocess

PROJECT = "LanguageSwitcher.xcodeproj/project.pbxproj"
VERSION_COMPONENT = r"(0|[1-9][0-9]{0,18})"
RELEASE_TAG = re.compile(r"v" + r"\.".join([VERSION_COMPONENT] * 3))
MAX_VERSION_NUMBER = 2**63 - 1


def version_numbers(tag):
    match = RELEASE_TAG.fullmatch(tag)
    if not match:
        return None
    version = tuple(int(part) for part in match.groups())
    return version if all(part <= MAX_VERSION_NUMBER for part in version) else None


def build_number(value):
    build = str(value)
    if not re.fullmatch(r"[0-9]{1,19}", build) or not 1 <= int(build) <= MAX_VERSION_NUMBER:
        raise ValueError(f"Invalid app build number: {build}")
    return int(build)


def read_metadata(app, tag):
    if version_numbers(tag) is None:
        raise ValueError(f"Release tag must use vMAJOR.MINOR.PATCH: {tag}")
    with (app / "Contents" / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    version = info["CFBundleShortVersionString"]
    if tag != f"v{version}":
        raise ValueError(f"Release tag {tag} does not match app version {version}")
    return version, build_number(info["CFBundleVersion"])


def published_build(tag):
    revision = f"refs/tags/{tag}:{PROJECT}"
    result = subprocess.run(["git", "show", revision], capture_output=True, text=True)
    if result.returncode:
        raise ValueError(f"Could not read the Xcode project for published release {tag}")
    values = re.findall(r"^\s*CURRENT_PROJECT_VERSION\s*=\s*([^;]+);", result.stdout, re.MULTILINE)
    builds = {build_number(value.strip().strip('"')) for value in values}
    if len(builds) != 1:
        raise ValueError(f"Expected one consistent Xcode build number in published release {tag}")
    return builds.pop()


def check_published_build(tag, build, published_tags):
    current = version_numbers(tag)
    releases = sorted(
        (version, published_tag) for published_tag in set(published_tags)
        if (version := version_numbers(published_tag)) is not None
    )
    previous = next((name for version, name in reversed(releases) if version < current), None)
    following = next((name for version, name in releases if version > current), None)
    if previous:
        earlier_build = published_build(previous)
        if build <= earlier_build:
            raise ValueError(f"Build {build} must be greater than {previous} (build {earlier_build})")
    if following:
        later_build = published_build(following)
        if build >= later_build:
            raise ValueError(f"Build {build} must be less than {following} (build {later_build})")
    if tag in published_tags:
        existing_build = published_build(tag)
        if build != existing_build:
            raise ValueError(f"Refreshing {tag} must keep its published build number {existing_build}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--published-tags", type=Path, required=True)
    args = parser.parse_args()
    try:
        version, build = read_metadata(args.app, args.tag)
        check_published_build(args.tag, build, args.published_tags.read_text(encoding="utf-8").splitlines())
    except (OSError, KeyError, ValueError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Release metadata: {error}\n")
    print(f"Verified release {version}, build {build}.")


if __name__ == "__main__":
    main()
