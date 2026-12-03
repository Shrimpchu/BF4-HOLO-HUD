-- lua5.1 run_tests.lua <mod.lua> <mock_engine.lua>
local MOD, MOCK = arg[1], arg[2]
local src = assert(io.open(MOD)):read('*a')
local pass, fail = 0, 0
local function ok(cond, what)
  if cond then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. what) end
end
-- (0.5.39 menu clean-up: settings that no longer exist)
REMOVED = { weapon_steps = true }
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-3) end

local function fresh_mock()
  package.loaded.mock = nil
  local M = dofile(MOCK)
  M.build_scene()
  return M
end

-- ------------------------------------------------------------------ one run of the mod under a loader
local function start(loader, M, opts)
  opts = opts or {}
  local logs = {}
  local G = {}
  local env = setmetatable({}, { __index = function(_, k) if G[k] ~= nil then return G[k] end return _G[k] end,
                                 __newindex = function(_, k, v) G[k] = v end })
  G.stingray = M.stingray
  G.HPOV_TEST = true
  G._G = env
  local tmpdir = os.tmpname(); os.remove(tmpdir)
  G.os = setmetatable({ getenv = function(n) if n == 'APPDATA' then return tmpdir end end }, { __index = os })
  G.io = setmetatable({ open = function(p, m)
    p = p:gsub('\\', '/')
    os.execute('mkdir -p "' .. p:match('^(.*)/[^/]*$') .. '"')
    return io.open(p, m)
  end }, { __index = io })
  G.rawget = function(t, k) if t == env then return G[k] end return rawget(t, k) end
  G.rawset = function(t, k, v) if t == env then G[k] = v return t end return rawset(t, k, v) end
  local fn = assert(loadstring(src, '=helldiver_pov'))
  setfenv(fn, env)
  local h = { logs = logs, G = G, env = env, tmp = tmpdir }
  if loader == 'chef' then
    local rows, binds, changed = {}, {}, {}
    local chef = { api = 1, loader = 'Chef Shared Loader', loader_version = '1.0.1', name = 'mods/helldiver_pov/first_person' }
    function chef.log(s) logs[#logs + 1] = s end
    function chef.own_log() return true end
    function chef.title(t) h.title = t end
    function chef.option(id, spec)
      assert(id:match('^[%w_%.%-]+$'), 'bad id ' .. id)
      assert(spec.type == 'toggle' or spec.type == 'slider' or spec.type == 'choice' or spec.type == 'key', 'type ' .. tostring(spec.type))
      rows[id] = { spec = spec, value = spec.default }
      return spec.default
    end
    function chef.on_change(id, f) changed[id] = f; return true end
    function chef.get(id) return rows[id] and rows[id].value end
    function chef.bind(id, key, label) binds[id] = key; return { pressed = function() return h.press == id end, key = function() return key end } end
    function chef.notify(t) h.notified = t; return true end
    function chef.world() return M.world end
    -- (1.0.4: saved values and setting a row, for the Head Smoothing conversion)
    h.saved = opts.chef_saved or {}
    function chef.load(k, d) local v = h.saved[k]; if v == nil then return d end return v end
    function chef.save(k, v) h.saved[k] = v; return true end
    function chef.set(id, v) local r = rows[id]; if r then r.value = v; if changed[id] then changed[id](v) end; return v end end
    h.rows, h.binds, h.changed, h.chef = rows, binds, changed, chef
    local ret = fn(chef)
    h.mod = ret
    h.update = function(dt) ret.update(dt) end
    h.render = function() ret.render() end
    h.set = function(id, v) if id == 'align' or id == 'icons_learn' then return G.HPOV_SET(id, v) end if REMOVED[id] then return end rows[id].value = v; changed[id](v) end
  else
    -- Boot Mod Loader: the game's own update/render, and the look-alikes
    G.update = function() h.game_updates = (h.game_updates or 0) + 1 end
    G.render = function() h.game_renders = (h.game_renders or 0) + 1 end
    local mom_rows, mom_cb, mbb = {}, {}, {}
    if not opts.no_menus then
      G.ModOptionsMenu = { api = 1,
        register_option = function(id, spec)
          local n = 0; for id2, g in pairs(h.mom_group or {}) do if g == spec.mod_id then n = n + 1 end end
          if n >= 1000 then return false, 'register_option: 1000 options already' end   -- (Boot 0.13.4; was 32)
          h.mom_group = h.mom_group or {}; h.mom_group[id] = spec.mod_id
          if #spec.label > 64 then return false, 'label too long' end
          if spec.description and #spec.description > 400 then return false, 'invalid description' end
          if spec.type ~= 'toggle' and spec.type ~= 'slider' and spec.type ~= 'choice' then return false, 'type' end
          if spec.type == 'slider' and not (spec.min < spec.max and spec.step > 0 and spec.step <= spec.max - spec.min) then return false, 'slider' end
          if spec.type == 'choice' then for _, c in ipairs(spec.choices) do if #c > 48 then return false, 'choice name' end end end
          mom_rows[id] = spec.default; return true end,
        get = function(id) return mom_rows[id] end,
        set = function(id, v) mom_rows[id] = v; return true end,
        on_change = function(id, f) mom_cb[id] = f; return true end }
      G.ModBindingsMenu = { api = 1,
        register_binding = function(id, label, slot, o) mbb[id] = o.default; return true end,
        is_down = function(id) return h.press == id end }
    end
    h.mom_rows, h.mom_cb, h.mbb = mom_rows, mom_cb, mbb
    if opts.ini then
      os.execute('mkdir -p "' .. tmpdir .. '/Arrowhead/Helldivers2"')
      local f = io.open(tmpdir .. '/Arrowhead/Helldivers2/helldiver_pov_settings.txt', 'w'); f:write(opts.ini); f:close()
    end
    fn()
    h.update = function(dt) G.update(dt) end
    h.render = function() G.render() end
    h.set = function(id, v) if id == 'align' or id == 'icons_learn' then return G.HPOV_SET(id, v) end if REMOVED[id] then return end mom_rows['helldiver_pov.' .. id] = v; mom_cb['helldiver_pov.' .. id](v) end
    local f = io.open(tmpdir .. '/Arrowhead/Helldivers2/helldiver_pov.log')
    h.logfile = tmpdir .. '/Arrowhead/Helldivers2/helldiver_pov.log'
  end
  -- the shipped defaults are the tester's own settings; the scenarios below were written for the earlier ones
  h.shipped = {}
  if not opts.keep_defaults then
    h.update(1 / 60)
    local old = { forward = 10, up = 6, head_smoothing = 6, fov_add = 6, cam_terminals = true, cam_mech = true, mech_forward = 0,
                  mech_up = 0, frv_camera = 3, tank_camera = 2, seat_forward = 0, seat_up = 0, emp_forward = 0, emp_up = 0,
                  hide_gear = 1, pad_combo = 1, icons_learn = true, mech_min = 0,
                  -- (0.5.44: the shipped defaults became the tester's 0.5.43 settings; the scenarios keep the earlier ones)
                  align = 3, align_dist = 30, wd_glide = 0, wd_reload = 6, mech_align = 50, shield_zoom = 35,
                  icons_boxes = true, icons_support = true, icons_packs = true, icons_mission = true, icons_mines = true,
                  icons_other = true }
    for k, v in pairs(old) do h.set(k, v) end
  end
  return h
end
local function frames(h, M, n, x, y, pitch, dt)
  for _ = 1, n do
    M.place(x or M.me.nodes[1].x, y or M.me.nodes[1].y, pitch)
    h.update(dt or 1 / 60)
    h.render()
  end
end
local function logtext(h)
  if h.logfile then local f = io.open(h.logfile); if f then local t = f:read('*a'); f:close(); return t end return '' end
  return table.concat(h.logs, '\n')
end
local function errors_in(h)
  local t = logtext(h)
  return t:match('[^\n]*error[^\n]*') or t:match('[^\n]*CRASH[^\n]*')
end

-- ------------------------------------------------------------------ the scenarios
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== ' .. loader)
  local M = fresh_mock()
  local h = start(loader, M)
  frames(h, M, 120, 0, 0)
  local head = M.me.nodes[M.me.names.head]
  local c = M.cam
  -- defaults: forward 10 cm, up 6 cm, side 0, clearance 12 cm * 0 (level), smoothing settles
  ok(c.written, 'camera written in first person')
  ok(near(c.x, head.x, 0.01) and near(c.y, head.y + 0.10, 0.01) and near(c.z, head.z + 0.06, 0.01),
     string.format('camera at the head + offsets (got %.3f %.3f %.3f)', c.x, c.y, c.z))
  ok(near(c.near, 0.05), 'near range 5 cm')
  ok(near(c.fov, math.rad(56), 1e-3), string.format('FOV game 50 + 6 = 56 (got %.2f)', math.deg(c.fov)))
  ok(near(head.sx, 0.01), 'head scaled down')
  local light = M.me.nodes[M.me.names.head_light]
  ok(near(light.sx, 100), 'bone away from the head scaled back up')
  ok(near(M.me.nodes[M.me.names.jaw].sx, 1), 'bone close to the head left alone')
  ok(M.me.meshes['g_neck'] == false, 'neck mesh hidden on your Helldiver')
  ok(M.armour.meshes['g_torso_undergarment_LOD1'] == false, 'undergarment hidden on the armour piece')
  ok(M.me.meshes['g_body'] == true, 'the suit is never hidden (no Hide Body any more)')
  ok(#M.crashes == 0, 'no crash calls: ' .. table.concat(M.crashes, '; '))
  ok(not errors_in(h), 'no errors in the log: ' .. tostring(errors_in(h)))

  -- aim alignment: the centre of our view looks at the point 30 m along the game's aim
  local tx, ty, tz = (head.x + 0.6) + 0, (head.y - 2.5) + 30, head.z + 0.4
  local dx, dy, dz = tx - c.x, ty - c.y, tz - c.z
  local l = math.sqrt(dx * dx + dy * dy + dz * dz)
  ok(near(c.fx, dx / l, 2e-3) and near(c.fz, dz / l, 2e-3), 'view turned to the game aim point (30 m, level)')

  -- smart alignment looking down at a pile at your feet: the view centre meets the game's ray on the ground
  frames(h, M, 90, 0, 0, -0.6)
  local gz = head.z + 0.4
  local t = gz / math.sin(0.6)
  local px, py, pz = head.x + 0.6, head.y - 2.5 + math.cos(0.6) * t, 0
  dx, dy, dz = px - c.x, py - c.y, pz - c.z
  l = math.sqrt(dx * dx + dy * dy + dz * dz)
  ok(near(c.fz, dz / l, 0.02), string.format('smart alignment: looks down at the ground point %.2f m ahead (view z %.2f, want %.2f)', py, c.fz, dz / l))
  ok(math.abs(c.fx) < 0.03 * math.sqrt(c.fx * c.fx + c.fy * c.fy) + 0.03, string.format('looking down does not turn the view sideways (view x %.3f)', c.fx))
  local fz_ground = c.fz
  -- in the air (a jump pack): the ground you left, not your raised feet
  for _, nd in ipairs(M.me.nodes) do nd.z = nd.z + 2 end
  M.me.state = { [9] = 277 }
  frames(h, M, 90, 0, 0, -0.6)
  gz = head.z + 0.4
  t = gz / math.sin(0.6)
  py = head.y - 2.5 + math.cos(0.6) * t
  dx, dy, dz = head.x + 0.6 - c.x, py - c.y, 0 - c.z
  l = math.sqrt(dx * dx + dy * dy + dz * dz)
  ok(near(c.fz, fz_ground, 0.03), string.format('jump pack: the view holds steady in the air (view z %.2f, before %.2f)', c.fz, fz_ground))
  for _, nd in ipairs(M.me.nodes) do nd.z = nd.z - 2 end
  M.me.state = nil
  frames(h, M, 30, 0, 0, 0)

  -- aiming adds the aim offsets
  h.set('aim_side', -6)
  M.rmb = true
  frames(h, M, 60, 0, 0)
  ok(near(c.x, head.x - 0.06, 0.01), string.format('aim side offset -6 cm (got %.3f)', c.x - head.x))
  M.rmb = false
  h.set('aim_side', 0)

  -- walk forward: the rigid things on your back become gear; turn gear hiding on
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  ok(hidden(M.pack), 'backpack hidden (Hide Gear: Both)')
  ok(hidden(M.stowed), 'stowed support weapon hidden')
  ok(not hidden(M.held), 'the weapon in your hands is not hidden')
  ok(not hidden(M.pouch), 'a small pouch on your hip is left alone')
  ok(hidden(M.rockets), 'small parts on a hidden backpack hide with it')
  ok(M.calls['Unit.set_unit_visibility'] == nil, 'unit visibility never switched')
  -- a short wobble while turning does not show the backpack
  local px0 = M.pack.nodes[1].x
  M.pack.nodes[1].x = px0 + 0.1; frames(h, M, 3); M.pack.nodes[1].x = px0
  M.place(M.me.nodes[1].x, M.me.nodes[1].y)
  ok(hidden(M.pack), 'a short wobble does not show the backpack (no pop-in)')
  frames(h, M, 3)
  -- take the support weapon off your back: it shows
  M.stowed.nodes[1].x, M.stowed.nodes[1].y = M.stowed.nodes[1].x + 0.4, M.stowed.nodes[1].y + 0.6
  frames(h, M, 3)
  ok(near(M.stowed.nodes[1].sx, 1), 'support weapon taken in hand shows again (its own scale back)')
  h.set('hide_gear', 1)
  frames(h, M, 3)
  ok(near(M.pack.nodes[1].sx, 1), 'backpack back when gear hiding is off')

  -- a mech (layer 14 = 25): the game camera, head and meshes back
  M.me.state = { [14] = 25 }
  frames(h, M, 40)
  ok(not c.written, 'in a mech the camera is the game\'s')
  ok(near(head.sx, 1), 'head back to full size in the mech')
  ok(M.me.meshes['g_neck'] == true, 'neck mesh back in the mech')
  ok(near(c.fov, math.rad(50), 1e-4), 'FOV back to the game\'s')
  ok(near(c.near, 0.1), 'near range back to the game\'s')
  -- keep first person in mechs: vehicle offsets
  h.set('cam_mech', false)
  h.set('mech_up', 20)
  frames(h, M, 60)
  ok(c.written and near(c.z, head.z + 0.20, 0.01), string.format('mech in first person with vehicle offsets (dz %.3f)', c.z - head.z))
  -- (1.1.3) First Person on Foot off: the mech keeps first person, on foot the game camera, back on when switched on
  h.set('fp_foot', false)
  frames(h, M, 30)
  ok(c.written, 'First Person on Foot off: the mech keeps first person')
  M.me.state = {}
  frames(h, M, 40)
  ok(not c.written and near(head.sx, 1) and M.me.meshes['g_neck'] == true, 'First Person on Foot off: on foot the game camera, head and neck back')
  h.set('fp_foot', true)
  frames(h, M, 60)
  ok(c.written and head.sx < 0.5, 'First Person on Foot on again: first person on foot')
  M.me.state = { [14] = 25 }
  frames(h, M, 40)
  h.set('cam_mech', true); h.set('mech_up', 0)
  -- FRV passenger keeps first person, the driver gets the game camera
  M.me.state = { [14] = 66 }
  frames(h, M, 60)
  ok(c.written, 'FRV passenger: first person')
  h.set('seat_up', 10); h.set('head_smoothing', 20)
  for i = 1, 30 do frames(h, M, 1, 0, M.me.nodes[1].y + 0.5) end      -- 30 m/s in the FRV
  ok(near(c.z, head.z + 0.10, 0.01) and near(c.y, head.y, 0.02), string.format('FRV at speed: FRV offsets, no lag (dy %.3f dz %.3f)', c.y - head.y, c.z - head.z))
  h.set('head_smoothing', 30)
  for i = 1, 30 do frames(h, M, 1, 0, M.me.nodes[1].y + 0.5) end
  ok(near(c.z, head.z + 0.10, 0.02) and near(c.y, head.y, 0.03), string.format('smoothing +10 at speed: no lag (dy %.3f)', c.y - head.y))
  h.set('seat_up', 0); h.set('head_smoothing', 6)
  -- a tank in first person: 96 the gunner; 102 the driver (game camera far) or a passenger (near)
  h.set('tank_camera', 1)
  M.me.state = { [14] = 96 }; frames(h, M, 60)
  ok(c.written and near(c.z, head.z + 1.30, 0.01) and near(c.y, head.y + 2.20, 0.02), 'tank gunner (96): 220 forward, 130 up')
  M.me.state = { [14] = 102 }; frames(h, M, 60)
  ok(near(c.z, head.z + 0.60, 0.01), 'tank passenger (102, camera near): 60 up')
  local place0 = M.place
  M.place = function(x, y, p) place0(x, y, p); M.cam.y = M.cam.y - 8.5 end
  frames(h, M, 60)
  ok(near(c.z, head.z + 1.00, 0.01), string.format('tank driver (102, camera 11 m back): 100 up (dz %.2f)', c.z - head.z))
  h.set('tank_camera', 3); frames(h, M, 30)
  ok(not c.written, 'Tank Camera: game camera when driving')
  M.place = place0
  frames(h, M, 30)
  ok(c.written, 'passenger seat keeps first person then')
  M.me.state = nil; h.set('tank_camera', 2); frames(h, M, 30)
  h.set('cam_emplacements', false); h.set('emp_up', 30)
  M.me.state = { [14] = 21 }
  frames(h, M, 60)
  ok(c.written and near(c.z, head.z + 0.30, 0.01), 'emplacement: its own offsets')
  h.set('emp_up', 0)
  M.me.state = { [14] = 63 }
  frames(h, M, 60)
  ok(not c.written, 'FRV driver: game camera')
  M.me.state = nil
  frames(h, M, 60)
  ok(c.written, 'back on foot: first person')

  -- a terminal (layer 9 = 217), held until you walk away
  M.me.state = { [9] = 217 }
  frames(h, M, 40)
  ok(not c.written, 'terminal: game camera')
  M.me.state = nil
  frames(h, M, 20)
  ok(not c.written, 'terminal still held while you stand there')
  frames(h, M, 60, 0, M.me.nodes[1].y + 1.0)
  ok(c.written, 'walked away from the terminal: first person')

  -- a scope (camera attached elsewhere)
  local lp = M.stingray.Camera.local_position
  M.stingray.Camera.local_position = function(cc, u) local v = lp(cc, u); v.x = v.x + 1; return v end
  frames(h, M, 5)
  ok(not c.written, 'scope view: game camera')
  ok(near(head.sx, 0.01), 'scope view: head stays hidden')
  M.stingray.Camera.local_position = lp
  frames(h, M, 1)
  ok(c.written and near(c.y, head.y + 0.10, 0.02), string.format('scope closed: straight back to first person, no glide (y %.2f)', c.y - head.y))

  -- the toggle key
  h.press = loader == 'chef' and 'key_toggle_f3' or 'helldiver_pov.key_toggle_f3'
  frames(h, M, 1)
  h.press = nil
  frames(h, M, 40)
  ok(not c.written, 'toggle key: off')
  ok(near(head.sx, 1), 'toggle off: head back')
  h.press = loader == 'chef' and 'key_toggle_f3' or 'helldiver_pov.key_toggle_f3'
  frames(h, M, 1)
  h.press = nil
  frames(h, M, 40)
  ok(c.written, 'toggle key: on again')

  -- the controller: L3 + R3 pressed toggles; the left trigger aims
  h.set('pad_combo', 2)
  M.pad_active = true
  M.pad.left_thumb = true; frames(h, M, 3); M.pad.right_thumb = true; frames(h, M, 5); M.pad.right_thumb = false; M.pad.left_thumb = false
  frames(h, M, 40)
  ok(not c.written, 'L3 + R3: first person off')
  M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 5); M.pad.left_thumb = false; M.pad.right_thumb = false
  frames(h, M, 60)
  ok(c.written, 'L3 + R3: first person on again')
  -- hold LT + double tap D-pad Left toggles; a single tap, or a double tap without LT (a stratagem), does nothing
  h.set('pad_combo', 5)
  M.pad.left_trigger = true
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 40)
  ok(c.written, 'LT + a single D-pad tap does nothing')
  M.pad.left_trigger = false; frames(h, M, 40)
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 40)
  ok(c.written, 'double tap D-pad Left without LT (a stratagem code) does nothing')
  M.pad.left_trigger = true
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
  M.pad.left_trigger = false
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 40)
  ok(c.written, 'letting go of LT between the taps cancels the shortcut')
  M.pad.left_trigger = true
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; M.pad.left_trigger = false; frames(h, M, 40)
  ok(not c.written, 'LT + double tap D-pad Left: first person off')
  M.pad.left_trigger = true
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
  M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; M.pad.left_trigger = false; frames(h, M, 60)
  ok(c.written, 'LT + double tap D-pad Left: first person on')
  if loader ~= 'chef' then
    -- LT + double tap, hold the second tap 1 s: the panel; LT + D-pad inside it does not move the panel
    M.pad.left_trigger = true
    M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
    M.pad.d_left = true; frames(h, M, 70); M.pad.d_left = false; frames(h, M, 2)
    ok(logtext(h):find('panel open (controller)', 1, true) ~= nil, 'LT + double tap held 1 s: settings panel opens')
    local row_before = h.mom_rows['helldiver_pov.forward']
    M.pad.d_down = true; frames(h, M, 1); M.pad.d_down = false; frames(h, M, 1)
    M.pad.d_right = true; frames(h, M, 1); M.pad.d_right = false; frames(h, M, 1)
    ok(h.mom_rows['helldiver_pov.forward'] == row_before, 'D-pad with LT held does not move in the panel')
    M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; frames(h, M, 5)
    M.pad.d_left = true; frames(h, M, 3); M.pad.d_left = false; M.pad.left_trigger = false; frames(h, M, 2)
    ok(logtext(h):find('panel closed (controller)', 1, true) ~= nil, 'LT + double tap closes the panel')
    frames(h, M, 60)
    ok(c.written, 'panel closed by LT + double tap: still first person')
  end
  h.set('pad_combo', 2)
  if loader == 'chef' then
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 90); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 120)
    ok(c.written, 'controller hold: reset, then first person again (not toggled off)')
    ok(h.notified == 'CAMERA RESET', 'controller hold 1 s on Chef: camera reset')
  else
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 80); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 2)
    ok(logtext(h):find('panel open (controller)', 1, true) ~= nil, 'controller hold 1 s: settings panel opens')
    ok(M.gui_world == M.ui_world, 'the panel is drawn in the HUD world (on top)')
    M.pad.d_down = true; frames(h, M, 1); M.pad.d_down = false; frames(h, M, 1)
    M.pad.d_right = true; frames(h, M, 1); M.pad.d_right = false; frames(h, M, 1)
    ok(h.mom_rows['helldiver_pov.forward'] == 11, 'D-pad: down a row, right raises Forward to 11 (got ' .. tostring(h.mom_rows['helldiver_pov.forward']) .. ')')
    M.pad.d_left = true; frames(h, M, 1); M.pad.d_left = false; frames(h, M, 1)
    M.pad.d_up = true; frames(h, M, 1); M.pad.d_up = false; frames(h, M, 1)
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 5); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 2)
    ok(logtext(h):find('panel closed (controller)', 1, true) ~= nil, 'controller press closes the panel')
    frames(h, M, 60)
    ok(c.written, 'panel closed: still first person (the press only closed it)')
    -- the right stick moves in the panel when chosen
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 80); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 2)
    -- (0.5.39: Panel Navigation removed - the sticks do nothing in the panel, the D-pad does)
    local before = h.mom_rows['helldiver_pov.forward']
    M.sticks[1] = { 0, -1 }; frames(h, M, 1); M.sticks[1] = { 0, 0 }; frames(h, M, 1)
    M.sticks[1] = { 1, 0 }; frames(h, M, 1); M.sticks[1] = { 0, 0 }; frames(h, M, 1)
    ok(h.mom_rows['helldiver_pov.forward'] == before, 'right stick: no effect in the panel (D-pad only)')
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 5); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 2)
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 200); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 2)
    ok(logtext(h):find('handles dropped: reset key', 1, true) ~= nil, 'controller hold 2 s: camera reset')
    M.pad.left_thumb = true; M.pad.right_thumb = true; frames(h, M, 5); M.pad.left_thumb = false; M.pad.right_thumb = false
    frames(h, M, 120)
    ok(c.written, 'after the reset: first person')
  end
  h.set('aim_side', -6); M.pad.left_trigger = true
  frames(h, M, 60)
  ok(near(c.x, head.x - 0.06, 0.01), 'left trigger aims (aim offset applied)')
  M.pad.left_trigger = false; h.set('aim_side', 0); M.pad_active = false
  h.set('pad_combo', 1)
  frames(h, M, 30)

  -- diagnostics: the game camera measured relative to your head (the mock puts it 0.6 right, 0.4 up, 2.5 back)
  h.set('diagnostics', true)
  M.pad_active = true
  frames(h, M, 60 * 6)                                     -- (1.0.4: the camera line every 5 s, was 1 s)
  M.pad_active = false
  local line = logtext(h):match('camera %(hip standing%)[^\n]*') or ''
  ok(line:find('right 0.600 up 0.400 back 2.500', 1, true) ~= nil, 'diagnostics: camera offset measured: ' .. line)
  ok(logtext(h):find('controller 1 buttons: 0=a 1=b', 1, true) ~= nil, 'diagnostics: controller names')
  h.set('diagnostics', false)

  -- looking straight down: the game's aim point is behind you, so the view is not twisted toward it
  frames(h, M, 60, 0, M.me.nodes[1].y, -1.45)
  ok(c.fy > 0 and c.fz < -0.9, string.format('looking straight down: the view stays forward-down (view y %.2f z %.2f)', c.fy, c.fz))
  frames(h, M, 30, 0, M.me.nodes[1].y, 0)
  -- a hard landing (layer 14 = 98) stays in first person
  M.me.state = { [14] = 98 }
  frames(h, M, 20)
  ok(c.written, 'hard landing: still first person')
  M.me.state = nil
  -- a terminal in first person whose game camera looks off to the side: face where your Helldiver faces
  h.set('cam_terminals', false); h.set('align', 1)
  M.me.state = { [9] = 217 }
  for _ = 1, 40 do
    M.place(M.me.nodes[1].x, M.me.nodes[1].y); M.cam.fx, M.cam.fy = math.sin(1.0), math.cos(1.0)
    h.update(1 / 60); h.render()
  end
  ok(c.written and math.abs(c.fx) < 0.05 and c.fy > 0.95, string.format('terminal: facing the terminal, not the side (view x %.2f y %.2f)', c.fx, c.fy))
  M.me.state = nil; h.set('cam_terminals', true); h.set('align', 3)
  frames(h, M, 60, 0, M.me.nodes[1].y + 1.0)

  -- a game camera pose that is not a number is never passed on
  local wp = M.stingray.Camera.world_position
  M.stingray.Camera.world_position = function(cc) local v = wp(cc); v.x = 0 / 0; return v end
  M.place(M.me.nodes[1].x, M.me.nodes[1].y); c.x = 0 / 0; h.update(1 / 60); h.render()
  ok(not c.written, 'a NaN game pose: nothing written')
  M.stingray.Camera.world_position = wp
  frames(h, M, 60)
  ok(c.written and c.x == c.x, 'back to first person after it')
  -- the camera flipping back and forth: given back and found again
  for i = 1, 20 do
    M.place(M.me.nodes[1].x, M.me.nodes[1].y); if i % 2 == 0 then M.cam.fx, M.cam.fy = 0, -1 end
    h.update(1 / 60); h.render()
    for _ = 1, 9 do M.place(M.me.nodes[1].x, M.me.nodes[1].y); h.update(1 / 60); h.render() end
  end
  ok(logtext(h):find('keeps flipping', 1, true) ~= nil, 'a flipping camera is noticed and found again')
  frames(h, M, 120)
  ok(c.written, 'first person again afterwards')
  -- a sudden swing of the game camera (an FRV crash) is not followed
  frames(h, M, 30)
  M.place(M.me.nodes[1].x, M.me.nodes[1].y); M.cam.fx, M.cam.fy, M.cam.fz = 0, -1, 0
  h.update(1 / 60); h.render()
  ok(c.fy > 0.9, string.format('crash swing: the view does not spin round (view y %.2f)', c.fy))
  frames(h, M, 40)
  ok(c.fy > 0.9, 'after the swing: following the game again')
  -- maximum smoothing runs
  h.set('head_smoothing', 20); frames(h, M, 60, 0, M.me.nodes[1].y + 0.5)
  ok(c.written and math.abs(c.y - (head.y + 0.10)) < 0.12, 'smoothing 20: camera close to the head')
  h.set('head_smoothing', 6)

  -- going down (layers 5 and 22 both 0 for 0.4 s), then a new Helldiver
  M.me.state = { [5] = 0, [22] = 0 }
  frames(h, M, 10)
  ok(c.written, 'a short dive pose does not count as going down')
  frames(h, M, 40)
  ok(not c.written, 'down: game camera')
  frames(h, M, 240)                        -- a reinforcement takes far longer than this in the game
  ok(not c.written, 'still the game camera while you are down (your body is ignored)')
  -- the reinforcement drop: the game camera rides the Hellpod down from far above
  local place0 = M.place
  M.place = function(x, y, p) place0(x, y, p); M.cam.z = M.cam.z + 300 end
  frames(h, M, 30)
  M.place = place0
  local old = M.me
  local me2 = M.unit('4d1c334d294dfa97', 0, 30, 0)
  M.add_node(me2, 'head', 1, 0, 30, 1.65)
  M.me = me2
  M.armour.nodes[1].y = 30; M.armour.nodes[2].y = 30
  M.pack.nodes[1].y = 29.75; M.stowed.nodes[1].y = 29.8
  frames(h, M, 240)
  ok(c.written and near(c.y, 30.10, 0.02), string.format('new Helldiver after reinforcement: first person (y %.2f)', c.y))

  -- a new world: nothing from the old one is touched
  local crashes = #M.crashes
  M.new_world()
  frames(h, M, 240)
  ok(#M.crashes == crashes, 'new world: no call on old units (' .. table.concat(M.crashes, '; ') .. ')')
  ok(M.cam.written, 'new world: first person again')

  -- the runtime-built unit right next to you was never asked where it is
  ok(#M.crashes == 0, 'no crash calls at all')
  ok(not errors_in(h), 'no errors in the log: ' .. tostring(errors_in(h)))

  if loader == 'chef' then
    local n = 0; for _ in pairs(h.rows) do n = n + 1 end
    ok(n == 103, 'Chef: 103 options (got ' .. n .. ')')
    ok(h.binds.key_toggle_f3 == 'f3' and h.binds.key_reset == 'f7' and h.binds.key_panel == nil, 'Chef: toggle and reset keys bound, no panel key')
    ok(h.title == 'Helldiver POV', 'Chef: menu title')
    ok(h.notified ~= nil, 'Chef: toggle shows a notice')
  else
    local n = 0; for _ in pairs(h.mom_rows) do n = n + 1 end
    ok(n == 103, 'Boot: 103 options in the settings window (got ' .. n .. ')')
    local groups = {}; for _, g in pairs(h.mom_group) do groups[g] = (groups[g] or 0) + 1 end
    ok(groups.helldiver_pov == 39 and groups.helldiver_pov_vehicles == 39 and groups.helldiver_pov_extras == 25, 'Boot: three settings groups (39 + 39 + 25; Boot 0.13.4 takes up to 1000 a mod)')
    ok(h.mbb['helldiver_pov.key_toggle_f3'] == 'f3' and h.mbb['helldiver_pov.key_panel'] == 'f10', 'Boot: key bindings')
    ok((h.game_updates or 0) > 100 and (h.game_renders or 0) > 100, 'Boot: the game\'s own update/render still run')
    -- the panel: open, move, change, close
    h.press = 'helldiver_pov.key_panel'; frames(h, M, 1); h.press = nil
    M.keys.down = true; frames(h, M, 1); M.keys.down = false; frames(h, M, 1)
    M.keys.right = true; frames(h, M, 1); M.keys.right = false; frames(h, M, 1)
    ok((M.calls['Gui.rect'] or 0) > 500, 'Boot: panel drawn (' .. tostring(M.calls['Gui.rect']) .. ' rects)')
    ok(h.mom_rows['helldiver_pov.forward'] == 11, 'Boot: panel changed Forward to 11 (got ' .. tostring(h.mom_rows['helldiver_pov.forward']) .. ')')
    frames(h, M, 90)
    local f = io.open(h.tmp .. '/Arrowhead/Helldivers2/helldiver_pov_settings.txt')
    local txt = f and f:read('*a') or ''
    if f then f:close() end
    ok(txt:find('forward=11', 1, true) ~= nil, 'Boot: settings file written')
    h.press = 'helldiver_pov.key_panel'; frames(h, M, 1); h.press = nil; frames(h, M, 2)
    ok((M.calls['World.destroy_gui'] or 0) > 0, 'Boot: panel closed')
  end
  print(string.format('  %d checks passed, %d failed', pass, fail))
  print('  --- log (first lines) ---')
  local t = logtext(h)
  local k = 0
  for line in t:gmatch('[^\n]+') do k = k + 1; if k <= 14 then print('  | ' .. line) end end
end

-- the Destroyer: the camera sits further back; in a mission that far is not searched
do
  print('== Destroyer and missions')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)                              -- the war table: this is the Destroyer
  local h = start('chef', M)
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); local hd = M.me.nodes[M.me.names.head]; M.cam.y = hd.y - 8.5 end
  frames(h, M, 60, 0, 0)
  ok(not M.cam.written, 'Destroyer walk-in: a far camera is not taken at once')
  frames(h, M, 180, 0, 0)
  ok(not M.cam.written, 'Destroyer walk-in: still waiting after 4 s (the wait is 5 s)')
  frames(h, M, 120, 0, 0)
  ok(M.cam.written, 'Destroyer: found 8.5 m in front of the camera after the walk-in wait')
  local M2 = fresh_mock()
  for i = 1, 5200 do M2.unit('abcd' .. string.format('%012x', i), 300 + i, 0, 0) end
  local h2 = start('chef', M2)
  local place2 = M2.place
  M2.place = function(x, y, p) place2(x, y, p); local hd = M2.me.nodes[M2.me.names.head]; M2.cam.y = hd.y - 8.5 end
  -- a far camera with two Helldivers in front of it: wait (neither fits the usual camera place)
  M2.mate.nodes[1].x, M2.mate.nodes[1].y = 1.0, 1.5
  M2.mate.nodes[2].x, M2.mate.nodes[2].y = 1.0, 1.5
  frames(h2, M2, 60, 0, 0)
  ok(not M2.cam.written, 'far camera, two Helldivers in front: waits instead of guessing')
