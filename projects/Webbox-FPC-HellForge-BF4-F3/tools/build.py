"""Rebuild the local camera compatibility ZIP, without manager CLI."""
from pathlib import Path
import hashlib
import json
from archive import resource_hash, write_lua_patch, pack, sha

ROOT = Path(__file__).resolve().parents[1]
MODULE = 'mods/webbox/first_person_prototype'


def main():
    manifest = json.loads((ROOT / 'hellforge-mod.json').read_text(encoding='utf-8'))
    assert manifest['id'] == 'webbox.first-person-camera'
    assert manifest['gameplay'] is False and manifest['coop'] == 'per-player'
    assert manifest['code']['game'] == '25480438'
    assert resource_hash(MODULE) == 0x60341DC133036882
    source = (ROOT / 'Source/first_person.lua').read_bytes()
    assert source.startswith(('-- HD2-Addon: ' + MODULE).encode())
    patch = write_lua_patch(ROOT, MODULE, source)
    dll = ROOT / 'fpc_names.dll'
    # Exact DLL supplied in the user's reference package, not a rebuilt camera bridge.
    expected = json.loads((ROOT / 'UPSTREAM.json').read_text())['fpc_names_sha256']
    assert sha(dll) == expected
    record = {'version': manifest['version'], 'module': MODULE, 'game_tested': False,
              'default_toggle': 'F3', 'migrate_saved_toggle': 'F6 -> F3',
              'camera_state_api': 1, 'source_sha256': hashlib.sha256(source).hexdigest(),
              'patch_sha256': sha(patch), 'fpc_names_sha256': sha(dll),
              'original_dll_unchanged': True}
    (ROOT / 'BUILD.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
    dest = ROOT.parent / ('Webbox-FPC-HellForge-' + manifest['version'] + '-F3.zip')
    pack(ROOT, dest)
    print(json.dumps({'zip': str(dest), 'sha256': sha(dest)}, ensure_ascii=False))


if __name__ == '__main__':
    main()
