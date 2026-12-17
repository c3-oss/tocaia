#!/usr/bin/env bash
set -euo pipefail

: "${RELEASE_TAG:?}" "${APPLE_TEAM_ID:?}" "${APPLE_API_PRIVATE_KEY_BASE64:?}" "${APPLE_API_KEY_ID:?}" "${APPLE_API_ISSUER_ID:?}"
[[ $RELEASE_TAG =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
notes="docs/releases/$RELEASE_TAG.md"
test -s "$notes"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
key="$dir/notary.p8"
(umask 077; printf '%s' "$APPLE_API_PRIVATE_KEY_BASE64" | base64 -D > "$key")
auth=(--key "$key" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID" --output-format json)
archive=Tocaia-macOS-arm64.zip
app=build/Release/Build/Products/Release/Tocaia.app

verify() {
    local bundle=$1
    codesign --verify --strict --deep -R="anchor apple generic and certificate leaf[subject.OU] = \"$APPLE_TEAM_ID\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists" "$bundle"
    codesign --display --entitlements - --xml "$bundle" > "$dir/entitlements.plist"
    plutil -convert json -o - "$dir/entitlements.plist" |
        jq -e '.["com.apple.security.device.audio-input"] == true and .["com.apple.security.get-task-allow"] != true' >/dev/null
    [[ $(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist") == app.tocaia.Tocaia ]]
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist") == "${RELEASE_TAG#v}" ]]
}

if [[ ${1:-} == pending ]]; then
    gh release view "$RELEASE_TAG" --json body --jq .body > "$dir/request.json"
    gh release download "$RELEASE_TAG" --pattern "$archive" --dir "$dir"
    [[ $(shasum -a 256 "$dir/$archive" | awk '{print $1}') == "$(jq -er .sha256 "$dir/request.json")" ]]
    [[ $(jq -er .commit "$dir/request.json") == "$(git rev-parse HEAD)" ]]
    id=$(jq -er .id "$dir/request.json")
    ditto -x -k "$dir/$archive" "$dir/input"
    app="$dir/input/Tocaia.app"
    verify "$app"
else
    verify "$app"
    ditto -c -k --keepParent "$app" "$dir/$archive"
    xcrun notarytool submit "$dir/$archive" "${auth[@]}" > "$dir/submission.json"
    id=$(jq -er .id "$dir/submission.json")
    digest=$(shasum -a 256 "$dir/$archive" | awk '{print $1}')
    jq -n --arg id "$id" --arg sha "$digest" --arg commit "$(git rev-parse HEAD)" \
        '{id:$id,sha256:$sha,commit:$commit}' > "$dir/request.json"
    gh release create "$RELEASE_TAG" "$dir/$archive" --draft --verify-tag \
        --title "Pending notarization $RELEASE_TAG" --notes-file "$dir/request.json"
fi

[[ $id =~ ^[a-fA-F0-9-]{36}$ ]]
echo "Waiting for Apple to finish submission $id"
xcrun notarytool wait "$id" "${auth[@]}" --timeout 45m > "$dir/result.json"
status=$(jq -er .status "$dir/result.json")
echo "Notarization status: $status"
[[ $status == Accepted ]]
xcrun stapler staple "$app"
xcrun stapler validate "$app"
mkdir "$dir/final"
ditto -c -k --keepParent "$app" "$dir/final/$archive"
ditto -x -k "$dir/final/$archive" "$dir/check"
verify "$dir/check/Tocaia.app"
xcrun stapler validate "$dir/check/Tocaia.app"
spctl --assess --type execute --verbose=2 "$dir/check/Tocaia.app"
(cd "$dir/final" && shasum -a 256 "$archive" > "$archive.sha256")

gh release upload "$RELEASE_TAG" "$dir/final/$archive" "$dir/final/$archive.sha256" --clobber
gh release edit "$RELEASE_TAG" --title "Tocaia $RELEASE_TAG" --notes-file "$notes" --draft=false --latest
