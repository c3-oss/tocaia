#!/usr/bin/env bash
set -euo pipefail

dmg=${1:?Expected a signed disk image}
: "${RELEASE_TAG:?}" "${APPLE_TEAM_ID:?}"
dir=$(mktemp -d)
mounted=false
cleanup() {
    if [[ $mounted == true ]]; then
        hdiutil detach "$dir/mount" || return 1
    fi
    rm -rf "$dir"
}
trap cleanup EXIT

requirement="anchor apple generic and certificate leaf[subject.OU] = \"$APPLE_TEAM_ID\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
codesign --verify --strict -R="$requirement" "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
mkdir "$dir/mount"
hdiutil attach -readonly -nobrowse -mountpoint "$dir/mount" "$dmg"
mounted=true
[[ $(readlink "$dir/mount/Applications") == /Applications ]]
app="$dir/mount/Tocaia.app"
codesign --verify --strict --deep -R="$requirement" "$app"
codesign --display --entitlements - --xml "$app" > "$dir/entitlements.plist"
plutil -convert json -o - "$dir/entitlements.plist" |
    jq -e '.["com.apple.security.device.audio-input"] == true and .["com.apple.security.get-task-allow"] != true' >/dev/null
[[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.tocaia.Tocaia ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") == "${RELEASE_TAG#v}" ]]
lipo "$app/Contents/MacOS/Tocaia" -verify_arch arm64
spctl --assess --type execute --verbose=2 "$app"
