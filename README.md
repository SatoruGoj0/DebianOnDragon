# DebOnDragon

Debian 13 (trixie, arm64) for the **Lenovo IdeaPad Slim 3 15Q8X10** (machine
type 83N3) with the **Snapdragon X X1-26-100** (Qualcomm Oryon, "Purwa").

The project builds:

- a mainline Linux kernel (v7.2, arm64 `defconfig` plus a config fragment and one QSEECOM allowlist patch) as Debian packages
- a devicetree for this exact laptop (`dts/x1p42100-lenovo-ideapad-slim3-15q8x10.dts`),
  derived from the laptop's own ACPI tables and from hardware logs
- `debondragon-support`, a package with the boot integration and diagnostic tools
- a live + installer ISO (XFCE, PipeWire, Calamares)

GitHub Actions builds everything on each push to `main` and publishes a release on `v*` tags.

- New install: [docs/install.md](docs/install.md)
- **Update the kernel on an installed system** (no reinstall) and roll back:
  [docs/kernel-upgrade.md](docs/kernel-upgrade.md)
- Test the hardware and report results: [docs/hardware-testing.md](docs/hardware-testing.md)

## Hardware support

**Status** is what has been seen working on a real 83N3. **Since** is the
release that implements it. Something that only compiles is never listed as
Working.

| Status | Meaning |
|---|---|
| **Working** | Verified on the 83N3 hardware |
| **Partial** | Works on hardware with known gaps |
| **Not working** | Tested on hardware and broken |
| **Experimental** | Implemented and compiled from hardware evidence, **not yet tested on hardware** |
| **Unsupported** | Not implemented (or deliberately disabled) |

