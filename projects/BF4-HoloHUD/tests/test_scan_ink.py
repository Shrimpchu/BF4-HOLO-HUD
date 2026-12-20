import unittest

from test_hud import MOCK, runtime


class ScanInkTests(unittest.TestCase):
    def setUp(self):
        self.lua, self.api = runtime()
        self.lua.execute(MOCK)
        self.pose = self.lua.eval("{x=0,y=0,depth=.15,crt_height=1,crt_gain=1,crt_bloom=0,crt_ignition=1}")
        self.view = self.api.core.snapshot(self.lua.eval("player(28,6)"), None)
        self.view.mode = self.lua.eval("{kind='fire',value=1}")
        self.view.ammo_red = True
        self.view.reload_prompt = True
        self.view.blink_alpha = .65
        self.view.mode_alpha = .8

    def frame(self, edge, mode):
        self.pose.crt_phase = edge / 88
        target = self.lua.globals()
        if mode == 'reload':
            self.api.render.draw_reload(target.reloadcanvas,self.view,self.pose,1,1)
            return list(target.reload_ops.values())
        if mode:
            self.api.render.draw_mode(target.textcanvas,self.view,self.pose,1,1)
            return list(target.mode_ops.values())
        self.api.render.draw(target.canvas,self.view,self.pose,1,1)
        return list(target.ops.values())

    def test_cut_crosses_only_the_local_strokes_and_preserves_warning_alpha(self):
        # Numbers, Chinese mode text and the above-panel reload hint share the sweep.
        for mode,edge,rgb,alpha,wrap in [(False,26,246,240,0),(True,44,225,192,0),
                                         ('reload',74,246,156,-88)]:
            ops = self.frame(edge,mode)
            dim = [t for t in ops if t[7]==int(rgb*.38) and t[10]==alpha]
            self.assertTrue(dim)
            self.assertTrue(any(t[7]==rgb and t[10]==alpha for t in ops))
            for t in dim:
                for i in (1,3,5):
                    perspective = 1-.15*(204/1.15-t[i])/204
                    y = 44+(t[i+1]-44)/perspective
                    self.assertGreaterEqual(y,edge+wrap-1.55-1e-7)
                    self.assertLessEqual(y,edge+wrap+1e-7)

    def test_glyph_area_and_original_brightness_return_after_passage(self):
        def area(t):
            return abs((t[3]-t[1])*(t[6]-t[2])-(t[5]-t[1])*(t[4]-t[2]))/2
        def coverage(edge):
            visible=[t for t in self.frame(edge,True) if t[10]==192]
            return sum(map(area,visible)), sum(area(t) for t in visible if t[7]!=225)
        before = coverage(28)
        during = coverage(44)
        after = coverage(55)
        self.assertGreater(during[1],0)
        self.assertEqual(before[1],0)
        self.assertEqual(after[1],0)
        self.assertAlmostEqual(before[0],during[0],places=5)
        self.assertAlmostEqual(before[0],after[0],places=5)

    def test_dense_readouts_keep_canvas_size_across_scan_positions(self):
        self.view.rounds,self.view.reserve,self.view.health=8888,88888,888
        self.view.grenades,self.view.stims=88,88
        self.lua.globals().r,self.lua.globals().p,self.lua.globals().v=self.api.render,self.pose,self.view
        self.lua.execute("""
        local function mk() return {n=0,begin=function(c)c.n=0 end,triangle=function(c)c.n=c.n+1 end,finish=function()end,clear=function(c)c.n=0 end} end
        local c_main,c_mode,c_rel=mk(),mk(),mk()
        for _,label in ipairs({'集束炸弹','高爆反坦','半自动','8888 RPM'}) do
            v.mode={kind='ammo',label=label}
            for i=0,176 do
                p.crt_phase=i/176
                r.draw_mode(c_mode,v,p,1,1);assert(c_mode.n<=r.MODE_BUDGET,c_mode.n)
                r.draw_reload(c_rel,v,p,1,1);assert(c_rel.n<=r.RELOAD_BUDGET,c_rel.n)
                if label=='半自动' then r.draw(c_main,v,p,1,1);assert(c_main.n<=r.MAIN_BUDGET,c_main.n) end
            end
        end
        """)

    def test_independent_switches_and_density(self):
        state,config=self.lua.table(),self.lua.table()
        for scan,raster,count in [(False,True,1),(True,False,40),(True,True,40),(False,False,21)]:
            config.scan_enabled,config.raster_enabled,config.raster_count=scan,raster,count
            self.api.render.crt(state,self.pose,0,'avatar',1,config)
            rows=self.frame(26,False)
            self.assertEqual(sum(t[7]==12 and t[8]==12 and t[10]>0 for t in rows),2*count if raster else 0)
            self.assertEqual(any(t[7]==int(246*.38) and t[8]==38 and t[10]>0 for t in rows),scan)
            self.assertAlmostEqual(self.pose.crt_height,.035)
            text=self.frame(44,True)
            self.assertEqual(any(t[7]==int(225*.38) and t[10]>0 for t in text),scan)

    def test_speed_changes_preserve_phase(self):
        state,config=self.lua.table(),self.lua.table()
        def phase(t,speed):
            config.scan_speed=speed
            self.api.render.crt(state,self.pose,t,'avatar',1,config)
            return self.pose.crt_phase
        self.assertEqual(phase(0,1),0)
        self.assertAlmostEqual(phase(.45,4),.2)
        self.assertAlmostEqual(phase(.5625,.25),.4)
        self.assertAlmostEqual(phase(1.4625,.25),.5)
