#!/usr/bin/env bash
# Build the RAM-only transit initramfs for ZTE G100P-17N3 (512 MiB NAND) from source.
# Device profile zte_g100s-17n3-migrate: the same board, but its DTS keeps the UBI
# partition from being attached, so nothing on flash is touched while it runs from RAM.
# It is used to reach the 464 MiB layout from stock firmware (zttl kit: it carries
# zwrt-g100-install, zwrt-g100-restore and the static helper zwrt-nandblk from the
# zte-g100-migrate package) and for serial/TFTP rescue.
# It is never written to flash as a system and must not be uploaded in LuCI.
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g100p_transit.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Result: firmware/zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb, checked with
# scripts/check_transit_itb.py. Hard limits (the build fails otherwise): separate xz initrd,
# zte-g100-migrate + uboot-envtools + ubi-utils + nand-utils selected, no LuCI or WireGuard
# tools, ITB <= 0xf00000 bytes. If firmware/ also holds a Full sysupgrade.bin,
# scripts/make_zttl_kit.sh packs the kit (run_build_g100p.sh does that automatically).
# Options (ZWRT_SRC, ZWRT_BRANCH, BUILD_DIR, ...): see wsl_build_common.sh.
set -euo pipefail
ZWRT_DEVICE=zte_g100s-17n3-migrate
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

# U-Boot loads the image with "nand read 0x88000000 <offset> 0xf00000" (zttl one-shot env,
# the final env and the Heroicus flow), so 15 MiB is a hard limit.
TRANSIT_MAX_BYTES=$((0xf00000))

# Must be =y after defconfig, and must not be =y (they make the image too big or are not
# wanted in a RAM tool). The image/Config.in exceptions for this profile and the -pkg
# entries in Device/zte_g100s-17n3-migrate are what make the second list hold.
# (kmod-zte-fnoffload stays: zte-core depends on it, and it brings the tunnel modules it
# depends on, kmod-wireguard among them. The ITB size check below is the hard limit for
# everything else.)
TRANSIT_REQUIRED=(
  CONFIG_TARGET_ROOTFS_INITRAMFS
  CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE
  CONFIG_TARGET_INITRAMFS_COMPRESSION_XZ
  CONFIG_PACKAGE_zte-g100-migrate
  CONFIG_PACKAGE_uboot-envtools
  CONFIG_PACKAGE_ubi-utils
  CONFIG_PACKAGE_nand-utils
  CONFIG_PACKAGE_dropbear
)
TRANSIT_FORBIDDEN=(
  CONFIG_PACKAGE_luci
  CONFIG_PACKAGE_luci-base
  CONFIG_PACKAGE_default-settings-chn
  CONFIG_PACKAGE_block-mount
  CONFIG_PACKAGE_wireguard-tools
  CONFIG_PACKAGE_zx-sec-ctl
  CONFIG_PACKAGE_kmod-mt7996e
  CONFIG_PACKAGE_zte-fttrd
)

check_transit_config() {
  local s bad=0
  for s in "${TRANSIT_REQUIRED[@]}"; do
    grep -qx "$s=y" .config || { echo "[ERROR] transit config: $s is not =y" >&2; bad=1; }
  done
  for s in "${TRANSIT_FORBIDDEN[@]}"; do
    if grep -qx "$s=y" .config; then
      echo "[ERROR] transit config: $s=y (too big / not wanted in the RAM transit)" >&2
      bad=1
    fi
  done
  [ "$bad" = 0 ] || zwrt_die "transit .config check failed (see image/Config.in and Device/zte_g100s-17n3-migrate)"
  echo "[+] transit .config: separate xz initrd, zte-g100-migrate and tools selected, no LuCI or WireGuard tools"
}

build_transit() {
  cd "$BUILD_DIR"
  rm -rf "$BUILD_DIR/files" "$BUILD_DIR/package/luci-theme-winbox"

  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  # Links of an older run would shadow the packages that moved into the core tree
  rm -rf package/feeds
  ./scripts/feeds install -a

  echo "[*] Configuring ${ZWRT_DEVICE} transit initramfs (separate initrd FIT)"
  zwrt_device_config > .config
  cat >> .config <<'EOF'
CONFIG_TARGET_ROOTFS_INITRAMFS=y
CONFIG_DEVEL=y
CONFIG_CCACHE=y
# CONFIG_USE_APK is not set
EOF
  # Same order as the G7615AV5 transit build: defconfig, then the missing-macros reset
  make defconfig
  zwrt_security_check
  zwrt_check_device_config
  check_transit_config
  make tools/missing-macros/clean
  zwrt_make_image
}

collect_transit() {
  local name="zwrt-zte-zx279133-${ZWRT_DEVICE}-initramfs.itb" size py=python3
  zwrt_collect . "*-${ZWRT_DEVICE}-initramfs*.itb" "$name"
  size=$(stat -c %s "$REPO_DIR/firmware/$name")
  if [ "$size" -gt "$TRANSIT_MAX_BYTES" ]; then
    rm -f "$REPO_DIR/firmware/$name"
    zwrt_die "$name is $size bytes, more than the 15 MiB (0xf00000) U-Boot read window; removed. Slim the zte_g100s-17n3-migrate package list."
  fi
  echo "[+] $name: $size bytes (fits the 15 MiB read window)"
  command -v python3 >/dev/null 2>&1 || py=python
  if ! "$py" "$REPO_DIR/scripts/check_transit_itb.py" "$REPO_DIR/firmware/$name"; then
    rm -f "$REPO_DIR/firmware/$name"
    zwrt_die "$name failed scripts/check_transit_itb.py; removed"
  fi
  zwrt_finish_collect .
}

# scripts/remote/run_build_g100p.sh may source this file and call build_transit itself
[ "${BASH_SOURCE[0]}" != "$0" ] || zwrt_main build_g100p_transit.log build_transit collect_transit
