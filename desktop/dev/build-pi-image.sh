#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Customize a COPY of an official Raspberry Pi OS Lite image, never an SD device.
set -euo pipefail
usage() {
  cat <<'USAGE'
Usage: sudo bash build-pi-image.sh BASE.img.xz CLIENT_arm64.deb OUTPUT.img.xz
       BASE may also be an uncompressed .img file.
Requires Linux, util-linux, mount, parted, e2fsprogs, xz-utils, dpkg, coreutils,
ARM64 userspace execution (native ARM64 or already-configured binfmt/QEMU),
and internet access for the target OS apt repositories.
Verify the input image and package checksums against their trusted sources first.
No passwords, Wi-Fi credentials, or server addresses are embedded.
USAGE
}
[[ ${1:-} != --help ]] || { usage; exit 0; }
[[ $# == 3 ]] || { usage >&2; exit 2; }
[[ $EUID == 0 ]] || { echo "Run as root, preferably on a native ARM64 Linux build machine." >&2; exit 2; }
for tool in realpath losetup lsblk blkid mount umount mountpoint findmnt unshare parted e2fsck resize2fs xz dpkg-deb chroot sha256sum truncate; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 2; }
done
base=$(realpath -e -- "$1")
deb=$(realpath -e -- "$2")
out=$(realpath -m -- "$3")
[[ -f $base && -f $deb && $out == *.img.xz && ! -e $out && ! -e $out.sha256 ]] || { echo "Expected two regular input files and a new OUTPUT.img.xz path." >&2; exit 2; }
[[ $(dpkg-deb -f "$deb" Architecture) == arm64 ]] || { echo "The client package must be arm64." >&2; exit 2; }
[[ $(dpkg-deb -f "$deb" Package) == tiedenwerk ]] || { echo "Expected the Tiedenwerk Debian package." >&2; exit 2; }
mkdir -p -- "$(dirname -- "$out")"
work=$(mktemp -d -- "$(dirname -- "$out")/.tiedenwerk-image.XXXXXXXX")
root=$work/root
image=$work/base.img
loop=
cleanup() {
  local status=$?
  trap - EXIT INT TERM
  if mountpoint -q "$root"; then
    sync
    if ! umount -R "$root"; then
      echo "Could not safely unmount $root; leaving temporary files and loop device for inspection." >&2
      exit 1
    fi
  fi
  if [[ -n $loop ]]; then
    losetup -d "$loop" || { echo "Could not detach $loop; leaving temporary files." >&2; exit 1; }
  fi
  rm -rf -- "$work"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$root"
case $base in
  *.img.xz) xz -dc -- "$base" > "$image" ;;
  *.img) cp --sparse=always -- "$base" "$image" ;;
  *) echo "Unsupported image extension: $base" >&2; exit 2 ;;
esac
# Add space for WebKitGTK, GTK, Cage and their Debian dependencies.
truncate -s +2G "$image"
loop=$(losetup --find --show --partscan "$image")
for i in {1..30}; do [[ -b ${loop}p1 && -b ${loop}p2 ]] && break; sleep 1; done
[[ -b ${loop}p1 && -b ${loop}p2 ]] || { echo "Expected the official two-partition Pi OS layout." >&2; exit 1; }
[[ $(blkid -s TYPE -o value "${loop}p1") == vfat && $(blkid -s TYPE -o value "${loop}p2") == ext4 ]] || { echo "Unexpected partition filesystems." >&2; exit 1; }
# Resize only the image's root partition. Preserve boot partition and PARTUUID.
parted -s "$loop" resizepart 2 100%
if command -v partprobe >/dev/null; then partprobe "$loop"; fi
# Reattach so the kernel sees the enlarged partition, including on CI runners.
losetup -d "$loop"
loop=
if command -v udevadm >/dev/null; then udevadm settle --timeout=30; fi
for i in {1..30}; do [[ -z $(losetup -j "$image") ]] && break; sleep 1; done
[[ -z $(losetup -j "$image") ]] || { echo "Resize mapping still busy" >&2; exit 1; }
loop=$(losetup --find --show --partscan "$image")
for i in {1..30}; do [[ -b ${loop}p2 ]] && break; sleep 1; done
e2fsck -pf "${loop}p2" || [[ $? == 1 ]]
resize2fs "${loop}p2"
mount "${loop}p2" "$root"
[[ -f "$root/etc/os-release" && -d "$root/boot/firmware" ]] || { echo "Not a supported Raspberry Pi OS root filesystem." >&2; exit 1; }
mount "${loop}p1" "$root/boot/firmware"
[[ -f "$root/boot/firmware/config.txt" ]] || { echo "Raspberry Pi boot files missing." >&2; exit 1; }
# Confirm the target can actually execute before changing its filesystem further.
[[ $(chroot "$root" dpkg --print-architecture) == arm64 ]] || { echo "Need a working ARM64 chroot, not armhf." >&2; exit 1; }
# Keep the host's network namespace for apt but never mount the host /run.
# Chroot bind mounts are created only in a private mount and PID namespace.
# Exiting its PID 1 terminates any stray package-maintainer subprocesses.
for f in resolv.conf policy-rc.d; do
  if [[ $f == resolv.conf ]]; then src="$root/etc/$f"; else src="$root/usr/sbin/$f"; fi
  if [[ -e $src || -L $src ]]; then mv -- "$src" "$work/$f.original"; fi
