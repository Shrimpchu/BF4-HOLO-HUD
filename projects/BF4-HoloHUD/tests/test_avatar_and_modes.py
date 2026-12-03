from pathlib import Path
import unittest

from test_hud import MOCK, ROOT, runtime


AVATAR_MOCK = MOCK + '''
AVATAR_RES = 'content/fac_helldivers/cha_avatar/avatar_helldiver'
avatar_units = {
    [101] = {alive=true, sm=true, x=0, y=0, z=0, l9=0, l14=36},
}
local orig_units_by_resource = stingray.World.units_by_resource
stingray.World.units_by_resource = function(w, res)
    if res == AVATAR_RES then
        local out = {}
        for id in pairs(avatar_units) do out[#out+1] = id end
        return out
    end
    return orig_units_by_resource(w, res)
end
stingray.Unit.alive = function(u)
    local a = avatar_units[u]
    if a then return a.alive end
    return true
end
stingray.Unit.has_animation_state_machine = function(u)
    local a = avatar_units[u]
    if a then return a.sm end
    return true
end
local orig_world_pos = stingray.Unit.world_position
stingray.Unit.world_position = function(u, node)
    local a = avatar_units[u]
    if a then return {x=a.x, y=a.y, z=a.z} end
    return orig_world_pos(u, node)
end
stingray.Unit.animation_get_state = function(u)
    local a = avatar_units[u]
    if not a then return end
    if a.err then error('anim state error') end
    local st = {}
    for i=1,22 do st[i] = 0 end
    st[9] = a.l9
    st[14] = a.l14
    return unpack(st)
end
'''


