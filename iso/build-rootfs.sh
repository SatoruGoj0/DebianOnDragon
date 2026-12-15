#!/bin/bash
# Build the live root filesystem: Debian + DebOnDragon kernel + firmware +
# board integration. Runs as root on arm64 Debian.
# Usage: iso/build-rootfs.sh <workdir>   (expects <workdir>/kernel-debs)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/build.conf"
work=$1
root=$work/rootfs

in_root() { chroot "$root" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 "$@"; }

unmount_all() {
	for m in run dev/pts dev sys proc; do
		mountpoint -q "$root/$m" && umount -l "$root/$m"
	done
	return 0
}
trap unmount_all EXIT

unmount_all
rm -rf "$root"
debootstrap --arch=arm64 --variant=minbase "$DEBIAN_SUITE" "$root" "$DEBIAN_MIRROR"

rm -f "$root/etc/apt/sources.list"
mkdir -p "$root/etc/apt/sources.list.d" "$root/etc/apt/preferences.d"
cat > "$root/etc/apt/sources.list.d/debian.sources" <<EOF
Types: deb
URIs: $DEBIAN_MIRROR
Suites: $DEBIAN_SUITE $DEBIAN_SUITE-updates $DEBIAN_SUITE-backports
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security
Suites: $DEBIAN_SUITE-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

cat > "$root/etc/apt/preferences.d/debondragon-mesa" <<EOF
# Adreno X1-45 GPU acceleration needs Mesa >= 26.x (trixie ships 25.0.7,
# which falls back to software rendering).
Package: src:mesa
Pin: release n=$DEBIAN_SUITE-backports
Pin-Priority: 500
EOF

mount -t proc proc "$root/proc"
mount -t sysfs sys "$root/sys"
mount --bind /dev "$root/dev"
mount --bind /dev/pts "$root/dev/pts"
mount -t tmpfs tmpfs "$root/run"

# No services start inside the build chroot.
printf '#!/bin/sh\nexit 101\n' > "$root/usr/sbin/policy-rc.d"
chmod 755 "$root/usr/sbin/policy-rc.d"

echo debondragon > "$root/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tdebondragon\n::1\tlocalhost ip6-localhost ip6-loopback\n' > "$root/etc/hosts"

# Image-only files (installer and initramfs configuration). Copy explicitly as
# root:root so checkout ownership (e.g. UID 1001 in CI) never leaks onto / or /etc.
overlay=$here/iso/overlay
while IFS= read -r d; do
	install -d -o 0 -g 0 -m 0755 "$root/${d#"$overlay/"}"
done < <(find "$overlay" -mindepth 1 -type d | sort)
while IFS= read -r f; do
	install -D -o 0 -g 0 -m 0644 "$f" "$root/${f#"$overlay/"}"
done < <(find "$overlay" -type f | sort)

in_root apt-get update
# Keep NVRAM untouched during live image builds and unattended GRUB package
# upgrades (Add-DebianBootEntry.ps1 creates the boot entry from Windows).
echo 'grub-efi-arm64 grub2/update_nvram boolean false' | chroot "$root" debconf-set-selections
# confold: keep our overlay versions of conffiles (e.g. initramfs modules).
grep -vE '^[[:space:]]*(#|$)' "$here/iso/packages.list" | xargs \
	chroot "$root" /usr/bin/env DEBIAN_FRONTEND=noninteractive \
	apt-get install -y -o Dpkg::Options::=--force-confold

# Board integration and tools, installed as a package so installed systems
# can upgrade them. Before the kernel, so its postinst hooks find them.
mkdir -p "$root/tmp/support"
cp "$work"/support-deb/debondragon-support_*_all.deb "$root/tmp/support/"
in_root sh -c 'dpkg -i /tmp/support/debondragon-support_*_all.deb'
rm -rf "$root/tmp/support"

# Series 6/7 kernels only trust the upstream wireless-regdb X.509 key.
in_root update-alternatives --set regulatory.db /lib/firmware/regulatory.db-upstream

# Only acts when the kernel command line has "debondragon.log".
in_root systemctl enable debondragon-bootlog.service

sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' "$root/etc/locale.gen"
in_root locale-gen
in_root update-locale LANG=en_US.UTF-8

mkdir -p "$root/tmp/kernel"
cp "$work"/kernel-debs/linux-image-*.deb "$root/tmp/kernel/"
in_root sh -c 'dpkg -i /tmp/kernel/linux-image-*.deb'
rm -rf "$root/tmp/kernel"

"$here/iso/fetch-firmware.sh" "$work" "$root/usr/lib/firmware"

kver=$(cat "$work/kernel-debs/RELEASE")
test -f "$root/boot/dtb/debondragon.dtb" || { echo "board dtb was not installed" >&2; exit 1; }
# Our Calamares packages.conf must survive calamares-settings-debian's
# conffile; Debian's version aborts the install (apt-get error 100).
grep -q try_remove "$root/etc/calamares/modules/packages.conf" ||
	{ echo "Calamares packages.conf override was replaced" >&2; exit 1; }
in_root dpkg-query -W -f='${Version}\n' libgl1-mesa-dri | grep -q '~bpo' ||
	{ echo "libgl1-mesa-dri was not installed from $DEBIAN_SUITE-backports" >&2; exit 1; }
in_root update-alternatives --query regulatory.db | grep -qx 'Value: /lib/firmware/regulatory.db-upstream' ||
	{ echo "regulatory.db alternative is not set to upstream" >&2; exit 1; }
for p in / /etc /etc/initramfs-tools /etc/initramfs-tools/modules /etc/calamares/modules/packages.conf; do
	owner=$(stat -c '%u:%g' "$root$p")
	[ "$owner" = "0:0" ] || { echo "$p has wrong ownership: $owner (expected 0:0)" >&2; exit 1; }
done
in_root update-initramfs -u -k "$kver"

in_root apt-get clean
rm -rf "$root"/var/lib/apt/lists/* "$root/usr/sbin/policy-rc.d" "$root"/var/log/*.log
: > "$root/etc/machine-id"
rm -f "$root/var/lib/dbus/machine-id"

unmount_all
du -sh "$root"