done
cp -L /etc/resolv.conf "$root/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$root/usr/sbin/policy-rc.d"
chmod 0755 "$root/usr/sbin/policy-rc.d"
install -m 0644 "$deb" "$root/tmp/Tiedenwerk_arm64.deb"
unshare --mount --pid --fork --kill-child --mount-proc="$root/proc" \
  bash -euc '
    mount --make-rprivate /
    mount --bind /dev "$1/dev"
    mount --bind /sys "$1/sys"
    mount -o remount,bind,ro "$1/sys"
    exec chroot "$1" /bin/bash -eux
  ' bash "$root" <<'CHROOT'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get -o Dpkg::Use-Pty=0 install -y --no-install-recommends /tmp/Tiedenwerk_arm64.deb cage dbus-user-session dbus-x11 fonts-dejavu wlopm
# A dedicated, password-locked, non-admin account. Keep UID 1000 free for Imager.
id tiedenwerk-kiosk >/dev/null 2>&1 || useradd --uid 2000 --create-home --shell /bin/bash tiedenwerk-kiosk
passwd --lock tiedenwerk-kiosk
for group in video render input audio; do
  if getent group "$group" >/dev/null; then usermod -aG "$group" tiedenwerk-kiosk; fi
done
cat > /home/tiedenwerk-kiosk/.bash_profile <<'PROFILE'
# Launch only on the physical console; exiting Cage exits the login session.
if [ "$(tty)" = /dev/tty1 ]; then
  exec dbus-run-session -- cage -- tiedenwerk-desktop
fi
PROFILE
chown tiedenwerk-kiosk:tiedenwerk-kiosk /home/tiedenwerk-kiosk/.bash_profile
chmod 0644 /home/tiedenwerk-kiosk/.bash_profile
mkdir -p /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/90-tiedenwerk-kiosk.conf <<'GETTY'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin tiedenwerk-kiosk --noclear %I $TERM
RestartSec=5
GETTY
test -x /usr/bin/tiedenwerk-desktop
test -x /usr/bin/cage
test -x /usr/bin/wlopm
dpkg-query -W -f='${Package} ${Version} ${Architecture}\n' tiedenwerk cage wlopm libwebkit2gtk-4.1-0
id tiedenwerk-kiosk
! id -nG tiedenwerk-kiosk | grep -qw sudo
rm -f /tmp/Tiedenwerk_arm64.deb
apt-get clean
rm -rf /var/lib/apt/lists/*
# Do not clone machine identity or SSH host keys from a build environment.
truncate -s 0 /etc/machine-id
rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub
CHROOT
# Restore OS defaults used by first-boot provisioning.
rm -f "$root/etc/resolv.conf" "$root/usr/sbin/policy-rc.d"
[[ ! -e $work/resolv.conf.original && ! -L $work/resolv.conf.original ]] || mv "$work/resolv.conf.original" "$root/etc/resolv.conf"
[[ ! -e $work/policy-rc.d.original && ! -L $work/policy-rc.d.original ]] || mv "$work/policy-rc.d.original" "$root/usr/sbin/policy-rc.d"
sync
umount "$root/boot/firmware"
umount "$root"
! mountpoint -q "$root"
lsblk -o NAME,TYPE,MOUNTPOINTS "$loop"
if findmnt -rn -S "${loop}p2"; then
  echo "Root partition was not unmounted" >&2
  exit 1
fi
# udev and the kernel can briefly retain the partition after recursive unmount.
# Close the old mapping completely, then check the unmounted filesystem on a
# fresh loop mapping. Do not ignore a filesystem check failure.
losetup -d "$loop"
loop=
if command -v udevadm >/dev/null; then udevadm settle --timeout=30; fi
for i in {1..30}; do
  [[ -z $(losetup -j "$image") ]] && break
  sleep 1
done
[[ -z $(losetup -j "$image") ]] || { echo "Image still held by a loop mapping; refusing to compress." >&2; losetup -j "$image"; exit 1; }
loop=$(losetup --find --show --partscan "$image")
for i in {1..30}; do [[ -b ${loop}p2 ]] && break; sleep 1; done
if command -v udevadm >/dev/null; then udevadm settle --timeout=30; fi
[[ -b ${loop}p2 ]]
if findmnt -rn -S "${loop}p2"; then
  echo "Root partition unexpectedly mounted after detaching; refusing to check." >&2
  exit 1
fi
for i in {1..5}; do
  status=0
  LC_ALL=C e2fsck -pf "${loop}p2" > "$work/fsck.log" 2>&1 || status=$?
  cat "$work/fsck.log"
  if [[ $status == 0 || $status == 1 ]]; then break; fi
  if grep -qi 'in use' "$work/fsck.log" && [[ $i != 5 ]]; then sleep 2; else exit "$status"; fi
done
losetup -d "$loop"
loop=
if command -v udevadm >/dev/null; then udevadm settle --timeout=30; fi
for i in {1..30}; do [[ -z $(losetup -j "$image") ]] && break; sleep 1; done
[[ -z $(losetup -j "$image") ]] || { echo "Image still mapped after fsck; refusing to compress." >&2; exit 1; }
# Keep the output atomically separate from the original; don't touch any SD card.
xz -T 2 -3 -c -- "$image" > "$work/result.img.xz"
xz -t "$work/result.img.xz"
mv -n -- "$work/result.img.xz" "$out"
[[ ! -e $work/result.img.xz ]] || { echo "Output appeared during build; refusing to overwrite." >&2; exit 1; }
(cd -- "$(dirname -- "$out")" && sha256sum "$(basename -- "$out")" > "$(basename -- "$out").sha256")
if [[ -n ${SUDO_UID:-} && -n ${SUDO_GID:-} ]]; then chown "$SUDO_UID:$SUDO_GID" "$out" "$out.sha256"; fi
printf 'Flashable image: %s\n' "$out"
