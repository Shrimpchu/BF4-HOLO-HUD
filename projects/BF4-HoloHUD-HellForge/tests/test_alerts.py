"""Shared ammo/heat/render regressions from the original HUD."""
import unittest
from test_kernel import runtime,MOCK
class AlertTests(unittest.TestCase):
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

