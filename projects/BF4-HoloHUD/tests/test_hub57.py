"""Hub 0.6.6 snapshots and native MDL dev.57 option/scheduler regressions."""
import unittest
from test_hud import runtime,MOCK

class Hub57Tests(unittest.TestCase):
    def setUp(self):
        self.lua,self.api=runtime();self.lua.execute(MOCK)
    def table(self,s):return self.lua.eval(s)
    def test_heat_uses_native_capacity_when_state_max_is_missing(self):
        # Hub state heat object can exist before put_ammo adds the resolved capacity.
        p=self.table("player()");p.weapon.ammo_type='heat';p.weapon.capacity=150
        p.weapon.heat=self.table('{value=99,sinks=2}')
        v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
        self.assertEqual(v.rounds,66);self.assertTrue(v.ammo_low);self.assertFalse(v.ammo_red)
        self.assertEqual(v.reserve,2);self.assertFalse(v.reload_prompt)
        p.weapon.heat.value=135
        v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
        self.assertTrue(v.ammo_red)
    def test_missing_thermal_measurement_is_not_invented(self):
        p=self.table('player()');p.weapon.ammo_type='heat';p.weapon.capacity=None
        p.weapon.heat=self.table('{value=44,sinks=3}')
        v=self.api.core.snapshot(p,None);self.assertIsNone(v.rounds)
        self.assertEqual(v.reserve,3)
    def test_heat_max_and_fraction_take_precedence_over_capacity(self):
        p=self.table('player()');p.weapon.ammo_type='heat';p.weapon.capacity=100
        p.weapon.heat=self.table('{value=60,max=150,sinks=1}')
        self.assertEqual(self.api.core.snapshot(p,None).rounds,40)
        p.weapon.heat.frac=.3;self.assertEqual(self.api.core.snapshot(p,None).rounds,30)
    def test_direct_pack_appears_in_current_ammo_only(self):
        p=self.table("{entity=3,peer='abc',alive=true,weapon={entity=7,slot='support',category=3},weapons={support=7},loadout={support={entity=7,held=true}},backpack={entity=55,count=1000,max=1000}}")
        packs=self.table("{{peer='abc',is_local=true,backpack={entity=55,owned=true,type='deposit',count=1000,max=1000}}}")
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs)
        self.assertEqual(v.rounds,1000);self.assertIsNone(v.reserve);self.assertTrue(v.direct_backpack)
        self.assertEqual(v.ammo_fraction,1)
        p.backpack.count=2;packs[1].backpack.count=2
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs);self.api.core.alerts(v,0)
        self.assertEqual(v.rounds,2);self.assertTrue(v.ammo_red);self.assertIsNone(v.reserve)
        packs[1].backpack.entity=77
        v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs)
        self.assertIsNone(v.rounds);self.assertIsNone(v.reserve)
    def test_red_threshold_or_two_rounds_with_small_magazine(self):
        for n,capacity,expected in [(0,1,True),(1,1,False),(2,2,True),(2,6,True),(2,11,True),(3,11,False),(2,12,False),(1,12,True),(2,20,True),(2,21,True),(3,35,True),(3,20,False),(3,6,False),(10,100,True),(11,100,False),(0,None,True),(2,None,False),(3,None,False)]:
            p=self.table(f'player({n})');p.weapon.capacity=capacity
            v=self.api.core.snapshot(p,None);self.api.core.alerts(v,0)
            self.assertEqual(bool(v.ammo_red),expected,(n,capacity))
    def test_alternate_pool_uses_its_own_capacity_for_two_round_rule(self):
        p=self.table('player(2)');p.weapon.capacity=35
        for cap,red in [(6,True),(12,False),(1,False)]:
            rounds=1 if cap==1 else 2
            d=self.table('{alternate=true,ammo={rounds='+str(rounds)+',capacity='+str(cap)+'}}')
            v=self.api.core.snapshot(p,d);self.api.core.alerts(v,0)
            self.assertEqual(v.ammo_capacity,cap);self.assertEqual(bool(v.ammo_red),red)
        d=self.table('{alternate=true,ammo={rounds=2}}')
        v=self.api.core.snapshot(p,d);self.api.core.alerts(v,0)
        self.assertIsNone(v.ammo_capacity);self.assertFalse(v.ammo_red)
    def test_direct_backpack_uses_its_capacity_for_red_threshold(self):
        p=self.table("{entity=3,peer='abc',alive=true,weapon={entity=7,slot='support',category=3},weapons={support=7},loadout={support={entity=7,held=true}},backpack={entity=55,count=2}}")
        for cap,rounds,red in [(11,2,True),(12,2,False),(20,2,True),(1,1,False),(1,0,True)]:
            packs=self.table("{{peer='abc',is_local=true,backpack={entity=55,owned=true,type='deposit',count="+str(rounds)+",max="+str(cap)+"}}}")
            v=self.api.core.snapshot(p,None);self.api.core.backpack_reserve(v,p,packs);self.api.core.alerts(v,0)
            self.assertEqual(v.ammo_capacity,cap);self.assertEqual(bool(v.ammo_red),red)
    def test_two_percent_heat_does_not_trigger_low_ammo_red(self):
        v=self.table('{rounds=2,heat=true,heat_fraction=.02}')
        self.api.core.alerts(v,0);self.assertFalse(v.ammo_red);self.assertFalse(v.reload_prompt)
    def test_four_digit_current_ammo_has_fixed_budget_and_distinct_geometry(self):
        shapes=[]
        for n in [999,1000,2000]:
            self.api.render.draw(self.lua.globals().canvas,self.table('{rounds='+str(n)+'}'),self.table('{x=0,y=0,depth=.15}'),1,1)
            shapes.append([tuple(t.values()) for t in self.lua.globals().ops.values()])
        self.assertEqual(len(shapes[0]),len(shapes[1]));self.assertEqual(len(shapes[1]),len(shapes[2]))
        self.assertNotEqual(shapes[0],shapes[1]);self.assertNotEqual(shapes[1],shapes[2])
    def test_native_option_schema_defaults_and_keys(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute("""opts={};values={}
        ModOptionsMenu={register_option=function(k,s) opts[k]=s;values[k]=s.default;return true end,
        get=function(k)return values[k]end}""")
        mod.on_enable(lua.eval('{settings={offset_x=215}}'))
        opts={k.split('.')[-1]:v for k,v in lua.globals().opts.items()}
        self.assertEqual(len(opts),13)
        self.assertEqual(opts['offset_x'].default,215)
        self.assertEqual(opts['hud_hz'].default,30);self.assertEqual(opts['data_hz'].default,10)
        for key,o in opts.items():
            if key in ('hud_enabled','follow_motion','scan_enabled','raster_enabled'):
                self.assertEqual((o.type,o.default),('toggle',True))
                continue
            self.assertEqual(o.type,'slider');self.assertGreater(o.step,0)
            self.assertLessEqual(o.min,o.default);self.assertGreaterEqual(o.max,o.default)
    def setup_counter(self,hud,data):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute('''
        reads,draws=0,0
        local read=HD2Data.player_ammo;HD2Data.player_ammo=function() reads=reads+1;return read() end
        local finish=canvas.finish;canvas.finish=function(self) draws=draws+1;return finish(self) end
        ''')
        ctx=lua.eval('{settings={hud_hz='+str(hud)+',data_hz='+str(data)+'}}')
        mod.on_enable(ctx)
        return lua,mod,ctx
    def test_draw_and_data_frequencies_are_independent(self):
        for hud,data in [(60,5),(10,60),(30,10),(120,30)]:
            lua,mod,ctx=self.setup_counter(hud,data)
            for _ in range(240):mod.on_update(ctx,1/120)
            self.assertLessEqual(lua.globals().reads,data*2+1);self.assertGreaterEqual(lua.globals().reads,data*2-1)
            self.assertLessEqual(lua.globals().draws,hud*2+1);self.assertGreaterEqual(lua.globals().draws,hud*2-1)
    def test_frequency_change_takes_effect_without_reload_and_no_catchup_burst(self):
        lua,mod,ctx=self.setup_counter(30,10)
        for _ in range(120):mod.on_update(ctx,1/120)
        ctx.settings.hud_hz=60;ctx.settings.data_hz=30;mod.on_setting(ctx,'data_hz',30)
        before_r,before_d=lua.globals().reads,lua.globals().draws
        for _ in range(120):mod.on_update(ctx,1/120)
        self.assertLessEqual(abs(lua.globals().reads-before_r-30),1)
        self.assertLessEqual(abs(lua.globals().draws-before_d-60),1)
        before_r,before_d=lua.globals().reads,lua.globals().draws
        mod.on_update(ctx,3)
        self.assertEqual(lua.globals().reads-before_r,1);self.assertEqual(lua.globals().draws-before_d,1)
    def test_invalid_frequency_is_clamped_and_nan_ignored(self):
        lua,mod,ctx=self.setup_counter(0,-1)
        for _ in range(240):mod.on_update(ctx,1/120)
        self.assertLessEqual(lua.globals().reads,3);self.assertLessEqual(lua.globals().draws,21)
        ctx.settings.hud_hz=float('nan');mod.on_setting(ctx)
        self.assertEqual(mod.version,'release1.1')
    def test_hud_enabled_toggle_skips_work_and_clears_canvases(self):
        lua,mod,ctx=self.setup_counter(60,10)
        mod.on_update(ctx,.05)
        self.assertGreater(len(lua.globals().ops),0)
        ctx.settings.hud_enabled=False;mod.on_setting(ctx,'hud_enabled',False)
        before_r,before_d=lua.globals().reads,lua.globals().draws
        for _ in range(60):mod.on_update(ctx,1/60)
        self.assertEqual(len(lua.globals().ops),0)
        self.assertEqual(len(lua.globals().mode_ops),0)
        self.assertEqual(len(lua.globals().reload_ops),0)
        self.assertEqual(lua.globals().reads,before_r)
        self.assertEqual(lua.globals().draws,before_d)
        ctx.settings.hud_enabled=True;mod.on_setting(ctx,'hud_enabled',True)
        mod.on_update(ctx,.02)
        self.assertGreater(len(lua.globals().ops),0)
    def test_static_zero_padding_independent_of_pose(self):
        v=self.api.core.snapshot(self.table('player()'),None)
        self.api.render.draw(self.lua.globals().canvas,v,self.table('{x=123,y=456,depth=.15}'),1,1)
        pad_tri=list(self.lua.globals().ops.values())[-1]
        self.assertEqual((pad_tri[1],pad_tri[2],pad_tri[10]),(0,0,0))
    def test_backpack_rate_request_is_owned_and_released(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute('''
        rates={};HD2Data.set_rate=function(feature,hz,owner) rates[#rates+1]={feature,hz,owner} return true end
        p.weapon.slot='support';p.weapon.backpack_fed=true
        HD2Data.backpacks=function() return {} end
        ''')
        ctx=lua.eval('{settings={data_hz=20}}');mod.on_enable(ctx);mod.on_update(ctx,.01)
        self.assertEqual(lua.globals().rates[1][2],20)
        mod.on_disable()
        self.assertEqual(len(lua.globals().rates),2);self.assertIsNone(lua.globals().rates[2][2])
        self.assertEqual(lua.globals().rates[2][3],'mods/local/bf4_holo_hud')
    def test_hub_stops_hide_without_waiting_for_slow_sample(self):
        lua,mod,ctx=self.setup_counter(30,1);mod.on_update(ctx,.01)
        self.assertGreater(len(lua.globals().ops),0)
        lua.execute('ready=false');mod.on_update(ctx,.01)
        self.assertEqual(len(lua.globals().ops),0)
        lua.execute('ready=true');mod.on_update(ctx,.04)
        self.assertGreater(len(lua.globals().ops),0)
    def test_custom_aim_offsets_do_not_modify_hip_offsets(self):
        m=self.api.motion.new();screen=self.lua.globals().screen
        cfg=self.table('{scale=1,sway=0,offset_x=180,offset_y=-110,aim_offset_x=30,aim_offset_y=20}')
        aim=m.update(m,self.table('{x=960,y=540}'),None,True,None,'a',.03,screen,cfg)[0]
        self.assertEqual(aim.x,990);self.assertEqual(aim.y,560)
        hip=m.update(m,self.table('{x=500,y=500}'),None,False,None,'b',.03,screen,cfg)[0]
        self.assertEqual(hip.x,680);self.assertEqual(hip.y,390)

if __name__=='__main__':unittest.main(verbosity=2)
