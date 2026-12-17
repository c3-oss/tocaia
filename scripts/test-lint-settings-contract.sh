#!/usr/bin/env bash
set -euo pipefail

fixture=$(mktemp -d "${TMPDIR:-/tmp}/tocaia-settings.XXXXXX")
trap 'rm -rf "$fixture"' EXIT
ui="$fixture/TocaiaUI/Sources"
mkdir -p "$ui/Settings" "$fixture/Tocaia" "$fixture/TocaiaCore/Sources" "$fixture/scripts"
cp "$(dirname "$0")/lint-settings-contract.sh" "$fixture/scripts/"
cat > "$fixture/Tocaia/Defaults.swift" <<'SWIFT'
defaults.bool(forKey: Self.stealthDefaultsKey)
defaults.bool(forKey: Self.onboardingCompletedKey)
SWIFT

assert_lint() {
    local status=0 output
    output=$(/bin/bash "$fixture/scripts/lint-settings-contract.sh" 2>&1) || status=$?
    if [[ "$status" != "$1" || "$output" != "$2" ]]; then
        printf 'Expected [%s] %s\nReceived [%s] %s\n' "$1" "$2" "$status" "$output" >&2
        exit 1
    fi
}

assert_lint 0 "Settings contract OK (2 keys checked, all have consumers)."

echo '@AppStorage(Theme.storageKey) var theme = "system"' > "$ui/Settings/Theme.swift"
assert_lint 1 "::error::Missing settings consumer for Theme.storageKey"
cp "$ui/Settings/Theme.swift" "$ui/Appearance.swift"
assert_lint 0 "Settings contract OK (3 keys checked, all have consumers)."
rm "$ui/Settings/Theme.swift"
echo 'defaults.string(forKey: Theme.storageKeyBackup)' >> "$ui/Appearance.swift"
assert_lint 1 "::error::Missing settings consumer for Theme.storageKey"

echo '@AppStorage("tocaia.demo") var demo = false' > "$ui/Appearance.swift"
echo '// defaults.bool(forKey: "tocaia.demo")' >> "$ui/Appearance.swift"
assert_lint 1 "::error::Missing settings consumer for tocaia.demo"
echo 'defaults.bool(forKey: "tocaia.demo")' >> "$ui/Appearance.swift"
assert_lint 0 "Settings contract OK (3 keys checked, all have consumers)."

cat > "$ui/Settings/Unused.swift" <<'SWIFT'
@AppStorage(Zebra.key) var zebra = false
@AppStorage("tocaia.alpha") var alpha = false
SWIFT
assert_lint 1 "::error::Missing settings consumer for tocaia.alpha
::error::Missing settings consumer for Zebra.key"

rmdir "$fixture/TocaiaCore/Sources"
assert_lint 2 "::error::Missing source directory TocaiaCore/Sources"

echo "Settings contract tests passed."
