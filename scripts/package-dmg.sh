#!/usr/bin/env bash
set -euo pipefail

app=${1:?Expected the path to Tocaia.app}
test -d "$app"
mkdir -p build/dist
dir=$(mktemp -d "$PWD/build/dmg.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
mkdir -m 755 "$dir/root"
ditto "$app" "$dir/root/Tocaia.app"
ln -s /Applications "$dir/root/Applications"
hdiutil create -volname Tocaia -srcfolder "$dir/root" -fs HFS+ -format UDZO "$dir/Tocaia.dmg"
hdiutil verify "$dir/Tocaia.dmg"
mv "$dir/Tocaia.dmg" build/dist/Tocaia-macOS-arm64.dmg
