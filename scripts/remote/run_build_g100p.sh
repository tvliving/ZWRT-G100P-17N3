#!/bin/bash
# Build G100P-17N3 firmware on the shared build container (CT 105) without leaving the
# shared tree changed. Modelled on /home/zwrt/fttr-kit/run_buildNN.sh (G7615AV5 builds).
#
# Run as root inside the container, e.g. from the Proxmox host:
#   pct exec 105 -- env BUNDLE=/home/zwrt/fttr-kit/g100p-01.bundle \
#       BUNDLE_REF=refs/heads/next BASE=<full commit sha> \
#       bash /home/zwrt/fttr-kit/proj-g100p/scripts/remote/run_build_g100p.sh
#
# Parameters (environment):
#   BUNDLE       git bundle with the ZWRT-Mod commits to build (required). Made on the PC
#                with "git bundle create x.bundle <commit the tree has>..<branch>".
#   BUNDLE_REF   ref inside the bundle to fetch (default refs/heads/next)
#   BASE         full sha of the commit to build (required); must be in the bundle or tree
#   EDITIONS     space-separated, from: full lite transit (default "full lite"). When one
#                run builds both full and transit, scripts/make_zttl_kit.sh then packs the
#                zttl kit (firmware/zttl/, firmware/zwrt-g100p-zttl.tar.gz).
#   CLEAN_PKGS   package names whose build_dir and packages are removed first, so a new
#                PKG_RELEASE builds cleanly (default: the FTTR/PON packages)
#   JOBS         make jobs (default 40)
#
# Pattern, same as run_buildNN.sh:
#   1. take /home/zwrt/.zwrt-build.lock, check that the tree is in the state saved in
#      $K/orig/ (head, status), arm restore() on exit
#   2. fetch the bundle, check out BASE detached, clean package/ and target/
#   3. release the lock; each edition script takes it again for its own build
#   4. restore(): back to $K/orig/head, re-apply $K/orig/diff.patch, copy back
#      $K/orig/config, and report whether the tree matches the saved state
# The tree is shared: never run make in it by hand, and never edit it outside this script.
#
# What restore() does NOT put back (by design, same as run_buildNN.sh):
#   - $B/files (the edition scripts recreate it on every build)
#   - build_dir/ and staging_dir/: the kernel build dir is re-prepared for the G100P
#     patch set here and will be re-prepared again by the next G7615AV5 build
#   - images of other devices in bin/targets/ are not touched; the edition scripts
#     only delete and collect the zte_g100s-17n3[-migrate] images
set -uo pipefail
K=/home/zwrt/fttr-kit
B=/home/zwrt/zwrt-build
REPO_DIR=$K/proj-g100p
G="runuser -u zwrt -- git -C $B"

BUNDLE=${BUNDLE:-}
BUNDLE_REF=${BUNDLE_REF:-refs/heads/next}
BASE=${BASE:-}
EDITIONS=${EDITIONS:-full lite}
CLEAN_PKGS=${CLEAN_PKGS:-zte-fttrd zte-pon-tools luci-app-zte-pon luci-app-zte-fttr zte-meshd luci-app-zte-mesh}
JOBS=${JOBS:-40}

[ "$(id -u)" -eq 0 ] || { echo "run as root inside the container (pct exec 105 -- ...)"; exit 2; }
[ -n "$BUNDLE" ] && [ -f "$BUNDLE" ] || { echo "BUNDLE=<path to bundle file> is required"; exit 2; }
printf '%s' "$BASE" | grep -qE '^[0-9a-f]{40}$' || { echo "BASE=<full 40-hex commit sha> is required"; exit 2; }
for e in $EDITIONS; do
	case "$e" in
	full|lite|transit) [ -f "$REPO_DIR/scripts/wsl_build_g100p_$e.sh" ] ||
		{ echo "missing $REPO_DIR/scripts/wsl_build_g100p_$e.sh (copy this repo to $REPO_DIR)"; exit 2; } ;;
	*) echo "unknown edition '$e' (use: full lite transit)"; exit 2 ;;
	esac
done
for f in head status diff.patch config; do
	[ -f "$K/orig/$f" ] || { echo "missing $K/orig/$f (saved tree state)"; exit 2; }
done
# The build user reads the repo (overlay files, CVE script) and the bundle through runuser
runuser -u zwrt -- test -r "$REPO_DIR/scripts/apply_upstream_cve_updates.sh" ||
	{ echo "$REPO_DIR is not readable by user zwrt"; exit 2; }
