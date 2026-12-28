#!/usr/bin/env bash
# Package the unchanged, checksum-pinned upstream Native AOT CLI.
# No .NET SDK, installed VDF GUI or GUI launch is required.
set -euo pipefail
cd "$(dirname "$0")/.."
arch="${1:?arm64 or x86_64 required}"
app="${2:?app bundle path required}"
version="4.2.0"
commit="ffa0587957a34acccf8bea25a1d74855774507ea"
base="https://github.com/0x90d/videoduplicatefinder"
case "$arch" in
  arm64)
    platform=osx-arm64
    checksum=0ae467d0dc4b1ef4c1acf4fc7611e519bf268c47d26465867cb9060e551e0c9b
    ;;
  x86_64)
    platform=osx-x64
    checksum=bd50f0341876ff54685be17b10351697968de1573582f4588cf94b7100596fc9
    ;;
  *) echo "Unsupported VDF architecture: $arch" >&2; exit 1 ;;
esac
cache=".build/vdf-$version"
mkdir -p "$cache"
asset="CLI-$platform.tar.gz"
archive="$cache/$asset"
check_archive() {
  [[ -f "$archive" ]] && printf '%s  %s\n' "$checksum" "$archive" | /usr/bin/shasum -a 256 -c -
}
download() {
  /usr/bin/curl --fail --location --retry 3 --connect-timeout 20 --proto '=https' --proto-redir '=https' --tlsv1.2 --output "$2" "$1"
}
if ! check_archive; then
  echo "Downloading official VDF $version ($platform)…"
  download "$base/releases/download/v$version/$asset" "$archive.download"
  printf '%s  %s\n' "$checksum" "$archive.download" | /usr/bin/shasum -a 256 -c -
  mv "$archive.download" "$archive"
fi
# Include the corresponding upstream source at the exact release commit.
# This source archive is never executed; its commit and origin are documented.
source_archive="$cache/VDF-source-$version.tar.gz"
if [[ ! -s "$source_archive" ]]; then
  download "$base/archive/$commit.tar.gz" "$source_archive.download"
  /usr/bin/tar -tzf "$source_archive.download" >/dev/null
  mv "$source_archive.download" "$source_archive"
fi
/usr/bin/tar -tzf "$source_archive" >/dev/null
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
/usr/bin/tar -xzf "$archive" -C "$work"
engine="$work/outputCLI"
[[ -x "$engine/vdf-cli" ]] || { echo "Official archive has no executable outputCLI/vdf-cli." >&2; exit 1; }
/usr/bin/lipo "$engine/vdf-cli" -verify_arch "$arch"
/usr/bin/codesign --verify --strict "$engine/vdf-cli"
# Verify the release can actually launch on this Mac and supports our CLI.
# Skip execution for cross-architecture packages; architecture/signature checks still apply.
if [[ "$(uname -m)" == "$arch" ]]; then
  "$engine/vdf-cli" --version
  "$engine/vdf-cli" scan-and-compare --help > "$work/scan-help.txt"
  for option in --combined-matching --ai-matching --ai-partial --partial-clip-detection --db --format --output; do
    grep -Fq -- "$option" "$work/scan-help.txt" || { echo "VDF is missing required option: $option" >&2; exit 1; }
  done
fi
# Keep release files together. Debug symbols aren't required by the executable.
find "$engine" -maxdepth 1 \( -name '*.dSYM' -o -name '*.pdb' -o -name '._*' \) -exec rm -rf {} +
target="$app/Contents/Resources/VDF-engine"
rm -rf "$target"
mkdir -p "$app/Contents/Resources"
/usr/bin/ditto "$engine" "$target"
[[ -x "$target/vdf-cli" ]] || { echo "Copying VDF into the app failed." >&2; exit 1; }
/usr/bin/codesign --verify --strict "$target/vdf-cli"
cp "$source_archive" "$app/Contents/Resources/VDF-source-$version.tar.gz"
cat > "$app/Contents/Resources/VDF-SOURCE.txt" <<INFO
Video Duplicate Finder $version (AGPL-3.0-or-later)
Upstream: $base
Release: $base/releases/tag/v$version
Binary archive: $asset
SHA-256: $checksum
Corresponding source commit: $commit
Source: $base/archive/$commit.tar.gz
A copy of the exact corresponding source archive is included alongside this notice.
MIND uses the unmodified upstream CLI. See LICENSE and NOTICE.
INFO
echo "Bundled VDF $version."
