#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""zttl (Zero-TTL) PC tool for the ZTE G100P-17N3 / G100S-17N3 (512 MiB NAND).

Standard library only, Python 3.8+. Run it from the kit directory
(firmware/zttl), or give --dir.

  verify                         check every file listed in SHA256SUMS
  serve [--bind IP] [--port N]   HTTP for the unit: GET kit files, PUT/POST uploads
  env show FILE [--key K]...     CRC and every variable as key=value (only K with --key)
  env check FILE                 CRC only
  stage1 from-device/<id>        one-shot U-Boot env for zwrt-g100-stock.sh install
  backup-check from-device/<id>  join the uploaded backup parts, write SHA256SUMS.backup
  restore-prep <backup dir> [--accept-ecc]
                                 30 x 16 MiB physical slices + restore.manifest
  selftest ENV_STOCK ENV_STAGE1  rebuild ENV_STAGE1 from ENV_STOCK, print same/different

The U-Boot env codec is ported from Heroicus/ZWRT-G100S-17N3
tools/g100s-17n3/g100s_mk_env.py (GPL-2.0-only): one 0x20000-byte copy,
little-endian CRC32 of the rest, "k=v\\0" sorted by key, 0x00 padding, no flags
byte. Env values are printed as they are; the same-unit check compares the
env ethaddr as a value.
"""
import argparse
import hashlib
import http.server
import os
import re
import shutil
import socketserver
import struct
import sys
import zlib

ENV_SIZE = 0x20000
PEB = 0x40000
SLICE = 0x1000000
DATA_START = 0x1C00000
DATA_END = 0x1FC00000
MAX_UPLOAD = 17 * 1024 * 1024
NAME_RE = re.compile(r"^[A-Za-z0-9_-][A-Za-z0-9._-]{0,63}$")
ITB = "zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb"
ZTE_MAGIC = bytes.fromhex("999999994444444455555555aaaaaaaa")
ONESHOT = "run zwrt_disarm zwrt_save zwrt_load_k zwrt_boot; zxboot"
SLOTS = ("0x5c00000", "0x1c00000")

# stock partition table of the 512 MiB unit: file, size, flash offset
STOCK_PARTS = [
    ("mtd1_u-boot.bin", 0x380000, 0x0),
    ("mtd2_others.bin", 0x280000, 0x380000),
    ("mtd3_parameter_tags.bin", 0x400000, 0x600000),
    ("mtd4_wlan.bin", 0x400000, 0xA00000),
    ("mtd5_usercfg.bin", 0x800000, 0xE00000),
    ("mtd8_dbus.bin", 0x600000, 0x1600000),
    ("mtd9_kernel1.bin", 0x4000000, 0x1C00000),
    ("mtd10_kernel2.bin", 0x4000000, 0x5C00000),
    ("mtd6_framework.bin", 0x2000000, 0x9C00000),
    ("mtd7_framework1.bin", 0x2000000, 0xBC00000),
    ("mtd11_plugin_data.bin", 0x12000000, 0xDC00000),
]
DATA_PARTS = [p for p in STOCK_PARTS if DATA_START <= p[2] < DATA_END]


def die(msg, code=2):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(code)


def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def read_sums(path):
    sums = {}
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split(None, 1)
            if len(parts) != 2 or not re.fullmatch(r"[0-9a-fA-F]{64}", parts[0]):
                die("%s: bad line %r" % (path, line))
            sums[parts[1].lstrip("*").strip()] = parts[0].lower()
    return sums


# ---------------------------------------------------------------- env codec

def env_parse(blob):
    """-> (crc_ok, dict of bytes->bytes, ordered key list)."""
    if len(blob) != ENV_SIZE:
        raise ValueError("env must be 0x%x bytes, got %d" % (ENV_SIZE, len(blob)))
    stored = struct.unpack("<I", blob[:4])[0]
    ok = stored == (zlib.crc32(blob[4:]) & 0xFFFFFFFF)
    data = blob[4:]
    end = data.find(b"\0\0")
    if end < 0:
        raise ValueError("env is not terminated")
    kv, order = {}, []
    for entry in data[:end].split(b"\0"):
        if not entry:
            continue
        k, sep, v = entry.partition(b"=")
        if not sep:
            raise ValueError("env entry without '='")
        kv[k] = v
        order.append(k)
    return ok, kv, order


def env_build(kv):
    body = b"".join(k + b"=" + kv[k] + b"\0" for k in sorted(kv)) + b"\0"
    if len(body) > ENV_SIZE - 4:
        raise ValueError("env overflow")
    body = body.ljust(ENV_SIZE - 4, b"\0")
    blob = struct.pack("<I", zlib.crc32(body) & 0xFFFFFFFF) + body
    ok, back, _ = env_parse(blob)
    if not ok or back != kv:
        raise ValueError("env round-trip mismatch")
    return blob


def env_load(path):
    with open(path, "rb") as f:
        blob = f.read()
    try:
        ok, kv, order = env_parse(blob)
    except ValueError as e:
        die("%s: %s" % (path, e))
    if not ok:
        die("%s: env CRC mismatch" % path)
    return blob, kv, order


def stage1_vars(slot):
    return {
        b"zwrt_disarm": b"setenv bootcmd zxboot",
        b"zwrt_save": b"saveenv",
        b"zwrt_load_k": b"nand read 0x88000000 " + slot.encode() + b" 0xf00000",
        b"zwrt_boot": b"bootm 0x88000000#config-1",
        b"bootcmd": ONESHOT.encode(),
    }


def make_stage1(src_kv, slot):
    new = dict(src_kv)
    add = stage1_vars(slot)
    new.update(add)
    blob = env_build(new)
    _, back, _ = env_parse(blob)
    changed = {k for k in set(back) | set(src_kv) if back.get(k) != src_kv.get(k)}
    if not changed <= set(add) or b"bootcmd" not in changed:
        raise ValueError("stage1 env changes more than the five zwrt keys")
    return blob


# ---------------------------------------------------------------- commands

def cmd_verify(a):
    d = a.dir
    sums_path = os.path.join(d, "SHA256SUMS")
    if not os.path.isfile(sums_path):
        die("%s missing" % sums_path)
    bad = 0
    sums = read_sums(sums_path)
    for name, want in sorted(sums.items()):
        p = os.path.join(d, name)
        if not os.path.isfile(p):
            print("MISSING  %s" % name)
            bad += 1
        elif sha_file(p) != want:
            print("FAILED   %s" % name)
            bad += 1
        else:
            print("OK       %s" % name)
    if bad:
        die("%d file(s) missing or damaged; do not use this kit" % bad, 1)
    print("all %d files OK" % len(sums))
    return sums


class KitHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "zttl"
    sys_version = ""

    def log_message(self, fmt, *args):
        sys.stderr.write("[serve] %s %s\n" % (self.client_address[0], fmt % args))

    def _reply(self, code, text):
        body = (text + "\n").encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)
        self.close_connection = True

    def _resolve(self):
        p = self.path.split("?", 1)[0]
        if "%" in p or "\\" in p or "//" in p:
            return None
        p = p.lstrip("/")
        kit = self.server.kit
        if p == "SHA256SUMS" or (p in kit.sums and "/" not in p):
            return os.path.join(kit.dir, p)
        m = re.fullmatch(r"(stage1|restore)/([A-Za-z0-9._-]{1,64})", p)
        if m and not m.group(2).startswith("."):
            full = os.path.join(kit.dir, m.group(1), m.group(2))
            if os.path.isfile(full) and not os.path.islink(full):
                return full
        return None

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        full = self._resolve()
        if not full:
            self._reply(404, "not found")
            return
        size = os.path.getsize(full)
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(size))
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        if self.command == "HEAD":
            return
        with open(full, "rb") as f:
            shutil.copyfileobj(f, self.wfile, 1 << 20)

    def do_PUT(self):
        m = re.fullmatch(r"/up/([A-Za-z0-9._-]{1,64})/([A-Za-z0-9._-]{1,64})", self.path)
        if not m or not NAME_RE.match(m.group(1)) or not NAME_RE.match(m.group(2)):
            self._reply(403, "upload path must be /up/<id>/<name>")
            return
        if self.headers.get("Transfer-Encoding"):
            self._reply(411, "Content-Length required (no chunked uploads)")
            return
        try:
            n = int(self.headers.get("Content-Length", ""))
        except ValueError:
            self._reply(411, "Content-Length required")
            return
        if n < 0 or n > MAX_UPLOAD:
            self._reply(413, "upload too large")
            return
        dst_dir = os.path.join(self.server.kit.dir, "from-device", m.group(1))
        os.makedirs(dst_dir, exist_ok=True)
        dst = os.path.join(dst_dir, m.group(2))
        tmp = dst + ".part-upload"
        h = hashlib.sha256()
        left = n
        with open(tmp, "wb") as f:
            while left:
                chunk = self.rfile.read(min(left, 1 << 20))
                if not chunk:
                    break
                h.update(chunk)
                f.write(chunk)
                left -= len(chunk)
        if left:
            os.unlink(tmp)
            self._reply(400, "short upload")
            return
        os.replace(tmp, dst)
        sys.stderr.write("[serve] stored from-device/%s/%s (%d bytes)\n" % (m.group(1), m.group(2), n))
        self._reply(200, "sha256 " + h.hexdigest())

    do_POST = do_PUT


class KitServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class Kit:
    pass


def cmd_serve(a):
    kit = Kit()
    kit.dir = os.path.abspath(a.dir)
    kit.sums = cmd_verify(a)
    for need in ("zwrt-nandblk", ITB, "zwrt-g100-stock.sh"):
        if need not in kit.sums:
            die("SHA256SUMS does not list %s" % need)
    try:
        srv = KitServer((a.bind, a.port), KitHandler)
    except OSError as e:
        die("cannot listen on %s:%d: %s (set the PC to %s/24, or use --bind)" % (a.bind, a.port, e, a.bind))
    srv.kit = kit
    print("serving %s on http://%s:%d/ (Ctrl+C to stop); uploads go to from-device/<id>/"
          % (kit.dir, a.bind, a.port))
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


def cmd_env(a):
    blob = open(a.file, "rb").read()
    try:
        ok, kv, order = env_parse(blob)
    except ValueError as e:
        die("%s: %s" % (a.file, e), 1)
    print("CRC %s, %d variables, sha256 %s" % ("OK" if ok else "MISMATCH", len(kv), sha_bytes(blob)))
    if a.action == "show":
        if a.key:
            for key in a.key:
                v = kv.get(key.encode())
                print("%s=%s" % (key, v.decode("latin-1") if v is not None else "(not set)"))
        else:
            for k in order:
                print("%s=%s" % (k.decode("latin-1"), kv[k].decode("latin-1")))
    return 0 if ok else 1


def read_proof(path):
    kv = {}
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("---"):
                break
            k, sep, v = line.partition("=")
            if sep:
                kv[k] = v
    return kv


def cmd_stage1(a):
    dev = a.devdir.rstrip("/\\")
    proof = read_proof(os.path.join(dev, "proof.txt"))
    if proof.get("zttl_proof") != "1":
        die("%s/proof.txt is not a zttl proof" % dev)
    dev_id = proof.get("id", "")
    if not NAME_RE.match(dev_id):
        die("bad id in proof.txt")
    slot = proof.get("slot_abs")
    if slot not in SLOTS:
        die("proof.txt slot_abs %r is not one of %s" % (slot, ", ".join(SLOTS)))
    env_path = os.path.join(dev, "env_cur.bin")
    blob, kv, _ = env_load(env_path)
    if sha_bytes(blob) != proof.get("env_sha256"):
        die("env_cur.bin does not match the env_sha256 in proof.txt")
    if kv.get(b"bootcmd") != b"zxboot":
        die("the unit's bootcmd is not zxboot")
    if b"zwrt_perm" in kv:
        die("zwrt_perm is set: not supported")
    try:
        new = make_stage1(kv, slot)
    except ValueError as e:
        die(str(e))
    out = os.path.join(a.dir, "stage1")
    os.makedirs(out, exist_ok=True)
    env_out = os.path.join(out, "env_stage1-%s.bin" % dev_id)
    with open(env_out, "wb") as f:
        f.write(new)
    with open(os.path.join(out, "stage1-%s.sha256" % dev_id), "w", newline="\n") as f:
        f.write("id %s\nslot %s\nsrc %s\nnew %s\n" % (dev_id, slot, sha_bytes(blob), sha_bytes(new)))
    print("device %s, transit slot %s (running %s)" % (dev_id, slot, proof.get("running", "?")))
    for k, v in stage1_vars(slot).items():
        print("  %s=%s" % (k.decode(), v.decode()))
    print("wrote stage1/env_stage1-%s.bin and stage1/stage1-%s.sha256" % (dev_id, dev_id))
    print("only these five keys differ from the unit's env; next on the unit: "
          "sh zwrt-g100-stock.sh install <this PC>:8000")
    return 0


def cmd_backup_check(a):
    dev = a.devdir.rstrip("/\\")
    sums_path = os.path.join(dev, "SHA256SUMS.device")
    if not os.path.isfile(sums_path):
        die("%s missing: the backup did not finish" % sums_path)
    sums = read_sums(sums_path)
    for name, want in sorted(sums.items()):
        p = os.path.join(dev, name)
        if not os.path.isfile(p) or sha_file(p) != want:
            die("%s is missing or damaged; run the backup again" % name)
    out_sums = {}
    for fname, size, _ in STOCK_PARTS:
        parts = sorted(n for n in sums if n.startswith(fname + ".part"))
        if not parts:
            die("no parts of %s" % fname)
        want_parts = ["%s.part%02d" % (fname, i) for i in range(len(parts))]
        if parts != want_parts:
            die("parts of %s are not contiguous" % fname)
        dst = os.path.join(dev, fname)
        h = hashlib.sha256()
        with open(dst + ".tmp", "wb") as out:
            for pn in parts:
                with open(os.path.join(dev, pn), "rb") as f:
                    data = f.read()
                h.update(data)
                out.write(data)
        os.replace(dst + ".tmp", dst)
        if os.path.getsize(dst) != size:
            die("%s is %d bytes, expected %d" % (fname, os.path.getsize(dst), size))
        out_sums[fname] = h.hexdigest()
    env_blob, _, _ = env_load(os.path.join(dev, "env_stock.bin"))
    with open(os.path.join(dev, "mtd1_u-boot.bin"), "rb") as f:
        f.seek(0x300000)
        if f.read(ENV_SIZE) != env_blob:
            die("env_stock.bin differs from mtd1_u-boot.bin at 0x300000")
    out_sums["env_stock.bin"] = sha_bytes(env_blob)
    ecc = os.path.join(dev, "ecc.txt")
    if not os.path.isfile(ecc):
        die("ecc.txt missing: the backup did not finish")
    ecc_entries = ecc_load(ecc)
    out_sums["ecc.txt"] = sha_file(ecc)
    with open(os.path.join(dev, "SHA256SUMS.backup"), "w", newline="\n") as f:
        for n in sorted(out_sums):
            f.write("%s  %s\n" % (out_sums[n], n))
        for fname, _, _ in STOCK_PARTS:
            hits = [a for p, a in ecc_entries if p == fname]
            if hits:
                f.write("# ecc_error %s: %d PEB(s) kept with uncorrectable ECC errors: %s\n"
                        % (fname, len(hits), " ".join("0x%x" % a for a in hits)))
    if not a.keep_parts:
        for n in sums:
            if ".part" in n:
                os.unlink(os.path.join(dev, n))
    nbad = 0
    bb = os.path.join(dev, "badblocks.txt")
    if os.path.isfile(bb):
        nbad = sum(1 for line in open(bb) if line.strip())
    print("backup OK: %d partition files + env_stock.bin, SHA256SUMS.backup written" % len(STOCK_PARTS))
    print("bad blocks listed: %d" % nbad)
    if ecc_entries:
        print("WARNING: %d PEB(s) were read with uncorrectable ECC errors (see ecc.txt and the "
              "'# ecc_error' lines in SHA256SUMS.backup)" % len(ecc_entries))
        if ecc_in_data(ecc_entries):
            print("WARNING: %d of them are in 0x1c00000..0x1fc00000 (stock kernels/rootfs/framework/"
                  "plugin_data): this backup cannot restore those blocks. zwrt-g100-stock.sh install "
                  "refuses unless ZTTL_ACCEPT_ECC=yes, restore-prep unless --accept-ecc."
                  % len(ecc_in_data(ecc_entries)))
    print("This backup holds SN/MAC/LOID, web passwords and calibration data: keep it private, "
          "keep a second copy.")
    return 0


ECC_RE = re.compile(r"^(\S+) ecc_error 0x([0-9a-fA-F]+)$")


def ecc_load(path):
    """ecc.txt of zwrt-g100-stock.sh backup: "<part> ecc_error 0x<flash addr>" per
    PEB whose data was kept with an uncorrectable ECC error. Returns a list of
    (part file name, absolute flash address); dies on any other line, so a
    damaged or foreign file never passes as "no errors"."""
    out = []
    seen = set()
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for no, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            m = ECC_RE.match(line)
            if not m:
                die("%s line %d is not '<part> ecc_error 0x<address>'" % (path, no))
            part = m.group(1)
            if ".part" in part:
                part = part[:part.rindex(".part")]
            addr = int(m.group(2), 16)
            if addr not in seen:
                seen.add(addr)
                out.append((part, addr))
    return out


def ecc_in_data(entries):
    """entries that fall into the area restore-prep writes back"""
    return [e for e in entries if DATA_START <= e[1] < DATA_END]


def ff_holes(ffmap_list):
    """indexes of 0xFF PEBs that have data both before and after them"""
    data_idx = [i for i, ff in enumerate(ffmap_list) if not ff]
    if not data_idx:
        return []
    lo, hi = data_idx[0], data_idx[-1]
    return [i for i in range(lo, hi) if ffmap_list[i]]


def cmd_restore_prep(a):
    bdir = a.backup.rstrip("/\\")
    need = [p for p in STOCK_PARTS if p[0] in (
        "mtd1_u-boot.bin", "mtd3_parameter_tags.bin")] + DATA_PARTS
    for fname, size, _ in need:
        p = os.path.join(bdir, fname)
        if not os.path.isfile(p) or os.path.getsize(p) != size:
            die("%s missing or not %d bytes" % (fname, size))
    env_path = os.path.join(bdir, "env_stock.bin")
    sums_path = os.path.join(bdir, "SHA256SUMS.backup")
    if os.path.isfile(sums_path):
        sums = read_sums(sums_path)
        checked = 0
        for fname, want in sums.items():
            p = os.path.join(bdir, os.path.basename(fname))
            if os.path.isfile(p):
                if sha_file(p) != want:
                    die("%s does not match SHA256SUMS.backup" % fname)
                checked += 1
        print("SHA256SUMS.backup: %d files OK" % checked)
    else:
        sums = {}
        print("WARNING: no SHA256SUMS.backup in the backup directory; sizes only")
    ecc_path = os.path.join(bdir, "ecc.txt")
    if os.path.isfile(ecc_path):
        ecc_entries = ecc_load(ecc_path)
        bad = ecc_in_data(ecc_entries)
        if len(ecc_entries) > len(bad):
            print("NOTE: %d PEB(s) with ECC errors outside 0x1c00000..0x1fc00000 (never written back)"
                  % (len(ecc_entries) - len(bad)))
        if bad:
            where = " ".join("0x%x" % a for _, a in bad)
            if not a.accept_ecc:
                die("the backup was read with uncorrectable ECC errors in %d PEB(s) of the area that "
                    "would be written back (%s). Writing them back stores the damaged bytes with fresh "
                    "ECC, so they would read back as clean. Nothing was written. Only if you know these "
                    "blocks are not needed, rerun with --accept-ecc" % (len(bad), where))
            print("WARNING: --accept-ecc: writing back %d PEB(s) that were read with uncorrectable "
                  "ECC errors: %s" % (len(bad), where))
    elif "ecc.txt" in sums:
        die("ecc.txt is listed in SHA256SUMS.backup but missing")
    else:
        print("NOTE: no ecc.txt in the backup directory: the ECC state of this backup is unknown")
    env_blob, env_kv, _ = env_load(env_path)
    if env_kv.get(b"bootcmd") != b"zxboot":
        die("env_stock.bin bootcmd is not zxboot")
    with open(os.path.join(bdir, "mtd1_u-boot.bin"), "rb") as f:
        uboot = f.read()
    if uboot[0x300000:0x300000 + ENV_SIZE] != env_blob:
        die("env_stock.bin differs from mtd1_u-boot.bin at 0x300000")
    eth = env_kv.get(b"ethaddr")
    if eth is None:
        die("env_stock.bin has no ethaddr (needed for the same-unit check)")
    print("env_stock.bin ethaddr %s" % eth.decode("latin-1"))
    for fname in ("mtd9_kernel1.bin", "mtd10_kernel2.bin"):
        with open(os.path.join(bdir, fname), "rb") as f:
            if f.read(16) != ZTE_MAGIC:
                die("%s does not start with the ZTE image header" % fname)

    out = a.out or os.path.join(a.dir, "restore")
    if not a.dry_run:
        os.makedirs(out, exist_ok=True)
    lines = []
    stats = {}
    slice_no = 0
    buf = bytearray()
    abs_pos = DATA_START

    def flush_slice(data, n):
        ff = "".join("1" if data[i:i + PEB] == b"\xff" * PEB else "0"
                     for i in range(0, SLICE, PEB))
        lines.append("slice %02d 0x%x 0x%x %s %s" % (n, DATA_START + n * SLICE, SLICE,
                                                     sha_bytes(bytes(data)), ff))
        if not a.dry_run:
            with open(os.path.join(out, "blk-%02d.bin" % n), "wb") as f:
                f.write(data)

    for fname, size, ofs in DATA_PARTS:
        if ofs != abs_pos:
            die("internal: %s is not contiguous" % fname)
        ffl = []
        ubi_bad = 0
        with open(os.path.join(bdir, fname), "rb") as f:
            for _ in range(size // PEB):
                peb = f.read(PEB)
                is_ff = peb == b"\xff" * PEB
                ffl.append(is_ff)
                if fname == "mtd11_plugin_data.bin" and not is_ff and peb[:4] != b"UBI#":
                    ubi_bad += 1
                buf += peb
                if len(buf) == SLICE:
                    flush_slice(buf, slice_no)
                    slice_no += 1
                    buf = bytearray()
        if ubi_bad:
            die("%s has %d non-empty PEBs without a UBI header" % (fname, ubi_bad))
        holes = ff_holes(ffl)
        stats[fname] = (sum(ffl), len(ffl), [ofs + i * PEB for i in holes])
        abs_pos += size
    if abs_pos != DATA_END or buf or slice_no != 30:
        die("internal: slices do not cover 0x1c00000..0x1fc00000")
    manifest = ["zttl-restore 1", "base 0x%x" % DATA_START, "slices 30"] + lines + [
        "id_param_tags_sha256 %s" % sha_file(os.path.join(bdir, "mtd3_parameter_tags.bin")),
        "id_uboot_body_sha256 %s" % sha_bytes(uboot[:0x300000]),
        "id_ethaddr %s" % eth.decode("latin-1"),
        # for zwrt-g100-restore from older firmware, which compares the hash
        "id_ethaddr_sha256 %s" % sha_bytes(eth + b"\n"),
        "env_stock_sha256 %s" % sha_bytes(env_blob),
    ]
    if not a.dry_run:
        with open(os.path.join(out, "restore.manifest"), "w", newline="\n") as f:
            f.write("\n".join(manifest) + "\n")
        with open(os.path.join(out, "env_stock.bin"), "wb") as f:
            f.write(env_blob)
    for fname, (nff, n, holes) in stats.items():
        print("%-24s %4d PEBs, %4d all-0xFF, 0xFF holes inside data: %s"
              % (fname, n, nff, " ".join("0x%x" % h for h in holes) or "none"))
    if a.dry_run:
        print("dry run: 30 slices hashed, nothing written")
    else:
        print("wrote %s: 30 slices (480 MiB), restore.manifest, env_stock.bin" % out)
        print("next: on ZWRT run zwrt-g100-to-transit.sh, then in the transit zwrt-g100-restore -s <PC>:8000")
    print("The 0xFF holes must be the bad blocks of the unit; zwrt-g100-restore refuses to write if a "
          "current bad block is not a 0xFF PEB in this backup.")
    return 0


def cmd_selftest(a):
    with open(a.stock, "rb") as f:
        stock = f.read()
    with open(a.ref, "rb") as f:
        ref = f.read()
    ok1, kv, _ = env_parse(stock)
    ok2, rkv, _ = env_parse(ref)
    if not ok1 or not ok2:
        print("different (CRC)")
        return 1
    rebuilt = env_build(kv)
    roundtrip = sha_bytes(rebuilt) == sha_bytes(stock)
    lk = rkv.get(b"zwrt_load_k", b"").split()
    slot = lk[3].decode() if len(lk) == 5 else ""
    if slot not in SLOTS:
        print("different (no usable zwrt_load_k in the reference)")
        return 1
    same = sha_bytes(make_stage1(kv, slot)) == sha_bytes(ref)
    print("stock env round trip: %s" % ("same" if roundtrip else "different"))
    print("stage1 rebuilt from the stock env: %s" % ("same" if same else "different"))
    return 0 if (roundtrip and same) else 1


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description="zttl PC tool for the ZTE G100P/G100S-17N3 (512 MiB)")
    ap.add_argument("--dir", default=here, help="kit directory (default: this script's directory)")
    sub = ap.add_subparsers(dest="cmd")
    sub.add_parser("verify")
    p = sub.add_parser("serve")
    p.add_argument("--bind", default="192.168.1.100")
    p.add_argument("--port", type=int, default=8000)
    p = sub.add_parser("env")
    p.add_argument("action", choices=("show", "check"))
    p.add_argument("file")
    p.add_argument("--key", action="append")
    p = sub.add_parser("stage1")
    p.add_argument("devdir")
    p = sub.add_parser("backup-check")
    p.add_argument("devdir")
    p.add_argument("--keep-parts", action="store_true")
    p = sub.add_parser("restore-prep")
    p.add_argument("backup", nargs="?")
    p.add_argument("--backup", dest="backup_opt")
    p.add_argument("--out")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--accept-ecc", action="store_true",
                   help="write back PEBs that the backup read with uncorrectable ECC errors")
    p = sub.add_parser("selftest")
    p.add_argument("stock")
    p.add_argument("ref")
    a = ap.parse_args(argv)
    if a.cmd == "restore-prep":
        a.backup = a.backup_opt or a.backup
        if not a.backup:
            die("give the backup directory")
    handlers = {
        "verify": lambda x: (cmd_verify(x), 0)[1],
        "serve": cmd_serve,
        "env": cmd_env,
        "stage1": cmd_stage1,
        "backup-check": cmd_backup_check,
        "restore-prep": cmd_restore_prep,
        "selftest": cmd_selftest,
    }
    if a.cmd not in handlers:
        ap.print_help()
        return 2
    return handlers[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
