-- A small fake of the engine functions Helldiver POV calls, for running it outside the game.
-- It "crashes" (error with CRASH) on the things that crash the real game: a position asked of a runtime-built unit,
-- or any call on a unit from a world that is gone.
local M = { calls = {}, crashes = {}, log = {} }
local function count(name) M.calls[name] = (M.calls[name] or 0) + 1 end
local function crash(why) M.crashes[#M.crashes + 1] = why; error('CRASH: ' .. why, 0) end

-- vectors are tables {x,y,z}
local V = setmetatable({}, { __call = function(_, x, y, z) return { x = x, y = y, z = z, v3 = true } end })
function V.to_elements(v) return v.x, v.y, v.z end
function V.x(v) return v.x end
function V.y(v) return v.y end
function V.z(v) return v.z end
local V2 = setmetatable({}, { __call = function(_, x, y) return { x = x, y = y } end })
local function sub(a, b) return a.x - b.x, a.y - b.y, a.z - b.z end
local function norm(x, y, z) local l = math.sqrt(x * x + y * y + z * z); return x / l, y / l, z / l end

-- a pose: position + forward
local Mat = {}
function Mat.translation(p) return V(p.px, p.py, p.pz) end
function Mat.forward(p) return V(p.fx, p.fy, p.fz) end
function Mat.scale(p) return V(p.s or 1, p.s or 1, p.s or 1) end
local Q = {}
function Q.look(d, up) return { fx = d.x, fy = d.y, fz = d.z, q = true } end
function Q.forward(q) return V(q.fx, q.fy, q.fz) end
function Q.right(q) return V(q.fy, -q.fx, 0) end
function Q.up(q) return V(0, 0, 1) end

M.world_id = 1
local function new_world() return { id = M.world_id, units = {}, alive = true } end
M.world = new_world()
local function check(u, what)
  count(what)
  if type(u) ~= 'table' or not u.unit then error('bad unit to ' .. what) end
  if u.world ~= M.world then crash(what .. ' on a unit of an old world') end
end
local function unit(kind, x, y, z)
  local u = { unit = true, kind = kind, world = M.world, alive = true, nodes = { [1] = { x = x, y = y, z = z, sx = 1, sy = 1, sz = 1, parent = 0 } },
              names = { root = 1 }, meshes = {}, visible = true, fwd = { 0, 1 } }
  M.world.units[#M.world.units + 1] = u
  return u
end
M.unit = unit
local function add_node(u, name, parent, x, y, z)
  local i = #u.nodes + 1
  u.nodes[i] = { x = x, y = y, z = z, sx = 1, sy = 1, sz = 1, parent = parent, lx = x, ly = y, lz = z }
  if name then u.names[name] = i end
  return i
end
M.add_node = add_node

local Unit = {}
function Unit.alive(u) check(u, 'Unit.alive'); return u.alive end
function Unit.debug_name(u) check(u, 'Unit.debug_name'); return '#ID[' .. u.kind .. ']' end
function Unit.resource_name(u) check(u, 'Unit.resource_name'); return '#ID[' .. u.kind .. ']' end
function Unit.has_animation_state_machine(u) check(u, 'Unit.has_animation_state_machine'); return u.sm ~= false end
function Unit.has_node(u, n) check(u, 'Unit.has_node'); return u.names[n] ~= nil end
function Unit.node(u, n) check(u, 'Unit.node'); return u.names[n] end
local function pos_ask(u, what)
  check(u, what)
  u.asked = (u.asked or 0) + 1
  if u.kind == '46cab355bd8d4d37' then crash(what .. ' on a runtime-built unit') end
end
function Unit.world_position(u, i) pos_ask(u, 'Unit.world_position'); local n = u.nodes[i]; return V(n.x, n.y, n.z) end
function Unit.world_pose(u, i) pos_ask(u, 'Unit.world_pose'); local n = u.nodes[i]; return { px = n.x, py = n.y, pz = n.z, s = (u.wscale or 1) * n.sx } end
function Unit.world_rotation(u, i) pos_ask(u, 'Unit.world_rotation'); local f = (u.nodes[i] and u.nodes[i].fwd) or u.fwd; return { fx = f[1], fy = f[2], fz = f[3] or 0 } end
function Unit.local_scale(u, i) pos_ask(u, 'Unit.local_scale'); local n = u.nodes[i]; return V(n.sx, n.sy, n.sz) end
function Unit.set_local_scale(u, i, s) pos_ask(u, 'Unit.set_local_scale'); local n = u.nodes[i]; n.sx, n.sy, n.sz = s.x, s.y, s.z end
function Unit.local_position(u, i) pos_ask(u, 'Unit.local_position'); local n = u.nodes[i]; return V(n.lx or 0, n.ly or 0, n.lz or 0) end
function Unit.set_local_position(u, i, p) pos_ask(u, 'Unit.set_local_position'); local n = u.nodes[i]; n.lx, n.ly, n.lz = p.x, p.y, p.z end
function Unit.num_scene_graph_items(u) check(u, 'Unit.num_scene_graph_items'); return #u.nodes end
function Unit.scene_graph_parent(u, i) check(u, 'Unit.scene_graph_parent'); return u.nodes[i].parent end
function Unit.num_cameras(u) check(u, 'Unit.num_cameras'); return u.cams and #u.cams or (u.cam and 1 or 0) end
function Unit.camera(u, i) check(u, 'Unit.camera'); if u.cams then return u.cams[i] end return u.cam end
function Unit.has_mesh(u, n) check(u, 'Unit.has_mesh'); return u.meshes[n] ~= nil end
function Unit.mesh(u, n) pos_ask(u, 'Unit.mesh'); return { owner = u, name = n } end
function Unit.set_mesh_visibility(u, n, vis, group) pos_ask(u, 'Unit.set_mesh_visibility'); u.meshes[n] = vis end
function Unit.set_unit_visibility(u, vis) check(u, 'Unit.set_unit_visibility'); u.visible = vis; u.vis_calls = (u.vis_calls or 0) + 1
  for i = 1, #u.meshes do u.meshes[i] = vis end end      -- (like the game: a whole unit switched reads so per mesh too)
-- (1.1.3) meshes by index (only ever read by the mod, never set): u.meshes[1..n]
function Unit.num_meshes(u) check(u, 'Unit.num_meshes'); return #u.meshes end
function Unit.box(u) check(u, 'Unit.box'); u.asked = (u.asked or 0) + 1; u.boxed = (u.boxed or 0) + 1; if not u.alive then crash('Unit.box on a destroyed unit') end; local n = u.nodes[1]; local c = u.boxc or { n.x, n.y, n.z }
  local e = u.ext or { 0.3, 0.3, 0.3 }
  return { px = c[1], py = c[2], pz = c[3] }, V(e[1], e[2], e[3]) end
function Unit.animation_get_state(u)
  check(u, 'Unit.animation_get_state')
  local s = u.state or {}
  local out = {}
  for i = 1, 31 do out[i] = s[i] or (i == 14 and 36 or 1) end
  return unpack(out)
end
local Mesh = { visibility = function(m) return m.owner.meshes[m.name] end }

local Camera = {}
local function cam_check(c, what) count(what); if c.world ~= M.world then crash(what .. ' on a camera of an old world') end end
function Camera.world_position(c) cam_check(c, 'Camera.world_position'); return V(c.x, c.y, c.z) end
function Camera.local_position(c, u) cam_check(c, 'Camera.local_position'); return V(c.x, c.y, c.z) end
function Camera.world_pose(c) cam_check(c, 'Camera.world_pose'); return { px = c.x, py = c.y, pz = c.z, fx = c.fx, fy = c.fy, fz = c.fz } end
function Camera.set_local_position(c, u, p) cam_check(c, 'Camera.set_local_position'); c.x, c.y, c.z = p.x, p.y, p.z; c.written = true end
function Camera.set_local_rotation(c, u, q) cam_check(c, 'Camera.set_local_rotation'); c.fx, c.fy, c.fz = q.fx, q.fy, q.fz; c.rot_written = true end
function Camera.vertical_fov(c) cam_check(c, 'Camera.vertical_fov'); return c.fov end
function Camera.set_vertical_fov(c, f) cam_check(c, 'Camera.set_vertical_fov'); c.fov = f end
function Camera.near_range(c) cam_check(c, 'Camera.near_range'); return c.near end
function Camera.set_near_range(c, n) cam_check(c, 'Camera.set_near_range'); c.near = n end

local World = {}
function World.units(w) count('World.units'); if w ~= M.world then crash('World.units on an old world') end
  local out = {}; for _, u in ipairs(w.units) do out[#out + 1] = u end; return out end
function World.units_by_resource(w, r)
  count('World.units_by_resource')
  local out = {}
  for _, u in ipairs(w.units) do if u.kind == '4d1c334d294dfa97' then out[#out + 1] = u end end
  return out
end
function World.debug_camera_pose(w) local c = M.view_cam or M.cam; return { px = c.x, py = c.y, pz = c.z, fx = c.fx, fy = c.fy, fz = c.fz } end
function World.update_unit(w, u) count('World.update_unit') end
function World.create_screen_gui(w, ...) count('World.create_screen_gui'); M.gui_world = w; return { gui = true, rects = 0 } end
function World.num_units(w) return #w.units end
function World.destroy_gui(w, g) count('World.destroy_gui') end
local Gui = {}
function Gui.resolution() return 1920, 1080 end
-- (1.0.4: as in the game under Chef Shared Loader 1.5.1, a Color is a slot for the frame it was made in - one kept to a
-- later frame draws as whatever the slot holds then. Using one is counted.)
M.frameno = 0
M.stale_colors = 0
local function color_check(c) if type(c) == 'table' and c.frameno and c.frameno ~= M.frameno then M.stale_colors = M.stale_colors + 1 end end
function Gui.rect(g, p, s, c) color_check(c); count('Gui.rect'); g.rects = g.rects + 1; g.items = g.items or {}; local id = #g.items + 1; g.items[id] = { x = p.x, y = p.y, z = p.z, w = s.x, h = s.y, c = c }; M.guis = M.guis or {}; M.guis[g] = true; return id end
function Gui.update_rect(g, id, p, s, c) color_check(c); count('Gui.update_rect'); local it = g.items and g.items[id]; if it then it.x, it.y, it.z, it.w, it.h, it.c = p.x, p.y, p.z, s.x, s.y, c end end
-- (1.1.3) engine text in the game font: only when a test says the font is loaded (M.gfont); M.text_refuse makes it throw
M.texts = {}
function Gui.text(g, str, font, size, mat, p, c)
  color_check(c); count('Gui.text')
  if M.text_refuse then error('text refused') end
  assert(type(str) == 'string' and font == 'content/fonts/fs_sinclair_medium_runtime' and mat == 'content/fonts/runtime_font', 'bad text call')
  assert(type(size) == 'number' and size > 0 and type(p) == 'table', 'bad text size / place')
  g.texts = g.texts or {}; local id = #g.texts + 1; g.texts[id] = { s = str, x = p.x, y = p.y, z = p.z, size = size, c = c }
  M.texts[#M.texts + 1] = str
  return id
end
function Gui.update_text(g, id, str, font, size, mat, p, c)
  color_check(c); count('Gui.update_text')
  assert(g.texts and g.texts[id], 'update of an unknown text')
  local t = g.texts[id]; t.s, t.x, t.y, t.z, t.size, t.c = str, p.x, p.y, p.z, size, c
end
function Gui.text_extents(g, str, font, size)
  count('Gui.text_extents')
  return V(0, 0, 0), V(#str * size * 0.5, size, 0), V(#str * size * 0.5, 0, 0)
end

M.keys = {}
local KEYNAMES = { 'f6', 'f7', 'f10', 'up', 'down', 'left', 'right', 'enter', 'e', 'f8', 'g', 'left ctrl', 'r' }
local Keyboard = {}
function Keyboard.button_index(n) for i, k in ipairs(KEYNAMES) do if k == n then return i end end return nil end
function Keyboard.button(i) return M.keys[KEYNAMES[i]] and 1 or 0 end
function Keyboard.pressed(i) return false end
M.rmb = false
M.mouse_dx, M.mouse_dy = 0, 0
local Mouse = { button_index = function(n) return n == 'right' and 2 or (n == 'left' and 1 or nil) end,
                button = function(i) return ((i == 2 and M.rmb) or (i == 1 and M.lmb)) and 1 or 0 end,
                axis_index = function(n) return n == 'mouse' and 0 or nil end,
                axis = function(i) return V(M.mouse_dx, M.mouse_dy, 0) end }
local App = {}
function App.main_world() return M.world end
M.ui_world = { id = 'ui', units = {} }
function App.worlds() local t = { M.world, M.ui_world }; for _, w in ipairs(M.more_worlds or {}) do t[#t + 1] = w end; return t end

-- a controller with Xbox-style engine names
M.pad = {}
local PADNAMES = { 'a', 'b', 'x', 'y', 'back', 'start', 'left_thumb', 'right_thumb', 'd_up', 'd_down', 'd_left', 'd_right', 'left_trigger', 'left_shoulder', 'right_shoulder', 'right_trigger' }
local Pad1 = { active = function() return M.pad_active == true end,
  button_index = function(n) for i, k in ipairs(PADNAMES) do if k == n then return i - 1 end end return nil end,
  button = function(i) return M.pad[PADNAMES[i + 1]] and 1 or 0 end,
  num_buttons = function() return #PADNAMES end,
  button_name = function(i) return PADNAMES[i + 1] end,
  num_axes = function() return 2 end,
  axis_name = function(i) return i == 0 and 'left' or 'right' end,
  axis_index = function(n) return n == 'left' and 0 or (n == 'right' and 1 or nil) end,
  axis = function(i) local st = M.sticks[i] or { 0, 0 }; return V(st[1], st[2], 0) end }
M.sticks = {}
M.stingray_pad = Pad1
-- (0.5.41) the line against an axis-aligned box (the mock's boxes are never turned): distance along the line, or nil
local Math = {}
function Math.ray_box_intersection(o, d, pose, ext)
  count('Math.ray_box_intersection')
  local c, e = { pose.px, pose.py, pose.pz }, { ext.x, ext.y, ext.z }
  local oo, dd = { o.x, o.y, o.z }, { d.x, d.y, d.z }
  local t0, t1 = -1e9, 1e9
  for i = 1, 3 do
    local lo, hi = c[i] - e[i], c[i] + e[i]
    if math.abs(dd[i]) < 1e-9 then
      if oo[i] < lo or oo[i] > hi then return -1 end
    else
      local a, b = (lo - oo[i]) / dd[i], (hi - oo[i]) / dd[i]
      if a > b then a, b = b, a end
      t0, t1 = math.max(t0, a), math.min(t1, b)
    end
  end
  if t0 > t1 or t1 < 0 then return -1 end
  return math.max(0, t0)
end
App.can_get = function(kind, path)
  if M.gfont and ((kind == 'runtime_font' and path == 'content/fonts/fs_sinclair_medium_runtime') or (kind == 'material' and path == 'content/fonts/runtime_font')) then return true end
  return false
end
App.time_since_launch = function() return os.clock() end
M.stingray = { Math = Math, Pad1 = Pad1, Vector3 = V, Vector2 = V2, Matrix4x4 = Mat, Quaternion = Q, Unit = Unit, World = World, Camera = Camera,
               Application = App, Keyboard = Keyboard, Mouse = Mouse, Gui = Gui, Mesh = Mesh,
               Color = function(a, r, g, b) M.colors_made = (M.colors_made or 0) + 1; return { a, r, g, b, frameno = M.frameno } end }

-- the scene: your Helldiver (with armour, backpack, a stowed support weapon), a teammate, a runtime-built unit,
-- the game camera behind your shoulder
function M.build_scene()
  local me = unit('4d1c334d294dfa97', 0, 0, 0)
  local spine = add_node(me, 'spine', 1, 0, 0, 1.2)
  local head = add_node(me, 'head', spine, 0, 0, 1.65)
  add_node(me, 'head_light', head, 0, 0.25, 1.75)       -- a bone hanging off the head, away from it
  add_node(me, 'jaw', head, 0, 0.05, 1.6)                -- one close to it
  add_node(me, 'hand_r', spine, 0.2, 0.5, 1.2)           -- your right hand, on the weapon in your hands
  add_node(me, 'hand_l', spine, 0.2, 0.75, 1.2)          -- your left hand, further along it
  me.meshes['g_neck'] = true
  local armour = unit('aaaa000000000001', 0, 0, 0)
  add_node(armour, 'head', 1, 0, 0, 1.65)
  armour.meshes['g_torso_undergarment_LOD1'] = true
  for _, b in ipairs({ 'l_upperarm', 'r_upperarm', 'l_thigh', 'r_thigh', 'spine1' }) do add_node(armour, b, 1, 0, 0, 1) end
  me.meshes['g_body'] = true
  local pouch = unit('aaaa000000000009', 0.25, 0.05, 0.95); pouch.ext = { 0.05, 0.08, 0.04 }
  M.pouch = pouch
  local rockets = unit('aaaa00000000000a', 0.05, -0.3, 1.45); rockets.ext = { 0.05, 0.12, 0.05 }
  M.rockets = rockets
  local pack = unit('bbbb000000000002', 0, -0.25, 1.3); pack.ext = { 0.25, 0.15, 0.3 }
  local stowed = unit('cccc000000000003', 0.1, -0.2, 1.25); stowed.ext = { 0.1, 0.7, 0.1 }
  stowed.fwd = { 0, 0.26, 0.97 }                         -- stowed: its long side runs up your back
  local held = unit('dddd000000000004', 0.2, 0.5, 1.2); held.ext = { 0.1, 0.4, 0.1 }
  local mate = unit('4d1c334d294dfa97', 6, 8, 0)
  add_node(mate, 'head', 1, 6, 8, 1.65)
  local bad = unit('46cab355bd8d4d37', 0.1, 0.1, 1.2)
  local camu = unit('eeee000000000005', 0, 0, 0)
  camu.cam = { world = M.world, x = 0, y = 0, z = 0, fx = 0, fy = 1, fz = 0, fov = math.rad(50), near = 0.1 }
  M.cam = camu.cam
  for i = 1, 200 do unit('ffff' .. string.format('%012x', i), 50 + i, 50, 0) end
  M.me, M.armour, M.pack, M.stowed, M.held, M.mate, M.bad, M.camu = me, armour, pack, stowed, held, mate, bad, camu
  M.place(0, 0)
end
-- the game's own frame: you stand at (x, y); everything rigid moves with you; the camera sits 2.5 m behind,
-- 0.6 m right, 0.4 m above your head, looking where pitch says
function M.place(x, y, pitch)
  local me = M.me
  local dx, dy = x - me.nodes[1].x, y - me.nodes[1].y
  for _, u in ipairs({ me, M.armour, M.pack, M.stowed, M.pouch, M.rockets }) do
    for _, n in ipairs(u.nodes) do n.x, n.y = n.x + dx, n.y + dy end
  end
  for _, u in ipairs(M.riders or {}) do                  -- extra units a test puts on you
    for _, n in ipairs(u.nodes) do n.x, n.y = n.x + dx, n.y + dy end
  end
  local h = me.nodes[me.names.head]
  local c = M.cam
  pitch = pitch or 0
  c.x, c.y, c.z = h.x + 0.6, h.y - 2.5, h.z + 0.4
  c.fx, c.fy, c.fz = 0, math.cos(pitch), math.sin(pitch)
  c.written, c.rot_written = false, false
  M.frameno = M.frameno + 1          -- (1.0.4: a new frame - Colors from earlier ones are stale)
end
function M.new_world()
  M.world_id = M.world_id + 1
  M.world = new_world()
  M.build_scene()
end
return M
