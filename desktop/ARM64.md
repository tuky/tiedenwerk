# Experimental Linux ARM64 desktop build

Unofficial build recipe for [Tiedenwerk](https://github.com/svenger87/tiedenwerk),
tested as a patch against upstream tag v1.52.0 (AGPL-3.0-only). No server-side
changes required. The native package is not yet built or validated on a Pi.

## Check the Raspberry Pi

```sh
uname -m
dpkg --print-architecture
cat /etc/os-release
free -h
```

Choose 64-bit Raspberry Pi OS (Debian 12 Bookworm or newer). A Pi 3 has an ARMv8
CPU but may be running a 32-bit OS. The Debian architecture must be `arm64`,
not merely an aarch64 kernel with 32-bit userspace. A 32-bit armhf package is
not provided by this recipe. The Pi 3's 1 GiB RAM may limit WebKitGTK and
especially building it; build on another arm64 host rather than on the Pi.

## Build on a native ARM64 Linux machine

Use Ubuntu 22.04 arm64 (same baseline as upstream's x86 build) or Debian
12 arm64 for broad compatibility. Install Node.js 22 and Rust stable per
their official instructions, then install:

```sh
sudo apt update
sudo apt install build-essential curl file libayatana-appindicator3-dev \
  librsvg2-dev libssl-dev libwebkit2gtk-4.1-dev patchelf
cd <path-to-Tiedenwerk-checkout>
bash desktop/dev/build-linux-arm64.sh 1.52.0
```

The same command is wrapped by GitHub Actions workflow
`desktop-arm64.yml` for a native Ubuntu ARM runner. A push to the
`arm64-v1.52.0` branch runs the build in a fork with Actions enabled. It tests the Rust code, checks the package's Debian
architecture and ELF machine, and runs upstream's packaged app smoke test
before making the unsigned package available as a workflow artifact.
No release is created, and no upstream signing key is needed. A private
fork may be constrained by GitHub's ARM runner availability.

## Install on the Pi (after a successful build)

Verify the downloaded package's checksum using the attached SHA256 file,
then install:

```sh
sha256sum -c Tiedenwerk_1.52.0_arm64.deb.sha256
sudo apt install ./Tiedenwerk_1.52.0_arm64.deb
tiedenwerk-desktop
```

On an ordinary desktop, this runs in a window. Tiedenwerk requires Cage for
its protected wall-screen mode: see [upstream Wall-Screen](../docs/wiki/Wall-Screen.md#linux).
Pi-specific touch, display power, GPU acceleration, night clock and radar
still need verification on a real Pi. Try the app in a normal desktop
session before configuring Cage. Native WebKitGTK is different from Chromium;
there is no guarantee of better rendering performance. For a Pi 3, set
per-device animations to Reduced or Off before benchmarking.

The package is independent from upstream's signed AppImage channel; .deb
packages are updated manually. Retain the source checkout, this patch and
upstream license/notice when distributing the package, and mark builds
unofficial. The existing Chromium kiosk remains an alternative on 32-bit
systems or if native WebKitGTK performs poorly; see
[upstream Raspberry Pi instructions](../docs/wiki/Wall-Screen.md#raspberry-pi-in-the-browser).
