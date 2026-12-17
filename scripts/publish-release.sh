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
name=Tocaia-macOS-arm64.dmg
dmg="$dir/$name"
stapled=false

if [[ ${1:-} == pending ]]; then
    gh release view "$RELEASE_TAG" --json body --jq .body > "$dir/request.json"
    gh release download "$RELEASE_TAG" --pattern "$name" --dir "$dir"
    digest=$(shasum -a 256 "$dmg" | awk '{print $1}')
    if [[ $digest == "$(jq -r '.finalSha256 // empty' "$dir/request.json")" ]]; then
        stapled=true
    else
        [[ $digest == "$(jq -er .sha256 "$dir/request.json")" ]]
    fi
    [[ $(jq -er .commit "$dir/request.json") == "$(git rev-parse HEAD)" ]]
    id=$(jq -er .id "$dir/request.json")
else
    cp "build/dist/$name" "$dmg"
    xcrun notarytool submit "$dmg" "${auth[@]}" > "$dir/submission.json"
    id=$(jq -er .id "$dir/submission.json")
    digest=$(shasum -a 256 "$dmg" | awk '{print $1}')
    jq -n --arg id "$id" --arg sha "$digest" --arg commit "$(git rev-parse HEAD)" \
        '{id:$id,sha256:$sha,commit:$commit}' > "$dir/request.json"
    gh release create "$RELEASE_TAG" "$dmg" --draft --verify-tag \
        --title "Pending notarization $RELEASE_TAG" --notes-file "$dir/request.json"
fi

[[ $id =~ ^[a-fA-F0-9-]{36}$ ]]
echo "Waiting for Apple to finish submission $id"
xcrun notarytool wait "$id" "${auth[@]}" --timeout 45m > "$dir/result.json"
status=$(jq -er .status "$dir/result.json")
echo "Notarization status: $status"
[[ $status == Accepted ]]
if [[ $stapled == false ]]; then xcrun stapler staple "$dmg"; fi
scripts/verify-dmg.sh "$dmg"
(cd "$dir" && shasum -a 256 "$name" > "$name.sha256")
if [[ $stapled == false ]]; then
    digest=$(awk '{print $1}' "$dmg.sha256")
    jq --arg sha "$digest" '.finalSha256 = $sha' "$dir/request.json" > "$dir/verified.json"
    gh release edit "$RELEASE_TAG" --notes-file "$dir/verified.json"
    gh release upload "$RELEASE_TAG" "$dmg" --clobber
fi
gh release upload "$RELEASE_TAG" "$dmg.sha256" --clobber
gh release edit "$RELEASE_TAG" --title "Tocaia $RELEASE_TAG" --notes-file "$notes" --draft=false --latest
