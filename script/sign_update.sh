#!/usr/bin/env bash
# Sign a single release using the PhotoStudio account in the publisher's login keychain.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/toolchain.sh"
cd "$PHOTOSTUDIO_ROOT"
app="$PHOTOSTUDIO_ROOT/dist/PhotoStudio.app"
info="$app/Contents/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$info")"
minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$info")"
arch="$(lipo -archs "$app/Contents/MacOS/PhotoStudio")"
archive="PhotoStudio-$version-macOS${minimum%%.*}-${arch// /-}.zip"
account="app.photostudio.mac"
tools="$(find .build/artifacts -path '*/Sparkle/bin/generate_appcast' -print -quit)"
tools="${tools%/*}"
[[ -x "$tools/generate_appcast" && -f "dist/$archive" ]] || { echo "Run ./script/package.sh first." >&2; exit 1; }
work="$(mktemp -d "$PHOTOSTUDIO_ROOT/.build/feed.XXXXXX")"
trap 'rm -rf "$work"' EXIT
cp "dist/$archive" "$work/"
if [[ -f "Docs/releases/v$version.html" ]]; then
  cp "Docs/releases/v$version.html" "$work/${archive%.zip}.html"
fi
base="https://github.com/ZedXiao/PhotoStudio/releases/download/v$version/"
"$tools/generate_appcast" --account "$account" --embed-release-notes --download-url-prefix "$base" "$work"
feed="$work/appcast.xml"
swift script/verify_update.swift "$info" "$feed" "dist/$archive" "$base$archive"
mkdir -p "dist/v$version"
cp "dist/$archive" "dist/v$version/"
for extra in "dist/${archive%.zip}.dmg" "dist/${archive%.zip}.sha256"; do
  if [[ -f "$extra" ]]; then cp "$extra" "dist/v$version/"; fi
done
cp "$feed" "dist/v$version/appcast.xml"
echo "Verified update files for GitHub Release v$version: dist/v$version/{appcast.xml,$archive}"
