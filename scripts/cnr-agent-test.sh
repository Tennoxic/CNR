#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TEST_RUNTIME_DIR="$(mktemp -d "/tmp/cnr-agent-test.XXXXXX")"
trap 'rm -rf "$TEST_RUNTIME_DIR"' EXIT

export CNR_DATA_PATH="$TEST_RUNTIME_DIR/router.json"
export CNR_QR_OUTPUT="$TEST_RUNTIME_DIR/pairing.svg"
export CNR_ROUTER_HOST='127.0.0.1'

# shellcheck source=scripts/cnr-agent
source "$ROOT_DIR/scripts/cnr-agent"

fail() {
  printf 'status=error\nmessage=%s\n' "$1" >&2
  exit 1
}

router_ping() {
  return 1
}

router_ping_at() {
  if [ "$1" = '127.0.0.1' ] && [ "$ROUTER_HOST" = '192.168.0.11' ]; then
    return 0
  fi
  return 1
}

ROUTER_HOST='127.0.0.1'
if unmanaged_router_is_reachable; then
  fail '127.0.0.1 must not be reported as an unmanaged Router when ping fails.'
fi

ROUTER_HOST='192.168.0.11'
if ! unmanaged_router_is_reachable; then
  fail 'A reachable loopback fallback must be detected for a LAN host.'
fi

if command -v ipconfig.exe >/dev/null 2>&1; then
  detected_host="$(detect_router_host)"
  case "$detected_host" in
    127.*|169.254.*|'') fail "Windows host detection returned an invalid address: $detected_host" ;;
  esac
fi

printf 'status=passed\nmessage=cnr-agent lifecycle checks passed.\n'
