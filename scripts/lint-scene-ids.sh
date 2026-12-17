#!/usr/bin/env bash
# keep documented `TOCAIA_OPEN_WINDOWS` names in sync with
# the SwiftUI scene ids registered by the app.
#
# Strategy:
#   - extract scene ids from any `Window("title", id: "id")` and
#     `openWindow(id: "id")` call site in TocaiaUI/Tocaia.
#   - extract documented ids from docs/usage.md's
#     `Accepted window names:` table.
#   - bail if the two sets disagree.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Match Window(…, id: "…") declarations and openWindow(id: "…")
# call sites. Other "id: " call sites (AudioSource, MCPServerConfig)
# would be false positives, so the grep is anchored on the two
# SwiftUI APIs that actually register / open windows.
source_ids=$(grep -rhEo '(Window\([^)]*id: ?"[a-z_]+"|openWindow\(id: ?"[a-z_]+")' \
    "$ROOT/TocaiaUI/Sources" "$ROOT/Tocaia" 2>/dev/null \
    | grep -Eo '"[a-z_]+"' \
    | tr -d '"' \
    | grep -vE '^(_bootstrap|bootstrap)$' \
    | sort -u)

# docs/usage.md keeps the canonical table. Capture lines from the
# "Accepted window names" paragraph until the next markdown heading,
# then pull every row of the form `| `name` | …`.
doc_ids=$(sed -n '/Accepted window names/,/^## /p' "$ROOT/docs/usage.md" \
    | grep -Eo '`[a-z_]+`' \
    | tr -d '`' \
    | sort -u)

if [[ -z "$source_ids" || -z "$doc_ids" ]]; then
    echo "::error::could not extract scene ids" >&2
    echo "source_ids=$source_ids" >&2
    echo "doc_ids=$doc_ids" >&2
    exit 2
fi

missing_from_source=$(comm -23 <(echo "$doc_ids") <(echo "$source_ids") || true)
missing_from_docs=$(comm -13 <(echo "$doc_ids") <(echo "$source_ids") || true)

ok=true
if [[ -n "$missing_from_source" ]]; then
    echo "::error::docs/usage.md lists window ids that no scene registers:" >&2
    echo "$missing_from_source" | sed 's/^/  - /' >&2
    ok=false
fi
if [[ -n "$missing_from_docs" ]]; then
    echo "::error::scenes register window ids not listed in docs/usage.md:" >&2
    echo "$missing_from_docs" | sed 's/^/  - /' >&2
    ok=false
fi

if [[ "$ok" == "false" ]]; then
    exit 1
fi

echo "Scene ids match between docs/usage.md and source."
