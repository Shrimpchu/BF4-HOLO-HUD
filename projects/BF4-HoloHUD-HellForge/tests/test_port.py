"""HellForge port tests using the shipped source and a strict engine/native bridge fixture."""
from pathlib import Path
import sys,unittest
ROOT=Path(__file__).resolve().parents[1]
from lupa.lua51 import LuaRuntime
ORDER=['weapon_data','engine_data','mode_glyphs','panel_glyphs','core','render','modes','motion','hf_bridge','hf_data','hf_scene','hf_canvas','hf_settings','hf_panel']
def runtime(main=False):
 l=LuaRuntime(unpack_returned_tuples=True)
 l.execute('os.getenv=function() return nil end; BF4_HF_TEST=true')
 code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
 if main:code+='\n'+(ROOT/'src/main.lua').read_text(encoding='utf-8-sig')
 else:code+='\nreturn {data=HFData,modes=Modes,core=Core,render=Render,canvas=HFCanvas,scene=HFScene,settings=HFSettings,panel=HFPanel,weapon_data=WeaponData,engine_data=EngineData}'
 return l,l.execute(code)
FIXTURE=r'''
local wd=K.weapon_data;local ed=K.engine_data
function type_by_id(id)for _,t in ipairs(wd.types)do if t.id==id then return t end end end
T=type_by_id('5f3517bf');assert(T)
pack_type=nil;for _,t in pairs(ed.packs)do if t.roles:find('e',1,true)and t.roles:find('k',1,true)then pack_type=t;break end end
local function role(k)return wd.roles[k].name end
objects={[77]={name=ed.avatar.name,fields={position={x=0,y=0,z=0},du7kbt=4,ei6_t2=3,gz3n3yj={'0000000000000000','0000000000000000'}}},
 [99]={name=T.name,fields={}}}
function setrole(id,k,v)objects[id].fields[role(k)]=v end
setrole(99,'rounds',19);setrole(99,'chamber',false);setrole(99,'magazines',5);setrole(99,'carry',0);setrole(99,'floor',32767)
setrole(99,'owner','abc');setrole(99,'fire_mode',1);setrole(99,'rpm',600);setrole(99,'reload_stage',0)
field_reads=0;invalid_reads=0;native_reads=0;triangles=0;key_down={};native_live=true;world=1;world_time=100;scene_scans=0
local function schema(name)
 local fields={};local typ
 if name==ed.avatar.name then for _,id in pairs(ed.avatar_fields)do fields[#fields+1]={id=id}end
 else
  for _,t in ipairs(wd.types)do if t.name==name then typ=t end end
  for _,t in pairs(ed.packs)do if t.name==name then typ=t end end
  if not typ then return nil end
  for _,r in pairs(wd.roles)do if typ.roles:find(r.letter,1,true)then fields[#fields+1]={id=r.id}end end
 end
 return {fields=fields}
end
local V=setmetatable({to_elements=function(v)return v.x,v.y,v.z end},{__call=function(_,x,y,z)return{x=x,y=y,z=z}end})
E={Application={main_world=function()return world end},
 World={time=function()return world_time end,units=function()scene_scans=scene_scans+1;return{10,20}end,
 create_screen_gui=function()return{}end},
 Unit={alive=function(u)return u==10 or u==20 end,debug_name=function(u)return u==10 and'#ID[4d1c334d294dfa97]'or'core/units/camera'end,
 num_cameras=function(u)return u==20 and 1 or 0 end,camera=function(u)return u==20 and 200 or nil end,
 world_position=function(u)return u==10 and V(0,0,0)or V(0,-3,1)end},
 Camera={world_position=function()return V(0,-3,1)end,world_rotation=function()return{}end,
 world_to_screen=function()return V(500,500,1)end},Quaternion={forward=function()return V(0,1,0)end},
 Vector3=V,Color=function(a,r,g,b)return{a,r,g,b}end,
 Network={game_session=function()return 1 end,peer_id=function()return'abc'end,object_info=schema},
 GameSession={in_session=function()return true end,
 game_object_exists=function(s,id)return objects[id]~=nil end,
 game_object_is_type=function(s,id,name)return objects[id]and objects[id].name==name or false end,
 game_object_field=function(s,id,name)
  field_reads=field_reads+1
  if not objects[id]then invalid_reads=invalid_reads+1;error('stale network object')end
  return objects[id].fields[name]
 end,
 objects_owned_by=function()error('known native identities must not trigger an owner-list scan')end},
 Window={get_main_window=function()return 101 end,
 has_focus=function(window)assert(window==101,'Window.has_focus requires main-window handle');return window_focus~=false end,
 show_cursor=function(window)assert(window==101,'Window.show_cursor requires main-window handle');return false end},
 Keyboard={num_buttons=function()return 5 end,
 button_name=function(i)return({[0]='F4',[1]='cursor up',[2]='cursor down',[3]='cursor left',[4]='cursor right'})[i]end,
 button=function(i)local name=({[0]='f4',[1]='up',[2]='down',[3]='left',[4]='right'})[i];return key_down[name]or false end},
 Gui={resolution=function()return 1920,1080 end,triangle=function(gui,a,b,c,layer,color)
  assert(type(a.x)=='number'and type(color[1])=='number')
  assert(a.y==0 and b.y==0 and c.y==0,'Gui.triangle uses X/Z, not X/Y')
  assert(math.abs((b.x-a.x)*(c.z-a.z)-(c.x-a.x)*(b.z-a.z))>1e-9,'Gui.triangle must have visible screen area')
  triangles=triangles+1
 end}}
local held={entity=1001,network=99,resource=ed.units[T.id],magazine=35}
snapshot={status=10,in_mission=true,avatar=1000,network=77,life=0,health=75,health_max=100,peer='abc',selection=1,held=1001,
 inventory={held},weapon=held}
B={read=function(self,now)native_reads=native_reads+1;if not native_live then return{status=1,in_mission=false}end;return snapshot end,
 network_item=function(self,id)return children and children[id]end}
stingray=E
'''
class PortTests(unittest.TestCase):
 def setUp(self):
  self.lua,self.api=runtime();self.lua.globals().K=self.api;self.lua.execute(FIXTURE)
 def table(self,s):return self.lua.eval(s)
 def data(self):return self.api.data.new(self.lua.globals().E,self.lua.globals().B)
 def sample(self,d,t=0):return d.sample(d,t)[0]
 def test_local_native_identity_binds_without_ammo_guessing(self):
  d=self.data();p=self.sample(d);self.assertEqual(p.weapon.network_id,99);self.assertEqual(p.weapon.entity,1001)
  self.assertEqual(p.weapon.rounds,20);self.assertEqual(p.stims,3)
  reader=self.api.modes.new(self.lua.globals().E)
  detail,status=reader.read(reader,p,0,'25480438','local')
  self.assertEqual(status,'matched');self.assertEqual(detail.extra.value,600);self.assertEqual(detail.fire.value,1)
  view=self.api.core.snapshot(p,detail);self.assertEqual(view.reserve,175)
 def test_native_sdk_capacity_drives_small_magazine_red_rule(self):
  self.lua.execute('snapshot.weapon.magazine=12;setrole(99,"rounds",1)')
  d=self.data();p=self.sample(d);v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
  self.assertEqual(v.rounds,2);self.assertFalse(v.ammo_red)
  self.lua.execute('snapshot.weapon.magazine=11')
  p=self.sample(d,.1);v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0);self.assertTrue(v.ammo_red)
 def test_wrong_peer_and_reused_avatar_fail_closed(self):
  d=self.data();self.sample(d)
  self.lua.execute("snapshot.peer='foreign'");self.assertIsNone(self.sample(d,.1))
  self.lua.execute("snapshot.peer='abc';objects[77].name='other'");self.assertIsNone(self.sample(d,.2))
  self.assertEqual(self.lua.globals().invalid_reads,0)
 def test_unknown_weapon_layout_does_not_read_weapon_fields(self):
  self.lua.execute("objects[99].name='other'")
  p=self.sample(self.data());self.assertIsNone(p.weapon);self.assertEqual(self.lua.globals().invalid_reads,0)
 def test_heat_uses_current_sdk_capacity_and_network_measurement(self):
  self.lua.execute("""
  T=type_by_id('feae4480');objects[99]={name=T.name,fields={}}
  setrole(99,'owner','abc');setrole(99,'heat',99);setrole(99,'magazines',2);setrole(99,'carry',0)
  snapshot.weapon.resource=K.engine_data.units[T.id];snapshot.weapon.heat=150
  """)
  p=self.sample(self.data());v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
  self.assertEqual(v.rounds,66);self.assertEqual(v.reserve,2);self.assertTrue(v.ammo_low);self.assertFalse(v.reload_prompt)
 def test_direct_feed_pack_amount_stays_in_current_ammo_and_reports_rpm(self):
  self.lua.execute("""
  T=type_by_id('6b47e064');objects[99]={name=T.name,fields={}}
  setrole(99,'owner','abc');setrole(99,'carry',0);setrole(99,'floor',32767);setrole(99,'reload_stage',0)
  setrole(99,'rpm',240);setrole(99,'fire_mode',1)
  snapshot.weapon.resource=K.engine_data.units[T.id];snapshot.selection=3
  snapshot.inventory[3]=snapshot.inventory[1];snapshot.inventory[1]=nil
  objects[88]={name=pack_type.name,fields={}};setrole(88,'owner','abc');setrole(88,'carry',0);setrole(88,'remaining',123)
  snapshot.inventory[4]={entity=1002,network=88,resource='pack',deposit=300}
  """)
  d=self.data();p=None
  for i in range(20):p=self.sample(d,i*.1)
  v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,d.backpacks(d));self.assertEqual(v.rounds,123);self.assertIsNone(v.reserve)
  reader=self.api.modes.new(self.lua.globals().E);detail,status=reader.read(reader,p,2,'25480438','local')
  self.assertEqual(status,'matched');self.assertEqual(detail.extra.value,240)
 def test_scene_handles_are_dropped_when_world_time_rewinds(self):
  p=self.sample(self.data());s=self.api.scene.new(self.lua.globals().E);s.update(s,p,0)
  point,status=s.project(s,p,self.table('{h=1080,scale=1}'))
  self.assertIsNotNone(point)
  self.lua.execute('world_time=0');s.update(s,p,.1)
  self.assertEqual(s.world_time,0)
 def test_resolved_avatar_path_and_camera_slots_reject_and_recover_wrong_view(self):
  self.lua.execute('''
   E.Unit.debug_name=function(u)return u==10 and 'content/fac_helldivers/cha_avatar/avatar_helldiver'or 'core/units/camera'end
   E.Unit.num_cameras=function(u)return u==20 and 2 or 0 end
   E.Unit.camera=function(u,slot)return slot==1 and 201 or 202 end
   flip=false
   E.Camera.world_position=function(cam)
    local behind=(cam==201 and not flip)or(cam==202 and flip)
    return E.Vector3(0,behind and 1 or -3,1)
   end''')
  p=self.sample(self.data());s=self.api.scene.new(self.lua.globals().E);s.update(s,p,0)
  self.assertEqual(s.best_avatar,10);self.assertEqual(s.camera,202)
  point,status=s.project(s,p,self.table('{h=1080,scale=1}'));self.assertIsNotNone(point)
  self.lua.execute('flip=true');s.update(s,p,.3);self.assertEqual(s.camera,201)
  self.assertEqual(self.lua.globals().scene_scans,1)
 def test_weapon_camera_closer_than_gameplay_camera_is_not_selected(self):
  self.lua.execute('''
   E.World.units=function()return{10,20,21}end
   E.Unit.alive=function(u)return u==10 or u==20 or u==21 end
   E.Unit.debug_name=function(u)return u==10 and '#ID[4d1c334d294dfa97]'or(u==20 and 'core/units/camera'or 'content/weapon/scope_camera')end
   E.Unit.num_cameras=function(u)return u==10 and 0 or 1 end
   E.Unit.camera=function(u)return u==20 and 200 or 210 end
   E.Camera.world_position=function(cam)return E.Vector3(0,cam==210 and -.1 or -3,1)end''')
  p=self.sample(self.data());s=self.api.scene.new(self.lua.globals().E);s.update(s,p,0)
  self.assertEqual(s.camera,200)
 def test_original_webbox_at_local_head_uses_first_person_layout_without_companion(self):
  self.lua.execute('''
   __webbox_first_person={time=0}
   E.Unit.has_node=function(u,name)return u==10 and name=='head'end
   E.Unit.node=function()return 2 end
   E.Unit.world_position=function(u,node)return E.Vector3(0,0,node==2 and 1.7 or 0)end
   E.Camera.world_position=function()return E.Vector3(0,.12,1.7)end
   E.Camera.world_to_screen=function()error('first person waist is behind camera')end''')
  code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
  mod=self.lua.execute(code+'\n'+(ROOT/'src/main.lua').read_text(encoding='utf-8-sig'))
  mod.on_enable(self.table('{bridge=B}'));mod.on_update(.1);mod.on_render()
  self.assertGreater(self.lua.globals().triangles,0);mod.on_disable()
 def test_verified_held_weapon_survives_transient_inventory_selection(self):
  self.lua.execute('snapshot.selection=0;snapshot.inventory={}')
  p=self.sample(self.data());self.assertEqual(p.weapon.entity,1001);self.assertEqual(p.weapon.slot,'primary')
  self.assertEqual(p.loadout.primary.entity,1001);self.assertTrue(p.loadout.primary.held)
 def test_unclassified_weapon_diagnostic_contains_exact_native_identity(self):
  self.lua.execute("objects[99].name='other'")
  d=self.data();p=self.sample(d);self.assertIsNone(p.weapon)
  why=d.diagnostic(d);self.assertIn('network=99',why);self.assertIn('type/schema pending',why)
 def test_cached_canvas_emits_every_frame_even_without_geometry_updates(self):
  c=self.api.canvas.new(self.lua.globals().E,70);c.begin(c);c.triangle(c,0,0,10,0,0,10,self.table('{255,255,255,255}'));c.finish(c)
  c.emit(c);c.emit(c);self.assertEqual(self.lua.globals().triangles,2)
  c.clear(c);c.emit(c);self.assertEqual(self.lua.globals().triangles,2)
 def test_triangle_coordinates_follow_engine_xz_contract_at_high_resolution(self):
  self.lua.execute('''E.Gui.resolution=function()return 3840,2160 end
   submitted={};E.Gui.triangle=function(gui,a,b,c,layer,ink)submitted={a,b,c,layer}end''')
  c=self.api.canvas.new(self.lua.globals().E,70);c.begin(c)
  c.triangle(c,100,200,150,200,100,250,self.table('{255,255,255,255}'));c.finish(c);c.emit(c)
  q=self.lua.globals().submitted
  self.assertEqual((q[1].x,q[1].y,q[1].z),(200,0,1760))
  self.assertEqual((q[2].x,q[2].y,q[2].z),(300,0,1760))
  self.assertEqual((q[3].x,q[3].y,q[3].z),(200,0,1660));self.assertEqual(q[4],70)
 def test_screen_size_uses_back_buffer_when_gui_resolution_is_unavailable(self):
  self.lua.execute('E.Gui.resolution=nil;E.Application.back_buffer_size=function()return 2560,1440 end')
  c=self.api.canvas.new(self.lua.globals().E,70);screen=c.screen(c)
  self.assertEqual(screen.pixel_h,1440);self.assertEqual(screen.h,1080)
 def test_f4_enumeration_and_window_focus_work_without_button_id(self):
  config=self.table('{scale=1,offset_x=180,offset_y=-110,aim_offset_x=110,aim_offset_y=55,hud_hz=30,data_hz=10}')
  settings=self.api.settings.new(config);p=self.api.panel.new(self.lua.globals().E,settings,config)
  self.lua.execute('window_focus=false;key_down.f4=true');p.update(p,0);self.assertFalse(p.open)
  self.lua.execute('window_focus=true');p.update(p,.1);self.assertTrue(p.open)
  p.draw(p,.1);self.assertGreater(self.lua.globals().triangles,0)
 def test_settings_menu_late_load_retries_and_clamps(self):
  config=self.table('{scale=1,offset_x=180,offset_y=-110,aim_offset_x=110,aim_offset_y=55,hud_hz=30,data_hz=10}')
  s=self.api.settings.new(config);s.update(s,0)
  self.lua.execute('''registered={};values={};ModOptionsMenu={register_option=function(k,v)registered[k]=v;values[k]=v.default;return true end,
    get=function(k)return values[k]end,set=function(k,v)values[k]=v end,on_change=function()return true end}''')
  s.update(s,.1);self.assertEqual(len(list(self.lua.globals().registered.keys())),11)
  self.assertEqual(self.lua.globals().registered['bf4.holo-hud.scan_speed'].type,'slider')
  self.assertEqual(self.lua.globals().registered['bf4.holo-hud.raster_enabled'].type,'toggle')
  s.set(s,'scale',99);self.assertEqual(config.scale,2)
 def test_menu_registration_uses_loaded_settings_as_its_defaults(self):
  config=self.table('{scale=1.5,offset_x=200,offset_y=-100,aim_offset_x=120,aim_offset_y=60,hud_hz=60,data_hz=20}')
  s=self.api.settings.new(config)
  self.lua.execute('''values={};ModOptionsMenu={register_option=function(k,v)values[k]=v.default;return true end,
   get=function(k)return values[k]end}''')
  s.update(s,0);self.assertEqual(config.scale,1.5);self.assertEqual(config.data_hz,20)
 def test_f4_drag_selects_value_and_click_toggles_independently(self):
  lua=self.lua
  lua.execute("""dx,dy,down=0,0,false; E.Mouse={axis_id=function()return 0 end,button_id=function()return 0 end,
   axis=function()return E.Vector3(dx,dy,0)end,button=function()return down end}""")
  cfg=lua.table();s=self.api.settings.new(cfg);p=self.api.panel.new(lua.globals().E,s,cfg)
  lua.execute('key_down.f4=true');p.update(p,0)
  lua.execute('key_down.f4=false;down=true;dx=82.5');p.update(p,.1)
  self.assertEqual(cfg.scale,2)
  lua.execute('dx=-165');p.update(p,.2);self.assertEqual(cfg.scale,.5)
  lua.execute('dx=0;down=false;dy=-217');p.update(p,.3)
  lua.execute('dy=0;down=true');p.update(p,.4);p.update(p,.5)
  self.assertFalse(cfg.scan_enabled);self.assertTrue(cfg.raster_enabled)
  p.draw(p,.6);self.assertGreater(lua.globals().triangles,0)
 def test_ini_roundtrip_includes_false_and_line_count(self):
  self.lua.execute("""os.getenv=function()return 'mock' end;buf=''
   io.open=function(path,mode) return {read=function()return buf end,
   write=function(_,s)buf=s end,close=function()end} end""")
  c=self.lua.table();s=self.api.settings.new(c)
  s.set(s,'raster_enabled',False);s.set(s,'raster_count',13);s.save(s)
  restored=self.lua.table();self.api.settings.new(restored)
  self.assertFalse(restored.raster_enabled);self.assertTrue(restored.scan_enabled)
  self.assertEqual(restored.raster_count,13)
 def test_bsl_camera_state_expires_and_works_on_either_side_of_render_wrapper(self):
  code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
  entry=(ROOT/'src/main.lua').read_text(encoding='utf-8-sig')
  mod=self.lua.execute(code+'\n'+entry);mod.on_enable(self.table('{bridge=B}'))
  self.lua.execute('''__webbox_first_person={bf4_hud={api=1,tick=1,active=true}};anchors={}
   E.Camera.world_to_screen=function()error('first person must use centre, not waist projection')end
   E.Gui.triangle=function(gui,a,b,c,layer,color)triangles=triangles+1 end''')
  mod.on_update(.1);mod.on_render();self.assertGreater(self.lua.globals().triangles,0)
  # A camera can load after the HUD, or wrap before it; the shared state is read lazily.
  self.lua.execute('__webbox_first_person.bf4_hud.tick=2');mod.on_update(.1);mod.on_render()
  before=self.lua.globals().triangles
  mod.on_update(.8);mod.on_render();self.assertEqual(self.lua.globals().triangles,before)
  self.lua.execute('__webbox_first_person.bf4_hud.tick=3');mod.on_update(.1);mod.on_render()
  self.assertGreater(self.lua.globals().triangles,before);mod.on_disable()
 def test_hud_and_data_rates_change_without_restarting(self):
  code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
  mod=self.lua.execute(code+'\n'+(ROOT/'src/main.lua').read_text(encoding='utf-8-sig'))
  mod.on_enable(self.table('{bridge=B}'))
  self.lua.execute('''values={};ModOptionsMenu={register_option=function(k,v)values[k]=v.default;return true end,
   get=function(k)return values[k]end}''')
  mod.on_update(.01);mod.on_render();self.lua.execute("values['bf4.holo-hud.data_hz']=20;values['bf4.holo-hud.hud_hz']=60")
  for _ in range(50):mod.on_update(.01);mod.on_render()
  start=self.lua.globals().native_reads;tri=self.lua.globals().triangles
  for _ in range(100):mod.on_update(.01);mod.on_render()
  self.assertEqual(self.lua.globals().native_reads-start,20)
  self.assertGreater(self.lua.globals().triangles,tri);mod.on_disable()
 def test_f4_fallback_panel_changes_frequency_without_a_menu_dependency(self):
  config=self.table('{scale=1,offset_x=180,offset_y=-110,aim_offset_x=110,aim_offset_y=55,hud_hz=30,data_hz=10}')
  settings=self.api.settings.new(config);p=self.api.panel.new(self.lua.globals().E,settings,config)
  self.lua.execute("key_down.f4=true");p.update(p,0);self.assertTrue(p.open)
  self.lua.execute("key_down.f4=false;key_down.right=true");p.update(p,.1);self.assertAlmostEqual(config.scale,1.05)
  p.draw(p,.1);self.assertGreater(self.lua.globals().triangles,0)
 def test_full_port_renders_from_real_adapters_and_clears_on_mission_end(self):
  # Return the actual entry without installing hooks, then feed its real engine/native adapters.
  code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
  self.lua.execute('BF4_HF_TEST=true')
  mod=self.lua.execute(code+'\n'+(ROOT/'src/main.lua').read_text(encoding='utf-8-sig'))
  mod.on_enable(self.table('{bridge=B}'))
  for _ in range(120):mod.on_update(1/120);mod.on_render()
  self.assertGreater(self.lua.globals().triangles,0);self.assertLessEqual(self.lua.globals().native_reads,11)
  self.assertEqual(self.lua.globals().invalid_reads,0)
  self.lua.execute('native_live=false');mod.on_update(.11);before=self.lua.globals().triangles;mod.on_render()
  self.assertEqual(self.lua.globals().triangles,before);mod.on_disable()
 def test_bingus_wrappers_preserve_game_arguments_and_return_values(self):
  code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8-sig') for n in ORDER)
  self.lua.execute("BF4_HF_TEST=nil;calls={};update=function(dt,x)calls.u={dt,x};return 'update',nil,3 end;render=function(x)calls.r=x;return 'render',4 end;shutdown=function(x)calls.s=x;return 'shutdown' end")
  entry=(ROOT/'src/main.lua').read_text(encoding='utf-8-sig')
  self.lua.execute(code+'\nHFBridge.new=function()return B end\n'+entry)
  result=self.lua.globals().update(.1,'arg');self.assertEqual(result,('update',None,3))
  self.assertEqual(self.lua.globals().render('arg'),('render',4))
  self.assertEqual(self.lua.globals().shutdown('arg'),'shutdown')
  self.assertEqual(self.lua.globals().calls.r,'arg');self.assertEqual(self.lua.globals().calls.s,'arg')
if __name__=='__main__':unittest.main(verbosity=2)
