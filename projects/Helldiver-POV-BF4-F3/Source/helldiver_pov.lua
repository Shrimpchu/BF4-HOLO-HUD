-- HD2-Addon: mods/helldiver_pov/first_person
-- Helldiver POV - first person camera for Helldivers 2 (game builds after the 2026-10-20 update).
-- Plain Lua 5.1: no ffi, no memory reads or writes, nothing outside the engine functions the game gives Lua.
-- Runs on Chef Shared Loader (its F9 menu holds the settings) or Boot Mod Loader (an in-game panel, F10, and
-- HD2 Mod Setting GUI outside the game). Log: %APPDATA%\Arrowhead\Helldivers2\helldiver_pov.log
--
-- How it works, in short: every frame the game places its own third-person camera. In render() this mod reads
-- that camera, finds your Helldiver's head, and moves the camera there (offsets, FOV, smoothing, alignment), then
-- shrinks your head and hides the meshes you asked for, on your screen only. Vehicles, terminals, emplacements,
-- scopes and death hand the camera back to the game.
--
-- Safety rules this file keeps (each one is a game crash otherwise, learned by other mod makers):
--   * a unit from a world that is gone is never touched again (not even Unit.alive): handles are dropped on a
--     world change;
--   * runtime-built units (debug name #ID[46cab355bd8d4d37]) are never asked where they are;
--   * meshes are only found by name (Unit.has_mesh), never by index - one exception (1.1.3, Hide Torso Armour): the
--     visibility of an armour piece's meshes is READ by index (Unit.mesh(u, i) + Mesh.visibility, as Armor Transmog
--     does), only on pieces that have sat on you for 2 s (Transmog: reading a piece the game is still putting on
--     crashed it once); nothing is ever set by index;
--   * no engine function is called with guessed arguments.

local CHEF = ...
if type(CHEF) ~= 'table' or type(CHEF.api) ~= 'number' then CHEF = nil end
local S = stingray or s3d
if type(S) ~= 'table' then return end
if not CHEF then
  if rawget(_G, '__helldiver_pov') then return end
  rawset(_G, '__helldiver_pov', true)
end

local VERSION = '1.1.3-bf4.1'
local NAME = 'Helldiver POV'
local MOD_ID = 'helldiver_pov'
local floor, abs, sqrt, min, max, exp, rad = math.floor, math.abs, math.sqrt, math.min, math.max, math.exp, math.rad
local fmt = string.format
local Vec, Mat, Quat = S.Vector3, S.Matrix4x4, S.Quaternion
local SWorld, SApp = S.World, S.Application
-- (1.0.6, crash reports: a game freezing / crashing when an FRV blew up and when a hellpod landed - the hellpod's
-- camera was being watched. Asking anything of a unit the game has destroyed, or of a camera on it, crashes the game,
-- and pcall cannot catch that.) Every Unit call goes through a guard that asks Unit.alive first (the one call made to
-- be safe on a destroyed unit), and every camera taken from a unit remembers its unit, so Camera calls on it are
-- refused once that unit is gone. A refused call is an ordinary Lua error, which the mod's try / pcall catch.
local RAW_UNIT, RAW_CAM = S.Unit, S.Camera
local CAM_OWNER = setmetatable({}, { __mode = 'k' })
local function unit_ok(u) local ok, a = pcall(RAW_UNIT.alive, u) return ok and a == true end
local UNIT_G, CAM_G = {}, {}
-- (1.0.7) each kind of refused call is written to the log once (for crash reports: what the mod was about to ask)
local GONE = { said = {}, log = nil }
local function gone(what)
  if not GONE.said[what] then GONE.said[what] = true; if GONE.log then pcall(GONE.log, 'refused (it was removed): ' .. what) end end
end
local SUnit = setmetatable({}, { __index = function(t, k)
  local f = RAW_UNIT and RAW_UNIT[k]
  if type(f) ~= 'function' or k == 'alive' then return f end
  local g = UNIT_G[k]
  if not g then
    if k == 'camera' then
      g = function(u, ...)
        if not unit_ok(u) then gone('Unit.camera'); error('unit gone', 0) end
        local c = RAW_UNIT.camera(u, ...)
        if c ~= nil and (type(c) == 'userdata' or type(c) == 'table') then CAM_OWNER[c] = u end
        return c
      end
    else
      g = function(u, ...)                               -- (looked up each call: the engine table stays the source)
        if not unit_ok(u) then if u ~= nil then gone('Unit.' .. k) end; error('unit gone', 0) end
        return RAW_UNIT[k](u, ...)
      end
    end
    UNIT_G[k] = g
  end
  return g
end })
local SCam = setmetatable({}, { __index = function(t, k)
  local f = RAW_CAM and RAW_CAM[k]
  if type(f) ~= 'function' then return f end
  local g = CAM_G[k]
  if not g then
    g = function(c, ...)
      local owner = c ~= nil and CAM_OWNER[c]
      if owner and not unit_ok(owner) then gone('Camera.' .. k); error('camera unit gone', 0) end
      return RAW_CAM[k](c, ...)
    end
    CAM_G[k] = g
  end
  return g
end })

-- ------------------------------------------------------------------------------------------------- log
local LOG = { file = nil, n = 0, once = {} }
-- the time of day in front of every line (so a moment can be found without pressing F3; costs nothing measurable)
local function stamp()
  if type(os) ~= 'table' or type(os.date) ~= 'function' then return '' end
  local ok, t = pcall(os.date, '%H:%M:%S')
  return (ok and type(t) == 'string') and ('[' .. t .. '] ') or ''
end
local function log(s, ...)
  if select('#', ...) > 0 then
    local ok, t = pcall(fmt, s, ...)
    s = ok and t or tostring(s)
  end
  s = stamp() .. tostring(s)
  LOG.n = LOG.n + 1
  -- (0.5.13: 50000 lines, about 4-6 hours with the Diagnostic Log on; 1.0.4, the tester: twice that - the log says more
  -- now. Under Chef Shared Loader its own cap comes first: 4 MB of a mod's log a launch)
  if LOG.n > 100000 then return end
  if CHEF then pcall(CHEF.log, s) return end
  if LOG.file == nil then
    LOG.file = false
    pcall(function()
      local dir = os.getenv('APPDATA')
      if dir then LOG.file = io.open(dir .. '\\Arrowhead\\Helldivers2\\helldiver_pov.log', 'w') or false end
    end)
  end
  if LOG.file then pcall(function() LOG.file:write(s, '\n'); LOG.file:flush() end) end
end
local function log_once(key, s, ...)
  if LOG.once[key] then return end
  LOG.once[key] = true
  log(s, ...)
end
GONE.log = log
if CHEF and type(CHEF.own_log) == 'function' then pcall(CHEF.own_log, 'helldiver_pov') end

-- ------------------------------------------------------------------------------------------------- small helpers
local function try(f, ...)
  if type(f) ~= 'function' then return nil end
  local ok, a, b, c = pcall(f, ...)
  if ok then return a, b, c end
  return nil
end
local to_elements = Vec.to_elements
local function xyz(v)
  if v == nil then return nil end
  local ok, x, y, z = pcall(to_elements, v)
  if ok and type(x) == 'number' and type(y) == 'number' and type(z) == 'number' then return x, y, z end
  return nil
end
local function dist(ax, ay, az, bx, by, bz)
  local dx, dy, dz = ax - bx, ay - by, az - bz
  return sqrt(dx * dx + dy * dy + dz * dz)
end
local function norm(x, y, z)
  local l = sqrt(x * x + y * y + z * z)
  if l < 1e-6 then return 0, 1, 0, 0 end
  return x / l, y / l, z / l, l
end
local function finite(n) return type(n) == 'number' and n == n and n > -math.huge and n < math.huge end
local function lerp(a, b, t) return a + (b - a) * t end
local function ease(t) return t * t * (3 - 2 * t) end
local function same(a, b) return a ~= nil and b ~= nil and (rawequal(a, b) or a == b) end

-- ------------------------------------------------------------------------------------------------- settings
-- Boot Mod Loader 0.13.4 takes up to 1000 options a mod (older Boot took 32 a group); keys are separate (bindings).
local OPTS = {
  { k = 'enabled', t = 'toggle', d = true, l = 'First Person',
    h = 'Camera at your Helldiver\'s eyes. The toggle key (F3) turns it off or on until you close the game; it starts from this setting the next time.' },
  { k = 'forward', t = 'slider', gap = true, d = 6, min = -20, max = 40, step = 1, l = 'Camera Back / Forward (cm)',
    h = 'How far in front of your head\'s centre the camera sits.' },
  { k = 'up', t = 'slider', d = 4, min = -15, max = 25, step = 1, l = 'Camera Down / Up (cm)',
    h = 'How far above your head\'s centre the camera sits.' },
  { k = 'side', t = 'slider', d = 0, min = -20, max = 20, step = 1, l = 'Camera Left / Right (cm)',
    h = 'Positive moves the camera to the right.' },
  { k = 'near', t = 'slider', d = 5, min = 1, max = 25, step = 1, l = 'Near Clipping (cm)',
    h = 'Nothing closer than this is drawn. Raise it if you see the inside of your helmet or collar.' },
  { k = 'clearance', t = 'slider', d = 12, min = 0, max = 40, step = 1, l = 'Body Clearance (cm)',
    h = 'When you look down the camera slides this far forward, so you see your body from above, not from inside.' },
  -- (1.0.4, the tester: 0 is off. The old head_smooth + 20 - the same steps, the same effect; a new key so saved values
  -- are converted once: the settings file below, Chef's saved row in HOST.setup_chef)
  { k = 'head_smoothing', t = 'slider', d = 20, min = -20, max = 30, step = 1, l = 'Head Smoothing',
    h = 'Smooths the head bob (helps with motion sickness). 0 is off; higher is smoother; 20 is the tested setting. Below 0 the head bob is made bigger: -20 is twice the real bob. The camera never trails your head by more than a few centimetres.' },
  { k = 'blend', t = 'slider', d = 0.25, min = 0, max = 1, step = 0.05, l = 'Blend Time (s)',
    h = 'How long the camera glides between first person and the game camera (vehicles, terminals, toggling).' },
  { k = 'back_shift', t = 'toggle', d = true, l = 'Backward Movement Shift',
    h = 'Walking backwards without aiming turns your Helldiver around: the camera glides forward so you do not look into your own back.' },
  { k = 'fov_mode', t = 'choice', gap = true, d = 1, c = { 'Add to the game FOV', 'Fixed FOV', 'Game FOV' }, l = 'Field of View Mode',
    h = 'Add: the game FOV plus FOV Change. Fixed: always Fixed Vertical FOV. The game\'s own aim zoom still applies.' },
  { k = 'fov_add', t = 'slider', d = 15, min = -30, max = 40, step = 1, l = 'FOV Change (degrees)',
    h = 'Degrees added to the game\'s field of view (Add mode).' },
  { k = 'fov_fixed', t = 'slider', d = 70, min = 40, max = 110, step = 1, l = 'Fixed Vertical FOV (degrees)',
    h = 'Vertical field of view in Fixed mode (70 vertical is about 103 horizontal at 16:9).' },
  { k = 'aim_zoom', t = 'slider', d = 0, min = 0, max = 50, step = 1, l = 'Extra Aim Zoom (%)',
    h = 'Narrows the view this much more while you aim (right mouse button), on top of the game\'s zoom.' },
  -- (1.1.1, noradcomm's suggestion)
  { k = 'fov_sprint', t = 'slider', d = 5, min = 0, max = 20, step = 1, l = 'Sprint FOV Change (degrees)',
    h = 'Widens the view this much while you sprint, easing in and out. 0 = off.' },
  { k = 'aim_forward', t = 'slider', gap = true, d = 0, min = -20, max = 30, step = 1, l = 'Aim Back / Forward (cm)',
    h = 'Added to the camera position while you aim.' },
  { k = 'aim_up', t = 'slider', d = 0, min = -15, max = 15, step = 1, l = 'Aim Down / Up (cm)',
    h = 'Added to the camera position while you aim.' },
  { k = 'aim_side', t = 'slider', d = 0, min = -20, max = 20, step = 1, l = 'Aim Left / Right (cm)',
    h = 'Added to the camera position while you aim. Negative brings the view over the sights of a right-handed hold.' },
  -- (0.5.50, the tester: Weapon only is called Smart and is the main one; the old Smart (follows the ground) and Weapon
  -- distance went. The menu value maps to the internal SET.align: 1 Off, 2 Fixed, 5 Smart (weapon only), 6 Barrel)
  -- (0.5.51: Barrel went too - the tester had forgotten it)
  { k = 'aim_mode', t = 'choice', gap = true, d = 3, c = { 'Off', 'Fixed distance', 'Smart' },
    l = 'Aim Alignment',
    h = 'Turns the view so the screen centre is where the game aims. Smart: the distance is read from where your gun and the game camera point (walls, slopes, enemies); far away = 100 m. Fixed: always Alignment Distance.' },
  { k = 'align_dist', t = 'slider', d = 50, min = 5, max = 100, step = 1, l = 'Alignment Distance (m)',
    h = 'Fixed: the distance the centre of the screen lines up at.' },
  { k = 'weapon_min', t = 'slider', d = 10, min = 2, max = 20, step = 1, l = 'Smart: Nearest (m)',
    h = 'Aim Alignment Smart never lines up nearer than this. Shots at things closer than this land a little beside the centre.' },
  { k = 'weapon_three', t = 'toggle', d = true, l = 'Smart: Ranges 10/25/50/100',
    h = 'Aim Alignment Smart uses just four distances: near (Nearest, 10 m), 25, 50 and 100 m. Near up to about 15 m, where the distance can really be measured; 25 and 50 m beyond that; 100 m when the gun line is nearly parallel. Overrides Steps.' },
  { k = 'wd_glide', t = 'slider', d = 5, min = 0, max = 10, step = 1, l = 'Smart: Slow Glide (s)',
    h = 'Smart: 0 = as before (a new distance must hold a moment, then a quick move). 1-10: every new distance is followed at once, at one steady pace (the same metres every second), taking this many seconds.' },
  { k = 'wd_glide_even', t = 'toggle', d = true, l = 'Smart: Slow Glide Consistent Speed',
    h = 'On: Slow Glide moves the same number of metres every second (even on the on-screen distance). Off: the earlier, quicker glide - big steps first, slowing near the end.' },
  { k = 'wd_reload', t = 'slider', d = 10, min = 0, max = 10, step = 1, l = 'Smart: Reload Hold (s)',
    h = 'After you press reload (R / X) the distance holds until you fire, aim, or this many seconds pass, so the reload does not pull the aim. Set it to your longest reload. 0 = off.' },
  -- (1.1.1, the tester's clip 12:20: a sniper shot's recoil threw the gun line up - readings of 100 m at a rock 21 m
  -- away - and Slow Glide took ~8 s to come back)
  { k = 'wd_recoil', t = 'toggle', d = true, l = 'Smart: Ignore Recoil Jumps',
    h = 'While you fire and for 1 s after each shot, readings further away than the current distance are ignored: the recoil kicking the gun up no longer throws the aim out to 100 m. Nearer readings still count.' },
  { k = 'enemy_dist', t = 'toggle', d = true, l = 'Enemy Distance (experimental)',
    h = 'Any Aim Alignment except Off, on foot and in mechs, emplacements and the FRV gun: when the game aims at an enemy or a target (fabricators, bug holes, nests, towers...), the screen centre lines up at its distance (never nearer than Nearest). With no enemy for a second, the alignment above takes over again from the nearest of 10/25/50/100 m.' },
  { k = 'enemy_wall', t = 'toggle', d = true, l = 'Enemy Distance: Near Walls First',
    h = 'Enemies behind a wall or rock still count (the mod cannot see walls). With this on, when your gun clearly measures something near (under 25 m, and well short of the enemy) in front of an enemy further away, the near distance wins.' },
  { k = 'run_dist', t = 'slider', d = 25, min = 0, max = 100, step = 1, l = 'Running Distance (m)',
    h = 'Smart: while you run or sprint (not aiming) the aim lines up at this distance - the gun is carried low then and cannot be measured. An enemy in your sights still wins. 0 = off.' },
  { k = 'cam_terminals', t = 'toggle', gap = true, d = false, l = 'Game Camera at Terminals',
    h = 'Use the game camera at terminals (the war table on your ship always uses it). First person returns when you close it or walk away.' },
  -- (1.0.9, the tester: right under Game Camera at Terminals - was in Extras)
  { k = 'fov_terminal', t = 'slider', d = 0, min = -40, max = 40, step = 1, l = 'Terminal FOV Change (degrees)',
    h = 'Degrees added to the field of view while you use a terminal in first person (negative zooms in on its screen). 0 = the same as everywhere else.' },
  -- (1.1.0, the tester's idea: a helmet cam that loses its signal. "Follow your head" was tried and taken out - once
  -- you are down the game shows its own death camera, not the one the mod moves (log 19:25:55: "the view camera is
  -- 8.4 m from the camera the mod uses"), so nothing changed on screen)
  -- (1.1.1, a Nexus request + the tester: "Helmet cam" - the view rides your dead Helldiver's head. This time the
  -- camera the screen shows is found (the engine's view camera, the way the gameplay camera is found) and written)
  { k = 'on_death', t = 'choice', d = 1, c = { 'Game camera', 'Signal lost', 'Helmet cam (experimental)' }, l = 'On Death',
    h = 'Game camera: the game\'s own view when you die. Signal lost: the screen goes black with SIGNAL LOST until your reinforcement drops in. Helmet cam: the view stays in your dead Helldiver\'s head, facing where it faces; SIGNAL LOST if the head is blown off.' },
  -- (1.1.1, a Nexus request: "lock the camera to the head angle upon ragdoll")
  { k = 'rag_view', t = 'toggle', d = false, l = 'Ragdoll Head View (experimental)',
    h = 'When you are knocked over (ragdolled) the view turns with your head, facing where it faces, until you get up. Can be hard on the stomach.' },
  -- (1.1.3, a Nexus request: "an option for no FPS while on foot" - first person only in mechs, vehicles and
  -- emplacements, each still following its own setting)
  { k = 'fp_foot', t = 'toggle', d = true, l = 'First Person on Foot',
    h = 'Off: the game camera while you are on foot (and riding in a Pelican); first person only in mechs, vehicles and emplacements, each following its own setting below.' },
  { k = 'fp_hellpod', t = 'toggle', d = true, l = 'First Person in Hellpods',
    h = 'First person in a hellpod once it has landed in a mission, until you climb out. The drop from orbit and the Super Destroyer keep the game camera.' },
  { k = 'hide_head', t = 'toggle', gap = true, d = true, l = 'Hide Own Head and Helmet',
    h = 'Your head and helmet on your screen only (others still see them).' },
  -- (1.1.1: a Hide Own Head: How setting - hide the helmet piece instead of shrinking the head - was tried and taken
  -- out again: the face showed under it, and it sometimes picked the wrong piece. The floating heads it was for are
  -- fixed in HIDE.head_restore instead.)
  { k = 'hide_neck', t = 'toggle', d = true, l = 'Hide Neck',
    h = 'Hides collar, neck and undergarment pieces that poke into view, on your screen only.' },
  -- (1.1.3, BigBr0ther1984 on Nexus: Near Clipping hides armour in view but cuts into weapons too. This hides the
  -- chest and shoulder armour pieces the way the game's own scope view does - nothing about the camera changes)
  { k = 'hide_torso', t = 'toggle', d = false, l = 'Hide Torso Armour',
    h = 'In first person, hides your chest and shoulder armour (and their shadow) so it cannot block the view - an alternative to a large Near Clipping, which also cuts into weapons. It learns which pieces those are from the game: aim down a scope in first person once with each armour (the game hides the same pieces there). Works with modded armour.' },
  { k = 'hide_cape', t = 'toggle', d = false, l = 'Hide Cape (and its shadow)',
    h = 'Hides your cape on your screen, shadow included, in first and third person (for a cape made invisible by another mod). EXPERIMENTAL: turn on Diagnostic Log and send helldiver_pov.log if it does nothing.' },
  { k = 'hide_gear', t = 'choice', d = 1, c = { 'Nothing', 'Backpack', 'Stowed support weapon', 'Both' },
    l = 'Hide Gear (experimental)', h = 'Hides your backpack and/or the support weapon on your back. A support weapon in your hands always shows.' },
  { k = 'cam_mech', t = 'toggle', grp = 'veh', gap = true, d = false, l = 'Game Camera in Mechs',
    h = 'Use the game camera in an Exosuit. In first person the mech aims from far behind you, so aiming is only close.' },
  { k = 'mech_view', t = 'choice', grp = 'veh', d = 1, c = { 'Cockpit', 'Gun line (exact aim)' }, l = 'Mech View',
    h = 'Cockpit: your seat in the cockpit, the view turned slightly so the reticle lines up (the mech looks a little angled). Gun line: lower and to the right, on the line the game aims along: shots land exactly on the reticle.' },
  { k = 'mech_forward', t = 'slider', grp = 'veh', d = 10, min = -60, max = 60, step = 1, l = 'Mech Back / Forward (cm)',
    h = 'In a mech kept in first person these replace the on-foot offsets. 0/0/0 is your head.' },
  { k = 'mech_up', t = 'slider', grp = 'veh', d = 5, min = -40, max = 80, step = 1, l = 'Mech Down / Up (cm)',
    h = 'In a mech kept in first person.' },
  { k = 'mech_side', t = 'slider', grp = 'veh', d = 0, min = -40, max = 40, step = 1, l = 'Mech Left / Right (cm)',
    h = 'In a mech kept in first person.' },
  { k = 'mech_align', t = 'slider', grp = 'veh', d = 50, min = 0, max = 100, step = 1, l = 'Mech Alignment Distance (m)',
    h = 'In a mech the aim lines up at this distance (no gun to measure from). 0 = the same as on foot.' },
  { k = 'mech_reticle', t = 'toggle', grp = 'veh', d = false, l = 'Mech Aim: Moving Reticle',
    h = 'Cockpit view: the view stays lined up at Mech Alignment Distance and never turns for enemies; instead a reticle (Reticle Style, Colour, Size and Thickness) moves to where the game aims at the enemy in your sights. Off (default): the view turns to put the enemy at the centre, taking Mech Aim: Glide.' },
  { k = 'mech_glide', t = 'slider', grp = 'veh', d = 5, min = 0, max = 5, step = 0.5, l = 'Mech Aim: Glide (s)',
    h = 'In a mech, how long the view takes to line up on an enemy or structure in your sights (and back when it is gone), at an even pace. 0 = the quick ease of 0.5.43.' },
  { k = 'mech_min', t = 'slider', grp = 'veh', d = 25, min = 0, max = 100, step = 1, l = 'Mech Aim: Nearest (m)',
    h = 'In a mech, an enemy or structure nearer than this is lined up at this distance. 0 = the same as on foot (Smart: Nearest).' },
  { k = 'frv_camera', t = 'choice', grp = 'veh', gap = true, d = 1, c = { 'First person', 'Game camera', 'Game camera when driving', 'Game camera driving or gunning' },
    l = 'FRV Camera', h = 'Which FRV seats get the game camera: the driver, and/or the gunner on the machine gun. Passengers keep first person unless Game camera.' },
  { k = 'seat_forward', t = 'slider', grp = 'veh', d = 20, min = -60, max = 60, step = 1, l = 'FRV Back / Forward (cm)',
    h = 'In the FRV kept in first person these replace the on-foot offsets. 0/0/0 is your head.' },
  { k = 'seat_up', t = 'slider', grp = 'veh', d = 3, min = -40, max = 60, step = 1, l = 'FRV Down / Up (cm)',
    h = 'Seated in the FRV.' },
  { k = 'seat_side', t = 'slider', grp = 'veh', d = 0, min = -40, max = 40, step = 1, l = 'FRV Left / Right (cm)',
    h = 'Seated in the FRV.' },
  { k = 'fgun_forward', t = 'slider', grp = 'veh', d = -10, min = -60, max = 60, step = 1, l = 'FRV Gunner Back / Forward (cm)',
    h = 'On the FRV machine gun kept in first person. 0/0/0 is your head.' },
  { k = 'fgun_up', t = 'slider', grp = 'veh', d = 30, min = -40, max = 80, step = 1, l = 'FRV Gunner Down / Up (cm)',
    h = 'On the FRV machine gun: raise it to see over the gun.' },
  { k = 'fgun_side', t = 'slider', grp = 'veh', d = 0, min = -40, max = 40, step = 1, l = 'FRV Gunner Left / Right (cm)',
    h = 'On the FRV machine gun.' },
  { k = 'fgun_align', t = 'slider', grp = 'veh', d = 25, min = 0, max = 100, step = 1, l = 'FRV Gunner Alignment (m)',
    h = 'On the FRV\'s machine gun the aim lines up at this distance (no gun in your hands to measure from). 0 = the same as on foot.' },
  { k = 'tank_camera', t = 'choice', grp = 'veh', gap = true, d = 1, c = { 'First person', 'Game camera', 'Game camera when driving', 'Game camera driving or gunning' },
    l = 'Tank Camera', h = 'Which seats of a tank get the game camera; the others stay in first person.' },
  { k = 'tdrv_forward', t = 'slider', grp = 'veh', d = 10, min = -500, max = 500, step = 1, l = 'Tank Driver Back / Forward (cm)',
    h = 'The driver seat of a tank kept in first person.' },
  { k = 'tdrv_up', t = 'slider', grp = 'veh', d = 100, min = -100, max = 500, step = 1, l = 'Tank Driver Down / Up (cm)',
    h = 'The driver seat of a tank.' },
  { k = 'tdrv_side', t = 'slider', grp = 'veh', d = 0, min = -300, max = 300, step = 1, l = 'Tank Driver Left / Right (cm)',
    h = 'The driver seat of a tank.' },
  { k = 'tgun_forward', t = 'slider', grp = 'veh', d = 220, min = -500, max = 500, step = 1, l = 'Tank Gunner Back / Forward (cm)',
    h = 'The gunner seat of a tank.' },
  { k = 'tgun_up', t = 'slider', grp = 'veh', d = 130, min = -100, max = 500, step = 1, l = 'Tank Gunner Down / Up (cm)',
    h = 'The gunner seat of a tank.' },
  { k = 'tgun_side', t = 'slider', grp = 'veh', d = 0, min = -300, max = 300, step = 1, l = 'Tank Gunner Left / Right (cm)',
    h = 'The gunner seat of a tank.' },
  { k = 'tpas_forward', t = 'slider', grp = 'veh', d = 10, min = -500, max = 500, step = 1, l = 'Tank Passenger Back / Forward (cm)',
    h = 'The passenger seats of a tank.' },
  { k = 'tpas_up', t = 'slider', grp = 'veh', d = 60, min = -100, max = 500, step = 1, l = 'Tank Passenger Down / Up (cm)',
    h = 'The passenger seats of a tank.' },
  { k = 'tpas_side', t = 'slider', grp = 'veh', d = 0, min = -300, max = 300, step = 1, l = 'Tank Passenger Left / Right (cm)',
    h = 'The passenger seat of a tank.' },
  -- (1.0.9) the Gator (mission vehicle): its camera choice and seat offsets (defaults = the tester's: driver 120 cm up,
  -- gunner 165)
  { k = 'gator_camera', t = 'choice', grp = 'veh', gap = true, d = 1, c = { 'First person', 'Game camera', 'Game camera when driving', 'Game camera when gunning' },
    l = 'Gator Camera', h = 'Which Gator seats (mission vehicle) get the game camera: the driver, the gunner on the autocannon, both or neither.' },
  { k = 'gdrv_forward', t = 'slider', grp = 'veh', d = 0, min = -100, max = 100, step = 1, l = 'Gator Driver Back / Forward (cm)',
    h = 'The Gator\'s driver seat (mission vehicle). 0/0/0 is your head.' },
  { k = 'gdrv_up', t = 'slider', grp = 'veh', d = 120, min = -40, max = 250, step = 1, l = 'Gator Driver Down / Up (cm)',
    h = 'The Gator\'s driver seat.' },
  { k = 'gdrv_side', t = 'slider', grp = 'veh', d = 0, min = -60, max = 60, step = 1, l = 'Gator Driver Left / Right (cm)',
    h = 'The Gator\'s driver seat.' },
  { k = 'ggun_forward', t = 'slider', grp = 'veh', d = 0, min = -100, max = 100, step = 1, l = 'Gator Gunner Back / Forward (cm)',
    h = 'The Gator\'s gunner seat (the autocannon turret).' },
  { k = 'ggun_up', t = 'slider', grp = 'veh', d = 165, min = -40, max = 250, step = 1, l = 'Gator Gunner Down / Up (cm)',
    h = 'The Gator\'s gunner seat.' },
  { k = 'ggun_side', t = 'slider', grp = 'veh', d = 0, min = -60, max = 60, step = 1, l = 'Gator Gunner Left / Right (cm)',
    h = 'The Gator\'s gunner seat.' },
  { k = 'cam_emplacements', t = 'toggle', grp = 'veh', gap = true, d = false, l = 'Game Camera on Emplacements',
    h = 'Use the game camera on emplacements (HMG, anti-tank, grenadier).' },
  { k = 'emp_forward', t = 'slider', grp = 'veh', d = 10, min = -60, max = 60, step = 1, l = 'Emplacement Back / Forward (cm)',
    h = 'On an emplacement (HMG, anti-tank, grenadier) kept in first person these replace the on-foot offsets.' },
  { k = 'emp_up', t = 'slider', grp = 'veh', d = 20, min = -40, max = 80, step = 1, l = 'Emplacement Down / Up (cm)',
    h = 'On an emplacement kept in first person.' },
  { k = 'emp_side', t = 'slider', grp = 'veh', d = 0, min = -40, max = 40, step = 1, l = 'Emplacement Left / Right (cm)',
    h = 'On an emplacement kept in first person.' },
  { k = 'emp_align', t = 'slider', grp = 'veh', d = 25, min = 0, max = 100, step = 1, l = 'Emplacement Alignment (m)',
    h = 'On emplacements the aim lines up at this distance (no gun in your hands to measure from). 0 = the same as on foot.' },
  { k = 'shield_up', t = 'slider', grp = 'ext', gap = true, d = -6, min = -40, max = 20, step = 1, l = 'Shield Down / Up (cm)',
    h = 'With a ballistic shield in your hand: moves the view so you look through its window (experimental).' },
  { k = 'shield_side', t = 'slider', grp = 'ext', d = -8, min = -40, max = 40, step = 1, l = 'Shield Left / Right (cm)',
    h = 'With a ballistic shield in your hand. Negative is to the left.' },
  { k = 'shield_forward', t = 'slider', grp = 'ext', d = 0, min = -30, max = 30, step = 1, l = 'Shield Back / Forward (cm)',
    h = 'With a ballistic shield in your hand.' },
  { k = 'shield_zoom', t = 'slider', grp = 'ext', d = 25, min = 0, max = 60, step = 1, l = 'Shield Aim Zoom (%)',
    h = 'With a ballistic shield in your hand: narrows the view this much more while you aim, so the window is bigger.' },
  { k = 'shield_near', t = 'slider', grp = 'ext', d = 32, min = 0, max = 45, step = 1, l = 'Shield Near Clipping (cm)',
    h = 'With a ballistic shield in your hand: anything closer than this to the view is not drawn (your left shoulder). 0 = off. Too high and the shield itself vanishes (walking backwards, idle).' },
  { k = 'icons', t = 'choice', grp = 'ext', gap = true, d = 3, c = { 'Off', 'Game range (about 8 m)', 'Up to 25 m', 'Up to 50 m', 'Up to 100 m' },
    l = 'Precise Interaction Icons',
    h = 'First person only. Places a marker exactly over each pickup of a kind. The game\'s own icons can\'t be hidden: these are extra, precise ones.' },
  { k = 'icons_art', t = 'toggle', grp = 'ext', d = true, l = 'Icons: Game Pictures',
    h = 'On: markers show the game\'s own icon for the item (samples, medals, support weapons, backpacks...) where one is known. Off: the gold diamond for everything.' },
  { k = 'icon_labels', t = 'toggle', grp = 'ext', d = true, l = 'Icon Labels',
    h = 'A short label over each marker: AM ammo, GR grenades, STM stims, RSP resupply box, CS common / RS rare / SS super sample, MDL medals, SC super credits, RQ requisition, BB black box, MG, HMG, EAT, STW Stalwart, JMP jump pack, GD / HD / RV dog packs. Not named yet: the start of its id.' },
  { k = 'icons_samples', t = 'toggle', grp = 'ext', d = true, l = 'Icons: Samples',
    h = 'Markers on every kind of sample (labels CS common, RS rare, SS super) and on sample containers.' },
  { k = 'icons_boxes', t = 'toggle', grp = 'ext', d = false, l = 'Icons: Supply Boxes',
    h = 'Markers on ammo, grenade and stim boxes and resupply boxes.' },
  { k = 'icons_currency', t = 'toggle', grp = 'ext', d = true, l = 'Icons: Medals, Credits, Slips',
    h = 'Markers on medals, super credits and requisition slips.' },
  { k = 'icons_support', t = 'toggle', grp = 'ext', d = true, l = 'Icons: Support Weapons',
    h = 'Markers on support weapons lying on the ground (not on anyone carrying them).' },
  { k = 'icons_packs', t = 'toggle', grp = 'ext', d = true, l = 'Icons: Backpacks',
    h = 'Markers on backpacks lying on the ground (not on anyone wearing them).' },
  { k = 'icons_mission', t = 'toggle', grp = 'ext', d = false, l = 'Icons: Mission Items',
    h = 'Markers on things a mission has you carry or move: black boxes, data drives and other objective items.' },
  { k = 'icons_mines', t = 'toggle', grp = 'ext', d = false, l = 'Icons: Mines',
    h = 'Markers on mines: APM anti-personnel, INC incendiary, GAS gas, ATM anti-tank, MEL melta, LUR lure, CAL caltrops. Others: look at one and press Mark What You Look At (F11).' },
  { k = 'icons_other', t = 'toggle', grp = 'ext', d = false, l = 'Icons: Miscellaneous',
    h = 'Markers on everything else you can pick up, carry or use that is not in the groups above: hellpods (POD) and other things (most not named yet: they show the start of their id).' },
  -- (1.1.1, the tester: with No Game Reticle the reticle should stay up with a stratagem or grenade in hand too - the
  -- game then shows only its centre dot)
  { k = 'reticle', t = 'choice', grp = 'ext', gap = true, d = 2,
    c = { 'Off', 'Weapons you mark (F8)', 'Always', 'Always, also with stratagems and grenades' },
    l = 'Centre Reticle',
    h = 'On foot: a reticle where the game aims (with Aim Alignment Smart), for weapons the game gives none, e.g. snipers. F8 marks or unmarks the weapon in your hands. Always hides it while you hold a stratagem or grenade; the last choice never hides it. It stays with the game HUD turned off.' },
  -- (1.1.1, players' requests on Nexus: the reticle in third person too, and a choice of looks like Better Aim
  -- Reticles - plain shapes of our own, drawn with Gui rects like the game-style one)
  { k = 'reticle_tp', t = 'toggle', grp = 'ext', d = false, l = 'Reticle In Third Person',
    h = 'Centre Reticle also shows in third person: with first person turned off (F3) and in seats that use the game camera. Off: first person only.' },
  -- (1.1.1: a Reticle In Vehicles setting was tried and taken out again - the tester found ours a little off in every
  -- vehicle in third person. MARK.veh_ret stays, switched off by MARK.VEH_ON.)
  -- (key reticle_shape: reticle_style was 0.5.38's Reticle Look - old settings files may still hold it)
  { k = 'reticle_shape', t = 'choice', grp = 'ext', d = 1,
    c = { 'Game style', 'Game style, no bars', 'Dot', 'Circle and dot', 'Broken circle', 'Arc', 'Cross', 'Open cross',
          'Open cross, no top', 'Bracketed cross', 'Circle and cross', 'Diamond', 'Square', 'Chevron' },
    l = 'Reticle Style',
    h = 'Game style: like the game\'s own (a dot in the middle, the ring follows the gun, bars spread when you move). The others are one shape that follows the gun, where your shots go.' },
  { k = 'reticle_colour', t = 'choice', grp = 'ext', d = 1,
    c = { 'White', 'Green', 'Red', 'Cyan', 'Yellow', 'Magenta', 'Orange' },
    l = 'Reticle Colour', h = 'The colour of Centre Reticle. White is the game\'s own.' },
  { k = 'reticle_size', t = 'slider', grp = 'ext', d = 100, min = 50, max = 200, step = 10, l = 'Reticle Size (%)',
    h = 'The size of Centre Reticle. 100 is the game\'s own size.' },
  { k = 'reticle_thick', t = 'slider', grp = 'ext', d = 100, min = 50, max = 300, step = 25, l = 'Reticle Thickness (%)',
    h = 'How thick the lines of Centre Reticle are (and how big the Dot is), the game style included. 100 = the game\'s own.' },
  { k = 'pad_combo', t = 'choice', grp = 'ext', gap = true, d = 4,
    c = { 'Off', 'L3 + R3 together', 'Hold LT + double-tap Up', 'Hold LT + double-tap Down', 'Hold LT + double-tap Left', 'Hold LT + double-tap Right' },
    l = 'Controller Shortcut',
    h = 'Press it: first person on/off. Hold it 1 s (a double tap: keep holding LT and the second tap): settings panel (Boot Mod Loader; the D-pad moves in it) or camera reset (Chef). Hold 2 s: camera reset.' },
  { k = 'perf', t = 'toggle', grp = 'ext', d = false, l = 'Performance Readout',
    h = 'First person: frames per second, frame time (average and worst of the last second) and how long the mod itself takes each frame, at the bottom of the screen. With Diagnostic Log on it is also written to the log every 5 s.' },
  { k = 'diagnostics', t = 'toggle', grp = 'ext', d = false, l = 'Diagnostic Log',
    h = 'Writes what the mod sees (states, found meshes, gear) to helldiver_pov.log. For bug reports.' },
}
local KEYS = {
  { k = 'key_toggle', binding = 'key_toggle_f3', d = 'f3', l = 'Toggle First Person' },
  { k = 'key_reset', d = 'f7', l = 'Reset Camera' },
  { k = 'key_panel', d = 'f10', l = 'Settings Panel', boot = true },
  { k = 'key_reticle', d = 'f8', l = 'Reticle For This Weapon' },
  { k = 'key_mark', d = 'f11', l = 'Mark What You Look At' },
}
local SET, OPT = {}, {}
for _, o in ipairs(OPTS) do SET[o.k], OPT[o.k] = o.d, o end
-- (0.5.50) Aim Alignment menu value -> internal mode, and back (old modes 3 and 4 are Smart now)
local AIM_MODE, AIM_MENU = { 1, 2, 5 }, { 1, 2, 3, 3, 3, 3 }
SET.align = AIM_MODE[SET.aim_mode]

local function clean(o, v)
  if o.t == 'toggle' then
    if type(v) == 'boolean' then return v end
    if v == 'true' then return true elseif v == 'false' then return false end
    return o.d
  end
  local n = tonumber(v)
  if not finite(n) then return o.d end
  if o.t == 'choice' then
    n = floor(n + 0.5)
    if n < 1 or n > #o.c then return o.d end
    return n
  end
  n = max(o.min, min(o.max, n))
  local st = o.step or 1
  n = o.min + floor((n - o.min) / st + 0.5) * st
  n = tonumber(fmt('%.4f', n))
  return max(o.min, min(o.max, n))
end
local function spec_of(o)
  return { type = o.t, label = o.l, description = o.h, default = o.d, min = o.min, max = o.max, step = o.step,
           choices = o.c }
end

local HOST = { setup = false, keys = {}, ini_dirty = false, ini_at = 0, mom = nil, session_enabled = nil }
-- MDL's context also has api=1; it is not the Chef service table.
HOST.mdl_ctx = type(CHEF)=='table' and CHEF.mdl3==true and CHEF or nil
if HOST.mdl_ctx then CHEF=nil end

-- Scalar companion state on the existing HOST table (the upstream chunk is at Lua's local limit).
HOST.hud_bridge = {api=1,owner='helldiver_pov',version=VERSION,frame=0,active=false,scoped=false}
rawset(S, 'HelldiverPOVHUD', HOST.hud_bridge)
rawset(_G, 'HelldiverPOVHUD', HOST.hud_bridge)

local CLOCK = { t = 0, dt = 1 / 60 }
-- (0.5.41, Performance Readout: frame time, and how long the mod takes. The timer is whichever moves within a frame:
-- Application.time_since_launch if it does, else os.clock.)
local PERF = { enemy = 0, mod = 0, frames = 0, sum = 0, worst = 0, mod_sum = 0, mod_worst = 0, enemy_sum = 0,
               t0 = 0, shown = nil, log_at = 0, clock = nil }
function PERF.now()
  local c = PERF.clock
  if c then return c() end
  return 0
end
-- (0.5.42: where the mod's time goes - the tester's readout showed 1-3 ms a frame in missions)
PERF.secs, PERF.sec_sum = {}, {}
function PERF.add(name, t0)
  PERF.secs[name] = (PERF.secs[name] or 0) + (PERF.now() - t0)
end
-- (1.0.4: counts a frame - markers drawn, rectangles sent to the game - averaged like the times)
PERF.cnt, PERF.cnt_sum = {}, {}
function PERF.count(name, n)
  PERF.cnt[name] = (PERF.cnt[name] or 0) + (n or 0)
end

local function set_value(k, v, from)
  -- (internal mode 1-6, kept for the old settings and the tests)
  if k == 'align' then
    local n = floor(tonumber(v) or 5)
    if n < 1 or n > 6 then n = 5 end
    SET.align, SET.aim_mode = n, AIM_MENU[n]
    return
  end
  if k == 'icons_learn' and from == nil and rawget(_G, 'HPOV_TEST') then SET.icons_learn = v == true return end   -- (tests only, 0.5.52)
  local o = OPT[k]
  if not o then return end
  local c = clean(o, v)
  if SET[k] == c then return end
  SET[k] = c
  HOST.set_t = CLOCK and CLOCK.t or nil   -- (1.1.1: menu presses are not a grenade - see reticle_wanted)
  if k == 'aim_mode' then SET.align = AIM_MODE[c] end
  if k == 'enabled' then HOST.session_enabled = nil end
  if SET.diagnostics or from == 'panel' then log('setting %s = %s (%s)', k, tostring(c), from or '?') end
  if not CHEF then HOST.ini_dirty, HOST.ini_at = true, CLOCK.t + 1 end
end
if rawget(_G, 'HPOV_TEST') then rawset(_G, 'HPOV_SET', set_value) end   -- (tests only: the internal aim modes)

-- Boot Mod Loader: settings also kept in our own file, so the in-game panel's changes last.
local INI = {}
function INI.path()
  local ok, dir = pcall(os.getenv, 'APPDATA')
  if ok and type(dir) == 'string' then return dir .. '\\Arrowhead\\Helldivers2\\helldiver_pov_settings.txt' end
end
function INI.read()
  local out, p = {}, INI.path()
  if not p then return out end
  local ok, f = pcall(io.open, p, 'rb')
  if not ok or not f then return out end
  local okr, text = pcall(f.read, f, '*a')
  pcall(f.close, f)
  if okr and type(text) == 'string' then
    for k, v in string.gmatch(text, '([%w_]+)=([^\r\n]*)') do out[k] = v end
  end
  return out
end
function INI.write()
  local p = INI.path()
  if not p then return end
  local lines = { '# ' .. NAME .. ' ' .. VERSION .. ' settings (the in-game panel and HD2 Mod Setting GUI write this)' }
  for _, o in ipairs(OPTS) do lines[#lines + 1] = o.k .. '=' .. tostring(SET[o.k]) end
  local ok, f = pcall(io.open, p, 'wb')
  if not ok or not f then log_once('ini_write', 'settings file not writable: %s', tostring(p)) return end
  pcall(f.write, f, table.concat(lines, '\n') .. '\n')
  pcall(f.close, f)
end

-- What the mod has learned in game, kept in helldiver_pov_learned.txt next to the settings (one per line):
--   dog <kind>      a guard dog backpack (never hidden: the dog is attached to it)
--   icon <kind>     a pickup kind (Precise Interaction Icons)
--   reticle <kind>  a weapon marked with F8 (Centre Reticle)
--   aim <kind>      an enemy structure marked with F11 for Enemy Distance (0.5.51)
--   torso <kind>    an armour piece the game switches off in its scope view (Hide Torso Armour, 1.1.3)
-- Delete a line (or the file) to forget it.
local KNOWN_NAMES
local LEARNED = { dog = {}, icon = {}, reticle = {}, aim = {}, torso = {}, loaded = false, when = {} }
-- (seen in game 2026-10-27: the Hot Dog's and the Rover's backpacks)
local DOG_SEEDS = { '3015626aa69f8d4d', 'a1a026c8bb37a96e', '255ebc5767d7ceec' }   -- Hot Dog, Rover, Guard Dog
-- Pickups the tester confirmed in game (2026-10-27): marked for everyone from the start, with a short label.
local ICON_BUILTIN = {
  ['79ccffd281e3f3a9'] = 'AM', ['49119612eb284a48'] = 'RSP', ['4efcb7e844be9e93'] = 'CS', ['b4ca4c5b922f7965'] = 'STM',
  ['97af34fbf093409c'] = 'GR', ['773c4184e4bad0df'] = 'MDL', ['bd6f4de16b9aedcd'] = 'SC', ['da3c547d0e0e442f'] = 'RQ',
  ['294eda665270ac42'] = 'CS', ['cf1ad44dedd1f257'] = 'CS', ['59c5ca839449b379'] = 'JMP',
  ['11c27d3babb38956'] = 'MG', ['80932fa0ed6901d3'] = 'EAT', ['255ebc5767d7ceec'] = 'GD',
  ['3015626aa69f8d4d'] = 'HD',
  -- (0.5.12 test: BE common sample, DE and BD rare samples, 9D super sample, 38 spear gun)
  ['beb2a0f09e36bf72'] = 'CS', ['defe062c2567c23d'] = 'RS', ['bd30758426ed2566'] = 'RS', ['9d4935fa69b6b41a'] = 'SS',
  ['3828e2051aa9e897'] = 'SG',
  -- (0.5.14 test: A6 the Stalwart; the sample container goes back onto your hip when picked up - "moved", 53991...)
  ['a6a735accb4a327f'] = 'STW', ['2152d5147b0ac418'] = 'HMG',  -- (0.5.26: b7cd... was the HMG's magazine, on the gun)
  ['3de2415ea33b6897'] = 'BB',
  ['a1a026c8bb37a96e'] = 'RV',                          -- the Rover's backpack (like GD and HD)
  -- (0.5.19: from the community hashlist - github.com/HW12Dev/Helldivers2-Hashlist: a unit's kind is the murmur64 hash
  -- of its asset path, so every sample is known by name without picking one up first. '' = not confirmed in game yet:
  -- shown with the start of its id (2 characters, 3 if another known kind starts the same), like unlearned kinds,
  -- so the tester can say what it is - 0.5.20)
  ['2b5d3186ee3a4a84'] = '', ['c71c0c7b2e688b9b'] = '',                          -- bug egg / automaton super samples
  ['5016ee397fdcfb6c'] = '', ['d463836441cd0ba7'] = '', ['769533b3827352b5'] = '',   -- bug samples
  ['a2414ed6e129c19f'] = '',                                                     -- illuminate enemy sample
  ['b39fcf5c73d5c383'] = '', ['64b49b9d8a445266'] = '', ['ad972a2e815a49aa'] = '',   -- artifact, bio, E-710
  ['700e9500e95541bf'] = '', ['b4d6f2f83bde45a9'] = '', ['8208ea6cb095be54'] = '',   -- tech, crystal, mineral
  ['86f3cb87d97942b4'] = '', ['8379b174fa1fe9f0'] = '',                          -- plant, Super Earth intel
}
-- names of kinds the tester identified (shown in the learned file)
KNOWN_NAMES = { ['3015626aa69f8d4d'] = 'Hot Dog backpack', ['a1a026c8bb37a96e'] = 'Rover backpack',
  ['294eda665270ac42'] = 'common sample', ['4efcb7e844be9e93'] = 'common sample (2)', ['79ccffd281e3f3a9'] = 'ammo box',
  ['49119612eb284a48'] = 'resupply box', ['b4ca4c5b922f7965'] = 'stims box', ['cf1ad44dedd1f257'] = 'common sample (3)',
  ['b52beaae4f85c391'] = 'hellpod slide',
  ['97af34fbf093409c'] = 'grenade box', ['773c4184e4bad0df'] = 'medals', ['bd6f4de16b9aedcd'] = 'super credits',
  ['da3c547d0e0e442f'] = 'requisition slips', ['ca397a8610af550a'] = 'salute pod', ['59c5ca839449b379'] = 'jump pack',
  ['11c27d3babb38956'] = 'machine gun', ['80932fa0ed6901d3'] = 'expendable anti-tank (EAT)',
  ['255ebc5767d7ceec'] = 'guard dog backpack', ['3de2415ea33b6897'] = 'black box',
  ['beb2a0f09e36bf72'] = 'common sample (4)', ['defe062c2567c23d'] = 'rare sample', ['bd30758426ed2566'] = 'rare sample (2)',
  ['9d4935fa69b6b41a'] = 'super sample', ['3828e2051aa9e897'] = 'spear gun',
  ['a6a735accb4a327f'] = 'Stalwart', ['2152d5147b0ac418'] = 'heavy machine gun',
  ['b7cd35e0edc15cd7'] = 'heavy machine gun magazine', ['a9936cbe561e8180'] = 'sample container (likely)',
  ['8a25a08b7d4a2653'] = 'sample container (maybe)', ['1c8764d62e12925a'] = 'PDA',
  ['2b5d3186ee3a4a84'] = 'super sample (bug egg)', ['c71c0c7b2e688b9b'] = 'super sample (automaton)',
  ['5016ee397fdcfb6c'] = 'bug sample', ['d463836441cd0ba7'] = 'bug enemy sample', ['769533b3827352b5'] = 'bug intel sample',
  ['a2414ed6e129c19f'] = 'illuminate enemy sample', ['b39fcf5c73d5c383'] = 'artifact sample', ['64b49b9d8a445266'] = 'bio sample',
  ['ad972a2e815a49aa'] = 'E-710 crystal sample', ['700e9500e95541bf'] = 'tech sample', ['b4d6f2f83bde45a9'] = 'crystal sample',
  ['8208ea6cb095be54'] = 'mineral sample', ['86f3cb87d97942b4'] = 'plant sample', ['8379b174fa1fe9f0'] = 'Super Earth intel sample' }
-- (learned by mistake in 0.5.3: a hellpod lid, kicked as an item was picked up) never icons
local ICON_NEVER = { ['24c8eaf5c4695696'] = true,    -- a hellpod lid (0.5.3)
  ['6159443b7701923b'] = true, ['44fbf698caf309d7'] = true,   -- learned as a mission unloaded after a press (0.5.37)
  ['620769fb47f74906'] = true,                          -- parts that come and go on you when you climb (0.5.7)
  ['16f397ca5f51f271'] = true,                          -- the stratagem ball in your hand (0.5.6)
  ['642f2be0417d0beb'] = true,                          -- a small part of the sniper rifle (0.5.9)
  ['986e6696b34b8902'] = true,                          -- another small part on your gear (0.5.10)
  ['ca397a8610af550a'] = true,                          -- the salute pod: the tester asked for it to go (0.5.10)
  ['9d81323b153dc429'] = true,                          -- the machine gun's magazine (tester: "9D", 0.5.11)
  -- (0.5.12 test) the dogs themselves (only their backpacks are pickups), and things the tester asked to go
  ['5beec97f4c7f4ae9'] = true,                          -- the laser guard dog itself ("5B")
  ['bfc3a108c853a738'] = true,                          -- the guard dog itself ("BF")
  ['cbce5f5f0310ef15'] = true,                          -- "CB" (tester: get rid of it)
  -- (0.5.53: e85e623f93f96fb3, the shovel "E8" = the G-72 Entrenchment Tool: marked again, support weapons)
  ['54464fa4ad6f15df'] = true,                          -- "544", a flat plane seen from a mech (0.5.54, tester)
  ['7bad9494107a4e9b'] = true,                          -- "7BA", a flat plane (0.5.54, tester)
  ['1fa1f596769225c2'] = true,                          -- "1F", something on the tank (0.5.55, tester)
  ['cc102a849e8930ef'] = true,                          -- "CC1", a crate (1.0.3, tester)
  ['5052ec6a928ccf1a'] = true,                          -- "505", part of a hellpod (1.0.4, tester; from old learning)
  ['fdfade29ae5fe1d0'] = true,                          -- "FDF", an Illuminate explosive barrel (1.0.4, tester)
  ['a486599ab9b206eb'] = true,                          -- "A48", something under the map (1.0.4, tester)
  ['d30eba409246af45'] = true,                          -- "D30", part of a bug (1.0.4, tester)
  ['a1dcb54f6998da65'] = true,                          -- "A1D", 0.5 m cube at your hand with the laser cannon: its heatsink, probably (1.0.4, tester)
  ['ca4a3eeb62f8b328'] = true,                          -- "CA4", something outside the Super Destroyer, in space (1.0.5, tester)
  ['48fd06b465e8b681'] = true,                          -- "48", the Spear's rocket (1.0.6, tester)
  ['269d84708b7d5206'] = true,                          -- "269" (0.5.55, tester)
  ['0ec5ef9ec5cbd1b2'] = true,                          -- "0EC", the break-action shotgun's shells (0.5.55, tester)
  ['2d1636f2ee8a6306'] = true,                          -- "2D" (tester: get rid of it)
  ['14368dc8784220b0'] = true,                          -- the tester's grenade ("14")
  ['7cae1be9dbd3a56d'] = true,                          -- "7C" (1.1.1, tester: can go)
  ['d0cf4d493ca08bed'] = true,                          -- "D0", a weapon on you, marked by looking (1.1.3, tester: can go)
  ['a9007c3b147b8abf'] = true,                          -- "A90", something on the Super Destroyer (1.1.1, tester)
  ['412d4da144cc6f8b'] = true,                          -- a shelf ("41")
  ['4c85a87f5e20b764'] = true,                          -- "4C", on the Super Destroyer, marked by mistake (1.1.1, tester)
  ['1b798f4f99a0b8c8'] = true,                          -- "1B", on the Super Destroyer (1.1.1, tester)
  ['73a5ecad32ba599b'] = true,                          -- the Stalwart's magazine ("73")
  ['404214812ba6400c'] = true,                          -- an Apex magazine ("40", 1.0.7, tester)
  ['40ae90fff236865b'] = true,                          -- a plate of a Helldiver's own body ("40", marked under your feet)
  ['d40f23a128bd988d'] = true,                          -- another part of a Helldiver's own body
  ['53991ea73dcc45a8'] = true,                          -- something that goes about with you (0.5.15 took it for the
                                                        -- sample container: "SMP" floated in front of your face)
  -- (0.5.26: the black box is back - the tester wants every group marked, mission items can be switched off)
  ['b7cd35e0edc15cd7'] = true,                          -- the heavy machine gun's magazine (it sits on the gun)
  ['add299f56916ae1f'] = true,
  ['57e8613ca7c32f2a'] = true,                          -- a crate ("57", tester: get rid of it, 0.5.29)                          -- an explosive fuel barrel ("ADD", tester: get rid of it, 0.5.27)
  ['b52beaae4f85c391'] = true,                          -- the hellpod slide: the hellpod itself is marked now (POD, 0.5.27)
  ['1c8764d62e12925a'] = true,
  ['29ae906ea485a7fa'] = true,
  ['a83587cbff25c79e'] = true, ['e405918464bcdb07'] = true,
  ['8ff5ce215c0fddb9'] = true,                          -- a cardboard box ("8F", tester: can go, 0.5.50)
  ['d697c8a5c45e1a0e'] = true,                          -- marked on a charger ("D69", an enemy's part, 0.5.50)
  ['4ffb842ce1093f3f'] = true,                          -- a pistol's magazine on the ground ("4FF", 0.5.51)
  ['57db57121f3e7ed2'] = true }                         -- the broadcast tower's head (an aim target, 0.5.51)    -- bug hole, illegal broadcast (F11 for Enemy Distance)                         -- the Grenadier Battlement ("29A", F11 by the tester, 0.5.42)                         -- the PDA on every Helldiver's body (data file: next to the
                                                        -- sample container)
-- never a guard dog backpack (0.5.12 took a hidden jump pack for one: something shrunk sat on it)
local DOG_NEVER = { ['59c5ca839449b379'] = true,      -- the jump pack
  ['e8d5f49ad7780e54'] = true,                          -- the Epoch (0.5.54: tester's log 17:10:51 took it for a dog backpack)
  ['5ec80f4f1cdb66cf'] = true,                          -- the hover pack (0.5.54: log 17:48:53, the same)
  ['b7cd35e0edc15cd7'] = true }                         -- the heavy machine gun (0.5.14 took it for a dog backpack)
-- (0.5.26: every pickup and carryable in the game, read from data/game/generated_entities.dl_bin - see the handoff;
-- unit kinds, grouped. "kind:LABEL" gives a label; others keep their ICON_BUILTIN label or show the start of their id)
local ICON_GROUPS = {
  { 'samples', [[86f3cb87d97942b4:CS 9d4935fa69b6b41a:SS 64b49b9d8a445266:CS 8208ea6cb095be54:RS 294eda665270ac42:CS b39fcf5c73d5c383:CS 307e09e7698881ba:CS cf1ad44dedd1f257:CS ca9803f70cca1486:CS 700e9500e95541bf:CS 5016ee397fdcfb6c:CS e4eeb96023df6a99:CS bc9b4f730f0c9438:CS a2414ed6e129c19f:CS defe062c2567c23d:RS 4efcb7e844be9e93:CS bd30758426ed2566:RS beb2a0f09e36bf72:CS ad972a2e815a49aa:RS b4d6f2f83bde45a9:SS d463836441cd0ba7:CS 769533b3827352b5 cd0486d2baf5429e 8379b174fa1fe9f0]] },
  { 'boxes', [[97af34fbf093409c b4ca4c5b922f7965 79ccffd281e3f3a9 49119612eb284a48]] },
  { 'currency', [[397d857d17d57455 da3c547d0e0e442f 773c4184e4bad0df bd6f4de16b9aedcd 30212b6e5858aeef]] },
  { 'support', [[a6a735accb4a327f 39ab99895147a3bf 6cfcc7f8801a0266 52071f49263415e4 d54b9505c0f72873 a8cffb316f0b5c5f 26e40437ea275296 9f80d67a12a7e40f 43a58cb89cfa197c 80932fa0ed6901d3 35a61296619cc47e 3828e2051aa9e897 02eecd0b1fa49630 43b2d7766120203b e8d5f49ad7780e54 7617642765ac38c7 88c2d09ad85a7c9f 96de9cd50f7306e6 64cdb52aca152be1 51f50d6321f52f3d 25aa2fd4643cf4ee 78a8185f63a70795 b814eece17533bc4 b16c9d490aa59b77 fe3b29b2cfa63f9b b2b5e0d185605f9e cc786f6491fe7e65 11c27d3babb38956 89c5493e08ca4207 27ee1ed8f6fb6356 2e9d0bdc48b09e60 2152d5147b0ac418 73d84eaae8c75342 9f27e0579375b865 5990123d142b16cb]] },
  { 'packs', [[0a55e504092b981d 056de1c5e21e723e b49756795d9b0e68 557ea199f0713919 8ec3026b5f2e579a e60ae045e0090f4c 5ec80f4f1cdb66cf bb4b15b588f974fd 4ef9a47109239a58 255ebc5767d7ceec 5f9aeac72b738298 96dfc6542aa22980 12c8d71ac3897a5c 59c5ca839449b379 a4e796f84801b40a 0949eeb3dc920324 9ace8638421abc8e c28da712b12e3dfa 35f50dec0ec647c6 a1a026c8bb37a96e 3015626aa69f8d4d 43eb1c3c1a1860e0 e75cd68e858a12ac bffcb4cd971a8eda 2a18f81c44a26771 967ed15e0bae363b f5c67aed5cb5aca0 b8feb0cc191c1ef3]] },
  { 'mission', [[3e993c23a25e6b88 43ec60f66e7e046b 4aff102712823c1e c97a2e50e33a33a9 b663751eb459d242 9e0e5e86a44c62a1 9ea89ceea6f8e766 6c62e2e25e084083 f41432892465c5fd 3de2415ea33b6897 705b0136a9a9d73a 90001feac563d6a1 15e2a2b11ba78c5a 2d3bc1683a54298d 0dc9084e50c051f3 58d1655e5a32c274 2553aec0eb6547ee 372481e910c05a76 677f2a846800309a 015df1d36234b138 0e4e0a4947d5bfbe 19ec43eff0ef043f 54d1de83c7b4d84e d8110093e04399e1 df3c4f91e298bfa4 206ac4aff536b8ff fdfade29ae5fe1d0 db59777f0abaf6af add299f56916ae1f 29d0a1dfb5fd811f 2f66de5b9c9ba08e f48e9dec9cc20d8a a9936cbe561e8180 8a25a08b7d4a2653 c71c0c7b2e688b9b 2b5d3186ee3a4a84 d616d0bddb1be7dc]] },
  { 'other', [[d30eba409246af45 3b8d16c646a729a8 7cae1be9dbd3a56d d697c8a5c45e1a0e db2b369fd0f7f835 08886d27a6f6db8c c5bcbc1f64b68b9c a486599ab9b206eb 269d84708b7d5206 b52beaae4f85c391]] },
  { 'weapons', [[11ec8e2296a3d662 02cd7321cd8445f5 f49227a0630a3f7f fd91a6b676a254e0 46183b50961d1328 bde1f2534280300d 9eb160830321bfd6 05d8d8c073b9d502 cf8934ff6567a42d b80951732a5f58f4 4fb0f8c02f55c82b 72170a55a1f37ff1 0c197bbd8d2c725b eaacabbfec7bc08d 84354339522c932d e91f569c2ad8af01 c5793b23852109f0 52e4334e6a128caf c4232a0e62166d91 6e68194b95d60145 076dd5d4f4360204 41f2def484634b59 5fecab819f96a3e8 3c86e871923f3970 6bcc9becd1716045 9571ca51f0daf35b a32621e3bde13379 7e1f76163c667e4b dcd1c835407ef7ba 4e4a613eb9bf5c24 416d053372c4e433 c85f576d5e086147 aa69a60d74a3ec54 e85e623f93f96fb3 14d5d4506056c7a4 c780bcd79547da0f a7ee1ebf58fcdf1f d323de60855898ac 7e3145a5baa4b948 295beb26dc4f8ff1 186ea95de7306b1a a8a91eb54892b6b2 2b28e17ffed05f7c d6b1fb05b9109353 80f1a156d9fa1e36 a7f1620602b19808 0f83639ab8c86165 94bd931b5fb4ee95 90ddc374f4e3d756 03e67a19b07c6523 006e44327bb953fe 5f3ec9bda2bd8553 bf4cfd2aeabfb5a4 0b882808c6f498e8 c6cba4152177ddc5 c12a34f375bd5a87 5beec97f4c7f4ae9 be70ee0d8d44028e ab2a2b390c539f18 ce063aa33d95a812 7b06196e90154c88 75816077c139c850 41eac4a03987faa0 b9c209b4f99b5335 3f92ba65ef65cca9 4dbd74f49c8ffc13 e3b6aedd07fcb464 53eebe75cd6e26df f6f7c7d65537a580 eea5e3cef1e12c14 bc29613666df696b 1abbff60d26ba391 6228d0242bde56b6 4ba41b6f9f405cc2 968211c0033dce64 f992ce97577c8a7f cdf28be026bb7d84 8a307bd1811a5fe9 a955c4ea6f6d4203 30061f91af477f5e 8645f167b3c813a2 72fe4b13f726c344 792d5d2a340fd6e6 1a437158e1b8d2a1 708ea298c82093d0 e5796355a8fd67e0 027dec442cc26a90 fcd8a6e67eac635a 4d58c77087b774c5 e6d932be83729076 efdcef306cea63fe 3575aabc5f1f9326 7b75e5132ffd4ca6 b0f1b354ba1d38d8 dbb6c961c59fadc1 8d3d52a3b2f19402 689bad357793c990 8dc91f277c6096ee 05e4e5c2db6e44a2 f0338468dcdb6a6c]] },
}
local DATA_NAMES = {
  ['02eecd0b1fa49630'] = 'grenade launcher', ['05e4e5c2db6e44a2'] = 'standard pistol', ['11c27d3babb38956'] = 'MG',
  ['206ac4aff536b8ff'] = 'communications relay', ['255ebc5767d7ceec'] = 'guard dog pack', ['25aa2fd4643cf4ee'] = 'faf missile launcher',
  ['27ee1ed8f6fb6356'] = 'laser rifle', ['2b5d3186ee3a4a84'] = 'bug egg super', ['2e9d0bdc48b09e60'] = 'railgun',
  ['3015626aa69f8d4d'] = 'hot dog pack', ['372481e910c05a76'] = 'shoulder mounted camera', ['3828e2051aa9e897'] = 'spear gun',
  ['39ab99895147a3bf'] = 'flamethrower', ['3de2415ea33b6897'] = 'black box', ['41eac4a03987faa0'] = 'pump shotgun',
  ['41f2def484634b59'] = 'sniper(user)', ['43ec60f66e7e046b'] = 'cy chemicals backpack', ['4d58c77087b774c5'] = 'pistol',
  ['5016ee397fdcfb6c'] = 'bug sample', ['52071f49263415e4'] = 'shotgun doublebarrel', ['59c5ca839449b379'] = 'jump pack',
  ['64b49b9d8a445266'] = 'bio sample', ['700e9500e95541bf'] = 'tech sample', ['769533b3827352b5'] = 'bug intel sample',
  ['773c4184e4bad0df'] = 'medals', ['79ccffd281e3f3a9'] = 'ammo box', ['80932fa0ed6901d3'] = 'EAT',
  ['8208ea6cb095be54'] = 'mineral sample', ['8379b174fa1fe9f0'] = 'se intel sample', ['86f3cb87d97942b4'] = 'plant sample',
  ['89c5493e08ca4207'] = 'anti-materiel', ['967ed15e0bae363b'] = 'ballistic shield', ['968211c0033dce64'] = 'assault rifle',
  ['96de9cd50f7306e6'] = 'arc thrower', ['97af34fbf093409c'] = 'grenade box', ['9ea89ceea6f8e766'] = 'bug larva container backpack',
  ['9f80d67a12a7e40f'] = 'recoilless rifle', ['a1a026c8bb37a96e'] = 'rover pack', ['a2414ed6e129c19f'] = 'illuminate enemy sample',
  ['a6a735accb4a327f'] = 'Stalwart', ['a8cffb316f0b5c5f'] = 'automatic cannon', ['ad972a2e815a49aa'] = 'crystalized e710 sample',
  ['add299f56916ae1f'] = 'habs barrel fuel', ['b39fcf5c73d5c383'] = 'artifact sample', ['b4ca4c5b922f7965'] = 'stims box',
  ['b4d6f2f83bde45a9'] = 'crystal sample', ['b663751eb459d242'] = 'il artifact', ['bd6f4de16b9aedcd'] = 'super credits',
  ['c12a34f375bd5a87'] = 'assault shotgun incendiary', ['c71c0c7b2e688b9b'] = 'automaton super sample', ['d463836441cd0ba7'] = 'bug enemy sample',
  ['d54b9505c0f72873'] = 'laser cannon', ['da3c547d0e0e442f'] = 'requisition', ['db59777f0abaf6af'] = 'cargo container',
  ['df3c4f91e298bfa4'] = 'central core drill', ['eea5e3cef1e12c14'] = 'plasma rifle', ['f41432892465c5fd'] = 'carry data',
  ['f48e9dec9cc20d8a'] = 'launch codes',
}
local ICON_GROUP = {}                                    -- kind -> group (the Icons: ... options switch them)
for _, grp in ipairs(ICON_GROUPS) do
  for item in string.gmatch(grp[2], '%S+') do
    local k, lab = string.match(item, '^(%x+):?(%w*)$')
    if k and not ICON_NEVER[k] then
      ICON_GROUP[k] = grp[1]
      if ICON_BUILTIN[k] == nil or (lab ~= '' and ICON_BUILTIN[k] == '') then ICON_BUILTIN[k] = lab end
      if not KNOWN_NAMES[k] and DATA_NAMES[k] then KNOWN_NAMES[k] = DATA_NAMES[k] end
    end
  end
end
-- (0.5.27: the tester's catalogue of the support weapons and backpacks they own, from the id labels in game)
local TESTER_LABELS = {
  { 'a9936cbe561e8180', 'SMP', 'sample container' },
  { 'f48e9dec9cc20d8a', 'LC', 'launch codes (ICBM mission objective)' },   -- (1.1.1, the tester: was F48)
  { 'c28da712b12e3dfa', 'K9', 'K-9 guard dog' },                         -- (1.1.1, the tester: was C2)
  { '52071f49263415e4', 'BAS', 'break-action shotgun' },
  { 'e85e623f93f96fb3', 'ENT', 'G-72 Entrenchment Tool' },
  { 'a20683199dfc19e8', 'LUR', 'lure mine' },
  { '43a58cb89cfa197c', 'MXG', 'maxigun' },
  { 'b0f1b354ba1d38d8', 'FLG', 'One True Flag' },      -- (1.0.4, the tester: a support weapon; seen in your hands 16:04)
  { '056de1c5e21e723e', 'MXB', 'maxigun backpack' },
  { '39ab99895147a3bf', 'FLM', 'flamethrower' },
  { '2e9d0bdc48b09e60', 'RG', 'railgun' },
  { '73d84eaae8c75342', 'LN', 'las nova (likely - read as 63)' },
  { '89c5493e08ca4207', 'AMR', 'anti-materiel rifle' },
  { 'e8d5f49ad7780e54', 'EPC', 'Epoch' },
  { '02eecd0b1fa49630', 'GL', 'grenade launcher' },
  { '6cfcc7f8801a0266', 'MLT', 'meltagun' },
  { 'd54b9505c0f72873', 'LC', 'laser cannon' },
  { '35a61296619cc47e', 'QC', 'quasar cannon' },
  { '96de9cd50f7306e6', 'ARC', 'arc thrower' },
  { '583ecde0d7718126', 'POD', 'hellpod' },
  { '5990123d142b16cb', 'CMD', 'Commando' },
  { '7617642765ac38c7', 'LEV', 'Leveller' },
  { 'b2b5e0d185605f9e', 'NAP', 'expendable napalm' },
  { '64cdb52aca152be1', 'SILO', 'Solo Silo remote' },
  { 'b16c9d490aa59b77', 'BS', 'Bullet Storm' },
  { 'a8cffb316f0b5c5f', 'AC', 'autocannon' },
  { 'e60ae045e0090f4c', 'ACB', 'autocannon backpack' },
  { '26e40437ea275296', 'ABL', 'airburst rocket launcher' },
  { 'e75cd68e858a12ac', 'ABB', 'airburst rocket backpack' },
  { '25aa2fd4643cf4ee', 'SPR', 'Spear' },
  { '8ec3026b5f2e579a', 'SPB', 'Spear backpack' },
  { 'cc786f6491fe7e65', 'WSP', 'W.A.S.P. launcher' },
  { 'b8feb0cc191c1ef3', 'WSB', 'W.A.S.P. backpack' },
  { '88c2d09ad85a7c9f', 'BGL', 'belt-fed grenade launcher' },
  { 'bb4b15b588f974fd', 'BGB', 'belt-fed grenade launcher backpack' },
  { '9f80d67a12a7e40f', 'RR', 'recoilless rifle' },
  { '96dfc6542aa22980', 'RRB', 'recoilless rifle backpack' },
  { '4ef9a47109239a58', 'SUP', 'supply pack' },
  { '5ec80f4f1cdb66cf', 'HOV', 'hover pack' },
  { '12c8d71ac3897a5c', 'SHG', 'shield generator pack' },
  { 'a4e796f84801b40a', 'DSH', 'directional shield' },
  { '967ed15e0bae363b', 'BSH', 'ballistic shield' },
  { 'b814eece17533bc4', 'APX', 'Apex' },
  { '0949eeb3dc920324', 'APB', 'Apex backpack' },
  { '57e8613ca7c32f2a', '', 'a crate (tester: seems to be)' },
  { '5f3ec9bda2bd8553', 'BH', 'Breaching Hammer' },
  { 'c0b4502e67c7c867', 'CAL', 'caltrops mine' },
  { 'ee89cc10d80b6afb', 'APM', 'anti-personnel mine' },
  { 'e49a5ae078aad407', 'INC', 'incendiary mine' },
  { '693028644d27ffef', 'GAS', 'gas mine' },
  { '032489cf1d439bba', 'ATM', 'anti-tank mine' },
  { '27ee1ed8f6fb6356', 'SCY', 'LAS-5 Scythe' },
  { 'c85f576d5e086147', 'SAI', 'Sai' },
  -- (0.5.41, the tester's notes from 2026-10-31 / 11-01)
  { 'b49756795d9b0e68', 'WRP', 'warp pack' },
  { '78a8185f63a70795', 'CRM', 'Cremator' },
  { '43eb1c3c1a1860e0', 'CRB', 'Cremator backpack' },
  { '4aff102712823c1e', 'FUS', 'fusion battery (mission)' },
  { 'db59777f0abaf6af', 'CRG', 'cargo container (mission)' },
  { '0dc9084e50c051f3', 'PLT', 'platinum (mission)' },
  { '9ea89ceea6f8e766', 'SPC', 'specimen container (mission)' },
  { '90001feac563d6a1', 'SPC', 'specimen case (mission)' },   -- (1.0.9: the tester - it showed as 900)
  { '8a25a08b7d4a2653', 'OBJ', 'mining site coordinates / keycard (mission)' },
  { '58d1655e5a32c274', 'ANP', 'SEAF artillery shell: napalm (mission)' },
  { '677f2a846800309a', 'AEX', 'SEAF artillery shell: explosive (mission)' },
  { 'c97a2e50e33a33a9', 'AHY', 'SEAF artillery shell: high-yield explosive (mission)' },
  { 'd8110093e04399e1', 'AST', 'SEAF artillery shell: static field (mission)' },
  { '54d1de83c7b4d84e', 'ASM', 'SEAF artillery shell: smoke (mission)' },
  { '2b5d3186ee3a4a84', 'EGG', 'egg sample' },
  { '2553aec0eb6547ee', 'AMN', 'SEAF artillery shell: mini nuke (mission)' },
  { '372481e910c05a76', 'CAM', 'tactical video camera (mission)' },
  { '9ace8638421abc8e', 'HB', 'portable hellbomb' },
  { 'fe3b29b2cfa63f9b', 'DES', 'De-Escalator' },
  { 'bffcb4cd971a8eda', 'DB', 'Dog Breath (gas guard dog backpack)' },
  { 'bf4cfd2aeabfb5a4', 'DEF', 'defoliation tool' },
  { 'ee4c107b941ab7f4', 'MEL', 'melta mine' },
  { '2a18f81c44a26771', 'C4', 'C4 pack' },              -- (1.0.5, the tester: the backpack, "2A")
  { '51f50d6321f52f3d', 'C4R', 'C4 remote' },           -- (1.0.5, the tester: its remote, "51")
  { 'f41432892465c5fd', 'SSD', 'SSSD drive (mission)' },  -- (1.0.7, the tester: "F41")
  { '43b2d7766120203b', 'STR', 'steriliser' },          -- (1.0.7, the tester: "43B")
}
ICON_GROUP['2b5d3186ee3a4a84'] = 'samples'   -- (0.5.41: the tester calls it a sample)
for _, t in ipairs(TESTER_LABELS) do
  if t[2] ~= '' then ICON_BUILTIN[t[1]] = t[2] end
  KNOWN_NAMES[t[1]] = t[3]
end
ICON_GROUP['583ecde0d7718126'] = ICON_GROUP['583ecde0d7718126'] or 'other'   -- (hellpods: learned by the tester)
ICON_GROUP['5f3ec9bda2bd8553'] = 'support'   -- (0.5.28: the Breaching Hammer - the data lists it with the primaries)
for _, k in ipairs({ 'c0b4502e67c7c867', 'ee89cc10d80b6afb', 'e49a5ae078aad407', '693028644d27ffef', '032489cf1d439bba' }) do
  ICON_GROUP[k] = 'mines'                     -- (0.5.31-0.5.33: mines, found by the tester with F11)
end
ICON_GROUP['27ee1ed8f6fb6356'] = 'weapons'   -- (0.5.31: the Scythe is a primary; the data lists it as support)
ICON_GROUP['bf4cfd2aeabfb5a4'] = 'support'   -- (0.5.51: the defoliation tool - listed with the primaries)
ICON_GROUP['b0f1b354ba1d38d8'] = 'support'   -- (1.0.4: the One True Flag - the game data lists it with the primaries)
ICON_GROUP['ee4c107b941ab7f4'] = 'mines'     -- (0.5.51: the melta mine, F11 by the tester)
ICON_GROUP['a20683199dfc19e8'] = 'mines'     -- (0.5.57: the lure mine, F11 by the tester)
ICON_GROUP['e85e623f93f96fb3'] = 'support'   -- (0.5.53: the Entrenchment Tool - the data lists it with the primaries)
ICON_GROUP['a9936cbe561e8180'] = 'samples'   -- (0.5.52: the sample container goes with the samples - tester)
-- (0.5.47-0.5.50) the game's own icons (archives 4c2203529ff1a9c4 and b7af4addc957ce21, made into rectangles by
-- tools/icons/gen_lua.py): n cells square, o = dark outline, a = gold, b = white; x, y, w, h from the top left
local ICON_ART = {
  a102 = { n = 24, o = {6,2,1,1,8,2,8,1,5,3,12,1,5,4,13,1,6,5,1,1,8,5,9,1,5,6,13,2,6,8,1,1,8,8,9,1,5,9,13,2,6,11,1,1,8,11,9,1,1,13,15,1,0,14,23,1,0,15,24,1,0,16,23,1,1,17,17,1,4,18,14,1,8,19,6,1,15,19,4,1,9,20,4,1,16,20,3,1,17,21,1,1}, a = {1,14,15,1,1,15,22,1,1,16,17,1,4,17,4,1,9,17,6,1,16,17,1,2,9,18,5,1,9,19,4,1,16,19,2,1,17,20,1,1}, b = {6,3,1,2,8,3,8,1,8,4,9,1,6,6,1,2,8,6,9,2,6,9,1,2,8,9,9,2} },
  a106 = { n = 24, o = {11,1,12,1,10,2,14,2,11,4,12,1,4,5,1,1,6,5,1,1,10,5,14,2,2,6,7,1,1,7,23,2,1,9,4,1,6,9,18,1,2,10,2,1,5,10,4,1,10,10,14,1,4,11,20,1,5,12,4,2,10,12,14,2,4,14,20,4,4,18,19,1,5,19,4,2,10,19,12,1,10,20,4,1,4,21,11,1,5,22,4,1,10,22,4,1}, a = {11,2,12,2,12,4,10,1,11,5,1,1,13,5,8,1,22,5,1,1,11,6,2,1,21,6,2,1,11,7,4,2,16,7,2,2,19,7,4,2,11,9,5,1,18,9,5,1,14,10,9,8,14,18,8,1}, b = {4,6,1,1,6,6,1,1,2,7,1,1,4,7,5,1,2,8,3,1,6,8,3,1,2,9,2,1,7,9,2,1,5,11,4,1,10,11,3,1,5,14,4,5,10,14,3,1,10,15,4,4,5,21,4,1,10,21,4,1} },
  a110 = { n = 24, o = {8,3,8,1,7,4,10,1,8,5,8,2,7,7,10,1,8,8,8,1,7,9,10,1,8,10,8,1,9,11,6,1,1,13,15,1,0,14,23,1,0,15,24,2,0,17,23,1,1,18,4,1,6,18,10,1,6,19,4,1,12,19,3,1,7,20,2,1}, a = {1,14,15,1,1,15,22,2,1,17,4,1,8,17,8,1,7,18,2,2,12,18,3,1}, b = {8,4,8,1,9,5,6,1,9,6,5,1,8,7,8,1,8,9,8,1,9,10,6,1} },
  a144 = { n = 24, o = {11,2,1,1,10,3,3,1,10,4,4,1,10,5,5,1,9,6,6,1,8,7,8,1,8,8,9,2,9,10,7,1,10,11,5,1,11,12,1,1,13,12,1,1,1,14,21,1,0,15,23,1,0,16,24,1,0,17,23,1,1,18,2,1,4,18,1,1,9,18,8,1,9,19,7,1,9,20,6,1,10,21,3,1}, a = {1,15,21,1,1,16,2,2,4,16,19,1,4,17,1,1,9,17,1,1,12,17,4,1,10,18,6,1,10,19,5,1,10,20,3,1}, b = {11,3,1,1,11,4,2,1,11,5,3,1,10,6,4,1,9,7,6,1,9,8,3,1,13,8,3,2,9,9,2,1,10,10,2,1,13,10,2,1,11,11,1,1,13,11,1,1} },
  a164 = { n = 24, o = {15,3,1,1,20,3,1,1,14,4,3,1,19,4,3,1,14,5,7,1,6,6,1,1,15,6,6,1,4,7,5,1,16,7,4,1,2,8,8,1,14,8,8,1,1,9,10,1,13,9,5,1,19,9,4,1,0,10,12,1,13,10,10,1,1,11,16,1,19,11,5,1,2,12,9,1,13,12,2,1,21,12,2,1,18,13,2,1,17,14,4,2,3,16,18,1,2,17,19,1,3,18,18,1,17,19,4,2,18,21,2,1}, a = {18,14,2,2,17,16,3,1,3,17,17,1,17,18,3,1,18,19,2,2}, b = {15,4,1,1,20,4,1,1,15,5,2,1,19,5,1,1,16,6,1,1,18,6,2,1,6,7,1,2,17,7,2,1,4,8,1,1,8,8,1,1,16,8,2,1,19,8,1,1,2,9,1,1,4,9,5,1,14,9,2,1,20,9,2,1,1,10,10,1,14,10,3,1,19,10,3,1,2,11,9,1,13,11,2,1,21,11,2,1} },
  a171 = { n = 24, o = {10,0,4,1,9,1,6,1,8,2,8,1,7,3,10,1,6,4,12,1,5,5,14,2,4,7,16,2,3,9,18,8,3,17,17,1,4,18,16,2,5,20,14,1,6,21,12,1,7,22,10,1,9,23,6,1}, a = {10,1,4,1,9,2,6,1,8,3,8,1,7,4,10,1,6,5,12,2,5,7,14,2,4,9,16,8,4,17,15,1,5,18,14,2,6,20,12,1,7,21,10,1,9,22,6,1}, b = {} },
  a19 = { n = 24, o = {5,0,14,1,4,1,16,3,5,4,14,1,4,5,16,6,5,11,14,1,4,12,16,7,5,19,14,2,6,21,12,1,7,22,10,1,9,23,6,1}, a = {5,1,14,3,7,4,10,1,5,5,1,1,8,5,8,1,18,5,1,1,5,6,3,1,16,6,3,1,5,7,14,1,5,8,3,1,16,8,3,1,5,9,2,1,17,9,2,1,5,10,1,1,18,10,1,1}, b = {10,8,4,1,8,9,2,1,14,9,2,1,7,10,1,1,9,10,6,1,16,10,1,1,6,11,1,1,8,11,8,1,17,11,1,1,5,12,1,2,7,12,10,1,18,12,1,2,7,13,2,1,16,13,1,1,5,14,14,1,5,15,4,1,15,15,4,1,5,16,14,1,5,17,5,1,14,17,5,1,5,18,1,1,7,18,2,1,15,18,2,1,18,18,1,1,6,19,1,1,8,19,8,1,17,19,1,1,6,20,2,1,9,20,6,1,16,20,2,1,7,21,2,1,11,21,2,1,15,21,2,1,9,22,6,1} },
  a193 = { n = 24, o = {10,1,13,1,9,2,15,2,10,4,14,1,10,5,13,1,9,6,15,2,2,8,22,1,1,9,23,1,0,10,24,8,0,18,23,1,1,19,11,1,13,19,9,1,2,20,9,1,4,21,5,1,5,22,3,1}, a = {10,2,13,2,11,4,12,1,12,5,10,1,10,6,2,1,22,6,1,1,10,7,5,1,16,7,2,2,19,7,4,3,11,8,4,1,13,9,2,1,13,10,10,8,13,18,9,1}, b = {2,9,9,1,1,10,11,1,1,11,4,1,8,11,4,1,1,12,2,1,4,12,5,1,10,12,2,1,1,13,11,3,1,16,4,1,8,16,4,1,1,17,5,1,7,17,5,1,1,18,11,1,2,19,9,1,4,20,5,1,5,21,3,1} },
  a196 = { n = 24, o = {11,1,6,1,9,2,9,1,6,3,13,1,5,4,14,1,6,5,8,1,15,5,4,2,7,6,7,1,9,7,9,1,10,8,7,1,14,9,2,1,12,12,1,1,14,12,6,1,1,13,20,1,0,14,23,1,0,15,24,1,0,16,23,2,1,18,21,1,3,19,5,1,9,19,10,1,5,20,3,2,10,20,9,1,10,21,6,1,17,21,1,1,6,22,1,1,11,22,4,1}, a = {12,13,1,1,14,13,6,1,1,14,20,1,1,15,22,1,1,16,21,2,3,18,5,1,9,18,7,1,17,18,2,1,5,19,2,1,12,19,2,1,15,19,1,1,17,19,1,2,6,20,1,2,11,20,2,1,14,20,1,1,11,21,4,1}, b = {11,2,6,1,9,3,4,1,17,3,1,4,6,4,7,1,15,4,1,1,7,5,6,1,9,6,4,1,10,7,4,1,15,7,2,1,14,8,2,1} },
  a203 = { n = 24, o = {10,1,13,1,9,2,15,2,10,4,14,1,10,5,13,1,9,6,15,2,2,8,22,1,1,9,23,1,0,10,24,8,0,18,23,1,1,19,11,1,13,19,9,1,2,20,9,1,4,21,5,1,5,22,3,1}, a = {10,2,13,2,11,4,12,1,12,5,10,1,10,6,2,1,22,6,1,1,10,7,5,1,16,7,2,2,19,7,4,3,11,8,4,1,13,9,2,1,13,10,10,8,13,18,9,1}, b = {2,9,9,1,1,10,11,3,1,13,3,5,5,13,1,5,7,13,1,5,9,13,3,5,1,18,11,1,2,19,9,1,4,20,5,1,5,21,3,1} },
  a207 = { n = 24, o = {9,1,1,1,14,1,1,1,8,2,3,1,13,2,3,1,8,3,8,2,9,5,6,1,8,6,1,1,10,6,4,1,15,6,1,1,7,7,10,1,6,8,6,1,13,8,5,1,7,9,10,1,6,10,5,1,13,10,5,1,7,11,3,1,14,11,3,1,1,12,21,1,0,13,23,1,1,14,21,1,14,15,8,7,15,22,6,1}, a = {1,13,21,1,15,14,6,8}, b = {9,2,1,1,14,2,1,1,9,3,2,2,13,3,2,2,11,5,3,1,11,6,2,1,8,7,1,1,10,7,2,1,13,7,1,1,15,7,1,1,7,8,3,1,14,8,3,1,8,9,3,1,13,9,3,1,7,10,3,1,14,10,3,1} },
  a208 = { n = 24, o = {19,0,4,1,18,1,6,4,3,2,1,1,2,3,3,1,2,4,4,1,2,5,16,1,19,5,4,1,3,6,16,1,20,6,2,1,2,7,18,3,3,10,16,1,2,11,5,1,2,12,4,1,3,13,2,1,14,14,6,1,5,15,16,1,1,16,20,1,0,17,22,2,1,19,20,1,5,20,15,1,8,21,10,1,9,22,4,1,14,22,1,1,16,22,1,1,10,23,1,1}, a = {19,1,4,4,20,5,2,1,14,15,6,1,5,16,15,1,1,17,20,2,5,19,15,1,8,20,10,1,9,21,4,1,14,21,1,1,16,21,1,1,10,22,1,1}, b = {3,3,1,1,3,4,2,1,3,5,3,1,4,6,14,1,3,7,16,1,3,8,14,1,18,8,1,1,3,9,16,1,3,11,3,1,3,12,2,1} },
  a210 = { n = 24, o = {6,2,1,1,8,2,7,1,5,3,13,1,5,4,14,1,5,5,13,2,5,7,14,1,5,8,13,2,5,10,14,1,5,11,13,1,6,12,1,1,8,12,7,1,1,13,2,1,4,13,10,1,0,14,23,1,0,15,24,2,1,17,3,1,6,17,17,1,6,18,8,1,7,19,7,1,9,20,4,1,10,21,2,1}, a = {1,14,2,1,4,14,10,1,1,15,22,1,1,16,3,1,7,16,16,1,7,17,2,2,10,17,3,3,10,20,2,1}, b = {6,3,1,9,8,3,7,1,8,4,10,1,8,5,7,2,8,7,10,1,8,8,7,2,8,10,10,1,8,11,7,1} },
  a234 = { n = 24, o = {5,0,14,1,4,1,16,3,5,4,14,1,4,5,16,6,5,11,14,1,4,12,16,4,4,16,5,1,10,16,3,1,15,16,5,1,4,17,16,2,5,19,14,2,6,21,12,1,7,22,10,1,9,23,6,1}, a = {5,1,14,3,7,4,10,1,5,5,1,1,8,5,8,1,18,5,1,1,5,6,3,1,16,6,3,1,5,7,14,1,5,8,3,1,16,8,3,1,5,9,2,1,17,9,2,1,5,10,1,1,18,10,1,1}, b = {10,8,4,1,8,9,2,1,14,9,2,1,7,10,1,1,9,10,6,1,16,10,1,1,6,11,1,1,8,11,8,1,17,11,1,1,5,12,1,2,7,12,10,2,18,12,1,2,5,14,14,1,5,15,3,3,11,15,1,3,16,15,3,2,15,17,4,1,5,18,1,1,7,18,10,1,18,18,1,1,6,19,1,1,8,19,8,1,17,19,1,1,6,20,2,1,9,20,6,1,16,20,2,1,7,21,2,1,11,21,2,1,15,21,2,1,9,22,6,1} },
  a237 = { n = 24, o = {20,2,3,1,19,3,5,4,11,5,2,1,9,6,5,1,8,7,7,1,20,7,3,1,8,8,8,1,7,9,10,1,6,10,12,1,7,11,10,1,8,12,8,1,9,13,6,1,11,14,2,1,1,16,13,1,0,17,23,1,0,18,24,1,0,19,23,1,1,20,1,1,5,20,3,1,11,20,3,1,12,21,1,1}, a = {20,3,3,4,1,17,13,1,1,18,22,1,1,19,1,1,5,19,3,1,12,20,1,1}, b = {11,6,2,1,9,7,5,1,9,8,1,1,11,8,2,2,14,8,1,1,8,9,2,1,14,9,2,1,7,10,10,1,9,11,1,1,11,11,2,1,14,11,1,1,9,12,6,1,11,13,2,1} },
  a245 = { n = 24, o = {19,2,3,1,18,3,5,4,7,5,4,1,12,5,4,1,6,6,11,1,6,7,17,1,6,8,11,1,19,8,3,1,6,9,10,2,6,11,11,1,6,12,12,1,6,13,11,1,7,14,4,1,12,14,4,1,15,15,2,1,3,16,15,1,1,17,17,1,0,18,23,1,0,19,24,1,1,20,2,1,4,20,19,1,6,21,6,1,14,21,1,1}, a = {19,3,3,5,15,16,2,1,3,17,14,1,1,18,16,1,1,19,2,1,4,19,19,1,6,20,6,1,14,20,1,1}, b = {7,6,4,1,12,6,4,1,7,7,10,1,7,8,9,1,7,9,1,1,7,10,2,1,7,11,9,1,7,12,10,1,7,13,4,1,12,13,4,1} },
  a251 = { n = 24, o = {3,4,1,1,5,4,3,1,9,4,11,1,2,5,19,1,3,6,19,1,2,7,20,1,2,8,8,1,11,8,10,1,3,9,1,1,6,9,2,1,12,9,4,1,1,13,22,1,0,14,24,3,1,17,12,1,15,17,8,1,2,18,6,1,5,19,2,1}, a = {1,14,22,2,1,16,12,1,15,16,8,1,2,17,5,1,5,18,2,1}, b = {3,5,1,1,5,5,3,1,9,5,11,1,4,6,2,1,8,6,2,1,11,6,10,2,3,7,7,1,3,8,1,1,6,8,2,1,12,8,4,1} },
  a276 = { n = 24, o = {19,2,3,1,18,3,5,4,9,5,5,1,7,6,10,1,6,7,12,1,19,7,3,1,7,8,10,1,6,9,11,2,7,11,10,1,6,12,12,1,7,13,10,1,9,14,5,1,5,15,9,1,2,16,21,1,1,17,23,1,0,18,24,1,1,19,22,1,7,20,7,1,8,21,4,1}, a = {19,3,3,4,5,16,9,1,2,17,21,1,1,18,22,1,7,19,7,1,8,20,4,1}, b = {9,6,5,1,7,7,10,1,9,8,5,1,7,9,9,2,9,11,5,1,7,12,10,1,9,13,5,1} },
  a277 = { n = 24, o = {8,1,15,1,7,2,17,3,8,5,15,1,7,6,17,7,1,13,23,1,0,14,24,5,1,19,3,1,6,19,18,1,8,20,16,1,9,21,14,1,10,22,12,1}, a = {8,2,15,3,9,5,13,1,8,6,1,1,11,6,10,1,22,6,1,1,8,7,2,1,21,7,2,1,8,8,9,2,18,8,5,3,8,10,6,1,8,11,15,2,12,13,11,1,14,14,9,5,12,19,11,1,9,20,14,1,10,21,12,1}, b = {1,14,7,1,9,14,3,1,1,15,6,1,8,15,5,1,1,16,5,1,7,16,7,1,1,17,4,1,6,17,7,1,1,18,3,1,6,18,6,1} },
  a307 = { n = 24, o = {11,6,2,1,10,7,4,1,8,8,8,1,7,9,10,1,6,10,12,1,5,11,14,1,4,12,16,1,2,13,20,1,1,14,22,1,0,15,24,2,1,17,22,1}, a = {4,13,2,1,11,13,2,1,18,13,2,1,2,14,20,1,1,15,22,2}, b = {11,7,2,1,8,9,8,2,6,11,12,2,7,13,3,1,14,13,3,1} },
  a336 = { n = 24, o = {21,1,1,1,20,2,3,1,18,3,5,1,17,4,5,1,16,5,6,1,16,6,7,1,17,7,1,1,19,7,3,1,20,8,1,1,4,9,3,1,10,9,11,1,2,10,20,1,1,11,21,1,1,12,20,1,2,13,7,1,10,13,3,1,16,13,3,1,18,15,3,1,1,16,22,1,0,17,24,2,1,19,22,1,10,20,4,1,15,20,1,1,18,20,1,1,10,21,3,1,11,22,1,1}, a = {21,2,1,1,20,3,2,1,18,4,3,1,17,5,4,1,17,6,1,1,19,6,3,1,20,7,1,1,18,16,3,1,1,17,22,2,12,19,1,1,15,19,1,1,18,19,1,1,11,20,2,1,11,21,1,1}, b = {4,10,3,1,10,10,11,2,2,11,7,2,10,12,3,1,16,12,3,1} },
  a341 = { n = 24, o = {20,1,3,1,19,2,5,4,8,4,4,1,7,5,10,1,5,6,13,1,20,6,3,1,4,7,15,4,21,7,1,1,5,11,13,1,8,12,3,1,6,14,4,1,5,15,6,1,4,16,12,1,3,17,19,1,1,18,22,1,0,19,23,2,1,21,21,1,3,22,5,1}, a = {20,2,3,1,20,3,1,1,22,3,1,1,20,4,3,2,21,6,1,1,6,15,4,1,6,16,5,1,4,17,12,1,3,18,19,1,1,19,21,2,3,21,5,1}, b = {8,5,4,1,8,6,2,1,13,6,4,1,5,7,13,1,5,8,11,2,17,8,1,2,5,10,13,1,8,11,3,1} },
  a348 = { n = 24, o = {11,0,12,1,10,1,14,1,9,2,15,1,10,3,14,1,10,4,13,1,6,5,2,1,9,5,15,1,5,6,4,1,10,6,14,2,2,7,7,1,1,8,23,2,0,10,24,7,0,17,23,1,0,18,22,1,1,19,20,1,1,20,11,1,2,21,7,1,10,21,1,1,5,22,4,1,6,23,2,1}, a = {11,1,12,1,10,2,13,1,11,3,12,1,11,4,11,1,10,5,1,1,12,5,9,1,22,5,1,1,11,6,2,1,21,6,2,1,11,7,4,1,16,7,2,2,19,7,4,2,12,8,3,1,12,9,11,1,13,10,10,7,13,17,9,1,13,18,8,1}, b = {6,6,2,1,5,7,3,1,2,8,2,1,5,8,4,1,10,8,1,1,2,9,10,1,1,10,11,1,1,11,3,1,10,11,3,1,1,12,12,2,1,14,3,1,10,14,3,1,1,15,12,1,1,16,3,2,6,16,7,1,9,17,4,1,1,18,12,1,2,19,10,1,2,20,2,1,5,20,4,1,10,20,1,1,5,21,3,1,6,22,2,1} },
  a350 = { n = 24, o = {19,2,3,1,18,3,5,4,6,5,1,1,5,6,3,2,11,7,3,1,15,7,7,1,3,8,6,1,10,8,12,1,2,9,6,1,10,9,13,1,3,10,5,1,10,10,12,1,4,11,5,1,11,11,3,1,16,11,4,1,7,12,1,1,1,15,21,1,0,16,23,2,1,18,21,1,8,19,8,1,9,20,1,1,12,20,1,1}, a = {19,3,3,4,1,16,21,2,8,18,8,1,9,19,1,1,12,19,1,1}, b = {6,6,1,1,5,8,3,1,11,8,3,1,15,8,6,1,3,9,4,1,11,9,11,1,4,10,2,1,11,10,3,1,16,10,4,1,7,11,1,1} },
  a355 = { n = 24, o = {15,3,1,1,12,4,6,1,11,5,8,1,5,6,14,1,4,7,16,1,5,8,14,1,12,9,7,1,11,10,8,1,12,11,1,1,14,11,4,1,15,12,1,1,7,14,2,1,1,15,21,1,0,16,23,1,0,17,24,1,0,18,23,1,1,19,14,1,5,20,1,1,9,20,5,1}, a = {7,15,2,1,1,16,21,1,1,17,22,1,1,18,3,1,5,18,5,1,13,18,2,1,5,19,1,1,9,19,5,1}, b = {15,4,1,2,12,5,2,1,17,5,1,1,14,6,2,1,5,7,12,1,18,7,1,1,13,8,4,1,15,9,1,3,17,9,1,2,12,10,1,1} },
  a364 = { n = 24, o = {1,1,7,1,9,1,2,1,13,1,2,1,16,1,7,1,0,2,24,2,1,4,22,1,2,5,20,2,3,7,18,2,4,9,4,1,9,9,6,1,16,9,4,1,4,10,16,6,5,16,14,1,8,17,8,1,9,18,6,1,10,19,4,2,11,21,2,1}, a = {1,2,7,2,16,2,7,2,2,4,6,1,16,4,6,1,3,5,5,2,16,5,5,2,4,7,4,2,16,7,4,2,9,17,6,1,10,18,4,1,11,19,2,2}, b = {9,2,2,2,13,2,2,2,9,4,6,5,6,9,1,1,10,9,1,1,13,9,1,1,17,9,1,1,5,10,2,1,9,10,6,2,17,10,2,1,5,11,3,1,16,11,3,1,5,12,14,4} },
  a378 = { n = 24, o = {21,0,1,1,19,1,4,1,18,2,5,1,17,3,5,1,16,4,6,1,4,5,1,1,16,5,7,1,3,6,3,1,17,6,5,1,3,7,15,1,19,7,2,1,3,8,16,1,3,9,17,2,3,11,16,1,3,12,15,1,3,13,3,1,4,14,1,1,8,14,8,1,2,15,18,1,1,16,20,3,2,19,18,1,5,20,14,1,7,21,8,1,16,21,1,1,8,22,6,1,9,23,1,1}, a = {21,1,1,1,19,2,3,1,18,3,3,1,17,4,4,1,17,5,5,1,19,6,2,1,8,15,8,1,2,16,18,3,5,19,14,1,8,20,4,1,13,20,2,1,16,20,1,1,8,21,6,1,9,22,1,1}, b = {4,6,1,1,4,7,2,1,4,8,14,1,4,9,15,2,4,11,14,1,4,12,2,1,4,13,1,1} },
  a389 = { n = 24, o = {20,1,3,1,19,2,5,5,4,6,2,1,13,6,3,1,3,7,20,1,3,8,18,2,3,10,17,1,3,11,4,1,12,11,6,1,4,12,2,1,1,14,3,1,7,14,10,1,20,14,2,1,0,15,23,1,0,16,24,2,0,18,23,1,1,19,21,1,7,20,4,2,12,20,6,1,12,21,5,1,8,22,2,1,13,22,1,1}, a = {20,2,3,5,1,15,3,1,7,15,10,1,20,15,2,1,1,16,22,2,1,18,21,1,7,19,3,1,13,19,5,1,8,20,2,2,13,20,1,2,15,20,2,1}, b = {4,7,2,1,13,7,3,1,4,8,16,2,4,10,3,1,12,10,6,1,4,11,2,1} },
  a392 = { n = 24, o = {11,0,12,1,10,1,14,1,9,2,15,1,10,3,14,1,10,4,13,1,5,5,3,1,9,5,15,1,4,6,5,1,10,6,14,1,2,7,22,1,1,8,23,2,0,10,24,3,0,13,7,1,8,13,16,1,0,14,24,1,0,15,8,1,9,15,15,1,0,16,24,1,0,17,23,1,1,18,21,1,1,19,11,1,13,19,8,1,2,20,10,1,4,21,5,1,10,21,1,1,5,22,3,1}, a = {11,1,12,1,10,2,13,1,11,3,12,1,12,4,10,1,10,5,2,1,13,5,8,1,22,5,1,1,11,6,4,2,16,6,2,2,19,6,4,3,12,8,3,1,13,9,10,8,13,17,9,1,13,18,8,1}, b = {5,6,3,2,10,7,1,2,2,8,2,1,5,8,4,1,2,9,10,1,1,10,5,3,7,10,6,1,8,11,5,2,1,13,4,1,9,13,4,2,1,14,3,3,6,14,1,1,5,15,2,1,10,15,3,1,5,16,3,1,9,16,4,1,1,17,4,1,6,17,7,1,2,18,10,1,2,19,2,1,5,19,4,1,10,19,1,2,5,20,3,2} },
  a393 = { n = 24, o = {15,2,1,1,12,3,7,1,11,4,9,1,5,5,14,1,4,6,16,2,5,8,14,1,11,9,9,1,12,10,7,1,15,11,1,1,3,12,6,1,2,13,8,1,1,14,10,1,12,14,3,1,0,15,23,1,0,16,24,2,1,18,22,1,2,19,2,1,5,19,13,1,6,20,7,1,15,20,1,1,7,21,2,1,11,21,1,1}, a = {3,13,6,1,2,14,8,1,1,15,10,1,12,15,3,1,1,16,22,2,2,18,2,1,5,18,13,1,7,19,2,2,12,19,1,1,15,19,1,1,11,20,1,1}, b = {15,3,1,2,12,4,2,1,17,4,2,1,14,5,2,1,5,6,12,2,18,6,1,2,15,8,1,3,12,9,2,1,17,9,2,1} },
  a394 = { n = 24, o = {10,2,13,1,9,3,15,2,10,5,13,1,9,6,15,6,1,9,1,1,0,10,3,1,0,11,4,1,0,12,24,7,0,19,4,1,10,19,13,1,0,20,3,1,11,20,11,1,1,21,1,1}, a = {10,3,13,2,11,5,11,1,10,6,1,1,12,6,9,1,22,6,1,1,10,7,2,1,21,7,2,1,10,8,5,1,16,8,2,1,19,8,4,1,10,9,13,1,10,10,5,1,18,10,5,1,10,11,13,2,18,13,5,5,11,18,12,1,11,19,11,1}, b = {1,10,1,1,1,11,2,2,1,13,15,1,1,14,17,1,1,15,14,1,16,15,2,1,1,16,16,1,1,17,15,1,1,18,3,1,1,19,2,1,1,20,1,1} },
  a396 = { n = 24, o = {11,0,12,1,10,1,14,1,9,2,15,1,10,3,14,1,10,4,13,1,5,5,3,1,9,5,15,1,4,6,5,1,10,6,14,1,2,7,22,1,1,8,23,2,0,10,24,8,0,18,23,1,1,19,11,1,13,19,9,1,2,20,10,1,4,21,5,1,10,21,1,1,5,22,3,1,6,23,1,1}, a = {11,1,12,1,10,2,13,1,11,3,12,1,12,4,10,1,10,5,2,1,13,5,8,1,22,5,1,1,11,6,4,2,16,6,1,1,19,6,4,3,16,7,2,2,12,8,3,1,12,9,11,1,13,10,10,8,13,18,9,1}, b = {5,6,3,2,10,7,1,2,2,8,2,1,5,8,4,1,2,9,10,1,1,10,4,1,8,10,4,1,1,11,3,5,9,11,4,1,5,12,4,3,10,12,3,3,9,15,4,1,1,16,4,1,8,16,5,1,1,17,3,1,5,17,3,1,9,17,4,1,1,18,11,1,2,19,9,1,5,20,3,2,10,20,1,1,6,22,1,1} },
  a406 = { n = 24, o = {8,2,8,1,3,3,19,1,2,4,21,2,3,6,19,1,7,7,10,1,2,11,20,1,1,12,22,1,0,13,24,2,1,15,22,1,1,16,16,1,0,17,17,1,0,18,4,1,6,18,11,1,1,19,2,1,7,19,9,1,8,20,7,1,11,21,1,1}, a = {2,12,20,1,1,13,22,2,2,15,15,1,2,16,2,1,5,16,11,1,1,17,3,1,7,17,1,1,15,17,1,1,1,18,2,1,7,18,2,1,14,18,2,1,8,19,7,1,11,20,1,1}, b = {8,3,8,1,3,4,9,2,16,4,6,1,17,5,5,1,7,6,10,1} },
  a413 = { n = 24, o = {9,0,6,1,8,1,8,1,7,2,10,1,6,3,12,1,5,4,14,6,4,10,16,2,3,12,18,1,2,13,20,4,3,17,18,2,4,19,2,1,7,19,10,1,18,19,2,1,9,20,6,3,10,23,4,1}, a = {5,10,1,1,18,10,1,1,5,11,2,1,17,11,2,1,4,12,4,1,17,12,3,1,3,13,2,3,6,13,3,1,15,13,3,1,19,13,2,3,6,14,12,2,3,16,18,1,4,17,2,2,7,17,10,1,18,17,2,2,7,18,5,1,13,18,4,1}, b = {9,1,6,1,8,2,2,1,14,2,2,1,7,3,2,1,10,3,4,1,15,3,2,1,6,4,2,1,9,4,2,1,13,4,2,1,16,4,2,1,6,5,1,4,8,5,2,1,11,5,2,2,14,5,2,1,17,5,1,4,8,6,1,2,15,6,1,3,10,7,4,1,8,8,2,1,11,8,2,1,6,9,2,1,9,9,1,1,14,9,1,1,16,9,2,1,7,10,1,1,10,10,4,1,16,10,1,1,8,11,2,1,14,11,2,1,9,12,6,1,10,19,4,4} },
  a420 = { n = 24, o = {7,0,10,1,6,1,12,2,5,3,14,2,6,5,13,1,6,6,3,5,12,6,7,1,11,7,8,2,10,9,9,2,6,11,13,2,6,13,7,1,15,13,4,3,6,14,6,1,6,15,3,1,10,15,1,1,6,16,13,1,5,17,14,4,6,21,12,1,7,22,10,1,8,23,8,1}, a = {}, b = {7,1,10,2,6,3,12,2,7,5,1,11,16,5,2,11,13,6,1,1,12,7,3,2,11,9,4,2,10,11,5,1,9,12,4,1,10,13,2,1,10,14,1,1,7,16,2,1,15,16,3,1,6,17,12,4,8,22,8,1} },
  a434 = { n = 24, o = {20,1,3,1,19,2,5,1,18,3,5,1,17,4,5,1,17,5,6,1,4,6,1,1,18,6,5,1,3,7,3,1,20,7,2,1,3,8,4,1,10,8,3,1,17,8,1,1,2,9,5,1,9,9,13,1,1,10,7,3,9,10,14,2,9,12,13,1,2,13,5,1,10,13,3,1,17,13,2,1,3,14,1,1,5,14,1,1,1,15,21,1,0,16,23,3,1,19,22,1,4,20,7,1,13,20,7,1,21,20,1,1,12,21,3,1,17,21,3,2,13,22,1,1,18,23,1,1}, a = {20,2,3,1,19,3,3,1,18,4,3,1,18,5,4,1,20,6,2,1,1,16,21,3,4,19,7,1,13,19,6,1,21,19,1,1,14,20,1,1,18,20,1,3,13,21,1,1}, b = {4,7,1,1,4,8,2,1,3,9,3,1,10,9,3,1,17,9,1,1,2,10,5,1,10,10,12,2,2,11,2,2,5,11,2,1,6,12,1,1,10,12,3,1,17,12,2,1,3,13,1,1,5,13,1,1} },
  a438 = { n = 24, o = {11,4,1,1,10,5,3,1,10,6,4,1,10,7,5,1,9,8,7,1,8,9,8,2,7,11,10,2,6,13,12,1,5,14,14,1,3,15,18,1,1,16,22,1,0,17,24,2,1,19,22,1}, a = {3,16,4,1,10,16,4,1,17,16,4,1,1,17,22,2}, b = {11,5,1,1,11,6,2,2,10,8,5,1,9,9,6,1,9,10,2,1,12,10,3,1,8,11,1,1,10,11,4,1,15,11,1,1,8,12,2,1,11,12,2,1,14,12,2,1,6,14,12,1,6,15,5,1,13,15,5,1} },
  a450 = { n = 24, o = {19,2,3,1,18,3,5,4,10,5,2,1,9,6,4,1,9,7,5,2,19,7,3,1,8,9,7,2,8,11,8,1,8,12,7,1,9,13,5,1,10,14,1,1,12,14,1,1,4,15,10,1,20,15,2,1,1,16,22,1,0,17,23,1,0,18,24,1,1,19,23,1,2,20,3,1,7,20,5,1,22,20,1,1,8,21,3,1}, a = {19,3,3,4,12,15,1,1,4,16,8,1,20,16,2,1,1,17,21,1,1,18,1,1,5,18,18,1,2,19,3,1,7,19,5,1,22,19,1,1,8,20,3,1}, b = {10,6,2,1,10,7,3,2,9,9,5,1,9,10,2,1,12,10,2,1,9,11,1,1,12,11,3,1,9,12,2,1,12,12,2,1,10,13,1,1,12,13,1,1} },
  a469 = { n = 24, o = {3,5,1,1,2,6,3,1,2,7,7,1,14,7,6,1,1,8,10,1,13,8,8,1,0,9,23,1,0,10,24,2,1,12,23,2,2,14,22,1,3,15,16,1,21,15,2,1,11,16,8,1,11,17,4,1,16,17,2,1,12,18,2,1}, a = {}, b = {3,6,1,2,2,8,7,1,14,8,6,1,1,9,10,1,15,9,5,1,1,10,17,1,21,10,2,1,1,11,22,1,2,12,21,2,3,14,15,1,21,14,2,1,13,15,2,1,16,15,2,2,12,16,3,1,12,17,2,1} },
  a478 = { n = 24, o = {10,2,13,1,9,3,15,3,10,6,13,1,9,7,15,7,1,12,3,1,0,13,5,1,0,14,24,1,1,15,23,2,0,17,24,1,0,18,5,1,10,18,14,2,1,19,3,1,11,20,12,1,12,21,9,1}, a = {10,3,13,3,11,6,11,1,10,7,1,1,12,7,9,1,22,7,1,1,10,8,4,1,16,8,1,1,19,8,4,1,10,9,13,1,10,10,5,1,16,10,1,1,18,10,5,1,10,11,13,2,10,13,3,1,16,13,7,1,20,14,3,1,21,15,2,3,17,18,6,1,11,19,12,1,12,20,9,1}, b = {1,13,3,1,1,14,4,1,11,14,6,1,2,15,19,2,1,17,4,1,10,17,9,1,1,18,3,1} },
  a48 = { n = 24, o = {9,4,1,1,14,4,1,1,8,5,3,1,13,5,3,1,9,6,6,1,10,7,5,1,8,8,1,1,10,8,4,1,15,8,1,1,7,9,10,1,7,10,5,1,13,10,4,1,7,11,10,1,6,12,5,1,13,12,5,1,7,13,2,1,15,13,2,1,4,14,3,1,8,14,6,1,3,15,20,1,1,16,23,1,0,17,24,1,0,18,23,1,0,19,8,1,1,20,4,1}, a = {4,15,3,1,8,15,6,1,3,16,20,1,1,17,22,1,1,18,1,1,4,18,4,1,1,19,4,1}, b = {9,5,1,1,14,5,1,1,10,6,1,1,13,6,1,1,12,7,2,1,11,8,2,1,8,9,1,1,10,9,2,1,13,9,1,1,15,9,1,1,8,10,2,1,14,10,2,1,8,11,3,1,13,11,3,1,7,12,2,1,15,12,2,1} },
  a505 = { n = 24, o = {20,1,3,1,19,2,5,5,6,7,7,1,14,7,4,1,20,7,3,1,5,8,14,4,6,12,4,1,11,12,7,1,5,15,4,1,1,16,19,1,0,17,22,1,0,18,23,1,0,19,20,1,21,19,1,1,1,20,3,1,5,20,11,1,6,21,2,1,9,21,2,1}, a = {20,2,3,5,5,16,4,1,1,17,19,2,21,18,1,1,1,19,3,1,6,19,10,1,6,20,2,1,9,20,2,1}, b = {6,8,7,1,14,8,4,1,6,9,6,1,13,9,5,1,6,10,5,1,12,10,6,1,6,11,4,1,11,11,7,1} },
  a506 = { n = 24, o = {8,1,8,1,7,2,10,1,8,3,8,1,7,4,9,1,6,5,11,1,6,6,12,1,6,7,13,1,6,8,12,2,7,10,1,1,9,10,4,1,14,10,1,1,16,10,1,1,8,13,8,1,7,14,10,1,6,15,12,1,5,16,14,2,2,18,20,1,1,19,22,1,0,20,24,2,1,22,22,1}, a = {8,2,8,1,9,3,3,1,8,4,5,1,7,5,9,1,7,6,10,1,7,7,11,1,7,8,10,1,7,9,1,1,9,9,4,1,14,9,1,1,16,9,1,1,2,19,5,1,10,19,4,1,17,19,5,1,1,20,22,2}, b = {8,14,8,2,6,16,12,2,7,18,3,1,14,18,3,1} },
  a525 = { n = 24, o = {15,1,1,1,14,2,3,1,12,3,6,1,11,4,8,1,4,5,16,1,3,6,18,1,4,7,16,1,12,8,7,1,11,9,9,1,12,10,1,1,14,10,5,1,9,11,1,1,11,11,1,1,15,11,1,1,7,12,6,1,1,13,2,1,5,13,9,1,20,13,2,1,0,14,23,1,0,15,24,3,1,18,22,1,7,19,13,1,8,20,4,1,13,20,7,1,9,21,2,1,14,21,3,1,18,21,1,1,15,22,1,1}, a = {9,12,1,1,11,12,1,1,7,13,6,1,1,14,2,1,5,14,9,1,20,14,2,1,1,15,22,3,7,18,13,1,9,19,2,2,14,19,5,1,14,20,1,1,16,20,1,1,18,20,1,1,15,21,1,1}, b = {15,2,1,2,12,4,2,1,17,4,1,1,14,5,3,1,4,6,13,1,18,6,2,1,14,7,3,1,13,8,1,1,15,8,1,3,17,8,1,1,12,9,1,1,17,9,2,1} },
  a528 = { n = 24, o = {7,0,12,1,6,1,14,1,6,2,15,2,6,4,14,1,4,5,18,1,3,6,20,5,2,11,21,2,3,13,19,1,4,14,18,1,4,15,17,1,3,16,8,1,3,17,7,1,2,18,8,2,1,20,8,3,2,23,6,1}, a = {7,1,12,1,7,2,13,2,9,4,10,1,6,5,13,1,4,6,18,5,3,11,19,1,3,12,9,1,14,12,8,1,5,13,7,1,14,13,7,1,5,14,16,1,5,15,5,1,4,16,6,1,4,17,5,1,3,18,6,2,2,20,6,3}, b = {} },
  a537 = { n = 24, o = {5,3,6,1,12,3,6,1,4,4,15,1,4,5,16,3,4,8,15,1,5,9,6,1,12,9,6,1,1,11,2,1,5,11,17,1,0,12,23,2,0,14,24,2,0,16,5,1,6,16,17,1,0,17,4,1,8,17,7,1,16,17,4,1,1,18,2,1,7,18,4,2,12,18,2,1,16,18,5,1,17,19,3,1,8,20,2,1}, a = {1,12,2,1,5,12,17,1,1,13,21,1,1,14,22,1,1,15,3,2,6,15,17,1,9,16,5,1,16,16,4,1,1,17,2,1,9,17,2,1,12,17,2,1,17,17,2,1,8,18,2,2,17,18,3,1}, b = {5,4,6,5,12,4,6,1,12,5,7,3,12,8,6,1} },
  a560 = { n = 24, o = {21,1,2,1,20,2,4,1,19,3,5,1,18,4,5,1,17,5,5,1,17,6,6,1,18,7,5,1,20,8,2,1,3,9,5,1,11,9,7,1,2,10,19,1,2,11,20,1,3,12,19,1,2,13,19,1,2,14,6,1,10,14,10,1,3,15,1,1,5,15,2,1,2,16,6,1,11,16,7,1,1,17,21,1,0,18,23,4,1,22,21,1}, a = {21,2,2,1,20,3,3,1,19,4,3,1,18,5,3,1,18,6,4,1,20,7,2,1,5,16,1,1,2,17,6,1,11,17,7,1,1,18,21,4}, b = {3,10,5,1,11,10,7,1,3,11,18,1,4,12,17,1,3,13,5,1,10,13,10,1,3,14,1,1,6,14,1,1} },
  a571 = { n = 24, o = {7,4,3,1,13,4,1,1,2,5,13,1,20,5,1,1,1,6,21,1,2,7,6,1,9,7,13,1,9,8,3,1,14,8,7,1,10,9,1,1,8,11,4,1,1,12,21,1,0,13,23,2,0,15,22,1,0,16,21,1,0,17,3,1,6,17,6,1,14,17,1,1,1,18,1,1,6,18,5,1,7,19,2,1}, a = {8,12,4,1,1,13,21,2,1,15,20,1,1,16,2,1,8,16,4,1,14,16,1,1,1,17,1,1,7,17,2,2,10,17,1,1}, b = {7,5,3,1,13,5,1,1,2,6,6,1,9,6,5,1,20,6,1,1,10,7,2,1,14,7,7,1,10,8,1,1} },
  a600 = { n = 24, o = {5,0,14,1,4,1,16,3,5,4,14,1,4,5,16,6,5,11,14,1,4,12,16,3,4,15,8,1,13,15,7,1,4,16,9,1,14,16,6,1,4,17,16,2,5,19,14,2,6,21,12,1,7,22,10,1,9,23,6,1}, a = {5,1,14,3,7,4,10,1,5,5,1,1,8,5,8,1,18,5,1,1,5,6,3,1,16,6,3,1,5,7,14,1,5,8,3,1,16,8,3,1,5,9,2,1,17,9,2,1,5,10,1,1,18,10,1,1}, b = {10,8,4,1,8,9,2,1,14,9,2,1,7,10,1,1,9,10,6,1,16,10,1,1,6,11,1,1,8,11,8,1,17,11,1,1,5,12,1,2,7,12,4,2,12,12,5,1,18,12,1,2,13,13,4,1,5,14,6,1,13,14,6,1,5,15,4,3,15,15,4,3,11,16,1,1,10,17,3,1,5,18,1,1,7,18,3,1,11,18,2,1,15,18,2,1,18,18,1,1,6,19,1,1,8,19,5,1,14,19,2,1,17,19,1,1,6,20,2,1,9,20,6,1,16,20,2,1,7,21,2,1,11,21,2,1,15,21,2,1,9,22,6,1} },
  a604 = { n = 24, o = {10,1,4,1,9,2,6,1,8,3,8,2,7,5,10,2,8,7,8,1,9,8,6,1,8,9,8,1,9,10,6,1,10,11,4,2,8,13,8,1,7,14,10,1,6,15,12,1,5,16,14,1,4,17,16,1,2,18,20,1,1,19,22,1,0,20,24,2,1,22,22,1}, a = {4,18,1,1,11,18,2,1,19,18,1,1,2,19,6,1,9,19,6,1,16,19,6,1,1,20,22,2}, b = {10,2,4,1,9,3,6,2,8,5,2,2,14,5,2,2,11,6,2,1,9,7,6,1,10,8,4,1,9,9,6,1,10,10,1,1,13,10,1,1,11,12,2,1,8,14,8,2,6,16,12,2,7,18,3,1,14,18,3,1} },
  a612 = { n = 24, o = {21,0,1,1,20,1,3,1,18,2,5,1,17,3,5,1,16,4,6,1,6,5,1,1,8,5,6,1,16,5,7,1,5,6,17,1,5,7,13,1,20,7,1,1,5,8,12,2,5,10,13,1,6,11,1,1,8,11,9,1,5,12,13,1,5,13,12,1,6,14,1,1,8,14,13,1,10,15,12,1,2,16,21,1,1,17,22,1,1,18,21,2,0,20,21,1,1,21,4,1,6,21,6,1,14,21,1,1,6,22,4,1,7,23,2,1}, a = {21,1,1,1,20,2,2,1,18,3,3,1,17,4,4,1,17,5,5,1,20,6,1,1,11,15,10,1,10,16,12,1,2,17,20,1,2,18,19,2,1,20,4,1,8,20,4,1,14,20,1,1,7,21,2,2}, b = {6,6,1,5,8,6,6,1,8,7,9,1,8,8,6,1,8,9,8,1,8,10,9,1,6,12,1,2,8,12,9,1,8,13,8,1} },
  a613 = { n = 24, o = {5,3,5,1,12,3,1,1,15,3,3,1,4,4,15,1,4,5,16,3,4,8,6,1,12,8,1,1,14,8,5,1,5,9,4,1,15,9,2,1,12,11,8,1,10,12,11,1,1,13,22,1,0,14,24,1,0,15,23,1,0,16,22,1,0,17,19,1,1,18,4,1,6,18,12,1,6,19,3,1,12,19,1,1,7,20,1,1}, a = {12,12,8,1,10,13,11,1,1,14,22,1,1,15,21,1,1,16,2,1,5,16,2,1,8,16,10,2,1,17,4,1,7,18,2,1,12,18,1,1,7,19,1,1}, b = {5,4,5,2,12,4,1,1,15,4,3,1,11,5,2,1,15,5,4,3,5,6,8,1,5,7,5,1,12,7,1,1,5,8,4,1,15,8,2,1} },
  a614 = { n = 24, o = {10,1,13,1,9,2,15,2,10,4,14,1,10,5,13,1,9,6,15,2,2,8,22,1,1,9,23,1,0,10,24,4,0,14,6,1,7,14,17,1,0,15,24,3,0,18,23,1,1,19,11,1,13,19,9,1,2,20,9,1,4,21,5,1,5,22,3,1}, a = {10,2,13,2,11,4,12,1,12,5,10,1,10,6,2,1,22,6,1,1,10,7,5,1,16,7,2,2,19,7,4,3,11,8,4,1,13,9,2,1,13,10,10,8,13,18,9,1}, b = {2,9,9,1,1,10,11,2,1,12,5,1,7,12,5,2,1,13,4,2,8,14,4,2,1,15,5,3,7,16,5,2,1,18,11,1,2,19,9,1,4,20,5,1,5,21,3,1} },
  a619 = { n = 24, o = {5,0,14,1,4,1,16,3,5,4,14,1,4,5,16,6,3,11,18,1,2,12,20,2,1,14,22,1,0,15,24,2,1,17,3,1,5,17,4,1,10,17,4,1,15,17,4,1,20,17,3,1,4,18,6,5,14,18,6,5,5,23,2,1,8,23,1,1,15,23,1,1,17,23,2,1}, a = {5,1,14,3,10,4,4,13,3,12,1,2,20,12,1,2,2,14,2,1,20,14,2,1,1,15,3,2,20,15,3,2}, b = {5,5,4,1,15,5,4,1,5,6,5,10,14,6,5,10,5,16,4,1,15,16,4,1,5,18,2,5,8,18,1,5,15,18,1,5,17,18,2,5} },
  a620 = { n = 24, o = {10,1,13,1,9,2,15,1,8,3,16,2,9,5,14,1,9,6,15,1,8,7,16,4,4,11,20,1,3,12,21,1,1,13,23,1,0,14,24,5,1,19,9,1,11,19,13,1,3,20,20,1,4,21,5,1,11,21,11,1}, a = {10,2,13,1,9,3,14,2,10,5,12,1,11,6,10,1,22,6,1,1,9,7,2,1,21,7,2,1,9,8,5,3,15,8,2,3,18,8,5,3,10,11,13,2,18,13,5,7,11,20,11,1}, b = {4,12,6,1,11,13,6,1,1,14,9,3,11,14,7,1,11,15,4,1,16,15,2,2,11,16,3,1,1,17,3,1,9,17,1,1,11,17,7,2,1,18,9,1,4,20,5,1} },
  a633 = { n = 24, o = {11,1,12,1,10,2,14,3,11,5,13,1,10,6,14,4,1,10,4,1,8,10,16,1,0,11,6,2,7,11,17,2,0,13,24,5,0,18,4,1,6,18,17,1,0,19,22,1,0,20,13,2,1,22,11,1}, a = {11,2,12,3,12,5,11,1,11,6,1,1,21,6,2,1,11,7,4,3,16,7,2,2,19,7,4,3,13,10,10,8,13,18,9,1}, b = {1,11,4,3,8,11,4,3,1,14,11,3,1,17,2,3,7,17,5,1,10,18,2,1,6,19,6,1,1,20,11,2} },
  a636 = { n = 24, o = {11,3,2,1,10,4,4,1,9,5,6,1,8,6,8,1,7,7,9,1,6,8,11,1,7,9,9,1,8,10,8,1,9,11,6,1,10,12,3,1,11,13,1,1,6,14,4,1,5,15,7,1,1,16,22,1,0,17,24,1,0,18,23,1,1,19,2,1,4,19,6,1,12,19,3,1,5,20,1,1,7,20,2,1,13,20,1,1}, a = {6,15,4,1,5,16,7,1,1,17,22,1,1,18,2,1,5,18,5,1,13,18,1,2,5,19,1,1,7,19,2,1}, b = {11,4,2,1,10,5,4,1,9,6,1,1,11,6,1,2,14,6,1,2,8,7,2,1,7,8,9,1,9,9,1,1,11,9,1,1,14,9,1,1,9,10,6,1,10,11,3,1,11,12,1,1} },
  a642 = { n = 24, o = {10,1,13,1,9,2,15,1,8,3,16,1,9,4,15,1,9,5,14,1,8,6,16,3,6,9,18,1,5,10,19,1,4,11,20,1,3,12,21,1,2,13,22,1,1,14,23,1,0,15,24,2,1,17,23,1,2,18,22,1,3,19,21,1,4,20,5,1,10,20,13,1,5,21,3,1,11,21,11,1,6,22,1,1}, a = {10,2,13,1,9,3,14,1,10,4,13,1,11,5,11,1,9,6,2,1,12,6,9,1,22,6,1,1,9,7,3,1,21,7,2,1,9,8,5,3,15,8,8,2,18,10,5,1,10,11,13,1,11,12,12,1,12,13,11,2,14,15,9,2,12,17,11,1,11,18,12,2,11,20,11,1}, b = {6,10,2,2,4,12,6,1,3,13,2,1,6,13,2,2,9,13,2,1,3,14,1,1,10,14,1,1,1,15,12,2,3,17,1,1,6,17,2,1,10,17,1,1,3,18,2,1,6,18,4,1,4,19,5,1,6,20,2,1,6,21,1,1} },
  a653 = { n = 24, o = {4,4,4,1,3,5,6,1,3,6,7,1,17,6,1,1,19,6,1,1,2,7,8,2,12,7,10,1,11,8,12,1,3,9,7,1,12,9,10,1,3,10,6,2,17,10,4,1,19,11,1,1,4,12,4,1,1,15,1,1,7,15,16,1,0,16,24,1,0,17,23,1,0,18,21,1,1,19,4,1,8,19,5,1}, a = {1,16,1,1,7,16,16,1,1,17,20,1,1,18,4,1,8,18,5,1}, b = {4,5,4,1,4,6,5,1,3,7,1,1,8,7,1,2,17,7,1,1,19,7,1,1,3,8,2,1,12,8,10,1,4,9,5,1,17,9,4,1,4,10,4,2,19,10,1,1} },
  a657 = { n = 24, o = {5,0,4,1,10,0,4,1,15,0,4,1,4,1,16,9,3,10,18,1,2,11,20,6,3,17,4,1,8,17,8,1,17,17,4,1,2,18,6,1,9,18,6,5,16,18,6,1,3,19,5,1,16,19,5,1,4,20,3,1,17,20,3,1,10,23,4,1}, a = {5,1,4,9,15,1,4,9,8,15,8,2}, b = {10,1,4,10,3,11,18,3,3,14,4,3,17,14,4,3,3,18,4,1,10,18,4,5,17,18,4,1,4,19,3,1,17,19,3,1} },
  a66 = { n = 24, o = {11,0,12,1,10,1,14,1,9,2,15,1,10,3,14,1,10,4,13,1,6,5,2,1,9,5,15,1,5,6,4,1,10,6,14,2,2,7,7,1,1,8,23,2,0,10,24,4,1,14,5,1,7,14,17,1,0,15,24,2,0,17,23,1,0,18,22,1,1,19,20,1,1,20,11,1,2,21,7,1,10,21,1,1,5,22,4,1,6,23,2,1}, a = {11,1,12,1,10,2,13,1,11,3,12,1,11,4,11,1,10,5,1,1,12,5,9,1,22,5,1,1,11,6,2,1,21,6,2,1,11,7,4,1,16,7,2,2,19,7,4,2,12,8,3,1,12,9,11,1,13,10,10,7,13,17,9,1,13,18,8,1}, b = {6,6,2,1,5,7,3,1,2,8,2,1,5,8,4,1,10,8,1,1,2,9,10,1,1,10,11,1,1,11,5,1,7,11,6,1,1,12,3,1,5,12,3,1,9,12,4,1,1,13,5,1,8,13,5,1,8,14,1,1,10,14,3,1,1,15,5,1,7,15,6,1,1,16,3,1,5,16,3,1,9,16,4,1,1,17,5,1,7,17,6,1,1,18,12,1,2,19,10,1,2,20,2,1,5,20,4,1,10,20,1,1,5,21,3,1,6,22,2,1} },
  a684 = { n = 24, o = {9,0,7,1,8,1,9,1,8,2,10,1,9,3,10,1,8,4,6,1,15,4,5,1,8,5,7,1,16,5,4,1,7,6,9,1,17,6,2,1,6,7,11,1,5,8,13,1,4,9,14,1,4,10,15,2,5,12,13,1,4,13,15,3,5,16,13,1,4,17,15,2,4,19,14,1,5,20,13,1,6,21,11,1,7,22,9,1,8,23,6,1}, a = {9,1,7,1,9,2,8,1,10,3,2,1,15,3,3,1,9,4,4,1,16,4,3,1,9,5,5,1,17,5,2,1,8,6,6,1,7,7,9,1,6,8,11,1,5,9,12,1,5,10,13,2,5,13,13,3,5,17,13,2,5,19,12,1,6,20,11,1,7,21,9,1,8,22,6,1}, b = {} },
  a84 = { n = 24, o = {10,1,13,1,9,2,15,1,10,3,14,2,10,5,13,1,7,6,1,1,9,6,15,1,5,7,19,1,4,8,20,1,3,9,21,1,2,10,22,1,3,11,21,1,4,12,20,1,3,13,21,1,2,14,22,1,3,15,21,1,4,16,1,1,6,16,18,1,3,17,21,1,3,18,20,1,1,19,21,1,0,20,15,1,1,21,13,1,2,22,11,1}, a = {10,2,13,1,11,3,12,2,12,5,10,1,10,6,2,1,21,6,2,1,10,7,5,1,16,7,2,2,19,7,4,3,11,8,4,1,12,9,3,1,12,10,11,2,11,12,12,1,13,13,10,2,12,15,11,1,11,16,12,1,13,17,10,1,13,18,9,1}, b = {7,7,1,1,5,8,5,1,4,9,7,1,3,10,9,1,4,11,7,1,6,12,2,1,4,13,7,1,3,14,3,1,7,14,1,1,9,14,3,1,6,15,3,1,7,16,1,2,4,17,1,1,9,17,1,1,4,18,6,1,3,19,9,1,1,20,13,1,2,21,11,1} },
  am = { n = 24, o = {3,0,1,1,12,0,1,1,20,0,1,1,2,1,3,1,11,1,3,1,19,1,3,1,1,2,5,1,10,2,4,1,18,2,5,2,1,3,6,1,9,3,6,2,0,4,7,2,17,4,7,4,9,5,7,2,0,6,8,1,1,7,6,1,9,7,6,1,2,8,4,1,10,8,4,1,18,8,5,2,1,9,5,1,10,9,5,1,0,10,7,3,9,10,7,9,17,10,7,10,0,13,8,6,0,19,7,1,9,19,6,1,1,20,5,1,10,20,4,1,18,20,5,1,0,21,7,1,9,21,6,1,17,21,7,1,1,22,6,1,10,22,4,1,18,22,5,1,2,23,4,1,19,23,3,1}, a = {3,1,1,1,12,1,1,1,20,1,1,1,2,2,3,1,11,2,2,1,19,2,3,2,2,3,4,1,10,3,4,2,1,4,5,2,18,4,5,4,10,5,5,2,1,6,6,1,2,7,4,1,10,7,4,1,2,9,1,1,4,9,1,1,11,9,3,1,19,9,3,1,1,10,5,3,10,10,5,9,18,10,5,10,1,13,6,6,1,19,5,1,10,19,4,1,1,21,5,1,10,21,4,1,18,21,5,1,2,22,4,1,19,22,3,1}, b = {} },
  bas = { n = 24, o = {8,5,12,1,7,6,14,2,8,8,12,1,9,9,1,1,15,9,1,1,8,11,3,1,6,12,17,1,2,13,22,1,1,14,23,1,0,15,23,1,0,16,11,1,12,16,6,1,0,17,6,1,1,18,2,1}, a = {8,12,3,1,6,13,17,1,2,14,21,1,1,15,10,1,12,15,6,1,1,16,5,1,1,17,2,1}, b = {8,6,12,2,9,8,1,1,15,8,1,1} },
  c4r = { n = 24, o = {8,0,1,1,11,0,1,1,7,1,6,2,5,2,1,1,14,2,1,1,4,3,12,2,5,5,10,1,4,6,5,1,11,6,5,1,5,7,3,1,9,7,11,1,8,8,13,2,9,10,5,2,15,10,5,2,8,12,13,7,9,19,5,2,15,19,5,2,8,21,13,2,9,23,5,1,15,23,5,1}, a = {}, b = {8,1,1,2,11,1,1,1,10,2,2,1,5,3,1,1,8,3,4,1,14,3,1,1,5,4,10,1,6,5,2,1,12,5,2,1,5,6,3,1,12,6,3,1,9,8,5,2,15,8,5,2,9,12,5,7,15,12,5,7,9,21,5,2,15,21,5,2} },
  cal = { n = 24, o = {13,2,1,1,12,3,3,1,11,4,4,1,10,5,5,1,10,6,6,1,9,7,6,1,10,8,4,2,10,10,3,1,9,11,4,1,10,12,4,1,8,13,8,1,7,14,10,1,6,15,12,1,5,16,14,1,4,17,16,1,2,18,20,1,1,19,22,1,0,20,24,2,1,22,22,1}, a = {4,18,1,1,11,18,2,1,19,18,1,1,2,19,6,1,9,19,6,1,16,19,6,1,1,20,22,2}, b = {13,3,1,1,12,4,2,1,11,5,2,1,11,6,4,1,10,7,4,1,12,8,1,1,11,9,2,1,11,10,1,1,10,11,1,1,11,12,2,1,8,14,8,2,6,16,12,2,7,18,3,1,14,18,3,1} },
  cs = { n = 24, o = {8,0,2,1,14,0,2,1,6,1,5,1,13,1,5,1,5,2,6,1,13,2,6,1,4,3,7,1,13,3,7,1,3,4,8,1,13,4,8,1,2,5,9,1,13,5,9,1,1,6,10,2,13,6,10,2,0,8,11,8,13,8,11,8,1,16,10,2,13,16,10,2,2,18,9,1,13,18,9,1,3,19,8,1,13,19,8,1,4,20,7,1,13,20,7,1,5,21,6,1,13,21,6,1,6,22,5,1,13,22,5,1,8,23,2,1,14,23,2,1}, a = {8,1,2,1,14,1,2,1,6,2,4,1,14,2,4,1,5,3,5,1,14,3,5,1,4,4,6,1,14,4,6,1,3,5,7,1,14,5,7,1,2,6,8,2,14,6,8,2,1,8,9,8,14,8,9,8,2,16,8,2,14,16,8,2,3,18,7,1,14,18,7,1,4,19,6,1,14,19,6,1,5,20,5,1,14,20,5,1,6,21,4,1,14,21,4,1,8,22,2,1,14,22,2,1}, b = {} },
  mdl = { n = 24, o = {7,0,4,1,13,0,4,1,6,1,12,3,7,4,10,1,6,5,12,1,5,6,14,2,4,8,7,1,13,8,7,1,4,9,5,2,15,9,5,2,3,11,8,1,13,11,8,1,3,12,18,1,4,13,16,1,4,14,7,2,13,14,7,2,5,16,14,2,6,18,12,1,7,19,10,1,6,20,12,2,6,22,6,1,13,22,5,1,7,23,3,1,14,23,3,1}, a = {7,1,4,1,13,1,4,1,7,2,10,1,7,3,2,1,15,3,2,1,11,4,2,1,8,5,8,1,6,6,12,1,6,7,5,1,13,7,5,1,5,8,3,3,16,8,3,3,4,11,4,2,16,11,4,2,9,12,2,2,13,12,2,2,5,13,3,2,17,13,2,1,16,14,3,1,5,15,5,1,14,15,5,1,6,16,5,1,13,16,5,1,6,17,12,1,8,18,8,1,11,19,2,1,7,20,2,1,15,20,2,1,7,21,5,1,13,21,4,1,7,22,3,1,14,22,3,1}, b = {} },
  rq = { n = 24, o = {2,0,20,1,1,1,22,3,1,4,7,1,9,4,14,1,1,5,22,5,1,10,7,3,9,10,6,1,16,10,7,1,10,11,3,1,15,11,8,1,9,12,14,1,1,13,22,7,2,20,20,2,1,22,22,1,2,23,20,1}, a = {2,1,20,2,2,3,5,15,15,3,7,1,17,4,5,7,9,5,6,5,16,11,6,1,10,12,3,1,15,12,7,2,9,13,4,1,9,14,5,2,16,14,6,2,9,16,6,2,17,16,5,2,2,18,20,2,2,22,20,1}, b = {} },
  rs = { n = 24, o = {1,0,22,1,0,1,24,9,1,10,23,1,13,11,11,12,1,13,9,1,0,14,11,9,1,23,9,1,14,23,9,1}, a = {1,1,22,9,14,10,9,13,1,14,9,9}, b = {} },
  sc = { n = 24, o = {2,0,20,1,1,1,22,3,1,4,9,1,14,4,9,3,1,5,8,1,1,6,7,4,11,7,12,1,10,8,13,2,1,10,22,1,1,11,13,3,16,11,7,4,1,14,12,1,1,15,9,2,15,15,8,1,14,16,9,1,1,17,22,3,2,20,20,2,1,22,22,1,2,23,20,1}, a = {2,1,20,2,2,3,8,1,15,3,7,5,2,4,7,1,2,5,6,1,2,6,5,5,11,8,11,2,11,10,2,1,17,10,5,5,2,11,11,3,2,14,7,4,16,15,6,1,15,16,7,1,14,17,8,1,2,18,20,2,3,21,18,1,2,22,20,1}, b = {} },
  ss = { n = 24, o = {1,0,9,1,14,0,9,1,0,1,11,9,13,1,11,9,1,10,9,1,14,10,9,1,1,13,9,1,14,13,9,1,0,14,11,9,13,14,11,9,1,23,9,1,14,23,9,1}, a = {1,1,9,9,14,1,9,9,1,14,9,9,14,14,9,9}, b = {} },
  stim = { n = 24, o = {19,3,2,1,18,4,4,2,13,6,2,1,18,6,5,1,12,7,12,1,13,8,11,1,12,9,7,1,21,9,2,1,10,10,8,1,9,11,10,1,8,12,11,1,6,13,9,1,17,13,1,1,5,14,8,1,5,15,7,1,4,16,7,1,2,17,7,1,1,18,5,1,0,19,4,1,1,20,2,1}, a = {19,4,2,2,19,6,3,1,13,7,2,1,18,7,5,1,14,8,5,1,21,8,2,1,13,9,5,1,12,10,5,1,10,11,8,1,9,12,6,1,17,12,1,1,8,13,5,1,6,14,6,1,6,15,5,1,5,16,4,1,4,17,2,1,2,18,2,1,1,19,2,1}, b = {} },
}
local ICON_ART_KIND = {
  ['02eecd0b1fa49630'] = 'a537',
  ['032489cf1d439bba'] = 'a506',
  ['056de1c5e21e723e'] = 'a19',
  ['0949eeb3dc920324'] = 'a642',
  ['11c27d3babb38956'] = 'a210',
  ['12c8d71ac3897a5c'] = 'a614',
  ['2152d5147b0ac418'] = 'a102',
  ['255ebc5767d7ceec'] = 'a348',
  ['25aa2fd4643cf4ee'] = 'a208',
  ['26e40437ea275296'] = 'a350',
  ['2a18f81c44a26771'] = 'a106',
  ['2b5d3186ee3a4a84'] = 'a171',
  ['2e9d0bdc48b09e60'] = 'a251',
  ['3015626aa69f8d4d'] = 'a392',
  ['35a61296619cc47e'] = 'a393',
  ['372481e910c05a76'] = 'a469',
  ['3828e2051aa9e897'] = 'a653',
  ['39ab99895147a3bf'] = 'a144',
  ['43a58cb89cfa197c'] = 'a276',
  ['43eb1c3c1a1860e0'] = 'a600',
  ['49119612eb284a48'] = 'a364',
  ['4ef9a47109239a58'] = 'a633',
  ['51f50d6321f52f3d'] = 'c4r',
  ['52071f49263415e4'] = 'bas',
  ['5990123d142b16cb'] = 'a378',
  ['59c5ca839449b379'] = 'a619',
  ['5ec80f4f1cdb66cf'] = 'a657',
  ['5f3ec9bda2bd8553'] = 'a164',
  ['64cdb52aca152be1'] = 'a528',
  ['693028644d27ffef'] = 'a604',
  ['6cfcc7f8801a0266'] = 'a406',
  ['73d84eaae8c75342'] = 'a355',
  ['7617642765ac38c7'] = 'a336',
  ['773c4184e4bad0df'] = 'mdl',
  ['78a8185f63a70795'] = 'a450',
  ['79ccffd281e3f3a9'] = 'am',
  ['80932fa0ed6901d3'] = 'a560',
  ['88c2d09ad85a7c9f'] = 'a245',
  ['89c5493e08ca4207'] = 'a636',
  ['8ec3026b5f2e579a'] = 'a394',
  ['967ed15e0bae363b'] = 'a203',
  ['96de9cd50f7306e6'] = 'a571',
  ['96dfc6542aa22980'] = 'a478',
  ['97af34fbf093409c'] = 'a684',
  ['9ace8638421abc8e'] = 'a84',
  ['90001feac563d6a1'] = 'a420',
  ['9ea89ceea6f8e766'] = 'a420',
  ['9f80d67a12a7e40f'] = 'a389',
  ['a1a026c8bb37a96e'] = 'a66',
  ['a20683199dfc19e8'] = 'a307',
  ['a4e796f84801b40a'] = 'a193',
  ['a6a735accb4a327f'] = 'a110',
  ['a8cffb316f0b5c5f'] = 'a505',
  ['b0f1b354ba1d38d8'] = 'a207',
  ['b16c9d490aa59b77'] = 'a612',
  ['b2b5e0d185605f9e'] = 'a434',
  ['b49756795d9b0e68'] = 'a413',
  ['b4ca4c5b922f7965'] = 'stim',
  ['b814eece17533bc4'] = 'a237',
  ['b8feb0cc191c1ef3'] = 'a620',
  ['bb4b15b588f974fd'] = 'a234',
  ['bd6f4de16b9aedcd'] = 'sc',
  ['bf4cfd2aeabfb5a4'] = 'a48',
  ['bffcb4cd971a8eda'] = 'a396',
  ['c0b4502e67c7c867'] = 'cal',
  ['cc786f6491fe7e65'] = 'a341',
  ['d54b9505c0f72873'] = 'a525',
  ['da3c547d0e0e442f'] = 'rq',
  ['e49a5ae078aad407'] = 'a438',
  ['e60ae045e0090f4c'] = 'a277',
  ['e75cd68e858a12ac'] = 'a478',
  ['e8d5f49ad7780e54'] = 'a196',
  ['ee4c107b941ab7f4'] = 'a506',
  ['ee89cc10d80b6afb'] = 'a307',
  ['fe3b29b2cfa63f9b'] = 'a613',
}
local ICON_ART_LABEL = { CS = 'cs', RS = 'rs', SS = 'ss' }
-- (learned kinds that are in no group are always shown, as before)
local function icon_group_on(k)
  -- (0.5.29: kinds learned in game that are in no group - like the crate - follow Icons: Miscellaneous)
  local grp = k and ICON_GROUP[k] or 'other'
  -- (0.5.39: primaries and sidearms are never marked - the tester's menu clean-up removed that group)
  if grp == 'weapons' then return false end
  return SET['icons_' .. grp] ~= false
end
function LEARNED.path()
  local p = INI.path()
  return p and (p:gsub('_settings%.txt$', '_learned.txt')) or nil
end
function LEARNED.load()
  LEARNED.loaded = true
  for _, k in ipairs(DOG_SEEDS) do LEARNED.dog[k] = true end
  local p = LEARNED.path()
  if not p then return end
  local ok, f = pcall(io.open, p, 'rb')
  if not ok or not f then return end
  local okr, text = pcall(f.read, f, '*a')
  pcall(f.close, f)
  if not okr or type(text) ~= 'string' then return end
  local n = 0
  for line in string.gmatch(text, '[^\r\n]+') do
    local what, kind, rest = string.match(line, '^(%a+)%s+(%x+)%s*(.*)$')
    if what and rest ~= '' then LEARNED.when[kind] = rest end
  end
  for what, kind in string.gmatch(text, '(%a+)%s+(%x+)') do
    if LEARNED[what] and type(LEARNED[what]) == 'table' and #kind == 16 and not (what == 'icon' and ICON_NEVER[kind])
       and not (what == 'dog' and DOG_NEVER[kind]) then
      LEARNED[what][kind] = true; n = n + 1
    end
  end
  log('learned file: %d entries', n)
end
function LEARNED.save()
  local p = LEARNED.path()
  if not p then return end
  local lines = { '# ' .. NAME .. ': what it learned in game. Delete a line to forget it.' }
  for _, what in ipairs({ 'dog', 'icon', 'reticle', 'aim', 'torso' }) do
    local keys = {}
    for k in pairs(LEARNED[what]) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local note = LEARNED.when[k]
      if note and KNOWN_NAMES[k] then note = note:gsub('%s*%(.*%)$', '') .. ' (' .. KNOWN_NAMES[k] .. ')' end
      if not note and KNOWN_NAMES[k] then note = '# ' .. KNOWN_NAMES[k] end
      lines[#lines + 1] = what .. ' ' .. k .. (note and ('  ' .. note) or '')
    end
  end
  local ok, f = pcall(io.open, p, 'wb')
  if not ok or not f then log_once('learned_write', 'learned file not writable: %s', tostring(p)) return end
  pcall(f.write, f, table.concat(lines, '\n') .. '\n')
  pcall(f.close, f)
end
function LEARNED.add(what, kind, why)
  LEARNED.version = (LEARNED.version or 0) + 1                   -- (labels made from ids are worked out again)
  if not LEARNED.loaded then LEARNED.load() end
  if type(kind) ~= 'string' or LEARNED[what][kind] or (what == 'icon' and ICON_NEVER[kind]) or (what == 'dog' and DOG_NEVER[kind]) then return false end
  LEARNED[what][kind] = true
  -- (the tester wants to match each line with what was picked up: when it was learned, from their notes)
  local ok_d, t = pcall(os.date, '%Y-%m-%d %H:%M:%S')
  LEARNED.when[kind] = '# learned ' .. (ok_d and t or '?') .. (KNOWN_NAMES[kind] and (' (' .. KNOWN_NAMES[kind] .. ')') or '')
  log('learned: %s %s (%s)', what, kind, why or '')
  LEARNED.save()
  return true
end
-- (0.5.53, the tester's log 16:08:24: F11 in a mech took the mech's own body (1.2 m from the camera) as an aim target,
-- and Enemy Distance then lined up on it at 4-5 m. Vehicle bodies are never aim targets - every mech shares body
-- 79e4b3d2da5e45e3 - even when already in the learned file; F11 also skips anything within 5 m of the camera or 3 m
-- of your feet.)
local AIM_NEVER = { ['79e4b3d2da5e45e3'] = true,
  ['15e08c8f0cdd1e08'] = true, ['8874ca7170ceb53a'] = true,   -- (0.5.57: taken by accident near a lure mine, log 20:34-20:35)
  ['c8e2848574543b83'] = true,    -- (0.5.54: taken by a second F11 in a mech, 1.1 m from the camera - log 17:26:26)
  -- (1.0.5, the tester's log 2026-11-04: learned by accident long ago, lined up on all over every map, never animated -
  -- e913 = the rocks / standing stones (clip 09:36:09: 113-172 m across a field of them), 7218 = the ground or concrete
  -- that the "dead enemies" lay on, the tester thinks)
  ['e91301fb44578f30'] = true, ['7218376c4f3c839b'] = true }
function LEARNED.has(what, kind)
  if not LEARNED.loaded then LEARNED.load() end
  if what == 'icon' and kind ~= nil and not icon_group_on(kind) then return false end
  if what == 'icon' and kind ~= nil and ICON_NEVER[kind] then return false end   -- (0.5.42: even if learned)
  if what == 'icon' and kind ~= nil and ICON_BUILTIN[kind] and not LEARNED.forgot_builtin then return true end
  return kind ~= nil and LEARNED[what][kind] == true
end

-- keys: raw engine keyboard (fallback, and for the panel)
local KB = { idx = {}, held = {} }
function KB.index(name)
  local i = KB.idx[name]
  if i == nil then
    local K = S.Keyboard
    i = K and (try(K.button_index, name) or try(K.button_id, name)) or nil
    if type(i) ~= 'number' or i < 0 then i = false end
    KB.idx[name] = i
  end
  return i or nil
end
function KB.down(name)
  local i = KB.index(name)
  if not i then return false end
  local v = try(S.Keyboard.button, i)
  return v == true or (type(v) == 'number' and v > 0.5)
end
function KB.pressed(name)            -- press edge, from button state (works the same everywhere)
  local d = KB.down(name)
  local was = KB.held[name]
  KB.held[name] = d
  return d and not was
end

function HOST.setup_chef()
  pcall(CHEF.title, NAME)
  -- (1.0.3, a player: the long menu in sections. Chef Shared Loader 1.5.1 starts a heading at an option whose spec
  -- has heading = '...', and folds them in a mod with more than 20 rows; older versions ignore the field)
  local HEADINGS = { main = 'Main', veh = 'Vehicles', ext = 'Extras' }
  local last_grp = nil
  for _, o in ipairs(OPTS) do
    local spec = spec_of(o)
    local g = o.grp or 'main'
    if g ~= last_grp then spec.heading = HEADINGS[g]; last_grp = g end
    local v = try(CHEF.option, o.k, spec)
    if v ~= nil then SET[o.k] = clean(o, v) end
    SET.align = AIM_MODE[SET.aim_mode]
    local key = o.k
    pcall(CHEF.on_change, o.k, function(nv) set_value(key, nv, 'menu') end)
  end
  -- (1.0.4: Head Smoothing's 0 is off now - a new key; the old saved value + 20, once)
  if type(CHEF.load) == 'function' and type(CHEF.set) == 'function' and try(CHEF.load, 'smoothing_moved') == nil then
    local old = tonumber(try(CHEF.load, 'opt.head_smooth'))
    if old then
      local v = max(-20, min(30, old + 20))
      local got = try(CHEF.set, 'head_smoothing', v)
      SET.head_smoothing = tonumber(got) or v
      log('settings: Head Smoothing %d became %d (0 is off now)', old, SET.head_smoothing)
    end
    if type(CHEF.save) == 'function' then pcall(CHEF.save, 'smoothing_moved', true) end
  end
  -- (1.1.0: the test build's When You Go Down became On Death - Signal lost (3) or head-then-signal (4) carry over)
  if type(CHEF.load) == 'function' and type(CHEF.set) == 'function' and try(CHEF.load, 'death_moved') == nil then
    local old = tonumber(try(CHEF.load, 'opt.death_view'))
    if old == 3 or old == 4 then
      local got = try(CHEF.set, 'on_death', 2)
      SET.on_death = tonumber(got) or 2
      log('settings: When You Go Down became On Death: Signal lost')
    end
    if type(CHEF.save) == 'function' then pcall(CHEF.save, 'death_moved', true) end
  end
  for _, k in ipairs(KEYS) do
    if not k.boot then
      local b = try(CHEF.bind, k.binding or k.k, k.d, k.l)
      HOST.keys[k.k] = { chef = b, name = k.d }
    end
  end
  log('settings: Chef Shared Loader menu (F9)')
end
function HOST.setup_boot()
  local ini = INI.read()
  -- 0.1.0/0.1.1 had one set of vehicle offsets: they become both new sets; FRV booleans become the FRV choice
  for _, a in ipairs({ 'forward', 'up', 'side' }) do
    if ini['veh_' .. a] and not ini['mech_' .. a] then ini['mech_' .. a], ini['seat_' .. a] = ini['veh_' .. a], ini['veh_' .. a] end
  end
  for _, a in ipairs({ 'forward', 'up', 'side' }) do
    if ini['seat_' .. a] and not ini['emp_' .. a] then ini['emp_' .. a] = ini['seat_' .. a] end
  end
  if ini.smooth and not ini.head_smooth then
    local v = tonumber(ini.smooth)
    if v then ini.head_smooth = tostring(v - 20) end
  end
  if ini.death_view and not ini.on_death then          -- (1.1.0: When You Go Down -> On Death)
    ini.on_death = (ini.death_view == '3' or ini.death_view == '4') and '2' or '1'
  end
  if ini.head_smooth and not ini.head_smoothing then   -- (1.0.4: 0 is off now - the old value + 20)
    local v = tonumber(ini.head_smooth)
    if v then ini.head_smoothing = tostring(v + 20) end
  end
  if ini.pad_shortcut and not ini.pad_combo then   -- 0.1.1/0.1.2 combos: L3 + R3 and double-tap Down carry over
    ini.pad_combo = ini.pad_shortcut == '6' and '2' or (ini.pad_shortcut == '7' and '4' or '1')
  end
  if ini.emp_align and not ini.fgun_align then ini.fgun_align = ini.emp_align end   -- (0.5.39: split in two)
  if ini.mech_aim and not ini.mech_view then ini.mech_view = ini.mech_aim == '4' and '2' or '1' end
  if ini.align and not ini.aim_mode then ini.aim_mode = tostring(AIM_MENU[tonumber(ini.align) or 5] or 3) end   -- (0.5.50)
  if ini.cam_tank and not ini.tank_camera then ini.tank_camera = ini.cam_tank == 'false' and '1' or '2' end
  if ini.cam_frv and not ini.frv_camera then
    ini.frv_camera = ini.cam_frv == 'false' and '1' or (ini.frv_passenger == 'false' and '2' or '3')
  end
  local from_ini = 0
  for _, o in ipairs(OPTS) do
    if ini[o.k] ~= nil then SET[o.k] = clean(o, ini[o.k]); from_ini = from_ini + 1 end
    SET.align = AIM_MODE[SET.aim_mode]
  end
  local mom = rawget(_G, 'ModOptionsMenu')
  if type(mom) == 'table' and type(mom.register_option) == 'function' then
    local n = 0
    for _, o in ipairs(OPTS) do
      local sp = spec_of(o)
      if o.grp == 'veh' then sp.mod, sp.mod_id = NAME .. ' - Vehicles', MOD_ID .. '_vehicles'
      elseif o.grp == 'ext' then sp.mod, sp.mod_id = NAME .. ' - Extras', MOD_ID .. '_extras'
      else sp.mod, sp.mod_id = NAME, MOD_ID end
      sp.gap = o.gap == true
      local id = MOD_ID .. '.' .. o.k
      local ok, accepted, why = pcall(mom.register_option, id, sp)
      if ok and accepted then
        n = n + 1
        if ini[o.k] == nil then
          local got = try(mom.get, id)
          if got ~= nil then SET[o.k] = clean(o, got) end
          SET.align = AIM_MODE[SET.aim_mode]
        elseif type(mom.set) == 'function' then
          pcall(mom.set, id, SET[o.k])
        end
        local key = o.k
        pcall(mom.on_change, id, function(nv) set_value(key, nv, 'settings window') end)
      else
        log('option not registered: %s (%s)', id, tostring(why or accepted))
      end
    end
    HOST.mom = mom
    log('settings: %d options in HD2 Mod Setting GUI, %d from %s', n, from_ini, tostring(INI.path()))
  else
    log('settings: no ModOptionsMenu; %d from %s (in-game panel F10)', from_ini, tostring(INI.path()))
  end
  local mbb = rawget(_G, 'ModBindingsMenu')
  for _, k in ipairs(KEYS) do
    local h = { name = k.d }
    if type(mbb) == 'table' and type(mbb.register_binding) == 'function' then
      local ok, accepted = pcall(mbb.register_binding, MOD_ID .. '.' .. (k.binding or k.k), k.l, nil, { default = k.d })
      if ok and accepted then h.mbb = mbb; h.id = MOD_ID .. '.' .. (k.binding or k.k) end
    end
    HOST.keys[k.k] = h
  end
end
function HOST.setup_now()
  if HOST.setup then return end
  HOST.setup = true
  if CHEF then HOST.setup_chef() else HOST.setup_boot() end
end
function HOST.pressed(k)
  local h = HOST.keys[k]
  if not h then return false end
  if h.chef then return try(h.chef.pressed) == true end
  if h.mbb then return try(h.mbb.is_down, h.id) == true end
  return KB.pressed(h.name)
end
function HOST.enabled()
  if HOST.session_enabled ~= nil then return HOST.session_enabled end
  return SET.enabled
end
function HOST.notify(text)
  log('%s', text)
  if CHEF and type(CHEF.notify) == 'function' then pcall(CHEF.notify, text, 2) return end
  HOST.toast, HOST.toast_until = text, CLOCK.t + 1.6
end

-- ------------------------------------------------------------------------------------------------- world and units
local HELLDIVER_RESOURCE = 'content/fac_helldivers/cha_avatar/avatar_helldiver'
local HELLDIVER_KIND = '4d1c334d294dfa97'
local BAD_KIND = '46cab355bd8d4d37'        -- runtime-built units: asking where one is ends the game
local W = { world = nil, gen = 0, wid = 0 }  -- the world every handle below belongs to (wid: counts world changes)
local SHIP = { wid = -1, scan = nil, done = false, yes = false }   -- (the Super Destroyer test, below)
local CAM = { cam = nil, unit = nil, world = nil, next_scan = 0, scan = nil }
local ME = { unit = nil, head = nil, next_scan = 0, gate = nil, cam_track = nil, speed = 0 }
local KINDS = {}                           -- unit -> debug kind (weak keys)
setmetatable(KINDS, { __mode = 'k' })
local HEADS = setmetatable({}, { __mode = 'k' })     -- unit -> head node or false (0.5.42)
local CAMS = setmetatable({}, { __mode = 'k' })      -- unit -> number of cameras (0.5.42)

local function unit_kind(u)
  local k = KINDS[u]
  if k == nil then
    local nm = try(SUnit.debug_name, u)
    k = type(nm) == 'string' and (nm:match('#ID%[(%x+)%]') or nm) or false
    if type(k) == 'string' then k = k:lower() end
    KINDS[u] = k
  end
  return k or nil
end
local function is_bad(u)
  local k = unit_kind(u)
  return k == nil or k == BAD_KIND
end
local function is_helldiver(u)
  local r = tostring(try(SUnit.resource_name, u) or '')
  if r:find(HELLDIVER_KIND, 1, true) or r == HELLDIVER_RESOURCE then return true end
  local k = unit_kind(u)
  return k ~= nil and (k:find(HELLDIVER_KIND, 1, true) ~= nil or k == HELLDIVER_RESOURCE)
end

local VIEW                                  -- forward declared (camera state; below)
local MARK                                  -- forward declared (icons and reticle; below)
local HIDE                                  -- forward declared (hidden meshes and scales; below)
-- (1.1.0) On Death: the view after your Helldiver dies (DEATH.start / frame / draw / stop further down)
local DEATH = { on = false }
local function forget_all(why)
  if DEATH.on then DEATH.on = false end
  -- Never call the engine on the old handles here: their world may be gone.
  CAM.cam, CAM.unit, CAM.world, CAM.scan, CAM.next_scan, CAM.cands, CAM.heads = nil, nil, nil, nil, 0, nil, nil
  CAM.force_watch, CAM.bad_cam = nil, nil
  ME.unit, ME.head, ME.gate, ME.cam_track, ME.next_scan = nil, nil, nil, nil, 0
  if VIEW then VIEW.reset() end
  if HIDE then HIDE.forget() end
  if MARK then MARK.forget() end
  for u in pairs(KINDS) do KINDS[u] = nil end
  for u in pairs(HEADS) do HEADS[u] = nil end
  for u in pairs(CAMS) do CAMS[u] = nil end
  W.gen = W.gen + 1
  if why then log('handles dropped: %s', why) end
end
-- The world this frame (nil: none, or Chef Shared Loader says it is still settling: skip the frame). Handles are
-- dropped only when a different world shows up; a brief "no world" keeps them (same world, same units).
local function world_check()
  local mw
  if CHEF and type(CHEF.world) == 'function' then mw = try(CHEF.world) else mw = try(SApp.main_world) end
  if mw == nil then return nil end
  -- (1.0.1, the tester's Chef log: Chef keeps the same main world from the loading screen into the ship and after a
  -- mission; it counts a world change in its own world id, so a new id is a new world here too)
  local cid = nil
  if CHEF and type(CHEF.world_id) == 'function' then cid = try(CHEF.world_id) end
  -- (1.0.5, players' reports: a crash now and then when JOINING someone - their logs end in the ship's menus while
  -- the mod was looking for the camera over several frames. Joining tears worlds down, and a loader can keep handing
  -- out the same main world handle meanwhile. So: a main world that is not in the game's list of worlds is going
  -- away - nothing is touched; and when the list of worlds changes at all, every handle is dropped first.)
  local ws = try(SApp.worlds)
  if type(ws) == 'table' then
    local listed, sig = false, { #ws }
    for _, x in ipairs(ws) do
      if same(x, mw) then listed = true end
      sig[#sig + 1] = tostring(x)
    end
    sig = table.concat(sig, ' ')
    if not listed then
      if W.world ~= nil then forget_all('the world is going away (not in the list of worlds)'); W.world = nil end
      W.wsig = nil
      return nil
    end
    if W.wsig ~= nil and sig ~= W.wsig and W.world ~= nil then
      -- (1.1.1, the tester: "the Pelican camera didn't play" - the extraction cut makes worlds, and since 1.0.5 that
      -- dropped your Helldiver, so the seat view never started. In a mission, with your Helldiver and the camera in
      -- hand (both in the main world, which is still listed), only the searches that run over several frames start
      -- again. On the ship / in menus / while joining - where the crashes were - every handle still goes.)
      if same(mw, W.world) and not SHIP.yes and ME.unit and CAM.cam then
        CAM.scan, CAM.next_scan, CAM.cands, CAM.heads = nil, 0, nil, nil
        DEATH.scan = nil
        log('the list of worlds changed (%d worlds): your Helldiver and the camera kept (a mission)', #ws)
      else
        forget_all(fmt('the list of worlds changed (%d worlds)', #ws))
      end
    end
    W.wsig = sig
  end
  if not same(mw, W.world) then
    if W.world ~= nil then forget_all('new world') end
    W.world = mw
    W.wid = W.wid + 1
  elseif cid ~= nil and W.chef_id ~= nil and cid ~= W.chef_id then
    forget_all('new world (Chef world ' .. tostring(cid) .. ')')
    W.wid = W.wid + 1
  end
  if cid ~= nil then W.chef_id = cid end
  return W.world
end

-- the game's gameplay camera: a unit with a camera at its root, matching the engine's view camera
local function camera_ok(cam, u)
  local wx, wy, wz = xyz(try(SCam.world_position, cam))
  local lx, ly, lz = xyz(try(SCam.local_position, cam, u))
  if not wx or not lx then return false end
  return dist(wx, wy, wz, lx, ly, lz) < 0.01, wx, wy, wz
end
-- Finding it: a camera unit whose camera (any of its first 4 slots) sits where the engine's view camera is. When
-- none matches (the Super Destroyer), every camera near a Helldiver is watched, and the one that turns when you move
-- the view (mouse or stick) is the game camera.
local function find_camera()
  if CLOCK.t < CAM.next_scan then return false end
  local w = W.world
  if not w then return false end
  if CAM.cands then return CAM.watch() end
  local s = CAM.scan
  if not s then
    local units = try(SWorld.units, w)
    if type(units) ~= 'table' then CAM.next_scan = CLOCK.t + 1 return false end
    local pose = try(SWorld.debug_camera_pose, w)
    local px, py, pz
    if pose then px, py, pz = xyz(try(Mat.translation, pose)) end
    s = { units = units, i = 0, px = px, py = py, pz = pz, cands = {} }
    CAM.scan = s
  end
  local last = min(#s.units, s.i + 250)
  for i = s.i + 1, last do
    local u = s.units[i]
    if try(SUnit.alive, u) == true then
      local n = try(SUnit.num_cameras, u)
      if type(n) == 'number' and n > 0 then
        for slot = 1, min(n, 4) do
          local cam = try(SUnit.camera, u, slot)
          local ok, wx, wy, wz = false, nil, nil, nil
          if cam then ok, wx, wy, wz = camera_ok(cam, u) end
          if ok then
            if s.px and not (CAM.force_watch and same(cam, CAM.bad_cam)) and dist(wx, wy, wz, s.px, s.py, s.pz) < 0.05 then
              CAM.cam, CAM.unit, CAM.world, CAM.scan, CAM.how = cam, u, w, nil, 'view'
              CAM.found_t = CLOCK.t; log('game camera found (the view camera%s)', slot > 1 and (', slot ' .. slot) or '')
              return true
            end
            if #s.cands < 64 then s.cands[#s.cands + 1] = { cam = cam, unit = u, slot = slot, turns = 0, since = CLOCK.t } end
          end
        end
      end
    end
  end
  s.i = last
  if last >= #s.units then
    CAM.scan = nil
    CAM.next_scan = CLOCK.t + 1
    if #s.cands > 0 then
      CAM.cands, CAM.cands_since, CAM.cands_any_turn = s.cands, CLOCK.t, false
      log('the view camera did not match any camera: watching %d cameras for the one you turn', #s.cands)
    end
  end
  return false
end
function CAM.watch()
  local w = W.world
  -- heads of the Helldivers here (a few times a second is plenty)
  if not CAM.heads or CLOCK.t >= CAM.heads_at then
    local prev = CAM.heads or {}
    CAM.heads, CAM.heads_at = {}, CLOCK.t + 0.5
    for _, u in pairs(try(SWorld.units_by_resource, w, HELLDIVER_RESOURCE) or {}) do
      if try(SUnit.alive, u) == true then
        local n = try(SUnit.has_node, u, 'head') == true and try(SUnit.node, u, 'head') or nil
        local x, y, z = nil, nil, nil
        if type(n) == 'number' then x, y, z = xyz(try(SUnit.world_position, u, n)) end
        if x then CAM.heads[#CAM.heads + 1] = { x, y, z, u = u } end
      end
    end
    -- (0.4.9: back on your own ship, running off without turning, nothing matched for 15 s. A camera that moves
    -- with a Helldiver - same way, same distance, staying 1-6 m from its head - is the one following you.)
    local before = {}
    for _, hd in ipairs(prev) do if hd.u then before[hd.u] = hd end end
    for _, c in ipairs(CAM.cands) do
      local x, y, z = xyz(try(SCam.world_position, c.cam))
      if x and c.hx then
        local mx, my, mz = x - c.hx, y - c.hy, z - c.hz
        local step = sqrt(mx * mx + my * my + mz * mz)
        local with = false
        if step > 0.5 then
          for _, hd in ipairs(CAM.heads) do
            local b = before[hd.u]
            local dh = dist(x, y, z, hd[1], hd[2], hd[3])
            if b and dh > 1 and dh < 6 then
              local ex, ey, ez = hd[1] - b[1] - mx, hd[2] - b[2] - my, hd[3] - b[3] - mz
              if sqrt(ex * ex + ey * ey + ez * ez) < 0.4 * step then with = true break end
            end
          end
        end
        c.follow = with and (c.follow or 0) + 1 or 0
        if with then CAM.cands_any_turn = true end
      end
      c.hx, c.hy, c.hz = x, y, z
      -- (0.5.12: back on your own ship after a friend's, the view pose matched none of 44 cameras and nothing turned
      -- for 15 s while you stood still. A camera sitting where the game's sits behind a lone Helldiver - 1 to 3.5 m
      -- back, 0.3 to 1 m to its right, looking at it - is the one, once it has stayed there for 1.5 s.)
      local sits = false
      local pose = x and try(SCam.world_pose, c.cam)
      local fx, fy, fz = nil, nil, nil
      if pose then fx, fy, fz = xyz(try(Mat.forward, pose)) end
      if fx then
        local lone, n = nil, 0
        for _, hd in ipairs(CAM.heads) do
          if dist(x, y, z, hd[1], hd[2], hd[3]) < 10 then lone, n = hd, n + 1 end
        end
        if n == 1 then
          local vx, vy, vz = lone[1] - x, lone[2] - y, lone[3] - z
          local d = sqrt(vx * vx + vy * vy + vz * vz)
          local hl = sqrt(fx * fx + fy * fy)
          if d > 1e-3 and hl > 1e-3 then
            local ahead = (vx * fx + vy * fy + vz * fz) / d
            local r = -(vx * fy / hl - vy * fx / hl)          -- how far the camera sits to the Helldiver's right
            -- (0.5.31: after the ship walk-in the camera sat 0.45 m to the LEFT and was missed for 2 s: either side now)
            sits = d >= 1.0 and d <= 3.5 and ahead > 0.75 and abs(r) <= 1.0
            -- (diagnostics: the nearest camera to a lone Helldiver, what it measured)
            if not CAM.sit_best or d < CAM.sit_best[1] then CAM.sit_best = { d, r, ahead, c.slot } end
          end
        end
        CAM.sit_n = n
      end
      c.sits = sits and (c.sits or 0) + 1 or 0
    end
  end
  local sitting, n_sit = nil, 0
  for _, c in ipairs(CAM.cands) do if (c.sits or 0) >= 2 then sitting, n_sit = c, n_sit + 1 end end   -- (1 s; was 1.5)
  if SET.diagnostics and CLOCK.t >= (CAM.sit_log or 0) then
    CAM.sit_log = CLOCK.t + 2
    local b = CAM.sit_best
    log('watching: %d cameras; nearest one behind a lone Helldiver: %s', #CAM.cands,
      b and fmt('%.2f m away, %.2f m to its right, facing %.2f (slot %d)', b[1], b[2], b[3], b[4]) or ('none (Helldivers within 10 m of a camera: ' .. tostring(CAM.sit_n) .. ')'))
    CAM.sit_best = nil
  end
  if n_sit == 1 and not same(sitting.cam, CAM.bad_cam) then
    CAM.cam, CAM.unit, CAM.world, CAM.how = sitting.cam, sitting.unit, w, 'sits'
    ME.next_scan = CLOCK.t + 0.5
    CAM.cands, CAM.heads, CAM.force_watch = nil, nil, nil
    CAM.found_t = CLOCK.t; log('game camera found (the camera sitting behind your Helldiver, slot %d)', sitting.slot)
    return true
  end
  for _, c in ipairs(CAM.cands) do
    if (c.follow or 0) >= 3 and not same(c.cam, CAM.bad_cam) then
      CAM.cam, CAM.unit, CAM.world, CAM.how = c.cam, c.unit, w, 'followed'
      ME.next_scan = CLOCK.t + 0.5
      CAM.cands, CAM.heads, CAM.force_watch = nil, nil, nil
      CAM.found_t = CLOCK.t; log('game camera found (the camera that follows a Helldiver, slot %d)', c.slot)
      return true
    end
  end
  -- (0.2.7: right after the walk-in the game's view was between cameras, nothing matched, and the mod watched for
  -- 15 s. While watching, any candidate the game's view lands on is taken at once.)
  if CLOCK.t >= (CAM.view_at or 0) then
    CAM.view_at = CLOCK.t + 0.25
    local vp = try(SWorld.debug_camera_pose, w)
    local vx, vy, vz = nil, nil, nil
    if vp then vx, vy, vz = xyz(try(Mat.translation, vp)) end
    if vx then
      for _, c in ipairs(CAM.cands) do
        if not same(c.cam, CAM.bad_cam) then
          local x, y, z = xyz(try(SCam.world_position, c.cam))
          if x and dist(x, y, z, vx, vy, vz) < 0.05 then
            CAM.cam, CAM.unit, CAM.world, CAM.how = c.cam, c.unit, w, 'view'
            CAM.cands, CAM.heads, CAM.force_watch = nil, nil, nil
            CAM.found_t = CLOCK.t; log('game camera found (the view camera, while watching)')
            return true
          end
        end
      end
    end
  end
  -- (0.3.6: back on your own ship the game's camera was not among the cameras watched and it took ~25 s. With no
  -- view match and nothing turning for 4 s, the cameras are looked through again.)
  if CLOCK.t - CAM.cands_since > 4 and not CAM.cands_any_turn then
    local nd
    local vp = try(SWorld.debug_camera_pose, w)
    local vx, vy, vz = nil, nil, nil
    if vp then vx, vy, vz = xyz(try(Mat.translation, vp)) end
    if vx then
      for _, c in ipairs(CAM.cands) do
        local x, y, z = xyz(try(SCam.world_position, c.cam))
        if x then local d = dist(x, y, z, vx, vy, vz); if not nd or d < nd then nd = d end end
      end
    end
    CAM.cands, CAM.heads, CAM.next_scan = nil, nil, CLOCK.t
    log('watching: nothing matched in 4 s, looking through the cameras again (the view camera is %s m from the nearest one watched)',
      nd and fmt('%.2f', nd) or '?')
    return false
  end
  local best
  for _, c in ipairs(CAM.cands) do
    local x, y, z = xyz(try(SCam.world_position, c.cam))
    local pose = try(SCam.world_pose, c.cam)
    local fx, fy, fz = nil, nil, nil
    if pose then fx, fy, fz = xyz(try(Mat.forward, pose)) end
    if x and fx then
      if c.fx and dist(fx, fy, fz, c.fx, c.fy, c.fz) > 1e-3 then c.turns = c.turns + 1; if c.near then CAM.cands_any_turn = true end end
      c.fx, c.fy, c.fz = fx, fy, fz
      c.near = false
      for _, h in ipairs(CAM.heads) do
        if dist(x, y, z, h[1], h[2], h[3]) < 15 then c.near = true break end
      end
      if c.near and c.turns >= 5 and (not best or c.turns > best.turns) then best = c end
    end
  end
  if best then
    CAM.cam, CAM.unit, CAM.world, CAM.how = best.cam, best.unit, w, 'turned'
    ME.next_scan = CLOCK.t + 1.0          -- (the ship's walk-in: let the camera settle first)
    CAM.cands, CAM.heads, CAM.force_watch = nil, nil, nil
    CAM.found_t = CLOCK.t; log('game camera found (the camera you turn, slot %d, %d turns)', best.slot, best.turns)
    return true
  end
  if CLOCK.t - CAM.cands_since > 15 then
    CAM.cands, CAM.heads, CAM.next_scan, CAM.force_watch = nil, nil, CLOCK.t + 1, nil
    log('no camera turned near a Helldiver in 15 s: scanning again')
  end
  return false
end

-- your Helldiver: the one whose head is just in front of the game camera
local REINFORCE = { high = 80, wait = 45 }   -- the drop: camera this far above where you went down; give up after
local PICK = { hip_d = 3.2, hip_r = 0.55, aim_d = 1.3, aim_r = 0.33, good = 2.5, margin = 0.8, far = 15,
               cone = math.cos(rad(60)), rescan = 0.25, walk_in = 5 }
ME.reject = {}            -- unit -> time until which it is not picked again (the camera did not follow it)
local function helldivers(w)
  local list = try(SWorld.units_by_resource, w, HELLDIVER_RESOURCE)
  if type(list) == 'table' and next(list) ~= nil then return list end
  if CLOCK.t < (ME.full_at or 0) then return {} end
  ME.full_at = CLOCK.t + 2
  return try(SWorld.units, w) or {}
end
-- (0.5.42: kept per unit - a unit's nodes never change, and the scans asked every unit again every 2 s)
local function head_of(u)
  local c = HEADS[u]
  if c ~= nil then return c or nil end
  local n = nil
  if try(SUnit.has_node, u, 'head') == true then
    n = try(SUnit.node, u, 'head')
    if type(n) ~= 'number' or n < 1 then n = nil end
  end
  HEADS[u] = n or false
  return n
end
local function num_cams(u)
  local c = CAMS[u]
  if c == nil then c = try(SUnit.num_cameras, u) or 0; CAMS[u] = c end
  return c
end
local function gated(u)
  if not ME.gate then return false end
  for _, g in ipairs(ME.gate.units) do if same(g, u) then return true end end
  return false
end
function ME.probe_heads(w, cx, cy, cz)
  if CLOCK.t < (ME.probe_at or 0) then return end
  ME.probe_at = CLOCK.t + 20
  local units = try(SWorld.units, w)
  if type(units) ~= 'table' then return end
  local found = {}
  for _, u in ipairs(units) do
    if try(SUnit.alive, u) == true and not is_bad(u) then
      local n = head_of(u)
      if n then
        local x, y, z = xyz(try(SUnit.world_position, u, n))
        if x then
          local d = dist(x, y, z, cx, cy, cz)
          if d < 20 then found[#found + 1] = { d = d, k = tostring(unit_kind(u)), r = tostring(try(SUnit.resource_name, u)) } end
        end
      end
    end
  end
  table.sort(found, function(a, b) return a.d < b.d end)
  local parts = {}
  for i = 1, min(8, #found) do parts[i] = fmt('%.1f m %s (%s)', found[i].d, found[i].k, found[i].r) end
  log('units with a head bone within 20 m of the camera: %s', #parts > 0 and table.concat(parts, '; ') or 'none')
  -- and every Helldiver-model unit in the world (with or without a head bone), and where the view camera is
  local hd = {}
  for _, u in ipairs(units) do
    if #hd < 6 and try(SUnit.alive, u) == true and not is_bad(u) and is_helldiver(u) then
      local x, y, z = xyz(try(SUnit.world_position, u, 1))
      hd[#hd + 1] = fmt('%s m, head bone %s', x and fmt('%.1f', dist(x, y, z, cx, cy, cz)) or '?', tostring(head_of(u) ~= nil))
    end
  end
  local vx, vy, vz
  local pose = try(SWorld.debug_camera_pose, w)
  if pose then vx, vy, vz = xyz(try(Mat.translation, pose)) end
  log('Helldiver-model units: %s; the view camera is %s m from the camera the mod uses; %d worlds',
    #hd > 0 and table.concat(hd, '; ') or 'none', vx and fmt('%.1f', dist(vx, vy, vz, cx, cy, cz)) or '?', #(try(SApp.worlds) or {}))
end
-- The game camera sits in the same place relative to your own head (measured in game: about 3.2 m away and 0.55 m
-- to the right at hip, 1.3 m and 0.33 m while aiming). Each Helldiver in front of the camera gets a score for how
-- far it is from that place; the best one is yours if it is clearly the best. A camera far from every Helldiver (the
-- Destroyer, a camera still settling after a landing) is only trusted when one Helldiver is in front of it, and
-- confirm_me below lets go of a wrong pick.
local function find_me(cx, cy, cz, fx, fy, fz, aiming)
  if CLOCK.t < ME.next_scan then return false end
  ME.next_scan = CLOCK.t + PICK.rescan
  local w = W.world
  -- (on the Destroyer nobody is reinforcing: a "down" there was a menu preview going away; stop waiting after 2 s)
  if ME.gate and SHIP.yes and CLOCK.t - ME.gate.since > 2 then
    log('on the Destroyer: not waiting for a reinforcement')
    ME.gate = nil
  end
  -- (0.5.33: down, then leaving the mission - the ship came back as the same world handle, so no world change was
  -- seen and the mod waited the full 45 s. The mission's units going away - fewer than half left - ends the wait,
  -- and the Super Destroyer test runs again.)
  if ME.gate and ME.gate.n then
    local n_now = try(SWorld.num_units, w)
    if type(n_now) == 'number' and n_now < ME.gate.n * 0.5 then
      log('the mission went away (%d -> %d units): not waiting for a reinforcement', ME.gate.n, n_now)
      ME.gate = nil
      SHIP.wid = -1
    end
  end
  if ME.gate and CLOCK.t - ME.gate.since < 3 then
    for _, u in pairs(helldivers(w)) do
      if not gated(u) and not is_bad(u) and is_helldiver(u) then ME.gate.units[#ME.gate.units + 1] = u end
      -- (0.5.41: someone else standing up - head 1 m or more above their feet - means you are not alone; bodies
      -- lying about, your own from earlier deaths included, do not count)
      if not same(u, ME.gate.units[1]) and try(SUnit.alive, u) == true and not is_bad(u) then
        local n = head_of(u)
        local hz_ = n and select(3, xyz(try(SUnit.world_position, u, n)))
        local fz_ = hz_ and select(3, xyz(try(SUnit.world_position, u, 1)))
        if hz_ and fz_ and hz_ - fz_ >= 1.0 then ME.gate.others = true end
      end
    end
    return false
  end
  -- (0.4.9, multiplayer: while you were down the game camera followed a teammate from just where it follows you, and
  -- he was taken for you. Your new Helldiver comes by Hellpod, and the camera rides it down from far above: nothing
  -- is picked before that. No drop in 45 s: it was not a real "down" - anyone, your old body too, can be picked.)
  if ME.gate and not SHIP.yes and not ME.gate.drop then
    ME.gate.top = max(ME.gate.top or -1e9, cz - (ME.gate.z or cz))
    -- (0.5.41, the tester's clip: on a Commando mission (solo) the reinforcement was never seen - no camera ride
    -- from far above was logged - and the mod waited the full 45 s. Alone when you went down (no other Helldiver
    -- seen in the first 3 s), there is nobody the camera could follow instead: a new Helldiver is yours.)
    local solo = not ME.gate.others
    if solo and not ME.gate.solo_said then
      ME.gate.solo_said = true
      log('reinforcement: you were alone when you went down: any new Helldiver the camera settles behind is yours')
    end
    if cz > (ME.gate.z or cz) + REINFORCE.high then
      ME.gate.drop = true
      log('reinforcement: the camera rides your Hellpod down')
    elseif solo and CLOCK.t - ME.gate.since < REINFORCE.wait then
      -- (go on to the pick below: your old body is still ignored)
    elseif CLOCK.t - ME.gate.since < REINFORCE.wait then
      return false
    else
      log('no reinforcement drop in %d s (the camera went at most %.0f m above where you went down): looking for your Helldiver again (any Helldiver)',
        REINFORCE.wait, ME.gate.top or 0)
      ME.gate = nil
    end
  end
  -- (just out of a Warbond / Superstore preview: the camera is still on its way back from it)
  if SHIP.yes and CLOCK.t - (VIEW.menu_t or -10) < 0.2 then return false end
  local hl = sqrt(fx * fx + fy * fy)
  if hl < 1e-3 then return false end
  local td, tr = PICK.hip_d, PICK.hip_r
  if aiming then td, tr = PICK.aim_d, PICK.aim_r end
  local list, seen = {}, {}
  for _, u in pairs(helldivers(w)) do
    if not gated(u) and not (ME.reject[u] and CLOCK.t < ME.reject[u]) and not is_bad(u) and is_helldiver(u)
       and try(SUnit.alive, u) == true then
      local n = head_of(u)
      local hx, hy, hz = nil, nil, nil
      if n then hx, hy, hz = xyz(try(SUnit.world_position, u, n)) end
      if hx then
        local d = dist(hx, hy, hz, cx, cy, cz)
        local along = (hx - cx) * fx + (hy - cy) * fy + (hz - cz) * fz
        if #seen < 4 then seen[#seen + 1] = fmt('%.1f m (cos %.2f)', d, d > 0 and along / d or 0) end
        if d > 0.05 and d < PICK.far and along / d > PICK.cone then
          local r = ((cx - hx) * fy - (cy - hy) * fx) / hl          -- how far right of the head the camera is
          list[#list + 1] = { u = u, n = n, d = d, r = r, score = abs(d - td) + 1.5 * abs(r - tr) }
        end
      end
    end
  end
  table.sort(list, function(a, b) return a.score < b.score end)
  local best, second = list[1], list[2]
  local why
  if not best then why = 'no Helldiver in front of the camera'
  elseif best.score > PICK.good and #list > 1 then why = 'the camera is not where it sits for any of them yet'
  elseif best.score > PICK.good and ME.gate then why = 'after your reinforcement, waiting for the camera to settle behind you'
  elseif best.score > PICK.good and ME.speed > 1.5 then why = 'the camera is still moving'
  elseif best.score > PICK.good and not SHIP.done then why = 'not known yet whether this is the Destroyer'
  elseif best.score > PICK.good and SHIP.yes and (not same(ME.lone_u, best.u) or CLOCK.t - ME.lone_t < PICK.walk_in) then
    if not same(ME.lone_u, best.u) then ME.lone_u, ME.lone_t = best.u, CLOCK.t end
    why = 'the camera is still settling (the Destroyer walk-in)'
  elseif second and second.score - best.score < PICK.margin and not (best.score < 1.0 and second.score - best.score >= 0.4) then
    why = 'two Helldivers fit about as well'
  end
  if why then
    if SET.diagnostics and CLOCK.t >= (ME.why_at or 0) then
      ME.why_at = CLOCK.t + 3
      local parts = {}
      for i = 1, min(3, #list) do parts[i] = fmt('%.2f m / %.2f m right (score %.2f)', list[i].d, list[i].r, list[i].score) end
      log('looking for your Helldiver: %s; %d in front: %s; Helldivers seen: %s; %d units in the world', why, #list,
        #parts > 0 and table.concat(parts, ', ') or '-', #seen > 0 and table.concat(seen, ', ') or 'none',
        try(SWorld.num_units, w) or -1)
      if #list == 0 then ME.probe_heads(w, cx, cy, cz) end
    end
    return false
  end
  ME.unit, ME.head, ME.pick_d = best.u, best.n, best.d
  -- (picked as the only Helldiver in front of a camera far from the usual place, the Destroyer: it is held to
  -- the fit it had when picked, not to the usual place)
  -- (0.3.6: after a mission a teammate standing next to you was picked and kept; with others around, the fit
  -- has to stay closer to the one it was picked with)
  ME.confirm = { moved = 0, limit = #list > 1 and min(PICK.good, best.score + 1.0) or max(PICK.good, best.score + 1.5) }
  log('your Helldiver found, %.2f m in front of the camera, the camera %.2f m to its right (score %.2f, %d in front)%s',
    best.d, best.r, best.score, #list, ME.gate and ' (after going down)' or '')
  ME.gate = nil
  if HIDE then HIDE.new_avatar() end
  return true
end
-- Is it really yours? Over the camera's first 8 m of travel after a pick, the game camera has to keep sitting where
-- it sits for your own Helldiver (the same score as the pick). A camera settling in after a landing only fits better;
-- a teammate's head drifts out of that place as you both move. A poor fit that lasts 0.75 s lets the pick go, and
-- that Helldiver is not picked again for 8 s.
local function confirm_me(me, cx, cy, cz, fx, fy, hx, hy, hz, aiming)
  local c = ME.confirm
  if not c or c.done then return true end
  local hl = sqrt(fx * fx + fy * fy)
  if hl < 1e-3 then return true end
  local d = dist(cx, cy, cz, hx, hy, hz)
  local r = ((cx - hx) * fy - (cy - hy) * fx) / hl
  local td, tr = PICK.hip_d, PICK.hip_r
  if aiming then td, tr = PICK.aim_d, PICK.aim_r end
  local score = abs(d - td) + 1.5 * abs(r - tr)
  if c.x then c.moved = c.moved + dist(cx, cy, cz, c.x, c.y, c.z) end
  c.x, c.y, c.z = cx, cy, cz
  if score > (c.limit or PICK.good) then
    c.bad_since = c.bad_since or CLOCK.t
    if CLOCK.t - c.bad_since >= 0.75 then
      log('that Helldiver is not yours (the camera sits %.2f m away, %.2f m to its right: score %.2f): looking again', d, r, score)
      ME.reject[me] = CLOCK.t + 8
      return false
    end
  else
    c.bad_since = nil
  end
  if c.moved >= 8 then
    c.done = true
    if SET.diagnostics then log('your Helldiver confirmed (the camera followed it for %.1f m)', c.moved) end
  end
  return true
end
local function lose_me(why)
  if ME.unit then log('lost your Helldiver (%s)', why) end
  if why == 'down' then
    -- (z: where you went down, to see the reinforcement camera come from far above)
    ME.gate = { units = {}, since = CLOCK.t, z = ME.last_z, drop = false, n = W.world and try(SWorld.num_units, W.world) or nil }
    if ME.unit then ME.gate.units[1] = ME.unit end
  end
  -- (0.5.36: leaving a mission early your Helldiver just vanishes, and the ship loads into the same world handle -
  -- the Super Destroyer test never ran again and the ship's hellpod got the mission's first person. Once the
  -- mission's units go away (fewer than half left), the test runs again while the ship loads in.)
  -- (0.5.37: interact pressed just before leaving a mission: the whole mission unloaded inside the 3 s watch and a
  -- mission unit was learned (6159443b7701923b at 15:08:42, 44fbf698caf309d7 at 14:54:49). Nothing is learned now.)
  if why == 'gone' and MARK then MARK.watch, MARK.body_watch = nil, nil end
  if why == 'gone' and W.world then
    local n = try(SWorld.num_units, W.world)
    if type(n) == 'number' then SHIP.gone_n, SHIP.gone_t = n, CLOCK.t end
  end
  if HIDE then HIDE.restore_all(true) end
  ME.unit, ME.head = nil, nil
end

-- ------------------------------------------------------------------------------------------------- what you are doing
-- Animation state values (the 14th, 9th, ... values Unit.animation_get_state returns), as other mods found them on
-- the current game build. Unknown values are logged (diagnostics) so the tables can grow.
local RAG_STATES = { [281] = true, [297] = true, [298] = true }   -- (1.1.1: layer 9 while ragdolled)
local ST = {
  ON_FOOT = { [36] = true, [3] = true, [98] = true, [101] = true },   -- 98/101: hard landing after a big drop
  MECH = { [25] = true, [26] = true },
  FRV = { [60] = true, [61] = true, [62] = true, [63] = true, [64] = true, [65] = true, [66] = true, [67] = true, [68] = true },
  FRV_DRIVER = { [63] = true, [64] = true },
  -- (1.0.9) the Gator (mission vehicle), from the tester's log: the driver's seat 72 (left by 77) and the gunner's 83
  -- (got in by 75, left by 81). Always first person, with its own offsets
  GATOR = { [72] = true, [83] = true, [75] = true, [77] = true, [81] = true },
  GATOR_GUN = { [83] = true, [75] = true, [81] = true },             -- (the tester: the second seat, 83, is the gunner)
  FRV_GUNNER = { [60] = true },                                      -- the machine gun on the back (seen in game)
  -- getting into (41-45) and out of (52-58) an FRV seat (41/42/44/45/52/54/56/58 seen in game; the others guessed)
  FRV_MOVE = { [39] = true, [48] = true, [41] = true, [42] = true, [43] = true, [44] = true, [45] = true, [52] = true, [53] = true, [54] = true,
               [55] = true, [56] = true, [57] = true, [58] = true },
  TANK_MOVE = { [100] = true },                                      -- getting out of a tank (seen after the gunner seat)
  -- boarding the Pelican at extraction (89), seated (90; 93 seen in multiplayer while waiting for the others)
  PELICAN = { [89] = true, [90] = true, [91] = true, [92] = true, [93] = true, [94] = true },
  TANK = { [96] = true, [97] = true, [99] = true, [102] = true },
  EMPLACEMENT = { [21] = true, [22] = true, [23] = true, [27] = true, [86] = true, [87] = true, [88] = true },
  MAP = 15, HELLPOD = 17, DEATH = 103,
  TERMINAL = { [217] = true, [218] = true, [220] = true, [221] = true, [223] = true, [225] = true },
  LEAVE_MAP = 224, INTERACT_START = 252, INTERACT_END = 253,
  AIR = { [277] = true, [278] = true, [207] = true, [208] = true }, LANDING = 282,
}
local ANIM = { unit = nil, hold = nil, failed = false, dead_since = nil, air = false, air_since = 0, l = {} }
local function root_xyz(u) return xyz(try(SUnit.world_position, u, 1)) end
local function classify(me)
  if ANIM.failed then return 'foot' end
  if not same(ANIM.unit, me) then ANIM.unit, ANIM.hold, ANIM.dead_since, ANIM.air = me, nil, nil, false end
  local st = { pcall(SUnit.animation_get_state, me) }
  if not st[1] then
    ANIM.failed = true
    log('animation states not available (%s): always on foot', tostring(st[2]))
    return 'foot'
  end
  local l4, l5, l9, l14, l22 = st[5], st[6], st[10], st[15], st[23]
  ANIM.l[4], ANIM.l[5], ANIM.l[9], ANIM.l[14], ANIM.l[22] = l4, l5, l9, l14, l22
  do
    local rx, ry, rz = root_xyz(me)
    -- (0.5.29: before any early return - in a hellpod this never ran in 0.5.28)
    -- (how fast your Helldiver moves: a hellpod falling from orbit)
    if rx and ANIM.px and CLOCK.dt > 0 then
      local v = dist(rx, ry, rz, ANIM.px, ANIM.py, ANIM.pz) / CLOCK.dt
      if v > 15 then ANIM.fast_t = CLOCK.t end
      if v > 0.5 then ANIM.move_t = CLOCK.t end
      -- (1.1.1: ground speed, smoothed over ~0.25 s - Sprint FOV Change tells a sprint from a jog by it)
      local hv = sqrt((rx - ANIM.px) ^ 2 + (ry - ANIM.py) ^ 2) / CLOCK.dt
      if hv < 30 then ANIM.hv = (ANIM.hv or 0) + (hv - (ANIM.hv or 0)) * (1 - exp(-CLOCK.dt / 0.12)) end
    end
    ANIM.px, ANIM.py, ANIM.pz = rx, ry, rz
    if l14 == ST.HELLPOD then ANIM.pod_since = ANIM.pod_since or CLOCK.t else ANIM.pod_since = nil end
  end
  -- down: the death layer at once; "layers 5 and 22 both 0" only when it lasts 0.4 s (a dive looks like it briefly)
  if l14 == ST.DEATH then return 'dead' end
  -- (0.5.27: getting into a hellpod on the ship looked like going down - layers 5 and 22 at 0 - and the mod waited 45 s
  -- for a reinforcement that never came)
  if l14 == ST.HELLPOD then ANIM.dead_since = nil return 'hellpod' end
  -- (0.5.43, the tester: regular reinforcements flicked between first person and the game camera on the fall from
  -- orbit. A reinforcement's pod is layer 9 = 299 (layer 14 stays 36, "on foot") - falling and landed alike, Commando
  -- too. As a hellpod: the game camera while it falls fast, first person once it has landed.)
  if l9 == 299 then ANIM.dead_since = nil return 'hellpod' end
  if l5 == 0 and l22 == 0 then
    ANIM.dead_since = ANIM.dead_since or CLOCK.t
    if CLOCK.t - ANIM.dead_since >= 0.4 then return 'dead' end
  else
    ANIM.dead_since = nil
  end
  -- terminals and interactions: held until they end or you walk away
  local rx, ry, rz = root_xyz(me)
  if not ANIM.hold then
    if ST.TERMINAL[l9] then ANIM.hold = { kind = 'terminal', l9 = l9, x = rx, y = ry, z = rz }
    elseif l9 == ST.INTERACT_START then ANIM.hold = { kind = 'interaction', x = rx, y = ry, z = rz } end
    if ANIM.hold and SET.diagnostics then log('terminal/interaction started (layer 9 = %s)', tostring(l9)) end
  end
  if ANIM.hold then
    local h = ANIM.hold
    local moved = rx and h.x and dist(rx, ry, rz, h.x, h.y, h.z) > 0.6
    -- (on the ship, leaving the war table left you "at a terminal" until you moved: layer 9 back at 0 for 0.3 s ends it)
    if h.kind == 'terminal' and (SHIP.yes or h.l9 == 223) and l9 == 0 then h.zero = h.zero or CLOCK.t else h.zero = nil end
    local ended = (h.kind == 'terminal' and l9 == ST.LEAVE_MAP and not SHIP.yes)
      or (h.kind == 'terminal' and h.zero ~= nil and CLOCK.t - h.zero > 0.3)
      or (h.kind == 'interaction' and (l9 == ST.INTERACT_END or l9 == 0))
    if ended or moved then ANIM.hold = nil else return 'terminal' end
  end
  if ST.AIR[l9] then
    if not ANIM.air then ANIM.air_since = CLOCK.t end
    ANIM.air = true
  elseif l9 == ST.LANDING or l9 == 0 then
    ANIM.air = false
  end
  if ANIM.air and CLOCK.t - ANIM.air_since > 10 then ANIM.air = false end
  if type(l14) ~= 'number' or ST.ON_FOOT[l14] then return ANIM.air and 'air' or 'foot' end
  ANIM.air = false
  if l14 == ST.MAP then return 'map' end
  if l14 == ST.HELLPOD then return 'hellpod' end
  if ST.EMPLACEMENT[l14] then return 'emplacement' end
  if ST.MECH[l14] then return 'mech' end
  if ST.GATOR_GUN[l14] then return 'gator_gun' end
  if ST.GATOR[l14] then return 'gator' end
  if ST.FRV_GUNNER[l14] then return 'frv_gunner' end
  if ST.FRV[l14] then return ST.FRV_DRIVER[l14] and 'frv_driver' or 'frv_passenger' end
  if ST.FRV_MOVE[l14] then return 'frv_moving' end
  if ST.TANK_MOVE[l14] then return 'tank_moving' end
  if ST.PELICAN[l14] then return 'pelican' end
  if ST.TANK[l14] then return 'tank' end
  log_once('l14_' .. tostring(l14), 'unknown state (layer 14 = %s): game camera', tostring(l14))
  return 'other'
end
-- which tank seat a layer 14 value is (a first guess from what earlier mods logged; the log names each seat used)
-- (tested in game: 96 is the gunner; 102 is both the driver and the passengers - the game camera sits about 11 m
-- behind the driver and about 4 m behind a passenger, which tells them apart; 97 shows for a moment getting in)
local TANK_SEAT = { [96] = 'gun', [97] = 'gun', [99] = 'pas', [102] = 'pas' }
local function tank_seat(far)
  local l14 = ANIM.l[14]
  local seat = TANK_SEAT[l14] or 'pas'
  if l14 == 102 and far and far > 7 then seat = 'drv' end
  return seat
end
-- The Super Destroyer: a world with the bridge's galaxy table / campaign units in it (the kinds Webbox verified).
-- Looked for once per world, a few hundred units a frame.
local SHIP_KINDS = { ['3b9bcf29e38da0a6'] = true, ['2acb27102212ae91'] = true }
function SHIP.step()
  local w = W.world
  if not w then return end
  -- keyed on world changes, not on the world handle: the engine compares worlds by value, and a world that comes
  -- back after a loading screen can compare equal to the one before it (0.2.3 never looked at the Destroyer again)
  if SHIP.gone_n then
    local n = try(SWorld.num_units, w)
    if CLOCK.t - SHIP.gone_t > 120 then SHIP.gone_n = nil
    elseif type(n) == 'number' and n < SHIP.gone_n * 0.5 then
      log('the mission went away (%d -> %d units): checking for the Super Destroyer again', SHIP.gone_n, n)
      SHIP.gone_n, SHIP.wid = nil, -1
    end
  end
  if SHIP.wid ~= W.wid then
    SHIP.wid, SHIP.scan, SHIP.done, SHIP.yes, SHIP.since, SHIP.count, SHIP.recheck, SHIP.said =
      W.wid, nil, false, false, CLOCK.t, 0, 0, nil
  end
  if SHIP.done then
    -- a world still filling in (scanned while it loaded): look again whenever it has grown, for its first minute
    if SHIP.yes or CLOCK.t - SHIP.since > 60 or CLOCK.t < SHIP.recheck then return end
    SHIP.recheck = CLOCK.t + 3
    local n = try(SWorld.num_units, w)
    if type(n) ~= 'number' or n <= SHIP.count * 1.2 + 20 then return end
    SHIP.done = false
  end
  local s = SHIP.scan
  if not s then
    local units = try(SWorld.units, w)
    if type(units) ~= 'table' then return end
    s = { units = units, i = 0 }
    SHIP.scan, SHIP.count = s, #units
  end
  local last = min(#s.units, s.i + 200)
  for i = s.i + 1, last do
    local k = unit_kind(s.units[i])
    if k and SHIP_KINDS[k] then SHIP.yes = true break end
  end
  s.i = last
  if SHIP.yes or last >= #s.units then
    SHIP.done, SHIP.scan = true, nil
    if SHIP.said ~= SHIP.yes then
      SHIP.said = SHIP.yes
      log('this world is %s (%d units)', SHIP.yes and 'the Super Destroyer' or 'not the Super Destroyer (a mission)', SHIP.count)
    end
  end
end
local function on_ship() return SHIP.yes end
local function game_camera_for(kind)
  if SET.fp_foot == false and (kind == 'foot' or kind == 'air' or kind == 'pelican') then return true end
  -- on the ship the war table (223, then the map) always has the game camera; the ship's other terminals follow the
  -- setting like the ones in missions
  -- (0.5.27: after leaving a mission early the ship was not recognised and the war table opened in first person; the
  -- war table's state (223) is only ever seen on the ship, so it no longer needs the ship test)
  if kind == 'terminal' then return SET.cam_terminals or (ANIM.hold ~= nil and ANIM.hold.l9 == 223) end
  if kind == 'map' then return SET.cam_terminals or on_ship() end
  if kind == 'emplacement' then return SET.cam_emplacements end
  if kind == 'mech' then return SET.cam_mech end
  if kind == 'frv_driver' then return SET.frv_camera ~= 1 end
  if kind == 'gator' then return SET.gator_camera == 2 or SET.gator_camera == 3 end
  if kind == 'gator_gun' then return SET.gator_camera == 2 or SET.gator_camera == 4 end
  if kind == 'frv_gunner' then return SET.frv_camera == 2 or SET.frv_camera == 4 end
  if kind == 'frv_passenger' or kind == 'frv_moving' then return SET.frv_camera == 2 end
  if kind == 'tank_moving' then return SET.tank_camera == 2 end
  if kind == 'tank' then
    local tc, seat = SET.tank_camera, tank_seat(VIEW and VIEW.far)
    return tc == 2 or (tc == 3 and seat == 'drv') or (tc == 4 and (seat == 'drv' or seat == 'gun'))
  end
  -- (0.5.28, the tester: first person in a hellpod - getting in on the ship, sliding down, climbing out after the
  -- landing - but not while it falls from orbit: the game camera while the pod moves faster than 15 m/s, and 1 s after)
  -- (0.5.29: on the ship the pod sits still while you pick the drop zone and loadout - 0.5.28 put first person over
  -- that screen. On the ship: first person for 3 s after getting in and while the pod moves down the tube; a mission
  -- landing comes 0.5 s after the fall instead of 1 s)
  if kind == 'hellpod' then
    if not SET.fp_hellpod or CLOCK.t - (ANIM.fast_t or -10) < 0.5 then return true end
    -- (0.5.30, the tester's intro clip: on the ship the pod state only comes once you are inside, and from there on the
    -- game shows the drop zone screen, the bridge and the launch from outside - no slide to see. Game camera on the ship.)
    if SHIP.yes then return true end
    return false
  end
  return kind == 'other'
end
local function in_vehicle(kind)
  return kind == 'mech' or kind == 'frv_driver' or kind == 'frv_passenger' or kind == 'frv_gunner' or kind == 'tank'
    or kind == 'emplacement' or kind == 'gator' or kind == 'gator_gun'
end

-- controllers: the engine's pads (Pad1..Pad8); the first active one is yours. Button names differ between pad
-- kinds, so each button is looked up under every name it is known by.
local PAD = { ids = {}, was = false, hold_since = 0, fired = 0, tap_t = -1, tap_was = false, armed = false, logged = {}, nav = {} }
local PAD_NAMES = {
  view = { 'back', 'select', 'view', 'share', 'touch', 'touchpad', 'create' },
  up = { 'd_up', 'dpad_up', 'up', 'd-pad up' }, down = { 'd_down', 'dpad_down', 'down', 'd-pad down' },
  left = { 'd_left', 'dpad_left', 'left', 'd-pad left' }, right = { 'd_right', 'dpad_right', 'right', 'd-pad right' },
  l3 = { 'left_thumb', 'l3', 'left_stick', 'ls' }, r3 = { 'right_thumb', 'r3', 'right_stick', 'rs' },
  lt = { 'left_trigger', 'l2', 'lt' }, rt = { 'right_trigger', 'r2', 'rt' },
  interact_a = { 'a', 'cross', 'face_down' }, interact_x = { 'x', 'square', 'face_left' },
  lb = { 'left_shoulder', 'l1', 'lb' }, rb = { 'right_shoulder', 'r1', 'rb' },
}
-- the D-pad double taps only count while the left trigger is held (some stratagems have a double tap in them)
local PAD_COMBOS = { false, { 'l3', 'r3' }, { tap = 'up', lt = true }, { tap = 'down', lt = true }, { tap = 'left', lt = true },
  { tap = 'right', lt = true } }
function PAD.device()
  for i = 1, 8 do
    local P = S['Pad' .. i]
    if type(P) == 'table' and try(P.active) == true then return P, i end
  end
end
function PAD.id(P, n, key)
  local k = n .. key
  local id = PAD.ids[k]
  if id == nil then
    id = false
    for _, name in ipairs(PAD_NAMES[key]) do
      local v = try(P.button_index, name)
      if type(v) == 'number' and v >= 0 then id = v break end
    end
    PAD.ids[k] = id
    if not id then log_once('pad_' .. k, 'controller %d: no button for %s (tried %s)', n, key, table.concat(PAD_NAMES[key], ', ')) end
  end
  return id or nil
end
function PAD.down(P, n, key)
  local id = PAD.id(P, n, key)
  if not id then return false end
  local v = try(P.button, id)
  return v == true or (type(v) == 'number' and v > 0.5)
end
-- a stick's position (x right, y up), -1..1
local STICK_NAMES = { ls = { 'left', 'left_stick', 'ls', 'left_thumb' }, rs = { 'right', 'right_stick', 'rs', 'right_thumb' } }
function PAD.stick(P, n, key)
  local k = n .. 'axis_' .. key
  local id = PAD.ids[k]
  if id == nil then
    id = false
    for _, name in ipairs(STICK_NAMES[key]) do
      local v = try(P.axis_index, name)
      if type(v) == 'number' and v >= 0 then id = v break end
    end
    PAD.ids[k] = id
    if not id then log_once('stick_' .. k, 'controller %d: no %s stick axis found', n, key) end
  end
  if not id then return nil end
  local x, y = xyz(try(P.axis, id))
  return x, y
end
-- the controller's button names, once, into the diagnostic log (to fix a combo that does not react)
function PAD.log_names(P, n)
  if PAD.logged[n] then return end
  PAD.logged[n] = true
  local count = try(P.num_buttons)
  local names = {}
  if type(count) == 'number' then
    for i = 0, min(count - 1, 63) do
      local nm = try(P.button_name, i)
      if type(nm) == 'string' then names[#names + 1] = i .. '=' .. nm end
    end
  end
  log('controller %d buttons: %s', n, #names > 0 and table.concat(names, ' ') or '(none listed)')
  local axes = {}
  local na = try(P.num_axes)
  if type(na) == 'number' then
    for i = 0, min(na - 1, 15) do
      local nm = try(P.axis_name, i)
      if type(nm) == 'string' then axes[#axes + 1] = i .. '=' .. nm end
    end
  end
  log('controller %d axes: %s', n, #axes > 0 and table.concat(axes, ' ') or '(none listed)')
end
-- 'toggle' (tapped), 'panel' (held 1 s; Chef: 'reset'), 'reset' (held 2 s) or nil
function PAD.poll()
  local combo = PAD_COMBOS[SET.pad_combo]
  local P, n = PAD.device()
  if P and SET.diagnostics then PAD.log_names(P, n) end
  if not combo then return nil end
  if not P then PAD.was, PAD.armed = false, false return nil end
  -- "active": both sticks clicked in, or the second press of a double tap still held
  local active
  if combo.tap then
    local lt = not combo.lt or PAD.down(P, n, 'lt')
    local d = PAD.down(P, n, combo.tap)
    if not lt then PAD.tap_t, PAD.armed = -1, false end   -- letting go of LT cancels a tap in progress
    d = d and lt
    if d and not PAD.tap_was then
      if CLOCK.t - PAD.tap_t < 0.35 then PAD.armed, PAD.tap_t = true, -1 else PAD.tap_t = CLOCK.t end
    end
    if not d then PAD.armed = false end
    PAD.tap_was = d
    active = d and PAD.armed
  else
    active = PAD.down(P, n, combo[1]) and PAD.down(P, n, combo[2])
  end
  local ev
  if active and not PAD.was then PAD.hold_since, PAD.fired = CLOCK.t, 0 end
  local held = active and CLOCK.t - PAD.hold_since or 0
  if active and PAD.fired < 1 and held >= 1 then PAD.fired, ev = 1, CHEF and 'reset' or 'panel' end
  if active and not CHEF and PAD.fired < 2 and held >= 2 then PAD.fired, ev = 2, 'reset' end
  if not active and PAD.was and PAD.fired == 0 then ev = 'toggle' end
  PAD.was = active
  return ev
end

-- aiming: right mouse button, or a controller's left trigger
local AIMIN = { ids = nil }
local function aiming_now()
  if AIMIN.ids == nil then
    AIMIN.ids = {}
    local Mo = S.Mouse
    if Mo then
      for _, name in ipairs({ 'right', 'right button', 'mouse_right' }) do
        local id = try(Mo.button_index, name) or try(Mo.button_id, name)
        if type(id) == 'number' and id >= 0 then AIMIN.ids[1] = id break end
      end
    end
  end
  for _, id in ipairs(AIMIN.ids) do
    local v = try(S.Mouse.button, id)
    if v == true or (type(v) == 'number' and v > 0.5) then return true end
  end
  local P, n = PAD.device()
  if P and PAD.down(P, n, 'lt') then return true end
  -- (1.0.2, the tester's toggle-aim log: the game's own aiming shows in animation layer 4 - standing 67 -> 59,
  -- crouched 8 -> 0, prone 18 -> 53 - also after the button is let go. 0 only counts crouched (layer 22 = 2 or 3).)
  if not ANIM.failed then
    local l4, l22 = ANIM.l[4], ANIM.l[22]
    if l4 == 59 or l4 == 53 or (l4 == 0 and (l22 == 2 or l22 == 3)) then return true end
  end
  return false
end

-- ------------------------------------------------------------------------------------------------- hiding
-- Head: the head bone is scaled down to almost nothing (helmet and hair follow it). Bones under the head that sit
-- away from it are scaled back up and moved back, so whatever hangs off the head (lights, attachments) stays put.
-- Meshes (neck, undergarment, body parts): hidden by name on your Helldiver and on the armour pieces attached to it
-- (units with their own skeleton whose head bone sits on yours).
local function variants(stems, prefixes, suffixes)
  local out, seen = {}, {}
  for _, s in ipairs(stems) do
    for _, p in ipairs(prefixes) do
      for _, x in ipairs(suffixes) do
        local n = p .. s .. x
        if not seen[n] then seen[n] = true; out[#out + 1] = n end
      end
    end
  end
  return out
end
local LODS = { '', '_LOD0', '_LOD1', '_LOD2', '_LOD3' }
local MESH_SETS = {
  neck = variants({ 'neck', 'neck_body', 'neck_armor', 'light_neck', 'neck_01', 'neck_02', 'collar', 'torso_undergarment',
                    'torso_undergarment_male', 'torso_undergarment_female', 'undergarment', 'undersuit_neck' },
                  { 'g_', '', 'c_' }, LODS),
}

HIDE = {
  head = nil,            -- { unit, node, orig = {x,y,z}, keep = { {i, scale, base, written} } }
  meshes = {},           -- key "set|unitgen|name" -> { unit, name, set, base, applied }
  probed = {},           -- unit -> { [set] = true }
  attach = {},           -- armour units on your Helldiver: { unit, node }
  attach_scan = nil, attach_next = 0,
  gear = nil,            -- experimental gear hiding state (below)
}
function HIDE.forget()
  if TORSO then TORSO.forget() end
  HIDE.cape_u, HIDE.cape_look = nil, 0
  HIDE.head, HIDE.meshes, HIDE.probed, HIDE.attach, HIDE.attach_scan, HIDE.attach_next = nil, {}, {}, {}, nil, 0
  HIDE.gear, HIDE.helmet_u, HIDE.mesh_check = nil, nil, nil
end
function HIDE.new_avatar()
  HIDE.restore_all(true)
  if TORSO then TORSO.forget() end
  HIDE.meshes, HIDE.probed, HIDE.attach, HIDE.attach_scan, HIDE.attach_next = {}, {}, {}, nil, 0
  HIDE.gear, HIDE.mesh_check = nil, nil
end
-- head
function HIDE.helmet_restore()
  local u = HIDE.helmet_u
  HIDE.helmet_u = nil
  if u and try(SUnit.alive, u) == true then pcall(SUnit.set_unit_visibility, u, true) end
end
-- (1.1.1, Hide Own Head: How = Hide the helmet) the armour piece on your head - the small one whose box sits at your
-- head (the tester's log: 1db6efec6ba13c6b, 0.16 x 0.18 x 0.20 at 1.72 m) - made invisible; nothing shrunk
function HIDE.helmet_apply(me, node)
  if HIDE.helmet_u and try(SUnit.alive, HIDE.helmet_u) == true then return end
  HIDE.helmet_u = nil
  HIDE.scan_attachments(me, node)
  local hx, hy, hz = xyz(try(SUnit.world_position, me, node))
  if not hx then return end
  for _, a in ipairs(HIDE.attach) do
    if try(SUnit.alive, a.unit) == true and not same(a.unit, HIDE.cape_u) then
      local pose, ext = try(SUnit.box, a.unit)
      local cx, cy, cz = xyz(pose and try(Mat.translation, pose))
      local ex, ey, ez = xyz(ext)
      if cx and ex and dist(cx, cy, cz, hx, hy, hz) < 0.3 and max(ex, ey, ez) < 0.45 then
        if pcall(SUnit.set_unit_visibility, a.unit, false) then
          HIDE.helmet_u = a.unit
          log('helmet hidden (%s, %.2f m from your head, size %.2f/%.2f/%.2f)', tostring(unit_kind(a.unit)), dist(cx, cy, cz, hx, hy, hz), ex, ey, ez)
          return
        end
      end
    end
  end
end
local HEAD_SCALE, KEEP_DISTANCE = 0.01, 0.15
function HIDE.head_restore()
  HIDE.helmet_restore()
  local s = HIDE.head
  HIDE.head = nil
  if not s or try(SUnit.alive, s.unit) ~= true then return end
  -- (1.1.1 fifth test: heads floating where you died. A head blown apart is shrunk to nothing by the game itself
  -- (the log: head scale 0.00); putting our shrink back to full size brought it back, floating. Only a head still at
  -- our own shrink is put back.)
  local cx = xyz(try(SUnit.local_scale, s.unit, s.node))
  if cx and cx < s.orig[1] * HEAD_SCALE * 0.5 then
    if SET.diagnostics then log('head left as the game made it (scale %.3f - blown off?)', cx) end
  else
    pcall(SUnit.set_local_scale, s.unit, s.node, Vec(s.orig[1], s.orig[2], s.orig[3]))
  end
  for _, c in ipairs(s.keep) do
    pcall(SUnit.set_local_scale, s.unit, c.i, Vec(c.scale[1], c.scale[2], c.scale[3]))
    if c.base then pcall(SUnit.set_local_position, s.unit, c.i, Vec(c.base[1], c.base[2], c.base[3])) end
  end
  pcall(SWorld.update_unit, W.world, s.unit)
end
function HIDE.head_apply(me, node)
  if not HIDE.head or not same(HIDE.head.unit, me) then
    HIDE.head_restore()
    local ox, oy, oz = xyz(try(SUnit.local_scale, me, node))
    local s = { unit = me, node = node, orig = { ox or 1, oy or 1, oz or 1 }, keep = {} }
    local hx, hy, hz = xyz(try(SUnit.world_position, me, node))
    local count = try(SUnit.num_scene_graph_items, me) or 0
    if hx and type(count) == 'number' then
      for i = 1, min(count, 512) do
        if i ~= node and try(SUnit.scene_graph_parent, me, i) == node then
          local px, py, pz = xyz(try(SUnit.world_position, me, i))
          if px and dist(px, py, pz, hx, hy, hz) > KEEP_DISTANCE then
            local sx, sy, sz = xyz(try(SUnit.local_scale, me, i))
            local bx, by, bz = xyz(try(SUnit.local_position, me, i))
            s.keep[#s.keep + 1] = { i = i, scale = { sx or 1, sy or 1, sz or 1 }, base = bx and { bx, by, bz } or nil }
          end
        end
      end
    end
    HIDE.head = s
    if SET.diagnostics then log('head hidden (%d bones under the head kept in place)', #s.keep) end
  end
  local s, k = HIDE.head, HEAD_SCALE
  pcall(SUnit.set_local_scale, me, s.node, Vec(s.orig[1] * k, s.orig[2] * k, s.orig[3] * k))
  local inv = 1 / k
  for _, c in ipairs(s.keep) do
    pcall(SUnit.set_local_scale, me, c.i, Vec(c.scale[1] * inv, c.scale[2] * inv, c.scale[3] * inv))
    if c.base then
      -- the animation may have moved the bone since our last write: that is its new place
      local x, y, z = xyz(try(SUnit.local_position, me, c.i))
      if x and not (c.written and abs(x - c.written[1]) < 1e-5 and abs(y - c.written[2]) < 1e-5 and abs(z - c.written[3]) < 1e-5) then
        c.base = { x, y, z }
      end
      c.written = { c.base[1] * inv, c.base[2] * inv, c.base[3] * inv }
      pcall(SUnit.set_local_position, me, c.i, Vec(c.written[1], c.written[2], c.written[3]))
    end
  end
end
-- (1.0.4: a Hide Body option was tried - hips shrunk, arms and neck scaled back up - and taken out again: the game's
-- animation puts the bones' positions back before the frame is drawn, so the head and arms ended up at the hips.)
-- armour pieces on your Helldiver: a slow scan of the world for units with a head bone on top of yours
function HIDE.scan_attachments(me, mnode)
  if CLOCK.t < HIDE.attach_next then return end
  local s = HIDE.attach_scan
  if not s then
    local units = try(SWorld.units, W.world)
    if type(units) ~= 'table' then HIDE.attach_next = CLOCK.t + 2 return end
    s = { units = units, i = 0 }
    HIDE.attach_scan = s
  end
  local hx, hy, hz = xyz(try(SUnit.world_position, me, mnode))
  if not hx then return end
  local last = min(#s.units, s.i + 250)
  for i = s.i + 1, last do
    local u = s.units[i]
    if not same(u, me) and try(SUnit.alive, u) == true and not is_bad(u) then
      local n = head_of(u)
      if n then
        local x, y, z = xyz(try(SUnit.world_position, u, n))
        if x and dist(x, y, z, hx, hy, hz) < 0.05 then
          local known = false
          for _, a in ipairs(HIDE.attach) do if same(a.unit, u) then known = true break end end
          if not known and #HIDE.attach < 24 then
            HIDE.attach[#HIDE.attach + 1] = { unit = u, node = n }
            if SET.diagnostics then log('armour piece found on your Helldiver (%s)', tostring(unit_kind(u))) end
          end
        end
      end
    end
  end
  s.i = last
  if last >= #s.units then HIDE.attach_scan = nil; HIDE.attach_next = CLOCK.t + 3 end
end
-- probe a unit for the names of one mesh set (a few names a frame), remember what it has
function HIDE.probe(u, set)
  local p = HIDE.probed[u]
  if not p then p = {}; HIDE.probed[u] = p end
  local st = p[set]
  if st == true then return true end
  if not st then st = { i = 0 }; p[set] = st end
  local names = MESH_SETS[set]
  local last = min(#names, st.i + 24)
  for i = st.i + 1, last do
    local name = names[i]
    if try(SUnit.has_mesh, u, name) == true then
      local key = set .. '|' .. tostring(u) .. '|' .. name
      if not HIDE.meshes[key] then
        local m = try(SUnit.mesh, u, name)
        local vis = m and try(S.Mesh.visibility, m)
        HIDE.meshes[key] = { unit = u, name = name, set = set, base = vis ~= false, applied = false }
        if SET.diagnostics then log('mesh found: %s on %s (%s set)', name, tostring(unit_kind(u)), set) end
      end
    end
  end
  st.i = last
  if last >= #names then p[set] = true return true end
  return false
end
function HIDE.mesh_set(m, hidden)
  if m.applied == hidden then return end
  if try(SUnit.alive, m.unit) ~= true then return end
  if hidden and not m.base then return end          -- it was not showing: leave it alone
  local ok = pcall(SUnit.set_mesh_visibility, m.unit, m.name, not hidden, 'default')
  if ok then m.applied = hidden end
end
-- (1.1.2, kacper12353 on Nexus: the neck showing after aiming down sights) the game switches some of these meshes
-- back on itself (its scope view hands the camera back). We only remembered that we had hidden them, so they stayed
-- showing. Now: everything is hidden again the moment a scope view ends (HIDE.recheck), and a few times a second the
-- meshes we hid are checked - one the game showed again is hidden again.
function HIDE.recheck()
  for _, m in pairs(HIDE.meshes) do if m.applied then m.applied = false end end
end
local MESH_CHECK = 0.25
function HIDE.meshes_apply(wanted)
  if CLOCK.t >= (HIDE.mesh_check or 0) then
    HIDE.mesh_check = CLOCK.t + MESH_CHECK
    for _, m in pairs(HIDE.meshes) do
      if m.applied and try(SUnit.alive, m.unit) == true then
        local mesh = try(SUnit.mesh, m.unit, m.name)
        if mesh and try(S.Mesh.visibility, mesh) == true then
          m.applied = false
          if SET.diagnostics and not m.reshown_said then
            m.reshown_said = true
            log('mesh shown again by the game: %s - hidden again', m.name)
          end
        end
      end
    end
  end
  for _, m in pairs(HIDE.meshes) do HIDE.mesh_set(m, wanted[m.set] == true) end
end
-- the cape: hidden in first AND third person (every frame your Helldiver is known), shadow included
function HIDE.cape_frame(me, node)
  if not SET.hide_cape then
    if HIDE.cape_on then HIDE.cape_off() end
    return
  end
  HIDE.cape_on = true
  HIDE.scan_attachments(me, node)
  HIDE.cape_unit(me)
end
function HIDE.cape_off()
  HIDE.cape_on = false
  if HIDE.cape_u and try(SUnit.alive, HIDE.cape_u) == true then pcall(SUnit.set_unit_visibility, HIDE.cape_u, true) end
  HIDE.cape_u, HIDE.cape_look = nil, 0
end
function HIDE.restore_all(all)
  HIDE.head_restore()
  if TORSO and next(TORSO.hidden) then TORSO.restore() end
  if all then HIDE.cape_off() end
  for _, m in pairs(HIDE.meshes) do HIDE.mesh_set(m, false) end
  if HIDE.gear then HIDE.gear_restore() end
end

-- experimental: backpack / stowed support weapon. Units that ride rigidly on your back (same place relative to
-- your body while you move), behind your spine. A long one is a weapon, a big compact one a backpack; small things
-- (pouches, grenades, stims) are left alone. Hidden by shrinking the unit's root to nothing and put back by giving
-- it its own scale again: switching a whole unit's visibility back on also shows meshes the game keeps hidden.
-- Shown again the moment it leaves your back (weapon taken in hand).
-- (shape, measured in game: an airburst launcher 0.94 x 0.27 x 0.15 and a stowed rifle 0.77 x 0.25 x 0.16 are long and
-- thin; the airburst backpack 0.53 x 0.28 x 0.27 is compact. 0.2.3 called anything over 0.42 long a weapon, so that
-- backpack hid with the support weapon setting and not with the backpack one.)
-- (0.5.55, the tester's clip: the break-action shotgun (027dec442cc26a90, box 0.05/0.32/0.12 - short) was taken for a
-- backpack and shrunk in your hands. A kind once seen as the weapon in your hands is a weapon from then on.)
local HELD_KINDS = {}
local GEAR = { radius = 1.1, rigid = 0.05, behind = -0.06, deep = -0.6, long = 0.42, thin = 2.0, pack = 0.18, tiny = 0.001,
               too_big = 1.2, moved = 0.35, moved_for = 0.2, gone = 0.6 }
-- the weapon in your hands: its long side points where you aim, or it is at one of your hands
local HAND_NAMES = { 'hand_r', 'hand_l', 'r_hand', 'l_hand', 'right_hand', 'left_hand', 'j_hand_r', 'j_hand_l',
                     'RightHand', 'LeftHand', 'hand_right', 'hand_left', 'wrist_r', 'wrist_l', 'r_wrist', 'l_wrist' }
local function gear_axis(u, axis)
  local q = try(SUnit.world_rotation, u, 1)
  if not q then return nil end
  local fn = Quat[axis == 1 and 'right' or (axis == 2 and 'forward' or 'up')]
  if type(fn) ~= 'function' then return nil end
  local x, y, z = xyz(try(fn, q))
  if not x then return nil end
  local nx, ny, nz, l = norm(x, y, z)
  if l < 0.5 then return nil end
  return nx, ny, nz
end
-- shrunk by something it is attached to (a guard dog docked on a backpack the mod hid): its scale in the world is
-- far smaller than its own
local function gear_shrunk(u)
  if not Mat.scale then return false end
  local wp = try(SUnit.world_pose, u, 1)
  local sx, sy, sz = nil, nil, nil
  if wp then sx, sy, sz = xyz(try(Mat.scale, wp)) end
  local lx = xyz(try(SUnit.local_scale, u, 1))
  return sx ~= nil and lx ~= nil and abs(lx) > 1e-6 and max(abs(sx), abs(sy), abs(sz)) / abs(lx) < 0.05
end
local SHIELD_KINDS = { ['967ed15e0bae363b'] = true }   -- the ballistic shield (seen in game)
local function gear_kind(ex, ey, ez)
  local a, b, c = ex, ey, ez                       -- sorted: a <= b <= c
  if a > b then a, b = b, a end
  if b > c then b, c = c, b end
  if a > b then a, b = b, a end
  if c > GEAR.too_big then return 'big' end
  if c > GEAR.long and c >= GEAR.thin * max(b, 0.01) then return 'weapon' end
  if c >= GEAR.pack then return 'pack' end
  return 'small'
end
local function gear_show(c)
  if not c.hidden then return end
  c.hidden = false
  if c.orig and try(SUnit.alive, c.unit) == true then
    pcall(SUnit.set_local_scale, c.unit, 1, Vec(c.orig[1], c.orig[2], c.orig[3]))
    pcall(SWorld.update_unit, W.world, c.unit)
  end
end
local function gear_hide(c)
  -- the ballistic shield is never hidden: shrunk on your back it may have crashed the game when the tank cannon fired
  -- (0.4.7; it blocks shots there), and switched off and on again (0.4.8) it showed a second shield inside it
  -- (switching a unit on shows every mesh in it, also the ones the game keeps hidden)
  if SHIELD_KINDS[unit_kind(c.unit) or ''] then return end
  if not c.orig then
    local x, y, z = xyz(try(SUnit.local_scale, c.unit, 1))
    if not x then return end
    c.orig = { x, y, z }
  end
  local k = GEAR.tiny
  if pcall(SUnit.set_local_scale, c.unit, 1, Vec(c.orig[1] * k, c.orig[2] * k, c.orig[3] * k)) then
    c.hidden = true
    pcall(SWorld.update_unit, W.world, c.unit)
  end
end
local function gear_dock(g, o, why)
  if DOG_NEVER[unit_kind(o.unit) or ''] then
    if not o.dock_said then o.dock_said = true; log('gear: %s - but %s is never a dog backpack', why, tostring(unit_kind(o.unit))) end
    return
  end
  o.dock = true
  gear_show(o)
  local k = unit_kind(o.unit)
  log('gear: %s: that backpack is never hidden (%s)', why, tostring(k))
  -- (0.5.0: each new backpack's dog was shrunk on its first flight. A real backpack - not a small part, which these
  -- checks also catch now and then - is remembered by kind: every backpack of that kind is left alone from the start.)
  local e = o.ext
  if e and min(e[1], e[2], e[3]) >= 0.15 then LEARNED.add('dog', k, 'a guard dog backpack') end
end
function HIDE.gear_restore()
  local g = HIDE.gear
  if not g then return end
  for _, c in pairs(g.cands) do gear_show(c) end
end
local function body_frame(me)
  local rx, ry, rz = root_xyz(me)
  if not rx then return nil end
  local q = try(SUnit.world_rotation, me, 1)
  local fx, fy = 0, 1
  if q then
    local x, y = xyz(try(Quat.forward, q))
    if x then
      local l = sqrt(x * x + y * y)
      if l > 0.2 then fx, fy = x / l, y / l end
    end
  end
  return rx, ry, rz, fx, fy
end
local function to_body(px, py, pz, rx, ry, rz, fx, fy)
  local dx, dy = px - rx, py - ry
  return dx * fy - dy * fx, dx * fx + dy * fy, pz - rz      -- right, forward, up
end
-- (0.4.1's name guesses found nothing.) The cape is one of the armour pieces riding on your skeleton. That whole unit is
-- switched off (its shadow goes with it).
-- (1.1.3, the tester in IE-57 Hell-Bent: in a mission its LEFT ARM piece was hidden instead of the cape, and after
-- switching the option off and on its right arm - that armour's arm pieces hang further behind you than the cape.
-- Every armour's cape is one of just two pieces: the medium cape 3c33cf10a26cbb3e or the shock-trooper cape
-- ea846ef460cc5ba0 (Transmog's armour catalogue: every armour's cape slot is one of these). Only those are taken now;
-- nothing else is ever hidden as a cape.)
local CAPE_KINDS = { ['3c33cf10a26cbb3e'] = true, ['ea846ef460cc5ba0'] = true }
function HIDE.cape_unit(me)
  -- (0.4.2: after changing capes at the armoury the old cape unit was gone, the new one never hidden, and asking a
  -- gone unit for its box crashed the game. Gone pieces are dropped first, and a gone cape is looked for again.)
  for i = #HIDE.attach, 1, -1 do
    if try(SUnit.alive, HIDE.attach[i].unit) ~= true then table.remove(HIDE.attach, i) end
  end
  if HIDE.cape_u and try(SUnit.alive, HIDE.cape_u) ~= true then HIDE.cape_u, HIDE.cape_look = nil, 0 end
  if HIDE.cape_u == nil and #HIDE.attach > 0 and CLOCK.t >= (HIDE.cape_look or 0) then
    HIDE.cape_look = CLOCK.t + 2
    local rx, ry, rz, bfx, bfy = body_frame(me)
    if not rx then return end
    local best, bb = nil, 0
    local parts = {}
    for _, a in ipairs(HIDE.attach) do
      local pose, ext = nil, nil
      if try(SUnit.alive, a.unit) == true then pose, ext = try(SUnit.box, a.unit) end
      local cx, cy, cz = nil, nil, nil
      if pose then cx, cy, cz = xyz(try(Mat.translation, pose)) end
      local ex, ey, ez = xyz(ext)
      if cx and ex then
        local side, fwd, up = to_body(cx, cy, cz, rx, ry, rz, bfx, bfy)
        parts[#parts + 1] = fmt('%s: %.2f behind, %.2f up, %.2f right, size %.2f/%.2f/%.2f', tostring(unit_kind(a.unit)), -fwd, up, side, ex, ey, ez)
        if CAPE_KINDS[unit_kind(a.unit) or ''] and (best == nil or -fwd > bb) then best, bb = a.unit, -fwd end
      end
    end
    if #parts > 0 then log('armour pieces: %s', table.concat(parts, '; ')) end
    if best then
      HIDE.cape_u = best
      log('cape: %s found on you (%.2f m behind): hidden', tostring(unit_kind(best)), bb)
    elseif #parts > 0 and not HIDE.cape_none_said then
      HIDE.cape_none_said = true
      log('cape: none of your armour pieces is a cape - nothing hidden')
    end
  end
  if HIDE.cape_u and try(SUnit.alive, HIDE.cape_u) == true then
    pcall(SUnit.set_unit_visibility, HIDE.cape_u, false)
  end
end
-- your chest: where it is and which way its bone points (gear on your back moves with it, not with your feet)
local CHEST_NAMES = { 'chest', 'spine2', 'spine1', 'spine' }
local function chest_frame(me)
  local g = HIDE.gear
  if g.chest == nil then
    g.chest = false
    for _, name in ipairs(CHEST_NAMES) do
      if try(SUnit.has_node, me, name) == true then
        local i = try(SUnit.node, me, name)
        if type(i) == 'number' and i >= 1 then g.chest = i; g.chest_name = name break end
      end
    end
    if SET.diagnostics then log('gear: measured against %s', g.chest and g.chest_name or 'your feet (no chest bone found)') end
  end
  local i = g.chest or 1
  local px, py, pz = xyz(try(SUnit.world_position, me, i))
  local q = try(SUnit.world_rotation, me, i)
  if not px or not q then return nil end
  local fx, fy, fz = xyz(try(Quat.forward, q))
  local rx, ry, rz = xyz(try(Quat.right, q))
  local ux, uy, uz = xyz(try(Quat.up, q))
  if not fx or not rx or not ux then return nil end
  return { px, py, pz, fx, fy, fz, rx, ry, rz, ux, uy, uz }
end
local function in_frame(f, x, y, z)
  local dx, dy, dz = x - f[1], y - f[2], z - f[3]
  return dx * f[7] + dy * f[8] + dz * f[9], dx * f[4] + dy * f[5] + dz * f[6], dx * f[10] + dy * f[11] + dz * f[12]
end
function HIDE.gear_update(me, want_pack, want_weapon, show, seated)
  local g = HIDE.gear
  if not g then g = { cands = {}, scan = nil, next = 0 }; HIDE.gear = g end
  local rx, ry, rz, bfx, bfy = body_frame(me)
  local f = chest_frame(me)
  if not rx or not f then return end
  -- last frame's chest too: gear on you can be placed a frame before or after your chest, which looks like it
  -- moving when you turn fast; the smallest of the three measurements is the real one
  local pf = g.prev_f or f
  g.prev_f = f
  -- your hand bones (looked up once)
  if g.hands == nil then
    g.hands = {}
    for _, name in ipairs(HAND_NAMES) do
      if #g.hands < 2 and try(SUnit.has_node, me, name) == true then
        local i = try(SUnit.node, me, name)
        if type(i) == 'number' and i >= 1 then g.hands[#g.hands + 1] = i end
      end
    end
    if SET.diagnostics then log('gear: %d hand bones found', #g.hands) end
  end
  local hand_pos = {}
  for _, i in ipairs(g.hands) do
    local x, y, z = xyz(try(SUnit.world_position, me, i))
    if x then hand_pos[#hand_pos + 1] = { x, y, z } end
  end
  local afx, afy, afz = 0, 0, 0
  if VIEW.game then afx, afy, afz = VIEW.game[4], VIEW.game[5], VIEW.game[6] end
  -- in a seat (mech, FRV, tank, emplacement) the units around you are the vehicle's: none of them is looked at, and
  -- only what was already hidden on foot (and guard-dog docks) is kept
  -- (0.4.6: the game crashed seconds after getting into a mech while the mod was measuring 16 of its parts)
  if seated then
    for u, c in pairs(g.cands) do
      -- (0.5.29: in a passenger seat your own weapons stay followed - getting into the tank the weapon left your
      -- hands for a moment and was dropped, so no reticle and no aim readings in the tank's passenger seats)
      if not c.hidden and not c.dock and not same(u, g.held_u) and not (seated == 'pas' and c.kind == 'weapon') then g.cands[u] = nil end
    end
    g.scan = nil
  end
  -- find units near your chest (slowly)
  if not seated and CLOCK.t >= g.next then
    local s = g.scan
    if not s then
      local units = try(SWorld.units, W.world)
      if type(units) ~= 'table' then g.next = CLOCK.t + 2 return end
      s = { units = units, i = 0 }
      g.scan = s
    end
    local last = min(#s.units, s.i + 150)
    for i = s.i + 1, last do
      local u = s.units[i]
      if not same(u, me) and not g.cands[u] and try(SUnit.alive, u) == true and not is_bad(u)
         and not is_helldiver(u) and not head_of(u) and num_cams(u) == 0 then
        local x, y, z = xyz(try(SUnit.world_position, u, 1))
        -- (0.4.6-0.4.7 measured 16 units sitting exactly at your feet whenever your chest came near them - seated in
        -- a mech or tank, crouched with the shield: parts of you, never gear, which rides on your chest and back)
        if x and dist(x, y, z, f[1], f[2], f[3]) < GEAR.radius and dist(x, y, z, rx, ry, rz) > 0.1 then
          local a, b, c = in_frame(f, x, y, z)
          g.cands[u] = { unit = u, a = a, b = b, c = c, x0 = f[1], y0 = f[2], f0 = { f[4], f[5], f[6] }, rigid = false, hidden = false }
        end
      end
    end
    s.i = last
    if last >= #s.units then g.scan = nil; g.next = CLOCK.t + 2 end
  end
  -- the candidates: rigid on your chest once you have moved or turned, behind you, and big enough
  local held_best = nil
  local hx_h, hy_h = nil, nil
  local hz_h = nil
  if ME.head then hx_h, hy_h, hz_h = xyz(try(SUnit.world_position, me, ME.head)) end
  g.held_why = 'not by your hands'
  for u, c in pairs(g.cands) do
    if try(SUnit.alive, u) ~= true then
      g.cands[u] = nil
    else
      local x, y, z = xyz(try(SUnit.world_position, u, 1))
      if not x then
        g.cands[u] = nil
      else
        local a, b, cc = in_frame(f, x, y, z)
        local drift = dist(a, b, cc, c.a, c.b, c.c)
        local a2, b2, c2 = in_frame(pf, x, y, z)
        drift = min(drift, dist(a2, b2, c2, c.a, c.b, c.c))
        if c.px then
          local a3, b3, c3 = in_frame(f, c.px, c.py, c.pz)
          drift = min(drift, dist(a3, b3, c3, c.a, c.b, c.c))
        end
        if drift > GEAR.rigid then c.off_since = c.off_since or CLOCK.t else c.off_since = nil end
        -- which of your chest's axes points the way your body faces (learned while standing, so lying down or
        -- turning at a valve does not change it)
        if not c.fwd_axis and c.rigid then
          local bk, bs, bd = nil, 1, 0.6
          for k = 0, 2 do
            local d = f[4 + k * 3] * bfx + f[5 + k * 3] * bfy
            if abs(d) > bd then bk, bs, bd = k, d < 0 and -1 or 1, abs(d) end
          end
          if bk then c.fwd_axis, c.fwd_sign = bk, bs end
        end
        local front = false
        c.ahead = nil
        if c.fwd_axis then
          -- (0.2.8: a scope on a rifle taken from your back stayed hidden. Anything hidden that is now in front of
          -- your chest is in your hands: it shows at once.)
          local k = c.fwd_axis
          local ahead = ((x - f[1]) * f[4 + k * 3] + (y - f[2]) * f[5 + k * 3] + (z - f[3]) * f[6 + k * 3]) * c.fwd_sign
          front = c.hidden and ahead > 0.1
          c.ahead = ahead
        end
        local moved
        if c.rigid and (c.kind == 'pack' or c.kind == 'weapon' or c.hidden) then
          -- known gear on your back stays hidden through fast turns: only taking it off your back (a weapon into
          -- your hands, a pack dropped) is a move - far at once, or clearly off its place for a moment
          if drift > GEAR.moved then c.far_since = c.far_since or CLOCK.t else c.far_since = nil end
          -- (a backpack only leaves you when dropped: it needs a bigger or longer move than a weapon, which keeps it
          -- hidden through fast 180-degree turns)
          local pk = c.kind == 'pack'
          moved = drift > (pk and 0.8 or GEAR.gone) or (c.far_since and CLOCK.t - c.far_since >= (pk and 0.3 or GEAR.moved_for))
        else
          -- a short wobble while you turn fast is not "moved": only a big move, or one that lasts 0.45 s
          moved = drift > 0.25 or (c.off_since and CLOCK.t - c.off_since > 0.45)
        end
        -- (0.3.0: the rifle in your hands could be taken for gear and hidden when you looked down and to the left;
        -- the weapon in your hands now always shows: at one of your hands, or its long side along your aim)
        local in_hands = false
        if c.kind == 'weapon' or c.kind == 'small' or c.hidden then
          for _, hp in ipairs(hand_pos) do
            if dist(x, y, z, hp[1], hp[2], hp[3]) < 0.3 then in_hands = true break end
          end
          -- (along your aim only counts in front of your chest: diving or lying down, a stowed weapon can point the
          -- way you look)
          if not in_hands and c.kind == 'weapon' and c.long and (c.ahead or 0) > 0 then
            local lx, ly, lz = gear_axis(u, c.long)
            if lx and abs(lx * afx + ly * afy + lz * afz) > 0.85 then in_hands = true end
          end
        end
        -- (0.3.3 showed hidden gear on a single frame of "in your hands" or "in front": a hand passing the support
        -- weapon when climbing, a fast turn. It has to last 0.2 s now.)
        if in_hands then c.hands_since = c.hands_since or CLOCK.t else c.hands_since = nil end
        if front then c.front_since = c.front_since or CLOCK.t else c.front_since = nil end
        local held = c.hands_since and CLOCK.t - c.hands_since >= 0.2
        if held or (in_hands and not c.hidden) then c.held_until = CLOCK.t + 0.5; c.held_at = CLOCK.t end
        if g.held_t and same(u, g.held_u) and CLOCK.t - g.held_t < 0.3 then c.held_at = CLOCK.t end
        if (c.front_since and CLOCK.t - c.front_since >= 0.2) or (held and c.hidden) then moved = true end
        -- a guard dog flying off its backpack while shrunk: it is attached to the pack the mod hid. That pack (the one
        -- whose place on your back was next to the dog's) is a dock, never hidden again.
        if moved and dist(x, y, z, f[1], f[2], f[3]) > GEAR.radius then
          g.flyers = g.flyers or {}
          g.flyers[u] = true
          if gear_shrunk(u) then
            for _, o in pairs(g.cands) do
              local hm = c.last_home or { c.a, c.b, c.c }
              local oh = o.last_home or { o.a, o.b, o.c }
              if o ~= c and o.kind == 'pack' and o.hidden and not o.dock and dist(oh[1], oh[2], oh[3], hm[1], hm[2], hm[3]) < 0.7 then
                gear_dock(g, o, 'a guard dog flew off your hidden backpack')
              end
            end
          end
        end
        if moved then
          -- it moved on its own (in your hands, dropped, someone else's): show it, start over from here
          gear_show(c)
          if c.rigid then c.last_home = { c.a, c.b, c.c } end
          c.a, c.b, c.c, c.x0, c.y0, c.f0, c.rigid, c.off_since, c.far_since = a, b, cc, f[1], f[2], { f[4], f[5], f[6] }, false, nil, nil
          -- known gear goes back to rigid as soon as it sits still on you again (a weapon put away)
          c.recheck = c.kind ~= nil and c.kind ~= 'small'
          if dist(x, y, z, f[1], f[2], f[3]) > GEAR.radius * 1.5 then g.cands[u] = nil end
        elseif c.recheck and not c.rigid and drift < GEAR.rigid then
          c.settle = c.settle or CLOCK.t
          if CLOCK.t - c.settle > 0.5 then c.rigid, c.recheck, c.settle = true, false, nil end
        elseif not c.rigid and (dist(f[1], f[2], 0, c.x0, c.y0, 0) > 0.75
               or c.f0[1] * f[4] + c.f0[2] * f[5] + c.f0[3] * f[6] < 0.75) then
          c.rigid = true
          if c.kind == nil then
            local _, ext = try(SUnit.box, u)
            local ex, ey, ez = xyz(ext)
            c.kind = ex and gear_kind(ex, ey, ez) or 'small'
            if c.kind == 'pack' and HELD_KINDS[unit_kind(u) or ''] then c.kind = 'weapon' end
            if ex then c.long = (ey >= ex and ey >= ez) and 2 or (ex >= ez and 1 or 3) end
            if SET.diagnostics then
              local _, back = to_body(x, y, z, rx, ry, rz, bfx, bfy)
              log('gear on you: %s (%s, %.2f m behind, size %s)', c.kind, tostring(unit_kind(u)), -back,
                ex and fmt('%.2f/%.2f/%.2f', ex, ey, ez) or '?')
            end
          end
        end
        local want = false
        local wanted_kind = (c.kind == 'pack' and want_pack) or (c.kind == 'weapon' and want_weapon)
        if show and c.rigid and c.hidden and (wanted_kind or (c.kind == 'small' and want_pack)) then
          -- (0.2.5 asked again every frame whether it was behind you, measured from your feet: lying down, diving,
          -- turning at a valve or a terminal it was not, and it showed. Once hidden it stays hidden while it rides on
          -- your back; only taking it off your back shows it.)
          want = true
        elseif seated then
          want = false
        elseif show and c.rigid and wanted_kind then
          local _, back = to_body(x, y, z, rx, ry, rz, bfx, bfy)
          want = back < GEAR.behind and back > GEAR.deep
          -- (0.5.43, the tester: the Apex on your back only hid after a full turn - its own point (the grip) sits a
          -- few cm in FRONT of your middle (log: "-0.10 m behind"). A weapon not in your hands for 3 s goes by
          -- whichever is further back, its own point or its box centre, and its own point may be up to 15 cm ahead.)
          if c.kind == 'weapon' and not (c.held_at and CLOCK.t - c.held_at < 3) then
            local okb, bp = pcall(SUnit.box, u)
            local bb = back
            if okb and bp then
              local bx_, by_, bz_ = xyz(Mat.translation(bp))
              if bx_ then local _, bback = to_body(bx_, by_, bz_, rx, ry, rz, bfx, bfy); bb = min(back, bback) end
            end
            want = (bb < GEAR.behind or back < 0.15) and bb > GEAR.deep
          end
          -- (0.5.41, the tester: the speargun sometimes vanished while reloading - the hands leave it to load the
          -- spear, it sits still against you, and its own position (the grip) was just behind your middle. A weapon
          -- whose box centre is not behind you is in front of you - in your hands - and is never hidden.)
          -- (0.5.42, the tester: the Apex on your back showed crouching and spinning - its box centre (a 1.9 m gun)
          -- comes forward of your middle when you crouch. The box test is only for a weapon that was in your hands
          -- in the last 3 s - the reload case; one stowed for longer goes by its own position as before.)
          if want and c.kind == 'weapon' and c.held_at and CLOCK.t - c.held_at < 3 then
            local okb, bp = pcall(SUnit.box, u)
            local bx_, by_, bz_ = nil, nil, nil
            if okb and bp then bx_, by_, bz_ = xyz(Mat.translation(bp)) end
            if bx_ then
              local _, bback = to_body(bx_, by_, bz_, rx, ry, rz, bfx, bfy)
              if bback >= GEAR.behind then want = false end
            end
          end
        elseif show and c.rigid and c.kind == 'small' and want_pack then
          -- small parts riding on a hidden backpack (rockets on a launcher pack) go with it
          local _, back = to_body(x, y, z, rx, ry, rz, bfx, bfy)
          if back < GEAR.behind then
            for _, o in pairs(g.cands) do
              if o.hidden and o.kind == 'pack' and o.px and dist(x, y, z, o.px, o.py, o.pz) < 0.5 then want = true break end
            end
          end
        end
        if c.held_until and CLOCK.t < c.held_until then want = false end
        -- (0.5.58, the tester's clip 21:11:31-21:12:01: the break-action shotgun still vanished for moments while running
        -- - the glove stayed, so Hide Gear had shrunk it. The log kept it as the weapon in your hands all along: the gun
        -- the reticle code holds as yours (g.held_u, until it is lost) is never hidden, whatever its position says.)
        if g.held_u and same(u, g.held_u) then want = false end
        -- a guard dog docked on its backpack is attached to it: shrinking the pack shrank the dog (and its attacks)
        -- for its next flight. Anything near you that is shrunk but was not hidden by the mod sits on something the
        -- mod hid: the nearest hidden pack is a dock and is never hidden again.
        -- (0.3.8 also took the airburst launcher's rockets, fixed on their pack, for a dog: only something that has
        -- flown off you before, or moved against your backpack, counts)
        if c.kind ~= 'pack' and not c.flyer then
          local np, nd = nil, 1.2
          for _, o in pairs(g.cands) do
            if o.kind == 'pack' and o.px then
              local dd = dist(x, y, z, o.px, o.py, o.pz)
              if dd < nd then np, nd = o, dd end
            end
          end
          if np then
            if not same(c.pack_ref, np.unit) then c.pack_ref, c.off_lo, c.off_hi = np.unit, nd, nd end
            c.off_lo, c.off_hi = min(c.off_lo, nd), max(c.off_hi, nd)
            if c.off_hi - c.off_lo > 0.4 then c.flyer = true end
          end
        end
        if c.kind ~= 'pack' and not c.dock and (c.flyer or (g.flyers and g.flyers[u])) and CLOCK.t >= (c.wscale_at or 0) and Mat.scale then
          c.wscale_at = CLOCK.t + 0.5
          local wp = try(SUnit.world_pose, u, 1)
          local sx2, sy2, sz2 = nil, nil, nil
          if wp then sx2, sy2, sz2 = xyz(try(Mat.scale, wp)) end
          local lx2 = xyz(try(SUnit.local_scale, u, 1))
          -- (its scale in the world against its own: far smaller means a parent was shrunk)
          -- (not things on your helmet: the hidden head shrinks those)
          g.headn = g.headn or head_of(me) or false
          local hx4, hy4, hz4 = nil, nil, nil
          if g.headn then hx4, hy4, hz4 = xyz(try(SUnit.world_position, me, g.headn)) end
          local off_head = not hx4 or dist(x, y, z, hx4, hy4, hz4) > 0.35
          if off_head and sx2 and lx2 and abs(lx2) > 1e-6 and max(abs(sx2), abs(sy2), abs(sz2)) / abs(lx2) < 0.05 then
            -- (0.3.9 also took parts of a hidden support weapon (shrunk with it) for a dog and showed the airburst
            -- backpack: the nearest hidden thing has to be a backpack)
            local bestp, bd = nil, 0.6
            for _, o in pairs(g.cands) do
              if o.hidden and o ~= c and o.px then
                local dd = dist(x, y, z, o.px, o.py, o.pz)
                if dd < bd then bestp, bd = o, dd end
              end
            end
            if bestp and bestp.kind == 'pack' then gear_dock(g, bestp, 'a guard dog sits shrunk on your hidden backpack') end
          end
        end
        if not c.dock and c.kind == 'pack' and LEARNED.has('dog', unit_kind(u)) then
          c.dock = true
          if c.hidden then gear_show(c) end
          log('gear: a guard dog backpack (%s): never hidden', tostring(unit_kind(u)))
        end
        if c.dock then want = false end
        -- a ballistic shield in your hand: flat and wide, at one of your hands
        if c.ext == nil then
          local _, e = try(SUnit.box, u)
          local ex, ey, ez = xyz(e)
          c.ext = ex and { ex, ey, ez } or false
        end
        if c.ext then
          local e = c.ext
          local lo, hi = min(e[1], e[2], e[3]), max(e[1], e[2], e[3])
          local mid = e[1] + e[2] + e[3] - lo - hi
          -- (0.4.1 never saw the shield: wider limits now, and the log names whatever is at your hands)
          local near_hand = 9
          for _, hp in ipairs(hand_pos) do near_hand = min(near_hand, dist(x, y, z, hp[1], hp[2], hp[3])) end
          -- the weapon in your hands (Centre Reticle): long, at a hand, in front of your chest
          -- (0.5.1 took a long thing that always sits by your right hand - not the gun - so the sniper's reticle
          -- showed with the pistol: the weapon in your hands also points where you aim)
          -- (0.5.2: a weapon stowed along your back points where you look when you look up, or lie prone: the one in
          -- your hands is also in front of your head. Once found it stays "in your hands" while it is by a hand and in
          -- front of your head - running and sprinting carry it low, not pointing where you aim.)
          -- (measured at the middle of its box: a gun's own point is at its grip or stock, at or behind your head -
          -- 0.5.3 found no weapon in your hands with the sniper out)
          -- (0.5.4/0.5.5: still shown with the pistol out looking up, and lost spinning right. A gun in your hands
          -- has both hands on it: each hand within a few centimetres of the line along its length. A weapon on
          -- your back has neither.)
          local long_ = max(e[1], e[2], e[3])
          -- (pistols too, 0.5.9: anything from 20 cm long with both hands on it, pointing where you aim)
          -- (0.5.12: the pistol never counted - its box is likely 4d58c77087b774c5, 0.19 m long, on you every
          -- session and at your hands: from 15 cm now; the stratagem ball and small parts are 0.08-0.13 m)
          if hx_h and near_hand < 0.45 and long_ > 0.15 then
            local bp = try(SUnit.box, u)
            local mx_, my_, mz_ = nil, nil, nil
            if bp then mx_, my_, mz_ = xyz(try(Mat.translation, bp)) end
            local la = (e[2] >= e[1] and e[2] >= e[3]) and 2 or (e[1] >= e[3] and 1 or 3)
            local lx, ly, lz = gear_axis(u, la)
            if mx_ and lx then
              -- (0.5.43: the box sizes are half-lengths - 0.5.6-0.5.42 used half of that, so a hand near either end
              -- of a long gun (the Apex, 1.9 m) was "off the gun": F8 found nothing)
              local half = long_
              local worst, best_h = 0, 9
              for _, hp in ipairs(hand_pos) do
                local t = (hp[1] - mx_) * lx + (hp[2] - my_) * ly + (hp[3] - mz_) * lz
                t = max(-half, min(half, t))
                local hd_ = dist(hp[1], hp[2], hp[3], mx_ + lx * t, my_ + ly * t, mz_ + lz * t)
                worst, best_h = max(worst, hd_), min(best_h, hd_)
              end
              -- (0.5.13: running, one hand comes off the gun - 0.4-0.5 m in the log - and the reticle went, or took a
              -- second to come after switching to the sniper. One hand on it, well in front of you, does too.)
              local two = #hand_pos >= 2
              local ahead_b = (mx_ - hx_h) * bfx + (my_ - hy_h) * bfy
              local one_hand = best_h < 0.12 and ahead_b > 0.1 and long_ > 0.42
              -- (0.5.11 measured "ahead along the aim" flat: looking down while walking the gun's middle is below
              -- your head, not ahead of it, and the reticle went until you looked up. Now along the real aim.)
              local ahead_a = (mx_ - hx_h) * afx + (my_ - hy_h) * afy + (mz_ - (hz_h or mz_)) * afz
              if same(u, g.held_u) then g.held_why = fmt('hands %.2f m from it, %.2f m ahead, %.2f m along the aim', worst, ahead_b, ahead_a) end
              local both = two and worst < 0.3 and max(ahead_b, ahead_a) > 0.0
              -- (0.5.42, the tester's clip: F8 with the Apex at the hip, crouched - "no weapon found": both hands on
              -- it, but held low and across, not along the aim. F8 takes the long gun both hands are on.)
              if long_ > 0.42 and (not g.f8_best_t or CLOCK.t - g.f8_best_t > 0.1 or worst < g.f8_best[2]) then
                g.f8_best, g.f8_best_t = { unit_kind(u), best_h, worst, #hand_pos }, CLOCK.t
              end
              if two and worst < 0.2 and long_ > 0.42 and (not g.f8_t or CLOCK.t - g.f8_t > 0.1 or worst < g.f8_d) then
                g.f8_u, g.f8_kind, g.f8_t, g.f8_d = u, unit_kind(u), CLOCK.t, worst
              end
              -- (0.5.28, the tester: carrying a black box you hold a pistol in one hand and the distance stopped
              -- updating. A short gun with one hand on it, out in front and pointing along your aim, counts too.)
              local pistol_one = best_h < 0.1 and long_ >= 0.15 and long_ <= 0.42 and ahead_a > 0.15 and abs(lx * afx + ly * afy + lz * afz) > 0.85
              if same(u, g.held_u) and (both or one_hand or pistol_one) then
                g.held_t = CLOCK.t
                -- (0.5.55, the tester's clip 18:47:14-29: the gun in your hands and the F8-marked sniper on your back took
                -- turns as "the weapon in your hands" every frame (the one held never set held_best, so the other always
                -- won), and the break-action shotgun flickered. The one held now counts too: the nearest to your hands wins.)
                held_best = min(held_best or 9, near_hand)
                g.held_near, g.held_near_t = near_hand, CLOCK.t
                if both then g.held_both_t = CLOCK.t end
                -- (Weapon distance alignment: the line your gun points along, toward where you aim - only with both
                -- hands on it)
                local sg = (lx * afx + ly * afy + lz * afz) < 0 and -1 or 1
                if both or pistol_one then g.gun = { mx_, my_, mz_, lx * sg, ly * sg, lz * sg, CLOCK.t, not both, long_ } end
              -- (0.5.59, the tester's log 22:10:40: the swap went on 178 times in 20 s - the sniper on your back is looked at
              -- before the shotgun, so it still took over each frame, and the shotgun's hide check then ran while the
              -- sniper was "in your hands". A challenger now has to beat the weapon already in your hands (checked within
              -- the last 0.3 s) by 5 cm, and a gun held with both hands only gives way to another held with both hands.)
              elseif ((two and worst < 0.2 and min(ahead_b, ahead_a) > 0.05 and abs(lx * afx + ly * afy + lz * afz) > 0.8)
                      or (one_hand and LEARNED.has('reticle', unit_kind(u))) or pistol_one)
                 and (not held_best or near_hand < held_best)
                 and not (g.held_u and g.held_near_t and CLOCK.t - g.held_near_t < 0.3 and near_hand > g.held_near - 0.05)
                 and not (g.held_u and g.held_both_t and CLOCK.t - g.held_both_t < 0.3
                          and not (two and worst < 0.2 and min(ahead_b, ahead_a) > 0.05)) then
                held_best, g.held_t = near_hand, CLOCK.t
                -- (1.0.9, the tester's log 17:12: a gun and two of its own parts (scope, rail) took turns every frame -
                -- 4464 picks in a minute, and Smart never measured the containers in front of you. The 5 cm rule
                -- below compares with g.held_near, which was only written when the held one was checked again - and
                -- the next part always took over first. The pick writes it now.)
                g.held_near, g.held_near_t = near_hand, CLOCK.t
                if both then g.held_both_t = CLOCK.t end
                if not same(u, g.held_u) then
                  g.held_u, g.held_kind = u, unit_kind(u)
                  if g.held_kind then HELD_KINDS[g.held_kind] = true end
                  for cu, cc in pairs(g.cands) do
                    if cc.kind == 'pack' and same(cu, u) then
                      gear_show(cc); cc.kind = 'weapon'
                      if SET.diagnostics then log('gear: %s is the weapon in your hands, not a backpack', tostring(g.held_kind)) end
                    end
                  end
                  if SET.diagnostics then log('reticle: weapon in your hands: %s (hands %.2f m from it)', tostring(g.held_kind), worst) end
                end
              end
            end
          end
          if SET.diagnostics and near_hand < 0.8 and not c.hand_said then
            c.hand_said = true
            log('at your hands: %s (%s, size %.2f/%.2f/%.2f, %.2f m from a hand)', tostring(c.kind), tostring(unit_kind(u)), e[1], e[2], e[3], near_hand)
          end
          -- (0.4.2-0.4.3 went by shape and took a flat plane on your armour for it; the ballistic shield is unit
          -- 967ed15e0bae363b, on your back like a backpack until you take it in hand. In hand = in front of you.)
          local _, fwdb = to_body(x, y, z, rx, ry, rz, bfx, bfy)
          -- (0.5.35: the directional shield's backpack worn on you - its barrier forces one-handed guns)
          if c.rigid and unit_kind(u) == 'a4e796f84801b40a' then g.dshield_t = CLOCK.t end
          if SHIELD_KINDS[unit_kind(u) or ''] and (fwdb > 0.05 or near_hand < 0.35) then
            g.shield_t = CLOCK.t
            want = false                                   -- (never hidden in your hand)
            if not c.shield_said then
              c.shield_said = true
              log('a shield in your hand (%s, size %.2f/%.2f/%.2f)', tostring(unit_kind(u)), e[1], e[2], e[3])
            end
          end
        end
        c.px, c.py, c.pz = x, y, z
        if want then gear_hide(c) else gear_show(c) end
      end
    end
  end
  -- (diagnostics: when the reticle loses the gun, say why)
  if g.held_t and CLOCK.t - g.held_t > 0.6 then
    if not g.lost_said and SET.diagnostics then
      g.lost_said = true
      log('reticle: weapon in your hands lost (%s; pitch %.0f deg)', tostring(g.held_why), math.deg(math.asin(max(-1, min(1, afz)))))
    end
  else
    g.lost_said = nil
  end
end

-- (1.1.3) HIDE TORSO ARMOUR. The game itself switches your chest and shoulder armour pieces off in its scope view
-- (Armour Look Test logs 2026-11-11: the meshes of the worn torso, torso/1 and both shoulder pieces go off when the
-- scope view starts and on again when it ends - arms, legs and hips stay). So no list of armour is needed: the pieces
-- at your feet are watched, and one whose meshes the game switches off in the scope view is learned for good
-- ("torso <kind>" in the learned file). In first person the learned pieces are made invisible (the whole piece,
-- shadow included); given back in the scope view (the game shows / hides them there), in third person and when the
-- setting goes off.
TORSO = { pieces = {}, scan = nil, next_scan = 0, hidden = {}, scope_t = nil, read_t = 0, check_t = 0 }
local TORSO_SETTLE, TORSO_SCAN = 2.0, 2.0
function TORSO.forget()
  TORSO.pieces, TORSO.scan, TORSO.next_scan, TORSO.hidden, TORSO.scope_t, TORSO.read_t = {}, nil, 0, {}, nil, 0
end
function TORSO.restore()
  for u in pairs(TORSO.hidden) do
    if try(SUnit.alive, u) == true then pcall(SUnit.set_unit_visibility, u, true) end
  end
  TORSO.hidden = {}
end
-- which meshes of a piece show (index -> true); nil if the piece cannot be read yet
local function torso_meshes(u)
  local n = try(SUnit.num_meshes, u)
  if type(n) ~= 'number' or n < 1 then return nil end
  local on = {}
  for i = 1, min(n, 16) do
    local m = try(SUnit.mesh, u, i)
    if m and try(S.Mesh.visibility, m) == true then on[i] = true end
  end
  return on
end
-- the units at your feet (armour pieces sit on your root), a slow scan: 250 units a frame, again every 2 s
function TORSO.scan_root(me)
  if CLOCK.t < TORSO.next_scan then return end
  local rx, ry, rz = xyz(try(SUnit.world_position, me, 1))
  if not rx then return end
  local sc = TORSO.scan
  if not sc then
    local units = try(SWorld.units, W.world)
    if type(units) ~= 'table' then TORSO.next_scan = CLOCK.t + TORSO_SCAN return end
    sc = { units = units, i = 0, seen = {} }
    TORSO.scan = sc
  end
  local last = min(#sc.units, sc.i + 250)
  for i = sc.i + 1, last do
    local u = sc.units[i]
    if not same(u, me) and try(SUnit.alive, u) == true and not is_bad(u) then
      local x, y, z = xyz(try(SUnit.world_position, u, 1))
      if x and abs(x - rx) < 0.01 and abs(y - ry) < 0.01 and abs(z - rz) < 0.01 then sc.seen[u] = true end
    end
  end
  sc.i = last
  if last < #sc.units then return end
  local keep = {}
  for u in pairs(sc.seen) do
    local old
    for _, p in ipairs(TORSO.pieces) do if same(p.unit, u) then old = p break end end
    if #keep < 40 then keep[#keep + 1] = old or { unit = u, kind = unit_kind(u), since = CLOCK.t } end
  end
  TORSO.pieces, TORSO.scan, TORSO.next_scan = keep, nil, CLOCK.t + TORSO_SCAN
end
-- outside the scope view: which meshes show on each settled piece we have not hidden (twice a second)
function TORSO.watch(me)
  TORSO.scan_root(me)
  if CLOCK.t < TORSO.read_t then return end
  TORSO.read_t = CLOCK.t + 0.5
  for _, p in ipairs(TORSO.pieces) do
    if not TORSO.hidden[p.unit] and not same(p.unit, HIDE.cape_u) and p.kind and not LEARNED.torso[p.kind]
       and CLOCK.t - p.since >= TORSO_SETTLE and try(SUnit.alive, p.unit) == true then
      p.on, p.on_t = torso_meshes(p.unit), CLOCK.t
    end
  end
end
-- in the scope view (called from VIEW.scope every frame): give the pieces back to the game, then 0.4 s in, a piece
-- whose meshes the game switched off is learned
function TORSO.scope_frame()
  if next(TORSO.hidden) then TORSO.restore() end
  if not TORSO.scope_t then TORSO.scope_t = CLOCK.t; TORSO.scope_read = false end
  if TORSO.scope_read or CLOCK.t - TORSO.scope_t < 0.4 then return end
  TORSO.scope_read = true
  for _, p in ipairs(TORSO.pieces) do
    if p.on and p.on_t and TORSO.scope_t - p.on_t <= 1.5 and p.kind and not LEARNED.torso[p.kind]
       and try(SUnit.alive, p.unit) == true then
      local now = torso_meshes(p.unit)
      if now then
        local off = {}
        for i in pairs(p.on) do if not now[i] then off[#off + 1] = i end end
        if #off > 0 then
          table.sort(off)
          LEARNED.add('torso', p.kind, 'switched off by the game in its scope view (meshes ' .. table.concat(off, ',') .. ')')
        end
      end
    end
  end
end
function TORSO.scope_end() TORSO.scope_t = nil end
-- each frame in first person
function TORSO.frame(me)
  if not SET.hide_torso then
    if next(TORSO.hidden) then TORSO.restore() end
    return
  end
  if not LEARNED.loaded then LEARNED.load() end
  TORSO.watch(me)
  for u in pairs(TORSO.hidden) do if try(SUnit.alive, u) ~= true then TORSO.hidden[u] = nil end end
  for _, p in ipairs(TORSO.pieces) do
    if p.kind and LEARNED.torso[p.kind] and not TORSO.hidden[p.unit] and not same(p.unit, HIDE.cape_u)
       and try(SUnit.alive, p.unit) == true then
      if pcall(SUnit.set_unit_visibility, p.unit, false) then
        TORSO.hidden[p.unit] = true
        if SET.diagnostics then log('torso armour hidden: %s', p.kind) end
      end
    end
  end
  -- the game can switch a hidden piece on again (as with the neck): looked at a few times a second
  if CLOCK.t >= TORSO.check_t then
    TORSO.check_t = CLOCK.t + 0.25
    for u in pairs(TORSO.hidden) do
      local m = try(SUnit.mesh, u, 1)
      if m and try(S.Mesh.visibility, m) == true then pcall(SUnit.set_unit_visibility, u, false) end
    end
  end
end

-- all of it, each frame while first person shows (show = false puts everything back)
function HIDE.frame(me, node, show, kind)
  if not show then return HIDE.restore_all() end
  local t_h = PERF.now()
  if SET.hide_head then
    if HIDE.helmet_u then HIDE.helmet_restore() end
    HIDE.head_apply(me, node)
  elseif HIDE.head or HIDE.helmet_u then HIDE.head_restore() end
  PERF.add('hide_head', t_h)
  t_h = PERF.now()
  local wanted = {}
  if SET.hide_neck then wanted.neck = true end
  if next(wanted) then
    HIDE.scan_attachments(me, node)
    local budget = 2
    for set in pairs(wanted) do
      if budget <= 0 then break end
      if not HIDE.probe(me, set) then budget = budget - 1 end
      if set == 'neck' then
        for _, a in ipairs(HIDE.attach) do
          if budget > 0 and try(SUnit.alive, a.unit) == true and not HIDE.probe(a.unit, set) then budget = budget - 1 end
        end
      end
    end
  end
  HIDE.meshes_apply(wanted)
  if kind == 'foot' or kind == 'air' or kind == nil then TORSO.frame(me)
  elseif next(TORSO.hidden) then TORSO.restore() end
  PERF.add('hide_meshes', t_h)
  t_h = PERF.now()
  local gear = SET.hide_gear
  if gear > 1 or HIDE.gear or SET.hide_cape or SET.shield_up ~= 0 or SET.shield_side ~= 0 or SET.shield_forward ~= 0
     or SET.reticle == 2 or SET.align >= 4 then
    -- (in a seat kept in first person, gear already hidden on foot stays hidden - 0.2.6 showed it on the FRV gun and
    -- in tank seats - but nothing new is hidden there: parts of the vehicle ride along with you and could be taken
    -- for gear)
    local pas = kind == 'frv_passenger' or (kind == 'tank' and tank_seat(VIEW.far) == 'pas')
    HIDE.gear_update(me, gear == 2 or gear == 4, gear == 3 or gear == 4, gear > 1, in_vehicle(kind) and (pas and 'pas' or true))
  end
  PERF.add('hide_gear', t_h)
end

-- ------------------------------------------------------------------------------------------------- the camera
VIEW = {
  w = 0,                   -- blend: 0 the game camera, 1 first person
  aim = 0,                 -- aim blend
  game = nil,              -- the game's last own pose { x, y, z, fx, fy, fz }
  written = nil,           -- our last written position { x, y, z }
  fov_game = nil, fov_written = nil, fov_hip = nil, near_game = nil,
  smooth = nil, back = 0, back_on = false, motion = nil, align_d = nil,
  away = 0, active = false, kind = 'foot', status = 'waiting',
}
function VIEW.reset()
  VIEW.w, VIEW.aim, VIEW.game, VIEW.written = 0, 0, nil, nil
  VIEW.fov_game, VIEW.fov_written, VIEW.fov_hip, VIEW.near_game = nil, nil, nil, nil
  VIEW.smooth, VIEW.back, VIEW.back_on, VIEW.motion, VIEW.align_d = nil, 0, false, nil, nil
  VIEW.away, VIEW.active, VIEW.seat, VIEW.seat_gone = 0, false, false, false
  VIEW.wd_plane, VIEW.wd_rf, VIEW.wd_rs, VIEW.wd_win, VIEW.wd_lp, VIEW.wd_f = nil, nil, nil, nil, nil, nil
end
-- the game's own first person aim (a scope) takes the camera: give back the near range, leave its FOV alone, keep
-- your head hidden and stay "in first person", so letting go of aim returns straight to first person instead of
-- gliding in from the third-person camera
function VIEW.scope(cam)
  if not VIEW.scoped then
    VIEW.scoped = true
    if VIEW.near_game then pcall(SCam.set_near_range, cam, VIEW.near_game) end
    if SET.diagnostics then log('scope view: the game has the camera (first person kept)') end
  end
  VIEW.fov_written, VIEW.written, VIEW.prev_fwd, VIEW.held_fwd = nil, nil, nil, nil
  VIEW.status = 'scope (first person kept)'
  -- (0.5.28, the tester: a change of distance under way finishes while you look down the scope - no new readings
  -- there: the scope camera sits on the gun's own line, so the two lines never cross)
  if SET.align >= 4 and VIEW.align_d then
    VIEW.wd_noread = true
    pcall(VIEW.align_distance, 0, 0, 0, 0, 1, 0, nil)
    VIEW.wd_noread = nil
  end
  -- gear keeps being watched while you look down a scope (a scope still hidden from your back shows)
  -- (0.2.9-0.3.0 ran the whole hiding pass here, and the scope view itself went wrong. Now gear is only shown;
  -- what is still on your back is hidden again when the scope view ends.)
  if HIDE.gear then pcall(HIDE.gear_restore) end
  pcall(TORSO.scope_frame)
end
-- give the camera back to the game (near range and FOV as the game had them)
function VIEW.release(cam)
  if cam then
    if VIEW.fov_written and VIEW.fov_game then pcall(SCam.set_vertical_fov, cam, VIEW.fov_game) end
    if VIEW.near_game then pcall(SCam.set_near_range, cam, VIEW.near_game) end
  end
  VIEW.fov_written, VIEW.near_game, VIEW.written = nil, nil, nil
  VIEW.smooth, VIEW.back, VIEW.back_on, VIEW.motion = nil, 0, false, nil
  if MARK then MARK.hide() end
  if ME.unit then HIDE.frame(ME.unit, ME.head, false) end
  if VIEW.active then log('first person: off (game camera)') end
  VIEW.active, VIEW.w, VIEW.scoped, VIEW.seat = false, 0, false, false
end

-- where the centre of the screen should line up: a fixed distance, or (smart) where the game's aim ray meets
-- the ground at your feet, so things lying near you sit under their markers
-- Weapon distance: the game aims its shot at what its camera line hits, and points your gun at that same spot. The
-- two lines cross there: the distance along the camera line where they pass closest is how far away the shot lands.
-- Only that distance is taken from the gun (smoothed); the view itself still follows the camera line. (0.2.4-0.2.6
-- "Weapon" turned the view along the barrel and pulled it about.)
-- (0.5.16: back to the 0.5.12 way of reading the distance - the tester's "close" version. 0.5.13-0.5.15 kept the
-- spot on the ground or a wall between readings and made the magnetism worse: running downhill the ground under you
-- keeps dropping and the distance shrank)
function VIEW.weapon_distance(gx, gy, gz, fx, fy, fz, far, only, feet_z)
  local g = HIDE.gear
  local gun = g and g.gun
  if VIEW.wd_noread then gun = nil end                           -- (scope view: no reading, the glide goes on)
  local d = nil                                                  -- nil: no new measurement (hold the last one)
  -- (0.5.7 pulled the view up and right while reloading, up and left on the stratagem button, and a little with the
  -- idle sway: the gun is only believed while it points roughly along the camera line (~25 degrees), is steady and
  -- truly crosses it,
  -- never during a stratagem or grenade; small changes are ignored)
  local steady = false
  if gun and CLOCK.t - gun[7] < 0.3 then
    local p = VIEW.wd_dir
    local rate = 0
    if p and CLOCK.dt > 0 then
      local c = max(-1, min(1, p[1] * gun[4] + p[2] * gun[5] + p[3] * gun[6]))
      rate = math.deg(math.acos(c)) / max(CLOCK.dt, 1e-3)
    end
    VIEW.wd_dir = { gun[4], gun[5], gun[6] }
    -- (0.5.9 needed the gun calm - recoil never is, so firing at a wall kept the far distance; the smoothing below
    -- takes care of recoil and sway, and a weapon switch drops the gun out of your hands anyway)
    VIEW.wd_calm = VIEW.wd_calm or CLOCK.t                       -- (no speed limit: recoil kicks are fast)
    local busy = (MARK.strat_until and CLOCK.t < MARK.strat_until) or KB.down('left ctrl')
    if busy then VIEW.wd_good, VIEW.wd_busy = CLOCK.t, true else VIEW.wd_busy = nil end   -- (stratagem / grenade: freeze)
    -- (0.5.16: not while the view turns fast - over 40 degrees a second, and 0.25 s after: the gun's animation lags
    -- the view, so the lines cross in the wrong place; the distance simply holds)
    local pf = VIEW.wd_f
    if pf and CLOCK.dt > 0 then
      local c = max(-1, min(1, pf[1] * fx + pf[2] * fy + pf[3] * fz))
      if math.deg(math.acos(c)) / CLOCK.dt > 40 then VIEW.wd_turn = CLOCK.t end
    end
    VIEW.wd_f = { fx, fy, fz }
    -- (0.5.34, the tester: with a shield (ballistic or directional) the SMG or pistol is held in one hand, and every
    -- burst pulled the distance in to 10 m: one-handed, the recoil tips the gun up across the camera line. While a
    -- one-handed gun fires, and 0.5 s after, the distance holds. Two hands on the gun still read while firing:
    -- close walls need those readings, 0.5.10.)
    if MARK.fire_now and MARK.fire_now() then VIEW.fire_t = CLOCK.t end
    -- (0.5.35, the tester's clips: aiming through the ballistic shield's window the shield hand sits by the gun, and
    -- with the directional shield the SMG has both hands on it - both read as two hands, so 0.5.34 kept reading and
    -- went to 10 m mid-burst. Also with the ballistic shield in hand (any gun), or the directional shield worn and
    -- a short gun (pistol / SMG, up to 0.42 m).)
    local shield_in = g.shield_t and CLOCK.t - g.shield_t < 0.5
    -- (0.5.36, the tester: the shield generator pack too, and pistols - it is the short gun's recoil, whatever you
    -- wear: any pistol / SMG (up to 0.42 m) holds while firing)
    local short = (gun[9] or 1) <= 0.42
    local one_fire = (gun[8] or shield_in or short) and CLOCK.t - (VIEW.fire_t or -10) < 0.5
    -- (0.5.36, the tester's clip 8: reloading a long gun pulled the distance toward 10 m - the reload tilt can still
    -- cross the camera line. R / pad X (the reload) and 3 s after: the distance holds.)
    -- (0.5.37, the tester: reloads differ a lot - 3 s was short for theirs. Now until you fire, or Reload Hold s.)
    local fire_now = MARK.fire_now and MARK.fire_now()
    if KB.down('r') or (MARK.pad_down and MARK.pad_down('interact_x')) then VIEW.reload_t = CLOCK.t end
    if VIEW.reload_t and fire_now and not VIEW.wd_fire_was and CLOCK.t - VIEW.reload_t > 0.3 then VIEW.reload_t = nil end
    VIEW.wd_fire_was = fire_now
    -- (0.5.38, the tester: aiming down sights after a reload ends the hold too)
    local aim_now = VIEW.aiming_now == true
    if VIEW.reload_t and aim_now and not VIEW.wd_aim_was and CLOCK.t - VIEW.reload_t > 0.3 then VIEW.reload_t = nil end
    VIEW.wd_aim_was = aim_now
    local reloading = VIEW.reload_t ~= nil and CLOCK.t - VIEW.reload_t < (SET.wd_reload or 6)
    if reloading and not VIEW.wd_reload_said and SET.diagnostics then VIEW.wd_reload_said = true log('wd: reloading: the distance holds') end
    if not reloading then VIEW.wd_reload_said = nil end
    if one_fire and not VIEW.wd_fire_said and SET.diagnostics then VIEW.wd_fire_said = true log('wd: firing %s: the distance holds', gun[8] and 'one-handed' or (shield_in and 'with the ballistic shield' or 'a pistol / SMG')) end
    if not one_fire then VIEW.wd_fire_said = nil end
    -- (0.5.37, the tester's clip 14:48: the ballistic shield at the hip - the gun held low beside it - read 10 and
    -- 25 m by turns; aiming through the window is steady. At the hip with the shield the distance holds.)
    local shield_hip = shield_in and (VIEW.aim or 0) < 0.5
    steady = VIEW.wd_calm ~= nil and CLOCK.t - VIEW.wd_calm > 0.1 and not busy and not one_fire and not reloading and not shield_hip
      and (fx * gun[4] + fy * gun[5] + fz * gun[6]) > 0.85 and CLOCK.t - (VIEW.wd_turn or -10) > 0.25
    -- (1.0.3, the tester's clip 15:02, Chef 1.5.1: aiming through the ballistic shield's window the one-handed gun sits
    -- beside the shield and its line crosses the view a few metres out - every reading was 10 m, so walls and
    -- objects never lined up (enemies did, through Enemy Distance). With the ballistic shield in hand the gun is not
    -- read at all: the view lines up at the Fixed distance (Aim Alignment Distance).)
    if shield_in then
      steady = false
      if not VIEW.wd_shield and SET.diagnostics then log('wd: ballistic shield in hand: the gun is not read, lining up at %d m', SET.align_dist or 50) end
      VIEW.wd_shield = true
    else
      VIEW.wd_shield = nil
    end
  else
    VIEW.wd_dir, VIEW.wd_calm, VIEW.wd_shield = nil, nil, nil
  end
  if gun and steady then
    d = far
    -- the gun's direction relative to the camera, lightly smoothed (the idle sway swings it to and fro)
    local cl = sqrt(fx * fx + fy * fy)
    local rx_, ry_ = cl > 1e-3 and fy / cl or 1, cl > 1e-3 and -fx / cl or 0
    local ux_, uy_, uz_ = ry_ * fz, -rx_ * fz, rx_ * fy - ry_ * fx
    local o_r = gun[4] * rx_ + gun[5] * ry_
    local o_u = gun[4] * ux_ + gun[5] * uy_ + gun[6] * uz_
    local o_f = gun[4] * fx + gun[5] * fy + gun[6] * fz
    -- two smoothings: a quick one (0.25 s) for the distance, a slow one (0.8 s) to decide whether the lines really
    -- cross (the idle sway swings to and fro around the true direction and averages out; a wall is a lasting offset)
    local sm = VIEW.wd_sm
    if not sm or CLOCK.t - sm[5] > 0.5 then sm = { o_r, o_u, o_r, o_u, CLOCK.t } end
    local a1, a2 = 1 - exp(-CLOCK.dt / 0.25), 1 - exp(-CLOCK.dt / 0.8)
    sm = { lerp(sm[1], o_r, a1), lerp(sm[2], o_u, a1), lerp(sm[3], o_r, a2), lerp(sm[4], o_u, a2), CLOCK.t }
    VIEW.wd_sm = sm
    local lx, ly, lz = norm(fx * o_f + rx_ * sm[1] + ux_ * sm[2], fy * o_f + ry_ * sm[1] + uy_ * sm[2], fz * o_f + uz_ * sm[2])
    local sx_, sy_, sz_ = norm(fx * o_f + rx_ * sm[3] + ux_ * sm[4], fy * o_f + ry_ * sm[3] + uy_ * sm[4], fz * o_f + uz_ * sm[4])
    local bs = fx * sx_ + fy * sy_ + fz * sz_
    VIEW.wd_line = { gun[1], gun[2], gun[3], sx_, sy_, sz_, CLOCK.t }     -- (Barrel: the gun's averaged line)
    local w0x, w0y, w0z = gx - gun[1], gy - gun[2], gz - gun[3]
    local b = fx * lx + fy * ly + fz * lz
    local dd = fx * w0x + fy * w0y + fz * w0z
    local e = lx * w0x + ly * w0y + lz * w0z
    local den = 1 - b * b
    -- (0.5.8, idle: far away the two lines are nearly parallel and the sway made them "cross" at 15 m every few
    -- seconds - the view swung sideways and back. Only a clear angle (2.5 degrees or more) is a crossing; beyond
    -- that the target is far and the fixed distance is used.)
    -- (0.5.17: between 1.5 and 2.5 degrees apart the lines neither clearly cross nor are clearly parallel: no reading.
    -- 0.5.16 read every such moment as 100 m and the next one as ~15 m: at mid range the view swung about 2 degrees
    -- to and fro - the magnetism. Far now needs the lines within 1.5 degrees.)
    d = (den < 0.00069 or 1 - bs * bs < 0.00069) and far or nil
    if den > 0.0019 and 1 - bs * bs > 0.0019 then
      local sc = (b * e - dd) / den                              -- along the camera line
      local sg = (e - b * dd) / den                              -- along the gun line
      local cx, cy, cz = w0x + fx * sc - lx * sg, w0y + fy * sc - ly * sg, w0z + fz * sc - lz * sg
      local gap = sqrt(cx * cx + cy * cy + cz * cz)
      -- (the two lines must really meet: a gun tilted while reloading passes the camera line well apart)
      if sc > 1.0 and sg > -0.5 and gap < 0.12 + 0.01 * sc then d = max(1.5, min(far, sc))
      -- (0.5.16: lines at a clear angle that do not meet - recoil, the gun lagging - are no reading, not "far": runs
      -- of those made the view jump out to 100 m and back at close walls)
      else d = nil end
      -- (0.5.41, Enemy Distance: Near Walls First - a steady near crossing, under 12 m, is something solid in front)
      -- (1.1.1, the tester's clip 18:41:54: a wall 15-22 m away, enemies 115 m behind it - under 12 m missed it; now
      -- under 25 m, still only when well short of the enemy - under 0.6 of its distance)
      if d and d < 25 and d < far then
        local n = VIEW.wd_near
        if not n or CLOCK.t - n.last > 0.3 then n = { since = CLOCK.t, d = d } end
        n.last, n.d = CLOCK.t, n.d + (d - n.d) * 0.3
        VIEW.wd_near = n
      elseif d then VIEW.wd_near = nil end
    end
    -- (0.5.23, Weapon only: past ~20 m the lines are nearly parallel and a single reading cannot tell 30 m from 100 m.
    -- The gun's direction smoothed over 0.8 s - the idle sway averages out - still crosses the camera line at about
    -- the right distance: that is the reading, 100 m when even that is parallel or spreads apart. 0.5.22 ignored
    -- these and stayed at 20 m aiming far past it.)
    if only and (d == nil or d >= far) and den <= 0.0019 then
      local bb = fx * sx_ + fy * sy_ + fz * sz_
      local dn = 1 - bb * bb
      if dn > 0.00005 then
        local ee = sx_ * w0x + sy_ * w0y + sz_ * w0z
        local sc = (bb * ee - dd) / dn
        local sg = (ee - bb * dd) / dn
        local cx, cy, cz = w0x + fx * sc - sx_ * sg, w0y + fy * sc - sy_ * sg, w0z + fz * sc - sz_ * sg
        if sc > 1.0 and sg > -0.5 and sqrt(cx * cx + cy * cy + cz * cz) < 0.12 + 0.01 * sc then d = max(1.5, min(far, sc))
        elseif sc <= 1.0 or sg <= -0.5 then d = far end
      else
        d = far
      end
    end
    VIEW.wd_said = VIEW.wd_said or (SET.diagnostics and log('aim: weapon distance in use') or true)
    VIEW.wd_good = CLOCK.t
  else
    -- (0.5.20, the tester: "prevent any drops to 45 if it can't find the distance". Without a reading - the gun held
    -- at rest pointing a little off the aim, put away, a pistol out - both Weapon modes keep the last distance;
    -- 0.5.19's Weapon distance fell back to the fixed distance after 4 s, a drop to 45 m while standing still.
    -- The fixed distance is now only what "far" means: the lines nearly parallel.)
    d = nil
  end
  -- (1.0.3: the ballistic shield in hand - no gun reading; the Fixed distance)
  if VIEW.wd_shield then d = min(far, SET.align_dist or 50) end
  -- (1.1.1, Ignore Recoil Jumps: firing and 1 s after a shot, any gun (readings only come ~0.25 s after the gun stops
  -- swinging, and the tester's log had 0.6 s of them) - a reading more than 15 % further out than
  -- the distance when the shooting started is the recoil, not the target: no reading)
  -- (the distance when the shooting started is the one kept: compared with the current one, the smoothed reading
  -- creeps out a little at a time and each step looked small)
  if MARK.fire_now and MARK.fire_now() then
    if CLOCK.t - (VIEW.rc_t or -10) >= 1 then VIEW.rc_d = VIEW.wd_target or VIEW.align_d end
    VIEW.rc_t = CLOCK.t
  end
  if d and SET.wd_recoil and not VIEW.wd_shield and CLOCK.t - (VIEW.rc_t or -10) < 1 and VIEW.rc_d and d > VIEW.rc_d * 1.15 then
    if SET.diagnostics and CLOCK.t - (VIEW.wd_recoil_said or -10) > 2 then
      VIEW.wd_recoil_said = CLOCK.t
      log('wd: firing: a reading of %.0f m (%.0f m when the shooting started) ignored - recoil', d, VIEW.rc_d)
    end
    d = nil
  end
  -- (Weapon only, the tester's rules (0.5.23): never nearer than Weapon Only: Nearest (10 m); with Steps it uses 10,
  -- 20, ... 100 m and moves to another step only when a reading is 7 m or more away from the current one (10 -> 20
  -- at 17 m, back to 10 at 13 m). Changing the alignment settings starts afresh - 0.5.22 kept its old step and could
  -- stick at 10 or 20.)
  -- (0.5.41, the tester: Running Distance - running or sprinting the gun is carried low; the distance goes to this)
  if VIEW.run_d then d = VIEW.run_d end
  VIEW.wd_raw = d   -- (1.1.1: the reading before Three Ranges, for the log - a 22 m wall stayed at 10)
  local stepped = false
  if only then
    local sig = SET.align .. '/' .. tostring(SET.weapon_min) .. '/' .. 'false' .. '/' .. tostring(SET.weapon_three)
    if VIEW.wd_sig ~= sig then
      VIEW.wd_sig, VIEW.wd_step, VIEW.wd_cand, VIEW.wd_target, VIEW.align_d = sig, nil, nil, nil, nil
    end
    local mn = SET.weapon_min or 10
    if d then d = max(mn, d) end
    if d and SET.weapon_three then
      -- (0.5.25, the tester's idea: three ranges that can be called on reliably. Readings are solid to ~13-15 m; past
      -- ~20 m they are only an estimate. Near -> 25 m from 18 m, back below 13.5 m; 25 -> 100 m from 57 m - the
      -- averaged gun line nearly parallel - back below 43 m.)
      -- (0.5.27, the tester: 50 m between 25 and 100. Up: near -> 25 from 18 m, 25 -> 50 from 38, 50 -> 100 from 75;
      -- down: below 13.5 -> near, below 32 -> 25, below 62 -> 50)
      local cur_s = VIEW.wd_step
      local function down_to(x) return x < 13.5 and mn or (x < 32 and 25 or 50) end
      if not cur_s then cur_s = d < 15.8 and mn or (d < 37 and 25 or (d < 70 and 50 or far)) end
      if cur_s == mn and d >= 18 then cur_s = d >= 75 and far or (d >= 38 and 50 or 25)
      elseif cur_s == 25 and d < 13.5 then cur_s = mn
      elseif cur_s == 25 and d >= 38 then cur_s = d >= 75 and far or 50
      elseif cur_s == 50 and d < 32 then cur_s = down_to(d)
      elseif cur_s == 50 and d >= 75 then cur_s = far
      elseif cur_s == far and d < 62 then cur_s = down_to(d) end
      VIEW.wd_step = cur_s
      d = cur_s
      stepped = true
    elseif false then                                        -- (0.5.39: Weapon Only: Steps removed)
      local function step_of(x) return max(mn, min(far, floor(x / 10 + 0.5) * 10)) end
      local cur_s = VIEW.wd_step
      if not cur_s or abs(d - cur_s) >= 7 then cur_s = step_of(d) end
      VIEW.wd_step = cur_s
      d = cur_s
      stepped = true
    end
  end
  if VIEW.wd_busy and VIEW.align_d then return VIEW.align_d end
  local cur = VIEW.align_d or far
  local target = VIEW.wd_target or cur
  -- (0.5.26, the tester: Slow Glide - every new distance is followed at once but slowly, so a change is hardly felt;
  -- no hold, no dead band: the slowness itself smooths sway out)
  local glide = (SET.wd_glide or 0) > 0
  if d and glide then target = d end
  -- a new reading has to hold (within 15 %) for 0.6 s before it is followed; changes under ~12 % are wobble
  if d and not glide then
    local c = VIEW.wd_cand
    if c and abs(math.log(d) - math.log(c[1])) < 0.15 then
      -- (0.6 s: a sway reading drifts on, a wall stays put)
      -- (0.5.18: and only a change the view would show - more than about 0.4 degrees, with the game camera ~0.65 m
      -- to the side: at 15-30 m the sway kept nudging it, "micro adjustments" after looking at a wall)
      if CLOCK.t - c[2] >= 0.35 and (stepped and d ~= target or (abs(math.log(d) - math.log(target)) > 0.12 and abs(1 / d - 1 / target) > 0.0107)) then target = d end
    else
      VIEW.wd_cand = { d, CLOCK.t }
    end
  end
  VIEW.wd_target = target
  local rate = target < cur and 12 or 4                           -- (0.5.20: was 9 in, 3 out)
  if glide then
    -- (0.5.27, the tester: an even speed - 0.5.26 started fast and slowed down at the end. Each change now takes the
    -- whole Slow Glide time at one steady pace; a new target starts again from where the view is)
    -- (a reading that wanders a little keeps the same move; one 15 % away starts a new one)
    -- (0.5.36, the tester: even in METRES at every Slow Glide setting - 0.5.27 was even in proportion, so 100 -> 10
    -- dropped fast at first and crawled at the end on the on-screen distance)
    -- (Slow Glide Consistent Speed off: the 0.5.27 glide, even in proportion - quicker at first)
    local even = SET.wd_glide_even ~= false
    local tv, cv = target, cur
    if not even then tv, cv = math.log(target), math.log(cur) end
    local gl = VIEW.wd_gl
    if not gl or gl.even ~= even or abs(math.log(target) - math.log(gl.tgt)) > 0.15 or gl.T ~= SET.wd_glide then
      gl = { from = cv, to = tv, tgt = target, T = SET.wd_glide, even = even }; VIEW.wd_gl = gl
    end
    gl.to, gl.tgt = tv, target
    local speed = max(abs(gl.to - gl.from) / gl.T, even and 0.05 or 0.01)
    local step = speed * CLOCK.dt
    if abs(tv - cv) <= step then cv = tv elseif tv > cv then cv = cv + step else cv = cv - step end
    cur = even and cv or exp(cv)
  else
    VIEW.wd_gl = nil
    cur = exp(lerp(math.log(cur), math.log(target), 1 - exp(-rate * CLOCK.dt)))
  end
  VIEW.align_d = cur
  -- (diagnostics: what the alignment did, when it changed by 3 % or more, at most five times a second)
  if SET.diagnostics and gun and CLOCK.t - gun[7] < 0.3 and CLOCK.t - (VIEW.wd_log or -1) >= 0.2
     and (abs(math.log(cur) - (VIEW.wd_logd or 0)) > 0.03 or CLOCK.t - (VIEW.wd_log or -1) >= 2) then
    VIEW.wd_log, VIEW.wd_logd = CLOCK.t, math.log(cur)
    log('wd: %.2f m (reading %s%s, target %.2f%s)', cur, d and fmt('%.2f', d) or '-',
      (d and VIEW.wd_raw and abs(VIEW.wd_raw - d) > 0.05) and fmt(', measured %.1f', VIEW.wd_raw) or '', VIEW.wd_target or cur, VIEW.wd_busy and ', busy' or '')
  end
  return cur
end
-- (0.5.40, idea from "Aim Fix for First Person Mods" - own code and own list: Enemy Distance. The game's aim line is
-- tested against the boxes of enemy units; aiming at one gives its exact distance at any range. Enemy kinds by asset
-- path; each is asked for only when Application.can_get says it is loaded (an unloaded resource crashed EPIR).)
local ENEMY = { gen = -1, list = {}, cache = {}, scan = 99, rr = 0, d = nil, at = -100, said = nil }
ENEMY.PATHS = {}
for _, p in ipairs({
  'bugs/cha_warrior/cha_warrior', 'bugs/cha_warrior_big/cha_warrior_big', 'bugs/cha_hunter/cha_hunter',
  'bugs/cha_scavenger/cha_scavenger', 'bugs/cha_scavenger_predator/cha_scavenger_predator', 'bugs/cha_charger/cha_charger',
  'bugs/cha_charger_acid/cha_charger_acid', 'bugs/cha_warrior_acid/cha_warrior_acid', 'bugs/cha_boomer/cha_boomer',
  'bugs/cha_impaler/cha_impaler', 'bugs/cha_stalker/cha_stalker', 'bugs/cha_shrieker/cha_shrieker',
  'bugs/cha_strider/cha_strider', 'bugs/cha_hive_lord/cha_hive_lord', 'bugs/cha_dragon/cha_dragon',
  'cyborgs/cha_soldier/cha_soldier', 'cyborgs/cha_soldier/cha_soldier_rocket', 'cyborgs/cha_soldier/cha_soldier_heavy_weapon',
  'cyborgs/cha_soldier/cha_soldier_iron_fleet', 'cyborgs/cha_conscript/cha_conscript', 'cyborgs/cha_conscript/cha_conscript_iron_fleet',
  'cyborgs/cha_conscript_commander/cha_conscript_commander', 'cyborgs/cha_berserker/cha_berserker',
  'cyborgs/cha_berserker/cha_berserker_iron_fleet', 'cyborgs/cha_lieutenant/cha_lieutenant',
  'cyborgs/cha_lieutenant_assault/cha_lieutenant_assault', 'cyborgs/vehicles/cyborg_walker_scout/cyborg_walker_scout',
  'cyborgs/vehicles/cyborg_assault_walker/cyborg_assault_walker', 'cyborgs/vehicles/cyborg_tank/cyborg_tank',
  'cyborgs/vehicles/cyborg_siege_engine/cyborg_siege_engine', 'cyborgs/turrets/cyborg_turret_small_autocannon/cyborg_turret_small_autocannon',
  'cyborgs/emplacements/cyborg_emplacement_mg/cyborg_emplacement_mg', 'cyborgs/emplacements/cyborg_emplacement_hmg/cyborg_emplacement_hmg',
  'illuminate/cha_corrupted/cha_corrupted', 'illuminate/cha_corrupted/cha_corrupted_v2', 'illuminate/cha_corrupted/cha_corrupted_v3',
  'illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff', 'illuminate/cha_observer/cha_observer',
  'illuminate/cha_tripod/cha_tripod', 'illuminate/cha_meatglue/cha_meatglue', 'illuminate/cha_jet_champion/cha_jet_champion',
  'illuminate/cha_beamer_champion/cha_beamer_champion', 'illuminate/cha_exomech_melee/cha_exomech_melee',
  'illuminate/cha_exomech_ranged/cha_exomech_ranged', 'illuminate/cha_bodyhorror_bladed/cha_bodyhorror_bladed',
  'illuminate/cha_bodyhorror_helmetguy/cha_bodyhorror_helmetguy', 'illuminate/vehicles/illuminate_war_machine/illuminate_war_machine',
}) do ENEMY.PATHS[#ENEMY.PATHS + 1] = 'content/fac_' .. p end
-- (1.0.4: the unit kinds of those paths (murmur64 of each, worked out when the mod was built) - so the icons know an
-- enemy by its kind too, whether or not Enemy Distance is on)
ENEMY.PATH_KINDS = {}
for k in string.gmatch([[09872e66d1276e1f d522fd4748d443a5 a478d36a62a861f4 c14e0e887e7d2106 aab438596f5e8fd9 1a7fcdff98c664b0 6b202392f4ab605e
  10081acef6163ef6 36aa99cce5e60146 dcf8e74212fbee3b f540ca9d9d4a422e 64090088502435dd 9e2e17f2ccccafdd d465d9c7f77a07cb
  960b48a421a3faaa ae63e525853d7044 db7139323c40ae6f 3d9c95bd03c0c7cf c626d2bb495a202d b2b3056bdf28e57b 9821303bd499cd62
  a71aafd82c6ebc92 a6a68d8af177f3a1 54e107dacf6929cb 846bc06c6b213a06 b16493b009eec762 f8131632aa867107 ef570293245a17c2
  00bcf8247a544cdc bc242702fb46b7e7 9926876b2375a1bb 2c1a7790c435fd67 a98f8b559c7993d8 78e1497571012c47 0adc9f9173ad8e1d
  44458a2c52b002fb da40bb347c7447f2 ac60e78435098c9d 965eae5a51acdd4a 67dc32dca4f02d33 604a794ec45bb820 e8f19a0aa958e46d
  20b9c7734daead65 453fe22c634eb30f cc188f0c80505c6c 905809a4c28d8a45 f22d027b37bef107]], '%x+') do ENEMY.PATH_KINDS[k] = true end
ENEMY.CFG = { list_every = 0.5, per_frame = 24, near = 1.0, cone = math.rad(3), range = 200, ahead = 4.0, keep = 1.0,
              max_units = 300, tau = 0.2, rate = 0.3 }
ENEMY.MECH_CONE = math.rad(8)
-- (0.5.41: enemy kinds that have no known asset path - Rupture / Spore Burst / captive variants, Behemoth, Hive
-- Guard, Alpha Commander, Factory Strider, Gunship, Stingray, jump-pack troopers, turrets and cannons... Unit kinds
-- (murmur64 of the path, what Unit.debug_name shows) from the game's own generated_entities.dl_bin (1.007.202): the
-- enemy entity list of SHODAN Stat Editor (GPL-3.0, github.com/SHODAN-HORAI/SHODAN-Stat-Editor), each entity
-- mapped to the unit it spawns. Dropships, warp ships, missiles, shields' force fields and flags are left out.
-- These are found by a slow scan of the world's units (a few hundred a frame, every 3 s), never by resource.)
ENEMY.EXTRA = {}
for k in string.gmatch([[a381a11c07d3eb94 cc7022fdd172089b ccae5264acd591b7 3aff5fd7d5450b99 0ab7b92b131c228c
  64ba5f030b114ec1 9f57782f00e6ed20 e2e62fdd39407fe3 0adc9f9173ad8e1d 44458a2c52b002fb 746a7f3beda32699 9f44121c554dae89
  33b3e0ce8d179eec 282eb766c1ffa6a1 c28b3482e73d1ea9 d7e2c78b1ef4a8e1 19e18b46ec55d94a 672f7da17f3ba34a b940c889d77f8219
  db964631be1cf501 72a83e49ced6db3d 5b968cd78f8bc7a0 f96257fcae258caa feb484ee972469f7 d37e8d120d2836e3 ef04cb84d097a497
  16023e554fee830e 49674794a165eda8 cecd6979cf7bb0f2 cd28a27a79be53d5 6293d7ab6e681855 f79cd8bb654397df a35207c6f2150806
  1baeef36a88ae579 a1f37bf2a40fbde4 be39e313a1e46bb9 843d18d4b5512b63 4e342031a9d5c4f9]], '%x+') do ENEMY.EXTRA[k] = true end
-- (0.5.42, the tester: mech guns lining up on destructible objectives too. SHODAN's "structure" list, same way:
-- fabricators (all kinds), bulk fabricator, command bunker and its parts, ammunition stockpile, MG / HMG
-- emplacements, grinder, stratagem jammer and convoy scrambler, spore spewer, spore lung, shrieker nest, eggs and
-- egg clusters, TCS support, gazers, cognitive disruptor. Left out: the larva / specimen container (a mission item),
-- barrels, rocks, ships, door shields.)
for k in string.gmatch([[a57ae2a703c02899 a2a86454f67fbc47 6e499c5c95b019fc 298c464f7f4261e3 485c04e03ccc969e
  b8fe3a0fe1a58465 a98f8b559c7993d8 2c1a7790c435fd67 d7abb6b791e48e16 cdb573e646581547 b29af893b9c188a9 aa28caf964d05500
  dd2dac48bc52d2be 095686275a113614 06d3c4720e642fc1 480445a33039ce5e 87dad37dd7c888da 0883366204e1ccc5 1448d494665d01a0
  3478839c3c9b6646 a83587cbff25c79e e405918464bcdb07 57db57121f3e7ed2]], '%x+') do ENEMY.EXTRA[k] = true end
-- (0.5.44: a83587cbff25c79e bug hole, e405918464bcdb07 the illegal broadcast's speakers - F11 by the tester)
-- (0.5.51: 57db57121f3e7ed2 the broadcast tower's round head - the tester's F11 on what they shoot at)
ENEMY.EXTRA['7d96c57604e61c3a'] = true   -- (1.0.5: a part of the illegal broadcast, F11 by the tester at 153 m)
ENEMY.extra, ENEMY.xscan, ENEMY.xnext = {}, nil, 0
ENEMY.SCENERY_MAX = 60
ENEMY.chars = setmetatable({}, { __mode = 'k' })           -- units that are characters (dead = no state machine)
ENEMY.CHAR_KINDS = {}
for k in string.gmatch([[a381a11c07d3eb94 cc7022fdd172089b ccae5264acd591b7 3aff5fd7d5450b99 0ab7b92b131c228c
  64ba5f030b114ec1 9f57782f00e6ed20 e2e62fdd39407fe3 0adc9f9173ad8e1d 44458a2c52b002fb 746a7f3beda32699 9f44121c554dae89
  33b3e0ce8d179eec c28b3482e73d1ea9 d7e2c78b1ef4a8e1 b940c889d77f8219 db964631be1cf501 72a83e49ced6db3d 5b968cd78f8bc7a0
  ef04cb84d097a497 f79cd8bb654397df a35207c6f2150806 1baeef36a88ae579 a1f37bf2a40fbde4 be39e313a1e46bb9]], '%x+') do
  ENEMY.CHAR_KINDS[k] = true
end
function ENEMY.scan_extra(w)
  if CLOCK.t < ENEMY.xnext then return end
  local s = ENEMY.xscan
  if not s then
    local units = try(SWorld.units, w)
    if type(units) ~= 'table' then ENEMY.xnext = CLOCK.t + 3 return end
    s = { units = units, i = 0, found = {}, kinds = {}, per = {} }
    ENEMY.xscan = s
  end
  local last = min(#s.units, s.i + 400)
  for i = s.i + 1, last do
    local u = s.units[i]
    local k = KINDS[u]
    if k == nil and try(SUnit.alive, u) == true then k = unit_kind(u) end
    if k and (ENEMY.EXTRA[k] or (LEARNED.aim[k] and not AIM_NEVER[k])) then
      s.found[#s.found + 1] = u; s.kinds[#s.found] = k
      if not ENEMY.EXTRA[k] then s.per[k] = (s.per[k] or 0) + 1 end
      if ENEMY.CHAR_KINDS[k] then ENEMY.chars[u] = true end
    end
  end
  s.i = last
  if last >= #s.units then
    -- (1.0.5: rocks and ground pieces taken with F11 by accident were lined up on all over the map - hundreds of
    -- them, never animated. A learned aim kind with more than ENEMY.SCENERY_MAX on the map is scenery: left out.)
    local drop = nil
    for k, n in pairs(s.per) do
      if n > ENEMY.SCENERY_MAX then
        drop = drop or {}; drop[k] = true
        ENEMY.scenery_said = ENEMY.scenery_said or {}
        if SET.diagnostics and not ENEMY.scenery_said[k] then
          ENEMY.scenery_said[k] = true
          log('enemy distance: %s is on this map %d times - scenery, not an aim target (F11 on it removes it for good)', k, n)
        end
      end
    end
    if drop then
      local kept = {}
      for j, u in ipairs(s.found) do if not drop[s.kinds[j]] then kept[#kept + 1] = u end end
      s.found = kept
    end
    ENEMY.extra, ENEMY.xscan, ENEMY.xnext = s.found, nil, CLOCK.t + 3
    if SET.diagnostics and #s.found > 0 and #s.found ~= (ENEMY.xsaid or 0) then
      ENEMY.xsaid = #s.found
      log('enemy distance: %d enemies of the extra kinds found', #s.found)
    end
  end
end
function ENEMY.refresh()
  if ENEMY.gen ~= W.gen then
    ENEMY.gen, ENEMY.list, ENEMY.cache, ENEMY.scan, ENEMY.d, ENEMY.unit = W.gen, {}, {}, 99, nil, nil
    ENEMY.extra, ENEMY.xscan, ENEMY.xnext = {}, nil, CLOCK.t + 1
  end
  local w = W.world
  if w and not on_ship() then ENEMY.scan_extra(w) end
  ENEMY.scan = ENEMY.scan + CLOCK.dt
  if ENEMY.scan < ENEMY.CFG.list_every then return end
  ENEMY.scan = 0
  local list, n = {}, 0
  if not w or on_ship() or not SWorld.units_by_resource then ENEMY.list = list; return end
  for _, p in ipairs(ENEMY.PATHS) do
    if try(SApp.can_get, 'unit', p) == true then
      local char = p:find('/cha_', 1, true) ~= nil
      for _, u in pairs(try(SWorld.units_by_resource, w, p) or {}) do
        if n >= ENEMY.CFG.max_units then break end
        n = n + 1; list[n] = u
        if char then ENEMY.chars[u] = true end
      end
    end
  end
  for _, u in ipairs(ENEMY.extra) do
    if n >= ENEMY.CFG.max_units then break end
    if ENEMY.cache[u] ~= false then n = n + 1; list[n] = u end
  end
  local cache, old = {}, ENEMY.cache
  for _, u in ipairs(list) do cache[u] = old[u] end
  ENEMY.list, ENEMY.cache = list, cache
end
-- (0.5.44, the tester: dead enemies were still lined up on. The log of 0.5.43 shows corpses without an animation state
-- machine (a burning dead warrior at 18:49:14 "layers none"). For characters (not structures, turrets or vehicles),
-- no state machine = dead: not lined up on. Checked again at each box reading.)
local function enemy_box(u)
  if try(SUnit.alive, u) ~= true then ENEMY.cache[u] = false; return nil end
  local dead = ENEMY.chars[u] and try(SUnit.has_animation_state_machine, u) ~= true
  local ok, pose, ext = pcall(SUnit.box, u)
  if not (ok and pose and ext) then return nil end
  local bx, by, bz = xyz(S.Matrix4x4.translation(pose))
  local ex, ey, ez = xyz(ext)
  if not (bx and ex) then return nil end
  local c = { x = bx, y = by, z = bz, r = math.sqrt(ex * ex + ey * ey + ez * ez), dead = dead }
  ENEMY.cache[u] = c
  return c, pose, ext
end
-- the distance (m, from the game camera along its line) to the enemy the game aims at, or nil
function ENEMY.distance(gx, gy, gz, fx, fy, fz, box_only, cone)
  if not (SET.enemy_dist and S.Math and S.Math.ray_box_intersection and SUnit.box) then return nil end
  ENEMY.refresh()
  local C, list = ENEMY.CFG, ENEMY.list
  local count = #list
  if count == 0 then return nil end
  local budget = min(count, C.per_frame)
  for i = 1, count do                                  -- new ones first
    if budget == 0 then break end
    if ENEMY.cache[list[i]] == nil then budget = budget - 1; enemy_box(list[i]) end
  end
  for _ = 1, budget do
    ENEMY.rr = ENEMY.rr % count + 1
    local u = list[ENEMY.rr]
    if ENEMY.cache[u] ~= false then enemy_box(u) end
  end
  local hit_t, hit_u, cone_a, cone_t, cone_u
  for i = 1, count do
    local u = list[i]
    local c = ENEMY.cache[u]
    if c and not c.dead then
      local qx, qy, qz = c.x - gx, c.y - gy, c.z - gz
      local along = qx * fx + qy * fy + qz * fz
      if along > C.ahead - c.r and along < C.range then
        local perp = math.sqrt(max(0, qx * qx + qy * qy + qz * qz - along * along))
        if perp < c.r + C.near then
          local c2, pose, ext = enemy_box(u)
          if c2 and not c2.dead then
            local ok, t = pcall(S.Math.ray_box_intersection, Vec(gx, gy, gz), Vec(fx, fy, fz), pose, ext)
            if ok and type(t) == 'number' and t >= C.ahead and (not hit_t or t < hit_t) then hit_t, hit_u = t, u end
            c = c2
            qx, qy, qz = c.x - gx, c.y - gy, c.z - gz
            along = qx * fx + qy * fy + qz * fz
            perp = math.sqrt(max(0, qx * qx + qy * qy + qz * qz - along * along))
          end
        end
        if along > C.ahead then
          local a = math.atan2(perp, along)
          if a < (cone or C.cone) and (not cone_a or a < cone_a) then cone_a, cone_t, cone_u = a, along, u end
        end
      end
    end
  end
  if box_only then cone_t, cone_u = nil, nil end
  local t, u = hit_t or cone_t, hit_u or cone_u
  if SET.diagnostics and u and not same(u, ENEMY.unit) then
    -- (0.5.43, the tester: dead enemies are still lined up on. Their animation layers are logged with each new
    -- target, to see whether a dead one can be told apart)
    local st = { false }
    if try(SUnit.has_animation_state_machine, u) == true then st = { pcall(SUnit.animation_get_state, u) } end
    local ls = {}
    if st[1] then for i = 2, min(#st, 24) do ls[#ls + 1] = tostring(st[i]) end end
    log('enemy distance: %.1f m (%s, %d enemies listed; %s, layers %s)', t, hit_t and 'on its box' or fmt('within %.0f deg', math.deg(cone or ENEMY.CFG.cone)), count,
      tostring(unit_kind(u)), #ls > 0 and table.concat(ls, ' ') or 'none')
  end
  ENEMY.unit = u
  return t
end
-- Enemy Distance on top of any alignment: an enemy on the aim line wins (eased in 1 / d: near changes quick, far ones
-- barely move); none for Enemy Keep, then the alignment's own distance takes over from where the view is.
-- one step from cur toward want, eased in 1 / d (tau 0.2 s, at most 0.3 (1/m)/s)
-- (1.1.1 fifth test, the tester: the Mech Moving Reticle faster - fast = about 3x the normal ease)
function ENEMY.ease(cur, want, slow, fast)
  local C = ENEMY.CFG
  local k, kw = 1 / max(1, cur), 1 / max(1, want)
  local step = (kw - k) * (1 - exp(-CLOCK.dt / (slow and 0.6 or (fast and 0.06 or C.tau))))
  local cap = (slow and 0.1 or (fast and 1.0 or C.rate)) * CLOCK.dt
  k = k + max(-cap, min(cap, step))
  return 1 / k
end
-- the enemy distance to line up at (kept 1 s after losing it), or nil
-- (0.5.41, the tester: never nearer than Weapon Only: Nearest (10 m) - enemies close by swung the view about)
-- (0.5.41, Near Walls First: the mod cannot see walls, so an enemy behind a rock still counted. When the gun has
-- clearly measured something near - under 12 m (25 m from 1.1.1), steadily for 0.25 s, and well short of the enemy - that wins.)
function ENEMY.target(gx, gy, gz, fx, fy, fz, seat, cone)
  local t0 = PERF.now()
  local t = ENEMY.distance(gx, gy, gz, fx, fy, fz, seat, cone)
  PERF.enemy = PERF.enemy + (PERF.now() - t0)
  if t then
    t = max(SET.weapon_min or 10, t)
    local raw = VIEW.wd_near
    if SET.enemy_wall ~= false and raw and CLOCK.t - raw.last < 0.6 and CLOCK.t - raw.since >= 0.25 and raw.d < 0.6 * t then
      if not ENEMY.wall_said and SET.diagnostics then log('enemy distance: something %.1f m away is in front of the enemy (%.0f m): the near distance wins', raw.d, t) end
      ENEMY.wall_said = true
      ENEMY.d = nil
      return nil
    end
    ENEMY.wall_said = nil
    ENEMY.d, ENEMY.at = t, CLOCK.t
  elseif ENEMY.d and CLOCK.t - ENEMY.at > ENEMY.CFG.keep then ENEMY.d = nil end
  return ENEMY.d
end
-- the alignment's state that the weapon modes keep (an enemy in the sights must not move it)
local WD_KEYS = { 'align_d', 'wd_target', 'wd_gl', 'wd_cand', 'wd_step', 'wd_sig' }
-- (0.5.41, the tester: when the enemy is lost, go on from the nearest of the fixed ranges, not from wherever the
-- enemy was)
local function range_of(d, mn) return d < 15.8 and mn or (d < 37 and 25 or (d < 70 and 50 or 100)) end
function VIEW.align_distance(gx, gy, gz, fx, fy, fz, feet_z)
  local wmode = SET.align == 4 or SET.align == 5 or SET.align == 6
  if SET.align and SET.align >= 2 and SET.enemy_dist and not VIEW.wd_noread then
    local et = ENEMY.target(gx, gy, gz, fx, fy, fz)
    if et then
      if wmode then
        -- (the gun keeps being read - Near Walls First needs it - but the view's own distance stays put)
        local keep = {}
        for i, key in ipairs(WD_KEYS) do keep[i] = VIEW[key] end
        local far_ = SET.align == 4 and SET.align_dist or 100
        pcall(VIEW.weapon_distance, gx, gy, gz, fx, fy, fz, far_, SET.align ~= 4, feet_z)
        for i, key in ipairs(WD_KEYS) do VIEW[key] = keep[i] end
      end
      local cur = ENEMY.ease(VIEW.align_d or et, et)
      VIEW.align_d, VIEW.wd_target, VIEW.wd_gl, VIEW.wd_cand = cur, cur, nil, nil
      ENEMY.held = true
      return cur
    end
    if ENEMY.held then
      ENEMY.held = false
      local cur = VIEW.align_d
      if cur and (SET.align == 5 or SET.align == 6) and SET.weapon_three then
        local mn = SET.weapon_min or 10
        local r = range_of(cur, mn)
        VIEW.wd_step, VIEW.wd_target, VIEW.wd_gl, VIEW.wd_cand = r, r, nil, nil
        if SET.diagnostics then log('enemy distance: lost the enemy at %.1f m: on to %d m', cur, r) end
      elseif cur and SET.align == 2 then
        ENEMY.back = cur
      end
    end
  end
  local far = SET.align_dist
  local d = far
  if SET.align == 4 then return VIEW.weapon_distance(gx, gy, gz, fx, fy, fz, far, false, feet_z) end
  -- (Weapon only: no fixed distance - far away means 100 m, and without a reading the last one is kept)
  if SET.align == 5 or SET.align == 6 then return VIEW.weapon_distance(gx, gy, gz, fx, fy, fz, 100, true, feet_z) end
  -- (0.5.41: Fixed eases back from the enemy's distance instead of jumping)
  if SET.align == 2 and ENEMY.back then
    ENEMY.back = ENEMY.ease(ENEMY.back, far)
    if abs(ENEMY.back - far) < 0.01 * far then ENEMY.back = nil else VIEW.align_d = ENEMY.back return ENEMY.back end
  end
  if SET.align < 3 or not feet_z then return far end
  if fz < -0.03 then d = max(1.2, min(far, (gz - feet_z) / -fz)) end
  local cur = VIEW.align_d or d
  -- glide in log space (fast toward near things, so a pile at your feet lines up at once)
  local rate = d < cur and 14 or 6
  local a = 1 - exp(-rate * CLOCK.dt)
  cur = exp(lerp(math.log(cur), math.log(d), a))
  VIEW.align_d = cur
  return cur
end

-- backward movement: when your Helldiver faces away from the camera and runs back, slide the camera forward
local BACK = { depth = 0.39, extra = 0.15, speed = 4.0, away = -0.15, forward = 0.45, min_speed = 1.8 }
function VIEW.back_shift(me, px, py, pz, hfx, hfy, aiming, kind)
  if not SET.back_shift or kind ~= 'foot' then VIEW.back, VIEW.back_on, VIEW.motion = 0, false, nil return px, py, pz end
  local rx, ry, rz, bfx, bfy = body_frame(me)
  if not rx then return px, py, pz end
  local facing = bfx * hfx + bfy * hfy
  local m, speed = VIEW.motion, nil
  if m and CLOCK.t - m.t > 0.02 and CLOCK.t - m.t < 0.3 then speed = ((rx - m.x) * hfx + (ry - m.y) * hfy) / (CLOCK.t - m.t) end
  if not m or CLOCK.t - m.t > 0.02 then VIEW.motion = { x = rx, y = ry, t = CLOCK.t } end
  -- (1.0.4, a player via the tester's clips: prone after a backward dive the view showed only your legs - the dive is
  -- fast backward movement, the shift came on and stayed on while you lay there, 0.6 m past your head. Never prone.)
  local l4 = not ANIM.failed and ANIM.l[4] or nil
  local prone = l4 == 18 or l4 == 41 or l4 == 53
  if aiming or prone then
    VIEW.back_on = false
  elseif not VIEW.back_on then
    VIEW.back_on = facing < BACK.away and speed ~= nil and speed < -BACK.min_speed
  elseif facing > BACK.forward then
    VIEW.back_on = false
  end
  local along = (px - rx) * hfx + (py - ry) * hfy
  local clear = BACK.depth + SET.forward / 100
  local want = VIEW.back_on and min(clear + BACK.extra, max(0, clear - along)) or 0
  local step = BACK.speed * CLOCK.dt
  if want > VIEW.back then VIEW.back = min(want, VIEW.back + step) else VIEW.back = max(want, VIEW.back - step) end
  return px + hfx * VIEW.back, py + hfy * VIEW.back, pz
end

local DIAG = { next = 0, m = {} }
-- Aim probe (Diagnostic Log only): does your Helldiver's animation keep an aim target (the point the upper body and
-- the weapon turn toward)? If it does, that is where the game aims, walls and dunes included, which the mod can
-- only guess today. Only names are asked about (has_...), nothing is called with a guessed index.
local AIMP = { unit = nil, targets = {}, vars = {} }
local AIMP_TARGETS = { 'aim_target', 'aim_constraint_target', 'aim', 'aim_at', 'aim_position', 'aim_ik_target',
  'ik_aim_target', 'weapon_target', 'weapon_aim_target', 'spine_aim_target', 'upper_body_aim_target', 'look_at',
  'look_at_target', 'lookat', 'lookat_target', 'look_target', 'head_look_target', 'head_target', 'target' }
local AIMP_VARS = { 'aim_pitch', 'aim_yaw', 'aim_x', 'aim_y', 'aim_direction', 'aim_distance', 'aim_dist', 'aim_range',
  'aim_weight', 'aim_angle', 'aim_up', 'aim_vertical', 'aim_horizontal', 'aim_elevation', 'look_pitch', 'look_yaw' }
function AIMP.frame(me, wx, wy, wz, fx, fy, fz)
  if not same(AIMP.unit, me) then
    AIMP.unit, AIMP.targets, AIMP.vars = me, {}, {}
    local found = {}
    for _, name in ipairs(AIMP_TARGETS) do
      if try(SUnit.animation_has_constraint_target, me, name) == true then
        local i = try(SUnit.animation_find_constraint_target, me, name)
        if i ~= nil then AIMP.targets[#AIMP.targets + 1] = { name = name, i = i }; found[#found + 1] = 'target ' .. name end
      end
    end
    for _, name in ipairs(AIMP_VARS) do
      if try(SUnit.animation_has_variable, me, name) == true then
        local i = try(SUnit.animation_find_variable, me, name)
        if i ~= nil then AIMP.vars[#AIMP.vars + 1] = { name = name, i = i }; found[#found + 1] = 'variable ' .. name end
      end
    end
    log('aim probe: %s', #found > 0 and table.concat(found, ', ') or 'none of the names tried exist')
  end
  if #AIMP.targets == 0 and #AIMP.vars == 0 then return end
  local parts = {}
  for _, t in ipairs(AIMP.targets) do
    local x, y, z = xyz(try(SUnit.animation_get_constraint_target, me, t.i))
    if x then
      local d = dist(x, y, z, wx, wy, wz)
      local c = d > 1e-3 and ((x - wx) * fx + (y - wy) * fy + (z - wz) * fz) / d or 0
      local rx0, ry0, rz0 = root_xyz(me)
      parts[#parts + 1] = fmt('%s %.1f m from the game camera, %.1f deg off its line (raw %.2f %.2f %.2f; from your feet %.2f %.2f %.2f)',
        t.name, d, math.deg(math.acos(max(-1, min(1, c)))), x, y, z, x - (rx0 or 0), y - (ry0 or 0), z - (rz0 or 0))
    end
  end
  for _, v in ipairs(AIMP.vars) do
    local val = try(SUnit.animation_get_variable, me, v.i)
    if type(val) == 'number' then parts[#parts + 1] = fmt('%s %.3f', v.name, val) end
  end
  if #parts > 0 then log('aim probe (%s, camera at %.1f %.1f %.1f looking %.2f %.2f %.2f): %s', aiming_now() and 'aiming' or 'hip',
    wx, wy, wz, fx, fy, fz, table.concat(parts, '; ')) end
end
-- Diagnostics: where the game's own camera sits relative to your head (right / up / back, in metres, along where
-- it looks), its pitch and FOV, averaged over a second, separately for hip and aiming, standing and moving.
-- These are the numbers to look for in the game's data files.
function VIEW.measure(me, wx, wy, wz, fx, fy, fz, hx, hy, hz, kind, cam)
  if kind ~= 'foot' then return end
  local hl = sqrt(fx * fx + fy * fy)
  if hl < 1e-3 then return end
  local hfx, hfy = fx / hl, fy / hl
  local dx, dy, dz = wx - hx, wy - hy, wz - hz
  local right, back = dx * hfy - dy * hfx, -(dx * hfx + dy * hfy)
  local rx, ry, rz = root_xyz(me)
  local fov = VIEW.fov_game or try(SCam.vertical_fov, cam)
  local key = (aiming_now() and 'aim' or 'hip') .. ((ME.speed or 0) > 1 and ' moving' or ' standing')
  local m = DIAG.m[key]
  if not m then m = { n = 0, r = 0, u = 0, b = 0, p = 0, f = 0, h = 0, t = CLOCK.t }; DIAG.m[key] = m end
  m.n, m.r, m.u, m.b = m.n + 1, m.r + right, m.u + dz, m.b + back
  m.p, m.f = m.p + math.deg(math.asin(max(-1, min(1, fz)))), m.f + math.deg(fov or 0)
  m.h = m.h + (rz and hz - rz or 0)
  if CLOCK.t - m.t >= 5 then      -- (1.0.4: was every second - the log's second biggest share)
    log('camera (%s): right %.3f up %.3f back %.3f m from the head, distance %.3f, pitch %.1f, vertical FOV %.2f deg, head %.3f m above feet',
      key, m.r / m.n, m.u / m.n, m.b / m.n, dist(0, 0, 0, m.r / m.n, m.u / m.n, m.b / m.n), m.p / m.n, m.f / m.n, m.h / m.n)
    DIAG.m[key] = nil
  end
end
-- looking around from your Pelican seat: the mouse (its "mouse" axis: movement since the last frame) and the right stick
local LOOK = { mouse = nil, yaw_max = rad(100), pitch_max = rad(60), mouse_k = 0.0025, stick_k = 2.2 }
function VIEW.seat_look()
  local Mo = S.Mouse
  if LOOK.mouse == nil then
    LOOK.mouse = false
    if Mo then
      for _, name in ipairs({ 'mouse', 'delta', 'mouse_delta' }) do
        local id = try(Mo.axis_index, name)
        if type(id) == 'number' and id >= 0 then LOOK.mouse = id break end
      end
    end
    log('Pelican seat: mouse look %s', LOOK.mouse and ('on (mouse axis ' .. LOOK.mouse .. ')') or 'not available (no mouse axis found)')
  end
  local dyaw, dpitch = 0, 0
  if LOOK.mouse then
    local dx, dy = xyz(try(Mo.axis, LOOK.mouse))
    if finite(dx) and finite(dy) and abs(dx) < 2000 and abs(dy) < 2000 then
      dyaw, dpitch = -dx * LOOK.mouse_k, -dy * LOOK.mouse_k
    end
  end
  local P, n = PAD.device()
  if P then
    local sx, sy = PAD.stick(P, n, 'rs')
    if finite(sx) and finite(sy) then
      if abs(sx) > 0.15 then dyaw = dyaw - sx * LOOK.stick_k * CLOCK.dt end
      if abs(sy) > 0.15 then dpitch = dpitch + sy * LOOK.stick_k * 0.8 * CLOCK.dt end
    end
  end
  VIEW.look_yaw = max(-LOOK.yaw_max, min(LOOK.yaw_max, (VIEW.look_yaw or 0) + dyaw))
  VIEW.look_pitch = max(-LOOK.pitch_max, min(LOOK.pitch_max, (VIEW.look_pitch or 0) + dpitch))
end
-- (1.0.7: the mech health probe moved to the Mech HUD mod - its Diagnostic Log writes the mech's fields now)

-- (1.0.5) BREAK-ACTION SHOTGUN FLICKER PROBE, Diagnostic Log only, while it is in your hands. The tester: it flickers
-- in first person with every Hide Gear setting (so not the mod hiding it), its shadow always stays, and never while
-- held high (looking at the sky) or reloading. The game may hide a weapon its own (third-person) camera comes too
-- close to - near rocks that camera is pulled in. Every 0.25 s: how far the game's camera and the view are from the
-- gun's box (0 = inside it), the pitch, and how far the game's camera is from your head.
local BASP = { next = 0 }
local function box_gap(px, py, pz, pose, ext)
  local cx, cy, cz = xyz(try(Mat.translation, pose))
  local fx, fy, fz = xyz(try(Mat.forward, pose))
  if not cx then return -1, -1 end
  if not fx then fx, fy, fz = 0, 1, 0 end
  local rx, ry, rz = xyz(try(Mat.right, pose))
  local ux, uy, uz = xyz(try(Mat.up, pose))
  if not rx then                                   -- (derived when the engine has no right / up)
    local l = sqrt(fx * fx + fy * fy); if l < 1e-6 then l = 1e-6 end
    rx, ry, rz = fy / l, -fx / l, 0
    ux, uy, uz = ry * fz - rz * fy, rz * fx - rx * fz, rx * fy - ry * fx
  end
  local ex, ey, ez = xyz(ext)
  local dx, dy, dz = px - cx, py - cy, pz - cz
  local a = max(0, abs(dx * rx + dy * ry + dz * rz) - ex)
  local b = max(0, abs(dx * fx + dy * fy + dz * fz) - ey)
  local c = max(0, abs(dx * ux + dy * uy + dz * uz) - ez)
  return sqrt(a * a + b * b + c * c), sqrt(dx * dx + dy * dy + dz * dz)
end
-- (1.0.6: the 1.0.5 LOD probe and Shotgun Detail Lock called the LOD-object and mesh-by-index functions with
-- guessed arguments - the game crashed the moment the tester picked the shotgun up. Removed; never call engine functions
-- whose arguments the game's own scripts do not show.)
function BASP.frame(fz, hx, hy, hz)
  local g = HIDE.gear
  local u = g and g.held_u and g.held_kind == '52071f49263415e4' and g.held_u or nil
  if not u then BASP.on = nil return end
  if not SET.diagnostics then return end
  if CLOCK.t < BASP.next then return end
  BASP.next = CLOCK.t + 0.25
  local ok, pose, ext = pcall(SUnit.box, g.held_u)
  if not (ok and pose and ext) then return end
  local gm, wr = VIEW.game, VIEW.written
  if not gm then return end
  local g_gap, g_c = box_gap(gm[1], gm[2], gm[3], pose, ext)
  local v_gap, v_c = nil, nil
  if wr and VIEW.active then v_gap, v_c = box_gap(wr[1], wr[2], wr[3], pose, ext) end
  if not BASP.on then BASP.on = true; log('shotgun probe: break-action shotgun in your hands - every 0.25 s while it is') end
  log('shotgun probe: game camera %.2f m from its box (%.2f from its centre), view %s, pitch %.0f, game camera %.2f m from your head',
    g_gap, g_c, v_gap and fmt('%.2f m (%.2f)', v_gap, v_c) or 'not first person', math.deg(math.asin(max(-1, min(1, fz)))),
    hx and dist(gm[1], gm[2], gm[3], hx, hy, hz) or -1)
end

function VIEW.frame()
  local cam = CAM.cam
  -- (1.0.8, noradcomm's crashes: 14 of ~20 launches ended on the ship right after "a menu with a preview" - the last
  -- one at the war table as the mission started: the walk-in's cameras came and went, one was refused as removed, the
  -- next was read and the game crashed. A camera showing a menu is now left alone completely - no call on it at all;
  -- only the world's view position (a World call) says when the game shows something else, and then the camera is
  -- looked for again after 2 s, once the walk-in / launch has settled.)
  if cam and VIEW.menu_cam and same(cam, VIEW.menu_cam) and CLOCK.t >= (VIEW.menu_fov_t or 0) then
    -- (the Warbond / armoury preview gives the same camera its normal FOV back: that one call, 4 times a second)
    VIEW.menu_fov_t = CLOCK.t + 0.25
    local gf = try(SCam.vertical_fov, cam)
    if not finite(gf) or gf >= rad(48) then VIEW.menu_cam, VIEW.menu_pos = nil, nil end
  end
  if cam and VIEW.menu_cam and same(cam, VIEW.menu_cam) then
    local vx, vy, vz = nil, nil, nil
    local vp = W.world and try(SWorld.debug_camera_pose, W.world)
    if vp then vx, vy, vz = xyz(try(Mat.translation, vp)) end
    local m = VIEW.menu_pos
    if vx and m and dist(vx, vy, vz, m[1], m[2], m[3]) > 1 then
      VIEW.menu_off = VIEW.menu_off or CLOCK.t
      if CLOCK.t - VIEW.menu_off > 0.5 then
        -- (only once a launch: the eighth test's log had every menu on the first ship take the quick way)
        local quick = SHIP.yes and W.wid == VIEW.first_ship_wid and not VIEW.used_terminal and not VIEW.quick_used
        if quick then VIEW.quick_used = true end
        log('the narrow camera is not the one the game shows any more (the walk-in): finding the camera again in %s',
          quick and '0.5 s (the game-start walk-in)' or '2 s')
        VIEW.menu_off, VIEW.menu_cam, VIEW.menu_pos = nil, nil, nil
        CAM.cam, CAM.unit, CAM.scan, CAM.cands, CAM.next_scan = nil, nil, nil, nil, CLOCK.t + (quick and 0.5 or 2)
        VIEW.status = 'looking for the game camera'
      end
    else
      VIEW.menu_off = nil
    end
    return
  end
  VIEW.menu_cam, VIEW.menu_pos, VIEW.menu_fov_t = nil, nil, nil
  local wx, wy, wz
  if cam then wx, wy, wz = xyz(try(SCam.world_position, cam)) end
  if not wx then
    if cam then VIEW.release(nil) end
    CAM.cam = nil
    VIEW.status = 'looking for the game camera'
    find_camera()
    return
  end
  SHIP.step()
  local enabled = HOST.enabled()
  -- a camera attached to something (a scope's first person view) is the game's
  local ok_root = camera_ok(cam, CAM.unit)
  if not ok_root then
    if VIEW.active then return VIEW.scope(cam) end
    VIEW.status = 'game camera (scope)'
    return VIEW.release(cam)
  end
  if VIEW.scoped then
    VIEW.scoped = false
    TORSO.scope_end()
    HIDE.recheck()
    if SET.diagnostics then log('scope view ended: first person straight back') end
  end
  -- the game's own pose this frame (if the game did not move the camera since our write, keep its last own pose)
  local pose = try(SCam.world_pose, cam)
  local fx, fy, fz = 0, 1, 0
  if pose then fx, fy, fz = xyz(try(Mat.forward, pose)) end
  if not fx then fx, fy, fz = 0, 1, 0 end
  -- a pose that is not a real one (not a number, a zero direction) is never used or passed on
  local fl = finite(fx) and finite(fy) and finite(fz) and sqrt(fx * fx + fy * fy + fz * fz) or 0
  if not (finite(wx) and finite(wy) and finite(wz)) or fl < 0.5 or fl > 1.5 then
    log_once('bad_pose_' .. W.gen, 'the game camera pose is not usable this frame: first person waits')
    VIEW.status = 'waiting for the game camera'
    return VIEW.release(cam)
  end
  local stale = VIEW.written and dist(wx, wy, wz, VIEW.written[1], VIEW.written[2], VIEW.written[3]) < 1e-4
  if stale and VIEW.game then
    wx, wy, wz, fx, fy, fz = VIEW.game[1], VIEW.game[2], VIEW.game[3], VIEW.game[4], VIEW.game[5], VIEW.game[6]
  else
    VIEW.game = { wx, wy, wz, fx, fy, fz }
  end
  -- a sudden swing of the game camera (more than 60 degrees in one frame: a crash, a ragdoll) is not followed for
  -- up to 0.4 s, so a vehicle crash does not spin the view around to face you
  local held = VIEW.held_fwd
  local real_fx, real_fy, real_fz = fx, fy, fz
  if held and CLOCK.t < VIEW.held_until then
    if held[1] * fx + held[2] * fy + held[3] * fz < 0.7 then fx, fy, fz = held[1], held[2], held[3] else VIEW.held_fwd = nil end
  else
    VIEW.held_fwd = nil
    local pf = VIEW.prev_fwd
    if pf and VIEW.w > 0 and not VIEW.seat and not VIEW.cut_hold and pf[1] * fx + pf[2] * fy + pf[3] * fz < 0.5 then
      VIEW.held_fwd, VIEW.held_until = pf, CLOCK.t + 0.4
      VIEW.swings = VIEW.swings or {}
      table.insert(VIEW.swings, CLOCK.t)
      while #VIEW.swings > 0 and CLOCK.t - VIEW.swings[1] > 3 do table.remove(VIEW.swings, 1) end
      if #VIEW.swings >= 4 then
        log('the game camera keeps flipping (%d swings in 3 s): giving the camera back and finding it again', #VIEW.swings)
        VIEW.swings = {}
        VIEW.release(cam)
        CAM.cam, CAM.unit, CAM.scan, CAM.next_scan = nil, nil, nil, CLOCK.t + 1
        return
      end
      fx, fy, fz = pf[1], pf[2], pf[3]
      if SET.diagnostics then log('game camera swung suddenly: holding the view for 0.4 s') end
    end
  end
  VIEW.prev_fwd = { real_fx, real_fy, real_fz }   -- the game's own, so a hold ends when its time is up
  -- camera speed (for picking your Helldiver while moving fast)
  local t = ME.cam_track
  if t and CLOCK.t - t.t >= 0.1 then
    ME.speed = CLOCK.t - t.t <= 0.5 and dist(wx, wy, wz, t.x, t.y, t.z) / (CLOCK.t - t.t) or 0
    t = nil
  end
  if not t then ME.cam_track = { x = wx, y = wy, z = wz, t = CLOCK.t } end

  -- the Destroyer's menus with a character preview (Warbonds, Superstore, armoury: a narrow FOV): the game camera, and
  -- no picking - the preview is a copy of your Helldiver
  if SHIP.yes then
    -- (1.1.1 seventh test: the game-start walk-in - the first Destroyer of the launch, before the war table - waits
    -- 0.5 s, not 2, before finding the camera again; the crashes the 2 s guards against came after the war table or
    -- joining someone, both later than this)
    if VIEW.first_ship_wid == nil then VIEW.first_ship_wid = W.wid end
    -- (any terminal: the eighth test's log has the war table / armoury as layer 9 = 223)
    if ANIM.l and (ANIM.l[9] == 223 or ANIM.l[14] == 223) then VIEW.used_terminal = true end
    local gf = try(SCam.vertical_fov, cam)
    if finite(gf) and not (VIEW.fov_written and abs(gf - VIEW.fov_written) < 1e-5) and gf < rad(48) then
      if VIEW.status ~= 'game camera (menu)' then log('a menu with a preview (FOV %.0f): game camera', math.deg(gf)) end
      VIEW.status = 'game camera (menu)'
      VIEW.menu_t = CLOCK.t
      if ME.unit then VIEW.release(cam); ME.unit, ME.head = nil, nil end
      VIEW.release(cam)
      VIEW.menu_cam, VIEW.menu_pos, VIEW.menu_off = cam, { wx, wy, wz }, nil   -- (1.0.8: hands off from here)
      do return end
      -- (0.2.4: the walk-in's own camera keeps its narrow FOV after the game has gone back to its normal camera, so
      -- the mod sat in "menu" until a reset. A menu is shown through this camera; once the game's view is somewhere
      -- else for 0.5 s, this is the wrong camera: find it again.)
      -- (1.0.1: for a camera found any way - under Chef a menu-preview camera was once taken as "sitting behind your
      -- Helldiver" and the mod stayed in "menu" on the ship)
      do
        local vp = try(SWorld.debug_camera_pose, W.world)
        local vx, vy, vz = nil, nil, nil
        if vp then vx, vy, vz = xyz(try(Mat.translation, vp)) end
        if vx and dist(vx, vy, vz, wx, wy, wz) > 1 then
          VIEW.menu_off = VIEW.menu_off or CLOCK.t
          if CLOCK.t - VIEW.menu_off > 0.5 then
            log('the narrow camera is not the one the game shows any more (the walk-in): finding the camera again')
            VIEW.menu_off = nil
            VIEW.release(cam)
            CAM.cam, CAM.unit, CAM.scan, CAM.next_scan = nil, nil, nil, CLOCK.t + 0.2
            return
          end
        else
          VIEW.menu_off = nil
        end
      end
      return VIEW.release(cam)
    end
  end
  VIEW.menu_off = nil
  -- your Helldiver
  -- (0.5.28: leaving a mission early the game simply removes your Helldiver - 0.5.27 still took that for going down
  -- and waited 45 s for a reinforcement. Going down shows in the animation first ('dead' below); a Helldiver that
  -- just vanished is gone, not down, and is looked for again at once.)
  if ME.unit and try(SUnit.alive, ME.unit) ~= true then VIEW.release(cam); lose_me('gone') end
  if not ME.unit then
    -- (1.1.1: with Reticle In Third Person your Helldiver is still found with first person off, for the reticle)
    if not enabled and not MARK.tp_on() then DEATH.stop('first person turned off'); VIEW.status = 'off' return VIEW.release(cam) end
    if not find_me(wx, wy, wz, fx, fy, fz, aiming_now()) then
      VIEW.status = ME.gate and 'waiting for your reinforcement' or 'looking for your Helldiver'
      if DEATH.frame(cam) then return end
      -- no Helldiver for 8 s with this camera (and not waiting to reinforce): it is the wrong camera, look again
      -- (0.4.9: the 8 s counted from before the camera was found, and a camera just found was dropped at once)
      ME.miss_since = max(ME.miss_since or CLOCK.t, CAM.found_t or 0)
      if not ME.gate and CLOCK.t - ME.miss_since > 8 then
        -- (1.0.1: on a loading screen there is no Helldiver anywhere - that is no fault of the camera, and banning it
        -- banned the ship's own camera under Chef, which keeps the world into the ship. Only a world with a
        -- Helldiver in it can show that this camera is the wrong one.)
        local any = false
        for _, u in pairs(try(SWorld.units_by_resource, W.world, HELLDIVER_RESOURCE) or {}) do
          if try(SUnit.alive, u) == true then any = true break end
        end
        ME.miss_since = nil
        if any then
          log('no Helldiver in front of this camera for 8 s: finding the camera again')
          VIEW.release(cam)
          CAM.bad_cam = cam
          CAM.cam, CAM.unit, CAM.scan, CAM.next_scan = nil, nil, nil, CLOCK.t + 0.5
          CAM.force_watch = true
          return
        end
      end
      return VIEW.release(cam)
    end
  end
  ME.miss_since = nil
  if DEATH.on then DEATH.stop('your Helldiver is back') end
  local me, node = ME.unit, ME.head
  local hx, hy, hz = xyz(try(SUnit.world_position, me, node))
  if hz then ME.last_z = hz end
  if not hx then VIEW.release(cam); return lose_me('gone') end
  HIDE.cape_frame(me, node)
  local kind = classify(me)
  if kind == 'foot' and ((SET.on_death or 1) == 3 or SET.rag_view) then DEATH.learn(me, node) end
  VIEW.far = dist(wx, wy, wz, hx, hy, hz)
  if not stale and kind == 'foot' and not confirm_me(me, wx, wy, wz, fx, fy, hx, hy, hz, aiming_now()) then
    VIEW.release(cam)
    return lose_me('the camera does not follow it')
  end
  VIEW.kind = kind
  -- (0.5.29, the tester: in a hellpod look where your Helldiver faces, not where the camera looked before getting in)
  if kind == 'hellpod' then
    local _, _, _, bx_, by_ = body_frame(me)
    if bx_ then fx, fy, fz = bx_, by_, 0 end
  end
  -- (never in a seat: the units around you are the vehicle's, and measuring a mech's parts crashed 0.4.6)
  -- (0.5.44, the tester: learning on pickup off by default - the game data names nearly every pickup now)
  -- (0.5.52: Icons: Learn On Pickup removed from the menus; SET.icons_learn is only ever set by the tests)
  if SET.icons > 1 and SET.icons_learn and kind ~= 'dead' and not SHIP.yes and not in_vehicle(kind) and kind ~= 'pelican' then
    local rx, ry, rz = root_xyz(me)
    if rx then local t0 = PERF.now(); MARK.learn(me, rx, ry, rz); PERF.add('learn', t0) end
  end
  if SET.diagnostics and kind == 'foot' then
    local ok, err = pcall(BASP.frame, real_fz or fz, hx, hy, hz)
    if not ok then log_once('basp_err', 'shotgun probe: error %s', tostring(err)); BASP.next = CLOCK.t + 5 end
  end
  if kind == 'dead' then VIEW.release(cam); VIEW.status = 'down'; if enabled then DEATH.start(me, node) end; return lose_me('down') end
  if SET.diagnostics and not stale then VIEW.measure(me, wx, wy, wz, fx, fy, fz, hx, hy, hz, kind, cam) end

  -- want first person?
  local want = enabled and not game_camera_for(kind)
  local far = dist(wx, wy, wz, hx, hy, hz)
  -- the Pelican: the game cuts to its outside shots as soon as you sit down. While it is still on the ground you stay
  -- in your seat (the mouse or right stick looks around, the mod turns the view itself: the game's shot does not
  -- follow the mouse); once it lifts off (your seat has moved 2.5 m) the game camera takes over for the flight
  -- (0.2.4 stayed inside, and the cabin lost detail as the game's camera flew away from it).
  if kind ~= 'pelican' then VIEW.seat, VIEW.seat_gone, VIEW.seat_motion, VIEW.pel_t = false, false, nil, nil
  else VIEW.pel_t = VIEW.pel_t or CLOCK.t end
  -- (at least 5 s of first person once aboard, even alone when it leaves at once)
  local pel_early = kind == 'pelican' and CLOCK.t - (VIEW.pel_t or CLOCK.t) < 5
  if kind == 'pelican' and not VIEW.seat and not VIEW.seat_gone then
    local gf = try(SCam.vertical_fov, cam)
    if not finite(gf) or (VIEW.fov_written and abs(gf - VIEW.fov_written) < 1e-5) then gf = VIEW.fov_game end
    -- (0.3.1: alone, the game cuts outside while you are still walking to your seat, facing out the back: that
    -- flash is gone. The seat view starts once you sit still in state 90; until then the game camera.)
    local rx0, ry0, rz0 = root_xyz(me)
    local sm = VIEW.seat_motion
    if rx0 and (not sm or dist(rx0, ry0, rz0, sm[1], sm[2], sm[3]) > 0.15) then VIEW.seat_motion = { rx0, ry0, rz0, CLOCK.t } end
    local still = VIEW.seat_motion and CLOCK.t - VIEW.seat_motion[4] > 0.5
    local cut = far > 12 or (gf and gf < rad(30))
    local seated = ANIM.l[14] ~= nil and ANIM.l[14] >= 90 and ANIM.l[14] <= 94
    if cut and not (seated and still) and not pel_early then want = false end
    if cut and ((seated and still) or pel_early) then
      VIEW.seat = true
      VIEW.seat_at = { root_xyz(me) }
      VIEW.seat_low, VIEW.climb_since, VIEW.seat_pz = VIEW.seat_at[3], nil, nil
      VIEW.look_yaw, VIEW.look_pitch = 0, 0
      VIEW.seat_dir = VIEW.last_dir and { VIEW.last_dir[1], VIEW.last_dir[2] } or nil
      log('in the Pelican: the game cut to its outside shot, first person stays in your seat until take-off')
    end
  end
  if VIEW.seat and pel_early and not (ANIM.l[14] and ANIM.l[14] >= 90 and ANIM.l[14] <= 94) then
    -- (0.2.9: still climbing aboard (state 89) counted as take-off. Take-off is measured from when you sit (90).)
    VIEW.seat_at, VIEW.seat_low, VIEW.climb_since, VIEW.seat_pz = { root_xyz(me) }, nil, nil, nil
  end
  if VIEW.seat then
    local x, y, z = root_xyz(me)
    local a = VIEW.seat_at
    -- (0.2.6 took a 2.5 m rise for take-off: climbing the ramp into your seat is about that, so the seat view lasted
    -- a second. Now take-off is the seat climbing steadily - 6 m above the lowest point it sat at, or rising faster
    -- than 2 m/s for half a second.)
    local rising = false
    if x and a[1] then
      VIEW.seat_low = min(VIEW.seat_low or z, z)
      local vz = VIEW.seat_pz and CLOCK.dt > 0 and (z - VIEW.seat_pz) / CLOCK.dt or 0
      VIEW.seat_pz = z
      if vz > 2 then VIEW.climb_since = VIEW.climb_since or CLOCK.t else VIEW.climb_since = nil end
      rising = z - VIEW.seat_low > 6 or (VIEW.climb_since ~= nil and CLOCK.t - VIEW.climb_since > 0.5)
        or dist(x, y, z, a[1], a[2], a[3]) > 30
    end
    if rising and not pel_early then
      VIEW.seat, VIEW.seat_gone = false, true
      log('the Pelican took off: game camera')
    end
  end
  if VIEW.seat_gone then want = false end
  if kind == 'air' or ANIM.l[14] == 98 or ANIM.l[14] == 101 then VIEW.air_t = CLOCK.t end   -- in the air, landing
  local far_limit = max(10, (ME.pick_d or 0) + 4)
  -- (the game cut to a far shot - the Pelican's outside view when you are the last aboard: the game camera at once,
  -- no glide; 0.3.2 showed the view out the back of the Pelican for up to a second first)
  -- (0.3.7: alone, the cut came while you were still "on foot" for a few frames: the outside shot flashed before
  -- the seat view. A far cut on foot now holds first person, looking the way you face, for 0.5 s.)
  VIEW.cut_hold = false
  if kind == 'foot' and not stale and far > 30 then
    VIEW.cut_t = VIEW.cut_t or CLOCK.t
    if CLOCK.t - VIEW.cut_t < 0.5 and VIEW.w > 0 then VIEW.cut_hold = true end
  elseif not stale then
    VIEW.cut_t = nil
  end
  if (kind == 'foot' or kind == 'pelican') and not stale and far > 30 and not VIEW.seat and not VIEW.cut_hold then
    want = false
    VIEW.w = 0
  end
  if want and kind == 'foot' and not stale and far > far_limit and CLOCK.t - (VIEW.air_t or -10) > 3 then
    VIEW.away = VIEW.away + CLOCK.dt
    if VIEW.away > 3 then VIEW.release(cam); VIEW.away = 0; return lose_me('the game camera is far from your head') end
  elseif not stale then
    VIEW.away = 0
  end
  if VIEW.away > 1 and kind == 'foot' then want = false end
  if SET.diagnostics and VIEW.want_was ~= nil and VIEW.want_was ~= want then
    log('first person %s: %s, layers 9=%s 14=%s, game camera %.1f m from your head%s', want and 'wanted' or 'not wanted',
      kind, tostring(ANIM.l[9]), tostring(ANIM.l[14]), far, VIEW.away > 1 and ' (too far)' or '')
  end
  VIEW.want_was = want
  local bt = SET.blend
  if want then VIEW.w = bt > 0 and min(1, VIEW.w + CLOCK.dt / bt) or 1
  else VIEW.w = bt > 0 and max(0, VIEW.w - CLOCK.dt / bt) or 0 end
  if VIEW.w <= 0 then
    VIEW.status = enabled and ('game camera (' .. kind .. ')') or 'off'
    if VIEW.active or VIEW.fov_written or VIEW.near_game then VIEW.release(cam) end
    HIDE.frame(me, node, false)
    -- (1.1.1, a player's request: Centre Reticle in third person. The weapon in your hands is followed as in first
    -- person, nothing hidden (show false); only the reticle is drawn.)
    if MARK.veh_ret(kind) then
      local t_g = PERF.now()
      MARK.frame(me, kind, cam, true, true)
      PERF.add('icons', t_g)
    elseif MARK.tp_on() and MARK.tp_kind(kind) and VIEW.w <= 0 and not SHIP.yes then
      local t_g = PERF.now()
      HIDE.gear_update(me, false, false, false, kind == 'frv_passenger' and 'pas' or false)
      PERF.add('hide_gear', t_g)
      t_g = PERF.now()
      MARK.frame(me, kind, cam, true, true)
      PERF.add('icons', t_g)
    end
    return
  end
  if not VIEW.active then
    VIEW.active = true
    VIEW.near_game = try(SCam.near_range, cam)
    log('first person: on')
  end
  VIEW.status = 'first person (' .. kind .. ')'
  local w = ease(VIEW.w)
  -- (the extraction terminal turns the game camera away to the side; your Helldiver faces the terminal)
  if kind == 'terminal' then
    local _, _, _, tbx, tby = body_frame(me)
    local hl0 = sqrt(fx * fx + fy * fy)
    local want_t = tbx and hl0 > 0.2 and (fx * tbx + fy * tby) / hl0 < 0.9
    local tw = VIEW.term_w or 0
    tw = want_t and min(1, tw + CLOCK.dt * 4) or max(0, tw - CLOCK.dt * 4)
    VIEW.term_w = tw
    if tw > 0 and tbx then
      local nx, ny = norm(lerp(fx / hl0, tbx, tw), lerp(fy / hl0, tby, tw), 0)
      fx, fy = nx * hl0, ny * hl0
    end
  else
    VIEW.term_w = 0
  end
  if VIEW.seat or VIEW.cut_hold then
    local _, _, _, sbx, sby = body_frame(me)
    -- (0.3.8 looked the way your body faced from the first frame: alone, you are still turning round at the cut, so
    -- the view flashed out the back. It now starts where you were looking and turns to your seat once you sit still.)
    if sbx and VIEW.seat_dir and VIEW.last_dir then
      local sd = VIEW.seat_dir
      local settled = VIEW.seat and VIEW.seat_motion and CLOCK.t - VIEW.seat_motion[4] > 0.5
      if settled then
        local a = 1 - exp(-2.5 * CLOCK.dt)
        local nx, ny = norm(lerp(sd[1], sbx, a), lerp(sd[2], sby, a), 0)
        sd[1], sd[2] = nx, ny
      end
      sbx, sby = sd[1], sd[2]
    elseif sbx and VIEW.cut_hold and VIEW.last_dir then
      VIEW.seat_dir = { VIEW.last_dir[1], VIEW.last_dir[2] }
      sbx, sby = VIEW.seat_dir[1], VIEW.seat_dir[2]
    end
    if sbx then
      VIEW.seat_look()
      local cy, sy = math.cos(VIEW.look_yaw), math.sin(VIEW.look_yaw)
      local lx, ly = sbx * cy - sby * sy, sbx * sy + sby * cy
      local cp = math.cos(VIEW.look_pitch)
      fx, fy, fz = lx * cp, ly * cp, math.sin(VIEW.look_pitch)
    end
  end

  -- head position, smoothed
  -- (the head's place relative to your body is smoothed, not its place in the world: moving fast in the FRV or
  -- with a jump pack does not make the camera trail behind)
  local sm = SET.head_smoothing            -- 0 off .. 30 the most; below 0 a bigger bob (1.0.4: was head_smooth + 20)
  local rx, ry, rz = root_xyz(me)
  if sm > 0 and rx then
    local ox, oy, oz = hx - rx, hy - ry, hz - rz
    local s = VIEW.smooth
    if not s then s = { ox, oy, oz }
    else
      local a = 1 - exp(-40 * 0.86 ^ sm * CLOCK.dt)
      s = { s[1] + (ox - s[1]) * a, s[2] + (oy - s[2]) * a, s[3] + (oz - s[3]) * a }
      local lim = 0.02 + 0.004 * sm
      local d = dist(s[1], s[2], s[3], ox, oy, oz)
      if d > lim then local k = lim / d; s = { ox + (s[1] - ox) * k, oy + (s[2] - oy) * k, oz + (s[3] - oz) * k } end
    end
    VIEW.smooth = s
    hx, hy, hz = rx + s[1], ry + s[2], rz + s[3]
    VIEW.bob = nil
  elseif sm < 0 and rx then
    -- (1.0.2, a player: more head bob than "off". Below -20 the head's movement around its slow average is made
    -- bigger: -40 is twice the real bob)
    local ox, oy, oz = hx - rx, hy - ry, hz - rz
    local b = VIEW.bob
    if not b then b = { ox, oy, oz }
    else
      local a = 1 - exp(-CLOCK.dt / 0.4)
      b = { b[1] + (ox - b[1]) * a, b[2] + (oy - b[2]) * a, b[3] + (oz - b[3]) * a }
    end
    VIEW.bob = b
    local k = 1 + min(1, -sm / 20)
    hx, hy, hz = rx + b[1] + (ox - b[1]) * k, ry + b[2] + (oy - b[2]) * k, rz + b[3] + (oz - b[3]) * k
    VIEW.smooth = nil
  else
    VIEW.smooth, VIEW.bob = nil, nil
  end

  -- offsets: forward/side along where the camera looks (level), up is up
  local hfx, hfy = fx, fy
  local hl = sqrt(hfx * hfx + hfy * hfy)
  if hl > 1e-3 then hfx, hfy = hfx / hl, hfy / hl else hfx, hfy = 0, 1 end
  local rgx, rgy = hfy, -hfx
  local aiming = aiming_now()
  if kind == 'mech' then aiming = false end   -- (in a mech these buttons fire; the game's mech aim view is ignored)
  VIEW.aiming_now = aiming and true or false
  VIEW.aim = VIEW.aim + ((aiming and 1 or 0) - VIEW.aim) * (1 - exp(-14 * CLOCK.dt))
  local of, ou, os_
  if kind == 'mech' then
    of, ou, os_ = SET.mech_forward / 100, SET.mech_up / 100, SET.mech_side / 100
  elseif kind == 'emplacement' then
    of, ou, os_ = SET.emp_forward / 100, SET.emp_up / 100, SET.emp_side / 100
  elseif kind == 'tank' then
    local seat = tank_seat(far)
    log_once('tank_seat_' .. tostring(ANIM.l[14]) .. seat, 'tank seat: layer 14 = %s, game camera %.1f m away: the %s seat',
      tostring(ANIM.l[14]), far, seat == 'drv' and 'driver' or (seat == 'gun' and 'gunner' or 'passenger'))
    of, ou, os_ = SET['t' .. seat .. '_forward'] / 100, SET['t' .. seat .. '_up'] / 100, SET['t' .. seat .. '_side'] / 100
    -- (1.0.1, the tester: moved forward toward the cupola, the driver's camera swung round your head whenever the
    -- view turned. Driver and passengers: the offsets go along the way your seated Helldiver faces - the tank's
    -- way - so turning the view only turns it. The gunner keeps the view's: the turret turns with the view.)
    if seat ~= 'gun' then
      local _, _, _, bfx, bfy = body_frame(me)
      if bfx then hfx, hfy = bfx, bfy; rgx, rgy = hfy, -hfx end
    end
  elseif kind == 'frv_gunner' then
    of, ou, os_ = SET.fgun_forward / 100, SET.fgun_up / 100, SET.fgun_side / 100
  elseif kind == 'gator' then
    of, ou, os_ = SET.gdrv_forward / 100, SET.gdrv_up / 100, SET.gdrv_side / 100
  elseif kind == 'gator_gun' then
    of, ou, os_ = SET.ggun_forward / 100, SET.ggun_up / 100, SET.ggun_side / 100
  elseif in_vehicle(kind) then
    of, ou, os_ = SET.seat_forward / 100, SET.seat_up / 100, SET.seat_side / 100
  else
    of, ou, os_ = SET.forward / 100, SET.up / 100, SET.side / 100
    local sh = HIDE.gear and HIDE.gear.shield_t and CLOCK.t - HIDE.gear.shield_t < 0.5
    VIEW.shield = (VIEW.shield or 0) + ((sh and 1 or 0) - (VIEW.shield or 0)) * (1 - exp(-8 * CLOCK.dt))
    of = of + VIEW.shield * SET.shield_forward / 100
    ou = ou + VIEW.shield * SET.shield_up / 100
    os_ = os_ + VIEW.shield * SET.shield_side / 100
  end
  of = of + VIEW.aim * SET.aim_forward / 100
  ou = ou + VIEW.aim * SET.aim_up / 100
  os_ = os_ + VIEW.aim * SET.aim_side / 100
  local down = max(0, -fz)
  if kind == 'foot' or kind == 'air' then of = of + down * SET.clearance / 100 end
  -- (1.1.1: lowering the view while boarding the Pelican - 8 cm, then a cap at a learned seat height - was tried and
  -- taken out again: the sixth test's log showed the head is LOW as you sit down (0.83 m above your feet, rising to
  -- 1.12), the "learned" height fell to 0.67 during take-off, and the view sat in your body. Back to the plain view.)
  if SET.diagnostics and kind == 'pelican' and CLOCK.t - (VIEW.pel_t or CLOCK.t) < 2.5 and CLOCK.t >= (VIEW.pel_said or 0) then
    local _, _, prz = root_xyz(me)
    if prz then
      VIEW.pel_said = CLOCK.t + 0.25
      log('Pelican boarding %.1f s: head %.2f m above your feet, state %s, seat view %s', CLOCK.t - (VIEW.pel_t or CLOCK.t), hz - prz,
        tostring(ANIM.l[14]), tostring(VIEW.seat))
    end
  end
  local px, py, pz = hx + hfx * of + rgx * os_, hy + hfy * of + rgy * os_, hz + ou
  px, py, pz = VIEW.back_shift(me, px, py, pz, hfx, hfy, aiming, kind)
  -- a mech, Mech View "Gun line": the view sits on the line the game aims along
  local mx = (kind == 'mech' and SET.mech_view == 2) and 1 or 0
  VIEW.mech_x = mx
  if mx > 0.001 then
    -- on the game's aim line: the point of its camera line nearest your head (the mech forward offset along the
    -- line itself, so the aim stays exact; the mech up offset and 12 cm more: 5 cm clipped into the right shoulder
    -- walking uphill and turning, 0.5.12)
    local t = (hx - wx) * fx + (hy - wy) * fy + (hz - wz) * fz + of
    local qx, qy, qz = wx + fx * t, wy + fy * t, wz + fz * t + ou + 0.12
    px, py, pz = lerp(px, qx, mx), lerp(py, qy, mx), lerp(pz, qz, mx)
  end

  -- blend with the game camera
  local bx, by, bz = lerp(wx, px, w), lerp(wy, py, w), lerp(wz, pz, w)
  if not (finite(bx) and finite(by) and finite(bz)) then
    log_once('bad_write_' .. W.gen, 'a camera position came out not a number: not written')
    return VIEW.release(cam)
  end
  pcall(SCam.set_local_position, cam, CAM.unit, Vec(bx, by, bz))
  VIEW.written = { bx, by, bz }
  -- (1.0.1, the tester's clip: one frame with the view inside your own Helldiver while turning round. With Diagnostic
  -- Log, a camera that moves more than 0.5 m against your head in one frame is logged with what it was given)
  if SET.diagnostics and hx and w >= 0.999 then
    local rx_, ry_, rz_ = bx - hx, by - hy, bz - hz
    local pj = VIEW.jump_prev
    if pj and CLOCK.t - pj[4] < 0.1 and CLOCK.t >= (VIEW.jump_said or 0) then
      local j = dist(rx_, ry_, rz_, pj[1], pj[2], pj[3])
      if j > 0.5 then
        VIEW.jump_said = CLOCK.t + 0.5
        log('camera: jumped %.2f m in one frame against your head (%s; now %.2f %.2f %.2f from the head, was %.2f %.2f %.2f; game camera %.2f m from the head; back %.2f m; head %.2f m above feet)',
          j, tostring(kind), rx_, ry_, rz_, pj[1], pj[2], pj[3], dist(wx, wy, wz, hx, hy, hz), VIEW.back or 0,
          hz - (select(3, root_xyz(me)) or hz))
      end
    end
    VIEW.jump_prev = { rx_, ry_, rz_, CLOCK.t }
  end

  -- direction: alignment turns the view toward the point the game aims at
  if kind == 'mech' and (VIEW.mech_x or 0) >= 0.999 then
    local q = try(Quat.look, Vec(fx, fy, fz), Vec(0, 0, 1))
    if q and abs(fz) < 0.999 then pcall(SCam.set_local_rotation, cam, CAM.unit, q) end
  elseif VIEW.seat or VIEW.cut_hold then
    local q = try(Quat.look, Vec(fx, fy, fz), Vec(0, 0, 1))
    if q then pcall(SCam.set_local_rotation, cam, CAM.unit, q) end
  -- (1.0.9, the tester: no alignment in the Gator - nothing to aim from the driver's seat, and lining up turned the
  -- view about while driving with the camera 1.2 m above the head; the turret aims where the view looks)
  elseif (SET.align > 1 or (VIEW.term_w or 0) > 0) and Quat and Quat.look and kind ~= 'gator' and kind ~= 'gator_gun' then
    -- up/down lines up at the ground (smart) or the alignment distance; left/right always at the alignment
    -- distance: the game camera sits 0.55 m to your right, and lining that up at a near point turned the view
    -- right whenever you looked down (and was wrong anyway off a cliff edge, where the real target is far below).
    -- In the air the distance is held until you land (the ground you left is not the ground below you).
    -- falling off a ledge (your feet dropping faster than 2 m/s): the alignment's turn is held until 0.3 s after you
    -- land (0.3.5 followed the feet down and the view jittered over a run of drops)
    local _, _, fz0 = root_xyz(me)
    if fz0 then
      if VIEW.feet_z and CLOCK.dt > 0 and (fz0 - VIEW.feet_z) / CLOCK.dt < -2 then VIEW.fall_t = CLOCK.t end
      VIEW.feet_z = fz0
    end
    local falling = kind == 'foot' and CLOCK.t - (VIEW.fall_t or -10) < 0.3
    local d
    -- (0.5.38, the tester: hovering with the hover pack (layer 9 = 216, seen only then) to shoot down at enemies -
    -- the distance stayed frozen. Hovering keeps aligning; jumps, jump pack and falls (207/208/277/278) still hold.)
    if kind == 'air' and VIEW.align_d and ANIM.l[9] ~= 216 then d = VIEW.align_d
    else
      local feet = nil
      if kind == 'foot' then feet = select(3, root_xyz(me))
      elseif (kind == 'tank' and tank_seat(far) == 'pas') or kind == 'frv_passenger' then
        -- seated up on a vehicle: the ground is about this far below your head (no ground query in Lua)
        feet = hz - (kind == 'tank' and 2.8 or 1.9)
      end
      -- (0.5.41, the tester: Running Distance - running or sprinting (layer 22 = 7, seen only then), not aiming)
      local run = kind == 'foot' and ANIM.l[22] == 7 and (VIEW.aim or 0) < 0.5 and (SET.run_dist or 0) > 0
      if run then VIEW.run_since = VIEW.run_since or CLOCK.t else VIEW.run_since = nil end
      local run_d = run and CLOCK.t - VIEW.run_since >= 0.3 and SET.run_dist or nil
      if run_d and not VIEW.run_d and SET.diagnostics then log('aim: running: lining up at %d m', run_d) end
      VIEW.run_d = run_d
      -- (0.5.27, the tester: a mech has no gun to measure from; at 10 m it felt really bad - its own distance)
      -- (0.5.29: emplacements and the FRV's gun have no gun in your hands to measure from either)
      -- (0.5.39: FRV gunner and emplacements have their own alignment distances)
      local fixed = nil
      if kind == 'mech' and (SET.mech_align or 0) > 0 then fixed = SET.mech_align
      elseif kind == 'emplacement' and (SET.emp_align or 0) > 0 then fixed = SET.emp_align
      elseif kind == 'frv_gunner' and (SET.fgun_align or 0) > 0 then fixed = SET.fgun_align end
      if kind == 'mech' and fixed then
        if not VIEW.mech_said then VIEW.mech_said = true; log('aim: in a mech, lining up at %d m', SET.mech_align) end
      elseif kind ~= 'mech' then VIEW.mech_said = nil end
      -- (0.5.43, Diagnostic Log: the box beside the cockpit view (the tester's clip) is not in the mech's body model -
      -- it is likely the right arm's weapon, its own unit. Once, 2 s into a mech, every unit within 4 m of the view
      -- is logged (kind and where it sits: right / forward / up), positions only - nothing is measured or changed)
      if kind == 'mech' and SET.diagnostics then
        VIEW.mech_in = VIEW.mech_in or CLOCK.t
        if not VIEW.mech_listed and CLOCK.t - VIEW.mech_in > 2 then
          VIEW.mech_listed = true
          local hl = sqrt(fx * fx + fy * fy)
          local rx_, ry_ = fy / max(hl, 1e-3), -fx / max(hl, 1e-3)
          local list = {}
          for _, u in ipairs(try(SWorld.units, W.world) or {}) do
            if not is_bad(u) and try(SUnit.alive, u) == true then
              local x, y, z = xyz(try(SUnit.world_position, u, 1))
              -- (0.5.44: the first list held only your own Helldiver's pieces - all within 1 m of your head or at
              -- your feet; those are left out now, and the range is 6 m)
              local rx0, ry0, rz0 = root_xyz(me)
              local own = x and (dist(x, y, z, hx, hy, hz) < 1.0 or (rx0 and dist(x, y, z, rx0, ry0, rz0) < 0.3))
              if x and not own and dist(x, y, z, hx, hy, hz) < 6 then
                local dx, dy, dz = x - hx, y - hy, z - hz
                list[#list + 1] = { d = dist(x, y, z, hx, hy, hz), s = fmt('%s r%.2f f%.2f u%.2f', tostring(unit_kind(u)), dx * rx_ + dy * ry_, (dx * fx + dy * fy) / max(hl, 1e-3), dz) }
              end
            end
          end
          table.sort(list, function(a_, b_) return a_.d < b_.d end)
          local parts = {}
          for i = 1, min(40, #list) do parts[i] = list[i].s end
          log('mech: units within 6 m of your head (not your own): %s', table.concat(parts, '; '))
        end
      else
        VIEW.mech_in, VIEW.mech_listed = nil, nil
      end
      if fixed then
        -- (0.5.41, the tester: Enemy Distance did nothing in a mech - the mech's own distance replaced it. Seated
        -- with a fixed distance an enemy in the sights now wins too, eased the same way, and the view eases back)
        -- (0.5.43, the tester: in a mech the view was thrown about enough to spoil far shots - the game camera sits
        -- far behind a mech, so each change of distance turns the view more. Seated: only an enemy the aim line
        -- really passes through (no 3 degree cone), and a slower ease.)
        -- (0.5.46, the tester: the Moving Reticle was very unresponsive, and the illegal broadcast was not picked up.
        -- With the reticle the view no longer moves, so the reasons for the seat's care are gone: the 3 degree cone
        -- (small targets like the broadcast's speakers) and the normal quick ease, as on foot)
        local moving_ret = kind == 'mech' and SET.mech_reticle ~= false
        -- (1.1.1 fifth test, the tester: could the Moving Reticle find enemies further from the centre? 8 degrees
        -- instead of 3, and a quicker ease)
        local et = SET.enemy_dist and SET.align >= 2 and ENEMY.target(wx, wy, wz, fx, fy, fz, not moving_ret, moving_ret and ENEMY.MECH_CONE or nil) or nil
        -- (0.5.53, the tester: a nearest distance for the mech, about 25 m, that can go all the way down)
        if et and kind == 'mech' and (SET.mech_min or 0) > 0 then et = max(et, SET.mech_min) end
        local cur = VIEW.seat_d or fixed
        local glide = kind == 'mech' and not moving_ret and (SET.mech_glide or 0) > 0 and SET.mech_glide or nil
        if glide then
          -- (0.5.51, the tester: without the reticle the view was reliable but pulled about - could it take two seconds
          -- to line up? A new distance (15 % or more away) starts a glide from where the view is, eased in and out,
          -- even in 1 / distance; small changes of the same target just move its end)
          local want = et or fixed
          local G = VIEW.mglide
          -- (written G.to * 0.15: the test interpreter, Lua 5.1.0, mis-reads a new constant on the left in this long function)
          if not G or abs(want - G.to) > G.to * 0.15 then
            G = { from = cur, to = want, t0 = CLOCK.t }
            VIEW.mglide = G
          else
            G.to = want
          end
          local p = min(1, (CLOCK.t - G.t0) / glide)
          local sm = p * p * (3 - 2 * p)
          cur = 1 / ((1 - sm) / max(1, G.from) + sm / max(1, G.to))
        elseif et then cur = ENEMY.ease(cur, et, not moving_ret, moving_ret)
        elseif abs(cur - fixed) > 0.01 * fixed then cur = ENEMY.ease(cur, fixed, not moving_ret, moving_ret)
        else cur = fixed end
        if not glide then VIEW.mglide = nil end
        VIEW.seat_d = cur
        d = cur
        -- (0.5.44, the tester: in a mech, could the enemy distance move a reticle instead of the view? Mech Aim:
        -- Moving Reticle - the view stays at the mech's own distance; the reticle is drawn where the game's aim line
        -- meets the enemy's distance, which is where the shots go)
        if kind == 'mech' and SET.mech_reticle ~= false then
          VIEW.mech_aim = { wx + fx * cur, wy + fy * cur, wz + fz * cur }
          d = fixed
        else
          VIEW.mech_aim = nil
        end
      else
        VIEW.seat_d, VIEW.mech_aim, VIEW.mglide = nil, nil, nil
        d = VIEW.align_distance(wx, wy, wz, fx, fy, fz, feet)
      end
      VIEW.shown_d = d
    end
    local D = SET.align >= 4 and d or SET.align_dist
    local tx, ty, tz = wx + fx * d - bx, wy + fy * d - by, wz + fz * d - bz
    local ux, uy = wx + fx * D - bx, wy + fy * D - by
    -- (0.5.24, Aim Alignment Barrel - the 0.2.4-0.2.6 "Weapon" idea brought back on the tester's request: the view looks
    -- where the gun barrel points - its line averaged over 0.8 s - out to the Weapon only distance. Only on foot, with
    -- both hands on the gun, not turning fast, not reloading, no stratagem; otherwise Weapon only. It fades in and out
    -- over ~0.3 s. The old one turned the view with every swing of the gun.)
    local bw_target = 0
    local ln = VIEW.wd_line
    if SET.align == 6 and kind == 'foot' and ln and CLOCK.t - ln[7] < 0.1 and not VIEW.wd_busy
       and CLOCK.t - (VIEW.wd_turn or -10) > 0.25 then
      local px, py, pz = wx + fx * d, wy + fy * d, wz + fz * d
      local s_ = dist(px, py, pz, ln[1], ln[2], ln[3])
      local qx, qy, qz = ln[1] + ln[4] * s_, ln[2] + ln[5] * s_, ln[3] + ln[6] * s_
      -- (only while the barrel points within ~10 degrees of where the game aims)
      local cx_, cy_, cz_ = norm(px - ln[1], py - ln[2], pz - ln[3])
      if cx_ * ln[4] + cy_ * ln[5] + cz_ * ln[6] > 0.985 then
        bw_target = 1
        VIEW.barrel_q = { qx, qy, qz }
      end
    end
    VIEW.barrel_w = (VIEW.barrel_w or 0) + (bw_target - (VIEW.barrel_w or 0)) * (1 - exp(-CLOCK.dt / 0.12))
    if SET.align ~= 6 then VIEW.barrel_w = 0 end
    if VIEW.barrel_w > 0.001 and VIEW.barrel_q then
      local q = VIEW.barrel_q
      local bwv = VIEW.barrel_w
      tx, ty, tz = lerp(tx, q[1] - bx, bwv), lerp(ty, q[2] - by, bwv), lerp(tz, q[3] - bz, bwv)
      ux, uy = lerp(ux, q[1] - bx, bwv), lerp(uy, q[2] - by, bwv)
    end
    if (kind == 'tank' and tank_seat(far) == 'pas') or kind == 'frv_passenger' then ux, uy = tx, ty
    elseif kind == 'foot' and VIEW.aim > 0 then
      -- (while aiming, left/right lines up at the spot on the ground too, so a shot down at your feet lands on the
      -- reticle; at the hip it stays at the far point, which keeps the view from turning when you look down)
      ux, uy = lerp(ux, tx, VIEW.aim), lerp(uy, ty, VIEW.aim)
    end
    local ahead = tx * hfx + ty * hfy
    local k = w * max(0, min(1, (ahead + 0.2) / 0.5))   -- full in front of you, gone once the point is behind you
    if SET.align == 1 then k = 0 end                    -- (only here for the terminal facing)
    local hx2, hy2 = norm(ux, uy, 0)                     -- left/right: toward the far point
    local el = math.atan2(tz, sqrt(tx * tx + ty * ty))   -- up/down: toward the near point
    local ax, ay, az = hx2 * math.cos(el), hy2 * math.cos(el), math.sin(el)
    local dx, dy, dz = norm(lerp(fx, ax, k), lerp(fy, ay, k), lerp(fz, az, k))
    if kind == 'mech' and (VIEW.mech_x or 0) > 0 then dx, dy, dz = norm(lerp(dx, fx, VIEW.mech_x), lerp(dy, fy, VIEW.mech_x), lerp(dz, fz, VIEW.mech_x)) end
    -- (0.3.7 snapped back to the new alignment 0.3 s after landing, which felt like a jolt after a 3 m drop: now it
    -- eases back over 0.5 s)
    if falling and VIEW.align_off then
      local o = VIEW.align_off
      dx, dy, dz = norm(fx + o[1], fy + o[2], fz + o[3])
      VIEW.fall_ease = 1
    else
      local e = VIEW.fall_ease or 0
      if e > 0 and VIEW.align_off then
        local o = VIEW.align_off
        local hx3, hy3, hz3 = norm(fx + o[1], fy + o[2], fz + o[3])
        local s3 = ease(e)
        dx, dy, dz = norm(lerp(dx, hx3, s3), lerp(dy, hy3, s3), lerp(dz, hz3, s3))
        VIEW.fall_ease = max(0, e - CLOCK.dt / 0.5)
      end
      VIEW.align_off = { dx - fx, dy - fy, dz - fz }
    end
    if finite(dx) and finite(dy) and finite(dz) and abs(dz) < 0.999 then
      local q = try(Quat.look, Vec(dx, dy, dz), Vec(0, 0, 1))
      if q then pcall(SCam.set_local_rotation, cam, CAM.unit, q) end
      if not VIEW.seat and not VIEW.cut_hold then
        local lx3, ly3 = norm(dx, dy, 0)
        VIEW.last_dir = { lx3, ly3 }
      end
    end
  end

  -- (1.1.1, Ragdoll Head View) knocked over - animation layer 9 = 281 as you go over, 297 / 298 while down (the
  -- tester's dives and knockdowns, log df695fca) - the view turns with your head (the axes learned for Helmet cam),
  -- eased in and out over 0.15 s
  local rag = SET.rag_view and kind == 'foot' and RAG_STATES[ANIM.l[9]] and DEATH.ax_f and VIEW.w >= 0.999
  VIEW.rag = max(0, min(1, (VIEW.rag or 0) + (rag and 1 or -1) * CLOCK.dt / 0.15))
  if VIEW.rag > 0.001 and DEATH.ax_f then
    if rag and not VIEW.rag_said and SET.diagnostics then VIEW.rag_said = true; log('ragdoll: the view turns with your head') end
    if not rag then VIEW.rag_said = nil end
    local B = DEATH.head_axes(me, node)
    if B then
      local hx_, hy_, hz_ = DEATH.axis_of(B, DEATH.ax_f)
      local ux_, uy_, uz_ = DEATH.axis_of(B, DEATH.ax_u)
      local r = VIEW.rag
      local ax_, ay_, az_ = norm(lerp(fx, hx_, r), lerp(fy, hy_, r), lerp(fz, hz_, r))
      local bx_, by_, bz_ = norm(lerp(0, ux_, r), lerp(0, uy_, r), lerp(1, uz_, r))
      local q = ax_ and try(Quat.look, Vec(ax_, ay_, az_), Vec(bx_, by_, bz_))
      if q then pcall(SCam.set_local_rotation, cam, CAM.unit, q) end
    end
  end

  -- field of view
  local fov = try(SCam.vertical_fov, cam)
  if finite(fov) and not (VIEW.fov_written and abs(fov - VIEW.fov_written) < 1e-5) then VIEW.fov_game = fov end
  local g = VIEW.fov_game
  if VIEW.seat or VIEW.cut_hold then g = VIEW.fov_hip or rad(75) end   -- (not the extraction shot's zoom)
  -- a mech: the game narrows its FOV when the mech aims; first person keeps the widest FOV seen in this mech
  if kind == 'mech' and g then VIEW.mech_fov = max(VIEW.mech_fov or g, g); g = VIEW.mech_fov else VIEW.mech_fov = nil end
  if g then
    if VIEW.seat or VIEW.cut_hold or kind == 'mech' then
    elseif not aiming or not VIEW.fov_hip then VIEW.fov_hip = (VIEW.fov_hip and not aiming) and lerp(VIEW.fov_hip, g, 0.2) or g end
    -- (1.1.3, the tester's log 15:42:14: F3 pressed in the Pelican seat view - first person had been off since the
    -- mission, so no on-foot FOV was known yet; the seat view skips measuring it -> 'max' got nil, render errors)
    local ratio = kind == 'mech' and 1 or min(1, g / max(0.05, VIEW.fov_hip or g))
    local target = g
    if SET.fov_mode == 1 then target = g + rad(SET.fov_add) * ratio
    elseif SET.fov_mode == 2 then target = rad(SET.fov_fixed) * ratio end
    if kind == 'terminal' and (SET.fov_terminal or 0) ~= 0 then target = target + rad(SET.fov_terminal) end   -- (1.0.8, a player's request)
    -- (1.1.1: Sprint FOV Change - sprinting on foot (layer 22 = 7) and not aiming; eases in over ~0.4 s, out over ~0.3 s)
    -- (1.1.1 eighth test, the tester: it widened when jogging too - layer 22 is 7 for both. A sprint is told by speed:
    -- the jog's speed is learned (it follows the slower runs down quickly and creeps up only slowly), and a run clearly
    -- faster than that is a sprint)
    local run7, hv = kind == 'foot' and ANIM.l[22] == 7, ANIM.hv or 0
    if run7 then ANIM.run7_t = ANIM.run7_t or CLOCK.t else ANIM.run7_t = nil end
    -- (not while you speed up into a run: the first 0.75 s)
    if run7 and hv > 2 and CLOCK.t - ANIM.run7_t > 0.75 then
      if not ANIM.jog or hv < ANIM.jog then ANIM.jog = ANIM.jog and (ANIM.jog + (hv - ANIM.jog) * (1 - exp(-CLOCK.dt / 0.3))) or hv
      else ANIM.jog = ANIM.jog + 0.02 * CLOCK.dt end
    end
    -- (1.1.1 ninth test, the tester: stopping a sprint took a second to even start easing back. The log: jog 3.4 m/s,
    -- sprint 5.5-6.0. The sprint's own speed is learned too, and a sprint ends as soon as the speed drops a little
    -- below it - you slow from 6 to 3.4 over about a second, and the old test waited for the bottom of that)
    local was = VIEW.sprinting
    local start_at = ANIM.jog and max(ANIM.jog * 1.2, ANIM.jog + 0.8)
    local at = start_at and (ANIM.spr and max(start_at, ANIM.spr - 0.25 * (ANIM.spr - ANIM.jog)) or start_at)
    local spr = run7 and ANIM.jog ~= nil and CLOCK.t - ANIM.run7_t > 0.75 and hv > (was and at - 0.1 or at)
      and not aiming and (SET.fov_sprint or 0) > 0
    VIEW.sprinting = spr
    if spr and hv > start_at then
      ANIM.spr_t = ANIM.spr_t or CLOCK.t
      -- (its speed once the sprint has settled: after 0.5 s)
      if CLOCK.t - ANIM.spr_t > 0.5 then ANIM.spr = ANIM.spr and (ANIM.spr + (hv - ANIM.spr) * (1 - exp(-CLOCK.dt / 1.0))) or hv end
    elseif not spr then ANIM.spr_t = nil end
    if SET.diagnostics and run7 and CLOCK.t >= (ANIM.run_said or 0) then
      ANIM.run_said = CLOCK.t + 2
      log('running: %.1f m/s (jog %.1f m/s, sprint %.1f m/s): %s', hv, ANIM.jog or -1, ANIM.spr or -1, spr and 'sprint' or 'jog')
    end
    -- (1.1.1 ninth test: easing back felt jarring - an exponential ease starts at full speed. Now an even ramp, 0.5 s in
    -- and 0.6 s out, shaped so it starts and ends gently)
    VIEW.sprint_p = VIEW.sprint_p or 0
    if spr then VIEW.sprint_p = min(1, VIEW.sprint_p + CLOCK.dt / 0.5) else VIEW.sprint_p = max(0, VIEW.sprint_p - CLOCK.dt / 0.6) end
    local p_ = VIEW.sprint_p
    VIEW.sprint = p_ * p_ * (3 - 2 * p_)
    if VIEW.sprint > 0.001 then target = target + rad(SET.fov_sprint or 0) * VIEW.sprint * ratio end
    target = target * (1 - VIEW.aim * SET.aim_zoom / 100)
    if kind == 'foot' and (VIEW.shield or 0) > 0 then target = target * (1 - VIEW.aim * VIEW.shield * SET.shield_zoom / 100) end
    target = max(rad(5), min(rad(150), target))
    local out = lerp(g, target, w)
    if abs(out - g) > 1e-5 or VIEW.seat or VIEW.cut_hold or kind == 'mech' then
      VIEW.fov_written = out
      if finite(out) then pcall(SCam.set_vertical_fov, cam, out) end
    elseif VIEW.fov_written then
      pcall(SCam.set_vertical_fov, cam, g)
      VIEW.fov_written = nil
    end
  end
  local near_cm = SET.near
  if kind == 'foot' and (VIEW.shield or 0) > 0 and SET.shield_near > 0 then near_cm = lerp(SET.near, SET.shield_near, VIEW.shield) end
  pcall(SCam.set_near_range, cam, lerp(VIEW.near_game or 0.1, near_cm / 100, w))

  -- hide what you asked for (from half way through the blend)
  local t0 = PERF.now()
  HIDE.frame(me, node, VIEW.w >= 0.5, kind)
  PERF.add('hide', t0)
  pcall(SWorld.update_unit, W.world, me)
  pcall(SWorld.update_unit, W.world, CAM.unit)
  t0 = PERF.now()
  MARK.frame(me, kind, cam, VIEW.w >= 0.9 and not VIEW.scoped)
  PERF.add('icons', t0)

  -- (aim probe: twice a second while you aim)
  if SET.diagnostics and kind == 'foot' and CLOCK.t < DIAG.next and CLOCK.t >= (DIAG.aim_next or 0) and aiming_now() then
    DIAG.aim_next = CLOCK.t + 5      -- (1.0.4: was every 0.5 s - the most lines in the log; Chef caps it at 4 MB)
    pcall(AIMP.frame, me, wx, wy, wz, fx, fy, fz)
  end
  -- (1.1.1, finding how a ragdoll shows - the tester's knockdown clips: the 2 s diag line missed them. On foot, every
  -- change of animation layers 4 / 5 / 9 is logged with your head's height above your feet, at most 5 a second.)
  if SET.diagnostics and (kind == 'foot' or kind == 'air') then
    local l = ANIM.l
    local key = tostring(l[4]) .. '/' .. tostring(l[5]) .. '/' .. tostring(l[9])
    if key ~= DIAG.lay_key and CLOCK.t >= (DIAG.lay_t or 0) then
      DIAG.lay_key, DIAG.lay_t = key, CLOCK.t + 0.2
      local _, _, hz_ = xyz(try(SUnit.world_position, me, node))
      local _, _, rz_ = root_xyz(me)
      log('layers: 4=%s 5=%s 9=%s (%s), head %.2f m above feet', tostring(l[4]), tostring(l[5]), tostring(l[9]), kind,
        (hz_ and rz_) and (hz_ - rz_) or -1)
    end
  end
  if SET.diagnostics and CLOCK.t >= DIAG.next then
    DIAG.next = CLOCK.t + 2
    if kind == 'foot' then pcall(AIMP.frame, me, wx, wy, wz, fx, fy, fz) end
    local l = ANIM.l
    log('diag: %s, layers 4=%s 5=%s 9=%s 14=%s 22=%s, aim %s, fov game %.1f out %.1f, align %.1f m, back %.2f m, cam %.2f m from head',
      kind, tostring(l[4]), tostring(l[5]), tostring(l[9]), tostring(l[14]), tostring(l[22]), tostring(aiming),
      math.deg(g or 0), math.deg(VIEW.fov_written or g or 0), VIEW.seat_d or VIEW.align_d or SET.align_dist, VIEW.back, far)
  end
end

-- ------------------------------------------------------------------------------------------------- in-game panel (Boot Mod Loader)
-- Drawn with plain rectangles (a 5x7 bitmap font): no font or material resources.
local FONT = {
  A = { 14, 17, 17, 31, 17, 17, 17 }, B = { 30, 17, 17, 30, 17, 17, 30 }, C = { 14, 17, 16, 16, 16, 17, 14 },
  D = { 28, 18, 17, 17, 17, 18, 28 }, E = { 31, 16, 16, 30, 16, 16, 31 }, F = { 31, 16, 16, 30, 16, 16, 16 },
  G = { 14, 17, 16, 23, 17, 17, 15 }, H = { 17, 17, 17, 31, 17, 17, 17 }, I = { 14, 4, 4, 4, 4, 4, 14 },
  J = { 7, 2, 2, 2, 2, 18, 12 }, K = { 17, 18, 20, 24, 20, 18, 17 }, L = { 16, 16, 16, 16, 16, 16, 31 },
  M = { 17, 27, 21, 21, 17, 17, 17 }, N = { 17, 17, 25, 21, 19, 17, 17 }, O = { 14, 17, 17, 17, 17, 17, 14 },
  P = { 30, 17, 17, 30, 16, 16, 16 }, Q = { 14, 17, 17, 17, 21, 18, 13 }, R = { 30, 17, 17, 30, 20, 18, 17 },
  S = { 15, 16, 16, 14, 1, 1, 30 }, T = { 31, 4, 4, 4, 4, 4, 4 }, U = { 17, 17, 17, 17, 17, 17, 14 },
  V = { 17, 17, 17, 17, 17, 10, 4 }, W = { 17, 17, 17, 21, 21, 21, 10 }, X = { 17, 17, 10, 4, 10, 17, 17 },
  Y = { 17, 17, 17, 10, 4, 4, 4 }, Z = { 31, 1, 2, 4, 8, 16, 31 },
  ['0'] = { 14, 17, 19, 21, 25, 17, 14 }, ['1'] = { 4, 12, 4, 4, 4, 4, 14 }, ['2'] = { 14, 17, 1, 2, 4, 8, 31 },
  ['3'] = { 31, 2, 4, 2, 1, 17, 14 }, ['4'] = { 2, 6, 10, 18, 31, 2, 2 }, ['5'] = { 31, 16, 30, 1, 1, 17, 14 },
  ['6'] = { 6, 8, 16, 30, 17, 17, 14 }, ['7'] = { 31, 1, 2, 4, 8, 8, 8 }, ['8'] = { 14, 17, 17, 14, 17, 17, 14 },
  ['9'] = { 14, 17, 17, 15, 1, 2, 12 },
  ['-'] = { 0, 0, 0, 31, 0, 0, 0 }, ['+'] = { 0, 4, 4, 31, 4, 4, 0 }, ['.'] = { 0, 0, 0, 0, 0, 12, 12 },
  [','] = { 0, 0, 0, 0, 12, 4, 8 }, [':'] = { 0, 12, 12, 0, 12, 12, 0 }, ['/'] = { 0, 1, 2, 4, 8, 16, 0 },
  ['%'] = { 24, 25, 2, 4, 8, 19, 3 }, ['('] = { 2, 4, 8, 8, 8, 4, 2 }, [')'] = { 8, 4, 2, 2, 2, 4, 8 },
  ['<'] = { 2, 4, 8, 16, 8, 4, 2 }, ['>'] = { 8, 4, 2, 1, 2, 4, 8 }, ['='] = { 0, 0, 31, 0, 31, 0, 0 },
  ['!'] = { 4, 4, 4, 4, 4, 0, 4 }, ['?'] = { 14, 17, 1, 2, 4, 0, 4 }, ["'"] = { 4, 4, 8, 0, 0, 0, 0 },
  ['_'] = { 0, 0, 0, 0, 0, 0, 31 },
}
-- (1.1.3, the tester: "the game's font everywhere, to see if it looks more official") Text in the game's own UI font,
-- FSSinclair, drawn by the engine (Gui.text, as Armor Transmog and Armour Look Test draw it - proven in game), when the
-- font and its material are loaded (a client in another language may not have it); otherwise the pixel font above.
-- A capital is about 1 / 1.4 of the font size; Gui.text places the baseline at the given point.
local GFONT, GFONT_MAT = 'content/fonts/fs_sinclair_medium_runtime', 'content/fonts/runtime_font'
local GF = { f = -1, ok = false, said = nil, off = false, widths = {} }
local function game_font()
  if GF.off then return false end
  local f = CLOCK.frame or 0
  if GF.f == f then return GF.ok end
  GF.f = f
  local ok = try(SApp.can_get, 'runtime_font', GFONT) == true and try(SApp.can_get, 'material', GFONT_MAT) == true
  if ok ~= GF.said then
    GF.said = ok
    log('text: %s', ok and "the game's own font" or "the pixel font (the game's font is not loaded)")
  end
  GF.ok = ok
  return ok
end
-- the width of a text in the game font, in pixels (asked once per text and size)
local function gfont_width(gui, str, size)
  local key = str .. '|' .. floor(size * 10 + 0.5)
  local w = GF.widths[key]
  if w == nil then
    local ok, lo, hi, caret = pcall(S.Gui.text_extents, gui, str, GFONT, size)
    local ok2, adv = false, nil
    if ok then ok2, adv = pcall(function() return caret.x end) end
    w = (ok2 and type(adv) == 'number' and adv > 0) and adv or #str * size * 0.55
    GF.widths[key] = w
  end
  return w
end
local PANEL = { open = false, row = 1, top = 1, gui = nil, world = nil, sig = nil, failed = false, rep = 0, rep_key = nil }
local PANEL_ROWS = 10
-- The game's HUD is drawn in a second world on top of the main one; the panel goes there too, so it sits above the
-- HUD. A GUI used after its world went away ends the game: the panel's world is checked every frame, and if it is
-- gone (or the worlds changed) the GUI is dropped without being touched.
local function worlds_now()
  local ws = try(SApp.worlds)
  return type(ws) == 'table' and ws or {}
end
function PANEL.world_alive()
  if not PANEL.world then return false end
  local ws = worlds_now()
  if #ws ~= PANEL.nworlds then return false end
  for _, x in ipairs(ws) do if same(x, PANEL.world) then return true end end
  return false
end
-- (0.5.3: during the loading screen the worlds changed, the panel's GUI was let go without being removed, and it
-- stayed on screen for the rest of the session. It is removed whenever its world still exists.)
local function world_listed(w)
  if not w then return false end
  for _, x in ipairs(worlds_now()) do if same(x, w) then return true end end
  return false
end
function PANEL.release()
  if PANEL.gui and world_listed(PANEL.world) then pcall(SWorld.destroy_gui, PANEL.world, PANEL.gui) end
  PANEL.gui, PANEL.world, PANEL.sig = nil, nil, nil
end
function PANEL.target()
  local ws = worlds_now()
  for _, x in ipairs(ws) do
    if not same(x, W.world) then return x, #ws, true end
  end
  return W.world, #ws, false
end
local function value_text(o)
  local v = SET[o.k]
  if o.t == 'toggle' then return v and 'ON' or 'OFF' end
  if o.t == 'choice' then return '< ' .. tostring(o.c[v] or '?') .. ' >' end
  local st = o.step or 1
  if st < 1 then return fmt('%.2f', v) end
  return fmt('%d', v)
end
local function panel_lines()
  local out = {}
  for i = PANEL.top, min(#OPTS, PANEL.top + PANEL_ROWS - 1) do
    local o = OPTS[i]
    out[#out + 1] = { i = i, label = o.l, value = value_text(o) }
  end
  return out
end
function PANEL.draw()
  local w = W.world
  -- a new world (loading screen, Hellpod, extraction): the panel closes
  if PANEL.open and PANEL.wid ~= nil and PANEL.wid ~= W.wid then PANEL.open = false; log('panel closed (new world)') end
  PANEL.wid = W.wid
  local want = (PANEL.open or (HOST.toast and CLOCK.t < (HOST.toast_until or 0))) and w and not PANEL.failed
  if not want then if PANEL.gui then PANEL.release() end return end
  local width, height = try(S.Gui.resolution)
  if not finite(width) or not finite(height) or width < 320 or height < 240 then return end
  local lines = PANEL.open and panel_lines() or {}
  local parts = { width, height, PANEL.open and 1 or 0, PANEL.row, HOST.toast or '', tostring(HOST.enabled()), VIEW.status }
  for _, l in ipairs(lines) do parts[#parts + 1] = l.value end
  local in_mission = (try(SWorld.num_units, w) or 0) > 5000
  parts[#parts + 1] = tostring(in_mission)
  local sig = table.concat(parts, '|')
  if PANEL.gui and not PANEL.world_alive() then PANEL.release() end
  if PANEL.gui and sig == PANEL.sig then return end
  PANEL.release()
  local tw, nworlds, on_top = PANEL.target()
  local gui = try(SWorld.create_screen_gui, tw, 'scale', 1, 1)
  if not gui and on_top then
    tw, on_top = w, false
    gui = try(SWorld.create_screen_gui, tw, 'scale', 1, 1)
  end
  if not gui then PANEL.failed = true; log('panel: no screen GUI (the panel stays off; settings still work)') return end
  if not PANEL.said then PANEL.said = true; log('panel drawn %s', on_top and 'on top of the HUD' or 'in the main world') end
  PANEL.gui, PANEL.world, PANEL.nworlds, PANEL.sig = gui, tw, nworlds, sig
  local scale = min(height / 900, width / 1100, 1.6)
  local function color(r, g, b, a) return S.Color(a or 255, r, g, b) end
  local function rect(x, y, rw, rh, c, z)          -- x, y from the top-left, in panel units
    pcall(S.Gui.rect, gui, Vec(x * scale, height - (y + rh) * scale, z or 900), S.Vector2(rw * scale, rh * scale), c)
  end
  local gfont = game_font()
  local function text(s, x, y, px, c)
    s = tostring(s):upper()
    if gfont and pcall(S.Gui.text, gui, s, GFONT, 7 * px * 1.4 * scale, GFONT_MAT, Vec(x * scale, height - (y + 7 * px) * scale, 903), c) then
      return
    end
    for i = 1, #s do
      local g = FONT[s:sub(i, i)]
      if g then
        for row = 1, 7 do
          local bits, start = g[row], nil
          for col = 0, 5 do
            local on = col < 5 and floor(bits / 2 ^ (4 - col)) % 2 == 1
            if on then start = start or col
            elseif start then
              rect(x + (i - 1) * 6 * px + start * px, y + (row - 1) * px, (col - start) * px, px, c, 903)
              start = nil
            end
          end
        end
      end
    end
  end
  local gold, white, muted = color(238, 198, 47), color(225, 231, 235), color(143, 155, 165)
  if not PANEL.open then
    local s = HOST.toast or ''
    local tw = (gfont and gfont_width(gui, s:upper(), 7 * 2.4 * 1.4 * scale) / scale or #s * 6 * 2.4) + 32
    rect(width / scale / 2 - tw / 2, 60, tw, 44, color(18, 21, 25, 230), 900)
    text(s, width / scale / 2 - tw / 2 + 16, 72, 2.4, gold)
    return
  end
  local ox, oy = 24, 24                               -- top left, clear of the name plate at the bottom left
  rect(ox, oy, 420, 690, color(18, 21, 25, 240), 900)
  rect(ox, oy, 420, 3, gold, 901)
  text(NAME, ox + 20, oy + 20, 3, gold)
  text('V' .. VERSION .. '  ' .. (HOST.enabled() and 'ON' or 'OFF') .. ' - ' .. VIEW.status, ox + 20, oy + 52, 1.4, muted)
  for n, l in ipairs(lines) do
    local y = oy + 82 + (n - 1) * 50
    if l.i == PANEL.row then rect(ox + 10, y - 8, 400, 46, color(47, 44, 27), 901); rect(ox + 10, y - 8, 3, 46, gold, 902) end
    text(l.label, ox + 22, y, 1.5, l.i == PANEL.row and gold or white)
    text(l.value, ox + 22, y + 18, 1.6, l.i == PANEL.row and white or muted)
  end
  text(fmt('%d / %d', PANEL.row, #OPTS), ox + 330, oy + 634, 1.4, muted)
  text('UP/DOWN SELECT  LEFT/RIGHT CHANGE', ox + 20, oy + 634, 1.3, muted)
  text('ENTER RESETS THE ROW  F10 CLOSES', ox + 20, oy + 658, 1.3, muted)
  if in_mission then
    text('IN A MISSION THE D-PAD ALSO REACHES THE GAME', ox + 20, oy + 610, 1.3, gold)
  else
    text('CONTROLLER: D-PAD MOVES, SHORTCUT CLOSES', ox + 20, oy + 610, 1.3, muted)
  end
end
local function panel_step(o, dir)
  local v = SET[o.k]
  if o.t == 'toggle' then set_value(o.k, not v, 'panel')
  elseif o.t == 'choice' then
    local n = v + dir
    if n < 1 then n = #o.c elseif n > #o.c then n = 1 end
    set_value(o.k, n, 'panel')
  else
    set_value(o.k, v + dir * (o.step or 1), 'panel')
  end
  if HOST.mom and type(HOST.mom.set) == 'function' then pcall(HOST.mom.set, MOD_ID .. '.' .. o.k, SET[o.k]) end
end
function PANEL.input()
  if HOST.pressed('key_panel') then
    PANEL.open = not PANEL.open
    log('panel %s', PANEL.open and 'open' or 'closed')
  end
  if not PANEL.open then return end
  -- the controller's D-pad works like the arrow keys (held left/right repeats on sliders)
  local P, n = PAD.device()
  -- (0.5.39: the panel always uses the D-pad - Panel Navigation was removed)
  local function dir_down(key)
    if not P then return false end
    return PAD.down(P, n, key)
  end
  local function pad_edge(key)
    local d = dir_down(key)
    local was = PAD.nav[key]
    PAD.nav[key] = d
    return d and not was
  end
  local pu, pd, pl, pr = pad_edge('up'), pad_edge('down'), pad_edge('left'), pad_edge('right')
  local combo = PAD_COMBOS[SET.pad_combo]
  local lt_block = false
  if P and combo and combo.lt and PAD.down(P, n, 'lt') then
    pu, pd, pl, pr = false, false, false, false   -- LT + D-pad is the shortcut, not panel movement
    lt_block = true
  end
  -- (0.5.26, the tester: holding up / down keeps moving through the rows - after 0.4 s, about 12 rows a second; it
  -- stops at the first and last row instead of wrapping round, so a held key does not fly past the end)
  local function row_step(dir, wrap)
    local r = PANEL.row + dir
    if r < 1 then r = wrap and #OPTS or 1 elseif r > #OPTS then r = wrap and 1 or #OPTS end
    PANEL.row = r
  end
  for _, k in ipairs({ { 'up', -1, pu }, { 'down', 1, pd } }) do
    local name, dir, pad_now = k[1], k[2], k[3]
    if KB.pressed(name) or pad_now then
      row_step(dir, true)
      PANEL.vrep_key, PANEL.vrep = name, CLOCK.t + 0.4
    elseif PANEL.vrep_key == name and (KB.held[name] or (PAD.nav[name] and not lt_block)) and CLOCK.t >= (PANEL.vrep or 0) then
      row_step(dir, false)
      PANEL.vrep = CLOCK.t + 0.08
    end
  end
  if PANEL.row < PANEL.top then PANEL.top = PANEL.row end
  if PANEL.row > PANEL.top + PANEL_ROWS - 1 then PANEL.top = PANEL.row - PANEL_ROWS + 1 end
  local o = OPTS[PANEL.row]
  for _, k in ipairs({ { 'left', -1, pl }, { 'right', 1, pr } }) do
    local name, dir, pad_now = k[1], k[2], k[3]
    if KB.pressed(name) or pad_now then
      panel_step(o, dir)
      PANEL.rep_key, PANEL.rep = name, CLOCK.t + 0.4
    elseif PANEL.rep_key == name and (KB.held[name] or PAD.nav[name]) and o.t == 'slider' and CLOCK.t >= PANEL.rep then
      panel_step(o, dir)
      PANEL.rep = CLOCK.t + 0.06
    end
  end
  if KB.pressed('enter') then
    set_value(o.k, o.d, 'panel')
    if HOST.mom and type(HOST.mom.set) == 'function' then pcall(HOST.mom.set, MOD_ID .. '.' .. o.k, SET[o.k]) end
  end
end

-- ------------------------------------------------------------------------------------------------- frame hooks
local RECOVER = { errors = 0, resets = 0, pause_until = 0, stopped = false }
-- (handles always belong to W.world: world_check drops them the moment another world shows up)
local function reset_camera(why)
  HOST.hud_bridge.active, HOST.hud_bridge.scoped = false, false
  local cam = CAM.cam
  if cam and W.world and same(CAM.world, W.world) then pcall(VIEW.release, cam) end
  if W.world then pcall(HIDE.restore_all, true) end
  forget_all(why)
end
local function failed(where, err)
  RECOVER.errors = RECOVER.errors + 1
  log('%s error %d: %s', where, RECOVER.errors, tostring(err))
  if RECOVER.errors < 5 then return end
  RECOVER.errors = 0
  RECOVER.resets = RECOVER.resets + 1
  if RECOVER.resets > 20 then
    RECOVER.stopped = true
    pcall(reset_camera, 'stopped')
    log('stopped: errors keep coming back (20 resets this session). Please send this log.')
    return
  end
  RECOVER.pause_until = CLOCK.t + 5
  pcall(reset_camera, 'after 5 errors (pausing 5 s)')
end
local function step(dt)
  CLOCK.frame = (CLOCK.frame or 0) + 1
  if finite(dt) and dt > 0 and dt < 1 then CLOCK.dt = dt end
  CLOCK.t = CLOCK.t + CLOCK.dt
  HOST.setup_now()
  world_check()
  local pad = PAD.poll()
  if pad == 'panel' then
    PANEL.open = not PANEL.open
    PAD.nav = { up = true, down = true, left = true, right = true }   -- a D-pad still held from the combo does not move
    log('panel %s (controller)', PANEL.open and 'open' or 'closed')
  elseif pad == 'toggle' and PANEL.open then PANEL.open, pad = false, nil; log('panel closed (controller)') end
  if HOST.pressed('key_toggle') or pad == 'toggle' then
    HOST.session_enabled = not HOST.enabled()
    HOST.notify(HOST.session_enabled and 'FIRST PERSON ON' or 'FIRST PERSON OFF')
  end
  if HOST.pressed('key_reticle') then MARK.toggle_reticle() end
  if HOST.pressed('key_mark') then pcall(MARK.mark_looked) end
  if HOST.pressed('key_reset') or pad == 'reset' then reset_camera('reset key'); HOST.notify('CAMERA RESET') end
  if not CHEF then
    PANEL.input()
    if HOST.ini_dirty and CLOCK.t >= HOST.ini_at then HOST.ini_dirty = false; INI.write() end
  end
end
function PERF.setup()
  if PERF.clock ~= nil then return end
  PERF.clock = false
  local function moves(f)
    if type(f) ~= 'function' then return false end
    local ok1, a = pcall(f)
    if not ok1 or type(a) ~= 'number' then return false end
    local x = 0
    for i = 1, 200000 do x = x + i % 7 end
    local ok2, b = pcall(f)
    return ok2 and type(b) == 'number' and b > a, b and a and (b - a) or 0
  end
  local tsl = SApp and SApp.time_since_launch
  local okt, dt_ = moves(tsl)
  if okt then PERF.clock = function() return tsl() end; PERF.kind = 'Application.time_since_launch'
  elseif moves(os and os.clock) then PERF.clock = os.clock; PERF.kind = 'os.clock'
  else PERF.clock = function() return 0 end; PERF.kind = 'none (no timer moves within a frame)' end
  log('performance timer: %s', PERF.kind)
end
-- once a frame (end of render): the second's figures, shown and (Diagnostic Log) written every 5 s
function PERF.frame()
  PERF.frames, PERF.sum = PERF.frames + 1, PERF.sum + CLOCK.dt
  PERF.worst = max(PERF.worst, CLOCK.dt)
  PERF.mod_sum, PERF.mod_worst = PERF.mod_sum + PERF.mod, max(PERF.mod_worst, PERF.mod)
  PERF.enemy_sum = PERF.enemy_sum + PERF.enemy
  PERF.mod, PERF.enemy = 0, 0
  for k, v in pairs(PERF.secs) do PERF.sec_sum[k] = (PERF.sec_sum[k] or 0) + v; PERF.secs[k] = 0 end
  for k, v in pairs(PERF.cnt) do PERF.cnt_sum[k] = (PERF.cnt_sum[k] or 0) + v; PERF.cnt[k] = 0 end
  if PERF.sum >= 1 then
    local n = PERF.frames
    PERF.shown = { fps = n / PERF.sum, avg = PERF.sum / n * 1000, worst = PERF.worst * 1000,
                   mod = PERF.mod_sum / n * 1000, mod_worst = PERF.mod_worst * 1000, enemy = PERF.enemy_sum / n * 1000,
                   enemies = #ENEMY.list, secs = {} }
    for k, v in pairs(PERF.sec_sum) do PERF.shown.secs[k] = v / n * 1000; PERF.sec_sum[k] = 0 end
    PERF.shown.cnt = {}
    for k, v in pairs(PERF.cnt_sum) do PERF.shown.cnt[k] = v / n; PERF.cnt_sum[k] = 0 end
    PERF.frames, PERF.sum, PERF.worst, PERF.mod_sum, PERF.mod_worst, PERF.enemy_sum = 0, 0, 0, 0, 0, 0
    if SET.perf and SET.diagnostics and CLOCK.t >= PERF.log_at then
      PERF.log_at = CLOCK.t + 5
      local p = PERF.shown
      local parts = {}
      for _, k in ipairs({ 'hide', 'icons', 'learn' }) do parts[#parts + 1] = fmt('%s %.2f', k, p.secs[k] or 0) end
      log('performance: %.0f fps, frame %.1f ms (worst %.1f), mod %.2f ms (worst %.2f; enemy distance %.2f, %d enemies listed; %s)',
        p.fps, p.avg, p.worst, p.mod, p.mod_worst, p.enemy, p.enemies, table.concat(parts, ', '))
      -- (1.0.4, the performance work: where the time goes inside each part; camera = the view's own work, without
      -- hiding, icons and enemy distance)
      local S_ = p.secs
      local cam_ms = (S_.view or 0) - (S_.hide or 0) - (S_.icons or 0) - p.enemy
      log('performance parts: update %.2f, camera %.2f, hide (head %.2f, meshes %.2f, gear %.2f), icons (find %.2f, draw %.2f; %.0f items known, %.0f checked, %.1f people, %.1f markers, %.0f rectangles a frame)',
        S_.update or 0, max(0, cam_ms), S_.hide_head or 0, S_.hide_meshes or 0, S_.hide_gear or 0,
        S_.icons_find or 0, S_.icons_draw or 0, (p.cnt and p.cnt.items) or 0, (p.cnt and p.cnt.checked) or 0,
        (p.cnt and p.cnt.people) or 0, (p.cnt and p.cnt.markers) or 0, (p.cnt and p.cnt.rects) or 0)
    end
  end
end
function PERF.text()
  local p = PERF.shown
  if not p then return nil end
  return fmt('%d FPS %.1f MS W%.0f  MOD %.2f W%.1f EN %.2f', floor(p.fps + 0.5), p.avg, p.worst, p.mod, p.mod_worst, p.enemy)
end
local function frame_update(dt)
  if RECOVER.stopped then return end
  PERF.setup()
  local t0 = PERF.now()
  local ok, err = pcall(step, dt)
  PERF.add('update', t0)
  PERF.mod = PERF.mod + (PERF.now() - t0)
  if not ok then failed('update', err) end
end
-- ------------------------------------------------------------------------------------------------- icons and reticle
-- Precise Interaction Icons: the game places its own icons from its third-person camera, so in first person they
-- drift, and nothing in Lua can hide or move them. The mod draws its own marker exactly over each pickup of a kind
-- it has learned. Learning: when you press your interact button (E / controller X) next to something that has been
-- lying still, and within 1.5 s it is gone or picked up (moved), its kind is learned (helldiver_pov_learned.txt).
-- Centre Reticle: with Aim Alignment Smart the game's aim point is the middle of the screen; snipers show no reticle
-- there, so the mod can draw one (for weapons marked with F8, or always).
local MARK_RANGE = { 0, 8, 25, 50, 100 }   -- (0.5.60: 100 m, the tester - to find items without walking up to them)
-- the units that sit at your feet as part of your Helldiver (seen in game, 0.4.7)
local BODY_KINDS = {}
for _, k in ipairs({ 'd40f23a128bd988d', '765d732996def801', '59f12be4589fa7e0', '42d0377a765934fa', '10f026a78c8b3faa',
  '01fba62031a1b766', '00c3cdc49c9ec49a', '5fd5498e1b3d7418', 'ebd33067cf99fed3', '0b593bace7741493', 'fb2991eb207c82f1',
  '1770177dd39fe545', '4f8751204c1164d6', '40ae90fff236865b', '4ca4e63e7357d4b4', 'daa2ad2647034436' }) do BODY_KINDS[k] = true end
local MARK_MAX = 40
MARK = { gui = nil, world = nil, nworlds = 0, ids = {}, used = 0, n = 0, shown = false, redraw = false,
         items = {}, scan = nil, next = 0, near = {}, nscan = nil, nnext = 0, watch = nil, press_was = false,
         heads = {}, heads_at = 0, carriers = {}, mpos = {}, moving = {}, mounts = {} }
-- (0.5.42: the Grenadier Battlement - the tester's F11 on it, clip 15:17:09 - carries a grenade launcher unit, which
-- was marked GL; support weapons within 2.5 m of one are not marked)
local MOUNT_KINDS = { ['29ae906ea485a7fa'] = true }
function MARK.forget()          -- the world went away: drop every handle, call nothing
  -- (1.0.5, the tester's screenshot: markers from a mission stayed on screen on the ship. Handles are now also dropped
  -- when the list of worlds changes, while the screen GUI's own world lives on - so that GUI is removed first,
  -- only if its world is still in the game's list.)
  if MARK.gui and MARK.world and world_listed(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end
  MARK.gui, MARK.world, MARK.ids, MARK.used, MARK.shown = nil, nil, {}, 0, false
  if MARK.text_reset then MARK.text_reset() end
  MARK.items, MARK.scan, MARK.near, MARK.nscan, MARK.watch, MARK.heads = {}, nil, {}, nil, nil, {}
  MARK.carriers, MARK.mpos, MARK.moving, MARK.others, MARK.taken, MARK.mounts = {}, {}, {}, {}, {}, {}
  MARK.ipos = {}                     -- (1.0.4: each item's last place and when to ask again)
  MARK.iarr, MARK.isw, MARK.cands = {}, 1, {}   -- (1.0.4: the sweep's list, where it is, the 80 nearest to be marked)
  MARK.body_watch, MARK.bodyk, MARK.hd_roots = nil, nil, nil
end
local function world_exists(w)
  for _, x in ipairs(worlds_now()) do if same(x, w) then return true end end
  return false
end
function MARK.ensure()
  if MARK.gui then
    if #worlds_now() == MARK.nworlds and world_exists(MARK.world) then return true end
    if world_exists(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end
    MARK.gui, MARK.ids, MARK.used, MARK.shown = nil, {}, 0, false
    MARK.text_reset()
  end
  if MARK.failed then return false end
  local tw, nworlds = PANEL.target()
  if not tw then return false end
  local gui = try(SWorld.create_screen_gui, tw, 'scale', 1, 1)
  if not gui then MARK.failed = true; log('icons: no screen GUI (icons and reticle stay off)') return false end
  MARK.gui, MARK.world, MARK.nworlds, MARK.ids, MARK.used = gui, tw, nworlds, {}, 0
  MARK.text_reset()
  return true
end
-- one rectangle (pixels from the bottom left). The rectangles are kept and moved each frame; if the engine gives no
-- handle for them, the whole GUI is drawn again each frame instead.
-- (1.0.4, the performance work: a rectangle already showing with the same place, size and colour is not sent again -
-- with ~1500 rectangles at 40 markers, re-sending them all every frame was most of the drawing time)
-- (1.0.4, the tester's clip: kept from one frame to the next, the game's Color objects drew every marker in one flat
-- grey - under Chef Shared Loader 1.5.1 a Color is a slot for the frame it was made in. Only the numbers are kept here
-- (one table per colour, so the same colour is the same table); the Color itself is made when a rectangle is sent.)
function MARK.color(a, r, g, b)
  local key = ((a * 256 + r) * 256 + g) * 256 + b
  local c = MARK.colors[key]
  if c == nil then c = { a, r, g, b, mc = true }; MARK.colors[key] = c end
  return c
end
-- (1.1.1 fifth test: icons lost their colour again getting in and out of mechs. Each engine colour is one of the
-- loader's per-frame colours; hundreds in a frame (every moving rectangle one each, the Mech HUD redrawing) spoil
-- others. Now one engine colour per distinct colour per frame.)
local function engine_color(c)
  if type(c) == 'table' and rawget(c, 'mc') then
    local f = CLOCK.frame or 0
    if c.ef ~= f or c.es == nil then c.es, c.ef = S.Color(c[1], c[2], c[3], c[4]), f end
    return c.es
  end
  return c
end
MARK.colors = {}
-- (1.1.1 sixth test: icons still lost their colour now and then - in and out of mechs, out of them too - and then
-- stayed that way. A rectangle that does not move is never sent again, so one bad colour (from a frame where the
-- engine's colours were spoiled, whatever spoils them) stuck for as long as you stood still. Now a rolling window
-- re-sends MARK.REFRESH rectangles a frame even when nothing changed: any rectangle is put right within a second.)
MARK.REFRESH = 10      -- (1.1.1 seventh test, the tester: 40 is more than needed)
local function refresh_window()
  if MARK.ref_f == CLOCK.frame then return end
  MARK.ref_f = CLOCK.frame
  local lo = MARK.ref_hi or 0
  if lo >= (MARK.used or 0) then lo = 0 end
  MARK.ref_lo, MARK.ref_hi = lo, lo + MARK.REFRESH
end
function MARK.rect(x, y, w, h, c)
  -- (1.1.1 seventh test: labels went from white to grey and pictures from gold to white, worse with distance and
  -- changing as you move - "losing and regaining colour but not really". Pictures and labels were drawn at fractions of
  -- a pixel (cells of size / n, labels under a picture of fractional size), and a rectangle between pixels is blended
  -- with what is round it. Every rectangle now starts and ends on whole pixels.)
  local x1, y1 = floor(x + 0.5), floor(y + 0.5)
  local x2, y2 = floor(x + w + 0.5), floor(y + h + 0.5)
  if w > 0 and x2 <= x1 then x2 = x1 + 1 end
  if h > 0 and y2 <= y1 then y2 = y1 + 1 end
  x, y, w, h = x1, y1, x2 - x1, y2 - y1
  -- (1.1.1 eighth test: labels went grey further away and white again when aiming. Every rectangle was on one layer,
  -- so which one is on top went by its slot - and slots are handed out again as markers come and go: a label's dark
  -- plate (alpha 200) could land over its letters. Backgrounds, gold and white now each have their own layer.)
  local z = (MARK.z or 880) + (MARK.dz or 0)
  MARK.n = MARK.n + 1
  local i = MARK.n
  local id = not MARK.redraw and MARK.ids[i] or nil
  if MARK.rc_of ~= MARK.ids then MARK.rc, MARK.rc_of = {}, MARK.ids end
  if id ~= nil then
    local rc = MARK.rc[i]
    refresh_window()
    if rc and rc[1] == x and rc[2] == y and rc[3] == w and rc[4] == h and rc[5] == c and rc[6] == z
       and not (i > MARK.ref_lo and i <= MARK.ref_hi) then return end
    if pcall(S.Gui.update_rect, MARK.gui, id, Vec(x, y, z), S.Vector2(w, h), engine_color(c)) then
      if rc then rc[1], rc[2], rc[3], rc[4], rc[5], rc[6] = x, y, w, h, c, z else MARK.rc[i] = { x, y, w, h, c, z } end
      return
    end
    MARK.redraw = true
    log('icons: moving a rectangle failed: drawn again each frame')
  end
  local ok, nid = pcall(S.Gui.rect, MARK.gui, Vec(x, y, z), S.Vector2(w, h), engine_color(c))
  if not MARK.redraw then
    if ok and nid ~= nil then MARK.ids[i] = nid; MARK.rc[i] = { x, y, w, h, c, z }
    else MARK.redraw = true; log('icons: the GUI gives no rectangle handles: drawn again each frame') end
  end
end
function MARK.finish()
  PERF.count('rects', MARK.n)
  if MARK.redraw then MARK.shown = MARK.n > 0 return end
  if MARK.rc_of ~= MARK.ids then MARK.rc, MARK.rc_of = {}, MARK.ids end
  for i = MARK.n + 1, MARK.used do
    local id = MARK.ids[i]
    -- (1.0.4: hidden once, not again every frame)
    if id ~= nil and MARK.rc[i] ~= false then
      pcall(S.Gui.update_rect, MARK.gui, id, Vec(-100, -100, 880), S.Vector2(0, 0), engine_color(MARK.color(0, 0, 0, 0)))
      MARK.rc[i] = false
    end
  end
  MARK.used = max(MARK.used, MARK.n)
  MARK.text_finish()
  MARK.shown = MARK.n > 0 or (MARK.tn or 0) > 0
end
function MARK.hide()
  if not MARK.shown or not MARK.gui then return end
  if MARK.redraw or not (#worlds_now() == MARK.nworlds and world_exists(MARK.world)) then
    if world_exists(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end
    MARK.gui, MARK.ids, MARK.used, MARK.shown = nil, {}, 0, false
    MARK.text_reset()
    return
  end
  MARK.n, MARK.tn = 0, 0
  MARK.finish()
end
-- the camera as it is drawn this frame: position, forward, right, up, and pixels per unit at distance 1
local function mark_view(cam, height)
  local px, py, pz = xyz(try(SCam.world_position, cam))
  local pose = try(SCam.world_pose, cam)
  local fx, fy, fz = nil, nil, nil
  if pose then fx, fy, fz = xyz(try(Mat.forward, pose)) end
  local fov = try(SCam.vertical_fov, cam)
  if not px or not fx or not finite(fov) or fov <= 0 then return nil end
  local l = sqrt(fx * fx + fy * fy)
  if l < 1e-3 then return nil end
  local rx, ry = fy / l, -fx / l
  return { px, py, pz, fx, fy, fz, rx, ry, ry * fz, -rx * fz, rx * fy - ry * fx, f = (height / 2) / math.tan(fov / 2) }
end
local function mark_project(v, x, y, z, width, height)
  local dx, dy, dz = x - v[1], y - v[2], z - v[3]
  local depth = dx * v[4] + dy * v[5] + dz * v[6]
  if depth < 0.3 then return nil end
  local sx = width / 2 + (dx * v[7] + dy * v[8]) / depth * v.f
  local sy = height / 2 + (dx * v[9] + dy * v[10] + dz * v[11]) / depth * v.f
  if sx < -20 or sx > width + 20 or sy < -20 or sy > height + 20 then return nil end
  return sx, sy
end
-- (1.1.3) one text in the game font (x left, y the baseline, pixels from the bottom left), kept from frame to frame
-- like the rectangles: moved / changed with Gui.update_text, the unused ones moved off screen. Sent again every 30
-- frames even when unchanged (the colour lesson of 1.1.1). If the engine refuses, the pixel font from then on.
MARK.tids, MARK.tused, MARK.trc, MARK.tn = {}, 0, {}, 0
function MARK.text_reset() MARK.tids, MARK.tused, MARK.trc, MARK.tn = {}, 0, {}, 0 end
local function gfont_fail(what)
  GF.off = true
  log('text: %s - the pixel font from now on', what)
  for i, id in pairs(MARK.tids) do
    if MARK.gui then pcall(S.Gui.update_text, MARK.gui, id, ' ', GFONT, 10, GFONT_MAT, Vec(-1000, -1000, 880), engine_color(MARK.color(0, 0, 0, 0))) end
    MARK.tids[i] = nil
  end
end
function MARK.text(str, x, y, size, c)
  local z = (MARK.z or 880) + (MARK.dz or 0)
  MARK.tn = (MARK.tn or 0) + 1
  local i = MARK.tn
  local id = not MARK.redraw and MARK.tids[i] or nil
  if id ~= nil then
    local rc = MARK.trc[i]
    if rc and rc[1] == str and rc[2] == x and rc[3] == y and rc[4] == size and rc[5] == c and rc[6] == z
       and (CLOCK.frame or 0) % 30 ~= i % 30 then return true end
    if pcall(S.Gui.update_text, MARK.gui, id, str, GFONT, size, GFONT_MAT, Vec(x, y, z), engine_color(c)) then
      MARK.trc[i] = { str, x, y, size, c, z }
      return true
    end
    gfont_fail('moving a text failed')
    return false
  end
  local ok, nid = pcall(S.Gui.text, MARK.gui, str, GFONT, size, GFONT_MAT, Vec(x, y, z), engine_color(c))
  if not ok then gfont_fail('the engine refused a text'); return false end
  if not MARK.redraw then
    if nid ~= nil then MARK.tids[i], MARK.trc[i] = nid, { str, x, y, size, c, z }
    else gfont_fail('no handle for a text') end
  end
  return true
end
-- texts not drawn this frame go off screen (once)
function MARK.text_finish()
  if MARK.redraw then return end
  for i = (MARK.tn or 0) + 1, MARK.tused do
    local id = MARK.tids[i]
    if id ~= nil and MARK.trc[i] ~= false then
      pcall(S.Gui.update_text, MARK.gui, id, ' ', GFONT, 10, GFONT_MAT, Vec(-1000, -1000, 880), engine_color(MARK.color(0, 0, 0, 0)))
      MARK.trc[i] = false
    end
  end
  MARK.tused = max(MARK.tused, MARK.tn or 0)
end
-- a short label centred above (cx, y0) - the game font when it is loaded, else the panel's pixel font (rows as runs)
local KNOWN_LABEL = {}
function MARK.label(text, cx, y0, p, c, bg)
  text = tostring(text):upper()
  if MARK.gui and game_font() then
    local size = 7 * p * 1.4
    local w = floor(gfont_width(MARK.gui, text, size) + 0.5)
    local x0 = floor(cx - w / 2)
    MARK.dz = 0
    MARK.rect(x0 - p, y0 - p, w + 2 * p, 9 * p, bg)
    MARK.dz = 2
    local done = MARK.text(text, x0, y0, size, c)
    MARK.dz = nil
    if done then return end
  end
  local w = #text * 6 * p - p
  local x0 = floor(cx - w / 2)
  MARK.dz = 0
  MARK.rect(x0 - p, y0 - p, w + 2 * p, 9 * p, bg)
  MARK.dz = 2
  for i = 1, #text do
    local g = FONT[text:sub(i, i)]
    if g then
      for row = 1, 7 do
        local bits, start = g[row], nil
        for col = 0, 5 do
          local on = col < 5 and floor(bits / 2 ^ (4 - col)) % 2 == 1
          if on then start = start or col
          elseif start then
            MARK.rect(x0 + (i - 1) * 6 * p + start * p, y0 + (7 - row) * p, (col - start) * p, p, c)
            start = nil
          end
        end
      end
    end
  end
  MARK.dz = nil
end
local function diamond(cx, cy, s, c)
  MARK.rect(cx - s, cy - 0.3 * s, 2 * s, 0.6 * s, c)
  MARK.rect(cx - 0.62 * s, cy + 0.3 * s, 1.24 * s, 0.35 * s, c)
  MARK.rect(cx - 0.62 * s, cy - 0.65 * s, 1.24 * s, 0.35 * s, c)
  MARK.rect(cx - 0.26 * s, cy + 0.65 * s, 0.52 * s, 0.35 * s, c)
  MARK.rect(cx - 0.26 * s, cy - s, 0.52 * s, 0.35 * s, c)
end

-- (0.5.47) a game icon as rectangles, centred on (cx, cy), size pixels across
function MARK.art_of(k)
  local key = ICON_ART_KIND[k]
  if not key then
    -- (samples only by label: RS is also the resupply box's label)
    local lab = ICON_GROUP[k] == 'samples' and ICON_BUILTIN[k] or nil
    key = lab and ICON_ART_LABEL[lab]
  end
  return key and ICON_ART[key] or nil
end
function MARK.art(art, cx, cy, size, dark, gold, white)
  local c = size / art.n
  local x0, ytop = cx - size / 2, cy + size / 2
  for k, part in ipairs({ { art.o, dark }, { art.a, gold }, { art.b, white } }) do
    local r, col = part[1], part[2]
    MARK.dz = k - 1                                   -- (outline under gold under white)
    for i = 1, #r, 4 do
      MARK.rect(x0 + r[i] * c, ytop - (r[i + 1] + r[i + 3]) * c, r[i + 2] * c, r[i + 3] * c, col)
    end
  end
  MARK.dz = nil
end
local function u_of(it) return it.u end
-- the start of a kind's id as its label: 2 characters, more if another kind the mod knows starts the same (0.5.20)
MARK.short = {}
function MARK.short_id(k)
  if MARK.short_v ~= LEARNED.version then MARK.short, MARK.short_v = {}, LEARNED.version end
  local l = MARK.short[k]
  if l then return l end
  local n = 2
  local function clash(len)
    local pre = k:sub(1, len)
    for o in pairs(ICON_BUILTIN) do if o ~= k and o:sub(1, len) == pre then return true end end
    for o in pairs(LEARNED.icon) do if o ~= k and o:sub(1, len) == pre then return true end end
    return false
  end
  while n < 6 and clash(n) do n = n + 1 end
  l = k:sub(1, n):upper()
  MARK.short[k] = l
  if SET.diagnostics then log('icons: label %s for %s%s', l, k, KNOWN_NAMES[k] and (' (' .. KNOWN_NAMES[k] .. ')') or '') end
  return l
end
function MARK.learned_note(k)
  local n = 0
  for _ in pairs(LEARNED.icon) do n = n + 1 end
  local name = KNOWN_NAMES[k]
  HOST.notify(name and ('ICON LEARNED: ' .. name:upper()) or fmt('ICON LEARNED (%d)', n))
end
-- learning: things lying still near your feet, and what happens to them after you press interact
function MARK.learn(me, rx, ry, rz)
  local w = W.world
  local _, _, _, bfx, bfy = body_frame(me)
  -- find them (slowly)
  if CLOCK.t >= MARK.nnext then
    local s = MARK.nscan
    if not s then
      local units = try(SWorld.units, w)
      if type(units) ~= 'table' then MARK.nnext = CLOCK.t + 2 return end
      s = { units = units, i = 0 }
      MARK.nscan = s
      -- where every Helldiver stands (alive or not): the units of a Helldiver's own body sit exactly there
      MARK.hd_roots = {}
      for _, hu in pairs(helldivers(w)) do
        local hx, hy, hz = xyz(try(SUnit.world_position, hu, 1))
        if hx then MARK.hd_roots[#MARK.hd_roots + 1] = { hx, hy, hz } end
      end
      MARK.bodyk = {}
    end
    local cands = HIDE.gear and HIDE.gear.cands or {}
    local last = min(#s.units, s.i + 150)
    for i = s.i + 1, last do
      local u = s.units[i]
      -- (0.5.12: what lies close under your chest - a sample container you crouch on - is also a possible piece of
      -- gear on you, and 0.5.11 never looked at those here; they are now followed, and told apart at the press)
      if not MARK.near[u] and not same(u, me) and try(SUnit.alive, u) == true and not is_bad(u)
         and num_cams(u) == 0 then
        local x, y, z = xyz(try(SUnit.world_position, u, 1))
        -- (lying on a dropped sample container put it at your feet, where 0.5.5 looked away: only your own body's
        -- units are skipped there, by kind)
        local k = x and unit_kind(u)
        local body = k and BODY_KINDS[k]
        local apart = true
        if body then
          for _, r in ipairs(MARK.hd_roots or {}) do if dist(x, y, z, r[1], r[2], r[3]) < 0.3 then apart = false break end end
          if dist(x, y, z, rx, ry, rz) < 1.5 then MARK.bodyk[#MARK.bodyk + 1] = { u = u, k = k, apart = apart } end
        end
        -- (0.5.13 followed body kinds lying "apart" - the list of Helldivers was empty for a moment, and a plate of your
        -- own body was learned under your feet. The sample container turned out to be another unit: never again.)
        if x and k and dist(x, y, z, rx, ry, rz) < 4 and z - rz < 0.8 and not body
           and not is_helldiver(u) and not head_of(u) then
          MARK.near[u] = { k = k, x = x, y = y, z = z, still = CLOCK.t, o = { x, y, z, rx, ry, bfx, bfy } }
        end
      end
    end
    s.i = last
    if last >= #s.units then MARK.nscan = nil; MARK.nnext = CLOCK.t + 1 end
  end
  -- follow them
  for u, e in pairs(MARK.near) do
    if not e.gone then
      if try(SUnit.alive, u) ~= true then
        e.gone = CLOCK.t
        if SET.diagnostics and not e.watched and dist(e.x, e.y, e.z, rx, ry, rz) < 2 then
          log('icons: something next to you disappeared: %s, %.1f m (%s)', e.k, dist(e.x, e.y, e.z, rx, ry, rz),
            CLOCK.t - e.still >= 1.0 and 'had been lying still' or 'was moving')
        end
      else
        local x, y, z = xyz(try(SUnit.world_position, u, 1))
        if not x then
          e.gone = CLOCK.t
        else
          if dist(x, y, z, e.x, e.y, e.z) > 0.05 then e.moved_t = CLOCK.t; e.mx, e.my, e.mz = x, y, z end
          -- moving along with you (same step as your feet this frame): it rides on you, never learned
          if e.px and MARK.rp then
            local sx, sy, sz = x - e.px, y - e.py, z - e.pz
            local mx2, my2, mz2 = rx - MARK.rp[1], ry - MARK.rp[2], rz - MARK.rp[3]
            local step = sqrt(mx2 * mx2 + my2 * my2 + mz2 * mz2)
            if step > 0.03 and dist(sx, sy, sz, mx2, my2, mz2) < 0.25 * step then e.with = (e.with or 0) + 1 else e.with = 0 end
            if (e.with or 0) >= 10 then e.rider = true end
          end
          e.px, e.py, e.pz = x, y, z
          -- on the ground (not on you): it stays put in the world while you walk or turn
          local o = e.o
          if o then
            if dist(x, y, z, o[1], o[2], o[3]) > 0.05 then
              e.o, e.ground = { x, y, z, rx, ry, bfx, bfy }, false
            elseif not e.ground and (dist(rx, ry, 0, o[4], o[5], 0) > 0.5
                   or (bfx and o[6] and bfx * o[6] + bfy * o[7] < 0.9)) then
              e.ground = true
            end
          end
          if not e.watched then
            if e.moved_t then e.x, e.y, e.z, e.still, e.moved_t = x, y, z, CLOCK.t, nil end
            if dist(x, y, z, rx, ry, rz) > 5 then MARK.near[u] = nil end
          end
        end
      end
    elseif CLOCK.t - e.gone > 2 then
      MARK.near[u] = nil
    end
  end
  MARK.rp = { rx, ry, rz }
  -- your interact button (E, or X on a controller)
  -- (the tester's controller interacts with A; 0.5.2 listened for X only)
  local down, src = KB.down('e'), 'E'
  if not down then
    local P, n = PAD.device()
    if P then
      if PAD.down(P, n, 'interact_a') then down, src = true, 'A' elseif PAD.down(P, n, 'interact_x') then down, src = true, 'X' end
    end
  end
  if down and not MARK.press_was then
    local list = {}
    for u, e in pairs(MARK.near) do
      -- (not what rides on you - backpack, stowed weapon: they stand still when you do - only things on the ground)
      local gc = HIDE.gear and HIDE.gear.cands
      -- (0.5.7: a sample container dropped off your back was still listed as gear on you; only gear riding on you
      -- now - and nothing that has moved along with you, like the parts that come and go when you climb)
      -- (anything that could be gear on you only counts once it has shown it lies on the ground)
      if not e.gone and not e.rider and dist(e.x, e.y, 0, rx, ry, 0) <= 3.5 and e.z - rz < 0.8
         and not (gc and gc[u] and not e.ground) then
        e.watched, e.moved_t, e.mx = true, nil, nil
        local sx0 = xyz(try(SUnit.local_scale, u, 1))
        list[#list + 1] = { u = u, e = e, d = dist(e.x, e.y, e.z, rx, ry, rz), s0 = sx0, still = CLOCK.t - e.still >= 1.0 }
      end
    end
    -- (0.5.3: the ammo box was already gone when the press was seen - the game takes it on the same frame. Anything
    -- that had been lying still within reach and vanished in the last 0.7 s counts as picked up.)
    local just
    local gcj = HIDE.gear and HIDE.gear.cands
    for u, e in pairs(MARK.near) do
      if e.gone and not e.rider and not (gcj and gcj[u] and not e.ground) and CLOCK.t - e.gone <= 1.0 and e.gone - e.still >= 0.5 and dist(e.x, e.y, 0, rx, ry, 0) <= 3.5
         and (not just or dist(e.x, e.y, e.z, rx, ry, rz) < just.d) then
        just = { e = e, d = dist(e.x, e.y, e.z, rx, ry, rz) }
      end
    end
    if just then
      if SET.diagnostics then log('icons: interact pressed (%s) just after %s vanished %.1f m away', src, just.e.k, just.d) end
      if LEARNED.add('icon', just.e.k, 'gone as you pressed interact') then MARK.learned_note(just.e.k) end
      list = {}
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    if #list > 0 then MARK.watch = { t = CLOCK.t, list = list } end
    if SET.diagnostics and not just then
      local ks = {}
      for i = 1, min(6, #list) do ks[i] = fmt('%s %.1f m', list[i].e.k, list[i].d) end
      local all = 0
      for _ in pairs(MARK.near) do all = all + 1 end
      local bk = {}
      for _, b in ipairs(MARK.bodyk or {}) do bk[#bk + 1] = b.k:sub(1, 4) .. (b.apart and ' apart' or ' at feet') end
      log('icons: interact pressed (%s); %d things within reach (%s), %d near you; body kinds within 1.5 m: %s', src, #list,
        table.concat(ks, ', '), all, #bk > 0 and table.concat(bk, ', ') or 'none')
      MARK.body_watch = { t = CLOCK.t, list = MARK.bodyk or {} }
    end
  end
  MARK.press_was = down
  -- (diagnostics: did any of those body-kind units vanish after the press?)
  local bw = MARK.body_watch
  if bw and CLOCK.t - bw.t > 3 then
    MARK.body_watch = nil
    local gone = {}
    for _, b in ipairs(bw.list) do if try(SUnit.alive, b.u) ~= true then gone[#gone + 1] = b.k .. (b.apart and ' (apart)' or ' (at feet)') end end
    if #gone > 0 then log('icons: body-kind units gone after the press: %s', table.concat(gone, ', ')) end
  end
  local wch = MARK.watch
  if wch then
    local hit
    for _, it in ipairs(wch.list) do
      local e = it.e
      -- (0.5.3 learned a hellpod lid kicked as you pressed: moved only counts when it is now on you, carried)
      local how = (e.gone and 'gone') or (e.mx and dist(e.mx, e.my, e.mz, e.x, e.y, e.z) > 0.3 and
        (dist(e.mx, e.my, e.mz, rx, ry, rz + 1.1) < 0.9 and 'picked up' or 'moved')) or nil
      if not how and it.s0 and not e.gone and CLOCK.t - (it.sc_t or 0) > 0.25 then
        it.sc_t = CLOCK.t
        local s1 = xyz(try(SUnit.local_scale, u_of(it), 1))
        if s1 and abs(it.s0) > 1e-6 and s1 / it.s0 < 0.5 then how = 'shrunk' end
      end
      if how then it.how = how end
      if how and how ~= 'moved' and it.still and not e.rider and (not hit or it.d < hit.d) then hit = it end
    end
    if hit or CLOCK.t - wch.t > 3 then
      for _, it in ipairs(wch.list) do it.e.watched = nil end
      MARK.watch = nil
      if SET.diagnostics then
        local parts, same_n = {}, 0
        for _, it in ipairs(wch.list) do
          if it.how then
            local e = it.e
            local to = (it.how == 'moved' and e.mx) and fmt(' to %.1f m from your feet, %.1f m up', dist(e.mx, e.my, 0, rx, ry, 0), e.mz - rz) or ''
            parts[#parts + 1] = fmt('%s %s%s%s', e.k, it.how, to, it.still and '' or ' (was moving)')
          else same_n = same_n + 1 end
        end
        log('icons: after the press: %s; %d unchanged', #parts > 0 and table.concat(parts, ', ') or 'nothing changed', same_n)
      end
      if hit and LEARNED.add('icon', hit.e.k, hit.how .. ' after you pressed interact') then MARK.learned_note(hit.e.k) end
      -- (0.5.41, the tester: the keycard / mining site coordinates (8A2) kept their marker after being picked up -
      -- the log shows the unit stays where it lay, alive and unmoved. When nothing changed, the nearest thing within
      -- 2 m, if it is a marked mission item, counts as taken: that one unit is not marked again this mission.)
      local first = wch.list[1]
      if not hit and first and first.d <= 2.0 and ICON_GROUP[first.e.k] == 'mission' and LEARNED.has('icon', first.e.k) then
        MARK.taken = MARK.taken or {}
        MARK.taken[first.u] = true
        if SET.diagnostics then log('icons: %s stayed where it lay after the press: taken, no longer marked', first.e.k) end
      end
    end
  end
end

-- the learned pickups around you (slowly), then each frame where they are
function MARK.icons(view, width, height, range, rx, ry, rz)
  -- (1.0.4: timed in two parts - finding the items, drawing them - for the performance work)
  local t_find = PERF.now()
  local w = W.world
  if CLOCK.t >= MARK.next then
    local s = MARK.scan
    if not s then
      local units = try(SWorld.units, w)
      if type(units) ~= 'table' then MARK.next = CLOCK.t + 2 return end
      s = { units = units, i = 0 }
      MARK.scan = s
    end
    local last = min(#s.units, s.i + 150)
    for i = s.i + 1, last do
      local u = s.units[i]
      if not MARK.items[u] and not MARK.carriers[u] and not (MARK.not_carrier and MARK.not_carrier[u])
         and try(SUnit.alive, u) == true and not is_bad(u) then
        local k = unit_kind(u)
        if k and MOUNT_KINDS[k] then
          -- (0.5.42: an emplacement whose weapon is a support weapon unit - the Grenadier Battlement's launcher)
          if not MARK.mounts[u] then
            local x, y, z = xyz(try(SUnit.world_position, u, 1))
            if x then MARK.mounts[u] = { x, y, z } end
          end
        elseif k and LEARNED.has('icon', k) then
          local x, y, z = xyz(try(SUnit.world_position, u, 1))
          if x and dist(x, y, z, rx, ry, rz) < range + 15 then
            MARK.items[u] = k
            local arr = MARK.iarr or {}; MARK.iarr = arr; arr[#arr + 1] = u   -- (1.0.4: the sweep's list)
          end
        elseif not (k and (ENEMY.PATH_KINDS[k] or ENEMY.CHAR_KINDS[k] or ENEMY.EXTRA[k] or (LEARNED.aim[k] and not AIM_NEVER[k])))
            and not ENEMY.chars[u] and head_of(u) and not is_helldiver(u) then
          -- (0.5.12: SEAF soldiers' machine guns and EATs were marked on their backs: anyone with a head carries)
          -- (1.0.4: but not enemies. Every bug and bot with a head was a carrier: hundreds of them in a big fight,
          -- each one checked against every marker every frame, and a mine next to a bug was hidden)
          local x, y, z = xyz(try(SUnit.world_position, u, 1))
          if x and dist(x, y, z, rx, ry, rz) < range + 20 then
            MARK.carriers[u] = true
            -- (1.0.4, Diagnostic Log: each new kind watched for carried gear, once - to find any other enemies)
            if SET.diagnostics and k then
              MARK.carrier_said = MARK.carrier_said or {}
              if not MARK.carrier_said[k] then
                MARK.carrier_said[k] = true
                log('icons: watching %s for carried gear (someone with a head, not a Helldiver)', k)
              end
            end
          end
        end
      end
    end
    s.i = last
    if last >= #s.units then MARK.scan = nil; MARK.next = CLOCK.t + 2 end
  end
  -- chests of Helldivers and anyone else with a head (SEAF soldiers): something there is being carried (no marker)
  -- (0.5.41, the tester: support weapons, backpacks and the sample container still showed on other players, not
  -- always. 0.5.40 read where everyone was only every 0.25 s - a teammate running at 5 m/s had moved 1.25 m away
  -- from his own gear by then. Helldivers are now read every frame (others with a head every 0.25 s), and anything
  -- above someone's feet, within 0.75 m sideways and 0.3-2 m up, is on them too (gear on the hip or the back is
  -- further than 0.9 m from the chest point).)
  -- (only someone standing up - head 1 m or more above their feet - for the chest test: a dead Helldiver lying next
  -- to his dropped sample container would hide it)
  local function add(u, into)
    local n = head_of(u)
    local x, y, z = nil, nil, nil
    if n then x, y, z = xyz(try(SUnit.world_position, u, n)) end
    local fx_, fy_, fz_ = nil, nil, nil
    if x then fx_, fy_, fz_ = xyz(try(SUnit.world_position, u, 1)) end
    if x and fz_ then into[#into + 1] = { x, y, z - 0.45, fx_, fy_, fz_, z - fz_ >= 1.0 } end
    return x, y, z
  end
  local heads = {}
  for _, u in pairs(helldivers(w)) do
    if try(SUnit.alive, u) == true and not is_bad(u) then add(u, heads) end
  end
  if CLOCK.t >= MARK.heads_at then
    MARK.others, MARK.heads_at = {}, CLOCK.t + 0.25
    -- (1.0.4, the tester's defence log: 20-35 "people" watched - most of them armour pieces, yours and your
    -- teammates': each has its own head bone right on its wearer's head. Those are dropped for good.)
    MARK.not_carrier = MARK.not_carrier or setmetatable({}, { __mode = 'k' })
    local nh = #heads
    for u in pairs(MARK.carriers) do
      local x, y, z
      if try(SUnit.alive, u) == true and not ENEMY.chars[u] then x, y, z = add(u, MARK.others) end
      if x then
        for i = 1, nh do
          local hh = heads[i]
          if dist(x, y, z - 0.45, hh[1], hh[2], hh[3]) < 0.05 then
            MARK.others[#MARK.others] = nil; MARK.not_carrier[u] = true; x = nil
            break
          end
        end
      end
      if not x or dist(x, y, z, rx, ry, rz) > range + 40 then MARK.carriers[u] = nil end
    end
  end
  for _, h in ipairs(MARK.others or {}) do heads[#heads + 1] = h end
  MARK.heads = heads
  PERF.count('people', #heads)
  -- (1.0.4, the tester's logs: Up to 100 m with many minefields called in, finding the items took 2-7 ms a frame - every
  -- known item was worked through every frame, and with hundreds of mines that alone is too much. Now:
  -- - a SWEEP works through all known items, 120 a frame, and when it has been round them all keeps the 80 nearest
  --   that are to be marked (the candidates);
  -- - every frame only the candidates are worked through, and only they can be drawn.
  -- An item is asked "alive?" and "where?" only when due: every frame within 8 m of the view or 3 m of anyone, else every
  -- 0.15-0.25 s; in between its last place is used and nothing is called on it, so a unit gone meanwhile is never
  -- touched.)
  local ipos = MARK.ipos
  if not ipos then ipos = {}; MARK.ipos = ipos end
  local function drop(u)
    MARK.items[u], MARK.mpos[u], MARK.moving[u], ipos[u] = nil, nil, nil, nil
  end
  -- one item: refreshed when due; c.ok = to be marked, c.d = its distance from the view
  local function eval(u, k)
    local c = ipos[u]
    local due = not c or CLOCK.t >= c[4]
    if c and not due then
      if dist(c[1], c[2], c[3], view[1], view[2], view[3]) < 8 then due = true
      else
        for _, h in ipairs(MARK.heads) do
          if dist(c[1], c[2], 0, h[4], h[5], 0) < 3 then due = true break end
        end
      end
    end
    local x, y, z
    if due then
      if try(SUnit.alive, u) ~= true then drop(u) return nil end
      x, y, z = xyz(try(SUnit.world_position, u, 1))
      if not x then drop(u) return nil end
      if not c then c = {}; ipos[u] = c end
      c[1], c[2], c[3], c[4] = x, y, z, CLOCK.t + 0.15 + math.random() * 0.1
    else
      x, y, z = c[1], c[2], c[3]
    end
    local d = dist(x, y, z, view[1], view[2], view[3])
    c.d, c.ok = d, false
    if d > range + 20 then drop(u) return nil end
    if d > range then return c end
    local carried = false
    for _, h in ipairs(MARK.heads) do
      if (h[7] and dist(x, y, z, h[1], h[2], h[3]) < 0.9)
         -- (1.0.3, the tester: the sample container showed on players standing still - 1.2 m sideways, was 0.75;
         -- on the ground next to someone (under 0.3 m up) is still marked)
         or (dist(x, y, 0, h[4], h[5], 0) < 1.2 and z - h[6] > 0.3 and z - h[6] < 2.0) then carried = true break end
    end
    -- (0.5.41: a mission item picked up where it lay - the keycard / coordinates (8A2) - stays in place, alive:
    -- the one you took is remembered and not marked again)
    if MARK.taken and MARK.taken[u] then carried = true end
    -- (0.5.46, the tester: in a mech a marker (4FF) sat on the right joystick - something of the pilot's. In a
    -- vehicle nothing within 2 m of the view is marked: you cannot pick it up from a seat anyway)
    if MARK.seated and d < 2.0 then carried = true end
    if not carried and ICON_GROUP[k] == 'support' then
      for mu, mp in pairs(MARK.mounts) do
        if dist(x, y, 0, mp[1], mp[2], 0) < 2.5 and abs(z - mp[3]) < 3 then carried = true break end
      end
    end
    -- (something moving along - more than 0.5 m/s - is being carried too, or flying: marked once it lies)
    -- (measured over 0.3 s: frame-to-frame jitter of things lying in physics must not count)
    local mp = MARK.mpos[u]
    if not mp or CLOCK.t - mp[4] >= 0.3 then
      if mp and dist(x, y, z, mp[1], mp[2], mp[3]) > 0.15 then MARK.moving[u] = CLOCK.t end
      if mp then mp[1], mp[2], mp[3], mp[4] = x, y, z, CLOCK.t else MARK.mpos[u] = { x, y, z, CLOCK.t } end
    end
    if MARK.moving[u] and CLOCK.t - MARK.moving[u] < 0.5 then carried = true end
    -- (0.5.33: an unmarked kind (F11 again) goes at once - 0.5.32 kept drawing what was already found)
    c.ok = not carried and icon_group_on(k) and LEARNED.has('icon', k)
    -- (1.0.3, Diagnostic Log: a marker drawn near someone standing - where it sits against them, to tell
    -- carried things from things lying there; once per item every 5 s)
    if SET.diagnostics and c.ok then
      MARK.near_said = MARK.near_said or {}
      if CLOCK.t >= (MARK.near_said[u] or 0) then
        for _, h in ipairs(MARK.heads) do
          local side = dist(x, y, 0, h[4], h[5], 0)
          if side < 2.5 and h[7] then
            MARK.near_said[u] = CLOCK.t + 5
            log('icons: %s (%s) marked %.2f m beside someone standing, %.2f m above their feet, %.2f m from their chest',
              k, tostring(KNOWN_NAMES[k] or select(2, pcall(MARK.short_id, k))), side, z - h[6], dist(x, y, z, h[1], h[2], h[3]))
            break
          end
        end
      end
    end
    return c
  end
  -- the sweep
  local arr = MARK.iarr
  if not arr then arr = {}; MARK.iarr = arr end
  local sw = MARK.isw or 1
  -- (1.0.4, the tester's log 2179cd2e: still 3 ms a frame with 400-500 mines known - 120 a frame however many there
  -- were. Now enough to get round them all in about half a second: 30 a frame up to 900 items, 120 at most)
  local per = min(120, max(30, floor(#arr / 30) + 1))
  PERF.count('checked', min(per, #arr))
  for _ = 1, per do
    if sw > #arr then
      -- round them all: the candidates - the 60 nearest to be marked on the screen or near it (half a screen past each
      -- edge) and the 20 nearest all round (a quick turn); the list made compact (gone ones out)
      local keep, ahead, all = {}, {}, {}
      for _, u in ipairs(arr) do
        if MARK.items[u] then
          keep[#keep + 1] = u
          local c = ipos[u]
          if c and c.ok and c.d and c.d <= range then
            all[#all + 1] = u
            local dx, dy, dz = c[1] - view[1], c[2] - view[2], c[3] - view[3]
            local depth = dx * view[4] + dy * view[5] + dz * view[6]
            if depth > 0.3 then
              local sx = (dx * view[7] + dy * view[8]) / depth * view.f
              local sy = (dx * view[9] + dy * view[10] + dz * view[11]) / depth * view.f
              if abs(sx) < width and abs(sy) < height then ahead[#ahead + 1] = u end
            end
          end
        end
      end
      local function nearer(a, b) return ipos[a].d < ipos[b].d end
      table.sort(ahead, nearer)
      table.sort(all, nearer)
      local cand, seen = {}, {}
      for i = 1, min(60, #ahead) do cand[#cand + 1] = ahead[i]; seen[ahead[i]] = true end
      for i = 1, min(20, #all) do if not seen[all[i]] then cand[#cand + 1] = all[i] end end
      MARK.iarr, MARK.cands, arr, sw = keep, cand, keep, 1
      break
    end
    local u = arr[sw]
    sw = sw + 1
    local k = MARK.items[u]
    if k then eval(u, k) end
  end
  MARK.isw = sw
  PERF.count('items', #arr)
  -- the candidates, every frame
  local list = {}
  for _, u in ipairs(MARK.cands or {}) do
    local k = MARK.items[u]
    if k then
      local c = eval(u, k)
      if c and c.ok and c.d <= range then list[#list + 1] = { x = c[1], y = c[2], z = c[3], d = c.d, k = k } end
    end
  end
  table.sort(list, function(a, b) return a.d < b.d end)
  PERF.add('icons_find', t_find)
  local t_draw = PERF.now()
  local px = height / 1080
  local dark, gold = MARK.color(200, 12, 14, 16), MARK.color(235, 238, 198, 47)
  local white_ = MARK.color(240, 235, 240, 242)
  -- (1.0.4, the tester: in a minefield some never drew - the 40 nearest were taken before asking whether they are on
  -- screen, so things behind you used them up. Now the 40 nearest on screen.)
  local drawn = 0
  for i_ = 1, #list do
    if drawn >= MARK_MAX then break end
    local it = list[i_]
    local sx, sy = mark_project(view, it.x, it.y, it.z + 0.3, width, height)
    if sx then
      sx, sy = floor(sx + 0.5), floor(sy + 0.5)   -- (1.0.4: whole pixels - a still view redraws nothing)
      drawn = drawn + 1
      local i = drawn
      local s = max(5, (11 - it.d * 0.12)) * px
      -- (0.5.47: the game's own icon where one is known - the nearest 20; further ones stay diamonds)
      local art = SET.icons_art ~= false and i <= 20 and MARK.art_of(it.k) or nil
      if art then
        MARK.art(art, sx, sy, 2.6 * s, dark, gold, white_)
      else
        -- (1.0.4, the tester: the gold diamonds smaller - less clutter with a few minefields; 0.6 of the old size)
        local ds = max(3 * px, 0.6 * s)
        MARK.dz = 0; diamond(sx, sy, ds + 1.5 * px, dark)
        MARK.dz = 1; diamond(sx, sy, ds, gold)
        MARK.dz = nil
      end
      if SET.icon_labels and i <= 15 then
        local lab = ICON_BUILTIN[it.k]
        if not lab or lab == '' then lab = KNOWN_LABEL[it.k] or MARK.short_id(it.k) end
        MARK.label(lab, sx, sy + (art and 1.3 * s or max(3 * px, 0.6 * s)) + 3 * px, max(1, floor(px * 1.5 + 0.5)), white_, dark)
      end
    end
  end
  PERF.add('icons_draw', t_draw)
  PERF.count('markers', drawn)
end

-- (0.5.26) the game's own reticle, measured on the tester's 1080p screenshots: a 4 px dot in the centre, a ring 16 px
-- across (2 px line) and two bars 17 x 3 px left and right of it. The bars' inner ends sit 23 px from the centre
-- standing still, 10.5 crouched and 4.5 prone (on the ring); moving spreads them (not measured yet: x 1.5). In the
-- game the dot is where the screen centre is and the ring where the gun points, lagging a little behind it.
-- (0.5.27: moving measured in the tester's clips: the bars at ~42 px walking against 23 standing still -> x 1.8)
local RET_GAP = { stand = 23, crouch = 10.5, prone = 4.5, move = 1.8 }
MARK.ret = { ox = 0, oy = 0 }
function MARK.reticle_spread(me)
  local R = MARK.ret
  local l4 = ANIM.l[4]
  local want = RET_GAP.stand
  if l4 == 8 then want = RET_GAP.crouch elseif l4 == 18 or l4 == 41 then want = RET_GAP.prone end
  local rx, ry = nil, nil
  if me then rx, ry = root_xyz(me) end
  if rx and R.px and CLOCK.dt > 0 then
    local v = dist(rx, ry, 0, R.px, R.py, 0) / CLOCK.dt
    if v < 30 then R.v = lerp(R.v or 0, v, 1 - exp(-CLOCK.dt / 0.15)) end
  end
  R.px, R.py = rx, ry
  if (R.v or 0) > 0.8 then want = want * RET_GAP.move end
  R.gap = R.gap and lerp(R.gap, want, 1 - exp(-8 * CLOCK.dt)) or want
  R.state = (want ~= RET_GAP.stand and want ~= RET_GAP.stand * RET_GAP.move) and 'low' or 'stand'
  return R.gap
end
-- (1.1.1) third person: no alignment distance there. The game points the gun at what the middle of its camera looks
-- at, so the gun line and the camera line cross at the target: the point of the gun line nearest the camera line is
-- where the shots go (2 - 100 m; lines almost parallel or parting: 60 m - far off, a few metres either way barely move it)
function MARK.tp_distance(v, gun, fb)
  fb = fb or 60
  local dx, dy, dz = gun[4], gun[5], gun[6]
  local l = sqrt(dx * dx + dy * dy + dz * dz)
  if not finite(l) or l < 1e-3 then return fb end
  dx, dy, dz = dx / l, dy / l, dz / l
  local fx, fy, fz = v[4], v[5], v[6]
  local wx, wy, wz = gun[1] - v[1], gun[2] - v[2], gun[3] - v[3]
  local b = dx * fx + dy * fy + dz * fz
  local den = 1 - b * b
  if den < 1e-6 then return fb end
  local t = (b * (fx * wx + fy * wy + fz * wz) - (dx * wx + dy * wy + dz * wz)) / den
  if not finite(t) or t < 0 then return fb end
  return max(2, min(100, t))
end
-- where the gun points on screen (pixels from the centre), smoothed: the ring lags a little behind the gun
function MARK.reticle_offset(cam, width, height, tp)
  local R = MARK.ret
  local tx, ty = 0, 0
  local g = HIDE.gear
  local gun = g and g.gun
  if cam and gun and CLOCK.t - gun[7] < 0.3 then
    local view = mark_view(cam, height)
    if view then
      -- (1.1.1 second test: first person used the alignment distance - with the view lined up at 10 m and the wall at
      -- 22 m the X sat well above the dot. Now first person too takes the point where the gun line passes the GAME
      -- camera's centre line: where the game sends the shot, whatever the alignment says.)
      local D = VIEW.align_d or SET.align_dist or 30
      local gv = tp and view or VIEW.game
      if gv then D = MARK.tp_distance(gv, gun, tp and 60 or D) end
      R.d = D
      local sx, sy = mark_project(view, gun[1] + gun[4] * D, gun[2] + gun[5] * D, gun[3] + gun[6] * D, width, height)
      if sx then
        local lim = 0.12 * height
        tx, ty = max(-lim, min(lim, sx - width / 2)), max(-lim, min(lim, sy - height / 2))
      end
    end
  end
  -- (1.1.1: switching between first and third person the ring starts from the middle again, not from the old place)
  if R.tp ~= tp then R.ox, R.oy, R.tp = 0, 0, tp end
  -- (1.1.1 test: the reticle lagged behind the gun when you start firing - 0.1 s smoothing; now 0.03 s)
  local a = 1 - exp(-CLOCK.dt / 0.03)
  R.ox, R.oy = lerp(R.ox, tx, a), lerp(R.oy, ty, a)
  R.tx, R.ty = tx, ty
  return R.ox, R.oy
end
-- (1.1.1) Reticle shapes. Each is a few simple parts (rings, discs, boxes, lines) measured in pixels around the aim
-- point, with y UP (the screen GUI counts upwards - the first test build drew the arc, chevron and "no top" cross
-- upside down). Drawn from each pixel's distance to the shape: inside solid, edge pixels half see-through
-- (smooth round circles, straight even lines - the first test build's rows and steps looked uneven when enlarged),
-- runs of equal pixels merged into one rectangle. Built once per shape / size / thickness and kept.
local RET_COLOURS = { { 232, 234, 230 }, { 110, 235, 100 }, { 240, 70, 60 }, { 70, 220, 240 }, { 245, 228, 70 },
                      { 230, 80, 235 }, { 250, 150, 45 } }
local function seg_d(px, py, x0, y0, x1, y1)
  local dx, dy = x1 - x0, y1 - y0
  local l2 = dx * dx + dy * dy
  local t = l2 > 0 and max(0, min(1, ((px - x0) * dx + (py - y0) * dy) / l2)) or 0
  local ex, ey = px - x0 - dx * t, py - y0 - dy * t
  return sqrt(ex * ex + ey * ey)
end
-- how far (x, y) is outside a part, in pixels (negative: inside)
local function part_d(P, x, y)
  local kind = P[1]
  if kind == 'box' then
    local cx_, cy_, hx, hy = (P[2] + P[4]) / 2, (P[3] + P[5]) / 2, (P[4] - P[2]) / 2, (P[5] - P[3]) / 2
    local qx, qy = abs(x - cx_) - hx, abs(y - cy_) - hy
    local ox_, oy_ = max(qx, 0), max(qy, 0)
    return sqrt(ox_ * ox_ + oy_ * oy_) + min(max(qx, qy), 0)
  end
  local r = sqrt(x * x + y * y)
  if kind == 'disc' then return r - P[2] end
  if kind == 'ring' then return abs(r - P[2]) - P[3] / 2 end
  if kind == 'seg' then return seg_d(x, y, P[2], P[3], P[4], P[5]) - P[6] / 2 end
  if kind == 'arc' then                                    -- { 'arc', r, w, from deg, to deg } (0 right, 90 up)
    local a = math.deg(math.atan2(y, x)) % 360
    local a0, a1 = P[4] % 360, P[5] % 360
    local inside = (a0 <= a1) and (a >= a0 and a <= a1) or (a0 > a1 and (a >= a0 or a <= a1))
    if inside then return abs(r - P[2]) - P[3] / 2 end
    local best = 1e9
    for _, e in ipairs({ a0, a1 }) do
      local ex, ey = P[2] * math.cos(math.rad(e)), P[2] * math.sin(math.rad(e))
      best = min(best, sqrt((x - ex) ^ 2 + (y - ey) ^ 2))
    end
    return best - P[3] / 2
  end
  return 1e9
end
-- the parts of a shape (k: 1 = 1080p at 100 %; th: thickness 1 = 100 %)
function MARK.reticle_parts(style, k, th)
  local P = {}
  local t = max(1, 2 * k * th)                         -- line width
  local rw = max(1, 1.6 * k * th)                      -- ring width
  local function box(x0, y0, x1, y1) P[#P + 1] = { 'box', x0, y0, x1, y1 } end
  local function line(x0, y0, x1, y1, w) P[#P + 1] = { 'seg', x0, y0, x1, y1, w or t } end
  local function dot() P[#P + 1] = { 'disc', max(0.75, t * 0.6) } end
  local function ticks(r0, r1, w, no_top)
    local h = w / 2
    box(-r1, -h, -r0, h); box(r0, -h, r1, h); box(-h, -r1, h, -r0)
    if not no_top then box(-h, r0, h, r1) end
  end
  if style == 1 or style == 2 then                     -- the game style's ring (dot and bars stay in the middle)
    P[#P + 1] = { 'ring', 7 * k, 2 * k * th }           -- (1.1.1 sixth test: Reticle Thickness counts here too)
  elseif style == 3 then                               -- Dot
    P[#P + 1] = { 'disc', 3 * k * th }                  -- (1.1.1 sixth test: was by the square root - hardly seen)
  elseif style == 4 then                               -- Circle and dot
    P[#P + 1] = { 'ring', 9 * k - rw / 2, rw }; dot()
  elseif style == 5 then                               -- Broken circle: four arcs round a dot
    for q = 0, 3 do P[#P + 1] = { 'arc', 9 * k - rw / 2, rw, q * 90 + 15, q * 90 + 75 } end
    dot()
  elseif style == 6 then                               -- Arc: the lower part of a circle under a dot
    P[#P + 1] = { 'arc', 9 * k - rw / 2, rw, 200, 340 }; dot()
  elseif style == 7 then                               -- Cross
    ticks(0, 8 * k, t)
  elseif style == 8 then                               -- Open cross: four ticks round a gap
    ticks(4 * k, 11 * k, t)
  elseif style == 9 then                               -- Open cross, no top tick
    ticks(4 * k, 11 * k, t, true)
  elseif style == 10 then                              -- Bracketed cross: a bar across the end of each tick
    ticks(4 * k, 11 * k, t)
    local e, hw = 11 * k, max(t + 1, 3.5 * k)
    box(-e - t, -hw, -e, hw); box(e, -hw, e + t, hw); box(-hw, -e - t, hw, -e); box(-hw, e, hw, e + t)
  elseif style == 11 then                              -- Circle and cross: ticks through the ring, a dot inside
    P[#P + 1] = { 'ring', 8 * k - rw / 2, rw }
    ticks(4 * k, 12 * k, rw); dot()
  elseif style == 12 then                              -- Diamond and dot
    local r = 10 * k
    line(0, r, r, 0); line(r, 0, 0, -r); line(0, -r, -r, 0); line(-r, 0, 0, r); dot()
  elseif style == 13 then                              -- Square and dot
    local r = 8 * k
    box(-r, r - t, r, r); box(-r, -r, r, -r + t); box(-r, -r, -r + t, r); box(r - t, -r, r, r); dot()
  -- (1.1.1: X and Open X taken out - the tester: they never looked straight on screen)
  else                                                 -- Chevron: its tip on the aim point, pointing up
    local n = 7 * k
    line(-n, -n, 0, 0); line(0, 0, n, -n)
  end
  return P, t
end
-- the shape as rectangles { x, y, w, h, level } around the aim point (whole pixels, y up), cached
MARK.shapes = {}
function MARK.reticle_rects(style, k, th)
  local key = fmt('%d|%.3f|%.3f', style, k, th)
  local R = MARK.shapes[key]
  if R then return R end
  local P, t = MARK.reticle_parts(style, k, th)
  if style <= 2 then t = 2 * k * th end
  -- an odd line width sits on a pixel's middle, an even one between pixels: both come out sharp
  local c = (floor(t + 0.5) % 2 == 1) and 0.5 or 0
  local n = math.ceil(14 * k + t + 2)
  R = {}
  for j = -n, n do
    local run_x, run_l = nil, 0
    for i = -n, n + 1 do
      local lvl = 0
      if i <= n then
        -- (coverage from the distance of the pixel's middle to the nearest part: 0.5 px either side is the edge)
        local x, y, d = i + 0.5 - c, j + 0.5 - c, 1e9
        for _, part in ipairs(P) do d = min(d, part_d(part, x, y)) end
        -- (1.1.1 test: "the X's look a little crooked" - two shades made thin diagonals step; now four)
        local cov = 0.5 - d
        lvl = cov >= 0.875 and 4 or (cov >= 0.625 and 3 or (cov >= 0.375 and 2 or (cov >= 0.125 and 1 or 0)))
      end
      if lvl ~= run_l then
        if run_l > 0 then R[#R + 1] = { run_x, j, i - run_x, 1, run_l } end
        run_x, run_l = i, lvl
      end
    end
  end
  MARK.shapes[key] = R
  return R
end
local RET_LEVEL = { 0.25, 0.5, 0.75, 1 }
local function ret_draw(R, x, y, rgb, alpha)
  for _, r in ipairs(R) do
    -- (1.1.1 test "icons losing colour": an engine colour made for every rectangle every frame used up the loader's
    -- per-frame colours - the icons got the wrong ones. Cached colour descriptors, as the icons use: no engine colour
    -- at all for a rectangle that did not change.)
    MARK.rect(x + r[1], y + r[2], r[3], r[4], MARK.color(floor(alpha * RET_LEVEL[r[5]] + 0.5), rgb[1], rgb[2], rgb[3]))
  end
end
function MARK.reticle_game(width, height, cam, me, tp)
  local k = height / 1080 * (SET.reticle_size or 100) / 100
  local cx, cy = floor(width / 2), floor(height / 2)
  local rgb = RET_COLOURS[SET.reticle_colour or 1] or RET_COLOURS[1]
  local c = MARK.color(230, rgb[1], rgb[2], rgb[3])
  local gap = MARK.reticle_spread(me)
  local ox, oy = MARK.reticle_offset(cam, width, height, tp)
  local th = (SET.reticle_thick or 100) / 100
  local d = max(1, floor(4 * k * th + 0.5))
  MARK.rect(cx - floor(d / 2), cy - floor(d / 2), d, d, c)            -- the dot: the screen centre
  ret_draw(MARK.reticle_rects(1, k, th), floor(cx + ox + 0.5), floor(cy + oy + 0.5), rgb, 230)   -- the ring follows the gun
  if (SET.reticle_shape or 1) == 2 then return end
  local gi, bw, bh = floor(gap * k + 0.5), max(1, floor(17 * k + 0.5)), max(1, floor(3 * k * th + 0.5))
  -- the bars stay in the centre with the dot; only the ring follows the gun (0.5.27, the tester's clips)
  MARK.rect(cx - gi - bw, cy - floor(bh / 2), bw, bh, c)
  MARK.rect(cx + gi, cy - floor(bh / 2), bw, bh, c)
end
function MARK.reticle_at(x, y, height)
  local style = SET.reticle_shape or 1
  local k = height / 1080 * (SET.reticle_size or 100) / 100
  local rgb = RET_COLOURS[SET.reticle_colour or 1] or RET_COLOURS[1]
  if style <= 2 then
    local th = (SET.reticle_thick or 100) / 100
    ret_draw(MARK.reticle_rects(1, k, th), x, y, rgb, 230)
    local d = max(1, floor(4 * k * th + 0.5))
    MARK.rect(x - floor(d / 2), y - floor(d / 2), d, d, MARK.color(230, rgb[1], rgb[2], rgb[3]))
    return
  end
  ret_draw(MARK.reticle_rects(style, k, (SET.reticle_thick or 100) / 100), x, y, rgb, 235)
end
function MARK.reticle(width, height, cam, me, tp)
  local style = SET.reticle_shape or 1
  if style <= 2 then return MARK.reticle_game(width, height, cam, me, tp) end
  local k = height / 1080 * (SET.reticle_size or 100) / 100
  local cx, cy = floor(width / 2), floor(height / 2)
  local ox, oy = MARK.reticle_offset(cam, width, height, tp)
  local rgb = RET_COLOURS[SET.reticle_colour or 1] or RET_COLOURS[1]
  ret_draw(MARK.reticle_rects(style, k, (SET.reticle_thick or 100) / 100), floor(cx + ox + 0.5), floor(cy + oy + 0.5), rgb, 235)
end
local function mouse_left()
  if MARK.lmb_id == nil then
    MARK.lmb_id = false
    for _, name in ipairs({ 'left', 'left button', 'mouse_left' }) do
      local id = S.Mouse and (try(S.Mouse.button_index, name) or try(S.Mouse.button_id, name))
      if type(id) == 'number' and id >= 0 then MARK.lmb_id = id break end
    end
  end
  if not MARK.lmb_id then return false end
  local v = try(S.Mouse.button, MARK.lmb_id)
  return v == true or (type(v) == 'number' and v > 0.5)
end
-- (0.5.34: fire = left mouse or RT, for the weapon distance)
function MARK.fire_now()
  local P, n = PAD.device()
  return mouse_left() or (P and PAD.down(P, n, 'rt')) or false
end
function MARK.pad_down(b)
  local P, n = PAD.device()
  return (P and PAD.down(P, n, b)) or false
end
-- (1.1.1) Reticle In Third Person: in the game camera on foot and in the FRV's passenger seats
function MARK.tp_on() return SET.reticle_tp == true and (SET.reticle or 1) > 1 end
function MARK.tp_kind(kind) return kind == 'foot' or kind == 'air' or kind == 'frv_passenger' end
-- (1.1.1) seats with a gun of their own: Reticle In Vehicles draws in the middle of the screen there
local VEH_RET = { mech = true, tank = true, emplacement = true, frv_gunner = true, gator_gun = true }
function MARK.veh_ret(kind)
  if not MARK.VEH_ON then return false end     -- (switched off: no setting for it any more)
  if not (SET.reticle_veh and (SET.reticle or 1) > 1 and VEH_RET[kind]) or SHIP.yes then return false end
  -- (tank: the gunner only - passengers aim their own gun, as on foot; the driver has no gun (1.1.1, the tester))
  if kind == 'tank' and tank_seat(VIEW.far) ~= 'gun' then return false end
  return true
end
local CODE_KEYS = { 'w', 'a', 's', 'd', 'up', 'down', 'left', 'right' }
local function reticle_wanted()
  if SHIP.yes then return false end
  -- stratagems (0.5.12, the tester asked for a shorter hide): hidden only while the stratagem button (Ctrl / LB) is
  -- held. Let go after entering a code (two or more direction presses): the ball is in your hand, so it stays hidden
  -- until thrown (fire) or 5 s pass. Let go without a code (menu opened and closed): back at once.
  -- A grenade (one press of G / D-pad right, outside the stratagem menu) hides it until thrown or 10 s.
  local P, n = PAD.device()
  local menu = KB.down('left ctrl') or (P and PAD.down(P, n, 'lb')) or false
  local dirs = false
  for _, k in ipairs(CODE_KEYS) do if KB.down(k) then dirs = true break end end
  if not dirs and P then
    dirs = PAD.down(P, n, 'up') or PAD.down(P, n, 'down') or PAD.down(P, n, 'left') or PAD.down(P, n, 'right')
  end
  local grenade = not menu and not MARK.menu_was and (KB.down('g') or (P and PAD.down(P, n, 'right')))
  local fire = mouse_left() or (P and PAD.down(P, n, 'rt'))
  if menu then
    if not MARK.menu_was then MARK.code_n = 0 end
    if dirs and not MARK.dir_was then MARK.code_n = (MARK.code_n or 0) + 1 end
    MARK.strat_until = CLOCK.t + 0.2
  elseif MARK.menu_was then
    MARK.strat_until = (MARK.code_n or 0) >= 2 and CLOCK.t + 5 or CLOCK.t
    MARK.code_n = 0
  end
  MARK.menu_was, MARK.dir_was = menu, dirs
  -- (0.5.13: the tester throws by holding G / D-pad right and letting go - the reticle stayed away 10 s after. Now:
  -- hidden while held; a hold of 0.3 s or more is a throw on release (back 0.8 s later); a tap takes the grenade out
  -- to throw with fire (hidden until fire, or 4 s))
  if grenade then
    MARK.gren_since = MARK.gren_since or CLOCK.t
    MARK.strat_until = max(MARK.strat_until or 0, CLOCK.t + 0.2)
  elseif MARK.gren_since then
    MARK.strat_until = CLOCK.t + (CLOCK.t - MARK.gren_since >= 0.3 and 0.8 or 4)
    MARK.gren_since = nil
  end
  if not menu and MARK.strat_until and CLOCK.t < MARK.strat_until and fire and not MARK.fire_was then MARK.strat_until = CLOCK.t + 0.4 end
  MARK.fire_was = fire
  -- (1.1.1 test: changing a setting with the D-pad in the loader's menu - right is also the grenade button - hid the
  -- reticle for 4 s after each press. Within a second of a setting change no press hides it.)
  if CLOCK.t - (HOST.set_t or -10) < 1 then MARK.strat_until, MARK.gren_since, MARK.code_n = nil, nil, 0 end
  if SET.reticle == 4 then return true end
  if MARK.strat_until and CLOCK.t < MARK.strat_until then return false end
  if SET.reticle == 3 then return true end
  if SET.reticle ~= 2 then return false end
  local g = HIDE.gear
  return g ~= nil and g.held_t ~= nil and CLOCK.t - g.held_t < 0.6 and LEARNED.has('reticle', g.held_kind)
end
-- (0.5.31, the tester wants mines marked: they are never picked up, so learning cannot catch them, and the game data
-- does not name them. Mark What You Look At (F11): whatever lies nearest the centre of your view (within 4 degrees,
-- 15 m) is learned as an icon kind; again on a learned kind forgets it. People, your own gear and Helldivers' bodies
-- are skipped.)
function MARK.mark_looked()
  local cam, w = CAM.cam, W.world
  if not cam or not w or not same(CAM.world, w) then return end
  local px, py, pz = xyz(try(SCam.world_position, cam))
  local pose = try(SCam.world_pose, cam)
  local fx, fy, fz = nil, nil, nil
  if pose then fx, fy, fz = xyz(try(Mat.forward, pose)) end
  if not px or not fx then return end
  local me = ME.unit
  local rx, ry, rz = nil, nil, nil
  if me then rx, ry, rz = xyz(try(SUnit.world_position, me, 1)) end
  local units = try(SWorld.units, w)
  if type(units) ~= 'table' then return end
  local best, bk, ba = nil, nil, math.rad(4)
  -- (0.5.57, the tester's log 20:35:32: F11 hit the sniper in your own hands at 1.4 m ("41F") before the lure mine behind
  -- it. Your own gear - anything riding on you, and the weapon in your hands - is never marked.)
  local mine = {}
  local gg = HIDE and HIDE.gear
  if gg then
    if gg.held_u then mine[#mine + 1] = gg.held_u end
    for cu in pairs(gg.cands or {}) do mine[#mine + 1] = cu end
  end
  local function is_mine(u) for _, m in ipairs(mine) do if same(m, u) then return true end end return false end
  -- (0.5.41, the tester's clip: the intel package was "nothing to mark" - a big box whose own position (a corner or
  -- its base) was more than 4 degrees off the centre. Now the line from the centre of the view is tested against
  -- each thing's box first (the nearest one it passes through, up to 30 m, boxes up to 3 m across); otherwise the
  -- box centre within 4 degrees, up to 15 m.)
  local hit_t, hit_u, hit_k, hits = nil, nil, nil, {}
  local ray = S.Math and S.Math.ray_box_intersection
  for _, u in ipairs(units) do
    if try(SUnit.alive, u) == true and not is_bad(u) and num_cams(u) == 0
       and not (me and same(u, me)) and not is_helldiver(u) and not is_mine(u) then
      local k = unit_kind(u)
      if k and not BODY_KINDS[k] and not ICON_NEVER[k] and not head_of(u) then
        local x, y, z = xyz(try(SUnit.world_position, u, 1))
        if x and dist(x, y, z, px, py, pz) < 32 and not (rx and dist(x, y, z, rx, ry, rz) < 1.2) then
          local ok, bpose, bext = pcall(SUnit.box, u)
          local ex, ey, ez = nil, nil, nil
          if ok and bpose and bext then
            ex, ey, ez = xyz(bext)
            local cx, cy, cz = xyz(Mat.translation(bpose))
            if cx then x, y, z = cx, cy, cz end
          end
          -- (0.5.54, the tester: "544" in a mech and "7BA" on foot were flat 1 x 1 x 0 planes, not things: never marked)
          local flat = ex and min(ex, ey, ez) < 0.005
          local small = ex and max(ex, ey, ez) <= 1.5 and not flat
          if ray and small then
            local okr, t = pcall(ray, Vec(px, py, pz), Vec(fx, fy, fz), bpose, bext)
            if okr and type(t) == 'number' and t > 0.5 and t < 30 then
              hits[#hits + 1] = { t = t, k = k, s = fmt('%.2f/%.2f/%.2f', ex, ey, ez) }
              if not hit_t or t < hit_t then hit_t, hit_u, hit_k = t, u, k end
            end
          end
          local dx, dy, dz = x - px, y - py, z - pz
          local d = sqrt(dx * dx + dy * dy + dz * dz)
          if d > 0.5 and d < 15 and not flat then
            local c = (dx * fx + dy * fy + dz * fz) / d
            local a = math.acos(max(-1, min(1, c)))
            if a < ba then best, bk, ba = u, k, a end
          end
        end
      end
    end
  end
  -- (0.5.51, the tester: F11 on a bug hole and on the broadcast tower found "nothing" - big boxes and the kinds that
  -- are never marked were left out. Now the nearest big thing (or known aim target) the centre passes through, up to
  -- 250 m, is an aim target: F11 adds it to Enemy Distance (kept in the learned file as "aim <kind>"), F11 again
  -- takes it off. A small pickup nearer than it is still marked as before.)
  local aim_t, aim_k = nil, nil
  if ray then
    for _, u in ipairs(units) do
      if try(SUnit.alive, u) == true and not is_bad(u) and num_cams(u) == 0 and not (me and same(u, me))
         and not is_helldiver(u) then
        local k = unit_kind(u)
        if k and not BODY_KINDS[k] and not AIM_NEVER[k] then
          local x, y, z = xyz(try(SUnit.world_position, u, 1))
          if x and dist(x, y, z, px, py, pz) < 260 and dist(x, y, z, px, py, pz) > 5 and not (rx and dist(x, y, z, rx, ry, rz) < 3) then
            local ok, bpose, bext = pcall(SUnit.box, u)
            if ok and bpose and bext then
              local ex, ey, ez = xyz(bext)
              local known = ENEMY.EXTRA[k] or LEARNED.aim[k] or ENEMY.CHAR_KINDS[k]
              if ex and (known or max(ex, ey, ez) > 1.5) then
                local okr, t = pcall(ray, Vec(px, py, pz), Vec(fx, fy, fz), bpose, bext)
                if okr and type(t) == 'number' and t > 15 and t < 250 and (not aim_t or t < aim_t) then aim_t, aim_k = t, k end
              end
            end
          end
        end
      end
    end
  end
  if SET.diagnostics then
    table.sort(hits, function(a, b) return a.t < b.t end)
    local parts = {}
    for i = 1, min(5, #hits) do parts[i] = fmt('%s %.1f m (box %s)', hits[i].k, hits[i].t, hits[i].s) end
    log('mark: the centre of the view passes through %s; nearest within 4 deg: %s; big / aim target: %s', #parts > 0 and table.concat(parts, ', ') or 'nothing', tostring(bk),
      aim_k and fmt('%s %.1f m', aim_k, aim_t) or 'nothing')
  end
  -- (0.5.57, the same log: around the lure mine F11 added structures 5-6 m away as aim targets. Aim targets are 15 m
  -- or more away, and anything small the centre passes through, or near the centre, is marked first.)
  if aim_k and not hit_k and not bk then
    local lab = aim_k:sub(1, 4):upper()
    if ENEMY.EXTRA[aim_k] or ENEMY.CHAR_KINDS[aim_k] then
      HOST.notify('ALREADY AN AIM TARGET: ' .. lab)
    elseif LEARNED.aim[aim_k] then
      LEARNED.aim[aim_k] = nil
      LEARNED.save()
      log('enemy distance: %s is no longer an aim target (F11)', aim_k)
      HOST.notify('AIM TARGET REMOVED: ' .. lab)
    else
      LEARNED.add('aim', aim_k, 'aim target marked with F11')
      HOST.notify('AIM TARGET ADDED: ' .. lab)
    end
    ENEMY.xnext = 0
    return
  end
  if hit_k then best, bk = hit_u, hit_k end
  if not bk then HOST.notify('NOTHING TO MARK IN THE CENTRE OF YOUR VIEW') return end
  if LEARNED.icon[bk] then
    LEARNED.icon[bk] = nil
    LEARNED.version = (LEARNED.version or 0) + 1
    LEARNED.save()
    log('icons: unmarked %s (looked at)', bk)
    HOST.notify('UNMARKED: ' .. bk:sub(1, 4):upper())
  elseif LEARNED.has('icon', bk) then
    HOST.notify('ALREADY MARKED: ' .. ((ICON_BUILTIN[bk] ~= '' and ICON_BUILTIN[bk]) or MARK.short_id(bk)))
  elseif SHIP.yes then
    -- (1.1.1, the tester: on the Super Destroyer things got marked by mistake while unmarking - nothing there to
    -- pick up. Unmarking still works on the ship.)
    HOST.notify('NOTHING TO MARK ON THE SHIP')
  elseif LEARNED.add('icon', bk, 'marked by looking at it') then
    HOST.notify('MARKED: ' .. MARK.short_id(bk))
  end
end
function MARK.toggle_reticle()
  local g = HIDE.gear
  local k = g and g.held_t and CLOCK.t - g.held_t < 1 and g.held_kind or nil
  if not k and g and g.f8_t and CLOCK.t - g.f8_t < 0.5 then k = g.f8_kind end
  if not k then
    local fb = g and g.f8_best
    if fb and SET.diagnostics then log('reticle: F8 found no weapon; nearest long thing %s: hands %.2f / %.2f m from its line (%d hands)', tostring(fb[1]), fb[2], fb[3], fb[4]) end
    HOST.notify('NO WEAPON FOUND IN YOUR HANDS') return
  end
  if LEARNED.has('reticle', k) then
    LEARNED.reticle[k] = nil
    LEARNED.save()
    log('reticle: off for weapon %s', k)
    HOST.notify('RETICLE OFF FOR THIS WEAPON')
  else
    LEARNED.add('reticle', k, 'marked with the reticle key')
    HOST.notify('RETICLE ON FOR THIS WEAPON')
  end
end

-- (1.1.0, the tester's idea) On Death (SET.on_death 2): a helmet cam - black with SIGNAL LOST until your
-- reinforcement drops in (the reinforcement camera seen high above where you went down - ME.gate.drop - or your new
-- Helldiver found). Ends at once if the world changes or on the ship.
function DEATH.start(me, node)
  local mode = SET.on_death or 1
  if mode < 2 or not me then return end
  if DEATH.on and same(DEATH.me, me) then return end          -- (the same body found again: carry on)
  DEATH.on, DEATH.t0, DEATH.me, DEATH.node = true, CLOCK.t, me, node
  DEATH.dcam, DEATH.dunit, DEATH.scan, DEATH.miss = nil, nil, nil, nil
  DEATH.mode = mode == 3 and 'head' or 'sig'
  if DEATH.mode == 'head' then
    if not node or not DEATH.ax_f then
      -- (no head axes learned while alive: try now from the game camera's facing)
      DEATH.learn(me, node, true)
    end
    if not node or not DEATH.ax_f then return DEATH.lose('helmet cam: your head\'s facing is not known') end
    log('helmet cam: you died - following your head (axes %d / %d)', DEATH.ax_f, DEATH.ax_u)
    return
  end
  DEATH.lose('you died')
end
-- (1.1.1) the head bone's axes: which of its own axes points where you look, and which is up. Learned on foot while
-- alive (at most twice a second, only when one axis clearly lines up), used once you are down.
function DEATH.head_axes(me, node)
  local q = try(SUnit.world_rotation, me, node)
  if not q then return nil end
  local fx, fy, fz = xyz(try(Quat.forward, q))
  local rx, ry, rz = xyz(try(Quat.right, q))
  local ux, uy, uz = xyz(try(Quat.up, q))
  if not fx or not rx or not ux then return nil end
  return { { rx, ry, rz }, { fx, fy, fz }, { ux, uy, uz } }
end
function DEATH.axis_of(B, a)
  local v, s_ = B[abs(a)], a > 0 and 1 or -1
  return v[1] * s_, v[2] * s_, v[3] * s_
end
function DEATH.learn(me, node, now)
  if not now and CLOCK.t < (DEATH.learn_t or 0) then return end
  DEATH.learn_t = CLOCK.t + 0.5
  local g = VIEW.game
  if not g or not node then return end
  local B = DEATH.head_axes(me, node)
  if not B then return end
  local gx, gy = g[4], g[5]
  local gl = sqrt(gx * gx + gy * gy)
  if gl < 0.3 then return end
  gx, gy = gx / gl, gy / gl
  local bf, bfd, bu, bud = nil, -2, nil, -2
  for a = -3, 3 do
    if a ~= 0 then
      local x, y, z = DEATH.axis_of(B, a)
      local df = x * gx + y * gy                 -- (along where you face, level)
      if df > bfd then bf, bfd = a, df end
    end
  end
  for a = -3, 3 do
    if a ~= 0 and abs(a) ~= abs(bf) then
      local _, _, z = DEATH.axis_of(B, a)
      if z > bud then bu, bud = a, z end
    end
  end
  -- (1.1.1 test: one look gave forward -3 one moment, 2 or -2 the next - looking up, turning, a stumble. Each clear
  -- match is a vote; the axes with the most votes win. Also the head's distance from the bone it hangs on, so a head
  -- torn off that stays close by can be told apart.)
  if bfd > 0.85 and bud > 0.7 then
    local V = DEATH.votes or {}
    DEATH.votes = V
    local k = bf * 10 + bu
    V[k] = (V[k] or 0) + 1
    local total, best, bn = 0, nil, -1
    for kk, n in pairs(V) do total = total + n; if n > bn then best, bn = kk, n end end
    if total > 200 then for kk, n in pairs(V) do V[kk] = n / 2 end end
    local nf, nu = (best >= 0 and floor((best + 5) / 10) or -floor((-best + 5) / 10)), nil
    nu = best - nf * 10
    if (DEATH.ax_f ~= nf or DEATH.ax_u ~= nu) and SET.diagnostics then log('helmet cam: head axes forward %d, up %d (%d of %d votes)', nf, nu, bn, total) end
    DEATH.ax_f, DEATH.ax_u = nf, nu
  end
  local par = try(SUnit.scene_graph_parent, me, node)
  if type(par) == 'number' and par > 0 then
    local hx, hy, hz = xyz(try(SUnit.world_position, me, node))
    local px_, py_, pz_ = xyz(try(SUnit.world_position, me, par))
    if hx and px_ then
      local d = dist(hx, hy, hz, px_, py_, pz_)
      DEATH.neck_d = DEATH.neck_d and lerp(DEATH.neck_d, d, 0.2) or d
      DEATH.par = par
      -- (1.1.1 sixth test: a head blown apart stays where it was - the camera hung in the air. The head's place and
      -- facing are kept in the frame of the bone it hangs on, so the view can ride that bone instead.)
      local P = DEATH.head_axes(me, par)
      if P and DEATH.ax_f then
        local function loc(x, y, z)
          return { x * P[1][1] + y * P[1][2] + z * P[1][3], x * P[2][1] + y * P[2][2] + z * P[2][3], x * P[3][1] + y * P[3][2] + z * P[3][3] }
        end
        DEATH.rel = { off = loc(hx - px_, hy - py_, hz - pz_), f = loc(DEATH.axis_of(B, DEATH.ax_f)), u = loc(DEATH.axis_of(B, DEATH.ax_u)) }
      end
    end
  end
end
function DEATH.lose(why)
  DEATH.sig_t = CLOCK.t
  log('signal lost (%s)', why)
end
function DEATH.stop(why)
  if not DEATH.on then return end
  DEATH.on = false
  DEATH.dcam, DEATH.dunit, DEATH.me, DEATH.scan, DEATH.put, DEATH.miss, DEATH.tries, DEATH.scale_said, DEATH.refind_t, DEATH.said_t, DEATH.off_t, DEATH.rode_said = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
  if MARK then MARK.hide() end
  log('on death: back to normal (%s)', why)
end
-- each frame while you are down; true = handled (the caller returns)
function DEATH.frame(cam)
  if not DEATH.on then return false end
  if SHIP.yes then DEATH.stop('the ship') return false end
  if ME.gate and ME.gate.drop then DEATH.stop('your reinforcement is dropping in') return false end
  if DEATH.mode == 'head' then return DEATH.head_frame(cam) end
  DEATH.draw()
  return true
end
-- (1.1.1) the camera the screen shows now: a camera at the engine's view camera (the game's death camera - 1.0.10's
-- try wrote to the gameplay camera, 8.4 m away, and nothing changed). Looked for 250 units a frame, as find_camera.
function DEATH.find_cam()
  local w = W.world
  if not w then return nil end
  local s = DEATH.scan
  -- (1.1.1 sixth test: a fall death showed the game camera for a second - the search over every unit takes about
  -- that long, and every log so far found the gameplay camera. That one is asked first.)
  if not s and CAM.cam and try(SUnit.alive, CAM.unit) == true then
    local pose = try(SWorld.debug_camera_pose, w)
    local px, py, pz = xyz(pose and try(Mat.translation, pose))
    local ok, wx, wy, wz = camera_ok(CAM.cam, CAM.unit)
    if ok and px and dist(wx, wy, wz, px, py, pz) < 0.1 then
      if not DEATH.dcam then log('helmet cam: found the camera the game shows (the gameplay camera, at once)') end
      return CAM.cam, CAM.unit
    end
  end
  if not s then
    local units = try(SWorld.units, w)
    local pose = try(SWorld.debug_camera_pose, w)
    if type(units) ~= 'table' or not pose then return nil end
    local px, py, pz = xyz(try(Mat.translation, pose))
    if not px then return nil end
    s = { units = units, i = 0, px = px, py = py, pz = pz }
    DEATH.scan = s
  end
  local last = min(#s.units, s.i + 250)
  for i = s.i + 1, last do
    local u = s.units[i]
    if try(SUnit.alive, u) == true and not is_bad(u) then
      local n = try(SUnit.num_cameras, u)
      if type(n) == 'number' and n > 0 then
        for slot = 1, min(n, 4) do
          local c = try(SUnit.camera, u, slot)
          local ok, wx, wy, wz = false, nil, nil, nil
          if c then ok, wx, wy, wz = camera_ok(c, u) end
          if ok and dist(wx, wy, wz, s.px, s.py, s.pz) < 0.1 then
            DEATH.scan = nil
            if not DEATH.dcam then log('helmet cam: found the camera the game shows (%s, slot %d)', same(c, CAM.cam) and 'the gameplay camera' or 'another camera', slot) end
            return c, u
          end
        end
      end
    end
  end
  s.i = last
  if last >= #s.units then DEATH.scan = nil end
  return nil
end
-- the head is gone (blown off, or the body removed): SIGNAL LOST from here on
function DEATH.head_gone(why)
  DEATH.mode = 'sig'
  DEATH.lose(why)
  DEATH.draw()
  return true
end
function DEATH.head_frame(cam)
  local me, node = DEATH.me, DEATH.node
  if try(SUnit.alive, me) ~= true then return DEATH.head_gone('helmet cam: your body is gone') end
  local hx, hy, hz = xyz(try(SUnit.world_position, me, node))
  local B = DEATH.head_axes(me, node)
  if not hx or not B then return DEATH.head_gone('helmet cam: your head cannot be read') end
  -- (1.1.1 fourth test, the tester: a head blown off - follow it for 3 s as it flies / rolls, then SIGNAL LOST)
  local function off(why)
    if not DEATH.off_t then DEATH.off_t = CLOCK.t; log('%s - following it for 3 s', why) end
    return CLOCK.t - DEATH.off_t > 3
  end
  local gone_why = nil
  if Mat.scale then
    local sx, sy, sz = xyz(try(Mat.scale, try(SUnit.world_pose, me, node)))
    if sx and SET.diagnostics and not DEATH.scale_said then
      DEATH.scale_said = true; log('helmet cam: head scale %.2f %.2f %.2f', sx, sy, sz)
    end
    -- (1.1.1 fifth test: an explosion shrinks the head to nothing - it cut straight to SIGNAL LOST. The tester: follow
    -- it for a few seconds first. The head's place still moves with the body, so it is followed like one blown off.)
    if sx and min(sx, sy, sz) < 0.3 then gone_why = 'helmet cam: your head was blown apart' end
  end
  -- (1.1.1 sixth test: the blown-apart head stays where it was, in the air - ride the bone it hung on instead)
  local fa, ua = nil, nil
  if gone_why and DEATH.rel and DEATH.par then
    local P = DEATH.head_axes(me, DEATH.par)
    local px_, py_, pz_ = xyz(try(SUnit.world_position, me, DEATH.par))
    if P and px_ then
      local function wv(v) return v[1] * P[1][1] + v[2] * P[2][1] + v[3] * P[3][1], v[1] * P[1][2] + v[2] * P[2][2] + v[3] * P[3][2], v[1] * P[1][3] + v[2] * P[2][3] + v[3] * P[3][3] end
      local ox, oy, oz = wv(DEATH.rel.off)
      hx, hy, hz = px_ + ox, py_ + oy, pz_ + oz
      fa, ua = { wv(DEATH.rel.f) }, { wv(DEATH.rel.u) }
      if not DEATH.rode_said then DEATH.rode_said = true; log('helmet cam: riding the bone your head hung on') end
    end
  end
  local rx_, ry_, rz_ = xyz(try(SUnit.world_position, me, 1))
  if rx_ and dist(hx, hy, hz, rx_, ry_, rz_) > 3 then gone_why = 'helmet cam: your head is far from your body' end
  -- (a blown-off head keeps its size and mostly stays near the body - but it comes away from the bone it hangs on)
  if not gone_why and DEATH.par and DEATH.neck_d then
    local px_, py_, pz_ = xyz(try(SUnit.world_position, me, DEATH.par))
    if px_ then
      local d = dist(hx, hy, hz, px_, py_, pz_)
      if d > DEATH.neck_d + 0.15 then gone_why = fmt('helmet cam: your head came off (%.2f m from its bone, normally %.2f)', d, DEATH.neck_d) end
    end
  end
  if (gone_why or DEATH.off_t) and off(gone_why or 'helmet cam: your head came off') then
    return DEATH.head_gone(gone_why or 'helmet cam: your head came off (3 s)')
  end
  -- the camera to write: found again if it stops being the one shown
  if DEATH.dcam and try(SUnit.alive, DEATH.dunit) ~= true then DEATH.dcam, DEATH.dunit = nil, nil end
  if not DEATH.dcam then
    DEATH.dcam, DEATH.dunit = DEATH.find_cam()
    if not DEATH.dcam then
      if CLOCK.t - DEATH.t0 > 4 then
        log('helmet cam: the camera the game shows was not found in 4 s - the game camera')
        DEATH.on = false
      end
      return false
    end
  end
  local ax, ay, az = DEATH.axis_of(B, DEATH.ax_f)
  local ux, uy, uz = DEATH.axis_of(B, DEATH.ax_u)
  if fa then ax, ay, az, ux, uy, uz = fa[1], fa[2], fa[3], ua[1], ua[2], ua[3] end
  -- (1.1.1 fourth test: 12 cm forward was inside the helmet - nothing to see. Now just in front of the visor, with
  -- the camera's near clipping at 5 cm)
  local fwd_, upo_ = 0.26, 0.04
  local px, py, pz = hx + ax * fwd_ + ux * upo_, hy + ay * fwd_ + uy * upo_, hz + az * fwd_ + uz * upo_
  pcall(SCam.set_near_range, DEATH.dcam, 0.05)
  -- (1.1.1 test: a check here compared the view camera with last frame's write - but the game puts its camera back
  -- every frame before the mod writes, so it always looked "not taken" and gave up after 4 s, though the clip shows the
  -- view riding the head. Now: once a second the camera the game shows is looked for again (it may switch cameras).)
  if CLOCK.t >= (DEATH.refind_t or 0) then
    DEATH.refind_t = CLOCK.t + 1
    DEATH.scan = nil
    local c2, u2 = DEATH.find_cam()
    if c2 and not same(c2, DEATH.dcam) then
      log('helmet cam: the game switched to another camera - following it')
      DEATH.dcam, DEATH.dunit = c2, u2
    end
  end
  local vp_ = try(SWorld.debug_camera_pose, W.world)
  local vx, vy, vz = xyz(vp_ and try(Mat.translation, vp_))
  if not (finite(px) and finite(py) and finite(pz)) then return false end
  pcall(SCam.set_local_position, DEATH.dcam, DEATH.dunit, Vec(px, py, pz))
  local q = try(Quat.look, Vec(ax, ay, az), Vec(ux, uy, uz))
  if q then pcall(SCam.set_local_rotation, DEATH.dcam, DEATH.dunit, q) end
  -- (1.1.1 third test: the view stayed the game's death camera - you could still turn it. First person always
  -- pushes the camera unit's new pose through the world (World.update_unit) after writing; this did not.)
  pcall(SWorld.update_unit, W.world, DEATH.dunit)
  DEATH.put = { px, py, pz }
  if SET.diagnostics and CLOCK.t >= (DEATH.said_t or 0) then
    DEATH.said_t = CLOCK.t + 1
    local wx_, wy_, wz_ = xyz(try(SCam.world_position, DEATH.dcam))
    log('helmet cam: written at your head (the game had it %.1f m away; the camera now %s)', (vx and dist(vx, vy, vz, px, py, pz)) or -1,
      wx_ and fmt('%.2f m from the write', dist(wx_, wy_, wz_, px, py, pz)) or 'unread')
  end
  return true
end
-- black over the whole screen, SIGNAL LOST in the middle; a burst of static lines for the first half second
function DEATH.draw()
  local width, height = try(S.Gui.resolution)
  if not finite(width) or not finite(height) or width < 320 then return end
  if MARK.redraw and MARK.gui then
    if world_exists(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end
    MARK.gui = nil
  end
  if not MARK.ensure() then return end
  MARK.stamp = MARK.tick                                   -- (drawn this frame: frame_render must not hide it)
  MARK.n, MARK.tn = 0, 0
  -- (1.1.0 test: the tester saw the game follow teammates behind the black - drawn on a higher layer than the markers,
  -- in case the game's own markers are drawn between)
  MARK.z = 990
  local t = CLOCK.t - (DEATH.sig_t or CLOCK.t)
  MARK.rect(0, 0, width, height, MARK.color(255, 0, 0, 0))
  if t < 0.5 then
    local lh = max(1, floor(height / 360))
    for _ = 1, 30 do
      local g = 60 + floor(math.random() * 150)
      MARK.rect(0, floor(math.random() * height), width, lh, MARK.color(255, g, g, g))
    end
  end
  local px = max(2, floor(height / 1080 * 5 + 0.5))
  MARK.label('SIGNAL LOST', floor(width / 2), floor(height / 2 - 3.5 * px), px, MARK.color(255, 225, 228, 230), MARK.color(255, 0, 0, 0))
  MARK.z = nil
  MARK.finish()
end

-- each frame in VIEW.frame (show: first person fully on, no scope)
-- (tp: third person, 1.1.1 - only the reticle, nothing else of first person's)
function MARK.frame(me, kind, cam, show, tp)
  local on_foot = kind == 'foot' or kind == 'air'
  -- (icons also in seats: learning stays on foot, drawing only reads the learned kinds' positions)
  local icons = SET.icons > 1 and show and kind ~= 'dead' and not tp
  -- (passenger seats: you aim your own weapon out of the vehicle)
  local seat_aim = kind == 'frv_passenger' or (kind == 'tank' and tank_seat(VIEW.far) == 'pas')
  local ret = (on_foot or seat_aim) and show and reticle_wanted()
  local mech_moving = kind == 'mech' and show and VIEW.mech_aim ~= nil and not tp
  local veh_ret = show and not ret and not mech_moving and MARK.veh_ret(kind)
  -- (0.5.18, Diagnostic Log: the time and the alignment distance at the bottom of the screen, so a screen recording
  -- can be matched to the log line by line)
  local clock_on = SET.diagnostics and show and not tp
  local perf_on = SET.perf and show and not tp
  local mech_ret = kind == 'mech' and show and VIEW.mech_aim ~= nil and not tp
  local rx, ry, rz = root_xyz(me)
  MARK.stamp = MARK.tick
  if not icons and not ret and not clock_on and not perf_on and not mech_ret and not veh_ret then return MARK.hide() end
  local width, height = try(S.Gui.resolution)
  if not finite(width) or not finite(height) or width < 320 then return MARK.hide() end
  if MARK.redraw and MARK.gui then
    if world_exists(MARK.world) then pcall(SWorld.destroy_gui, MARK.world, MARK.gui) end
    MARK.gui = nil
  end
  if not MARK.ensure() then return end
  MARK.n, MARK.tn = 0, 0
  MARK.seated = not on_foot
  if icons and rx then
    local view = mark_view(cam, height)
    if view then MARK.icons(view, width, height, MARK_RANGE[SET.icons], rx, ry, rz) end
  end
  if ret then MARK.reticle(width, height, cam, me, tp) end
  if veh_ret then
    local rx_, ry_ = floor(width / 2), floor(height / 2)
    -- (1.1.1, the tester's clip: on the Gator gun in first person the shots landed off the centre - there is no aim
    -- alignment there, and the game aims along its own camera, which sits elsewhere. The reticle goes where the game
    -- camera's aim is 50 m out.)
    local g = VIEW.game
    if kind == 'gator_gun' and not tp and g then
      local view = mark_view(cam, height)
      local sx, sy = nil, nil
      if view then sx, sy = mark_project(view, g[1] + g[4] * 50, g[2] + g[5] * 50, g[3] + g[6] * 50, width, height) end
      if sx then rx_, ry_ = floor(sx + 0.5), floor(sy + 0.5) end
    end
    MARK.reticle_at(rx_, ry_, height)
  end
  if mech_ret then
    local view = mark_view(cam, height)
    local a = VIEW.mech_aim
    local sx, sy = nil, nil
    if view then sx, sy = mark_project(view, a[1], a[2], a[3], width, height) end
    if sx then
      -- (1.1.1, the tester: the Moving Reticle takes Reticle Style / Colour / Size / Thickness now, not the gold X;
      -- the game style is its ring with a dot)
      MARK.reticle_at(floor(sx + 0.5), floor(sy + 0.5), height)
    end
  end
  if clock_on then
    local ok_d, t = pcall(os.date, '%H:%M:%S')
    local sd = VIEW.shown_d or VIEW.align_d   -- (0.5.43: seats showed the on-foot distance, not the seat's)
    local txt = (ok_d and t or '') .. ((SET.align >= 4 and sd) and fmt('  %.1f', sd) or '')
    local px = max(1, floor(height / 1080 * 2 + 0.5))
    MARK.label(txt, floor(width / 2), floor(height * 0.025), px, MARK.color(230, 235, 240, 242), MARK.color(170, 12, 14, 16))
  end
  if perf_on then
    local txt = PERF.text()
    local px = max(1, floor(height / 1080 * 1.5 + 0.5))
    if txt then MARK.label(txt, floor(width / 2), floor(height * 0.025) + 14 * px + 4, px, MARK.color(230, 235, 240, 242), MARK.color(170, 12, 14, 16)) end
  end
  MARK.finish()
end

local function frame_render()
  CLOCK.frame = (CLOCK.frame or 0) + 1
  HOST.hud_bridge.frame = CLOCK.frame
  HOST.hud_bridge.active, HOST.hud_bridge.scoped = false, false
  if RECOVER.stopped or CLOCK.t < RECOVER.pause_until then return end
  local t0 = PERF.now()
  local ok, err = pcall(function()
    MARK.tick = (MARK.tick or 0) + 1
    local t_v = PERF.now()
    if world_check() then
      VIEW.frame()
      HOST.hud_bridge.active = VIEW.active == true and ((VIEW.w or 0) > 0.01 or VIEW.scoped == true)
      HOST.hud_bridge.scoped = VIEW.scoped == true
    end
    PERF.add('view', t_v)
    -- (0.5.1: the reticle stayed on screen through the sniper's scope view: anything not drawn this frame goes)
    if MARK.stamp ~= MARK.tick then MARK.hide() end
    if not CHEF then PANEL.draw() end
  end)
  PERF.mod = PERF.mod + (PERF.now() - t0)
  pcall(PERF.frame)
  if not ok then HOST.hud_bridge.active=false; failed('render', err) end
end
local function frame_shutdown()
  HOST.hud_bridge.active, HOST.hud_bridge.scoped = false, false
  if rawget(S, 'HelldiverPOVHUD') == HOST.hud_bridge then rawset(S, 'HelldiverPOVHUD', nil) end
  if rawget(_G, 'HelldiverPOVHUD') == HOST.hud_bridge then rawset(_G, 'HelldiverPOVHUD', nil) end
  pcall(reset_camera, 'game shutting down')
  if not CHEF and HOST.ini_dirty then pcall(INI.write) end
end

log('%s %s (%s)', NAME, VERSION, CHEF and ('Chef Shared Loader ' .. tostring(CHEF.loader_version)) or 'global update/render')
log('game build %s', tostring(try(SApp.build_identifier) or try(SApp.build) or '?'))

if HOST.mdl_ctx then
  -- MDL dev.57 has on_update/on_disable, but no on_render. Chain the real game render,
  -- restore it only if still ours, and keep an inert pass-through if another mod wrapped us.
  -- getfenv(0) is the Lua thread's game globals, not the per-addon legacy callback proxy.
  function HOST.install_native_render()
    local globals=getfenv(0)
    local previous=globals.render
    local epoch=HOST.mdl_epoch
    local wrapper=function(...)
      if HOST.mdl_running and HOST.mdl_epoch==epoch then frame_render() end
      if previous then return previous(...) end
    end
    HOST.mdl_globals,HOST.mdl_previous_render,HOST.mdl_render=globals,previous,wrapper
    globals.rawset(globals,'render',wrapper)
  end
  return {
    name=NAME,version=VERSION,author='Original Helldiver POV authors; local BF4 HUD adaptation',
    description='Helldiver POV 1.1.3 local adaptation: MDL3 dev.57 lifecycle, F3 toggle, BF4 HUD camera state.',
    on_enable=function(ctx)
      HOST.mdl_epoch=(HOST.mdl_epoch or 0)+1;HOST.mdl_running=true;HOST.mdl_render=nil
      rawset(S,'HelldiverPOVHUD',HOST.hud_bridge);rawset(_G,'HelldiverPOVHUD',HOST.hud_bridge)
    end,
    on_update=function(ctx,dt)
      frame_update(dt)
      if not HOST.mdl_render then HOST.install_native_render() end
    end,
    on_disable=function()
      HOST.mdl_running=false
      frame_shutdown()
      local globals=HOST.mdl_globals
      if globals and globals.render==HOST.mdl_render then
        globals.rawset(globals,'render',HOST.mdl_previous_render)
      end
    end,
  }
end
if CHEF then
  return { version = VERSION, update = frame_update, render = frame_render, shutdown = frame_shutdown }
end
-- Boot Mod Loader (or any loader that runs mods in the game's globals): chain onto the game's update/render
local previous_update, previous_shutdown = rawget(_G, 'update'), rawget(_G, 'shutdown')
local render_hooked = false
rawset(_G, 'update', function(dt, ...)
  frame_update(dt)
  if not render_hooked then
    render_hooked = true
    local previous_render = rawget(_G, 'render')
    rawset(_G, 'render', function(...)
      frame_render()
      if previous_render then return previous_render(...) end
    end)
  end
  if previous_update then return previous_update(dt, ...) end
end)
rawset(_G, 'shutdown', function(...)
  frame_shutdown()
  if previous_shutdown then return previous_shutdown(...) end
end)
