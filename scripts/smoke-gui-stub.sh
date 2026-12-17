#!/usr/bin/env bash
# reproducible stub-mode GUI smoke.
#
# Boots the app under TOCAIA_USE_STUBS=1, asks the bootstrap scene
# to open Meetings + Debug, simulates a suggestion card, waits a
# few seconds for everything to render, then kills the process.
# Asserts:
#   - the app started without crashing;
#   - no Tocaia child process keeps a network socket open while in
#     stub mode (stub services must not reach the network);
#   - no MCP subprocess was spawned (StubMCPHostService has none);
#   - PID is cleaned up on exit.
#
# Run from the repo root: `just smoke-gui-stub`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="$ROOT/build/Build/Products/Debug/Tocaia.app/Contents/MacOS/Tocaia"

if [[ ! -x "$APP_BIN" ]]; then
    echo "::error::$APP_BIN missing. Run \`just build\` first." >&2
    exit 2
fi

# Isolate state: temp HOME so we never touch the user's
# ~/.tocaia/, ~/Library, or screenshot directory.
SMOKE_HOME=$(mktemp -d -t tocaia-smoke)
trap 'cleanup' EXIT

cleanup() {
    if [[ -n "${TOCAIA_PID:-}" ]] && kill -0 "$TOCAIA_PID" 2>/dev/null; then
        kill "$TOCAIA_PID" 2>/dev/null || true
        sleep 0.5
        kill -9 "$TOCAIA_PID" 2>/dev/null || true
    fi
    rm -rf "$SMOKE_HOME"
}

echo "Launching $APP_BIN under $SMOKE_HOME (stub mode)…"

HOME="$SMOKE_HOME" CFFIXED_USER_HOME="$SMOKE_HOME" \
TOCAIA_USE_STUBS=1 \
TOCAIA_OPEN_WINDOWS=meetings,debug \
TOCAIA_SIMULATE_CARD=1 \
    "$APP_BIN" &
TOCAIA_PID=$!

# Give SwiftUI a chance to spin up the scenes and emit the simulated
# card (the suggestion controller sleeps 700ms after bootstrap).
sleep 4

if ! kill -0 "$TOCAIA_PID" 2>/dev/null; then
    echo "::error::Tocaia exited before the smoke completed." >&2
    exit 1
fi

echo "Tocaia PID $TOCAIA_PID is running."

# Network sockets: stubs must not contact OpenAI / MCP servers. lsof
# returns nothing for non-loopback sockets of this PID when the
# assertion holds.
if lsof -nP -p "$TOCAIA_PID" 2>/dev/null | grep -E 'TCP|UDP' | grep -vE '127\.0\.0\.1|\[::1\]'; then
    echo "::error::Tocaia opened a non-loopback socket in stub mode." >&2
    exit 1
fi
echo "No external network sockets — stub mode honoured."

# MCP subprocesses: StubMCPHostService.boot is a no-op. Confirm no
# child process named npx / mcp-* was spawned underneath us.
if pgrep -P "$TOCAIA_PID" -lf | grep -Ei 'mcp|npx'; then
    echo "::error::Tocaia spawned an MCP subprocess in stub mode." >&2
    exit 1
fi
echo "No MCP subprocesses — stub mode honoured."

if [[ -e "$SMOKE_HOME/.tocaia/config.json" ]]; then
    echo "::error::Stub mode created a persistent configuration." >&2
    exit 1
fi

echo "Smoke OK."
