#!/bin/bash
# Build a local-only Catalyst test host. No device, user data, or production configuration.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-$PWD/build/SidebarQA/Catalyst}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
sdk=$(xcrun --sdk macosx --show-sdk-path)
dir="$(mktemp -d "${TMPDIR:-/tmp}/PoolNavigationTests.XXXXXXXX")"
trap 'rm -rf "$dir"' EXIT
bundle="$dir/OfflineMenuCheck.app"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.poolmonitor.offline-menu-check</string>
<key>CFBundleExecutable</key><string>OfflineMenuCheck</string>
<key>CFBundleName</key><string>OfflineMenuCheck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>UIDeviceFamily</key><array><integer>2</integer></array>
</dict></plist>
PLIST
sed '/^#if os(iOS)/,$d' PoolMonitorWidget/PoolMonitorWidget.swift > "$dir/Provider.swift"
sed -E 's#let hostBase = .*#let hostBase = "https://pool.example.com"#' PoolMonitor/QuotaView.swift > "$dir/QuotaView.swift"
xcrun swiftc -D POOL_LAYOUT_PREVIEW -target "$(uname -m)-apple-ios17.0-macabi" \
    -sdk "$sdk" -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" -parse-as-library \
    Shared/{GreenBarView,Models}.swift PoolMonitorWidget/WidgetAccountActivity.swift \
    "$dir/Provider.swift" Tests/PoolPreviewData.swift PoolMonitor/{PoolLayout,PoolPage,PoolNavigation,UsageView}.swift \
    "$dir/QuotaView.swift" Tests/PoolNavigationTests.swift -o "$bundle/Contents/MacOS/OfflineMenuCheck"
codesign --force --sign - --timestamp=none "$bundle"
"$bundle/Contents/MacOS/OfflineMenuCheck" "$out"