runuser -u zwrt -- test -r "$BUNDLE" || { echo "$BUNDLE is not readable by user zwrt"; exit 2; }

restore() {
	exec 8>/home/zwrt/.zwrt-build.lock; flock -w 600 8 || echo "RESTORE: lock busy, restoring anyway"
	$G checkout -q --force --detach "$(cat $K/orig/head)"; $G clean -fdq package target
	$G apply $K/orig/diff.patch; runuser -u zwrt -- cp $K/orig/config $B/.config
	[ "$($G rev-parse HEAD)" = "$(cat $K/orig/head)" ] && $G status --short | cmp -s - $K/orig/status &&
		$G diff | cmp -s - $K/orig/diff.patch && cmp -s $B/.config $K/orig/config &&
		echo "RESTORE: tree MATCHES-ORIGINAL" || echo "RESTORE: TREE DIFFERS FROM ORIGINAL"
	flock -u 8
}

exec 8>/home/zwrt/.zwrt-build.lock
flock -n 8 || { echo "another build holds the lock"; exit 9; }
[ "$($G rev-parse HEAD)" = "$(cat $K/orig/head)" ] || { echo "tree is not at its original commit"; exit 7; }
$G status --short | cmp -s - $K/orig/status || { echo "tree is not in its original state"; exit 7; }
# The bundle's prerequisite commits must already be in the tree; check before touching it
$G bundle verify -q "$BUNDLE" || { echo "bundle $BUNDLE does not apply to this tree"; exit 7; }
trap restore EXIT
set -e

$G fetch -q "$BUNDLE" "$BUNDLE_REF"
$G cat-file -e "$BASE^{commit}" || { echo "BASE $BASE is not in the tree after the fetch"; exit 7; }
$G checkout -q --force --detach "$BASE"
$G clean -fdq package target
$G log --oneline -1

for p in $CLEAN_PKGS; do
	runuser -u zwrt -- bash -c "rm -rf $B/build_dir/target-*/$p-* $B/bin/packages/*/*/${p}_*.ipk $B/bin/packages/*/*/$p-[0-9]*.apk 2>/dev/null || true"
done

flock -u 8; exec 8>&-

export SKIP_DEPS=1 BUILD_USER=zwrt BUILD_DIR=$B ZWRT_SRC=$B WINBOX_SRC=$K/winbox JOBS
F=zwrt-zte-zx279133-zte_g100s-17n3
for e in $EDITIONS; do
	echo "=== BUILDING $e ($(date)) ==="
	bash "$REPO_DIR/scripts/wsl_build_g100p_$e.sh"
	case "$e" in
	full) M="$REPO_DIR/firmware/$F.manifest" ;;
	lite) M="$REPO_DIR/firmware/lite/$F-lite.manifest" ;;
	*) M= ;;
	esac
	if [ -n "$M" ] && [ -f "$M" ]; then
		echo "=== MANIFEST $e ==="
		grep -E '^(zte-pon-tools|zte-meshd|luci-app-zte-mesh|luci-app-zte-fttr|luci-app-zte-pon|zte-fttrd|kmod-zte-zx279201|kmod-mt7996e|kmod-mt7990-firmware) ' "$M" || true
	fi
	if [ "$e" = transit ]; then
		T="$REPO_DIR/firmware/$F-migrate-initramfs.itb"
		echo "=== TRANSIT ITB: $(stat -c %s "$T") bytes (limit $((0xf00000))) ==="
		python3 "$REPO_DIR/scripts/check_transit_itb.py" "$T"
	fi
done
case " $EDITIONS " in
*" full "*)
	case " $EDITIONS " in
	*" transit "*)
		echo "=== ZTTL KIT ==="
		bash "$REPO_DIR/scripts/make_zttl_kit.sh"
		chown -R --reference="$REPO_DIR" "$REPO_DIR/firmware/zttl" "$REPO_DIR/firmware/zwrt-g100p-zttl.tar.gz"
		;;
	esac
	;;
esac
echo "=== ALL-DONE g100p ($(date)) ==="
ls -l "$REPO_DIR/firmware/" "$REPO_DIR/firmware/lite/" 2>/dev/null || true
cat "$REPO_DIR/firmware/sha256sums" "$REPO_DIR/firmware/lite/sha256sums" 2>/dev/null || true
