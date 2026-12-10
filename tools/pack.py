#!/usr/bin/env python3
"""Pack a mini-app folder as an XTOS Licorice .xtapp package.

Usage:
  python tools/pack.py app -o dist/spotifyremote.xtapp [--image LICORICE_APP_IMAGE]

Container format and P256-ECDH-HKDF-SHA256-AESKW wrapping derived from
kycube/x4pro-emu (MIT) and omer-faruq-xteink/touch-licorice-apps (MIT).
"""
import argparse
import collections
import hashlib
import hmac
import json
import os
import re
import struct
import sys

# Uncompressed SEC1 public key Q = d*G of the XTOS Licorice device key.
DEVICE_PUBKEY_HEX = (
    '04085a8cf979b14b0792abdb3fd97c6a347ff6cd968e33475b73d6daa4fceee7ef'
    '245b28a54ba0e310f04f227d380be89a38f54bf5516bcb518614291a569799ff'
)

MAGIC = b'XTAP'
VERSION = 1
HEADER_SIZE = 0x80
MANIFEST_OFF = 0x80
MANIFEST_MAX = 0x2000

LICORICE_ALG = 'P256-ECDH-HKDF-SHA256-AESKW'
LICORICE_KEY_ID = '36036010c7bd05af'
LICORICE_WRAP_SALT = ('xteink.xtapp.wrap.' + LICORICE_KEY_ID).encode('ascii')
LICORICE_WRAP_INFO = b'xteink.xtapp.appdek.wrap.v2'
LICORICE_FEATURE_CODE = 0x02
LICORICE_INMEM_MAX = 0x80000
_P256_N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551

XTCO_MAGIC = b'XTCO'
XTCO_HEAD = 16
XTCO_ENTRY = 104
XTCO_NAME = 96
XTCO_MAX_FILES = 32

XTAB_MAGIC = b'XTAB'
XTAB_HEAD = 64
XTAB_ENTRY = 40
XTAB_NAME = 24
XTAB_MAX_ICONS = 8
XIC_MAGIC = b'XIC\0'
ICON_INK_BIT = 1

API2_PERMISSIONS = ('net', 'reader', 'ble', 'gamepad', 'folders', 'apps')


def _crypto():
    try:
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
        from cryptography.hazmat.primitives.keywrap import aes_key_wrap
        from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
    except ImportError as exc:
        raise SystemExit(
            'Missing dependency: cryptography (install with: pip install cryptography)'
        ) from exc
    return ec, Cipher, algorithms, modes, aes_key_wrap, Encoding, PublicFormat


def locate_scalar_va(image_path):
    """Find VA of the device ECDH scalar (32 bytes after the 0xa6*8 AES-KW IV marker in DROM)."""
    with open(image_path, 'rb') as f:
        img = f.read()
    off, hits = 24, []
    for _ in range(img[1]):
        la, ln = struct.unpack_from('<II', img, off)
        if 0x3C000000 <= la < 0x3D000000:
            seg = img[off + 8:off + 8 + ln]
            i = seg.find(b'\xa6' * 8)
            while i != -1:
                hits.append(la + i + 8)
                i = seg.find(b'\xa6' * 8, i + 1)
        off += 8 + ln
    return hits[0] if len(hits) == 1 else None


def device_pubkey(image=None):
    if not image:
        return bytes.fromhex(DEVICE_PUBKEY_HEX)
    va = locate_scalar_va(image)
    if not va:
        raise SystemExit(f'Could not locate device ECDH scalar in {image}')
    with open(image, 'rb') as f:
        data = f.read()
    if len(data) < 24 or data[0] != 0xE9:
        raise SystemExit(f'{image}: not an ESP app image')
    off = 24
    scalar_bytes = None
    for _ in range(data[1]):
        la, ln = struct.unpack_from('<II', data, off)
        if la <= va < la + ln:
            scalar_bytes = data[off + 8 + va - la:off + 8 + va - la + 32]
            break
        off += 8 + ln
    if not scalar_bytes or len(scalar_bytes) != 32:
        raise SystemExit(f'{image}: scalar VA {va:#x} out of bounds')
    ec, _, _, _, _, Encoding, PublicFormat = _crypto()
    d = int.from_bytes(scalar_bytes, 'big') % _P256_N
    pub = ec.derive_private_key(d, ec.SECP256R1()).public_key()
    raw_pub = pub.public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)
    if raw_pub.hex() != DEVICE_PUBKEY_HEX:
        print(f'NOTE: derived key from {image} differs from embedded key; using derived key')
    return raw_pub


def licorice_kek(shared_x):
    prk = hmac.new(LICORICE_WRAP_SALT, bytes(shared_x), hashlib.sha256).digest()
    okm = hmac.new(prk, LICORICE_WRAP_INFO + b'\x01', hashlib.sha256).digest()
    return okm[:16]


