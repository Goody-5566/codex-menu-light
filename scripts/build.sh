#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="dist/Codex 状态灯.app"
mkdir -p .build/modules "$app/Contents/MacOS" "$app/Contents/Resources"

for arch in arm64 x86_64; do
    xcrun --sdk macosx swiftc -swift-version 6 -O \
        -target "$arch-apple-macos13.0" -module-cache-path "$PWD/.build/modules" \
        -file-prefix-map "$PWD=." Sources/*.swift -o ".build/CodexMenuLight-$arch"
done

lipo -create .build/CodexMenuLight-arm64 .build/CodexMenuLight-x86_64 -output .build/CodexMenuLight
install -m 755 .build/CodexMenuLight "$app/Contents/MacOS/CodexMenuLight"
install -m 644 Info.plist "$app/Contents/Info.plist"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE"
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
archive="dist/Codex-Menu-Light-$version-macOS.zip"
tmp_archive=".build/Codex-Menu-Light-package.zip"
rm -f "$tmp_archive"
ditto -c -k --sequesterRsrc --keepParent "$app" "$tmp_archive"
mv "$tmp_archive" "$archive"
printf '%s\n' "$app" "$archive"