class AvatarAndModeTests(unittest.TestCase):
    def setup_main(self):
        lua, mod = runtime(main=True)
        lua.execute(AVATAR_MOCK)
        ctx = lua.eval("{settings={sway=0,hud_hz=30,data_hz=10}}")
        mod.on_enable(ctx)
        return lua, mod, ctx

    @staticmethod
    def height(ops):
        return ops[1][6] - ops[1][2]

    def test_hellpod_hides_hud_and_exit_starts_crt_boot_with_bound_mode(self):
        lua, mod, ctx = self.setup_main()
        lua.execute((ROOT / 'src/weapon_data.lua').read_text(encoding='utf-8') + '\nWD = WeaponData')
        # Mock network weapon binding for primary weapon (7bfb2e06 has carry 'k' and fire_mode)
        lua.execute('''
        avatar_units[101].l14 = 17
        avatar_units[101].l9 = 0
        p.weapon = {entity=7, slot='support', ammo_type='magazine', rounds=10, capacity=10, mags=5}
        p.loadout = {support={entity=7, held=true, rounds=10}}
        stingray.Network = {
            game_session = function() return 1 end,
            peer_id = function() return 'abc' end,
            object_info = function()
                local f = {}
                for _, r in pairs(WD.roles) do f[#f+1] = {id=r.id} end
                return {fields=f}
            end,
        }
        local wt = nil
        for _, t in ipairs(WD.types) do if t.id == '7bfb2e06' then wt = t break end end
        stingray.GameSession = {
            in_session = function() return true end,
            objects_owned_by = function() return {99} end,
            game_object_exists = function(s, id) return id == 99 end,
            game_object_is_type = function(s, id, name) return id == 99 and name == wt.name end,
            game_object_field = function(s, id, fname)
                if fname == WD.roles.carry.name then return 4 end
                if fname == WD.roles.owner.name then return 'abc' end
                if fname == WD.roles.rounds.name or fname == WD.roles.slot0.name then return 10 end
                if fname == WD.roles.selected.name then return 0 end
                if fname == WD.roles.chamber.name then return true end
                if fname == WD.roles.fire_mode.name then return 1 end
                if fname == WD.roles.options.name then return 0 end
            end,
        }
        ''')
        mod.on_disable()
        mod.on_enable(ctx)
        # Re-fetch mod on_update: while in hellpod (l14=17), 0 primitives drawn
        for _ in range(5):
            mod.on_update(ctx, .04)
            self.assertEqual(len(lua.globals().ops), 0)
            self.assertEqual(len(lua.globals().mode_ops), 0)
        # Also test l9=299 reinforcement pod
        lua.execute('avatar_units[101].l14 = 36; avatar_units[101].l9 = 299')
        mod.on_update(ctx, .04)
        self.assertEqual(len(lua.globals().ops), 0)
        # Exit hellpod -> HUD appears with CRT boot (small initial height)
        lua.execute('avatar_units[101].l9 = 0')
        mod.on_update(ctx, .04)
        ops = lua.globals().ops
        self.assertGreater(len(ops), 0)
        small = self.height(ops)
        # Mode text fades in over 0.25s and is already bound without waiting for a rescan
        mod.on_update(ctx, .30)
        visible_modes = [o for o in lua.globals().mode_ops.values() if o[10] > 0]
        self.assertGreater(len(visible_modes), 0)
        # Expands to full height
        mod.on_update(ctx, .80)
        full = self.height(lua.globals().ops)
        self.assertGreater(full, small * 20)

    def test_exosuit_hides_hud_without_reticle_fallback_and_reboots_on_exit(self):
        lua, mod, ctx = self.setup_main()
        mod.on_update(ctx, .04)
        mod.on_update(ctx, 1.1)
        full = self.height(lua.globals().ops)
        self.assertGreater(full, 0)

        for mech_state in (25, 26):
            # Make waist projection fail inside mech; HUD must still stay hidden, never fall back to reticle
            lua.execute(f'''
            avatar_units[101].l14 = {mech_state}
            local orig_w2s = stingray.Camera.world_to_screen
            saved_w2s = saved_w2s or orig_w2s
            stingray.Camera.world_to_screen = function() return {{x=0,y=0,z=-1}} end
            ''')
            for _ in range(3):
                mod.on_update(ctx, .04)
                self.assertEqual(len(lua.globals().ops), 0)
                self.assertEqual(len(lua.globals().mode_ops), 0)
            # Exit mech -> HUD reopens with CRT boot animation
            lua.execute('avatar_units[101].l14 = 36; stingray.Camera.world_to_screen = saved_w2s')
            mod.on_update(ctx, .04)
            ops = lua.globals().ops
            self.assertGreater(len(ops), 0)
            self.assertLess(self.height(ops), full * .2)
            mod.on_update(ctx, 1.1)
            self.assertAlmostEqual(self.height(lua.globals().ops), full)

    def test_emplacement_hides_and_reboots_on_exit(self):
        lua, mod, ctx = self.setup_main()
        mod.on_update(ctx, .04)
        mod.on_update(ctx, 1.1)
        full = self.height(lua.globals().ops)
        for emp_state in (21, 22, 23, 27, 86, 87, 88):
            lua.execute(f'avatar_units[101].l14 = {emp_state}')
            mod.on_update(ctx, .04)
            self.assertEqual(len(lua.globals().ops), 0)
            lua.execute('avatar_units[101].l14 = 36')
            mod.on_update(ctx, .04)
            self.assertGreater(len(lua.globals().ops), 0)
            self.assertLess(self.height(lua.globals().ops), full * .2)
            mod.on_update(ctx, 1.1)

    def test_coop_unit_isolation_and_vertical_drop_slack(self):
        lua, mod, ctx = self.setup_main()
        # Teammate at (10, 0, 0) is in mech (25), local player at (0, 0, 0) is on foot (36)
        lua.execute('avatar_units[202] = {alive=true, sm=true, x=10, y=0, z=0, l9=0, l14=25}')
        mod.on_update(ctx, .04)
        self.assertGreater(len(lua.globals().ops), 0)
        # Swap: local player enters mech, teammate on foot -> HUD hides
        lua.execute('avatar_units[101].l14 = 25; avatar_units[202].l14 = 36')
        mod.on_update(ctx, .04)
        self.assertEqual(len(lua.globals().ops), 0)
        # Vertical lag (dz = 4) during orbital drop still matches local player in hellpod
        lua.execute('avatar_units[101].l14 = 17; avatar_units[101].z = 4; avatar_units[202] = nil')
        mod.on_update(ctx, .26)
        self.assertEqual(len(lua.globals().ops), 0)

    def test_fail_open_when_anim_state_errors_or_missing_unit(self):
        lua, mod, ctx = self.setup_main()
        lua.execute('avatar_units[101].err = true')
        mod.on_update(ctx, .04)
        self.assertGreater(len(lua.globals().ops), 0)

        lua2, mod2 = runtime(main=True)
        lua2.execute(AVATAR_MOCK)
        lua2.execute('avatar_units = {}')
        ctx2 = lua2.eval("{settings={sway=0,hud_hz=30,data_hz=10}}")
        mod2.on_enable(ctx2)
        mod2.on_update(ctx2, .04)
        self.assertGreater(len(lua2.globals().ops), 0)

    def test_slot0_with_carry_matches_despite_duplicate_rounds_or_heat(self):
        lua, api = runtime()
        lua.execute(MOCK)
        lua.globals().api = api
        # Create a slot=0 weapon WITH 'k' (carry) role
        lua.execute('''
        raw = {carry=4, owner='abc', floor=32767, rounds=28, chamber=true, fire_mode=1, options=0}
        t0 = {id='test_slot0_carry', name='t0_carry', slot=0, roles='cfjkmnqrtuxy'}
        api.data.types = {t0}
        local N = {
            game_session = function() return 1 end,
            peer_id = function() return 'abc' end,
            object_info = function()
                local f = {}
                for _, r in pairs(api.data.roles) do f[#f+1] = {id=r.id} end
                return {fields=f}
            end,
        }
        local G = {
            in_session = function() return true end,
            objects_owned_by = function() return {99} end,
            game_object_exists = function(s, id) return id == 99 end,
            game_object_is_type = function(s, id, name) return id == 99 and name == 't0_carry' end,
            game_object_field = function(s, id, fname)
                for k, r in pairs(api.data.roles) do
                    if r.name == fname then return raw[k] end
                end
            end,
        }
        reader = api.modes.new({Network=N, GameSession=G})
        p.loadout = {
            primary = {entity=7, held=true, rounds=28, ammo_type='magazine'},
            secondary = {entity=8, held=false, rounds=28, ammo_type='magazine'},
        }
        ''')
        d = None
        for i in range(4):
            d, status = lua.globals().reader.read(lua.globals().reader, lua.globals().p, i * .1, '26568081', 'p')
            if d is not None:
                break
        self.assertEqual(status, 'matched')
        self.assertEqual(d.fire.value, 1)

        # Also verify two heat weapons with 'k' carry match immediately
        lua.execute('''
        reader:reset()
        t0.roles = 'cfhjkmnoqtuxy'
        raw.heat = 0.25
        p.weapon = {entity=17, slot='primary', ammo_type='heat', heat={value=0.25, max=1, frac=0.25, sinks=2}}
        p.loadout = {
            primary = {entity=17, held=true, ammo_type='heat'},
            secondary = {entity=18, held=false, ammo_type='heat'},
        }
        ''')
        d = None
        for i in range(4):
            d, status = lua.globals().reader.read(lua.globals().reader, lua.globals().p, i * .1, '26568081', 'p')
            if d is not None:
                break
        self.assertEqual(status, 'matched')
        self.assertEqual(d.fire.value, 1)

    def test_weapon_switch_clears_backoff_and_1024_budget_resolves_fast(self):
        lua, api = runtime()
        lua.execute(MOCK)
        lua.globals().api = api
        # Populate many owned junk objects and a slot=0 weapon with carry
        lua.execute('''
        local real_t = nil
        for _, t in ipairs(api.data.types) do
            if t.slot == 0 and t.roles:find('k', 1, true) and t.roles:find('r', 1, true) and t.roles:find('f', 1, true) then
                real_t = t; break
            end
        end
        assert(real_t)
        target_type = real_t
        ids = {}
        for i = 1000, 1040 do ids[#ids+1] = i end
        ids[#ids+1] = 99
        local N = {
            game_session = function() return 1 end,
            peer_id = function() return 'abc' end,
            object_info = function()
                local f = {}
                for _, r in pairs(api.data.roles) do f[#f+1] = {id=r.id} end
                return {fields=f}
            end,
        }
        local G = {
            in_session = function() return true end,
            objects_owned_by = function() return ids end,
            game_object_exists = function(s, id) return true end,
            game_object_is_type = function(s, id, name) return id == 99 and name == target_type.name end,
            game_object_field = function(s, id, fname)
                if id ~= 99 then return nil end
                if fname == api.data.roles.carry.name then return 4 end
                if fname == api.data.roles.owner.name then return 'abc' end
                if fname == api.data.roles.floor.name then return 32767 end
                if fname == api.data.roles.rounds.name then return 28 end
                if fname == api.data.roles.chamber.name then return true end
                if fname == api.data.roles.fire_mode.name then return 2 end
            end,
        }
        reader = api.modes.new({Network=N, GameSession=G})
        -- First trigger unmatched-weapon backoff on weapon entity 77
        p.weapon = {entity=77, slot='secondary', ammo_type='magazine', rounds=15, capacity=15, mags=3}
        p.loadout = {secondary={entity=77, held=true, rounds=15}}
        ''')
        r = lua.globals().reader
        # Exhaust classification for weapon 77 so it hits unmatched-weapon (next_scan = t + 2)
        for i in range(15):
            _, st = r.read(r, lua.globals().p, i * .1, '26568081', 'p')
            if st == 'unmatched-weapon':
                break
        self.assertEqual(st, 'unmatched-weapon')
        # Immediately switch to weapon 7 on the very next sample -> must NOT hit retry-backoff
        lua.execute('''
        p.weapon = {entity=7, slot='primary', ammo_type='magazine', rounds=28, capacity=30, mags=6}
        p.loadout = {primary={entity=7, held=true, rounds=28}}
        ''')
        d, st = r.read(r, lua.globals().p, .5, '26568081', 'p')
        self.assertNotEqual(st, 'retry-backoff')
        # Should resolve quickly under 1024 budget
        samples = 1
        while d is None and samples < 20:
            samples += 1
            d, st = r.read(r, lua.globals().p, .5 + samples * .1, '26568081', 'p')
        self.assertEqual(st, 'matched')
        self.assertEqual(d.fire.value, 2)
        self.assertLess(samples, 10)

    def test_follow_motion_off_fixes_hud_without_tracking_or_sway(self):
        lua, mod, ctx = self.setup_main()
        lua.execute('''
        ctx_static = {settings={follow_motion=false, sway=2, scale=1, offset_x=180, offset_y=-110, hud_hz=30, data_hz=10}}
        stingray.World.units_by_resource = function(w, res)
            if res == AVATAR_RES then return {101} end
            error('must not project camera when follow_motion is false')
        end
        ''')
        ctx_static = lua.globals().ctx_static
        mod.on_disable()
        mod.on_enable(ctx_static)
        mod.on_update(ctx_static, .04)
        mod.on_update(ctx_static, 1.1)
        base_tri = tuple(lua.globals().ops[1][i] for i in range(1, 7))

        # Move player, fire shots, and toggle aiming: HUD must remain completely stationary
        lua.execute('''
        p.position = {x=5, y=3, z=2}
        p.weapon.rounds = 15
        HD2Data.aim = function() return {aiming=true, screen={x=1400, y=700}, camera={x=5,y=0,z=3}} end
        ''')
        mod.on_update(ctx_static, .04)
        mod.on_update(ctx_static, .04)
        moved_tri = tuple(lua.globals().ops[1][i] for i in range(1, 7))
        for a, b in zip(base_tri, moved_tri):
            self.assertAlmostEqual(a, b, places=5)

        # Verify screen clamping for extreme offsets
        lua_m, api_m = runtime()
        m = api_m.motion.new()
        pose, ok = m.update(m, lua_m.eval('{x=960,y=540}'), None, False, 10, 'p', .016, lua_m.eval('{w=1920,h=1080}'),
                            lua_m.eval('{follow_motion=false, sway=2, scale=1, offset_x=9999, offset_y=-9999}'))
        self.assertTrue(ok)
        self.assertEqual(pose.depth, .15)
        self.assertLessEqual(pose.x + 204, 1920 - 24)
        self.assertGreaterEqual(pose.y - 25, 24)