def licorice_wrap_dek(pubkey, dek=None):
    ec, _, _, _, aes_key_wrap, Encoding, PublicFormat = _crypto()
    dek = bytes(dek) if dek is not None else os.urandom(16)
    if len(dek) != 16:
        raise ValueError(f'DEK must be 16 bytes, got {len(dek)}')
    q_pub = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), bytes(pubkey))
    e_priv = ec.generate_private_key(ec.SECP256R1())
    e_pub = e_priv.public_key().public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)
    wrapped = aes_key_wrap(licorice_kek(e_priv.exchange(ec.ECDH(), q_pub)), dek)
    return dek, e_pub, wrapped


def licorice_ctr(key, iv, data, offset=0):
    _, Cipher, algorithms, modes, _, _, _ = _crypto()
    key, iv = bytes(key), bytes(iv)
    ctr = (int.from_bytes(iv, 'big') + (offset >> 4)) % (1 << 128)
    enc = Cipher(algorithms.AES(key), modes.CTR(ctr.to_bytes(16, 'big'))).encryptor()
    enc.update(bytes(offset & 15))
    return enc.update(bytes(data)) + enc.finalize()


def licorice_section_hmac(dek, ciphertext):
    return hmac.new(bytes(dek), bytes(ciphertext), hashlib.sha256).digest()


def build_xtco(files):
    files = [(str(n), bytes(b)) for n, b in files]
    if not 1 <= len(files) <= XTCO_MAX_FILES:
        raise SystemExit(f'code section holds 1..{XTCO_MAX_FILES} files, got {len(files)}')
    seen, table, blobs, off = set(), bytearray(), [], 0
    for name, blob in files:
        raw = name.encode('utf-8')
        if not raw or b'\0' in raw or len(raw) >= XTCO_NAME:
            raise SystemExit(f'invalid code file name {name!r}')
        if name in seen:
            raise SystemExit(f'duplicate code file {name!r}')
        seen.add(name)
        table += raw.ljust(XTCO_NAME, b'\0') + struct.pack('<II', off, len(blob))
        blobs.append(blob)
        off += len(blob)
    head = XTCO_MAGIC + struct.pack('<HHII', 1, 0, len(files), XTCO_HEAD + XTCO_ENTRY * len(files))
    return head + bytes(table) + b''.join(blobs)


def read_xtco(blob):
    if len(blob) < XTCO_HEAD or blob[:4] != XTCO_MAGIC:
        raise ValueError('not an XTCO section')
    version, _, count, end = struct.unpack_from('<HHII', blob, 4)
    if version != 1 or not 1 <= count <= XTCO_MAX_FILES or end != XTCO_HEAD + XTCO_ENTRY * count or end > len(blob):
        raise ValueError('invalid XTCO header')
    out = []
    for i in range(count):
        e = XTCO_HEAD + XTCO_ENTRY * i
        name = blob[e:e + XTCO_NAME].split(b'\0')[0]
        off, ln = struct.unpack_from('<II', blob, e + XTCO_NAME)
        if not name or end + off + ln > len(blob):
            raise ValueError(f'XTCO entry {i} out of bounds')
        out.append((name.decode('utf-8'), blob[end + off:end + off + ln]))
    return out


