#!/bin/bash
# SPDX-FileCopyrightText: 2026 Vitalik Makhnev
# SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0
set -euo pipefail

if (( $# != 4 )); then
  echo "Usage: $0 APP DIST TAG REPOSITORY_SLUG" >&2
  exit 2
fi

app="${1%/}"
tag="$3"
repository_slug="$4"
if [[ ! "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ||
      ! "$repository_slug" =~ ^[[:alnum:]_.-]+$ ]]; then
  echo "Expected a vMAJOR.MINOR.PATCH tag and a repository name." >&2
  exit 2
fi
version="${tag#v}"
info="$app/Contents/Info.plist"
app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$info")"
app_name="$(/usr/bin/plutil -extract CFBundleDisplayName raw -o - "$info")"
case "$app_name" in
  "Language Switcher Plus") edition=Plus ;;
  "Language Switcher Dev") edition=Dev ;;
  *) echo "Unsupported app name: $app_name" >&2; exit 1 ;;
esac
bundle_name="$app_name.app"
if [[ "$app_version" != "$version" || "${app##*/}" != "$bundle_name" ]]; then
  echo "Expected $bundle_name version $version for release tag $tag." >&2
  exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
layout="${LANGUAGE_SWITCHER_DMG_LAYOUT_DIR:-$script_dir/../../Design/Distribution}"
stem="$repository_slug-$version-macos-universal"
mkdir -p "$2"
dist="$(cd "$2" && pwd -P)"
stage="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/languageswitcher-package.XXXXXXXX")"
mount="$stage/mount"
mounted=''
cleanup() {
  if [[ -n "$mounted" ]] && ! /usr/bin/hdiutil detach -quiet "$mount" &&
     ! /usr/bin/hdiutil detach -quiet -force "$mount"; then
    echo "Could not detach the packaging volume at $mount." >&2
    return
  fi
  /bin/rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$stem.zip"
/usr/bin/unzip -tq "$stage/$stem.zip"

# Preserve the HFS+ volume and background file identities referenced by Finder.
writable="$stage/layout-rw.dmg"
/usr/bin/hdiutil convert -quiet "$layout/FinderLayout-$edition.dmg" -format UDRW -o "$writable"
app_kib="$(/usr/bin/du -sk "$app" | /usr/bin/cut -f1)"
/usr/bin/hdiutil resize -quiet -size "$((app_kib + 16384))k" "$writable"
/bin/mkdir "$mount"
/usr/bin/hdiutil attach -quiet -nobrowse -noautoopen -owners off -mountpoint "$mount" "$writable"
mounted=1
/bin/mkdir -p "$mount/.fseventsd"
/usr/bin/touch "$mount/.fseventsd/no_log"
/usr/bin/ditto "$app" "$mount/$bundle_name"
/bin/ln -s /Applications "$mount/Applications"
/bin/ln -s "/Applications/$bundle_name" "$mount/Open $edition"
/usr/bin/sed "s/@EDITION@/$edition/g" "$layout/Installation.html" > "$stage/Installation — Установка.html"
/bin/cp "$stage/Installation — Установка.html" "$mount/"
/bin/rm -rf "$mount/.fseventsd"
/usr/bin/hdiutil detach -quiet "$mount"
mounted=''

/usr/bin/hdiutil convert -quiet "$writable" -format UDZO -o "$stage/$stem.dmg"
/usr/bin/hdiutil verify -quiet "$stage/$stem.dmg"
/usr/bin/hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$stage/$stem.dmg"
mounted=1
python3 "$layout/generate_finder_layout.py" "$edition" --verify-mounted "$mount"
/usr/bin/cmp "$info" "$mount/$bundle_name/Contents/Info.plist"
/usr/bin/cmp "$stage/Installation — Установка.html" "$mount/Installation — Установка.html"
verify_signature=(--verify --deep --strict --verbose=2)
if [[ -n "${LANGUAGE_SWITCHER_RELEASE_REQUIREMENT:-}" ]]; then
  verify_signature+=("-R=$LANGUAGE_SWITCHER_RELEASE_REQUIREMENT")
fi
/usr/bin/codesign "${verify_signature[@]}" "$mount/$bundle_name"
/usr/bin/hdiutil detach -quiet "$mount"
mounted=''

(cd "$stage" && /usr/bin/shasum -a 256 "$stem.zip" "$stem.dmg" > SHA256SUMS.txt)
/bin/mv "$stage/$stem.zip" "$stage/$stem.dmg" "$stage/SHA256SUMS.txt" "$dist/"
