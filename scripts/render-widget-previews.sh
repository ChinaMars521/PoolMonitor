#!/bin/bash
# Render only synthetic data with macOS SwiftUI, without a running iOS Simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/PoolMonitorPreview.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -parse-as-library Shared/Models.swift Shared/GreenBarView.swift \
  PoolMonitorWidget/WidgetAccountActivity.swift PoolMonitorWidget/PoolWidgetViews.swift \
  PoolMonitorWidget/PoolMonitorWidget.swift Tests/WidgetPreview.swift -o "$tmp/gallery"
"$tmp/gallery" "${1:-$PWD/build/WidgetGallery}"
