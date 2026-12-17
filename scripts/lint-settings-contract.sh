#!/usr/bin/env bash
# Each visible settings key needs a runtime consumer.
set -euo pipefail
export LC_ALL=C

cd "$(dirname "$0")/.."
SOURCE_DIRS=(TocaiaUI/Sources Tocaia TocaiaCore/Sources)
for dir in "${SOURCE_DIRS[@]}"; do
    if [[ ! -d "$dir" ]]; then
        echo "::error::Missing source directory $dir" >&2
        exit 2
    fi
done

scan() {
    local status=0
    grep -r --include='*.swift' "$@" "${SOURCE_DIRS[@]}" || status=$?
    if (( status > 1 )); then return "$status"; fi
}

bindings=$(scan -hE '@AppStorage\(' | awk '
    {
        sub(/\/\/.*/, "")
        while (match($0, /@AppStorage\(("tocaia\.[^"]+"|[[:alnum:]_]+\.[[:alnum:]_]+)\)/)) {
            print substr($0, RSTART + length("@AppStorage("), RLENGTH - length("@AppStorage()"))
            $0 = substr($0, RSTART + RLENGTH)
        }
    }
' | sort -u)
checked=0
failed=0

check_consumer() {
    local key="$1" kind="$2" found
    checked=$((checked + 1))
    found=$(scan -HFw "$key" | awk -v key="$key" -v kind="$kind" '
        {
            sub(/\/\/.*/, "")
            if (!index($0, key)) next
            if ($0 ~ /\/Settings\//) {
                if (index($0, "@AppStorage(" key ")")) settings = 1
            } else if (kind == "binding" || index($0, "." key)) {
                runtime++
            }
        }
        END { print (runtime > 0 && (kind == "default" || settings || runtime > 1)) }
    ')
    if [[ "$found" != 1 ]]; then
        echo "::error::Missing settings consumer for ${key//\"/}" >&2
        failed=1
    fi
}

while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    check_consumer "$key" binding
done <<< "$bindings"

for symbol in stealthDefaultsKey onboardingCompletedKey; do
    check_consumer "$symbol" default
done

if (( failed )); then exit 1; fi
echo "Settings contract OK ($checked keys checked, all have consumers)."
