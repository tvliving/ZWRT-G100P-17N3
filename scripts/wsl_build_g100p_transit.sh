#!/usr/bin/env bash
# Build the RAM-only transit initramfs for ZTE G100P-17N3 (512 MiB NAND) from source.
# Device profile zte_g100s-17n3-migrate: the same board, but its DTS keeps the UBI
# partition from being attached, so nothing on flash is touched while it runs from RAM.
# It is used to reach the 464 MiB layout from stock firmware and for serial/TFTP rescue.
# It is never written to flash as a system and must not be uploaded in LuCI.
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g100p_transit.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Result: firmware/zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb.
# Options (ZWRT_SRC, ZWRT_BRANCH, BUILD_DIR, ...): see wsl_build_common.sh.
set -euo pipefail
ZWRT_DEVICE=zte_g100s-17n3-migrate
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

# U-Boot loads the image with "nand read 0x88000000 <offset> 0xf00000" in the Heroicus
# flow (env_stage1 and the rescue examples), so 15 MiB is the size to stay under.
TRANSIT_MAX_BYTES=$((0xf00000))

build_transit() {
  cd "$BUILD_DIR"
  rm -rf "$BUILD_DIR/files" "$BUILD_DIR/package/luci-theme-winbox"

  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  ./scripts/feeds install -a

  echo "[*] Configuring ${ZWRT_DEVICE} transit initramfs (separate initrd FIT)"
  zwrt_device_config > .config
  cat >> .config <<'EOF'
CONFIG_TARGET_ROOTFS_INITRAMFS=y
CONFIG_DEVEL=y
CONFIG_CCACHE=y
EOF
  # Same order as the G7615AV5 transit build: defconfig, then the missing-macros reset
  make defconfig
  zwrt_check_device_config
  make tools/missing-macros/clean
  zwrt_make_image
}

collect_transit() {
  local name="zwrt-zte-zx279133-${ZWRT_DEVICE}-initramfs.itb" size
  zwrt_collect . "*-${ZWRT_DEVICE}-initramfs*.itb" "$name"
  size=$(stat -c %s "$REPO_DIR/firmware/$name")
  if [ "$size" -gt "$TRANSIT_MAX_BYTES" ]; then
    echo "[!] WARNING: $name is $size bytes, more than the 15 MiB (0xf00000) U-Boot read window."
    echo "[!]          Booting it with a 0xf00000 'nand read' would truncate it. Use a larger"
    echo "[!]          read length (only from a free 64 MiB stock slot) or TFTP, or slim the"
    echo "[!]          zte_g100s-17n3-migrate package list."
  else
    echo "[+] $name: $size bytes (fits the 15 MiB read window)"
  fi
  zwrt_finish_collect .
}

# scripts/remote/run_build_g100p.sh may source this file and call build_transit itself
[ "${BASH_SOURCE[0]}" != "$0" ] || zwrt_main build_g100p_transit.log build_transit collect_transit
