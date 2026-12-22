#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# zwrt-g100-stock.sh - Phase A of the zttl (Zero-TTL) kit: stock ZTE firmware
# on a ZTE G100P-17N3 / G100S-17N3 (512 MiB NAND) -> one boot of the ZWRT RAM
# transit image, over telnet, without opening the case.
#
# Run on the stock firmware (BusyBox 1.35 ash) from /tmp, PC kit served by
# "sh zttl.sh serve" at 192.168.1.100:8000:
#   cd /tmp && wget -O zwrt-g100-stock.sh http://192.168.1.100:8000/zwrt-g100-stock.sh
#   sh zwrt-g100-stock.sh check   192.168.1.100:8000   read-only checks, uploads proof + env
#   sh zwrt-g100-stock.sh backup  192.168.1.100:8000   full physical backup to the PC
#   (PC: sh zttl.sh backup-check from-device/<id>; sh zttl.sh stage1 from-device/<id>)
#   sh zwrt-g100-stock.sh install 192.168.1.100:8000   transit -> free slot, one-shot env
#   sh zwrt-g100-stock.sh status  [192.168.1.100:8000]
#
# Writes exactly two things, both read back twice (helper + nanddump):
#   1. the transit ITB into the FREE stock kernel slot (never the running one)
#   2. the U-Boot env PEB at flash 0x300000 (one-shot env made on the PC)
# Every check runs before the first write; any failure before step 1 leaves the
# flash untouched. Power cut during step 1: stock still boots. Power cut in the
# few ms of step 2: the env CRC breaks and U-Boot falls back to its built-in
# env; that may need a serial console.
#
# Uses only BusyBox applets the stock firmware has (no dd, stat, od, sort, tee,
# mktemp, seq) plus /bin/curl, and the static helper zwrt-nandblk from the kit.
# Ideas from Heroicus/ZWRT-G100S-17N3 docs/INSTALL_GUIDE_ZH.md scenario A and
# tools/g100s-17n3/g100p-migrate-256m.sh (GPL-2.0-only).

W=/tmp/zttl
H=$W/zwrt-nandblk
ITB_NAME=zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb
ONESHOT="run zwrt_disarm zwrt_save zwrt_load_k zwrt_boot; zxboot"
# sha256 of 0x20000 bytes of 0xFF
FF128K=b5a41c3758763bbec72769fab4a2533bf2db0b6312d93d25a695f9e4b9e02260

log() { echo "[zttl] $*"; }
die() {
	echo "[zttl] ERROR: $*" >&2
	echo "[zttl] Nothing more was done." >&2
	exit 2
}
sha() { sha256sum "$1" | cut -d' ' -f1; }
fsize() { wc -c < "$1" | tr -d ' '; }
hex() { printf '0x%x' "$1"; }
confirm() {
	printf '[zttl] Type %s to continue, anything else aborts: ' "$1"
	read -r ans || ans=
	[ "$ans" = "$1" ] || die "not confirmed"
}

MODE=$1
SRV=$2
case "$MODE" in
check | backup | install) [ -n "$SRV" ] || MODE=usage ;;
status) ;;
*) MODE=usage ;;
esac
if [ "$MODE" = usage ]; then
	sed -n '10,15p' "$0" | sed 's/^# //'
	exit 2
fi
if [ -n "$SRV" ]; then
	case "$SRV" in
	*[!A-Za-z0-9.:-]*) die "bad server '$SRV' (use HOST:PORT, e.g. 192.168.1.100:8000)" ;;
	*:*) ;;
	*) SRV=$SRV:8000 ;;
	esac
fi
mkdir -p "$W" || die "cannot create $W"
cd "$W" || die "cannot cd to $W"

get() {
	# get NAME DEST: download from the kit
	rm -f "$2"
	wget -q -O "$2" "http://$SRV/$1" || die "download of http://$SRV/$1 failed (is 'zttl.sh serve' running? firewall?)"
}

sum_of() {
	awk -v n="$1" '{ f = $2; sub(/^\*/, "", f) } f == n { print $1; exit }' "$W/SHA256SUMS"
}