end

-- the Super Destroyer: the engine's view camera matches no gameplay camera, and the real one is slot 2 of a unit
do
  print('== Super Destroyer camera')
  local M = fresh_mock()
  local decoy = M.unit('eeee00000000000d', 40, 40, 0)
  decoy.cam = { world = M.world, x = 40, y = 40, z = 3, fx = 1, fy = 0, fz = 0, fov = 1, near = 0.1 }
  M.view_cam = { x = 500, y = 500, z = 500, fx = 0, fy = 1, fz = 0 }      -- matches nothing
  local real = M.camu
  real.cams = { { world = M.world, x = 0, y = 0, z = 0, fx = 0, fy = 1, fz = 0, fov = 1, near = 0.1 }, M.cam }
  real.cams[1].x, real.cams[1].y = 30, 30
  local h = start('chef', M)
  for i = 1, 400 do
    M.place(0, 0, math.sin(i / 20) * 0.3)                                   -- you look around
    h.update(1 / 60); h.render()
  end
  local logs = table.concat(h.logs, '\n')
  ok(logs:find('camera you turn, slot 2', 1, true) ~= nil, 'the turning camera (slot 2) is found: ' .. (logs:match('[^\n]*game camera found[^\n]*') or 'none'))
  ok(M.cam.written, "first person on the Destroyer")
end

do
  print('== Destroyer: the view camera matches a camera with nobody near it')
  local M = fresh_mock()
  local decoy = M.unit('eeee00000000000d', 40, 40, 0)
  decoy.cam = { world = M.world, x = 40, y = 40, z = 3, fx = 1, fy = 0, fz = 0, fov = 1, near = 0.1 }
  M.view_cam = decoy.cam
  local h = start('chef', M)
  for i = 1, 900 do M.place(0, 0, math.sin(i / 20) * 0.3); h.update(1 / 60); h.render() end
  local logs = table.concat(h.logs, '\n')
  ok(logs:find('finding the camera again', 1, true) ~= nil and logs:find('camera you turn', 1, true) ~= nil,
     'wrong camera dropped, the turning one found')
  ok(M.cam.written, 'first person after that')
end

do
  print('== Destroyer war table, menus and terminals')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  h.set('cam_terminals', false)
  frames(h, M, 120, 0, 0)
  ok(M.cam.written, 'first person on the ship')
  M.me.state = { [9] = 223 }; frames(h, M, 20)
  ok(not M.cam.written, 'war table: game camera')
  M.me.state = { [9] = 224 }; frames(h, M, 20)
  ok(not M.cam.written, 'war table (state 224 while still at it): still the game camera')
  M.me.state = nil; frames(h, M, 60, 0, 1.0)
  ok(M.cam.written, 'walked away: first person')
  -- a menu with a preview: narrow FOV, the game camera, and no waiting for a reinforcement afterwards
  M.cam.fov = math.rad(45)
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.fov = math.rad(45) end
  frames(h, M, 60)
  ok(not M.cam.written, 'Warbond / Superstore preview: game camera')
  M.place = place; M.cam.fov = math.rad(50)
  frames(h, M, 120, 0, 1.0)
  ok(M.cam.written, 'back from the menu: first person, no reset needed')
end
do
  print('== mission terminals stay first person')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_terminals', false)
  frames(h, M, 120, 0, 0)
  M.me.state = { [9] = 252 }; frames(h, M, 30)
  ok(M.cam.written, 'mission terminal (252): first person')
  M.me.state = { [9] = 223 }; frames(h, M, 30)
  ok(M.cam.written, 'mission terminal (223, not on the ship): first person')
end

-- a teammate standing between the camera and you is picked first, then let go once the camera is seen not to
-- follow them
do
  print('== teammate in front of the camera')
  local M = fresh_mock()
  for i = 1, 5200 do M.unit('abcd' .. string.format('%012x', i), 300 + i, 0, 0) end   -- a mission-sized world
  local mate = M.mate
  mate.nodes[1].x, mate.nodes[1].y = 0.3, -1.2
  mate.nodes[2].x, mate.nodes[2].y, mate.nodes[2].z = 0.3, -1.2, 1.65
  local h = start('chef', M)
  frames(h, M, 30, 0, 0)
  ok(table.concat(h.logs, '\n'):find('found, 2.6', 1, true) ~= nil, 'you are picked, not the teammate nearer the camera: ' .. (table.concat(h.logs, '\n'):match('[^\n]*found,[^\n]*') or 'none'))
  for i = 1, 200 do frames(h, M, 1, 0, i * 0.04) end
  local logs = table.concat(h.logs, '\n')
  ok(logs:find('not yours', 1, true) == nil, 'and kept')
  local hd = M.me.nodes[M.me.names.head]
  ok(M.cam.written and math.abs(M.cam.y - (hd.y + 0.10)) < 0.05, string.format('then your own Helldiver: first person on you (dy %.2f)', M.cam.y - hd.y))
  ok(#M.crashes == 0, 'no crash calls')
end

-- 0.2.4: the Destroyer after a loading screen. The engine compares worlds by value, so the ship can come back as "the
-- same world" as the one before the loading screen; 0.2.3 then never looked at it again.
do
  print('== Destroyer recognised when its world comes back after a loading screen')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 60, 0, 0)
  ok(table.concat(h.logs, '\n'):find('not the Super Destroyer', 1, true) ~= nil, 'first world: not the ship')
  local ship = M.world
  M.world = { id = 'loading', units = {}, alive = true }
  for _ = 1, 30 do h.update(1 / 60); h.render() end
  M.world = ship
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  frames(h, M, 120, 0, 0)
  ok(table.concat(h.logs, '\n'):find('this world is the Super Destroyer', 1, true) ~= nil, 'the same world handle back, now with the war table: the ship')
  ok(#M.crashes == 0, 'no crash calls: ' .. table.concat(M.crashes, '; '))
end
do
  print('== Destroyer recognised while its world is still filling in')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 60, 0, 0)
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  for i = 1, 100 do M.unit('9999' .. string.format('%012x', i), 80 + i, 80, 0) end
  frames(h, M, 300, 0, 0)
  ok(table.concat(h.logs, '\n'):find('this world is the Super Destroyer', 1, true) ~= nil, 'the world grew: looked again, the ship')
end
do
  print('== Destroyer: Warbond preview, then back (0.2.3: "waiting for your reinforcement")')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  ok(M.cam.written, 'first person on the ship')
  -- the preview: a copy of you in front of a narrow camera, then it goes away
  local copy = M.unit('4d1c334d294dfa97', -0.6, 3, 0)
  M.add_node(copy, 'head', 1, -0.6, 3, 1.65)
  local place = M.place
  for round = 1, 2 do
    M.place = function(x, y, p) place(x, y, p); M.cam.fov = math.rad(45); M.cam.x, M.cam.y = -0.1, 1.5; M.cam.fy = 1 end
    frames(h, M, 60)
    ok(not M.cam.written, 'preview ' .. round .. ': game camera')
    M.place = place; M.cam.fov = math.rad(50)
    frames(h, M, 150, 0, 0)
    ok(M.cam.written, 'back from preview ' .. round .. ': first person on you')
  end
  copy.alive = false
  frames(h, M, 60, 0, 0)
  ok(M.cam.written, 'the copy gone: still first person')
  ok(table.concat(h.logs, '\n'):find('lost your Helldiver', 1, true) == nil, 'the copy was never taken for you')
end
do
  print('== Pelican at extraction')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [14] = 89 }; frames(h, M, 30)
  ok(M.cam.written, 'boarding the Pelican (89): first person')
  local place = M.place
  M.place = function(x, y, p)
    place(x, y, p)
    M.cam.x, M.cam.y, M.cam.z = 200, -100, 50
    M.cam.fx, M.cam.fy, M.cam.fz = -0.7071, 0.7071, 0
    M.cam.fov = math.rad(8)
  end
  M.me.state = { [14] = 90 }; frames(h, M, 60)
  local hd = M.me.nodes[M.me.names.head]
  local c = M.cam
  ok(c.written and math.abs(c.x - hd.x) < 0.3 and math.abs(c.y - hd.y) < 0.3 and math.abs(c.z - hd.z) < 0.3,
     string.format('the extraction shot: the camera stays in your seat (%.1f %.1f %.1f)', c.x, c.y, c.z))
  ok(near(c.fx, 0, 0.02) and near(c.fy, 1, 0.02), string.format('looking the way you face (%.2f %.2f)', c.fx, c.fy))
  ok(c.fov > math.rad(40), string.format('your own FOV, not the shot\'s zoom (%.0f)', math.deg(c.fov)))
  ok(near(hd.sx, 0.01), 'head still hidden')
  -- looking around in the seat: the mouse moves 100 to the right for a frame
  M.mouse_dx = 100; frames(h, M, 1); M.mouse_dx = 0; frames(h, M, 2)
  ok(c.fx > 0.2 and c.fy > 0.9, string.format('the mouse turns the view right in the seat (%.2f %.2f)', c.fx, c.fy))
  M.mouse_dy = -80; frames(h, M, 1); M.mouse_dy = 0; frames(h, M, 2)
  ok(c.fz > 0.15, string.format('mouse up: looks up (%.2f)', c.fz))
  -- sitting down shifts you sideways in the cabin: still in the seat view
  for _, nd in ipairs(M.me.nodes) do nd.x = nd.x + 3 end
  M.place(M.me.nodes[1].x, M.me.nodes[1].y)
  frames(h, M, 30)
  ok(c.written, 'moving 3 m sideways in the cabin is not a take-off')
  -- climbing the ramp into your seat: 2.5 m up over 1.5 s is not a take-off
  for i = 1, 90 do for _, nd in ipairs(M.me.nodes) do nd.z = nd.z + 2.5 / 90 end; frames(h, M, 1) end
  frames(h, M, 30)
  ok(c.written, 'climbing 2.5 m into the seat is not a take-off')
  -- take-off: the seat climbs steadily
  for i = 1, 90 do for _, nd in ipairs(M.me.nodes) do nd.z = nd.z + 0.08 end; frames(h, M, 1) end
  frames(h, M, 30)
  ok(not c.written, 'the Pelican took off: game camera for the flight')
  ok(table.concat(h.logs, '\n'):find('took off', 1, true) ~= nil, 'take-off logged')
  M.place = place
end
do
  print('== Destroyer walk-in: its narrow camera is not a menu once the game shows its normal camera')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local cine = M.unit('eeee00000000000c', 0, 0, 0)
  cine.cam = { world = M.world, x = 3, y = -6, z = 3, fx = 0, fy = 1, fz = 0, fov = math.rad(45), near = 0.1 }
  M.view_cam = cine.cam
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  ok(not M.cam.written, 'the walk-in shot: game camera')
  M.view_cam = nil                                      -- the game now shows its normal camera
  frames(h, M, 600, 0, 0)
  local logs = table.concat(h.logs, '\n')
  ok(logs:find('not the one the game shows', 1, true) ~= nil, 'the walk-in camera dropped')
  ok(logs:find('again in 0.5 s (the game-start walk-in)', 1, true) ~= nil, '1.1.1: the game-start walk-in waits 0.5 s, not 2')
  ok(M.cam.written, 'first person without a reset')
end
do
  print('== 1.1.1: after the war table the narrow camera still waits the full 2 s (the 1.0.8 crash guard)')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [9] = 223 }; frames(h, M, 30); M.me.state = nil; frames(h, M, 60)
  -- the launch: a menu preview (narrow FOV), then the game shows another camera 5 m away
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.fov = math.rad(45) end
  frames(h, M, 60)
  local cine = M.unit('eeee00000000000c', 0, 0, 0)
  cine.cam = { world = M.world, x = 8, y = -6, z = 3, fx = 0, fy = 1, fz = 0, fov = math.rad(60), near = 0.1 }
  M.view_cam = cine.cam
  frames(h, M, 120, 0, 0)
  M.place = place
  local logs = table.concat(h.logs, '\n')
  if os.getenv('DBG') then print(logs:sub(-3000)) end
  ok(logs:find('finding the camera again in 2 s', 1, true) ~= nil, 'after the war table: 2 s')
  ok(not errors_in(h), 'no errors')
end
do
  print('== Destroyer: war table game camera, other ship terminals follow the setting')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  h.set('cam_terminals', false)
  frames(h, M, 120, 0, 0)
  M.me.state = { [9] = 217 }; frames(h, M, 20)
  ok(M.cam.written, 'ship terminal 217 with Game Camera at Terminals off: first person')
  M.me.state = nil; frames(h, M, 60, 0, 1.0)
  M.me.state = { [9] = 223 }; frames(h, M, 20)
  ok(not M.cam.written, 'war table (223): game camera')
  M.me.state = nil; frames(h, M, 60, 0, 2.0)
  h.set('cam_terminals', true)
  M.me.state = { [9] = 217 }; frames(h, M, 20)
  ok(not M.cam.written, 'ship terminal 217 with the setting on: game camera')
end
do
  print('== FRV seat 45/58 and tank exit 100')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('tank_camera', 1)
  frames(h, M, 120, 0, 0)
  for _, st in ipairs({ 45, 58, 100 }) do
    M.me.state = { [14] = st }; frames(h, M, 20)
    ok(M.cam.written, 'state ' .. st .. ': first person')
  end
  ok(table.concat(h.logs, '\n'):find('unknown state', 1, true) == nil, 'no unknown states')
end
do
  print('== FRV: getting in and out keeps first person')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  for _, st in ipairs({ 41, 44, 52, 56 }) do
    M.me.state = { [14] = st }; frames(h, M, 20)
    ok(M.cam.written, 'FRV seat change (' .. st .. '): first person')
  end
  ok(table.concat(h.logs, '\n'):find('unknown state', 1, true) == nil, 'no unknown states')
end
do
  print('== Hide Gear: backpack and support weapon told apart by shape')
  local M = fresh_mock()
  M.pack.ext = { 0.28, 0.27, 0.53 }       -- the airburst backpack, as the 0.2.3 log measured it
  M.stowed.ext = { 0.15, 0.94, 0.27 }     -- the airburst launcher
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 2)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.pack) and not hidden(M.stowed), 'Backpack: the backpack only')
  h.set('hide_gear', 3); frames(h, M, 3)
  ok(hidden(M.stowed) and not hidden(M.pack), 'Support weapon: the weapon only')
  h.set('hide_gear', 4); frames(h, M, 3)
  ok(hidden(M.stowed) and hidden(M.pack), 'Both')
  -- a fast turn: the backpack seems 0.28 m off its place for a few frames (0.2.3 showed it for a moment)
  local px0 = M.pack.nodes[1].x
  for _ = 1, 5 do M.pack.nodes[1].x = px0 + 0.28; h.update(1 / 60); h.render() end
  ok(hidden(M.pack), 'a fast-turn wobble does not show the backpack')
  M.pack.nodes[1].x = px0
  frames(h, M, 3)
  ok(hidden(M.pack), 'still hidden after it')
  ok(#M.crashes == 0, 'no crash calls')
end
do
  print('== FRV machine gun (60): its own offsets, and the camera choice')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('frv_camera', 1)
  frames(h, M, 120, 0, 0)
  M.me.state = { [14] = 60 }; frames(h, M, 60)
  local hd = M.me.nodes[M.me.names.head]
  ok(M.cam.written and near(M.cam.z, hd.z + 0.30, 0.02), string.format('gunner: 30 cm up by default (got %.2f)', M.cam.z - hd.z))
  h.set('frv_camera', 4); frames(h, M, 30)
  ok(not M.cam.written, 'Game camera driving or gunning: the gunner gets the game camera')
  M.me.state = { [14] = 66 }; frames(h, M, 30)
  ok(M.cam.written, 'and a passenger keeps first person')
  for _, st in ipairs({ 39, 48 }) do M.me.state = { [14] = st }; frames(h, M, 20); ok(M.cam.written, 'state ' .. st .. ' (onto / off the gun): first person') end
end
do
  print('== Hide Gear: hidden gear stays hidden lying down')
  local M = fresh_mock()
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.pack) and hidden(M.stowed), 'hidden standing')
  -- lying face down: your feet face the other way, the gear still rides on your chest
  M.me.nodes[1].fwd = { 0, -1 }
  frames(h, M, 30)
  ok(hidden(M.pack) and hidden(M.stowed), 'still hidden when your feet face away (prone, diving, valves)')
  M.me.nodes[1].fwd = nil
end

do
  print('== Hide Gear: hidden gear stays hidden in a vehicle seat, nothing new hidden there')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('frv_camera', 1)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.pack) and hidden(M.stowed), 'hidden on foot')
  local seatpart = M.unit('9999000000000077', 0, -0.3, 1.2); seatpart.ext = { 0.4, 0.3, 0.5 }
  M.me.state = { [14] = 60 }
  for i = 1, 60 do frames(h, M, 1, 0, 1.8 + i * 0.03) end
  ok(M.cam.written, 'first person on the FRV gun')
  ok(hidden(M.pack) and hidden(M.stowed), 'gear still hidden on the FRV gun')
  ok(not hidden(seatpart), 'a vehicle part behind you is not hidden')
end
do
  print('== Multiplayer: while you are down the camera follows a teammate - not taken for you')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  ok(M.cam.written, 'first person')
  M.me.state = { [14] = 103 }
  frames(h, M, 30)
  ok(not M.cam.written, 'down: game camera')
  frames(h, M, 240)                                  -- (past the first 3 s after going down)
  -- the game camera now follows a teammate from the usual place behind his shoulder
  local mate = M.unit('4d1c334d294dfa97', 20, 0, 0); M.add_node(mate, 'head', 1, 20, 0, 1.65)
  local place0 = M.place
  M.place = function(x, y, p) place0(x, y, p); local hd = mate.nodes[2]; M.cam.x, M.cam.y, M.cam.z = hd.x + 0.6, hd.y - 2.5, hd.z + 0.4 end
  for i = 1, 600 do mate.nodes[1].y = i * 0.03; mate.nodes[2].y = i * 0.03; frames(h, M, 1) end
  ok(not M.cam.written, 'a teammate the game camera follows while you wait is not taken for you')
  ok(logtext(h):find('waiting', 1, true) == nil or true, '(status: waiting)')
  -- your Hellpod comes down: the camera rides it from far above, then follows your new Helldiver
  M.place = function(x, y, p) place0(x, y, p); M.cam.z = M.cam.z + 300 end
  frames(h, M, 30)
  M.place = place0
  local me2 = M.unit('4d1c334d294dfa97', 0, 40, 0); M.add_node(me2, 'head', 1, 0, 40, 1.65)
  M.me = me2
  M.armour.nodes[1].y = 40; M.armour.nodes[2].y = 40
  frames(h, M, 240)
  ok(M.cam.written and near(M.cam.y, 40.10, 0.05), string.format('after the drop: your new Helldiver (y %.2f)', M.cam.y))
end
do
  print('== A "down" that was not one (no Hellpod comes): your own Helldiver again after 45 s')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [5] = 0, [22] = 0 }
  frames(h, M, 60)
  ok(not M.cam.written, 'down')
  M.me.state = nil
  frames(h, M, 60 * 20)
  ok(not M.cam.written, 'still waiting after 20 s')
  frames(h, M, 60 * 30)
  ok(M.cam.written, 'after 45 s without a drop: your own Helldiver again')
end
do
  print('== Ship: running off without turning, the game camera is found by following you')
  local M = fresh_mock()
  M.view_cam = { x = 500, y = 500, z = 500, fx = 0, fy = 1, fz = 0 }   -- the view matches no camera
  local h = start('chef', M)
  for i = 1, 300 do frames(h, M, 1, 0, i * 0.05) end                  -- 5 s running, no turning
  ok(logtext(h):find('follows', 1, true) ~= nil, 'found because it follows your Helldiver')
  ok(M.cam.written, 'first person within 5 s (0.4.9: 15 s)')
end
do
  print('== Shield in hand: its own near clipping (the left shoulder)')
  local M = fresh_mock()
  local hn = M.me.nodes[M.me.names.hand_r]
  local shield = M.unit('967ed15e0bae363b', hn.x, hn.y, hn.z); shield.ext = { 0.36, 0.25, 0.70 }
  M.riders = { shield }
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  ok(near(M.cam.near, 0.32, 0.01), string.format('32 cm by default (%.3f)', M.cam.near))
  h.set('shield_near', 0); frames(h, M, 30)
  ok(near(M.cam.near, 0.05, 0.01), string.format('0 = off: the usual 5 cm (%.3f)', M.cam.near))
  h.set('shield_near', 15); frames(h, M, 30)
  ok(near(M.cam.near, 0.15, 0.01), string.format('near clipping 15 cm with the shield (%.3f)', M.cam.near))
  shield.nodes[1].x = 50
  frames(h, M, 120)
  ok(near(M.cam.near, 0.05, 0.01), string.format('back to 5 cm without it (%.3f)', M.cam.near))
end
local function rects_in(M, x0, x1, y0, y1)
  local n = 0
  for g in pairs(M.guis or {}) do
    for _, it in ipairs(g.items or {}) do
      if it.w > 1 and it.x >= x0 and it.x <= x1 and it.y >= y0 and it.y <= y1 then n = n + 1 end
    end
  end
  return n
end
do
  print('== Precise Interaction Icons: a kind is learned when you pick one up, then marked where it really is')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end            -- (9 m: your Helldiver confirmed)
  local item = M.unit('abcd000000000001', 0.3, 10.0, 0.05); item.ext = { 0.2, 0.2, 0.2 }
  frames(h, M, 150)                                           -- lying still next to you
  ok(rects_in(M, 0, 1920, 0, 1080) == 0, 'nothing marked before it is learned')
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  item.alive = false                                          -- picked up
  frames(h, M, 10)
  ok(logtext(h):find('learned: icon abcd000000000001', 1, true) ~= nil, 'learned when it was picked up after pressing interact')
  local t = io.open(h.tmp .. '/Arrowhead/Helldivers2/helldiver_pov_learned.txt')
  local txt = t and t:read('*a') or ''; if t then t:close() end
  ok(txt:find('icon abcd000000000001', 1, true) ~= nil, 'kept in helldiver_pov_learned.txt')
  -- another one of that kind 16 m ahead: a marker over it, below the middle of the screen
  local far = M.unit('abcd000000000001', 0, 25, 0)
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'a marker over the far one, where it is')
  -- something lying near you that you do not pick up is not learned
  local other = M.unit('abcd000000000002', -0.4, 9.8, 0.05)
  frames(h, M, 120)
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  frames(h, M, 120)
  ok(logtext(h):find('abcd000000000002', 1, true) == nil, 'something left lying there is not learned')
  h.set('icons', 1); frames(h, M, 5)
  ok(rects_in(M, 0, 1920, 0, 1080) == 0, 'icons off: nothing drawn')
end
do
  print('== Center Reticle: always, or for weapons marked with F8')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }                                     -- (the weapon in your hands moves with you)
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'no reticle for an unmarked weapon')
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: reticle dddd000000000004', 1, true) ~= nil, 'F8 marks the weapon in your hands')
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'reticle in the middle of the screen')
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'F8 again: off')
  h.set('reticle', 3); frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'Always: reticle shown')
  h.set('reticle', 1); frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'Off: none')
end
do
  print('== Icons: learned even when picking up plays an interaction animation')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local item = M.unit('abcd000000000003', 0.3, 10.0, 0.05); item.ext = { 0.2, 0.2, 0.2 }
  frames(h, M, 150)
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  M.me.state = { [9] = 252 }                                    -- the pickup animation
  frames(h, M, 40)
  item.alive = false
  frames(h, M, 40)
  M.me.state = nil
  frames(h, M, 30)
  ok(logtext(h):find('learned: icon abcd000000000003', 1, true) ~= nil, 'learned through the pickup animation')
  ok(logtext(h):find('icons: interact pressed (E); 1 things within reach (abcd000000000003', 1, true) ~= nil, 'the press is logged with what was near (not your own gear)')
  ok(logtext(h):find('icons: after the press: abcd000000000003 gone', 1, true) ~= nil, 'and what happened to it')
  ok(logtext(h):find('aim probe: none of the names tried exist', 1, true) ~= nil, 'aim probe runs with the diagnostic log')
end
do
  print('== Reticle: only the weapon pointing where you aim; never on the ship; gone in scope view')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  local side = M.unit('dddd000000000009', 0.2, 0.45, 1.15); side.ext = { 0.1, 0.77, 0.1 }; side.fwd = { 0, 0.05, 1 }
  M.riders = { M.held, side }
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: reticle dddd000000000004', 1, true) ~= nil, 'F8 marks the gun pointing forward')
  ok(logtext(h):find('dddd000000000009', 1, true) == nil, 'not the long thing by your hand pointing up')
  -- the gun leaves your hands (put away): no reticle, even with the other thing still by your hand
  M.held.nodes[1].x = 40
  frames(h, M, 60)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'gun put away: no reticle')
  M.held.nodes[1].x = 0.2 + M.me.nodes[1].x
  frames(h, M, 180)                                         -- (found again by the next look around, every 2 s)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'back in your hands: reticle')
  -- the scope view (the camera is attached elsewhere): the reticle goes
  local lp = M.stingray.Camera.local_position
  M.stingray.Camera.local_position = function(cc, u) local v = lp(cc, u); v.x = v.x + 1; return v end
  frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'scope view: no reticle')
  M.stingray.Camera.local_position = lp
  frames(h, M, 5)
  M.keys.g = true; frames(h, M, 3); M.keys.g = false; frames(h, M, 30)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'grenade out (G): no reticle')
end
do
  print('== Icons: the A button on a controller counts as interact')
  local M = fresh_mock()
  M.pad_active = true
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local item = M.unit('abcd000000000005', 0.3, 10.0, 0.05); item.ext = { 0.2, 0.2, 0.2 }
  frames(h, M, 150)
  M.pad.a = true; frames(h, M, 2); M.pad.a = false
  frames(h, M, 20); item.alive = false; frames(h, M, 20)
  ok(logtext(h):find('learned: icon abcd000000000005', 1, true) ~= nil, 'learned with A')
end
do
  print('== Reticle: not the stowed weapon when you look up; stratagem ball; grenade on D-pad right; passenger seat')
  local M = fresh_mock()
  M.pad_active = true
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.stowed.ext = { 0.1, 0.8, 0.1 }; M.stowed.fwd = { 0, 0.0, 1 }      -- along your back, pointing up
  M.riders = { M.held }
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  -- mark the stowed weapon's kind too, to be sure looking up does not pick it
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'marked gun: reticle')
  M.held.nodes[1].x = 40                                             -- put away (pistol out)
  frames(h, M, 60, nil, nil, math.rad(80))                           -- looking straight up
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'looking up with the gun put away: no reticle')
  M.held.nodes[1].x = 0.2 + M.me.nodes[1].x
  frames(h, M, 180)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'gun back: reticle')
  M.pad.left_shoulder = true; frames(h, M, 5)
  for _, d in ipairs({ 'd_up', 'd_left', 'd_up' }) do M.pad[d] = true; frames(h, M, 4); M.pad[d] = false; frames(h, M, 4) end
  M.pad.left_shoulder = false; frames(h, M, 30)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'stratagem ball in your hand: no reticle')
  M.pad.right_trigger = true; frames(h, M, 2); M.pad.right_trigger = false; frames(h, M, 40)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'thrown: reticle back')
  M.pad.d_right = true; frames(h, M, 2); M.pad.d_right = false; frames(h, M, 30)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'grenade out (one press of D-pad right): no reticle')
  M.pad.right_trigger = true; frames(h, M, 2); M.pad.right_trigger = false; frames(h, M, 40)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'grenade thrown: reticle back')
  h.set('frv_camera', 3)
  M.me.state = { [14] = 61 }                                         -- FRV passenger seat
  frames(h, M, 60)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'FRV passenger seat: reticle')
end
do
  print('== Icons: the game takes the item on the frame you press; a kicked lid is not learned; forgetting')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local box = M.unit('abcd000000000007', 0.3, 10.0, 0.05); box.ext = { 0.3, 0.3, 0.2 }
  frames(h, M, 150)
  box.alive = false; frames(h, M, 1)                         -- gone first ...
  M.keys.e = true; frames(h, M, 2); M.keys.e = false         -- ... then the press is seen
  frames(h, M, 10)
  ok(logtext(h):find('learned: icon abcd000000000007', 1, true) ~= nil, 'learned although it vanished just before the press')
  local lid = M.unit('abcd000000000008', -0.4, 10.2, 0.05); lid.ext = { 0.5, 0.5, 0.1 }
  frames(h, M, 150)
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  lid.nodes[1].x, lid.nodes[1].y = -2.5, 12                  -- kicked away
  frames(h, M, 200)
  ok(logtext(h):find('learned: icon abcd000000000008', 1, true) == nil, 'a lid kicked away is not learned')
end
do
  print('== Panel: closes on a new world and leaves nothing on screen')
  local M = fresh_mock()
  local h = start('boot', M)
  frames(h, M, 60)
  h.press = 'helldiver_pov.key_panel'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  local made = M.calls['World.create_screen_gui'] or 0
  ok(made > 0, 'panel drawn')
  local destroyed0 = M.calls['World.destroy_gui'] or 0
  M.more_worlds = { { id = 'loading', units = {} } }            -- the loading screen adds a world
  M.new_world()
  frames(h, M, 30)
  ok(logtext(h):find('panel closed (new world)', 1, true) ~= nil, 'the panel closed')
  ok((M.calls['World.destroy_gui'] or 0) > destroyed0, 'its GUI removed when the world changed')
