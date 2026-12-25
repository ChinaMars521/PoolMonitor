#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolLayoutTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun --sdk macosx swiftc -parse-as-library PoolMonitor/PoolLayout.swift Tests/PoolLayoutTests.swift \
    -o "$tmp/layout-tests"
"$tmp/layout-tests"
