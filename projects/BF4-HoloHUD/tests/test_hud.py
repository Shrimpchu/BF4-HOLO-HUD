"""Lua 5.1 behavioural and public-API mock tests. Not an in-game certification."""
from pathlib import Path
import json, sys, unittest
ROOT=Path(__file__).resolve().parents[1]
from lupa.lua51 import LuaRuntime

def runtime(main=False):
    lua=LuaRuntime(unpack_returned_tuples=True)
    names=['weapon_data','mode_glyphs','core','render','modes','motion']
    code='\n'.join((ROOT/'src'/f'{n}.lua').read_text(encoding='utf-8') for n in names)
    if main: code+='\n'+(ROOT/'src/main.lua').read_text(encoding='utf-8')
    else: code+='\nreturn {core=Core,render=Render,modes=Modes,motion=Motion,projection=Projection,data=WeaponData,glyphs=ModeGlyphs,pov_tracker=Core.pov_tracker}'
    return lua,lua.execute(code)

MOCK='''
os.getenv=function() return nil end -- tests never write into the game's settings directory
ops={}; texts={}; mode_ops={}; text_calls=0; destroyed=0; clears=0
screen={w=1920,h=1080,pixel_w=1920,pixel_h=1080,scale=1}
canvas={}
function canvas:begin() ops={} end
function canvas:triangle(a,b,c,d,e,f,color)
  assert(type(a)=='number' and a==a and type(color)=='table')
  ops[#ops+1]={a,b,c,d,e,f,color[1],color[2],color[3],color[4]}
end
function canvas:finish() end
function canvas:text() text_calls=text_calls+1;error('No text allowed') end
function canvas:screen() return screen end
function canvas:clear() ops={};clears=clears+1 end
function canvas:destroy() ops={};destroyed=destroyed+1 end
textcanvas={}
function textcanvas:begin() texts={};mode_ops={} end
function textcanvas:finish() end
function textcanvas:measure(s,size)
 local n=0;for ch in s:gmatch('[%z\\1-\\127\\194-\\244][\\128-\\191]*') do n=n+(#ch>1 and 1 or .6) end
 return n*size
end
function textcanvas:text() error('Mode text must use projected geometry') end
function textcanvas:triangle(a,b,c,d,e,f,color) mode_ops[#mode_ops+1]={a,b,c,d,e,f,color[1],color[2],color[3],color[4]} end
function textcanvas:clear() texts={};mode_ops={} end
function textcanvas:destroy() texts={};mode_ops={};destroyed=destroyed+1 end
reload_ops={}
reloadcanvas={}
function reloadcanvas:begin() reload_ops={} end
function reloadcanvas:finish() end
function reloadcanvas:triangle(a,b,c,d,e,f,color) reload_ops[#reload_ops+1]={a,b,c,d,e,f,color[1],color[2],color[3],color[4]} end
function reloadcanvas:clear() reload_ops={} end
function reloadcanvas:destroy() reload_ops={};destroyed=destroyed+1 end
MDL3={version='3.6.0-dev.1',gui={api=1,canvas=function(opts) return opts.layer==95 and reloadcanvas or (opts.layer==90 and textcanvas or canvas) end}}
stingray={
 Application={main_world=function() return 1 end},
 World={units_by_resource=function() return {88} end},
 Unit={camera=function() return 22 end,world_position=function() return {x=0,y=-3,z=1} end},
 Vector3=setmetatable({to_elements=function(v) return v.x,v.y,v.z end},
   {__call=function(_,x,y,z) return {x=x,y=y,z=z} end}),
 Camera={world_to_screen=function(cam,v) return {x=500+v.x*10,y=500-v.z*10,z=1} end}}

function player(rounds,mags,weapon)
 return {entity=3,peer='abc',alive=true,life='alive',health=54,health_max=100,grenades=4,stims=4,
 position={x=0,y=0,z=0},weapon={entity=weapon or 7,slot='primary',ammo_type='magazine',rounds=rounds or 28,capacity=30,mags=mags or 6}}
end
p=player(); ready=true; epoch=1
HD2Data={version='0.7.5',ready=function() return ready end,mission=function() return {in_mission=true,epoch=epoch} end,
 player_ammo=function() return p end,build=function() return {build='26568081'} end,aim=function() return {camera={x=0,y=-3,z=1}} end}
'''