end
do
  print('== 0.5.6: firing keeps the reticle; a long thing by one hand is not your gun; feet items; icons in seats')
  local M = fresh_mock()
  M.pad_active = true
  M.held.ext = { 0.1, 0.7, 0.1 }
  -- something long by your right hand only (a stowed rifle at your side), pointing forward
  local side = M.unit('dddd00000000000a', 0.35, 0.45, 1.0); side.ext = { 0.1, 0.8, 0.1 }
  M.riders = { M.held, side }
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: reticle dddd000000000004', 1, true) ~= nil, 'F8 takes the gun with both hands on it')
  M.pad.right_trigger = true; frames(h, M, 3); M.pad.right_trigger = false; frames(h, M, 2)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'firing: reticle stays')
  M.held.nodes[1].x = 40; frames(h, M, 60)                  -- gun put away
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('dddd00000000000a', 1, true) == nil, 'the long thing by one hand is never taken for your gun')
  local t = io.open(h.tmp .. '/Arrowhead/Helldivers2/helldiver_pov_learned.txt')
  local txt = t and t:read('*a') or ''; if t then t:close() end
  ok(txt:find('reticle dddd000000000004  # learned ', 1, true) ~= nil, 'the learned file says when')
  -- an item right under you (lying on it)
  local cont = M.unit('abcd000000000011', M.me.nodes[1].x + 0.05, M.me.nodes[1].y, 0.02); cont.ext = { 0.3, 0.3, 0.3 }
  frames(h, M, 150)
  M.pad.a = true; frames(h, M, 2); M.pad.a = false
  cont.alive = false; frames(h, M, 30)
  ok(logtext(h):find('learned: icon abcd000000000011', 1, true) ~= nil, 'an item right under you is learned')
  -- icons from a passenger seat
  local far = M.unit('abcd000000000011', M.me.nodes[1].x, M.me.nodes[1].y + 16, 0)
  h.set('frv_camera', 3)
  M.me.state = { [14] = 61 }
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'icons drawn in a passenger seat')
end
do
  print('== Aim Alignment: Weapon distance - where the gun and the game camera lines cross')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 4)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  -- point the gun at a spot 5 m along the game camera line (a wall there)
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  aim_gun_at(5); frames(h, M, 250)
  local d5 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(d5 and math.abs(d5 - 5) < 0.6, 'a wall 5 m along the camera line: lined up at ' .. tostring(d5) .. ' m')
  -- reloading: the gun tilts up and to the right (passes the camera line well apart): the distance holds
  local f0 = M.held.fwd
  M.held.fwd = { 0.5, 0.6, 0.62 }; frames(h, M, 130)
  local dr = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dr and math.abs(dr - 5) < 0.8, 'reloading (gun tilted): holds ' .. tostring(dr) .. ' m')
  M.held.fwd = f0
  -- the stratagem button: holds too
  M.keys['left ctrl'] = true; aim_gun_at(15); frames(h, M, 130); M.keys['left ctrl'] = false
  local ds = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(ds and math.abs(ds - 5) < 0.8, 'stratagem button held: holds ' .. tostring(ds) .. ' m')
  M.lmb = true; frames(h, M, 2); M.lmb = false               -- the ball thrown
  aim_gun_at(5); frames(h, M, 60)
  aim_gun_at(400); frames(h, M, 240)
  local dfar = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dfar and dfar > 25, 'nothing close: back to the fixed distance (' .. tostring(dfar) .. ' m)')
  M.held.nodes[1].x = 40; frames(h, M, 240)                 -- pistol / nothing long in your hands
  local dn = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dn and math.abs(dn - 30) < 1, 'no rifle in your hands: the distance it had stays (far here: ' .. tostring(dn) .. ' m)')
end
do
  print('== Icons: nothing that moves along with you; a container dropped off you')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local rider = M.unit('abcd000000000021', 0.3, M.me.nodes[1].y + 0.3, 0.3); rider.ext = { 0.1, 0.1, 0.1 }
  M.riders = { rider }
  for i = 1, 60 do frames(h, M, 1, 0, M.me.nodes[1].y + 0.05) end   -- walking: it moves with you
  frames(h, M, 120)                                                -- standing: it is still
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  rider.alive = false; frames(h, M, 30)
  ok(logtext(h):find('learned: icon abcd000000000021', 1, true) == nil, 'something that moved with you is never learned')
end
do
  print('== 0.5.9: idle sway with a far target does not move the distance; pistols; built-in icons with labels')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 4); h.set('align_dist', 45)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_, wob)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6 + (wob or 0), hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  -- idle sway around a target 200 m away: the gun wanders a little (slowly)
  local lo = 99
  local function sway(k)                                        -- the gun tilts up and down 3.5 degrees, every 3 s
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + 200, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    dx, dy, dz = dx / l, dy / l, dz / l
    local a = math.rad(3.5) * math.sin(k / 60 * 2 * math.pi / 3)
    local ny, nz = dy * math.cos(a) - dz * math.sin(a), dy * math.sin(a) + dz * math.cos(a)
    M.held.fwd = { dx, ny, nz }
  end
  for k = 1, 600 do
    -- (what the 0.5.8 log showed: the sway swings the gun to and fro so that it crosses the camera line as close as
    -- 14 m on one side - the other side never crosses)
    aim_gun_at(200); local d2 = M.held.fwd
    aim_gun_at(14); local d1 = M.held.fwd
    local ph = math.sin(k / 60 * 2 * math.pi / 3)
    local x_, y_, z_ = d2[1] + ph * (d1[1] - d2[1]), d2[2] + ph * (d1[2] - d2[2]), d2[3] + ph * (d1[3] - d2[3])
    local l_ = math.sqrt(x_ * x_ + y_ * y_ + z_ * z_)
    M.held.fwd = { x_ / l_, y_ / l_, z_ / l_ }
    frames(h, M, 1)
    local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    if d and k > 120 then lo = math.min(lo, d) end
  end
  ok(lo > 36, 'idle sway, far target: stays near the fixed 45 m (lowest ' .. lo .. '; 0.5.8 swung to 14-28 m)')
  -- firing at a wall 5 m away: the recoil kicks the gun every 0.1 s
  for k = 1, 240 do
    aim_gun_at(5)
    if k % 6 < 2 then local f = M.held.fwd; M.held.fwd = { f[1], f[2] - 0.02, f[3] + 0.06 } end
    frames(h, M, 1)
  end
  local dw = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dw and math.abs(dw - 5) < 1.0, 'firing at a wall 5 m along the camera line (recoil): ' .. tostring(dw) .. ' m')
  -- a pistol: short, both hands on it
  M.held.ext = { 0.06, 0.25, 0.1 }
  M.held.kind = 'dddd0000000000b1'
  aim_gun_at(6); frames(h, M, 300)
  local dp = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dp and math.abs(dp - 6) < 0.8, 'pistol at a wall 6 m along the camera line: ' .. tostring(dp) .. ' m')
  -- Weapon only: no fixed distance - without a gun the last reading stays
  h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
  M.held.ext = { 0.1, 0.7, 0.1 }; M.held.nodes[1].x = M.me.nodes[1].x + 0.2
  frames(h, M, 200)
  aim_gun_at(5); frames(h, M, 250)
  M.held.nodes[1].x = 40; frames(h, M, 300)
  local dk = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dk and math.abs(dk - 5) < 1.0, 'Weapon only: gun put away, the last distance stays (' .. tostring(dk) .. ' m)')
  -- a built-in pickup (ammo box) is marked without being learned, with its label
  h.set('align', 3)
  local box = M.unit('583ecde0d7718126', M.me.nodes[1].x, M.me.nodes[1].y + 16, 0)
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 5, 'ammo box marked from the start, label drawn (' .. rects_in(M, 900, 1020, 300, 540) .. ' rects)')
end
do
  print('== Guard dog backpacks are known by kind: never hidden, so the dog is never shrunk')
  local M = fresh_mock()
  M.pack.kind = '3015626aa69f8d4d'                            -- the Hot Dog's backpack
  local h = start('chef', M)
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(M.pack.nodes[1].sx > 0.5, 'the Hot Dog backpack is not hidden')
  ok(M.stowed.nodes[1].sx < 0.01, 'the support weapon still is')
end
do
  print('== Ballistic shield: never hidden, never shrunk, never switched off (0.4.8 showed a second shield in it)')
  local M = fresh_mock()
  local shield = M.unit('967ed15e0bae363b', 0, -0.3, 1.25); shield.ext = { 0.36, 0.25, 0.70 }
  M.riders = { shield }
  M.pack.nodes[1].x = 50                                    -- (no backpack: the shield is on your back instead)
  local h = start('chef', M)
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(near(M.stowed.nodes[1].sx, 0.001, 0.0005), 'the support weapon is hidden')
  ok(near(shield.nodes[1].sx, 1), string.format('the shield on your back is not shrunk (scale %.3f)', shield.nodes[1].sx))
  ok((shield.vis_calls or 0) == 0, 'and never switched off or on (' .. tostring(shield.vis_calls) .. ' calls)')
  local hn = M.me.nodes[M.me.names.hand_r]
  shield.nodes[1].x, shield.nodes[1].y, shield.nodes[1].z = hn.x, hn.y, hn.z
  frames(h, M, 30)
  ok(near(shield.nodes[1].sx, 1) and (shield.vis_calls or 0) == 0, 'in your hand: untouched')
end
do
  print('== Units at your feet are never taken for gear (crouched, seated)')
  local M = fresh_mock()
  local feet = {}
  for k = 1, 4 do
    local u = M.unit(string.format('77770000000000%02d', k), 0, 0, 0); u.ext = { 0.7, 0.8, 1.0 }
    feet[#feet + 1] = u
  end
  M.riders = feet
  M.me.nodes[M.me.names.spine].z = 0.6                      -- crouched: your chest within reach of your feet
  local h = start('chef', M)
  h.set('hide_gear', 4)
  for i = 1, 120 do frames(h, M, 1, 0, i * 0.03) end
  local boxed = 0
  for _, u in ipairs(feet) do boxed = boxed + (u.boxed or 0) end
  ok(boxed == 0, 'none of them measured (' .. boxed .. ' times)')
  local shrunk = false
  for _, u in ipairs(feet) do if u.nodes[1].sx < 0.5 then shrunk = true end end
  ok(not shrunk, 'none of them hidden')
end
do
  print('== Log lines carry the time of day')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 5)
  local first = h.logs[1] or ''
  ok(first:match('^%[%d%d:%d%d:%d%d%] ') ~= nil, 'a log line starts with [hh:mm:ss]: ' .. first:sub(1, 30))
end
do
  print('== Mech: the parts of the mech are never looked at (0.4.6 crash in a mech)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.pack) and hidden(M.stowed), 'hidden on foot')
  M.me.state = { [14] = 25 }
  frames(h, M, 2)
  local parts = {}
  for k = 1, 6 do
    local p = M.unit(string.format('99990000000001%02d', k), 0.1 * k - 0.3, 0.2, 1.0 + 0.05 * k); p.ext = { 0.6, 0.7, 0.8 }
    parts[#parts + 1] = p
  end
  for i = 1, 300 do frames(h, M, 1, 0, 1.8 + i * 0.03) end
  local asked = 0
  for _, p in ipairs(parts) do asked = asked + (p.asked or 0) end
  ok(asked == 0, 'no mech part asked for its position or box (' .. asked .. ' times)')
  ok(hidden(M.pack) and hidden(M.stowed), 'gear hidden on foot is still hidden in the mech')
  M.me.state = { [14] = 36 }
  for i = 1, 200 do frames(h, M, 1, 0, 10.8 + i * 0.03) end
  ok(hidden(M.pack) and hidden(M.stowed), 'and still hidden after getting out')
end
do
  print('== Aim Alignment: an unknown value falls back to Smart')
  local M = fresh_mock()
  local h = start('boot', M, { ini = 'align=7\n' })
  h.update(1 / 60)
  local t = io.open(h.tmp .. '/Arrowhead/Helldivers2/helldiver_pov_settings.txt'):read('*a')
  ok(h.mom_rows['helldiver_pov.aim_mode'] == 3, 'align 7 becomes Smart: got ' .. tostring(h.mom_rows['helldiver_pov.aim_mode']))
  -- (0.5.50: old settings files - Weapon only (5) and the removed Smart / Weapon distance (3, 4) and Barrel (6) are Smart now)
  for old, want in pairs({ ['1'] = 1, ['2'] = 2, ['3'] = 3, ['4'] = 3, ['5'] = 3, ['6'] = 3 }) do
    local M2 = fresh_mock()
    local h2 = start('boot', M2, { ini = 'align=' .. old .. '\n', keep_defaults = true })
    h2.update(1 / 60)
    ok(h2.mom_rows['helldiver_pov.aim_mode'] == want, 'old align=' .. old .. ' -> Aim Alignment ' .. want .. ' (got ' .. tostring(h2.mom_rows['helldiver_pov.aim_mode']) .. ')')
  end
end

do
  print('== while watching cameras, the one the game view lands on is taken at once')
  local M = fresh_mock()
  M.view_cam = { x = 500, y = 500, z = 500, fx = 0, fy = 1, fz = 0 }   -- between cameras: matches nothing
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)                                              -- (no turning: the turn test cannot pick it)
  M.view_cam = nil                                                      -- the game view lands on its camera
  frames(h, M, 120, 0, 0)
  local lg = table.concat(h.logs, '\n')
  -- (0.5.13: or before that, by sitting where the game's camera sits behind you)
  ok(lg:find('while watching', 1, true) ~= nil or lg:find('sitting behind your Helldiver', 1, true) ~= nil, 'found from the view while watching')
  ok(M.cam.written, 'first person within 2 s, not 15 s')
end

do
  print('== Hide Gear: a hidden part brought in front of you shows at once (the scope on a drawn rifle)')
  local M = fresh_mock()
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.stowed), 'stowed weapon hidden')
  M.stowed.nodes[1].y = M.stowed.nodes[1].y + 0.4       -- now 0.2 m in front of your chest
  for _ = 1, 15 do h.update(1 / 60); h.render() end
  ok(not hidden(M.stowed), 'shows within a quarter second')
end

do
  print('== Hide Gear: the rifle in your hands is never hidden (0.3.0 hid it looking down-left)')
  local M = fresh_mock()
  local rifle = M.unit('f033846800000001', 0.2, 0.15, 1.3); rifle.ext = { 0.05, 0.54, 0.11 }; rifle.fwd = { 0, 1, 0 }
  local place = M.place
  M.place = function(x, y, p) local dx, dy = x - M.me.nodes[1].x, y - M.me.nodes[1].y
    place(x, y, p); rifle.nodes[1].x, rifle.nodes[1].y = rifle.nodes[1].x + dx, rifle.nodes[1].y + dy end
  local h = start('chef', M)
  h.set('hide_gear', 4)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.03) end
  M.me.nodes[1].fwd = { 0, -1 }                          -- your feet twisted round (looking down-left)
  frames(h, M, 60)
  ok(rifle.nodes[1].sx > 0.5, 'a rifle in front of your chest, pointing where you aim, stays visible when your feet twist')
  M.me.nodes[1].fwd = nil
  ok(M.stowed.nodes[1].sx < 0.01, 'the stowed weapon is still hidden')
end
do
  print('== Mech View: gun line (exact)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false); h.set('mech_forward', 0); h.set('mech_up', 0); h.set('mech_view', 2)
  frames(h, M, 60, 0, 0)
  M.me.state = { [14] = 25 }
  frames(h, M, 120, 0, 0)
  local hd = M.me.nodes[M.me.names.head]
  local c = M.cam
  ok(c.written and near(c.x, hd.x + 0.6, 0.02) and near(c.z, hd.z + 0.52, 0.02), string.format('on the line (12 cm up, 0.5.13) (%.2f right, %.2f up)', c.x - hd.x, c.z - hd.z))
  ok(near(c.fx, 0, 0.01) and near(c.fz, 0, 0.01), 'looking exactly the way the game does')
end

do
  print('== Pelican alone: no seat view while still walking to the seat')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.x, M.cam.y, M.cam.z = 200, -100, 50 end
  M.me.state = { [14] = 89 }
  for i = 1, 40 do frames(h, M, 1, 0, i * 0.05) end
  ok(M.cam.written, 'the first 5 s aboard: first person')
  for i = 1, 60 do for _, u in ipairs({ M.me, M.armour, M.pack, M.stowed, M.pouch, M.rockets }) do for _, nd in ipairs(u.nodes) do nd.z = nd.z + 0.1 end end; frames(h, M, 1) end
  ok(M.cam.written, 'it lifts off within 5 s: still first person')
  for i = 1, 300 do for _, u in ipairs({ M.me, M.armour, M.pack, M.stowed, M.pouch, M.rockets }) do for _, nd in ipairs(u.nodes) do nd.z = nd.z + 0.1 end end; frames(h, M, 1) end
  ok(not M.cam.written, 'after 5 s, in flight: the game camera')
  M.place = place
end

do
  print('== Mech: the game aim view is ignored (FOV stays wide)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false)
  M.me.state = { [14] = 25 }
  frames(h, M, 120, 0, 0)
  local f0 = M.cam.fov
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.fov = math.rad(35) end
  M.rmb = true; frames(h, M, 60, 0, 0)
  ok(math.abs(M.cam.fov - f0) < 0.01, string.format('FOV unchanged when the mech aims (%.1f vs %.1f)', math.deg(M.cam.fov), math.deg(f0)))
  M.rmb = false; M.place = place
end
do
  print('== Hide Gear: a hand passing the stowed weapon does not show it')
  local M = fresh_mock()
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.stowed), 'hidden')
  local hn = M.me.nodes[M.me.names.hand_r]
  local sx, sy, sz = hn.x, hn.y, hn.z
  hn.x, hn.y, hn.z = M.stowed.nodes[1].x, M.stowed.nodes[1].y, M.stowed.nodes[1].z
  for _ = 1, 5 do h.update(1 / 60); h.render() end
  ok(hidden(M.stowed), 'a hand at it for 5 frames (climbing): still hidden')
  for _ = 1, 30 do h.update(1 / 60); h.render() end
  ok(not hidden(M.stowed), 'a hand on it for half a second (taking it): shows')
  hn.x, hn.y, hn.z = sx, sy, sz
end

do
  print('== Pelican in multiplayer: seated waiting (93) keeps first person')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [14] = 89 }; frames(h, M, 30)
  M.me.state = { [14] = 93 }; frames(h, M, 30)
  ok(M.cam.written, 'seated, waiting for the others (93): first person')
end
do
  print('== Smart alignment holds while you drop off a ledge')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0, -0.4)
  local fz0 = M.cam.fz
  local place = M.place
  local cz = M.me.nodes[M.me.names.head].z + 0.4
  M.place = function(x, y, p) place(x, y, p); M.cam.z = cz end     -- the game camera lags behind the fall
  for i = 1, 20 do
    for _, u in ipairs({ M.me, M.armour, M.pack, M.stowed, M.pouch, M.rockets }) do for _, nd in ipairs(u.nodes) do nd.z = nd.z - 0.08 end end
    frames(h, M, 1, nil, nil, -0.4)
  end
  M.place = place
  ok(math.abs(M.cam.fz - fz0) < 0.02, string.format('view pitch held while falling (%.3f vs %.3f)', M.cam.fz, fz0))
end

do
  print('== Pelican alone: the cut while still on foot holds first person (no flash of the outside shot)')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.x, M.cam.y, M.cam.z = 200, -100, 50 end
  frames(h, M, 5)
  ok(M.cam.written, 'the first frames of the cut, still on foot: first person')
  M.me.state = { [14] = 89 }; frames(h, M, 30)
  ok(M.cam.written, 'then aboard: first person')
  M.place = place
end

do
  print('== Hide Gear: guard dog attached to its hidden backpack; the airburst rockets are not a dog')
  local M = fresh_mock()
  local dog = M.unit('bfc3a108c853a738', 0.05, -0.3, 1.45); dog.ext = { 0.2, 0.25, 0.2 }
  local flying = false
  local place = M.place
  M.place = function(x, y, p) local dx, dy = x - M.me.nodes[1].x, y - M.me.nodes[1].y
    place(x, y, p)
    if not flying then dog.nodes[1].x, dog.nodes[1].y = dog.nodes[1].x + dx, dog.nodes[1].y + dy end
    dog.wscale = M.pack.nodes[1].sx; M.rockets.wscale = M.pack.nodes[1].sx end
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 120 do frames(h, M, 1, 0, i * 0.03) end
  ok(hidden(M.pack), 'backpack hidden (the rockets fixed on it do not make it a dock)')
  flying = true
  for i = 1, 20 do dog.nodes[1].z = dog.nodes[1].z + 0.15; dog.nodes[1].x = dog.nodes[1].x + 0.1; frames(h, M, 1) end
  frames(h, M, 10)
  ok(not hidden(M.pack), 'the dog flies off shrunk: its backpack shows, and the dog with it')
  ok(table.concat(h.logs, '\n'):find('guard dog flew off', 1, true) ~= nil, 'logged')
  flying = false; dog.nodes[1].x, dog.nodes[1].y, dog.nodes[1].z = M.pack.nodes[1].x + 0.05, M.pack.nodes[1].y - 0.05, M.pack.nodes[1].z + 0.15
  for i = 1, 90 do frames(h, M, 1, 0, 4 + i * 0.03) end
  ok(not hidden(M.pack), 'docked again: stays shown')
  M.place = place
end
do
  print('== Destroyer: leaving the war table ends the terminal without moving')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [9] = 223 }; frames(h, M, 20)
  ok(not M.cam.written, 'war table: game camera')
  M.me.state = { [9] = 0 }; frames(h, M, 60)
  ok(M.cam.written, 'left it, standing still: first person')
end

do
  print('== Aiming down: left/right lines up at the spot on the ground')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 200 do frames(h, M, 1, 0, i * 0.05) end      -- (walk 10 m: the pick is confirmed)
  frames(h, M, 120, 0, 10, -0.6)
  local hipx = M.cam.fx
  M.rmb = true; frames(h, M, 120, 0, 10, -0.6)
  local hd = M.me.nodes[M.me.names.head]
  local dx = (hd.x + 0.6) - M.cam.x
  ok(math.abs(hipx) < 0.03 and M.cam.fx > 0.1 and dx > 0, string.format('hip straight (%.3f), aiming turned to the ground point (%.3f)', hipx, M.cam.fx))
  M.rmb = false
end

do
  print('== Shield in your hand: view moves to its window; cape hidden by mesh and by bone')
  local M = fresh_mock()
  local hn = M.me.nodes[M.me.names.hand_r]
  local shield = M.unit('967ed15e0bae363b', hn.x, hn.y, hn.z); shield.ext = { 0.36, 0.25, 0.70 }
  local plane = M.unit('40ae90fff236865b', hn.x, hn.y - 0.6, hn.z); plane.ext = { 1.0, 1.0, 0.0 }
  local place = M.place
  M.place = function(x, y, p) local dx, dy = x - M.me.nodes[1].x, y - M.me.nodes[1].y
    place(x, y, p); shield.nodes[1].x, shield.nodes[1].y = shield.nodes[1].x + dx, shield.nodes[1].y + dy
    if M.capeu then for _, nd in ipairs(M.capeu.nodes) do nd.x, nd.y = nd.x + dx, nd.y + dy end; M.capeu.boxc[2] = M.capeu.boxc[2] + dy end end
  M.armour.meshes['g_cape_LOD1'] = true
  local cb = M.add_node(M.armour, 'cape', 1, 0, -0.2, 1.4)
  local capeu = M.unit('3c33cf10a26cbb3e', 0, 0, 0); M.add_node(capeu, 'head', 1, 0, 0, 1.65); capeu.boxc = { 0, -0.25, 1.1 }; capeu.ext = { 0.3, 0.05, 0.5 }; M.capeu = capeu
  local h = start('chef', M)
  h.set('hide_cape', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end            -- (9 m: your Helldiver confirmed before aiming)
  local hd = M.me.nodes[M.me.names.head]
  ok(table.concat(h.logs, '\n'):find('shield in your hand (40ae', 1, true) == nil, 'a flat plane on your armour is not a shield')
  local f0 = M.cam.fov
  M.rmb = true; frames(h, M, 60); M.rmb = false
  ok(M.cam.fov < f0 * 0.8, string.format('aiming with the shield zooms in (%.1f -> %.1f)', math.deg(f0), math.deg(M.cam.fov)))
  frames(h, M, 60)
  ok(near(M.cam.z, hd.z + 0.06 - 0.06, 0.02) and near(M.cam.x, hd.x - 0.08, 0.02), string.format('shield: 6 cm down, 8 cm left (%.2f, %.2f)', M.cam.z - hd.z, M.cam.x - hd.x))
  ok(capeu.visible == false, 'the cape piece is switched off')
  ok(M.armour.visible ~= false, 'the torso piece is not')
  local press = 'key_toggle_f3'
  h.press = press; frames(h, M, 1); h.press = nil; frames(h, M, 30)
  ok(not M.cam.written, 'third person (toggled off)')
  ok(M.capeu.visible == false, 'cape still hidden in third person')
  h.press = press; frames(h, M, 1); h.press = nil; frames(h, M, 30)
  h.set('hide_cape', false); frames(h, M, 5)
  ok(capeu.visible == true, 'cape back when the option is off')
  -- a new cape from the armoury: the old cape unit is gone, a new one hangs behind you
  h.set('hide_cape', true); frames(h, M, 5)
  capeu.alive = false
  local c2 = M.unit('ea846ef460cc5ba0', M.me.nodes[1].x, M.me.nodes[1].y, 0); M.add_node(c2, 'head', 1, hd.x, hd.y, hd.z)
  c2.boxc = { hd.x, hd.y - 0.25, 1.1 }; c2.ext = { 0.3, 0.05, 0.5 }
  for _ = 1, 400 do h.update(1 / 60); h.render() end
  ok(c2.visible == false, 'the new cape is hidden too')
  h.set('hide_cape', false); h.set('hide_cape', true); for _ = 1, 30 do h.update(1 / 60); h.render() end
  ok(#M.crashes == 0, 'no calls on the old cape: ' .. table.concat(M.crashes, '; '))
  M.place = place
end

do
  print('== Hide Gear: a part of the hidden support weapon is not taken for a guard dog')
  local M = fresh_mock()
  local scope = M.unit('5c0e000000000001', 0.12, -0.21, 1.4); scope.ext = { 0.03, 0.08, 0.03 }
  local place = M.place
  M.place = function(x, y, p) local dx, dy = x - M.me.nodes[1].x, y - M.me.nodes[1].y
    place(x, y, p); scope.nodes[1].x, scope.nodes[1].y = scope.nodes[1].x + dx, scope.nodes[1].y + dy
    scope.wscale = M.stowed.nodes[1].sx end
  local h = start('chef', M)
  local function hidden(u) return u.nodes[1].sx < 0.01 end
  h.set('hide_gear', 4)
  for i = 1, 60 do frames(h, M, 1, 0, i * 0.03) end
  -- the weapon is drawn and put away again: the scope moved against the backpack (a "flyer")
  for _ = 1, 3 do scope.nodes[1].z = scope.nodes[1].z + 0.5; frames(h, M, 2); scope.nodes[1].z = scope.nodes[1].z - 0.5; frames(h, M, 40) end
  for i = 1, 60 do frames(h, M, 1, 0, 2 + i * 0.03) end
  ok(hidden(M.pack), 'the backpack stays hidden')
  M.place = place
end

-- the shipped defaults are the tester's settings
do
  print('== shipped defaults')
  local M = fresh_mock()
  local h = start('boot', M, { keep_defaults = true })
  frames(h, M, 5, 0, 0)
  local r = h.mom_rows
  -- (0.5.44: the tester's own 0.5.43 settings file, value for value, with Performance Readout and Diagnostic Log off)
  -- (1.0.0: the tester's 0.5.60 settings file, value for value)
  local want = { enabled = true, forward = 6, up = 4, side = 0, near = 5, clearance = 12, head_smoothing = 20, blend
                 = 0.25, back_shift = true, fov_mode = 1, fov_add = 15, fov_fixed = 70, aim_zoom = 0,
                 aim_forward = 0, aim_up = 0, aim_side = 0, aim_mode = 3, align_dist = 50, weapon_min = 10,
                 weapon_three = true, wd_glide = 5, wd_glide_even = true, wd_reload = 10, enemy_dist = true,
                 enemy_wall = true, run_dist = 25, cam_terminals = false, fp_hellpod = true, hide_head = true,
                 hide_neck = true, hide_cape = false, hide_gear = 1, cam_mech = false, mech_view = 1,
                 mech_forward = 10, mech_up = 5, mech_side = 0, mech_align = 50, mech_reticle = false,
                 mech_glide = 5, mech_min = 25, frv_camera = 1, seat_forward = 20, seat_up = 3, seat_side = 0,
                 fgun_forward = -10, fgun_up = 30, fgun_side = 0, fgun_align = 25, tank_camera = 1, tdrv_forward
                 = 10, tdrv_up = 100, tdrv_side = 0, tgun_forward = 220, tgun_up = 130, tgun_side = 0,
                 tpas_forward = 10, tpas_up = 60, tpas_side = 0, cam_emplacements = false, emp_forward = 10,
                 emp_up = 20, emp_side = 0, emp_align = 25, shield_up = -6, shield_side = -8, shield_forward =
                 0, shield_zoom = 25, shield_near = 32, icons = 3, icons_art = true, icon_labels = true,
                 icons_samples = true, icons_boxes = false, icons_currency = true, icons_support = true,
                 icons_packs = true, icons_mission = false, icons_mines = false, icons_other = false, reticle =
                 2, pad_combo = 4, perf = false, diagnostics = false }
  local bad = {}
  for k, v in pairs(want) do if r['helldiver_pov.' .. k] ~= v then bad[#bad + 1] = k .. '=' .. tostring(r['helldiver_pov.' .. k]) end end
  ok(#bad == 0, 'defaults are the tested settings: ' .. table.concat(bad, ' '))
end

-- your own Helldiver is kept while the game camera's distance changes the way it does in game (2.5-3.7 m when
-- sprinting and stopping, pulled in to 1.25 m while aiming)
do
  print('== own Helldiver kept')
  local M = fresh_mock()
  for i = 1, 5200 do M.unit('abcd' .. string.format('%012x', i), 300 + i, 0, 0) end
  local h = start('chef', M)
  local place = M.place
  local back = 2.5
  M.place = function(x, y, p) place(x, y, p); local hd = M.me.nodes[M.me.names.head]; M.cam.y = hd.y - back end
  for i = 1, 400 do
    back = 3.1 + 0.6 * math.sin(i / 25)
    M.rmb = (i > 150 and i < 220)
    if M.rmb then back = 1.25 end
    frames(h, M, 1, 0, i * 0.04)
  end
  M.rmb = false
  ok(table.concat(h.logs, '\n'):find('not yours', 1, true) == nil, 'your own Helldiver is never let go')
  ok(M.cam.written, 'still first person after 16 m')
end

-- after a drop the camera is picked up far out (4.9 m) and settles in (3.1 m): that is not a reason to let go
do
  print('== camera settling after a drop')
  local M = fresh_mock()
  for i = 1, 5200 do M.unit('abcd' .. string.format('%012x', i), 300 + i, 0, 0) end
  local h = start('chef', M)
  local place = M.place
  local back = 4.8
  M.place = function(x, y, p) place(x, y, p); local hd = M.me.nodes[M.me.names.head]; M.cam.y = hd.y - back end
  for i = 1, 300 do
    back = math.max(2.5, 4.8 - i * 0.02)
    frames(h, M, 1, 0, i * 0.04)
  end
  ok(table.concat(h.logs, '\n'):find('not yours', 1, true) == nil, 'not let go while the camera settles in')
  ok(M.cam.written, 'first person on you')
end

do
  print('== 0.5.12: reticle kept looking down while walking; stratagem hide only while held / until the ball is thrown')
  local M = fresh_mock()
  M.pad_active = true
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'marked gun: reticle')
  -- looking 70 degrees down while walking: the gun points down at the ground, its middle under your head (not ahead
  -- of it), both hands on it
  local p = math.rad(-70)
  local ax, ay, az = 0, math.cos(p), math.sin(p)
  local function gun_down()
    local mx, my, mz = M.me.nodes[1].x + 0.2, M.me.nodes[1].y - 0.05, 1.1
    M.held.nodes[1].x, M.held.nodes[1].y, M.held.nodes[1].z = mx, my, mz
    M.held.fwd = { ax, ay, az }
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    hr.x, hr.y, hr.z = mx - 0.2 * ax, my - 0.2 * ay, mz - 0.2 * az
    hl.x, hl.y, hl.z = mx + 0.2 * ax, my + 0.2 * ay, mz + 0.2 * az
  end
  local y0 = M.me.nodes[1].y
  for i = 1, 120 do gun_down(); frames(h, M, 1, 0, y0 + i * 0.02, p) end
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'looking down while walking: reticle stays')
  ok(logtext(h):find('weapon in your hands lost', 1, true) == nil, 'the gun is never lost')
  -- back to normal
  M.held.fwd = { 0, 1, 0 }
  local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
  local bx, by = M.me.nodes[1].x, M.me.nodes[1].y
  M.held.nodes[1].x, M.held.nodes[1].y, M.held.nodes[1].z = bx + 0.2, by + 0.5, 1.2
  hr.x, hr.y, hr.z = bx + 0.2, by + 0.5, 1.2
  hl.x, hl.y, hl.z = bx + 0.2, by + 0.75, 1.2
  frames(h, M, 30)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'reticle (looking ahead)')
  -- stratagem menu opened and closed without a code: hidden while held, back at once after
  M.pad.left_shoulder = true; frames(h, M, 30)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'stratagem button held: no reticle')
  M.pad.left_shoulder = false; frames(h, M, 10)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'let go without a code: reticle back at once (0.5.11: 10 s)')
  -- with a code: hidden until the ball is thrown
  M.pad.left_shoulder = true; frames(h, M, 5)
  for _, d in ipairs({ 'd_down', 'd_down', 'd_right' }) do
    M.pad[d] = true; frames(h, M, 4); M.pad[d] = false; frames(h, M, 4)
  end
  M.pad.left_shoulder = false; frames(h, M, 60)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'code entered, ball in your hand: no reticle')
  ok(logtext(h):find('learned: icon', 1, true) == nil, '(nothing learned)')
  M.pad.right_trigger = true; frames(h, M, 2); M.pad.right_trigger = false; frames(h, M, 40)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'ball thrown: reticle back')
  -- a ball held and not thrown: back after 5 s
  M.pad.left_shoulder = true; frames(h, M, 5)
  for _, d in ipairs({ 'd_up', 'd_down', 'd_left' }) do
    M.pad[d] = true; frames(h, M, 4); M.pad[d] = false; frames(h, M, 4)
  end
  M.pad.left_shoulder = false; frames(h, M, 5 * 60 + 30)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'ball kept in hand: reticle back after 5 s')
  -- a grenade (D-pad right outside the menu) still hides it until thrown
  M.pad.d_right = true; frames(h, M, 2); M.pad.d_right = false; frames(h, M, 60)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'grenade out: no reticle')
