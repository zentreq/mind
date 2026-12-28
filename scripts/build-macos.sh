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
mkdir -p dist/MIND.app/Contents/MacOS dist/MIND.app/Contents/Resources
# Generate a native multi-resolution icon using tools included with macOS.
icon_tmp="$(mktemp -d)"
trap 'rm -rf "$icon_tmp"' EXIT
iconset="$icon_tmp/MIND.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  /usr/bin/sips -z "$size" "$size" assets/MIND.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  twice=$((size * 2))
  /usr/bin/sips -z "$twice" "$twice" assets/MIND.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o dist/MIND.app/Contents/Resources/MIND.icns
cp "$bin/MIND" dist/MIND.app/Contents/MacOS/MIND
cp LICENSE NOTICE dist/MIND.app/Contents/Resources/
bash scripts/bundle-vdf.sh "$arch" dist/MIND.app
cat > dist/MIND.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MIND</string>
<key>CFBundleIdentifier</key><string>com.zentreq.mind</string>
<key>CFBundleName</key><string>MIND</string>
<key>CFBundleIconFile</key><string>MIND.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.6.2</string>
<key>CFBundleVersion</key><string>9</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSRemovableVolumesUsageDescription</key><string>Inspect connected storage when you refresh the inventory.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Inspect mounted network shares when you refresh the inventory.</string>
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - dist/MIND.app
/usr/bin/codesign --verify --strict dist/MIND.app
/usr/bin/ditto -c -k --sequesterRsrc --keepParent dist/MIND.app "dist/MIND-macos-$arch.zip"
echo "Packaged dist/MIND-macos-$arch.zip (ad-hoc signed, not notarized)"
