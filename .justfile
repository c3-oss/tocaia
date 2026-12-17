set positional-arguments

WORKSPACE := "Tocaia.xcworkspace"
SCHEME    := "Tocaia"
APP       := "build/Build/Products/Debug/Tocaia.app"

default: build

build:
    @xcodebuild -workspace {{WORKSPACE}} -scheme {{SCHEME}} -onlyUsePackageVersionsFromResolvedFile -configuration Debug -destination "platform=macOS" -derivedDataPath build build

open: build
    @open {{APP}}

run: open

clean:
    @rm -rf build
    @rm -rf TocaiaCore/.build TocaiaUI/.build

resolve:
    @xcodebuild -workspace {{WORKSPACE}} -scheme {{SCHEME}} -resolvePackageDependencies

# Build only the core package, useful while iterating on models/services
core:
    @cd TocaiaCore && swift build

# Build only the UI package
ui:
    @cd TocaiaUI && swift build

# Run TocaiaCore tests with a --filter, refusing to count a zero-test
# run as a pass. `just test-filter MCP` runs every MCP
# test; `just test-filter Bogus` fails fast with an error.
test-filter PATTERN:
    #!/usr/bin/env bash
    set -e
    cd TocaiaCore
    log=$(mktemp)
    set +e
    swift test --filter "{{PATTERN}}" 2>&1 | tee "$log"
    status=${PIPESTATUS[0]}
    set -e
    if grep -qiE "no matching test cases were run|Skipping tests:" "$log"; then
        echo "::error::No tests matched filter '{{PATTERN}}'."
        rm -f "$log"
        exit 1
    fi
    rm -f "$log"
    exit $status

# Fail if Tocaia/Localizable.xcstrings contains duplicate top-level
# keys. The xcstrings format is JSON; the compiler
# silently picks the last occurrence, so duplicates rot in plain
# sight.
lint-localizable:
    @./scripts/lint-localizable.sh

# Fail if docs/usage.md's "Accepted window names" table drifts away
# from the actual SwiftUI scene ids in TocaiaUI/Tocaia.
lint-scene-ids:
    @./scripts/lint-scene-ids.sh

# Fail if any visible @AppStorage("tocaia.*") key (or one referenced
# through a typed namespace like TocaiaAppearance.storageKey) has no
# runtime consumer.
lint-settings:
    @./scripts/lint-settings-contract.sh

# Convenience wrapper: every drift-catching lint at once.
lint:
    @./scripts/lint-localizable.sh
    @./scripts/lint-scene-ids.sh
    @./scripts/lint-settings-contract.sh

# Run the debug CLI through swift run (debug build, fast iteration).
# Example: just ctl mcp probe --provider xai --prompt "list files in the scratch directory"
# Uses positional-arguments + "$@" so quoted multi-word args survive.
ctl *ARGS:
    @cd TocaiaCore && swift run --quiet tocaiactl "$@"

# Build the CLI in release mode and symlink it at ./bin/tocaiactl.
build-ctl:
    @cd TocaiaCore && swift build -c release --product tocaiactl
    @mkdir -p bin
    @ln -sf ../TocaiaCore/.build/release/tocaiactl bin/tocaiactl
    @echo "tocaiactl ready at ./bin/tocaiactl"

# Build + run the stub-mode GUI smoke. Boots the app under stubs,
# asserts no external sockets and no MCP subprocess, then exits.
smoke-gui-stub: build
    @./scripts/smoke-gui-stub.sh

# Publish a new version from master.
release TAG:
    #!/usr/bin/env bash
    set -euo pipefail
    tag="$1"
    if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "::error::tag must be vX.Y.Z (got: $tag)" >&2
        exit 1
    fi
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "::error::working tree is dirty; commit or stash before releasing" >&2
        exit 1
    fi
    branch=$(git rev-parse --abbrev-ref HEAD)
    if [[ "$branch" != "master" ]]; then
        echo "::error::release must be cut from master (currently on: $branch)" >&2
        exit 1
    fi
    if git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null || [[ -n $(git ls-remote --tags origin "refs/tags/$tag") ]]; then
        echo "Tag $tag already exists." >&2
        exit 1
    fi
    test -s "docs/releases/$tag.md" || { echo "Add release notes for $tag." >&2; exit 1; }
    version="${tag#v}"
    current=$(awk -F '= ' '/MARKETING_VERSION = / { gsub(/;/, "", $2); print $2; exit }' Tocaia.xcodeproj/project.pbxproj)
    if [[ "$current" == "$version" ]]; then
        echo "MARKETING_VERSION already at $version; skipping bump commit."
    else
        echo "Bumping MARKETING_VERSION: $current -> $version"
        sed -i '' "s/MARKETING_VERSION = $current;/MARKETING_VERSION = $version;/g" Tocaia.xcodeproj/project.pbxproj
        git add Tocaia.xcodeproj/project.pbxproj
        git commit -m "Bump MARKETING_VERSION to $version"
    fi
    git tag "$tag" HEAD
    git push --atomic origin master "refs/tags/$tag"
    echo "Pushed $tag pointing at $(git rev-parse --short HEAD); Release workflow should trigger now."

# Build the Apple Silicon app for verification and Developer ID distribution.
build-release:
    @./scripts/build-release.sh
