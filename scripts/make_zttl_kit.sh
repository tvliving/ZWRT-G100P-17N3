#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble the zttl (Zero-TTL) kit for the G100P-17N3 in firmware/zttl/ and pack
# firmware/zwrt-g100p-zttl.tar.gz (renamed to zwrt-g100p-zttl-<tag>.tar.gz on release).
#
#   bash scripts/make_zttl_kit.sh
#
# Needs firmware/zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb (transit build)
# and firmware/zwrt-zte-zx279133-zte_g100s-17n3-squashfs-sysupgrade.bin (Full build).
# zwrt-nandblk is taken out of the transit's initrd, so the stock firmware runs the very
# same binary the transit was built with. Only the files listed below go into the kit
# and the tar; from-device/, stage1/ and restore/ (private, made while flashing) never do.
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FW="$REPO_DIR/firmware"
KIT="$FW/zttl"
ITB=zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb
IMG=zwrt-zte-zx279133-zte_g100s-17n3-squashfs-sysupgrade.bin
TOOLS=(zttl.sh zwrt_g100_kit.py zwrt-g100-stock.sh zwrt-g100-to-transit.sh)
FILES=("${TOOLS[@]}" zwrt-nandblk "$ITB" "$IMG")

die() { echo "[make_zttl_kit] ERROR: $*" >&2; exit 1; }
[ -f "$FW/$ITB" ] || die "$FW/$ITB missing (build the transit edition)"
[ -f "$FW/$IMG" ] || die "$FW/$IMG missing (build the full edition)"
for t in "${TOOLS[@]}"; do
	[ -f "$REPO_DIR/tools/zttl/$t" ] || die "tools/zttl/$t missing"
	if grep -q $'\r' "$REPO_DIR/tools/zttl/$t"; then
		die "tools/zttl/$t has CRLF line endings"
	fi
done
PY=python3
command -v python3 >/dev/null 2>&1 || PY=python

mkdir -p "$KIT"
for t in "${TOOLS[@]}"; do
	install -m 0755 "$REPO_DIR/tools/zttl/$t" "$KIT/$t"
done
"$PY" "$REPO_DIR/scripts/check_transit_itb.py" "$FW/$ITB" --extract-helper "$KIT/zwrt-nandblk"
chmod 0755 "$KIT/zwrt-nandblk"
cp -f "$FW/$ITB" "$FW/$IMG" "$KIT/"
(cd "$KIT" && sha256sum "${FILES[@]}" > SHA256SUMS)
"$PY" -I "$KIT/zwrt_g100_kit.py" --dir "$KIT" verify >/dev/null

rm -f "$FW/zwrt-g100p-zttl.tar.gz"
tar -C "$FW" --owner=0 --group=0 --numeric-owner -czf "$FW/zwrt-g100p-zttl.tar.gz" \
	"${FILES[@]/#/zttl/}" zttl/SHA256SUMS
echo "[make_zttl_kit] kit in firmware/zttl/:"
(cd "$KIT" && ls -l "${FILES[@]}" SHA256SUMS)
echo "[make_zttl_kit] firmware/zwrt-g100p-zttl.tar.gz: $(stat -c %s "$FW/zwrt-g100p-zttl.tar.gz") bytes"
