#!/usr/bin/env bash
# catch duplicate keys in Tocaia/Localizable.xcstrings.
# Xcode's .xcstrings is JSON. The compiler silently picks the
# last-defined duplicate, which makes drift invisible. This script
# scans the top-level "strings" dictionary, lists any key that
# appears more than once, and exits non-zero so CI can fail on it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FILE="$ROOT/Tocaia/Localizable.xcstrings"

if [[ ! -f "$FILE" ]]; then
    echo "::error::missing $FILE" >&2
    exit 2
fi

# Grep every top-level key line ("foo" :), strip quotes and surround,
# count, and surface anything that appears > 1 time. Top-level keys
# always sit at indentation level 4 spaces (Xcode's writer is stable).
duplicates=$(grep -E '^    "[^"]+" : \{$' "$FILE" \
    | sed -E 's/^    "([^"]+)" : \{$/\1/' \
    | sort \
    | uniq -d)

if [[ -n "$duplicates" ]]; then
    echo "::error::Duplicate keys in Tocaia/Localizable.xcstrings:" >&2
    echo "$duplicates" | sed 's/^/  - /' >&2
    exit 1
fi

echo "Localizable.xcstrings: no duplicate keys."
