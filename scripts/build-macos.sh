#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This native macOS app must be built on macOS with Xcode tools." >&2
  exit 1
fi
arch="${1:-arm64}"
swift build -c release --arch "$arch"
bin="$(swift build -c release --arch "$arch" --show-bin-path)"
mkdir -p dist/MIND.app/Contents/MacOS
cp "$bin/MIND" dist/MIND.app/Contents/MacOS/MIND
cat > dist/MIND.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MIND</string>
<key>CFBundleIdentifier</key><string>com.zentreq.mind</string>
<key>CFBundleName</key><string>MIND</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSRemovableVolumesUsageDescription</key><string>Inspect connected storage when you refresh the inventory.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Inspect mounted network shares when you refresh the inventory.</string>
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - dist/MIND.app
/usr/bin/codesign --verify --strict dist/MIND.app
/usr/bin/ditto -c -k --sequesterRsrc --keepParent dist/MIND.app "dist/MIND-macos-$arch.zip"
echo "Packaged dist/MIND-macos-$arch.zip (ad-hoc signed, not notarized)"
