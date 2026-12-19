#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check the G100P-17N3 RAM transit ITB before it is published.

  python3 scripts/check_transit_itb.py <transit.itb> [--extract-helper OUT] [--helper FILE]

Checks (exit 1 on the first failure):
  - file size <= 0xf00000 (U-Boot reads 0xf00000 bytes of the slot)
  - FIT with /images/kernel-1, initrd-1, fdt-1 and /configurations/config-1
  - the fdt root is compatible with zte,g100s-17n3 and nothing is "linux,ubi"
  - the initrd (xz/gzip/lzma cpio) has /usr/sbin/zwrt-g100-install,
    zwrt-g100-restore and zwrt-nandblk as regular files with mode 0755,
    /usr/lib/zwrt-g100/lib.sh, and fw_setenv, fw_printenv, ubiformat,
    ubiattach, nandwrite, nanddump
  - zwrt-nandblk is a static (no PT_INTERP) 64-bit little-endian aarch64 ELF
--extract-helper writes the helper from the initrd (the one the transit runs)
so the kit ships byte-identical copies; --helper compares a file with it.
Standard library only.
"""
import argparse
import gzip
import hashlib
import lzma
import os
import struct
import sys

MAX = 0xF00000


def fail(msg):
    print("check_transit_itb: FAIL: " + msg)
    sys.exit(1)


def be32(b, o):
    return struct.unpack_from(">I", b, o)[0]


def fdt_walk(blob):
    """yield (path, propname, value) for every property of an FDT blob"""
    if len(blob) < 40 or be32(blob, 0) != 0xD00DFEED:
        raise ValueError("bad FDT magic")
    total, o_st, o_str = be32(blob, 4), be32(blob, 8), be32(blob, 12)
    size_st = be32(blob, 36)
    if total > len(blob) or o_st + size_st > total:
        raise ValueError("bad FDT header")
    pos, end, path = o_st, o_st + size_st, []
    while pos + 4 <= end:
        tok = be32(blob, pos)
        pos += 4
        if tok == 1:
            e = blob.index(b"\0", pos)
            path.append(blob[pos:e].decode("ascii", "replace"))
            pos = (e + 1 + 3) & ~3
        elif tok == 2:
            path.pop()
        elif tok == 3:
            ln, no = be32(blob, pos), be32(blob, pos + 4)
            pos += 8
            ne = blob.index(b"\0", o_str + no)
            yield "/".join(p for p in path if p), blob[o_str + no:ne].decode("ascii", "replace"), blob[pos:pos + ln]
            pos = (pos + ln + 3) & ~3
        elif tok == 4:
            continue
        elif tok == 9:
            return
        else:
            raise ValueError("bad FDT token %#x" % tok)


def fit_images(itb):
    props = {}
    for path, name, val in fdt_walk(itb):
        props.setdefault(path, {})[name] = val
    total = be32(itb, 4)
    images = {}
    for path, p in props.items():
        parts = path.split("/")
        if len(parts) == 2 and parts[0] == "images":
            if "data" in p:
                images[parts[1]] = p["data"]
            elif "data-offset" in p and "data-size" in p:
                base = (total + 3) & ~3
                o, n = be32(p["data-offset"], 0), be32(p["data-size"], 0)
                images[parts[1]] = itb[base + o:base + o + n]
    return props, images


def decompress(data):
    if data[:6] == b"\xfd7zXZ\x00" or data[:3] == b"\x5d\x00\x00":
        return lzma.decompress(data)
    if data[:2] == b"\x1f\x8b":
        return gzip.decompress(data)
    if data[:6] in (b"070701", b"070702"):
        return data
    raise ValueError("unknown initrd compression (magic %s)" % data[:6].hex())


def cpio_entries(data):
    """newc cpio, possibly several archives back to back; -> {path: (mode, bytes)}"""
    out, pos = {}, 0
    while pos + 110 <= len(data):
        if data[pos:pos + 6] not in (b"070701", b"070702"):
            if data[pos] == 0:
                pos += 1
                continue
            raise ValueError("bad cpio header at %d" % pos)
        f = [int(data[pos + 6 + 8 * i:pos + 14 + 8 * i], 16) for i in range(13)]
        mode, fsize, nsize = f[1], f[6], f[11]
        name = data[pos + 110:pos + 110 + nsize - 1].decode("utf-8", "replace")
        pos = (pos + 110 + nsize + 3) & ~3
        body = data[pos:pos + fsize]
        pos = (pos + fsize + 3) & ~3
        if name == "TRAILER!!!":
            continue
        out["/" + name.lstrip("./").lstrip("/")] = (mode, body)
    return out


def check_static_aarch64(b, what):
    if b[:4] != b"\x7fELF":
        fail("%s is not an ELF file" % what)
    if b[4] != 2 or b[5] != 1:
        fail("%s is not a 64-bit little-endian ELF" % what)
    e_machine = struct.unpack_from("<H", b, 18)[0]
    if e_machine != 183:
        fail("%s e_machine is %d, not 183 (aarch64)" % (what, e_machine))
    phoff = struct.unpack_from("<Q", b, 32)[0]
    phentsize, phnum = struct.unpack_from("<HH", b, 54)
    for i in range(phnum):
        p_type = struct.unpack_from("<I", b, phoff + i * phentsize)[0]
        if p_type == 3:
            fail("%s has a PT_INTERP (dynamically linked); it must be static" % what)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("itb")
    ap.add_argument("--extract-helper")
    ap.add_argument("--helper")
    a = ap.parse_args()

    itb = open(a.itb, "rb").read()
    print("transit ITB: %d bytes (limit %d)" % (len(itb), MAX))
    if len(itb) > MAX:
        fail("larger than 0xf00000: U-Boot would load a truncated image")
    try:
        props, images = fit_images(itb)
    except (ValueError, IndexError) as e:
        fail("not a valid FIT: %s" % e)
    for need in ("kernel-1", "initrd-1", "fdt-1"):
        if need not in images:
            fail("no /images/%s" % need)
    if "configurations/config-1" not in props:
        fail("no /configurations/config-1")
    for name in ("kernel-1", "initrd-1", "fdt-1"):
        print("  %-9s %9d bytes" % (name, len(images[name])))

    root_compat, ubi = b"", False
    for path, name, val in fdt_walk(images["fdt-1"]):
        if name == "compatible":
            if path == "":
                root_compat = val
            if b"linux,ubi" in val.split(b"\0"):
                ubi = True
    if b"zte,g100s-17n3" not in root_compat.split(b"\0"):
        fail("fdt-1 root is not compatible with zte,g100s-17n3")
    if ubi:
        fail("fdt-1 has a linux,ubi compatible: the transit would attach the ubi partition")

    try:
        files = cpio_entries(decompress(images["initrd-1"]))
    except (ValueError, lzma.LZMAError, OSError) as e:
        fail("cannot read the initrd: %s" % e)
    print("  initrd: %d cpio entries" % len(files))
    for p in ("/usr/sbin/zwrt-g100-install", "/usr/sbin/zwrt-g100-restore", "/usr/sbin/zwrt-nandblk"):
        if p not in files:
            fail("%s missing from the initrd" % p)
        mode = files[p][0]
        if (mode & 0o170000) != 0o100000 or (mode & 0o7777) != 0o755:
            fail("%s has mode %o, need a regular file 0755" % (p, mode))
    if "/usr/lib/zwrt-g100/lib.sh" not in files:
        fail("/usr/lib/zwrt-g100/lib.sh missing from the initrd")
    for tool in ("fw_setenv", "fw_printenv", "ubiformat", "ubiattach", "ubidetach", "nandwrite", "nanddump"):
        if not any(k.endswith("/" + tool) and k.split("/")[1] in ("usr", "sbin", "bin") for k in files):
            fail("%s missing from the initrd" % tool)

    helper = files["/usr/sbin/zwrt-nandblk"][1]
    check_static_aarch64(helper, "zwrt-nandblk")
    hsha = hashlib.sha256(helper).hexdigest()
    print("  zwrt-nandblk: static aarch64, %d bytes, sha256 %s" % (len(helper), hsha))
    if a.extract_helper:
        os.makedirs(os.path.dirname(os.path.abspath(a.extract_helper)), exist_ok=True)
        with open(a.extract_helper, "wb") as f:
            f.write(helper)
        print("  helper written to %s" % a.extract_helper)
    if a.helper:
        other = open(a.helper, "rb").read()
        check_static_aarch64(other, a.helper)
        if hashlib.sha256(other).hexdigest() != hsha:
            fail("%s differs from the zwrt-nandblk inside the initrd" % a.helper)
    print("check_transit_itb: OK")


if __name__ == "__main__":
    main()
