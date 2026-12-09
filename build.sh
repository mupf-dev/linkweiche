#!/bin/bash
# Baut LinkWeiche.app. Mit --install wird die App nach /Applications (bzw. ~/Applications) kopiert.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/LinkWeiche.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Universal-App: für Apple Silicon und Intel getrennt kompilieren und zusammenführen
for ARCH in arm64 x86_64; do
  echo "▸ Kompiliere ($ARCH) …"
  swiftc -O -parse-as-library -swift-version 5 \
    -target "$ARCH-apple-macos13.0" \
    Sources/*.swift \
    -o "build/LinkWeiche-$ARCH"
done
lipo -create build/LinkWeiche-arm64 build/LinkWeiche-x86_64 -output "$APP/Contents/MacOS/LinkWeiche"
rm build/LinkWeiche-arm64 build/LinkWeiche-x86_64

cp Info.plist "$APP/Contents/Info.plist"

echo "▸ Erzeuge Icon …"
swift Tools/MakeIcon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

echo "▸ Signiere (ad hoc) …"
codesign --force --sign - "$APP"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

if [[ "${1:-}" == "--install" ]]; then
  DEST=/Applications
  [[ -w "$DEST" ]] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
  pkill -x LinkWeiche 2>/dev/null || true
  rm -rf "$DEST/LinkWeiche.app"
  cp -R "$APP" "$DEST/"
  "$LSREGISTER" -f "$DEST/LinkWeiche.app"
  echo "✓ Installiert: $DEST/LinkWeiche.app"
  open "$DEST/LinkWeiche.app"
else
  "$LSREGISTER" -f "$APP"
  echo "✓ Gebaut: $APP  (zum Installieren: ./build.sh --install)"
fi
