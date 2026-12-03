import unittest

from test_port import FIXTURE, ROOT, ORDER, runtime


class CRTTests(unittest.TestCase):
    def test_first_visible_frame_reinforcement_and_transient_read_loss(self):
        lua, api = runtime()
        lua.globals().K = api
        lua.execute(FIXTURE)
        code = "\n".join((ROOT / "src" / (n + ".lua")).read_text(encoding="utf-8-sig") for n in ORDER)
        # Observe the actual render entry, after the engine adapters validated a drawable pose.
        observe = """
        local original=Render.draw
        Render.draw=function(c,v,p,...)
            height=p.crt_height; phase=p.crt_phase
            return original(c,v,p,...)
        end
        """
        mod = lua.execute(code + "\n" + observe + (ROOT / "src/main.lua").read_text(encoding="utf-8-sig"))
        mod.on_enable(lua.eval("{bridge=B}"))
        def frame(dt):
            lua.globals().height = None
            mod.on_update(dt)
            mod.on_render()
            return lua.globals().height
        self.assertAlmostEqual(frame(.11), .035)
        self.assertEqual(frame(1.2), 1)
        phase = lua.globals().phase
        self.assertEqual(frame(2.5), 1)
        self.assertNotEqual(lua.globals().phase, phase)
        lua.execute("snapshot.status=5")
        self.assertIsNone(frame(.11))
        lua.execute("snapshot.status=10")
        self.assertEqual(frame(.11), 1)
        lua.execute("snapshot.life=2")
        self.assertIsNone(frame(.11))
        lua.execute("snapshot.life=0")
        self.assertAlmostEqual(frame(.11), .035)
        mod.on_disable()
