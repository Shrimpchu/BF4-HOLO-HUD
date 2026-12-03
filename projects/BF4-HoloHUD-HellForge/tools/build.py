"""Build the HUD Lua patch and ZIP. Standard-library only; no manager CLI."""
from pathlib import Path
import hashlib
import json
import struct
import zipfile

ROOT = Path(__file__).resolve().parents[1]
ORDER = ['weapon_data', 'engine_data', 'mode_glyphs', 'panel_glyphs', 'core',
         'render', 'modes', 'motion', 'hf_bridge', 'hf_data', 'hf_scene',
         'hf_canvas', 'hf_settings', 'hf_panel', 'main']
MODULE = 'mods/local/bf4_holo_hud_hellforge'
LUA_TYPE = 0xA14E8DFA2CD117E2
ARCHIVE = '9ba626afa44a3aa3.patch_0'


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


def main():
    manifest = json.loads((ROOT / 'hellforge-mod.json').read_text(encoding='utf-8'))
    assert manifest['gameplay'] is False and manifest['coop'] == 'per-player'
    assert manifest['code']['game'] == '25480438' and manifest['code']['sdk'] == 16
    dll = ROOT / manifest['code']['dll']
    pe = dll.read_bytes()
    pe_at = struct.unpack_from('<I', pe, 0x3c)[0]
    assert pe[:2] == b'MZ' and pe[pe_at:pe_at + 4] == b'PE\0\0'
    assert struct.unpack_from('<H', pe, pe_at + 4)[0] == 0x8664
    source = ('-- HD2-Addon: ' + MODULE + '\n' + '\n'.join(
        (ROOT / 'src' / (n + '.lua')).read_text(encoding='utf-8-sig')
        for n in ORDER)).encode('utf-8')
    patch = write_lua_patch(ROOT, MODULE, source)
    record = {
        'version': manifest['version'], 'module': MODULE,
        'game': '25480438', 'sdk': 16, 'loader': 'Bingus Shared Loader',
        'data_backend': 'read-only SDK identity/settings + typed GameSession fields',
        'mdl_required': False, 'data_hub_required': False,
        'gameplay': False, 'coop': 'per-player', 'game_tested': False,
        'default_hud_hz': 30, 'default_data_hz': 10,
        'crt': {'boot_seconds': .96, 'scan_period_seconds': 2.25, 'persistent_scan': True, 'scan_style': 'glyph-local-dimming', 'default_raster_count': 21, 'raster_count_range': [1,40], 'scan_speed_range': [0.25,4], 'independent_toggles': True},
        'source_sha256': hashlib.sha256(source).hexdigest(),
        'patch_sha256': sha(patch), 'dll_sha256': sha(dll),
        'network_profile': json.loads((ROOT / 'NETWORK-PROFILE.json').read_text()),
        'limitations': [
            'Offline fixtures do not validate live camera alignment or frame time.',
            'SDK resource capacities include live edits; attachment-derived instance capacities are unverified.',
            'Backpack maximum uses marked vanilla observation if SDK Deposit mapping is absent.'
        ]
    }
    (ROOT / 'BUILD.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
    dest = ROOT.parent / ('BF4-HoloHUD-HellForge-' + manifest['version'] + '.zip')
    pack(ROOT, dest)
    print(json.dumps({'zip': str(dest), 'source_bytes': len(source),
                      'patch_bytes': patch.stat().st_size, 'sha256': sha(dest)}, ensure_ascii=False))


if __name__ == '__main__':
    main()