class HudTests(unittest.TestCase):
    def setUp(self): self.lua,self.api=runtime();self.lua.execute(MOCK)
    def table(self,code): return self.lua.eval(code)
    def test_exact_three_second_alternation(self):
        s=self.api.core.mode_clock();fire=self.table("{kind='fire',value=1}");extra=self.table("{kind='rpm',value=750}")
        for t,expected in [(0,'fire'),(2.999,'fire'),(3,'rpm'),(5.999,'rpm'),(6,'fire'),(1005,'rpm')]:
            self.assertEqual(s.update(s,'w',t,fire,extra).kind,expected)
    def test_change_shows_changed_group_and_restarts(self):
        s=self.api.core.mode_clock();f=self.table("{kind='fire',value=1}");e=self.table("{kind='ammo',value=1}")
        s.update(s,'w',0,f,e);e.value=2
        self.assertEqual(s.update(s,'w',3,f,e).kind,'ammo')
        self.assertEqual(s.update(s,'w',5.999,f,e).kind,'ammo')
        self.assertEqual(s.update(s,'w',6,f,e).kind,'fire')
        self.assertEqual(s.update(s,'other',9,f,e).kind,'fire')
    def test_single_programmed_mode_does_not_alternate(self):
        s=self.api.core.mode_clock();e=self.table("{kind='ammo',value=2}")
        for t in [0,5,10,100]: self.assertEqual(s.update(s,'rl77',t,None,e).value,2)
    def test_backpack_count_is_not_added_twice(self):
        p=self.table("player(10,10)");p.weapon.backpack_fed=True;p.weapon.mags_backpack=8
        p.backpack=self.table('{entity=55,count=8,max=10}')
        v=self.api.core.snapshot(p,None);self.assertEqual(v.reserve,8);self.assertEqual(v.rounds,10)
        p.weapon.mags_backpack=None
        self.assertIsNone(self.api.core.snapshot(p,None).reserve)
    def test_reserve_rounds_from_capacity_and_magazines(self):
        p=self.table('player(28,6)');v=self.api.core.snapshot(p,None)
        self.assertEqual(v.reserve,180);self.assertTrue(v.magazines)
    def test_unknown_and_zero_are_distinct(self):
        p=self.table('player()');p.stims=0;p.weapon.mags=None
        v=self.api.core.snapshot(p,None);self.assertEqual(v.stims,0);self.assertIsNone(v.reserve)
    def test_heat_is_not_ammo(self):
        p=self.table('player()');p.weapon.ammo_type='heat';p.weapon.heat=self.table('{frac=.37,sinks=2}')
        v=self.api.core.snapshot(p,None);self.assertTrue(v.heat);self.assertEqual(v.rounds,37);self.assertEqual(v.reserve,2)
    def test_fixed_geometry_and_no_text(self):
        counts=[]
        for n,mode in [(0,'nil'),(28,"{kind='fire',value=1}"),(999,"{kind='rpm',value=1150}"),(10,"{kind='ammo',value=2}")]:
            v=self.api.core.snapshot(self.table(f'player({n},194)'),None);v.mode=self.table(mode)
            self.api.render.draw(self.lua.globals().canvas,v,self.table('{x=30,y=50,angle=.02}'),1,.9)
            counts.append(len(self.lua.globals().ops))
        self.assertEqual(len(set(counts)),1);self.assertLess(counts[0],2000);self.assertEqual(self.lua.globals().text_calls,0)
    def test_motion_is_framerate_independent(self):
        results=[]
        for hz in [30,60,144]:
            m=self.api.motion.new();settings=self.table('{scale=1,sway=0,offset_x=0,offset_y=0}')
            m.update(m,self.table('{x=100,y=100}'),None,False,None,'p',0,self.lua.globals().screen,settings)
            for _ in range(hz): m.update(m,self.table('{x=200,y=100}'),None,False,None,'p',1/hz,self.lua.globals().screen,settings)
            results.append(m.x)
        self.assertLess(max(results)-min(results),.001)
    def test_mode_text_names_and_perspective(self):
        v=self.api.core.snapshot(self.table('player()'),None);v.mode=self.table("{kind='fire',value=1}")
        self.api.render.draw_mode(self.lua.globals().textcanvas,v,self.table('{x=0,y=0,depth=.24}'),1,1)
        self.assertEqual(self.api.render.mode_label(v.mode),'全自动')
        self.assertEqual(len(self.lua.globals().texts),0)
        triangles=list(self.lua.globals().mode_ops.values())
        self.assertTrue(any(t[10]>0 for t in triangles))
        # Exact vertex projection, rather than unwarped character placement.
        first=self.api.glyphs.glyphs['全'].triangles[1]
        expected=self.api.render.project(146-39/2+first[1]*13,44-13/2+first[2]*13,self.table('{x=0,y=0,depth=.24}'),1)
        self.assertAlmostEqual(triangles[0][1],expected[0],places=6)
        self.assertAlmostEqual(triangles[0][2],expected[1],places=6)
        self.assertEqual(self.api.render.mode_label(self.table("{kind='ammo',value=2,label='集束炸弹'}")),'集束炸弹')
    def test_all_mode_meshes_fit_fixed_primitive_budget(self):
        for expr in ["nil","{kind='fire',value=1}","{kind='fire',value=2}","{kind='fire',value=3}",
                     "{kind='ammo',label='高爆反坦'}","{kind='ammo',label='高射'}","{kind='ammo',label='集束炸弹'}",
                     "{kind='rpm',value=8888}","{kind='rpm',value=1150}"]:
            v=self.table('{mode='+expr+'}')
            self.api.render.draw_mode(self.lua.globals().textcanvas,v,self.table('{x=0,y=0}'),1,1)
            self.assertLessEqual(len(self.lua.globals().mode_ops),self.api.glyphs.budget)
            self.assertLess(len(self.lua.globals().mode_ops),4000)
    def test_right_edge_is_nearer_than_left(self):
        v=self.api.core.snapshot(self.table('player()'),None)
        self.api.render.draw(self.lua.globals().canvas,v,self.table('{x=0,y=0,depth=.24}'),1,1)
        a=self.lua.globals().ops[1];b=self.lua.globals().ops[2]
        left_height=a[6]-a[2];right_height=b[4]-b[2]
        self.assertLess(left_height,right_height)
        self.assertAlmostEqual(a[1],a[5])
        self.assertAlmostEqual(b[1],b[3])
    def test_both_sides_stay_vertical_during_all_sway_depths(self):
        v=self.api.core.snapshot(self.table('player()'),None)
        for depth in [.08,.15,.24,.32,.5]:
            pose=self.lua.table_from({'x':73,'y':81,'depth':depth,'angle':.5,'skew':.3})
            self.api.render.draw(self.lua.globals().canvas,v,pose,1.5,1)
            a,b=self.lua.globals().ops[1],self.lua.globals().ops[2]
            self.assertAlmostEqual(a[1],a[5],places=9)
            self.assertAlmostEqual(b[1],b[3],places=9)
            self.assertLess(a[6]-a[2],b[4]-b[2])
    def test_version_guard(self):
        self.assertFalse(self.api.core.version_ok('0.3.0',6000));self.assertTrue(self.api.core.version_ok('0.6.0',6000))
    def test_future_build_matches_when_object_info_valid(self):
        r=self.network('7bfb2e06')
        d,status=r.read(r,self.lua.globals().p,0,'future-99999999','p')
        self.assertEqual(status,'matched')
        self.assertEqual(d.fire.value,1)
    def test_future_build_never_reads_when_object_info_mismatches(self):
        self.lua.globals().api=self.api
        r=self.lua.execute('''
        type_calls=0; field_calls=0
        local e={Network={game_session=function() return 12 end,peer_id=function() return 'abc' end,
          object_info=function() return {fields={}} end},GameSession={
          in_session=function() return true end,objects_owned_by=function() return {99} end,
          game_object_exists=function() return true end,
          game_object_is_type=function() type_calls=type_calls+1;return false end,
          game_object_field=function() field_calls=field_calls+1;return nil end}}
        return api.modes.new(e)
        ''')
        p=self.table('player()')
        out,reason=r.read(r,p,0,'future-99999999','x')
        self.assertIsNone(out);self.assertEqual(reason,'classifying-generic')
        out,reason=r.read(r,p,1,'future-99999999','x')
        self.assertIsNone(out);self.assertEqual(reason,'unmatched-weapon')
        self.assertEqual(self.lua.globals().type_calls,0)
        self.assertEqual(self.lua.globals().field_calls,0)
    def network(self,hash):
        self.lua.globals().api=self.api
        self.lua.globals().wanted=hash
        return self.lua.execute('''
        local t
        for _,v in ipairs(api.data.types) do if v.id==wanted then t=v end end
        assert(t);api.data.types={t}
        raw={carry=0,owner='abc',floor=32767,rounds=9,slot0=9,chamber=false,fire_mode=1,options=80,rpm=600}
        ids={99};read_ids={};typed={};unsafe_reads=0
        local fields={};local reverse={}
        for k,r in pairs(api.data.roles) do fields[#fields+1]={id=r.id};reverse[r.name]=k end
        local e={Network={game_session=function() return 12 end,peer_id=function() return 'abc' end,
          object_info=function() return {fields=fields} end},GameSession={
          in_session=function(s) assert(s==12);return true end,objects_owned_by=function() return ids end,
          game_object_exists=function(s,id) return not (gone and gone[id]) end,
          game_object_is_type=function(s,id,n)
            local ok=n==t.name and not (junk and junk[id]) and not linking;typed[id]=ok;return ok
          end,
          game_object_field=function(s,id,name) read_ids[id]=true
            if not typed[id] or (gone and gone[id]) or (junk and junk[id]) then
              unsafe_reads=unsafe_reads+1;error('native field on unverified object')
            end
            return raw[reverse[name]] end}}
        p=player(10,8);p.weapon.slot=t.slot==3 and 'support' or (t.slot==2 and 'secondary' or 'primary')
        p.loadout={[p.weapon.slot]={entity=7,rounds=10,capacity=35,held=true}}
        network_engine=e;return api.modes.new(e)
        ''')
    def test_railgun_safe_unsafe_modes_have_visible_projected_glyphs(self):
        r=self.network('26acc614')
        for fm,label in [(5,'安全'),(6,'不安全'),(5,'安全')]:
            self.lua.execute('raw.fire_mode='+str(fm))
            d,status=r.read(r,self.lua.globals().p,fm*.1,'26568081','p')
            self.assertEqual(status,'matched');self.assertEqual(d.fire.value,fm)
            self.assertEqual(self.api.render.mode_label(d.fire),label)
            v=self.api.core.snapshot(self.lua.globals().p,d);v.mode=d.fire
            self.api.render.draw_mode(self.lua.globals().textcanvas,v,self.table('{x=0,y=0,depth=.15}'),1,1)
            self.assertTrue(any(t[10]>0 for t in self.lua.globals().mode_ops.values()))
            self.assertEqual(self.lua.globals().unsafe_reads,0)
    def belt_network(self):
        r=self.network('6b47e064')
        self.lua.execute("""
        raw.rounds=nil;raw.slot0=nil;raw.slot1=nil;raw.rpm=160
        p.weapon.rounds=nil;p.weapon.ammo_type=nil;p.weapon.category=3;p.weapon.capacity=nil
        p.weapons={support=p.weapon.entity};p.loadout.support.rounds=nil
        """)
        return r
    def test_direct_backpack_belt_weapon_reports_rate_on_first_sample(self):
        r=self.belt_network()
        for now,rpm,expected in [(0,160,160),(.1,240,240),(.2,320,320),(.3,275,275),(.4,144,160)]:
            self.lua.execute('raw.rpm='+str(rpm))
            d,status=r.read(r,self.lua.globals().p,now,'26568081','p')
            self.assertEqual(status,'matched');self.assertEqual(d.extra.kind,'rpm');self.assertEqual(d.extra.value,expected)
            self.assertEqual(self.lua.globals().unsafe_reads,0)
    def test_direct_backpack_mode_binding_requires_confirmed_held_inventory(self):
        r=self.belt_network();self.lua.execute('p.loadout.support.held=false')
        d,status=r.read(r,self.lua.globals().p,0,'26568081','p');self.assertIsNone(d)
    def test_direct_backpack_mode_binding_refuses_ambiguity_and_foreign_owner(self):
        r=self.belt_network();self.lua.execute('ids={99,100}')
        d,status=r.read(r,self.lua.globals().p,0,'26568081','p')
        self.assertIsNone(d);self.assertEqual(status,'ambiguous-weapon')
        r=self.belt_network();self.lua.execute("raw.owner='foreign'")
        d,status=r.read(r,self.lua.globals().p,0,'26568081','p');self.assertIsNone(d)
    def test_unknown_belt_rpm_is_not_fabricated_and_destroyed_binding_is_dropped(self):
        r=self.belt_network();self.lua.execute('raw.rpm=nil')
        d,status=r.read(r,self.lua.globals().p,0,'26568081','p')
        self.assertEqual(status,'matched');self.assertIsNone(d.extra)
        self.lua.execute('gone={[99]=true};raw.rpm=240')
        d,status=r.read(r,self.lua.globals().p,.1,'26568081','p');self.assertIsNone(d)
        self.assertEqual(self.lua.globals().unsafe_reads,0)
    def test_ac8_network_identity_and_dual_modes(self):
        r=self.network('7bfb2e06');d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.fire.value,1);self.assertEqual(d.extra.value,1)
        self.assertTrue(self.lua.globals().read_ids[99]);self.assertIsNone(self.lua.globals().read_ids[7])
        self.lua.execute('raw.options=84')
        d,status=r.read(r,self.lua.globals().p,.1,'26251122','p');self.assertEqual(d.extra.value,2)
    def test_rl77_network_only_ammo_mode(self):
        r=self.network('8a3c6fee');self.lua.execute('raw.fire_mode=2')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertIsNone(d.fire);self.assertEqual(d.extra.kind,'ammo')
    def test_ambiguous_owned_weapons_hide_modes(self):
        r=self.network('7bfb2e06');self.lua.execute('ids={99,100}')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertIsNone(d);self.assertEqual(status,'ambiguous-weapon')
    def test_foreign_weapon_cannot_supply_modes(self):
        r=self.network('7bfb2e06');self.lua.execute("raw.owner='other'")
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p');self.assertIsNone(d)
    def test_unknown_adjustable_rpm_learns_actual_setting_change(self):
        r=self.network('15ae0889');self.api.data.rpmadj['15ae0889']=None
        self.api.data.modes['15ae0889']='1,2,3'
        for i in range(5): d,_=r.read(r,self.lua.globals().p,i*.1,'26251122','p')
        self.assertIsNone(d.extra)
        self.lua.execute('raw.rpm=850')
        for i in range(5,10): d,_=r.read(r,self.lua.globals().p,i*.1,'26251122','p')
        self.assertEqual(d.extra.kind,'rpm');self.assertEqual(d.extra.value,850)
    def test_strict_alert_boundaries(self):
        for rounds,low,red in [(34,False,False),(33,False,False),(32,True,False),
                               (10,True,True),(9,True,True),(0,True,True)]:
            p=self.table(f'player({rounds})');p.weapon.capacity=100
            v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
            self.assertEqual(bool(v.ammo_low),low);self.assertEqual(bool(v.ammo_red),red)
        for health,red in [(50,False),(49,True),(0,True)]:
            v=self.table('{health='+str(health)+'}');self.api.core.alerts(v,0)
            self.assertEqual(v.health_red,red)
    def test_warning_blink_and_reload(self):
        v=self.api.core.snapshot(self.table('player(5)'),None)
        for t,on in [(0,True),(.499,True),(.5,False),(.999,False),(1,True)]:
            self.api.core.alerts(v,t);self.assertAlmostEqual(v.blink_alpha,.5+.5*__import__("math").cos(2*__import__("math").pi*t));self.assertTrue(v.reload_prompt)
        v.reloading=True;self.api.core.alerts(v,0);self.assertFalse(v.reload_prompt)
        p=self.table('player(0)');p.weapon.capacity=None
        v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0);self.assertFalse(v.ammo_low)
        p.weapon.ammo_type='heat';p.weapon.heat=self.table('{frac=.01}')
        v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0);self.assertFalse(v.ammo_low)
    def test_fixed_fire_selector_is_visible(self):
        r=self.network('15ae0889');self.api.data.modes['15ae0889']='2'
        self.lua.execute('raw.fire_mode=2')
        d,_=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(d.fire.value,2)
    def test_binding_survives_ammo_sampling_race_but_not_switch(self):
        r=self.network('7bfb2e06')
        d,_=r.read(r,self.lua.globals().p,0,'26251122','p');self.assertIsNotNone(d)
        self.lua.execute('raw.rounds=5;raw.slot0=5;raw.slot1=5')
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p');self.assertEqual(d.fire.value,1)
        self.lua.execute('p.weapon.entity=8')
        d,_=r.read(r,self.lua.globals().p,.2,'26251122','p');self.assertIsNone(d)
    def test_binding_drops_foreign_owner(self):
        r=self.network('7bfb2e06');r.read(r,self.lua.globals().p,0,'26251122','p')
        self.lua.execute("raw.owner='other'")
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p');self.assertIsNone(d)
    def test_heat_weapon_mode(self):
        r=self.network('17783758')
        self.lua.execute("p.weapon.ammo_type='heat';p.weapon.rounds=nil;p.weapon.heat={value=120};raw.heat=120")
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.fire.value,1)
    def test_anchor_has_no_translation_lag_or_edge_clamp(self):
        m=self.api.motion.new();settings=self.table('{scale=1,sway=0,offset_x=32,offset_y=-65}')
        for x,y in [(100,100),(900,200),(1900,1070),(-100,500)]:
            pose,tracked=m.update(m,self.table('{x='+str(x)+',y='+str(y)+'}'),None,False,None,'p',.016,self.lua.globals().screen,settings)
            self.assertTrue(tracked);self.assertEqual(pose.x,x+32);self.assertEqual(pose.y,y-65)
        pose,tracked=m.update(m,None,None,False,None,'p',.016,self.lua.globals().screen,settings)
        self.assertIsNone(pose);self.assertFalse(tracked)
    def test_projection_callable_vector_and_resolution(self):
        pr=self.api.projection.new(self.lua.globals().stingray)
        p=self.table('player()');aim=self.table('{camera={x=0,y=-3,z=1}}')
        screen=self.table('{w=1920,h=1080,pixel_h=2160}')
        pos=pr.project(pr,p,aim,screen,0)
        self.assertEqual(pos.x,250);self.assertEqual(pos.y,834)
        p.position.x=4
        self.assertEqual(pr.project(pr,p,aim,screen,.1).x,270)
    def test_projected_warning_and_fixed_geometry(self):
        counts=[]
        for t in [0,.5,1]:
            v=self.api.core.snapshot(self.table('player(2)'),None);self.api.core.alerts(v,t)
            pose=self.table('{x=0,y=0,depth=.15}')
            self.api.render.draw(self.lua.globals().canvas,v,pose,1,1)
            self.api.render.draw_reload(self.lua.globals().reloadcanvas,v,pose,1,1)
            counts.append(len(self.lua.globals().ops))
            visible=[o for o in self.lua.globals().reload_ops.values() if o[10]>0]
            self.assertEqual(bool(visible),t!=.5)
            if visible: self.assertTrue(all(o[7]==246 for o in visible))
        self.assertEqual(len(set(counts)),1)
    def test_large_owned_list_does_not_drop_weapon(self):
        r=self.network('7bfb2e06')
        self.lua.execute('ids={};junk={};for i=1000,2200 do ids[#ids+1]=i;junk[i]=true end;ids[#ids+1]=99')
        d=None
        for i in range(20):
            d,status=r.read(r,self.lua.globals().p,i*.1,'26251122','p')
            if d is not None: break
        self.assertEqual(self.lua.globals().unsafe_reads,0)
        self.assertEqual(status,'matched');self.assertEqual(d.network_id,99)
        self.assertEqual(d.fire.value,1);self.assertEqual(len(r.candidates),1202)
    def test_all_blink_components_share_smooth_alpha(self):
        import math
        v=self.api.core.snapshot(self.table('player(2)'),None)
        pose=self.table('{x=0,y=0}')
        for t in [0,.125,.25,.375,.5,.625,.75,.875,1]:
            self.api.core.alerts(v,t)
            expected=math.floor(240*(.5+.5*math.cos(2*math.pi*t)))
            self.api.render.draw(self.lua.globals().canvas,v,pose,1,1)
            self.api.render.draw_reload(self.lua.globals().reloadcanvas,v,pose,1,1)
            red=[o[10] for o in self.lua.globals().ops.values() if o[7]==246 and o[10]>0]
            hints=[o[10] for o in self.lua.globals().reload_ops.values() if o[7]==246 and o[10]>0]
            if expected:
                self.assertTrue(red);self.assertTrue(hints)
                self.assertEqual(set(red),{expected});self.assertEqual(set(hints),{expected})
            else: self.assertFalse(red);self.assertFalse(hints)
    def test_default_waist_offset(self):
        m=self.api.motion.new();target=self.table('{x=600,y=800}')
        pose,_=m.update(m,target,None,False,None,'p',.016,self.lua.globals().screen,self.table('{sway=0}'))
        self.assertEqual(pose.x,780);self.assertEqual(pose.y,690)
    def test_destroyed_binding_is_not_read(self):
        r=self.network('7bfb2e06');r.read(r,self.lua.globals().p,0,'26251122','p')
        self.lua.execute('gone={[99]=true}')
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p')
        self.assertIsNone(d);self.assertEqual(self.lua.globals().unsafe_reads,0)
    def test_reused_binding_type_is_not_read(self):
        r=self.network('7bfb2e06');r.read(r,self.lua.globals().p,0,'26251122','p')
        self.lua.execute('junk={[99]=true}')
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p')
        self.assertIsNone(d);self.assertEqual(self.lua.globals().unsafe_reads,0)
    def test_reserve_is_visible_and_not_faded_with_magazine(self):
        pose=self.table('{x=0,y=0,depth=.15}')
        low_x=self.api.render.project(102,0,pose,1)[0]
        high_x=self.api.render.project(190,0,pose,1)[0]
        for t in [0,.25,.5]:
            v=self.api.core.snapshot(self.table('player(2,6)'),None);self.api.core.alerts(v,t)
            self.api.render.draw(self.lua.globals().canvas,v,pose,1,1)
            reserve=[o for o in self.lua.globals().ops.values() if o[10]>0 and
                all(low_x<=o[i]<=high_x for i in [1,3,5]) and all(8<=o[i]<=40 for i in [2,4,6])]
            self.assertTrue(reserve);self.assertTrue(all(o[10]==240 for o in reserve))
    def test_aim_anchor_tracks_reticle_and_stays_on_screen(self):
        m=self.api.motion.new();screen=self.table('{w=1920,h=1080}')
        for x,y in [(700,400),(800,450)]:
            target=self.table('{x='+str(x)+',y='+str(y)+'}')
            pose,_=m.update(m,target,None,True,None,'p',.016,screen,self.table('{sway=0,scale=1}'))
            self.assertEqual(pose.x,x+110);self.assertEqual(pose.y,y+55)
        for scale in [.5,1,2]:
            pose,_=m.update(m,self.table('{x=1900,y=1070}'),None,True,None,'p',.016,screen,self.table('{sway=0,scale='+str(scale)+'}'))
            self.assertGreaterEqual(pose.x,24);self.assertLessEqual(pose.x+204*scale,screen.w-24)
            self.assertGreaterEqual(pose.y-25*scale,24);self.assertLessEqual(pose.y+88*scale,screen.h-24)
    def test_reticle_coordinates_and_center_fallback(self):
        screen=self.table('{w=1920,h=1080,pixel_h=2160}')
        t=self.api.core.reticle(self.table('{screen={x=1600,y=800}}'),screen)
        self.assertEqual(t.x,800);self.assertEqual(t.y,400)
        t=self.api.core.reticle(None,screen);self.assertEqual(t.x,960);self.assertEqual(t.y,540)
    def test_backpack_reserve_falls_back_to_confirmed_equipped_deposit(self):
        p=self.table("player(5,9)");p.weapon.slot='support';p.weapon.backpack_fed=True
        p.backpack=self.table('{entity=55,count=7,max=10}')
        packs=self.table("{{peer='abc',is_local=true,backpack={entity=55,owned=true,type='deposit',count=7,max=10}}}")
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs)
        self.assertEqual(v.reserve,7);self.assertEqual(v.rounds,5)
        p.weapon.mags_backpack=3
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs);self.assertEqual(v.reserve,3)
        p.weapon.mags_backpack=None;packs[1].backpack.entity=77
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs);self.assertIsNone(v.reserve)
        packs[1].backpack.entity=55;packs[1].backpack.type='guard_dog'
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs);self.assertIsNone(v.reserve)
    def test_large_reserve_and_rounds_weapon_are_not_multiplied_twice(self):
        p=self.table('player(500,4)');p.weapon.capacity=500
        self.assertEqual(self.api.core.snapshot(p,None).reserve,2000)
        p.weapon.ammo_type='rounds';self.assertEqual(self.api.core.snapshot(p,None).reserve,4)
        p.weapon.ammo_type='magazine';p.weapon.capacity=None
        self.assertIsNone(self.api.core.snapshot(p,None).reserve)
    def test_aim_layout_survives_missing_scene_camera(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute("HD2Data.aim=function() return {aiming=true} end;stingray.Application.main_world=function() error('must not project') end")
        mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        self.assertGreater(len(lua.globals().ops),0)
    def test_scan_finishes_despite_new_unrelated_objects(self):
        r=self.network('7bfb2e06')
        # Retain the complete real type list to catch the previous many-minute search.
        _,full=runtime()
        self.api.data.types=self.lua.table_from([self.lua.table_from(dict(t.items())) for t in full.data.types.values()])
        r=self.api.modes.new(self.lua.globals().network_engine)
        self.lua.execute('ids={};junk={};for i=1000,2200 do ids[#ids+1]=i;junk[i]=true end;ids[#ids+1]=99')
        d=None
        for i in range(100):
            self.lua.execute('local id=3000+'+str(i)+';ids[#ids+1]=id;junk[id]=true')
            d,status=r.read(r,self.lua.globals().p,i*.1,'26251122','p')
            if d is not None: break
        self.assertIsNotNone(d);self.assertLess(i,100)
        self.assertEqual(d.network_id,99);self.assertEqual(self.lua.globals().unsafe_reads,0)
    def test_heat_thresholds_fade_without_reload_prompt(self):
        p=self.table('player()');p.weapon.ammo_type='heat'
        for fraction,low,red in [(.6599,False,False),(.66,True,False),(.8999,True,False),(.9,True,True),(1,True,True)]:
            p.weapon.heat=self.table('{frac='+str(fraction)+',sinks=2}')
            v=self.api.core.snapshot(p,None);self.api.core.alerts(v,.25)
            self.assertEqual(v.ammo_low,low);self.assertEqual(v.ammo_red,red)
            self.assertFalse(v.reload_prompt);self.assertAlmostEqual(v.blink_alpha,.5)
    def test_pistol_without_carry_field_has_fixed_mode(self):
        r=self.network('0fe87029');self.lua.execute('raw.fire_mode=2')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.fire.value,2)
        self.assertEqual(self.lua.globals().unsafe_reads,0)
        self.lua.execute('p.loadout.secondary.held=false')
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p');self.assertIsNone(d)
    def test_pistol_without_carry_still_rejects_ambiguity(self):
        r=self.network('0fe87029');self.lua.execute('ids={99,100};raw.fire_mode=2')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertIsNone(d);self.assertEqual(status,'ambiguous-weapon')
    def test_brackets_have_gap_and_fixed_geometry(self):
        counts=[]
        for expr in ['nil',"{kind='fire',value=2}","{kind='rpm',value=1150}"]:
            v=self.api.core.snapshot(self.table('player()'),None);v.mode=self.table(expr)
            pose=self.table('{x=0,y=0,depth=.15}')
            self.api.render.draw(self.lua.globals().canvas,v,pose,1,1)
            ops=list(self.lua.globals().ops.values());counts.append(len(ops))
            # Projected brackets sit inside y in [36, 53] with alpha 240 (slash has alpha 180).
            brackets=[o for o in ops if o[10]==240 and min(o[1],o[3],o[5])>75 and min(o[2],o[4],o[6])>=36 and max(o[2],o[4],o[6])<=53]
            self.assertEqual(len(brackets)==12,expr!='nil')
        self.assertEqual(len(set(counts)),1)
    def test_three_second_mode_transition_fades_both_text_and_brackets(self):
        clock=self.api.core.mode_clock();f=self.table("{kind='fire',value=1}");e=self.table("{kind='rpm',value=750}")
        for t,kind,alpha in [(0,'fire',0),(.25,'fire',1),(2.75,'fire',1),(2.875,'fire',.5),
                             (3,'rpm',0),(3.125,'rpm',.5),(3.25,'rpm',1),(5.875,'rpm',.5),(6,'fire',0)]:
            mode=clock.update(clock,'w',t,f,e)
            self.assertEqual(mode.kind,kind);self.assertAlmostEqual(clock.alpha,alpha)
            v=self.table('{}');v.mode=mode;v.mode_alpha=clock.alpha
            pose=self.table('{x=0,y=0}')
            self.api.render.draw(self.lua.globals().canvas,v,pose,1,1)
            self.api.render.draw_mode(self.lua.globals().textcanvas,v,pose,1,1)
            ops=list(self.lua.globals().ops.values())
            visible_ops=[o for o in ops if o[10]>0]
            mode_vals=list(self.lua.globals().mode_ops.values())
            text=max((o[10] for o in mode_vals),default=0)
            if alpha==0:
                self.assertEqual(text,0)
            else:
                bracket=visible_ops[-1][10]
                self.assertEqual(bracket,text);self.assertLessEqual(abs(text-alpha*240),1)
        clock.update(clock,'one',10,f,None);self.assertEqual(clock.alpha,1)
    def test_unmapped_pistol_without_carry_can_match_unique_held_inventory(self):
        r=self.network('0fe87029')
        self.lua.execute("api.data.types[1].slot=0;raw.fire_mode=2")
        d=None
        for i in range(3):
            d,status=r.read(r,self.lua.globals().p,i*.1,'26251122','p')
            if d is not None: break
        self.assertEqual(status,'matched');self.assertEqual(d.fire.value,2)
        self.assertEqual(self.lua.globals().unsafe_reads,0)
        self.lua.execute('p.loadout.primary={rounds=10,entity=10}')
        d,_=r.read(r,self.lua.globals().p,.4,'26251122','p');self.assertIsNone(d)
    def test_volley_selector_has_label_and_glyphs(self):
        r=self.network('437d9eed');self.lua.execute('raw.fire_mode=4')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.fire.value,4)
        self.assertEqual(self.api.render.mode_label(d.fire),'齐射')
        self.assertIsNotNone(self.api.glyphs.glyphs['齐'])
    def test_c4_deploy_and_detonate_replace_semi(self):
        r=self.network('6b2c3bed')
        for opt,label in [(80,'部署'),(336,'引爆')]:
            self.lua.globals().raw.options=opt
            d,status=r.read(r,self.lua.globals().p,opt/100,'26251122','p')
            self.assertEqual(status,'matched');self.assertIsNone(d.fire);self.assertEqual(d.extra.label,label)
    def test_tenderizer_reports_seeded_rate_without_switch(self):
        r=self.network('5f3517bf');self.lua.execute('raw.rpm=600')
        d,status=r.read(r,self.lua.globals().p,0,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.extra.value,600)
        self.lua.execute('raw.rpm=850')
        d,_=r.read(r,self.lua.globals().p,.1,'26251122','p');self.assertEqual(d.extra.value,850)
    def test_underbarrel_uses_linked_pool_and_survives_switches(self):
        self.lua.globals().api=self.api
        for parent_hash in ['3244dc49','8fcdd35c']:
            self.lua.globals().parent_hash=parent_hash
            self.lua.execute("""
            all_types=all_types or api.data.types
            local parent,child
            for _,t in ipairs(all_types) do
                if t.id==parent_hash then parent=t end
                if t.id=='362577f7' then child=t end
            end
            api.data.types={parent,child};api.data.mag[child.id]=1
            pr={carry=0,owner='abc',rounds=29,chamber=false,fire_mode=9,underbarrel=100}
            cr={slot0=0,slot1=0,selected=0,chamber=false,fire_mode=2,spare=4}
            bad=0;typed={};local fields={};local reverse={}
            for key,v in pairs(api.data.roles) do fields[#fields+1]={id=v.id};reverse[v.name]=key end
            local eng={Network={peer_id=function() return 'abc' end,game_session=function() return 1 end,
                object_info=function() return {fields=fields} end},GameSession={in_session=function() return true end,
                objects_owned_by=function() return {99} end,game_object_exists=function(_,id) return id==99 or (id==100 and not child_gone) end,
                game_object_is_type=function(_,id,name)
                    local ok=(id==99 and name==parent.name) or (id==100 and name==child.name)
                    if ok then typed[id]=true end;return ok
                end,
                game_object_field=function(_,id,name)
                    if not typed[id] or (id==100 and child_gone) then bad=bad+1;error('unsafe') end
                    return (id==99 and pr or cr)[reverse[name]]
                end}}
            p=player(30,5);p.loadout={primary={entity=7,held=true,rounds=30}}
            reader=api.modes.new(eng);child_gone=false
            """)
            r=self.lua.globals().reader;p=self.lua.globals().p
            d,status=r.read(r,p,0,'26251122','p');self.assertEqual(status,'matched')
            v=self.api.core.snapshot(p,d);self.assertEqual(v.rounds,1);self.assertEqual(v.reserve,4)
            self.assertIn(d.extra.label,['榴弹','霰弹']);self.assertEqual(d.fire.value,2)
            self.lua.execute('pr.fire_mode=1')
            d,_=r.read(r,p,.1,'26251122','p');v=self.api.core.snapshot(p,d)
            self.assertEqual(v.rounds,30);self.assertEqual(v.reserve,150)
            self.lua.execute('pr.fire_mode=9;cr.chamber=true;cr.spare=3')
            d,_=r.read(r,p,.2,'26251122','p');v=self.api.core.snapshot(p,d)
            self.assertEqual(v.rounds,0);self.assertEqual(v.reserve,3)
            self.lua.execute('child_gone=true')
            d,_=r.read(r,p,.3,'26251122','p');v=self.api.core.snapshot(p,d)
            self.assertIsNone(v.rounds);self.assertIsNone(v.reserve);self.assertEqual(self.lua.globals().bad,0)
    def test_runtime_caps_hub_and_geometry_calls_and_default_log_writes(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute("""
        reads=0;writes=0;draws=0;builds=0
        local original=HD2Data.player_ammo
        HD2Data.player_ammo=function() reads=reads+1;return original() end
        HD2Data.build=function() builds=builds+1;return {build='26251122'} end
        local finish=canvas.finish;canvas.finish=function(self) draws=draws+1;return finish(self) end
        os.getenv=function() return 'mock' end
        io.open=function() writes=writes+1;return {write=function() end,close=function() end} end
        """)
        mod.on_enable(lua.table())
        for _ in range(720):mod.on_update(lua.table(),1/120)
        self.assertLessEqual(lua.globals().reads,181);self.assertLessEqual(lua.globals().draws,181)
        self.assertLessEqual(lua.globals().builds,2);self.assertEqual(lua.globals().writes,1)
        mod.on_disable();self.assertEqual(lua.globals().writes,2)
    def test_spawn_lookup_retries_without_weapon_switch(self):
        r=self.network('5f3517bf');self.lua.execute('linking=true')
        r.read(r,self.lua.globals().p,0,'26251122','p')
        d,status=r.read(r,self.lua.globals().p,.1,'26251122','p')
        self.assertIsNone(d);self.assertEqual(status,'unmatched-weapon')
        self.lua.execute('linking=false;raw.rpm=600')
        d,status=r.read(r,self.lua.globals().p,1,'26251122','p');self.assertEqual(status,'retry-backoff')
        d,status=r.read(r,self.lua.globals().p,2.2,'26251122','p')
        self.assertEqual(status,'matched');self.assertEqual(d.extra.value,600)
    def test_lifecycle_no_stale_data_after_hub_or_death(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        self.assertGreater(len(lua.globals().ops),0)
        lua.execute('p.alive=false');mod.on_update(lua.table(),.04);self.assertEqual(len(lua.globals().ops),0)
        lua.execute('p=player();epoch=2');mod.on_update(lua.table(),.11);self.assertGreater(len(lua.globals().ops),0)
        lua.execute('HD2Data=nil');mod.on_update(lua.table(),.04);self.assertEqual(len(lua.globals().ops),0)
        mod.on_disable();self.assertGreater(lua.globals().destroyed,0)

    def test_new_build_uses_verified_network_layout(self):
        r=self.network('7bfb2e06')
        for build in ('26568081','dump20261208','27243501'):
            d,status=r.read(r,self.lua.globals().p,0,build,'p')
            self.assertEqual(status,'matched')
            self.assertEqual(d.fire.value,1)

    def test_mdl36_and_hub075_entry_requirements(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute("MDL3.version='2.9.0'")
        mod.on_enable(lua.table());mod.on_update(lua.table(),.04)
        self.assertEqual(len(lua.globals().ops),0)
        lua.execute("MDL3.version='3.0.0-dev.69'")
        mod.on_update(lua.table(),.04)
        self.assertEqual(len(lua.globals().ops),0)
        lua.execute("MDL3.version='3.6.0-dev.1';HD2Data.version='0.7.0'")
        mod.on_update(lua.table(),.04)
        self.assertEqual(len(lua.globals().ops),0)
        for mdl_ver,hub_ver in [('3.0.0-dev.70','0.7.5'),('3.6.0-dev.1','0.7.5'),('3.6.0-dev.20','0.8.0'),('3.6.0','1.0.0'),('4.0.0','1.0.0')]:
            lua.execute(f"MDL3.version='{mdl_ver}';HD2Data.version='{hub_ver}'")
            mod.on_update(lua.table(),.04)
            self.assertGreater(len(lua.globals().ops),0,(mdl_ver,hub_ver))

    def test_warrant_and_missile_pistol_guided_modes(self):
        for wid in ('c920c2d3','fd585726'):
            self.setUp()
            r=self.network(wid)
            p=self.table("{entity=3,peer='abc',alive=true,weapon={entity=7,slot='secondary',ammo_type='magazine',rounds=10,capacity=13,mags=3},loadout={secondary={entity=7,held=true,rounds=10}}}")
            self.lua.globals().raw.fire_mode=3
            self.lua.globals().raw.options=80
            d,status=r.read(r,p,0,'27243501','p')
            self.assertEqual(status,'matched')
            self.assertIsNone(d.fire)
            self.assertEqual(d.extra.label,'导引')
            self.api.render.draw_mode(self.lua.globals().textcanvas,self.table("{mode={kind='ammo',value=1,label='导引'}}"),self.table('{x=0,y=0,depth=.15}'),1,1)
            self.assertGreater(len(self.lua.globals().mode_ops),0)
            self.lua.globals().raw.options=84
            d,status=r.read(r,p,1,'27243501','p')
            self.assertEqual(status,'matched')
            self.assertIsNone(d.fire)
            self.assertEqual(d.extra.label,'非导引')
            self.api.render.draw_mode(self.lua.globals().textcanvas,self.table("{mode={kind='ammo',value=2,label='非导引'}}"),self.table('{x=0,y=0,depth=.15}'),1,1)
            self.assertGreater(len(self.lua.globals().mode_ops),0)

    def test_hub070_new_weapon_slots_are_handled_safely(self):
        r=self.network('7bfb2e06')
        for slot in ('slot_1c','slot_20'):
            p=self.table(f"{{entity=3,peer='abc',alive=true,health=80,health_max=100,grenades=2,stims=2,weapon={{entity=7,slot='{slot}',ammo_type='magazine',rounds=10,capacity=20,mags=3}}}}")
            d,status=r.read(r,p,0,'dump20261208','p')
            self.assertIsNone(d)
            self.assertEqual(status,'no-weapon-slot')
            snap=self.api.core.snapshot(p,None)
            self.assertEqual(snap.rounds,10)

    def test_dec2026_new_weapons_profiles_and_shield_piercer_modes(self):
        expected_new = {
            '05c8563b','0a01663c','1779ab5d','40458673','503405c4','583acc47','66005160','7089a764',
            '74980b02','78582593','7ce74da9','7e9d6e15','a88284b9','acb9974e','c4dd1ba3','cecab4a7',
            'd3ea7640','d8c37c80','db125e48','df9f610a','ebaa3bac','f59d9a95','f964478c','fba1575c',
        }
        present = {t.id for t in self.api.data.types.values()}
        self.assertEqual(len(present), 374)
        self.assertTrue(expected_new.issubset(present))

        r = self.network('a88284b9')
        p = self.table("{entity=3,peer='abc',alive=true,weapon={entity=7,slot='support',ammo_type='magazine',rounds=4,capacity=4,mags=4},loadout={support={entity=7,held=true,rounds=4}}}")
        self.lua.execute('raw.rounds=nil;raw.selected=0;raw.slot0=3;raw.chamber=false;raw.fire_mode=2;raw.options=80')
        d, status = r.read(r, p, 0, '26926980', 'p')
        self.assertEqual(status, 'matched')
        self.assertEqual(d.extra.label, '导引')
        self.assertIsNone(d.fire)
        self.lua.globals().raw.options = 84
        d, status = r.read(r, p, 1, '26926980', 'p')
        self.assertEqual(status, 'matched')
        self.assertEqual(d.extra.label, '非导引')
        self.assertIsNone(d.fire)

        self.setUp()
        r = self.network('7e9d6e15')
        p = self.table("{entity=3,peer='abc',alive=true,weapon={entity=7,slot='primary',ammo_type='heat',heat={value=0.25,max=1,sinks=3}},loadout={primary={entity=7,held=true,ammo_type='heat'}}}")
        self.lua.execute('raw.heat=0.25;raw.fire_mode=1')
        d, status = r.read(r, p, 0, '26926980', 'p')
        self.assertEqual(status, 'classifying-generic')
        d, status = r.read(r, p, 1, '26926980', 'p')
        self.assertEqual(status, 'matched')
        self.assertEqual(d.fire.value, 1)

if __name__=='__main__': unittest.main(verbosity=2)
