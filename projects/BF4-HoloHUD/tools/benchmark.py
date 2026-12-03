"""Reproducible Lua mock benchmark; native call counts are not game frame timings."""
from pathlib import Path
import sys,json,argparse
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tests'))
from test_hud import MOCK,LuaRuntime
ORDER=['weapon_data','mode_glyphs','core','render','modes','motion']
def runtime(root,main=False):
 l=LuaRuntime(unpack_returned_tuples=True)
 code='\n'.join((root/'src'/f'{n}.lua').read_text(encoding='utf-8') for n in ORDER)
 code+='\n'+((root/'src/main.lua').read_text(encoding='utf-8') if main else 'return {modes=Modes,data=WeaponData}')
 return l,l.execute(code)
def scan(root):
 l,a=runtime(root);l.execute(MOCK);l.globals().api=a
 l.execute('''
 local t;for _,v in ipairs(api.data.types) do if v.id=='5f3517bf' then t=v end end
 local fields,reverse={},{};for k,v in pairs(api.data.roles) do fields[#fields+1]={id=v.id};reverse[v.name]=k end
 counts={type=0,field=0,exists=0};ids={};for i=1000,1179 do ids[#ids+1]=i end;ids[#ids+1]=99
 local raw={carry=0,owner='abc',rounds=29,chamber=false,fire_mode=1,rpm=600}
 local e={Network={peer_id=function() return 'abc' end,game_session=function() return 1 end,
 object_info=function() return {fields=fields} end},GameSession={in_session=function() return true end,
 objects_owned_by=function() return ids end,game_object_exists=function() counts.exists=counts.exists+1;return true end,
 game_object_is_type=function(_,id,name) counts.type=counts.type+1;return id==99 and name==t.name end,
 game_object_field=function(_,id,key) assert(id==99);counts.field=counts.field+1;return raw[reverse[key]] end}}
 p=player(30);p.loadout={primary={entity=7,held=true,rounds=30}}
 r=api.modes.new(e);collectgarbage('collect');heap_start=collectgarbage('count')
 ''')
 for i in range(1000):
  d,status=l.globals().r.read(l.globals().r,l.globals().p,i*.1,'26251122','ctx')
  if d is not None:break
 assert d is not None
 l.execute("collectgarbage('collect');heap_end=collectgarbage('count')")
 return {'samples_to_match':i+1,'calls':dict(l.globals().counts.items()),'scan_retained_kib':round(l.globals().heap_end-l.globals().heap_start,2),'total_lua_kib':round(l.globals().heap_end,2)}
def running(root):
 l,m=runtime(root,True);l.execute(MOCK)
 l.execute('''
 reads=0;triangles=0;writes=0;builds=0
 HD2Data.player_ammo=function() reads=reads+1;return p end
 HD2Data.build=function() builds=builds+1;return {build='26251122'} end
 canvas.triangle=function() triangles=triangles+1 end;textcanvas.triangle=canvas.triangle
 os.getenv=function() return 'mock' end
 io.open=function() writes=writes+1;return {write=function() end,close=function() end} end
 ''')
 m.on_enable(l.table())
 for _ in range(720):m.on_update(l.table(),1/120)
 m.on_disable()
 return {k:l.globals()[k] for k in ['reads','triangles','writes','builds']}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--baseline',type=Path,required=True);args=p.parse_args()
 result={'scenario':'181 owned objects, Tenderizer last; then 6 seconds at 120 update callbacks/s; mock only',
 'baseline':{'scan':scan(args.baseline),'runtime':running(args.baseline)},'current':{'scan':scan(ROOT),'runtime':running(ROOT)}}
 (ROOT/'PERFORMANCE.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(result,indent=2))
