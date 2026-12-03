from pathlib import Path
import sys,ctypes
from lupa.luajit21 import LuaRuntime
projects = Path(__file__).resolve().parents[1] / 'projects'
root = projects / 'BF4-HoloHUD-HellForge'
bridge=ctypes.CDLL(str(root/'bf4hud_hf.dll'));fixture=ctypes.CDLL(str(Path(sys.argv[1]).resolve()))
fixture.bf4hud_fixture_setup.argtypes=[ctypes.c_void_p]
assert fixture.bf4hud_fixture_setup(ctypes.cast(bridge.hellforge_mod_init,ctypes.c_void_p))==0
l=LuaRuntime(unpack_returned_tuples=True)
reader=l.execute((root/'src/core.lua').read_text(encoding='utf-8')+'\n'+(root/'src/hf_bridge.lua').read_text(encoding='utf-8-sig')+'\nreturn HFBridge.new()')
s=reader.read(reader,0)
if isinstance(s,tuple):s=s[0]
assert s.status==10 and s.avatar==1234 and s.weapon.entity==4321 and s.weapon.network==99
assert s.health==75 and s.health_max==100 and s.weapon.magazine==35 and s.peer=='0000000000000abc'
assert reader.ffi.sizeof('Bf4Snapshot')==376 and reader.ffi.sizeof('Bf4Item')==60
child=reader.network_item(reader,99);assert child.entity==4321 and child.magazine==35
bridge.hellforge_mod_unload.argtypes=[ctypes.c_void_p,ctypes.c_uint32];bridge.hellforge_mod_unload(ctypes.c_void_p(1),0)
assert reader.read(reader,1)[0] is None
fixture.bf4hud_fixture_free()
# Compile both the actual port and the companion on the target LuaJIT language runtime.
order=['weapon_data','engine_data','mode_glyphs','panel_glyphs','core','render','modes','motion','hf_bridge','hf_data','hf_scene','hf_canvas','hf_settings','hf_panel','main']
source='\n'.join((root/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in order)
compile=l.eval('function(s)local fn,why=loadstring(s);assert(fn,why);return true end')
assert compile(source)
assert compile((projects / 'Webbox-FPC-HellForge-BF4-F3/Source/first_person.lua').read_text(encoding='utf-8'))
print('Real DLL / LuaJIT FFI integration passed; both addons compile on LuaJIT')
