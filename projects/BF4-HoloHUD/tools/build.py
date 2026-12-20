"""Build using the official MDL 3.6 (3.6.0-dev.1) GUI SDK archive writer; never bundle MDL3."""
from pathlib import Path
import argparse, hashlib, importlib.util, json, struct, zipfile

ROOT=Path(__file__).resolve().parents[1]
ORDER=['weapon_data.lua','mode_glyphs.lua','core.lua','render.lua','modes.lua','motion.lua','main.lua']
MODULE='mods/local/bf4_holo_hud'

def assemble():
    return '-- HD2-Addon: '+MODULE+'\n'+'\n'.join((ROOT/'src'/p).read_text(encoding='utf-8') for p in ORDER)

def build(sdk_path):
    sdk_path=Path(sdk_path)
    spec=importlib.util.spec_from_file_location('official_gui_assets',sdk_path/'gui_assets.py')
    sdk=importlib.util.module_from_spec(spec);spec.loader.exec_module(sdk)
    source=assemble().encode('utf-8')
    archive,gpu=sdk.make_archive([(sdk.LUA_TYPE,sdk.resource_hash(MODULE),struct.pack('<II',len(source),2)+source,b'')])
    dest=ROOT/'Addon';dest.mkdir(exist_ok=True)
    patch=dest/'9ba626afa44a3aa3.patch_0'
    patch.write_bytes(archive);Path(str(patch)+'.gpu_resources').write_bytes(gpu);Path(str(patch)+'.stream').write_bytes(b'')
    # Independently inspect the resource envelope and verify its exact source.
    n=struct.unpack_from('<I',archive,8)[0]
    assert n==1
    row=struct.unpack_from('<7Q6I',archive,104)
    offset=row[2]
    length,kind=struct.unpack_from('<II',archive,offset)
    assert kind==2 and archive[offset+8:offset+8+length]==source
    record={'version':'release1.1','module':MODULE,'target_mdl':'3.6.0-dev.1','target_hub':'0.7.5','data_backend':'HD2Data',
        'gui_api':1,'default_hud_hz':30,'hud_hz_range':[10,120],'default_data_hz':10,'data_hz_range':[1,60],'diagnostics_default':False,'mode_cycle_seconds':3,'mode_fade_seconds_each_side':0.25,'alerts':{'health_red_below':50,'ammo_flash_below':0.33,'ammo_red_at_or_below':0.10,'ammo_red_rounds_at_or_below':2,'two_round_rule_capacity_range':[2,11],'single_round_capacity_red_only_at':0,'blink_hz':1,'fade':'cosine','heat_flash_at':0.66,'heat_red_at':0.90,'heat_reload_prompt':False},
        'anchor':{'kind':'player-root-plus-world-z','z':0.8,'screen_offset':[180,-110],'projection_origin':'bottom-left','screen_fallback':'screen centre plus configured aim offsets','aim_anchor':'hub-reticle','aim_offset':[110,55],'aim_keep_on_screen':True},'network_profile_game_build':'27243501','network_profile_compatible_builds':['26251122','26568081','dump20261208','27243501'],'runtime_schema_validated':True,'game_tested':False,'pov_compatibility':{'companion':'Helldiver POV 1.1.3-bf4.1','toggle_key':'F3','first_person_anchor':'screen-centre plus aim offsets','third_person_anchor':'player waist'},
        'perspective':{'near_side':'right','depth':0.15,'vertical_sides':True},
        'mode_font':{'source':'MJNgai PRC W5 (local game font patch)','weight':500,'rendering':'projected triangle mesh',
                     'mesh_sha256':hashlib.sha256((ROOT/'src/mode_glyphs.lua').read_bytes()).hexdigest()},
        'source_sha256':hashlib.sha256(source).hexdigest(),'patch_sha256':hashlib.sha256(archive).hexdigest(),
        'sdk_sha256':hashlib.sha256((sdk_path/'MDL3_GUI_API_zh.md').read_bytes()).hexdigest()}
    record['anchor'].update(position_source='latest cached Hub player pose', temporary_hold_seconds=.18, recovery_seconds=.12)
    record['crt']={'boot_seconds':.96,'scan_period_seconds':2.25,'persistent_scan':True,'scan_style':'glyph-local-dimming','default_raster_count':21,'raster_count_range':[1,40],'scan_speed_range':[0.25,4],'independent_toggles':True}
    (ROOT/'BUILD.json').write_text(json.dumps(record,indent=2)+'\n',encoding='utf-8')
    zpath=ROOT.parent/'BF4-HoloHUD-release1.1-mdl3.6.zip'
    with zipfile.ZipFile(zpath,'w',zipfile.ZIP_DEFLATED) as z:
        for p in sorted(ROOT.rglob('*')):
            if p.is_file() and '__pycache__' not in p.parts and p.suffix!='.pyc': z.write(p,p.relative_to(ROOT).as_posix())
    print(json.dumps({'zip':str(zpath),'patch_bytes':len(archive),'source_bytes':len(source)},ensure_ascii=False))

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--sdk',required=True)
    build(parser.parse_args().sdk)