get_checked() {
	# get_checked NAME DEST: download and verify against SHA256SUMS
	want=$(sum_of "$1")
	[ -n "$want" ] || die "$1 is not listed in SHA256SUMS"
	if [ ! -f "$2" ] || [ "$(sha "$2")" != "$want" ]; then
		get "$1" "$2"
	fi
	[ "$(sha "$2")" = "$want" ] || die "$1: SHA-256 mismatch"
}

upload() {
	# upload FILE NAME: send to the PC, compare the SHA-256 the PC computed
	want=$(sha "$1")
	if command -v curl >/dev/null 2>&1; then
		resp=$(curl -sS -T "$1" "http://$SRV/up/$ID/$2")
	else
		resp=$(wget -q -O - --post-file="$1" "http://$SRV/up/$ID/$2")
	fi
	[ "$resp" = "sha256 $want" ] || die "upload of $2 failed or arrived damaged (got '$resp')"
	log "uploaded $2 (sha256 ok)"
}

device_id() {
	if [ -s "$W/id" ]; then
		ID=$(cat "$W/id")
	else
		ID=g100-$(date +%Y%m%d-%H%M%S)
		echo "$ID" > "$W/id"
	fi
	case "$ID" in *[!A-Za-z0-9._-]* | '') die "bad id in $W/id" ;; esac
}

# check_mtd IDX SIZE OFFSET NAME: /proc/mtd line + sysfs offset, exactly
check_mtd() {
	l=$(awk -v d="mtd$1:" '$1 == d { print $2, $3 }' /proc/mtd)
	n=$(awk -v d="mtd$1:" '$1 == d { sub(/^[^"]*"/, ""); sub(/"$/, ""); print }' /proc/mtd)
	[ "$l" = "$2 00040000" ] || die "/proc/mtd: mtd$1 is '$l', expected '$2 00040000' (not the 512 MiB stock layout)"
	[ "$n" = "$4" ] || die "/proc/mtd: mtd$1 is named '$n', expected '$4'"
	[ "$(cat "/sys/class/mtd/mtd$1/name")" = "$4" ] || die "sysfs name of mtd$1 is not '$4'"
	o=$(cat "/sys/class/mtd/mtd$1/offset" 2>/dev/null)
	# the master MTD (mtd0) may lack an offset attribute on some kernels
	[ -z "$o" ] && [ "$1" = 0 ] && o=0
	[ -n "$o" ] && [ "$o" -eq $(($3)) ] || die "sysfs offset of mtd$1 is ${o:-?}, expected $3"
	[ "$(cat "/sys/class/mtd/mtd$1/erasesize")" -eq $((0x40000)) ] || die "mtd$1 erasesize is not 0x40000"
}

envget() { "$H" env-get mtd1 0x300000 "$1" 2>/dev/null; }