def build_xic_1bpp(img, ink_bit=ICON_INK_BIT):
    img = img.convert('L')
    w, h = img.size
    stride = (w + 7) // 8
    px = img.load()
    rows = bytearray(stride * h)
    for y in range(h):
        for x in range(w):
            if (px[x, y] < 128) == bool(ink_bit):
                rows[y * stride + x // 8] |= 0x80 >> (x % 8)
    head = bytearray(24)
    head[0:4] = XIC_MAGIC
    struct.pack_into('<HHBBB', head, 4, w, h, 1, 1, 1)
    struct.pack_into('<I', head, 16, len(rows))
    return bytes(head) + bytes(rows)


def build_xtab(entries):
    if not 1 <= len(entries) <= XTAB_MAX_ICONS:
        raise SystemExit(f'icons section holds 1..{XTAB_MAX_ICONS} entries, got {len(entries)}')
    start = XTAB_HEAD + XTAB_ENTRY * len(entries)
    table, blobs = b'', b''
    for name, blob in entries:
        w, h = struct.unpack_from('<HH', blob, 4)
        fmt = blob[9]
        table += name.encode('ascii').ljust(XTAB_NAME, b'\0') + struct.pack('<IIHHB', len(blobs), len(blob), w, h, fmt) + bytes(3)
        blobs += blob
    head = bytearray(XTAB_HEAD)
    head[0:4] = XTAB_MAGIC
    struct.pack_into('<HHIIII', head, 4, 1, 0, len(entries), XTAB_HEAD, start, start + len(blobs))
    return bytes(head) + table + blobs


def collect_icons(app_dir):
    path = os.path.join(app_dir, 'icon.png')
    if not os.path.isfile(path):
        return None
    from PIL import Image
    img = Image.open(path)
    print(f'  icon.png: {img.size[0]}x{img.size[1]}, 1 bpp')
    return build_xtab([('app_icon_s', build_xic_1bpp(img))])


def validate_manifest(obj, where='manifest.json'):
    if not isinstance(obj, dict):
        raise SystemExit(f'{where}: manifest must be a JSON object')
    for key in ('app_id', 'display_name'):
        if not isinstance(obj.get(key), str) or not obj[key].strip():
            raise SystemExit(f'{where}: "{key}" must be a non-empty string')
    if not re.fullmatch(r'[A-Za-z]+', obj['app_id']):
        raise SystemExit(f'{where}: app_id must be ASCII letters only, got {obj["app_id"]!r}')
    api = str(obj.get('api', ''))
    if not re.fullmatch(r'2\.\d+', api):
        raise SystemExit(f'{where}: expected API 2.x, got {api!r}')
    perms = obj.get('permissions', [])
    if not isinstance(perms, list) or any(p not in API2_PERMISSIONS for p in perms):
        raise SystemExit(f'{where}: permissions must be drawn from {API2_PERMISSIONS}, got {perms!r}')
    entry = obj.get('entry', 'index.lua')
    if not isinstance(entry, str) or not 1 <= len(entry.encode('utf-8')) <= 31:
        raise SystemExit(f'{where}: invalid entry {entry!r}')
    return obj


def build_container(manifest_obj, pubkey, code_files, icons=None, dek=None):
    obj = collections.OrderedDict(manifest_obj)
    dek, e_pub, wrapped = licorice_wrap_dek(pubkey, dek=dek)
    obj['dek_wrap_alg'] = LICORICE_ALG
    obj['dek_wrap_key_id'] = LICORICE_KEY_ID
    obj['dek_wrap_ephemeral_pub'] = e_pub.hex()
    obj['wrapped_dek_pack'] = wrapped.hex()

    iv = os.urandom(16)
    plain = build_xtco(code_files)
    if len(plain) > LICORICE_INMEM_MAX:
        raise SystemExit(f'code section {len(plain)} bytes exceeds limit {LICORICE_INMEM_MAX}')
    code = licorice_ctr(dek, iv, plain)
    obj['iv_code'] = iv.hex()
    obj['hmac_code'] = licorice_section_hmac(dek, code).hex()
    mask = LICORICE_FEATURE_CODE

    blob = json.dumps(obj, separators=(',', ':'), ensure_ascii=False).encode('utf-8')
    if not 1 <= len(blob) <= MANIFEST_MAX:
        raise SystemExit(f'manifest {len(blob)} bytes exceeds limit {MANIFEST_MAX}')

    h = HEADER_SIZE
    code_off = h + len(blob) + (-(h + len(blob)) % 16)
    total = code_off + len(code)
    icons_off = total + (-total % 16) if icons else 0
    if icons:
        total = icons_off + len(icons)

    head = bytearray(h)
    head[0:4] = MAGIC
    struct.pack_into('<HH', head, 4, VERSION, h)
    struct.pack_into('<I', head, 0x08, total)
    struct.pack_into('<I', head, 0x0C, mask)
    struct.pack_into('<II', head, 0x10, MANIFEST_OFF, len(blob))
    struct.pack_into('<II', head, 0x18, code_off, len(code))
    if icons:
        struct.pack_into('<II', head, 0x30, icons_off, len(icons))

    out = bytes(head) + blob + bytes(code_off - h - len(blob)) + code
    if icons:
        out += bytes(icons_off - len(out)) + icons
    return out, dek


def pack(app_dir, out=None, image=None):
    mpath = os.path.join(app_dir, 'manifest.json')
    with open(mpath, 'rb') as f:
        man = json.loads(f.read().decode('utf-8'), object_pairs_hook=collections.OrderedDict)
    validate_manifest(man, mpath)
    entry = man.get('entry', 'index.lua')
    src_dir = os.path.join(app_dir, 'src')
    if os.path.isfile(os.path.join(src_dir, 'main.lua')):
        tools_dir = os.path.dirname(os.path.abspath(__file__))
        if tools_dir not in sys.path:
            sys.path.insert(0, tools_dir)
        import bundle
        bundle.bundle_src(src_dir, os.path.join(app_dir, entry))

    code_files = []
    for root, dirs, fns in os.walk(app_dir):
        dirs[:] = [d for d in sorted(dirs) if d not in ('data', 'src', '__pycache__') and not d.startswith('.')]
        for fn in sorted(fns):
            if fn.endswith('.lua'):
                rel = os.path.relpath(os.path.join(root, fn), app_dir).replace(os.sep, '/')
                with open(os.path.join(root, fn), 'rb') as f:
                    code_files.append((rel, f.read()))
    code_files.sort(key=lambda t: (t[0] != entry, t[0]))
    if not code_files or code_files[0][0] != entry:
        raise SystemExit(f'{entry} not found in {app_dir}')

    icons = collect_icons(app_dir)
    out = out or os.path.join(app_dir, man['app_id'] + '.xtapp')
    pkg, dek = build_container(man, device_pubkey(image), code_files, icons=icons)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, 'wb') as f:
        f.write(pkg)
    print(f'{out}: {len(pkg)} bytes, app_id={man["app_id"]} "{man["display_name"]}", code={len(code_files)} file(s)')
    return out, dek