| Component | Status | Since | Evidence / notes |
|---|---|---|---|
| Boot (GRUB, kernel, initramfs, NVMe root) | **Working** | v0.1.4 | Installed system boots; GRUB entry created from Windows. Series 7 adds `lenovo,ideapad-slim3-15q8x10` to the QSEECOM allowlist for UEFI variables (`efivarfs`) and PMK8350 RTC (`/dev/rtc0`). Second M.2 NVMe slot (`pcie3`) can be enabled opt-in via `DEBONDRAGON_NVME2=on` in `/etc/default/debondragon` |
| Internal display (eDP, 1920x1200) | **Working** | v0.1.3 | msm DRM drives the panel (`eDP-1 connected`) |
| GPU acceleration (Adreno X1-45) | **Working** | v0.1.0 | Needs `debondragon-firmware` zap shader and Mesa 26.x (`trixie` 25.0.7 falls back to software rendering; ISO pulls Mesa from `trixie-backports`) |
| Keyboard (I2C HID) | **Working** | v0.1.0 | Reported working (Fn+F4 mic mute arrives as an EC event and is still unhandled) |
| Touchscreen (ELAN 04F3:43B8) | **Working** | v0.1.0 | Reported working |
| Wi-Fi (WCN7850, ath12k) | **Working** | v0.1.0 | Reported working; ISO/support 0.6.0 switch `regulatory.db` to upstream so kernel signature checks pass |
| Bluetooth (WCN7850) | **Working** | next | Series 7 enables RFCOMM, BNEP, uinput and uhid; ISO ships PipeWire + `libspa-0.2-bluetooth` + `libldacbt-abr2`. LDAC playback, headset mic (HFP) and AVRCP touch controls reported working on hardware |
| Touchpad (ELAN 04F3:327E) | **Working** | v0.3.0 | Verified on hardware with kernel 7.2.0-debondragon-3: interrupts on TLMM 19 (decoded from the DSDT; the CRD's TLMM 3 never fired), continuous pointer motion in libinput, normal use. `check-dtb.sh` keeps TLMM 19 / level-low / pull-up in every future build; support 0.6.0 enables tap-to-click under Xorg/XFCE |
| Display brightness | **Partial** | v0.2.0 | Adjusting works on hardware. Started at minimum after every boot: systemd-backlight restored a stale 204/4095 (its 5% floor) because hard resets skip the save. support 0.2.1 saves the level once a minute when it changed and restores it exactly; without a saved level it starts at `DEBONDRAGON_MIN_BRIGHTNESS` (default 30%) |
| HDMI video output (1920x1080@60) | **Working** | v0.4.0 | Verified on hardware with kernel 7.2.0-debondragon-4 and a Samsung LS27D300G: DP link HBR2 x4, link training succeeds first time. Fix: DP lane orientation `data-lanes = <3 2 1 0>`. Converter: Parade PS176 |
| HDMI extended desktop (Hyprland) | **Working** | v0.4.0 | Verified: two monitors, pointer and windows move between them. Layout comes from your own Hyprland monitor rules |
| HDMI on at boot, hotplug, unplug/replug with active video, long runs | **Not yet verified** | v0.4.0 | support 0.3.0 switches HDMI on automatically for series-4 kernels (`DEBONDRAGON_HDMI=auto`); older kernels keep it off. Earlier kernels reset the laptop on unplug after failed training; tests in docs/hdmi-testing.md |
| Internal camera (USB 13d3:54bf) | **Working** | v0.2.0 | Reported working on hardware (UVC on usb_2 behind the PTN3222 repeater) |
| Fan / EC thermal control | **Experimental** | series 6 | `qcom-hamoa-ec` stays blacklisted. Series 6 throttles the CPUs at 75 °C and the GPU at 85 °C. Support 0.5.1 wrote a fan-1 curve capped at 4000 rpm, which this EC ignores (fan stayed at 0 rpm at 73.8 °C; EC debug mode `0x30` work is planned). Not yet confirmed to spin |
| SoC temperature sensors | **Working** | v0.1.0 | Zones read on hardware. Series 5, light use: every SoC zone 59–63 °C while the battery was 30 °C and the PMICs 37 °C |
| Headphones | **Working** | v0.4.0 | Kernel series 5, support 0.4.0, on the 83N3: the Headphones sink appears and playback works. Class-AB on the WCD9385. Needs the device ADSP firmware |
| Internal mics | **Working** | next | VA-macro DMICs on `hw:0,3`, powered by LDO1_B through the VA macro's `vdd-micb`. Verified on the 83N3: real signal, and a test tone from the speaker recorded ~50 dB above the noise floor |
| Headset mic | **Experimental** | v0.4.0 | The capture PCM is in the profile (`hw:0,2`). Not confirmed on hardware yet |
| Internal speakers | **Working** | next | Both speakers verified on the 83N3. The right amp's shutdown line is LPI gpio 13, not 12 like the left; with 12 it never attached and the right speaker was silent. PA volume is capped at 0 dB; there is no active speaker protection. Keep the volume moderate |
| Mute, volume down, volume up (F1/F2/F3) | **Experimental** | series 6 | On the 83N3 these keys arrive on the typing-keyboard node (`platform-a84000.i2c-event-kbd`, mode 660, `root:input`). Support 0.5.2 uses `loginctl show-seat seat0 -p ActiveSession`; support 0.6.0 adds `DEBONDRAGON_VOLKEYS=auto` to skip desktops that handle them natively (KDE, GNOME) while keeping XFCE/Hyprland handled |
| USB-A ports (2, multiport controller) | **Working** | v0.1.0 | Both ports used on hardware (mouse, install stick); USB 3 lanes enabled, speed not yet measured |
| USB-C port (`usb_1_ss0`) | **Untested** | v0.1.0 | The controller comes up. The 83N3 has one USB-C port: the CRD's second port controller (`usb_1_ss1`) carries the fingerprint reader instead. The CRD retimers don't answer, so role switching / alt mode don't work |
| Third USB controller (`usb_1_ss2`) | **N/A** | v0.2.0 | Disabled in this laptop's ACPI; its PHY carries HDMI |
| USB-C DisplayPort alt mode | **Unsupported** | — | Disabled: it blocked the internal display while ADSP firmware was missing |
| Battery status, charging info | **Untested** | v0.1.0 | Need the ADSP firmware from `debondragon-firmware` |
| SD card reader (GL9750 / BayHub, pcie5) | **Partial** | v0.1.0 | Probes with `sdhci-pci` and detects card presence on Genesys Logic GL9750 (`17a0:9750`); card read/write not yet tested |
| Suspend / resume | **Partial** | series 6 | Deep suspend resumes display, keyboard, Wi-Fi, camera and fingerprint reader cleanly; idle power draw (~3.5 W) remains open |
| Fingerprint reader | **Working** | support 0.5.2 | Goodix 27c6:650a on `usb_1_ss1`, USB 2.0 only, behind the eUSB2 repeater of the smb2360 at SID 0xb. fprintd enrolls and verifies. Devicetree only: the repeater, `vreg_l2d_0p9` always on, and TLMM 7 left alone (it is the reader's reset, not a camera repeater's). 80 of 80 boots with fprintd and the webcam checked after each; the reader survived a deep suspend on battery with the lid closed |

## Remaining hardware & known issues

- **Power off reboots**: `systemctl poweroff` currently restarts instead of powering off because the PMK8350 `PS_HOLD` reset type is set to hard reset and is not writable from Linux.
- **Suspend power draw**: deep suspend resumes reliably, but draws ~3.5 W until PCIe root ports enter D3cold.
- **Headset mic (3.5 mm jack)**: in the profile (`hw:0,2`), not confirmed on hardware.
- **Mute and volume keys**: support 0.6.0 runs `debondragon-volkeys` as root and skips KDE/GNOME by default (`DEBONDRAGON_VOLKEYS=auto`). Confirm under XFCE/Hyprland with docs/hardware-testing.md. Do not add your user to group `input`.
- **HDMI audio** stays silent: the T14s topology has no DisplayPort graphs.
- **USB-C retimers**: the CRD retimers don't answer, so role switching and
  DP alt mode don't work. The 83N3 has one USB-C port (`usb_1_ss0`); the
  CRD's second port controller (`usb_1_ss1`) is wired to the fingerprint
  reader.
- **Fan**: series 6+ throttles the CPUs at 75 °C and the GPU at 85 °C. This EC
  ignores the `0x20` temperature report and curve (`0x28`), and obeys debug mode
  (`0x30`) instead. `qcom-hamoa-ec` stays off until debug-mode fan control is
  integrated cleanly.
- **SD card reader**: GL9750 probes and reads card-detect; transfer with a card
  inserted is untested.

Device-signed firmware (audio/compute DSP, GPU zap shader) is signed for this
machine and can't be redistributed. `debondragon-firmware` copies it from your
Windows partition.

## Repository layout

| Path | What |
|---|---|
| `dts/` | Board devicetree: shared `.dtsi`, default board, and a `-speakers` file that is the same hardware (so an old `DEBONDRAGON_DTB` still boots) |
| `kernel/` | Config fragment, board patches, build script, config and module checks |
| `support/` | `debondragon-support` package: DTB hooks, GRUB entries, tools |
| `apps/earbuds/` | Earbuds app (GTK 4 + libadwaita) and its Waybar module: pair, connect, music/call mode, volume, microphone, battery |
| `iso/` | Root filesystem, firmware, GRUB and ISO assembly |
| `windows/` | Windows-side helpers: export firmware, create the GRUB boot entry |
| `scripts/` | ACPI/DSDT analysis, DTB assertions, lint |
| `hardware-reports/` | Data collected from this laptop (no serial numbers) |
| `docs/board-notes.md` | Where every devicetree choice comes from |
| `build.sh` | Builds everything; needs arm64 Debian 13 as root |

## Building

Any arm64 Debian 13 environment works, including WSL on the laptop itself or Docker:

```bash
docker run --rm --privileged -v "$PWD:/src" -w /src debian:trixie ./build.sh
```

Output in `out/`: the ISO, `linux-image-*.deb`, `linux-headers-*.deb`,
`debondragon-support_*_all.deb` and `SHA256SUMS`. `PACKAGES_ONLY=1` stops after
the packages (no ISO); `REBUILD_KERNEL=1` forces a kernel rebuild.

Every kernel build runs these checks and fails on a regression:

- `kernel/check-config.sh`: required options are set (built in where needed before the root filesystem mounts)
- `scripts/check-dtb.sh`: the compiled board DTB still states the hardware facts listed above
- `kernel/check-modules.sh`: every driver the DTB needs is in the package, and `depmod` resolves all module symbols
- `scripts/lint.sh`: syntax check and shellcheck for every script

## License

Unless noted otherwise in individual files, this repository is licensed under the
**BSD 3-Clause License** ([LICENSE](LICENSE)), matching the devicetree files
(`dts/`) and `alsa-ucm-conf`. `apps/earbuds/` remains under `GPL-3.0-or-later`.

## Background

This project replaces MacOnSnap, which explored native macOS on this laptop and
concluded it isn't feasible (no Qualcomm XNU port, no drivers, Apple licensing).
Linux has upstream Snapdragon X support, so here the work is a board port.
