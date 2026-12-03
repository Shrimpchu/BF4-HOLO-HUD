"""Local Stingray Lua archive writer; no manager CLI."""
from pathlib import Path
import hashlib,struct,zipfile
LUA_TYPE=0xA14E8DFA2CD117E2
ARCHIVE="9ba626afa44a3aa3.patch_0"

def resource_hash(name):
    """Stingray seed-zero MurmurHash64A resource ID."""
    data = name.encode('utf-8')
    mask, mix = (1 << 64) - 1, 0xC6A4A7935BD1E995
    value = len(data) * mix & mask
    end = len(data) // 8 * 8
    for (word,) in struct.iter_unpack('<Q', data[:end]):
        word = word * mix & mask
        word ^= word >> 47
        value = (value ^ (word * mix & mask)) * mix & mask
    if data[end:]:
        value = (value ^ int.from_bytes(data[end:], 'little')) * mix & mask
    value ^= value >> 47
    value = value * mix & mask
    return value ^ (value >> 47)


def write_lua_patch(root, module, source):
    # Single-resource subset of the standard Stingray archive layout, also used
    # by MDL3's gui_assets.py. No MDL code or runtime is included or required.
    payload = struct.pack('<II', len(source), 2) + source
    offset = 192  # aligned 72-byte header + 32-byte type + 80-byte resource
    end = (offset + len(payload) + 15) & ~15
    archive = bytearray(end)
    archive[:72] = struct.pack('<III20sQQ24s', 0xF0000011, 1, 1, b'', end, 0, b'')
    archive[72:104] = struct.pack('<IIQIIII', 0, 0, LUA_TYPE, 1, 0, 16, 16)
    archive[104:184] = struct.pack('<7Q6I', resource_hash(module), LUA_TYPE, offset,
                                  0, 0, 0, 0, len(payload), 0, 0, 16, 16, 0)
    archive[offset:offset + len(payload)] = payload
    data = root / 'data'
    data.mkdir(exist_ok=True)
    patch = data / ARCHIVE
    patch.write_bytes(archive)
    Path(str(patch) + '.gpu_resources').write_bytes(b'')
    Path(str(patch) + '.stream').write_bytes(b'')
    # Round-trip the envelope independently before packaging.
    row = struct.unpack_from('<7Q6I', archive, 104)
    length, kind = struct.unpack_from('<II', archive, row[2])
    assert row[:2] == (resource_hash(module), LUA_TYPE)
    assert row[7] == length + 8 and kind == 2
    assert archive[row[2] + 8:row[2] + 8 + length] == source
    return patch


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pack(root, dest):
    with zipfile.ZipFile(dest, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in sorted(root.rglob('*')):
            if (p.is_file() and '__pycache__' not in p.parts and '.native-build' not in p.parts
                    and p.suffix not in ('.pyc', '.obj', '.lib', '.exp', '.pdb')):
                z.write(p, p.relative_to(root).as_posix())
    with zipfile.ZipFile(dest) as z:
        assert z.testzip() is None


