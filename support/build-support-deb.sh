#!/bin/bash
# Build debondragon-support_<version>_all.deb from support/root.
# It carries the boot integration (DTB hooks, GRUB devicetree entries,
# kernel command line) and the diagnostic tools, so installed systems get
# fixes to them with a package upgrade instead of a reinstall.
# Usage: support/build-support-deb.sh <outdir> <linux-firmware staging dir>
#   (the staging dir is what iso/fetch-firmware.sh produces)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/build.conf"
out=$1
fw=$2
pkg=$(mktemp -d)
trap 'rm -rf "$pkg"' EXIT

cp -a "$here/support/root/." "$pkg/"
# Set modes explicitly: a checkout on NTFS (e.g. built from WSL or a dual
# boot) shows every file as executable, and systemd warns about that.
find "$pkg" -type d -exec chmod 755 {} +
find "$pkg" -type f -exec chmod 644 {} +
chmod 755 "$pkg"/usr/local/sbin/* "$pkg"/etc/grub.d/* \
          "$pkg"/etc/kernel/postinst.d/* "$pkg"/etc/kernel/postrm.d/* \
          "$pkg"/usr/lib/systemd/system-sleep/*

# Audio topology for the 83N3's two sound card names (default and -SPK),
# from linux-firmware (redistributable; licence files alongside).
tplg=$fw/qcom/x1e80100/LENOVO/21N1/X1E80100-LENOVO-Thinkpad-T14s-tplg.bin
test -f "$tplg" || { echo "missing $tplg" >&2; exit 1; }
install -d "$pkg/usr/lib/firmware/qcom/x1e80100" "$pkg/usr/share/doc/debondragon-support"
for card in X1E80100-LENOVO-IdeaPad-Slim3-15Q8X10 X1E80100-LENOVO-IdeaPad-Slim3-15Q8X10-SPK; do
	install -m 0644 "$tplg" "$pkg/usr/lib/firmware/qcom/x1e80100/$card-tplg.bin"
done
cp "$fw"/licenses/* "$pkg/usr/share/doc/debondragon-support/"
mkdir -p "$pkg/DEBIAN"

cat > "$pkg/DEBIAN/control" <<EOF
Package: debondragon-support
Version: $SUPPORT_VERSION
Architecture: all
Maintainer: DebOnDragon <noreply@users.noreply.github.com>
Section: admin
Priority: optional
Depends: grub-common, dpkg (>= 1.17), alsa-ucm-conf (>= 1.2.14), python3, i2c-tools, device-tree-compiler
Recommends: usbutils, pciutils, pipewire-pulse | pulseaudio, pulseaudio-utils, alsa-utils
Description: Lenovo IdeaPad Slim 3 15Q8X10 (83N3) boot integration and tools
 Keeps one devicetree per DebOnDragon kernel in /boot/dtb, loads it from
 GRUB (default entries use the newest kernel's devicetree; a "DebOnDragon
 kernels" submenu boots any installed kernel with its own), sets the kernel
 command line the 83N3 needs, keeps the panel brightness across boots and
 hard resets, selects the 83N3 audio profile (speakers, headphones, mics)
 and its DSP topology, reloads PulseAudio when the sound card appears,
 handles the mute and volume keys, and installs debondragon-firmware,
 debondragon-report, debondragon-ec-check, debondragon-fan and
 debondragon-bootlog. The fan reporter is opt-in.
EOF

# Files users are expected to edit keep their changes across upgrades.
cat > "$pkg/DEBIAN/conffiles" <<'EOF'
/etc/default/debondragon
/etc/modprobe.d/debondragon-ec.conf
EOF

cat > "$pkg/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = configure ]; then
	# Earlier ISOs copied overlay directories with UID 1001 ownership onto / and
	# /etc, breaking systemd-tmpfiles ("unsafe path transition"). Repair here.
	fixed_owner=0
	for p in / /etc /etc/initramfs-tools /etc/initramfs-tools/modules \
		/etc/calamares /etc/calamares/modules /etc/calamares/modules/packages.conf; do
		if [ -e "$p" ] && [ "$(stat -c %u "$p")" != 0 ]; then
			chown root:root "$p"
			fixed_owner=1
		fi
	done
	if [ "$fixed_owner" = 1 ] && [ -d /run/systemd/system ]; then
		systemd-tmpfiles --create 2>/dev/null || true
	fi
	# Series 6/7 kernels only trust the upstream wireless-regdb X.509 key.
	if [ -e /lib/firmware/regulatory.db-upstream ] && command -v update-alternatives >/dev/null; then
		if update-alternatives --query regulatory.db 2>/dev/null | grep -qx 'Value: /lib/firmware/regulatory.db-debian'; then
			update-alternatives --set regulatory.db /lib/firmware/regulatory.db-upstream >/dev/null || true
		fi
	fi
	/usr/local/sbin/debondragon-dtb-sync || true
	if [ -e /boot/grub/grub.cfg ] && command -v update-grub >/dev/null; then
		update-grub
	fi
	systemctl daemon-reload 2>/dev/null || true
	systemctl enable debondragon-backlight-save.timer 2>/dev/null || true
	# 0.4.1 started this in the user session, which cannot open the keyboard
	# node (root:input, mode 660). That package enabled it with a wants
	# symlink. The unit file is gone, so disable has no [Install] section
	# to follow; remove the link directly. The packaged mask
	# (/etc/systemd/user/debondragon-volkeys.service -> /dev/null) stops a
	# leftover enable.
	rm -f /etc/systemd/user/default.target.wants/debondragon-volkeys.service \
		/usr/lib/systemd/user/default.target.wants/debondragon-volkeys.service
	systemctl --global disable --now debondragon-volkeys.service 2>/dev/null || true
	if [ -d /run/systemd/system ]; then
		for userdir in /run/user/[0-9]*; do
			[ -d "$userdir" ] || continue
			uid=${userdir##*/}
			account=$(getent passwd "$uid" | cut -d: -f1) || true
			[ -n "$account" ] || continue
			systemctl --user --machine="${account}@" daemon-reload 2>/dev/null || true
			systemctl --user --machine="${account}@" stop debondragon-volkeys.service 2>/dev/null || true
		done
	fi
	systemctl enable debondragon-volkeys.service 2>/dev/null || true
	# Fan reporting writes the EC. It stays off until debondragon-fan enable.
	# A disable stamp must survive the upgrade. If it is already running,
	# restart it so the new curve is installed; a few seconds of silence
	# is inside the EC's hung-OS window.
	if [ -e /etc/debondragon/fan-disabled ]; then
		systemctl disable --now debondragon-fan.service 2>/dev/null || true
	elif [ -d /run/systemd/system ] && systemctl is-active --quiet debondragon-fan.service 2>/dev/null; then
		systemctl restart debondragon-fan.service 2>/dev/null || true
	fi
	if [ -d /run/systemd/system ]; then
		udevadm control --reload 2>/dev/null || true
		udevadm trigger --subsystem-match=input --action=change 2>/dev/null || true
		systemctl start debondragon-backlight-save.timer 2>/dev/null || true
		systemctl restart debondragon-volkeys.service 2>/dev/null || true
	fi
