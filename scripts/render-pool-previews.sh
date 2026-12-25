#!/bin/bash
# Render the dashboard in a safe content rectangle, without device chrome or live configuration.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolPagePreview.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# Substitute an example endpoint in the offline copy used for screenshots.
sed -E 's#let hostBase = .*#let hostBase = "https://pool.example.com"#' PoolMonitor/QuotaView.swift > "$tmp/QuotaView.swift"
xcrun --sdk macosx swiftc -parse-as-library -D POOL_LAYOUT_PREVIEW \
    Shared/Models.swift Shared/GreenBarView.swift \
    PoolMonitorWidget/WidgetAccountActivity.swift PoolMonitorWidget/PoolMonitorWidget.swift \
    PoolMonitor/PoolLayout.swift PoolMonitor/PoolPage.swift PoolMonitor/PoolNavigation.swift "$tmp/QuotaView.swift" \
    Tests/PoolPreviewData.swift Tests/PoolPagePreview.swift -o "$tmp/gallery"
"$tmp/gallery" "${1:-$PWD/build/DuoQA/Pages}"
