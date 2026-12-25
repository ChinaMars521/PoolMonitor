#!/bin/bash
# Build a local Catalyst copy.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
out="${1:-$PWD/dist}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
[[ ! -e "$out/PoolMonitor.app" ]] || { echo "输出目录中已有 PoolMonitor.app，请选择空目录。" >&2; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/PoolMonitorMac.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp -R PoolMonitor PoolMonitorWidget PoolMonitor.xcodeproj "$tmp/"
mkdir -p "$tmp/Shared" "$tmp/docs/examples"
cp docs/examples/summary.json "$tmp/docs/examples/"
cp Shared/{GreenBarView,Models}.swift "$tmp/Shared/"
(
  cd "$tmp"
  sed -i '' 's/SUPPORTS_MACCATALYST = NO;/SUPPORTS_MACCATALYST = YES;/g; s/iphoneos iphonesimulator"/iphoneos iphonesimulator macosx"/g' PoolMonitor.xcodeproj/project.pbxproj
  xcodebuild -quiet -project PoolMonitor.xcodeproj -scheme PoolMonitor -configuration Release \
    -destination "platform=macOS,variant=Mac Catalyst,arch=$(uname -m)" -derivedDataPath "$tmp/dd" \
    SUPPORTS_MACCATALYST=YES SUPPORTED_PLATFORMS='iphoneos iphonesimulator macosx' TARGETED_DEVICE_FAMILY='1,2' \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS='' \
    DEVELOPMENT_TEAM='' ENABLE_USER_SCRIPT_SANDBOXING=YES ONLY_ACTIVE_ARCH=YES build
  app="$tmp/dd/Build/Products/Release-maccatalyst/PoolMonitor.app"
  mkdir AppIcon.iconset
  for size in 16 32 128 256 512; do
      sips -z "$size" "$size" PoolMonitor/Icons/AppIcon1024x1024.png --out "AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
      sips -z "$((2*size))" "$((2*size))" PoolMonitor/Icons/AppIcon1024x1024.png --out "AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
  plutil -replace CFBundleIconFile -string AppIcon.icns "$app/Contents/Info.plist"
  codesign --force --sign - --timestamp=none "$app"
  codesign --verify --deep --strict "$app"
  ditto "$app" "$out/PoolMonitor.app"
)
echo "$out/PoolMonitor.app"