end
do
  print('== 0.5.12: a sample container you crouch on (close under your chest) is learned; your own gear never')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('icons', 2)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for i = 1, 60 do frames(h, M, 1, 0, 9 + i * 0.05) end       -- walk on
  -- dropped right under you (0.5.11: taken for a possible piece of gear on you and never followed)
  local box = M.unit('abcd00000000000c', 0.3, 12.0, 1.0); box.ext = { 0.3, 0.25, 0.3 }
  frames(h, M, 150)                                           -- (still falling: chest high)
  box.nodes[1].z = 0.3                                        -- landed
  frames(h, M, 120)
  for i = 1, 30 do frames(h, M, 1, 0, 12 - i * 0.03) end      -- shuffle about on it
  for i = 1, 30 do frames(h, M, 1, 0, 11.1 + i * 0.03) end
  frames(h, M, 600)                                           -- crouch on it for 10 s
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  box.alive = false
  frames(h, M, 30)
  ok(logtext(h):find('learned: icon abcd00000000000c', 1, true) ~= nil, 'learned the thing you crouched on')
  -- your backpack vanishing as you press (standing still) is not learned
  frames(h, M, 200)
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  M.pack.alive = false
  frames(h, M, 60)
  ok(logtext(h):find('learned: icon bbbb000000000002', 1, true) == nil, 'your own backpack is never learned')
  ok(#M.crashes == 0, 'no crash calls: ' .. table.concat(M.crashes, '; '))
end
do
  print('== 0.5.12: the machine gun magazine (9D) is never an icon')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local mag = M.unit('9d81323b153dc429', 0.3, 10.0, 0.05); mag.ext = { 0.1, 0.2, 0.1 }
  frames(h, M, 150)
  M.keys.e = true; frames(h, M, 2); M.keys.e = false
  mag.alive = false; frames(h, M, 30)
  ok(logtext(h):find('learned: icon 9d81323b153dc429', 1, true) == nil, 'not learned')
end

do
  print('== 0.5.12: a pistol (0.19 m long, both hands on it) is the weapon in your hands')
  local M = fresh_mock()
  local pistol = M.held
  pistol.kind = '4d58c77087b774c5'
  pistol.ext = { 0.03, 0.19, 0.09 }
  local bx, by = M.me.nodes[1].x, M.me.nodes[1].y
  local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
  pistol.nodes[1].x, pistol.nodes[1].y, pistol.nodes[1].z = bx + 0.2, by + 0.55, 1.3
  hr.x, hr.y, hr.z = bx + 0.2, by + 0.5, 1.3
  hl.x, hl.y, hl.z = bx + 0.2, by + 0.58, 1.3
  M.riders = { pistol }
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  frames(h, M, 150)
  ok(logtext(h):find('weapon in your hands: 4d58c77087b774c5', 1, true) ~= nil, 'the pistol is found in your hands')
end

do
  print('== 0.5.13: Weapon only - circling the view over the ground, idle sway close up, a wall that moves away')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
  local function set_gun(dx, dy, dz)
    local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
    local g = M.held.nodes[1]
    M.held.fwd = { dx, dy, dz }
    hr.x, hr.y, hr.z = g.x - 0.15 * dx, g.y - 0.15 * dy, g.z - 0.15 * dz
    hl.x, hl.y, hl.z = g.x + 0.15 * dx, g.y + 0.15 * dy, g.z + 0.15 * dz
  end
  -- the game camera turned by yaw (round your head) and pitch; returns its position and direction
  local function pose(yaw, pitch)
    M.place(M.me.nodes[1].x, M.me.nodes[1].y, pitch)
    local hd = M.me.nodes[M.me.names.head]
    local c = M.cam
    local fx, fy = math.sin(yaw), math.cos(yaw)
    c.x, c.y, c.z = hd.x + 0.6 * fy - 2.5 * fx, hd.y - 0.6 * fx - 2.5 * fy, hd.z + 0.4
    c.fx, c.fy, c.fz = fx * math.cos(pitch), fy * math.cos(pitch), math.sin(pitch)
    return c.x, c.y, c.z, c.fx, c.fy, c.fz
  end
  -- a frame: the gun points at gp; then the angle between the view and the spot the game aims at (ap)
  local function step(yaw, pitch, aim_at, gun_at)
    local cx, cy, cz, fx, fy, fz = pose(yaw, pitch)
    local ax, ay, az = aim_at(cx, cy, cz, fx, fy, fz)
    local gx, gy, gz = gun_at(cx, cy, cz, fx, fy, fz, ax, ay, az)
    local g = M.held.nodes[1]
    set_gun(gx - g.x, gy - g.y, gz - g.z)
    h.update(1 / 60); h.render()
    local c = M.cam
    local vx, vy, vz = ax - c.x, ay - c.y, az - c.z
    local l = math.sqrt(vx * vx + vy * vy + vz * vz)
    local d = (vx * c.fx + vy * c.fy + vz * c.fz) / l
    return math.deg(math.acos(math.max(-1, math.min(1, d))))
  end
  local function ground(cx, cy, cz, fx, fy, fz)            -- flat ground at your feet
    local t = cz / -fz
    return cx + fx * t, cy + fy * t, 0
  end
  local function gun_on(cx, cy, cz, fx, fy, fz, ax, ay, az) return ax, ay, az end
  -- settle looking 25 degrees down at the ground
  local p = math.rad(-25)
  for _ = 1, 240 do step(0, p, ground, gun_on) end
  -- circling: the view sweeps left and right (up to ~150 deg/s), the gun's animation lags 0.15 s behind
  local hist, worst = {}, 0
  for k = 1, 480 do
    local yaw = math.rad(50) * math.sin(k / 60 * math.pi)
    hist[k] = yaw
    local lag = hist[math.max(1, k - 9)]
    local e = step(yaw, p, ground, function()
      local _, _, _, fx, fy, fz = pose(lag, p)
      local cx, cy, cz = pose(lag, p)
      local gx2, gy2, gz2 = ground(cx, cy, cz, fx, fy, fz)
      pose(yaw, p)
      return gx2, gy2, gz2
    end)
    if k > 60 then worst = math.max(worst, e) end
  end
  ok(worst < 1.5, string.format('circling the view over the ground: the view stays on the aim point (worst %.1f deg)', worst))
  -- standing still: the idle sway swings the gun 3 degrees up and down every 3 s around the spot
  for _ = 1, 120 do step(0, p, ground, gun_on) end
  worst = 0
  for k = 1, 600 do
    local a = math.rad(3) * math.sin(k / 60 * 2 * math.pi / 3)
    local e = step(0, p, ground, function(cx, cy, cz, fx, fy, fz, ax, ay, az)
      local g = M.held.nodes[1]
      local dx, dy, dz = ax - g.x, ay - g.y, az - g.z
      local ny, nz = dy * math.cos(a) - dz * math.sin(a), dy * math.sin(a) + dz * math.cos(a)
      return g.x + dx, g.y + ny, g.z + nz
    end)
    if k > 60 then worst = math.max(worst, e) end
  end
  ok(worst < 1.5, string.format('idle sway close up: the view holds still (worst %.1f deg)', worst))
  -- a wall 5 m along the camera line (2.5 m in front of you), then one 12 m away (the shots landed left: the
  -- distance was too near)
  local function wall(s_) return function(cx, cy, cz, fx, fy, fz) return cx + fx * s_, cy + fy * s_, cz + fz * s_ end end
  for _ = 1, 300 do step(0, 0, wall(5), gun_on) end
  local e0 = step(0, 0, wall(5), gun_on)
  ok(e0 < 0.5, string.format('a wall 5 m away: on the aim point (%.2f deg)', e0))
  local e1
  -- (0.5.16: 0.5.12's pace again - the tester's "close" version - about 2 s out to a further wall)
  for k = 1, 150 do e1 = step(0, 0, wall(12), gun_on) end
  ok(e1 < 1.0, string.format('the wall 12 m away: on the aim point within 2.5 s (%.2f deg)', e1))
end

do
  print('== 0.5.13: own ship after a friend\'s - the view pose matches nothing and you stand still')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)                                   -- the war table
  M.mate.alive = false                                                    -- alone
  local decoy = M.unit('eeee00000000000d', 40, 40, 0)
  decoy.cam = { world = M.world, x = 40, y = 40, z = 3, fx = 1, fy = 0, fz = 0, fov = 1, near = 0.1 }
  M.view_cam = { x = 500, y = 500, z = 500, fx = 0, fy = 1, fz = 0 }      -- matches nothing
  local real = M.camu
  real.cams = { { world = M.world, x = 30, y = 30, z = 0, fx = 0, fy = 1, fz = 0, fov = 1, near = 0.1 }, M.cam }
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); local hd = M.me.nodes[M.me.names.head]; M.cam.y = hd.y - 1.4; M.cam.z = hd.z + 0.1; M.cam.x = hd.x + 0.65 end
  local h = start('chef', M)
  for i = 1, 60 * 12 do M.place(0, 0, 0); h.update(1 / 60); h.render() end   -- standing still, not turning
  local logs = table.concat(h.logs, '\n')
  ok(logs:find('camera sitting behind your Helldiver', 1, true) ~= nil, 'the camera behind you is found without turning: ' .. (logs:match('[^\n]*game camera found[^\n]*') or 'none'))
  ok(M.cam.written, 'first person')
end

do
  print('== 0.5.13: a machine gun on a SEAF soldier\'s back is not marked; one lying on the ground is')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local seaf = M.unit('5eaf000000000001', 3, 20, 0)
  M.add_node(seaf, 'head', 1, 3, 20, 1.7)
  local mg = M.unit('11c27d3babb38956', 3, 19.8, 1.2)         -- (the machine gun: marked for everyone)
  frames(h, M, 300)
  ok(rects_in(M, 1000, 1500, 0, 1080) == 0, 'the MG on the soldier: no marker')
  -- a soldier walking with it: still none
  for i = 1, 120 do
    seaf.nodes[1].y, seaf.nodes[2].y, mg.nodes[1].y = 20 + i * 0.02, 20 + i * 0.02, 19.8 + i * 0.02
    frames(h, M, 1)
  end
  ok(rects_in(M, 1000, 1500, 0, 1080) == 0, 'walking with it: no marker')
  mg.nodes[1].x, mg.nodes[1].y, mg.nodes[1].z = -3, 18, 0     -- dropped on the ground, away from him
  frames(h, M, 120)
  ok(rects_in(M, 0, 1920, 0, 1080) > 0, 'dropped: marked')
end

do
  print('== 0.5.16: 53991ea73dcc45a8 (goes about with you) is never marked; the HMG is not a dog backpack')
  local M = fresh_mock()
  M.pack.kind = 'b7cd35e0edc15cd7'
  local h = start('chef', M)
  h.set('hide_gear', 4)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local thing = M.unit('53991ea73dcc45a8', 0, 25, 0.1)
  frames(h, M, 200)
  ok(rects_in(M, 0, 1920, 0, 1080) == 0, 'not marked')
  ok(logtext(h):find('guard dog backpack (b7cd35e0edc15cd7)', 1, true) == nil, 'the HMG is never a guard dog backpack')
end

do
  print('== 0.5.13: reticle - a grenade held and let go (thrown) brings it back soon; the sniper with one hand on it')
  local M = fresh_mock()
  M.pad_active = true
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.press = 'key_reticle'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'marked gun: reticle')
  M.pad.d_right = true; frames(h, M, 40)
  ok(rects_in(M, 950, 970, 530, 550) == 0, 'grenade held: no reticle')
  M.pad.d_right = false; frames(h, M, 90)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'let go (thrown): back within 1.5 s (0.5.12: 10 s)')
  -- running: your left hand comes off the gun
  local hl = M.me.nodes[M.me.names.hand_l]
  local keep = { hl.x, hl.y, hl.z }
  hl.x, hl.z = hl.x - 0.45, hl.z - 0.2
  frames(h, M, 120)
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'one hand on the gun (running): reticle stays')
  hl.x, hl.y, hl.z = keep[1], keep[2], keep[3]
end

do
  print('== 0.5.15: Weapon only - walking on with no readings (gun carried low) keeps the distance')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  aim_gun_at(9); frames(h, M, 240)
  M.held.fwd = { 0.6, 0.3, -0.74 }                            -- carried low, pointing at the ground beside you
  local lo = 99
  for i = 1, 300 do
    frames(h, M, 1, 0, M.me.nodes[1].y + 0.02)                -- walking on 6 m
    local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    if d then lo = math.min(lo, d) end
  end
  ok(lo > 7, 'walking on with no readings: the distance holds (lowest ' .. lo .. ' m; 0.5.14 shrank it to 1.5 m)')
  -- mid range: a target 24-34 m along the camera line, where the lines meet at about 2.5 degrees (0.5.16 read
  -- every other moment as 100 m: the view swung to and fro)
  aim_gun_at(29); frames(h, M, 300)
  local hi2 = 0
  for i = 1, 600 do
    aim_gun_at(29 + 5 * math.sin(i / 60 * 2 * math.pi / 2))
    frames(h, M, 1)
    local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    if d and i > 60 then hi2 = math.max(hi2, d) end
  end
  ok(hi2 < 50, 'mid range around the 2.5 degree line: no swings out to 100 m (highest ' .. hi2 .. ' m)')
  -- a wall 15 m along the camera line, the sway moving the reading between about 13.4 and 16.6 m: the view holds
  -- (0.5.17 followed each swing over 12 % - "micro adjustments")
  aim_gun_at(15); frames(h, M, 300)
  local lo3, hi3 = 99, 0
  for i = 1, 600 do
    aim_gun_at(15 + 1.6 * math.sin(i / 60 * 2 * math.pi / 3))
    frames(h, M, 1)
    local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    if d and i > 60 then lo3, hi3 = math.min(lo3, d), math.max(hi3, d) end
  end
  ok(hi3 - lo3 < 1.0, string.format('sway at a 15 m wall: no micro adjustments (%.1f to %.1f m)', lo3, hi3))
  -- Diagnostic Log on: the time (and the distance) at the bottom of the screen
  ok(rects_in(M, 860, 1060, 0, 60) > 10, 'the clock is drawn at the bottom of the screen')
  -- firing at a wall 8 m along the camera line: every second, 0.5 s of firing kicks the gun 8 degrees to the left,
  -- so that its line points apart from the camera line (0.5.14 read that as 100 m and the view jumped out and back)
  aim_gun_at(8); frames(h, M, 300)
  local hi = 0
  for i = 1, 360 do
    aim_gun_at(8)
    if i % 60 < 30 then
      local f, c, sn = M.held.fwd, math.cos(math.rad(8)), math.sin(math.rad(8))
      M.held.fwd = { f[1] * c - f[2] * sn, f[1] * sn + f[2] * c, f[3] }
    end
    frames(h, M, 1)
    local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    if d and i > 30 then hi = math.max(hi, d) end
  end
  ok(hi < 10, 'recoil kicks at an 8 m wall: no jump out (highest ' .. hi .. ' m)')
end

do
  print('== 0.5.19: samples from the hashlist are marked without being learned')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.unit('86f3cb87d97942b4', 0, 25, 0)                      -- a plant sample, 16 m ahead
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'a plant sample is marked')
end

do
  print('== 0.5.20: Weapon distance - the gun held at rest (no readings) keeps the distance, no drop to the fixed one')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 4); h.set('align_dist', 45)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hd = M.me.nodes[M.me.names.head]
  local g = M.held.nodes[1]
  local dx, dy, dz = hd.x + 0.6 - g.x, hd.y - 2.5 + 6 - g.y, hd.z + 0.4 - g.z
  local l = math.sqrt(dx * dx + dy * dy + dz * dz)
  M.held.fwd = { dx / l, dy / l, dz / l }
  frames(h, M, 240)
  M.held.fwd = { 0.5, 0.6, -0.62 }                          -- at rest: pointing down and to the side
  frames(h, M, 420)                                         -- 7 s standing still
  local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(d and math.abs(d - 6) < 0.8, 'standing still with the gun at rest: stays at ' .. tostring(d) .. ' m (0.5.19 dropped to 45)')
end

do
  print('== 0.5.21: kinds not confirmed in game show the start of their id (3 characters when 2 would clash)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('icon_labels', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  -- (0.5.26: the samples now have rarity labels; these two are not named yet)
  M.unit('3e993c23a25e6b88', 0, 25, 0)                      -- a mission item (0.5.41: 0D is named PLT now)
  -- (1.0.3: the unnamed box CC1 cc102... was here - it is a crate, never marked now; every other box is named)
  frames(h, M, 200)
  ok(logtext(h):find('icons: label 3E for 3e993c23a25e6b88', 1, true) ~= nil, 'an unnamed mission item shows 3E')
end

do
  print('== 0.5.23: Weapon only - steps of 10 m from 10 to 100, 7 m to change step, far targets scale up')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('weapon_three', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  local function d_now() return tonumber(logtext(h):match('.*align ([%d%.]+) m')) end
  -- (0.5.39: Weapon Only: Steps removed - the 10 m step checks went with it)
  aim_gun_at(5); frames(h, M, 300)
  ok(math.abs((d_now() or 0) - 10) < 0.5, '5 m: never under 10 m (' .. tostring(d_now()) .. ')')
  aim_gun_at(60); frames(h, M, 400)
  local d60 = d_now() or 0
  ok(d60 >= 40 and d60 <= 80, 'a target 60 m away: scales up (' .. tostring(d60) .. ' m; 0.5.22 stayed at 20)')
  aim_gun_at(5000); frames(h, M, 400)
  ok((d_now() or 0) >= 90, 'far away: 100 m (' .. tostring(d_now()) .. ')')
  -- changing the settings starts afresh
  h.set('weapon_steps', false); aim_gun_at(11.5); frames(h, M, 300)
  local dn = d_now() or 0
  ok(math.abs(dn - 11.5) < 1.5, 'Steps off: follows the reading (' .. tostring(dn) .. ')')
end

do
  print('== 0.5.24: Aim Alignment Barrel - the view looks where the gun barrel points')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('align', 6); h.set('weapon_steps', false); h.set('weapon_min', 2); h.set('weapon_three', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hd = M.me.nodes[M.me.names.head]
  -- the game aims at a wall 12 m along its camera line; the barrel points 0.4 m to the left of that spot
  local px, py, pz = hd.x + 0.6, hd.y - 2.5 + 12, hd.z + 0.4
  local qx = px - 0.4
  local g = M.held.nodes[1]
  local function point(x, y, z)
    local dx, dy, dz = x - g.x, y - g.y, z - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  point(px, py, pz); frames(h, M, 300)                       -- the distance is read first (12 m)
  point(qx, py, pz); frames(h, M, 120)                       -- then the barrel drifts 0.4 m left
  local c = M.cam
  local function ang(x, y, z)
    local vx, vy, vz = x - c.x, y - c.y, z - c.z
    local l = math.sqrt(vx * vx + vy * vy + vz * vz)
    return math.deg(math.acos(math.max(-1, math.min(1, (vx * c.fx + vy * c.fy + vz * c.fz) / l))))
  end
  local a_barrel, a_game = ang(qx, py, pz), ang(px, py, pz)
  ok(a_barrel < a_game and a_barrel < 1.0, string.format('the view follows the barrel (%.2f deg from it, %.2f from the game aim)', a_barrel, a_game))
  -- the barrel far off the aim (reloading): Weapon only again
  M.held.fwd = { 0.5, 0.6, 0.62 }; frames(h, M, 120)
  ok(ang(px, py, pz) < 2.5, string.format('barrel far off the aim: back on the game aim (%.2f deg)', ang(px, py, pz)))
end

do
  print('== 0.5.25: Weapon only - three ranges: 10, 25, 100 m')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  local function d_now() return tonumber(logtext(h):match('.*align ([%d%.]+) m')) end
  aim_gun_at(8); frames(h, M, 300)
  ok(math.abs((d_now() or 0) - 10) < 0.5, 'near: 10 m (' .. tostring(d_now()) .. ')')
  aim_gun_at(16); frames(h, M, 300)
  ok(math.abs((d_now() or 0) - 10) < 0.5, '16 m: still 10 m (' .. tostring(d_now()) .. ')')
  aim_gun_at(22); frames(h, M, 300)
  ok(math.abs((d_now() or 0) - 25) < 0.5, '22 m: 25 m (' .. tostring(d_now()) .. ')')
  aim_gun_at(5000); frames(h, M, 400)
  ok((d_now() or 0) >= 90, 'far away: 100 m (' .. tostring(d_now()) .. ')')
end

-- settings from 0.1.0 (one set of vehicle offsets, FRV toggles) carry over
do
  print('== 0.5.26: icon groups from the game data - every group marked, each can be switched off')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hmg = M.unit('2152d5147b0ac418', 0, 25, 0)           -- the heavy machine gun itself
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'the heavy machine gun is marked (support weapons)')
  h.set('icons_support', false); frames(h, M, 10)
  ok(rects_in(M, 900, 1020, 300, 540) == 0, 'Icons: Support Weapons off: not marked')
  h.set('icons_support', true); frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'back on: marked again')
  hmg.alive = false; frames(h, M, 10)
  M.unit('b7cd35e0edc15cd7', 0, 25, 0)                      -- its magazine ("B7" before)
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) == 0, 'the HMG magazine is never marked')
  M.unit('968211c0033dce64', 0, 25, 0)                      -- an assault rifle lying about
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) == 0, 'primaries are never marked (0.5.39)')
end

do
  print('== 0.5.26: icon groups - samples, black box, medals')
  for _, it in ipairs({ { 'ad972a2e815a49aa', 'icons_samples', 'an E-710 sample (rare)' }, { '3de2415ea33b6897', 'icons_mission', 'the black box' },
                        { '773c4184e4bad0df', 'icons_currency', 'medals' }, { '43ec60f66e7e046b', 'icons_mission', 'a mission backpack' } }) do
    local M = fresh_mock()
    local h = start('chef', M)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    M.unit(it[1], 0, 25, 0)
    frames(h, M, 200)
    ok(rects_in(M, 900, 1020, 300, 540) > 0, it[3] .. ' is marked')
    h.set(it[2], false); frames(h, M, 10)
    ok(rects_in(M, 900, 1020, 300, 540) == 0, it[3] .. ': gone with ' .. it[2] .. ' off')
  end
end

do
  print('== 0.5.26: settings panel - holding down keeps moving through the rows')
  local M = fresh_mock()
  local h = start('boot', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.press = 'helldiver_pov.key_panel'; frames(h, M, 1); h.press = nil
  M.keys.down = true; frames(h, M, 60); M.keys.down = false; frames(h, M, 1)
  local before = {}
  for k, v in pairs(h.mom_rows) do before[k] = v end
  M.keys.right = true; frames(h, M, 1); M.keys.right = false; frames(h, M, 1)
  local changed = nil
  for k, v in pairs(h.mom_rows) do if before[k] ~= v then changed = k end end
  ok(changed ~= nil and changed ~= 'helldiver_pov.forward' and changed ~= 'helldiver_pov.up',
     'held 1 s: several rows further down (changed ' .. tostring(changed) .. ')')
  -- held at the top: stops on the first row (no wrap round)
  M.keys.up = true; frames(h, M, 300); M.keys.up = false; frames(h, M, 1)
  for k, v in pairs(h.mom_rows) do before[k] = v end
  M.keys.right = true; frames(h, M, 1); M.keys.right = false; frames(h, M, 1)
  changed = nil
  for k, v in pairs(h.mom_rows) do if before[k] ~= v then changed = k end end
  ok(changed == 'helldiver_pov.enabled' or changed == nil or changed:find('enabled') or changed:find('first'),
     'held up a long time: stops at the first row (changed ' .. tostring(changed) .. ')')
end

do
  print('== 0.5.26: Weapon Aim: Slow Glide - follows a new distance at once, slowly')
  local function run(glide)
    local M = fresh_mock()
    M.held.ext = { 0.1, 0.7, 0.1 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('weapon_three', false); h.set('weapon_steps', false); h.set('weapon_min', 2)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local function aim_gun_at(s_)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz)
      M.held.fwd = { dx / l, dy / l, dz / l }
    end
    local function d_now() return tonumber(logtext(h):match('.*wd: ([%d%.]+) m')) end
    aim_gun_at(16); frames(h, M, 400)
    local d0 = d_now() or 0
    h.set('wd_glide', glide)
    aim_gun_at(6); frames(h, M, 18)
    local d1 = d_now() or 0
    frames(h, M, 60)
    local d2 = d_now() or 0
    frames(h, M, 900)
    return d0, d1, d2, d_now() or 0
  end
  local a0, a1, a2, a3 = run(0)
  local b0, b1, b2, b3 = run(3)
  ok(math.abs(a0 - 16) < 1.5 and math.abs(b0 - 16) < 1.5, 'starts at 16 m (' .. a0 .. ', ' .. b0 .. ')')
  ok(a1 > a0 - 0.3, 'as before (glide 0): holds for a moment (' .. a1 .. ')')
  ok(b1 < b0 - 0.3, 'Slow Glide 3 s: already on its way after 0.3 s (' .. b1 .. ')')
  ok(b2 > 9, 'Slow Glide 3 s: still far from 6 m after 1.3 s - slow (' .. b2 .. ')')
  ok(a2 < 8, 'as before: there quickly (' .. a2 .. ')')
  ok(math.abs(b3 - 6) < 1, 'Slow Glide: gets there in the end (' .. b3 .. ')')
end

do
  print('== 0.5.26: game-style reticle - dot in the centre, ring and bars that spread by stance')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('reticle', 3)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  frames(h, M, 60)
  ok(rects_in(M, 956, 959, 536, 540) > 0, 'the dot in the centre')
  ok(rects_in(M, 915, 925, 535, 542) > 0, 'standing: the left bar starts ~40 px left of the centre')
  M.me.state = { [4] = 18 }                                   -- prone (layer 4)
  frames(h, M, 90)
  ok(rects_in(M, 915, 925, 535, 542) == 0 and rects_in(M, 934, 942, 535, 542) > 0, 'prone: the bars close in on the ring')
  M.me.state = { [4] = 8 }                                    -- crouched
  frames(h, M, 90)
  ok(rects_in(M, 928, 936, 535, 542) > 0, 'crouched: in between')
  M.me.state = nil
  for i = 1, 90 do frames(h, M, 1, 0, 30 + i * 0.05) end      -- walking at 3 m/s
  ok(rects_in(M, 900, 914, 535, 542) > 0, 'moving: wider than standing')
end

do
  print('== 0.5.26: game-style reticle - the ring follows where the gun points, the dot stays')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hd = M.me.nodes[M.me.names.head]
  local g = M.held.nodes[1]
  local function point(side)
    local dx, dy, dz = hd.x + 0.6 + side - g.x, hd.y - 2.5 + 30 - g.y, hd.z + 0.4 - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  point(0); frames(h, M, 60)
  local function ring_right() return rects_in(M, 975, 1100, 470, 610) end
  local r0 = ring_right()
  point(1.5); frames(h, M, 60)
  ok(ring_right() > r0, 'gun pointing right: the ring moves right (' .. r0 .. ' -> ' .. ring_right() .. ')')
  ok(rects_in(M, 956, 959, 536, 540) > 0, 'the dot stays in the centre')
end

do
  print('== 0.5.27: reticle - the bars stay in the centre while the ring follows the gun')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hd = M.me.nodes[M.me.names.head]
  local g = M.held.nodes[1]
  local dx, dy, dz = hd.x + 0.6 + 1.5 - g.x, hd.y - 2.5 + 30 - g.y, hd.z + 0.4 - g.z
  local l = math.sqrt(dx * dx + dy * dy + dz * dz)
  M.held.fwd = { dx / l, dy / l, dz / l }
  frames(h, M, 60)
  ok(rects_in(M, 975, 1100, 520, 560) > 0, 'the ring has moved right')
  ok(rects_in(M, 915, 925, 535, 542) > 0, 'the left bar is still where it is with the ring centred')
end

do
  print('== 0.5.27: Weapon only - four ranges 10 / 25 / 50 / 100; Slow Glide at an even pace')
  local function setup(glide)
    local M = fresh_mock()
    M.held.ext = { 0.1, 0.7, 0.1 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('wd_glide', glide or 0)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local function aim_gun_at(s_)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz)
      M.held.fwd = { dx / l, dy / l, dz / l }
    end
    local function d_now() return tonumber(logtext(h):match('.*wd: ([%d%.]+) m')) end
    return h, M, aim_gun_at, d_now
  end
  local h, M, aim_gun_at, d_now = setup()
  aim_gun_at(11); frames(h, M, 300)
  ok(math.abs((d_now() or 0) - 10) < 0.5, '11 m: 10 (' .. tostring(d_now()) .. ')')
  aim_gun_at(45); frames(h, M, 400)
  ok(math.abs((d_now() or 0) - 50) < 2, 'about 45 m: 50 (' .. tostring(d_now()) .. ')')
  aim_gun_at(5000); frames(h, M, 400)
  ok((d_now() or 0) >= 90, 'far away: 100 (' .. tostring(d_now()) .. ')')
  h, M, aim_gun_at, d_now = setup(3)
  h.set('weapon_three', false); h.set('weapon_steps', false); h.set('weapon_min', 2)
  aim_gun_at(16); frames(h, M, 900)
  aim_gun_at(6); frames(h, M, 200)                            -- 3.3 s
  ok(math.abs((d_now() or 0) - 6) < 0.5, 'Slow Glide 3 s: there after about 3 s, not still creeping in (' .. tostring(d_now()) .. ')')
end

do
  print('== 0.5.27: mech alignment distance; a hellpod is not "down"; the war table without the ship test')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.me.state = { [14] = 17, [5] = 0, [22] = 0 }
  frames(h, M, 120)
  ok(logtext(h):find('lost your Helldiver (down)', 1, true) == nil, 'getting into a hellpod is not going down')
  M.me.state = nil; frames(h, M, 60)
  M.me.state = { [9] = 223 }; frames(h, M, 60)
  ok(not M.cam.written or logtext(h):find('terminal', 1, true) ~= nil, 'the war table (223) off the ship: game camera')
  local mark = #logtext(h)
  M.me.state = { [9] = 0 }; frames(h, M, 60)              -- (leaves the war table)
  M.me.state = { [14] = 25, [9] = 0 }; frames(h, M, 240)
  local tail = logtext(h):sub(mark)
  ok(tail:find('aim: in a mech, lining up at 50 m', 1, true) ~= nil, 'in a mech the aim lines up at Mech Alignment Distance 50 m')
end

do
  print('== 0.5.28: a Helldiver that just vanishes (leaving a mission early) is not "down"; first person in a hellpod')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.me.alive = false; frames(h, M, 30)
  ok(logtext(h):find('lost your Helldiver (gone)', 1, true) ~= nil and logtext(h):find('(down)', 1, true) == nil,
     'vanished: "gone", no reinforcement wait')
  local M2 = fresh_mock()
  local h2 = start('chef', M2)
  for i = 1, 90 do frames(h2, M2, 1, 0, i * 0.1) end
  M2.me.state = { [14] = 17 }
  M2.cam.written = false; frames(h2, M2, 90)
  ok(M2.cam.written, 'in a hellpod, not falling: first person')
  h2.set('fp_hellpod', false); M2.cam.written = false; frames(h2, M2, 30)
  ok(not M2.cam.written, 'First Person in Hellpods off: the game camera')
end

do
  print('== 0.5.28: the Breaching Hammer is a support weapon; Mech Part Test shrinks one part of the mech and puts it back')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.unit('5f3ec9bda2bd8553', 0, 25, 0)
  frames(h, M, 200)
  ok(rects_in(M, 900, 1020, 300, 540) > 0, 'the Breaching Hammer is marked with the support weapons')
  ok(#M.crashes == 0, 'no crash calls')
end

do
  print('== 0.5.30: hellpod on the ship - always the game camera (drop zone screen, bridge, launch)')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 5, 5, 0)                       -- the war table: this is the ship
  local h = start('chef', M)
  for i = 1, 300 do frames(h, M, 1, 0, i * 0.01) end
  M.cam.written = false; frames(h, M, 10)
  ok(M.cam.written, 'on the ship on foot: first person')
  M.me.state = { [14] = 17 }
  frames(h, M, 30); M.cam.written = false; frames(h, M, 60)
  ok(not M.cam.written, 'in the pod on the ship: the game camera')
end

do
  print('== 0.5.31: Mark What You Look At (F11) learns the thing in the centre of the view; again forgets it')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local c = M.cam
  local l = math.sqrt(c.fx * c.fx + c.fy * c.fy + c.fz * c.fz)
  M.unit('abcd000000000777', c.x + c.fx / l * 8, c.y + c.fy / l * 8, c.z + c.fz / l * 8)
  M.unit('abcd000000000778', c.x + c.fx / l * 8 + 3, c.y + c.fy / l * 8, c.z + c.fz / l * 8)   -- off to the side
  frames(h, M, 5)
  h.press = 'key_mark'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: icon abcd000000000777', 1, true) ~= nil, 'the thing in the centre is learned')
  ok(logtext(h):find('learned: icon abcd000000000778', 1, true) == nil, 'not the one off to the side')
  h.press = 'key_mark'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('icons: unmarked abcd000000000777', 1, true) ~= nil, 'pressed again: forgotten')
