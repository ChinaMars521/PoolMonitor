#!/bin/bash
# Package a clean, unsigned arm64 iOS application and WidgetKit extension.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root="$PWD"
case "$*" in
    "") sdk="$(xcrun --sdk iphoneos --show-sdk-path)" ;;
    --duo) sdk="${DUO_LINK_SDK:-$(xcrun --sdk iphoneos --show-sdk-path)}" ;;
    *) echo "Usage: bash scripts/package-ios.sh [--duo]" >&2; exit 2 ;;
esac
sdk="$(cd "$sdk" && pwd)"
name="$(plutil -extract CanonicalName raw "$sdk/SDKSettings.plist")"
version="$(plutil -extract Version raw "$sdk/SDKSettings.plist")"
build="$(plutil -extract ProductBuildVersion raw "$sdk/System/Library/CoreServices/SystemVersion.plist")"
[[ "$name" == "iphoneos$version" ]] || { echo "An iPhoneOS device SDK is required." >&2; exit 1; }
if [[ "$*" == --duo ]] && ! awk -F. '{ exit !($1>27 || ($1==27 && $2>=1)) }' <<<"$version"; then
    echo "Use the iOS 27.1+ device SDK to support full-screen layout on iPhone Duo." >&2
    exit 1
fi
args=(ARCHS=arm64 DEVELOPMENT_TEAM= GCC_GENERATE_DEBUGGING_SYMBOLS=NO)
if [[ "$*" == --duo && -n "${DUO_LINK_SDK:-}" ]]; then
    for fw in UIKit SwiftUI Foundation Charts WebKit WidgetKit; do
        test -s "$sdk/System/Library/Frameworks/$fw.framework/$fw.tbd"
    done
    args+=("OTHER_LDFLAGS=\$(inherited) -isysroot \"$sdk\"")
fi
mkdir -p build dist
tmp="$(mktemp -d "$root/build/Release.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcodebuild -quiet -project PoolMonitor.xcodeproj -target PoolMonitor -configuration Release -sdk iphoneos \
    "CONFIGURATION_BUILD_DIR=$tmp/products" "OBJROOT=$tmp/objects" "SYMROOT=$tmp/products" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO AD_HOC_CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY= \
    "${args[@]}" build
app="$tmp/Payload/PoolMonitor.app"
widget="$app/PlugIns/PoolMonitorWidget.appex"
mkdir -p "$tmp/Payload"
ditto --norsrc --noextattr "$tmp/products/PoolMonitor.app" "$app"
for bundle in "$app" "$widget"; do
    info="$bundle/Info.plist"
    executable="$bundle/$(plutil -extract CFBundleExecutable raw "$info")"
    test -x "$executable"
    # Remove absolute object paths from Mach-O debug symbols before distribution.
    xcrun strip -S -x "$executable"
    cmp "$root/docs/examples/summary.json" "$bundle/summary.json"
    [[ "$(xcrun lipo -archs "$executable")" == arm64 ]]
    details="$(xcrun vtool -show-build "$executable")"
    [[ "$(awk '$1=="platform"{print $2}' <<<"$details")" == IOS ]]
    [[ "$(awk '$1=="sdk"{print $2}' <<<"$details")" == "$version" ]]
    [[ "$(awk '$1=="minos"{print $2}' <<<"$details")" == "$(plutil -extract MinimumOSVersion raw "$info")" ]]
    if [[ "$*" == --duo && -n "${DUO_LINK_SDK:-}" ]]; then
        # Record the linker SDK only after validating LC_BUILD_VERSION.
        plutil -replace DTSDKName -string "$name" "$info"
        plutil -replace DTSDKBuild -string "$build" "$info"
        plutil -replace DTPlatformVersion -string "$version" "$info"
        plutil -replace DTPlatformBuild -string "$build" "$info"
    fi
    [[ "$(plutil -extract DTSDKName raw "$info")" == "$name" ]]
    for key in CFBundleShortVersionString CFBundleVersion; do
        [[ "$(plutil -extract "$key" raw "$info")" == "$(plutil -extract "$key" raw "$app/Info.plist")" ]]
    done
    plutil -lint "$info"
    echo "$(basename "$executable") · arm64 · link SDK $version"
done
[[ "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget/Info.plist")" == com.apple.widgetkit-extension ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$widget/Info.plist")" == "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist").widget" ]]
test -s "$widget/Metadata.appintents/extract.actionsdata"
test -s "$app/AppIcon60x60@3x.png"
if find "$app" \( -name _CodeSignature -o -name '*.mobileprovision' -o -name '*.p12' -o -name '*.swift' -o -name '*.xctest' \) -print -quit | grep -q .; then
    echo 'Unexpected signing material or source in unsigned package.' >&2
    exit 1
fi
cd "$tmp"
zip -X -q -r -9 PoolMonitor.ipa Payload
unzip -tq PoolMonitor.ipa
python3 -B "$root/scripts/verify-ipa.py" "$tmp/PoolMonitor.ipa"
mv PoolMonitor.ipa "$root/dist/PoolMonitor.ipa"
chmod 600 "$root/dist/PoolMonitor.ipa"
echo "PoolMonitor $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") ($(plutil -extract CFBundleVersion raw "$app/Info.plist"))"
shasum -a 256 "$root/dist/PoolMonitor.ipa"
