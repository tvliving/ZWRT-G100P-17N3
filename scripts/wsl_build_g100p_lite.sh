#!/usr/bin/env bash
# Build ZWRT for ZTE G100P-17N3 (512 MiB NAND) from source: Lite edition (slave unit).
# ZWRT's default package set plus a few tools, the same list as the ZWRT-G7615AV5 Lite
# edition. Out of the box it is an ordinary router; cabled to a ZWRT master it joins the
# master's Mesh as a wired agent (see files-lite/etc/uci-defaults/98-zwrt-fttr-slave).
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g100p_lite.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Results go to firmware/lite/. Options (ZWRT_SRC, ZWRT_BRANCH, BUILD_DIR, ...): see
# wsl_build_common.sh.
set -euo pipefail
# Same profile as Heroicus' G100S-17N3 firmware (464 MiB layout), see the README
ZWRT_DEVICE=zte_g100s-17n3
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

build_lite() {
  cd "$BUILD_DIR"

  zwrt_patch_tree
  rm -rf "$BUILD_DIR/package/luci-theme-winbox"

  echo "[*] Staging custom rootfs overlay (files/ + files-lite/: tuning, slave defaults)"
  zwrt_stage_overlay files files-lite
  rm -rf "$BUILD_DIR/files/www/luci-static/resources/winbox"

  echo "[*] Adding extension feed for luci-theme-argon / luci-app-argon-config"
  zwrt_add_third_feed
  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  # Links of an older run would shadow the packages that moved into the core tree
  rm -rf package/feeds
  ./scripts/feeds install -a

  if [ "${ZWRT_WITH_ISTORE:-1}" = "1" ]; then
    echo "[*] Injecting iStore market (kiddin9/op-packages) & Argon default theme"
    bash "$REPO_DIR/scripts/zwrt_argon_istore.sh" "$BUILD_DIR"
  fi

  echo "[*] Configuring ${ZWRT_DEVICE} Lite (Argon + iStore, 1 MiB SquashFS block size)"
  zwrt_device_config > .config
  cat >> .config <<'EOC'
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024
CONFIG_DEVEL=y
CONFIG_CCACHE=y
# CONFIG_USE_APK is not set
CONFIG_LUCI_LANG_zh_Hans=y

# luci-theme-argon 3.1.4 provides luCI Argon config page + rpcd ACL itself;
# the legacy third-feed luci-app-argon-config clashes with it and must stay off.
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn=y
CONFIG_PACKAGE_luci-app-fwupdate=y
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_luci-i18n-ttyd-zh-cn=y
CONFIG_PACKAGE_luci-app-usteer=y
CONFIG_PACKAGE_luci-i18n-usteer-zh-cn=y
CONFIG_PACKAGE_zram-swap=y
CONFIG_PACKAGE_kmod-zram=y
CONFIG_PACKAGE_iperf3=y
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_htop=y
CONFIG_PACKAGE_openssh-sftp-server=y
EOC
  if [ "${ZWRT_WITH_ISTORE:-1}" = "1" ]; then
    cat >> .config <<'ISTORE'
# iStore market (vendored from kiddin9/op-packages by scripts/zwrt_argon_istore.sh)
CONFIG_PACKAGE_luci-app-store=y
CONFIG_PACKAGE_taskd=y
CONFIG_PACKAGE_luci-lib-taskd=y
CONFIG_PACKAGE_luci-lib-xterm=y
ISTORE
  fi
  zwrt_make_image
}

collect_lite() {
  zwrt_collect lite "*-${ZWRT_DEVICE}-squashfs-sysupgrade.bin" "zwrt-zte-zx279133-${ZWRT_DEVICE}-lite-squashfs-sysupgrade.bin"
  zwrt_collect lite "*-${ZWRT_DEVICE}.manifest"                 "zwrt-zte-zx279133-${ZWRT_DEVICE}-lite.manifest"
  zwrt_finish_collect lite
}

# CI and scripts/remote/run_build_g100p.sh may source this file and call build_lite itself
[ "${BASH_SOURCE[0]}" != "$0" ] || zwrt_main build_g100p_lite.log build_lite collect_lite