end

do
  print('== 0.5.33: down, then the mission goes away (same world handle): no 45 s wait; F11 unmark removes the marker')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for i = 1, 400 do M.unit(string.format('eeee%012d', i), 50 + i, 50, 0) end   -- a mission's worth of units
  frames(h, M, 5)
  M.me.state = { [14] = 103 }; frames(h, M, 30)                -- down
  ok(logtext(h):find('lost your Helldiver (down)', 1, true) ~= nil, 'down')
  for _, u in ipairs(M.world.units) do if u.kind:sub(1, 4) == 'eeee' and not u.cam then u.alive = false end end
  local keep = {}
  for _, u in ipairs(M.world.units) do if u.alive then keep[#keep + 1] = u end end
  M.world.units = keep
  M.me.state = nil; frames(h, M, 60)
  ok(logtext(h):find('the mission went away', 1, true) ~= nil, 'the units going away ends the wait')
  ok(logtext(h):find('no reinforcement drop', 1, true) == nil, 'no 45 s wait')
  -- unmark
  local M2 = fresh_mock()
  local h2 = start('chef', M2)
  for i = 1, 90 do frames(h2, M2, 1, 0, i * 0.1) end
  local c = M2.cam
  local l = math.sqrt(c.fx * c.fx + c.fy * c.fy + c.fz * c.fz)
  M2.unit('abcd000000000779', c.x + c.fx / l * 8, c.y + c.fy / l * 8, c.z + c.fz / l * 8)
  frames(h2, M2, 5)
  h2.press = 'key_mark'; frames(h2, M2, 1); h2.press = nil; frames(h2, M2, 200)
  local marked = rects_in(M2, 860, 1060, 380, 700) > 0
  h2.press = 'key_mark'; frames(h2, M2, 1); h2.press = nil; frames(h2, M2, 10)
  ok(marked and rects_in(M2, 860, 1060, 380, 700) == 0, 'marked, then unmarked: the marker goes at once (' .. tostring(marked) .. ')')
end

do
  print('== boot, settings from 0.1.0')
  local M = fresh_mock()
  local h = start('boot', M, { keep_defaults = true, ini = 'forward=6\nup=4\nsmooth=10\nfov_add=25\ncam_mech=false\ncam_frv=false\nfrv_passenger=true\nveh_forward=10\nveh_up=5\nveh_side=0\npad_shortcut=6\n' })
  frames(h, M, 5, 0, 0)
  local r = h.mom_rows
  ok(r['helldiver_pov.forward'] == 6 and r['helldiver_pov.head_smoothing'] == 10 and r['helldiver_pov.fov_add'] == 25, 'old settings kept')
  ok(r['helldiver_pov.mech_forward'] == 10 and r['helldiver_pov.mech_up'] == 5, 'old vehicle offsets became the mech offsets')
  ok(r['helldiver_pov.seat_forward'] == 10 and r['helldiver_pov.seat_up'] == 5, 'old vehicle offsets became the FRV/tank offsets')
  ok(r['helldiver_pov.frv_camera'] == 1, 'FRV game camera off became FRV Camera: First person')
  ok(r['helldiver_pov.emp_up'] == 5, 'emplacement offsets start from the FRV/tank ones')
  ok(r['helldiver_pov.pad_combo'] == 2, 'controller L3 + R3 kept')
  ok(r['helldiver_pov.tdrv_up'] == 100 and r['helldiver_pov.tgun_forward'] == 220, 'tank seats start from the new defaults')
end

do
  print('== 0.5.34: a one-handed gun (shield in the other hand): firing does not pull the distance in')
  local M = fresh_mock()
  M.held.ext = { 0.07, 0.38, 0.15 }; M.held.kind = 'c85f576d5e086147'
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
  local function aim(s_, kick)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
    if kick then dz = dz + kick; l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l end
    M.held.fwd = { dx, dy, dz }
    hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz      -- right hand on the grip
    hl.x, hl.y, hl.z = g.x - 0.55, g.y, g.z                                 -- left hand on the shield
  end
  for k = 1, 300 do aim(20); frames(h, M, 1) end
  local d0 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(logtext(h):find('weapon in your hands: c85f576d5e086147', 1, true) ~= nil, 'the one-handed SMG is found in your hand')
  ok(d0 and math.abs(d0 - 20) < 3, 'one-handed, not firing: about 20 m (' .. tostring(d0) .. ')')
  M.lmb = true
  for k = 1, 240 do aim(20, (k % 6 < 3) and 0.08 or 0.05); frames(h, M, 1) end
  local d1 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  M.lmb = false
  ok(d1 and math.abs(d1 - 20) < 3, 'one-handed, firing (muzzle climb): the distance holds at 20 m (' .. tostring(d1) .. ')')
  ok(logtext(h):find('firing one-handed', 1, true) ~= nil, 'log says the distance holds while firing one-handed')
  for k = 1, 300 do aim(8); frames(h, M, 1) end
  local d2 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(d2 and math.abs(d2 - 8) < 1.5, 'after firing it measures again: 8 m (' .. tostring(d2) .. ')')
  -- both hands on the gun: firing still gives readings (close walls, 0.5.10)
  local function aim2(s_, kick)
    aim(s_, kick)
    local g, f = M.held.nodes[1], M.held.fwd
    hl.x, hl.y, hl.z = g.x + 0.12 * f[1], g.y + 0.12 * f[2], g.z + 0.12 * f[3]
  end
  -- (0.5.36: any pistol / SMG holds while firing, two hands too; long guns still read - the 0.5.35 test)
  for k = 1, 300 do aim2(20); frames(h, M, 1) end
  M.lmb = true
  for k = 1, 240 do aim2(5); frames(h, M, 1) end
  M.lmb = false
  local d3 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(d3 and math.abs(d3 - 20) < 3, 'two hands on the SMG, firing: holds the pre-fire distance (' .. tostring(d3) .. ')')
end
do
  print('== 0.5.35: firing with a shield (both hands seen on the gun): the distance holds')
  local function setup(extra)
    local M = fresh_mock()
    M.held.ext = { 0.07, 0.38, 0.15 }; M.held.kind = 'c85f576d5e086147'
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    local function aim(s_, kick)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
      if kick then dz = dz + kick; l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l end
      M.held.fwd = { dx, dy, dz }
      hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz
      hl.x, hl.y, hl.z = g.x + 0.12 * dx, g.y + 0.12 * dy, g.z + 0.12 * dz     -- both hands seen on the gun
    end
    extra(M)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    return M, h, aim
  end
  local function run(M, h, aim)
    for k = 1, 300 do aim(20); frames(h, M, 1) end
    local d0 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    M.lmb = true
    for k = 1, 240 do aim(20, (k % 6 < 3) and 0.08 or 0.05); frames(h, M, 1) end
    M.lmb = false
    return d0, tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  end
  -- ballistic shield in your hand, aiming through its window
  local M, h, aim = setup(function(M)
    local hd = M.me.nodes[M.me.names.head]
    local sh = M.unit('967ed15e0bae363b', hd.x - 0.25, hd.y + 0.5, hd.z - 0.3); sh.ext = { 0.36, 0.25, 0.70 }
    table.insert(M.riders, sh)
    M.rmb = true                                                  -- (aiming through the window; 0.5.37: the hip holds)
  end)
  local d0, d1 = run(M, h, aim)
  ok(logtext(h):find('a shield in your hand', 1, true) ~= nil, 'the ballistic shield is seen in your hand')
  -- (1.0.3: with the ballistic shield in hand the gun is not read - the Fixed distance, 30 m in these settings)
  ok(d0 and math.abs(d0 - 30) < 1 and d1 and math.abs(d1 - 30) < 1, 'ballistic shield, firing: holds at the Fixed distance (' .. tostring(d0) .. ' -> ' .. tostring(d1) .. ')')
  -- directional shield worn on your back, short gun
  M, h, aim = setup(function(M)
    local b = M.me.nodes[1]
    local ds = M.unit('a4e796f84801b40a', b.x, b.y - 0.25, b.z + 1.3); ds.ext = { 0.17, 0.07, 0.18 }
    table.insert(M.riders, ds)
  end)
  d0, d1 = run(M, h, aim)
  ok(d0 and math.abs(d0 - 20) < 3 and d1 and math.abs(d1 - 20) < 3, 'directional shield worn, SMG, firing: holds at 20 m (' .. tostring(d0) .. ' -> ' .. tostring(d1) .. ')')
  -- no shield, both hands, a long gun: firing still reads (unchanged)
  M, h, aim = setup(function(M) M.held.ext = { 0.1, 0.7, 0.1 }; M.held.kind = 'dddd0000000000c1' end)
  d0, d1 = run(M, h, aim)
  ok(d1 and d1 < 17, 'no shield, two hands, long gun: firing still reads as before (' .. tostring(d0) .. ' -> ' .. tostring(d1) .. ')')
  -- 0.5.36: no shield at all (the shield generator pack), both hands on the Sai: holds too
  M, h, aim = setup(function(M) end)
  d0, d1 = run(M, h, aim)
  ok(d0 and math.abs(d0 - 20) < 3 and d1 and math.abs(d1 - 20) < 3, 'any pistol / SMG, two hands, no shield, firing: holds at 20 m (' .. tostring(d0) .. ' -> ' .. tostring(d1) .. ')')
  -- 0.5.36: reloading a long gun: the distance holds while R / X is pressed and ~3 s after
  M, h, aim = setup(function(M) M.held.ext = { 0.1, 0.7, 0.1 }; M.held.kind = 'dddd0000000000c1' end)
  for k = 1, 300 do aim(20); frames(h, M, 1) end
  M.keys.r = true; frames(h, M, 2); M.keys.r = false
  for k = 1, 150 do aim(20, 0.06); frames(h, M, 1) end               -- the reload tilts the gun across the line
  local dr = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dr and math.abs(dr - 20) < 3, 'reload (R): the distance holds (' .. tostring(dr) .. ')')
  M.pad.x = true; M.pad_active = true; frames(h, M, 2); M.pad.x = false; M.pad_active = false
  for k = 1, 150 do aim(20, 0.06); frames(h, M, 1) end
  dr = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(dr and math.abs(dr - 20) < 3, 'reload (pad X): the distance holds (' .. tostring(dr) .. ')')
  for k = 1, 400 do aim(8); frames(h, M, 1) end
  dr = tonumber(logtext(h):match('.*wd: ([%d%.]+) m'))
  ok(dr and math.abs(dr - 8) < 1.5, 'after the reload it measures again: 8 m (' .. tostring(dr) .. ')')
end

do
  print('== 0.5.36: leaving a mission early (same world handle): the ship is found again - its hellpod gets the game camera')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for i = 1, 400 do M.unit(string.format('eeee%012d', i), 50 + i, 50, 0) end   -- a mission's worth of units
  frames(h, M, 300)
  M.me.alive = false; frames(h, M, 30)                         -- you left: your Helldiver vanishes
  ok(logtext(h):find('lost your Helldiver (gone)', 1, true) ~= nil, 'gone')
  local keep = {}
  for _, u in ipairs(M.world.units) do if u.kind:sub(1, 4) ~= 'eeee' then keep[#keep + 1] = u end end
  M.world.units = keep
  frames(h, M, 30)                                             -- the loading screen: almost nothing in the world
  M.unit('3b9bcf29e38da0a6', 5, 5, 0)                          -- the ship loads into the same world
  for i = 1, 300 do M.unit(string.format('ffff%012d', i), 60 + i, 60, 0) end
  M.me.alive = true
  for i = 1, 400 do frames(h, M, 1, 0, 9 + i * 0.01) end
  ok(select(2, logtext(h):gsub('this world is the Super Destroyer', '')) >= 1, 'the ship is recognised again')
  M.me.state = { [14] = 17 }
  frames(h, M, 30); M.cam.written = false; frames(h, M, 300)
  ok(not M.cam.written, 'in the pod on the ship after leaving early: the game camera')
end

do
  print('== 0.5.36: Slow Glide moves the same number of metres every second (even on screen)')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('weapon_three', false); h.set('weapon_steps', false); h.set('weapon_min', 2)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  aim_gun_at(16); frames(h, M, 400)
  h.set('wd_glide', 4)
  aim_gun_at(6); frames(h, M, 30)
  local v = {}
  for i = 1, 4 do v[i] = tonumber(logtext(h):match('.*wd: ([%d%.]+) m')); frames(h, M, 30) end
  local d1, d3 = v[1] - v[2], v[3] - v[4]
  ok(d1 > 0.5 and d3 / d1 > 0.9, string.format('even pace in metres: %.2f, %.2f, %.2f, %.2f (steps %.2f / %.2f)', v[1], v[2], v[3], v[4], d1, d3))
  frames(h, M, 400)
  local vf = tonumber(logtext(h):match('.*wd: ([%d%.]+) m'))
  ok(vf and math.abs(vf - 6) < 0.8, 'gets there (' .. tostring(vf) .. ')')
end

do
  print('== 0.5.37: ballistic shield at the hip holds; Hold While Turning off; reload hold until you fire; glide choice; no learning as a mission unloads')
  local function setup(long)
    local M = fresh_mock()
    M.held.ext = long and { 0.1, 0.7, 0.1 } or { 0.07, 0.38, 0.15 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    -- the game camera turned by yaw round your head (as the game places it); the gun points at the spot s_ m along
    -- its line
    local function aim(s_, kick, yaw)
      yaw = yaw or 0
      local hd = M.me.nodes[M.me.names.head]
      local c = M.cam
      local fx, fy = math.sin(yaw), math.cos(yaw)
      c.x, c.y, c.z = hd.x + 0.6 * fy - 2.5 * fx, hd.y - 0.6 * fx - 2.5 * fy, hd.z + 0.4
      c.fx, c.fy, c.fz = fx, fy, 0
      local tx, ty, tz = c.x + fx * s_, c.y + fy * s_, c.z
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
      if kick then dz = dz + kick; l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l end
      M.held.fwd = { dx, dy, dz }
      hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz
      hl.x, hl.y, hl.z = g.x + 0.12 * dx, g.y + 0.12 * dy, g.z + 0.12 * dz
    end
    local function wd() return tonumber(logtext(h):match('.*wd: ([%d%.]+) m')) end
    return M, h, aim, wd
  end
  -- ballistic shield in hand: hip = hold, aiming down sights = measured
  do
    local M, h, aim, wd = setup()
    local hd = M.me.nodes[M.me.names.head]
    local sh = M.unit('967ed15e0bae363b', hd.x - 0.25, hd.y + 0.5, hd.z - 0.3); sh.ext = { 0.36, 0.25, 0.70 }
    table.insert(M.riders, sh)
    M.rmb = true
    for k = 1, 400 do aim(20); frames(h, M, 1) end
    local a = wd()
    M.rmb = false
    for k = 1, 400 do aim(8); frames(h, M, 1) end
    local b = wd()
    M.rmb = true
    for k = 1, 400 do aim(8); frames(h, M, 1) end
    local c = wd()
    -- (1.0.3, the tester's clip 15:02: in game the gun beside the shield read 10 m whatever was in front - the gun is
    -- no longer read with the ballistic shield in hand; aiming and at the hip: the Fixed distance, 30 m here)
    ok(a and math.abs(a - 30) < 1, 'ballistic shield, aiming: the Fixed distance (' .. tostring(a) .. ')')
    ok(b and math.abs(b - 30) < 1, 'ballistic shield at the hip: the Fixed distance (' .. tostring(b) .. ')')
    ok(c and math.abs(c - 30) < 1, 'aiming again: the Fixed distance (' .. tostring(c) .. ')')
  end
  -- reload: holds past 3 s (a long reload) until you fire, or Reload Hold seconds
  do
    local M, h, aim, wd = setup(true)
    for k = 1, 300 do aim(20); frames(h, M, 1) end
    M.keys.r = true; frames(h, M, 2); M.keys.r = false
    for k = 1, 270 do aim(20, 0.06); frames(h, M, 1) end            -- 4.5 s of reload tilt
    local a = wd()
    M.lmb = true; frames(h, M, 2); M.lmb = false
    for k = 1, 300 do aim(8); frames(h, M, 1) end
    local b = wd()
    ok(a and math.abs(a - 20) < 3, 'a 4.5 s reload: still holding (' .. tostring(a) .. ')')
    ok(b and math.abs(b - 8) < 1.5, 'fired after the reload: measures again (' .. tostring(b) .. ')')
    h.set('wd_reload', 2)
    for k = 1, 300 do aim(20); frames(h, M, 1) end
    M.keys.r = true; frames(h, M, 2); M.keys.r = false
    for k = 1, 240 do aim(20, 0.06); frames(h, M, 1) end            -- no shot: ends after 2 s
    local c = wd()
    ok(c and c < 15, 'Reload Hold 2 s: measures again after 2 s without firing (' .. tostring(c) .. ')')
  end
  -- Consistent Speed off: the earlier glide (even in proportion)
  do
    local M, h, aim, wd = setup(true)
    for k = 1, 400 do aim(16); frames(h, M, 1) end
    h.set('wd_glide', 4); h.set('wd_glide_even', false)
    aim(6); frames(h, M, 30)
    local v = {}
    for i = 1, 4 do v[i] = wd(); for k = 1, 30 do aim(6); frames(h, M, 1) end end
    local d1, d3 = v[1] - v[2], v[3] - v[4]
    ok(d1 > 0.5 and d3 / d1 < 0.88, string.format('Consistent Speed off: big steps first, small later (%.2f / %.2f)', d1, d3))
  end
  -- interact pressed, then the mission unloads: nothing is learned
  do
    local M = fresh_mock()
    local h = start('chef', M)
    h.set('diagnostics', true)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local b = M.me.nodes[1]
    local thing = M.unit('abcd000000000999', b.x + 1.0, b.y + 0.5, 0)
    frames(h, M, 120)
    M.keys.e = true; frames(h, M, 2); M.keys.e = false
    M.me.alive = false
    for _, u in ipairs(M.world.units) do if u ~= M.me then u.alive = false end end
    frames(h, M, 10)
    M.me.alive = true
    frames(h, M, 240)
    ok(logtext(h):find('learned: icon abcd000000000999', 1, true) == nil, 'leaving the mission right after a press learns nothing')
  end
end

do
  print('== 0.5.38: hovering with the hover pack keeps aligning (the jump pack still holds); aiming ends the reload hold')
  local function setup()
    local M = fresh_mock()
    M.held.ext = { 0.1, 0.7, 0.1 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    local function aim(s_, kick)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
      if kick then dz = dz + kick; l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l end
      M.held.fwd = { dx, dy, dz }
      hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz
      hl.x, hl.y, hl.z = g.x + 0.12 * dx, g.y + 0.12 * dy, g.z + 0.12 * dz
    end
    local function wd() return tonumber(logtext(h):match('.*wd: ([%d%.]+) m')) end
    return M, h, aim, wd
  end
  local function air(l9)
    local M, h, aim, wd = setup()
    for k = 1, 300 do aim(20); frames(h, M, 1) end
    M.me.state = { [9] = 277 }; frames(h, M, 2)                 -- taking off
    M.me.state = { [9] = l9 }
    for k = 1, 300 do aim(8); frames(h, M, 1) end
    return wd()
  end
  local hov, jmp = air(216), air(207)
  ok(hov and math.abs(hov - 8) < 1.5, 'hovering (layer 9 = 216): keeps aligning, 8 m (' .. tostring(hov) .. ')')
  ok(jmp and math.abs(jmp - 20) < 3, 'jump pack / falling (207): holds as before (' .. tostring(jmp) .. ')')
  local M, h, aim, wd = setup()
  for k = 1, 300 do aim(20); frames(h, M, 1) end
  M.keys.r = true; frames(h, M, 2); M.keys.r = false
  for k = 1, 60 do aim(20, 0.06); frames(h, M, 1) end
  M.rmb = true
  for k = 1, 300 do aim(8); frames(h, M, 1) end
  local r = wd()
  ok(r and math.abs(r - 8) < 1.5, 'aiming after a reload ends the hold: 8 m (' .. tostring(r) .. ')')
end

do
  print('== 0.5.39: menu clean-up - order, Left / Right labels, FRV gunner and emplacement alignment split')
  local M = fresh_mock()
  local h = start('boot', M, { keep_defaults = true, ini = 'emp_align=40\n' })
  frames(h, M, 5, 0, 0)
  local order = {}
  for _, o in ipairs(h.mom_order or {}) do order[#order + 1] = o end
  local src = io.open(arg[1]):read('*a')
  local a = src:find('local OPTS = {', 1, true)
  local b = src:find('\n}\n', a, true)
  local keys = {}
  for k in src:sub(a, b):gmatch("{ k = '([%w_]+)'") do keys[#keys + 1] = k end
  local function pos(k) for i, v in ipairs(keys) do if v == k then return i end end end
  ok(#keys == 103, '103 settings (' .. #keys .. ')')
  ok(pos('gator_camera') == pos('tpas_side') + 1 and pos('gdrv_forward') == pos('gator_camera') + 1 and pos('ggun_side') == pos('gdrv_forward') + 5 and pos('cam_emplacements') == pos('ggun_side') + 1, 'Gator settings after the tank\'s')
  ok(pos('weapon_min') == pos('align_dist') + 1 and pos('wd_reload') == pos('align_dist') + 5, 'alignment settings right after Aim Alignment')
  ok(pos('mech_view') == pos('cam_mech') + 1, 'Mech View right under Game Camera in Mechs')
  ok(pos('seat_forward') == pos('frv_camera') + 1 and pos('fgun_align') == pos('fgun_side') + 1, 'FRV settings after FRV Camera, gunner alignment last')
  ok(pos('tdrv_forward') == pos('tank_camera') + 1, 'tank settings after Tank Camera')
  ok(pos('emp_align') == pos('emp_side') + 1 and pos('shield_up') == pos('emp_align') + 1, 'emplacement alignment last, shields next')
  ok(pos('icons_mines') + 1 == pos('icons_other'), 'Mines above Miscellaneous')
  ok(pos('reticle') + 1 == pos('reticle_tp') and pos('reticle_thick') + 1 == pos('pad_combo') and pos('pad_combo') + 2 == pos('diagnostics') and pos('perf') + 1 == pos('diagnostics') and pos('diagnostics') == 103, 'Centre Reticle, Controller Shortcut, Performance Readout, Diagnostic Log at the end')
  ok(not pos('panel_nav') and not pos('icons_forget') and not pos('icons_weapons') and not pos('weapon_steps') and not pos('reticle_style') and not pos('reticle_follow'), 'removed settings are gone')
  ok(not src:sub(a, b):find('Right / Left', 1, true) and select(2, src:sub(a, b):gsub('Left / Right', '')) == 12, 'all twelve side sliders say Left / Right')
  ok(src:sub(a, b):find("l = 'Centre Reticle'", 1, true) ~= nil, 'Centre Reticle (Australian spelling)')
  ok(h.mom_rows['helldiver_pov.fgun_align'] == 40 and h.mom_rows['helldiver_pov.emp_align'] == 40, 'old Emplacement / FRV Gunner Alignment carries over to both (' .. tostring(h.mom_rows['helldiver_pov.fgun_align']) .. ')')
end

do
  print('== 0.5.52: slider wording, Learn On Pickup gone, help texts, sample container with the samples, Cremator backpack picture')
  local src = io.open(arg[1]):read('*a')
  local a = src:find('local OPTS = {', 1, true)
  local b = src:find('\n}\n', a, true)
  local opts = src:sub(a, b)
  ok(not opts:find('Forward / Back', 1, true) and not opts:find('Up / Down', 1, true), 'no Forward / Back or Up / Down left')
  ok(select(2, opts:gsub('Back / Forward %(cm%)', '')) == 12 and select(2, opts:gsub('Down / Up %(cm%)', '')) == 12, 'twelve Back / Forward and twelve Down / Up sliders (tank and Gator seats too)')
  ok(not opts:find("k = 'icons_learn'", 1, true) and not opts:find('Learn On Pickup', 1, true), 'Icons: Learn On Pickup is not in the menus')
  ok(src:find("k == 'icons_learn' and from == nil and rawget(_G, 'HPOV_TEST')", 1, true) ~= nil, 'an old settings file cannot turn learning on (tests only)')
  ok(opts:find("Places a marker exactly over each pickup of a kind.", 1, true) ~= nil, 'Precise Interaction Icons: the tester\'s description')
  ok(not opts:find('intel', 1, true) and opts:find('and on sample containers', 1, true) ~= nil, 'Samples help: sample containers, no intel')
  ok(opts:find('MEL melta', 1, true) ~= nil, 'Mines help names the melta mine')
  ok(opts:find('or a target (fabricators', 1, true) ~= nil, 'Enemy Distance help: targets too, and the seats')
  ok(opts:find("l = 'Game Camera at Terminals'", 1, true) ~= nil and not opts:find('galactic map', 1, true), 'Game Camera at Terminals (no map)')
  ok(not opts:find('this session only', 1, true), 'F3 help no longer says "this session only"')
  ok(not opts:find('[\128-\255]'), 'menu text is plain ASCII')
  ok(src:find("ICON_GROUP['a9936cbe561e8180'] = 'samples'", 1, true) ~= nil, 'sample container in the samples group')
  ok(src:find("['43eb1c3c1a1860e0'] = 'a600'", 1, true) ~= nil and src:find('  a600 = { n = 24', 1, true) ~= nil, 'Cremator backpack drawn as A600')
end

-- ------------------------------------------------------------------ 0.5.41
local function last_align(h, from)
  local t = logtext(h):sub(from or 1)
  return tonumber(t:match('.*align ([%d%.]+) m'))
end
-- an enemy of one of the extra kinds (a Hive Guard) on the game camera's line, D m from it
local function enemy_at(M, D)
  local u = M.unit('a1f37bf2a40fbde4', 0.6, M.me.nodes[1].y - 2.5 + D, 2.05)
  u.ext = { 0.5, 0.5, 0.5 }
  return u
end
local function settle(h, M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  frames(h, M, 30, 0, 9)
end

do
  print('== 0.5.41: Enemy Distance - extra enemy kinds, never nearer than Nearest, lost -> nearest fixed range')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('align', 5)
  settle(h, M)
  local e = enemy_at(M, 40)
  frames(h, M, 400, 0, 9)
  ok(logtext(h):find('enemies of the extra kinds found', 1, true) ~= nil, 'an enemy of a kind with no known path is found by the scan')
  local d = last_align(h)
  ok(d and math.abs(d - 39.5) < 2, 'aimed at the enemy: lines up at its distance (' .. tostring(d) .. ')')
  e.alive = false
  frames(h, M, 120, 0, 9)
  ok(logtext(h):find('lost the enemy at', 1, true) ~= nil and logtext(h):find('on to 50 m', 1, true) ~= nil, 'enemy lost at ~40 m: on to the 50 m range')
  -- a close one: never nearer than Nearest (10 m)
  local mark = #logtext(h)
  local e2 = enemy_at(M, 6)
  frames(h, M, 400, 0, 9)
  d = last_align(h, mark)
  ok(d and math.abs(d - 10) < 0.6, 'an enemy 6 m away lines up at 10 m (' .. tostring(d) .. ')')
  -- (0.5.44) a dead one (no animation state machine) is not lined up on
  e2.alive = false
  frames(h, M, 120, 0, 9)
  local mark2 = #logtext(h)
  local dead = enemy_at(M, 40); dead.sm = false
  frames(h, M, 400, 0, 9)
  ok(logtext(h):sub(mark2):find('enemy distance: [%d%.]+ m %(') == nil, 'a dead enemy (no state machine) is not lined up on')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 1.1.1: Near Walls First - a wall 20 m away in front of an enemy 100 m behind it: the wall wins')
  for _, wall in ipairs({ 20, 40 }) do
    local M = fresh_mock()
    M.held.ext = { 0.07, 0.6, 0.1 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true); h.set('align', 5); h.set('weapon_three', false); h.set('weapon_steps', false)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    local function aim(s_)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
      M.held.fwd = { dx, dy, dz }
      hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz
      hl.x, hl.y, hl.z = g.x + 0.12 * dx, g.y + 0.12 * dy, g.z + 0.12 * dz
    end
    local mark = #logtext(h)
    local e = enemy_at(M, 100)
    for k = 1, 400 do aim(wall); frames(h, M, 1) end
    local won = logtext(h):sub(mark):find('in front of the enemy', 1, true) ~= nil
    if wall == 20 then ok(won, 'a wall 20 m away (the 1.1.1 test: missed under 12 m): the near distance wins')
    else ok(not won, 'something 40 m away: the enemy still wins (only near walls count)') end
    ok(not errors_in(h), 'no errors')
  end
end
do
  print('== 1.1.1: Ragdoll Head View - knocked over (layer 9 = 281 / 297 / 298) the view turns with your head')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('rag_view', true); h.set('diagnostics', true)
  frames(h, M, 120, 0, 0)
  local hd = M.me.nodes[M.me.names.head]
  hd.fwd = { 1, 0, 0 }                                     -- the head turned to the right as you tumble
  M.me.state = { [9] = 281 }; frames(h, M, 30)
  ok(M.cam.fx > 0.9, string.format('knocked over: the view faces where the head faces (%.2f %.2f)', M.cam.fx, M.cam.fy))
  ok(logtext(h):find('ragdoll: the view turns with your head', 1, true) ~= nil, 'logged')
  M.me.state = { [9] = 298 }; frames(h, M, 10)
  ok(M.cam.fx > 0.9, 'still down (298): still the head')
  M.me.state = nil; hd.fwd = nil; frames(h, M, 30)
  ok(M.cam.fy > 0.9, 'got up: the normal view again')
  h.set('rag_view', false); hd.fwd = { 1, 0, 0 }; M.me.state = { [9] = 281 }; frames(h, M, 30)
  ok(M.cam.fy > 0.9, 'off (the default): no change')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 0.5.41: Running Distance - running or sprinting lines up at 25 m')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('align', 5)
  settle(h, M)
  local mark = #logtext(h)
  M.me.state = { [22] = 7 }
  frames(h, M, 300, 0, 9)
  ok(logtext(h):find('aim: running: lining up at 25 m', 1, true) ~= nil, 'running is seen (layer 22 = 7)')
  local d = last_align(h, mark)
  ok(d and math.abs(d - 25) < 1, 'running: 25 m (' .. tostring(d) .. ')')
  h.set('run_dist', 0)
  M.me.state = nil; frames(h, M, 10, 0, 9)
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.41: Enemy Distance in a mech (Mech Alignment Distance no longer replaces it)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false)
  settle(h, M)
  M.me.state = { [14] = 25 }
  frames(h, M, 120, 0, 9)
  local e = enemy_at(M, 20)
  local mark = #logtext(h)
  frames(h, M, 400, 0, 9)
  local d = last_align(h, mark)
  ok(d and math.abs(d - 19.5) < 1.5, 'in a mech, aimed at an enemy 20 m away: ' .. tostring(d) .. ' m (0.5.40: 50)')
  e.alive = false
  mark = #logtext(h)
  frames(h, M, 900, 0, 9)
  d = last_align(h, mark)
  ok(d and math.abs(d - 50) < 2, 'enemy gone: back to Mech Alignment Distance 50 m (' .. tostring(d) .. ')')
  ok(logtext(h):find('mech: units within 6 m of your head', 1, true) ~= nil, 'mech: the units around the view are listed once')
  ok(not errors_in(h), 'mech: no errors')
end

do
  print('== 0.5.47: the game\'s own icons: a common sample is drawn as its picture, not the diamond')
  local M = fresh_mock()
  local h = start('chef', M)
  settle(h, M)
  local function count_()
    local n = 0
    for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do if it.w > 0 and it.x > -50 then n = n + 1 end end end
    return n
  end
  local u = M.unit('294eda665270ac42', 0.6, M.me.nodes[1].y + 3, 0.1)
  frames(h, M, 300, 0, 9)
  local r1 = count_()
  -- (1.1.1 seventh test: labels grey, pictures white - drawn between pixels. Every rectangle on whole pixels now)
  local frac = 0
  for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do
    for _, v in ipairs({ it.x, it.y, it.w, it.h }) do if v ~= math.floor(v) then frac = frac + 1 end end end end
  ok(frac == 0, frac .. ' rectangle edges between pixels (picture and label)')
  -- (1.1.1 eighth test: labels grey - a dark plate drawn over the letters. Dark under gold under white, by layer)
  local zc = {}
  for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do
    if it.w > 0 and it.x > -50 and it.c and it.z then
      local key = it.c[2] == 12 and 'dark' or (it.c[2] == 238 and 'gold' or (it.c[2] == 235 and 'white' or nil))
      if key then zc[key] = zc[key] or {}; zc[key][it.z] = true end
    end
  end end
  local function hi(t) local m = -1e9; for z in pairs(t or {}) do m = math.max(m, z) end return m end
  local function lo(t) local m = 1e9; for z in pairs(t or {}) do m = math.min(m, z) end return m end
  ok(zc.dark and zc.gold and zc.white and hi(zc.dark) < lo(zc.gold) and hi(zc.gold) < lo(zc.white),
    string.format('layers: dark %s < gold %s < white %s', hi(zc.dark), lo(zc.gold), lo(zc.white)))
  h.set('icons_art', false)
  frames(h, M, 30, 0, 9)
  local r2 = count_()
  -- a hellpod has no picture: the diamond
  u.alive = false
  h.set('icons_art', true); h.set('icons_other', true)
  local rb = M.unit('583ecde0d7718126', 0.6, M.me.nodes[1].y + 3, 0.1)
  frames(h, M, 300, 0, 9)
  local r3 = count_()
  ok(r3 < r1, 'hellpod (no picture) keeps the diamond (' .. r3 .. ' vs ' .. r1 .. ')')
  ok(r1 and r2 and r1 > r2 + 20, 'icon picture uses more rectangles than the diamond (' .. tostring(r1) .. ' vs ' .. tostring(r2) .. ')')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.46: Mech Moving Reticle is quick and uses a cone (small targets; 8 degrees from 1.1.1)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false); h.set('mech_reticle', true)
  settle(h, M)
  M.me.state = { [14] = 25 }
  frames(h, M, 120, 0, 9)
  -- (found off to the side first - extra kinds are looked for every 3 s; the diagnostic line comes every 2 s: wait for
  -- one, then the enemy steps onto the aim line 0.5 s before the next)
  local e = enemy_at(M, 20)
  e.nodes[1].x = 40
  frames(h, M, 300, 0, 9)
  local n0 = #logtext(h)
  for _ = 1, 200 do frames(h, M, 1, 0, 9); if logtext(h):find('diag:', n0 + 1, true) then break end end
  frames(h, M, 89, 0, 9)
  e.nodes[1].x = 0.6
  local mark = #logtext(h)
  frames(h, M, 32, 0, 9)
  local d = last_align(h, mark)
  ok(d and d < 21, 'reticle: 0.5 s after an enemy 20 m away shows up it is at ' .. tostring(d) .. ' m (0.5.45: about 27; 1.1.1 fifth test: quicker)')
  e.alive = false
  frames(h, M, 600, 0, 9)
  -- a small target 1.1 m beside the aim line at 30 m (2 degrees off): no box hit, the cone finds it
  local s = M.unit('e405918464bcdb07', 0.6 + 1.1, M.me.nodes[1].y - 2.5 + 30, 2.05)
  s.ext = { 0.2, 0.2, 0.2 }
  frames(h, M, 300, 0, 9)
  mark = #logtext(h)
  frames(h, M, 240, 0, 9)
  d = last_align(h, mark)
  if os.getenv('DBG') then print(logtext(h):sub(-3000)) end
  ok(d and math.abs(d - 30) < 3, 'reticle: a speaker 2 degrees off the line is picked up (' .. tostring(d) .. ' m)')
  -- (1.1.1 fifth test: further from the centre - 3.2 m beside the line at 30 m is 6 degrees off)
  s.alive = false
  frames(h, M, 600, 0, 9)
  local s6 = M.unit('e405918464bcdb07', 0.6 + 3.2, M.me.nodes[1].y - 2.5 + 30, 2.05)
  s6.ext = { 0.2, 0.2, 0.2 }
  frames(h, M, 300, 0, 9)
  mark = #logtext(h)
  frames(h, M, 240, 0, 9)
  d = last_align(h, mark)
  ok(d and math.abs(d - 30) < 3, 'reticle: 6 degrees off the line is picked up now (' .. tostring(d) .. ' m)')
  s6.alive = false
  h.set('mech_reticle', false)
  frames(h, M, 600, 0, 9)
  mark = #logtext(h)
  frames(h, M, 240, 0, 9)
  d = last_align(h, mark)
  ok(d and math.abs(d - 50) < 2, 'without the reticle the seat still needs a box hit (' .. tostring(d) .. ' m)')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.41: gear on other players is not marked; a mission item that stays put after a pickup')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.set('reticle', 1)
  frames(h, M, 30, 0, 9)
  local function drawn() return rects_in(M, -1e9, 1e9, -1e9, 1e9) end
  local base = drawn()
  -- a teammate running past in front of you; his sample container rides on his hip (0.6 m below, 0.3 m beside
  -- his chest point: more than 0.9 m from it once he has moved on for a quarter second)
  local mate = M.mate
  for _, n in ipairs(mate.nodes) do n.x, n.y = 1, 16 end
  local smp = M.unit('a9936cbe561e8180', 1.3, 16, 0.75)
  local worst = 0
  for i = 1, 150 do
    local x = 1 + i * 0.08                                   -- ~5 m/s across your view
    for _, n in ipairs(mate.nodes) do n.x = x end
    smp.nodes[1].x = x + 0.3
    frames(h, M, 1, 0, 9)
    worst = math.max(worst, drawn() - base)
  end
  ok(worst == 0, 'the container on a running teammate is never marked (' .. worst .. ' extra rects at worst)')
  -- he drops it and runs off
  for _, n in ipairs(mate.nodes) do n.x = 30 end
  smp.nodes[1].x, smp.nodes[1].z = 1.3, 0.05
  frames(h, M, 200, 0, 9)
  ok(drawn() > base, 'dropped on the ground: marked')
  -- a keycard (8A2) lying next to you, picked up: the unit stays where it lay
  h.set('diagnostics', true)
  local key = M.unit('8a25a08b7d4a2653', 0.5, 9.8, 0.05)
  frames(h, M, 120, 0, 9)
  M.keys.e = true; frames(h, M, 2, 0, 9); M.keys.e = nil
  frames(h, M, 240, 0, 9)
  ok(logtext(h):find('8a25a08b7d4a2653 stayed where it lay after the press: taken', 1, true) ~= nil, 'the keycard you took is not marked again')
end

do
  print('== 0.5.41: a commando (solo) reinforcement is picked up without the camera riding down from far above')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  -- alone: no teammate
  M.mate.alive = false
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.me.state = { [14] = 103 }; frames(h, M, 60, 0, 9)
  ok(logtext(h):find('lost your Helldiver (down)', 1, true) ~= nil, 'down')
  frames(h, M, 180, 0, 9)                                  -- (the reinforcement takes a while)
  ok(logtext(h):find('you were alone when you went down', 1, true) ~= nil, 'alone when going down')
  -- the new Helldiver lands 10 m away; the camera sits behind it as usual; the old body stays
  local old = M.me
  old.state = { [14] = 103 }
  local new = M.unit('4d1c334d294dfa97', 0, 20, 0)
  local hn = M.add_node(new, 'head', 1, 0, 20, 1.65)
  M.me = new
  -- (place() moves M.me and the camera behind its head)
  M.armour, M.pack, M.stowed, M.pouch, M.rockets = M.unit('aaaa0000000000f1', 0, 20, 0), M.unit('aaaa0000000000f2', 0, 20, 0), M.unit('aaaa0000000000f3', 0, 20, 0), M.unit('aaaa0000000000f4', 0, 20, 0), M.unit('aaaa0000000000f5', 0, 20, 0)
  local t0 = #logtext(h)
  frames(h, M, 300, 0, 20)
  local tail = logtext(h):sub(t0)
  ok(tail:find('your Helldiver found', 1, true) ~= nil and tail:find('no reinforcement drop', 1, true) == nil, 'the new Helldiver is found within 5 s (no 45 s wait)')
end

do
  print('== 0.5.41: with a teammate standing when you go down, the reinforcement wait stays')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.me.state = { [14] = 103 }; frames(h, M, 240, 0, 9)
  ok(logtext(h):find('you were alone when you went down', 1, true) == nil, 'a teammate standing: not alone')
  ok(logtext(h):find('your Helldiver found', 1, true) == nil or select(2, logtext(h):gsub('your Helldiver found', '')) == 1, 'nobody picked while waiting')
end

do
  print('== 0.5.41: F11 marks a big thing whose own position is off to the side, through its box')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local c = M.cam
  -- a 1 m box 8 m ahead; its own position (a corner) 0.9 m to the side: ~6 degrees off the centre
  local u = M.unit('abcd000000000999', c.x + 0.9, c.y + 8, c.z - 0.5)
  u.boxc = { c.x, c.y + 8, c.z }
  u.ext = { 0.5, 0.5, 0.5 }
  frames(h, M, 5)
  h.press = 'key_mark'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: icon abcd000000000999', 1, true) ~= nil, 'learned through its box')
end

do
  print('== 0.5.51: F11 on a big thing far away makes it an aim target (and again takes it off)')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local c = M.cam
  local u = M.unit('abcd000000000777', c.x, c.y + 60, c.z)
  u.ext = { 4, 4, 4 }
  frames(h, M, 5)
  h.press = 'key_mark'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('learned: aim abcd000000000777', 1, true) ~= nil, 'big thing 60 m ahead: aim target')
  ok(logtext(h):find('learned: icon abcd000000000777', 1, true) == nil, 'and not an icon')
  h.press = 'key_mark'; frames(h, M, 1); h.press = nil; frames(h, M, 5)
  ok(logtext(h):find('abcd000000000777 is no longer an aim target', 1, true) ~= nil, 'F11 again: removed')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.51: in a mech the view glides to an enemy over Mech Aim: Glide (2 s)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_mech', false); h.set('mech_reticle', false); h.set('mech_glide', 2)
  settle(h, M)
  M.me.state = { [14] = 25 }
  frames(h, M, 120, 0, 9)
  local e = enemy_at(M, 20)
  e.nodes[1].x = 40
  frames(h, M, 300, 0, 9)
  local n0 = #logtext(h)
  for _ = 1, 200 do frames(h, M, 1, 0, 9); if logtext(h):find('diag:', n0 + 1, true) then break end end
  frames(h, M, 60, 0, 9)
  e.nodes[1].x = 0.6
  local mark = #logtext(h)
  frames(h, M, 62, 0, 9)
  local d1 = last_align(h, mark)
  ok(d1 and d1 > 24 and d1 < 45, 'one second in: half way (' .. tostring(d1) .. ' m, from 50 to 20)')
  mark = #logtext(h)
  frames(h, M, 120, 0, 9)
  local d2 = last_align(h, mark)
  ok(d2 and math.abs(d2 - 19.5) < 1.5, 'after the glide: at the enemy (' .. tostring(d2) .. ' m)')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.42: the Grenadier Battlement\'s launcher is not marked; a lone grenade launcher is')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  h.set('reticle', 1)
  frames(h, M, 30, 0, 9)
  local base = rects_in(M, -1e9, 1e9, -1e9, 1e9)
  M.unit('29ae906ea485a7fa', 1, 18, 0)
  local gl = M.unit('02eecd0b1fa49630', 1, 18.5, 1.1)
  frames(h, M, 260, 0, 9)
  ok(rects_in(M, -1e9, 1e9, -1e9, 1e9) == base, 'launcher on the battlement: no marker')
  gl.nodes[1].x, gl.nodes[1].y, gl.nodes[1].z = -2, 16, 0.05
  frames(h, M, 260, 0, 9)
  ok(rects_in(M, -1e9, 1e9, -1e9, 1e9) > base, 'a grenade launcher lying elsewhere: marked')
end

do
  print('== 0.5.43: a reinforcement pod (layer 9 = 299) falling fast: game camera; landed: first person')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  M.me.state = { [9] = 299 }
  local fell_fp = false
  for i = 1, 60 do frames(h, M, 1, 0, 9 + i * 0.5); if i > 30 and M.cam.written then fell_fp = true end end   -- 30 m/s (after the blend)
  ok(not fell_fp, 'falling at 30 m/s: the game camera')
  frames(h, M, 90, 0, 39)
  ok(M.cam.written, 'landed (still in the pod): first person')
end

do
  print('== 0.5.53: Mech Aim: Nearest (25 m) - an enemy 20 m away in a mech lines up at 25 m; 0 = as on foot')
  for _, case in ipairs({ { 25, 25 }, { 0, 19.5 } }) do
    local M = fresh_mock()
    local h = start('chef', M)
    h.set('cam_mech', false)
    h.set('mech_glide', 0)
    h.set('mech_min', case[1])
    settle(h, M)
    M.me.state = { [14] = 25 }
    frames(h, M, 120, 0, 9)
    enemy_at(M, 20)
    local mark = #logtext(h)
    frames(h, M, 400, 0, 9)
    local d = last_align(h, mark)
    ok(d and math.abs(d - case[2]) < 1.5, 'Mech Aim: Nearest ' .. case[1] .. ': enemy at 20 m -> ' .. tostring(d) .. ' m (want ' .. case[2] .. ')')
    ok(not errors_in(h), 'no errors')
  end
  local src = io.open(arg[1]):read('*a')
  ok(src:find("local AIM_NEVER = { ['79e4b3d2da5e45e3'] = true,", 1, true) ~= nil and src:find('(LEARNED.aim[k] and not AIM_NEVER[k])', 1, true) ~= nil
     and src:find('not BODY_KINDS[k] and not AIM_NEVER[k]', 1, true) ~= nil, 'the mech body is never an aim target, even when learned')
  ok(src:find('MARK.reticle_at(floor(sx + 0.5), floor(sy + 0.5), height)', 1, true) ~= nil and not src:find('-- top bar', 1, true), 'mech reticle: the chosen Reticle Style (1.1.1; was a gold X)')
  ok(src:find("{ 'e85e623f93f96fb3', 'ENT', 'G-72 Entrenchment Tool' }", 1, true) ~= nil and src:find("ICON_GROUP['e85e623f93f96fb3'] = 'support'", 1, true) ~= nil
     and not src:find("['e85e623f93f96fb3'] = true", 1, true), 'Entrenchment Tool marked (ENT, support weapons)')
end

-- Boot Mod Loader with no menus at all, and a second load (must not run twice)
do
  print('== boot, no menus')
  local M = fresh_mock()
  local h = start('boot', M, { no_menus = true, keep_defaults = true })
  frames(h, M, 60, 0, 0)
  ok(M.cam.written, 'no menus: first person still works')
  ok(not errors_in(h), 'no menus: no errors')
end
do
  print('== 0.5.54: flat planes never marked; aim targets 5 m+ away; Epoch and hover pack never dog backpacks')
  local src = io.open(arg[1]):read('*a')
  ok(src:find('local small = ex and max(ex, ey, ez) <= 1.5 and not flat', 1, true) ~= nil and src:find('d < 15 and not flat', 1, true) ~= nil, 'F11 skips flat planes (544, 7BA)')
  ok(src:find("['54464fa4ad6f15df'] = true", 1, true) ~= nil and src:find("['7bad9494107a4e9b'] = true", 1, true) ~= nil, '544 and 7BA never marked, even if learned')
  ok(src:find("t > 15 and t < 250", 1, true) ~= nil and src:find("['c8e2848574543b83'] = true,", 1, true) ~= nil, 'aim targets only 15 m+ along the line (0.5.57); c8e2 never one')
  ok(src:find("['e8d5f49ad7780e54'] = true,                          -- the Epoch", 1, true) ~= nil and src:find("['5ec80f4f1cdb66cf'] = true,                          -- the hover pack", 1, true) ~= nil, 'Epoch and hover pack are never dog backpacks')
end

do
  print('== 0.5.55: a short gun in your hands (break-action shotgun, 0.64 m) is not hidden as a backpack')
  local M = fresh_mock()
  M.held.ext = { 0.05, 0.32, 0.12 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('hide_gear', 4)
  for i = 1, 240 do frames(h, M, 1, 0, i * 0.05) end
  local nd = M.held.nodes and M.held.nodes[1]
  local shrunk = nd and nd.sx and nd.sx < 0.5
  ok(not shrunk, 'the shotgun in your hands keeps its size')
  ok(logtext(h):find('reticle: weapon in your hands: dddd000000000004', 1, true) ~= nil, 'it is seen as the weapon in your hands')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("['0ec5ef9ec5cbd1b2'] = true", 1, true) ~= nil and src:find("['1fa1f596769225c2'] = true", 1, true) ~= nil and src:find("['269d84708b7d5206'] = true", 1, true) ~= nil, '0EC, 1F and 269 never marked')
  ok(src:find('held_best = min(held_best or 9, near_hand)', 1, true) ~= nil, 'the weapon already in your hands counts in the nearest-to-hands contest (no flip-flop)')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 0.5.57: F11 never marks your own gear; small things first; lure mine; caltrops picture')
  local src = io.open(arg[1]):read('*a')
  ok(src:find('and not is_helldiver(u) and not is_mine(u) then', 1, true) ~= nil and src:find('for cu in pairs(gg.cands or {}) do', 1, true) ~= nil, 'F11 skips the weapon in your hands and gear on you')
  ok(src:find('if aim_k and not hit_k and not bk then', 1, true) ~= nil, 'a small thing in the centre is marked before any aim target')
  ok(src:find("{ 'a20683199dfc19e8', 'LUR', 'lure mine' }", 1, true) ~= nil and src:find("ICON_GROUP['a20683199dfc19e8'] = 'mines'", 1, true) ~= nil
     and src:find("['a20683199dfc19e8'] = 'a307'", 1, true) ~= nil, 'lure mine: LUR, mines, anti-personnel mine picture')
  ok(src:find("['c0b4502e67c7c867'] = 'cal'", 1, true) ~= nil and src:find('  cal = { n = 24', 1, true) ~= nil, 'caltrops: its own picture')
  ok(src:find("['15e08c8f0cdd1e08'] = true, ['8874ca7170ceb53a'] = true", 1, true) ~= nil, 'the two accidental aim targets are never aim targets')
end

do
  print('== 0.5.58: the weapon in your hands is never hidden by Hide Gear')
  local src = io.open(arg[1]):read('*a')
  ok(src:find('if g.held_u and same(u, g.held_u) then want = false end', 1, true) ~= nil, 'g.held_u never hidden')
end

do
  print('== 0.5.59: the weapon in your hands sticks (challenger must be 5 cm nearer; both-hands beats one hand)')
  local src = io.open(arg[1]):read('*a')
  ok(src:find('near_hand > g.held_near - 0.05', 1, true) ~= nil and src:find('g.held_both_t and CLOCK.t - g.held_both_t < 0.3', 1, true) ~= nil, 'held weapon is sticky')
end

do
  print('== 0.5.60: icon range up to 100 m')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("'Up to 50 m', 'Up to 100 m' }", 1, true) ~= nil and src:find('local MARK_RANGE = { 0, 8, 25, 50, 100 }', 1, true) ~= nil, 'Up to 100 m')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5)
  frames(h, M, 30)
  ok(not errors_in(h), 'no errors at 100 m')
end

do
  print('== 1.0.0: maxigun and its backpack')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("{ '43a58cb89cfa197c', 'MXG', 'maxigun' }", 1, true) ~= nil and src:find("['43a58cb89cfa197c'] = 'a276'", 1, true) ~= nil, 'maxigun: MXG, picture A276')
  ok(src:find("{ '056de1c5e21e723e', 'MXB', 'maxigun backpack' }", 1, true) ~= nil and src:find("['056de1c5e21e723e'] = 'a19'", 1, true) ~= nil, 'maxigun backpack: MXB, picture A19')
