#!/usr/bin/env bash
set -euo pipefail

: "${APPLE_TEAM_ID:?Missing Apple team ID}"
app=build/Release/Build/Products/Release/Tocaia.app
test -d "$app"
sign=(codesign --force --timestamp)
if [[ -n ${GITHUB_ACTIONS:-} || -n ${APPLE_CERTIFICATE_P12_BASE64:-} ]]; then
    : "${APPLE_CERTIFICATE_P12_BASE64:?Missing Developer ID identity}" "${APPLE_CERTIFICATE_PASSWORD:?Missing certificate password}"
    umask 077
    dir=$(mktemp -d)
    chain="$dir/signing.keychain-db"
    cleanup() {
        security delete-keychain "$chain" || true
        rm -rf "$dir"
    }
    trap cleanup EXIT
    pass=$(openssl rand -hex 32)
    security create-keychain -p "$pass" "$chain"
    security unlock-keychain -p "$pass" "$chain"
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then
        security list-keychains -d user -s "$chain"
    fi
    printf '%s' "$APPLE_CERTIFICATE_P12_BASE64" | base64 -D > "$dir/signing.p12"
    security import "$dir/signing.p12" -k "$chain" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$chain" >/dev/null
    sign+=(--keychain "$chain")
fi

identity=$(security find-identity -v -p codesigning ${chain:+"$chain"} |
    awk -v team="($APPLE_TEAM_ID)" '/Developer ID Application:/ && index($0,team) {print $2}')
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'Expected one Developer ID Application identity for this team.' >&2; exit 1; }
"${sign[@]}" --sign "$identity" --options runtime \
    --entitlements Tocaia/Tocaia.entitlements "$app"
codesign --verify --deep --strict "$app"
scripts/package-dmg.sh "$app"
"${sign[@]}" --sign "$identity" build/dist/Tocaia-macOS-arm64.dmg
