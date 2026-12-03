import unittest

from test_hud import MOCK, runtime


class CRTTests(unittest.TestCase):
    def setUp(self):
        self.lua, self.mod = runtime(main=True)
        self.lua.execute(MOCK)
        self.ctx = self.lua.eval("{settings={sway=0,hud_hz=30,data_hz=10}}")
        self.mod.on_enable(self.ctx)

    def frame(self, dt):
        self.mod.on_update(self.ctx, dt)
        return self.lua.globals().ops

    @staticmethod
    def height(ops):
        return ops[1][6] - ops[1][2]  # left side of the projected backing

    def test_aperture_and_static_raster(self):
        first = self.frame(.04)
        low, high, count = first[1][2], first[1][6], len(first)
        opening = self.frame(.4)
        self.assertLess(opening[1][2], low)
        self.assertGreater(opening[1][6], high)
        settled = self.frame(.8)
        self.assertAlmostEqual(low + high, settled[1][2] + settled[1][6])
        self.assertEqual(len(settled), count)
        def raster(ops):
            return [tuple(row[i] for i in range(1,11)) for row in ops.values()
                    if row[7]==row[8]==row[9]==12 and row[10]>0]
        later = self.frame(2.25 + .25)
        self.assertEqual(len(raster(settled)),42)
        self.assertEqual(raster(later),raster(settled))
        self.assertEqual(self.height(later), self.height(settled))

    def test_menu_camera_weapon_and_data_recovery_do_not_reignite(self):
        self.frame(.04)
        full = self.height(self.frame(1.1))
        self.lua.execute("stingray.Window={show_cursor=function() return true end}")
        self.assertEqual(len(self.frame(.11)), 0)
        self.lua.execute("stingray.Window=nil; p.weapon.entity=101; ready=false")
        self.assertEqual(len(self.frame(.11)), 0)
        self.lua.execute("ready=true;HD2Data.aim=function() return {aiming=true} end")
        self.assertAlmostEqual(self.height(self.frame(.11)), full)

    def test_respawn_same_id_and_new_mission_replay(self):
        small = self.height(self.frame(.04))
        for end, start in [("p.alive=false", "p.alive=true"),
                           ("HD2Data.mission=function() return {in_mission=false} end",
                            "HD2Data.mission=function() return {in_mission=true,epoch=epoch} end")]:
            self.assertGreater(self.height(self.frame(1.1)), small * 20)
            self.lua.execute(end)
            self.assertEqual(len(self.frame(.11)), 0)
            self.lua.execute(start)
            self.assertAlmostEqual(self.height(self.frame(.11)), small)
        self.frame(1.1)
        self.lua.execute("p.entity=77")
        self.assertAlmostEqual(self.height(self.frame(.11)), small)
