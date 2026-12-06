#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Vitalik Makhnev
# SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0
"""Regenerate the Finder layout templates on macOS with dmgbuild 1.6.7 and Pillow."""
import argparse
from hashlib import sha256
import json
import plistlib
import subprocess
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory
from unicodedata import normalize

WIDTH, HEIGHT = 620, 578
ARROW = [(267, 90), (346, 90), (329, 73), (346, 90), (329, 107)]
SECURITY_LINK = "Open Security.inetloc"
INSTRUCTIONS = "Installation — Установка.html"
BACKGROUND = ".background.tiff"
BOTTOM_ROW_Y = 406
SECURITY_LINK_SOURCE = Path(__file__).with_name("Security Settings.inetloc")


def icon_locations(edition):
    return {
        f"Language Switcher {edition}.app": (166, 90),
        "Applications": (450, 90),
        f"Open {edition}": (166, 242),
        SECURITY_LINK: (450, 242),
        INSTRUCTIONS: (166, BOTTOM_ROW_Y),
        # Align the artwork with the guide when Finder shows hidden files.
        BACKGROUND: (450, BOTTOM_ROW_Y),
    }


def draw_background(path, scale, edition):
    from PIL import Image, ImageDraw, ImageFont

    image = Image.new("RGBA", (WIDTH * scale, HEIGHT * scale))
    draw = ImageDraw.Draw(image)
    color = "#2684eb"
    points = [(x * scale, y * scale) for x, y in ARROW]
    for start, end in zip(points, points[1:]):
        draw.line((start, end), fill=color, width=5 * scale)
    radius = 2.5 * scale
    for x, y in points:
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=color)
    # Finder may show the same image in either appearance. Give the
    # captions their own background so the text stays readable.
    font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 13 * scale)
    captions = (
        (310, 151, f"1. Drag Language Switcher {edition} to Applications\nChoose Replace if asked."),
        (166, 312, f"2. Open {edition}\nIf blocked, click Done, then go to step 3."),
        (450, 312, "3. Allow launch in Security Settings\nFind the app and click Open Anyway."),
    )
    for x, y, text in captions:
        spacing = 3 * scale
        left, top, right, bottom = draw.multiline_textbbox((0, 0), text, font=font, spacing=spacing, align="center")
        center = x * scale
        width = right - left
        height = bottom - top
        text_x = center - width / 2
        text_y = (y + 6) * scale
        draw.rounded_rectangle(
            (text_x - 8 * scale, y * scale, text_x + width + 8 * scale, text_y + height + 6 * scale),
            radius=6 * scale, fill="#f3f4f6", outline="#c8cbd1", width=scale,
        )
        draw.multiline_text((text_x - left, text_y - top), text, font=font,
                            fill="#292e36", spacing=spacing, align="center")

    image.save(path, dpi=(72 * scale, 72 * scale))


def make_security_link(directory):
    from PIL import Image, ImageDraw

    link = directory / SECURITY_LINK
    copyfile(SECURITY_LINK_SOURCE, link)
    icon = directory / "security.png"
    image = Image.new("RGBA", (512, 512))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((24, 24, 488, 488), radius=106, fill="#345375")
    draw.polygon(
        [(256, 91), (376, 137), (376, 244), (364, 306), (333, 357),
         (292, 393), (256, 414), (220, 393), (179, 357), (148, 306),
         (136, 244), (136, 137)],
        fill="#F6FAFF",
    )
    draw.arc((217, 180, 295, 267), start=180, end=360, fill="#345375", width=18)
    draw.rounded_rectangle((196, 224, 316, 319), radius=20, fill="#345375")
    draw.ellipse((246, 254, 266, 274), fill="#F6FAFF")
    draw.rounded_rectangle((251, 265, 261, 289), radius=5, fill="#F6FAFF")
    image.save(icon)
    subprocess.run(
        ["/usr/bin/swift", "-e", """
import AppKit

let arguments = CommandLine.arguments
guard let icon = NSImage(contentsOfFile: arguments[1]),
      NSWorkspace.shared.setIcon(icon, forFile: arguments[2], options: []) else {
    fatalError("Could not set the Security shortcut icon")
}
""", str(icon), str(link)],
        check=True,
    )
    return link


