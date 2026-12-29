# Experimental Raspberry Pi kiosk image

This fork-only recipe combines an official **Raspberry Pi OS Lite (64-bit)**
image with the unofficial ARM64 Tiedenwerk client. It installs the client and
Cage on the image before first boot, so no client installation or compilation
is necessary on the Pi. It does not install a Tiedenwerk server or embed any
network credentials, account password or household data.

## Use the built image

1. Download the `tiedenwerk-pi-kiosk-image-arm64` ZIP artifact and extract it.
   It contains a compressed `.img.xz` and a SHA-256 file. From the extracted
   directory run `sha256sum -c Tiedenwerk-Pi-1.52.0-arm64.img.xz.sha256`.
2. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/), choose
   **Use Custom** and select the extracted `.img.xz`. Select the correct SD card
   (writing an image erases that card).
3. Use Imager's OS customization to set a separate administrator username
   (not `tiedenwerk-kiosk`), a strong password, hostname, time zone and
   Wi-Fi if required. Enable SSH only if wanted, preferably using a public key.
   Do not skip OS customization; it is needed for an independently usable
   administrator account.
4. Insert the card, connect display/touch/keyboard and boot. The dedicated
   password-locked, non-sudo `tiedenwerk-kiosk` account auto-launches
   Tiedenwerk under Cage on tty1. Enter your existing Tiedenwerk server URL
   and join code. Use the settings PIN to protect the screen. A keyboard
   may be required for initial configuration; the kiosk provides no on-screen
   keyboard by itself.
5. For maintenance, SSH with the configured admin account or use Ctrl+Alt+F2
   and log in as the admin. To disable kiosk autostart, remove only
   `/etc/systemd/system/getty@tty1.service.d/90-tiedenwerk-kiosk.conf`
   and reboot.

This is an experimental image. A successful image build validates the package
installation and filesystem integrity, **not boot, touch, GPU acceleration
or performance on a real Pi 3B**. Tiedenwerk's server must run separately
(e.g. on a home server). For weak devices, use Reduced or Off animations.

## Build it yourself

On ARM64 Debian/Ubuntu, install the host tools:

```sh
sudo apt install util-linux parted e2fsprogs xz-utils dpkg
```

Download the official Raspberry Pi OS Lite ARM64 image and its corresponding
publisher checksum. Download the ARM64 Tiedenwerk package from its successful
CI job and check both checksums before running. For example, from the source
checkout:

```sh
sudo bash desktop/dev/build-pi-image.sh \
  2026-12-24-raspios-trixie-arm64-lite.img.xz \
  Tiedenwerk_1.52.0_arm64.deb \
  Tiedenwerk-Pi-1.52.0-arm64.img.xz
```

The script uses a temporary image file and loop device; it never writes to a
physical SD card or the original image. It grows the root partition by 2 GiB,
installs the packages using the target OS apt repositories, configures kiosk
autostart and checks and compresses the result. It needs several GiB of free
disk space. The native ARM64 GitHub Actions workflow runs the same script
with a pinned official base image and its SHA-256. When the original client
artifact expires, build a fresh ARM64 package and supply its successful run ID
or use the downloaded local `.deb`. On an x86 workstation a working ARM64
binfmt/QEMU chroot is required, so the ARM64 runner is usually simpler.

The base is the official [Raspberry Pi OS Lite 64-bit image](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-24/2026-12-24-raspios-trixie-arm64-lite.img.xz);
its SHA-256 is `32c714792587ada27dc9fb56fce9fe6f5232705d2321635ee6866078427e8e34`.
The original OS packages retain their respective licenses; Tiedenwerk and this
recipe are AGPL-3.0-only. This is not an official Tiedenwerk or Raspberry Pi
image.
