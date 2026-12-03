"""Build the Helldiver POV mod-manager zip: python3 tools/build.py <project dir>"""
import hashlib, json, struct, sys, uuid, zipfile
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
RESOURCE = 'mods/helldiver_pov/first_person'
PATCH = '9ba626afa44a3aa3.patch_0'
LUA_TYPE = 0xA14E8DFA2CD117E2
VERSION = '1.1.3-bf4.1'


def murmur64(data):
    mask = (1 << 64) - 1; m = 0xc6a4a7935bd1e995; h = (len(data) * m) & mask; end = len(data) // 8 * 8
    for o in range(0, end, 8):
        k = int.from_bytes(data[o:o + 8], 'little'); k = k * m & mask; k ^= k >> 47; k = k * m & mask; h = ((h ^ k) * m) & mask
    if end < len(data):
        h ^= int.from_bytes(data[end:], 'little'); h = h * m & mask
    h ^= h >> 47; h = h * m & mask
    return h ^ (h >> 47)


def archive(source):
    marker = ('-- HD2-Addon: ' + RESOURCE + '\n').encode()
    assert source.startswith(marker)
    source.decode('utf-8'); assert b'\0' not in source and b'\r' not in source
    payload = struct.pack('<II', len(source), 2) + source
    offset = 192
    length = (offset + len(payload) + 15) // 16 * 16
    d = struct.pack('<III20sQQ24s', 0xf0000011, 1, 1, b'', length, 0, b'')
    d += struct.pack('<IIQIIII', 0, 0, LUA_TYPE, 1, 0, 16, 16)
    d += struct.pack('<7Q6I', murmur64(RESOURCE.encode()), LUA_TYPE, offset, 0, 0, 0, 0, len(payload), 0, 0, 16, 16, 0)
    d += b'\0' * (offset - len(d)) + payload
    d += b'\0' * (length - len(d))
    # read it back the way the loaders do
    ident, typ, start = struct.unpack_from('<QQQ', d, 104)
    size = struct.unpack_from('<I', d, 160)[0]
    n, ver = struct.unpack_from('<II', d, start)
    assert struct.unpack_from('<III', d) == (0xf0000011, 1, 1) and struct.unpack_from('<Q', d, 32)[0] == len(d)
    assert ident == murmur64(RESOURCE.encode()) and typ == LUA_TYPE and size == n + 8 and ver == 2
    assert d[start + 8:start + 8 + n] == source
    return d


src = (ROOT / 'Source/helldiver_pov.lua').read_bytes().replace(b'\r\n', b'\n')
assert ("local VERSION = '%s'" % VERSION).encode() in src
for bad in [b'ffi.', b'ffi[', b'ReadProcessMemory', b'WriteProcessMemory', b'VirtualProtect', b'require']:
    assert bad not in src, bad
data = archive(src)
name = 'Helldiver POV 1.1.3 — BF4 HUD / F3'
desc = 'Local Helldiver POV 1.1.3-bf4.1: MDL3 dev.57 lifecycle, F3 perspective toggle, BF4 Holo HUD companion state. Replace the original POV.'

manifest = {'Version': 1, 'Guid': str(uuid.uuid5(uuid.NAMESPACE_URL, 'helldiver_pov/first_person')), 'Name': name,
            'Description': desc, 'Options': [{'Name': name, 'Description': desc, 'Include': ['Addon']}]}
files = {
    'manifest.json': (json.dumps(manifest, indent=2) + '\n').encode(),
    'README.txt': (ROOT / 'README.txt').read_bytes(),
    'Addon/' + PATCH: data, 'Addon/' + PATCH + '.stream': b'', 'Addon/' + PATCH + '.gpu_resources': b'',
    'Source/helldiver_pov.lua': src,
    'Source/test/mock_engine.lua': (ROOT / 'Source/test/mock_engine.lua').read_bytes(),
    'Source/test/run_tests.lua': (ROOT / 'Source/test/run_tests.lua').read_bytes(),
    'SOURCE-CHANGES.patch': (ROOT / 'SOURCE-CHANGES.patch').read_bytes(),
    'TEST-RESULTS.txt': (ROOT / 'TEST-RESULTS.txt').read_bytes(),
    'MDL57-TEST-RESULTS.txt': (ROOT / 'MDL57-TEST-RESULTS.txt').read_bytes(),
    'Source/test/test_native_mdl.py': (ROOT / 'Source/test/test_native_mdl.py').read_bytes(),
    'Source/tools/build.py': (ROOT / 'Source/tools/build.py').read_bytes(),
}
out = ROOT.parent / ('Helldiver-POV-%s-F3.zip' % VERSION)
out.parent.mkdir(exist_ok=True)
(ROOT/'manifest.json').write_bytes(files['manifest.json'])
for suffix in ['', '.stream', '.gpu_resources']:
    (ROOT/'Addon'/(PATCH+suffix)).write_bytes(files['Addon/'+PATCH+suffix])
with zipfile.ZipFile(out, 'w') as z:
    for n, b in sorted(files.items()):
        i = zipfile.ZipInfo(n, (2026, 10, 25, 0, 0, 0)); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o100644 << 16
        z.writestr(i, b)
with zipfile.ZipFile(out) as z:
    assert z.testzip() is None
    for n, b in files.items(): assert z.read(n) == b
print(out, out.stat().st_size, hashlib.sha256(out.read_bytes()).hexdigest())
