"""Native MDL-context execution of the real POV source, including actual render callback cleanup."""
from pathlib import Path
import sys
from lupa.lua51 import LuaRuntime
r=Path(__file__).resolve().parents[2];lua=LuaRuntime(unpack_returned_tuples=True)
lua.globals().MOCK_SOURCE=(r/'Source/test/mock_engine.lua').read_text(encoding='utf-8')
lua.execute('''
M=assert(loadstring(MOCK_SOURCE))();M.build_scene();stingray=M.stingray
os.getenv=function() return 'mock' end
captured_logs={}
io.open=function(path,mode)
 if mode=='a' then return {write=function(self,...) captured_logs[#captured_logs+1]=table.concat({...}) end,close=function() end} end
 return nil end
HPOV_TEST=true
bindings={};key_pressed=nil
ModBindingsMenu={register_binding=function(id,label,slot,spec) bindings[id]=spec.default;return true end,
 is_down=function(id) return key_pressed==id end}
game_renders=0
render=function() game_renders=game_renders+1 end
original_render=render
ctx={api=1,mdl3=true,settings={}}
''')
mod=lua.execute((r/'Source/helldiver_pov.lua').read_text(encoding='utf-8'),lua.globals().ctx)
assert mod.on_update and mod.on_disable
mod.on_enable(lua.globals().ctx)
def frames(n):
 for _ in range(n):
  lua.execute('M.place(M.me.nodes[1].x,M.me.nodes[1].y)')
  mod.on_update(lua.globals().ctx,1/60);lua.globals().render()
checks=[]
def check(v,label):
 
 if not v: print(''.join(lua.globals().captured_logs.values())[-3000:])
 assert v,label
 checks.append(label)
frames(360)
check(lua.globals().bindings['helldiver_pov.key_toggle_f3']=='f3','Native MDL registers fresh F3 binding')
check(lua.globals().bindings['helldiver_pov.key_toggle'] is None,'Old F6 binding is not registered')
check(lua.globals().stingray.HelldiverPOVHUD.active is True,'Native MDL context drives the actual first-person camera')
check(lua.globals().game_renders==360,'Native render hook preserves the original game render')
lua.globals().key_pressed='helldiver_pov.key_toggle_f3';frames(1);lua.globals().key_pressed=None;frames(40)
check(lua.globals().stingray.HelldiverPOVHUD.active is False,'F3 releases first-person camera/bridge')
lua.globals().key_pressed='helldiver_pov.key_toggle_f3';frames(1);lua.globals().key_pressed=None;frames(40)
check(lua.globals().stingray.HelldiverPOVHUD.active is True,'F3 re-enables first-person camera')
mod.on_disable(lua.globals().ctx)
check(lua.eval('render==original_render'),'Disable restores original game render')
check(lua.globals().HelldiverPOVHUD is None,'Disable removes public bridge')
# A later mod wrapping our render still works when POV is disabled.
mod.on_enable(lua.globals().ctx);frames(20)
lua.execute('later_previous=render;later_count=0;render=function(...) later_count=later_count+1;return later_previous(...) end')
mod.on_disable(lua.globals().ctx)
before=lua.globals().game_renders;lua.globals().render()
check(lua.globals().later_count==1 and lua.globals().game_renders==before+1,'Later render wrappers remain functional after disable')
# Engine remains safe throughout live mock render transitions.
check(len(lua.globals().M.crashes)==0,'No invalid mock-engine accesses')
# Load the actual BF4 addon in a separate simulated MDL engine view.
# It must consume the public alias when the per-addon stingray tables differ.
mod.on_enable(lua.globals().ctx);frames(40)
sys.path.insert(0,str((r.parent/'BF4-HoloHUD/tests').resolve()))
from test_hud import MOCK
hud_root=r.parent/'BF4-HoloHUD'
code='\n'.join((hud_root/'src'/name).read_text(encoding='utf-8') for name in ['weapon_data.lua','mode_glyphs.lua','core.lua','render.lua','modes.lua','motion.lua','main.lua'])
hud=lua.execute(code);lua.execute(MOCK)
lua.execute("saved_projection=stingray.Camera.world_to_screen;stingray.Camera.world_to_screen=function() error('must bypass waist') end")
hud.on_enable(lua.table());hud.on_update(lua.table(),.016)
check(len(lua.globals().ops)>0,'Actual POV bridge makes the actual HUD render with a separate engine proxy')
mod.on_disable(lua.globals().ctx)
lua.execute('stingray.Camera.world_to_screen=saved_projection')
hud.on_update(lua.table(),.04)
check(abs(lua.globals().ops[1][1]-680)<1e-6,'Actual POV disable returns the actual HUD to the waist anchor')
hud.on_disable()
(r/'MDL57-TEST-RESULTS.txt').write_text('\n'.join('PASS '+c for c in checks)+'\n',encoding='utf-8')
print(len(checks),'native MDL checks passed')