# ------------------------------------------------------------------ A1 checks
do_check() {
	log "A1: read-only checks"
	[ "$(uname -m)" = aarch64 ] || die "kernel is $(uname -m), not aarch64"
	get SHA256SUMS "$W/SHA256SUMS"
	get_checked zwrt-nandblk "$H"
	chmod 755 "$H" || die "chmod of the helper failed"
	"$H" layout >/dev/null 2>&1 || die "zwrt-nandblk does not see the stock 512 MiB layout"
	[ "$("$H" layout 2>/dev/null)" = "layout stock" ] || die "helper layout is not 'stock'"

	check_mtd 0 20000000 0x0 "whole flash"
	check_mtd 1 00380000 0x0 u-boot
	check_mtd 2 00280000 0x380000 others
	check_mtd 3 00400000 0x600000 "parameter tags"
	check_mtd 4 00400000 0xa00000 wlan
	check_mtd 5 00800000 0xe00000 usercfg
	check_mtd 8 00600000 0x1600000 dbus
	check_mtd 9 04000000 0x1c00000 kernel1
	check_mtd 10 04000000 0x5c00000 kernel2
	check_mtd 6 02000000 0x9c00000 framework
	check_mtd 7 02000000 0xbc00000 framework1
	check_mtd 11 12000000 0xdc00000 plugin_data
	[ "$(cat /sys/class/mtd/mtd12/name)" = rootfs1 ] || die "mtd12 is not rootfs1"
	[ "$(cat /sys/class/mtd/mtd13/name)" = rootfs2 ] || die "mtd13 is not rootfs2"

	# A1.4: which slot runs; the free one is the target
	root=$(tr ' ' '\n' < /proc/cmdline | grep '^root=' | head -n 1)
	case "$root" in
	root=/dev/mtdblock12) RUN=kernel1 RUNNUM=0 SLOT_MTD=10 SLOT_NAME=kernel2 SLOT_ABS=0x5c00000 ;;
	root=/dev/mtdblock13) RUN=kernel2 RUNNUM=1 SLOT_MTD=9 SLOT_NAME=kernel1 SLOT_ABS=0x1c00000 ;;
	*) die "cannot tell the running slot from /proc/cmdline ('$root')" ;;
	esac
	# others (mtd2) starts with "key=value,key=value,..."; only BootImageNum is read
	bin=$("$H" read mtd2 0 0x1000 --padbad 2>/dev/null | tr ',' '\n' | tr -d '\000\377' | grep '^BootImageNum=' | head -n 1)
	bnum=${bin#BootImageNum=}
	case "$bnum" in
	0x*) case "${bnum#0x}" in '' | *[!0-9a-fA-F]*) bnum= ;; esac ;;
	'' | *[!0-9]*) bnum= ;;
	esac
	[ -n "$bnum" ] && [ $(($bnum)) -eq "$RUNNUM" ] ||
		die "running $RUN ($root) but others says '${bin:-no BootImageNum}'; not sure which slot is free"
	grep -q "^/dev/mtdblock$SLOT_MTD " /proc/mounts && die "the free slot $SLOT_NAME is mounted?"
	log "running $RUN ($root, $bin); transit goes to $SLOT_NAME (mtd$SLOT_MTD, flash $SLOT_ABS)"

	# A1.5: u-boot partition and the env PEB
	"$H" info mtd1 > "$W/info.mtd1" || die "cannot read u-boot info"
	grep -qx 'badblocks 0' "$W/info.mtd1" || die "the u-boot partition has bad blocks; stopping"
	[ "$("$H" read mtd1 0x320000 0x20000 --padbad --sha256)" = "$FF128K" ] ||
		die "flash 0x320000..0x33ffff is not empty; this env layout is unknown"

	# A1.6: env CRC and state
	"$H" env-check mtd1 0x300000 > "$W/envcheck" || die "the U-Boot env at 0x300000 has a bad CRC"
	bc=$(envget bootcmd)
	case "$bc" in
	zxboot) ;;
	"$ONESHOT") die "the one-shot env is already written: reboot to start the transit (status shows the details)" ;;
	*) die "bootcmd is '$bc', not zxboot" ;;
	esac
	envget zwrt_perm >/dev/null && die "zwrt_perm is set (Heroicus env); not supported"

	# A1.7: room in the slot and in /tmp
	"$H" info "mtd$SLOT_MTD" > "$W/info.slot" || die "cannot read slot info"
	nbad=$(awk '$1 == "bad" { print $2 }' "$W/info.slot" |
		while read -r b; do [ $(($b)) -lt $((SLOT_ABS + 0x1000000)) ] && echo x; done | wc -l | tr -d ' ')
	[ $(((64 - nbad) * 0x40000)) -ge $((0xf00000)) ] ||
		die "the free slot has $nbad bad blocks in its first 16 MiB; 15 MiB do not fit"
	free=$(df -k /tmp | awk 'NR == 2 { print $4 }')
	[ "${free:-0}" -ge $((34 * 1024)) ] || die "/tmp has only ${free:-?} KiB free, need 34 MiB"

	# A1.8: proof, with every env value as it is (ethaddr included)
	"$H" read mtd1 0x300000 0x20000 --padbad > "$W/env_cur.bin" || die "cannot dump the env"
	{
		echo "zttl_proof=1"
		echo "id=$ID"
		echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
		echo "uname=$(uname -srm)"
		echo "root=${root#root=}"
		echo "boot_image_num=${bin#BootImageNum=}"
		echo "running=$RUN"
		echo "slot_mtd=$SLOT_MTD"
		echo "slot_name=$SLOT_NAME"
		echo "slot_abs=$SLOT_ABS"
		echo "slot_bad_first16m=$nbad"
		echo "env_sha256=$(sha "$W/env_cur.bin")"
		echo "env_bootcmd=$bc"
		echo "helper_sha256=$(sha "$H")"
		echo "tmp_free_kb=$free"
		echo "--- /proc/mtd"
		cat /proc/mtd
		echo "--- sysfs"
		for d in /sys/class/mtd/mtd[0-9]*; do
			case "${d##*/}" in *ro) continue ;; esac
			echo "${d##*/} $(cat "$d/offset") $(cat "$d/size") $(cat "$d/name")"
		done
		echo "--- bad blocks"
		for i in 0 1 2 3 4 5 6 7 8 9 10 11 12 13; do
			"$H" info "mtd$i" 2>/dev/null | awk -v i="$i" '$1 == "bad" || $1 == "badblocks" || $1 == "ecc_failed" { print "mtd" i, $0 }'
		done
		echo "--- helper info $SLOT_NAME"
		cat "$W/info.slot"
		echo "--- env variable names"
		"$H" env-check mtd1 0x300000 --names
		echo "--- env values"
		"$H" env-check "$W/env_cur.bin" --names | while read -r k; do
			# names have no spaces; skip the "OK env crc ..." summary line
			case "$k" in *" "* | "") continue ;; esac
			printf '%s=%s\n' "$k" "$("$H" env-get "$W/env_cur.bin" "$k")"
		done
	} > "$W/proof.txt" 2>&1
	log "A1 OK"
}

