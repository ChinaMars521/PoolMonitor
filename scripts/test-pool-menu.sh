#!/bin/bash
# Exercise the actual menu with input delivered to an invisible test window.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolMenuTests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun --sdk macosx swiftc -parse-as-library -D POOL_LAYOUT_PREVIEW \
    Shared/Models.swift Shared/GreenBarView.swift \
    PoolMonitorWidget/WidgetAccountActivity.swift PoolMonitorWidget/PoolMonitorWidget.swift \
    PoolMonitor/PoolLayout.swift PoolMonitor/PoolPage.swift PoolMonitor/PoolNavigation.swift \
    Tests/PoolPreviewData.swift Tests/PoolMenuTests.swift -o "$tmp/menu"
"$tmp/menu"
