#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/PrivateConfigTool"
BUILD="$HERE/build-private-config"
APP="$HERE/PrivateConfigTool.app"
ZIP="$HERE/PrivateConfigTool.zip"
mkdir -p "$BUILD"
rm -rf "$APP" "$ZIP"
mkdir -p "$APP/Contents/MacOS"
cp "$SRC/Info.plist" "$APP/Contents/Info.plist"
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library \
    -target "${arch}-apple-macos12.0" \
    -framework SwiftUI -framework AppKit -framework CryptoKit \
    -o "$BUILD/PrivateConfigTool-$arch" "$SRC/PrivateConfigTool.swift"
done
lipo -create "$BUILD/PrivateConfigTool-arm64" "$BUILD/PrivateConfigTool-x86_64" \
  -output "$APP/Contents/MacOS/PrivateConfigTool"
chmod +x "$APP/Contents/MacOS/PrivateConfigTool"
codesign --force --deep --sign - "$APP" >/dev/null
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "APP: $APP"
echo "ZIP: $ZIP"