# ------------------------------------------------------------------ modes
device_id

case "$MODE" in
check)
	do_check
	upload "$W/proof.txt" proof.txt
	upload "$W/env_cur.bin" env_cur.bin
	log "device id: $ID (files are in from-device/$ID on the PC)"
	log "free slot: $SLOT_NAME at $SLOT_ABS"
	log "next: sh zwrt-g100-stock.sh backup $SRV"
	;;

backup)
	do_check
	upload "$W/proof.txt" proof.txt
	log "A2: physical backup of mtd1..mtd11 (bad blocks as 0xFF) to the PC, 16 MiB at a time"
	log "    It contains web passwords, calibration data, SN/MAC/LOID: keep it private."
	: > "$W/SHA256SUMS.device"
	: > "$W/ecc.txt"
	: > "$W/badblocks.txt"
	for spec in 1:mtd1_u-boot 2:mtd2_others 3:mtd3_parameter_tags 4:mtd4_wlan 5:mtd5_usercfg \
		6:mtd6_framework 7:mtd7_framework1 8:mtd8_dbus 9:mtd9_kernel1 10:mtd10_kernel2 \
		11:mtd11_plugin_data; do
		i=${spec%%:*}
		f=${spec#*:}.bin
		size=$(cat "/sys/class/mtd/mtd$i/size")
		"$H" info "mtd$i" | awk -v f="$f" '$1 == "bad" { print f, $2 }' >> "$W/badblocks.txt"
		off=0
		p=0
		while [ "$off" -lt "$size" ]; do
			len=$((size - off))
			[ "$len" -gt $((0x1000000)) ] && len=$((0x1000000))
			part=$f.part$(printf '%02d' "$p")
			"$H" read "mtd$i" "$off" "$len" --padbad --allow-ecc > "$W/chunk" 2> "$W/chunk.err"
			r=$?
			if [ "$r" = 3 ]; then
				grep '^ecc_error 0x[0-9a-f]*$' "$W/chunk.err" | sed "s/^/$part /" >> "$W/ecc.txt"
				log "WARNING: uncorrectable ECC error in $part (kept as read, see ecc.txt)"
			elif [ "$r" != 0 ]; then
				cat "$W/chunk.err" >&2
				die "reading mtd$i at $(hex "$off") failed"
			fi
			[ "$(fsize "$W/chunk")" = "$len" ] || die "short read of $part"
			s=$(sha "$W/chunk")
			upload "$W/chunk" "$part"
			echo "$s  $part" >> "$W/SHA256SUMS.device"
			rm -f "$W/chunk" "$W/chunk.err"
			off=$((off + len))
			p=$((p + 1))
		done
	done
	"$H" read mtd1 0x300000 0x20000 --padbad > "$W/env_stock.bin" || die "env dump failed"
	echo "$(sha "$W/env_stock.bin")  env_stock.bin" >> "$W/SHA256SUMS.device"
	upload "$W/env_stock.bin" env_stock.bin
	upload "$W/badblocks.txt" badblocks.txt
	upload "$W/ecc.txt" ecc.txt
	upload "$W/SHA256SUMS.device" SHA256SUMS.device
	echo "$ID" > "$W/backup.done"
	[ -s "$W/ecc.txt" ] && log "WARNING: uncorrectable ECC errors were found, see ecc.txt; 'install' refuses unless ZTTL_ACCEPT_ECC=yes"
	log "A2 OK. On the PC: sh zttl.sh backup-check from-device/$ID"
	log "then: sh zttl.sh stage1 from-device/$ID, and here: sh zwrt-g100-stock.sh install $SRV"
	;;

install)
	do_check
	if [ ! -f "$W/backup.done" ] && [ "$ZTTL_HAVE_PHYSICAL_BACKUP" != yes ]; then
		die "no backup from this session (run 'backup' first, or set ZTTL_HAVE_PHYSICAL_BACKUP=yes if you already have a full physical backup)"
	fi
	# A PEB read with an uncorrectable ECC error is in the backup as it was
	# read; written back later it would get fresh ECC and look clean.
	if [ -s "$W/ecc.txt" ] && [ "${ZTTL_ACCEPT_ECC:-}" != yes ]; then
		die "the backup of this session hit uncorrectable ECC errors (see ecc.txt, sh zttl.sh backup-check): the stock firmware would be overwritten while its only backup is known to be damaged. Set ZTTL_ACCEPT_ECC=yes only if you accept that"
	fi
	log "A4: downloading the transit and the one-shot env"
	get_checked "$ITB_NAME" "$W/transit.itb"
	get "stage1/stage1-$ID.sha256" "$W/stage1.sha256"
	get "stage1/env_stage1-$ID.bin" "$W/env_stage1.bin"
	s1() { awk -v k="$1" '$1 == k { print $2; exit }' "$W/stage1.sha256"; }
	[ "$(s1 id)" = "$ID" ] || die "stage1.sha256 is for another device id"
	[ "$(s1 slot)" = "$SLOT_ABS" ] || die "the one-shot env was made for slot $(s1 slot), this unit needs $SLOT_ABS"
	[ "$(sha "$W/env_stage1.bin")" = "$(s1 new)" ] || die "env_stage1.bin does not match stage1.sha256"
	"$H" env-check "$W/env_stage1.bin" >/dev/null || die "env_stage1.bin has a bad CRC"
	[ "$("$H" env-get "$W/env_stage1.bin" bootcmd)" = "$ONESHOT" ] || die "env_stage1.bin bootcmd is not the one-shot command"
	[ "$("$H" env-get "$W/env_stage1.bin" zwrt_load_k)" = "nand read 0x88000000 $SLOT_ABS 0xf00000" ] ||
		die "env_stage1.bin zwrt_load_k does not read $SLOT_ABS"
	[ "$("$H" env-get "$W/env_stage1.bin" zwrt_boot)" = "bootm 0x88000000#config-1" ] || die "env_stage1.bin zwrt_boot is wrong"
	"$H" fit-check "$W/transit.itb" --max 0xf00000 --need initrd-1 --compat zte,g100s-17n3 --forbid linux,ubi ||
		die "the transit ITB failed fit-check"
	"$H" read mtd1 0x300000 0x20000 --padbad > "$W/env_cur.bin" || die "cannot dump the env"
	[ "$(sha "$W/env_cur.bin")" = "$(s1 src)" ] ||
		die "the env on flash is not the one the PC used (other unit, or it changed): run check + stage1 again"
	ITB_SZ=$(fsize "$W/transit.itb")
	ITB_SHA=$(sha "$W/transit.itb")
	NEW_SHA=$(s1 new)
	cat <<EOF
