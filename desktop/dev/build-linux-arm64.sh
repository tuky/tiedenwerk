#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# An unsigned native arm64 .deb; no upstream release credentials are required.
set -euo pipefail

if [[ $(uname -s) != Linux ]] || [[ $(dpkg --print-architecture 2>/dev/null || true) != arm64 ]]; then
  echo 'Run this on a 64-bit Debian/Ubuntu ARM machine (dpkg architecture arm64).' >&2
  exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
version=${1:-0.1.3}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo 'Pass a stable three-component package version (e.g. 1.52.0).' >&2
  exit 2
fi
cd "$root/desktop"
# .deb installs already disable the in-app updater. Don't create or sign
# updater artifacts, and keep the original Tiedenwerk server identity check.
npx --yes @tauri-apps/cli@2.13.0 build --ci --bundles deb \
  --config "{\"version\":\"$version\",\"bundle\":{\"createUpdaterArtifacts\":false}}"

pkg="src-tauri/target/release/bundle/deb/Tiedenwerk_${version}_arm64.deb"
[[ -f $pkg ]] || { echo "Expected package missing: $pkg" >&2; exit 1; }
[[ $(dpkg-deb -f "$pkg" Architecture) == arm64 ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dpkg-deb -x "$pkg" "$tmp"
LC_ALL=C readelf -h "$tmp/usr/bin/tiedenwerk-desktop" | grep -Eq 'Machine:[[:space:]]+AArch64'
(cd "$(dirname "$pkg")" && sha256sum "$(basename "$pkg")" > "$(basename "$pkg").sha256")
printf 'Native ARM64 package: %s\n' "$root/desktop/$pkg"
