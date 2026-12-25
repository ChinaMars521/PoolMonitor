#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolMonitorTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -parse-as-library Shared/Models.swift Shared/GreenBarView.swift \
  PoolMonitorWidget/WidgetAccountActivity.swift Tests/WidgetAccountActivityTests.swift \
  -o "$tmp/widget-tests"
"$tmp/widget-tests"