[zttl] All checks passed. Unplug the fibre now if it is still connected.
       1. write the transit ($ITB_SZ bytes) to $SLOT_NAME (flash $SLOT_ABS), read it back
       2. write the one-shot U-Boot env at flash 0x300000, read it back
       The next boot runs the ZWRT transit once (192.168.1.1, ssh root, no password);
       the boot after that runs the stock firmware again unless you install.
EOF
	confirm YES
	trap '' HUP INT TERM

	log "writing the transit to $SLOT_NAME"
	"$H" write-seq "mtd$SLOT_MTD" 0 "$W/transit.itb" || die "write-seq failed; the stock firmware is not affected (env unchanged)"
	got=$("$H" read "mtd$SLOT_MTD" 0 "$ITB_SZ" --skipbad --sha256) || die "helper read-back failed"
	[ "$got" = "$ITB_SHA" ] || die "helper read-back of $SLOT_NAME differs; env unchanged"
	got=$(nanddump --bb skipbad -s 0 -l 0x1000000 "/dev/mtd$SLOT_MTD" 2>/dev/null | head -c "$ITB_SZ" | sha256sum | cut -d' ' -f1)
	[ "$got" = "$ITB_SHA" ] || die "nanddump read-back of $SLOT_NAME differs; env unchanged"
	log "ITB_VERIFY_OK"

	log "writing the one-shot env"
	"$H" env-write mtd1 0x300000 "$W/env_stage1.bin" --expect-cur "$W/env_cur.bin" ||
		die "env-write failed (see above). If it says the env PEB is damaged: do NOT reboot"
	got=$(nanddump --bb skipbad -s 0x300000 -l 0x20000 /dev/mtd1 2>/dev/null | head -c 131072 | sha256sum | cut -d' ' -f1)
	[ "$got" = "$NEW_SHA" ] || die "nanddump read-back of the env differs: do NOT reboot, get help"
	[ "$(envget bootcmd)" = "$ONESHOT" ] || die "env read-back: bootcmd is not the one-shot command; do NOT reboot"
	log "ENV_VERIFY_OK"
	{
		echo "--- install"
		echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
		echo "itb_sha256=$ITB_SHA"
		echo "itb_size=$ITB_SZ"
		echo "slot=$SLOT_NAME $SLOT_ABS"
		echo "env_new_sha256=$NEW_SHA"
		echo "result=ZTTL_STAGE1_OK"
	} >> "$W/proof.txt"
	upload "$W/proof.txt" proof-install.txt
	log "ZTTL_STAGE1_OK"
	log "after the reboot: ssh root@192.168.1.1 (cable on a 1G port), then zwrt-g100-install -s $SRV"
	confirm REBOOT
	sync
	reboot
	;;

status)
	[ -x "$H" ] || die "helper not downloaded yet; run check first"
	"$H" env-check mtd1 0x300000 || die "env CRC bad"
	bc=$(envget bootcmd)
	echo "bootcmd=$bc"
	for k in zwrt_load_k zwrt_boot zwrt_disarm zwrt_save zwrt_perm; do
		v=$(envget "$k") && echo "$k=$v"
	done
	case "$bc" in
	zxboot) echo "state: stock boot" ;;
	"$ONESHOT") echo "state: one-shot env written; the next boot runs the transit once" ;;
	*) echo "state: unknown bootcmd" ;;
	esac
	echo "id=$ID"
	[ -f "$W/backup.done" ] && echo "backup: done in this session" || echo "backup: not in this session"
	tr ' ' '\n' < /proc/cmdline | grep '^root='
	;;
esac