fi
EOF
chmod 755 "$pkg/DEBIAN/postinst"

cat > "$pkg/DEBIAN/prerm" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = remove ]; then
	systemctl disable --now debondragon-backlight-save.timer 2>/dev/null || true
	systemctl --global disable --now debondragon-volkeys.service 2>/dev/null || true
	if [ -d /run/systemd/system ]; then
		for userdir in /run/user/[0-9]*; do
			[ -d "$userdir" ] || continue
			uid=${userdir##*/}
			account=$(getent passwd "$uid" | cut -d: -f1) || true
			[ -n "$account" ] || continue
			systemctl --user --machine="${account}@" daemon-reload 2>/dev/null || true
			systemctl --user --machine="${account}@" stop debondragon-volkeys.service 2>/dev/null || true
		done
	fi
	systemctl disable --now debondragon-volkeys.service 2>/dev/null || true
	# Park the EC before the reporter disappears, if it was running.
	if systemctl is-active --quiet debondragon-fan.service 2>/dev/null; then
		/usr/local/sbin/debondragon-fan suspend || true
	fi
	systemctl disable --now debondragon-fan.service 2>/dev/null || true
fi
EOF
chmod 755 "$pkg/DEBIAN/prerm"

mkdir -p "$out"
dpkg-deb --root-owner-group -b "$pkg" "$out/debondragon-support_${SUPPORT_VERSION}_all.deb"
dpkg-deb -I "$out/debondragon-support_${SUPPORT_VERSION}_all.deb" | sed -n '1,6p'
