#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# zttl.sh - PC side of the zttl (Zero-TTL) kit for the ZTE G100P/G100S-17N3
# (512 MiB NAND). POSIX sh for Git Bash, WSL, Linux and macOS; a thin wrapper
# around zwrt_g100_kit.py (Python 3.8+, standard library only).
#
#   sh zttl.sh serve [--bind 192.168.1.100] [--port 8000]
#   sh zttl.sh verify
#   sh zttl.sh stage1 from-device/<id>
#   sh zttl.sh backup-check from-device/<id>
#   sh zttl.sh restore-prep <backup dir> [--out DIR] [--dry-run] [--accept-ecc]
#   sh zttl.sh env show <env.bin> [--key bootcmd]
#   sh zttl.sh selftest <env_stock.bin> <env_stage1.bin>
#
# Every run first checks the kit files against SHA256SUMS (sha256sum or
# shasum -a 256) and stops if one is missing or damaged.
# PowerShell without a POSIX shell: python .\zwrt_g100_kit.py <same arguments>
set -u
KIT=$(cd "$(dirname "$0")" && pwd)

usage() {
	sed -n '8,14p' "$0" | sed 's/^# //'
	exit 2
}

# Python 3.8+: try python3, python, then the Windows launcher; run it for real
# (the WindowsApps python3.exe placeholder only opens the Store).
PY=
for cand in python3 python "py -3"; do
	if $cand -c 'import sys; sys.exit(sys.version_info < (3, 8))' >/dev/null 2>&1; then
		PY=$cand
		break
	fi
done
[ -n "$PY" ] || { echo "zttl: Python 3.8 or newer not found (tried python3, python, py -3)" >&2; exit 2; }

if command -v sha256sum >/dev/null 2>&1; then
	SHA="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
	SHA="shasum -a 256"
else
	echo "zttl: neither sha256sum nor shasum found" >&2
	exit 2
fi

check_kit() {
	[ -f "$KIT/SHA256SUMS" ] || { echo "zttl: $KIT/SHA256SUMS missing" >&2; exit 2; }
	bad=0
	while read -r want name; do
		case "$want" in '' | '#'*) continue ;; esac
		name=${name#\*}
		if [ ! -f "$KIT/$name" ]; then
			echo "zttl: MISSING $name" >&2
			bad=1
			continue
		fi
		got=$(cd "$KIT" && $SHA "$name" | cut -d' ' -f1)
		[ "$got" = "$want" ] || { echo "zttl: DAMAGED $name" >&2; bad=1; }
	done < "$KIT/SHA256SUMS"
	[ "$bad" = 0 ] || { echo "zttl: the kit is incomplete or damaged; download it again" >&2; exit 2; }
}

[ $# -ge 1 ] || usage
cmd=$1
shift
case "$cmd" in
serve | verify | stage1 | backup-check | restore-prep | env | selftest) ;;
-h | --help | help) usage ;;
*) usage ;;
esac
check_kit
exec $PY -I "$KIT/zwrt_g100_kit.py" --dir "$KIT" "$cmd" "$@"
