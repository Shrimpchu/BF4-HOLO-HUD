"""Scalar POV bridge integration and first/third-person layout regressions."""
import unittest
from test_hud import runtime,MOCK
class POVTests(unittest.TestCase):
    def setUp(self):self.lua,self.api=runtime();self.lua.execute(MOCK)
    def table(self,s):return self.lua.eval(s)
    def test_tracker_uses_actual_active_state_and_render_heartbeat(self):
        t=self.api.pov_tracker();e=self.table("{HelldiverPOVHUD={api=1,owner='helldiver_pov',frame=1,active=true}}")
        self.assertTrue(t.active(t,e,0));self.assertTrue(t.active(t,e,.74))
        self.assertFalse(t.active(t,e,.76));e.HelldiverPOVHUD.frame=2
        self.assertTrue(t.active(t,e,.8));e.HelldiverPOVHUD.active=False
        self.assertFalse(t.active(t,e,.9))
    def test_tracker_ignores_missing_or_foreign_bridge(self):
        t=self.api.pov_tracker()
        for s in ['{}',"{HelldiverPOVHUD={api=9,owner='helldiver_pov',frame=1,active=true}}", "{HelldiverPOVHUD={api=1,owner='other',frame=1,active=true}}"]:
            self.assertFalse(t.active(t,self.table(s),0))
    def test_shared_engine_table_bridge_survives_separate_addon_globals(self):
        t=self.api.pov_tracker();e=self.table("{HelldiverPOVHUD={api=1,owner='helldiver_pov',frame=1,active=true}}")
        self.lua.execute('HelldiverPOVHUD=nil')
        self.assertTrue(t.active(t,e,0));e.HelldiverPOVHUD=None
        self.assertFalse(t.active(t,e,.1))
    def addon(self):
        lua,mod=runtime(main=True);lua.execute(MOCK)
        lua.execute("stingray.HelldiverPOVHUD={api=1,owner='helldiver_pov',frame=1,active=true}")
        return lua,mod
    def test_first_person_draws_when_waist_projection_is_behind_camera(self):
        lua,mod=self.addon()
        lua.execute("stingray.Camera.world_to_screen=function() error('waist must not be projected in first person') end")
        mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        self.assertGreater(len(lua.globals().ops),0)
        self.assertAlmostEqual(lua.globals().ops[1][1],1070)
    def test_first_person_uses_camera_centre_over_third_person_hub_reticle(self):
        lua,mod=self.addon()
        lua.execute("HD2Data.aim=function() return {aiming=false,screen={x=50,y=50}} end")
        mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        self.assertAlmostEqual(lua.globals().ops[1][1],1070)
    def test_toggle_off_restores_original_waist_projection(self):
        lua,mod=self.addon();mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        lua.execute('stingray.HelldiverPOVHUD.active=false;stingray.HelldiverPOVHUD.frame=2')
        mod.on_update(lua.table(),.04)
        self.assertAlmostEqual(lua.globals().ops[1][1],680)
    def test_first_person_respects_custom_aim_offsets_and_screen_limits(self):
        lua,mod=self.addon();ctx=lua.eval('{settings={aim_offset_x=30,aim_offset_y=20,scale=2}}')
        mod.on_enable(ctx);mod.on_update(ctx,.016)
        self.assertAlmostEqual(lua.globals().ops[1][1],990)
        ctx.settings.aim_offset_x=500;ctx.settings.aim_offset_y=500;mod.on_setting(ctx)
        lua.execute('stingray.HelldiverPOVHUD.frame=2');mod.on_update(ctx,.04)
        for tri in lua.globals().ops.values():
            for i in [1,3,5]:self.assertLessEqual(tri[i],1920)
            for i in [2,4,6]:self.assertLessEqual(tri[i],1080)
    def test_scope_and_fade_keep_screen_anchor_until_actual_camera_is_released(self):
        lua,mod=self.addon()
        lua.execute('stingray.HelldiverPOVHUD.scoped=true')
        mod.on_enable(lua.table());mod.on_update(lua.table(),.016)
        self.assertAlmostEqual(lua.globals().ops[1][1],1070)
        lua.execute('stingray.HelldiverPOVHUD.active=false;stingray.HelldiverPOVHUD.scoped=false;stingray.HelldiverPOVHUD.frame=2')
        mod.on_update(lua.table(),.04);self.assertAlmostEqual(lua.globals().ops[1][1],680)
if __name__=='__main__':unittest.main(verbosity=2)
