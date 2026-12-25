#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolSummaryTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -parse-as-library Shared/Models.swift Shared/GreenBarView.swift \
    PoolMonitorWidget/WidgetAccountActivity.swift docs/examples/CheckSummary.swift \
    -o "$tmp/check-summary"
"$tmp/check-summary"