def fingerprints(volume):
    return {
        "generator": sha256(Path(__file__).read_bytes()).hexdigest(),
        ".DS_Store": sha256((volume / ".DS_Store").read_bytes()).hexdigest(),
        BACKGROUND: sha256((volume / BACKGROUND).read_bytes()).hexdigest(),
        "securityIcon": sha256((volume / SECURITY_LINK / "..namedfork/rsrc").read_bytes()).hexdigest(),
    }


def verify_layout(volume, edition):
    expected = set(icon_locations(edition)) | {".DS_Store"}
    filenames = {normalize("NFC", entry.name) for entry in volume.iterdir()}
    if filenames != expected:
        missing = ", ".join(sorted(expected - filenames)) or "none"
        extra = ", ".join(sorted(filenames - expected)) or "none"
        raise SystemExit(f"Unexpected Finder items (missing: {missing}, extra: {extra})")
    for label, target in {
        "Applications": "/Applications",
        f"Open {edition}": f"/Applications/Language Switcher {edition}.app",
    }.items():
        if not (volume / label).is_symlink() or str((volume / label).readlink()) != target:
            raise SystemExit(f"{label} must point to {target}")
    if (volume / SECURITY_LINK).read_bytes() != SECURITY_LINK_SOURCE.read_bytes():
        raise SystemExit("Regenerate the Finder template after changing the Security shortcut")

    volume_metadata = subprocess.check_output(["/usr/sbin/diskutil", "info", "-plist", volume])
    attributes = plistlib.loads(volume_metadata)
    if attributes.get("FilesystemType") != "hfs" or attributes.get("VolumeName") != f"Language Switcher {edition}":
        raise SystemExit("The Finder layout requires its edition's original HFS+ volume")

    if subprocess.check_output(["/usr/bin/GetFileInfo", "-av", volume / BACKGROUND]).strip() != b"1":
        raise SystemExit("The Finder background must be invisible")
    if subprocess.check_output(["/usr/bin/GetFileInfo", "-ae", volume / SECURITY_LINK]).strip() != b"1":
        raise SystemExit("Finder must hide the Security shortcut's extension")
    metadata = Path(__file__).with_name(f"FinderLayout-{edition}.json")
    if json.loads(metadata.read_text()) != fingerprints(volume):
        raise SystemExit(f"Regenerate FinderLayout-{edition}.dmg and {metadata.name} to match the Finder layout")


def regenerate_layout(edition):
    from dmgbuild import build_dmg
    from ds_store import DSStore

    output = Path(__file__).with_name(f"FinderLayout-{edition}.dmg")
    with TemporaryDirectory() as directory:
        root = Path(directory)
        standard, retina = root / "arrow-1x.tiff", root / "arrow-2x.tiff"
        draw_background(standard, 1, edition)
        draw_background(retina, 2, edition)
        background = root / "background.tiff"
        subprocess.run(["/usr/bin/tiffutil", "-cathidpicheck", standard, retina, "-out", background], check=True)
        template = root / output.name
        locations = icon_locations(edition)
        build_dmg(str(template), f"Language Switcher {edition}", settings={
            "format": "UDZO",
            "filesystem": "HFS+",
            "size": "64m",
            "files": [str(make_security_link(root))],
            "background": str(background),
            "hide": [BACKGROUND],
            "hide_extensions": [SECURITY_LINK],
            "window_rect": ((120, 120), (WIDTH, HEIGHT)),
            "show_icon_preview": False,
            "icon_size": 76,
            "text_size": 12,
            # Match the decomposed filenames on the HFS+ release volume.
            "icon_locations": {normalize("NFD", name): position for name, position in locations.items()},
        })
        mounted = root / "mounted"
        mounted.mkdir()
        subprocess.run(["/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen",
                        "-mountpoint", mounted, template], check=True)
        try:
            with DSStore.open(str(mounted / ".DS_Store"), "r") as store:
                for name, position in locations.items():
                    if store[normalize("NFD", name)]["Iloc"] != position:
                        raise ValueError(f"Incorrect Finder position for {name}")
            metadata = fingerprints(mounted)
        finally:
            subprocess.run(["/usr/bin/hdiutil", "detach", "-quiet", mounted], check=True)
        copyfile(template, output)
        output.with_suffix(".json").write_text(json.dumps(metadata, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("edition", choices=["Plus", "Dev"])
    parser.add_argument("--verify-mounted", type=Path)
    args = parser.parse_args()
    if args.verify_mounted is None:
        regenerate_layout(args.edition)
    else:
        verify_layout(args.verify_mounted, args.edition)