def verify_container(path):
    """Validate structural, manifest, section, and icon integrity of a built .xtapp."""
    with open(path, 'rb') as f:
        data = f.read()
    if len(data) < HEADER_SIZE or data[:4] != MAGIC:
        raise ValueError('invalid XTAP magic or short header')
    version, h_size, total, mask = struct.unpack_from('<HHII', data, 4)
    if version != VERSION or h_size != HEADER_SIZE or total != len(data):
        raise ValueError(f'bad header version={version} h_size={h_size} total={total} len={len(data)}')
    if mask != LICORICE_FEATURE_CODE:
        raise ValueError(f'unexpected feature mask {mask:#x}')
    man_off, man_len = struct.unpack_from('<II', data, 0x10)
    code_off, code_len = struct.unpack_from('<II', data, 0x18)
    icons_off, icons_len = struct.unpack_from('<II', data, 0x30)
    if man_off != MANIFEST_OFF or not (1 <= man_len <= MANIFEST_MAX) or man_off + man_len > total:
        raise ValueError('manifest bounds invalid')
    if code_off < man_off + man_len or code_off % 16 != 0 or code_off + code_len > total:
        raise ValueError('code section bounds/alignment invalid')
    man = json.loads(data[man_off:man_off + man_len].decode('utf-8'))
    validate_manifest(man, path)
    if man.get('dek_wrap_alg') != LICORICE_ALG or man.get('dek_wrap_key_id') != LICORICE_KEY_ID:
        raise ValueError('missing or invalid dek_wrap fields')
    if len(bytes.fromhex(man['dek_wrap_ephemeral_pub'])) != 65:
        raise ValueError('ephemeral pubkey must be 65 bytes')
    if len(bytes.fromhex(man['wrapped_dek_pack'])) != 24:
        raise ValueError('wrapped DEK must be 24 bytes')
    if len(bytes.fromhex(man['iv_code'])) != 16 or len(bytes.fromhex(man['hmac_code'])) != 32:
        raise ValueError('iv_code or hmac_code length invalid')

    if icons_len:
        if icons_off % 16 != 0 or icons_off + icons_len > total:
            raise ValueError('icons section bounds/alignment invalid')
        xtab = data[icons_off:icons_off + icons_len]
        if xtab[:4] != XTAB_MAGIC:
            raise ValueError('invalid XTAB magic')
        xver, _, count, xhead, xstart, xsec_len = struct.unpack_from('<HHIIII', xtab, 4)
        if xver != 1 or xhead != XTAB_HEAD or xsec_len != icons_len or not 1 <= count <= XTAB_MAX_ICONS:
            raise ValueError('invalid XTAB header')
        for i in range(count):
            e = XTAB_HEAD + i * XTAB_ENTRY
            name = xtab[e:e + XTAB_NAME].split(b'\0')[0].decode('ascii')
            off, ln, w, h, fmt = struct.unpack_from('<IIHHB', xtab, e + XTAB_NAME)
            xic = xtab[xstart + off:xstart + off + ln]
            if xic[:4] != XIC_MAGIC:
                raise ValueError(f'icon {name} missing XIC magic')
            xw, xh, xver_i, xfmt, xplanes = struct.unpack_from('<HHBBB', xic, 4)
            px_size = struct.unpack_from('<I', xic, 16)[0]
            if (xw, xh, xver_i, xfmt, xplanes) != (w, h, 1, 1, 1) or len(xic) != 24 + px_size:
                raise ValueError(f'icon {name} invalid XIC metadata')
    return man


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('app_dir', help='Path to mini-app directory (containing manifest.json and index.lua)')
    ap.add_argument('-o', '--out', help='Output .xtapp path')
    ap.add_argument('--image', help='Optional Licorice app image to derive the device public key')
    args = ap.parse_args()
    out, _ = pack(args.app_dir, args.out, args.image)
    verify_container(out)
    print('Verified container structure successfully.')


if __name__ == '__main__':
    main()
