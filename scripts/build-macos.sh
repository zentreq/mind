#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This native macOS app must be built on macOS with Apple Command Line Tools." >&2
  exit 1
fi
arch="${1:-arm64}"
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch" >&2; exit 1 ;; esac
# Legal notices are required in every app bundle. Check before compiling;
# a missing local checkout file can be recovered from the committed Git blob.
for legal in LICENSE NOTICE; do
  if [[ ! -s "$legal" ]]; then
    if ! git cat-file -e "HEAD:$legal" 2>/dev/null; then
      echo "Required license file $legal is missing. Restore it from the official MIND source checkout before building." >&2
      exit 1
    fi
    echo "$legal is missing locally; packaging the committed copy from Git."
  fi
done
swift build -c release --arch "$arch"
bin="$(swift build -c release --arch "$arch" --show-bin-path)"
mkdir -p dist

# Stage a complete, verified bundle and ZIP away from the previous release.
# An interrupted or failed package must never overwrite the existing app.
stage="$(mktemp -d "$PWD/dist/.mind-build.XXXXXX")"
app="$stage/MIND.app"
zip="$stage/MIND-macos-$arch.zip"
previous_app="$stage/previous.app"
previous_zip="$stage/previous.zip"
published_app=false
publishing=false
cleanup() {
  local result=$?
  trap - EXIT
  if [[ "$publishing" == true && "$result" != 0 ]]; then
    # Roll back only paths this build has moved into place.
    if [[ "$published_app" == true ]]; then rm -rf dist/MIND.app; fi
    if [[ -d "$previous_app" ]]; then mv "$previous_app" dist/MIND.app; fi
    if [[ -f "$previous_zip" ]]; then
      rm -f "dist/MIND-macos-$arch.zip"
      mv "$previous_zip" "dist/MIND-macos-$arch.zip"
    fi
  fi
  rm -rf "$stage"
  if [[ "$result" != 0 ]]; then
    echo "MIND build failed; the prior packaged app has not been replaced by an incomplete build." >&2
  fi
  exit "$result"
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

# Generate a native multi-resolution icon using tools included with macOS.
iconset="$stage/MIND.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  /usr/bin/sips -z "$size" "$size" assets/MIND.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  twice=$((size * 2))
  /usr/bin/sips -z "$twice" "$twice" assets/MIND.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$app/Contents/Resources/MIND.icns"
cp "$bin/MIND" "$app/Contents/MacOS/MIND"
for legal in LICENSE NOTICE; do
  if [[ -s "$legal" ]]; then
    cp "$legal" "$app/Contents/Resources/$legal"
  else
    git show "HEAD:$legal" > "$app/Contents/Resources/$legal"
  fi
  [[ -s "$app/Contents/Resources/$legal" ]] || {
    echo "Required license file $legal is empty in the staged bundle." >&2
    exit 1
  }
done
bash scripts/bundle-vdf.sh "$arch" "$app"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MIND</string>
<key>CFBundleIdentifier</key><string>com.zentreq.mind</string>
<key>CFBundleName</key><string>MIND</string>
<key>CFBundleIconFile</key><string>MIND.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.9.1</string>
<key>CFBundleVersion</key><string>18</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSRemovableVolumesUsageDescription</key><string>Inspect connected storage when you refresh the inventory.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Inspect mounted network shares when you refresh the inventory.</string>
</dict></plist>
PLIST

engine="$app/Contents/Resources/VDF-engine/vdf-cli"
[[ -x "$engine" ]] || { echo "VDF is absent or not executable inside the staged app." >&2; exit 1; }
/usr/bin/lipo "$app/Contents/MacOS/MIND" -verify_arch "$arch"
/usr/bin/lipo "$engine" -verify_arch "$arch"
/usr/bin/codesign --verify --strict "$engine"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
[[ -s "$zip" ]] || exit 1

# Only publish after both binaries, bundle signature and archive have passed.
publishing=true
if [[ -e dist/MIND.app ]]; then mv dist/MIND.app "$previous_app"; fi
if [[ -e "dist/MIND-macos-$arch.zip" ]]; then mv "dist/MIND-macos-$arch.zip" "$previous_zip"; fi
mv "$app" dist/MIND.app
published_app=true
mv "$zip" "dist/MIND-macos-$arch.zip"
publishing=false
echo "Packaged dist/MIND-macos-$arch.zip (ad-hoc signed, not notarized)"
echo "Verified bundled VDF: dist/MIND.app/Contents/Resources/VDF-engine/vdf-cli"


