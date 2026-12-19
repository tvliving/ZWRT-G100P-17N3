#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# zwrt-g100-to-transit.sh - zttl (Zero-TTL) kit, step C1: on ZWRT (or a
# Heroicus 464 MiB firmware without the rescue layout) on a ZTE
# G100P/G100S-17N3 (512 MiB NAND), write the ZWRT RAM transit ITB into the
# 16 MiB kernel partition (flash 0x1c00000) and reboot into it. From there:
# zwrt-g100-restore (back to stock) or zwrt-g100-install (fresh install).
#
#   cd /tmp && wget http://192.168.1.100:8000/zwrt-g100-to-transit.sh
#   sh zwrt-g100-to-transit.sh 192.168.1.100:8000
#
# The env is not changed: U-Boot already runs "run zwrt_load_k zwrt_boot" with
# zwrt_load_k reading 0x1c00000, so the next boot loads the transit.
# The ZWRT rootfs in UBI is left as it is, but ZWRT does not boot again until
# zwrt-g100-install (or a serial console) writes a ZWRT kernel back.
# A power cut while the kernel partition is written, or a transit that does
# not boot, needs a serial console.
# Ideas from Heroicus/ZWRT-G100S-17N3 tools/g100s-17n3/g100s-migrate-464m.sh (GPL-2.0-only).

W=/tmp/zttl
H=$W/zwrt-nandblk
ITB_NAME=zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb

log() { echo "[zttl] $*"; }
die() {
	echo "[zttl] ERROR: $*" >&2
	echo "[zttl] Nothing more was done." >&2
	exit 2
}
sha() { sha256sum "$1" | cut -d' ' -f1; }
confirm() {
	printf '[zttl] Type %s to continue, anything else aborts: ' "$1"
	read -r ans || ans=
	[ "$ans" = "$1" ] || die "not confirmed"
}

SRV=$1
[ -n "$SRV" ] || { sed -n '10,11p' "$0" | sed 's/^# //'; exit 2; }
case "$SRV" in
*[!A-Za-z0-9.:-]*) die "bad server '$SRV' (use HOST:PORT)" ;;
*:*) ;;
*) SRV=$SRV:8000 ;;
esac
mkdir -p "$W" && cd "$W" || die "cannot use $W"

get() {
	rm -f "$2"
	wget -q -O "$2" "http://$SRV/$1" || die "download of http://$SRV/$1 failed"
}
get_checked() {
	want=$(awk -v n="$1" '{ f = $2; sub(/^\*/, "", f) } f == n { print $1; exit }' "$W/SHA256SUMS")
	[ -n "$want" ] || die "$1 is not listed in SHA256SUMS"
	get "$1" "$2"
	[ "$(sha "$2")" = "$want" ] || die "$1: SHA-256 mismatch"
}

mtd_by_name() {
	for f in /sys/class/mtd/mtd*/name; do
		d=${f%/name}
		i=${d##*/mtd}
		case "$i" in '' | *[!0-9]*) continue ;; esac
		[ "$(cat "$f")" = "$1" ] && { echo "$i"; return 0; }
	done
	return 1
}

log "read-only checks"
[ "$(uname -m)" = aarch64 ] || die "not an aarch64 kernel"
[ -e /proc/device-tree/chosen/linux,initrd-start ] &&
	die "this looks like a RAM transit already; use zwrt-g100-install or zwrt-g100-restore here"
tr '\0' '\n' < /proc/device-tree/compatible | grep -qx 'zte,g100s-17n3' ||
	die "device tree is not zte,g100s-17n3"
mtd_by_name rescue >/dev/null && die "a \"rescue\" partition exists (Heroicus rescue layout): not supported"
get SHA256SUMS "$W/SHA256SUMS"
get_checked zwrt-nandblk "$H"
chmod 755 "$H"
[ "$("$H" layout 2>/dev/null)" = "layout zwrt" ] ||
	die "not the 464 MiB layout (u-boot-env 0x80000@0x300000, kernel 0x1000000@0x1c00000, ubi 0x1d000000@0x2c00000)"
E=$(mtd_by_name u-boot-env) || die "no u-boot-env partition"
K=$(mtd_by_name kernel) || die "no kernel partition"
"$H" info "mtd$E" | grep -qx 'bad 0x300000' && die "the env PEB is a bad block"
"$H" env-check "mtd$E" 0 >/dev/null || die "the U-Boot env has a bad CRC"
envget() { "$H" env-get "mtd$E" 0 "$1" 2>/dev/null; }
[ "$(envget bootcmd)" = "run zwrt_load_k zwrt_boot" ] ||
	die "bootcmd is '$(envget bootcmd)', expected 'run zwrt_load_k zwrt_boot'"
[ "$(envget zwrt_load_k)" = "nand read 0x88000000 0x1c00000 0xf00000" ] ||
	die "zwrt_load_k is '$(envget zwrt_load_k)', expected 'nand read 0x88000000 0x1c00000 0xf00000'"
[ "$(envget zwrt_boot)" = "bootm 0x88000000#config-1" ] || die "zwrt_boot is not 'bootm 0x88000000#config-1'"
envget zwrt_perm >/dev/null && die "zwrt_perm is set (Heroicus two-try env): not supported"

get_checked "$ITB_NAME" "$W/transit.itb"
"$H" fit-check "$W/transit.itb" --max 0xf00000 --need initrd-1 --compat zte,g100s-17n3 --forbid linux,ubi ||
	die "the transit ITB failed fit-check"
ITB_SZ=$(wc -c < "$W/transit.itb" | tr -d ' ')
ITB_SHA=$(sha "$W/transit.itb")

cat <<EOF
[zttl] All checks passed. This overwrites the ZWRT kernel in the kernel partition
       (flash 0x1c00000) with the RAM transit ($ITB_SZ bytes) and reboots into it.
       ZWRT does not boot again until zwrt-g100-install writes it back.
       The transit is at 192.168.1.1 (ssh root, no password), 1G ports only.
EOF
confirm YES
trap '' HUP INT TERM
"$H" write-seq "mtd$K" 0 "$W/transit.itb" || die "write-seq failed: the kernel partition may be half written. Do NOT reboot; rerun this script"
got=$("$H" read "mtd$K" 0 "$ITB_SZ" --skipbad --sha256)
[ "$got" = "$ITB_SHA" ] || die "helper read-back differs: do NOT reboot; rerun this script"
if command -v nanddump >/dev/null 2>&1; then
	got=$(nanddump -q --bb=skipbad -s 0 -l 0x1000000 "/dev/mtd$K" 2>/dev/null | head -c "$ITB_SZ" | sha256sum | cut -d' ' -f1)
	[ "$got" = "$ITB_SHA" ] || die "nanddump read-back differs: do NOT reboot; rerun this script"
else
	log "nanddump not installed: only the helper read-back was done"
fi
log "TRANSIT_WRITE_OK"
confirm REBOOT
sync
reboot