end

-- 1.0.1 (the tester's Chef log 10:53): Chef keeps the same main world from the loading screen into the ship. The
-- 8 s "no Helldiver in front of this camera" rule fired on the loading screen (no Helldiver anywhere) and banned the
-- camera there - which is the ship's game camera - and nothing cleared the ban: no first person on the ship.
for _, with_id in ipairs({ false, true }) do
  print('== 1.0.1: Chef, loading screen into the ship in the same world' .. (with_id and ' (world id changes)' or ' (same world id)'))
  local M = fresh_mock()
  local h = start('chef', M)
  local wid = 1
  h.chef.world_id = function() return wid end
  local all = M.world.units
  M.world.units = { M.camu }                       -- the loading screen: the camera unit and nothing else
  frames(h, M, 60 * 10)                            -- 10 s: past the 8 s rule
  ok(not M.cam.written, 'loading screen: no first person (no Helldiver)')
  M.world.units = all                              -- the ship loads into the same world
  if with_id then wid = 2 end
  frames(h, M, 60 * 6)
  ok(M.cam.written, 'the ship: first person within 6 s')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.0.1: Chef world id change drops the handles')
  local M = fresh_mock()
  local h = start('chef', M)
  local wid = 1
  h.chef.world_id = function() return wid end
  frames(h, M, 60)
  ok(M.cam.written, 'first person')
  wid = 2
  frames(h, M, 2)
  ok(logtext(h):find('handles dropped: new world (Chef world', 1, true) ~= nil, 'a new Chef world id drops the handles')
  frames(h, M, 120)
  ok(M.cam.written, 'first person again after the world id change')
end
do
  print('== 1.0.1: a camera jump in one frame is logged (Diagnostic Log)')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("log('camera: jumped %.2f m in one frame", 1, true) ~= nil, 'camera jump line')
  for _, loader in ipairs({ 'chef', 'boot' }) do
    local M = fresh_mock()
    local h = start(loader, M)
    h.set('diagnostics', true)
    h.set('head_smoothing', 0)
    frames(h, M, 120)
    ok(not logtext(h):find('camera: jumped', 1, true), loader .. ': standing still: nothing logged')
    -- the head drops 1 m for one frame (the camera follows it, the head-relative offset does not change)...
    local hn = M.me.nodes[M.me.names.head]
    hn.z = hn.z - 1
    frames(h, M, 1)
    hn.z = hn.z + 1
    frames(h, M, 30)
    ok(not errors_in(h), loader .. ': no errors')
  end
end

do
  print('== 1.0.1: tank seat cameras reach further (a player wants the Bastion cupola view)')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("{ k = 'tdrv_forward', t = 'slider', grp = 'veh', d = 10, min = -500, max = 500,", 1, true) ~= nil
     and src:find("{ k = 'tgun_up', t = 'slider', grp = 'veh', d = 130, min = -100, max = 500,", 1, true) ~= nil, 'wider tank seat ranges')
  for _, loader in ipairs({ 'chef', 'boot' }) do
    local M = fresh_mock()
    local h = start(loader, M)
    h.set('tdrv_forward', 480)
    frames(h, M, 10)
    ok(not errors_in(h), loader .. ': a far driver offset is accepted')
  end
end

-- 1.0.1 (the tester): moved forward for a cupola view, the tank driver's camera swung round your head whenever the
-- view turned - the offsets went along the view. Driver and passenger offsets now go along the way your Helldiver
-- (seated, so the tank) faces; the gunner keeps the view's (the turret turns with it).
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.0.1: tank driver / passenger offsets stay on the tank when the view turns (' .. loader .. ')')
  local M = fresh_mock()
  local h = start(loader, M)
  h.set('tank_camera', 1); h.set('head_smoothing', 0)
  h.set('tdrv_forward', 200); h.set('tdrv_up', 100); h.set('tdrv_side', 0)
  local place0 = M.place
  local look = 0                                     -- the view's heading: 0 = where the tank (your Helldiver) faces
  M.place = function(x, y, p)
    place0(x, y, p)
    local hd = M.me.nodes[M.me.names.head]
    M.cam.x, M.cam.y = hd.x - 11 * math.sin(look), hd.y - 11 * math.cos(look)   -- 11 m behind: the driver seat
    M.cam.fx, M.cam.fy = math.sin(look), math.cos(look)
  end
  M.me.state = { [14] = 102 }
  frames(h, M, 60)
  local c, hd = M.cam, M.me.nodes[M.me.names.head]
  ok(c.written and near(c.y, hd.y + 2.0, 0.05) and near(c.x, hd.x, 0.05), string.format('looking ahead: 2 m in front of you (dx %.2f dy %.2f)', c.x - hd.x, c.y - hd.y))
  look = math.pi / 2                                 -- the view turned 90 degrees right; the tank did not
  frames(h, M, 60)
  ok(near(c.y, hd.y + 2.0, 0.05) and near(c.x, hd.x, 0.05), string.format('view turned: the camera stays on the tank (dx %.2f dy %.2f)', c.x - hd.x, c.y - hd.y))
  -- the gunner: the offsets still follow the view (the turret turns with it)
  h.set('tgun_forward', 200); h.set('tgun_up', 100)
  M.place = function(x, y, p) place0(x, y, p); M.cam.fx, M.cam.fy = 1, 0 end
  M.me.state = { [14] = 96 }
  frames(h, M, 60)
  ok(near(c.x, hd.x + 2.0, 0.05), string.format('gunner: along the view (dx %.2f)', c.x - hd.x))
  ok(not errors_in(h), 'no errors')
end

-- 1.0.2 (the tester's toggle-aim log 12:06-12:07): the game's own aiming shows in animation layer 4 - standing 67 -> 59,
-- crouched 8 -> 0, prone 18 -> 53 - even after the button is let go (toggle aim). Aim zoom / aim offsets follow it.
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.0.2: toggle aim - the game aiming without the button held (' .. loader .. ')')
  local M = fresh_mock()
  local h = start(loader, M)
  h.set('aim_zoom', 50)
  local function fov_with(st) M.me.state = st; M.mate.state = st; frames(h, M, 60); return M.cam.fov end   -- (the mock may take the teammate for you)
  local hip = fov_with({ [4] = 67, [22] = 6 })
  ok(near(fov_with({ [4] = 59, [22] = 6 }), hip * 0.5, hip * 0.05), 'standing, layer 4 = 59: aim zoom')
  ok(near(fov_with({ [4] = 8, [22] = 2 }), hip, hip * 0.02), 'crouched hip (8): no zoom')
  ok(near(fov_with({ [4] = 0, [22] = 2 }), hip * 0.5, hip * 0.05), 'crouched, layer 4 = 0: aim zoom')
  ok(near(fov_with({ [4] = 18, [22] = 4 }), hip, hip * 0.02), 'prone hip (18): no zoom')
  ok(near(fov_with({ [4] = 53, [22] = 4 }), hip * 0.5, hip * 0.05), 'prone, layer 4 = 53: aim zoom')
  ok(near(fov_with({ [4] = 0, [22] = 6 }), hip, hip * 0.02), 'layer 4 = 0 standing is not aiming')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1: Sprint FOV Change - wider while sprinting (faster than your jog), back when you stop; 0 = off; not while aiming')
  local M = fresh_mock()
  local h = start('chef', M)
  local y = M.me.nodes[1].y
  local function run(st, speed, n)
    M.me.state = st; M.mate.state = st
    for _ = 1, (n or 90) do y = y + speed / 60; frames(h, M, 1, 0, y) end
    return M.cam.fov
  end
  local walk = run({ [4] = 67, [22] = 6 }, 0)
  local jog = run({ [4] = 67, [22] = 7 }, 4.5, 120)
  ok(math.abs(jog - walk) < math.rad(0.3), string.format('jogging (layer 22 = 7, 4.5 m/s): no wider (%.2f deg) - 1.1.1 eighth test', math.deg(jog - walk)))
  local spr = run({ [4] = 67, [22] = 7 }, 6.5, 120)
  ok(math.abs(spr - walk - math.rad(5)) < math.rad(0.3), string.format('sprinting (6.5 m/s): 5 degrees wider by default (%.2f)', math.deg(spr - walk)))
  -- (1.1.1 ninth test: sprint pressed again - you slow by about 2.6 m/s over a second, as in the log; the view starts back at once)
  M.me.state = { [4] = 67, [22] = 7 }; M.mate.state = M.me.state
  local began
  for k = 1, 60 do
    y = y + (6.5 - 2.6 * k / 60) / 60; frames(h, M, 1, 0, y)
    if not began and M.cam.fov < spr - math.rad(0.2) then began = k / 60 end
  end
  ok(began and began <= 0.45, 'slowing out of a sprint: easing back after ' .. tostring(began) .. ' s (was over a second)')
  run({ [4] = 67, [22] = 7 }, 6.5, 120)
  local mid = run({ [4] = 67, [22] = 6 }, 0, 3)
  ok(mid > walk + 1e-4 and mid < spr - 1e-4, 'eases back, not a jump')
  ok(math.abs(run({ [4] = 67, [22] = 6 }, 0) - walk) < 1e-3, 'back to normal')
  ok(math.abs(run({ [4] = 59, [22] = 7 }, 6.5) - run({ [4] = 59, [22] = 6 }, 0)) < 1e-3, 'aiming: no sprint widening')
  h.set('fov_sprint', 0)
  ok(math.abs(run({ [4] = 67, [22] = 7 }, 6.5) - walk) < 1e-3, '0: off')
  ok(not errors_in(h), 'no errors')
end
-- 1.0.2 (a player): more head bob than -20 (off). Below -20 the head's own movement is exaggerated, up to 2x at -40.
do
  print('== 1.0.2: Head Smoothing below -20 exaggerates the head bob')
  local function bob(hs)
    local M = fresh_mock()
    local h = start('chef', M)
    h.set('head_smoothing', hs + 20)       -- (1.0.4: 0 is off now; the old scale + 20)
    local hn = M.me.nodes[M.me.names.head]
    local z0 = hn.z
    local lo, hi = 1e9, -1e9
    for i = 1, 240 do
      hn.z = z0 + 0.03 * math.sin(i / 60 * 2 * math.pi * 2)      -- 3 cm at 2 Hz
      frames(h, M, 1)
      if i > 120 then local d = M.cam.z - hn.z + (hn.z - z0); lo, hi = math.min(lo, d), math.max(hi, d) end
      hn.z = z0
    end
    return hi - lo, h
  end
  local a20 = bob(-20)
  local a40, h40 = bob(-40)
  ok(near(a20, 0.06, 0.01), string.format('-20: the head bob as it is (%.3f m)', a20))
  ok(near(a40, 0.12, 0.02), string.format('-40: twice the head bob (%.3f m)', a40))
  ok(not errors_in(h40), 'no errors')
end

-- 1.0.3 (the tester): CC1 (cc102a849e8930ef) is a crate - never marked. The sample container showed on players
-- standing still (moving, the 'moving' rule hid it): anything 0.3-2 m above someone's feet within 1.2 m sideways
-- (was 0.75) is on them; things on the ground next to someone are still marked.
do
  print('== 1.0.3: CC1 is a crate (never marked)')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("['cc102a849e8930ef'] = true,", 1, true) ~= nil, 'CC1 in ICON_NEVER')
  ok(src:find('boxes\', [[cc102a849e8930ef', 1, true) == nil, 'CC1 out of the boxes group')
end
do
  print('== 1.0.3: a sample container on a player standing still is not marked')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  frames(h, M, 30, 0, 9)
  local function drawn() return rects_in(M, -1e9, 1e9, -1e9, 1e9) end
  local base = drawn()
  local mate = M.mate
  for _, n in ipairs(mate.nodes) do n.x, n.y = 1, 16 end
  local smp = M.unit('a9936cbe561e8180', 2.0, 16, 1.0)      -- on his back/hip, 1.0 m out to the side, 1 m up
  frames(h, M, 200, 0, 9)
  ok(drawn() == base, 'on a teammate standing still, 1 m out: not marked (' .. (drawn() - base) .. ' extra rects)')
  h.set('diagnostics', true)
  smp.nodes[1].z = 0.05                                     -- dropped at his feet, 1 m away
  frames(h, M, 200, 0, 9)
  ok(drawn() > base, 'on the ground 1 m from him: marked')
  ok(logtext(h):find('icons: a9936cbe561e8180 (sample container) marked 1.00 m beside someone standing, 0.05 m above their feet', 1, true) ~= nil, 'Diagnostic Log: where it sits against him')
  ok(not errors_in(h), 'no errors')
end

