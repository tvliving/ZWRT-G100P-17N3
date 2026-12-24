#!/usr/bin/env bash
# Inject iStore market (luci-app-store + taskd stack) into a ZWRT build tree.
#
# Why vendor instead of adding a feed:
#   * kiddin9/op-packages is a rolling feed; pinning the 4 packages in package/
#     keeps the build reproducible and avoids full-feed package shadowing.
#   * luci-app-store carries @(x86_64||aarch64) which is removed here so defconfig
#     never silently drops the symbol on other architectures.
#
# Usage:
#   bash scripts/inject-istore.sh [BUILD_TREE]
# Env:
#   ISTORE_REPO / ISTORE_REF   override upstream package source
set -euo pipefail

TOP="${1:-$(pwd)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISTORE_REPO="${ISTORE_REPO:-https://github.com/kiddin9/op-packages.git}"
ISTORE_REF="${ISTORE_REF:-main}"
PKGS=(luci-app-store taskd luci-lib-taskd luci-lib-xterm)

[ -f "$TOP/Makefile" ] || { echo "[ERROR] $TOP is not an OpenWrt build tree" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "[*] Fetching iStore packages from $ISTORE_REPO@$ISTORE_REF"
git clone -q --depth 1 --filter=blob:none --sparse -b "$ISTORE_REF" "$ISTORE_REPO" "$tmp/istore"
git -C "$tmp/istore" sparse-checkout set "${PKGS[@]}"

for p in "${PKGS[@]}"; do
  [ -f "$tmp/istore/$p/Makefile" ] || { echo "[ERROR] missing package $p" >&2; exit 1; }
  # Feed symlinks shadow tree-in packages in Kconfig; remove them first.
  rm -rf "$TOP/package/feeds/kiddin9/$p" "$TOP/package/feeds/luci/$p" "$TOP/package/$p"
  cp -a "$tmp/istore/$p" "$TOP/package/$p"
done

sed -i 's#@(x86_64||aarch64) ##' "$TOP/package/luci-app-store/Makefile"
if grep -q '@(x86_64||aarch64)' "$TOP/package/luci-app-store/Makefile"; then
  echo "[ERROR] iStore arch constraint still present; defconfig would drop it" >&2
  exit 1
fi

defaults="$SCRIPT_DIR/../files/etc/uci-defaults/99-zwrt-argon-istore"
if [ -f "$defaults" ]; then
  mkdir -p "$TOP/files/etc/uci-defaults"
  cp -f "$defaults" "$TOP/files/etc/uci-defaults/99-zwrt-argon-istore"
  chmod 0755 "$TOP/files/etc/uci-defaults/99-zwrt-argon-istore"
fi

echo "[+] iStore market injected (${PKGS[*]})"
