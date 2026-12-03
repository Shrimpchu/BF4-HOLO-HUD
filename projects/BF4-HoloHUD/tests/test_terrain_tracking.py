"""Regression tests for the waist HUD during transient terrain projection failures."""
import unittest

from test_hud import MOCK, runtime


class TerrainTrackingTests(unittest.TestCase):
    def setup_addon(self):
        lua, mod = runtime(main=True)
        lua.execute(MOCK)
        lua.execute("""
            projected_depth=1
            projected_shift=0
            world=1
            live=player()
            stingray.Application.main_world=function() return world end
            stingray.Camera.world_to_screen=function(camera, v)
                return {x=500+v.x*10+projected_shift,y=500-v.z*10,z=projected_depth}
            end
            HD2Data.player=function() return live end
        """)
        ctx = lua.eval('{settings={data_hz=1,hud_hz=60,sway=0}}')
        mod.on_enable(ctx)
        return lua, mod, ctx

    def test_running_anchor_can_move_between_ammo_samples(self):
        lua, mod, ctx = self.setup_addon()
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 680)
        lua.execute('live.position.x=3')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 710)
        self.assertEqual(lua.globals().p.position.x, 0)

    def test_behind_camera_and_single_large_jump_do_not_clear_the_hud(self):
        lua, mod, ctx = self.setup_addon()
        mod.on_update(ctx, .02)
        lua.execute('projected_shift=10000')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 680)
        lua.execute('projected_depth=-1')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 680)
        self.assertEqual(lua.globals().clears, 0)
        lua.execute('projected_depth=1;projected_shift=0;live.position.x=1')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 690)

    def test_persistent_projection_failure_falls_back_and_recovers_without_clearing(self):
        lua, mod, ctx = self.setup_addon()
        mod.on_update(ctx, .02)
        lua.execute('projected_shift=300')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 680)
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 980)
        lua.execute('projected_depth=-1')
        mod.on_update(ctx, .19)
        self.assertEqual(lua.globals().ops[1][1], 1070)
        lua.execute('projected_depth=1')
        mod.on_update(ctx, .02)
        self.assertEqual(lua.globals().ops[1][1], 1070)
        mod.on_update(ctx, .13)
        self.assertEqual(lua.globals().ops[1][1], 980)
        self.assertEqual(lua.globals().clears, 0)

    def test_missing_ammo_snapshot_only_holds_for_verified_live_avatar(self):
        lua, mod, ctx = self.setup_addon()
        lua.execute('HD2Data.player_ammo=function() if not ammo_missing then return p end end')
        mod.on_update(ctx, .02)
        lua.execute('ammo_missing=true;live.position.x=1')
        mod.on_update(ctx, 1.0)
        self.assertEqual(lua.globals().ops[1][1], 690)
        lua.execute('ammo_missing=false;p.weapon.rounds=20')
        mod.on_update(ctx, .11)
        self.assertEqual(lua.globals().clears, 0)
        lua.execute('ammo_missing=true')
        mod.on_update(ctx, 1.0)
        mod.on_update(ctx, .31)
        self.assertEqual(len(lua.globals().ops), 0)

    def test_a_dead_avatar_clears_even_during_a_missing_ammo_snapshot(self):
        lua, mod, ctx = self.setup_addon()
        mod.on_update(ctx, .02)
        lua.execute('HD2Data.player_ammo=function() end')
        mod.on_update(ctx, 1.0)
        self.assertGreater(len(lua.globals().ops), 0)
        lua.execute("live.life='dead'")
        mod.on_update(ctx, .02)
        self.assertEqual(len(lua.globals().ops), 0)

    def test_old_anchor_cannot_cross_world_or_avatar_change(self):
        for transition in ('world=2', 'live.entity=99'):
            with self.subTest(transition=transition):
                lua, mod, ctx = self.setup_addon()
                mod.on_update(ctx, .02)
                lua.execute(transition + ';projected_depth=-1')
                mod.on_update(ctx, .02)
                self.assertEqual(len(lua.globals().ops), 0)

    def test_camera_search_rejects_a_nearer_candidate_with_invalid_projection(self):
        lua, api = runtime()
        lua.execute(MOCK)
        lua.execute("""
            scans=0
            stingray.World.units_by_resource=function() scans=scans+1;return {88,89} end
            stingray.Unit.camera=function(unit) return unit end
            stingray.Camera.world_position=function(camera)
                return {x=camera==88 and 0 or .5,y=-3,z=1}
            end
            stingray.Camera.world_to_screen=function(camera)
                return {x=500,y=500,z=camera==88 and -1 or 1}
            end
        """)
        projection = api.projection.new(lua.globals().stingray)
        aim = lua.eval('{camera={x=0,y=-3,z=1}}')
        point = projection.project(projection, lua.globals().p, aim, lua.globals().screen, 0)
        self.assertEqual(point.x, 500)
        self.assertEqual(projection.camera, 89)
        projection.project(projection, lua.globals().p, aim, lua.globals().screen, .5)
        self.assertEqual(lua.globals().scans, 1)