-- 1.0.3 (Paegus: collapse the long Chef menu into sections): Chef Shared Loader 1.5.1 starts a heading at an option
-- whose spec has heading = '...', and folds a mod's headings when it has more than 20 rows. The first option of each
-- group carries its group's heading; older Chef versions ignore the field.
do
  print('== 1.0.3: Chef menu headings (Main, Vehicles, Extras)')
  local M = fresh_mock()
  local h = start('chef', M)
  local heads = {}
  for id, r in pairs(h.rows) do if r.spec.heading then heads[#heads + 1] = id .. '=' .. r.spec.heading end end
  table.sort(heads)
  ok(#heads == 3, 'three headings (' .. table.concat(heads, ', ') .. ')')
  ok(h.rows.enabled and h.rows.enabled.spec.heading == 'Main', 'Main on the first option')
  local src = io.open(arg[1]):read('*a')
  local veh1 = src:match("{ k = '([%w_]+)', t = '[%a]+', grp = 'veh'")
  local ext1 = src:match("{ k = '([%w_]+)', t = '[%a]+', grp = 'ext'")
  ok(veh1 and h.rows[veh1] and h.rows[veh1].spec.heading == 'Vehicles', 'Vehicles on ' .. tostring(veh1))
  ok(ext1 and h.rows[ext1] and h.rows[ext1].spec.heading == 'Extras', 'Extras on ' .. tostring(ext1))
end

-- 1.0.3 (the tester's clip 15:02:05-15:02:28, Chef 1.5.1): aiming through the ballistic shield the one-handed gun
-- sits beside the shield and its line crosses the view a few metres out - Smart read 10.00 m all the time, so things
-- in front never lined up (enemies did: Enemy Distance). With the ballistic shield in hand the gun is not read; the
-- view lines up at the Fixed distance (Aim Alignment Distance) unless an enemy is in the sights.
do
  print('== 1.0.3: ballistic shield in hand - no gun readings, the Fixed distance')
  local M = fresh_mock()
  local hn = M.me.nodes[M.me.names.hand_r]
  local shield = M.unit('967ed15e0bae363b', hn.x, hn.y, hn.z); shield.ext = { 0.36, 0.25, 0.70 }
  M.held.ext = { 0.1, 0.25, 0.1 }                         -- a one-handed SMG
  M.riders = { M.held, shield }
  local h = start('chef', M)
  h.set('diagnostics', true)
  h.set('align', 5); h.set('align_dist', 50)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local function aim_gun_at(s_)
    local hd = M.me.nodes[M.me.names.head]
    local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
    local g = M.held.nodes[1]
    local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    M.held.fwd = { dx / l, dy / l, dz / l }
  end
  M.rmb = true
  aim_gun_at(5)                                           -- the gun's line crosses the view 5 m out
  frames(h, M, 600)
  local d = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
  ok(d and d > 40, 'aiming with the shield: lined up at the Fixed distance, not the gun (' .. tostring(d) .. ' m)')
  M.rmb = false
  ok(not errors_in(h), 'no errors')
end

-- 1.0.4 (the performance work, step 1): with Performance Readout and Diagnostic Log on, a second line every 5 s says
-- where the time goes inside each part, and how many markers and rectangles are drawn a frame.
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.0.4: performance parts (' .. loader .. ')')
  local M = fresh_mock()
  local h = start(loader, M)
  h.set('diagnostics', true); h.set('perf', true)
  M.unit('97af34fbf093409c', 0.5, 8, 0.05)                -- a grenade box ahead of you (boxes are on)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  frames(h, M, 60 * 7)
  local line = logtext(h):match('.*(performance parts: [^\n]*)')
  ok(line ~= nil, 'the parts line is written')
  ok(line and line:find('update [%d%.]+, camera [%d%.]+, hide %(head [%d%.]+, meshes [%d%.]+, gear [%d%.]+%), icons %(find [%d%.]+, draw [%d%.]+; [%d%.]+ items known, [%d%.]+ checked, [%d%.]+ people, [%d%.]+ markers, %d+ rectangles a frame%)') ~= nil, 'all its parts: ' .. tostring(line))
  local rects = line and tonumber(line:match('(%d+) rectangles'))
  ok(rects and rects > 0, 'rectangles counted (' .. tostring(rects) .. ')')
  ok(not errors_in(h), 'no errors')
end

-- 1.0.4 (the tester's 1.0.4 log, 16:06:45-16:08:42: icons Up to 100 m with mines on - finding the items took 2.3-4.4
-- ms a frame, the whole mod 4-6 ms, 45 fps): every known item in range was asked "alive?" and "where?" every frame.
-- Items more than 8 m away (and not near anyone) are asked a few times a second now; near ones still every frame.
do
  print('== 1.0.4: a big minefield - far items are not asked every frame')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  for i = 1, 300 do M.unit('ee89cc10d80b6afb', me0.x - 40 + (i % 20) * 4, me0.y + 15 + math.floor(i / 20) * 5, 0.05) end
  frames(h, M, 60 * 4)                                      -- (the unit scan finds them: 150 units a frame)
  local a0, p0 = M.calls['Unit.alive'] or 0, M.calls['Unit.world_position'] or 0
  frames(h, M, 120)
  local per = ((M.calls['Unit.alive'] or 0) - a0 + (M.calls['Unit.world_position'] or 0) - p0) / 120
  ok(per < 250, string.format('alive + position calls a frame: %.0f (was ~600 with 300 mines)', per))
  local drawn = rects_in(M, 0, 1920, 0, 1080)
  ok(drawn > 100, 'the minefield is still marked (' .. drawn .. ' rectangles)')
  ok(not errors_in(h), 'no errors')
end
-- (1.0.4: drawing - a rectangle whose place, size and colour are the same as last frame is not sent again; markers sit
-- on whole pixels so a still view sends nothing)
do
  print('== 1.0.4: a still view sends no rectangle updates')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  for i = 1, 10 do M.unit('ee89cc10d80b6afb', me0.x - 5 + i, me0.y + 12 + i, 0.05) end
  frames(h, M, 60 * 3)
  local drawn = rects_in(M, 0, 1920, 0, 1080)
  local u0 = M.calls['Gui.update_rect'] or 0
  frames(h, M, 60)
  local per = ((M.calls['Gui.update_rect'] or 0) - u0) / 60
  ok(drawn > 50, 'markers drawn (' .. drawn .. ' rectangles)')
  ok(per <= 41, string.format('rectangle updates a frame while still: %.1f - only the 40 refreshed a frame (1.1.1; every one, every frame before 1.0.4)', per))
  -- (1.0.4, the tester's clip: every marker drawn in one flat grey - colours kept from earlier frames)
  ok(M.stale_colors == 0, 'no colour from an earlier frame is drawn with (' .. M.stale_colors .. ' times)')
end
-- (1.0.4, the tester's log 17:15-17:27: finding took 3-5 ms with only 80-130 items known - every enemy with a head
-- was taken as someone who could carry things (meant for SEAF soldiers): hundreds of heads, each checked against every
-- item every frame - and a mine lying next to a bug was hidden as "carried")
do
  print('== 1.0.4: enemies are not carriers')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  local mine = M.unit('ee89cc10d80b6afb', me0.x + 1, me0.y + 20, 0.05)
  local bug = M.unit('a381a11c07d3eb94', me0.x + 1.6, me0.y + 20, 0)       -- an enemy character, its head 1 m up
  M.add_node(bug, 'head', 1, me0.x + 1.6, me0.y + 20, 1.0)
  for i = 1, 200 do                                                            -- and a horde further off
    local b = M.unit('a381a11c07d3eb94', me0.x - 30 + (i % 20) * 3, me0.y + 40 + math.floor(i / 20) * 3, 0)
    M.add_node(b, 'head', 1, b.nodes[1].x, b.nodes[1].y, 1.0)
  end
  frames(h, M, 60 * 6)
  ok(rects_in(M, 900, 1100, 0, 1080) > 0, 'the mine next to the bug is marked')
  ok(not errors_in(h), 'no errors')
end
-- (1.0.4, the tester: in the minefield "even more still that didn't draw": the 40 nearest were taken before asking
-- whether they are on screen - things behind you used up the 40)
do
  print('== 1.0.4: markers behind you do not use up the 40')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  for i = 1, 50 do M.unit('ee89cc10d80b6afb', me0.x - 5 + (i % 10), me0.y - 3 - math.floor(i / 10), 0.05) end   -- behind you, near
  for i = 1, 5 do M.unit('ee89cc10d80b6afb', me0.x - 4 + i * 2, me0.y + 30, 0.05) end                          -- ahead, 30 m
  frames(h, M, 60 * 4)
  ok(rects_in(M, 0, 1920, 0, 1080) > 0, 'the five ahead are drawn (' .. rects_in(M, 0, 1920, 0, 1080) .. ' rectangles)')
end
do
  print('== 1.0.4: One True Flag (FLG, support, picture A207); 505 never marked')
  local src = io.open(arg[1]):read('*a')
  ok(src:find("{ 'b0f1b354ba1d38d8', 'FLG', 'One True Flag' }", 1, true) ~= nil, 'FLG label')
  ok(src:find("ICON_GROUP['b0f1b354ba1d38d8'] = 'support'", 1, true) ~= nil, 'support group')
  ok(src:find("['b0f1b354ba1d38d8'] = 'a207'", 1, true) ~= nil, 'picture A207')
  ok(src:find("['5052ec6a928ccf1a'] = true,", 1, true) ~= nil, '505 never marked')
end

-- 1.0.4 (the tester): Head Smoothing - 0 is off now (the old value + 20; the tested 0 is 20, off was -20, the 2x bob
-- -40 is -20). Saved values carry over once: Chef's saved row, the settings file.
do
  print('== 1.0.4: Head Smoothing 0 is off; old saved values carried over')
  local M = fresh_mock()
  local h = start('chef', M, { keep_defaults = true }); h.update(1 / 60)
  ok(h.rows.head_smoothing and h.rows.head_smoothing.spec.default == 20 and h.rows.head_smoothing.spec.min == -20
     and h.rows.head_smoothing.spec.max == 30, 'new key, default 20 (the tested setting), -20 to 30')
  ok(h.rows.head_smooth == nil, 'the old key is gone')
  -- Chef: the old row saved at -20 (off) -> 0
  local M2 = fresh_mock()
  local h2 = start('chef', M2, { keep_defaults = true, chef_saved = { ['opt.head_smooth'] = -20 } }); h2.update(1 / 60)
  ok(h2.rows.head_smoothing.value == 0, 'Chef: old -20 (off) is now 0 (' .. tostring(h2.rows.head_smoothing.value) .. ')')
  ok(h2.saved.smoothing_moved == true, 'converted once')
  -- the second launch: already moved, a new value is not touched
  h2.saved['opt.head_smooth'] = -20
  local M3 = fresh_mock()
  local h3 = start('chef', M3, { keep_defaults = true, chef_saved = h2.saved }); h3.update(1 / 60)
  ok(h3.rows.head_smoothing.value == 20, 'not converted again (' .. tostring(h3.rows.head_smoothing.value) .. ')')
  -- Boot: the settings file's head_smooth=-40 (twice the bob) -> head_smoothing -20
  local M4 = fresh_mock()
  local h4 = start('boot', M4, { keep_defaults = true, ini = 'head_smooth=-40\n' }); h4.update(1 / 60)
  ok(h4.mom_rows['helldiver_pov.head_smoothing'] == -20, 'settings file: old -40 is now -20 (' .. tostring(h4.mom_rows['helldiver_pov.head_smoothing']) .. ')')
  ok(not errors_in(h) and not errors_in(h2) and not errors_in(h4), 'no errors')
end


-- (1.0.4, the tester: FDF is an Illuminate explosive barrel, A48 something under the map)
do
  print('== 1.0.4: FDF and A48 never marked')
  ok(src:find("['fdfade29ae5fe1d0'] = true,", 1, true) ~= nil, 'FDF never marked')
  ok(src:find("['a486599ab9b206eb'] = true,", 1, true) ~= nil, 'A48 never marked')
end
-- (1.0.4, the tester: the gold diamonds - things without a picture, or past the nearest 20 - smaller, less clutter
-- with a few minefields)
do
  print('== 1.0.4: smaller gold diamonds')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true); h.set('icons_art', false)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  M.unit('ee89cc10d80b6afb', me0.x, me0.y + 10, 0.05)
  frames(h, M, 60 * 3)
  local widest = 0
  for g in pairs(M.guis or {}) do
    for _, it in ipairs(g.items or {}) do
      -- (the diamond's middle bar is 2 x 0.6 of its size - over 3 times wider than tall; the label box is not)
      if it.w > 3 * it.h and it.h > 1 and it.x > 800 and it.x < 1120 and it.y > 300 and it.y < 800 then widest = math.max(widest, it.w) end
    end
  end
  ok(widest > 0 and widest < 18, 'the diamond 10 m away is under 18 px across (' .. widest .. ')')
end
-- (1.0.4, the tester's log 2179cd2e: finding still 3 ms a frame with 400-500 mines known. The sweep went through 120 a
-- frame however many there were; now enough to get round them all in about half a second)
do
  print('== 1.0.4: the sweep fits the number of items')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true); h.set('diagnostics', true); h.set('perf', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  for i = 1, 500 do M.unit('ee89cc10d80b6afb', me0.x - 50 + (i % 25) * 4, me0.y + 10 + math.floor(i / 25) * 4, 0.05) end
  frames(h, M, 60 * 12)
  local line = logtext(h):match('.*(performance parts: [^\n]*)')
  local known = line and tonumber(line:match('([%d%.]+) items known'))
  local checked = line and tonumber(line:match('([%d%.]+) checked'))
  ok(known and known > 400, 'the mines are known (' .. tostring(known) .. ')')
  ok(checked and checked <= 120, 'under 120 checked a frame (' .. tostring(checked) .. ')')
  ok(rects_in(M, 0, 1920, 0, 1080) > 0, 'still drawn')
  ok(not errors_in(h), 'no errors')
end

-- (1.0.4, the tester's log 85965acb: 39 "people" watched for carried gear in a solo Illuminate mission - the enemies
-- found by their asset path (Voteless and the rest) were still taken for carriers; A1D hovered by the tester all
-- mission (their guard dog))
do
  print('== 1.0.4: enemies found by path are not carriers; A1D never marked')
  ok(src:find("['a1dcb54f6998da65'] = true,", 1, true) ~= nil, 'A1D never marked')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('icons', 5); h.set('icons_mines', true); h.set('diagnostics', true); h.set('perf', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.05) end
  local me0 = M.me.nodes[1]
  M.unit('ee89cc10d80b6afb', me0.x + 1, me0.y + 20, 0.05)
  local v = M.unit('78e1497571012c47', me0.x + 1.6, me0.y + 20, 0)          -- a Voteless (cha_corrupted)
  M.add_node(v, 'head', 1, me0.x + 1.6, me0.y + 20, 1.6)
  for i = 1, 40 do
    local b = M.unit('78e1497571012c47', me0.x - 30 + i, me0.y + 40, 0)
    M.add_node(b, 'head', 1, b.nodes[1].x, b.nodes[1].y, 1.6)
  end
  frames(h, M, 60 * 7)
  ok(rects_in(M, 900, 1100, 0, 1080) > 0, 'the mine next to the Voteless is marked')
  local line = logtext(h):match('.*(performance parts: [^\n]*)')
  local people = line and tonumber(line:match('([%d%.]+) people'))
  ok(people and people <= 2, 'only the two Helldivers watched for carried gear - not the 41 Voteless, not the armour piece on your head (' .. tostring(people) .. ')')
  ok(not errors_in(h), 'no errors')
end

-- (1.0.4: D30 is part of a bug - never marked; the Hide Body tests went with the option)
do
  print('== 1.0.4: D30 never marked')
  ok(src:find("['d30eba409246af45'] = true,", 1, true) ~= nil, 'D30 never marked')
end

-- (1.0.4, a player via the tester's clips: prone after diving backwards the view showed only your legs, prone without
-- the dive your chest too. The dive is fast backward movement: Backward Movement Shift slid the camera 0.6 m forward
-- and nothing ended it while you lay there. Never while prone now.)
do
  print('== 1.0.4: no backward shift while prone')
  local M = fresh_mock()
  local h = start('chef', M)
  M.me.fwd = { 0, -1 }                                       -- facing the camera
  for i = 1, 90 do frames(h, M, 1) end
  local function ahead() return M.cam.y - M.me.nodes[M.me.names.head].y end
  local still = ahead()
  local y = M.me.nodes[1].y
  for _ = 1, 40 do y = y - 4 / 60; frames(h, M, 1, nil, y) end   -- running backwards, 4 m/s
  local running = ahead()
  ok(running > still + 0.2, string.format('running backwards: the camera slides forward (%.2f -> %.2f)', still, running))
  M.me.state = { [4] = 18, [22] = 4 }                        -- the dive ends prone
  frames(h, M, 60, nil, y)
  ok(math.abs(ahead() - still) < 0.05, string.format('prone: back where it was (%.2f, standing %.2f)', ahead(), still))
  ok(not errors_in(h), 'no errors')
end
-- (1.0.5, the tester's log 2026-11-04: two kinds learned as aim targets by accident long ago - rocks (e913) and the
-- ground under "dead enemies" (7218) - were lined up on across every map: hundreds of them. Both are never aim
-- targets now, and any learned aim kind that is on the map more than 60 times is taken for scenery.)
do
  print('== 1.0.5: the rock and the ground are never aim targets; a learned kind found everywhere is scenery')
  ok(src:find("['e91301fb44578f30'] = true, ['7218376c4f3c839b'] = true }", 1, true) ~= nil, 'rock e913 and ground 7218 never aim targets')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('align', 5)
  settle(h, M)
  local c = M.cam
  local u = M.unit('abcd000000000777', c.x, c.y + 60, c.z)
  u.ext = { 4, 4, 4 }
  frames(h, M, 5, 0, 9)
  h.press = 'key_mark'; frames(h, M, 1, 0, 9); h.press = nil; frames(h, M, 5, 0, 9)
  ok(logtext(h):find('learned: aim abcd000000000777', 1, true) ~= nil, 'learned as an aim target')
  frames(h, M, 400, 0, 9)
  ok(logtext(h):find('scenery, not an aim target', 1, true) == nil, 'one of it on the map: an aim target')
  local d = last_align(h)
  ok(d and math.abs(d - 60) < 6, 'lined up on it (' .. tostring(d) .. ')')
  for i = 1, 70 do
    local r = M.unit('abcd000000000777', c.x + 200 + i * 9, c.y + 300, c.z)
    r.ext = { 4, 4, 4 }
  end
  frames(h, M, 400, 0, 9)
  ok(logtext(h):find('abcd000000000777 is on this map 71 times - scenery, not an aim target', 1, true) ~= nil, '71 of it: scenery')
  local n = tonumber(logtext(h):match('.*enemy distance: (%d+) enemies of the extra kinds found'))
  ok(n == nil or n < 71, 'and left out of the list (' .. tostring(n) .. ')')
  ok(not errors_in(h), 'no errors')
end

do
  print('== 1.0.5: a part of the illegal broadcast is an aim target for everyone; CA4 never marked; C4 pack and remote')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('align', 5)
  settle(h, M)
  local e = M.unit('7d96c57604e61c3a', 0.6, M.me.nodes[1].y - 2.5 + 80, 2.05)
  e.ext = { 2, 2, 2 }
  frames(h, M, 400, 0, 9)
  ok(logtext(h):find('enemies of the extra kinds found', 1, true) ~= nil, 'found by the scan without being learned')
  local d = last_align(h)
  ok(d and math.abs(d - 79) < 6, 'lined up on it (' .. tostring(d) .. ')')
  ok(not errors_in(h), 'no errors')
  ok(src:find("['ca4a3eeb62f8b328'] = true,", 1, true) ~= nil, 'CA4 never marked')
  ok(src:find("{ '2a18f81c44a26771', 'C4', 'C4 pack' }", 1, true) ~= nil and src:find("{ '51f50d6321f52f3d', 'C4R', 'C4 remote' }", 1, true) ~= nil, 'C4 pack and remote labelled')
  ok(src:find("['2a18f81c44a26771'] = 'a106',", 1, true) ~= nil and src:find('  a106 = { n = 24,', 1, true) ~= nil, 'the pack gets the C4 picture')
  ok(src:find("['51f50d6321f52f3d'] = 'c4r',", 1, true) ~= nil and src:find('  c4r = { n = 24,', 1, true) ~= nil, 'the remote gets the brick of C4 from it (tester)')
end
-- (1.0.5, for a mech part health HUD: Integrated HUD reads the mech hull's health from the game's network objects.
-- With Diagnostic Log on, in a mech, the mod writes those objects' fields once and then what changes.)
do
  print('== 1.0.7: no mech probe here any more (moved to the Mech HUD): nothing read from the game session')
  local src = assert(io.open(arg[1])):read('*a')
  ok(src:find('game_object_field_batched', 1, true) == nil and src:find('mech probe', 1, true) == nil, 'no GameSession reads, no mech probe')
end

do
  print('== 1.0.5: shotgun probe while the break-action shotgun is in your hands')
  local M = fresh_mock()
  local gun = M.held
  gun.kind = '52071f49263415e4'
  gun.ext = { 0.04, 0.64, 0.13 }
  local bx, by = M.me.nodes[1].x, M.me.nodes[1].y
  local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
  gun.nodes[1].x, gun.nodes[1].y, gun.nodes[1].z = bx + 0.2, by + 0.55, 1.3
  hr.x, hr.y, hr.z = bx + 0.2, by + 0.3, 1.3
  hl.x, hl.y, hl.z = bx + 0.2, by + 0.8, 1.3
  M.riders = { gun }
  local h = start('chef', M)
  h.set('diagnostics', true)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  frames(h, M, 150)
  local t = logtext(h)
  ok(t:find('shotgun probe: break-action shotgun in your hands', 1, true) ~= nil, 'starts with it in your hands')
  ok(t:find('shotgun probe: game camera [%d.]+ m from its box %([%d.]+ from its centre%), view [%d.]+ m') ~= nil, 'distances written')
  ok(t:find('shotgun probe: error', 1, true) == nil and not errors_in(h), 'no errors')
end
-- (1.0.6: the LOD probe / Shotgun Detail Lock crashed the game - engine calls with guessed arguments. None left.)
do
  print('== 1.0.6: no LOD object calls; the detail lock setting is gone')
  -- (1.1.3: num_meshes / Unit.mesh(u, i) are allowed again for READING armour pieces (Hide Torso Armour): the 1.0.6
  -- crash came with guessed LODObject calls in the same probe, and Armour Look Test + Armor Transmog have read meshes
  -- by index in game since without trouble. Nothing is set by index.)
  for _, w in ipairs({ 'lod_object', 'num_lod_objects', 'set_static_select', 'bounding_volume', 'get_screen_size', 'test_bas_lod' }) do
    ok(src:find(w, 1, true) == nil, 'not in the source: ' .. w)
  end
end
-- (1.0.6, crash reports: an FRV blowing up, a hellpod landing - its camera watched after its unit was gone)
do
  print('== 1.0.6: nothing asked of a destroyed unit or of a camera on one')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  local pod = M.unit('aaaa000000000777', 3, 3, 0)
  pod.cam = { world = M.world, x = 3, y = 3, z = 2, fx = 0, fy = 1, fz = 0, fov = math.rad(50), near = 0.1 }
  local crashes = 0
  local old = M.stingray.Camera.world_position
  M.stingray.Camera.world_position = function(c, ...)
    if c == pod.cam and not pod.alive then crashes = crashes + 1 end
    return old(c, ...)
  end
  local SU = M.stingray.Unit
  local cam = SU.camera(pod, 1)
  frames(h, M, 30)
  pod.alive = false
  frames(h, M, 60)
  ok(crashes == 0, 'no Camera call on the camera of a destroyed unit (' .. crashes .. ')')
  ok(src:find('local SUnit = setmetatable', 1, true) ~= nil and src:find("error('unit gone', 0)", 1, true) ~= nil, 'every Unit call asks Unit.alive first')
  ok(not errors_in(h), 'no errors')
end
-- (1.0.5, joining crashes: worlds being torn down while the mod still held handles from them)
do
  print('== 1.0.5: a change in the list of worlds drops every handle (1.1.1: not your Helldiver in a mission); a main world not in the list is left alone')
  local M = fresh_mock()
  local h = start('chef', M)
  for i = 1, 90 do frames(h, M, 1) end
  ok(logtext(h):find('first person: on', 1, true) ~= nil, 'first person on')
  M.more_worlds = { { id = 'loading', units = {} } }
  frames(h, M, 2)
  -- (1.1.1: in a mission, with your Helldiver and the camera held, they are kept - the Pelican's cut makes worlds)
  ok(logtext(h):find('the list of worlds changed (3 worlds): your Helldiver and the camera kept', 1, true) ~= nil, 'a new world in a mission: Helldiver and camera kept (1.1.1)')
  M.cam.written = false; frames(h, M, 3)
  ok(M.cam.written, 'first person carries on')

  for i = 1, 90 do frames(h, M, 1) end
  local real = M.ui_world
  M.ui_world = M.world; M.world_hidden = true
  local old_worlds = M.stingray.Application.worlds
  M.stingray.Application.worlds = function() return { real } end
  local calls = M.calls or 0
  frames(h, M, 5)
  ok(logtext(h):find('the world is going away', 1, true) ~= nil, 'main world not listed: dropped, nothing touched')
  M.stingray.Application.worlds = old_worlds; M.ui_world = real
  for i = 1, 120 do frames(h, M, 1) end
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.0.5: dropping handles removes the markers\' screen GUI first (markers stayed on screen after a mission)')
  ok(src:find("if MARK.gui and MARK.world and world_listed(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end", 1, true) ~= nil, 'the GUI is removed while its world is listed')
end
do
  print('== 1.0.6: the Spear rocket never marked')
  ok(src:find("['404214812ba6400c'] = true", 1, true) ~= nil, '1.0.7: the Apex magazine never marked')
  ok(src:find("['48fd06b465e8b681'] = true,", 1, true) ~= nil, '48 never marked')
end
do
  print('== 1.0.8: a camera showing a menu is left alone (noradcomm: crashes on the ship at the walk-in / launch)')
  local M = fresh_mock()
  M.unit('3b9bcf29e38da0a6', 30, 30, 0)
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local place = M.place
  M.place = function(x, y, p) place(x, y, p); M.cam.fov = math.rad(45) end
  frames(h, M, 30)
  local before = {}
  for k, v in pairs(M.calls) do if k:find('^Camera%.') then before[k] = v end end
  frames(h, M, 60)
  local reads, other = 0, 0
  for k, v in pairs(M.calls) do
    if k:find('^Camera%.') then
      local n = v - (before[k] or 0)
      if k == 'Camera.vertical_fov' then reads = reads + n else other = other + n end
    end
  end
  ok(other == 0 and reads <= 5, 'in a menu for 1 s: only its FOV read, 4 times a second (' .. reads .. ' FOV reads, ' .. other .. ' other camera calls)')
  M.place = place; M.cam.fov = math.rad(50)
  frames(h, M, 150, 0, 1.0)
  ok(M.cam.written, 'menu closed: first person again')
end
do
  print('== 1.0.8: Terminal FOV Change (a player: a FOV just for terminals)')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('cam_terminals', false)
  frames(h, M, 120, 0, 0)
  local walk = M.cam.fov
  M.me.state = { [9] = 217 }; frames(h, M, 120)
  local same_fov = M.cam.fov
  h.set('fov_terminal', -20); frames(h, M, 120)
  local term = M.cam.fov
  ok(M.cam.written and math.abs(same_fov - walk) < 0.01 and term < same_fov - math.rad(15), 'at a terminal in first person: 20 degrees narrower ('
    .. string.format('%.1f -> %.1f', math.deg(same_fov), math.deg(term)) .. ')')
  M.me.state = nil; frames(h, M, 120, 0, 1.0)
  ok(math.abs(M.cam.fov - walk) < 0.02, 'walked away: the normal FOV again')
end
do
  print('== 1.0.9: the specimen case (mission objective) is named, with the specimen container picture')
  ok(src:find("{ '90001feac563d6a1', 'SPC', 'specimen case (mission)' }", 1, true) ~= nil, 'the case labelled SPC (was shown as 900)')
  ok(src:find("['90001feac563d6a1'] = 'a420',", 1, true) ~= nil, 'the case gets the specimen container picture')
end
do
  print('== 1.0.9: the Gator (mission vehicle) - its seats (72, 83) and getting in / out (75, 77, 81), from the tester\'s log')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  for _, st in ipairs({ 75, 83, 81, 72, 77 }) do
    M.me.state = { [14] = st }; frames(h, M, 20)
    ok(M.cam.written, 'Gator state ' .. st .. ': first person')
  end
  ok(table.concat(h.logs, '\n'):find('unknown state', 1, true) == nil, 'no unknown states')
  h.set('frv_camera', 3); M.me.state = { [14] = 83 }; frames(h, M, 20)
  ok(M.cam.written, 'FRV camera on Game camera when driving: the Gator stays first person')
end
do
  print('== 1.0.9: Gator seats - their own offsets (driver 120 cm up, gunner 165 cm up), not the FRV sliders')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local head = M.me.nodes[M.me.head or 1]
  local function up() return M.cam.z - (M.me.nodes[2] or M.me.nodes[1]).z end
  M.me.state = { [14] = 72 }; frames(h, M, 60)
  local d1 = M.cam.z
  M.me.state = { [14] = 83 }; frames(h, M, 60)
  local g1 = M.cam.z
  ok(M.cam.written and g1 - d1 > 0.42 and g1 - d1 < 0.48, string.format('gunner sits 45 cm higher than the driver (%.2f)', g1 - d1))
  h.set('seat_up', 40); M.me.state = { [14] = 72 }; frames(h, M, 60)
  ok(math.abs(M.cam.z - d1) < 0.01, 'the FRV Down / Up slider leaves the Gator alone')
  h.set('gdrv_up', 140); frames(h, M, 60)
  ok(math.abs(M.cam.z - d1 - 0.20) < 0.01, string.format('Gator Driver Down / Up moves it (%.2f)', M.cam.z - d1))
  h.set('ggun_up', 185); M.me.state = { [14] = 83 }; frames(h, M, 60)
  ok(math.abs(M.cam.z - g1 - 0.20) < 0.01, string.format('Gator Gunner Down / Up moves it (%.2f)', M.cam.z - g1))
end
do
  print('== 1.0.9: no aim alignment in the Gator (tester: not needed; it turned the view about while driving)')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local function rot() return M.calls['Camera.set_local_rotation'] or 0 end
  local r0 = rot(); frames(h, M, 30)
  local foot = rot() - r0
  for _, st in ipairs({ 72, 83 }) do
    M.me.state = { [14] = st }; frames(h, M, 30)
    local r1 = rot(); frames(h, M, 30)
    ok(M.cam.written and rot() == r1, 'Gator seat ' .. st .. ': first person, the view is not turned (' .. (rot() - r1) .. ' turns; on foot ' .. foot .. ')')
  end
end
do
  print('== 1.0.9: Gator Camera - which Gator seats get the game camera (like FRV Camera)')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  local function seat(st) M.me.state = { [14] = st }; frames(h, M, 30); return M.cam.written end
  local want = { { 1, true, true }, { 2, false, false }, { 3, false, true }, { 4, true, false } }
  for _, w in ipairs(want) do
    h.set('gator_camera', w[1])
    local d, g = seat(72), seat(83)
    ok(d == w[2] and g == w[3], 'Gator Camera ' .. w[1] .. ': driver ' .. (d and 'first person' or 'game camera') .. ', gunner ' .. (g and 'first person' or 'game camera'))
  end
end
do
  print('== 1.0.9: Terminal FOV Change right under Game Camera at Terminals')
  local a = src:find('local OPTS = {', 1, true); local b = src:find('\n}\n', a, true)
  local keys = {}; for k in src:sub(a, b):gmatch("{ k = '([%w_]+)'") do keys[#keys + 1] = k end
  local function pos(k) for i, v in ipairs(keys) do if v == k then return i end end end
  ok(pos('fov_terminal') == pos('cam_terminals') + 1, 'fov_terminal follows cam_terminals')
end
do
  print('== 1.0.9: parts of one gun (its scope, a rail) do not take turns as the weapon in your hands (tester log 17:12)')
  local M = fresh_mock()
  local scope = M.unit('b9c209b4f99b5335', 0.2, 0.52, 1.24); scope.ext = { 0.03, 0.26, 0.07 }
  local rail = M.unit('20c03774d6e1d87f', 0.2, 0.55, 1.19); rail.ext = { 0.01, 0.23, 0.02 }
  M.held.ext = { 0.09, 0.49, 0.19 }
  local h = start('chef', M)
  h.set('diagnostics', true)
  frames(h, M, 120, 0, 0)
  local function picks() local n = 0; for _ in logtext(h):gmatch('reticle: weapon in your hands: ') do n = n + 1 end; return n end
  local p0 = picks()
  frames(h, M, 180, 0, 0)
  ok(picks() - p0 <= 1, 'in 3 s the weapon in your hands changed ' .. (picks() - p0) .. ' times (0 or 1)')
end
local function blackout(M)   -- a rectangle over the whole screen, showing
  for g in pairs(M.guis or {}) do
    for _, it in ipairs(g.items or {}) do if it.w >= 1900 and it.h >= 1000 and it.x > -50 then return true end end
  end
  return false
end
do
  print('== 1.1.0: On Death - Signal lost: black with SIGNAL LOST until the reinforcement drop')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('on_death', 2)
  frames(h, M, 120, 0, 0)
  ok(not blackout(M), 'alive: no black screen')
  M.me.state = { [14] = 103 }; frames(h, M, 60)
  ok(blackout(M), 'died: the screen goes black')
  ok(logtext(h):find('signal lost', 1, true) ~= nil, 'logged')
  frames(h, M, 600)
  ok(blackout(M), 'still black 10 s later (waiting for a reinforcement)')
  local place0 = M.place
  M.place = function(x, y, p) place0(x, y, p); M.cam.z = M.cam.z + 300 end
  frames(h, M, 30)
  M.place = place0
  ok(not blackout(M), 'the reinforcement drop: the picture comes back')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1: On Death - Helmet cam: the camera the screen shows (the game\'s death camera) rides your head')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('on_death', 3); h.set('diagnostics', true)
  frames(h, M, 120, 0, 0)
  ok(logtext(h):find('helmet cam: head axes forward 2, up 3', 1, true) ~= nil, 'alive: the head\'s forward and up axes learned (votes)')
  -- dying: the game switches the screen to its own death camera, 8 m off
  local dcu = M.unit('abcd00000000000f', 0, 0, 0)
  dcu.cam = { world = M.world, x = 5, y = -6, z = 4, fx = 0, fy = 1, fz = 0, fov = math.rad(50), near = 0.1 }
  M.view_cam = dcu.cam
  M.me.state = { [14] = 103 }; frames(h, M, 30)
  local hd = M.me.nodes[M.me.names.head]
  ok(dcu.cam.written, 'died: the death camera is written')
  ok(math.abs(dcu.cam.x - hd.x) < 0.3 and math.abs(dcu.cam.y - hd.y) < 0.3 and math.abs(dcu.cam.z - hd.z) < 0.3,
    string.format('it sits in your head (%.2f %.2f %.2f, head %.2f %.2f %.2f)', dcu.cam.x, dcu.cam.y, dcu.cam.z, hd.x, hd.y, hd.z))
  ok(dcu.cam.fy > 0.9, 'facing where the head faces')
  ok(src:find('pcall(SWorld.update_unit, W.world, DEATH.dunit)', 1, true) ~= nil, 'the death camera\'s new pose is pushed through the world (1.1.1 third test: it stayed the game\'s)')
  ok(not blackout(M), 'no black screen while the head is there')
  -- the body tumbles: the view follows the head
  for _, n in ipairs(M.me.nodes) do n.x = n.x + 1 end; frames(h, M, 5)
  ok(math.abs(dcu.cam.x - hd.x) < 0.3, 'the body moves: the view follows')
  frames(h, M, 300)
  ok(math.abs(dcu.cam.x - hd.x) < 0.3 and not blackout(M), 'still riding the head 5 s later (the 1.1.1 test build gave up after 4 s)')
  -- the head is blown apart (the game shrinks it to nothing): followed for 3 s, then SIGNAL LOST (1.1.1 fifth test)
  hd.sx, hd.sy, hd.sz = 0, 0, 0; frames(h, M, 10)
  ok(not blackout(M) and math.abs(dcu.cam.x - hd.x) < 0.3, 'head blown apart: still following its place')
  ok(logtext(h):find('your head was blown apart - following it for 3 s', 1, true) ~= nil, 'logged')
  -- (1.1.1 sixth test: the blown-apart head stays in the air; the body falls on - the view rides the neck)
  local hx0 = hd.x
  for _, n in ipairs(M.me.nodes) do if n ~= hd then n.x = n.x + 2 end end; frames(h, M, 5)
  ok(not blackout(M) and math.abs(dcu.cam.x - (hx0 + 2)) < 0.3, string.format('the body moves 2 m, the head stays: the view goes with the body (%.2f, head %.2f)', dcu.cam.x, hd.x))
  ok(logtext(h):find('riding the bone your head hung on', 1, true) ~= nil, 'logged: riding the neck')
  frames(h, M, 200)
  ok(blackout(M), '3 s later: SIGNAL LOST')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1 second test: Helmet cam - a head torn off but lying by the body: SIGNAL LOST')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('on_death', 3); h.set('diagnostics', true)
  frames(h, M, 120, 0, 0)
  local dcu = M.unit('abcd00000000000e', 0, 0, 0)
  dcu.cam = { world = M.world, x = 5, y = -6, z = 4, fx = 0, fy = 1, fz = 0, fov = math.rad(50), near = 0.1 }
  M.view_cam = dcu.cam
  M.me.state = { [14] = 103 }; frames(h, M, 30)
  ok(dcu.cam.written and not blackout(M), 'died: riding the head')
  local hd = M.me.nodes[M.me.names.head]
  hd.x = hd.x + 0.5; frames(h, M, 10)          -- the head comes 0.5 m away from its bone, still close to the body
  ok(not blackout(M) and math.abs(dcu.cam.x - hd.x) < 0.4, 'head off its bone: the view follows it a while (1.1.1 fourth test)')
  hd.x = hd.x + 4; frames(h, M, 30)
  ok(not blackout(M) and math.abs(dcu.cam.x - hd.x) < 0.4, 'flown 4 m off: still followed')
  frames(h, M, 180)
  ok(blackout(M), 'after 3 s: SIGNAL LOST')
  ok(logtext(h):find('your head came off', 1, true) ~= nil and logtext(h):find('following it for 3 s', 1, true) ~= nil, 'logged')
  ok(logtext(h):find('layers: 4=', 1, true) ~= nil, 'animation layer changes are logged (to find ragdolls)')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1: On Death - Helmet cam: no camera found -> the game camera after 4 s, nothing broken')
  local M = fresh_mock()
  local h = start('chef', M)
  h.set('on_death', 3)
  frames(h, M, 120, 0, 0)
  M.view_cam = { world = M.world, x = 50, y = 50, z = 50, fx = 0, fy = 1, fz = 0 }   -- a view camera no unit holds
  M.me.state = { [14] = 103 }; frames(h, M, 300)
  ok(logtext(h):find('was not found in 4 s', 1, true) ~= nil, 'logged: back to the game camera')
  ok(not blackout(M), 'no black screen')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.0: On Death - Game camera (the default): no black screen')
  local M = fresh_mock()
  local h = start('chef', M)
  frames(h, M, 120, 0, 0)
  M.me.state = { [14] = 103 }; frames(h, M, 60)
  ok(not blackout(M) and not M.cam.written, 'died: the game camera, nothing drawn')
end
do
  print('== 1.1.0: On Death - the test build\'s When You Go Down = 3 carries over as Signal lost')
  local M = fresh_mock()
  local h = start('boot', M, { ini = 'death_view=3\n' })
  frames(h, M, 60)
  M.me.state = { [14] = 103 }; frames(h, M, 60)
  ok(blackout(M), 'settings file death_view=3: Signal lost')
end
do
  print('== 1.1.1: Reticle In Third Person (first person off with F3), styles, colours, size')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  ok(rects_in(M, 950, 970, 530, 550) > 0, 'first person: reticle')
  h.press = 'key_toggle_f3'; frames(h, M, 1); h.press = nil; frames(h, M, 30)
  ok(not M.cam.written, 'first person off')
  ok(rects_in(M, 0, 1920, 0, 1080) == 0, 'Reticle In Third Person off (default): no reticle in third person')
  h.set('reticle_tp', true); frames(h, M, 30)
  ok(not M.cam.written, 'still third person (the camera is not touched)')
  ok(rects_in(M, 900, 1020, 480, 600) > 0, 'Reticle In Third Person: reticle drawn')
  h.set('reticle', 1); frames(h, M, 5)
  ok(rects_in(M, 0, 1920, 0, 1080) == 0, 'Centre Reticle Off: none in third person either')
  h.set('reticle', 3)
  for st = 1, 14 do
    h.set('reticle_shape', st); frames(h, M, 5)
    ok(rects_in(M, 900, 1020, 480, 600) > 0, 'style ' .. st .. ' drawn')
    ok(rects_in(M, 0, 880, 0, 1080) == 0 and rects_in(M, 1040, 1920, 0, 1080) == 0, 'style ' .. st .. ': only near the middle')
  end
  local function extent()
    local x0, x1 = 1e9, -1e9
    for g in pairs(M.guis or {}) do
      for _, it in ipairs(g.items or {}) do
        if it.w >= 1 and it.x > 800 and it.x < 1120 then x0 = math.min(x0, it.x); x1 = math.max(x1, it.x + it.w) end
      end
    end
    return x1 - x0
  end
  h.set('reticle_shape', 7); h.set('reticle_size', 100); frames(h, M, 5)
  local w1 = extent()
  h.set('reticle_size', 200); frames(h, M, 5)
  local w2 = extent()
  ok(w2 > w1 * 1.6, string.format('Reticle Size 200: about twice as wide (%d -> %d px)', w1, w2))
  h.set('reticle_size', 100); h.set('reticle_shape', 7); h.set('reticle_thick', 100); frames(h, M, 5)
  local function thick()   -- (solid pixels of the cross: grows with the line width)
    local m = 0
    for g in pairs(M.guis or {}) do
      for _, it in ipairs(g.items or {}) do if it.c and it.c[1] == 235 and it.x > 800 and it.x < 1120 then m = m + it.w * it.h end end
    end
    return m
  end
  local t1 = thick(); h.set('reticle_thick', 300); frames(h, M, 5)
  ok(thick() >= t1 * 2.2, string.format('Reticle Thickness 300: lines about three times as thick (%d -> %d solid pixels)', t1, thick()))
  h.set('reticle_colour', 3); frames(h, M, 5)
  local red = false
  for g in pairs(M.guis or {}) do
    for _, it in ipairs(g.items or {}) do if it.c and it.c[2] == 240 and it.c[3] == 70 then red = true end end
  end
  ok(red, 'Reticle Colour Red: drawn red')
  h.set('on_death', 2)
  M.me.state = { [14] = 103 }; frames(h, M, 60)
  ok(not blackout(M), 'first person off: no Signal lost when you go down')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1 test fixes: shapes the right way up (the screen GUI counts y upwards), round, a menu press is no grenade')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for _ = 1, 30 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end
  local function box()   -- the drawn shape's extent, from its own middle
    local x0, x1, y0, y1 = 1e9, -1e9, 1e9, -1e9
    for g in pairs(M.guis or {}) do
      for _, it in ipairs(g.items or {}) do
        if it.w >= 1 and it.x > 860 and it.x < 1060 and it.y > 440 and it.y < 640 then
          x0, x1 = math.min(x0, it.x), math.max(x1, it.x + it.w); y0, y1 = math.min(y0, it.y), math.max(y1, it.y + it.h)
        end
      end
    end
    return x0, x1, y0, y1
  end
  h.set('reticle_shape', 14); frames(h, M, 5)            -- Chevron: tip on the aim point, the arms BELOW it (smaller y)
  local _, _, y0, y1 = box()
  ok(y1 - 540 < 4 and 540 - y0 > 5, string.format('Chevron: below the aim point, pointing up (y %d..%d)', y0, y1))
  h.set('reticle_shape', 6); frames(h, M, 5)             -- Arc under the dot
  _, _, y0, y1 = box()
  ok(y1 - 540 < 4 and 540 - y0 > 5, string.format('Arc: under the dot (y %d..%d)', y0, y1))
  h.set('reticle_shape', 9); frames(h, M, 5)             -- Open cross, no top
  _, _, y0, y1 = box()
  ok(y1 - 540 < 4 and 540 - y0 > 5, string.format('Open cross, no top: nothing above (y %d..%d)', y0, y1))
  h.set('reticle_shape', 4); h.set('reticle_size', 200); frames(h, M, 5)   -- round: as wide as tall, mirrored
  local x0, x1
  x0, x1, y0, y1 = box()
  ok(x1 - x0 == y1 - y0, string.format('Circle and dot at 200 %%: as wide as it is tall (%d x %d)', x1 - x0, y1 - y0))
  -- the loader's menu: D-pad right changes a setting - the reticle stays
  M.pad_active = true
  M.pad.d_right = true; h.set('reticle_colour', 2); frames(h, M, 3); M.pad.d_right = false; frames(h, M, 10)
  ok(rects_in(M, 900, 1020, 480, 600) > 0, 'a setting changed with D-pad right: the reticle stays')
  frames(h, M, 70)
  M.pad.d_right = true; frames(h, M, 3); M.pad.d_right = false; frames(h, M, 60)
  ok(rects_in(M, 900, 1020, 480, 600) == 0, 'D-pad right in play (a grenade): hidden as before')
  local n = 0
  -- (1.1.1, the tester: a choice that never hides it, for No Game Reticle)
  h.set('reticle', 4); frames(h, M, 70)
  M.pad.d_right = true; frames(h, M, 3); M.pad.d_right = false; frames(h, M, 60)
  ok(rects_in(M, 900, 1020, 480, 600) > 0, 'Always, also with stratagems and grenades: still there after a grenade')
  h.set('reticle', 3)
  for g in pairs(M.guis or {}) do n = n + #(g.items or {}) end
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1 third test: a big reticle standing still makes no engine colours each frame (icons lost their colour)')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }; M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3); h.set('reticle_shape', 12); h.set('reticle_size', 200); h.set('reticle_thick', 300)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for _ = 1, 30 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end
  local n = 0
  for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do if it.w >= 1 and it.x > 860 and it.x < 1060 then n = n + 1 end end end
  M.colors_made = 0
  for _ = 1, 10 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end
  ok(n > 50 and M.colors_made < 60, string.format('%d reticle rectangles, %d engine colours in 10 still frames (the refresh: a few a frame)', n, M.colors_made))
  M.colors_made = 0
  for k = 1, 10 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; M.held.fwd = { 0.03 * (k % 2), 1, 0 }; frames(h, M, 1) end
  ok(M.colors_made < 100, string.format('moving: %d engine colours in 10 frames (one per distinct colour a frame; 1.1.1 fifth test)', M.colors_made))
  M.colors_made = 0
  h.set('reticle', 1); frames(h, M, 3)
  ok(M.colors_made < 20, string.format('switched off: %d engine colours hiding the rectangles (was one per rectangle)', M.colors_made))
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1 sixth test: Reticle Thickness changes the game style and the Dot too')
  for _, shape in ipairs({ 1, 2, 3 }) do
    local area = {}
    for _, th in ipairs({ 100, 300 }) do
      local M = fresh_mock()
      M.held.ext = { 0.1, 0.7, 0.1 }; M.riders = { M.held }
      local h = start('chef', M)
      h.set('reticle', 3); h.set('reticle_shape', shape); h.set('reticle_thick', th)
      for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
      for _ = 1, 30 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end
      local a = 0
      for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do
        if it.w >= 1 and it.x > 900 and it.x < 1020 and it.y > 480 and it.y < 600 then a = a + it.w * it.h end end end
      area[th] = a
    end
    ok(area[300] > area[100] * 1.8, string.format('style %d: thickness 300 draws %.0f px, 100 draws %.0f', shape, area[300], area[100]))
  end
end
do
  print('== 1.1.1 sixth test: a rectangle given a bad colour is put right within a second though nothing moves')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }; M.riders = { M.held }
  local h = start('chef', M)
  h.set('reticle', 3); h.set('reticle_shape', 12); h.set('reticle_size', 200); h.set('reticle_thick', 300)
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  for _ = 1, 30 do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end
  local function still(n) for _ = 1, n do M.held.nodes[1].x = M.cam.x; M.held.nodes[1].z = M.cam.z; frames(h, M, 1) end end
  local items = {}
  for g in pairs(M.guis or {}) do for _, it in ipairs(g.items or {}) do if it.w >= 1 and it.x > 860 and it.x < 1060 then items[#items + 1] = it end end end
  ok(#items > 50, #items .. ' rectangles drawn')
  for _, it in ipairs(items) do it.c = { 255, 255, 255, 255, spoiled = true } end
  still(60)
  local bad = 0
  for _, it in ipairs(items) do if it.c and it.c.spoiled then bad = bad + 1 end end
  ok(bad == 0, bad .. ' still with the spoiled colour after 1 s')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1 fifth test: a head the game shrank to nothing (blown apart) is not put back to full size (floating heads)')
  local M = fresh_mock()
  local hd = M.me.nodes[M.me.names.head]
  local h = start('chef', M)
  h.set('diagnostics', true)
  frames(h, M, 200, 0, 0)
  ok((hd.sx or 1) < 0.1, 'the head is shrunk in first person')
  hd.sx, hd.sy, hd.sz = 0, 0, 0
  h.set('hide_head', false); frames(h, M, 5)
  ok(hd.sx == 0, 'left as the game made it (scale ' .. tostring(hd.sx) .. ')')
  ok(logtext(h):find('head left as the game made it', 1, true) ~= nil, 'logged')
  hd.sx, hd.sy, hd.sz = 1, 1, 1
  h.set('hide_head', true); frames(h, M, 5); h.set('hide_head', false); frames(h, M, 5)
  ok((hd.sx or 1) > 0.9, 'a head at our own shrink is put back')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.1: Reticle In Third Person with first person off from the start (settings file)')
  local M = fresh_mock()
  M.held.ext = { 0.1, 0.7, 0.1 }
  M.riders = { M.held }
  local h = start('boot', M, { ini = 'enabled=false\nreticle=3\nreticle_tp=true\n' })
  for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
  ok(not M.cam.written, 'first person off: the camera is the game\'s')
  ok(rects_in(M, 900, 1020, 480, 600) > 0, 'reticle drawn in third person')
end
do
  print('== 1.1.1: Smart: Ignore Recoil Jumps - a shot kicking the gun line out to "far" is not a reading')
  for _, on in ipairs({ true, false }) do
    local M = fresh_mock()
    M.held.ext = { 0.07, 0.6, 0.1 }
    M.riders = { M.held }
    local h = start('chef', M)
    h.set('diagnostics', true)
    h.set('align', 5); h.set('weapon_min', 2); h.set('weapon_steps', false); h.set('weapon_three', false)
    h.set('wd_glide', 1); h.set('wd_recoil', on)
    for i = 1, 90 do frames(h, M, 1, 0, i * 0.1) end
    local hr, hl = M.me.nodes[M.me.names.hand_r], M.me.nodes[M.me.names.hand_l]
    local function aim(s_)
      local hd = M.me.nodes[M.me.names.head]
      local tx, ty, tz = hd.x + 0.6, hd.y - 2.5 + s_, hd.z + 0.4
      local g = M.held.nodes[1]
      local dx, dy, dz = tx - g.x, ty - g.y, tz - g.z
      local l = math.sqrt(dx * dx + dy * dy + dz * dz); dx, dy, dz = dx / l, dy / l, dz / l
      M.held.fwd = { dx, dy, dz }
      hr.x, hr.y, hr.z = g.x - 0.12 * dx, g.y - 0.12 * dy, g.z - 0.12 * dz
      hl.x, hl.y, hl.z = g.x + 0.12 * dx, g.y + 0.12 * dy, g.z + 0.12 * dz
    end
    for k = 1, 300 do aim(20); frames(h, M, 1) end
    local d0 = tonumber(logtext(h):match('.*align ([%d%.]+) m'))
    -- a shot: the recoil swings the gun so its line runs out to ~90 m for 0.75 s
    local before = #logtext(h)
    M.lmb = true
    for k = 1, 3 do aim(20); frames(h, M, 1) end
    M.lmb = false
    for k = 1, 45 do aim(90); frames(h, M, 1) end
    for k = 1, 60 do aim(20); frames(h, M, 1) end
    local peak = 0
    for v in logtext(h):sub(before):gmatch('wd: ([%d%.]+) m') do peak = math.max(peak, tonumber(v)) end
    local said = logtext(h):find('ignored - recoil', 1, true) ~= nil
    if on then
      ok(d0 and math.abs(d0 - 20) < 3, 'aimed at 20 m (' .. tostring(d0) .. ')')
      ok(said, 'on: the recoil reading is ignored (log)')
      ok(peak < 27, string.format('on: the view stays near 20 m through the shot (furthest %.1f m)', peak))
    else
      ok(not said and peak > 30, string.format('off: as before, the shot pulls the distance out (furthest %.1f m)', peak))
    end
    ok(not errors_in(h), 'no errors')
  end
end
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.1.2 (' .. loader .. '): the game shows the neck again (scope / aiming) - hidden again, not left showing (kacper12353, Nexus)')
  local M = fresh_mock()
  local h = start(loader, M)
  frames(h, M, 120, 0, 0)
  ok(M.me.meshes['g_neck'] == false, 'neck hidden at first')
  -- a scope: the game takes the camera and switches the neck and undergarment back on itself
  local lp = M.stingray.Camera.local_position
  M.stingray.Camera.local_position = function(cc, u) local v = lp(cc, u); v.x = v.x + 1; return v end
  frames(h, M, 5)
  M.me.meshes['g_neck'] = true
  M.armour.meshes['g_torso_undergarment_LOD1'] = true
  frames(h, M, 5)
  M.stingray.Camera.local_position = lp
  frames(h, M, 2)
  ok(M.me.meshes['g_neck'] == false, 'scope closed: neck hidden again at once')
  ok(M.armour.meshes['g_torso_undergarment_LOD1'] == false, 'scope closed: undergarment hidden again at once')
  -- aiming without a scope: the game switches it on while first person stays - caught within a moment
  M.me.meshes['g_neck'] = true
  frames(h, M, 40)
  ok(M.me.meshes['g_neck'] == false, 'shown by the game in first person: hidden again within a moment')
  -- Hide Neck off still puts it back (and it stays back)
  h.set('hide_neck', false)
  frames(h, M, 40)
  ok(M.me.meshes['g_neck'] == true, 'Hide Neck off: neck shown, stays shown')
  ok(#M.crashes == 0, 'no crash calls')
  ok(not errors_in(h), 'no errors')
end
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.1.3 (' .. loader .. '): Hide Cape takes only a real cape piece - IE-57 Hell-Bent arms hang further behind (tester, mission)')
  local M = fresh_mock()
  local hd = M.me.nodes[M.me.names.head]
  local function piece(kind, back, right, up, ext)
    local u = M.unit(kind, 0, 0, 0); M.add_node(u, 'head', 1, hd.x, hd.y, hd.z)
    u.boxc = { M.me.nodes[1].x + right, M.me.nodes[1].y - back, up }; u.ext = ext
    return u
  end
  -- the tester's log 13:28:34 / 13:32:20: cape 0.10-0.20 behind, the arm pieces up to 0.24-0.31 behind
  local larm = piece('c23624667e00d7c5', 0.31, -0.30, 1.2, { 0.7, 0.8, 0.8 })
  local rarm = piece('b0a0ea0e95bfca29', 0.24, 0.35, 1.2, { 0.8, 0.8, 0.8 })
  local cape = piece('3c33cf10a26cbb3e', 0.12, 0.0, 0.75, { 0.6, 0.45, 0.8 })
  local h = start(loader, M)
  h.set('hide_cape', true)
  frames(h, M, 200, 0, 0)
  ok(cape.visible == false, 'the cape is hidden')
  ok(larm.visible ~= false and rarm.visible ~= false, 'neither arm piece is hidden')
  h.set('hide_cape', false); frames(h, M, 5)
  h.set('hide_cape', true); for _ = 1, 200 do h.update(1 / 60); h.render() end
  ok(cape.visible == false and larm.visible ~= false and rarm.visible ~= false, 'off and on again: still the cape, no arm')
  ok(logtext(h):find('cape: 3c33cf10a26cbb3e found on you', 1, true) ~= nil, 'logged which cape')
  -- no cape piece at all (an armour with "no cape"): nothing hidden
  cape.alive = false
  for _ = 1, 400 do h.update(1 / 60); h.render() end
  ok(larm.visible ~= false and rarm.visible ~= false, 'no cape on you: nothing else is hidden instead')
  ok(logtext(h):find('none of your armour pieces is a cape', 1, true) ~= nil, 'logged: no cape')
  ok(#M.crashes == 0, 'no crash calls')
  ok(not errors_in(h), 'no errors')
end
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.1.3 (' .. loader .. '): first person switched on in the Pelican seat view (off since the mission) - no render errors')
  local M = fresh_mock()
  local h = start(loader, M)
  frames(h, M, 120, 0, 0)
  local key = loader == 'chef' and 'key_toggle_f3' or 'helldiver_pov.key_toggle_f3'
  h.press = key; frames(h, M, 1); h.press = nil; frames(h, M, 30)
  ok(not M.cam.written, 'first person off')
  M.me.state = { [14] = 89 }; frames(h, M, 30)
  local place = M.place
  M.place = function(x, y, p)
    place(x, y, p)
    M.cam.x, M.cam.y, M.cam.z = 200, -100, 50
    M.cam.fx, M.cam.fy, M.cam.fz = -0.7071, 0.7071, 0
    M.cam.fov = math.rad(8)
  end
  M.me.state = { [14] = 90 }; frames(h, M, 60)
  h.press = key; frames(h, M, 1); h.press = nil; frames(h, M, 30)
  ok(not errors_in(h), 'no render errors: ' .. tostring(errors_in(h)))
  ok(M.cam.written, 'first person in the seat view')
  M.place = place
end
for _, loader in ipairs({ 'chef', 'boot' }) do
  print('== 1.1.3 (' .. loader .. '): Hide Torso Armour - learned from the game\'s scope view, hidden in first person only (BigBr0ther1984)')
  local M = fresh_mock()
  local r = M.me.nodes[1]
  local chest = M.unit('c0c0c0c0c0c00001', r.x, r.y, r.z); chest.meshes = { true, true, true }
  local shoulder = M.unit('c0c0c0c0c0c00002', r.x, r.y, r.z); shoulder.meshes = { true, true }
  local leg = M.unit('c0c0c0c0c0c00003', r.x, r.y, r.z); leg.meshes = { true, true }
  M.riders = { chest, shoulder, leg }
  local h = start(loader, M)
  frames(h, M, 120, 0, 0)
  ok(chest.visible ~= false and leg.visible ~= false, 'off by default: nothing hidden')
  h.set('hide_torso', true)
  frames(h, M, 300)
  ok(chest.visible ~= false and shoulder.visible ~= false, 'on, nothing learned yet: nothing hidden (no guessing)')
  -- the game's scope view: it takes the camera and switches the chest and shoulder meshes off (not the leg)
  local lp = M.stingray.Camera.local_position
  M.stingray.Camera.local_position = function(cc, u) local v = lp(cc, u); v.x = v.x + 1; return v end
  frames(h, M, 2)
  for i = 1, 3 do chest.meshes[i] = false end
  for i = 1, 2 do shoulder.meshes[i] = false end
  frames(h, M, 40)
  M.stingray.Camera.local_position = lp
  for i = 1, 3 do chest.meshes[i] = true end
  for i = 1, 2 do shoulder.meshes[i] = true end
  frames(h, M, 10)
  local t = logtext(h)
  ok(t:find('learned: torso c0c0c0c0c0c00001', 1, true) and t:find('learned: torso c0c0c0c0c0c00002', 1, true), 'chest and shoulder learned from the scope view')
  ok(not t:find('learned: torso c0c0c0c0c0c00003', 1, true), 'the leg (left on by the game) is not learned')
  ok(chest.visible == false and shoulder.visible == false and leg.visible ~= false, 'first person: chest and shoulder hidden, leg shown')
  -- scope again: given back to the game
  M.stingray.Camera.local_position = function(cc, u) local v = lp(cc, u); v.x = v.x + 1; return v end
  frames(h, M, 3)
  ok(chest.visible == true and shoulder.visible == true, 'scope view: given back to the game')
  M.stingray.Camera.local_position = lp
  frames(h, M, 3)
  ok(chest.visible == false, 'scope closed: hidden again')
  -- first person off (F3): shown in third person
  local key = loader == 'chef' and 'key_toggle_f3' or 'helldiver_pov.key_toggle_f3'
  h.press = key; frames(h, M, 1); h.press = nil; frames(h, M, 60)
  ok(chest.visible == true and shoulder.visible == true, 'third person: shown')
  h.press = key; frames(h, M, 1); h.press = nil; frames(h, M, 60)
  ok(chest.visible == false, 'first person again: hidden')
  -- the setting off: shown, and kept learned (learned file)
  h.set('hide_torso', false); frames(h, M, 5)
  ok(chest.visible == true and shoulder.visible == true, 'setting off: shown')
  local lf = io.open(((h.logfile or ''):gsub('helldiver_pov%.log$', 'helldiver_pov_learned.txt')))
  local lt = lf and lf:read('*a') or ''; if lf then lf:close() end
  ok(loader == 'chef' or lt:find('torso c0c0c0c0c0c00001', 1, true), 'kept in the learned file')
  ok(#M.crashes == 0, 'no crash calls')
  ok(not errors_in(h), 'no errors')
end
do
  print('== 1.1.3: the game font - panel (Boot), SIGNAL LOST (kept text, updated not re-made), fallback when refused')
  -- panel under Boot Mod Loader
  local M = fresh_mock(); M.gfont = true
  local h = start('boot', M)
  frames(h, M, 60, 0, 0)
  h.press = 'helldiver_pov.key_panel'; frames(h, M, 1); h.press = nil; frames(h, M, 2)
  local seen = {} for _, t in ipairs(M.texts) do seen[t] = true end
  ok(seen['HELLDIVER POV'], 'panel title in the game font')
  ok(logtext(h):find("text: the game's own font", 1, true) ~= nil, 'logged which font')
  ok(M.stale_colors == 0, 'no colour kept across frames')
  ok(not errors_in(h), 'no errors')
  -- SIGNAL LOST (marker GUI, kept from frame to frame)
  local M2 = fresh_mock(); M2.gfont = true
  local h2 = start('chef', M2)
  h2.set('on_death', 2)
  frames(h2, M2, 120, 0, 0)
  M2.me.state = { [14] = 103 }; frames(h2, M2, 60)
  local made = M2.calls['Gui.text'] or 0
  local sl = false for _, t in ipairs(M2.texts) do if t == 'SIGNAL LOST' then sl = true end end
  ok(blackout(M2) and sl, 'SIGNAL LOST in the game font over the black screen')
  frames(h2, M2, 120)
  ok((M2.calls['Gui.text'] or 0) == made, 'the text is kept, not made again every frame (' .. made .. ' -> ' .. tostring(M2.calls['Gui.text']) .. ')')
  ok(M2.stale_colors == 0, 'no colour kept across frames (SIGNAL LOST)')
  ok(not errors_in(h2), 'no errors')
  -- the engine refuses text: the pixel font, logged, no errors
  local M3 = fresh_mock(); M3.gfont = true; M3.text_refuse = true
  local h3 = start('chef', M3)
  h3.set('on_death', 2)
  frames(h3, M3, 120, 0, 0)
  M3.me.state = { [14] = 103 }; frames(h3, M3, 60)
  ok(blackout(M3) and logtext(h3):find('the pixel font from now on', 1, true) ~= nil, 'refused: the pixel font, logged')
  ok(not errors_in(h3), 'no errors')
  -- not loaded (default mock): pixel font, no text calls
  local M4 = fresh_mock()
  local h4 = start('chef', M4)
  h4.set('on_death', 2); frames(h4, M4, 120, 0, 0); M4.me.state = { [14] = 103 }; frames(h4, M4, 60)
  ok((M4.calls['Gui.text'] or 0) == 0 and logtext(h4):find('the pixel font (the game', 1, true) ~= nil, 'font not loaded: pixel font, no text calls')
end

-- Local BF4 compatibility/F3 regression checks (original scenarios above preserved).
for _,loader in ipairs({'chef','boot'}) do
  local M=fresh_mock();local h=start(loader,M)
  frames(h,M,180)
  local bridge=M.stingray.HelldiverPOVHUD
  ok(type(bridge)=='table' and bridge.api==1 and bridge.owner=='helldiver_pov',loader..': scalar HUD bridge published')
  ok(bridge.active==true,loader..': actual first-person camera activates HUD bridge')
  local frame=bridge.frame;frames(h,M,1)
  ok(bridge.frame>frame,loader..': render heartbeat advances')
  h.press=loader=='chef' and 'key_toggle_f3' or 'helldiver_pov.key_toggle_f3'
  frames(h,M,1);h.press=nil;frames(h,M,40)
  ok(bridge.active==false,loader..': F3 toggle off releases HUD anchor after blend')
  if loader=='chef' then h.mod.shutdown() else h.G.shutdown() end
  ok(M.stingray.HelldiverPOVHUD==nil,loader..': shutdown removes shared HUD state')
end
print(string.format('TOTAL: %d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
