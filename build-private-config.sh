#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/PrivateConfigTool"
BUILD="$HERE/build-private-config"
APP="$HERE/PrivateConfigTool.app"
ZIP="$HERE/PrivateConfigTool.zip"
mkdir -p "$BUILD"
rm -rf "$APP" "$ZIP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$SRC/Info.plist" "$APP/Contents/Info.plist"
cp "$SRC/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library \
    -target "${arch}-apple-macos12.0" \
    -framework SwiftUI -framework AppKit -framework CryptoKit \
    -o "$BUILD/PrivateConfigTool-$arch" "$SRC/PrivateConfigTool.swift"
done
lipo -create "$BUILD/PrivateConfigTool-arm64" "$BUILD/PrivateConfigTool-x86_64" \
  -output "$APP/Contents/MacOS/PrivateConfigTool"
chmod +x "$APP/Contents/MacOS/PrivateConfigTool"

SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "Signing with: $SIGN_IDENTITY"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  echo "WARNING: no Developer ID Application identity found; using ad-hoc signature."
  codesign --force --deep --sign - "$APP"
fi

NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [[ -n "$NOTARY_PROFILE" ]]; then
  if [[ -z "$SIGN_IDENTITY" ]]; then
    echo "ERROR: notarization requires a Developer ID Application identity." >&2
    exit 1
  fi
  echo "Submitting for notarization with profile: $NOTARY_PROFILE"
  rm -f "$BUILD/notarize.zip"
  ditto -c -k --keepParent "$APP" "$BUILD/notarize.zip"
  xcrun notarytool submit "$BUILD/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose=4 "$APP"
fi

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "APP: $APP"
echo "ZIP: $ZIP"
if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "Notarized and stapled."
fi
