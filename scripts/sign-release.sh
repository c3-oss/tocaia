#!/usr/bin/env bash
set -euo pipefail

: "${APPLE_TEAM_ID:?Missing Apple team ID}"
app=build/Release/Build/Products/Release/Tocaia.app
test -d "$app"
chain_args=()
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
    printf '%s' "$APPLE_CERTIFICATE_P12_BASE64" | base64 -D > "$dir/signing.p12"
    security import "$dir/signing.p12" -k "$chain" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$chain" >/dev/null
    chain_args=(--keychain "$chain")
fi

identity=$(security find-identity -v -p codesigning ${chain:+"$chain"} |
    awk -v team="($APPLE_TEAM_ID)" '/Developer ID Application:/ && index($0,team) {print $2}')
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'Expected one Developer ID Application identity for this team.' >&2; exit 1; }
codesign --force --sign "$identity" ${chain_args[@]+"${chain_args[@]}"} --timestamp --options runtime \
    --entitlements Tocaia/Tocaia.entitlements "$app"
codesign --verify --deep --strict "$app"
