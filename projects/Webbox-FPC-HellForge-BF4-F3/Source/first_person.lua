-- HD2-Addon: mods/webbox/first_person_prototype
-- First Person Camera 1.0.347-bf4.1. F3 is the default camera toggle.
local G,S=_G,rawget(_G,'stingray')
if type(S)~='table' or rawget(G,'__webbox_first_person') then return end
local D={time=0,activations=0,forward=.12,right=0,up=.03,bf4_hud={api=1,tick=0,active=false}};rawset(G,'__webbox_first_person',D)
-- Optional Chef API is used only for the original menu shortcut.
do local api=...;if type(api)~='table'then api=rawget(G,'chef')end;if type(api)=='table'and type(api.loader_version)=='string'and type(api.bind)=='function'then D.chef_api=api end end
local dir,file
if type(os)=='table'and type(os.getenv)=='function'then
 local ok,value=pcall(os.getenv,'LOCALAPPDATA');if ok and type(value)=='string'and #value>0 then dir=value end
end
if type(io)=='table'and type(io.open)=='function'then
 local ok,value=pcall(io.open,(dir and dir..'\\'or'')..'Webbox-FirstPerson-Camera.log','w');if ok then file=value end
end
-- Release log: startup and at most 32 distinct fault messages per session.
local logged_faults={};local fault_count=0
local function log(s)
 if not file or logged_faults[s] or fault_count>=32 then return end
 logged_faults[s]=true;fault_count=fault_count+1
 pcall(file.write,file,string.format('%.2f | %s\n',D.time,s));pcall(file.flush,file)
end
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<1000000 end
local function xyz(v)local x,y,z=S.Vector3.to_elements(v);if finite(x)and finite(y)and finite(z)then return x,y,z end end
local world,units,cursor,scan_done=nil,nil,nil,false
local candidates={};local attachments={};local avatars={};local ship_tables={};local wanted=false;local ui_blocked=true;local ui_ready=false;local controls_since=nil;local resume_avatar=nil;local resume_roster=nil;local retired_avatars={};local ui_signature=nil;local ui_warning=false;local sampled=0;local rescan=0
local player_anchor=nil
local gear_visibility,register_head,prime_known_clothing
local basis,authored_view
local mesh_resume=nil;local scope_return=false;local tracked_avatar=nil;local tracked_camera=nil;local paused_next=0;local paused_samples=0;local paused_failed=false
local pulse,request,keydown,button_id=nil,false,false,nil
local scope_hint=false;local middle_previous=false;local middle_button=nil;local aim_hint=false;local aim_observed_native=false;local aim_previous=false;local aim_button=nil;local aim_warning=false;local hip_since=nil;local hip_fov=nil;local native_pose=nil
local scope_exit_wait=false;local scope_until=0;local scope_aim_at=-10;local scope_seen_close=false;local scope_recheck_until=0
local scope_passive=nil
local ads_recovery={entry_at=-10,cancel_until=0,hip_fire=false}
local scope_visual=nil;local scope_visual_allowed=false;local hip_distance=nil;local scope_native_window=false
local fast_next=0;local fast_failed=false;local priority=nil;local priority_next=0
local mouse_id
local extra_keys={}
local function pressed(name)
 local k=extra_keys[name];if not k then k={id=S.Keyboard.button_id(name)};extra_keys[name]=k end
 local b=type(k.id)=='number'and k.id>=0 and S.Keyboard.button(k.id)
 local down=b==true or(type(b)=='number'and b>.5);local edge=down and not k.down;k.down=down;return edge
end
local function camera(r)
 if not r or S.Application.main_world()~=world then return end
 if S.Unit.alive(r.unit)~=true then return end
 local n=S.Unit.num_cameras(r.unit)
 if type(n)~='number' or n<r.slot then return end
 return S.Unit.camera(r.unit,r.slot)
end
local function view_matches(c)
 local v=authored_view
 if not v or v.world~=world or v.camera~=c then return end
 local x,y,z=xyz(S.Camera.local_position(c))
 if x and math.abs(x-v.lx)<.00001 and math.abs(y-v.ly)<.00001 and math.abs(z-v.lz)<.00001 then return v end
end
local function camera_world_position(c)
 local v=view_matches(c);if v then return v.x,v.y,v.z end
 return xyz(S.Camera.world_position(c))
end
local function camera_world_basis(c)
 local v=view_matches(c);if v then return v.wb end
 return basis(S.Camera.world_rotation(c))
end
local function camera_world_forward(c)
 local v=view_matches(c);if v then return v.wb[4],v.wb[5],v.wb[6]end
 return xyz(S.Quaternion.forward(S.Camera.world_rotation(c)))
end
local head_mesh_names={"g_helmet","g_head","g_helmet_LOD1","g_helmet_LOD2","g_head_LOD1","g_head_LOD2","g_head_LOD3","g_hair","g_visor","g_base_light_01_head_01","g_base_light_01_head_011","g_base_light_01_head_01_LOD1","g_base_light_01_head_01_LOD2","g_base_light_01_head_01_LOD3","g_base_light_01_head_01_LOD4","g_base_light_01_head_01_LOD5","g_conscript_head_01","g_conscript_head_01_LOD1","g_conscript_head_01_LOD2","g_conscript_head_01_LOD3","g_conscript_head_01_LOD4","g_conscript_head_01_LOD5","g_generator_lamp_head_01","g_generator_lamp_head_011","g_generator_lamp_head_01_LOD1","g_generator_lamp_head_01_LOD2","g_generator_lamp_head_01_LOD3","g_generator_lamp_head_01_LOD4","g_generator_lamp_head_01_LOD5","g_generator_lamp_head_01_debris_01","g_generator_lamp_head_01_debris_02","g_habs_corpse_head_01","g_habs_corpse_head_01_LOD1","g_habs_corpse_head_01_LOD2","g_habs_corpse_head_01_LOD3","g_habs_corpse_head_01_LOD4","g_habs_corpse_head_01_LOD5","g_head_spike_01","g_head_spike_01_LOD1","g_head_spike_01_LOD2","g_head_spike_01_LOD3","g_head_spike_01_LOD4","g_head_spike_01_LOD5","g_head_spike_02","g_head_spike_02_LOD1","g_head_spike_02_LOD2","g_head_spike_02_LOD3","g_head_spike_03","g_head_spike_03_LOD1","g_head_spike_03_LOD2","g_head_spike_03_LOD3","g_helldiver_head_01","g_helldiver_head_01_LOD1","g_helldiver_head_01_LOD2","g_helldiver_head_01_LOD3","g_helmet_low","g_helmet_low_LOD1","g_helmet_low_LOD2","g_helmet_male","g_helmet_male_LOD1","g_helmet_male_LOD2","g_hive_lord_head","g_hive_lord_head_LOD1","g_hive_lord_head_LOD2","g_hive_lord_head_LOD3","g_hive_lord_head_LOD4","g_hive_lord_head_LOD5","g_seaf_helmet_01","g_seaf_helmet_01_LOD1","g_seaf_helmet_01_LOD2","g_seaf_helmet_01_LOD3","g_bug_corpse_warrior_head_01","g_bug_corpse_warrior_head_01_LOD1","g_bug_corpse_warrior_head_01_LOD2","g_bug_corpse_warrior_head_01_LOD3","g_bug_corpse_warrior_head_01_LOD4","g_head_01","g_head_01_LOD1","g_head_01_LOD2","g_head_01_LOD3"}
local neck_mesh_names={"g_neck", "neck", "neck_body", "neck_armor", "light_neck", "g_neck_body", "g_neck_armor", "g_light_neck", "g_neck_LOD1", "g_neck_LOD2", "neck_body_LOD1", "neck_body_LOD2", "neck_armor_LOD1", "neck_armor_LOD2", "c_neck", "c_neck_LOD0", "c_neck_LOD1", "c_neck_LOD2", "c_neck_LOD3", "c_neck_LOD4", "c_neck_LOD5", "g_c_neck", "g_c_neck_LOD0", "g_c_neck_LOD1", "g_c_neck_LOD2", "g_c_neck_LOD3", "g_c_neck_LOD4", "g_c_neck_LOD5", "c_neck1", "c_neck1_LOD0", "c_neck1_LOD1", "c_neck1_LOD2", "c_neck1_LOD3", "c_neck1_LOD4", "c_neck1_LOD5", "g_c_neck1", "g_c_neck1_LOD0", "g_c_neck1_LOD1", "g_c_neck1_LOD2", "g_c_neck1_LOD3", "g_c_neck1_LOD4", "g_c_neck1_LOD5", "l_neck_back_elbow", "l_neck_back_elbow_LOD0", "l_neck_back_elbow_LOD1", "l_neck_back_elbow_LOD2", "l_neck_back_elbow_LOD3", "l_neck_back_elbow_LOD4", "l_neck_back_elbow_LOD5", "g_l_neck_back_elbow", "g_l_neck_back_elbow_LOD0", "g_l_neck_back_elbow_LOD1", "g_l_neck_back_elbow_LOD2", "g_l_neck_back_elbow_LOD3", "g_l_neck_back_elbow_LOD4", "g_l_neck_back_elbow_LOD5", "l_neck_back_hand", "l_neck_back_hand_LOD0", "l_neck_back_hand_LOD1", "l_neck_back_hand_LOD2", "l_neck_back_hand_LOD3", "l_neck_back_hand_LOD4", "l_neck_back_hand_LOD5", "g_l_neck_back_hand", "g_l_neck_back_hand_LOD0", "g_l_neck_back_hand_LOD1", "g_l_neck_back_hand_LOD2", "g_l_neck_back_hand_LOD3", "g_l_neck_back_hand_LOD4", "g_l_neck_back_hand_LOD5", "l_neck_back_shoulder", "l_neck_back_shoulder_LOD0", "l_neck_back_shoulder_LOD1", "l_neck_back_shoulder_LOD2", "l_neck_back_shoulder_LOD3", "l_neck_back_shoulder_LOD4", "l_neck_back_shoulder_LOD5", "g_l_neck_back_shoulder", "g_l_neck_back_shoulder_LOD0", "g_l_neck_back_shoulder_LOD1", "g_l_neck_back_shoulder_LOD2", "g_l_neck_back_shoulder_LOD3", "g_l_neck_back_shoulder_LOD4", "g_l_neck_back_shoulder_LOD5", "l_neck_front_elbow", "l_neck_front_elbow_LOD0", "l_neck_front_elbow_LOD1", "l_neck_front_elbow_LOD2", "l_neck_front_elbow_LOD3", "l_neck_front_elbow_LOD4", "l_neck_front_elbow_LOD5", "g_l_neck_front_elbow", "g_l_neck_front_elbow_LOD0", "g_l_neck_front_elbow_LOD1", "g_l_neck_front_elbow_LOD2", "g_l_neck_front_elbow_LOD3", "g_l_neck_front_elbow_LOD4", "g_l_neck_front_elbow_LOD5", "l_neck_front_hand", "l_neck_front_hand_LOD0", "l_neck_front_hand_LOD1", "l_neck_front_hand_LOD2", "l_neck_front_hand_LOD3", "l_neck_front_hand_LOD4", "l_neck_front_hand_LOD5", "g_l_neck_front_hand", "g_l_neck_front_hand_LOD0", "g_l_neck_front_hand_LOD1", "g_l_neck_front_hand_LOD2", "g_l_neck_front_hand_LOD3", "g_l_neck_front_hand_LOD4", "g_l_neck_front_hand_LOD5", "l_neck_front_shoulder", "l_neck_front_shoulder_LOD0", "l_neck_front_shoulder_LOD1", "l_neck_front_shoulder_LOD2", "l_neck_front_shoulder_LOD3", "l_neck_front_shoulder_LOD4", "l_neck_front_shoulder_LOD5", "g_l_neck_front_shoulder", "g_l_neck_front_shoulder_LOD0", "g_l_neck_front_shoulder_LOD1", "g_l_neck_front_shoulder_LOD2", "g_l_neck_front_shoulder_LOD3", "g_l_neck_front_shoulder_LOD4", "g_l_neck_front_shoulder_LOD5", "m_neck", "m_neck_LOD0", "m_neck_LOD1", "m_neck_LOD2", "m_neck_LOD3", "m_neck_LOD4", "m_neck_LOD5", "g_m_neck", "g_m_neck_LOD0", "g_m_neck_LOD1", "g_m_neck_LOD2", "g_m_neck_LOD3", "g_m_neck_LOD4", "g_m_neck_LOD5", "neck_LOD0", "neck_LOD1", "neck_LOD2", "neck_LOD3", "neck_LOD4", "neck_LOD5", "g_neck_LOD0", "g_neck_LOD3", "g_neck_LOD4", "g_neck_LOD5", "neck1", "neck1_LOD0", "neck1_LOD1", "neck1_LOD2", "neck1_LOD3", "neck1_LOD4", "neck1_LOD5", "g_neck1", "g_neck1_LOD0", "g_neck1_LOD1", "g_neck1_LOD2", "g_neck1_LOD3", "g_neck1_LOD4", "g_neck1_LOD5", "neck2", "neck2_LOD0", "neck2_LOD1", "neck2_LOD2", "neck2_LOD3", "neck2_LOD4", "neck2_LOD5", "g_neck2", "g_neck2_LOD0", "g_neck2_LOD1", "g_neck2_LOD2", "g_neck2_LOD3", "g_neck2_LOD4", "g_neck2_LOD5", "neck_01", "neck_01_LOD0", "neck_01_LOD1", "neck_01_LOD2", "neck_01_LOD3", "neck_01_LOD4", "neck_01_LOD5", "g_neck_01", "g_neck_01_LOD0", "g_neck_01_LOD1", "g_neck_01_LOD2", "g_neck_01_LOD3", "g_neck_01_LOD4", "g_neck_01_LOD5", "neck_02", "neck_02_LOD0", "neck_02_LOD1", "neck_02_LOD2", "neck_02_LOD3", "neck_02_LOD4", "neck_02_LOD5", "g_neck_02", "g_neck_02_LOD0", "g_neck_02_LOD1", "g_neck_02_LOD2", "g_neck_02_LOD3", "g_neck_02_LOD4", "g_neck_02_LOD5", "neck_03", "neck_03_LOD0", "neck_03_LOD1", "neck_03_LOD2", "neck_03_LOD3", "neck_03_LOD4", "neck_03_LOD5", "g_neck_03", "g_neck_03_LOD0", "g_neck_03_LOD1", "g_neck_03_LOD2", "g_neck_03_LOD3", "g_neck_03_LOD4", "g_neck_03_LOD5", "neck_04", "neck_04_LOD0", "neck_04_LOD1", "neck_04_LOD2", "neck_04_LOD3", "neck_04_LOD4", "neck_04_LOD5", "g_neck_04", "g_neck_04_LOD0", "g_neck_04_LOD1", "g_neck_04_LOD2", "g_neck_04_LOD3", "g_neck_04_LOD4", "g_neck_04_LOD5", "neck_back_jiggle", "neck_back_jiggle_LOD0", "neck_back_jiggle_LOD1", "neck_back_jiggle_LOD2", "neck_back_jiggle_LOD3", "neck_back_jiggle_LOD4", "neck_back_jiggle_LOD5", "g_neck_back_jiggle", "g_neck_back_jiggle_LOD0", "g_neck_back_jiggle_LOD1", "g_neck_back_jiggle_LOD2", "g_neck_back_jiggle_LOD3", "g_neck_back_jiggle_LOD4", "g_neck_back_jiggle_LOD5", "neck_cull", "neck_cull_LOD0", "neck_cull_LOD1", "neck_cull_LOD2", "neck_cull_LOD3", "neck_cull_LOD4", "neck_cull_LOD5", "g_neck_cull", "g_neck_cull_LOD0", "g_neck_cull_LOD1", "g_neck_cull_LOD2", "g_neck_cull_LOD3", "g_neck_cull_LOD4", "g_neck_cull_LOD5", "neck_front_jiggle", "neck_front_jiggle_LOD0", "neck_front_jiggle_LOD1", "neck_front_jiggle_LOD2", "neck_front_jiggle_LOD3", "neck_front_jiggle_LOD4", "neck_front_jiggle_LOD5", "g_neck_front_jiggle", "g_neck_front_jiggle_LOD0", "g_neck_front_jiggle_LOD1", "g_neck_front_jiggle_LOD2", "g_neck_front_jiggle_LOD3", "g_neck_front_jiggle_LOD4", "g_neck_front_jiggle_LOD5", "neck_damaged", "neck_damaged_LOD0", "neck_damaged_LOD1", "neck_damaged_LOD2", "neck_damaged_LOD3", "neck_damaged_LOD4", "neck_damaged_LOD5", "g_neck_damaged", "g_neck_damaged_LOD0", "g_neck_damaged_LOD1", "g_neck_damaged_LOD2", "g_neck_damaged_LOD3", "g_neck_damaged_LOD4", "g_neck_damaged_LOD5", "neck_gore", "neck_gore_LOD0", "neck_gore_LOD1", "neck_gore_LOD2", "neck_gore_LOD3", "neck_gore_LOD4", "neck_gore_LOD5", "g_neck_gore", "g_neck_gore_LOD0", "g_neck_gore_LOD1", "g_neck_gore_LOD2", "g_neck_gore_LOD3", "g_neck_gore_LOD4", "g_neck_gore_LOD5", "neck_stump", "neck_stump_LOD0", "neck_stump_LOD1", "neck_stump_LOD2", "neck_stump_LOD3", "neck_stump_LOD4", "neck_stump_LOD5", "g_neck_stump", "g_neck_stump_LOD0", "g_neck_stump_LOD1", "g_neck_stump_LOD2", "g_neck_stump_LOD3", "g_neck_stump_LOD4", "g_neck_stump_LOD5", "neck_whole", "neck_whole_LOD0", "neck_whole_LOD1", "neck_whole_LOD2", "neck_whole_LOD3", "neck_whole_LOD4", "neck_whole_LOD5", "g_neck_whole", "g_neck_whole_LOD0", "g_neck_whole_LOD1", "g_neck_whole_LOD2", "g_neck_whole_LOD3", "g_neck_whole_LOD4", "g_neck_whole_LOD5", "neck_armor_LOD0", "neck_armor_LOD3", "neck_armor_LOD4", "neck_armor_LOD5", "g_neck_armor_LOD0", "g_neck_armor_LOD1", "g_neck_armor_LOD2", "g_neck_armor_LOD3", "g_neck_armor_LOD4", "g_neck_armor_LOD5", "neck_body_LOD0", "neck_body_LOD3", "neck_body_LOD4", "neck_body_LOD5", "g_neck_body_LOD0", "g_neck_body_LOD1", "g_neck_body_LOD2", "g_neck_body_LOD3", "g_neck_body_LOD4", "g_neck_body_LOD5", "light_neck_LOD0", "light_neck_LOD1", "light_neck_LOD2", "light_neck_LOD3", "light_neck_LOD4", "light_neck_LOD5", "g_light_neck_LOD0", "g_light_neck_LOD1", "g_light_neck_LOD2", "g_light_neck_LOD3", "g_light_neck_LOD4", "g_light_neck_LOD5"}
local function valid_mesh(h)
 if S.Application.main_world()~=world or S.Unit.alive(h.unit)~=true then return end
 if S.Unit.has_mesh(h.unit,h.key)~=true then return end
 return S.Unit.mesh(h.unit,h.key)
end
local function restore_hidden(p)
 if not p or not p.hidden then return end
 for _,h in ipairs(p.hidden)do
  local ok,err=pcall(function()
   local m=h.applied and h.frame_visible==true and valid_mesh(h)
   if m then S.Unit.set_mesh_visibility(h.unit,h.key,true,'default');h.applied=false end
  end)
  if not ok and not h.restore_error then h.restore_error=true;log('MESH RESTORE FAILED '..tostring(err))end
 end
end
local function head_xyz(unit,node)
 if S.Unit.alive(unit)~=true or S.Unit.has_node(unit,'head')~=true then return end
 local current=S.Unit.node(unit,'head')
 if type(current)~='number'or current<1 or current~=math.floor(current)then return end
 return xyz(S.Unit.world_position(unit,current))
end
local function matching_head(unit,node,avatar)
 if S.Unit.alive(unit)~=true or S.Unit.alive(avatar.unit)~=true then return false end
 local x,y,z=head_xyz(unit,node)
 local ax,ay,az=head_xyz(avatar.unit,avatar.node)
 if not x or not ax then return false end
 local distance=(x-ax)^2+(y-ay)^2+(z-az)^2
 return distance<.0025,distance
end
local function scope_clothing_bound(p,h,pass)
 if h.kind~='undergarment'or h.owner_avatar~=p.avatar.unit or not wanted
  or not player_anchor or player_anchor.world~=world or player_anchor.retired or player_anchor.avatar.unit~=p.avatar.unit
  or not(scope_visual_allowed or D.time<(h.scope_owner_until or 0)or(pulse and pulse.avatar.unit==p.avatar.unit and pulse.hidden==p.hidden)
   or(D.exit_mesh_view and D.exit_mesh_view()==p))then return false end
 local roots=pass and pass.clothing_roots or{}
 if pass then pass.clothing_roots=roots end
 local function root(u)
  local r=roots[u]
  if not r then
   local ok,x,y,z=pcall(function()
    if S.Unit.alive(u)~=true or S.Unit.has_node(u,'StingrayEntityRoot')~=true then return end
    local node=S.Unit.node(u,'StingrayEntityRoot')
    if not finite(node)or node<1 or node~=math.floor(node)then return end
    return xyz(S.Unit.world_position(u,node))
   end)
   r={x=ok and x or nil,y=y,z=z};roots[u]=r
  end
  return r.x,r.y,r.z
 end
 local x,y,z=root(h.unit);local ax,ay,az=root(p.avatar.unit)
 if x and ax and(x-ax)^2+(y-ay)^2+(z-az)^2<.0004 then
  if scope_visual_allowed then h.scope_owner_until=D.time+.20 end
  return true
 end
 return false
end
local function owned_head_mesh(p,h,pass)
 local matched,distance
 if pass then
  local found=pass[h.unit]
  if not found then
   if not pass.checked_avatar then
    pass.checked_avatar=true;pass.x,pass.y,pass.z=head_xyz(p.avatar.unit,p.avatar.node)
   end
   local x,y,z
   if h.unit==p.avatar.unit then x,y,z=pass.x,pass.y,pass.z else x,y,z=head_xyz(h.unit,h.node)end
   distance=x and pass.x and((x-pass.x)^2+(y-pass.y)^2+(z-pass.z)^2)or nil
   found={matched=finite(distance)and distance<.0025 or false,distance=distance};pass[h.unit]=found
  end
  matched,distance=found.matched,found.distance
 else matched,distance=matching_head(h.unit,h.node,p.avatar)end
 if matched then
  h.owner_avatar=p.avatar.unit
  if scope_visual_allowed then h.scope_owner_until=D.time+.20 end
  return true
 end
 -- Only a previously qualified local attachment can bridge the brief ADS
 -- skeleton offset. Never acquire a new attachment from this wider radius.
 if wanted and player_anchor and player_anchor.world==world and not player_anchor.retired
  and player_anchor.avatar.unit==p.avatar.unit and h.owner_avatar==p.avatar.unit
  and finite(distance)and distance<.0625
  and(scope_visual_allowed or D.time<(h.scope_owner_until or 0))then
  if scope_visual_allowed then h.scope_owner_until=D.time+.20 end
  return true
 end
 -- Retain only an already qualified local garment while its named root
 -- stays bound to the active local diver, including normal FP after respawn.
 -- New garments still require the original strict head qualification.
 if D.bound_head and D.bound_head.safe('owned',p,h,pass)then return true end
 return scope_clothing_bound(p,h,pass)
end
local function prune_head_cache(p)
 if #p.hidden<48 or D.time<(p.head_prune_at or 0)then return end
 p.head_prune_at=D.time+1
 local keep,dropped={},{}
 for _,h in ipairs(p.hidden)do
  if owned_head_mesh(p,h)and valid_mesh(h)then keep[#keep+1]=h else dropped[#dropped+1]=h end
 end
 restore_hidden({hidden=dropped})
 p.hidden=keep;p.inspected={}
 for _,h in ipairs(keep)do p.inspected[h.unit]=p.inspected[h.unit]or{};p.inspected[h.unit][h.key]=true end
end
-- Priority readiness work reuses already qualified parts; ownership is
-- always checked again in the current pass. No new census or native reads here.
D.mesh_recovery=(function()
 local M={}
 function M.remember(p,a)
  p.local_parts=p.local_parts or{}
  for _,v in ipairs(p.local_parts)do if v.unit==a.unit then v.node=a.node;return end end
  if #p.local_parts>=8 then table.remove(p.local_parts,1)end
  p.local_parts[#p.local_parts+1]={unit=a.unit,node=a.node}
 end
 function M.next(p)
  if D.time<(p.priority_part_next or 0)then return end
  local head,under=not D.hide_head,not D.hide_undergarment
  for _,h in ipairs(p.hidden or{})do if h.owner_avatar==p.avatar.unit then
   if h.kind==nil then head=true elseif h.kind=='undergarment'then under=true end
  end end
  -- Continue checking qualified parts for late streamed meshes and LODs.
  local parts=p.local_parts
  if not parts or #parts==0 then return end
  p.priority_part_next=D.time+.10
  p.priority_part_cursor=(p.priority_part_cursor or 0)%#parts+1
  return parts[p.priority_part_cursor]
 end
 return M
end)()
local function prime_known_head(p,a,root_binding,head_verified)
 if not p or not p.hidden or(not root_binding and not head_verified and not matching_head(a.unit,a.node,p.avatar))then return end
 D.mesh_recovery.remember(p,a)
 prune_head_cache(p)
 p.head_check=p.head_check or{}
 if D.time>=(p.head_check[a.unit]or 0)then
  p.head_check[a.unit]=D.time+(D.time<(p.head_recovery_until or 0)and 0 or .5)
  p.inspected[a.unit]=p.inspected[a.unit]or{}
  for _,key in ipairs(head_mesh_names)do
   if not p.inspected[a.unit][key]and #p.hidden<48 and S.Unit.has_mesh(a.unit,key)==true then
    local v=S.Mesh.visibility(S.Unit.mesh(a.unit,key))
    if type(v)=='boolean'then p.inspected[a.unit][key]=true;p.hidden[#p.hidden+1]={unit=a.unit,node=a.node,key=key,name=key,base=v}end
   end
  end
 end
 -- Clothing readiness must not consume the last cache slot before the helmet.
 if prime_known_clothing and not root_binding then
  local ok=pcall(prime_known_clothing,p,a,true)
  if not ok and not p.clothing_warned then p.clothing_warned=true;log('CLOTHING readiness probe deferred after Lua error; head recovery remains active')end
 end
end
local function inspect_avatar_clothing(p)
 if not p or not p.avatar or not p.hidden or #p.hidden>=47 or not prime_known_clothing then return end
 -- The selected local avatar is already qualified; do not wait for its turn
 -- in a scene-wide attachment ring or the first-eight matching-parts scan.
 local ok=pcall(prime_known_clothing,p,p.avatar,true)
 if not ok and not p.clothing_warned then p.clothing_warned=true;log('CLOTHING readiness probe deferred after Lua error; head recovery remains active')end
end
D.bound_head=(function()
 local M={}
 local function pose(unit,name)
  if S.Unit.alive(unit)~=true or S.Unit.has_node(unit,name)~=true then return end
  local n=S.Unit.node(unit,name);if not finite(n)or n<1 or n%1~=0 then return end
  local x,y,z=xyz(S.Unit.world_position(unit,n));if not x then return end
  local b=basis(S.Unit.world_rotation(unit,n));if b then return{x=x,y=y,z=z,b=b}end
 end
 local function distance(a,b)return(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
 local function matches(a,b)
  if not a or not b or distance(a,b)>=.000004 then return false end
  for i=1,9 do if math.abs(a.b[i]-b.b[i])>.003 then return false end end
  return true
 end
 local function context(p)
  if not p or not p.avatar or not wanted or not D.hide_head or S.Application.main_world()~=world
   or not player_anchor or player_anchor.world~=world or player_anchor.retired or player_anchor.avatar.unit~=p.avatar.unit then return false end
  for _,unit in ipairs(retired_avatars)do if unit==p.avatar.unit then return false end end
  return true
 end
 local function binding(p,a,kind,unique)
  if not context(p)then return end
  local part=pose(a.unit,'StingrayEntityRoot');if not part then return end
  local ref=kind and pose(p.avatar.unit,kind=='head'and'head'or'StingrayEntityRoot')or nil
  if not kind then
   ref=pose(p.avatar.unit,'head');kind='head'
   if not matches(part,ref)then ref=pose(p.avatar.unit,'StingrayEntityRoot');kind='root'end
  end
  if not matches(part,ref)then return end
  if unique then
   local checked={[p.avatar.unit]=true}
   local function separated(unit)
    if checked[unit]then return true end;checked[unit]=true
    if S.Unit.alive(unit)~=true then return true end
    local other=pose(unit,kind=='head'and'head'or'StingrayEntityRoot')
    return other and distance(part,other)>.01
   end
   for _,v in ipairs(avatars)do if not separated(v.unit)then return end end
   for i=#retired_avatars,math.max(1,#retired_avatars-15),-1 do if not separated(retired_avatars[i])then return end end
  end
  return kind
 end
 function M.owned(p,h,pass)
  if h.kind~=nil or h.owner_avatar~=p.avatar.unit or not h.head_root_binding then return false end
  local cache=pass and pass.bound_heads or{}
  if pass then pass.bound_heads=cache end
  local found=cache[h.unit]
  if not found then found={ok=binding(p,h,h.head_root_binding,false)~=nil};cache[h.unit]=found end
  return found.ok
 end
 function M.observe(p,a,d)
  if not D.hide_head or not finite(d)or d<.0025 or d>.25 or a.unit==p.avatar.unit then return end
  -- Existing head records do not prove every attachment has finished loading.
  for _,v in ipairs(avatars)do if v.unit==a.unit then return end end
  for _,unit in ipairs(retired_avatars)do if unit==a.unit then return end end
  p.bound_head_queue=p.bound_head_queue or{};p.bound_head_retry=p.bound_head_retry or{}
  if D.time<(p.bound_head_retry[a.unit]or 0)then return end
  for _,v in ipairs(p.bound_head_queue)do if v.unit==a.unit then return end end
  if #p.bound_head_queue<8 then p.bound_head_queue[#p.bound_head_queue+1]={unit=a.unit,node=a.node,index=1}end
 end
 function M.process(p)
  if not context(p)or not p.bound_head_queue or D.time<(p.bound_head_next or 0)then return end
  p.bound_head_next=D.time+.025
  -- Process late attachments even when another helmet LOD is already cached.
  local a=p.bound_head_queue[1];if not a then return end
  local kind=binding(p,a,nil,false)
  if not kind then p.bound_head_retry[a.unit]=D.time+.5;table.remove(p.bound_head_queue,1);return end
  for _=1,16 do
   local key=head_mesh_names[a.index];a.index=a.index+1
   if not key then p.bound_head_retry[a.unit]=D.time+.5;table.remove(p.bound_head_queue,1);return end
   if S.Unit.has_mesh(a.unit,key)==true then
    if binding(p,a,kind,true)then
     prime_known_head(p,a,kind)
     for _,h in ipairs(p.hidden)do if h.unit==a.unit and h.kind==nil then h.owner_avatar=p.avatar.unit;h.head_root_binding=kind end end
    end
    p.bound_head_retry[a.unit]=D.time+.1;table.remove(p.bound_head_queue,1);return
   end
  end
 end
 function M.safe(method,...)
  local ok,value=pcall(M[method],...)
  if ok then return value end
  local p=select(1,...);if p then p.bound_head_next=D.time+.1 end
  return false
 end
 return M
end)()
-- A clothing unit can have a shifted head joint after respawn. Admit only
-- named undergarments with an exact, unique local root transform; never helmets.
function D.inspect_bound_undergarment(p)
 if not D.hide_undergarment or not p or not p.avatar or not p.hidden or not prime_known_clothing
  or not player_anchor or player_anchor.world~=world or player_anchor.retired
  or player_anchor.avatar.unit~=p.avatar.unit or not wanted or #p.hidden>=47
  or D.time<(p.bound_under_next or 0)then return end
 p.bound_under_next=D.time+.025
 -- Refresh every already-owned garment, including newly streamed LODs.
 -- Diving can offset head joints while the garment root remains bound.
 -- Reuse the existing per-pass ownership check, never a wider distance.
 local refreshed={};local ownership={}
 for _,h in ipairs(p.hidden)do
  if h.kind=='undergarment'and not refreshed[h.unit]
   and owned_head_mesh(p,h,ownership)and valid_mesh(h)then
   refreshed[h.unit]=true
   prime_known_clothing(p,{unit=h.unit,node=h.node},'root')
  end
 end
 p.bound_under_record=nil
 -- Continue discovery: one registered garment does not cover every streamed part.
 local function root(unit)
  if S.Unit.alive(unit)~=true or S.Unit.has_node(unit,'StingrayEntityRoot')~=true then return end
  local n=S.Unit.node(unit,'StingrayEntityRoot');if not finite(n)or n<1 or n%1~=0 then return end
  local x,y,z=xyz(S.Unit.world_position(unit,n));if not x then return end
  local b=basis(S.Unit.world_rotation(unit,n));if not b then return end
  return{x=x,y=y,z=z,b=b}
 end
 local function distance(a,b)return(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
 -- Known garment units get first refusal after a turn; never widen ownership.
 local priority,seen={},{}
 local function enqueue(a)
  if a and not seen[a.unit]then seen[a.unit]=true;priority[#priority+1]=a end
 end
 for _,h in ipairs(p.hidden)do if h.kind=='undergarment'then enqueue(h)end end
 for _,a in ipairs(p.local_parts or{})do enqueue(a)end
 for _,a in ipairs(p.under_candidates or{})do enqueue(a)end
 local budget=math.min(p.mesh_startup and 16 or(D.time<(p.head_recovery_until or 0)and 16 or 4),#attachments)
 for i=1,#priority+budget do
  local a=priority[i]
  if not a then
   p.bound_under_cursor=(p.bound_under_cursor or #attachments)%#attachments+1
   a=attachments[p.bound_under_cursor]
  end
  local foreign=false
  for _,v in ipairs(avatars)do if v.unit==a.unit then foreign=true;break end end
  for _,old in ipairs(retired_avatars)do if old==a.unit then foreign=true;break end end
  if not foreign and S.Unit.alive(a.unit)==true then
   local known=false
   for _,stem in ipairs({'g_torso_undergarment','g_torso_undergarment_male','g_torso_undergarment_female'})do
    for _,suffix in ipairs({'','_LOD1','_LOD2'})do if S.Unit.has_mesh(a.unit,stem..suffix)==true then known=true;break end end
    if known then break end
   end
   if known then
    p.under_candidates=p.under_candidates or{}
    local remembered=false
    for _,v in ipairs(p.under_candidates)do if v.unit==a.unit then remembered=true;break end end
    if not remembered and #p.under_candidates<32 then p.under_candidates[#p.under_candidates+1]={unit=a.unit,node=a.node}end
    local own,part=root(p.avatar.unit),root(a.unit)
    local matched=own and part and distance(own,part)<.000004
    if matched then for i=1,9 do if math.abs(own.b[i]-part.b[i])>.003 then matched=false;break end end end
    if matched then
     local checked={};checked[p.avatar.unit]=true
     local function separated(unit)
      if checked[unit]then return true end;checked[unit]=true
      if S.Unit.alive(unit)~=true then return true end
      local other=root(unit);return other and distance(other,own)>.01
     end
     for _,v in ipairs(avatars)do if not separated(v.unit)then matched=false;break end end
     -- Recent retained diver objects include corpses removed from avatars.
     if matched then for i=#retired_avatars,math.max(1,#retired_avatars-15),-1 do if not separated(retired_avatars[i])then matched=false;break end end end
    end
    if matched then
     prime_known_clothing(p,a,'root')
     for _,h in ipairs(p.hidden)do if h.unit==a.unit and h.kind=='undergarment'then h.owner_avatar=p.avatar.unit;p.bound_under_record=h end end
    end
   end
  end
 end
end
function D.safe_bound_undergarment(p)
 local ok=pcall(D.inspect_bound_undergarment,p)
 if not ok then p.bound_under_next=D.time+.1 end
end
local function inspect_head_meshes(p)
 if not p.hidden then p.hidden={};p.inspected={};p.attachment_cursor=0 end
 inspect_avatar_clothing(p)
 D.safe_bound_undergarment(p)
 local recovering=D.time<(p.head_recovery_until or 0)
 local budget=p.mesh_startup and 16 or(recovering and 16 or(D.hide_head==false and 0 or 4))
 if budget>0 and #attachments>0 then
  -- A new diver can be ready before its helmet finishes attaching. Revisit
  -- registered heads quickly, then keep a small bounded readiness watch.
  -- No fresh world census or wider ownership radius is needed.
  local hx,hy,hz=head_xyz(p.avatar.unit,p.avatar.node)
  if hx then
   local priority=D.mesh_recovery.next(p)
   if priority then
    -- Spend one existing scan slot on a local part, not an extra global scan.
    budget=budget-1
    local x,y,z
    if priority.unit==p.avatar.unit then x,y,z=hx,hy,hz else x,y,z=head_xyz(priority.unit,priority.node)end
    if x and(x-hx)^2+(y-hy)^2+(z-hz)^2<.0025 then
     p.head_check=p.head_check or{};p.head_check[priority.unit]=D.time
     p.clothing_check=p.clothing_check or{};p.clothing_check[priority.unit]=D.time
     prime_known_head(p,priority,nil,true)
     
    end
   end
   for _=1,math.min(budget,#attachments)do
    p.head_recovery_cursor=(p.head_recovery_cursor or 0)%#attachments+1
    local a=attachments[p.head_recovery_cursor]
    local x,y,z
    if a.unit==p.avatar.unit then x,y,z=hx,hy,hz else x,y,z=head_xyz(a.unit,a.node)end
    local distance=x and((x-hx)^2+(y-hy)^2+(z-hz)^2)or nil
    if distance and distance<.0025 then prime_known_head(p,a,nil,true)else D.bound_head.safe('observe',p,a,distance)end
   end
  end
  D.bound_head.safe('process',p)
  if recovering then return end
 end
 local scan=p.mesh_scan
 if not scan then
  if #attachments==0 then return end
  p.attachment_cursor=p.attachment_cursor%#attachments+1
  local a=attachments[p.attachment_cursor]
  if not matching_head(a.unit,a.node,p.avatar)then return end
  scan={unit=a.unit,node=a.node,index=1};p.mesh_scan=scan
 end
 if not matching_head(scan.unit,scan.node,p.avatar)then p.mesh_scan=nil;return end
 for _=1,4 do
  local key=head_mesh_names[scan.index];scan.index=scan.index+1
  if not key then p.mesh_scan=nil;return end
  p.inspected[scan.unit]=p.inspected[scan.unit]or{}
  if not p.inspected[scan.unit][key]then
   if S.Unit.has_mesh(scan.unit,key)==true and #p.hidden<48 then
    local mesh=S.Unit.mesh(scan.unit,key);local v=S.Mesh.visibility(mesh)
    if type(v)=='boolean'then
     p.inspected[scan.unit][key]=true;p.hidden[#p.hidden+1]={unit=scan.unit,node=scan.node,key=key,name=key,base=v}
    end
   end
  end
 end
end
local function register_neck_mesh(p,a,key)
 if type(key)~='string'or #key>160 or not key:lower():find('neck',1,true)or key:lower():find('shadow',1,true)then return end
 for _,h in ipairs(p.hidden)do if h.unit==a.unit and h.key==key then return end end
 if S.Unit.has_mesh(a.unit,key)~=true then return end
 if #p.hidden>=48 then return end
 local mesh=S.Unit.mesh(a.unit,key);local visible=S.Mesh.visibility(mesh)
 if type(visible)=='boolean'then
  p.hidden[#p.hidden+1]={unit=a.unit,node=a.node,key=key,name=key,base=visible,kind='neck'}
 end
end
prime_known_clothing=function(p,a,qualified)
 if not p or not p.hidden or(not qualified and not matching_head(a.unit,a.node,p.avatar))then return end
 D.mesh_recovery.remember(p,a)
 p.clothing_check=p.clothing_check or{}
 if D.time<(p.clothing_check[a.unit]or 0)then return end
 p.clothing_check[a.unit]=D.time+(D.time<(p.head_recovery_until or 0)and 0 or .10)
 if qualified~='root'and D.hide_neck then for i=1,14 do register_neck_mesh(p,a,neck_mesh_names[i])end end
 if a.unit==p.avatar.unit then p.avatar_probe_found=0 end
 if D.hide_undergarment then
  for _,stem in ipairs({'g_torso_undergarment','g_torso_undergarment_male','g_torso_undergarment_female'})do
   for _,suffix in ipairs({'','_LOD1','_LOD2'})do
    local key=stem..suffix;local known=false
    for _,h in ipairs(p.hidden)do if h.unit==a.unit and h.key==key then known=true;break end end
    if not known and #p.hidden<48 then
     local exists=S.Unit.has_mesh(a.unit,key)==true
     if a.unit==p.avatar.unit then if exists then p.avatar_probe_found=p.avatar_probe_found+1 end end
     if exists then
      local visible=S.Mesh.visibility(S.Unit.mesh(a.unit,key))
      if type(visible)=='boolean'then p.hidden[#p.hidden+1]={unit=a.unit,node=a.node,key=key,name=key,base=visible,kind='undergarment'}end
     end
    end
   end
  end
 end
end

-- Reacquisition prioritises proven local parts, then a small discovery slice.
function D.prime_mesh_candidates(p)
 local list,seen={},{}
 local function add(a)
  if a and a.unit and not seen[a.unit]and #list<64 then seen[a.unit]=true;list[#list+1]=a end
 end
 add(p.avatar)
 for _,a in ipairs(p.local_parts or{})do add(a)end
 for _,h in ipairs(p.hidden or{})do add(h)end
 for _=1,math.min(16,#attachments)do
  p.prime_cursor=(p.prime_cursor or 0)%#attachments+1;add(attachments[p.prime_cursor])
 end
 return list
end
local function inspect_neck_meshes_impl(p,prime)
 if not p or not p.hidden then return end
 if prime then
  local matched=0
  for _,a in ipairs(p.prime_parts or D.prime_mesh_candidates(p))do
   if matching_head(a.unit,a.node,p.avatar)then
    matched=matched+1
    for i=1,14 do register_neck_mesh(p,a,neck_mesh_names[i])end
   end
  end
 end
 if #attachments==0 then return end
 p.neck_scan=p.neck_scan or{attachment=1,key=1}
 local scan=p.neck_scan
 if scan.attachment>#attachments then scan.attachment=1 end
 local a=attachments[scan.attachment]
 if not matching_head(a.unit,a.node,p.avatar)then scan.attachment=scan.attachment+1;scan.key=1;return end
 for _=1,12 do
  local key=neck_mesh_names[scan.key]
  if not key then break end
  register_neck_mesh(p,a,key);scan.key=scan.key+1
 end
 -- Use only explicit names verified through Unit.has_mesh. Native numeric
 -- mesh enumeration/name discovery is withdrawn; pcall cannot contain a
 -- native access violation or validate an engine mesh handle.
 if scan.key>#neck_mesh_names then
  scan.attachment=scan.attachment+1;scan.key=1
 end
end
local function inspect_neck_meshes(p,prime)
 if not p or D.time<(p.inspect_neck_meshes_retry or 0)then return end
 local ok=pcall(inspect_neck_meshes_impl,p,prime)
 if not ok then
  p.inspect_neck_meshes_retry=D.time+.1
  if not p.clothing_warned then p.clothing_warned=true;log('CLOTHING readiness probe deferred after Lua error; head recovery remains active')end
 end
end

local function inspect_undergarment_impl(p,prime)
 if not prime and not p.under_sweep and D.time<(p.next_under_check or 0)then return end
 local batch
 if prime then batch=p.prime_parts or D.prime_mesh_candidates(p)
 else
  local sweep=p.under_sweep or{index=1};p.under_sweep=sweep;batch={}
  for _=1,32 do
   local a=attachments[sweep.index]
   if not a then p.under_sweep=nil;p.next_under_check=D.time+1;break end
   batch[#batch+1]=a;sweep.index=sweep.index+1
  end
 end
 local matched=0
 for _,a in ipairs(batch)do
  if matching_head(a.unit,a.node,p.avatar)then
   matched=matched+1
   for _,stem in ipairs({'g_torso_undergarment','g_torso_undergarment_male','g_torso_undergarment_female'})do
    for _,suffix in ipairs({'','_LOD1','_LOD2'})do
     local key=stem..suffix;local known=false
     for _,h in ipairs(p.hidden)do if h.unit==a.unit and h.key==key then known=true;break end end
     if not known and #p.hidden<48 and S.Unit.has_mesh(a.unit,key)==true then
      local mesh=S.Unit.mesh(a.unit,key);local visible=S.Mesh.visibility(mesh)
      if type(visible)=='boolean'then
       p.hidden[#p.hidden+1]={unit=a.unit,node=a.node,key=key,name=key,base=visible,kind='undergarment'}
      end
     end
    end
   end
  end
 end
end
local function inspect_undergarment(p,prime)
 if not p or D.time<(p.inspect_undergarment_retry or 0)then return end
 local ok=pcall(inspect_undergarment_impl,p,prime)
 if not ok then
  p.inspect_undergarment_retry=D.time+.1
  if not p.clothing_warned then p.clothing_warned=true;log('CLOTHING readiness probe deferred after Lua error; head recovery remains active')end
 end
end

local function prime_head_meshes(p)
 p.hidden={};p.inspected={};p.attachment_cursor=0
 local previous=player_anchor and player_anchor.world==world and player_anchor
 p.head_recovery_until=previous and previous.avatar.unit==p.avatar.unit and previous.head_recovery_until or D.time+3
 p.head_recovery_cursor=0
 if mesh_resume and mesh_resume.avatar==p.avatar.unit then
  for _,h in ipairs(mesh_resume.hidden or{})do
   if #p.hidden<48 and owned_head_mesh(p,h)and valid_mesh(h)then
    h.applied=false;p.hidden[#p.hidden+1]=h;p.inspected[h.unit]=p.inspected[h.unit]or{};p.inspected[h.unit][h.key]=true
   end
  end
 end
 mesh_resume=nil
 -- Prime the verified avatar head before clothing can consume a cache slot.
 prime_known_head(p,p.avatar)
 -- Cover common head meshes before the very first anchored render, then retain
 -- the incremental full-name discovery for less common armour and new attachments.
 p.prime_parts=D.prime_mesh_candidates(p)
 local matched=0
 for _,a in ipairs(p.prime_parts)do
  if matching_head(a.unit,a.node,p.avatar)then
   matched=matched+1
   prime_known_head(p,a)
  end
 end
 inspect_neck_meshes(p,true);inspect_undergarment(p,true);p.prime_parts=nil
end
local function hide_for_render(p)
 if not p.hidden then return end
 local pass={}
 for _,h in ipairs(p.hidden)do
  if ((h.kind=='neck'and D.hide_neck)or(h.kind=='undergarment'and D.hide_undergarment)or(h.kind==nil and D.hide_head))and owned_head_mesh(p,h,pass)then
   local m=valid_mesh(h)
   if m then
    if not h.applied then h.frame_visible=S.Mesh.visibility(m)end
    if h.frame_visible==true then h.applied=true;S.Unit.set_mesh_visibility(h.unit,h.key,false,'default')end
   end
  elseif h.applied then restore_hidden({hidden={h}})end
 end
end
local function rehide_before_render(p)
 if not p or not p.hidden or not wanted then return end
 local pass={}
 for _,h in ipairs(p.hidden)do
  if ((h.kind=='neck'and D.hide_neck)or(h.kind=='undergarment'and D.hide_undergarment)or(h.kind==nil and D.hide_head))and owned_head_mesh(p,h,pass)then
   local m=valid_mesh(h)
   if m and S.Mesh.visibility(m)==true then
    -- The engine may reveal a freshly respawned/streamed mesh between update
    -- and render. Capture that current visibility and hide before it is drawn.
    if not h.applied then h.frame_visible=true end
    h.applied=true;S.Unit.set_mesh_visibility(h.unit,h.key,false,'default')
   end
  elseif h.applied then restore_hidden({hidden={h}})end
 end
end
local function hide_scope_visual()
 local p=scope_visual
 if not p then return end
 if not wanted or not scope_visual_allowed or S.Application.main_world()~=world or S.Unit.alive(p.avatar.unit)~=true or not player_anchor or player_anchor.avatar.unit~=p.avatar.unit then
  restore_hidden(p);scope_visual=nil;return
 end
 -- A native sight can stay active while clothing finishes streaming. Keep
 -- existing bounded clothing probes alive even though pulse is suspended.
 if p.scope_clothing_at~=D.time then
  p.scope_clothing_at=D.time
  inspect_avatar_clothing(p)
  D.safe_bound_undergarment(p)
  D.bound_head.safe('process',p)
  inspect_undergarment(p,false)
 end
 hide_for_render(p)
end
local function retire_current_avatars(lost,roster)
 if player_anchor and player_anchor.avatar.unit==lost then player_anchor.retired=true end
 aim_hint=false;scope_hint=false;aim_observed_native=false;hip_since=nil;ads_recovery.entry_at=-10;ads_recovery.cancel_until=0;ads_recovery.hip_fire=false;ads_recovery.released_scope=false
 for _,a in ipairs(roster or avatars)do
  local unit=roster and a or a.unit;local seen=false
  for _,old in ipairs(retired_avatars)do if old==unit then seen=true;break end end
  if not seen then retired_avatars[#retired_avatars+1]=unit end
 end
 local seen=false;for _,unit in ipairs(retired_avatars)do if unit==lost then seen=true end end
 if not seen then retired_avatars[#retired_avatars+1]=lost end
end
local function retired(unit)
 for _,old in ipairs(retired_avatars)do if old==unit then return true end end
 return false
end
local function same(x,y,z,p)
 return p and math.abs(x-p.tx)<.00001 and math.abs(y-p.ty)<.00001 and math.abs(z-p.tz)<.00001
end
local window_flag
local function native_fov(c)
 local value=S.Camera.vertical_fov(c)
 local f=pulse and pulse.fov_frame
 if f and finite(value)and math.abs(value-f.written)<.00001 then
  return f.terminal and not D.terminal_active and f.exit_base or f.base
 end
 return value
end
local function restore_fov(p,c)
 if not p or not p.fov_frame then return end
 if c then
  local value=S.Camera.vertical_fov(c)
  if finite(value)and(math.abs(value-p.fov_frame.written)<.00001 or(p.fov_frame.previous and math.abs(value-p.fov_frame.previous)<.00001))then
   local f=p.fov_frame;S.Camera.set_vertical_fov(c,f.terminal and not D.terminal_active and f.exit_base or f.wide_restore_base or f.base)
  end
 end
 p.fov_frame=nil
end
local function sync_fov(stage)
 if not pulse then return end
 local c=camera(pulse.record);if not c then return end
 if S.Unit.alive(pulse.avatar.unit)~=true then restore_fov(pulse,c);return end
 local view=D.camera_profiles and D.camera_profiles.settings()or D
 local terminal_fp=D.terminal_active and D.terminal_first_person
 if scope_native_window then restore_fov(pulse,c);return end
 if not view.fov_override and not terminal_fp then restore_fov(pulse,c);return end
 if window_flag('has_focus')~=true or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then restore_fov(pulse,c);return end
 if not ui_ready or ui_blocked or scope_hint then return end
 local base=native_fov(c);local baseline=hip_fov or math.rad(60)
 if not pulse.fov_unzoomed_base and finite(base)and base>=.6 and base<=1.8 then pulse.fov_unzoomed_base=base end
 local target=view.fov_override and math.rad(view.fov)or baseline
 local wide_gameplay=D.wide_gameplay_camera==c and D.wide_gameplay_record==pulse.record and finite(D.wide_gameplay_at)
  and D.time-D.wide_gameplay_at>=0 and D.time-D.wide_gameplay_at<=.1
 if finite(base)and((base>=.6 and base<=1.8)or(wide_gameplay and base>1.8 and base<=2.2)or(terminal_fp and base>0 and base<3.14))and finite(target)then
  local current=S.Camera.vertical_fov(c)
  local prior=pulse.fov_frame
  pulse.fov_frame={base=base,written=target,terminal=terminal_fp,exit_base=baseline,wide_restore_base=wide_gameplay and not terminal_fp and pulse.fov_unzoomed_base and math.abs(target-pulse.fov_unzoomed_base)<.00001 and pulse.fov_unzoomed_base or nil,previous=prior and finite(current)and math.abs(current-prior.written)<.00001 and prior.written or nil}
  if not finite(current)or math.abs(current-target)>.00001 then S.Camera.set_vertical_fov(c,target)end
  pulse.fov_frame.previous=nil
 end
end
-- Camera-side convergence experiment. No native weapon aim target is known.
-- Keep numeric quaternion components, never temporary engine quaternions.
-- Held range is an optical box estimate, never a projectile or occlusion query.
D.held_range=(function()
 local M={records={},seen={},status='OFF'}
 local kinds={["0002ba767df856f3"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_3",["0883366204e1ccc5"]="content/env_illuminate/gameplay/il_turret_01",["08e6ffc2474287bd"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_tier_2",["09fe0be51a23396c"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_female",["0ab7b92b131c228c"]="content/fac_bugs/cha_charger_burrower/cha_charger_burrower",["0adc9f9173ad8e1d"]="content/fac_illuminate/cha_corrupted/cha_corrupted_v2",["10081acef6163ef6"]="content/fac_bugs/cha_warrior_acid/cha_warrior_acid",["137988cea16458f7"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_suppressor",["1448d494665d01a0"]="content/env_illuminate/gameplay/il_turret_tactical_obj",["16023e554fee830e"]="content/fac_cyborgs/turrets/cyborg_tank_hull_hmg/cyborg_tank_hull_mg",["1897bdd32105d2dc"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion_assault",["19e18b46ec55d94a"]="content/fac_illuminate/vehicles/illuminate_attack_ship/illuminate_attack_ship",["1a7fcdff98c664b0"]="content/fac_bugs/cha_charger/cha_charger",["1e66ee1f6f7fd00e"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_artillery",["1f0a91729c0004e0"]="content/fac_bugs/cha_hunter/cha_hunter_gloom",["20b9c7734daead65"]="content/fac_illuminate/cha_exomech_melee/cha_exomech_melee",["215ce160a17be4cd"]="content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander_jump",["257d805caa7e10c0"]="content/fac_cyborgs/cha_conscript/cha_conscript_shotgun",["282eb766c1ffa6a1"]="content/fac_cyborgs/vehicles/cyborg_gunship/cyborg_gunship",["2c1a7790c435fd67"]="content/fac_cyborgs/emplacements/cyborg_emplacement_mg/cyborg_emplacement_mg",["2cf3488c4845f8bd"]="content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_turret_heavycannon",["30cf04b2ec8c9bd4"]="content/fac_cyborgs/cha_conscript/cha_conscript_scout",["30f2dee2333f227a"]="content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner_jammer",["31bae74d2f064d8d"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_base",["32541fc4ec7c9cdc"]="content/fac_bugs/cha_warrior/cha_warrior_tier_2",["36aa99cce5e60146"]="content/fac_bugs/cha_boomer/cha_boomer",["3aff5fd7d5450b99"]="content/fac_bugs/cha_charger_bull/cha_charger_bull",["3d0e03e2d574e1ca"]="content/fac_bugs/cha_hunter/cha_hunter_tier_1",["3e0537d606438fea"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_assault",["4019623142351cb6"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_1",["44458a2c52b002fb"]="content/fac_illuminate/cha_corrupted/cha_corrupted_v3",["453fe22c634eb30f"]="content/fac_illuminate/cha_exomech_ranged/cha_exomech_ranged",["49674794a165eda8"]="content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_tank_turret_autocannons",["4e342031a9d5c4f9"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon",["4e97fb073bdc7a4b"]="content/fac_bugs/cha_warrior/cha_warrior_tier_1_captive",["51eea86bf6997e4e"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_1",["53d8919d7b8abd67"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_heavycannon",["54e107dacf6929cb"]="content/fac_cyborgs/cha_berserker/cha_berserker_iron_fleet",["57eed0eac346cd9d"]="content/fac_cyborgs/cha_soldier/cha_soldier_ivory_legion",["58b2b86c11369241"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg_ivory_legion",["5ca832447445c0ba"]="content/fac_bugs/cha_hunter/cha_hunter_tier_2",["5d142c3a73ebc634"]="content/fac_cyborgs/turrets/cyborg_tank_turret_rocketlauncher/cyborg_tank_turret_rocketlauncher",["6021e22338333d88"]="content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser_mission",["604a794ec45bb820"]="content/fac_illuminate/cha_jet_champion/cha_jet_champion",["63df3d07b7424588"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_rocketlauncher",["64090088502435dd"]="content/fac_bugs/cha_shrieker/cha_shrieker",["64ba5f030b114ec1"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_2",["672f7da17f3ba34a"]="content/fac_bugs/cha_impaler/cha_impaler_tentacle",["67dc32dca4f02d33"]="content/fac_illuminate/cha_meatglue/cha_meatglue",["6b202392f4ab605e"]="content/fac_bugs/cha_charger_acid/cha_charger_acid",["6dab2eadf5d8b692"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion",["728421351d440ebc"]="content/fac_bugs/cha_warrior/cha_warrior_gloom",["72a83e49ced6db3d"]="content/fac_bugs/cha_scavenger_spitter/cha_scavenger_spitter",["746a7f3beda32699"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher",["74e2285c01da4f71"]="content/fac_illuminate/vehicles/illuminate_dropship/illuminate_dropship",["78e1497571012c47"]="content/fac_illuminate/cha_corrupted/cha_corrupted",["7acb4bd753b71de0"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_r",["7b48cacdbacb3881"]="content/fac_cyborgs/cha_conscript/cha_conscript_elite",["7ece5304f868f6b3"]="content/fac_cyborgs/cha_conscript/cha_conscript_base",["82a87ad8d595b2ba"]="content/fac_cyborgs/cha_conscript/cha_conscript_flamer",["843d18d4b5512b63"]="content/fac_cyborgs/turrets/cyborg_big_walker_turret_cannon/cyborg_big_walker_turret_cannon",["856e9710e45e760f"]="content/fac_cyborgs/cha_conscript/cha_conscript_jump_melee",["883401af2a98a5f6"]="content/fac_bugs/cha_hunter/cha_hunter_tier_3",["8fb47dd28b398cf7"]="content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_tank_turret_heavycannon",["8ff0a839830a7692"]="content/fac_bugs/cha_scavenger/cha_scavenger_base",["905809a4c28d8a45"]="content/fac_illuminate/cha_bodyhorror_helmetguy/cha_bodyhorror_helmetguy",["960b48a421a3faaa"]="content/fac_bugs/cha_dragon/cha_dragon",["9647b00cc3a9d36f"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg",["965eae5a51acdd4a"]="content/fac_illuminate/cha_tripod/cha_tripod",["96ba14c9ebb49ce1"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_base",["9a8a3aae287b230c"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_2",["9d8827fed763650e"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite",["9e2e17f2ccccafdd"]="content/fac_bugs/cha_strider/cha_strider",["9f57782f00e6ed20"]="content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion",["a05bd1ec67b3ac4c"]="content/fac_bugs/cha_charger/cha_charger_tier2",["a1f37bf2a40fbde4"]="content/fac_bugs/cha_warrior_plus/cha_warrior_plus",["a35207c6f2150806"]="content/fac_bugs/cha_warrior_burrower/cha_warrior_burrower",["a381a11c07d3eb94"]="content/fac_bugs/cha_boomer_burrower/cha_boomer_burrower",["a6a68d8af177f3a1"]="content/fac_cyborgs/cha_berserker/cha_berserker",["a71aafd82c6ebc92"]="content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander",["a98f8b559c7993d8"]="content/fac_cyborgs/emplacements/cyborg_emplacement_hmg/cyborg_emplacement_hmg",["aab438596f5e8fd9"]="content/fac_bugs/cha_scavenger_predator/cha_scavenger_predator",["abdb2e2a0479d8ca"]="content/fac_cyborgs/turrets/cyborg_turret_base",["ac60e78435098c9d"]="content/fac_illuminate/cha_observer/cha_observer",["ae63e525853d7044"]="content/fac_cyborgs/cha_soldier/cha_soldier",["aeaef7a1851e6c9d"]="content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_turret_autocannons",["af0f9b3a163787a5"]="content/fac_cyborgs/cha_conscript/cha_conscript_jump",["b2a6fa1e4284c7e6"]="content/fac_bugs/cha_warrior/cha_warrior_tier_2_guard",["b5dbc0c240c921ad"]="content/fac_cyborgs/cha_berserker/cha_berserker_ivory_legion",["b8580cac32214fc0"]="content/fac_cyborgs/turrets/cyborg_tank_turret_base",["b92435fbf60f0748"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg",["bc242702fb46b7e7"]="content/fac_cyborgs/vehicles/cyborg_siege_engine/cyborg_siege_engine",["be39e313a1e46bb9"]="content/fac_bugs/cha_warrior/cha_warrior_tier_1",["be743b2faa3a6e26"]="content/fac_cyborgs/cha_soldier/cha_soldier_jumppack",["c626d2bb495a202d"]="content/fac_cyborgs/cha_soldier/cha_soldier_iron_fleet",["c6449ffd9ea3779c"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_autocannons",["c9bcccb0a54a82a4"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg_ivory_legion",["cbb1ba3366009c3a"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher_female",["cc188f0c80505c6c"]="content/fac_illuminate/cha_bodyhorror_bladed/cha_bodyhorror_bladed",["cc7022fdd172089b"]="content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser",["ccae5264acd591b7"]="content/fac_bugs/cha_boomer/cha_boomer_tier_2",["cd28a27a79be53d5"]="content/fac_cyborgs/turrets/cyborg_turret_command_bunker_hmg/cyborg_turret_command_bunker_hmg",["content/env_illuminate/gameplay/il_turret_01"]="content/env_illuminate/gameplay/il_turret_01",["content/env_illuminate/gameplay/il_turret_tactical_obj"]="content/env_illuminate/gameplay/il_turret_tactical_obj",["content/fac_bugs/cha_boomer/cha_boomer"]="content/fac_bugs/cha_boomer/cha_boomer",["content/fac_bugs/cha_boomer/cha_boomer_tier_2"]="content/fac_bugs/cha_boomer/cha_boomer_tier_2",["content/fac_bugs/cha_boomer_burrower/cha_boomer_burrower"]="content/fac_bugs/cha_boomer_burrower/cha_boomer_burrower",["content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser"]="content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser",["content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser_mission"]="content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser_mission",["content/fac_bugs/cha_charger/cha_charger"]="content/fac_bugs/cha_charger/cha_charger",["content/fac_bugs/cha_charger/cha_charger_tier2"]="content/fac_bugs/cha_charger/cha_charger_tier2",["content/fac_bugs/cha_charger_acid/cha_charger_acid"]="content/fac_bugs/cha_charger_acid/cha_charger_acid",["content/fac_bugs/cha_charger_bull/cha_charger_bull"]="content/fac_bugs/cha_charger_bull/cha_charger_bull",["content/fac_bugs/cha_charger_burrower/cha_charger_burrower"]="content/fac_bugs/cha_charger_burrower/cha_charger_burrower",["content/fac_bugs/cha_dragon/cha_dragon"]="content/fac_bugs/cha_dragon/cha_dragon",["content/fac_bugs/cha_hive_lord/cha_hive_lord"]="content/fac_bugs/cha_hive_lord/cha_hive_lord",["content/fac_bugs/cha_hunter/cha_hunter_base"]="content/fac_bugs/cha_hunter/cha_hunter_base",["content/fac_bugs/cha_hunter/cha_hunter_gloom"]="content/fac_bugs/cha_hunter/cha_hunter_gloom",["content/fac_bugs/cha_hunter/cha_hunter_tier_1"]="content/fac_bugs/cha_hunter/cha_hunter_tier_1",["content/fac_bugs/cha_hunter/cha_hunter_tier_2"]="content/fac_bugs/cha_hunter/cha_hunter_tier_2",["content/fac_bugs/cha_hunter/cha_hunter_tier_3"]="content/fac_bugs/cha_hunter/cha_hunter_tier_3",["content/fac_bugs/cha_impaler/cha_impaler"]="content/fac_bugs/cha_impaler/cha_impaler",["content/fac_bugs/cha_impaler/cha_impaler_tentacle"]="content/fac_bugs/cha_impaler/cha_impaler_tentacle",["content/fac_bugs/cha_scavenger/cha_scavenger_base"]="content/fac_bugs/cha_scavenger/cha_scavenger_base",["content/fac_bugs/cha_scavenger/cha_scavenger_gloom"]="content/fac_bugs/cha_scavenger/cha_scavenger_gloom",["content/fac_bugs/cha_scavenger/cha_scavenger_tier_1"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_1",["content/fac_bugs/cha_scavenger/cha_scavenger_tier_1_captive"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_1_captive",["content/fac_bugs/cha_scavenger/cha_scavenger_tier_2"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_2",["content/fac_bugs/cha_scavenger_predator/cha_scavenger_predator"]="content/fac_bugs/cha_scavenger_predator/cha_scavenger_predator",["content/fac_bugs/cha_scavenger_spitter/cha_scavenger_spitter"]="content/fac_bugs/cha_scavenger_spitter/cha_scavenger_spitter",["content/fac_bugs/cha_shrieker/cha_shrieker"]="content/fac_bugs/cha_shrieker/cha_shrieker",["content/fac_bugs/cha_shrieker/cha_shrieker_gloom"]="content/fac_bugs/cha_shrieker/cha_shrieker_gloom",["content/fac_bugs/cha_stalker/cha_stalker"]="content/fac_bugs/cha_stalker/cha_stalker",["content/fac_bugs/cha_strider/cha_strider"]="content/fac_bugs/cha_strider/cha_strider",["content/fac_bugs/cha_strider/cha_strider_gloom"]="content/fac_bugs/cha_strider/cha_strider_gloom",["content/fac_bugs/cha_warrior/cha_warrior_base"]="content/fac_bugs/cha_warrior/cha_warrior_base",["content/fac_bugs/cha_warrior/cha_warrior_gloom"]="content/fac_bugs/cha_warrior/cha_warrior_gloom",["content/fac_bugs/cha_warrior/cha_warrior_tier_1"]="content/fac_bugs/cha_warrior/cha_warrior_tier_1",["content/fac_bugs/cha_warrior/cha_warrior_tier_1_captive"]="content/fac_bugs/cha_warrior/cha_warrior_tier_1_captive",["content/fac_bugs/cha_warrior/cha_warrior_tier_2"]="content/fac_bugs/cha_warrior/cha_warrior_tier_2",["content/fac_bugs/cha_warrior/cha_warrior_tier_2_guard"]="content/fac_bugs/cha_warrior/cha_warrior_tier_2_guard",["content/fac_bugs/cha_warrior_acid/cha_warrior_acid"]="content/fac_bugs/cha_warrior_acid/cha_warrior_acid",["content/fac_bugs/cha_warrior_big/cha_warrior_big"]="content/fac_bugs/cha_warrior_big/cha_warrior_big",["content/fac_bugs/cha_warrior_big/cha_warrior_big_tier2"]="content/fac_bugs/cha_warrior_big/cha_warrior_big_tier2",["content/fac_bugs/cha_warrior_burrower/cha_warrior_burrower"]="content/fac_bugs/cha_warrior_burrower/cha_warrior_burrower",["content/fac_bugs/cha_warrior_plus/cha_warrior_plus"]="content/fac_bugs/cha_warrior_plus/cha_warrior_plus",["content/fac_cyborgs/cha_berserker/cha_berserker"]="content/fac_cyborgs/cha_berserker/cha_berserker",["content/fac_cyborgs/cha_berserker/cha_berserker_iron_fleet"]="content/fac_cyborgs/cha_berserker/cha_berserker_iron_fleet",["content/fac_cyborgs/cha_berserker/cha_berserker_ivory_legion"]="content/fac_cyborgs/cha_berserker/cha_berserker_ivory_legion",["content/fac_cyborgs/cha_berserker/cha_berserker_jumppack"]="content/fac_cyborgs/cha_berserker/cha_berserker_jumppack",["content/fac_cyborgs/cha_conscript/cha_conscript_base"]="content/fac_cyborgs/cha_conscript/cha_conscript_base",["content/fac_cyborgs/cha_conscript/cha_conscript_elite"]="content/fac_cyborgs/cha_conscript/cha_conscript_elite",["content/fac_cyborgs/cha_conscript/cha_conscript_flamer"]="content/fac_cyborgs/cha_conscript/cha_conscript_flamer",["content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion"]="content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion",["content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion_tier_2"]="content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion_tier_2",["content/fac_cyborgs/cha_conscript/cha_conscript_jump"]="content/fac_cyborgs/cha_conscript/cha_conscript_jump",["content/fac_cyborgs/cha_conscript/cha_conscript_jump_melee"]="content/fac_cyborgs/cha_conscript/cha_conscript_jump_melee",["content/fac_cyborgs/cha_conscript/cha_conscript_melee"]="content/fac_cyborgs/cha_conscript/cha_conscript_melee",["content/fac_cyborgs/cha_conscript/cha_conscript_scout"]="content/fac_cyborgs/cha_conscript/cha_conscript_scout",["content/fac_cyborgs/cha_conscript/cha_conscript_scout_walker_rider"]="content/fac_cyborgs/cha_conscript/cha_conscript_scout_walker_rider",["content/fac_cyborgs/cha_conscript/cha_conscript_shotgun"]="content/fac_cyborgs/cha_conscript/cha_conscript_shotgun",["content/fac_cyborgs/cha_conscript/cha_conscript_tier_1"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_1",["content/fac_cyborgs/cha_conscript/cha_conscript_tier_2"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_2",["content/fac_cyborgs/cha_conscript/cha_conscript_tier_3"]="content/fac_cyborgs/cha_conscript/cha_conscript_tier_3",["content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander"]="content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander",["content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander_jump"]="content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander_jump",["content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite",["content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_female"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_female",["content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher",["content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher_female"]="content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher_female",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_artillery"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_artillery",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_assault"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_assault",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_base"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_base",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion_assault"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion_assault",["content/fac_cyborgs/cha_lieutenant/cha_lieutenant_suppressor"]="content/fac_cyborgs/cha_lieutenant/cha_lieutenant_suppressor",["content/fac_cyborgs/cha_soldier/cha_soldier"]="content/fac_cyborgs/cha_soldier/cha_soldier",["content/fac_cyborgs/cha_soldier/cha_soldier_iron_fleet"]="content/fac_cyborgs/cha_soldier/cha_soldier_iron_fleet",["content/fac_cyborgs/cha_soldier/cha_soldier_ivory_legion"]="content/fac_cyborgs/cha_soldier/cha_soldier_ivory_legion",["content/fac_cyborgs/cha_soldier/cha_soldier_jumppack"]="content/fac_cyborgs/cha_soldier/cha_soldier_jumppack",["content/fac_cyborgs/cha_soldier/cha_soldier_mg"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg",["content/fac_cyborgs/cha_soldier/cha_soldier_mg_assassinate"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg_assassinate",["content/fac_cyborgs/cha_soldier/cha_soldier_mg_ivory_legion"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg_ivory_legion",["content/fac_cyborgs/cha_soldier/cha_soldier_rpg"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg",["content/fac_cyborgs/cha_soldier/cha_soldier_rpg_assassinate"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg_assassinate",["content/fac_cyborgs/cha_soldier/cha_soldier_rpg_ivory_legion"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg_ivory_legion",["content/fac_cyborgs/cha_soldier/cha_soldier_shotgun_ivory_legion"]="content/fac_cyborgs/cha_soldier/cha_soldier_shotgun_ivory_legion",["content/fac_cyborgs/emplacements/cyborg_emplacement_hmg/cyborg_emplacement_hmg"]="content/fac_cyborgs/emplacements/cyborg_emplacement_hmg/cyborg_emplacement_hmg",["content/fac_cyborgs/emplacements/cyborg_emplacement_mg/cyborg_emplacement_mg"]="content/fac_cyborgs/emplacements/cyborg_emplacement_mg/cyborg_emplacement_mg",["content/fac_cyborgs/turrets/cyborg_big_walker_turret_cannon/cyborg_big_walker_turret_cannon"]="content/fac_cyborgs/turrets/cyborg_big_walker_turret_cannon/cyborg_big_walker_turret_cannon",["content/fac_cyborgs/turrets/cyborg_tank_hull_hmg/cyborg_tank_hull_mg"]="content/fac_cyborgs/turrets/cyborg_tank_hull_hmg/cyborg_tank_hull_mg",["content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_tank_turret_autocannons"]="content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_tank_turret_autocannons",["content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_turret_autocannons"]="content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_turret_autocannons",["content/fac_cyborgs/turrets/cyborg_tank_turret_base"]="content/fac_cyborgs/turrets/cyborg_tank_turret_base",["content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_tank_turret_heavycannon"]="content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_tank_turret_heavycannon",["content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_turret_heavycannon"]="content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_turret_heavycannon",["content/fac_cyborgs/turrets/cyborg_tank_turret_mortar/cyborg_turret_mortar"]="content/fac_cyborgs/turrets/cyborg_tank_turret_mortar/cyborg_turret_mortar",["content/fac_cyborgs/turrets/cyborg_tank_turret_rocketlauncher/cyborg_tank_turret_rocketlauncher"]="content/fac_cyborgs/turrets/cyborg_tank_turret_rocketlauncher/cyborg_tank_turret_rocketlauncher",["content/fac_cyborgs/turrets/cyborg_turret_base"]="content/fac_cyborgs/turrets/cyborg_turret_base",["content/fac_cyborgs/turrets/cyborg_turret_command_bunker_hmg/cyborg_turret_command_bunker_hmg"]="content/fac_cyborgs/turrets/cyborg_turret_command_bunker_hmg/cyborg_turret_command_bunker_hmg",["content/fac_cyborgs/vehicles/cyborg_assault_walker/cyborg_assault_walker"]="content/fac_cyborgs/vehicles/cyborg_assault_walker/cyborg_assault_walker",["content/fac_cyborgs/vehicles/cyborg_dropship/cyborg_dropship"]="content/fac_cyborgs/vehicles/cyborg_dropship/cyborg_dropship",["content/fac_cyborgs/vehicles/cyborg_gunship/cyborg_gunship"]="content/fac_cyborgs/vehicles/cyborg_gunship/cyborg_gunship",["content/fac_cyborgs/vehicles/cyborg_siege_engine/cyborg_siege_engine"]="content/fac_cyborgs/vehicles/cyborg_siege_engine/cyborg_siege_engine",["content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner"]="content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner",["content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner_jammer"]="content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner_jammer",["content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_autocannons"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_autocannons",["content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_base"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_base",["content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_heavycannon"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_heavycannon",["content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_rocketlauncher"]="content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_rocketlauncher",["content/fac_cyborgs/vehicles/cyborg_walker_scout/cyborg_walker_scout"]="content/fac_cyborgs/vehicles/cyborg_walker_scout/cyborg_walker_scout",["content/fac_illuminate/cha_beamer_champion/cha_beamer_champion"]="content/fac_illuminate/cha_beamer_champion/cha_beamer_champion",["content/fac_illuminate/cha_bodyhorror_bladed/cha_bodyhorror_bladed"]="content/fac_illuminate/cha_bodyhorror_bladed/cha_bodyhorror_bladed",["content/fac_illuminate/cha_bodyhorror_helmetguy/cha_bodyhorror_helmetguy"]="content/fac_illuminate/cha_bodyhorror_helmetguy/cha_bodyhorror_helmetguy",["content/fac_illuminate/cha_corrupted/cha_corrupted"]="content/fac_illuminate/cha_corrupted/cha_corrupted",["content/fac_illuminate/cha_corrupted/cha_corrupted_v2"]="content/fac_illuminate/cha_corrupted/cha_corrupted_v2",["content/fac_illuminate/cha_corrupted/cha_corrupted_v3"]="content/fac_illuminate/cha_corrupted/cha_corrupted_v3",["content/fac_illuminate/cha_exomech_melee/cha_exomech_melee"]="content/fac_illuminate/cha_exomech_melee/cha_exomech_melee",["content/fac_illuminate/cha_exomech_ranged/cha_exomech_ranged"]="content/fac_illuminate/cha_exomech_ranged/cha_exomech_ranged",["content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff",["content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_fake"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_fake",["content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_tier_2"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_tier_2",["content/fac_illuminate/cha_jet_champion/cha_jet_champion"]="content/fac_illuminate/cha_jet_champion/cha_jet_champion",["content/fac_illuminate/cha_meatglue/cha_meatglue"]="content/fac_illuminate/cha_meatglue/cha_meatglue",["content/fac_illuminate/cha_observer/cha_observer"]="content/fac_illuminate/cha_observer/cha_observer",["content/fac_illuminate/cha_tripod/cha_tripod"]="content/fac_illuminate/cha_tripod/cha_tripod",["content/fac_illuminate/cha_tripod/cha_tripod_tier_2"]="content/fac_illuminate/cha_tripod/cha_tripod_tier_2",["content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon",["content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_l"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_l",["content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_r"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_r",["content/fac_illuminate/vehicles/illuminate_attack_ship/illuminate_attack_ship"]="content/fac_illuminate/vehicles/illuminate_attack_ship/illuminate_attack_ship",["content/fac_illuminate/vehicles/illuminate_dropship/illuminate_dropship"]="content/fac_illuminate/vehicles/illuminate_dropship/illuminate_dropship",["content/fac_illuminate/vehicles/illuminate_war_machine/illuminate_war_machine"]="content/fac_illuminate/vehicles/illuminate_war_machine/illuminate_war_machine",["d37e8d120d2836e3"]="content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner",["d465d9c7f77a07cb"]="content/fac_bugs/cha_hive_lord/cha_hive_lord",["d522fd4748d443a5"]="content/fac_bugs/cha_warrior_big/cha_warrior_big",["d5792f6856b06ba4"]="content/fac_cyborgs/cha_berserker/cha_berserker_jumppack",["d63fcbff0851b7af"]="content/fac_illuminate/cha_tripod/cha_tripod_tier_2",["d8cbc4a807a6d035"]="content/fac_cyborgs/cha_conscript/cha_conscript_melee",["d9511e9f6bd62e3f"]="content/fac_bugs/cha_hunter/cha_hunter_base",["da40bb347c7447f2"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff",["db90077e76faa025"]="content/fac_cyborgs/vehicles/cyborg_dropship/cyborg_dropship",["db964631be1cf501"]="content/fac_bugs/cha_scavenger/cha_scavenger_gloom",["dcf8e74212fbee3b"]="content/fac_bugs/cha_impaler/cha_impaler",["dfbacbd977a948dc"]="content/fac_bugs/cha_scavenger/cha_scavenger_tier_1_captive",["e0353177f1329573"]="content/fac_cyborgs/cha_soldier/cha_soldier_shotgun_ivory_legion",["e683d2ca5618d74a"]="content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion_tier_2",["e8f19a0aa958e46d"]="content/fac_illuminate/cha_beamer_champion/cha_beamer_champion",["eacee39fa017b495"]="content/fac_bugs/cha_warrior/cha_warrior_base",["ef04cb84d097a497"]="content/fac_bugs/cha_strider/cha_strider_gloom",["ef570293245a17c2"]="content/fac_cyborgs/vehicles/cyborg_assault_walker/cyborg_assault_walker",["f0b26fa9258128d3"]="content/fac_bugs/cha_shrieker/cha_shrieker_gloom",["f1610ac48cdc5240"]="content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_fake",["f196069e7e14c497"]="content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_l",["f22d027b37bef107"]="content/fac_illuminate/vehicles/illuminate_war_machine/illuminate_war_machine",["f540ca9d9d4a422e"]="content/fac_bugs/cha_stalker/cha_stalker",["f66d0bad8693779a"]="content/fac_cyborgs/cha_soldier/cha_soldier_rpg_assassinate",["f79cd8bb654397df"]="content/fac_bugs/cha_warrior_big/cha_warrior_big_tier2",["f8131632aa867107"]="content/fac_cyborgs/vehicles/cyborg_walker_scout/cyborg_walker_scout",["f8b5a81a86d5d4eb"]="content/fac_cyborgs/cha_soldier/cha_soldier_mg_assassinate",["fb9937035d652c43"]="content/fac_cyborgs/cha_conscript/cha_conscript_scout_walker_rider",["ff5cc825b9571052"]="content/fac_cyborgs/turrets/cyborg_tank_turret_mortar/cyborg_turret_mortar"}
 local resources={"content/env_illuminate/gameplay/il_turret_01","content/env_illuminate/gameplay/il_turret_tactical_obj","content/fac_bugs/cha_boomer/cha_boomer","content/fac_bugs/cha_boomer/cha_boomer_tier_2","content/fac_bugs/cha_boomer_burrower/cha_boomer_burrower","content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser","content/fac_bugs/cha_boomer_nurser/cha_boomer_nurser_mission","content/fac_bugs/cha_charger/cha_charger","content/fac_bugs/cha_charger/cha_charger_tier2","content/fac_bugs/cha_charger_acid/cha_charger_acid","content/fac_bugs/cha_charger_bull/cha_charger_bull","content/fac_bugs/cha_charger_burrower/cha_charger_burrower","content/fac_bugs/cha_dragon/cha_dragon","content/fac_bugs/cha_hive_lord/cha_hive_lord","content/fac_bugs/cha_hunter/cha_hunter_base","content/fac_bugs/cha_hunter/cha_hunter_gloom","content/fac_bugs/cha_hunter/cha_hunter_tier_1","content/fac_bugs/cha_hunter/cha_hunter_tier_2","content/fac_bugs/cha_hunter/cha_hunter_tier_3","content/fac_bugs/cha_impaler/cha_impaler","content/fac_bugs/cha_impaler/cha_impaler_tentacle","content/fac_bugs/cha_scavenger/cha_scavenger_base","content/fac_bugs/cha_scavenger/cha_scavenger_gloom","content/fac_bugs/cha_scavenger/cha_scavenger_tier_1","content/fac_bugs/cha_scavenger/cha_scavenger_tier_1_captive","content/fac_bugs/cha_scavenger/cha_scavenger_tier_2","content/fac_bugs/cha_scavenger_predator/cha_scavenger_predator","content/fac_bugs/cha_scavenger_spitter/cha_scavenger_spitter","content/fac_bugs/cha_shrieker/cha_shrieker","content/fac_bugs/cha_shrieker/cha_shrieker_gloom","content/fac_bugs/cha_stalker/cha_stalker","content/fac_bugs/cha_strider/cha_strider","content/fac_bugs/cha_strider/cha_strider_gloom","content/fac_bugs/cha_warrior/cha_warrior_base","content/fac_bugs/cha_warrior/cha_warrior_gloom","content/fac_bugs/cha_warrior/cha_warrior_tier_1","content/fac_bugs/cha_warrior/cha_warrior_tier_1_captive","content/fac_bugs/cha_warrior/cha_warrior_tier_2","content/fac_bugs/cha_warrior/cha_warrior_tier_2_guard","content/fac_bugs/cha_warrior_acid/cha_warrior_acid","content/fac_bugs/cha_warrior_big/cha_warrior_big","content/fac_bugs/cha_warrior_big/cha_warrior_big_tier2","content/fac_bugs/cha_warrior_burrower/cha_warrior_burrower","content/fac_bugs/cha_warrior_plus/cha_warrior_plus","content/fac_cyborgs/cha_berserker/cha_berserker","content/fac_cyborgs/cha_berserker/cha_berserker_iron_fleet","content/fac_cyborgs/cha_berserker/cha_berserker_ivory_legion","content/fac_cyborgs/cha_berserker/cha_berserker_jumppack","content/fac_cyborgs/cha_conscript/cha_conscript_base","content/fac_cyborgs/cha_conscript/cha_conscript_elite","content/fac_cyborgs/cha_conscript/cha_conscript_flamer","content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion","content/fac_cyborgs/cha_conscript/cha_conscript_ivory_legion_tier_2","content/fac_cyborgs/cha_conscript/cha_conscript_jump","content/fac_cyborgs/cha_conscript/cha_conscript_jump_melee","content/fac_cyborgs/cha_conscript/cha_conscript_melee","content/fac_cyborgs/cha_conscript/cha_conscript_scout","content/fac_cyborgs/cha_conscript/cha_conscript_scout_walker_rider","content/fac_cyborgs/cha_conscript/cha_conscript_shotgun","content/fac_cyborgs/cha_conscript/cha_conscript_tier_1","content/fac_cyborgs/cha_conscript/cha_conscript_tier_2","content/fac_cyborgs/cha_conscript/cha_conscript_tier_3","content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander","content/fac_cyborgs/cha_conscript_commander/cha_conscript_commander_jump","content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite","content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_female","content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher","content/fac_cyborgs/cha_cyborg_elite/cha_cyborg_elite_rusher_female","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_artillery","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_assault","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_base","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_ivory_legion_assault","content/fac_cyborgs/cha_lieutenant/cha_lieutenant_suppressor","content/fac_cyborgs/cha_soldier/cha_soldier","content/fac_cyborgs/cha_soldier/cha_soldier_iron_fleet","content/fac_cyborgs/cha_soldier/cha_soldier_ivory_legion","content/fac_cyborgs/cha_soldier/cha_soldier_jumppack","content/fac_cyborgs/cha_soldier/cha_soldier_mg","content/fac_cyborgs/cha_soldier/cha_soldier_mg_assassinate","content/fac_cyborgs/cha_soldier/cha_soldier_mg_ivory_legion","content/fac_cyborgs/cha_soldier/cha_soldier_rpg","content/fac_cyborgs/cha_soldier/cha_soldier_rpg_assassinate","content/fac_cyborgs/cha_soldier/cha_soldier_rpg_ivory_legion","content/fac_cyborgs/cha_soldier/cha_soldier_shotgun_ivory_legion","content/fac_cyborgs/emplacements/cyborg_emplacement_hmg/cyborg_emplacement_hmg","content/fac_cyborgs/emplacements/cyborg_emplacement_mg/cyborg_emplacement_mg","content/fac_cyborgs/turrets/cyborg_big_walker_turret_cannon/cyborg_big_walker_turret_cannon","content/fac_cyborgs/turrets/cyborg_tank_hull_hmg/cyborg_tank_hull_mg","content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_tank_turret_autocannons","content/fac_cyborgs/turrets/cyborg_tank_turret_autocannons/cyborg_turret_autocannons","content/fac_cyborgs/turrets/cyborg_tank_turret_base","content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_tank_turret_heavycannon","content/fac_cyborgs/turrets/cyborg_tank_turret_cannon/cyborg_turret_heavycannon","content/fac_cyborgs/turrets/cyborg_tank_turret_mortar/cyborg_turret_mortar","content/fac_cyborgs/turrets/cyborg_tank_turret_rocketlauncher/cyborg_tank_turret_rocketlauncher","content/fac_cyborgs/turrets/cyborg_turret_base","content/fac_cyborgs/turrets/cyborg_turret_command_bunker_hmg/cyborg_turret_command_bunker_hmg","content/fac_cyborgs/vehicles/cyborg_assault_walker/cyborg_assault_walker","content/fac_cyborgs/vehicles/cyborg_dropship/cyborg_dropship","content/fac_cyborgs/vehicles/cyborg_gunship/cyborg_gunship","content/fac_cyborgs/vehicles/cyborg_siege_engine/cyborg_siege_engine","content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner","content/fac_cyborgs/vehicles/cyborg_spawner/cyborg_spawner_jammer","content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_autocannons","content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_base","content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_heavycannon","content/fac_cyborgs/vehicles/cyborg_tank/cyborg_tank_rocketlauncher","content/fac_cyborgs/vehicles/cyborg_walker_scout/cyborg_walker_scout","content/fac_illuminate/cha_beamer_champion/cha_beamer_champion","content/fac_illuminate/cha_bodyhorror_bladed/cha_bodyhorror_bladed","content/fac_illuminate/cha_bodyhorror_helmetguy/cha_bodyhorror_helmetguy","content/fac_illuminate/cha_corrupted/cha_corrupted","content/fac_illuminate/cha_corrupted/cha_corrupted_v2","content/fac_illuminate/cha_corrupted/cha_corrupted_v3","content/fac_illuminate/cha_exomech_melee/cha_exomech_melee","content/fac_illuminate/cha_exomech_ranged/cha_exomech_ranged","content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff","content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_fake","content/fac_illuminate/cha_illuminate_guy_staff/cha_illuminate_guy_staff_tier_2","content/fac_illuminate/cha_jet_champion/cha_jet_champion","content/fac_illuminate/cha_meatglue/cha_meatglue","content/fac_illuminate/cha_observer/cha_observer","content/fac_illuminate/cha_tripod/cha_tripod","content/fac_illuminate/cha_tripod/cha_tripod_tier_2","content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon","content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_l","content/fac_illuminate/vehicles/armaments/illuminate_turret_warmachine/illuminate_turret_wm_cannon_head_r","content/fac_illuminate/vehicles/illuminate_attack_ship/illuminate_attack_ship","content/fac_illuminate/vehicles/illuminate_dropship/illuminate_dropship","content/fac_illuminate/vehicles/illuminate_war_machine/illuminate_war_machine"}
 function M.note(value)
  M.status=value;M.last_status=value
 end
 function M.observe(u,name)
  if not D.auto_range then return end
  if M.world~=world then M.world=world;M.records={};M.seen={};M.overflow=false;M.pruned_at=nil;M.range_cursor=0;M.new_record=nil;M.replace_at=nil;M.replace_cursor=0 end
  if M.seen[u]then return end
  local key=type(name)=='string'and(name:match('^#ID%[(%x+)%]$')or name):lower()
  key=key and kinds[key]
  if not key or M.seen[u]then return end
  if #M.records>=128 and (not M.pruned_at or D.time-M.pruned_at>=.5) then
   M.pruned_at=D.time
   local keep={};M.seen={}
   for _,v in ipairs(M.records)do if S.Unit.alive(v.unit)==true then keep[#keep+1]=v;M.seen[v.unit]=true end end
   M.records=keep
  end
  if #M.records<128 then M.records[#M.records+1]={unit=u,key=key};M.seen[u]=true;M.new_record=M.records[#M.records] else
   M.overflow=true
   if D.time>=(M.replace_at or 0)then
    M.replace_at=D.time+.05
    local protected={};local q=M.session
    if q then for _,v in ipairs(q.active or{})do protected[v.unit]=true end;if q.locked_unit then protected[q.locked_unit]=true end end
    for _=1,16 do
     M.replace_cursor=(M.replace_cursor or 0)%#M.records+1
     local v=M.records[M.replace_cursor]
     if not protected[v.unit]then M.seen[v.unit]=nil;M.records[M.replace_cursor]={unit=u,key=key};M.seen[u]=true;M.new_record=M.records[M.replace_cursor];break end
    end
   end
  end
 end
 -- One named-resource query per 0.05 seconds, never a whole-scene scan.
 function M.refresh()
  if not D.auto_range or not wanted or not world or S.Application.main_world()~=world
   or D.time<(M.refresh_at or 0)then return end
  M.refresh_at=D.time+.05
  if type(S.World.units_by_resource)~='function'then return end
  M.resource_index=(M.resource_index or 0)%#resources+1
  local name=resources[M.resource_index]
  local ok,list=pcall(S.World.units_by_resource,world,name)
  if not ok or type(list)~='table'then return end
  local n=0
  for _,u in pairs(list)do
   n=n+1;if n>64 then M.overflow=true;break end
   if S.Unit.alive(u)==true then M.observe(u,name)end
  end
 end
 -- Copy final displayed pose as numbers only; no engine camera/vector retained.
 function M.capture_display(p,c)
  p.range_display=nil
  if not D.auto_range then return end
  if not wanted or ui_blocked or not ui_ready or D.panel_open or scope_hint or scope_exit_wait or scope_passive then return end
  local x,y,z=xyz(S.Camera.world_position(c));local b=basis(S.Camera.world_rotation(c))
  if not x or not b then return end
  p.range_display={world=world,time=D.time,x=x,y=y,z=z,fx=b[4],fy=b[5],fz=b[6]}
 end
 local cone_side_factor=math.tan(math.rad(6))^2
 local priority_turn_cos=math.cos(math.rad(1.5))
 local function rank_angular(a,b)
  if a.angular~=b.angular then return a.angular<b.angular end
  if a.depth~=b.depth then return a.depth<b.depth end
  return a.index<b.index
 end
 local function rank_depth(a,b)
  if a.depth~=b.depth then return a.depth<b.depth end
  return a.index<b.index
 end
 -- Four rotating root samples per update; the active pool alone gets frequent refreshes.
 local function sample_root(v)
  v.range_at=D.time;v.rx=nil;v.ry=nil;v.rz=nil
  if S.Unit.alive(v.unit)==true then v.rx,v.ry,v.rz=xyz(S.Unit.world_position(v.unit,1))end
 end
 local function background(q)
  if M.world~=world then return end
  if q.background_at==D.time then return end
  q.background_at=D.time
  local pending=M.new_record;M.new_record=nil
  if pending then sample_root(pending)end
  for _=1,math.min(pending and 3 or 4,#M.records)do
   M.range_cursor=(M.range_cursor or 0)%#M.records+1
   local v=M.records[M.range_cursor]
   if not v.range_at or D.time-v.range_at>=.05 then sample_root(v)end
  end
 end
 local function probe_pick(wx,wy,wz,wb,only)
  if M.world~=world or S.Application.main_world()~=world or #M.records==0 then M.status='DISCOVERING';return end
  if type(S.Unit.box)~='function'or type(S.Math)~='table'or type(S.Math.ray_box_intersection)~='function'then M.status='UNAVAILABLE';return end
  local q=M.session;local view=q and q.priority_view
  if only then sample_root(only)
  elseif q then
   for _,v in ipairs(q.active or{})do if v.range_at~=D.time then sample_root(v)end end
  end
  local candidates={};local best,retained=nil,nil
  for index,v in ipairs(only and {only}or M.records)do
   if S.Unit.alive(v.unit)==true then
    -- Only shortlisted candidates require fresh resource validation.
    do
     local x,y,z=v.rx,v.ry,v.rz
     if not v.range_at or D.time-v.range_at>2.5 then x=nil end
     if x then
      local dx,dy,dz=x-wx,y-wy,z-wz
      local depth=dx*wb[4]+dy*wb[5]+dz*wb[6]
      local side=math.max(0,dx*dx+dy*dy+dz*dz-depth*depth)
      local view_near=false;local bounds_near=false;local angular=side/math.max(1,depth*depth)
      if view then
       local vx,vy,vz=x-view.x,y-view.y,z-view.z
       local vd=vx*view.fx+vy*view.fy+vz*view.fz
       local vs=math.max(0,vx*vx+vy*vy+vz*vz-vd*vd)
       local radius=v.priority_radius
       bounds_near=radius~=nil and vd>=2 and vd<=210 and vs<=radius*radius
       -- Bootstrap large bodies before their bounds have been learned. This
       -- admits candidates only; a fresh box intersection must still prove a hit.
       local envelope=radius or 30
       view_near=vd>=2 and vd<=210 and(vs<=math.max(64,envelope*envelope)or bounds_near)
       if vd>0 then angular=vs/math.max(1,vd*vd)end
      end
      if depth>=2 and depth<=210 and((depth<=110 and side<=math.max(64,depth*depth*cone_side_factor))or view_near)then
       candidates[#candidates+1]={unit=v.unit,dx=dx,dy=dy,dz=dz,depth=depth,side=side,angular=angular,index=index,record=v,bounds_near=bounds_near}
      end
     end
    end
   end
  end
  -- At most15 active targets and box reads: retained target, bounds priority, central/nearby
  -- candidates and rotating discovery. Numeric ranking stays bounded.
  local chosen={};local used={}
  local function add(v)if v and #chosen<15 and not used[v.unit]then used[v.unit]=true;chosen[#chosen+1]=v end end
  if q and q.locked_unit then for _,v in ipairs(candidates)do if v.unit==q.locked_unit then add(v);break end end end
  -- Four reserved candidates whose learned root envelope crosses the view ray.
  -- This only selects fresh box checks; cached geometry cannot award a hit.
  table.sort(candidates,rank_depth)
  local reserved=0
  for _,v in ipairs(candidates)do
   if v.bounds_near and not used[v.unit]then add(v);reserved=reserved+1;if reserved>=4 then break end end
  end
  -- Only the first ten angular candidates can contribute. Keep depth order
  -- intact for near-target selection and the rotating discovery cursor.
  local angular={}
  for _,v in ipairs(candidates)do
   local at=#angular+1
   while at>1 and rank_angular(v,angular[at-1])do at=at-1 end
   if at<=10 then
    for i=math.min(10,#angular+1),at+1,-1 do angular[i]=angular[i-1]end
    angular[at]=v
   end
  end
  for _,v in ipairs(angular)do if #chosen>=10 then break end;add(v)end
  for _,v in ipairs(candidates)do if #chosen>=13 then break end;add(v)end
  -- Rotate the remaining two checks to learn bounds outside the usual shortlist.
  if q and #candidates>0 then
   for i=1,#candidates do
    if #chosen>=15 then break end
    q.bounds_cursor=(q.bounds_cursor or 0)%#candidates+1
    add(candidates[q.bounds_cursor])
   end
  end
  if q and not only then q.active={};for _,v in ipairs(chosen)do q.active[#q.active+1]=v.record end end
  local ray_origin=S.Vector3(wx,wy,wz);local ray_direction=S.Vector3(wb[4],wb[5],wb[6])
  local view_origin=view and S.Vector3(view.x,view.y,view.z)
  local view_direction=view and S.Vector3(view.fx,view.fy,view.fz)
  for _,v in ipairs(chosen)do
   local dx,dy,dz,depth,side=v.dx,v.dy,v.dz,v.depth,v.side
   local name=S.Unit.debug_name(v.unit)
   local key=type(name)=='string'and(name:match('^#ID%[(%x+)%]$')or name):lower()
   local pose,extent
   if key and kinds[key]==v.record.key then pose,extent=S.Unit.box(v.unit)end
   if pose and extent then
    local ex,ey,ez=xyz(extent)
    if ex and ex>0 and ey>0 and ez>0 and ex<30 and ey<30 and ez<30 then
     -- Conservative root envelope, not a collision result or retained native pose.
     v.record.priority_radius=math.min(30,2*math.sqrt(ex*ex+ey*ey+ez*ez))
     local size=S.Vector3(ex,ey,ez)
     local distance=S.Math.ray_box_intersection(ray_origin,ray_direction,pose,size)
     local direct=false
     if view then
      local visible=S.Math.ray_box_intersection(view_origin,view_direction,pose,size)
      if finite(visible)and visible>=0 then
       local projected=(view.x+view.fx*visible-wx)*wb[4]+(view.y+view.fy*visible-wy)*wb[5]+(view.z+view.fz*visible-wz)*wb[6]
       if finite(projected)and projected>=3 and projected<=200 then direct=true;distance=projected end
      end
     end
     if not(finite(distance)and distance>=0)and side<=depth*depth*cone_side_factor then
      local length=math.sqrt(dx*dx+dy*dy+dz*dz)
      if length>0 then
       local near=S.Math.ray_box_intersection(ray_origin,S.Vector3(dx/length,dy/length,dz/length),pose,size)
       if finite(near)and near>=0 then distance=near*depth/length end
      end
     end
     if finite(distance)and distance>=3 and distance<=(direct and 200 or 100)then
      local is_retained=q and v.unit==q.locked_unit
      local is_best=not best or(direct and not best.direct)or(direct==best.direct and distance<best.distance)
      if is_retained or is_best then
       local hit={unit=v.unit,record=v.record,distance=distance,direct=direct}
       if is_retained then retained=hit end
       if is_best then best=hit end
      end
     end
    end
   end
  end
  -- Keep minor cone competition from changing range. Direct hits always outrank
  -- cone-only hits, and the nearest of multiple direct hits still wins.
  if retained and best and not best.direct and not retained.direct and best.distance>=retained.distance*.85 then best=retained end
  if best then return best end
  M.status='NO TARGET'
 end
 local function pick(wx,wy,wz,wb)
  return probe_pick(wx,wy,wz,wb)
 end
 -- Read physical WASD without consuming key events or changing bindings.
 function M.moving()
  if type(S.Keyboard)~='table'or type(S.Keyboard.button_id)~='function'or type(S.Keyboard.button)~='function'then return false end
  M.move_ids=M.move_ids or{}
  for _,key in ipairs({'w','a','s','d'})do
   local id=M.move_ids[key]
   if id==nil then id=S.Keyboard.button_id(key);M.move_ids[key]=finite(id)and id>=0 and id or false;id=M.move_ids[key]end
   if id then local value=S.Keyboard.button(id);if value==true or(type(value)=='number'and value>.5)then return true end end
  end
  return false
 end
 local function probe_failed(q)
  q.retry_at=D.time+.5;q.done=true;q.refresh_at=q.retry_at
  q.lost_since=q.lost_since or D.time;M.note('UNAVAILABLE')
  if D.time>=(M.warning_at or 0)then
   M.warning_at=D.time+5;log('AUTO RANGE probe failed; fallback pending')
  end
 end
 -- Estimate visible convergence change using the current rendered eye offset.
 local function correction_angle(q,a,b)
  if not q.lever or q.lever<.01 then return nil end
  return math.abs(math.atan(q.lever/math.max(1,a-(q.along or 0)))-math.atan(q.lever/math.max(1,b-(q.along or 0))))
 end
 local function meaningful(q,target,same)
  if not q.target then return true end
  local delta=math.abs(target-q.target)
  if delta<math.max(1.5,q.target*.05)then return false end
  local angle=same and correction_angle(q,q.target,target)
  return not angle or angle>=math.rad(.08)or delta>=math.max(4,q.target*.15)
 end
 function M.distance(p,wx,wy,wz,wb)
  local base=30 -- Fixed fallback; saved manual values cannot reset acquisition.
  -- Our settings overlay pauses acquisition, not the current convergence.
  -- Game menus, ADS, ownership/world changes and explicit OFF still clear it.
  local held=M.session
  if D.panel_open and D.auto_range and D.aim_alignment and wanted and ui_ready and not ui_blocked
   and not D.terminal_active and not scope_hint and not scope_exit_wait and not scope_passive
   and held and held.p==p and held.world==world and held.base==base and finite(held.inverse)and held.inverse>0 then
   if held.lost_since then held.lost_since=held.lost_since+math.max(0,D.time-held.last)end
   held.last=D.time
   return math.max(held.mech and 20 or 5,1/held.inverse)
  end
  local mech=false
  if D.auto_range and D.aim_alignment and wanted and ui_ready and not ui_blocked and not D.panel_open
   and type(D.range_vehicle_context)=='function'then
   local ok,kind=pcall(D.range_vehicle_context);mech=ok and kind=='mech'
  end
  local ordinary=D.auto_range and D.aim_alignment and wanted and not ui_blocked and ui_ready
   and not D.panel_open and not D.terminal_active and(not D.vehicle_scope_blocked or mech)
   and not scope_hint and not scope_exit_wait and not scope_passive
   and(mech or(D.aim_settings.toggle and aim_hint or(not D.aim_settings.toggle and aim_previous)))
  if not ordinary then
   local safe_pause=D.auto_range and D.aim_alignment and wanted and ui_ready and not ui_blocked
    and not D.panel_open and not D.terminal_active and not D.vehicle_scope_blocked and not mech
    and not scope_hint and not scope_exit_wait and not scope_passive
   if safe_pause then
    local prior=M.session
    if prior and not prior.mech and prior.p==p and prior.world==world and prior.locked_unit and not prior.lost_since then
     M.resume={p=p,world=world,unit=prior.locked_unit,direct=prior.locked_direct,until_time=D.time+.4}
    end
    if M.resume and(D.time>M.resume.until_time or M.resume.p~=p or M.resume.world~=world)then M.resume=nil end
   else M.resume=nil end
   M.session=nil;M.status=D.auto_range and(M.last_status or 'READY')or 'OFF';return base
  end
  local q=M.session
  if not q or q.p~=p or q.world~=world or q.base~=base or q.mech~=mech then
   q={p=p,world=world,base=base,mech=mech,start=D.time,next=0,inverse=1/base,last=D.time};M.session=q;M.status='SAMPLING'
  end
  local survey=not mech
  if mech then local ok,value=pcall(M.moving);survey=ok and value end
  if survey then background(q)end
  if M.resume then
   local r=M.resume;M.resume=nil
   if not mech and r.p==p and r.world==world and D.time<=r.until_time then
    q.resume_unit=r.unit;q.resume_direct=r.direct;q.resume_until=r.until_time
   end
  end
  q.lever=nil;q.along=nil
  local view=p.range_display
  if view and view.world==world and D.time-view.time>=0 and D.time-view.time<=.1
   and finite(view.x)and finite(view.y)and finite(view.z)then
   local dx,dy,dz=view.x-wx,view.y-wy,view.z-wz
   q.along=dx*wb[4]+dy*wb[5]+dz*wb[6]
   q.lever=math.sqrt(math.max(0,dx*dx+dy*dy+dz*dz-q.along*q.along))
  end
  -- A deliberate authored-view turn can shorten the aiming cooldown.
  -- Use the unmodified aiming direction so our own alignment cannot retrigger it.
  local turned_early=q.done and q.confirmed_at and D.time-q.confirmed_at>=.15
   and q.look_x and wb[4]*q.look_x+wb[5]*q.look_y+wb[6]*q.look_z<priority_turn_cos
  if q.done and D.time>=(q.retry_at or 0)and(D.time>=(q.refresh_at or 0)or turned_early)then
   -- Ordinary infantry context above already requires active hold/toggle aim.
   -- Mechs continue to refresh only while physical WASD is held.
   local refresh=not mech
   if mech then local ok,moving=pcall(M.moving);refresh=ok and moving end
   if refresh then
    -- Retain target and eased distance until another stable estimate exists.
    q.done=false;q.unit=nil;q.distance=nil;q.since=nil;q.samples=0;q.priority_view=nil;q.priority_until=nil
    q.start=D.time;q.next=D.time;q.refresh_at=D.time+.40
   end
  end
  -- Between full selections, follow only the confirmed record. Do not extend
  -- the full-selection deadline: new foreground targets must still get priority.
  if q.done and q.locked_record and D.time>=(q.retry_at or 0)and D.time>=(q.track_at or 0)then
   q.track_at=D.time+.10
   local moving=not mech
   if mech then local ok,value=pcall(M.moving);moving=ok and value end
   local view=p.range_display
   local fresh=view and view.world==world and D.time-view.time>=0 and D.time-view.time<=.1
   if moving and fresh then
    local previous=q.priority_view;q.priority_view=view
    local ok,hit=pcall(probe_pick,wx,wy,wz,wb,q.locked_record)
    q.priority_view=previous
    if not ok then probe_failed(q)
    elseif hit and hit.unit==q.locked_unit and hit.direct==q.locked_direct then
     local target=math.max(q.mech and 20 or 5,hit.distance)
     -- Abrupt jumps require a full confirmation, never a one-read snap.
     if q.target and math.abs(target-q.target)<=math.max(6,q.target*.15)then
      q.lost_since=nil
      if meaningful(q,target,true)then
       q.target=target;q.smooth_refresh=true;q.direct_response=hit.direct;q.fast_response=false
       M.note((q.mech and 'MECH 'or '')..string.format('HELD %d M',q.target+.5))
      end
     else q.refresh_at=D.time end
    else q.lost_since=q.lost_since or D.time;q.refresh_at=D.time end
   end
  end
  if not q.done and D.time>=q.next and D.time>=(q.retry_at or 0)then
   q.next=D.time+(D.time-q.start<2 and .05 or .15)
   do
    -- Keep small movements stable; restart confirmation after a deliberate turn.
    -- Failed acquisition still renews its ray after half a second.
    local latest=p.range_display
    local fresh=latest and latest.world==world and D.time-latest.time>=0 and D.time-latest.time<=.1
    local previous=q.priority_view
    local turned=fresh and previous and
     latest.fx*previous.fx+latest.fy*previous.fy+latest.fz*previous.fz<priority_turn_cos
    if not q.priority_until or D.time>=q.priority_until or turned then
     q.priority_view=nil;q.priority_until=D.time+.5
     q.unit=nil;q.distance=nil;q.samples=0;q.since=nil
     local v=p.range_display
     if v and v.world==world and D.time-v.time>=0 and D.time-v.time<=.1 then
      q.priority_view={x=v.x,y=v.y,z=v.z,fx=v.fx,fy=v.fy,fz=v.fz}
     end
    end
    local ok,hit=pcall(pick,wx,wy,wz,wb)
    if not ok then probe_failed(q)
    elseif hit then
     if hit.unit==q.locked_unit then q.lost_since=nil else q.lost_since=q.lost_since or D.time end
     if q.unit~=hit.unit or q.sample_direct~=hit.direct or not q.distance or math.abs(hit.distance-q.distance)>math.max(1,q.distance*.05)then
      q.unit=hit.unit;q.sample_direct=hit.direct;q.distance=hit.distance;q.since=D.time;q.samples=1
     else q.samples=q.samples+1 end
     local switching=q.locked_unit and q.locked_unit~=hit.unit
     local large_direct=hit.direct and q.target and math.abs(hit.distance-q.target)>=math.max(10,q.target*.25)
     local resumed=hit.unit==q.resume_unit and hit.direct==q.resume_direct and D.time<=(q.resume_until or 0)
     local stable_time=(large_direct or resumed)and .05 or(switching and not hit.direct and .25 or .10)
     if q.samples>=((large_direct or resumed)and 2 or 3)and D.time-q.since>=stable_time then
      q.locked_unit=hit.unit;q.locked_record=hit.record;q.locked_direct=hit.direct;q.track_at=D.time+.10;q.lost_since=nil;q.fallback=false
      local next_target=math.max(q.mech and 20 or 5,q.distance)
      -- Ignore small repeat-estimate changes, measured against the held value
      -- so gradual approach eventually crosses the threshold and updates.
      if meaningful(q,next_target,not switching)then
       q.smooth_refresh=q.target~=nil;q.target=next_target;q.direct_response=hit.direct;q.fast_response=large_direct==true
      end
      q.confirmed_at=D.time;q.look_x=wb[4];q.look_y=wb[5];q.look_z=wb[6]
      q.done=true;q.refresh_at=D.time+.40;M.note((q.mech and 'MECH 'or '')..string.format('HELD %d M',q.target+.5))
     end
    else q.lost_since=q.lost_since or D.time;q.unit=nil;q.samples=0;q.since=nil;M.note(M.status);if M.status=='UNAVAILABLE'then q.done=true end end
   end
  end
  if q.target and q.lost_since and D.time-q.lost_since>=1.25 then
   q.target=nil;q.locked_unit=nil;q.locked_record=nil;q.fallback=true;q.smooth_refresh=true;q.fast_response=false
   M.note('FALLBACK 30 M')
  end
  local dt=math.max(0,math.min(.05,D.time-q.last));q.last=D.time
  local tau=q.fallback and .60 or(q.fast_response and .10 or(q.smooth_refresh and not q.direct_response and .25 or .15))
  local angle=correction_angle(q,1/q.inverse,q.target or base)
  if angle and not q.fallback then tau=tau+math.min(.10,math.max(0,angle-math.rad(.5))*.04/math.rad(1))end
  q.inverse=q.inverse+((1/(q.target or base))-q.inverse)*(1-math.exp(-dt/tau))
  return math.max(q.mech and 20 or 5,1/q.inverse)
 end
 -- Keep automatic close-range convergence below the existing8degree guard.
 -- Raising the effective distance limits rotation continuously; it does not
 -- alternate between a large correction and no correction at the threshold.
 function M.close_distance(distance,wx,wy,wz,ex,ey,ez,wb)
  local q=M.session
  if not D.auto_range or not q or q.mech or not q.target or q.target>=20 then return distance end
  local dx,dy,dz=ex-wx,ey-wy,ez-wz
  local along=dx*wb[4]+dy*wb[5]+dz*wb[6]
  local lateral=math.sqrt(math.max(0,dx*dx+dy*dy+dz*dz-along*along))
  local minimum=along+math.max(1,lateral/math.tan(math.rad(7.5)))
  local result=math.max(distance,minimum)
  local limited=result>distance+.001
  if q.limited~=limited then
   q.limited=limited
   M.note((q.mech and 'MECH 'or '')..(limited and 'CLOSE LIMIT'or string.format('HELD %d M',q.target+.5)))
  end
  return result
 end
 function M.clear()
  M.session=nil;M.resume=nil;M.was_mech=false;M.scope_down=false
 end
 return M
end)()

local alignment_api=nil
local function alignment_components(q)
 local x,y,z,w=S.Quaternion.to_elements(q)
 if not finite(x)or not finite(y)or not finite(z)or not finite(w)then error('invalid rotation')end
 return{x,y,z,w}
end
local function alignment_equal(a,b)
 local plus,minus=0,0
 for i=1,4 do plus=plus+(a[i]-b[i])^2;minus=minus+(a[i]+b[i])^2 end
 return math.min(plus,minus)<1e-10
end
local function alignment_warn(p,s)
 if not p.alignment_warning then p.alignment_warning=true;log('ALIGNMENT '..s..'; original camera path retained where possible')end
end
local function alignment_restore(p,c)
 local frame=p and p.rotation_frame
 if not frame or not c then return false end
 local changed=false
 local ok,err=pcall(function()
  local current=alignment_components(S.Camera.local_rotation(c))
  if alignment_equal(current,frame.written)then
   S.Camera.set_local_rotation(c,p.record.unit,S.Quaternion.from_elements(frame.base[1],frame.base[2],frame.base[3],frame.base[4]));changed=true
  end
  -- A newer native local rotation belongs to the game; preserve it.
  p.rotation_frame=nil
 end)
 if not ok then p.alignment_failed=true;alignment_warn(p,'rotation restoration read/write failed: '..tostring(err))end
 return changed
end
local function alignment_apply(p,c,wx,wy,wz,ex,ey,ez,wb,lb)
 if not D.aim_alignment or p.alignment_failed or p.rotation_frame then return end
 if alignment_api==nil then
  alignment_api=type(S.Camera.set_local_rotation)=='function'and type(S.Quaternion.look)=='function'and type(S.Quaternion.to_elements)=='function'and type(S.Quaternion.from_elements)=='function'
 end
 if not alignment_api then alignment_warn(p,'required camera rotation bindings unavailable');return end
 local distance=D.held_range.distance(p,wx,wy,wz,wb)
 local q=D.held_range.session
 local auto_close=D.auto_range and q and not q.mech
 if finite(distance)then distance=math.max(auto_close and 5 or 20,distance)end
 if not finite(distance)or distance<(auto_close and 5 or 10)or distance>200 then return end
 -- Retain the full authored aiming origin and the established eye placement.
 -- Keep a confirmed mech's correction continuous as the requested range
 -- crosses the angular limit. Saturate at 7.5 degrees; never widen the guard.
 if type(D.range_vehicle_context)=='function'then
  local ok,kind=pcall(D.range_vehicle_context)
  if ok and kind=='mech'then
   local ox,oy,oz=ex-wx,ey-wy,ez-wz
   local along=ox*wb[4]+oy*wb[5]+oz*wb[6]
   local lateral=math.sqrt(math.max(0,ox*ox+oy*oy+oz*oz-along*along))
   local minimum=along+math.max(1,lateral/math.tan(math.rad(7.5)))
   if finite(minimum)then distance=math.max(distance,minimum)end
  end
 end
 distance=D.held_range.close_distance(distance,wx,wy,wz,ex,ey,ez,wb)
 -- Nominal target lies distance metres from the authored camera along its
 -- optical axis. This is an assumption, not a measured hit/weapon target.
 local dx,dy,dz=wx+wb[4]*distance-ex,wy+wb[5]*distance-ey,wz+wb[6]*distance-ez
 local length=math.sqrt(dx*dx+dy*dy+dz*dz)
 if length<1 then return end
 dx,dy,dz=dx/length,dy/length,dz/length
 local dot=math.max(-1,math.min(1,dx*wb[4]+dy*wb[5]+dz*wb[6]))
 if dot<math.cos(math.rad(8))then alignment_warn(p,'correction exceeds8degrees; choose a longer alignment distance');return end
 -- Convert world direction to camera-parent space with the same basis
 -- relation used by the existing position code: Rlocal * inverse(Rworld).
 local r=dx*wb[1]+dy*wb[2]+dz*wb[3]
 local f=dx*wb[4]+dy*wb[5]+dz*wb[6]
 local u=dx*wb[7]+dy*wb[8]+dz*wb[9]
 local lx,ly,lz=lb[1]*r+lb[4]*f+lb[7]*u,lb[2]*r+lb[5]*f+lb[8]*u,lb[3]*r+lb[6]*f+lb[9]*u
 local ok,err=pcall(function()
  local base=alignment_components(S.Camera.local_rotation(c))
  local target=S.Quaternion.look(S.Vector3(lx,ly,lz),S.Vector3(lb[7],lb[8],lb[9]))
  local written=alignment_components(target)
  p.rotation_frame={base=base,written=written}
  S.Camera.set_local_rotation(c,p.record.unit,target)

 end)
 if not ok then p.alignment_failed=true;alignment_warn(p,'optional correction failed: '..tostring(err));alignment_restore(p,c)end
end

-- Recover authored geometry numerically while the internal local-pose
-- restoration is pending. The final head write performs the scene refresh.
local function authored_geometry(p,c)
 local x,y,z=xyz(S.Camera.local_position(c));local wx,wy,wz=xyz(S.Camera.world_position(c))
 if not x or not wx then return end
 local wb=basis(S.Camera.world_rotation(c));local lb=basis(S.Camera.local_rotation(c))
 local function parent_vector(vx,vy,vz)
  local r=lb[1]*vx+lb[2]*vy+lb[3]*vz
  local f=lb[4]*vx+lb[5]*vy+lb[6]*vz
  local u=lb[7]*vx+lb[8]*vy+lb[9]*vz
  return wb[1]*r+wb[4]*f+wb[7]*u,wb[2]*r+wb[5]*f+wb[8]*u,wb[3]*r+wb[6]*f+wb[9]*u
 end
 local tx,ty,tz=x,y,z
 if p.frame and same(x,y,z,p.frame)then tx,ty,tz=p.frame.x,p.frame.y,p.frame.z end
 local dx,dy,dz=parent_vector(tx-x,ty-y,tz-z)
 local target=wb
 if p.rotation_frame and alignment_equal(alignment_components(S.Camera.local_rotation(c)),p.rotation_frame.written)then
  local q=p.rotation_frame.base
  local base=basis(S.Quaternion.from_elements(q[1],q[2],q[3],q[4]))
  target={}
  for i=1,7,3 do target[i],target[i+1],target[i+2]=parent_vector(base[i],base[i+1],base[i+2])end
 end
 return{world=world,camera=c,record=p.record,x=wx+dx,y=wy+dy,z=wz+dz,lx=tx,ly=ty,lz=tz,wb=target}
end
local gear_specs={
{kind="attachment",hash="0aae32c4479eaa26",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12g_half_choke",meshes={{hash="0070e200",name="g_muzzle_12g_half_choke_LOD2"},{hash="c4f93b74",name="g_muzzle_12g_half_choke_LOD1"},{hash="9110393a",name="g_muzzle_12g_half_choke"}}},
{kind="attachment",hash="0c7314742b88806c",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_plasma_choke",meshes={{hash="2bcde8e1",name="g_muzzle_plasma_choke_LOD2"},{hash="f290e8f3",name="g_muzzle_plasma_choke_LOD1"},{hash="ed3a0334",name="g_muzzle_plasma_choke"}}},
{kind="attachment",hash="129e5fb1b13c2018",path="content/fac_helldivers/equipment/attachment/optics/optics_lowpower_scope",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="177863efec0c9807",path="content/fac_helldivers/equipment/attachment/underbarrel/advanced_verticalgrip",meshes={{hash="4c8d778f",name="g_advanced_vertical_grip_LOD3"},{hash="1bb25020",name="g_advanced_vertical_grip_LOD2"},{hash="cb614033",name="g_advanced_vertical_grip_LOD1"},{hash="ccaade0c",name="g_advanced_vertical_grip"}}},
{kind="attachment",hash="2457b559aa341cc1",path="content/fac_helldivers/equipment/attachment/optics/optics_support",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="26ec4f9513fc6525",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12mm_muzzlebreak",meshes={{hash="321d518f",name="g_muzzlebreak_LOD2"},{hash="f866cfac",name="g_muzzlebreak_LOD1"},{hash="33c5f323",name="g_muzzlebreak"}}},
{kind="attachment",hash="28aee9c6a2282aa3",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_5mm_compensator",meshes={{hash="daa69c64",name="g_compensator_LOD2"},{hash="4255039e",name="g_compensator_LOD1"},{hash="e25108cb",name="g_compensator"}}},
{kind="attachment",hash="2ed76d29ce509a74",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_5mm_flashhider",meshes={{hash="cf3fde1c",name="g_flashhider_LOD2"},{hash="61dd88e9",name="g_flashhider_LOD1"},{hash="018c3a02",name="g_flashhider"}}},
{kind="attachment",hash="309f7e645a8d2b56",path="content/fac_helldivers/equipment/attachment/underbarrel/standard_laser_flashlight_pistol",meshes={{hash="e1d6e103",name="g_standard_laser_flashlight_pistol_LOD2"},{hash="9518a20b",name="g_standard_laser_flashlight_pistol_LOD1"},{hash="abecc5ad",name="g_standard_laser_flashlight_pistol"}}},
{kind="attachment",hash="316a396d1939a997",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12mm_flashhider",meshes={{hash="cf3fde1c",name="g_flashhider_LOD2"},{hash="61dd88e9",name="g_flashhider_LOD1"},{hash="018c3a02",name="g_flashhider"}}},
{kind="attachment",hash="3692944f9a88fdef",path="content/fac_helldivers/equipment/attachment/optics/optics_highpower_scope_02",meshes={{hash="4517e2b9",name="g_lens"},{hash="4082068d",name="g_high_power_scope_LOD1"},{hash="087aaef4",name="g_high_power_scope"}}},
{kind="attachment",hash="3a8ad42985c52dc7",path="content/fac_helldivers/equipment/attachment/optics/optics_marksman_rifle_shark",meshes={{hash="2cb68c0d",name="g_optics_marksman_rifle_shark_LOD2"},{hash="08fadec2",name="g_optics_marksman_rifle_shark_LOD1"},{hash="785657fc",name="g_optics_marksman_rifle_shark"}}},
{kind="attachment",hash="3ae8ba6377efe3ae",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_10g_full_choke",meshes={{hash="a7e576cb",name="g_muzzle_10g_full_choke_LOD2"},{hash="dbb8a6ff",name="g_muzzle_10g_full_choke_LOD1"},{hash="77386933",name="g_muzzle_10g_full_choke"}}},
{kind="attachment",hash="3d58ea61b2b485cc",path="content/fac_helldivers/equipment/attachment/optics/optics_reddot",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="44a2a59ca08ac865",path="content/fac_helldivers/equipment/attachment/optics/optics_midpower_scope",meshes={{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"},{hash="4517e2b9",name="g_lens"}}},
{kind="attachment",hash="45be635fb904f4dc",path="content/fac_helldivers/equipment/attachment/optics/optics_reddot_04",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="4851d75853622a47",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_revolver_medium",meshes={{hash="371ece8b",name="g_muzzle_LOD2"},{hash="0b7fe996",name="g_muzzle_LOD1"},{hash="81d95b52",name="g_muzzle"}}},
{kind="attachment",hash="5c1e075cba68340b",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_5mm_muzzlebreak",meshes={{hash="321d518f",name="g_muzzlebreak_LOD2"},{hash="f866cfac",name="g_muzzlebreak_LOD1"},{hash="33c5f323",name="g_muzzlebreak"}}},
{kind="attachment",hash="642f2be0417d0beb",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_drake",meshes={{hash="c4ae2719",name="g_muzzle_drake_LOD2"},{hash="595c055a",name="g_muzzle_drake_LOD1"},{hash="d920d0f2",name="g_muzzle_drake"}}},
{kind="attachment",hash="66781fc94b2db0e0",path="content/fac_helldivers/equipment/attachment/optics/optics_lowpower_scope_legacy",meshes={{hash="4517e2b9",name="g_lens"}}},
{kind="attachment",hash="6b88fea13ec2d78e",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12mm_naked",meshes={{hash="d66f4617",name="g_muzzle_naked_LOD2"},{hash="44d61e86",name="g_muzzle_naked_LOD1"},{hash="19a69212",name="g_muzzle_naked"}}},
{kind="attachment",hash="6d54652ee217d712",path="content/fac_helldivers/equipment/attachment/optics/optics_highpower_scope",meshes={{hash="c036e7f9",name="g_optics_highpower_scope_LOD1"},{hash="75ea89f8",name="g_optics_highpower_scope"}}},
{kind="attachment",hash="7301b3dc5b1bffb8",path="content/fac_helldivers/equipment/attachment/optics/sniper_rifle_helghast_scope",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="7441b048b94491fc",path="content/fac_helldivers/equipment/attachment/underbarrel/standard_laser_pistol",meshes={{hash="2f9d8024",name="g_standard_laser_pistol_LOD2"},{hash="96714448",name="g_standard_laser_pistol_LOD1"},{hash="9a532b60",name="g_standard_laser_pistol"}}},
{kind="attachment",hash="74b9289347cc3503",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_10g_standard",meshes={{hash="3cef0e8f",name="g_muzzle_10g_standard_LOD2"},{hash="3f061194",name="g_muzzle_10g_standard_LOD1"},{hash="a902d71a",name="g_muzzle_10g_standard"}}},
{kind="attachment",hash="756e3fdaca41cfca",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_5mm_naked",meshes={{hash="0898cc20",name="g_muzzle_5mm_naked_LOD2"},{hash="b522f8a2",name="g_muzzle_5mm_naked_LOD1"},{hash="c077e6a6",name="g_muzzle_5mm_naked"}}},
{kind="attachment",hash="75713afac474d9c4",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12g_full_choke",meshes={{hash="5ae6f019",name="g_muzzle_12g_full_choke_LOD2"},{hash="405d0ccc",name="g_muzzle_12g_full_choke_LOD1"},{hash="f2a8a6ba",name="g_muzzle_12g_full_choke"}}},
{kind="attachment",hash="7b153e02ad22d12c",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_8mm_naked",meshes={{hash="d66f4617",name="g_muzzle_naked_LOD2"},{hash="44d61e86",name="g_muzzle_naked_LOD1"},{hash="19a69212",name="g_muzzle_naked"}}},
{kind="attachment",hash="7dc6dda584cc5223",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_laser_rifle_charge_standard",meshes={{hash="cab825c4",name="g_muzzle_laser_rifle_charge_standard_LOD2"},{hash="dc33eabd",name="g_muzzle_laser_rifle_charge_standard_LOD1"},{hash="d9fa0896",name="g_muzzle_laser_rifle_charge_standard"}}},
{kind="attachment",hash="8cd335a5f711bb59",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12g_duckbill",meshes={{hash="37f99f55",name="g_muzzle_12g_duckbill_LOD2"},{hash="65cccaf5",name="g_muzzle_12g_duckbill_LOD1"},{hash="d544302a",name="g_muzzle_12g_duckbill"}}},
{kind="attachment",hash="9549ff64ba3fd5a1",path="content/fac_helldivers/equipment/attachment/underbarrel/flashlight_verticalgrip",meshes={{hash="3283de60",name="g_flashlight_verticalgrip_LOD2"},{hash="b072f953",name="g_flashlight_verticalgrip_LOD1"},{hash="f46d5b81",name="g_flashlight_verticalgrip"}}},
{kind="attachment",hash="9dbc8aa8702ac9e1",path="content/fac_helldivers/equipment/attachment/optics/optics_reddot_02",meshes={{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="a0b52d203e689d18",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_8mm_compensator",meshes={{hash="daa69c64",name="g_compensator_LOD2"},{hash="4255039e",name="g_compensator_LOD1"},{hash="e25108cb",name="g_compensator"}}},
{kind="attachment",hash="a9a19cffe985c468",path="content/fac_helldivers/equipment/attachment/underbarrel/standard_bayonet",meshes={{hash="39368212",name="g_knife_LOD3"},{hash="785dee5e",name="g_knife_LOD2"},{hash="5b2aebd2",name="g_knife_LOD1"},{hash="cba90f1a",name="g_knife"}}},
{kind="attachment",hash="b571e0428ca83b9e",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_10g_half_choke",meshes={{hash="ed58bcd8",name="g_muzzle_10g_half_choke_LOD2"},{hash="8e7b2aff",name="g_muzzle_10g_half_choke_LOD1"},{hash="804b5f78",name="g_muzzle_10g_half_choke"}}},
{kind="attachment",hash="bc9182001d0312bd",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_plasma_standard",meshes={{hash="186addaf",name="g_muzzle_plasma_standard_LOD2"},{hash="b4c3b7aa",name="g_muzzle_plasma_standard_LOD1"},{hash="ad680ff8",name="g_muzzle_plasma_standard"}}},
{kind="attachment",hash="c70345c3342ca205",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_10g_duckbill",meshes={{hash="72eaa75d",name="g_muzzle_10g_duckbill_LOD2"},{hash="3a1ea658",name="g_muzzle_10g_duckbill_LOD1"},{hash="6e70cd0f",name="g_muzzle_10g_duckbill"}}},
{kind="attachment",hash="d8cf7fe059b4bf1e",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12g_standard",meshes={{hash="0f671542",name="g_muzzle_12g_standard_LOD2"},{hash="f89a577d",name="g_muzzle_12g_standard_LOD1"},{hash="9cafb8cf",name="g_muzzle_12g_standard"}}},
{kind="attachment",hash="e6b6467135035059",path="content/fac_helldivers/equipment/attachment/underbarrel/standard_flashlight_pistol",meshes={{hash="013af9f0",name="g_standard_flashlight_pistol_LOD2"},{hash="650df489",name="g_standard_flashlight_pistol_LOD1"},{hash="da0d56df",name="g_standard_flashlight_pistol"}}},
{kind="attachment",hash="ec824b9d8b7f7b58",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_12mm_compensator",meshes={{hash="daa69c64",name="g_compensator_LOD2"},{hash="4255039e",name="g_compensator_LOD1"},{hash="e25108cb",name="g_compensator"}}},
{kind="attachment",hash="f40dea68b213b005",path="content/fac_helldivers/equipment/attachment/underbarrel/trenchgun_default_bayonet",meshes={{hash="e2f51d72",name="g_trenchgun_bayonet_LOD2"},{hash="7ca98933",name="g_trenchgun_bayonet_LOD1"},{hash="e64a5009",name="g_trenchgun_bayonet"}}},
{kind="attachment",hash="f5e1e4bd4ecdc192",path="content/fac_helldivers/equipment/attachment/optics/optics_railgun",meshes={{hash="fba13298",name="g_charge"},{hash="4517e2b9",name="g_lens"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="3be75c1e",name="g_scope"}}},
{kind="attachment",hash="f9c6092b665018b8",path="content/fac_helldivers/equipment/attachment/muzzle/muzzle_8mm_flashhider",meshes={{hash="cf3fde1c",name="g_flashhider_LOD2"},{hash="61dd88e9",name="g_flashhider_LOD1"},{hash="018c3a02",name="g_flashhider"}}},
{kind="attachment",hash="f9df21c8e52cac95",path="content/fac_helldivers/equipment/attachment/underbarrel/standard_verticalgrip",meshes={{hash="ab80168f",name="g_standard_verticalgrip_LOD2"},{hash="8eb86e55",name="g_standard_verticalgrip_LOD1"},{hash="3b086ad5",name="g_standard_verticalgrip"}}},
{kind="attachment",hash="f9f37dcce764fad6",path="content/fac_helldivers/equipment/attachment/optics/optics_ironsight",meshes={{hash="63b27f20",name="g_optics_ironsight_LOD2"},{hash="0bec9a2d",name="g_optics_ironsight_LOD1"},{hash="a57b1479",name="g_optics_ironsight"}}},
{kind="attachment",hash="fa6f926a77b78b55",path="content/fac_helldivers/equipment/attachment/optics/optics_reddot_03",meshes={{hash="7a6b52f8",name="g_scope_LOD1"},{hash="4517e2b9",name="g_lens"},{hash="3be75c1e",name="g_scope"}}},
{kind="rifle",category="melee",hash="4198db818d9f1522",path="content/fac_helldivers/equipment/melee_weapons/ceremonial_saber/ceremonial_saber_scabbard",meshes={{hash="91cb2bc5",name="g_scabbard_LOD4"},{hash="426b2fc2",name="g_scabbard_LOD3"},{hash="67296888",name="g_scabbard_LOD2"},{hash="5ec47532",name="g_scabbard_LOD1"},{hash="71e7bd79",name="g_scabbard"}}},
{kind="rifle",category="melee",hash="5f3ec9bda2bd8553",path="content/fac_helldivers/equipment/melee_weapons/sledge_hammer/sledge_hammer",meshes={{hash="0264c810",name="g_sledge_hammer_LOD4"},{hash="acafa225",name="g_sledge_hammer_LOD3"},{hash="a23e75c9",name="g_sledge_hammer_LOD2"},{hash="017db586",name="g_sledge_hammer_LOD1"},{hash="882fc5ef",name="g_sledge_hammer"}}},
{kind="rifle",category="melee",hash="75816077c139c850",path="content/fac_helldivers/equipment/melee_weapons/hand_axe/hand_axe",meshes={{hash="f83c1c21",name="g_hand_axe_LOD4"},{hash="2570dfb8",name="g_hand_axe_LOD3"},{hash="d0803a4d",name="g_hand_axe_LOD2"},{hash="1c752eee",name="g_hand_axe_LOD1"},{hash="d242a77c",name="g_hand_axe"}}},
{kind="rifle",category="melee",hash="792d5d2a340fd6e6",path="content/fac_helldivers/equipment/melee_weapons/machete/machete",meshes={{hash="a31a9d31",name="g_machete_LOD4"},{hash="6bf45266",name="g_machete_LOD3"},{hash="d8b079f9",name="g_machete_LOD2"},{hash="f8709cbc",name="g_machete_LOD1"},{hash="cd222f0e",name="g_machete"}}},
{kind="rifle",category="melee",hash="aa020c60af358a32",path="content/fac_helldivers/equipment/melee_weapons/machete/machete_sheath",meshes={{hash="0a927c2d",name="g_machete_sheath_LOD4"},{hash="9ae9c90a",name="g_machete_sheath_LOD3"},{hash="da4ae95b",name="g_machete_sheath_LOD2"},{hash="ddc64a7c",name="g_machete_sheath_LOD1"},{hash="1d7f6805",name="g_machete_sheath"}}},
{kind="rifle",category="melee",hash="b0f1b354ba1d38d8",path="content/fac_helldivers/equipment/melee_weapons/flag/melee_flag",meshes={{hash="8f063082",name="g_flag"},{hash="c3ff9c98",name="g_pole_LOD3"},{hash="8572c32a",name="g_pole_LOD2"},{hash="769e8d9a",name="g_pole_LOD1"},{hash="36e2a177",name="g_pole"}}},
{kind="rifle",category="melee",hash="bf4cfd2aeabfb5a4",path="content/fac_helldivers/equipment/melee_weapons/chainsaw_greatsword/chainsaw_greatsword",meshes={{hash="8ff1e4b9",name="g_sword_LOD4"},{hash="6da305b1",name="g_sword_LOD3"},{hash="25bae215",name="g_sword_LOD2"},{hash="8894cfcb",name="g_sword_LOD1"},{hash="06b404fe",name="g_sword"}}},
{kind="rifle",category="melee",hash="c5793b23852109f0",path="content/fac_helldivers/equipment/melee_weapons/electric_baton/electric_baton",meshes={{hash="37db6dce",name="g_electric_baton_LOD4"},{hash="a7c79875",name="g_electric_baton_LOD3"},{hash="ff3b41d9",name="g_electric_baton_LOD2"},{hash="2000b4dd",name="g_electric_baton_LOD1"},{hash="ca03a4b2",name="g_electric_baton"}}},
{kind="rifle",category="melee",hash="e3b6aedd07fcb464",path="content/fac_helldivers/equipment/melee_weapons/stun_spear/stun_spear",meshes={{hash="5b578c77",name="g_stun_spear_LOD4"},{hash="82028933",name="g_stun_spear_LOD3"},{hash="4b7b9d08",name="g_stun_spear_LOD2"},{hash="f61a8b61",name="g_stun_spear_LOD1"},{hash="f5fd931e",name="g_stun_spear"}}},
{kind="rifle",category="melee",hash="e85e623f93f96fb3",path="content/fac_helldivers/equipment/melee_weapons/survival_shovel/survival_shovel",meshes={{hash="182e5036",name="g_shovel_LOD4"},{hash="53177095",name="g_shovel_LOD3"},{hash="2f100e5c",name="g_shovel_LOD2"},{hash="9a4fe432",name="g_shovel_LOD1"},{hash="63a8deb0",name="g_shovel"}}},
{kind="rifle",category="melee",hash="fcd8a6e67eac635a",path="content/fac_helldivers/equipment/melee_weapons/ceremonial_saber/ceremonial_saber",meshes={{hash="339b8804",name="g_ceremonial_saber_LOD4"},{hash="44be8eeb",name="g_ceremonial_saber_LOD3"},{hash="cc5489e1",name="g_ceremonial_saber_LOD2"},{hash="11d6eeef",name="g_ceremonial_saber_LOD1"},{hash="d49c5664",name="g_ceremonial_saber"}}},
{kind="backpack",hash="9ea89ceea6f8e766",path="content/objectives/obj_bugs/retrieve_larva/bug_larva_container_backpack",meshes={{hash="a54225d3",name="g_larva_LOD4"},{hash="a5f33c6b",name="g_larva_LOD3"},{hash="d90674e7",name="g_larva_LOD2"},{hash="c9c3bd34",name="g_larva_LOD1"},{hash="7858e001",name="g_backpack_LOD5"},{hash="8e683fdc",name="g_backpack_LOD4"},{hash="fc70b1a8",name="g_backpack_LOD3"},{hash="d822f75d",name="g_backpack_LOD2"},{hash="f704b185",name="g_backpack_LOD1"},{hash="7a8c7bb1",name="g_larva"},{hash="1aed4069",name="g_backpack"}}},
{kind="rifle",category="primary",hash="006e44327bb953fe",path="content/fac_helldivers/equipment/primary_weapons/pump_grenade_launcher/pump_grenade_launcher",meshes={{hash="653790ef",name="g_pump_grenade_launcher_LOD4"},{hash="1d26e2e7",name="g_pump_grenade_launcher_LOD3"},{hash="98c0a081",name="g_pump_grenade_launcher_LOD2"},{hash="fddf1919",name="g_pump_grenade_launcher_LOD1"},{hash="cd4e2120",name="g_pump_grenade_launcher"}},magazine_nodes={},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="027dec442cc26a90",path="content/fac_helldivers/equipment/sidearm_weapons/machine_pistol_bull/machine_pistol_bull",meshes={{hash="1604e212"},{hash="c8233ab1"},{hash="18dcc0ed"},{hash="76d280e3"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="03e67a19b07c6523",path="content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance/marksman_rifle_vigilance",meshes={{hash="3ecdc95a",name="g_rifle_LOD4"},{hash="23793ff5",name="g_rifle_LOD3"},{hash="525177d7",name="g_rifle_LOD2"},{hash="de374642",name="g_rifle_LOD1"},{hash="4bd67a74",name="g_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="05d8d8c073b9d502",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun_plasma/pump_shotgun_plasma",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="05e4e5c2db6e44a2",path="content/fac_helldivers/equipment/sidearm_weapons/standard_pistol/standard_pistol",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="076dd5d4f4360204",path="content/fac_helldivers/equipment/primary_weapons/arc_shotgun/arc_shotgun",meshes={{hash="2b8b7864",name="g_arc_shotgun_LOD4"},{hash="5bcbf200",name="g_arc_shotgun_LOD3"},{hash="87b462cd",name="g_arc_shotgun_LOD2"},{hash="801bf616",name="g_arc_shotgun_LOD1"},{hash="ef9c303a",name="g_arc_shotgun"}},magazine_nodes={},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",category="secondary",hash="0b882808c6f498e8",path="content/fac_helldivers/equipment/sidearm_weapons/caustic_dart_gun/caustic_dart_gun",meshes={{hash="b6ebac0e",name="g_caustic_dart_gun_LOD4"},{hash="db2a95c4",name="g_caustic_dart_gun_LOD3"},{hash="ee5ed7ad",name="g_caustic_dart_gun_LOD2"},{hash="e3632b3d",name="g_caustic_dart_gun_LOD1"},{hash="a65bb60f",name="g_caustic_dart_gun"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="0c197bbd8d2c725b",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_penetrator/assault_rifle_penetrator",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="0f83639ab8c86165",path="content/fac_helldivers/equipment/primary_weapons/battle_rifle_ceremonial/battle_rifle_ceremonial",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_bayonet","attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="11ec8e2296a3d662",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun_02/pump_shotgun_02",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="14d5d4506056c7a4",path="content/fac_helldivers/equipment/sidearm_weapons/smart_pistol_missile/smart_pistol_missile",meshes={{hash="e5b6fa26",name="g_smart_pistol_missile_LOD4"},{hash="acf9d3e1",name="g_smart_pistol_missile_LOD3"},{hash="9d7971d3",name="g_smart_pistol_missile_LOD2"},{hash="f87435a4",name="g_smart_pistol_missile_LOD1"},{hash="682a9a6c",name="g_smart_pistol_missile"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="attachment",hash="16051937941bb709",path="content/fac_helldivers/equipment/primary_weapons/smg_rhino/smg_rhino_default_muzzle",meshes={{hash="e5da0d42",name="g_rhino_default_muzzle_LOD2"},{hash="7312ff61",name="g_rhino_default_muzzle_LOD1"},{hash="fbecab86",name="g_rhino_default_muzzle"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="186ea95de7306b1a",path="content/fac_helldivers/equipment/primary_weapons/smg_solvent/smg_solvent",meshes={{hash="d82781e3",name="g_smg_solvent_LOD4"},{hash="a3b7ae21",name="g_smg_solvent_LOD3"},{hash="084c92f0",name="g_smg_solvent_LOD2"},{hash="4af84052",name="g_smg_solvent_LOD1"},{hash="22fa3569",name="g_smg_solvent"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="1a437158e1b8d2a1",path="content/fac_helldivers/equipment/sidearm_weapons/magnum_pistol/magnum_pistol",meshes={{hash="acc4dfac",name="g_pistol_LOD4"},{hash="dfb3d46a",name="g_pistol_LOD3"},{hash="3e0e5fb3",name="g_pistol_LOD2"},{hash="07fdb78e",name="g_pistol_LOD1"},{hash="f77f6ecf",name="g_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="attachment",hash="2383b0439f0bc465",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_rico/assault_rifle_rico_default_muzzle",meshes={{hash="c9c1870e"},{hash="bfbd8efc"},{hash="fd59deb1"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="27ee1ed8f6fb6356",path="content/fac_helldivers/equipment/primary_weapons/laser_rifle/laser_rifle",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="295beb26dc4f8ff1",path="content/fac_helldivers/equipment/primary_weapons/laser_rifle_long_hotshot/laser_rifle_long_hotshot",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",category="primary",hash="2b28e17ffed05f7c",path="content/fac_helldivers/equipment/primary_weapons/triple_barrel_breakshotgun/triple_barrel_breakshotgun",meshes={{hash="80676687",name="g_triple_barrel_breakshotgun_LOD4"},{hash="35ff25d1",name="g_triple_barrel_breakshotgun_LOD3"},{hash="772e0c4f",name="g_triple_barrel_breakshotgun_LOD2"},{hash="9406fb28",name="g_triple_barrel_breakshotgun_LOD1"},{hash="814e2eb6",name="g_triple_barrel_breakshotgun"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="30061f91af477f5e",path="content/fac_helldivers/equipment/primary_weapons/sniper_rifle_helghast/sniper_rifle_helghast",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="3575aabc5f1f9326",path="content/fac_helldivers/equipment/sidearm_weapons/automatic_pistol/automatic_pistol",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="3c86e871923f3970",path="content/fac_helldivers/equipment/primary_weapons/laser_shotgun/laser_shotgun",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_muzzle_left","attach_muzzle_right","attach_muzzle_top","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="3f92ba65ef65cca9",path="content/fac_helldivers/equipment/sidearm_weapons/flamer_pistol/flamer_pistol",meshes={{hash="51a79771",name="g_flamer_pistol_LOD4"},{hash="825b8794",name="g_flamer_pistol_LOD3"},{hash="d24c9325",name="g_flamer_pistol_LOD2"},{hash="b4f8eb3c",name="g_flamer_pistol_LOD1"},{hash="5dbc554b",name="g_flamer_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="secondary",hash="416d053372c4e433",path="content/fac_helldivers/equipment/sidearm_weapons/energy_revolver/energy_revolver",meshes={{hash="47398982",name="g_energy_revolver_LOD4"},{hash="8ab773e8",name="g_energy_revolver_LOD3"},{hash="0e5231e4",name="g_energy_revolver_LOD2"},{hash="9063723d",name="g_energy_revolver_LOD1"},{hash="8a97ca64",name="g_energy_revolver"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="41eac4a03987faa0",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun/pump_shotgun",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="41f2def484634b59",path="content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle_simo/sniper_rifle_simo",meshes={{hash="fb8715b2"},{hash="8e522bc2"},{hash="034f015e"},{hash="9cc55688"},{hash="9d82e056"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",category="primary",hash="46183b50961d1328",path="content/fac_helldivers/equipment/primary_weapons/assault_shotgun/assault_shotgun",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="4ba41b6f9f405cc2",path="content/fac_helldivers/equipment/primary_weapons/smg_helghast/smg_helghast",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="4d58c77087b774c5",path="content/fac_helldivers/equipment/sidearm_weapons/pistol_nacho/pistol_nacho",meshes={{hash="1c31293d",name="g_pistol_nacho_LOD4"},{hash="7f7fff3f",name="g_pistol_nacho_LOD3"},{hash="9c79fbbe",name="g_pistol_nacho_LOD2"},{hash="2df7cf90",name="g_pistol_nacho_LOD1"},{hash="4b1330f7",name="g_pistol_nacho"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="4dbd74f49c8ffc13",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_nacho/assault_rifle_nacho",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="4e4a613eb9bf5c24",path="content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon/personal_defense_weapon",meshes={{hash="9c1e86bd",name="g_pdw_LOD4"},{hash="5b36149a",name="g_pdw_LOD3"},{hash="680e2e36",name="g_pdw_LOD2"},{hash="27c7f221",name="g_pdw_LOD1"},{hash="ded61678",name="g_pdw"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="4fb0f8c02f55c82b",path="content/fac_helldivers/equipment/primary_weapons/flamethrower_ripley/flamethrower_ripley",meshes={{hash="1bb15982",name="g_flamer_LOD4"},{hash="d9d312cf",name="g_flamer_LOD3"},{hash="e130bd4f",name="g_flamer_LOD2"},{hash="8c72dfda",name="g_flamer_LOD1"},{hash="5dbccd27",name="g_flamer"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="secondary",hash="52e4334e6a128caf",path="content/fac_helldivers/equipment/sidearm_weapons/grenade_pistol/grenade_pistol",meshes={{hash="1a49ece1",name="g_grenade_pistol_LOD4"},{hash="661f72f3",name="g_grenade_pistol_LOD3"},{hash="379d898a",name="g_grenade_pistol_LOD2"},{hash="f7c3ed81",name="g_grenade_pistol_LOD1"},{hash="8335e4fd",name="g_grenade_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="53eebe75cd6e26df",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun_slug/pump_shotgun_slug",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="5fecab819f96a3e8",path="content/fac_helldivers/equipment/primary_weapons/battle_rifle/battle_rifle",meshes={{hash="40e62628",name="g_battle_rifle_LOD4"},{hash="4ec28537",name="g_battle_rifle_LOD3"},{hash="35818cf6",name="g_battle_rifle_LOD2"},{hash="6f2eabf9",name="g_battle_rifle_LOD1"},{hash="ab5ce15e",name="g_battle_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_bayonet","attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="6228d0242bde56b6",path="content/fac_helldivers/equipment/primary_weapons/assault_shotgun_sprayandpray/assault_shotgun_sprayandpray",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="6e68194b95d60145",path="content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance_counter_sniper/marksman_rifle_vigilance_counter_sniper",meshes={{hash="3ecdc95a",name="g_rifle_LOD4"},{hash="23793ff5",name="g_rifle_LOD3"},{hash="525177d7",name="g_rifle_LOD2"},{hash="de374642",name="g_rifle_LOD1"},{hash="4bd67a74",name="g_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="708ea298c82093d0",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_whisper/assault_rifle_whisper",meshes={{hash="6651bc24"},{hash="8f0fa4be"},{hash="713ebe31"},{hash="1aa3a27c"},{hash="d5ef6d73"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="719f42b7d137789c",path="content/fac_helldivers/equipment/primary_weapons/jet_rifle_phoenix/jet_rifle_phoenix_default_muzzle",meshes={{hash="8b7d15ea",name="g_jet_rifle_phoenix_default_muzzle_LOD2"},{hash="37d05caf",name="g_jet_rifle_phoenix_default_muzzle_LOD1"},{hash="fab4169b",name="g_jet_rifle_phoenix_default_muzzle"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="72170a55a1f37ff1",path="content/fac_helldivers/equipment/primary_weapons/shotgun_double_freedom/shotgun_double_freedom",meshes={{hash="49568633",name="g_shotgun_double_freedom_LOD4"},{hash="310a0d72",name="g_shotgun_double_freedom_LOD3"},{hash="cf1bdcdd",name="g_shotgun_double_freedom_LOD2"},{hash="86abc80c",name="g_shotgun_double_freedom_LOD1"},{hash="af696430",name="g_shotgun_double_freedom"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle_left","attach_muzzle_right","attach_underbarrel"}},
{kind="rifle",category="primary",hash="72fe4b13f726c344",path="content/fac_helldivers/equipment/primary_weapons/smg_flamer/smg_flamer_attachment/smg_flamer_attachment",meshes={{hash="b83e206d"},{hash="acb89e54"},{hash="ee98d9aa"},{hash="db8498d5"},{hash="cb91c978"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="secondary",hash="7b06196e90154c88",path="content/fac_helldivers/equipment/sidearm_weapons/laser_pistol/laser_pistol",meshes={{hash="01f4ae2d",name="g_laserpistol_LOD4"},{hash="a4d6339c",name="g_laserpistol_LOD3"},{hash="8a312a46",name="g_laserpistol_LOD2"},{hash="1f314837",name="g_laserpistol_LOD1"},{hash="885fb30d",name="g_laserpistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="7b75e5132ffd4ca6",path="content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle/bolt_action_rifle",meshes={{hash="3755735c",name="g_bolt_action_rifle_LOD4"},{hash="9c313461",name="g_bolt_action_rifle_LOD3"},{hash="4f1512b0",name="g_bolt_action_rifle_LOD2"},{hash="2f2dcbec",name="g_bolt_action_rifle_LOD1"},{hash="52619f5f",name="g_bolt_action_rifle"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="7de84a343186671f",path="content/fac_helldivers/equipment/sidearm_weapons/stim_pistol_01/stim_pistol_speedloader",meshes={{hash="2d681141",name="g_speedloader_LOD1"},{hash="d984ebe3",name="g_speedloader"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="7e3145a5baa4b948",path="content/fac_helldivers/equipment/primary_weapons/laser_rifle_charge/laser_rifle_charge",meshes={{hash="77a7bb3d",name="g_laser_rifle_charge_LOD4"},{hash="ac20abfb",name="g_laser_rifle_charge_LOD3"},{hash="cc03c16e",name="g_laser_rifle_charge_LOD2"},{hash="c7edf01c",name="g_laser_rifle_charge_LOD1"},{hash="5701c359",name="g_laser_rifle_charge"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="8039834a4b7489b9",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_penetrator/assault_rifle_penetrator_default_muzzle",meshes={{hash="d2259a6e"},{hash="9e14c212"},{hash="21ba31f8"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="80f1a156d9fa1e36",path="content/fac_helldivers/equipment/primary_weapons/jet_rifle/jet_rifle",meshes={{hash="cae65bb5",name="g_jet_rifle_LOD4"},{hash="8978c675",name="g_jet_rifle_LOD3"},{hash="ed5cb4cc",name="g_jet_rifle_LOD2"},{hash="8c449616",name="g_jet_rifle_LOD1"},{hash="250e6276",name="g_jet_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="84354339522c932d",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_large_calibre_01/assault_rifle_large_calibre_01",meshes={{hash="c15007ff",name="g_assault_rifle_large_calibre_01_LOD4"},{hash="4cd3443d",name="g_assault_rifle_large_calibre_01_LOD3"},{hash="580dc614",name="g_assault_rifle_large_calibre_01_LOD2"},{hash="dbdd115b",name="g_assault_rifle_large_calibre_01_LOD1"},{hash="3ce6e752",name="g_assault_rifle_large_calibre_01"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="8645f167b3c813a2",path="content/fac_helldivers/equipment/primary_weapons/laser_rifle_long/laser_rifle_long",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",category="primary",hash="8a307bd1811a5fe9",path="content/fac_helldivers/equipment/primary_weapons/smg_flamer/smg_flamer",meshes={{hash="7cf338b3",name="g_smg_flamer_LOD4"},{hash="d269aa79",name="g_smg_flamer_LOD3"},{hash="c9b563dc",name="g_smg_flamer_LOD2"},{hash="5a2b2659",name="g_smg_flamer_LOD1"},{hash="85376f75",name="g_smg_flamer"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="8a35c1dc19f41870",path="content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle/bolt_action_rifle_default_muzzle",meshes={{hash="b75c9b64",name="g_bolt_action_rifle_default_muzzle_LOD1"},{hash="304d56fd",name="g_bolt_action_rifle_default_muzzle"}},magazine_nodes={}},
{kind="rifle",category="secondary",hash="8d3d52a3b2f19402",path="content/fac_helldivers/equipment/sidearm_weapons/revolver_pistol/revolver_pistol",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="abc6b6e1",name="g_casings"},{hash="d0f250ae",name="g_feed_casing"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="8dc91f277c6096ee",path="content/fac_helldivers/equipment/primary_weapons/jet_rifle_phoenix/jet_rifle_phoenix",meshes={{hash="cae65bb5",name="g_jet_rifle_LOD4"},{hash="8978c675",name="g_jet_rifle_LOD3"},{hash="ed5cb4cc",name="g_jet_rifle_LOD2"},{hash="8c449616",name="g_jet_rifle_LOD1"},{hash="250e6276",name="g_jet_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="90ddc374f4e3d756",path="content/fac_helldivers/equipment/primary_weapons/shotgun_nacho/shotgun_nacho",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="94bd931b5fb4ee95",path="content/fac_helldivers/equipment/primary_weapons/smg_rhino/smg_rhino",meshes={{hash="69eeac6f",name="g_rhino_LOD4"},{hash="134e1de8",name="g_rhino_LOD3"},{hash="17965e6c",name="g_rhino_LOD2"},{hash="42764004",name="g_rhino_LOD1"},{hash="071f1d64",name="g_rhino"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="9571ca51f0daf35b",path="content/fac_helldivers/equipment/primary_weapons/smg_defender/smg_defender",meshes={{hash="52b6e403",name="g_smg_defender_LOD4"},{hash="3cf464a9",name="g_smg_defender_LOD3"},{hash="e0d2802c",name="g_smg_defender_LOD2"},{hash="992e0382",name="g_smg_defender_LOD1"},{hash="8f699f15",name="g_smg_defender"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="968211c0033dce64",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle/assault_rifle",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="9eb160830321bfd6",path="content/fac_helldivers/equipment/sidearm_weapons/pistol_cricket/pistol_cricket",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="support",hash="a6a735accb4a327f",path="content/fac_helldivers/equipment/primary_weapons/lmg_stalwart/lmg_stalwart",meshes={{hash="6708bce4",name="g_mesh_LOD4"},{hash="4f444fdc",name="g_mesh_LOD3"},{hash="d3f6acbf",name="g_mesh_LOD2"},{hash="b81ff7a5",name="g_mesh_LOD1"},{hash="16c15b15",name="g_mesh"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="a7ee1ebf58fcdf1f",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_patriot/assault_rifle_patriot",meshes={{hash="511be368",name="g_receiver_LOD4"},{hash="148087a6",name="g_receiver_LOD3"},{hash="9f845d48",name="g_receiver_LOD2"},{hash="77d343cf",name="g_receiver_LOD1"},{hash="26476669",name="g_receiver"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="a8a91eb54892b6b2",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_risk/assault_rifle_risk",meshes={{hash="3671310f",name="g_assault_rifle_risk_LOD4"},{hash="164191d1",name="g_assault_rifle_risk_LOD3"},{hash="64fe506c",name="g_assault_rifle_risk_LOD2"},{hash="41a330ac",name="g_assault_rifle_risk_LOD1"},{hash="43d14e76",name="g_assault_rifle_risk"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="a955c4ea6f6d4203",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_grenadier/assault_rifle_grenadier",meshes={{hash="ee4ab4d8",name="g_assault_rifle_grenadier_LOD4"},{hash="50c472c4",name="g_assault_rifle_grenadier_LOD3"},{hash="f1ebe7ab",name="g_assault_rifle_grenadier_LOD2"},{hash="e6a1e4ae",name="g_assault_rifle_grenadier_LOD1"},{hash="44b084c1",name="g_assault_rifle_grenadier"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="aa69a60d74a3ec54",path="content/fac_helldivers/equipment/sidearm_weapons/plasma_pistol/plasma_pistol",meshes={{hash="84c6eed0",name="g_plasma_pistol_LOD4"},{hash="0b0fd07e",name="g_plasma_pistol_LOD3"},{hash="9d3d8ee9",name="g_plasma_pistol_LOD2"},{hash="83612eb6",name="g_plasma_pistol_LOD1"},{hash="138169a4",name="g_plasma_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optics","attach_underbarrel"}},
{kind="rifle",category="primary",hash="ab2a2b390c539f18",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_explosive/assault_rifle_explosive",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="b80951732a5f58f4",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_legacy/assault_rifle_legacy",meshes={{hash="8a614b9a"},{hash="2788e6d6"},{hash="a46d12f8"},{hash="6a4ec9d9"},{hash="c7681182"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="bc29613666df696b",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_karbin/assault_rifle_karbin",meshes={{hash="dfff7269",name="g_assault_rifle_karbin_LOD4"},{hash="6810eea8",name="g_assault_rifle_karbin_LOD3"},{hash="ac4380f1",name="g_assault_rifle_karbin_LOD2"},{hash="56a5cf98",name="g_assault_rifle_karbin_LOD1"},{hash="cab5f476",name="g_assault_rifle_karbin"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="bde1f2534280300d",path="content/fac_helldivers/equipment/sidearm_weapons/revolver_pistol_long/revolver_pistol_long",meshes={{hash="8641d03d",name="g_barrel_LOD4"},{hash="e35907bc",name="g_barrel_LOD3"},{hash="3dc608d5",name="g_barrel_LOD2"},{hash="832822de",name="g_barrel_LOD1"},{hash="bce0ee84",name="g_barrel"},{hash="7de4e240",name="g_body_crosshair"},{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="be70ee0d8d44028e",path="content/fac_helldivers/equipment/primary_weapons/smg_nacho/smg_nacho",meshes={{hash="c7efb19e",name="g_smg_nacho_LOD4"},{hash="3d148f5a",name="g_smg_nacho_LOD3"},{hash="6f222b47",name="g_smg_nacho_LOD2"},{hash="7cb875b6",name="g_smg_nacho_LOD1"},{hash="59d25b58",name="g_smg_nacho"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="bf9504e95c0103a1",path="content/fac_helldivers/equipment/primary_weapons/battle_rifle_ceremonial/battle_rifle_ceremonial_default_muzzle",meshes={{hash="220f4306"},{hash="57757ff1"},{hash="a729554f"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="c12a34f375bd5a87",path="content/fac_helldivers/equipment/primary_weapons/assault_shotgun_incendiary/assault_shotgun_incendiary",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="c4232a0e62166d91",path="content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon_pepper/personal_defense_weapon_pepper",meshes={{hash="9c1e86bd",name="g_pdw_LOD4"},{hash="5b36149a",name="g_pdw_LOD3"},{hash="680e2e36",name="g_pdw_LOD2"},{hash="27c7f221",name="g_pdw_LOD1"},{hash="ded61678",name="g_pdw"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="c780bcd79547da0f",path="content/fac_helldivers/equipment/sidearm_weapons/pistol_broomhandle/pistol_broomhandle",meshes={{hash="cfb67078",name="g_pistol_broomhandle_LOD4"},{hash="c291cc8e",name="g_pistol_broomhandle_LOD3"},{hash="fc89b6fd",name="g_pistol_broomhandle_LOD2"},{hash="a331ac6c",name="g_pistol_broomhandle_LOD1"},{hash="44abc411",name="g_pistol_broomhandle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="primary",hash="c85f576d5e086147",path="content/fac_helldivers/equipment/primary_weapons/laser_smg_blaster/laser_smg_blaster",meshes={{hash="29a74912",name="g_laser_smg_blaster_LOD4"},{hash="f0274281",name="g_laser_smg_blaster_LOD3"},{hash="8d4c8228",name="g_laser_smg_blaster_LOD2"},{hash="a6b68bde",name="g_laser_smg_blaster_LOD1"},{hash="466a9712",name="g_laser_smg_blaster"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="cdf28be026bb7d84",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_helghast/assault_rifle_helghast",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="cdf733b0106a23c3",path="content/fac_helldivers/equipment/primary_weapons/assault_shotgun_incendiary/assault_shotgun_incendiary_default_muzzle",meshes={{hash="f0e645af"},{hash="a37a5a94"},{hash="0f969650"}},magazine_nodes={}},
{kind="rifle",category="primary",hash="ce063aa33d95a812",path="content/fac_helldivers/equipment/primary_weapons/assault_rifle_rico/assault_rifle_rico",meshes={{hash="3ecdc95a",name="g_rifle_LOD4"},{hash="23793ff5",name="g_rifle_LOD3"},{hash="525177d7",name="g_rifle_LOD2"},{hash="de374642",name="g_rifle_LOD1"},{hash="4bd67a74",name="g_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="cf8934ff6567a42d",path="content/fac_helldivers/equipment/sidearm_weapons/smart_pistol/smart_pistol",meshes={{hash="e78ce0be",name="g_smart_pistol_LOD4"},{hash="5f90c6cd",name="g_smart_pistol_LOD3"},{hash="141c8c53",name="g_smart_pistol_LOD2"},{hash="a5c34325",name="g_smart_pistol_LOD1"},{hash="eacdd203",name="g_smart_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_underbarrel"}},
{kind="rifle",category="primary",hash="d323de60855898ac",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun_dragon/pump_shotgun_dragon",meshes={{hash="f11ad31c",name="g_pump_shotgun_dragon_LOD4"},{hash="9384dec7",name="g_pump_shotgun_dragon_LOD3"},{hash="d1f3e254",name="g_pump_shotgun_dragon_LOD2"},{hash="b5c2cf4e",name="g_pump_shotgun_dragon_LOD1"},{hash="43f9d5c4",name="g_pump_shotgun_dragon"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="d6b1fb05b9109353",path="content/fac_helldivers/equipment/sidearm_weapons/stim_pistol_01/stim_pistol",meshes={{hash="fe38ebe2",name="g_stim_pistol_LOD4"},{hash="5e6c91a9",name="g_stim_pistol_LOD3"},{hash="c64b88c1",name="g_stim_pistol_LOD2"},{hash="6ae86668",name="g_stim_pistol_LOD1"},{hash="5f96413c",name="g_stim_pistol"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="secondary",hash="dbb6c961c59fadc1",path="content/fac_helldivers/equipment/sidearm_weapons/pistol_shark/pistol_shark",meshes={{hash="3af68ab2",name="g_pistol_shark_LOD4"},{hash="4b9c4b00",name="g_pistol_shark_LOD3"},{hash="6ab79752",name="g_pistol_shark_LOD2"},{hash="9421190e",name="g_pistol_shark_LOD1"},{hash="a0cad59e",name="g_pistol_shark"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",category="primary",hash="dcd1c835407ef7ba",path="content/fac_helldivers/equipment/primary_weapons/pump_shotgun_trench/pump_shotgun_trench",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="e5796355a8fd67e0",path="content/fac_helldivers/equipment/primary_weapons/marksman_rifle_drake/marksman_rifle_drake",meshes={{hash="3ecdc95a",name="g_rifle_LOD4"},{hash="23793ff5",name="g_rifle_LOD3"},{hash="525177d7",name="g_rifle_LOD2"},{hash="de374642",name="g_rifle_LOD1"},{hash="4bd67a74",name="g_rifle"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="e6d932be83729076",path="content/fac_helldivers/equipment/primary_weapons/lever_action_rifle_01/lever_action_rifle_01",meshes={{hash="3ecdc95a",name="g_rifle_LOD4"},{hash="23793ff5",name="g_rifle_LOD3"},{hash="525177d7",name="g_rifle_LOD2"},{hash="de374642",name="g_rifle_LOD1"},{hash="4bd67a74",name="g_rifle"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="secondary",hash="e91f569c2ad8af01",path="content/fac_helldivers/equipment/sidearm_weapons/hornet_pistol/hornet_pistol",meshes={{hash="9a2a5add",name="g_hornet_pistol_LOD4"},{hash="076f3c9a",name="g_hornet_pistol_LOD3"},{hash="51c65bb4",name="g_hornet_pistol_LOD2"},{hash="60734a26",name="g_hornet_pistol_LOD1"},{hash="633eed1e",name="g_hornet_pistol"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",category="primary",hash="eea5e3cef1e12c14",path="content/fac_helldivers/equipment/primary_weapons/plasma_rifle/plasma_rifle",meshes={{hash="8fad8181",name="g_plasma_LOD4"},{hash="63484386",name="g_plasma_LOD3"},{hash="2511323a",name="g_plasma_LOD2"},{hash="0632e8b0",name="g_plasma_LOD1"},{hash="dcc6f9b6",name="g_plasma"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="efdcef306cea63fe",path="content/fac_helldivers/equipment/primary_weapons/plasma_rifle_charge/plasma_rifle_charge",meshes={{hash="dd66efc6",name="g_plasma_rifle_charge_LOD3"},{hash="47b55711",name="g_plasma_rifle_charge_LOD2"},{hash="115dec15",name="g_plasma_rifle_charge_LOD1"},{hash="cc328150",name="g_plasma_rifle_charge"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="f0338468dcdb6a6c",path="content/fac_helldivers/equipment/primary_weapons/marksman_rifle_justice/marksman_rifle_justice",meshes={{hash="8479b5bd",name="g_marksman_rifle_justice_LOD4"},{hash="36639934",name="g_marksman_rifle_justice_LOD3"},{hash="cbe07d5e",name="g_marksman_rifle_justice_LOD2"},{hash="7b5d86fb",name="g_marksman_rifle_justice_LOD1"},{hash="c327e1b0",name="g_marksman_rifle_justice"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="f49227a0630a3f7f",path="content/fac_helldivers/equipment/primary_weapons/crossbow_greyfax/crossbow_greyfax",meshes={{hash="b078eff1",name="g_crossbow_LOD4"},{hash="b16bd4ff",name="g_crossbow_LOD3"},{hash="9d69abab",name="g_crossbow_LOD2"},{hash="6fcf7daf",name="g_crossbow_LOD1"},{hash="9f3ef7e6",name="g_crossbow"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",category="primary",hash="f992ce97577c8a7f",path="content/fac_helldivers/equipment/primary_weapons/volley_gun/volley_gun",meshes={{hash="7ea7cf42",name="g_volley_gun_LOD4"},{hash="0eaacc9f",name="g_volley_gun_LOD3"},{hash="2d5fce92",name="g_volley_gun_LOD2"},{hash="dc85cb65",name="g_volley_gun_LOD1"},{hash="d8a430b8",name="g_volley_gun"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="rifle",category="primary",hash="ffc18b2ce10ca381",path="content/fac_helldivers/equipment/primary_weapons/battle_rifle/battle_rifle_default_muzzle",meshes={{hash="400fb5d6"},{hash="86f07750"},{hash="455663e2"}},magazine_nodes={}},

{kind="rifle",hash="02eecd0b1fa49630",path="content/fac_helldivers/equipment/support_weapons/grenade_launcher/grenade_launcher",meshes={{hash="47c6d6cd",name="g_launcher_LOD4"},{hash="516b2964",name="g_launcher_LOD3"},{hash="b9f4d620",name="g_launcher_LOD2"},{hash="0e125e74",name="g_launcher_LOD1"},{hash="ec4cc978",name="g_launcher"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="056de1c5e21e723e",path="content/fac_helldivers/equipment/backpacks/minigun_backpack/minigun_backpack",meshes={{hash="f49a5e99",name="g_minigun_backpack_LOD4"},{hash="62d47051",name="g_minigun_backpack_LOD3"},{hash="a8d5cc50",name="g_minigun_backpack_LOD2"},{hash="4ed7d108",name="g_minigun_backpack_LOD1"},{hash="625c63ab",name="g_minigun_backpack"}}},
{kind="backpack",hash="0949eeb3dc920324",path="content/fac_helldivers/equipment/backpacks/sniper_rifle_duo_backpack/sniper_rifle_duo_backpack",meshes={{hash="0cb39fa4"},{hash="b48711bc"},{hash="dff1dd21"},{hash="6537c863"},{hash="eb39116a"}}},
{kind="backpack",hash="0a55e504092b981d",path="content/fac_helldivers/equipment/backpacks/medic_backpack/medic_backpack",meshes={{hash="787016e6",name="g_body_lower_LOD4"},{hash="2b4b76c8",name="g_body_lower_LOD3"},{hash="fb26f79c",name="g_body_lower_LOD2"},{hash="66369489",name="g_body_lower_LOD1"},{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="9be54f8e",name="g_body_lower"},{hash="4c3a8f75",name="g_body"}}},
{kind="rifle",hash="11c27d3babb38956",path="content/fac_helldivers/equipment/support_weapons/machinegun/machinegun",meshes={{hash="da874826",name="g_mg_LOD4"},{hash="b34be51e",name="g_mg_LOD3"},{hash="3e2c3cb2",name="g_mg_LOD2"},{hash="16092557",name="g_mg_LOD1"},{hash="bdae5555",name="g_mg"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="12c8d71ac3897a5c",path="content/fac_helldivers/equipment/backpacks/energy_shield_backpack/energy_shield_backpack",meshes={{hash="287d7eeb",name="g_shield_generator_backpack_LOD4"},{hash="bf0f39ff",name="g_shield_generator_backpack_LOD3"},{hash="ca2a0dff",name="g_shield_generator_backpack_LOD2"},{hash="8e4688ba",name="g_shield_generator_backpack_LOD1"},{hash="2d06135c",name="g_shield_generator_backpack"}}},
{kind="backpack",hash="1a3c51ec3fc5fe99",path="content/fac_helldivers/equipment/backpacks/drone_mg/drome_mg_magazine",meshes={{hash="08a0e021",name="g_mag_LOD4"},{hash="e8cbae93",name="g_mag_LOD3"},{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="rifle",hash="2152d5147b0ac418",path="content/fac_helldivers/equipment/support_weapons/heavy_mg/heavy_mg",meshes={{hash="f5f49ab5",name="g_hmg_LOD4"},{hash="3dd34639",name="g_hmg_LOD3"},{hash="3f57e4a4",name="g_hmg_LOD2"},{hash="9c297c53",name="g_hmg_LOD1"},{hash="ed55ab61",name="g_hmg"}},magazine_nodes={"attach_mag"},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="backpack",hash="23d09a05d1574ec9",path="content/fac_helldivers/equipment/backpacks/heavy_flamethrower_backpack/heavy_flamethrower_hose",meshes={{hash="1a4188af",name="g_heavy_flamethrower_hose_LOD1"},{hash="e49cac6e",name="g_heavy_flamethrower_hose"}},connector={pack="43eb1c3c1a1860e0",weapon="78a8185f63a70795"}},
{kind="backpack",hash="255ebc5767d7ceec",path="content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg_backpack",meshes={{hash="862ebb37",name="g_drone_mg_backpack_LOD4"},{hash="a4350ddd",name="g_drone_mg_backpack_LOD3"},{hash="1839ba85",name="g_drone_mg_backpack_LOD2"},{hash="85b31d06",name="g_drone_mg_backpack_LOD1"},{hash="00ba4860",name="g_drone_mg_backpack"}}},
{kind="rifle",hash="25aa2fd4643cf4ee",path="content/fac_helldivers/equipment/support_weapons/faf_missile_launcher/faf_missile_launcher",meshes={{hash="47c6d6cd",name="g_launcher_LOD4"},{hash="516b2964",name="g_launcher_LOD3"},{hash="b9f4d620",name="g_launcher_LOD2"},{hash="0e125e74",name="g_launcher_LOD1"},{hash="ec4cc978",name="g_launcher"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="rifle",hash="26e40437ea275296",path="content/fac_helldivers/equipment/support_weapons/air_burst_rocket_launcher/air_burst_rocket_launcher",meshes={{hash="47c6d6cd",name="g_launcher_LOD4"},{hash="516b2964",name="g_launcher_LOD3"},{hash="b9f4d620",name="g_launcher_LOD2"},{hash="0e125e74",name="g_launcher_LOD1"},{hash="ec4cc978",name="g_launcher"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="backpack",hash="2a18f81c44a26771",path="content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge_backpack",meshes={{hash="fad1472e"},{hash="c9cee06f"},{hash="2b338f9b"},{hash="65f7bab9"},{hash="2f3ff5dc"}}},
{kind="rifle",hash="2e9d0bdc48b09e60",path="content/fac_helldivers/equipment/support_weapons/railgun/railgun",meshes={{hash="12b31a5f",name="g_railgun_LOD4"},{hash="f8cc6c83",name="g_railgun_LOD3"},{hash="68dd3285",name="g_railgun_LOD2"},{hash="87f75745",name="g_railgun_LOD1"},{hash="fba13298",name="g_charge"},{hash="ab8ca866",name="g_railgun"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="backpack",hash="3015626aa69f8d4d",path="content/fac_helldivers/equipment/backpacks/drone_flamethrower_backpack/drone_flamethrower_backpack",meshes={{hash="6fb562f0",name="g_drone_flamethrower_backpack_LOD4"},{hash="f5f8d0d2",name="g_drone_flamethrower_backpack_LOD3"},{hash="109dda28",name="g_drone_flamethrower_backpack_LOD2"},{hash="26f99227",name="g_drone_flamethrower_backpack_LOD1"},{hash="4b3df574",name="g_ammo"},{hash="88711c14",name="g_drone_flamethrower_backpack"}}},
{kind="rifle",hash="35a61296619cc47e",path="content/fac_helldivers/equipment/support_weapons/laser_pulse_cannon/laser_pulse_cannon",meshes={{hash="4110cd9f",name="g_laser_pulse_cannon_LOD4"},{hash="bd76db3a",name="g_laser_pulse_cannon_LOD3"},{hash="9e746249",name="g_laser_pulse_cannon_LOD2"},{hash="41e99707",name="g_laser_pulse_cannon_LOD1"},{hash="90d5d749",name="g_laser_pulse_cannon"},{hash="fba13298",name="g_charge"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",hash="3828e2051aa9e897",path="content/fac_helldivers/equipment/support_weapons/harpoon_gun/harpoon_gun",meshes={{hash="a0e2059e",name="g_harpoon_gun_LOD4"},{hash="1e63883f",name="g_harpoon_gun_LOD3"},{hash="932f39e0",name="g_harpoon_gun_LOD2"},{hash="21d16fbb",name="g_harpoon_gun_LOD1"},{hash="498ef13f",name="g_harpoon_gun"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_optic","attach_underbarrel"}},
{kind="rifle",hash="39ab99895147a3bf",path="content/fac_helldivers/equipment/support_weapons/flamethrower/flamethrower",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","mag_attach"}},
{kind="rifle",hash="43a58cb89cfa197c",path="content/fac_helldivers/equipment/support_weapons/minigun/minigun",meshes={{hash="ca8871b5",name="g_minigun_LOD4"},{hash="f82c30f2",name="g_minigun_LOD3"},{hash="7c674184",name="g_minigun_LOD2"},{hash="e1e669bf",name="g_minigun_LOD1"},{hash="2abe6b3c",name="g_minigun"}},connector_node="hose_connector",magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",hash="43b2d7766120203b",path="content/fac_helldivers/equipment/support_weapons/chemgun/chemgun",meshes={{hash="85be3a43",name="g_chemgun_LOD3"},{hash="15e0ec64",name="g_chemgun_LOD2"},{hash="f8c7e6ae",name="g_chemgun_LOD1"},{hash="03c72fd4",name="g_chemgun"}},magazine_nodes={"attach_mag","mag_attach"}},
{kind="backpack",hash="43eb1c3c1a1860e0",path="content/fac_helldivers/equipment/backpacks/heavy_flamethrower_backpack/heavy_flamethrower_backpack",meshes={{hash="96cc9e53",name="g_heavy_flamethrower_backpack_LOD4"},{hash="eee4a70f",name="g_heavy_flamethrower_backpack_LOD3"},{hash="57388190",name="g_heavy_flamethrower_backpack_LOD2"},{hash="e747448a",name="g_heavy_flamethrower_backpack_LOD1"},{hash="2b7c73a1",name="g_heavy_flamethrower_backpack"}}},
{kind="attachment",hash="46427f2630a80d88",path="content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast_scope",meshes={{hash="02522520",name="g_scope_LOD2"},{hash="7a6b52f8",name="g_scope_LOD1"},{hash="4517e2b9",name="g_lens"},{hash="3be75c1e",name="g_scope"}}},
{kind="backpack",hash="4ef9a47109239a58",path="content/fac_helldivers/equipment/backpacks/ammo_backpack/ammo_backpack",meshes={{hash="787016e6",name="g_body_lower_LOD4"},{hash="2b4b76c8",name="g_body_lower_LOD3"},{hash="fb26f79c",name="g_body_lower_LOD2"},{hash="66369489",name="g_body_lower_LOD1"},{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="9be54f8e",name="g_body_lower"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",hash="51f50d6321f52f3d",path="content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge_detonator",meshes={{hash="d4e81e58",name="g_c4_charge_detonator_LOD4"},{hash="f450d5e6",name="g_c4_charge_detonator_LOD3"},{hash="e9e82c7e",name="g_c4_charge_detonator_LOD2"},{hash="4c57bae3",name="g_c4_charge_detonator_LOD1"},{hash="4712a00a",name="g_c4_charge_detonator"}}},
{kind="rifle",hash="5990123d142b16cb",path="content/fac_helldivers/equipment/support_weapons/laser_guided_missile_launcher/laser_guided_missile_launcher",meshes={{hash="47c6d6cd",name="g_launcher_LOD4"},{hash="516b2964",name="g_launcher_LOD3"},{hash="b9f4d620",name="g_launcher_LOD2"},{hash="0e125e74",name="g_launcher_LOD1"},{hash="ec4cc978",name="g_launcher"}},attachment_nodes={"attach_optic"}},
{kind="backpack",hash="59c5ca839449b379",path="content/fac_helldivers/equipment/backpacks/jumppack_backpack/jumppack_backpack",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",hash="5beec97f4c7f4ae9",path="content/fac_helldivers/equipment/backpacks/drone_weapons/drone_laser_rifle/drone_laser_rifle",meshes={{hash="08a6f3cc",name="g_drone_laser_rifle_LOD4"},{hash="cbfb5d05",name="g_drone_laser_rifle_LOD3"},{hash="4590513c",name="g_drone_laser_rifle_LOD2"},{hash="691d004d",name="g_drone_laser_rifle_LOD1"},{hash="f079e74d",name="g_drone_laser_rifle"}}},
{kind="backpack",hash="5ec80f4f1cdb66cf",path="content/fac_helldivers/equipment/backpacks/hover_backpack/hover_backpack",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="27829b2c",name="g_meter"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",stowed_shield=true,hash="5f9aeac72b738298",path="content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_small/ballistic_shield_backpack_small",meshes={{hash="7c251487"},{hash="067e3f13"},{hash="477eac6a"},{hash="03f9d0a3"},{hash="6c6e92c9",name="g_ballistic_shield_backpack_small_LOD4"},{hash="adb161c8",name="g_ballistic_shield_backpack_small_LOD3"},{hash="51b3cc52",name="g_ballistic_shield_backpack_small_LOD2"},{hash="306d72ef",name="g_ballistic_shield_backpack_small_LOD1"},{hash="27953ed6"},{hash="36455e4d",name="g_ballistic_shield_backpack_small"}}},
{kind="backpack",hash="689bad357793c990",path="content/fac_helldivers/equipment/backpacks/drone_weapons/drone_gas_projector/drone_gas_projector",meshes={{hash="d694ed18",name="g_gas_projector_LOD4"},{hash="b0c98088",name="g_gas_projector_LOD3"},{hash="89c434a9",name="g_gas_projector_LOD2"},{hash="bddb5083",name="g_gas_projector_LOD1"},{hash="c708e08d",name="g_gas_projector"}}},
{kind="attachment",hash="692eb345969d368e",path="content/fac_helldivers/equipment/support_weapons/lat_oneshot/lat_oneshot_sight",meshes={{hash="4517e2b9",name="g_lens"}}},
{kind="rifle",hash="6cfcc7f8801a0266",path="content/fac_helldivers/equipment/support_weapons/energy_weapon_shark/energy_weapon_shark",meshes={{hash="043b139e",name="g_energy_weapon_shark_LOD4"},{hash="be8c9092",name="g_energy_weapon_shark_LOD3"},{hash="e992022d",name="g_energy_weapon_shark_LOD2"},{hash="7b25405b",name="g_energy_weapon_shark_LOD1"},{hash="cc14247d",name="g_energy_weapon_shark"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",hash="73d84eaae8c75342",path="content/fac_helldivers/equipment/support_weapons/laser_rifle_ion/laser_rifle_ion",meshes={{hash="c3583542"},{hash="7ac5715c"},{hash="47f3810b"},{hash="b7a47b6b"},{hash="9dcf1324"}},attachment_nodes={"attach_muzzle","attach_optic","attach_underbarrel"}},
{kind="rifle",hash="7617642765ac38c7",path="content/fac_helldivers/equipment/support_weapons/expendable_massive_rocket_launcher/expendable_massive_rocket_launcher",meshes={{hash="01c5f14c",name="g_expendable_massive_rocket_launcher_LOD4"},{hash="7c47c6cd",name="g_expendable_massive_rocket_launcher_LOD3"},{hash="e15b658e",name="g_expendable_massive_rocket_launcher_LOD2"},{hash="82907b11",name="g_expendable_massive_rocket_launcher_LOD1"},{hash="4fa4bd35",name="g_expendable_massive_rocket_launcher"}},magazine_nodes={"attach_ammo"}},
{kind="rifle",hash="78a8185f63a70795",path="content/fac_helldivers/equipment/support_weapons/heavy_flamethrower/heavy_flamethrower",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},connector_node="hose_connect"},
{kind="rifle",hash="80932fa0ed6901d3",path="content/fac_helldivers/equipment/support_weapons/lat_oneshot/lat_oneshot",meshes={{hash="dd250664",name="g_lat_LOD4"},{hash="cfbd84f0",name="g_lat_LOD3"},{hash="2b96586b",name="g_lat_LOD2"},{hash="30394b74",name="g_lat_LOD1"},{hash="e6578cb7",name="g_lat"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="attachment",hash="8666e5f49f440d44",path="content/fac_helldivers/equipment/support_weapons/faf_missile_launcher/faf_scope",meshes={{hash="96af6fb8",name="g_faf_scope_LOD2"},{hash="d830bff1",name="g_faf_scope_LOD1"},{hash="eb8aaf6f",name="g_faf_scope"}}},
{kind="rifle",hash="88c2d09ad85a7c9f",path="content/fac_helldivers/equipment/support_weapons/belt_fed_grenade_launcher/belt_fed_grenade_launcher",meshes={{hash="f1a0fadf",name="g_belt_fed_grenade_launcher_LOD4"},{hash="e955300d",name="g_belt_fed_grenade_launcher_LOD3"},{hash="e15fa617",name="g_belt_fed_grenade_launcher_LOD2"},{hash="5ebc92bd",name="g_belt_fed_grenade_launcher_LOD1"},{hash="58716ee2",name="g_belt_fed_grenade_launcher"}},connector_node="hose_connector",magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle"}},
{kind="rifle",hash="89c5493e08ca4207",path="content/fac_helldivers/equipment/support_weapons/sniper_rifle/sniper_rifle",meshes={{hash="175f53c9",name="g_reciever_LOD4"},{hash="1a26b734",name="g_reciever_LOD3"},{hash="d69497c1",name="g_reciever_LOD2"},{hash="b41f604d",name="g_reciever_LOD1"},{hash="1f8155c7",name="g_reciever"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="8ec3026b5f2e579a",path="content/fac_helldivers/equipment/backpacks/faf_missile_launcher_backpack/faf_missile_launcher_backpack",meshes={{hash="f1e2c48a"},{hash="da06bb13"},{hash="58edaff7"},{hash="493d5e51"},{hash="f379c894"},{hash="4c3a8f75",name="g_body"},{hash="9f15b85a",name="g_body_LOD1"},{hash="839f1a10",name="g_body_LOD2"},{hash="d5a0518b",name="g_body_LOD3"},{hash="bbb52fb1",name="g_body_LOD4"},{hash="362658ff"},{hash="7a1c069d"},{hash="012b7840"},{hash="2972d86b"},{hash="3520f764"}}},
{kind="backpack",stowed_shield=true,hash="967ed15e0bae363b",path="content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack/ballistic_shield_backpack",meshes={{hash="87cc7cdc",name="g_ballistic_shield_broken_LOD4"},{hash="e20f407b",name="g_ballistic_shield_broken_LOD3"},{hash="86ad3839",name="g_ballistic_shield_broken_LOD2"},{hash="0f9c11e3",name="g_ballistic_shield_broken_LOD1"},{hash="f8b92f89",name="g_ballistic_shield_broken"},{hash="d8aacb6e",name="g_ballistic_shield_LOD4"},{hash="addddb86",name="g_ballistic_shield_LOD3"},{hash="49979192",name="g_ballistic_shield_LOD2"},{hash="caf0a15c",name="g_ballistic_shield_LOD1"},{hash="2e586d69",name="g_ballistic_shield"}}},
{kind="rifle",hash="96de9cd50f7306e6",path="content/fac_helldivers/equipment/support_weapons/arc_thrower/arc_thrower",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="96dfc6542aa22980",path="content/fac_helldivers/equipment/backpacks/recoilless_rifle_backpack/recoilless_rifle_backpack",meshes={{hash="377e284b",name="g_body_extrashot_LOD4"},{hash="ea82f576",name="g_body_extrashot_LOD3"},{hash="07a713f4",name="g_body_extrashot_LOD2"},{hash="bea6a2a3",name="g_body_extrashot_LOD1"},{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="aad09d06",name="g_body_extrashot"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",hash="9ace8638421abc8e",path="content/fac_helldivers/equipment/backpacks/bomb_backpack/bomb_backpack",meshes={{hash="8e683fdc",name="g_backpack_LOD4"},{hash="fc70b1a8",name="g_backpack_LOD3"},{hash="d822f75d",name="g_backpack_LOD2"},{hash="f704b185",name="g_backpack_LOD1"},{hash="1aed4069",name="g_backpack"}}},
{kind="backpack",hash="9b75217d8312dd67",path="content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge",meshes={{hash="66ae5e4d"},{hash="e6df3b69"},{hash="7db847d8"},{hash="32985cca"},{hash="e91252ba"}}},
{kind="backpack",hash="9ba9f700137c6325",path="content/fac_helldivers/equipment/backpacks/minigun_backpack/minigun_backpack_hose",meshes={{hash="8b7855df",name="g_hose_LOD1"},{hash="824a8ee5",name="g_hose"}},connector={pack="056de1c5e21e723e",weapon="43a58cb89cfa197c"}},
{kind="rifle",hash="9bc319730887bdd8",path="content/fac_helldivers/equipment/support_weapons/automatic_cannon/autocannon_clip/autocannon_clip",meshes={{hash="30ffcce9",name="g_clip"}}},
{kind="rifle",hash="9f80d67a12a7e40f",path="content/fac_helldivers/equipment/support_weapons/recoilless_rifle/recoilless_rifle",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="backpack",hash="a0ff2f9a0ca6992a",path="content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg",meshes={{hash="20d82c8b",name="g_drone_mg_LOD4"},{hash="f230e7f8",name="g_drone_mg_LOD3"},{hash="60080a75",name="g_drone_mg_LOD2"},{hash="73576ade",name="g_drone_mg_LOD1"},{hash="e1a29069",name="g_drone_mg"}}},
{kind="backpack",hash="a1a026c8bb37a96e",path="content/fac_helldivers/equipment/backpacks/drone_generic_backpack/drone_generic_backpack",meshes={{hash="056d6c41",name="g_drone_generic_backpack_LOD2"},{hash="1ce26719",name="g_drone_generic_backpack_LOD1"},{hash="a6f61357",name="g_drone_generic_backpack"}}},
{kind="backpack",hash="a32621e3bde13379",path="content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg_weapon",meshes={{hash="2e9a6670",name="g_gun_LOD4"},{hash="643bb228",name="g_gun_LOD3"},{hash="248f366a",name="g_gun_LOD2"},{hash="f24bcd77",name="g_gun_LOD1"},{hash="651f44c6",name="g_gun"}}},
{kind="backpack",hash="a4e796f84801b40a",path="content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield_backpack",meshes={{hash="ee5727bb",name="g_directional_energy_shield_backpack_LOD3"},{hash="168d9cf8",name="g_directional_energy_shield_backpack_LOD2"},{hash="af3bf4e1",name="g_directional_energy_shield_backpack_LOD1"},{hash="bedf3073",name="g_directional_energy_shield_backpack"}}},
{kind="rifle",hash="a8cffb316f0b5c5f",path="content/fac_helldivers/equipment/support_weapons/automatic_cannon/automatic_cannon",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",hash="b16c9d490aa59b77",path="content/fac_helldivers/equipment/support_weapons/expendable_machinegun/expendable_machinegun",meshes={{hash="fb69240e",name="g_expendable_machinegun_LOD4"},{hash="9b19f5c3",name="g_expendable_machinegun_LOD3"},{hash="4d9d6c8e",name="g_expendable_machinegun_LOD2"},{hash="62977043",name="g_expendable_machinegun_LOD1"},{hash="ff1abefa",name="g_expendable_machinegun"}},magazine_nodes={"attach_ammo"}},
{kind="rifle",hash="b2b5e0d185605f9e",path="content/fac_helldivers/equipment/support_weapons/expendable_napalm_launcher/expendable_napalm_launcher",meshes={{hash="64d546af",name="g_expendable_napalm_launcher_LOD4"},{hash="1ff01c41",name="g_expendable_napalm_launcher_LOD3"},{hash="43a86089",name="g_expendable_napalm_launcher_LOD2"},{hash="bdc92d01",name="g_expendable_napalm_launcher_LOD1"},{hash="77d3a88d",name="g_expendable_napalm_launcher"}},magazine_nodes={"attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="backpack",hash="b49756795d9b0e68",path="content/fac_helldivers/equipment/backpacks/displacement_backpack/displacement_backpack",meshes={{hash="1c6d3fed",name="g_displacement_backpack_LOD4"},{hash="4a1a66d5",name="g_displacement_backpack_LOD3"},{hash="13abc7b5",name="g_displacement_backpack_LOD2"},{hash="7039bfd8",name="g_displacement_backpack_LOD1"},{hash="bd1a984d",name="g_displacement_backpack"}}},
{kind="backpack",hash="b56fa3f5510000ab",path="content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield",meshes={{hash="28667b1c",name="g_energy_shield"}}},
{kind="rifle",hash="b814eece17533bc4",path="content/fac_helldivers/equipment/support_weapons/sniper_rifle_duo/sniper_rifle_duo",meshes={{hash="0168b0fa",name="g_duo_sniper_LOD4"},{hash="a52c2602",name="g_duo_sniper_LOD3"},{hash="2189b218",name="g_duo_sniper_LOD2"},{hash="b3f8ac5c",name="g_duo_sniper_LOD1"},{hash="2a2a02c7",name="g_duo_sniper"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="b8feb0cc191c1ef3",path="content/fac_helldivers/equipment/backpacks/faf_missile_launcher_helghast_backpack/faf_missile_launcher_helghast_backpack",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",hash="bb4b15b588f974fd",path="content/fac_helldivers/equipment/backpacks/belt_fed_grenade_launcher_backpack/belt_fed_grenade_launcher_backpack",meshes={{hash="b039681c",name="g_belt_fed_grenade_launcher_backpack_LOD4"},{hash="93bfbc14",name="g_belt_fed_grenade_launcher_backpack_LOD3"},{hash="c95352b7",name="g_belt_fed_grenade_launcher_backpack_LOD2"},{hash="7f489f60",name="g_belt_fed_grenade_launcher_backpack_LOD1"},{hash="7858c1a3",name="g_belt_fed_grenade_launcher_backpack"}}},
{kind="backpack",hash="bf7082f0287c254f",path="content/fac_helldivers/equipment/backpacks/belt_fed_grenade_launcher_backpack/belt_fed_grenade_launcher_backpack_hose",meshes={{hash="8b7855df",name="g_hose_LOD1"},{hash="824a8ee5",name="g_hose"}},connector={pack="bb4b15b588f974fd",weapon="88c2d09ad85a7c9f"}},
{kind="backpack",hash="bffcb4cd971a8eda",path="content/fac_helldivers/equipment/backpacks/drone_gas_projector_backpack/drone_gas_projector_backpack",meshes={{hash="861b7f42",name="g_drone_gas_backpack_LOD4"},{hash="6b1631b6",name="g_drone_gas_backpack_LOD3"},{hash="ad6f2739",name="g_drone_gas_backpack_LOD2"},{hash="0025416f",name="g_drone_gas_backpack_LOD1"},{hash="4b3df574",name="g_ammo"},{hash="b317fb27",name="g_drone_gas_backpack"}}},
{kind="backpack",hash="c28da712b12e3dfa",path="content/fac_helldivers/equipment/backpacks/guard_dog_stun_backpack/guard_dog_stun_backpack",meshes={{hash="3529b39d",name="g_guard_dog_stun_backpack_LOD2"},{hash="7d8ea235",name="g_guard_dog_stun_backpack_LOD1"},{hash="1fcc1c2e",name="g_guard_dog_stun_backpack"}}},
{kind="backpack",hash="c6cba4152177ddc5",path="content/fac_helldivers/equipment/backpacks/drone_weapons/drone_flamethrower/drone_flamethrower",meshes={{hash="86fa6c72",name="g_drone_flamethrower_LOD4"},{hash="8f7d0f26",name="g_drone_flamethrower_LOD3"},{hash="dd9b5fa5",name="g_drone_flamethrower_LOD2"},{hash="5f662564",name="g_drone_flamethrower_LOD1"},{hash="3ea57a60",name="g_drone_flamethrower"}}},
{kind="backpack",hash="cb8d6dbe2ad74be4",path="content/fac_helldivers/equipment/backpacks/drone_generic/drone_generic",meshes={{hash="20d82c8b",name="g_drone_mg_LOD4"},{hash="f230e7f8",name="g_drone_mg_LOD3"},{hash="60080a75",name="g_drone_mg_LOD2"},{hash="73576ade",name="g_drone_mg_LOD1"},{hash="e1a29069",name="g_drone_mg"}}},
{kind="rifle",hash="cc786f6491fe7e65",path="content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_optic"}},
{kind="rifle",hash="d54b9505c0f72873",path="content/fac_helldivers/equipment/support_weapons/laser_cannon/laser_cannon",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="backpack",hash="e60ae045e0090f4c",path="content/fac_helldivers/equipment/backpacks/automatic_cannon_backpack/automatic_cannon_backpack",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="9192fd94"},{hash="b46c6598"},{hash="e48a26fe"},{hash="9c55fa7c"},{hash="26db9683"},{hash="b43383f7"},{hash="0a157dc5"},{hash="4c3a8f75",name="g_body"}}},
{kind="backpack",hash="e75cd68e858a12ac",path="content/fac_helldivers/equipment/backpacks/air_burst_rocket_backpack/air_burst_rocket_backpack",meshes={{hash="bbb52fb1",name="g_body_LOD4"},{hash="d5a0518b",name="g_body_LOD3"},{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="3e715950",name="g_extra_rockets_LOD4"},{hash="788a35a5",name="g_extra_rockets_LOD3"},{hash="df0c5ee7",name="g_extra_rockets_LOD2"},{hash="9be4313b",name="g_extra_rockets_LOD1"},{hash="4c3a8f75",name="g_body"},{hash="bee70f87",name="g_extra_rockets"}}},
{kind="rifle",hash="e8d5f49ad7780e54",path="content/fac_helldivers/equipment/support_weapons/plasma_blaster/plasma_blaster",meshes={{hash="9fe36495",name="g_plasma_blaster_LOD4"},{hash="10857bc1",name="g_plasma_blaster_LOD3"},{hash="250eae23",name="g_plasma_blaster_LOD2"},{hash="515d98dd",name="g_plasma_blaster_LOD1"},{hash="fba13298",name="g_charge"},{hash="b502c386",name="g_plasma_blaster"}},magazine_nodes={"attach_mag","attach_ammo"},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="rifle",hash="e8ffad77b73c221c",path="content/fac_helldivers/equipment/support_weapons/railgun/railgun_sabot",meshes={{hash="ef595c0f",name="g_railgun_sabot"}}},
{kind="backpack",stowed_shield=true,hash="f5c67aed5cb5aca0",path="content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_mk2/ballistic_shield_backpack_mk2",meshes={{hash="6c670961"},{hash="f29a5714"},{hash="72ba1016"},{hash="efb5a16c"},{hash="4a46411a",name="g_ballistic_shield_backpack_mk2_LOD4"},{hash="75104a02",name="g_ballistic_shield_backpack_mk2_LOD3"},{hash="90b249d2",name="g_ballistic_shield_backpack_mk2_LOD2"},{hash="23704b34",name="g_ballistic_shield_backpack_mk2_LOD1"},{hash="44a66610"},{hash="1382cdc1",name="g_ballistic_shield_backpack_mk2"}}},
{kind="backpack",hash="f9d5219640d65ef9",path="content/fac_helldivers/equipment/backpacks/drone_weapons/drone_assault_rifle/drone_assault_rifle",meshes={{hash="2e9a6670",name="g_gun_LOD4"},{hash="643bb228",name="g_gun_LOD3"},{hash="248f366a",name="g_gun_LOD2"},{hash="f24bcd77",name="g_gun_LOD1"},{hash="651f44c6",name="g_gun"}}},
{kind="backpack",hash="fd91a6b676a254e0",path="content/fac_helldivers/equipment/backpacks/drone_weapons/guard_dog_stun/guard_dog_stun",meshes={{hash="1a14b6b7",name="g_guard_dog_stun_LOD4"},{hash="4c18c5f4",name="g_guard_dog_stun_LOD3"},{hash="54ff6a39",name="g_guard_dog_stun_LOD2"},{hash="fd478868",name="g_guard_dog_stun_LOD1"},{hash="5023bf59",name="g_guard_dog_stun"}}},
{kind="rifle",hash="fe3b29b2cfa63f9b",path="content/fac_helldivers/equipment/support_weapons/grenade_launcher_tactical/grenade_launcher_tactical",meshes={{hash="733f520f",name="g_grenade_launcher_tactical_LOD4"},{hash="51c70441",name="g_grenade_launcher_tactical_LOD3"},{hash="437cc61e",name="g_grenade_launcher_tactical_LOD2"},{hash="51c245f1",name="g_grenade_launcher_tactical_LOD1"},{hash="f8c8966c",name="g_grenade_launcher_tactical"}},attachment_nodes={"attach_muzzle","attach_optic"}},
{kind="magazine",hash="005c2262f672caf4",path="content/fac_helldivers/equipment/attachment/magazine/magnum_pistol_magazine_standard",meshes={{hash="d3f6acbf",name="g_mesh_LOD2"},{hash="b81ff7a5",name="g_mesh_LOD1"},{hash="16c15b15",name="g_mesh"}}},
{kind="magazine",hash="029cfc4c193211c3",path="content/fac_helldivers/equipment/attachment/magazine/jet_rifle_stick_magazine_large",meshes={{hash="34d47871",name="g_jet_rifle_stick_magazine_large_LOD2"},{hash="98f0dc76",name="g_jet_rifle_stick_magazine_large_LOD1"},{hash="086d3ca6",name="g_jet_rifle_stick_magazine_large"}}},
{kind="magazine",hash="076692fd83a83c5c",path="content/fac_helldivers/equipment/attachment/magazine/energy_weapon_shark_magazine",meshes={{hash="859cdc0a",name="g_energy_weapon_shark_magazine_LOD2"},{hash="ba724998",name="g_energy_weapon_shark_magazine_LOD1"},{hash="c0cc5a2f",name="g_energy_weapon_shark_magazine"}}},
{kind="magazine",hash="07d605bd50c98461",path="content/fac_helldivers/equipment/attachment/magazine/vigilance_magazine_extended",meshes={{hash="d8a31bd2",name="g_mag_standard_LOD2"},{hash="c9f319ce",name="g_mag_standard_LOD1"},{hash="6df4011d",name="g_mag_standard"}}},
{kind="magazine",hash="16ab263bc03b4f96",path="content/fac_helldivers/equipment/attachment/magazine/assault_rifle_karbin_magazine_standard",meshes={{hash="ef226725",name="g_assault_rifle_karbin_magazine_standard_LOD2"},{hash="42bc96e3",name="g_assault_rifle_karbin_magazine_standard_LOD1"},{hash="e5704244",name="g_assault_rifle_karbin_magazine_standard"}}},
{kind="magazine",hash="193becdf64aa66a9",path="content/fac_helldivers/equipment/attachment/magazine/magazine_plasma_medium_standard",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="1b1fcc0e025c1f7d",path="content/fac_helldivers/equipment/attachment/magazine/smg_flamer_extended_magazine",meshes={{hash="413f2561",name="g_smg_flamer_extended_magazine_LOD2"},{hash="f0f8bfbb",name="g_smg_flamer_extended_magazine_LOD1"},{hash="37a94980",name="g_smg_flamer_extended_magazine"}}},
{kind="magazine",hash="1ec5f54265a91c83",path="content/fac_helldivers/equipment/attachment/magazine/jet_rifle_drum_magazine",meshes={{hash="68d757b6",name="g_jet_rifle_drum_magazine_LOD2"},{hash="44391fc2",name="g_jet_rifle_drum_magazine_LOD1"},{hash="0eed90b2",name="g_jet_rifle_drum_magazine"}}},
{kind="magazine",hash="244d6938e49be6b9",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_extended_magazine_legacy",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="2d761a80bcbfe792",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_extended_magazine_fastreload",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="344cbd588a1f8058",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_standard_magazine_fastreload",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="369b53e850e72ba9",path="content/fac_helldivers/equipment/attachment/magazine/pdw_drum_magazine_pepper",meshes={{hash="d1c7aa6e",name="g_pdw_drum_magazine_LOD2"},{hash="1907bdfe",name="g_pdw_drum_magazine_LOD1"},{hash="3938589a",name="g_pdw_drum_magazine"}}},
{kind="magazine",hash="37c2891774b38c87",path="content/fac_helldivers/equipment/attachment/magazine/marksmanrifle_extended_magazine",meshes={{hash="f30ecc34",name="g_marksmanrifle_extended_magazine_LOD2"},{hash="57cad91f",name="g_marksmanrifle_extended_magazine_LOD1"},{hash="38152f67",name="g_marksmanrifle_extended_magazine"}}},
{kind="magazine",hash="3ddb9d36da22555d",path="content/fac_helldivers/equipment/attachment/magazine/assaultshotgun_drum_magazine",meshes={{hash="ac4fbba8",name="g_drummag_LOD2"},{hash="3b7bb6eb",name="g_drummag_LOD1"},{hash="b678aebe",name="g_drummag"}}},
{kind="magazine",hash="43639dc374b75c5f",path="content/fac_helldivers/equipment/attachment/magazine/smg_nacho_mag_standard",meshes={{hash="35e12fc2",name="g_smg_nacho_mag_standard_LOD2"},{hash="6f6abf27",name="g_smg_nacho_mag_standard_LOD1"},{hash="5cd0964d",name="g_smg_nacho_mag_standard"}}},
{kind="magazine",hash="462fc89d4903b33d",path="content/fac_helldivers/equipment/attachment/magazine/marksmanrifle_standard_magazine",meshes={{hash="d7813a98",name="g_marksmanrifle_standard_magazine_LOD2"},{hash="8726f693",name="g_marksmanrifle_standard_magazine_LOD1"},{hash="0718bc2b",name="g_marksmanrifle_standard_magazine"}}},
{kind="magazine",hash="48d2ddc8e9a80b1e",path="content/fac_helldivers/equipment/attachment/magazine/smg_helghast_magazine",meshes={{hash="eb325de4",name="g_magazine_LOD2"},{hash="be46a3ba",name="g_magazine_LOD1"},{hash="bfe13f3b",name="g_magazine"}}},
{kind="magazine",hash="48fd06b465e8b681",path="content/fac_helldivers/equipment/attachment/magazine/faf_missile_standard",meshes={{hash="2eefc8fc",name="g_missile_LOD2"},{hash="a3225760",name="g_missile_LOD1"},{hash="a99561cd",name="g_missile"}}},
{kind="magazine",hash="4f839e923046e631",path="content/fac_helldivers/equipment/attachment/magazine/pistol_magazine",meshes={{hash="01ef34eb",name="g_pistol_magazine_LOD2"},{hash="c8056ef6",name="g_pistol_magazine_LOD1"},{hash="e4e4d64f",name="g_pistol_magazine"}}},
{kind="magazine",hash="4ffb842ce1093f3f",path="content/fac_helldivers/equipment/attachment/magazine/pistol_nacho_mag_standard",meshes={{hash="caae6a95",name="g_pistol_nacho_mag_standard_LOD2"},{hash="5d26ca81",name="g_pistol_nacho_mag_standard_LOD1"},{hash="5fed0cc8",name="g_pistol_nacho_mag_standard"}}},
{kind="magazine",hash="511910c41a70122d",path="content/fac_helldivers/equipment/attachment/magazine/flamethrower_ripley_canister",meshes={{hash="00e74af9",name="g_canister_LOD3"},{hash="aa2e247d",name="g_canister_LOD2"},{hash="f3c11b35",name="g_canister_LOD1"},{hash="415bb740",name="g_canister"}}},
{kind="magazine",hash="52ff81fcba0c059d",path="content/fac_helldivers/equipment/attachment/magazine/plasma_blaster_canister",meshes={{hash="eb325de4",name="g_magazine_LOD2"},{hash="be46a3ba",name="g_magazine_LOD1"},{hash="bfe13f3b",name="g_magazine"}}},
{kind="magazine",hash="541eb319127c7484",path="content/fac_helldivers/equipment/attachment/magazine/assault_rifle_grenadier_magazine_standard",meshes={{hash="4fd918db",name="g_assault_rifle_grenadier_magazine_standard_LOD2"},{hash="1cca4b23",name="g_assault_rifle_grenadier_magazine_standard_LOD1"},{hash="faf73caf",name="g_assault_rifle_grenadier_magazine_standard"}}},
{kind="magazine",hash="612f7f6193fb1b2b",path="content/fac_helldivers/equipment/attachment/magazine/laser_battery_large",meshes={{hash="cdb130d5",name="g_battery"}}},
{kind="magazine",hash="618c00f2f115c1fe",path="content/fac_helldivers/equipment/attachment/magazine/volley_gun_magazine",meshes={{hash="e12569e7",name="g_volley_gun_magazine_LOD2"},{hash="eb6484ad",name="g_volley_gun_magazine_LOD1"},{hash="a07295b8",name="g_volley_gun_magazine"}}},
{kind="magazine",hash="619795f79ceda1b3",path="content/fac_helldivers/equipment/attachment/magazine/pistol_shark_magazine",meshes={{hash="b90b5b9b",name="g_pistol_shark_magazine_LOD2"},{hash="4619f7b5",name="g_pistol_shark_magazine_LOD1"},{hash="b9103658",name="g_pistol_shark_magazine"}}},
{kind="magazine",hash="68b8d040421e8a49",path="content/fac_helldivers/equipment/attachment/magazine/assaultshotgun_box_magazine_extended",meshes={{hash="323c2c33",name="g_assaultshotgun_box_magazine_extended_LOD2"},{hash="78b7f072",name="g_assaultshotgun_box_magazine_extended_LOD1"},{hash="dc107c9c",name="g_assaultshotgun_box_magazine_extended"}}},
{kind="magazine",hash="6abddd8224a3328f",path="content/fac_helldivers/equipment/attachment/magazine/smg_solvent_extended_magazine",meshes={{hash="c7ffd0c6",name="g_smg_solvent_extended_magazine_LOD2"},{hash="aabcbc4f",name="g_smg_solvent_extended_magazine_LOD1"},{hash="ebdc9809",name="g_smg_solvent_extended_magazine"}}},
{kind="magazine",hash="6c0b6e983bbfc1f1",path="content/fac_helldivers/equipment/attachment/magazine/machinegun_box_small",meshes={{hash="bdcca6a8",name="g_mag_small_LOD2"},{hash="a47c60f8",name="g_mag_small_LOD1"},{hash="0b0313f0",name="g_mag_small"}}},
{kind="magazine",hash="6e165f05a49233f6",path="content/fac_helldivers/equipment/attachment/magazine/sniperrifle_standard_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="6f5afa606a4400d1",path="content/fac_helldivers/equipment/attachment/magazine/pdw_standard_magazine_pepper",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="7372947782b91123",path="content/fac_helldivers/equipment/attachment/magazine/smg_rhino_standard_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="73a5ecad32ba599b",path="content/fac_helldivers/equipment/attachment/magazine/lmg_box_large",meshes={{hash="3f05fdd7",name="g_lmg_box_large_LOD2"},{hash="2e0673bc",name="g_lmg_box_large_LOD1"},{hash="acfd97a2",name="g_lmg_box_large"}}},
{kind="magazine",hash="77c5d934407114f4",path="content/fac_helldivers/equipment/attachment/magazine/pdw_extended_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="7be1e04a7738e673",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_extended_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="7f0e355dedbdf3d5",path="content/fac_helldivers/equipment/attachment/magazine/assault_rifle_helghast_magazine",meshes={{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}}},
{kind="magazine",hash="7f49b46efdd850ef",path="content/fac_helldivers/equipment/attachment/magazine/assault_rifle_nacho_mag_standard",meshes={{hash="73a9e897",name="g_assault_rifle_nacho_mag_standard_LOD2"},{hash="9165e8d3",name="g_assault_rifle_nacho_mag_standard_LOD1"},{hash="b0f1710b",name="g_assault_rifle_nacho_mag_standard"}}},
{kind="magazine",hash="80e8335ab4042fcf",path="content/fac_helldivers/equipment/attachment/magazine/hotshot_heatsink",meshes={{hash="ef231e35",name="g_heatsink_LOD1"},{hash="f4983c26",name="g_heatsink"}}},
{kind="magazine",hash="80f0a339e905d2d3",path="content/fac_helldivers/equipment/attachment/magazine/magazine_plasma_medium_extended",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="819ec78bcaf69c49",path="content/fac_helldivers/equipment/attachment/magazine/chemgun_cannister",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="89cce4d15db88aa8",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_rico_magazine_standard",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="8a7631bbb4f6f3d8",path="content/fac_helldivers/equipment/attachment/magazine/marksman_rifle_shark_magazine",meshes={{hash="a6d0d0ed",name="g_marksman_rifle_shark_magazine_LOD2"},{hash="e4226e89",name="g_marksman_rifle_shark_magazine_LOD1"},{hash="5d6c207a",name="g_marksman_rifle_shark_magazine"}}},
{kind="magazine",hash="8f141212b0f6f515",path="content/fac_helldivers/equipment/attachment/magazine/smg_solvent_standard_magazine",meshes={{hash="4e1f8c74",name="g_smg_solvent_standard_magazine_LOD2"},{hash="5cf3c63e",name="g_smg_solvent_standard_magazine_LOD1"},{hash="20f9204d",name="g_smg_solvent_standard_magazine"}}},
{kind="magazine",hash="9237ccec8fe86d22",path="content/fac_helldivers/equipment/attachment/magazine/smg_flamer_standard_magazine",meshes={{hash="b6cd279b",name="g_smg_flamer_standard_magazine_LOD2"},{hash="1a560887",name="g_smg_flamer_standard_magazine_LOD1"},{hash="d530085f",name="g_smg_flamer_standard_magazine"}}},
{kind="magazine",hash="925b08e8fad4b36b",path="content/fac_helldivers/equipment/attachment/magazine/laser_rifle_charge_quick_fire_heatsink",meshes={{hash="ffebaed6",name="g_laser_rifle_charge_magazine_small_dmg_LOD4"},{hash="42f1d550",name="g_laser_rifle_charge_magazine_small_dmg_LOD3"},{hash="8a09aecf",name="g_laser_rifle_charge_magazine_small_dmg_LOD2"},{hash="79e216bf",name="g_laser_rifle_charge_magazine_small_dmg_LOD1"},{hash="f7770c13",name="g_laser_rifle_charge_magazine_small_dmg"},{hash="1916ed1b",name="g_laser_rifle_charge_magazine_small_LOD3"},{hash="5d2b5219",name="g_laser_rifle_charge_magazine_small_LOD4"},{hash="d04c93d3",name="g_laser_rifle_charge_magazine_small_LOD2"},{hash="84bd39ab",name="g_laser_rifle_charge_magazine_small_LOD1"},{hash="d41e1493",name="g_laser_rifle_charge_magazine_small"}}},
{kind="magazine",hash="963aca558cd906bc",path="content/fac_helldivers/equipment/attachment/magazine/assault_rifle_large_calibre_mag_standard",meshes={{hash="b629ae8c",name="g_assault_rifle_large_calibre_mag_standard_LOD2"},{hash="04805078",name="g_assault_rifle_large_calibre_mag_standard_LOD1"},{hash="34f8626a",name="g_assault_rifle_large_calibre_mag_standard"}}},
{kind="magazine",hash="97856895ea7a7b96",path="content/fac_helldivers/equipment/attachment/magazine/smg_flamer_magazine_helical",meshes={{hash="4347a668",name="g_smg_flamer_magazine_helical_LOD2"},{hash="baa8d8c5",name="g_smg_flamer_magazine_helical_LOD1"},{hash="07088083",name="g_smg_flamer_magazine_helical"}}},
{kind="magazine",hash="986e6696b34b8902",path="content/fac_helldivers/equipment/attachment/magazine/marksmanrifle_short_magazine",meshes={{hash="d53be916",name="g_marksmanrifle_short_magazine_LOD2"},{hash="608e2d51",name="g_marksmanrifle_short_magazine_LOD1"},{hash="71302376",name="g_marksmanrifle_short_magazine"}}},
{kind="magazine",hash="990b06bf5c26bd01",path="content/fac_helldivers/equipment/attachment/magazine/magazine_plasma_pistol_extended",meshes={{hash="77cff5ec",name="g_plasmacanister_LOD2"},{hash="49171477",name="g_plasmacanister_LOD1"},{hash="3267f68b",name="g_plasmacanister"}}},
{kind="magazine",hash="9992e382b80955cc",path="content/fac_helldivers/equipment/attachment/magazine/assaultshotgun_box_magazine",meshes={{hash="19665829",name="g_boxmag_LOD2"},{hash="bcd6aac5",name="g_boxmag_LOD1"},{hash="7a16340e",name="g_boxmag"}}},
{kind="magazine",hash="9b30d4ac39ddff10",path="content/fac_helldivers/equipment/attachment/magazine/vigilance_magazine_standard",meshes={{hash="d8a31bd2",name="g_mag_standard_LOD2"},{hash="c9f319ce",name="g_mag_standard_LOD1"},{hash="6df4011d",name="g_mag_standard"}}},
{kind="magazine",hash="9bb01a31402e6f9b",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_drum_magazine_legacy",meshes={{hash="ac4fbba8",name="g_drummag_LOD2"},{hash="3b7bb6eb",name="g_drummag_LOD1"},{hash="b678aebe",name="g_drummag"}}},
{kind="magazine",hash="9c22a90da9c79de3",path="content/fac_helldivers/equipment/attachment/magazine/flamethrower_canister",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="9d81323b153dc429",path="content/fac_helldivers/equipment/attachment/magazine/machinegun_box_large",meshes={{hash="b626f0f2",name="g_mag_large_LOD2"},{hash="f829759c",name="g_mag_large_LOD1"},{hash="dbf222fa",name="g_mag_large"}}},
{kind="magazine",hash="a134e110ef4ef865",path="content/fac_helldivers/equipment/attachment/magazine/flamer_pistol_canister",meshes={{hash="be46a3ba",name="g_magazine_LOD1"},{hash="bfe13f3b",name="g_magazine"}}},
{kind="magazine",hash="a4fa3ef43a8cecaf",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_standard_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="aca180fc6f846411",path="content/fac_helldivers/equipment/attachment/magazine/magazine_plasma_pistol_standard",meshes={{hash="77cff5ec",name="g_plasmacanister_LOD2"},{hash="49171477",name="g_plasmacanister_LOD1"},{hash="3267f68b",name="g_plasmacanister"}}},
{kind="magazine",hash="b7cd35e0edc15cd7",path="content/fac_helldivers/equipment/attachment/magazine/heavy_mg_box_large",meshes={{hash="09c858b1",name="g_boxmag_LOD4"},{hash="8c9775a4",name="g_boxmag_LOD3"},{hash="19665829",name="g_boxmag_LOD2"},{hash="bcd6aac5",name="g_boxmag_LOD1"},{hash="7a16340e",name="g_boxmag"}}},
{kind="magazine",hash="b98f2b3d1bde24b0",path="content/fac_helldivers/equipment/attachment/magazine/grenade_launcher_ammo_frag",meshes={{hash="54c54fa5",name="g_grenade_launcher_ammo_frag_LOD4"},{hash="c9a2b190",name="g_grenade_launcher_ammo_frag_LOD3"},{hash="d5055b91",name="g_grenade_launcher_ammo_frag_LOD2"},{hash="ba367fb4",name="g_grenade_launcher_ammo_frag_LOD1"},{hash="c8e11f14",name="g_grenade_launcher_ammo_frag"}}},
{kind="magazine",hash="bdbefa6543a75942",path="content/fac_helldivers/equipment/attachment/magazine/marksmanrifle_standard_drake_magazine",meshes={{hash="0164397c",name="g_marksmanrifle_standard_drake_magazine_LOD4"},{hash="1a421ee1",name="g_marksmanrifle_standard_drake_magazine_LOD3"},{hash="3c22a353",name="g_marksmanrifle_standard_drake_magazine_LOD2"},{hash="d512195d",name="g_marksmanrifle_standard_drake_magazine_LOD1"},{hash="9bd1982e",name="g_marksmanrifle_standard_drake_magazine"}}},
{kind="magazine",hash="be0ac4e655b2e19f",path="content/fac_helldivers/equipment/attachment/magazine/faf_missile_launcher_helghast_magazine",meshes={{hash="eb325de4",name="g_magazine_LOD2"},{hash="be46a3ba",name="g_magazine_LOD1"},{hash="bfe13f3b",name="g_magazine"}}},
{kind="magazine",hash="be4590c2f615c441",path="content/fac_helldivers/equipment/attachment/magazine/smg_defender_standard_magazine",meshes={{hash="5557f119",name="g_smg_defender_standard_magazine_LOD2"},{hash="b8bba576",name="g_smg_defender_standard_magazine_LOD1"},{hash="a522140c",name="g_smg_defender_standard_magazine"}}},
{kind="magazine",hash="bfc3a108c853a738",path="content/fac_helldivers/equipment/attachment/magazine/laser_battery_small",meshes={{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="c245c696e80677ed",path="content/fac_helldivers/equipment/attachment/magazine/battle_rifle_standard_magazine",meshes={{hash="de498ce1",name="g_standard_magazine_LOD3"},{hash="a39cbfd2",name="g_standard_magazine_LOD2"},{hash="6c6f43ee",name="g_standard_magazine_LOD1"},{hash="5c5ff170",name="g_standard_magazine"}}},
{kind="magazine",hash="c61c59b6b987bc27",path="content/fac_helldivers/equipment/attachment/magazine/marksmanrifle_short_drake_magazine",meshes={{hash="c0c68961",name="g_marksmanrifle_short_drake_magazine_LOD4"},{hash="c1fb9308",name="g_marksmanrifle_short_drake_magazine_LOD3"},{hash="0b8e63cb",name="g_marksmanrifle_short_drake_magazine_LOD2"},{hash="c45694bf",name="g_marksmanrifle_short_drake_magazine_LOD1"},{hash="3163fe47",name="g_marksmanrifle_short_drake_magazine"}}},
{kind="magazine",hash="c891acf9e8dbda97",path="content/fac_helldivers/equipment/attachment/magazine/automatic_pistol_extended_magazine",meshes={{hash="9bf7538c",name="g_mag_extended_LOD2"},{hash="76693290",name="g_mag_extended_LOD1"},{hash="a96f7c1f",name="g_mag_extended"}}},
{kind="magazine",hash="cc4cd9593abb87be",path="content/fac_helldivers/equipment/attachment/magazine/pdw_standard_magazine",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="d44c25420aa3e2ff",path="content/fac_helldivers/equipment/attachment/magazine/laser_rifle_charge_magazine",meshes={{hash="1f607229",name="g_laser_rifle_charge_magazine_dmg_LOD4"},{hash="237b397f",name="g_laser_rifle_charge_magazine_dmg_LOD3"},{hash="3b8dd948",name="g_laser_rifle_charge_magazine_dmg_LOD2"},{hash="86d5c831",name="g_laser_rifle_charge_magazine_dmg_LOD1"},{hash="20f320c2",name="g_laser_rifle_charge_magazine_dmg"},{hash="b1af03b0",name="g_laser_rifle_charge_magazine_LOD4"},{hash="dc94ab0a",name="g_laser_rifle_charge_magazine_LOD3"},{hash="2509525e",name="g_laser_rifle_charge_magazine_LOD2"},{hash="942b59d3",name="g_laser_rifle_charge_magazine_LOD1"},{hash="f4379a9c",name="g_laser_rifle_charge_magazine"}}},
{kind="magazine",hash="d5cb9b5401b261f9",path="content/fac_helldivers/equipment/attachment/magazine/smg_flamer_cannister",meshes={{hash="ac1f56cf",name="g_smg_flamer_cannister_LOD1"},{hash="1401452b",name="g_smg_flamer_cannister"}}},
{kind="magazine",hash="db50297b40133d12",path="content/fac_helldivers/equipment/attachment/magazine/recoilless_grenade_standard",meshes={{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}}},
{kind="magazine",hash="dd8cbbac49f7c628",path="content/fac_helldivers/equipment/attachment/magazine/sniper_rifle_helghast_magazine",meshes={{hash="839f1a10",name="g_body_LOD2"},{hash="9f15b85a",name="g_body_LOD1"},{hash="4c3a8f75",name="g_body"}}},
{kind="magazine",hash="e3541de70b7ec1c0",path="content/fac_helldivers/equipment/attachment/magazine/laser_battery_medium",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="e4b63990d1feb4c3",path="content/fac_helldivers/equipment/attachment/magazine/laser_rifle_charge_extended_heatsink",meshes={{hash="28983699",name="g_laser_rifle_charge_magazine_large_dmg_LOD4"},{hash="772c9bd9",name="g_laser_rifle_charge_magazine_large_dmg_LOD3"},{hash="def3922d",name="g_laser_rifle_charge_magazine_large_dmg_LOD2"},{hash="cff202fb",name="g_laser_rifle_charge_magazine_large_dmg_LOD1"},{hash="2a31f707",name="g_laser_rifle_charge_magazine_large_dmg"},{hash="e34b20b3",name="g_laser_rifle_charge_magazine_large_LOD4"},{hash="3583ab48",name="g_laser_rifle_charge_magazine_large_LOD3"},{hash="890db86a",name="g_laser_rifle_charge_magazine_large_LOD2"},{hash="e72081f9",name="g_laser_rifle_charge_magazine_large_LOD1"},{hash="89f48903",name="g_laser_rifle_charge_magazine_large"}}},
{kind="magazine",hash="e53e4b0c20563d21",path="content/fac_helldivers/equipment/attachment/magazine/magazine_heatsink_revolver",meshes={{hash="1e78ec9a",name="g_magazine_heatsink_revolver"}}},
{kind="magazine",hash="e8de5e95b9635c21",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_drum_magazine",meshes={{hash="ac4fbba8",name="g_drummag_LOD2"},{hash="3b7bb6eb",name="g_drummag_LOD1"},{hash="b678aebe",name="g_drummag"}}},
{kind="magazine",hash="ee89d98cbe33e976",path="content/fac_helldivers/equipment/attachment/magazine/pdw_drum_magazine",meshes={{hash="d1c7aa6e",name="g_pdw_drum_magazine_LOD2"},{hash="1907bdfe",name="g_pdw_drum_magazine_LOD1"},{hash="3938589a",name="g_pdw_drum_magazine"}}},
{kind="magazine",hash="fa6c1158a93b8ec4",path="content/fac_helldivers/equipment/attachment/magazine/pdw_extended_magazine_pepper",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}},
{kind="magazine",hash="fc1f0a3b3fc97238",path="content/fac_helldivers/equipment/attachment/magazine/smart_pistol_magazine_standard",meshes={{hash="8465ad8e",name="g_smart_pistol_magazine_standard_LOD2"},{hash="8ea2c6e1",name="g_smart_pistol_magazine_standard_LOD1"},{hash="85a6f800",name="g_smart_pistol_magazine_standard"}}},
{kind="magazine",hash="fd3166233b23e5f1",path="content/fac_helldivers/equipment/attachment/magazine/assaultrifle_standard_magazine_legacy",meshes={{hash="8feee2c9",name="g_mag_LOD2"},{hash="8b9ee039",name="g_mag_LOD1"},{hash="2737dd24",name="g_mag"}}}
}

-- Render-only gear visibility. Resource catalogue and attachment evidence are
-- separate: catalogue membership alone never grants local ownership.
-- Render-only gear visibility. Resource catalogue and attachment evidence are
-- separate: catalogue membership alone never grants local ownership.
-- Render-only gear visibility. Resource catalogue and attachment evidence are
-- separate: catalogue membership alone never grants local ownership.
-- Optional clothing groups, verified offline names and three-joint ownership.
-- No numeric mesh enumeration or animation/weapon transforms.
D.armour_visibility=(function()
 local O={world=nil,parts={},seen={},frame={},owned={},cursor=1,dirty=true,failed=false}
 local specs={["07d9e8e5ae7da9e0"]={kind="legs",slot="leg_kit_l",meshes={"g_leg_l_kit","g_leg_l_kit_LOD1","g_leg_l_kit_LOD2"},nodes={"hips","l_thigh","l_knee"}},
["09c3f5fb28005099"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_female","g_legs_hips_kit_female_LOD1","g_legs_hips_kit_female_LOD2"},nodes={"boss","hips","l_thigh"}},
["0ce586c27e46f577"]={kind="legs",slot="leg_kit_r",meshes={"g_leg_r_kit","g_leg_r_kit_LOD1","g_leg_r_kit_LOD2"},nodes={"hips","r_thigh","r_knee"}},
["137d35fabc152cdf"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_female","g_legs_hips_kit_female_LOD1","g_legs_hips_kit_female_LOD2"},nodes={"hips","spine1","spine2"}},
["1b6a717a067d9fba"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_male","g_legs_hips_kit_male_LOD1","g_legs_hips_kit_male_LOD2"},nodes={"boss","hips","l_thigh"}},
["337dfdd8c7b5aaa5"]={kind="torso_kit",slot="hips_kit_1",meshes={"g_legs_hips_kit_1_female","g_legs_hips_kit_1_female_LOD1","g_legs_hips_kit_1_female_LOD2"},nodes={"hips","spine1","spine2"}},
["4ee9873b716b33ce"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_female","g_legs_hips_kit_female_LOD1","g_legs_hips_kit_female_LOD2"},nodes={"boss","hips","spine1"}},
["673aaffde8041263"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_male","g_legs_hips_kit_male_LOD1","g_legs_hips_kit_male_LOD2"},nodes={"boss","hips","spine1"}},
["8ecc77a7baf2d033"]={kind="torso_kit",slot="hips_kit",meshes={"g_legs_hips_kit_male","g_legs_hips_kit_male_LOD1","g_legs_hips_kit_male_LOD2"},nodes={"hips","spine1","spine2"}},
["9bd1d43a2847968a"]={kind="torso_kit",slot="hips_kit_1",meshes={"g_legs_hips_kit_1_male","g_legs_hips_kit_1_male_LOD1","g_legs_hips_kit_1_male_LOD2"},nodes={"hips","spine1","spine2"}},
["3aa870a470bf8f46"]={kind="torso_kit",slot="kit_1",meshes={"g_torso_kit_1_male_LOD2","g_torso_kit_1_male_LOD1","g_torso_kit_1_male"},nodes={"spine1","spine2","chest"}},
["71203be64081e059"]={kind="torso_kit",slot="kit_1",meshes={"g_torso_kit_1_female_LOD2","g_torso_kit_1_female_LOD1","g_torso_kit_1_female"},nodes={"spine1","spine2","chest"}},
["c1acc701824b5c65"]={kind="torso_kit",slot="hips_kit_1",meshes={"g_legs_hips_kit_1_male_LOD2","g_legs_hips_kit_1_male_LOD1","g_legs_hips_kit_1_male"},nodes={"spine1","spine2","chest"}},
["ef18d93cff931d6e"]={kind="torso_kit",slot="hips_kit_1",meshes={"g_legs_hips_kit_1_female_LOD2","g_legs_hips_kit_1_female_LOD1","g_legs_hips_kit_1_female"},nodes={"spine1","spine2","chest"}},
["00c3cdc49c9ec49a"]={kind="shoulders",slot="shoulder_r",meshes={"g_shoulder_r_female_LOD2","g_shoulder_r_female_LOD1","g_shoulder_r_female"},nodes={"r_clavicle","r_shoulder","r_shoulder_twist"}},
["01fba62031a1b766"]={kind="legs_under",slot="legs_under_r",meshes={"g_leg_undergarment_r_LOD2","g_leg_undergarment_r_LOD1","g_leg_undergarment_r"},nodes={"hips","r_thigh","r_knee"}},
["0b593bace7741493"]={kind="legs_under",slot="legs_under_l",meshes={"g_leg_undergarment_l_LOD2","g_leg_undergarment_l_LOD1","g_leg_undergarment_l"},nodes={"hips","l_thigh","l_knee"}},
["10f026a78c8b3faa"]={kind="body_armour",slot="torso",meshes={"g_torso_female_LOD2","g_torso_female_LOD1","g_torso_female"},nodes={"spine1","spine2","chest"}},
["1770177dd39fe545"]={kind="arm_armour",slot="arm_l",meshes={"g_arm_l_LOD2","g_arm_l_LOD1","g_arm_l"},nodes={"l_clavicle","l_shoulder","l_elbow"}},
["2fe4d041458bbb78"]={kind="hips_under",slot="hips_under",meshes={"g_legs_hips_undergarment_male_LOD2","g_legs_hips_undergarment_male_LOD1","g_legs_hips_undergarment_male"},nodes={"boss","hips","r_thigh"}},
["3c33cf10a26cbb3e"]={kind="cape",slot="cape",meshes={"g_medium_cape","g_medium_cape_simple_partial","g_medium_cape_simple"},nodes={"spine1","spine2","chest"}},
["42d0377a765934fa"]={kind="legs",slot="legs_r",meshes={"g_leg_r_LOD2","g_leg_r_LOD1","g_leg_r"},nodes={"hips","r_thigh","r_knee"}},
["431129a532d9f4e9"]={kind="shoulders",slot="shoulder_l",meshes={"g_shoulder_l_male_LOD2","g_shoulder_l_male_LOD1","g_shoulder_l_male"},nodes={"l_clavicle","l_shoulder","l_shoulder_twist"}},
["4ca4e63e7357d4b4"]={kind="arm_armour",slot="arm_r",meshes={"g_arm_r_LOD2","g_arm_r_LOD1","g_arm_r"},nodes={"r_clavicle","r_shoulder","r_elbow"}},
["4f8751204c1164d6"]={kind="hips",slot="hips",meshes={"g_legs_hips_female_LOD2","g_legs_hips_female_LOD1","g_legs_hips_female"},nodes={"boss","hips","r_thigh"}},
["59f12be4589fa7e0"]={kind="hips_under",slot="hips_under",meshes={"g_legs_hips_undergarment_female_LOD2","g_legs_hips_undergarment_female_LOD1","g_legs_hips_undergarment_female"},nodes={"boss","hips","r_thigh"}},
["60b1a9c45b619aa8"]={kind="body_armour",slot="torso",meshes={"g_torso_male_LOD2","g_torso_male_LOD1","g_torso_male"},nodes={"spine1","spine2","chest"}},
["6a5e6a35c0e737ca"]={kind="torso_kit",slot="kit",meshes={"g_torso_kit_male_LOD2","g_torso_kit_male_LOD1","g_torso_kit_male"},nodes={"spine1","spine2","chest"}},
["765d732996def801"]={kind="legs",slot="legs_l",meshes={"g_leg_l_LOD2","g_leg_l_LOD1","g_leg_l"},nodes={"hips","l_thigh","l_knee"}},
["c07d736a07f14c5f"]={kind="shoulders",slot="shoulder_r",meshes={"g_shoulder_r_male_LOD2","g_shoulder_r_male_LOD1","g_shoulder_r_male"},nodes={"r_clavicle","r_shoulder","r_shoulder_twist"}},
["daa2ad2647034436"]={kind="torso_kit",slot="kit",meshes={"g_torso_kit_female_LOD2","g_torso_kit_female_LOD1","g_torso_kit_female"},nodes={"spine1","spine2","chest"}},
["ea846ef460cc5ba0"]={kind="cape",slot="cape",meshes={"g_shock_trooper_cape_simple","g_shock_trooper_cape","g_shock_trooper_cape_simple_partial"},nodes={"spine1","spine2","chest"}},
["ebd33067cf99fed3"]={kind="shoulders",slot="shoulder_l",meshes={"g_shoulder_l_female_LOD2","g_shoulder_l_female_LOD1","g_shoulder_l_female"},nodes={"l_clavicle","l_shoulder","l_shoulder_twist"}},
["fd8b4473d4e5ee41"]={kind="hips",slot="hips",meshes={"g_legs_hips_male_LOD2","g_legs_hips_male_LOD1","g_legs_hips_male"},nodes={"boss","hips","r_thigh"}}}

 local ordered={};for _,v in pairs(specs)do ordered[#ordered+1]=v end
 table.sort(ordered,function(a,b)return a.meshes[1]<b.meshes[1]end)
 specs["37ea25f5388b8289"]=specs["1b6a717a067d9fba"]
 specs["49b71cdf27b3afb8"]=specs["07d9e8e5ae7da9e0"]
 specs["669a5433ac62a945"]=specs["1b6a717a067d9fba"]
 specs["7a748e6f9768d18f"]=specs["137d35fabc152cdf"]
 specs["92ecfc95830ea97e"]=specs["4ee9873b716b33ce"]
 specs["a91ba866f6e549ee"]=specs["0ce586c27e46f577"]
 specs["b14ff7f93ec6836d"]=specs["137d35fabc152cdf"]
 specs["b67d35ea17020a77"]=specs["8ecc77a7baf2d033"]
 specs["c479ff8154ff6f73"]=specs["1b6a717a067d9fba"]
 specs["d41786d8c87e14ad"]=specs["09c3f5fb28005099"]
 specs["df609078420f0304"]=specs["9bd1d43a2847968a"]
 specs["e314a6ccf2ca3d68"]=specs["337dfdd8c7b5aaa5"]
 specs["e62ce506eb451c3e"]=specs["0ce586c27e46f577"]
 specs["e7780710114975e4"]=specs["8ecc77a7baf2d033"]
 specs["eae8d3b48060f118"]=specs["09c3f5fb28005099"]
 specs["f55b414f840d6b9b"]=specs["09c3f5fb28005099"]
 specs["f6c30368ef4b02ef"]=specs["673aaffde8041263"]
 -- Offline-verified resource aliases: recognition only, never ownership.
 specs["001a106b352493d5"]=specs["765d732996def801"]
 specs["003a75639c694615"]=specs["4ca4e63e7357d4b4"]
 specs["003cc8a527711da5"]=specs["10f026a78c8b3faa"]
 specs["003d21b411d799d4"]=specs["60b1a9c45b619aa8"]
 specs["00a8b09bf2f697f7"]=specs["01fba62031a1b766"]
 specs["00a8fc8dccc89e26"]=specs["765d732996def801"]
 specs["00b63ce6d89d4622"]=specs["10f026a78c8b3faa"]
 specs["00bef1db5625f45f"]=specs["00c3cdc49c9ec49a"]
 specs["01144a44b65471bd"]=specs["42d0377a765934fa"]
 specs["0165616c2d36b9c9"]=specs["0b593bace7741493"]
 specs["01b741a724fd9bb3"]=specs["0b593bace7741493"]
 specs["0277fad1282423a6"]=specs["c07d736a07f14c5f"]
 specs["02ecb3e7587540bb"]=specs["1770177dd39fe545"]
 specs["0377ea04bcbd7319"]=specs["1770177dd39fe545"]
 specs["0387a158d04848f4"]=specs["fd8b4473d4e5ee41"]
 specs["03c18a25a3e03f4a"]=specs["01fba62031a1b766"]
 specs["03f2d04c41de5af3"]=specs["765d732996def801"]
 specs["04102c4322bd42e8"]=specs["765d732996def801"]
 specs["042592e43d4d977d"]=specs["1770177dd39fe545"]
 specs["046ef8f635d3b937"]=specs["10f026a78c8b3faa"]
 specs["056f9884e16bb315"]=specs["10f026a78c8b3faa"]
 specs["058b32a099aec1a3"]=specs["431129a532d9f4e9"]
 specs["0593d8e403c51bc2"]=specs["1770177dd39fe545"]
 specs["05a4e2072be08edc"]=specs["59f12be4589fa7e0"]
 specs["05c124648cbc653d"]=specs["ebd33067cf99fed3"]
 specs["066381644b09565c"]=specs["1770177dd39fe545"]
 specs["06b7cccc1641cac4"]=specs["01fba62031a1b766"]
 specs["06f38b0d9d35bc43"]=specs["431129a532d9f4e9"]
 specs["070d1585c4d46518"]=specs["daa2ad2647034436"]
 specs["070df80412814549"]=specs["42d0377a765934fa"]
 specs["072837478929b018"]=specs["59f12be4589fa7e0"]
 specs["075625f85e75da4c"]=specs["00c3cdc49c9ec49a"]
 specs["079f120e06e4380a"]=specs["431129a532d9f4e9"]
 specs["07b2590feb74c102"]=specs["fd8b4473d4e5ee41"]
 specs["07d9c4b2824dcc3d"]=specs["431129a532d9f4e9"]
 specs["07fe9ad17429dc6b"]=specs["10f026a78c8b3faa"]
 specs["080694e77eb97e77"]=specs["42d0377a765934fa"]
 specs["0818590763b962ba"]=specs["431129a532d9f4e9"]
 specs["088772986fca2b13"]=specs["10f026a78c8b3faa"]
 specs["089159bcfcbfc957"]=specs["ebd33067cf99fed3"]
 specs["08ab719baec067f7"]=specs["daa2ad2647034436"]
 specs["08b2ff70e43aa0b0"]=specs["daa2ad2647034436"]
 specs["09014f38ee60ff57"]=specs["10f026a78c8b3faa"]
 specs["09885888d1c5d458"]=specs["60b1a9c45b619aa8"]
 specs["09ad5784b873e58f"]=specs["10f026a78c8b3faa"]
 specs["09b8e52b4e9c05fa"]=specs["431129a532d9f4e9"]
 specs["09bcbb275118a1fa"]=specs["c07d736a07f14c5f"]
 specs["09c36357937a65b9"]=specs["01fba62031a1b766"]
 specs["09d44179e0528d7c"]=specs["765d732996def801"]
 specs["09ea3d883a2da875"]=specs["0b593bace7741493"]
 specs["0a09425da11544d7"]=specs["42d0377a765934fa"]
 specs["0a376e540af99f43"]=specs["4f8751204c1164d6"]
 specs["0a3eedb8fe575e56"]=specs["daa2ad2647034436"]
 specs["0a41b25800da105b"]=specs["0b593bace7741493"]
 specs["0a46c604dc806b61"]=specs["fd8b4473d4e5ee41"]
 specs["0aa3ca5dc86980d8"]=specs["4f8751204c1164d6"]
 specs["0acb439ebf63f7b5"]=specs["0b593bace7741493"]
 specs["0acba327027a749a"]=specs["ebd33067cf99fed3"]
 specs["0afab432313c039e"]=specs["c07d736a07f14c5f"]
 specs["0afe47221b85e48a"]=specs["42d0377a765934fa"]
 specs["0b1526b679d367cb"]=specs["4f8751204c1164d6"]
 specs["0bff00a00ecf5139"]=specs["59f12be4589fa7e0"]
 specs["0c32ab750a5c4870"]=specs["4ca4e63e7357d4b4"]
 specs["0c6dc061feccc250"]=specs["42d0377a765934fa"]
 specs["0c74e05811da7b90"]=specs["6a5e6a35c0e737ca"]
 specs["0c9fcdd668dfac56"]=specs["10f026a78c8b3faa"]
 specs["0ca3cf6ada8b1056"]=specs["60b1a9c45b619aa8"]
 specs["0d06c96c1662f8d5"]=specs["431129a532d9f4e9"]
 specs["0d62cc209546e733"]=specs["431129a532d9f4e9"]
 specs["0d7a124684049dd0"]=specs["10f026a78c8b3faa"]
 specs["0dad735ea3e3bf9a"]=specs["ebd33067cf99fed3"]
 specs["0de1151c9d7e5401"]=specs["c07d736a07f14c5f"]
 specs["0e1d73b067002574"]=specs["01fba62031a1b766"]
 specs["0e26f06370e010d9"]=specs["59f12be4589fa7e0"]
 specs["0e47659688158c46"]=specs["60b1a9c45b619aa8"]
 specs["0e5b96e224d51074"]=specs["01fba62031a1b766"]
 specs["0e762fa666dec837"]=specs["59f12be4589fa7e0"]
 specs["0ecc67e4bdea0cda"]=specs["fd8b4473d4e5ee41"]
 specs["0ed7f5717e4df15d"]=specs["4f8751204c1164d6"]
 specs["0edf3119007d3e55"]=specs["ebd33067cf99fed3"]
 specs["0f02e28d48b04428"]=specs["431129a532d9f4e9"]
 specs["0f4eea597bb6f9c6"]=specs["0b593bace7741493"]
 specs["0fbf63f07f72cd4d"]=specs["01fba62031a1b766"]
 specs["1060997fed6ca09a"]=specs["59f12be4589fa7e0"]
 specs["107564155e2f08e2"]=specs["431129a532d9f4e9"]
 specs["10f45e24672f7b2b"]=specs["0b593bace7741493"]
 specs["111f7923313311b9"]=specs["10f026a78c8b3faa"]
 specs["112fcce1fb731dd9"]=specs["60b1a9c45b619aa8"]
 specs["1142859c5bac1526"]=specs["ebd33067cf99fed3"]
 specs["114d24a4c31ef2aa"]=specs["fd8b4473d4e5ee41"]
 specs["11d1ce4a5cf0b125"]=specs["1b6a717a067d9fba"]
 specs["1202202bbfb7a58e"]=specs["765d732996def801"]
 specs["122b9e48c335d049"]=specs["1770177dd39fe545"]
 specs["1252d35ea5e80b1d"]=specs["10f026a78c8b3faa"]
 specs["126d33b362aa8b48"]=specs["765d732996def801"]
 specs["12b1b208ec1f5c1e"]=specs["0b593bace7741493"]
 specs["12bcd8d698f77643"]=specs["4ca4e63e7357d4b4"]
 specs["12dafca76516d519"]=specs["4ca4e63e7357d4b4"]
 specs["1329c04f95b3f6ab"]=specs["6a5e6a35c0e737ca"]
 specs["13396b8547994001"]=specs["60b1a9c45b619aa8"]
 specs["137557103b22b358"]=specs["60b1a9c45b619aa8"]
 specs["13e6305820a1c074"]=specs["60b1a9c45b619aa8"]
 specs["143a0d93d14d6587"]=specs["42d0377a765934fa"]
 specs["144d95c1500b73bc"]=specs["ebd33067cf99fed3"]
 specs["146d2915faaa9624"]=specs["00c3cdc49c9ec49a"]
 specs["1485247559d63d49"]=specs["431129a532d9f4e9"]
 specs["1498481c70f2896d"]=specs["ebd33067cf99fed3"]
 specs["14b2efc9334c885c"]=specs["4ca4e63e7357d4b4"]
 specs["14c1e5aaee0245d1"]=specs["1770177dd39fe545"]
 specs["157d9a770ff492f0"]=specs["1770177dd39fe545"]
 specs["1599344ea7c10370"]=specs["60b1a9c45b619aa8"]
 specs["1605c960b0e5e063"]=specs["c07d736a07f14c5f"]
 specs["1631fcb4875886a9"]=specs["c07d736a07f14c5f"]
 specs["169555b4a9e9c82e"]=specs["daa2ad2647034436"]
 specs["16a87c43805668c6"]=specs["00c3cdc49c9ec49a"]
 specs["16ceb85abeae626e"]=specs["59f12be4589fa7e0"]
 specs["17138a2c2db819e6"]=specs["59f12be4589fa7e0"]
 specs["174d1dceb75d16d4"]=specs["fd8b4473d4e5ee41"]
 specs["17da843a4908511e"]=specs["59f12be4589fa7e0"]
 specs["17dfc90976c3c382"]=specs["431129a532d9f4e9"]
 specs["17fe85960b6b290f"]=specs["01fba62031a1b766"]
 specs["183271a9d7fe06c3"]=specs["ebd33067cf99fed3"]
 specs["1877ddf586e56968"]=specs["01fba62031a1b766"]
 specs["18902007139a6060"]=specs["10f026a78c8b3faa"]
 specs["18aec9dbe56134fd"]=specs["2fe4d041458bbb78"]
 specs["18dbdd00f46d6243"]=specs["765d732996def801"]
 specs["18f4205a216e09c0"]=specs["c07d736a07f14c5f"]
 specs["190696037856ec43"]=specs["4ca4e63e7357d4b4"]
 specs["1935361d31abd418"]=specs["00c3cdc49c9ec49a"]
 specs["196f3ac33da523d5"]=specs["c07d736a07f14c5f"]
 specs["1a7140cfcc96af14"]=specs["00c3cdc49c9ec49a"]
 specs["1a9053f944788708"]=specs["2fe4d041458bbb78"]
 specs["1aa8302790848d00"]=specs["01fba62031a1b766"]
 specs["1ab1fdccc59f05da"]=specs["1770177dd39fe545"]
 specs["1ad891f2407e258e"]=specs["4ca4e63e7357d4b4"]
 specs["1af67fdf9de4cfd2"]=specs["60b1a9c45b619aa8"]
 specs["1b17a7582d9d9737"]=specs["765d732996def801"]
 specs["1b5ea8db146989b2"]=specs["4f8751204c1164d6"]
 specs["1bc879b949d574cf"]=specs["ebd33067cf99fed3"]
 specs["1bd67ccab7c43708"]=specs["6a5e6a35c0e737ca"]
 specs["1bf29edfd3037a24"]=specs["fd8b4473d4e5ee41"]
 specs["1c058e9048d4966c"]=specs["00c3cdc49c9ec49a"]
 specs["1c18647645f4d585"]=specs["01fba62031a1b766"]
 specs["1c3a11c22e95b653"]=specs["60b1a9c45b619aa8"]
 specs["1c619adf05c4532b"]=specs["4f8751204c1164d6"]
 specs["1ccf60368c982619"]=specs["431129a532d9f4e9"]
 specs["1cf789bec1dd57fa"]=specs["fd8b4473d4e5ee41"]
 specs["1d490c333759c8ea"]=specs["10f026a78c8b3faa"]
 specs["1d6ec18176f36b65"]=specs["ebd33067cf99fed3"]
 specs["1dbd06dad32610d0"]=specs["10f026a78c8b3faa"]
 specs["1dc399a14f675b2b"]=specs["2fe4d041458bbb78"]
 specs["1dd57b5c3eb97861"]=specs["10f026a78c8b3faa"]
 specs["1e1a1f36acd9632b"]=specs["1770177dd39fe545"]
 specs["1e25daeb99b1a917"]=specs["765d732996def801"]
 specs["1e3b1681c6540425"]=specs["431129a532d9f4e9"]
 specs["1e96b00418cb00a0"]=specs["ebd33067cf99fed3"]
 specs["1e9b81a81256512b"]=specs["10f026a78c8b3faa"]
 specs["1eac3eaac41cbccf"]=specs["c07d736a07f14c5f"]
 specs["1eb11e6e1644ef83"]=specs["c07d736a07f14c5f"]
 specs["1f18904009668f03"]=specs["daa2ad2647034436"]
 specs["1f5701003b6a2961"]=specs["ebd33067cf99fed3"]
 specs["1fa19b7c87fddbc2"]=specs["fd8b4473d4e5ee41"]
 specs["1fa2a64863715a25"]=specs["765d732996def801"]
 specs["1fbbe2de7f1a0eca"]=specs["ebd33067cf99fed3"]
 specs["1fc7b7c36f0b1674"]=specs["4f8751204c1164d6"]
 specs["1fd9455b846d683b"]=specs["00c3cdc49c9ec49a"]
 specs["209989e99f27f535"]=specs["71203be64081e059"]
 specs["20bbaa9dc9da5e42"]=specs["10f026a78c8b3faa"]
 specs["210fb2f60f8308ea"]=specs["fd8b4473d4e5ee41"]
 specs["2159d45015bcef28"]=specs["60b1a9c45b619aa8"]
 specs["217294fb31f583a9"]=specs["ebd33067cf99fed3"]
 specs["218c3935a336ccb1"]=specs["c07d736a07f14c5f"]
 specs["2196732026f46287"]=specs["01fba62031a1b766"]
 specs["21f05452c43a421f"]=specs["c07d736a07f14c5f"]
 specs["226dfb2e738ae56e"]=specs["42d0377a765934fa"]
 specs["2299a4d25b23f1a6"]=specs["59f12be4589fa7e0"]
 specs["22adc4839ecb10ff"]=specs["1770177dd39fe545"]
 specs["22c4d2c9cdb4001a"]=specs["c07d736a07f14c5f"]
 specs["2329be9f7d171db6"]=specs["4ca4e63e7357d4b4"]
 specs["236bcbfba3ec3221"]=specs["ebd33067cf99fed3"]
 specs["23e4dd4f4d8f396d"]=specs["10f026a78c8b3faa"]
 specs["23e69f264544620d"]=specs["10f026a78c8b3faa"]
 specs["24105347ebd202f4"]=specs["4f8751204c1164d6"]
 specs["241cc55475dabd20"]=specs["10f026a78c8b3faa"]
 specs["2438f1abb362382e"]=specs["765d732996def801"]
 specs["248d5a48307a6efb"]=specs["60b1a9c45b619aa8"]
 specs["24be1c8e486a5372"]=specs["ebd33067cf99fed3"]
 specs["24c769cadc21efa1"]=specs["ebd33067cf99fed3"]
 specs["24e4aae2b1c554ab"]=specs["4f8751204c1164d6"]
 specs["2518931d55cd6d3f"]=specs["60b1a9c45b619aa8"]
 specs["2533ed7d36854298"]=specs["c07d736a07f14c5f"]
 specs["2535d1a0ec34d5fc"]=specs["0b593bace7741493"]
 specs["2561cf7eaa414b22"]=specs["59f12be4589fa7e0"]
 specs["2598829bc4aca31d"]=specs["42d0377a765934fa"]
 specs["25dfce5819b808d4"]=specs["431129a532d9f4e9"]
 specs["2621b8e75b625aa9"]=specs["60b1a9c45b619aa8"]
 specs["2629fdbd87ce2b13"]=specs["59f12be4589fa7e0"]
 specs["26aae8b522a2c53d"]=specs["10f026a78c8b3faa"]
 specs["26c065a8b188577c"]=specs["0b593bace7741493"]
 specs["2705ff29046ea5cf"]=specs["6a5e6a35c0e737ca"]
 specs["271136a6336f2327"]=specs["2fe4d041458bbb78"]
 specs["27125b3bb9cf1aa1"]=specs["fd8b4473d4e5ee41"]
 specs["2728842cb94bee9b"]=specs["ebd33067cf99fed3"]
 specs["2751057a607f074b"]=specs["2fe4d041458bbb78"]
 specs["283126535e76c599"]=specs["10f026a78c8b3faa"]
 specs["2844ff78f911bd06"]=specs["2fe4d041458bbb78"]
 specs["285d8789aaadc5a5"]=specs["59f12be4589fa7e0"]
 specs["28e3c9b076bf75ed"]=specs["2fe4d041458bbb78"]
 specs["293d8135eb95873b"]=specs["00c3cdc49c9ec49a"]
 specs["29a22cece5427d2d"]=specs["4f8751204c1164d6"]
 specs["29b877b122acc704"]=specs["c07d736a07f14c5f"]
 specs["2a18613ccca0dab0"]=specs["60b1a9c45b619aa8"]
 specs["2a3b4ca39e35d328"]=specs["59f12be4589fa7e0"]
 specs["2aff4b88ca142398"]=specs["10f026a78c8b3faa"]
 specs["2b0070885b5f631a"]=specs["59f12be4589fa7e0"]
 specs["2b0835c0368eda69"]=specs["ebd33067cf99fed3"]
 specs["2b60a82b60accfc0"]=specs["60b1a9c45b619aa8"]
 specs["2b7598966411556f"]=specs["60b1a9c45b619aa8"]
 specs["2bb7807f5152fceb"]=specs["c07d736a07f14c5f"]
 specs["2bcee0cabdd012ed"]=specs["431129a532d9f4e9"]
 specs["2bd0e19936a8342d"]=specs["4ca4e63e7357d4b4"]
 specs["2bef87ad75905b26"]=specs["c07d736a07f14c5f"]
 specs["2c108a64263e56ce"]=specs["431129a532d9f4e9"]
 specs["2c2c432a5802eba3"]=specs["ebd33067cf99fed3"]
 specs["2c6d1c861ba99fe3"]=specs["4f8751204c1164d6"]
 specs["2c7bd95ecb60d419"]=specs["ebd33067cf99fed3"]
 specs["2ca550b03bdae48e"]=specs["0b593bace7741493"]
 specs["2cc2ca5623c20974"]=specs["01fba62031a1b766"]
 specs["2cf728487a240de5"]=specs["4f8751204c1164d6"]
 specs["2d188d42a0d689c1"]=specs["1770177dd39fe545"]
 specs["2d3304f71768092b"]=specs["ebd33067cf99fed3"]
 specs["2d570d016e191fd1"]=specs["c07d736a07f14c5f"]
 specs["2d84940ffc725c42"]=specs["431129a532d9f4e9"]
 specs["2d9ce590011788ac"]=specs["60b1a9c45b619aa8"]
 specs["2dda3adea5298f9e"]=specs["01fba62031a1b766"]
 specs["2de4b52b1453c152"]=specs["2fe4d041458bbb78"]
 specs["2e01ecdc85e23ed3"]=specs["01fba62031a1b766"]
 specs["2e4160319eb11740"]=specs["4ca4e63e7357d4b4"]
 specs["2e659ee6cb9c965e"]=specs["765d732996def801"]
 specs["2e6a253ab32ba222"]=specs["10f026a78c8b3faa"]
 specs["2e8180f029645b03"]=specs["c07d736a07f14c5f"]
 specs["2e86c47eb97e351d"]=specs["4f8751204c1164d6"]
 specs["2e8d6e315cdcf78e"]=specs["1770177dd39fe545"]
 specs["2e96beb8df711cd4"]=specs["0b593bace7741493"]
 specs["2ec9ecbd91f29291"]=specs["60b1a9c45b619aa8"]
 specs["2ed498d2fa7a0261"]=specs["1770177dd39fe545"]
 specs["2ee2ff3904f7e579"]=specs["60b1a9c45b619aa8"]
 specs["2f66b9373cb58485"]=specs["4f8751204c1164d6"]
 specs["2ff7704744c39c57"]=specs["4ca4e63e7357d4b4"]
 specs["30431c757836d842"]=specs["10f026a78c8b3faa"]
 specs["3043dcd6afd69b69"]=specs["1770177dd39fe545"]
 specs["307a30e47ffa7d2b"]=specs["ebd33067cf99fed3"]
 specs["30ccdb1fa9ea6e27"]=specs["10f026a78c8b3faa"]
 specs["30daa9df8555ff6c"]=specs["4ca4e63e7357d4b4"]
 specs["30ed7ee197f22c4d"]=specs["431129a532d9f4e9"]
 specs["312c88caefdf6f9c"]=specs["4ca4e63e7357d4b4"]
 specs["313a862b7104ea2e"]=specs["4f8751204c1164d6"]
 specs["3144a00dd6de18b6"]=specs["01fba62031a1b766"]
 specs["316c3f111d6fb9d3"]=specs["2fe4d041458bbb78"]
 specs["31734aa487503a89"]=specs["42d0377a765934fa"]
 specs["319cc4ec7f174719"]=specs["60b1a9c45b619aa8"]
 specs["3205f0cf736de942"]=specs["60b1a9c45b619aa8"]
 specs["3215fd46bb3be910"]=specs["59f12be4589fa7e0"]
 specs["321b1a3765055324"]=specs["c07d736a07f14c5f"]
 specs["322a9a41c3477441"]=specs["42d0377a765934fa"]
 specs["32300bca4a401cfd"]=specs["4f8751204c1164d6"]
 specs["327f242f327a33bd"]=specs["59f12be4589fa7e0"]
 specs["330d846c1a93fa1e"]=specs["4ca4e63e7357d4b4"]
 specs["33df02f85d2a37c3"]=specs["1770177dd39fe545"]
 specs["33eb37d1b44ea868"]=specs["10f026a78c8b3faa"]
 specs["33f67bdedff4b04e"]=specs["fd8b4473d4e5ee41"]
 specs["34150b5c668991c8"]=specs["4ca4e63e7357d4b4"]
 specs["341d9af932c123be"]=specs["42d0377a765934fa"]
 specs["34314d6ade71e9ab"]=specs["0b593bace7741493"]
 specs["3469d2c00eefa9f8"]=specs["00c3cdc49c9ec49a"]
 specs["3469f2a6aa3d57af"]=specs["4f8751204c1164d6"]
 specs["3488902a967b712a"]=specs["4f8751204c1164d6"]
 specs["34a40a5ae7a392ba"]=specs["59f12be4589fa7e0"]
 specs["34bebf638031371a"]=specs["ebd33067cf99fed3"]
 specs["354423b788602402"]=specs["10f026a78c8b3faa"]
 specs["355b002ae44a9c2f"]=specs["c07d736a07f14c5f"]
 specs["355f3e043ae79114"]=specs["4ca4e63e7357d4b4"]
 specs["356eb2a710e33523"]=specs["1770177dd39fe545"]
 specs["35a9159a5bbfb4ad"]=specs["4f8751204c1164d6"]
 specs["36424fb957f945c7"]=specs["1770177dd39fe545"]
 specs["364f972db1489ed2"]=specs["60b1a9c45b619aa8"]
 specs["3667e5ce0ce3aa2e"]=specs["00c3cdc49c9ec49a"]
 specs["3724e7ad2f90ebdd"]=specs["2fe4d041458bbb78"]
 specs["373040e111845a56"]=specs["431129a532d9f4e9"]
 specs["37469e94e7389d1f"]=specs["0b593bace7741493"]
 specs["37585311aea1d12e"]=specs["fd8b4473d4e5ee41"]
 specs["37d0a8598d125564"]=specs["60b1a9c45b619aa8"]
 specs["37dea2fa2be07685"]=specs["59f12be4589fa7e0"]
 specs["37ea25f5388b8289"]=specs["1b6a717a067d9fba"]
 specs["37f954a7b8b05d3e"]=specs["431129a532d9f4e9"]
 specs["38099f47ce1cc5d2"]=specs["4ca4e63e7357d4b4"]
 specs["382c0939d19c0e49"]=specs["60b1a9c45b619aa8"]
 specs["391286297688ddc2"]=specs["1770177dd39fe545"]
 specs["39351815ce5b90d0"]=specs["42d0377a765934fa"]
 specs["397b73e5de6bca7f"]=specs["60b1a9c45b619aa8"]
 specs["3a1d79eb4636031f"]=specs["00c3cdc49c9ec49a"]
 specs["3a5f38d8ca6c2c50"]=specs["1770177dd39fe545"]
 specs["3a91f5a56da3201e"]=specs["c07d736a07f14c5f"]
 specs["3ac997c66752ac20"]=specs["0b593bace7741493"]
 specs["3ada3447bfd81059"]=specs["42d0377a765934fa"]
 specs["3ae9c2598e913780"]=specs["10f026a78c8b3faa"]
 specs["3b6f30c4072e6e35"]=specs["431129a532d9f4e9"]
 specs["3b913ad76446da76"]=specs["42d0377a765934fa"]
 specs["3bae7995707e30fb"]=specs["6a5e6a35c0e737ca"]
 specs["3bdfa900f32cd83f"]=specs["10f026a78c8b3faa"]
 specs["3be6ebfaf8bd94d6"]=specs["c07d736a07f14c5f"]
 specs["3c09e08493ee44b8"]=specs["10f026a78c8b3faa"]
 specs["3c92e0613368484a"]=specs["431129a532d9f4e9"]
 specs["3d2286b17a6f8ccb"]=specs["10f026a78c8b3faa"]
 specs["3d31a068ededa497"]=specs["c07d736a07f14c5f"]
 specs["3d4d42125cb2096d"]=specs["01fba62031a1b766"]
 specs["3dbf1375073a8bef"]=specs["431129a532d9f4e9"]
 specs["3e615e0fb6334cc6"]=specs["c07d736a07f14c5f"]
 specs["3e80885f68cc78e4"]=specs["765d732996def801"]
 specs["3ebfc76341e98f39"]=specs["765d732996def801"]
 specs["3ef6c21219da3d9a"]=specs["60b1a9c45b619aa8"]
 specs["3f0746ece324cb36"]=specs["60b1a9c45b619aa8"]
 specs["3f95efdd835901d2"]=specs["59f12be4589fa7e0"]
 specs["3ff76def26763cea"]=specs["0b593bace7741493"]
 specs["4009b9a62b03b0af"]=specs["431129a532d9f4e9"]
 specs["40189ccbd00bbed1"]=specs["10f026a78c8b3faa"]
 specs["4028461f9d19a666"]=specs["59f12be4589fa7e0"]
 specs["409ff566f082fe82"]=specs["2fe4d041458bbb78"]
 specs["40a8527dbff810d0"]=specs["4ca4e63e7357d4b4"]
 specs["40b23d9faeb7f3da"]=specs["765d732996def801"]
 specs["40bbbcf32b3592e8"]=specs["c07d736a07f14c5f"]
 specs["40c2c1507a97529b"]=specs["2fe4d041458bbb78"]
 specs["40f83305d6e7be57"]=specs["42d0377a765934fa"]
 specs["41085162a7ab8e90"]=specs["431129a532d9f4e9"]
 specs["41610376f01ec490"]=specs["10f026a78c8b3faa"]
 specs["416b2a1649c6cc83"]=specs["c07d736a07f14c5f"]
 specs["4179e056fc486a22"]=specs["0b593bace7741493"]
 specs["4185f04a2dd2fa90"]=specs["fd8b4473d4e5ee41"]
 specs["418b4fb786159bac"]=specs["59f12be4589fa7e0"]
 specs["41cce3f64f2eaf3a"]=specs["431129a532d9f4e9"]
 specs["41fb972b82d4cd2d"]=specs["60b1a9c45b619aa8"]
 specs["424143c543636a11"]=specs["431129a532d9f4e9"]
 specs["4249a344a5268033"]=specs["10f026a78c8b3faa"]
 specs["4265d4c0557d4aa7"]=specs["00c3cdc49c9ec49a"]
 specs["42b0d61df1cf4057"]=specs["daa2ad2647034436"]
 specs["42bb87692b0b7467"]=specs["0b593bace7741493"]
 specs["42da76076c543d13"]=specs["daa2ad2647034436"]
 specs["4329d669d21337c9"]=specs["10f026a78c8b3faa"]
 specs["432bac78601343ba"]=specs["2fe4d041458bbb78"]
 specs["434380e7cf8ac394"]=specs["431129a532d9f4e9"]
 specs["435594590fda10a3"]=specs["4f8751204c1164d6"]
 specs["4371025eefd52e24"]=specs["59f12be4589fa7e0"]
 specs["43b1db6f7e56d3c0"]=specs["60b1a9c45b619aa8"]
 specs["43b9c8ec68c59bb0"]=specs["2fe4d041458bbb78"]
 specs["441aaa4d6094867e"]=specs["0b593bace7741493"]
 specs["44520e1bccdfe704"]=specs["c07d736a07f14c5f"]
 specs["447c2e70ce1d4a95"]=specs["60b1a9c45b619aa8"]
 specs["44af269e58286520"]=specs["765d732996def801"]
 specs["45391d5865ef1c2f"]=specs["0b593bace7741493"]
 specs["453b56313057297a"]=specs["fd8b4473d4e5ee41"]
 specs["45455140b614a25e"]=specs["1770177dd39fe545"]
 specs["4558b2acdc67515d"]=specs["42d0377a765934fa"]
 specs["4561ae276b173e47"]=specs["60b1a9c45b619aa8"]
 specs["4599362e2b6853ea"]=specs["10f026a78c8b3faa"]
 specs["45d79d84b8933a7f"]=specs["2fe4d041458bbb78"]
 specs["460197fb1fd49e55"]=specs["00c3cdc49c9ec49a"]
 specs["4618b2c9eb176c91"]=specs["1770177dd39fe545"]
 specs["46400d8ab3c1849e"]=specs["42d0377a765934fa"]
 specs["4656d8d162b3884a"]=specs["1770177dd39fe545"]
 specs["4657ff23dbc0398a"]=specs["c07d736a07f14c5f"]
 specs["468790732c577bc8"]=specs["10f026a78c8b3faa"]
 specs["46b8a949cf73b938"]=specs["c07d736a07f14c5f"]
 specs["46ca07b73e5f5713"]=specs["fd8b4473d4e5ee41"]
 specs["46f034c85208eeb0"]=specs["01fba62031a1b766"]
 specs["46ffe359cbc5c7ab"]=specs["59f12be4589fa7e0"]
 specs["470d097b20872a12"]=specs["2fe4d041458bbb78"]
 specs["471f509caa49ece7"]=specs["c07d736a07f14c5f"]
 specs["47d081751abb4567"]=specs["01fba62031a1b766"]
 specs["484592a195e25e29"]=specs["fd8b4473d4e5ee41"]
 specs["48ae2b17258e728d"]=specs["1770177dd39fe545"]
 specs["48badd0d0ac1d989"]=specs["10f026a78c8b3faa"]
 specs["49022333934f558f"]=specs["60b1a9c45b619aa8"]
 specs["4911bfeb4727e95b"]=specs["42d0377a765934fa"]
 specs["491d98a9c86fa791"]=specs["42d0377a765934fa"]
 specs["4928815329d9d5fe"]=specs["42d0377a765934fa"]
 specs["4972579cf090e0d2"]=specs["60b1a9c45b619aa8"]
 specs["49b71cdf27b3afb8"]=specs["07d9e8e5ae7da9e0"]
 specs["49c3b6a9e0367370"]=specs["59f12be4589fa7e0"]
 specs["49c60c5b5bb43475"]=specs["ebd33067cf99fed3"]
 specs["4a06cccbe0288577"]=specs["c07d736a07f14c5f"]
 specs["4a1cea4584c8349d"]=specs["c07d736a07f14c5f"]
 specs["4a1de6a0d1ffc6a7"]=specs["765d732996def801"]
 specs["4a2023061dc5feb2"]=specs["59f12be4589fa7e0"]
 specs["4a74dcc2bb218501"]=specs["59f12be4589fa7e0"]
 specs["4ab32a80acfd8efb"]=specs["60b1a9c45b619aa8"]
 specs["4ad94080d720d394"]=specs["60b1a9c45b619aa8"]
 specs["4af7e6656da96318"]=specs["fd8b4473d4e5ee41"]
 specs["4afd88a7de1b2706"]=specs["3aa870a470bf8f46"]
 specs["4b330e182efa97d7"]=specs["765d732996def801"]
 specs["4b6a0cd8e407ca3e"]=specs["ebd33067cf99fed3"]
 specs["4b7407afd5e9a43e"]=specs["00c3cdc49c9ec49a"]
 specs["4b98ae557fe6b624"]=specs["c07d736a07f14c5f"]
 specs["4bd825fab1b48606"]=specs["59f12be4589fa7e0"]
 specs["4beb1d7ed20cfbb8"]=specs["fd8b4473d4e5ee41"]
 specs["4bf6886e367482a8"]=specs["42d0377a765934fa"]
 specs["4c51daf069465229"]=specs["0b593bace7741493"]
 specs["4c7fd423d2011e0c"]=specs["2fe4d041458bbb78"]
 specs["4cf51b14a1a4fd16"]=specs["0b593bace7741493"]
 specs["4d1f4de6eaf77c47"]=specs["4ca4e63e7357d4b4"]
 specs["4d2f00b6c4929f00"]=specs["fd8b4473d4e5ee41"]
 specs["4d4bd9cb526ff73c"]=specs["3aa870a470bf8f46"]
 specs["4e198977a503c3ad"]=specs["2fe4d041458bbb78"]
 specs["4e28cada328d5b84"]=specs["765d732996def801"]
 specs["4e42f9165239b7d9"]=specs["59f12be4589fa7e0"]
 specs["4f444a89fb17b032"]=specs["c07d736a07f14c5f"]
 specs["4f455e310c62dff9"]=specs["4f8751204c1164d6"]
 specs["4f6028a08e0f5cbd"]=specs["1770177dd39fe545"]
 specs["4f776caa37ef89a3"]=specs["431129a532d9f4e9"]
 specs["4f7ee659f49638c5"]=specs["00c3cdc49c9ec49a"]
 specs["4fc6bfe05b8e6413"]=specs["fd8b4473d4e5ee41"]
 specs["5017a92b755e2e66"]=specs["c07d736a07f14c5f"]
 specs["509f7b792537395b"]=specs["ebd33067cf99fed3"]
 specs["511ff9dd9b030538"]=specs["431129a532d9f4e9"]
 specs["512399e005614901"]=specs["1770177dd39fe545"]
 specs["513c1c12025a2e08"]=specs["2fe4d041458bbb78"]
 specs["514037a431f9b7c3"]=specs["01fba62031a1b766"]
 specs["51bebdd0bfbaaeee"]=specs["1770177dd39fe545"]
 specs["51e5214eae73d316"]=specs["765d732996def801"]
 specs["52637697b48e0b14"]=specs["42d0377a765934fa"]
 specs["52a95970a6ae54b9"]=specs["2fe4d041458bbb78"]
 specs["52d143d9d2220b23"]=specs["60b1a9c45b619aa8"]
 specs["52d287035ca54f97"]=specs["fd8b4473d4e5ee41"]
 specs["5355614b1ba93f5f"]=specs["00c3cdc49c9ec49a"]
 specs["535edb04e8553c38"]=specs["ebd33067cf99fed3"]
 specs["536b318ebe3e755a"]=specs["431129a532d9f4e9"]
 specs["537665dfeedd9779"]=specs["2fe4d041458bbb78"]
 specs["538322c5b78287a9"]=specs["10f026a78c8b3faa"]
 specs["53d3b2302bf7bc85"]=specs["42d0377a765934fa"]
 specs["5404206bd2dbadf4"]=specs["431129a532d9f4e9"]
 specs["54521e208467d771"]=specs["431129a532d9f4e9"]
 specs["545d8b5b8e18a938"]=specs["01fba62031a1b766"]
 specs["54831952234fea57"]=specs["4f8751204c1164d6"]
 specs["54902547332d3624"]=specs["fd8b4473d4e5ee41"]
 specs["54ad12df7bf8fb48"]=specs["2fe4d041458bbb78"]
 specs["54da1f20d5a4602c"]=specs["431129a532d9f4e9"]
 specs["54f0a3475a85ca1b"]=specs["42d0377a765934fa"]
 specs["54f3407390fd2894"]=specs["01fba62031a1b766"]
 specs["55009b55ba812beb"]=specs["71203be64081e059"]
 specs["5532463c6d78abad"]=specs["42d0377a765934fa"]
 specs["553f6a4fcbee101c"]=specs["431129a532d9f4e9"]
 specs["558d27b61558676a"]=specs["0b593bace7741493"]
 specs["558d5261915943b8"]=specs["42d0377a765934fa"]
 specs["55a1d2718bd6c20f"]=specs["00c3cdc49c9ec49a"]
 specs["561e6e3014c6bceb"]=specs["59f12be4589fa7e0"]
 specs["5638ca31b1bbf705"]=specs["10f026a78c8b3faa"]
 specs["56582d7804a107bc"]=specs["431129a532d9f4e9"]
 specs["566f514fb9e9864d"]=specs["10f026a78c8b3faa"]
 specs["568a3f08aaf00294"]=specs["ebd33067cf99fed3"]
 specs["572650ed5c6665cb"]=specs["4f8751204c1164d6"]
 specs["5753932a6d8c0dca"]=specs["0b593bace7741493"]
 specs["57b443803961ad12"]=specs["fd8b4473d4e5ee41"]
 specs["57cd061248f96e62"]=specs["ebd33067cf99fed3"]
 specs["58bcd7e50a12e436"]=specs["c07d736a07f14c5f"]
 specs["58cc0557d0216a93"]=specs["1770177dd39fe545"]
 specs["58d759585402bd2e"]=specs["42d0377a765934fa"]
 specs["590d30736e66432c"]=specs["4ca4e63e7357d4b4"]
 specs["593a2a0d7099aef8"]=specs["431129a532d9f4e9"]
 specs["593c02cba18d39ee"]=specs["fd8b4473d4e5ee41"]
 specs["5956e086dcc59300"]=specs["42d0377a765934fa"]
 specs["5968b69d6854889c"]=specs["0b593bace7741493"]
 specs["596a7eb1835da1a3"]=specs["42d0377a765934fa"]
 specs["5979028926c4c938"]=specs["60b1a9c45b619aa8"]
 specs["59bf0b13f99a6587"]=specs["2fe4d041458bbb78"]
 specs["59e66240d90fa681"]=specs["60b1a9c45b619aa8"]
 specs["5a0ecf345ed340fc"]=specs["ebd33067cf99fed3"]
 specs["5a1151257d1aa2c7"]=specs["4f8751204c1164d6"]
 specs["5a1ae53b512d30fa"]=specs["2fe4d041458bbb78"]
 specs["5a6301820aaaf66b"]=specs["765d732996def801"]
 specs["5a712d6ed5339088"]=specs["00c3cdc49c9ec49a"]
 specs["5a8683776201ca80"]=specs["10f026a78c8b3faa"]
 specs["5ade28b770d44f2f"]=specs["ebd33067cf99fed3"]
 specs["5b9e622f3d345bc2"]=specs["c07d736a07f14c5f"]
 specs["5bc3487893b86c7c"]=specs["431129a532d9f4e9"]
 specs["5bf3f4d3c3e62720"]=specs["c07d736a07f14c5f"]
 specs["5bf9f8e35dbb43c9"]=specs["765d732996def801"]
 specs["5c0eaedefa81dcc2"]=specs["4ca4e63e7357d4b4"]
 specs["5c457f085c237a34"]=specs["ebd33067cf99fed3"]
 specs["5c56aba9f8979f90"]=specs["4ca4e63e7357d4b4"]
 specs["5c60e80a94d69f1d"]=specs["10f026a78c8b3faa"]
 specs["5c9d044ef0f869ab"]=specs["00c3cdc49c9ec49a"]
 specs["5cb6bdef8ea0d927"]=specs["c07d736a07f14c5f"]
 specs["5d031fc5a112c740"]=specs["60b1a9c45b619aa8"]
 specs["5de0cf947d0e6520"]=specs["60b1a9c45b619aa8"]
 specs["5df4b58ad38d7a70"]=specs["60b1a9c45b619aa8"]
 specs["5e95cb76334cfe40"]=specs["431129a532d9f4e9"]
 specs["5ec283dc894d0ee0"]=specs["10f026a78c8b3faa"]
 specs["5f6b949357aafffc"]=specs["59f12be4589fa7e0"]
 specs["5f84d34a98829901"]=specs["10f026a78c8b3faa"]
 specs["5fbaad85fe2fc9cc"]=specs["c07d736a07f14c5f"]
 specs["5fc6924615f8f86c"]=specs["0b593bace7741493"]
 specs["5ffc562b177e266d"]=specs["ebd33067cf99fed3"]
 specs["60252d8fe855d8ba"]=specs["431129a532d9f4e9"]
 specs["602c4a614d595850"]=specs["59f12be4589fa7e0"]
 specs["60486aba7e35ddef"]=specs["ebd33067cf99fed3"]
 specs["6049c7e620933f25"]=specs["42d0377a765934fa"]
 specs["60725ff2cbdaa8f1"]=specs["c07d736a07f14c5f"]
 specs["6072e8f2dde93b9c"]=specs["60b1a9c45b619aa8"]
 specs["608fe93ecd7e6e7e"]=specs["1770177dd39fe545"]
 specs["60fe617475d84a7f"]=specs["42d0377a765934fa"]
 specs["61423c2719680606"]=specs["00c3cdc49c9ec49a"]
 specs["616c4348fc923b54"]=specs["59f12be4589fa7e0"]
 specs["619253c08af8dfdf"]=specs["431129a532d9f4e9"]
 specs["61a0626e517691c0"]=specs["10f026a78c8b3faa"]
 specs["61fff9694a0512e1"]=specs["01fba62031a1b766"]
 specs["620f7dcb7f6cd8f2"]=specs["0b593bace7741493"]
 specs["62159622b3ed9438"]=specs["60b1a9c45b619aa8"]
 specs["621e504bf1099345"]=specs["ebd33067cf99fed3"]
 specs["623c5fd06db8c39f"]=specs["4f8751204c1164d6"]
 specs["625fda1c9079722c"]=specs["60b1a9c45b619aa8"]
 specs["62cee1f67a42cb2f"]=specs["431129a532d9f4e9"]
 specs["62e0eba9d3b034f9"]=specs["4ca4e63e7357d4b4"]
 specs["62eb4299a0decc5d"]=specs["c07d736a07f14c5f"]
 specs["62f71971eb97a4ba"]=specs["59f12be4589fa7e0"]
 specs["6314cdd330eb03a1"]=specs["2fe4d041458bbb78"]
 specs["63361858493aed47"]=specs["765d732996def801"]
 specs["6354e9ecae9125fa"]=specs["0b593bace7741493"]
 specs["6379700ea121a489"]=specs["4f8751204c1164d6"]
 specs["6389d2d21c4eb454"]=specs["00c3cdc49c9ec49a"]
 specs["639ac69bc9a4f02b"]=specs["765d732996def801"]
 specs["63a9347dd3edbb79"]=specs["0b593bace7741493"]
 specs["63bd6688a83bb0b9"]=specs["01fba62031a1b766"]
 specs["63f4ef572404c7d2"]=specs["01fba62031a1b766"]
 specs["6429737a970fcada"]=specs["60b1a9c45b619aa8"]
 specs["644aabedaa772162"]=specs["00c3cdc49c9ec49a"]
 specs["6492b12172ae8199"]=specs["01fba62031a1b766"]
 specs["64a71fbe6ef75b80"]=specs["1770177dd39fe545"]
 specs["64cf3c347ea64880"]=specs["01fba62031a1b766"]
 specs["6533a416930570a5"]=specs["00c3cdc49c9ec49a"]
 specs["65885d14c2e19829"]=specs["4ca4e63e7357d4b4"]
 specs["65c7f7d7314df5d0"]=specs["59f12be4589fa7e0"]
 specs["65f43e7474c64143"]=specs["60b1a9c45b619aa8"]
 specs["6679191cbd1e96e7"]=specs["ebd33067cf99fed3"]
 specs["669a5433ac62a945"]=specs["1b6a717a067d9fba"]
 specs["66bcc728a3c4bad2"]=specs["00c3cdc49c9ec49a"]
 specs["66c1cc03160a2c24"]=specs["0b593bace7741493"]
 specs["66ea63f540e5c234"]=specs["3aa870a470bf8f46"]
 specs["6736fabb9c84b0b8"]=specs["42d0377a765934fa"]
 specs["6768006d16a729e4"]=specs["59f12be4589fa7e0"]
 specs["67abcb688c2d3e3a"]=specs["59f12be4589fa7e0"]
 specs["689396fdd9841801"]=specs["765d732996def801"]
 specs["68b79e79cb027b3a"]=specs["ebd33067cf99fed3"]
 specs["68df02b213d870f9"]=specs["60b1a9c45b619aa8"]
 specs["69196f3313650d25"]=specs["fd8b4473d4e5ee41"]
 specs["6973c5668a48e3e0"]=specs["60b1a9c45b619aa8"]
 specs["69840b2fcbf0cf9f"]=specs["ebd33067cf99fed3"]
 specs["698da2bd78a2ea3a"]=specs["ebd33067cf99fed3"]
 specs["69ad165d13a46ff1"]=specs["4f8751204c1164d6"]
 specs["69e01d244a7de939"]=specs["4f8751204c1164d6"]
 specs["69e09811f3a5de55"]=specs["fd8b4473d4e5ee41"]
 specs["69f923760526d240"]=specs["0b593bace7741493"]
 specs["6a10a5482c758459"]=specs["60b1a9c45b619aa8"]
 specs["6a5c998c61294627"]=specs["59f12be4589fa7e0"]
 specs["6ad1ec7d2050760a"]=specs["ebd33067cf99fed3"]
 specs["6aea36b68356e2f9"]=specs["10f026a78c8b3faa"]
 specs["6b0c0aa978c3b493"]=specs["ebd33067cf99fed3"]
 specs["6b0d148090f6b52f"]=specs["c07d736a07f14c5f"]
 specs["6b64e0a056e49294"]=specs["60b1a9c45b619aa8"]
 specs["6b826d06ab7af07c"]=specs["60b1a9c45b619aa8"]
 specs["6b96e7f6474a9f4f"]=specs["0b593bace7741493"]
 specs["6bc87ed4024b4084"]=specs["10f026a78c8b3faa"]
 specs["6bfd85bc57cbfae7"]=specs["00c3cdc49c9ec49a"]
 specs["6c3000530d68a8c8"]=specs["2fe4d041458bbb78"]
 specs["6cb11cfcdb739de6"]=specs["fd8b4473d4e5ee41"]
 specs["6cbe4f413945c57e"]=specs["431129a532d9f4e9"]
 specs["6cf0c933f89d2c61"]=specs["01fba62031a1b766"]
 specs["6f2a7b35937723e3"]=specs["10f026a78c8b3faa"]
 specs["6fa23f8534514bff"]=specs["4f8751204c1164d6"]
 specs["6fcd6dc527c89919"]=specs["ebd33067cf99fed3"]
 specs["6ff15acc991e8a9a"]=specs["60b1a9c45b619aa8"]
 specs["701f843a6a2d4d65"]=specs["42d0377a765934fa"]
 specs["70a12c2f96622ab3"]=specs["0b593bace7741493"]
 specs["70c9625e5df6cdc5"]=specs["c07d736a07f14c5f"]
 specs["70e7fbb31e1d0b37"]=specs["42d0377a765934fa"]
 specs["7106119e06359217"]=specs["42d0377a765934fa"]
 specs["71c215eefe7ff5ce"]=specs["10f026a78c8b3faa"]
 specs["72058137bebacebd"]=specs["60b1a9c45b619aa8"]
 specs["723a3f4493ecf50e"]=specs["2fe4d041458bbb78"]
 specs["724b25aca7f42cb0"]=specs["2fe4d041458bbb78"]
 specs["725cd2d4ea5b71f9"]=specs["c07d736a07f14c5f"]
 specs["7282a9d09e99a948"]=specs["00c3cdc49c9ec49a"]
 specs["72e13525e3216097"]=specs["4f8751204c1164d6"]
 specs["72f4fba7b1745a62"]=specs["01fba62031a1b766"]
 specs["7305fdf48136c05c"]=specs["42d0377a765934fa"]
 specs["731cf4ec8c1f9420"]=specs["59f12be4589fa7e0"]
 specs["7352d1dcc74de764"]=specs["0b593bace7741493"]
 specs["7354a5ae1106229e"]=specs["431129a532d9f4e9"]
 specs["7366a618759a8f8b"]=specs["ebd33067cf99fed3"]
 specs["739035a4c4c89286"]=specs["10f026a78c8b3faa"]
 specs["740f4d6f62ccb003"]=specs["10f026a78c8b3faa"]
 specs["74b2e79c1c5af767"]=specs["765d732996def801"]
 specs["7514090fa90da6f0"]=specs["4ca4e63e7357d4b4"]
 specs["752aaf635bc58c1b"]=specs["59f12be4589fa7e0"]
 specs["75548295338b975a"]=specs["42d0377a765934fa"]
 specs["75548494601c1e3f"]=specs["2fe4d041458bbb78"]
 specs["755f0bcd4d36a76d"]=specs["431129a532d9f4e9"]
 specs["75c5e56949cfe382"]=specs["59f12be4589fa7e0"]
 specs["75c68a4cb0d5e036"]=specs["ebd33067cf99fed3"]
 specs["75ce3cfa181bb04c"]=specs["10f026a78c8b3faa"]
 specs["7604826c8c96a881"]=specs["fd8b4473d4e5ee41"]
 specs["76839fa34029dbd7"]=specs["10f026a78c8b3faa"]
 specs["76af838a705b98cf"]=specs["0b593bace7741493"]
 specs["76cd3ef204c26bc2"]=specs["4ca4e63e7357d4b4"]
 specs["76d0abc840a9e32d"]=specs["01fba62031a1b766"]
 specs["770b466034a04cd6"]=specs["ebd33067cf99fed3"]
 specs["773c2cc58277f044"]=specs["10f026a78c8b3faa"]
 specs["77428053981ae67f"]=specs["fd8b4473d4e5ee41"]
 specs["77bdf58afc8da9f5"]=specs["10f026a78c8b3faa"]
 specs["7857616d00f862c6"]=specs["60b1a9c45b619aa8"]
 specs["78653ec60f3362dc"]=specs["6a5e6a35c0e737ca"]
 specs["78d8a09a40c5f83c"]=specs["fd8b4473d4e5ee41"]
 specs["78ddfdd93fb24bf6"]=specs["01fba62031a1b766"]
 specs["78e250ea2a968e5e"]=specs["4f8751204c1164d6"]
 specs["791f980230781cca"]=specs["6a5e6a35c0e737ca"]
 specs["79383d82e3bf6b03"]=specs["2fe4d041458bbb78"]
 specs["793cf7d28c60abba"]=specs["01fba62031a1b766"]
 specs["79626655872c23cf"]=specs["765d732996def801"]
 specs["79740c9dbb23a2d8"]=specs["4ca4e63e7357d4b4"]
 specs["79957cb82c5e6e9e"]=specs["431129a532d9f4e9"]
 specs["7a3984aefb765f41"]=specs["1770177dd39fe545"]
 specs["7a3dbeaecacba925"]=specs["0b593bace7741493"]
 specs["7a6509254fd3715d"]=specs["ebd33067cf99fed3"]
 specs["7a9fa6630f086586"]=specs["c07d736a07f14c5f"]
 specs["7acf2c96b507bdb0"]=specs["c07d736a07f14c5f"]
 specs["7b1e08312a396e64"]=specs["431129a532d9f4e9"]
 specs["7b355519dcfb3085"]=specs["431129a532d9f4e9"]
 specs["7b70ecdc077b29b9"]=specs["42d0377a765934fa"]
 specs["7bc2c91ab0ef20ae"]=specs["daa2ad2647034436"]
 specs["7bd18c68155b1983"]=specs["10f026a78c8b3faa"]
 specs["7c4974aa4f6f425a"]=specs["c07d736a07f14c5f"]
 specs["7c8c12727f799a59"]=specs["765d732996def801"]
 specs["7cd10d0a98859150"]=specs["42d0377a765934fa"]
 specs["7cf9e6dc59f819fb"]=specs["00c3cdc49c9ec49a"]
 specs["7cfd3805e70ea7bd"]=specs["1770177dd39fe545"]
 specs["7d2e33f0274f7272"]=specs["42d0377a765934fa"]
 specs["7d58699ca4df3c1a"]=specs["daa2ad2647034436"]
 specs["7d6ecd93a6848fc4"]=specs["0b593bace7741493"]
 specs["7dca40a668c872ce"]=specs["01fba62031a1b766"]
 specs["7e0119d676c1ed46"]=specs["59f12be4589fa7e0"]
 specs["7e2b3582e008ae96"]=specs["10f026a78c8b3faa"]
 specs["7e3398302c900674"]=specs["60b1a9c45b619aa8"]
 specs["7e50fb8ae80e6384"]=specs["59f12be4589fa7e0"]
 specs["7e5111d05840be1a"]=specs["01fba62031a1b766"]
 specs["7ea0088b1192f975"]=specs["60b1a9c45b619aa8"]
 specs["7ecb4bb1ceace742"]=specs["00c3cdc49c9ec49a"]
 specs["7ed0d83aea809fcd"]=specs["00c3cdc49c9ec49a"]
 specs["7ed46a700c566a16"]=specs["60b1a9c45b619aa8"]
 specs["7f5457564ef7a146"]=specs["10f026a78c8b3faa"]
 specs["7f5cd0a30004b7c1"]=specs["1770177dd39fe545"]
 specs["7f73b6fb6b604d92"]=specs["ebd33067cf99fed3"]
 specs["7fb94a3e800b59be"]=specs["fd8b4473d4e5ee41"]
 specs["801b97ed5e51e9f4"]=specs["0b593bace7741493"]
 specs["804c8399efa3fc6b"]=specs["01fba62031a1b766"]
 specs["80b54d4c65e4e72d"]=specs["daa2ad2647034436"]
 specs["80ebe16e6a286304"]=specs["4ca4e63e7357d4b4"]
 specs["811f8452aa73af2e"]=specs["10f026a78c8b3faa"]
 specs["8129ce903c93da41"]=specs["1770177dd39fe545"]
 specs["81427953289ffdeb"]=specs["4ca4e63e7357d4b4"]
 specs["8155f66cf98dea86"]=specs["ebd33067cf99fed3"]
 specs["815e2587b7ee3223"]=specs["4ca4e63e7357d4b4"]
 specs["8201f6080241f3cf"]=specs["1770177dd39fe545"]
 specs["821942ec27cc3b47"]=specs["2fe4d041458bbb78"]
 specs["824ac7b60e9df01f"]=specs["431129a532d9f4e9"]
 specs["82595b5d94c57343"]=specs["431129a532d9f4e9"]
 specs["82a258d3c7c79513"]=specs["0b593bace7741493"]
 specs["82a8faa4126148e4"]=specs["daa2ad2647034436"]
 specs["82b6442d38537f5c"]=specs["c07d736a07f14c5f"]
 specs["82e334ad224d174c"]=specs["1770177dd39fe545"]
 specs["830d81d93243bbf3"]=specs["2fe4d041458bbb78"]
 specs["8316241317919c62"]=specs["2fe4d041458bbb78"]
 specs["837bff315fd8ebbb"]=specs["00c3cdc49c9ec49a"]
 specs["8388f68ab43053ab"]=specs["431129a532d9f4e9"]
 specs["83c75a5f3f0cfb95"]=specs["01fba62031a1b766"]
 specs["83c9daa50c54ec8d"]=specs["765d732996def801"]
 specs["83d908205706aaf5"]=specs["fd8b4473d4e5ee41"]
 specs["83db0321034bb390"]=specs["4ca4e63e7357d4b4"]
 specs["845479aa4bae8612"]=specs["765d732996def801"]
 specs["848298b00b18a98b"]=specs["fd8b4473d4e5ee41"]
 specs["84a2c935d26fbe6f"]=specs["42d0377a765934fa"]
 specs["84a4fe84c6648d22"]=specs["fd8b4473d4e5ee41"]
 specs["84b9754d936314f8"]=specs["4f8751204c1164d6"]
 specs["84bb4fe02e3e2cbe"]=specs["4ca4e63e7357d4b4"]
 specs["84c0132bca11e516"]=specs["765d732996def801"]
 specs["84d5809f9295b85b"]=specs["765d732996def801"]
 specs["85645d9345bd29cd"]=specs["daa2ad2647034436"]
 specs["859b72625b4c109c"]=specs["59f12be4589fa7e0"]
 specs["85dbc2391afeb51e"]=specs["1770177dd39fe545"]
 specs["85ef37716f98c0c9"]=specs["4ca4e63e7357d4b4"]
 specs["8604d5563be6b04a"]=specs["ebd33067cf99fed3"]
 specs["863c35d319d266c0"]=specs["00c3cdc49c9ec49a"]
 specs["8677d76c549389d9"]=specs["0b593bace7741493"]
 specs["86a87a7abfcfc5a4"]=specs["ebd33067cf99fed3"]
 specs["86b26185ad78f9e8"]=specs["01fba62031a1b766"]
 specs["86e7661e18ae5abb"]=specs["1770177dd39fe545"]
 specs["872b8be029c56201"]=specs["0b593bace7741493"]
 specs["874d8531268b0fe4"]=specs["ebd33067cf99fed3"]
 specs["88252fc0da66b0a4"]=specs["431129a532d9f4e9"]
 specs["885ba1df0ec3f917"]=specs["0b593bace7741493"]
 specs["8868bb0c6e923b44"]=specs["00c3cdc49c9ec49a"]
 specs["88f532668286e9f2"]=specs["765d732996def801"]
 specs["89006133911b37d1"]=specs["60b1a9c45b619aa8"]
 specs["89665fe99ffa1be8"]=specs["10f026a78c8b3faa"]
 specs["89bbcb4da4eaa77a"]=specs["765d732996def801"]
 specs["89ee14d4d5d19b3e"]=specs["60b1a9c45b619aa8"]
 specs["89fa79c69e8c6ede"]=specs["431129a532d9f4e9"]
 specs["8a4300610664a136"]=specs["01fba62031a1b766"]
 specs["8a5568034b17a3d1"]=specs["431129a532d9f4e9"]
 specs["8a7dc53decdee349"]=specs["59f12be4589fa7e0"]
 specs["8a9eae6ba56abde4"]=specs["c07d736a07f14c5f"]
 specs["8ae533a9529a8b11"]=specs["59f12be4589fa7e0"]
 specs["8b2bf19d6f4f9e1a"]=specs["59f12be4589fa7e0"]
 specs["8b3129bac5c85343"]=specs["10f026a78c8b3faa"]
 specs["8b397a9551f115d9"]=specs["0b593bace7741493"]
 specs["8b4ce1809b1ae0e1"]=specs["00c3cdc49c9ec49a"]
 specs["8b66eb6f658b6107"]=specs["431129a532d9f4e9"]
 specs["8ba197ce099fe263"]=specs["00c3cdc49c9ec49a"]
 specs["8ba9af2265d96e8f"]=specs["42d0377a765934fa"]
 specs["8bbdac5bed01b866"]=specs["c07d736a07f14c5f"]
 specs["8bc9d54d4d918a96"]=specs["ebd33067cf99fed3"]
 specs["8be41d5a14dc6c3d"]=specs["4ca4e63e7357d4b4"]
 specs["8c0d1499d4e78089"]=specs["fd8b4473d4e5ee41"]
 specs["8c2fae5fd6526bb9"]=specs["c07d736a07f14c5f"]
 specs["8c32888a761744de"]=specs["fd8b4473d4e5ee41"]
 specs["8c37753fd458e2cc"]=specs["60b1a9c45b619aa8"]
 specs["8cb9f630e5f4ab48"]=specs["2fe4d041458bbb78"]
 specs["8cbbfdfd26f3470a"]=specs["00c3cdc49c9ec49a"]
 specs["8cbcdfdb0508f727"]=specs["60b1a9c45b619aa8"]
 specs["8cf13fb13a358e8b"]=specs["daa2ad2647034436"]
 specs["8d02a82d0c214171"]=specs["60b1a9c45b619aa8"]
 specs["8d45b0b3e445a954"]=specs["00c3cdc49c9ec49a"]
 specs["8d5943486e40b6a2"]=specs["2fe4d041458bbb78"]
 specs["8d857a8a57a8874b"]=specs["59f12be4589fa7e0"]
 specs["8d902f288e8baec4"]=specs["10f026a78c8b3faa"]
 specs["8de7c6df5be96b8c"]=specs["ebd33067cf99fed3"]
 specs["8df62e0fbe3864c7"]=specs["c07d736a07f14c5f"]
 specs["8e4fa51d187ad933"]=specs["01fba62031a1b766"]
 specs["8e60e401e935a751"]=specs["00c3cdc49c9ec49a"]
 specs["8e6194f5100219c1"]=specs["60b1a9c45b619aa8"]
 specs["8e71fb4442e957c9"]=specs["0b593bace7741493"]
 specs["8e852d1be7cb20f6"]=specs["0b593bace7741493"]
 specs["8e95b37379fedf82"]=specs["1770177dd39fe545"]
 specs["8e9dea5c60da652d"]=specs["1770177dd39fe545"]
 specs["8eea1853cf064ac5"]=specs["765d732996def801"]
 specs["8eec26627c8b8b45"]=specs["daa2ad2647034436"]
 specs["8f2646ef6dd0c76c"]=specs["c07d736a07f14c5f"]
 specs["8f4131e1433c08d8"]=specs["4ca4e63e7357d4b4"]
 specs["8f6c15e870a2227f"]=specs["10f026a78c8b3faa"]
 specs["8f81c6f533e52161"]=specs["765d732996def801"]
 specs["8f83456bbeffe1b4"]=specs["60b1a9c45b619aa8"]
 specs["8f8ecfbfbbcc9b93"]=specs["fd8b4473d4e5ee41"]
 specs["8fd919e2c7dbb58b"]=specs["00c3cdc49c9ec49a"]
 specs["8fdf333079948a13"]=specs["6a5e6a35c0e737ca"]
 specs["9003d66c1685af5b"]=specs["6a5e6a35c0e737ca"]
 specs["900f04bac02035ea"]=specs["10f026a78c8b3faa"]
 specs["901fc9c35857dad2"]=specs["0b593bace7741493"]
 specs["903f0eaa148c7880"]=specs["10f026a78c8b3faa"]
 specs["9055f4175ccebb9c"]=specs["765d732996def801"]
 specs["9063f2295db4f886"]=specs["60b1a9c45b619aa8"]
 specs["90b57e547e7ff7bb"]=specs["ebd33067cf99fed3"]
 specs["914d319a603403c2"]=specs["00c3cdc49c9ec49a"]
 specs["9212ad746dacad84"]=specs["42d0377a765934fa"]
 specs["9230730db2822a68"]=specs["71203be64081e059"]
 specs["92453044b17a3c6a"]=specs["10f026a78c8b3faa"]
 specs["928129d2589b7026"]=specs["00c3cdc49c9ec49a"]
 specs["929e2cfea5ada49a"]=specs["00c3cdc49c9ec49a"]
 specs["92aaff4c08b40126"]=specs["60b1a9c45b619aa8"]
 specs["92d09ea6d16eb472"]=specs["60b1a9c45b619aa8"]
 specs["92ecfc95830ea97e"]=specs["4ee9873b716b33ce"]
 specs["92efa0738c71d6f3"]=specs["4f8751204c1164d6"]
 specs["92fec815b9e02723"]=specs["765d732996def801"]
 specs["932df742507e4954"]=specs["ebd33067cf99fed3"]
 specs["934a8a7f3b5ab7c0"]=specs["765d732996def801"]
 specs["935fb579a3d32d78"]=specs["2fe4d041458bbb78"]
 specs["9386508aa5fe4834"]=specs["c07d736a07f14c5f"]
 specs["938f10823daec9b6"]=specs["1770177dd39fe545"]
 specs["93a4d4a410d3610d"]=specs["42d0377a765934fa"]
 specs["93a6cbbf6743424c"]=specs["fd8b4473d4e5ee41"]
 specs["93b485f9d182a78e"]=specs["0b593bace7741493"]
 specs["93bb6be42809ae9a"]=specs["10f026a78c8b3faa"]
 specs["93dbe62e5710cecf"]=specs["00c3cdc49c9ec49a"]
 specs["946bc98c3072e255"]=specs["60b1a9c45b619aa8"]
 specs["94bb0720d1138d1c"]=specs["6a5e6a35c0e737ca"]
 specs["94d0a4dc1752187f"]=specs["10f026a78c8b3faa"]
 specs["9529fe824718c7a0"]=specs["59f12be4589fa7e0"]
 specs["9588c31de55d589c"]=specs["42d0377a765934fa"]
 specs["95c9e14a40b5114d"]=specs["1770177dd39fe545"]
 specs["95d095eba6844f3e"]=specs["431129a532d9f4e9"]
 specs["95ec84b1efa977b3"]=specs["10f026a78c8b3faa"]
 specs["963fbaf0fa6a7974"]=specs["1770177dd39fe545"]
 specs["969b7ab6acb5111e"]=specs["fd8b4473d4e5ee41"]
 specs["970cef3ae566058c"]=specs["c07d736a07f14c5f"]
 specs["975543a501372839"]=specs["10f026a78c8b3faa"]
 specs["97590cc02a640be6"]=specs["fd8b4473d4e5ee41"]
 specs["977a2c3f95119fcb"]=specs["01fba62031a1b766"]
 specs["982492e4ba25f85e"]=specs["431129a532d9f4e9"]
 specs["988438cbc13c4ffb"]=specs["60b1a9c45b619aa8"]
 specs["989bc64a4f768706"]=specs["00c3cdc49c9ec49a"]
 specs["98ef4e039e963bdb"]=specs["60b1a9c45b619aa8"]
 specs["9929e54e0469d5b3"]=specs["ebd33067cf99fed3"]
 specs["998b1ed8d8221c2f"]=specs["4f8751204c1164d6"]
 specs["9990bfb38a05a8ad"]=specs["59f12be4589fa7e0"]
 specs["99a130858b3d8ff1"]=specs["00c3cdc49c9ec49a"]
 specs["99bbb032f686274e"]=specs["6a5e6a35c0e737ca"]
 specs["99c852749034e1d0"]=specs["431129a532d9f4e9"]
 specs["99f001cb5a6e7116"]=specs["4f8751204c1164d6"]
 specs["9a0e46cdbde5008c"]=specs["1770177dd39fe545"]
 specs["9a36aea313e94002"]=specs["765d732996def801"]
 specs["9a46726fbab478d5"]=specs["42d0377a765934fa"]
 specs["9a7b05af54f6722f"]=specs["4ca4e63e7357d4b4"]
 specs["9aff9ffb7fc03e08"]=specs["60b1a9c45b619aa8"]
 specs["9b068acb159af977"]=specs["431129a532d9f4e9"]
 specs["9b0a3a604bee2e68"]=specs["60b1a9c45b619aa8"]
 specs["9b354edcd5e9a1de"]=specs["59f12be4589fa7e0"]
 specs["9b3d8b059dfab3e4"]=specs["4f8751204c1164d6"]
 specs["9b6eb666f44abea2"]=specs["10f026a78c8b3faa"]
 specs["9b83484a0f200d3b"]=specs["60b1a9c45b619aa8"]
 specs["9ba00e8eb91961ae"]=specs["4f8751204c1164d6"]
 specs["9ba432454a93fb44"]=specs["01fba62031a1b766"]
 specs["9ba7be807e1de6a1"]=specs["59f12be4589fa7e0"]
 specs["9bd1382853b58add"]=specs["ebd33067cf99fed3"]
 specs["9c15a971fbc88824"]=specs["60b1a9c45b619aa8"]
 specs["9c5122c2f81c938a"]=specs["2fe4d041458bbb78"]
 specs["9c78b642bbbae0dc"]=specs["431129a532d9f4e9"]
 specs["9cbf55f276cd6459"]=specs["00c3cdc49c9ec49a"]
 specs["9d00d877aa0d064a"]=specs["ebd33067cf99fed3"]
 specs["9d00e48d13e2e692"]=specs["59f12be4589fa7e0"]
 specs["9d780325554de810"]=specs["00c3cdc49c9ec49a"]
 specs["9dc42f78d46c5ec9"]=specs["c07d736a07f14c5f"]
 specs["9e290a05dfa8fe0d"]=specs["ebd33067cf99fed3"]
 specs["9e291e101e16dc4f"]=specs["60b1a9c45b619aa8"]
 specs["9eafadcee2e85011"]=specs["01fba62031a1b766"]
 specs["9eb91a5581707ef1"]=specs["01fba62031a1b766"]
 specs["9ef5adcfb96fdc57"]=specs["1770177dd39fe545"]
 specs["9ef878576666268d"]=specs["1770177dd39fe545"]
 specs["9f40a6bdb5e4707f"]=specs["2fe4d041458bbb78"]
 specs["9f4b0812366259a6"]=specs["00c3cdc49c9ec49a"]
 specs["9f9d6191fdde97bc"]=specs["1770177dd39fe545"]
 specs["9fa3044eb6cae4af"]=specs["2fe4d041458bbb78"]
 specs["9fc94ffc6eab2627"]=specs["59f12be4589fa7e0"]
 specs["a0653148928ff59f"]=specs["00c3cdc49c9ec49a"]
 specs["a09fdfd16e6e2bbc"]=specs["60b1a9c45b619aa8"]
 specs["a0bb08edc1997641"]=specs["00c3cdc49c9ec49a"]
 specs["a111de5354035dd7"]=specs["4ca4e63e7357d4b4"]
 specs["a13fd6e70bed7bbc"]=specs["59f12be4589fa7e0"]
 specs["a152e9ef3754a3d0"]=specs["daa2ad2647034436"]
 specs["a15f3a638721a49e"]=specs["431129a532d9f4e9"]
 specs["a1787f54bb42d75f"]=specs["765d732996def801"]
 specs["a1a48fb43841de86"]=specs["59f12be4589fa7e0"]
 specs["a1ef99f71269b80d"]=specs["2fe4d041458bbb78"]
 specs["a24db3271f5c0bec"]=specs["59f12be4589fa7e0"]
 specs["a2a205819f79ee41"]=specs["ebd33067cf99fed3"]
 specs["a2e55cd1fce1f702"]=specs["ebd33067cf99fed3"]
 specs["a31c71be0a3660a0"]=specs["60b1a9c45b619aa8"]
 specs["a32da20205dcc0e8"]=specs["c07d736a07f14c5f"]
 specs["a3a9b3da5113c92a"]=specs["01fba62031a1b766"]
 specs["a3c2cffd49d0b713"]=specs["2fe4d041458bbb78"]
 specs["a436a94c1a0be4da"]=specs["60b1a9c45b619aa8"]
 specs["a4443f91278a5c5f"]=specs["60b1a9c45b619aa8"]
 specs["a49e272a81c1841e"]=specs["1770177dd39fe545"]
 specs["a49ffef857df7ca6"]=specs["01fba62031a1b766"]
 specs["a4c2cfe520de1412"]=specs["60b1a9c45b619aa8"]
 specs["a50d91efe81897d8"]=specs["fd8b4473d4e5ee41"]
 specs["a59d7a870fe4e161"]=specs["0b593bace7741493"]
 specs["a5b75ba593c03fc0"]=specs["00c3cdc49c9ec49a"]
 specs["a5ba6eec2f15cf2d"]=specs["431129a532d9f4e9"]
 specs["a62b173489f4cd4f"]=specs["42d0377a765934fa"]
 specs["a6700522f9d726a4"]=specs["10f026a78c8b3faa"]
 specs["a6aaa78f34a66d04"]=specs["765d732996def801"]
 specs["a70972419680b0b2"]=specs["2fe4d041458bbb78"]
 specs["a7270ee9296db675"]=specs["765d732996def801"]
 specs["a72c16d887ca4244"]=specs["fd8b4473d4e5ee41"]
 specs["a739e7efa7a5b6ae"]=specs["10f026a78c8b3faa"]
 specs["a750ddc8e0f66eee"]=specs["00c3cdc49c9ec49a"]
 specs["a75135fc0b5bec21"]=specs["10f026a78c8b3faa"]
 specs["a763f69f8da2e587"]=specs["4ca4e63e7357d4b4"]
 specs["a7730cbbad3a1190"]=specs["765d732996def801"]
 specs["a7b4b27f976d00bb"]=specs["1770177dd39fe545"]
 specs["a804cb155b32b350"]=specs["4f8751204c1164d6"]
 specs["a810e3416caffcf6"]=specs["60b1a9c45b619aa8"]
 specs["a824eaebb12e4234"]=specs["01fba62031a1b766"]
 specs["a84c46733a9c13bf"]=specs["765d732996def801"]
 specs["a86abf2feb081d37"]=specs["6a5e6a35c0e737ca"]
 specs["a878e33022069fcc"]=specs["4f8751204c1164d6"]
 specs["a8aebafe6c7d7207"]=specs["4f8751204c1164d6"]
 specs["a8b8207b09f693ad"]=specs["765d732996def801"]
 specs["a91ba866f6e549ee"]=specs["0ce586c27e46f577"]
 specs["a9729743e2d1bb65"]=specs["1770177dd39fe545"]
 specs["a97a07f02991a0f8"]=specs["10f026a78c8b3faa"]
 specs["a97e171d19db8708"]=specs["765d732996def801"]
 specs["a9a9199372055dda"]=specs["4ca4e63e7357d4b4"]
 specs["a9dad02abf645954"]=specs["4f8751204c1164d6"]
 specs["aa0ec0745d816c7c"]=specs["c07d736a07f14c5f"]
 specs["aa2229a44cffa7ab"]=specs["42d0377a765934fa"]
 specs["aaacee182ae01a78"]=specs["c07d736a07f14c5f"]
 specs["aad1dc7643acff2a"]=specs["2fe4d041458bbb78"]
 specs["ab09378ba33c41ba"]=specs["2fe4d041458bbb78"]
 specs["ab79abb5b1ffaa0c"]=specs["4ca4e63e7357d4b4"]
 specs["abab9cbb80166b2c"]=specs["42d0377a765934fa"]
 specs["abd7d23022e3de57"]=specs["2fe4d041458bbb78"]
 specs["abf65fc9fc79fa96"]=specs["fd8b4473d4e5ee41"]
 specs["ac053376ddd1fd53"]=specs["00c3cdc49c9ec49a"]
 specs["ac0d925b104d3db2"]=specs["2fe4d041458bbb78"]
 specs["ac712e206f7cb6c2"]=specs["4f8751204c1164d6"]
 specs["ac97fa4b9a23a652"]=specs["42d0377a765934fa"]
 specs["aca42a14df50d860"]=specs["4f8751204c1164d6"]
 specs["acb39185442b789a"]=specs["00c3cdc49c9ec49a"]
 specs["ad1306a71ce25d75"]=specs["59f12be4589fa7e0"]
 specs["ad4f0063842dbb63"]=specs["765d732996def801"]
 specs["ad8b1548ef9d449c"]=specs["c07d736a07f14c5f"]
 specs["adb23da22e0f133b"]=specs["4ca4e63e7357d4b4"]
 specs["adc6d7ce63e261fb"]=specs["c07d736a07f14c5f"]
 specs["add9f576987f6872"]=specs["ebd33067cf99fed3"]
 specs["ade6d773e9dc1fc5"]=specs["c07d736a07f14c5f"]
 specs["ae202f849943c984"]=specs["4f8751204c1164d6"]
 specs["aea1c89b6a290352"]=specs["fd8b4473d4e5ee41"]
 specs["aec66ca267f15dbd"]=specs["1770177dd39fe545"]
 specs["af049b267537d22b"]=specs["10f026a78c8b3faa"]
 specs["af61bd0892759bf5"]=specs["00c3cdc49c9ec49a"]
 specs["af82907386d10173"]=specs["59f12be4589fa7e0"]
 specs["afa0c501245518c2"]=specs["42d0377a765934fa"]
 specs["afab315462536d78"]=specs["00c3cdc49c9ec49a"]
 specs["b01f561a105a6182"]=specs["10f026a78c8b3faa"]
 specs["b027020aff23cfc3"]=specs["2fe4d041458bbb78"]
 specs["b0552d54fcd2a0d3"]=specs["42d0377a765934fa"]
 specs["b0a0ea0e95bfca29"]=specs["4ca4e63e7357d4b4"]
 specs["b0cfdcb9cb55e221"]=specs["ebd33067cf99fed3"]
 specs["b10f6fbc0100c388"]=specs["60b1a9c45b619aa8"]
 specs["b1124350f0c4c928"]=specs["01fba62031a1b766"]
 specs["b12095be82fba9f7"]=specs["c07d736a07f14c5f"]
 specs["b14e0e498b6934ee"]=specs["01fba62031a1b766"]
 specs["b163a221ff78adc7"]=specs["c07d736a07f14c5f"]
 specs["b16eb361df0dd1b8"]=specs["ebd33067cf99fed3"]
 specs["b176238319690c46"]=specs["4ca4e63e7357d4b4"]
 specs["b1971c1ebfe9ef44"]=specs["c07d736a07f14c5f"]
 specs["b1c6fc1637382ffd"]=specs["60b1a9c45b619aa8"]
 specs["b1caac53696f5237"]=specs["59f12be4589fa7e0"]
 specs["b22e65e604a6ef18"]=specs["765d732996def801"]
 specs["b25d7ada14ae9790"]=specs["431129a532d9f4e9"]
 specs["b26fa103a77be3f9"]=specs["765d732996def801"]
 specs["b31cbbb559d1ae9e"]=specs["c07d736a07f14c5f"]
 specs["b3222572d8945432"]=specs["10f026a78c8b3faa"]
 specs["b36413ee5a427ad1"]=specs["c07d736a07f14c5f"]
 specs["b36a6f99545a6784"]=specs["4ca4e63e7357d4b4"]
 specs["b3a06bbdfea36f04"]=specs["0b593bace7741493"]
 specs["b3b748b2536ca5b2"]=specs["00c3cdc49c9ec49a"]
 specs["b3c77b482e7c1f49"]=specs["2fe4d041458bbb78"]
 specs["b3df43c52052511e"]=specs["431129a532d9f4e9"]
 specs["b3e2e26299afa723"]=specs["60b1a9c45b619aa8"]
 specs["b408bf0e952013fd"]=specs["10f026a78c8b3faa"]
 specs["b41a2f37095fb0b8"]=specs["fd8b4473d4e5ee41"]
 specs["b47137c061c13946"]=specs["c07d736a07f14c5f"]
 specs["b47e3deac9a7ad6a"]=specs["1770177dd39fe545"]
 specs["b47ee4b7cc7d858d"]=specs["01fba62031a1b766"]
 specs["b493847e2d29b52d"]=specs["2fe4d041458bbb78"]
 specs["b49cd6ca18c88326"]=specs["60b1a9c45b619aa8"]
 specs["b4b53f36aa923ca7"]=specs["c07d736a07f14c5f"]
 specs["b5195208aae41d45"]=specs["59f12be4589fa7e0"]
 specs["b52b33e53f014b13"]=specs["431129a532d9f4e9"]
 specs["b5450a4b1e8d7b17"]=specs["00c3cdc49c9ec49a"]
 specs["b583d8106f5f3cd2"]=specs["59f12be4589fa7e0"]
 specs["b63d3c0bd23ee274"]=specs["4ca4e63e7357d4b4"]
 specs["b65c90398117eb1f"]=specs["c07d736a07f14c5f"]
 specs["b6907cd4d224e07c"]=specs["2fe4d041458bbb78"]
 specs["b69bc1bf1c0bd5c5"]=specs["59f12be4589fa7e0"]
 specs["b73a95fbed5912f5"]=specs["c07d736a07f14c5f"]
 specs["b73f7840fe41a288"]=specs["431129a532d9f4e9"]
 specs["b747fdabdfd84b97"]=specs["00c3cdc49c9ec49a"]
 specs["b78a3141317c5e5c"]=specs["00c3cdc49c9ec49a"]
 specs["b7b0dcc73943cbdc"]=specs["0b593bace7741493"]
 specs["b7c2205805973afe"]=specs["4ca4e63e7357d4b4"]
 specs["b7e1e206340397a0"]=specs["42d0377a765934fa"]
 specs["b821893b2bb4b89b"]=specs["60b1a9c45b619aa8"]
 specs["b84910a0d1e90186"]=specs["1770177dd39fe545"]
 specs["b850e0612e74845e"]=specs["fd8b4473d4e5ee41"]
 specs["b8687b4b50530cb6"]=specs["60b1a9c45b619aa8"]
 specs["b88e528020c56e92"]=specs["c07d736a07f14c5f"]
 specs["b89536c8e43cea1d"]=specs["42d0377a765934fa"]
 specs["b8bc4c84664de2f9"]=specs["00c3cdc49c9ec49a"]
 specs["b8ed5636479ed166"]=specs["59f12be4589fa7e0"]
 specs["b92237280cac6cc3"]=specs["0b593bace7741493"]
 specs["b93d23a72a1123a5"]=specs["1770177dd39fe545"]
 specs["b95c2bb34395758b"]=specs["ebd33067cf99fed3"]
 specs["b98a1e5d1f96eae5"]=specs["60b1a9c45b619aa8"]
 specs["b98f646cb93fd80e"]=specs["4f8751204c1164d6"]
 specs["b997db242c78703e"]=specs["c07d736a07f14c5f"]
 specs["b9edc747cbc1d2f1"]=specs["ebd33067cf99fed3"]
 specs["baaca3481fe6bad0"]=specs["ebd33067cf99fed3"]
 specs["baba082eee7db302"]=specs["4ca4e63e7357d4b4"]
 specs["bafff2673eb5cbca"]=specs["4ca4e63e7357d4b4"]
 specs["bb11c8041c14c747"]=specs["60b1a9c45b619aa8"]
 specs["bb1b743e5f735781"]=specs["10f026a78c8b3faa"]
 specs["bb1da0eee1ab9aae"]=specs["4f8751204c1164d6"]
 specs["bb92f38d10ddd339"]=specs["6a5e6a35c0e737ca"]
 specs["bbc58977ee49a281"]=specs["60b1a9c45b619aa8"]
 specs["bc036f051674f939"]=specs["fd8b4473d4e5ee41"]
 specs["bcde5ec4860c435d"]=specs["60b1a9c45b619aa8"]
 specs["bceec3855b670337"]=specs["00c3cdc49c9ec49a"]
 specs["bcf47cef44aab934"]=specs["60b1a9c45b619aa8"]
 specs["bd8a96d819a71ad4"]=specs["fd8b4473d4e5ee41"]
 specs["be007732444b21b7"]=specs["01fba62031a1b766"]
 specs["be15d4a7a108c11f"]=specs["c07d736a07f14c5f"]
 specs["beb366224f4e0230"]=specs["42d0377a765934fa"]
 specs["bef142fd962f4053"]=specs["0b593bace7741493"]
 specs["bf526028fcb4fbae"]=specs["431129a532d9f4e9"]
 specs["bf7bafe5acd86d53"]=specs["431129a532d9f4e9"]
 specs["bf8705ecd2ca0f4d"]=specs["2fe4d041458bbb78"]
 specs["bfe80d74c165d202"]=specs["00c3cdc49c9ec49a"]
 specs["c01adfd87052b55b"]=specs["4ca4e63e7357d4b4"]
 specs["c01fd4c67d97cf7d"]=specs["0b593bace7741493"]
 specs["c03b0336c87667bf"]=specs["765d732996def801"]
 specs["c040c396c6a546d3"]=specs["00c3cdc49c9ec49a"]
 specs["c0c0a9a5b2289ad1"]=specs["01fba62031a1b766"]
 specs["c0e745aa945b3ceb"]=specs["00c3cdc49c9ec49a"]
 specs["c11416cc62aa026c"]=specs["4ca4e63e7357d4b4"]
 specs["c1141b792c1b621a"]=specs["60b1a9c45b619aa8"]
 specs["c11e6b94b9992fb2"]=specs["431129a532d9f4e9"]
 specs["c123b3b7bae48209"]=specs["10f026a78c8b3faa"]
 specs["c1a353ab295b06ed"]=specs["01fba62031a1b766"]
 specs["c1fa88b9e61a91fd"]=specs["10f026a78c8b3faa"]
 specs["c23624667e00d7c5"]=specs["1770177dd39fe545"]
 specs["c240f3c35ad7630c"]=specs["c07d736a07f14c5f"]
 specs["c2e4665aad57439d"]=specs["fd8b4473d4e5ee41"]
 specs["c303d5da62f278b0"]=specs["765d732996def801"]
 specs["c3279e12ab370619"]=specs["1770177dd39fe545"]
 specs["c35b491c06084325"]=specs["431129a532d9f4e9"]
 specs["c35ef1438158b74d"]=specs["765d732996def801"]
 specs["c371d3755d34be50"]=specs["2fe4d041458bbb78"]
 specs["c396b289f324d362"]=specs["6a5e6a35c0e737ca"]
 specs["c3a828663f1e7d68"]=specs["431129a532d9f4e9"]
 specs["c3aa008079138872"]=specs["4f8751204c1164d6"]
 specs["c3d097b884580656"]=specs["10f026a78c8b3faa"]
 specs["c3ddce23afe298c8"]=specs["ebd33067cf99fed3"]
 specs["c3e79c2ac6ffd7ec"]=specs["431129a532d9f4e9"]
 specs["c43232c43bc7d9cf"]=specs["765d732996def801"]
 specs["c46c5838aa8fdef6"]=specs["c07d736a07f14c5f"]
 specs["c475e062ca5b77a6"]=specs["765d732996def801"]
 specs["c479ff8154ff6f73"]=specs["1b6a717a067d9fba"]
 specs["c4859372c8f1e415"]=specs["10f026a78c8b3faa"]
 specs["c4bcef1cca7591fd"]=specs["fd8b4473d4e5ee41"]
 specs["c4c7a5de567a87fe"]=specs["42d0377a765934fa"]
 specs["c4e5e53d6dd12e65"]=specs["60b1a9c45b619aa8"]
 specs["c5175575553ae0da"]=specs["4f8751204c1164d6"]
 specs["c51d9ddd16869904"]=specs["765d732996def801"]
 specs["c56f636f0d9ef7a6"]=specs["60b1a9c45b619aa8"]
 specs["c57a0c00b4c61712"]=specs["2fe4d041458bbb78"]
 specs["c5bcfedd0d88a16b"]=specs["1770177dd39fe545"]
 specs["c614fbb51dcde2d1"]=specs["4f8751204c1164d6"]
 specs["c61eb0dade94ffb5"]=specs["ebd33067cf99fed3"]
 specs["c6312d0ca3053314"]=specs["60b1a9c45b619aa8"]
 specs["c6368c3df2e97da9"]=specs["42d0377a765934fa"]
 specs["c6369f219c208c0d"]=specs["1770177dd39fe545"]
 specs["c63854ee23fce110"]=specs["4ca4e63e7357d4b4"]
 specs["c65cbbfb2b395248"]=specs["765d732996def801"]
 specs["c68481d5f6fb0362"]=specs["431129a532d9f4e9"]
 specs["c685929d146f37d9"]=specs["fd8b4473d4e5ee41"]
 specs["c6b7a26a5b255f4b"]=specs["10f026a78c8b3faa"]
 specs["c6f9903fd728206b"]=specs["10f026a78c8b3faa"]
 specs["c7596dc780a0278f"]=specs["00c3cdc49c9ec49a"]
 specs["c76346a41d7eeae4"]=specs["42d0377a765934fa"]
 specs["c76d11f7ff9443d5"]=specs["0b593bace7741493"]
 specs["c781655273952936"]=specs["00c3cdc49c9ec49a"]
 specs["c7d9672aa60f1e58"]=specs["daa2ad2647034436"]
 specs["c7fb0d67cccfb32d"]=specs["01fba62031a1b766"]
 specs["c80b17cf0adc14a8"]=specs["c07d736a07f14c5f"]
 specs["c8444826a3d8f7ee"]=specs["431129a532d9f4e9"]
 specs["c86087dddf60d9de"]=specs["10f026a78c8b3faa"]
 specs["c8c306218a9a2380"]=specs["fd8b4473d4e5ee41"]
 specs["c9904983657e9fc8"]=specs["0b593bace7741493"]
 specs["c991b65cbdba1025"]=specs["6a5e6a35c0e737ca"]
 specs["c9ab3d6250edf2ef"]=specs["4f8751204c1164d6"]
 specs["c9e3d78911ba0586"]=specs["00c3cdc49c9ec49a"]
 specs["ca0c5a7994e97dac"]=specs["10f026a78c8b3faa"]
 specs["ca672d99456b3ffe"]=specs["01fba62031a1b766"]
 specs["cab2afa7d08c3ae5"]=specs["fd8b4473d4e5ee41"]
 specs["cae8a5358d93434b"]=specs["431129a532d9f4e9"]
 specs["caf78a8fdd8ffceb"]=specs["765d732996def801"]
 specs["cb4a83f595d19f43"]=specs["ebd33067cf99fed3"]
 specs["cb5553ec0b221ae9"]=specs["2fe4d041458bbb78"]
 specs["cba47d7ca053ba82"]=specs["4f8751204c1164d6"]
 specs["cbb536eedb3005ed"]=specs["1770177dd39fe545"]
 specs["cbb68d334a459118"]=specs["01fba62031a1b766"]
 specs["cbca0feee298411e"]=specs["60b1a9c45b619aa8"]
 specs["cc2ce74ffbed725a"]=specs["ebd33067cf99fed3"]
 specs["cc61800cde37952a"]=specs["1770177dd39fe545"]
 specs["cc704b6fb52e314a"]=specs["ebd33067cf99fed3"]
 specs["cd12fb7fec04df9a"]=specs["00c3cdc49c9ec49a"]
 specs["cdcc493d711b8dbb"]=specs["6a5e6a35c0e737ca"]
 specs["cde104d337402e60"]=specs["00c3cdc49c9ec49a"]
 specs["cdfcd609cfe026e9"]=specs["1770177dd39fe545"]
 specs["cdfd1d4f8b15cc0d"]=specs["ebd33067cf99fed3"]
 specs["ce039bd02cb499c0"]=specs["c07d736a07f14c5f"]
 specs["ce0ad4effcb78cd6"]=specs["431129a532d9f4e9"]
 specs["ce2f4949f14c7df0"]=specs["10f026a78c8b3faa"]
 specs["ce88c0a9b4413530"]=specs["0b593bace7741493"]
 specs["cef8d899ccf1a336"]=specs["ebd33067cf99fed3"]
 specs["cf936f9007c672d8"]=specs["59f12be4589fa7e0"]
 specs["cfb58866f0dc3914"]=specs["00c3cdc49c9ec49a"]
 specs["cfb78b3841850f51"]=specs["60b1a9c45b619aa8"]
 specs["cfc0cd00fda82f83"]=specs["00c3cdc49c9ec49a"]
 specs["cfcf0dbe9313c1f1"]=specs["60b1a9c45b619aa8"]
 specs["d079cc22d01f0e2c"]=specs["431129a532d9f4e9"]
 specs["d09d7d6ea1509402"]=specs["4ca4e63e7357d4b4"]
 specs["d0bc7d17dad302d9"]=specs["00c3cdc49c9ec49a"]
 specs["d0c7ae3345bba229"]=specs["6a5e6a35c0e737ca"]
 specs["d0cb562771740c6c"]=specs["2fe4d041458bbb78"]
 specs["d0f86cdc6da97013"]=specs["2fe4d041458bbb78"]
 specs["d154442f2e33fdee"]=specs["1770177dd39fe545"]
 specs["d1674382476d544d"]=specs["431129a532d9f4e9"]
 specs["d184172e9096a6c2"]=specs["10f026a78c8b3faa"]
 specs["d19d17bc42ab9275"]=specs["2fe4d041458bbb78"]
 specs["d2425c8ec35d1c61"]=specs["4ca4e63e7357d4b4"]
 specs["d2519a74a0fb33b5"]=specs["10f026a78c8b3faa"]
 specs["d26e5f7653023bbf"]=specs["4ca4e63e7357d4b4"]
 specs["d2b77c8e346f2fdb"]=specs["10f026a78c8b3faa"]
 specs["d2e5f149b37bc23d"]=specs["431129a532d9f4e9"]
 specs["d2fbadb04b35d999"]=specs["10f026a78c8b3faa"]
 specs["d3183d32a7d44e72"]=specs["ebd33067cf99fed3"]
 specs["d318fdfa79042965"]=specs["765d732996def801"]
 specs["d351cebc2a90e8aa"]=specs["ebd33067cf99fed3"]
 specs["d3b7263c30212cf3"]=specs["ebd33067cf99fed3"]
 specs["d3d41e93ec4c7842"]=specs["10f026a78c8b3faa"]
 specs["d3dba6ea3c3918f8"]=specs["4ca4e63e7357d4b4"]
 specs["d3e5b3455bff3f95"]=specs["00c3cdc49c9ec49a"]
 specs["d41786d8c87e14ad"]=specs["09c3f5fb28005099"]
 specs["d438f72d512e082e"]=specs["10f026a78c8b3faa"]
 specs["d4b95a4fde73dcbe"]=specs["431129a532d9f4e9"]
 specs["d4fa85660aabccb8"]=specs["10f026a78c8b3faa"]
 specs["d5024911adddfeaa"]=specs["42d0377a765934fa"]
 specs["d5aa054641debb95"]=specs["00c3cdc49c9ec49a"]
 specs["d5c4b884b81f665a"]=specs["42d0377a765934fa"]
 specs["d5f197593ab827b5"]=specs["60b1a9c45b619aa8"]
 specs["d65c59dc9054c59c"]=specs["4f8751204c1164d6"]
 specs["d66bd915b3d19609"]=specs["431129a532d9f4e9"]
 specs["d6c3bdee3a651796"]=specs["431129a532d9f4e9"]
 specs["d6c5c1ee4539731b"]=specs["c07d736a07f14c5f"]
 specs["d7151c68a866ba41"]=specs["0b593bace7741493"]
 specs["d760c26d3a21c955"]=specs["60b1a9c45b619aa8"]
 specs["d79fa7882bb836e6"]=specs["4f8751204c1164d6"]
 specs["d80cacd8a799667f"]=specs["60b1a9c45b619aa8"]
 specs["d867276805f6fac0"]=specs["ebd33067cf99fed3"]
 specs["d8e994e9cda395c6"]=specs["59f12be4589fa7e0"]
 specs["d8fb528180484f71"]=specs["10f026a78c8b3faa"]
 specs["d8fc24a62284483f"]=specs["431129a532d9f4e9"]
 specs["d910d07c357bc478"]=specs["42d0377a765934fa"]
 specs["d91250760c8d7998"]=specs["01fba62031a1b766"]
 specs["d939d51b56980ee7"]=specs["0b593bace7741493"]
 specs["d99bd2f968242c4f"]=specs["ebd33067cf99fed3"]
 specs["d9a15b40dbacdc43"]=specs["1770177dd39fe545"]
 specs["d9b56ce4130b8c54"]=specs["60b1a9c45b619aa8"]
 specs["da2dfd8c4e9c2fe0"]=specs["ebd33067cf99fed3"]
 specs["da543137585c19b2"]=specs["01fba62031a1b766"]
 specs["da926cde6a873ede"]=specs["765d732996def801"]
 specs["dab5777bfbbd1a83"]=specs["60b1a9c45b619aa8"]
 specs["db3051fa1d4c2514"]=specs["431129a532d9f4e9"]
 specs["db389caf0158a95a"]=specs["01fba62031a1b766"]
 specs["db42d5128b89d58c"]=specs["10f026a78c8b3faa"]
 specs["db4e0dc0fe0b72dd"]=specs["431129a532d9f4e9"]
 specs["db6dfe5da7c28533"]=specs["1770177dd39fe545"]
 specs["db7d59b7166f34ad"]=specs["00c3cdc49c9ec49a"]
 specs["db89fb73342faaf6"]=specs["01fba62031a1b766"]
 specs["dc64fbf1777b7ee0"]=specs["01fba62031a1b766"]
 specs["dc77649f3e86e4b8"]=specs["60b1a9c45b619aa8"]
 specs["dc9d78a54db6637b"]=specs["6a5e6a35c0e737ca"]
 specs["dcca64e0589fdc5a"]=specs["ebd33067cf99fed3"]
 specs["dcd27935f08e1fa3"]=specs["c07d736a07f14c5f"]
 specs["dcf96504e28aca18"]=specs["fd8b4473d4e5ee41"]
 specs["dd0d469d9bc4d9c2"]=specs["59f12be4589fa7e0"]
 specs["dd123ff44eb680a9"]=specs["daa2ad2647034436"]
 specs["dd25333bdf5f0143"]=specs["4ca4e63e7357d4b4"]
 specs["dd4417fa6a994ef8"]=specs["4f8751204c1164d6"]
 specs["dd7c46205f749c75"]=specs["ebd33067cf99fed3"]
 specs["dd84b13d6a68b18a"]=specs["431129a532d9f4e9"]
 specs["ddcaf179a5cf81b4"]=specs["60b1a9c45b619aa8"]
 specs["de098373dce0621b"]=specs["1770177dd39fe545"]
 specs["de1c1b15bed946d2"]=specs["10f026a78c8b3faa"]
 specs["dea0a51f5aaccf71"]=specs["4f8751204c1164d6"]
 specs["deb5940b710ec583"]=specs["daa2ad2647034436"]
 specs["deeab337e0664f8d"]=specs["00c3cdc49c9ec49a"]
 specs["defeb4a0d0f2327c"]=specs["c07d736a07f14c5f"]
 specs["df37a60991d00617"]=specs["6a5e6a35c0e737ca"]
 specs["df609078420f0304"]=specs["9bd1d43a2847968a"]
 specs["df79659381244c7e"]=specs["c07d736a07f14c5f"]
 specs["dff42d46512945c3"]=specs["c07d736a07f14c5f"]
 specs["e0a4c92d1fd4ba8c"]=specs["1770177dd39fe545"]
 specs["e0b67b19ba91057b"]=specs["4ca4e63e7357d4b4"]
 specs["e0c9f1d6b5b5ec26"]=specs["4ca4e63e7357d4b4"]
 specs["e0d677d6ec2718a5"]=specs["2fe4d041458bbb78"]
 specs["e0e2ac8741cf8e1f"]=specs["60b1a9c45b619aa8"]
 specs["e0eeae016da8c9ed"]=specs["1770177dd39fe545"]
 specs["e12c482c19109645"]=specs["59f12be4589fa7e0"]
 specs["e151092ebb233608"]=specs["01fba62031a1b766"]
 specs["e15680e4c4a89420"]=specs["4ca4e63e7357d4b4"]
 specs["e157d32fd8cea5a2"]=specs["1770177dd39fe545"]
 specs["e17025ba1d43acd3"]=specs["0b593bace7741493"]
 specs["e19c9487c8fe04bb"]=specs["4ca4e63e7357d4b4"]
 specs["e1b01f83f9199fd0"]=specs["00c3cdc49c9ec49a"]
 specs["e1b9e10521b5c4e6"]=specs["10f026a78c8b3faa"]
 specs["e25339f051883b91"]=specs["42d0377a765934fa"]
 specs["e258ac50bdde54a5"]=specs["c07d736a07f14c5f"]
 specs["e2c71b22667de4f3"]=specs["fd8b4473d4e5ee41"]
 specs["e2de2eb424796cd0"]=specs["daa2ad2647034436"]
 specs["e314a6ccf2ca3d68"]=specs["337dfdd8c7b5aaa5"]
 specs["e339bd71c5e1c3fb"]=specs["10f026a78c8b3faa"]
 specs["e34a75ced5257571"]=specs["daa2ad2647034436"]
 specs["e3a98af3e5849f8b"]=specs["fd8b4473d4e5ee41"]
 specs["e3aa0642f33cd7be"]=specs["2fe4d041458bbb78"]
 specs["e3c2ff7999bd66ad"]=specs["60b1a9c45b619aa8"]
 specs["e3ebe4dc9d63d6f0"]=specs["0b593bace7741493"]
 specs["e3f42075fb944b6b"]=specs["4ca4e63e7357d4b4"]
 specs["e3faea78b2e8eb31"]=specs["1770177dd39fe545"]
 specs["e409976fa520130d"]=specs["10f026a78c8b3faa"]
 specs["e4440113675b1396"]=specs["765d732996def801"]
 specs["e4db7d9bf8529fd1"]=specs["1770177dd39fe545"]
 specs["e56058727f24dad3"]=specs["ebd33067cf99fed3"]
 specs["e596a8b12ea4b01e"]=specs["10f026a78c8b3faa"]
 specs["e59cbad64e8f7126"]=specs["ebd33067cf99fed3"]
 specs["e5d2cc87e40a9494"]=specs["01fba62031a1b766"]
 specs["e6004ce2b0193d09"]=specs["2fe4d041458bbb78"]
 specs["e6099efb8be2c4e1"]=specs["00c3cdc49c9ec49a"]
 specs["e62ce506eb451c3e"]=specs["0ce586c27e46f577"]
 specs["e65e193cd2bbba77"]=specs["00c3cdc49c9ec49a"]
 specs["e686766b29c8a4ad"]=specs["c07d736a07f14c5f"]
 specs["e6b1a265acdc64f4"]=specs["2fe4d041458bbb78"]
 specs["e6ce18ec749252c8"]=specs["1770177dd39fe545"]
 specs["e70bc24be172cc99"]=specs["01fba62031a1b766"]
 specs["e70e74cbf79e9038"]=specs["6a5e6a35c0e737ca"]
 specs["e722e122ac44cb28"]=specs["60b1a9c45b619aa8"]
 specs["e765756b51aff144"]=specs["765d732996def801"]
 specs["e76dd8cf454334a3"]=specs["0b593bace7741493"]
 specs["e7d8f74f4a647a38"]=specs["c07d736a07f14c5f"]
 specs["e831ea386e66afbe"]=specs["6a5e6a35c0e737ca"]
 specs["e87afe9e17dac5bd"]=specs["42d0377a765934fa"]
 specs["e8e5ae7779484a1b"]=specs["431129a532d9f4e9"]
 specs["e964f462cc17684e"]=specs["10f026a78c8b3faa"]
 specs["e96ae544c2a1a28c"]=specs["4ca4e63e7357d4b4"]
 specs["e9a2676507489193"]=specs["00c3cdc49c9ec49a"]
 specs["e9ba53b745741dad"]=specs["765d732996def801"]
 specs["ea13b4351811ff8d"]=specs["10f026a78c8b3faa"]
 specs["eaa587b00a8e53ec"]=specs["59f12be4589fa7e0"]
 specs["ead2300b8765f71a"]=specs["0b593bace7741493"]
 specs["eae8d3b48060f118"]=specs["09c3f5fb28005099"]
 specs["eb333b12f792a113"]=specs["ebd33067cf99fed3"]
 specs["eb769b5f32f01f79"]=specs["1770177dd39fe545"]
 specs["eb83a8766c4df3a3"]=specs["01fba62031a1b766"]
 specs["eb901b05bcc07a74"]=specs["0b593bace7741493"]
 specs["ebf705e439e23055"]=specs["60b1a9c45b619aa8"]
 specs["ebfcf8c39ef75869"]=specs["2fe4d041458bbb78"]
 specs["ec2a6695ebc9cd84"]=specs["431129a532d9f4e9"]
 specs["ec42853158d82a2c"]=specs["2fe4d041458bbb78"]
 specs["ec4b730c70987a90"]=specs["ebd33067cf99fed3"]
 specs["ece6042473df5209"]=specs["765d732996def801"]
 specs["ed529405403ded63"]=specs["10f026a78c8b3faa"]
 specs["eda02676a442f609"]=specs["4f8751204c1164d6"]
 specs["ee1333f7fbeaae9e"]=specs["ebd33067cf99fed3"]
 specs["ee2a03abdc5ae112"]=specs["42d0377a765934fa"]
 specs["ee2d571a69ff0e63"]=specs["0b593bace7741493"]
 specs["ee7adb7734868019"]=specs["2fe4d041458bbb78"]
 specs["ee81c2da1250fc41"]=specs["fd8b4473d4e5ee41"]
 specs["ee850eefdcf215c7"]=specs["60b1a9c45b619aa8"]
 specs["eea2dc13231e88f5"]=specs["431129a532d9f4e9"]
 specs["eeb763244e1bbb8b"]=specs["765d732996def801"]
 specs["eebd819169954b16"]=specs["4ca4e63e7357d4b4"]
 specs["ef6c60e8250976cf"]=specs["59f12be4589fa7e0"]
 specs["efdac0b6a7226fcd"]=specs["00c3cdc49c9ec49a"]
 specs["effdfd2386aef629"]=specs["c07d736a07f14c5f"]
 specs["f01ce988ca1138dc"]=specs["00c3cdc49c9ec49a"]
 specs["f02b8ae2f24e8aaf"]=specs["c07d736a07f14c5f"]
 specs["f0388f2d82116ba0"]=specs["2fe4d041458bbb78"]
 specs["f087d1b65fe1cebe"]=specs["60b1a9c45b619aa8"]
 specs["f0b0bb5bb598aa5e"]=specs["0b593bace7741493"]
 specs["f0b60e61beb66c53"]=specs["1770177dd39fe545"]
 specs["f0f3bfd2580f140d"]=specs["0b593bace7741493"]
 specs["f126565114c5c0b5"]=specs["60b1a9c45b619aa8"]
 specs["f14330fd78a9d706"]=specs["01fba62031a1b766"]
 specs["f1516791ba364337"]=specs["4ca4e63e7357d4b4"]
 specs["f1562e59947376c0"]=specs["42d0377a765934fa"]
 specs["f185c0f7a8f2fd5f"]=specs["60b1a9c45b619aa8"]
 specs["f1910130192ba57d"]=specs["fd8b4473d4e5ee41"]
 specs["f19f70af86f4cdb0"]=specs["4f8751204c1164d6"]
 specs["f1af066d761483d5"]=specs["765d732996def801"]
 specs["f2eef185355bae5e"]=specs["10f026a78c8b3faa"]
 specs["f2fc9b59863f63e4"]=specs["4f8751204c1164d6"]
 specs["f3593e14d20087bc"]=specs["00c3cdc49c9ec49a"]
 specs["f369427651435bc3"]=specs["4f8751204c1164d6"]
 specs["f3a423328b796841"]=specs["1770177dd39fe545"]
 specs["f41b7b6fd2c5450f"]=specs["01fba62031a1b766"]
 specs["f4532e147ac39b68"]=specs["ebd33067cf99fed3"]
 specs["f479e48687a13b31"]=specs["2fe4d041458bbb78"]
 specs["f4f6a02a8d944566"]=specs["4ca4e63e7357d4b4"]
 specs["f51f7a17968867a4"]=specs["fd8b4473d4e5ee41"]
 specs["f55b414f840d6b9b"]=specs["09c3f5fb28005099"]
 specs["f5a84a74b7b3fa83"]=specs["42d0377a765934fa"]
 specs["f62ac9b434c6489a"]=specs["00c3cdc49c9ec49a"]
 specs["f66a91cb06a9fcde"]=specs["2fe4d041458bbb78"]
 specs["f672864cd6c4b037"]=specs["0b593bace7741493"]
 specs["f6c30368ef4b02ef"]=specs["673aaffde8041263"]
 specs["f6f783e1679ba0fd"]=specs["4ca4e63e7357d4b4"]
 specs["f6f9e7b4e60dc28e"]=specs["00c3cdc49c9ec49a"]
 specs["f76154acfd6022fb"]=specs["c07d736a07f14c5f"]
 specs["f78b4ba5bd27a3b6"]=specs["00c3cdc49c9ec49a"]
 specs["f7d3407ba392b39a"]=specs["00c3cdc49c9ec49a"]
 specs["f7f232ee26ec35fb"]=specs["765d732996def801"]
 specs["f938ba0b30928342"]=specs["0b593bace7741493"]
 specs["f93d508ad9fa980d"]=specs["2fe4d041458bbb78"]
 specs["f979589ebb9ba083"]=specs["60b1a9c45b619aa8"]
 specs["f9c3f70de26dc2ef"]=specs["60b1a9c45b619aa8"]
 specs["fa37eb0eeef6ac6a"]=specs["01fba62031a1b766"]
 specs["fa7d16e2717ca98e"]=specs["c07d736a07f14c5f"]
 specs["faa9465ab4920986"]=specs["1770177dd39fe545"]
 specs["fabe5208faac500a"]=specs["1770177dd39fe545"]
 specs["fadeb5176fe75538"]=specs["4ca4e63e7357d4b4"]
 specs["fb2534844d614677"]=specs["ebd33067cf99fed3"]
 specs["fb345caa3941e69a"]=specs["765d732996def801"]
 specs["fb62f74d97a72c4a"]=specs["01fba62031a1b766"]
 specs["fb68d4452e09a854"]=specs["00c3cdc49c9ec49a"]
 specs["fba2839df9dee3fe"]=specs["ebd33067cf99fed3"]
 specs["fc067097dce130d1"]=specs["2fe4d041458bbb78"]
 specs["fc0ce32b84ac3e45"]=specs["431129a532d9f4e9"]
 specs["fc22ace05b3981ed"]=specs["00c3cdc49c9ec49a"]
 specs["fcb9bcabb9404915"]=specs["10f026a78c8b3faa"]
 specs["fcea025f970417c9"]=specs["42d0377a765934fa"]
 specs["fd1f3953e73c6dfb"]=specs["4f8751204c1164d6"]
 specs["fd40ed3887c7c62b"]=specs["10f026a78c8b3faa"]
 specs["fdb5edf4d512bade"]=specs["10f026a78c8b3faa"]
 specs["fdc28e442804680d"]=specs["00c3cdc49c9ec49a"]
 specs["fe053a3ede7abdec"]=specs["00c3cdc49c9ec49a"]
 specs["fe0a7081f76f9ab5"]=specs["431129a532d9f4e9"]
 specs["fe2f9f5ccd5e2944"]=specs["3aa870a470bf8f46"]
 specs["fe31f15772b3f6f1"]=specs["431129a532d9f4e9"]
 specs["feb61996c365c131"]=specs["fd8b4473d4e5ee41"]
 specs["feb7708e2fb358ed"]=specs["09c3f5fb28005099"]
 specs["febcd60700d8c0f2"]=specs["c07d736a07f14c5f"]
 specs["fec169c6262e51ba"]=specs["765d732996def801"]
 specs["fee84531c02ba746"]=specs["42d0377a765934fa"]
 specs["ff2127729cb8610e"]=specs["4ca4e63e7357d4b4"]
 specs["ff94197d60a000dc"]=specs["01fba62031a1b766"]
 O.pending={};O.recent={};O.ring={};O.ring_index=0
 local function spec_for(resource)
  return type(resource)=='string'and specs[(resource:lower():match('^#id%[(%x+)%]$')or resource):lower()]or nil
 end
 local function enabled(spec)
  local key=spec.kind=='torso_kit'and'body_armour'or spec.kind
  return D['hide_'..key]==true
 end
 local function valid(c)
  return S.Application.main_world()==O.world and S.Unit.alive(c.unit)==true and S.Unit.debug_name(c.unit)==c.resource
 end
 local function point(u,name)
  -- A batch can outlive its carrier during hellpod/scene transitions.
  if S.Application.main_world()~=O.world or S.Unit.alive(u)~=true then return end
  if S.Unit.has_node(u,name)~=true then return end
  local n=S.Unit.node(u,name);local count=S.Unit.num_scene_graph_items(u)
  if not finite(n)or n%1~=0 or n<1 or not finite(count)or n>count then return end
  local x,y,z=xyz(S.Unit.world_position(u,n));if x then return{x=x,y=y,z=z,node=n}end
 end
 -- Only retain an already three-joint-qualified carrier through animation
 -- disagreement when its full root binding still matches this same owner.
 local function root_bound(c,owner)
  if type(S.Unit.world_rotation)~='function' or type(basis)~='function'then return false end
  local a=point(c.unit,'StingrayEntityRoot');local b=point(owner,'StingrayEntityRoot')
  if not a or not b or(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2>=.000004 then return false end
  if not valid(c)or S.Unit.alive(owner)~=true then return false end
  local ar=basis(S.Unit.world_rotation(c.unit,a.node))
  local br=basis(S.Unit.world_rotation(owner,b.node))
  if not ar or not br then return false end
  for i=1,9 do if math.abs(ar[i]-br[i])>.003 then return false end end
  return true
 end
 local function matches(c,owner,refs)
  if not enabled(c.spec)or not valid(c)then return false end
  for _,name in ipairs(c.spec.nodes)do
   local a=point(c.unit,name);local b=refs[name]
   if b==nil then b=point(owner,name)or false;refs[name]=b end
   if not a or not b or(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2>.000001 then return false end
  end
  return true
 end
 local function restore_record(r)
  if not r.applied then return true end
  if valid(r.part)and S.Unit.has_mesh(r.part.unit,r.key)==true then
   S.Unit.set_mesh_visibility(r.part.unit,r.key,true,'default')
  end
  r.applied=false;return true
 end
 function O.restore()
  if #O.frame==0 then return end
  if S.Application.main_world()~=O.world then O.frame={};return end
  local keep={}
  for _,r in ipairs(O.frame)do
   if not pcall(restore_record,r)then keep[#keep+1]=r;O.failed=true end
  end
  O.frame=keep
 end
 function O.reset(w)
  O.restore();O.world=w;O.parts={};O.seen={};O.owned={};O.owner=nil;O.dirty=true;O.cursor=1;O.batch=nil;O.pending={};O.recent={};O.ring={};O.ring_index=0
 end
 local function add(u,resource,spec)
  -- Re-observation is not another competing owner or another mesh record.
  for _,c in ipairs(O.parts)do if c.unit==u and c.resource==resource and c.spec==spec then return end end
  if #O.parts>=64 then
   -- Equipment swaps keep the avatar but delete its previous clothing units.
   -- Retire invalid entries first, even when they belonged to this owner.
   for i=#O.parts,1,-1 do
    local c=O.parts[i]
    if not valid(c)then O.seen[c.unit]=nil;table.remove(O.parts,i);O.batch=nil end
   end
   if #O.parts>=64 then
    for i,c in ipairs(O.parts)do if c.owner~=O.owner or not O.owner then O.seen[c.unit]=nil;table.remove(O.parts,i);O.batch=nil;break end end
   end
  end
  if #O.parts<64 then O.seen[u]=true;O.parts[#O.parts+1]={unit=u,resource=resource,spec=spec};if not O.batch then O.dirty=true end end
 end
 function O.observe(u,resource)
  if O.failed or type(resource)~='string'then return end
  if O.world~=world then O.reset(world)end
  -- Option refreshes can revisit old armour after an equipment change.
  -- Reject dead/recycled carriers BEFORE named-node or mesh discovery.
  if S.Application.main_world()~=world or S.Unit.alive(u)~=true or S.Unit.debug_name(u)~=resource then return end
  if O.seen[u]then return end
  for _,q in ipairs(O.pending)do if q.unit==u and q.resource==resource then return end end
  local spec=spec_for(resource);if spec then add(u,resource,spec);return end
  if not (D.hide_shoulders or D.hide_legs_under or D.hide_body_armour or D.hide_arm_armour or D.hide_hips_under or D.hide_cape or D.hide_legs or D.hide_hips) or not wanted or #O.pending>=64 or(O.recent[u]and D.time-O.recent[u]<2)then return end
  O.ring_index=O.ring_index%512+1;local old=O.ring[O.ring_index];if old then O.recent[old]=nil end
  O.ring[O.ring_index]=u;O.recent[u]=D.time
  -- Name probes only on skeleton-bearing candidates from the existing census.
  if S.Unit.has_node(u,'chest')~=true and S.Unit.has_node(u,'hips')~=true then return end
  O.pending[#O.pending+1]={unit=u,resource=resource,index=1,key=1}
 end
 local function discover(limit)
  local budget=limit or 32;local steps=0
  while budget>0 and #O.pending>0 and steps<(limit or 32)*4 do
   steps=steps+1
   local q=O.pending[1];local spec=ordered[q.index]
   if not spec or not valid(q)then table.remove(O.pending,1)
   elseif not enabled(spec)then q.index=q.index+1;q.key=1
   else
    local key=spec.meshes[q.key]
    if not key then q.index=q.index+1;q.key=1
    else
     budget=budget-1
     if S.Unit.has_mesh(q.unit,key)==true then add(q.unit,q.resource,spec);q.index=q.index+1;q.key=1
     else q.key=q.key+1 end
    end
   end
  end
 end
 local function refresh_candidates()
  -- Revisit already observed carriers on an explicit option change. A carrier
  -- can contain more than one group; a unit-level seen flag is not sufficient.
  local list={};local seen={}
  local function queue(u,resource)
   if not seen[u]and #list<64 and S.Application.main_world()==O.world
    and S.Unit.alive(u)==true and S.Unit.debug_name(u)==resource then
    seen[u]=true;list[#list+1]={unit=u,resource=resource}
   end
  end
  for _,c in ipairs(O.parts)do queue(c.unit,c.resource)end
  for _,q in ipairs(O.pending)do queue(q.unit,q.resource)end
  local p=pulse or(scope_visual_allowed and scope_visual)or(D.exit_mesh_view and D.exit_mesh_view())
  for _,a in ipairs(p and p.local_parts or{})do
   if S.Unit.alive(a.unit)==true then queue(a.unit,S.Unit.debug_name(a.unit))end
  end
  O.seen={};O.recent={};O.ring={};O.ring_index=0;O.pending={}
  for _,q in ipairs(list)do O.observe(q.unit,q.resource)end
 end
 local function context()
  if not(D.hide_shoulders or D.hide_legs_under or D.hide_body_armour or D.hide_arm_armour or D.hide_hips_under or D.hide_cape or D.hide_legs or D.hide_hips)or not wanted or O.world~=world
   or not player_anchor or player_anchor.world~=world or player_anchor.retired
   or(player_anchor.displaced and not(D.exit_mesh_view and D.exit_mesh_view()))then return end
  local p=pulse or(scope_visual_allowed and scope_visual)or(D.exit_mesh_view and D.exit_mesh_view())
  if not p or p.avatar.unit~=player_anchor.avatar.unit or S.Unit.alive(p.avatar.unit)~=true then return end
  for _,u in ipairs(retired_avatars)do if u==p.avatar.unit then return end end
  return p.avatar.unit
 end
 local function peer_near(owner)
  local x,y,z=head_xyz(owner,nil);if not x then return true end
  local function near(u)
   if u==owner or S.Unit.alive(u)~=true then return false end
   local a,b,c=head_xyz(u,nil);return a and(a-x)^2+(b-y)^2+(c-z)^2<2.25
  end
  for _,a in ipairs(avatars)do if near(a.unit)then return true end end
  for i=math.max(1,#retired_avatars-7),#retired_avatars do if near(retired_avatars[i])then return true end end
  return false
 end
 -- Proximity blocks discovery, not an already proven attachment. Require
 -- its exact current root and reject a root shared with another diver/corpse.
 local function retained_near_peer(c,owner)
  if c.owner~=owner or c.root_owner~=owner or not root_bound(c,owner)then return false end
  for _,a in ipairs(avatars)do
   if a.unit~=owner and S.Unit.alive(a.unit)==true and root_bound(c,a.unit)then return false end
  end
  for _,u in ipairs(retired_avatars)do
   if u~=owner and S.Unit.alive(u)==true and root_bound(c,u)then return false end
  end
  return true
 end
 local function hide(c,applied)
  for _,key in ipairs(c.spec.meshes)do
   if S.Unit.has_mesh(c.unit,key)==true then
    local visible=S.Mesh.visibility(S.Unit.mesh(c.unit,key))
    if visible==true then
     local keys=applied[c]
     if not keys then keys={};applied[c]=keys end
     if not keys[key]then O.frame[#O.frame+1]={part=c,key=key,applied=true};keys[key]=true end
     S.Unit.set_mesh_visibility(c.unit,key,false,'default')
    end
   end
  end
 end
 function O.step(learn)
  -- A show transition restores both related groups before any mesh work.
  -- Initial mixed saved states are valid: each group can be hidden separately.
  if(O.last_arm==true and D.hide_arm_armour~=true)or(O.last_shoulder==true and D.hide_shoulders~=true)then
   D.hide_arm_armour=false;D.hide_shoulders=false
  end
  O.last_arm=D.hide_arm_armour==true;O.last_shoulder=D.hide_shoulders==true
  if not(D.hide_shoulders or D.hide_legs_under or D.hide_body_armour or D.hide_arm_armour or D.hide_hips_under or D.hide_cape or D.hide_legs or D.hide_hips)and #O.frame==0 then
   if O.owner then O.owner=nil;O.owned={};O.batch=nil end
   return
  end
  if O.world~=world then O.reset(world)end
  local owner=context()
  if O.failed then O.restore();O.owner=nil;O.owned={};O.batch=nil;return end
  -- Native vehicle aim can suspend both camera contexts. Restore visibility
  -- while suspended but retain proven identities for fresh validation on return.
  -- A different owner/world still clears them through the existing reset path.
  if not owner then O.restore();O.batch=nil;return end
  local flags=(D.hide_shoulders and 1 or 0)+(D.hide_legs_under and 2 or 0)+(D.hide_body_armour and 4 or 0)+(D.hide_arm_armour and 8 or 0)+(D.hide_hips_under and 16 or 0)+(D.hide_cape and 32 or 0)+(D.hide_legs and 64 or 0)+(D.hide_hips and 128 or 0)
  local changed=O.flags~=flags
  if O.owner~=owner then
   O.restore();O.owner=owner;O.owned={};O.dirty=true;O.batch=nil
   O.spawn_until=D.time+2;O.priority_cursor=0
   for _,c in ipairs(O.parts)do c.owner=nil;c.root_owner=nil end
  end
  if changed then O.flags=flags;O.dirty=true;O.batch=nil;refresh_candidates()end
  local crowded=peer_near(owner)
  local spawning=D.time<(O.spawn_until or 0)
  if crowded then O.batch=nil end
  if not crowded and(changed or(learn and O.last_probe~=D.time))then
   O.last_probe=D.time
   -- Prioritisation is NOT ownership admission. Selected parts must still
   -- pass the normal joint, slot ambiguity and render checks below.
   if spawning and #O.pending>1 then
    for _=1,math.min(4,#O.pending)do
     O.priority_cursor=(O.priority_cursor or 0)%#O.pending+1
     local q=O.pending[O.priority_cursor]
     if valid(q)and root_bound(q,owner)then
      table.remove(O.pending,O.priority_cursor);table.insert(O.pending,1,q);break
     end
    end
   end
   discover(changed and 160 or(spawning and 64 or 32))
  end
  local refs={}
  if not crowded and(learn or changed)and #O.parts>0 then
   if not O.batch or O.dirty then O.batch={index=1,slots={}};O.dirty=false end
   local batch=O.batch
   if not crowded then
    for _=1,(changed and 64 or(spawning and 16 or 4))do
     local c=O.parts[batch.index];if not c then break end;batch.index=batch.index+1
     if matches(c,owner,refs)then
      local slot=c.spec.slot;local found=batch.slots[slot]
      if not found then found={units={},parts={},count=0};batch.slots[slot]=found end
      if not found.units[c.unit]then found.units[c.unit]=true;found.count=found.count+1 end
      found.parts[#found.parts+1]=c
     end
    end
    if batch.index>#O.parts then
     local selected={};local included={}
     for _,v in pairs(batch.slots)do
      local accept=v.count==1
      if v.count>1 then
       -- Layered outfits can have distinct resources sharing one mesh slot.
       -- Every carrier must freshly match this owner AND its full root pose.
       -- Repeated instances of one resource remain ambiguous.
       local resources={};local checked={};accept=true
       for _,c in ipairs(v.parts)do
        if not checked[c.unit]then
         checked[c.unit]=true
         if resources[c.resource]or not matches(c,owner,refs)or not root_bound(c,owner)then accept=false;break end
         resources[c.resource]=true
        end
       end
      end
      if accept then
      for _,c in ipairs(v.parts)do
       -- Recheck entries collected on earlier frames before any root probe.
       if matches(c,owner,refs)then
        selected[#selected+1]=c;included[c]=true;c.owner=owner;c.root_owner=root_bound(c,owner)and owner or nil
       end
      end
     end end
     -- Keep the identity of a previously qualified part through a temporary
     -- pose mismatch. It still must pass fresh ownership before every hide.
     -- A different carrier in its slot overrides this retained identity.
     for _,c in ipairs(O.owned)do
      local slot=batch.slots[c.spec.slot]
      if not included[c]and not slot and enabled(c.spec)and valid(c)then selected[#selected+1]=c end
     end
     O.owned=selected;O.batch=nil
    end
   else O.batch=nil end
  end
  -- Revalidate already-qualified parts before every render callback. No
  -- cached vectors/mesh handles or root-proximity ownership admissions.
  local qualified={};local keep={}
  for _,c in ipairs(O.owned)do
   if enabled(c.spec)and valid(c)then
    keep[#keep+1]=c
    if crowded then
     qualified[c]=retained_near_peer(c,owner)
    elseif matches(c,owner,refs)then
     qualified[c]=true;c.root_owner=root_bound(c,owner)and owner or nil
    elseif c.owner==owner and c.root_owner==owner and root_bound(c,owner)then qualified[c]=true end
   end
  end
  O.owned=keep
  local frames={}
  for _,r in ipairs(O.frame)do
   if qualified[r.part]then frames[#frames+1]=r else
    if not pcall(restore_record,r)then frames[#frames+1]=r;O.failed=true end
   end
  end
  O.frame=frames
  if not O.failed then
   local applied={}
   for _,r in ipairs(O.frame)do if r.applied then
    local keys=applied[r.part];if not keys then keys={};applied[r.part]=keys end;keys[r.key]=true
   end end
   for _,c in ipairs(O.owned)do if qualified[c]then hide(c,applied)end end
  end
 end
 function O.safe(method,...)
  local ok=pcall(O[method],...)
  if not ok then O.failed=true;pcall(O.restore);log('ARMOUR visibility disabled after Lua error; camera remains active') end
 end
 return O
end)()

-- Read-only, build-pinned equipment and render metadata. No native function calls.
D.equipped_reader=(function()
 local api;local failed=false
 local function init()
  local ffi=require('ffi')
  pcall(ffi.cdef,[[void *GetModuleHandleA(const char *); void *GetProcAddress(void *,const char *);]])
  local kernel=ffi.load('kernel32')
  local function symbol(n,t)local p=kernel.GetProcAddress(kernel.GetModuleHandleA('kernel32.dll'),n);assert(p~=nil);return ffi.cast(t,p)end
  local rpm=symbol('ReadProcessMemory','int (*)(void *,const void *,void *,size_t,size_t *)')
  local process=symbol('GetCurrentProcess','void *(*)()')()
  local buf=ffi.new('uint8_t[256]');local got=ffi.new('size_t[1]');local reads=0
  local function read(a,n)
   reads=reads+1;assert(reads<=2048 and a>=65536 and a+n<140737488355328 and n>0 and n<=256,'read bounds')
   assert(rpm(process,ffi.cast('const void *',a),buf,n,got)~=0 and tonumber(got[0])==n,'read unavailable')
   return ffi.string(buf,n)
  end
  local function number(a,t,n)local v=ffi.new(t..'[1]');ffi.copy(v,read(a,n),n);return tonumber(v[0])end
  local function u(a)return number(a,'uint32_t',4)end
  local function ptr(a)return number(a,'uint64_t',8)end
  local function module(n,stamp,size)
   local b=tonumber(ffi.cast('uintptr_t',kernel.GetModuleHandleA(n)));assert(b and b>=65536)
   assert(read(b,2)=='MZ');local pe=u(b+60);assert(pe<4096)
   assert(read(b+pe,4)=='PE\0\0'and u(b+pe+8)==stamp and u(b+pe+80)==size,'unsupported build');return b
  end
  local game=module('game.dll',1790161983,74727424)
  local exe=module(nil,1790149348,60719104)
  assert(read(exe+4231950,16)=="\255\021\132\231\254\000\193\232\002\139\200\232\162\069\201\255",'engine layout mismatch')
  assert(read(exe+2873488,7)=="\139\129\200\000\000\000\195",'engine layout mismatch')
  assert(read(exe+2893232,62)=="\068\139\129\200\000\000\000\051\192\069\133\192\116\042\076\139\137\208\000\000\000\102\102\102\015\031\132\000\000\000\000\000\139\200\072\003\201\073\139\012\201\059\145\208\000\000\000\116\012\255\192\065\059\192\117\232\184\255\255\255\255\195",'engine layout mismatch')
  assert(read(exe+2878352,23)=="\072\137\092\036\016\087\072\131\236\032\072\141\185\216\001\000\000\072\139\218\072\131\063",'engine layout mismatch')
  assert(read(exe+2878447,24)=="\072\137\004\209\255\003\072\139\063\139\019\072\129\199\224\001\000\000\072\131\063\000\117\175",'engine layout mismatch')
  assert(read(game+10137427,7)=="\072\139\013\198\180\151\002",'inventory layout mismatch')
  assert(read(game+7888539,4)=="\072\139\069\096",'inventory layout mismatch')
  assert(read(game+7888547,7)=="\077\105\206\208\001\000\000",'inventory layout mismatch')
  assert(read(game+5518938,7)=="\072\139\029\039\053\222\002",'connector layout mismatch')
  assert(read(game+5518995,11)=="\072\105\193\156\000\000\000\072\003\067\056",'connector layout mismatch')
  assert(read(game+9196248,4)=="\065\139\071\004",'connector layout mismatch')
  assert(read(game+9192121,7)=="\072\139\067\056\139\004\144",'connector layout mismatch')
  local function handle(unit)
   local v=tonumber(ffi.cast('uintptr_t',unit));assert(v and v>=0 and v<4294967296)
   return math.floor(v/4) -- Verified Lua Unit bindings shift the tagged handle by two.
  end
  local function lookup(a,key,limit)
   local data=ptr(a);local cap=u(a+8);local empty=u(a+12);local mul=u(a+16)
   assert(cap>0 and cap<=limit)
   local start=((key%65536)*mul+math.floor(key/65536)*(mul%65536)*65536)%4294967296
   for i=0,math.min(cap,64)-1 do local row=data+8*((start+i)%cap);local found=u(row)
    if found==key then return u(row+4)end;if found==empty then break end
   end
   error('entry unavailable')
  end
  local function snapshot(owner)
   reads=0;local guards={};local seen={};local rows={};local meshes=0
   local function guard(a,n)local s=read(a,n);guards[#guards+1]={a,s};return s end
   local function gp(a)guard(a,8);return ptr(a)end
   local function gu(a)guard(a,4);return u(a)end
   local pm=gp(game+0x3326468);local em=gp(game+0x346bf98);local wm=gp(game+0x3326420);local im=gp(game+0x3326738)
   local mode=gp(game+0x347cef0);local local_player=gp(mode+0xb398)
   local count=gu(pm+0x84);assert(count>0 and count<=4)
   local pi
   for i=0,count-1 do if ptr(pm+0x2c8+0x38*i)==local_player then assert(not pi,'ambiguous owner');pi=i;guard(pm+0x2c8+0x38*i,8)end end
   assert(pi,'local player unavailable')
   local ref=gu(pm+0x3a8+0x20*pi)
   local ai=lookup(em+0xf22ec8,ref,1048576);assert(ai<1048576)
   local av=em+0xf32f18+24*ai;guard(av,24)
   assert(u(av)==0x294dfa97 and u(av+4)==0x4d1c334d and u(av+20)%2==1)
   local avatar=u(av+8);local avatar_handle=u(av+12);assert(handle(owner)==avatar_handle,'camera owner mismatch')
   local wi=lookup(wm+0x30,avatar,1048576);local ii=lookup(im+0x28,avatar,1048576);assert(wi<10000 and ii<10000)
   local hand=gu(gp(wm+0x60)+wi*0x1d0)
   local inv=gp(im+0x50)+ii*0x30;guard(inv,32)
   local pool=gp(exe+0x1a100f0);local slots=gp(pool+0x88);local generations=gp(pool+0xa0);local limit=gu(pool+0x98)
   local function object(h)
    local slot=h%0x400000;assert(h>0 and h<1073741824 and slot<limit)
    assert(guard(generations+slot,1):byte()==math.floor(h/0x400000),'expired unit')
    local obj=gp(slots+slot*8);assert(gu(obj+8)==h and ptr(obj)==exe+0x1676d80,'unit class changed');return obj
   end
   object(avatar_handle)
   local function visit(obj,category,held,depth)
    assert(depth<=8 and #rows<32 and not seen[obj],'attachment bounds/cycle');seen[obj]=true
    local h=u(obj+8);assert(h~=avatar_handle and object(h)==obj,'foreign unit')
    local n=gu(obj+0xc8);assert(n<=64);local list=gp(obj+0xd0);local names={};local keys={}
    -- Names are values, not retained mesh pointers. The visibility layer checks
    -- each name again before use; retain only lifetime/list/link guards.
    for j=0,n-1 do local m=ptr(list+j*16);local hash=u(m+0xd0);local key=string.format('%08x',hash)
     if not keys[key]then keys[key]=true;names[#names+1]=key;meshes=meshes+1;assert(meshes<=256)end
    end
    rows[#rows+1]={handle=h,category=category,held=held,meshes=names}
    local child=gp(obj+0x1d8)
    while child~=0 do visit(child,category,held,depth+1);child=gp(child+0x1e0)end
   end
   local equipped={}
   for i,category in ipairs({'primary','secondary','support','backpack'})do
    local entity=u(inv+(i-1)*4)
    if entity~=0 then
     assert(entity~=avatar);local ei=lookup(em+0xf1aeb0,entity,1048576);assert(ei<1048576)
     local desc=em+0xf32f18+24*ei;guard(desc,24);assert(u(desc+8)==entity and u(desc+20)%2==1)
     equipped[entity]={category=category,held=entity==hand}
     visit(object(u(desc+12)),category,entity==hand,0)
    end
   end
   -- Simulated feed links are separate units, not scene children. Resolve
   -- the equipped pack's runtime link and require reciprocal weapon ownership.
   -- No resource names, model hashes, proximity tests or world scans.
   local pack=u(inv+12)
   if pack~=0 then
    local bm=gp(game+0x3326b88)
    if bm~=0 then
     local ok,bi=pcall(lookup,bm+0x18,pack,1048576)
     if ok and bi<gu(bm+8) and bi<10000 then
      local bd=gp(gp(bm+0x30)+bi*8);guard(bd,24)
      assert(u(bd+8)==pack and u(bd+20)%2==1,'connector pack changed')
      local link=gp(bm+0x38)+bi*0x9c;guard(link,8)
      local belt= u(link);local weapon=u(link+4);local gear=equipped[weapon]
      if belt~=0 and gear and gear.category~='backpack' then
       local lm=gp(game+0x33268a8)
       local li=lookup(lm+0x18,weapon,1048576);assert(li<gu(lm+8) and li<10000)
       local ld=gp(gp(lm+0x30)+li*8);guard(ld,24)
       assert(u(ld+8)==weapon and u(ld+20)%2==1,'connector weapon changed')
       assert(gu(gp(lm+0x38)+li*4)==pack,'connector ownership changed')
       local obj=object(belt)
       if not seen[obj]then visit(obj,gear.category,gear.held,0)end
      end
     end
    end
   end
   return {rows=rows,guards=guards,owner=owner}
  end
  local function valid(s)
   reads=0
   for _,g in ipairs(s.guards)do if read(g[1],#g[2])~=g[2]then return false end end
   return true
  end
  -- Lightweight read-only identity proof, independent of equipment visibility.
  local function local_owner()
   reads=0
   local pm=ptr(game+0x3326468);local em=ptr(game+0x346bf98)
   local mode=ptr(game+0x347cef0);local player=ptr(mode+0xb398)
   local count=u(pm+0x84);assert(count>0 and count<=4)
   local pi
   for i=0,count-1 do if ptr(pm+0x2c8+0x38*i)==player then assert(pi==nil,'ambiguous local player');pi=i end end
   assert(pi~=nil,'local player unavailable')
   local ref=u(pm+0x3a8+0x20*pi);local ai=lookup(em+0xf22ec8,ref,1048576)
   assert(ai<1048576);local address=em+0xf32f18+24*ai;local record=read(address,24)
   assert(u(address)==0x294dfa97 and u(address+4)==0x4d1c334d)
   assert(u(address+16)==ref and u(address+20)%2==1)
   local h=u(address+12);local slot=h%0x400000;assert(h>0 and h<1073741824)
   local pool=ptr(exe+0x1a100f0);local slots=ptr(pool+0x88);local generations=ptr(pool+0xa0)
   assert(slot<u(pool+0x98)and read(generations+slot,1):byte()==math.floor(h/0x400000))
   local obj=ptr(slots+slot*8);assert(u(obj+8)==h and ptr(obj)==exe+0x1676d80)
   assert(ptr(game+0x3326468)==pm and ptr(game+0x346bf98)==em and ptr(game+0x347cef0)==mode)
   assert(ptr(mode+0xb398)==player and u(pm+0x84)==count and ptr(pm+0x2c8+0x38*pi)==player)
   assert(u(pm+0x3a8+0x20*pi)==ref and lookup(em+0xf22ec8,ref,1048576)==ai and read(address,24)==record)
   assert(ptr(slots+slot*8)==obj and read(generations+slot,1):byte()==math.floor(h/0x400000))
   return h
  end
  return {handle=handle,snapshot=snapshot,valid=valid,local_owner=local_owner}
 end
 return {get=function()
  if failed then return end
  if not api then local ok,v=pcall(init);if not ok then failed=true;log('GEAR native reader unavailable: '..tostring(v));return end;api=v end
  return api
 end}
end)()

D.equipped_visibility=(function()
 local N={units={},applied={},cursor=0};local api;local snapshot;local next_sample=0;local last_world
 local function valid_unit(u,h)
  return world==last_world and S.Application.main_world()==world and S.Unit.alive(u)==true and api.handle(u)==h
 end
 local function meshkey(hash)
  local k=S.IdString32.from_hex(hash);assert(type(k)=='userdata','mesh key unavailable');return k
 end
 function N.restore()
  for _,c in ipairs(N.applied)do
   if api and valid_unit(c.unit,c.handle)then
    for _,m in ipairs(c.meshes)do if m.visible then
     local key=meshkey(m.hash)
     if S.Unit.has_mesh(c.unit,key)==true then S.Unit.set_mesh_visibility(c.unit,key,true,'default')end
    end end
   end
  end
  N.applied={}
 end
 local function owner()
  if not wanted or not world or S.Application.main_world()~=world or not player_anchor or player_anchor.world~=world or player_anchor.retired then return end
  local p=pulse or(scope_visual_allowed and scope_visual)or(D.exit_mesh_view and D.exit_mesh_view())
  if p and p.avatar.unit==player_anchor.avatar.unit and S.Unit.alive(p.avatar.unit)==true then return p.avatar.unit end
 end
 local function selected(r)
  if r.category=='backpack'then return D.hide_backpacks end
  return D[(r.held and 'hide_held_'or'hide_stowed_')..r.category]
 end
 local function current(s)local ok,v=pcall(api.valid,s);return ok and v end
 function N.observe(u)
  if not api or not snapshot then return end
  local h=api.handle(u)
  if snapshot.handles[h]then N.units[h]=u end
 end
 function N.step(learn)
  if N.disabled then return end
  local o=owner()
  if not o then N.restore();snapshot=nil;N.units={};return end
  if world~=last_world then N.restore();last_world=world;snapshot=nil;N.units={}end
  local enabled=D.hide_backpacks
  for _,category in ipairs({'primary','secondary','support'})do enabled=enabled or D['hide_held_'..category]or D['hide_stowed_'..category]end
  if not enabled then N.restore();snapshot=nil;return end
  api=api or D.equipped_reader.get();if not api then return end
  local checked=snapshot
  local stale=snapshot and(snapshot.owner~=o or not current(snapshot))
  -- Reloads can rebuild another equipped item's attachment tree. Refresh the
  -- bounded equipment snapshot now, instead of exposing all gear until the poll.
  -- No world enumeration here; existing observed unit handles are reused.
  if stale then N.restore();snapshot=nil end
  if stale or(learn and D.time>=next_sample)then
   next_sample=D.time+.15
   local ok,s=pcall(api.snapshot,o)
   if ok then
    N.restore();snapshot=s;snapshot.handles={}
    for _,r in ipairs(s.rows)do snapshot.handles[r.handle]=true end
    for h in pairs(N.units)do if not snapshot.handles[h]then N.units[h]=nil end end
   else
    N.restore();snapshot=nil
    if D.time>=(N.error_at or 0)then N.error_at=D.time+10;log('GEAR equipped reader waiting: '..tostring(s))end
   end
  end
  if not snapshot then return end
  if learn then
   local cache=D.discovery_cache
   if cache and cache.world==world and type(cache.list)=='table'and #cache.list>0 then
    for _=1,math.min(128,#cache.list)do N.cursor=N.cursor%#cache.list+1;N.observe(cache.list[N.cursor])end
   end
  end
  -- Every render validates the retained ownership/generation/link guards before writing.
  if checked~=snapshot and not current(snapshot)then N.restore();snapshot=nil;return end
  N.restore()
  local changed=0
  for _,r in ipairs(snapshot.rows)do if selected(r)then
   local u=N.units[r.handle]
   if u and valid_unit(u,r.handle)then
    local c={unit=u,handle=r.handle,meshes={}};N.applied[#N.applied+1]=c
    for _,hash in ipairs(r.meshes)do
     local key=meshkey(hash)
     if S.Unit.has_mesh(u,key)==true then
      local v=S.Mesh.visibility(S.Unit.mesh(u,key))
      if type(v)=='boolean'then c.meshes[#c.meshes+1]={hash=hash,visible=v};if v then S.Unit.set_mesh_visibility(u,key,false,'default');changed=changed+1 end end
     end
    end
   end
  end end
  if changed>0 and not N.reported then N.reported=true;log('GEAR engine-owned equipment meshes active; no resource-name matching')end
 end
 function N.safe(method,...)
  local ok,err=pcall(N[method],...)
  if not ok then pcall(N.restore);N.disabled=true;log('GEAR equipped visibility stopped: '..tostring(err))end
 end
 return N
end)()

gear_visibility=(function()
 local V={records={},seen={},world=nil,owner=nil,cursor=0,disabled=false}
 local by_name={};for _,s in ipairs(gear_specs)do by_name[s.hash]=s;by_name[s.path]=s end
 local function spec_for(name)
  if type(name)~='string'then return end
  return by_name[name]or by_name[(name:match('^#ID%[(%x+)%]$')or name):lower()]
 end
 local function valid(c)
  return S.Application.main_world()==V.world and S.Unit.alive(c.unit)==true and ((c.dynamic_name and S.Unit.debug_name(c.unit)==c.dynamic_name)or(not c.dynamic_name and spec_for(S.Unit.debug_name(c.unit))==c.spec))
 end
 local function point(u,name,rotation)
  if S.Unit.alive(u)~=true or S.Unit.has_node(u,name)~=true then return end
  local node=S.Unit.node(u,name);if not finite(node)or node<1 or node%1~=0 then return end
  local x,y,z=xyz(S.Unit.world_position(u,node));if not x then return end
  return{x=x,y=y,z=z,b=rotation and basis(S.Unit.world_rotation(u,node))or nil}
 end
 local function distance(a,b)
  if not a or not b then return math.huge end
  return(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2
 end
 local function offset(p,r)
  if not p or not r or not p.b or not r.b then return end
  local x,y,z=p.x-r.x,p.y-r.y,p.z-r.z;local b=r.b
  local t={x*b[1]+y*b[2]+z*b[3],x*b[4]+y*b[5]+z*b[6],x*b[7]+y*b[8]+z*b[9]}
  for i=1,7,3 do for j=1,7,3 do t[#t+1]=p.b[i]*b[j]+p.b[i+1]*b[j+1]+p.b[i+2]*b[j+2]end end
  return t
 end
 local function agrees(a,b)
  if not a or not b then return false end
  for i=1,12 do if math.abs(a[i]-b[i])>(i<=3 and .003 or .015)then return false end end
  return true
 end
 local function aligned(a,b)
  if distance(a,b)>.000004 or not a.b or not b.b then return false end
  for i=1,9 do if math.abs(a.b[i]-b.b[i])>.003 then return false end end
  return true
 end
 local function key_for(k)
  if k.name then return k.name end
  if type(S.IdString32)~='table'or type(S.IdString32.from_hex)~='function'then return end
  local key=S.IdString32.from_hex(k.hash)
  -- Hash objects are names, never integer mesh indexes. Never retain these
  -- temporary engine objects or mesh handles across a callback/frame.
  if type(key)=='userdata'then return key end
 end
 local function verified_key(c,k)
  if not valid(c)then return end
  local key=key_for(k);if key==nil or S.Unit.has_mesh(c.unit,key)~=true then return end
  return key
 end
 local function mesh(c,k)
  local key=verified_key(c,k);if key then return S.Unit.mesh(c.unit,key),key end
 end
 local function restore_one(c)
  if not c.applied then return end
  if valid(c)then for _,h in ipairs(c.applied)do
   if h.visible==true then local key=verified_key(c,h.key);if key then S.Unit.set_mesh_visibility(c.unit,key,true,'default')end end
  end end
  c.applied=nil
 end
 function V.restore()
  for _,c in ipairs(V.records)do
   if c.applied and D.time>=(c.restore_retry or 0)then
    local ok=pcall(restore_one,c)
    if ok then c.restore_retry=nil else
     c.restore_retry=D.time+1;V.disabled=true
     if not V.restore_warned then V.restore_warned=true;log('GEAR restore unavailable; remaining records restored, new hiding disabled')end
    end
   end
  end
 end
 local function abandon(c)
  restore_one(c);c.learn={};c.link=nil;c.owner=nil
 end
 function V.observe(u,name)
  if V.disabled then return end
  if V.world~=world then V.restore();V.records={};V.seen={};V.owner=nil;V.world=world;V.cursor=0;V.pending={};V.probed=setmetatable({},{__mode="k"});V.probe=nil end
  if V.seen[u]then return end
  local spec=spec_for(name);if not spec then if V.dynamic_observe then V.dynamic_observe(u,name)end;return end;if #spec.meshes==0 then return end
  if spec.category and not(D['hide_stowed_'..spec.category]or D['hide_held_'..spec.category])then return end
  if #V.records>=64 and D.time>=(V.next_prune or 0)then
   V.next_prune=D.time+1
   local keep={};V.seen={};for _,c in ipairs(V.records)do if valid(c)then keep[#keep+1]=c;V.seen[c.unit]=true end end;V.records=keep
  end
  if #V.records>=64 then
   for i,c in ipairs(V.records)do if(not c.owner or c.owner~=V.owner)and not c.applied then V.seen[c.unit]=nil;table.remove(V.records,i);break end end
  end
  if #V.records<64 then V.seen[u]=true;V.records[#V.records+1]={unit=u,spec=spec,learn={}}end
 end
 local function context()
  if not wanted or V.world~=world or S.Application.main_world()~=world or not player_anchor or player_anchor.world~=world or player_anchor.retired then return end
  local p=pulse or(scope_visual_allowed and scope_visual)or(D.exit_mesh_view and D.exit_mesh_view())
  if not p or p.avatar.unit~=player_anchor.avatar.unit or S.Unit.alive(p.avatar.unit)~=true then return end
  return p.avatar.unit
 end
 local function references(owner)
  return{pack=point(owner,'backpack',true),support=point(owner,'support',true),mg=point(owner,'support_mg',true),
   left=point(owner,'attach_hand_l',false),right=point(owner,'attach_hand_r',false),
   sling=(D.hide_stowed_primary or D.hide_stowed_melee)and point(owner,'sling',true)or nil,pistol=(D.hide_stowed_secondary or D.hide_stowed_melee)and point(owner,'pistol',true)or nil}
 end
 local function peer_close(owner)
  local x,y,z=head_xyz(owner,nil);if not x then return true end
  for _,a in ipairs(avatars)do if a.unit~=owner and not retired(a.unit)and S.Unit.alive(a.unit)==true then
   local ax,ay,az=head_xyz(a.unit,nil)
   if ax and(x-ax)^2+(y-ay)^2+(z-az)^2<2.25 then return true end
  end end
  return false
 end
 local function held_ambiguous(owner)
  if peer_close(owner)then return true end
  local x,y,z=head_xyz(owner,nil);if not x then return true end
  local corpses=retired_avatars or{}
  for i=math.max(1,#corpses-15),#corpses do
   local u=corpses[i]
   if u~=owner and S.Unit.alive(u)==true then
    local a,b,c=head_xyz(u,nil)
    if not a or(a-x)^2+(b-y)^2+(c-z)^2<2.25 then return true end
   end
  end
  return false
 end
 local function connector_parent(c,refs)
  refs.connectors=refs.connectors or{}
  local cached=refs.connectors[c.unit];if cached~=nil then return cached or nil end
  if not valid(c)then refs.connectors[c.unit]=false;return end
  local root=point(c.unit,'StingrayEntityRoot',true)
  local p={root=root}
  if c.spec.kind=='backpack'and root and refs.pack and aligned(root,refs.pack)then
   p.pack=true;p.attach=point(c.unit,'hose_attach',false);p.attach_offset=point(c.unit,'hose_attach_offset',false);p.parking=point(c.unit,'hose_parking',false)
  end
  p.held=distance(root,refs.left)<.000004 or distance(root,refs.right)<.000004
  p.stowed=not p.held and c.owner==V.owner and c.link and not c.link.direct and not c.link.connector and agrees(offset(root,refs[c.link.name]),c.link.offset)
  if p.stowed and c.spec.connector_node then p.socket=point(c.unit,c.spec.connector_node,false)end
  refs.connectors[c.unit]=p;return p
 end
 local function connector_matches(c,refs,owner)
  local cfg=c.spec.connector;local packs={};local sockets={};local held=false
  for _,p in ipairs(V.records)do
   if p.spec.hash==cfg.pack or p.spec.hash==cfg.weapon then
    local pose=connector_parent(p,refs)
    if pose then
     if p.spec.hash==cfg.pack and pose.pack then pose.unit=p.unit;packs[#packs+1]=pose end
     if p.spec.hash==cfg.weapon then
      if pose.held then held=true end
      if pose.stowed and pose.socket then sockets[#sockets+1]={unit=p.unit,point=pose.socket}end
     end
    end
   end
  end
  -- The hand transition wins even if the flexible belt is still catching up.
  if held or #packs==0 then return false end
  -- Live flamer capture: the root follows the local pack feed to <1mm, but
  -- the free end does not occupy the parking node while the gun is stowed.
  -- The matched feed root identifies a component of the directly owned pack,
  -- including when no matching weapon is carried. A drawn weapon still vetoes.
  local root=point(c.unit,'StingrayEntityRoot',false)
  local previous=c.owner==owner and c.link and c.link.connector and c.link or nil
  if previous and previous.target=='pack_feed'then
   for _,p in ipairs(packs)do if p.unit==previous.pack then
    if distance(root,p[previous.attach])<.0004 then previous.confirmed=D.time;return previous end
   end end
  end
  for _,p in ipairs(packs)do
   for _,name in ipairs({'attach','attach_offset'})do if distance(root,p[name])<.000004 then
    return{connector=true,pack=p.unit,attach=name,target='pack_feed',confirmed=D.time}
   end end
  end
  local ends={};for _,name in ipairs({'boss','chain_01','chain_12','end'})do local p=point(c.unit,name,false);if p then p.node_name=name;ends[#ends+1]=p end end
  if previous and previous.target~='pack_feed'then
   for _,p in ipairs(packs)do if p.unit==previous.pack then
    -- Keep a proved local connection through small solver motion. A held gun,
    -- missing pack, missing endpoint or clearly detached belt still wins.
    local a=point(c.unit,previous.first,false);local b=point(c.unit,previous.second,false)
    local target=previous.target=='parking'and p.parking or nil
    if previous.target=='weapon'then for _,s in ipairs(sockets)do if s.unit==previous.weapon then target=s.point end end end
    local da=distance(a,p[previous.attach]);local db=distance(b,target)
    if da<.0004 and db<.0004 then previous.confirmed=D.time;return previous end
    if da<.0025 and db<.0025 and D.time-(previous.confirmed or -10)<=.08 then return previous end
   end end
  end
  for _,p in ipairs(packs)do
   for i,a in ipairs(ends)do
    if distance(a,p.attach)<.000025 or distance(a,p.attach_offset)<.000025 then
     for j,b in ipairs(ends)do if i~=j then
      if distance(b,p.parking)<.000025 then return{connector=true,pack=p.unit,first=a.node_name,second=b.node_name,attach=distance(a,p.attach)<.000025 and'attach'or'attach_offset',target='parking',confirmed=D.time}end
      for _,socket in ipairs(sockets)do if distance(b,socket.point)<.000025 then return{connector=true,pack=p.unit,first=a.node_name,second=b.node_name,attach=distance(a,p.attach)<.000025 and'attach'or'attach_offset',target='weapon',weapon=socket.unit,confirmed=D.time}end end
     end end
    end
   end
  end
  return false
 end
 local function magazine_matches(c,refs,owner)
  local attachment=c.spec.kind=='attachment'
  local node_key=attachment and 'attachment_nodes'or 'magazine_nodes'
  local cache_key=attachment and 'attachments'or 'magazines'
  local root=point(c.unit,'StingrayEntityRoot',true)
  if not root or not root.b then return false end
  refs[cache_key]=refs[cache_key]or{}
  for _,parent in ipairs(V.records)do
   if parent.spec.kind=='rifle'and parent.spec[node_key] and parent.owner==owner and parent.link and not parent.link.direct and not parent.link.connector then
    local sockets=refs[cache_key][parent.unit]
    if sockets==nil then
     sockets={};refs[cache_key][parent.unit]=sockets
     -- Recheck ownership against this callback's pose. A drawn, dropped or
     -- stale weapon cannot lend ownership to a nearby loose magazine.
     if valid(parent)then
      local pr=point(parent.unit,'StingrayEntityRoot',true)
      local held=parent.link.held and D['hide_held_'..(parent.spec.category or 'support')]and not held_ambiguous(owner)and(distance(pr,refs.left)<.000004 or distance(pr,refs.right)<.000004)
      if held or(not parent.link.held and distance(pr,refs.left)>=.000004 and distance(pr,refs.right)>=.000004 and agrees(offset(pr,refs[parent.link.name]),parent.link.offset))then
       for _,name in ipairs(parent.spec[node_key])do
        local p=point(parent.unit,name,true);if p then sockets[#sockets+1]={name=name,pose=p}end
       end
      end
     end
    end
    for _,socket in ipairs(sockets)do if aligned(root,socket.pose)then return{magazine=true,parent=parent.unit,node=socket.name}end end
   end
  end
  return false
 end
 local function check(c,refs,owner,learn,near_peer)
  if c.dynamic_name and held_ambiguous(owner)then abandon(c);return false end
  if not valid(c)then abandon(c);return false end
  if c.spec.connector then
   local link=connector_matches(c,refs,owner)
   if link then c.owner=owner;c.link=link;return true end
   abandon(c);return false
  end
  if c.spec.kind=='magazine'or c.spec.kind=='attachment'then
   local link=magazine_matches(c,refs,owner)
   if link then c.owner=owner;c.link=link;return true end
   abandon(c);return false
  end
  local root=point(c.unit,'StingrayEntityRoot',true)
  if not root or not root.b then abandon(c);return false end
  -- A held socket always wins, even during a draw animation or native ADS.
  if distance(root,refs.left)<.000004 or distance(root,refs.right)<.000004 then
   if c.spec.kind=='rifle'and D['hide_held_'..(c.spec.category or 'support')]and not held_ambiguous(owner)then
    c.owner=owner;c.link={held=true};return true
   end
   abandon(c);return false
  end
  if c.link and c.link.held then abandon(c)end
  if c.spec.kind=='backpack'and refs.pack and aligned(root,refs.pack)then c.owner=owner;c.link={name='pack',direct=true};return true end
  local stowed_distance=distance(root,c.spec.category=='secondary'and refs.pistol or refs.pack)
  if c.spec.category=='melee'then
   stowed_distance=math.min(distance(root,refs.sling),distance(root,refs.pistol),distance(root,refs.support),distance(root,refs.mg))
  end
  if stowed_distance>.81 then abandon(c);return false end
  if c.owner==owner and c.link and not c.link.direct then
   if agrees(offset(root,refs[c.link.name]),c.link.offset)then return true end
   abandon(c)
  end
  if not learn or near_peer then c.learn={};return false end
  for _,name in ipairs(c.spec.stowed_shield and{'pack'}or(c.spec.category=='melee'and{'sling','pistol','mg','support'}or(c.spec.category=='primary'and{'sling'}or(c.spec.category=='secondary'and{'pistol'}or{'mg','support'}))))do
   local ref=refs[name];local pose=offset(root,ref)
   if pose then
    local a=c.learn[name]
    if not a or not agrees(pose,a.offset)or D.time-a.last>(V.learn_gap or .25) then
     c.learn[name]={offset=pose,ref=ref,first=D.time,last=D.time,count=1}
    else
     a.last=D.time;a.count=a.count+1
     local turned=false;for i=1,9 do if math.abs(ref.b[i]-a.ref.b[i])>.12 then turned=true end end
     -- Stationary proximity never acquires a slung weapon. Require a rigid
     -- relative pose over several samples AND actual local socket motion.
     if a.count>=3 and D.time-a.first>=.10 and(distance(ref,a.ref)>.0025 or turned)then
      c.owner=owner;c.link={name=name,offset=a.offset};return true
     end
    end
   end
  end
  return false
 end
 local function selected(c)
  if c.spec.kind=='magazine'or c.spec.kind=='attachment'then
   for _,p in ipairs(V.records)do if c.link and p.unit==c.link.parent then return selected(p)end end
   return false
  end
  if c.spec.kind=='backpack'then return D.hide_backpacks end
  return D[(c.link and c.link.held and 'hide_held_'or'hide_stowed_')..(c.spec.category or 'support')]
 end
 local function hide(c)
  if not selected(c)then restore_one(c);return end
  if c.applied then
   for _,h in ipairs(c.applied)do if h.visible==true then local key=verified_key(c,h.key);if key then S.Unit.set_mesh_visibility(c.unit,key,false,'default')end end end
   return
  end
  c.applied={}
  for _,k in ipairs(c.spec.meshes)do
   local m,key=mesh(c,k)
   if m then
    local visible=S.Mesh.visibility(m)
    if type(visible)=='boolean'then
     local h={key=k,visible=visible};c.applied[#c.applied+1]=h
     if visible then S.Unit.set_mesh_visibility(c.unit,key,false,'default')end
    end
   end
  end
 end
 local pack_paths={};for _,spec in ipairs(gear_specs)do if spec.kind=='backpack'and spec.path then pack_paths[#pack_paths+1]=spec.path end end
 local function supply_priority(owner,refs,count)
  if not D.hide_backpacks or not refs.pack or count>=8 then return count end
  -- Once a local backpack is freshly validated, the ordinary render checks
  -- already maintain it. Poll only while that attachment has no known pack.
  for _,c in ipairs(V.records)do
   if c.owner==owner and c.spec.kind=='backpack'and c.link and c.link.direct then return count end
  end
  if D.time>=(V.supply_at or 0)and type(S.World.units_by_resource)=='function'then
   V.supply_at=D.time+.05
   V.pack_index=(V.pack_index or 0)%#pack_paths+1
   local ok,list=pcall(S.World.units_by_resource,world,pack_paths[V.pack_index])
   if ok and type(list)=='table'then
    local n=0
    for _,u in pairs(list)do
     n=n+1;if n>16 then break end
     if S.Unit.alive(u)==true then
      local name=S.Unit.debug_name(u);local spec=spec_for(name)
      if spec and spec.kind=='backpack' then V.observe(u,name)end
     end
    end
   end
  end
  for _,c in ipairs(V.records)do
   if count<8 and c.spec.kind=='backpack' and c.owner~=owner
    and(not c.spec.stowed_shield or aligned(point(c.unit,'StingrayEntityRoot',true),refs.pack))then
    -- No proximity shortcut: check requires the existing exact pack-socket
    -- position AND orientation match. Learning is disabled for this fast path.
    if check(c,refs,owner,false,false)then hide(c);count=count+1 end
   end
  end
  return count
 end

 -- Unknown resources may reuse native mesh layouts. Probe only named keys;
 -- never enumerate numeric mesh indices or hide a whole arbitrary unit.
 local dynamic_templates={}
 for _,spec in ipairs(gear_specs)do
  if not spec.connector and #spec.meshes>0 and #spec.meshes<=64 then
   dynamic_templates[#dynamic_templates+1]=spec
  end
 end
 function V.dynamic_observe(u,name)
  if not wanted or type(name)~='string' or #name>512 then return end
  V.probed=V.probed or setmetatable({},{__mode='k'});V.pending=V.pending or{}
  local previous=V.probed[u]
  if previous and previous.name==name and D.time<previous.until_time then return end
  if #V.pending>=16 then return end
  V.probed[u]={name=name,until_time=D.time+5}
  V.pending[#V.pending+1]={unit=u,name=name,template=1,mesh=1,matches={}}
 end
 local function dynamic_near(q,owner,refs)
  if q.unit==owner or S.Unit.alive(q.unit)~=true or S.Unit.debug_name(q.unit)~=q.name then return false end
  -- Character/corpse roots cannot enter equipment discovery.
  if S.Unit.has_node(q.unit,'head')==true or S.Unit.has_node(q.unit,'Head')==true or S.Unit.has_node(q.unit,'backpack')==true then return false end
  local root=point(q.unit,'StingrayEntityRoot',false)
  return math.min(distance(root,refs.pack),distance(root,refs.left),distance(root,refs.right),distance(root,refs.support),distance(root,refs.pistol),distance(root,refs.sling))<2.25
 end
 local function dynamic_finish(q)
  local category,chosen;local meshes,nodes,mags={},{},{};local seen,ns,ms={},{},{}
  for _,spec in ipairs(q.matches)do
   local signature=spec.kind..'/'..(spec.category or '')
   if category and category~=signature then return end -- ambiguous layout
   category=signature;chosen=chosen or spec
   for _,k in ipairs(spec.meshes)do local id=k.name or k.hash;if not seen[id]then seen[id]=true;meshes[#meshes+1]=k end end
   for _,n in ipairs(spec.attachment_nodes or{})do if not ns[n]then ns[n]=true;nodes[#nodes+1]=n end end
   for _,n in ipairs(spec.magazine_nodes or{})do if not ms[n]then ms[n]=true;mags[#mags+1]=n end end
  end
  if not chosen or #meshes>64 then return end
  local count=0;for _,c in ipairs(V.records)do if c.dynamic_name then count=count+1 end end
  if count>=16 then
   for i,c in ipairs(V.records)do if c.dynamic_name and not c.owner and not c.applied then
    V.seen[c.unit]=nil;table.remove(V.records,i);count=count-1;break
   end end
  end
  if count>=16 or #V.records>=64 or V.seen[q.unit]then return end
  local spec={kind=chosen.kind,category=chosen.category,stowed_shield=chosen.stowed_shield,meshes=meshes,attachment_nodes=nodes,magazine_nodes=mags}
  V.seen[q.unit]=true;V.records[#V.records+1]={unit=q.unit,spec=spec,dynamic_name=q.name,learn={}}
  if not V.dynamic_logged then V.dynamic_logged=true;log('GEAR dynamic native-mesh recognition active; socket ownership still required')end
 end
 local function dynamic_step(owner,refs)
  if D.time<(V.dynamic_at or 0)then return end
  V.dynamic_at=D.time+.05
  local probes,visits=0,0
  while probes<32 and visits<4 do
   local q=V.probe
   if not q then q=table.remove(V.pending or{},1);V.probe=q end
   if not q then break end
   visits=visits+1
   if not dynamic_near(q,owner,refs)then V.probe=nil
   else
    while probes<32 and q.template<=#dynamic_templates do
     local spec=dynamic_templates[q.template];local k=spec.meshes[q.mesh];local key=key_for(k)
     probes=probes+1
     local ok,has=pcall(function()return key~=nil and S.Unit.has_mesh(q.unit,key)==true end)
     if not ok or not has then q.template=q.template+1;q.mesh=1
     else
      q.mesh=q.mesh+1
      if q.mesh>#spec.meshes then q.matches[#q.matches+1]=spec;q.template=q.template+1;q.mesh=1 end
     end
    end
    if q.template>#dynamic_templates then dynamic_finish(q);V.probe=nil else break end
   end
  end
 end

 function V.step(learn)
  if V.disabled then return end
  local owner=context()
  if not owner then V.pending={};V.probe=nil;V.restore();for _,c in ipairs(V.records)do c.learn={};c.link=nil;c.owner=nil end;V.owner=nil;return end
  if V.owner~=owner then V.probe=nil;V.restore();for _,c in ipairs(V.records)do c.learn={};c.link=nil;c.owner=nil end;V.owner=owner end
  local refs=references(owner);local count=0
  if learn then
   local enabled=D.hide_backpacks
   for _,category in ipairs({'primary','secondary','support','melee'})do enabled=enabled or D['hide_held_'..category]or D['hide_stowed_'..category]end
   if enabled then dynamic_step(owner,refs)else V.pending={};V.probe=nil end
  end
  -- Previously matched gear is revalidated before each render. New candidates
  -- are inspected in a bounded round robin, using the existing world census.
  local children=0
  -- Validate parent weapons first regardless of census order. Attachments have
  -- a separate bounded allowance; they must not evict a backpack or weapon.
  local function child(c)return c.spec.kind=='attachment'or c.spec.kind=='magazine'end
  for pass=1,2 do for _,c in ipairs(V.records)do if c.owner==owner and child(c)==(pass==2)then
   if check(c,refs,owner,false,false)then
    hide(c);if child(c)then children=children+1 else count=count+1 end
   else abandon(c)end
  end end end
  if learn then count=supply_priority(owner,refs,count)end
  if learn and #V.records>0 then
   local elapsed=V.last_learn and D.time-V.last_learn or 0
   V.last_learn=D.time
   V.learn_gap=math.min(.75,math.max(.25,elapsed*math.ceil(#V.records/8)*1.5))
   local near_peer=peer_close(owner)
   for i=1,math.min(8,#V.records)do
    V.cursor=V.cursor%#V.records+1;local c=V.records[V.cursor]
    if c.owner~=owner and((child(c)and children<8)or(not child(c)and count<8))and check(c,refs,owner,true,near_peer)then hide(c);if child(c)then children=children+1 else count=count+1 end end
   end
  end
 end
 function V.safe(method,...)
  if method=='restore'then D.equipped_visibility.safe('restore')end
 local ok=pcall(V[method],...)
  if not ok then pcall(V.restore);V.disabled=true;log('GEAR visibility disabled after Lua error')end
  if method=='observe'or method=='step'then D.equipped_visibility.safe(method,...)end
 end
 return V
end)()

local function remove_frame(p,keep_fov)
 if not p then return end
 local c=camera(p.record)
 local view=keep_fov and c and(p.frame or p.rotation_frame)and authored_geometry(p,c)or nil
 if not keep_fov then restore_fov(p,c)end
 local rotated=alignment_restore(p,c);local moved=false
 if p.frame and c then
  local x,y,z=xyz(S.Camera.local_position(c))
  if x and same(x,y,z,p.frame)then
   S.Camera.set_local_position(c,p.record.unit,S.Vector3(p.frame.x,p.frame.y,p.frame.z));moved=true
  end
 end
 if keep_fov and view and(moved or rotated)then
  authored_view=view
 elseif moved or rotated or(not keep_fov and authored_view and authored_view.record==p.record)then
  if c then S.World.update_unit(world,p.record.unit)end
  authored_view=nil
 end
 if not c then authored_view=nil end
 p.frame=nil
end
-- Bounded event-only diagnostics for delayed post-seat ownership loss.
function D.trace_camera_loss(reason,c,a)
 if (D.loss_trace_count or 0)>=6 then return end
 D.loss_trace_count=(D.loss_trace_count or 0)+1
 pcall(function()
  local anchor=player_anchor;local hx,hy,hz=head_xyz(a.unit,a.node)
  local cx,cy,cz=c and camera_world_position(c)
  -- Lua multi-return must be read without an and-expression truncating it.
  if c then cx,cy,cz=camera_world_position(c)end
  local function pos(x,y,z)return finite(x)and finite(y)and finite(z)and string.format('%.3f,%.3f,%.3f',x,y,z)or 'unavailable'end
  local distance=hx and cx and math.sqrt((hx-cx)^2+(hy-cy)^2+(hz-cz)^2)or -1
  local state='unavailable'
  if S.Unit.has_animation_state_machine and S.Unit.animation_get_state and S.Unit.alive(a.unit)==true and S.Unit.has_animation_state_machine(a.unit)==true then
   local v={pcall(S.Unit.animation_get_state,a.unit)}
   if v[1]then state=tostring(v[6])..','..tostring(v[10])..','..tostring(v[15])..','..tostring(v[23])end
  end
  local prior=D.loss_trace_prior
  local previous=prior and prior.unit==a.unit and string.format('age=%.3f head=%s camera=%s',D.time-prior.time,pos(prior.hx,prior.hy,prior.hz),pos(prior.cx,prior.cy,prior.cz))or 'none'
  local rig=D.rig_driver;local ticket=rig and rig.transfer
  log('CAMERA LOSS '..tostring(D.loss_trace_count)..' '..reason..' owner='..tostring(a.unit)..' node='..tostring(a.node)..' distance='..string.format('%.3f',distance)..' displaced='..tostring(anchor and anchor.displaced)..' state='..state..' head='..pos(hx,hy,hz)..' camera='..pos(cx,cy,cz)..' prior='..previous..' frv_ticket='..tostring(ticket and ticket.frv)..' rig_session='..tostring(rig and rig.session~=nil))
 end)
end
local function restore(reason)
 D.held_range.clear()
 if scope_visual and reason~='UI suspended'then restore_hidden(scope_visual);scope_visual=nil end
 if not pulse then return end
 local p=pulse
 if player_anchor and player_anchor.world==world and player_anchor.avatar.unit==p.avatar.unit
  and player_anchor.record==p.record and not player_anchor.retired and not retired(p.avatar.unit)then
  D.recovery_saved={world=world,anchor=player_anchor,view=p}
 end
 pulse=nil;restore_hidden(p);remove_frame(p)
 if reason=='UI suspended'and scope_visual_allowed then scope_visual=p end
 mesh_resume=(reason=='UI suspended'or reason=='F6 toggle')and{avatar=p.avatar.unit,hidden=p.hidden,inspected=p.inspected}or nil
 local c=camera(p.record)
 if c then
  local n=S.Camera.near_range(c)
  if finite(n)and math.abs(n-(p.last_near or p.target_near))<.00001 then S.Camera.set_near_range(c,p.near)end
 end
 local lost=reason=='camera/avatar unavailable'or reason=='avatar too far from authored camera'
 if lost and S.Application.main_world()==world then
  if player_anchor and player_anchor.avatar.unit==p.avatar.unit then if not player_anchor.displaced then D.trace_camera_loss(reason,c,p.avatar)end;player_anchor.displaced=true end
  if S.Unit.alive(p.avatar.unit)~=true then
   retire_current_avatars(p.avatar.unit,p.roster);tracked_avatar=nil
  else
   tracked_avatar=p.avatar;resume_avatar=p.avatar.unit;resume_roster=p.roster
  end
 end
 if reason~='UI suspended'and not lost then wanted=false;resume_avatar=nil;tracked_avatar=nil end
 if reason=='camera/avatar unavailable'or reason=='avatar too far from authored camera'then
  units=nil;cursor=nil;scan_done=false;rescan=D.time+.1; 
 end
end
local function reset(w)
 restore('world changed')
 D.wide_gameplay_camera=nil;D.wide_gameplay_at=nil;D.wide_gameplay_record=nil
 player_anchor=nil;mesh_resume=nil;scope_return=false;tracked_avatar=nil;tracked_camera=nil;paused_next=0;paused_samples=0;paused_failed=false
 scope_exit_wait=false;scope_until=0;scope_aim_at=-10;scope_seen_close=false;scope_recheck_until=0
 scope_passive=nil;ads_recovery.entry_at=-10;ads_recovery.cancel_until=0;ads_recovery.hip_fire=false;ads_recovery.released_scope=false
 scope_visual=nil;scope_visual_allowed=false;hip_distance=nil;scope_native_window=false
 world=w;units=nil;cursor=nil;scan_done=false;candidates={};avatars={};attachments={};ship_tables={};wanted=false;ui_ready=false;ui_blocked=true;controls_since=nil;resume_avatar=nil;resume_roster=nil;retired_avatars={};sampled=0;scope_hint=false;middle_previous=false;aim_hint=false;aim_observed_native=false;aim_previous=false;hip_since=nil;hip_fov=nil;native_pose=nil;priority=nil;fast_next=0;request=false;rescan=D.time+2
end
function D.discovery_snapshot()
 local cache=D.discovery_cache
 if cache and cache.world==world and cache.time==D.time then return cache.list end
 local list=S.World.units(world)
 D.discovery_cache={world=world,time=D.time,list=list}
 return list
end
local function discover()
 if scan_done or D.time<rescan then return end
 if not units then units=priority and priority.started==D.time and priority.list or D.discovery_snapshot();cursor=nil end
 if type(units)~='table' then scan_done=true;return end
 for i=1,8 do
  local key,u=next(units,cursor);cursor=key
  if key==nil then units=nil;scan_done=true;rescan=D.time+2;return end
  if S.Unit.alive(u)==true then
   register_head(u,true)
   local resource=S.Unit.debug_name(u)
   D.held_range.observe(u,resource);if D.pickup_icons then D.pickup_icons.safe('observe',u,resource)end
   if gear_visibility then gear_visibility.safe('observe',u,resource)end;if D.armour_visibility then D.armour_visibility.safe('observe',u,resource)end
   if type(resource)=='string'and(resource:lower():find('3b9bcf29e38da0a6',1,true)or resource:lower():find('2acb27102212ae91',1,true))then
    local exists=false;for _,t in ipairs(ship_tables)do if t==u then exists=true end end
    if not exists and #ship_tables<16 then ship_tables[#ship_tables+1]=u; end
   end
   if type(resource)=='string'and(resource=='content/fac_helldivers/cha_avatar/avatar_helldiver'or resource:lower():find('4d1c334d294dfa97',1,true))then
    if S.Unit.has_node(u,'head')==true then
     local node=S.Unit.node(u,'head')
     local exists=false;for _,a in ipairs(avatars)do if a.unit==u then exists=true end end
     if not exists and not retired(u)and type(node)=='number'and node>=1 and #avatars<16 then avatars[#avatars+1]={unit=u,node=node}; end
    end
   end
   local n=S.Unit.num_cameras(u)
   if type(n)=='number' then
    for slot=1,math.min(n,4) do
     local c=S.Unit.camera(u,slot);local near=S.Camera.near_range(c)
     -- Accept verified camera owners across gameplay clipping ranges, including replacement cameras.
     if finite(near)and near>0 and near<=1 and type(resource)=='string'and(resource=='core/units/camera'or resource:lower():find('465f4895f3dc98d1',1,true))then
      local exists=false;for _,r in ipairs(candidates)do if r.unit==u and r.slot==slot then exists=true end end
      if not exists and #candidates<64 then candidates[#candidates+1]={unit=u,slot=slot,turns=0,score=0}; end
     end
    end
   end
  end
 end
end
D.look_input=(function()
 local L={mouse=0}
 function L.capture()
  L.mouse=0
  if pulse or not wanted then return end
  -- Sample before the game's update can consume its per-frame mouse delta.
  -- Store scalars only; this is selection evidence, never input modification.
  local ok,value=pcall(function()
   if mouse_id==nil then mouse_id=S.Mouse.axis_id('mouse')end
   if type(mouse_id)~='number'then return 0 end
   local x,y,z=xyz(S.Mouse.axis(mouse_id))
   return x and math.sqrt(x*x+y*y+z*z)or 0
  end)
  if ok and finite(value)then L.mouse=value end
 end
 return L
end)()

local function observe(mouse)
 if #candidates==0 then return end
 for _=1,math.min(8,#candidates)do
 sampled=sampled%#candidates+1;local r=candidates[sampled]
 local c=camera(r)
 if c then
 local x,y,z=camera_world_forward(c)
 if x then
 if r.x then
  local delta=math.sqrt((x-r.x)^2+(y-r.y)^2+(z-r.z)^2)
  if mouse>.1 and delta>.0001 then r.turns=r.turns+1;r.score=r.score+delta end
 end
 r.x,r.y,r.z=x,y,z
 end
 end
 end
end
local function choose()
 -- A retained corpse or displaced anchor cannot monopolise selection.
 if player_anchor and player_anchor.world==world and not player_anchor.retired
  and not player_anchor.displaced and not retired(player_anchor.avatar.unit)
  and S.Unit.alive(player_anchor.avatar.unit)==true then
  local r=player_anchor.record
  if camera(r)then D.wait_reason=nil;return r end
 end
 local best,second,sole,count=nil,nil,nil,0
 for _,r in ipairs(candidates)do
  local c=camera(r);local eligible=false
  if c then
   local x,y,z=camera_world_position(c)
   if x then for _,a in ipairs(avatars)do
    if S.Unit.alive(a.unit)==true and not retired(a.unit)then
     local hx,hy,hz=head_xyz(a.unit,a.node)
     if hx and(x-hx)^2+(y-hy)^2+(z-hz)^2<64 then eligible=true;break end
    end
   end end
  end
  if eligible then
   count=count+1;sole=r
   if r.turns>=5 then
    if not best or r.score>best.score then second=best;best=r
    elseif not second or r.score>second.score then second=r end
   end
  end
 end
 -- Count eligible live cameras, not stale/distant entries in the registry.
 -- Avatar uniqueness, focus, UI, FOV and ship checks still run on activation.
 if count==1 and ui_ready and not ui_blocked then D.wait_reason=nil;return sole end
 if not best or(second and best.score<=second.score*2)then
  D.wait_reason=count==0 and 'no live camera near a diver' or 'multiple cameras need ownership confirmation'
  return
 end
 D.wait_reason=nil;return best
end
-- Only an established local anchor may use movement allowance. Initial avatar
-- acquisition uses four metres; established tracking retains its movement allowance.
local function anchor_in_range(c,a)
 local hx,hy,hz=head_xyz(a.unit,a.node)
 local cx,cy,cz=camera_world_position(c)
 if not hx or not cx then return false end
 local limit=8
 local anchor=player_anchor
 if anchor and anchor.world==world and anchor.avatar.unit==a.unit then
  local last=anchor.travel
  -- A warp may land after update and before render without game time
  -- advancing. Retain a numeric origin for that time and accumulate the full
  -- displacement, so diagonal/vertical components do not lose the allowance.
  if last and last.time==D.time and not anchor.displaced and not anchor.retired and not retired(a.unit)then
   local origin=anchor.hop_origin and anchor.hop_origin.time==D.time and anchor.hop_origin or last
   local step=math.sqrt((hx-origin.x)^2+(hy-origin.y)^2+(hz-origin.z)^2)
   if step>=2 and step<=32 then
    anchor.hop_origin={x=origin.x,y=origin.y,z=origin.z,time=D.time}
    anchor.travel_limit=math.min(88,math.max(8+step,D.time<(anchor.hop_until or 0)and(anchor.travel_limit or 8)or 8))
    anchor.travel_until=D.time+.75;anchor.hop_until=D.time+.75
    anchor.travel={x=hx,y=hy,z=hz,time=D.time};last=anchor.travel
   end
  end
  if not last or last.time~=D.time then
   local dt=last and D.time-last.time or 0
   if dt>0 and dt<=.25 then
    local step=math.sqrt((hx-last.x)^2+(hy-last.y)^2+(hz-last.z)^2)
    local speed=step/dt
    -- A recorded warp moved the SAME retained avatar10m in one frame. The
    -- old velocity ceiling rejected it as if the camera had changed owners.
    -- Only grant this bounded hop to an undisplaced established identity;
    -- a moving camera alone, peer or old corpse is not qualifying evidence.
    local hop=not anchor.displaced and not anchor.retired and not retired(a.unit)and step>=2 and step<=32 and speed>=250
    if hop then
     anchor.travel_limit=math.min(88,8+step);anchor.travel_until=D.time+.75
     anchor.hop_until=D.time+.75
    elseif speed>6 and speed<250 then
     local allowance=math.min(88,8+speed)
     if D.time<(anchor.hop_until or 0)then allowance=math.max(allowance,anchor.travel_limit or 8)end
     anchor.travel_limit=allowance;anchor.travel_until=D.time+.75
    end
   end
   anchor.travel={x=hx,y=hy,z=hz,time=D.time}
  end
  if D.time<(anchor.travel_until or 0)then limit=anchor.travel_limit or 8 end
 end
 return (hx-cx)^2+(hy-cy)^2+(hz-cz)^2<limit*limit
end
-- Refresh teammate exclusions only after the established local head and
-- authored camera have travelled together. Discovery alone is not ownership.
function D.remember_peer_roster(a,cx,cy,cz,hx,hy,hz)
 local anchor=player_anchor
 if not anchor or anchor.world~=world or anchor.avatar.unit~=a.unit then return end
 if not wanted or not pulse or pulse.avatar.unit~=a.unit or pulse.record~=anchor.record
  or anchor.displaced or anchor.retired or retired(a.unit)or ui_blocked or not ui_ready
  or scope_hint or scope_exit_wait or scope_passive or D.vehicle_scope_blocked or D.panel_open
  or not finite(cx)or not finite(hx)or(hx-cx)^2+(hy-cy)^2+(hz-cz)^2>=64 then anchor.peer_watch=nil;return end
 local watch=anchor.peer_watch
 local dt=watch and D.time-watch.time or 0
 if watch and dt>=.10 and dt<=1 then
  local dx,dy,dz=hx-watch.hx,hy-watch.hy,hz-watch.hz
  local move=dx*dx+dy*dy+dz*dz
  local ex,ey,ez=(cx-watch.cx)-dx,(cy-watch.cy)-dy,(cz-watch.cz)-dz
  if move>=.04 and move<=16 and ex*ex+ey*ey+ez*ez<=.04 then
   local roster=anchor.roster
   for _,unit in ipairs(watch.members)do
    local seen=false;for _,old in ipairs(roster)do if old==unit then seen=true;break end end
    if not seen and #roster<64 and unit~=a.unit then roster[#roster+1]=unit end
   end
   anchor.peer_watch=nil;watch=nil
  end
 end
 if not watch or dt>1 or dt<0 then
  local members={}
  for _,other in ipairs(avatars)do if other.unit~=a.unit and not retired(other.unit)then members[#members+1]=other.unit end end
  anchor.peer_watch={time=D.time,cx=cx,cy=cy,cz=cz,hx=hx,hy=hy,hz=hz,members=members}
 end
end
-- Supported HellForge builds can prove the local player without proximity guesses.
function D.engine_avatar_choice(c,r)
 local api=D.equipped_reader.get()
 if not api or not api.local_owner then return false end
 local ok,h=pcall(api.local_owner)
 if not ok then D.avatar_wait_reason='engine local player temporarily unavailable';return true end
 local cx,cy,cz=camera_world_position(c);if not cx then return true end
 for _,a in ipairs(avatars)do
  local matches,value=pcall(api.handle,a.unit)
  if matches and value==h and not retired(a.unit)and S.Unit.alive(a.unit)==true then
   local x,y,z=head_xyz(a.unit,a.node)
   -- Engine ownership supersedes the old roster, never camera/UI/position guards.
   local limit=16
   -- Resume the same proven driver/camera after a manual toggle. The native
   -- speed camera may sit beyond the initial four-metre acquisition radius.
   -- Require current multi-limb driver proof; proximity alone never admits it.
   if r and player_anchor and player_anchor.world==world and player_anchor.record==r
    and player_anchor.avatar.unit==a.unit and not player_anchor.retired and not player_anchor.displaced
    and D.range_vehicle_context and D.range_vehicle_context()=='frv'then limit=64 end
   if x and(x-cx)^2+(y-cy)^2+(z-cz)^2<limit then
    D.avatar_wait_reason=nil;return true,a
   end
   D.avatar_wait_reason='engine local player camera still separated';return true
  end
 end
 D.avatar_wait_reason='engine local player awaiting discovery';return true
end
local function choose_avatar(c,r)
 D.avatar_wait_reason='camera position unavailable'
 local cx,cy,cz=camera_world_position(c)
 if not cx then if r then r.avatar_selection=nil;r.avatar_recovery=nil end;return end
 if not r then D.avatar_wait_reason='camera record unavailable';return end
 local supported,local_avatar=D.engine_avatar_choice(c,r);if supported then return local_avatar end
 if player_anchor and player_anchor.world==world then
  local a=player_anchor.avatar
  if S.Unit.alive(a.unit)==true then
   local x,y,z=head_xyz(a.unit,a.node)
   -- Selection also runs while menus own the view. A probe must never
   -- invalidate the confirmed owner because a menu moved the camera.
   -- Returning to the same live owner on the same camera is identity reuse,
   -- not respawn selection; its old roster must not exclude itself.
   -- Unit.alive also accepts retained corpse objects. Once gameplay has
   -- displaced this owner, proximity cannot reconfirm it after a respawn.
   if x and not player_anchor.displaced and not player_anchor.retired and not retired(a.unit)
    and player_anchor.record==r and anchor_in_range(c,a)then
    r.avatar_selection=nil;r.avatar_recovery=nil;D.avatar_wait_reason=nil;return a
   end
  elseif not player_anchor.retired then
   retire_current_avatars(a.unit,player_anchor.roster)
  end
 end
 local best,bd,second=nil,4,math.huge;local eligible_count=0
 local seen={}
 local function consider(unit,a,excluded)
  if seen[unit]then return end;seen[unit]=true
  if S.Unit.alive(unit)~=true then return end
  local x,y,z=head_xyz(unit,a and a.node)
  if not x then return end
  local d=math.sqrt((x-cx)^2+(y-cy)^2+(z-cz)^2)
  -- Old/retired units remain ambiguity evidence, even though they cannot win.
  if d<4 then eligible_count=eligible_count+1 end
  if a and not excluded and d<bd then
   if best then second=math.min(second,bd)end;best=a;bd=d
  else second=math.min(second,d)end
 end
 for _,a in ipairs(avatars)do
  local previous=false
  if player_anchor and player_anchor.world==world then for _,u in ipairs(player_anchor.roster or{})do if u==a.unit then previous=true;break end end end
  consider(a.unit,a,retired(a.unit)or previous)
 end
 for _,u in ipairs(retired_avatars)do consider(u,nil,true)end
 local recovery=false
 -- A sole new candidate may qualify near the margin only on the previously
 -- confirmed camera. Never relax exclusions or the four-metre ambiguity gate.
 if best and eligible_count==1 and second>=4 and second-bd>=.25 and second-bd<=.75
  and player_anchor and player_anchor.world==world and player_anchor.record==r
  and(player_anchor.displaced or player_anchor.retired)and best.unit~=player_anchor.avatar.unit
  and ui_ready and not ui_blocked and not D.panel_open and not scope_hint
  and not scope_exit_wait and not scope_passive then
  local hx,hy,hz=head_xyz(best.unit,best.node)
  local q=r.avatar_recovery
  if hx then
   local ox,oy,oz=hx-cx,hy-cy,hz-cz
   if not q or q.world~=world or q.unit~=best.unit or q.anchor~=player_anchor
    or D.time<q.last or D.time-q.last>.25 then
    q={world=world,unit=best.unit,anchor=player_anchor,since=D.time,last=D.time,
     cx=cx,cy=cy,cz=cz,hx=hx,hy=hy,hz=hz,ox=ox,oy=oy,oz=oz}
    r.avatar_recovery=q
   else
    local error2=(ox-q.ox)^2+(oy-q.oy)^2+(oz-q.oz)^2
    if error2>.0625 then r.avatar_recovery=nil
    else
     q.last=D.time
     local camera_move=(cx-q.cx)^2+(cy-q.cy)^2+(cz-q.cz)^2
     local head_move=(hx-q.hx)^2+(hy-q.hy)^2+(hz-q.hz)^2
     recovery=D.time-q.since>=1.2 and camera_move>=4 and head_move>=4
    end
   end
  else r.avatar_recovery=nil end
 else r.avatar_recovery=nil end
 if best and eligible_count==1 and(second-bd>.75 or recovery)then
  -- Unit/slot records survive repeated native camera-handle reads. Each
  -- camera has its own timer, so another camera probe cannot reset this one.
  local q=r.avatar_selection
  D.avatar_wait_reason='confirming sole nearby diver'
  if not q or q.world~=world or q.unit~=best.unit or D.time<q.last or D.time-q.last>.25 then
   local hx,hy,hz=head_xyz(best.unit,best.node)
   r.avatar_selection={world=world,unit=best.unit,since=D.time,last=D.time,cx=cx,cy=cy,cz=cz,hx=hx,hy=hy,hz=hz};return
  end
  q.last=D.time
  if D.time-q.since>=.6 then
   local hx,hy,hz=head_xyz(best.unit,best.node)
   -- Additional rejection only: a stationary body must not acquire a camera
   -- that is travelling away. Existing roster and ambiguity gates still apply.
   if hx and q.hx and(cx-q.cx)^2+(cy-q.cy)^2+(cz-q.cz)^2>2.25
    and(hx-q.hx)^2+(hy-q.hy)^2+(hz-q.hz)^2<.0225
    and math.abs(math.sqrt((cx-hx)^2+(cy-hy)^2+(cz-hz)^2)-math.sqrt((q.cx-q.hx)^2+(q.cy-q.hy)^2+(q.cz-q.hz)^2))>.75 then
    r.avatar_selection=nil;D.avatar_wait_reason='nearby diver not following camera';return
   end
   D.avatar_wait_reason=nil;return best
  end
  return
 end
 r.avatar_selection=nil
 D.avatar_wait_reason=eligible_count>1 and 'multiple nearby divers (ownership ambiguous)'
  or(best and 'nearby diver ownership margin too small'
  or(eligible_count>0 and 'nearby diver excluded by respawn roster' or 'no eligible diver within four metres'))
end
basis=function(q)
 local rx,ry,rz=xyz(S.Quaternion.right(q))
 local fx,fy,fz=xyz(S.Quaternion.forward(q))
 local ux,uy,uz=xyz(S.Quaternion.up(q))
 if not rx or not fx or not ux then error('Invalid camera basis')end
 return {rx,ry,rz,fx,fy,fz,ux,uy,uz}
end
D.smoothcam=(function()
 local M={}
 function M.apply(p,c,ez,hx,hy,hz)
  if not D.smooth_camera then M.status='OFF';p.smooth_eye=nil;return ez end
  if aim_previous or aim_hint or scope_hint or scope_exit_wait or scope_passive or D.vehicle_scope_blocked then M.status=D.vehicle_scope_blocked and 'VEHICLE'or 'ADS';p.smooth_eye=nil;return ez end
  local root=p.smooth_root
  if not root or root.time~=D.time then
   local x,y,z=xyz(S.Unit.world_position(p.avatar.unit,1))
   if not x then M.status='ROOT UNAVAILABLE';p.smooth_eye=nil;return ez end
   root={x=x,y=y,z=z,time=D.time};p.smooth_root=root
  end
  local h=hz-root.z;local reach=math.sqrt((hx-root.x)^2+(hy-root.y)^2)
  local s=p.smooth_eye
  if not finite(h)or h<1.38 or h>2.15 or reach>h*.65 then M.status='POSTURE';p.smooth_eye=nil;return ez end
  local dt=s and D.time-s.time or 0
  if s and s.camera==c and dt==0 then return ez+s.offset end
  if not s or s.camera~=c or dt<=0 or dt>.1 then
   M.status='SETTLING';p.smooth_eye={camera=c,time=D.time,height=h,filtered=hz,trend=0,x=root.x,y=root.y,z=root.z,offset=0};return ez
  end
  local dx,dy,dz=root.x-s.x,root.y-s.y,root.z-s.z
  -- Yield immediately to posture changes, jumps, ragdolls, vehicles and warps.
  if math.abs(h-s.height)/dt>2.5 or math.abs(dz)/dt>3 or(dx*dx+dy*dy)/(dt*dt)>100 then M.status='FAST MOVE';p.smooth_eye=nil;return ez end
  -- Filter total head elevation, including bob shared by the body root.
  -- Slow root-velocity feedforward follows sustained slopes without treating
  -- each animated root oscillation as ground movement to pass straight through.
  local trend=s.trend+(dz/dt-s.trend)*(1-math.exp(-dt/.25))
  local predicted=s.filtered+trend*dt
  local filtered=predicted+(hz-predicted)*(1-math.exp(-dt/.14))
  local offset=math.max(-.075,math.min(.075,filtered-hz))
  -- Keep the comfort filter's state, but let the eye catch rising head motion
  -- before its downward lag carries the camera into the neck/shoulders.
  -- Smooth saturation avoids a hard clamp edge; no constant height is added.
  if offset<0 then offset=.015*(math.exp(offset/.015)-1)end
  M.status='ACTIVE';p.smooth_eye={camera=c,time=D.time,height=h,filtered=filtered,trend=trend,x=root.x,y=root.y,z=root.z,offset=offset}
  return ez+offset
 end
 function M.safe(p,c,ez,hx,hy,hz)
  if not D.smooth_camera then p.smooth_failed=nil;return M.apply(p,c,ez,hx,hy,hz)end
  if p.smooth_failed then M.status='UNAVAILABLE';return ez end
  local ok,z=pcall(M.apply,p,c,ez,hx,hy,hz)
  if ok and finite(z)then return z end
  M.status='UNAVAILABLE';p.smooth_eye=nil;p.smooth_failed=true
  if not p.smooth_warned then p.smooth_warned=true;log('SMOOTH CAMERA unavailable for this camera; normal head view retained')end
  return ez
 end
 -- Smooth only the head's horizontal displacement relative to its root.
 -- Root travel and look rotation remain immediate; never chase the camera eye.
 function M.horizontal(p,c,ex,ey,hx,hy,wb)
  local v=p.smooth_eye;local root=p.smooth_root;local s=p.smooth_side
  if not D.smooth_camera or not v or v.camera~=c or v.time~=D.time or not root or root.time~=D.time then p.smooth_side=nil;return ex,ey end
  local x,y=hx-root.x,hy-root.y
  local dt=s and D.time-s.time or 0
  if s and s.camera==c and dt==0 then return ex+s.ox,ey+s.oy end
  if not s or s.camera~=c or dt<=0 or dt>.1 or ((x-s.x)^2+(y-s.y)^2)/(dt*dt)>6.25 then
   p.smooth_side={camera=c,time=D.time,x=x,y=y,fx=x,fy=y,sx=x,sy=y,ox=0,oy=0};return ex,ey
  end
  -- Preserve the baseline horizontal filter for the forward/back component.
  local alpha=1-math.exp(-dt/.14)
  local fx,fy=s.fx+(x-s.fx)*alpha,s.fy+(y-s.fy)*alpha
  local ox,oy=fx-x,fy-y;local length=math.sqrt(ox*ox+oy*oy)
  if length>.035 then ox,oy=ox*.035/length,oy*.035/length end
  -- A separate slower filter removes lateral gait sway. Project onto the
  -- current view's right axis; root travel and look rotation are not filtered.
  local side_alpha=1-math.exp(-dt/.24)
  local sx,sy=(s.sx or s.fx)+ (x-(s.sx or s.fx))*side_alpha,(s.sy or s.fy)+(y-(s.sy or s.fy))*side_alpha
  local right_length=wb and math.sqrt(wb[1]*wb[1]+wb[2]*wb[2])or 0
  if right_length>=.25 then
   local rx,ry=wb[1]/right_length,wb[2]/right_length
   local lateral=math.max(-.10,math.min(.10,(sx-x)*rx+(sy-y)*ry))
   local baseline_lateral=ox*rx+oy*ry
   ox,oy=ox+rx*(lateral-baseline_lateral),oy+ry*(lateral-baseline_lateral)
  end
  p.smooth_side={camera=c,time=D.time,x=x,y=y,fx=fx,fy=fy,sx=sx,sy=sy,ox=ox,oy=oy}
  return ex+ox,ey+oy
 end
 function M.safe_horizontal(p,c,ex,ey,hx,hy,wb)
  local ok,x,y=pcall(M.horizontal,p,c,ex,ey,hx,hy,wb)
  if ok and finite(x)and finite(y)then return x,y end
  p.smooth_side=nil;return ex,ey
 end
 return M
end)()

local function body_clearance(p,c,ex,ey,ez,wb,hx,hy,hz)
 -- Aim wins over cached clearance, including an input edge within this frame.
 -- Clear displacement immediately so a rear-facing dive cannot carry the
 -- hip-fire shoulder avoidance into the weapon's sight line.
 if aim_previous or aim_hint or scope_hint or scope_exit_wait or scope_passive then
  p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil
  p.motion=nil;p.guard_posture=nil;p.crouch_since=nil;p.clearance_time=nil
  p.smooth_eye=nil;p.smooth_side=nil;p.smooth_root=nil
  D.body_guard=false;D.body_shift=0
  return ex,ey,ez
 end
 if D.body_clearance<=0 then p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil;p.motion=nil;p.guard_posture=nil;p.crouch_since=nil;D.body_guard=false;D.body_shift=0;p.clearance_time=D.time;return ex,ey,ez end
 if p.clearance_time==D.time then
  local horizontal=math.sqrt(wb[4]^2+wb[5]^2)
  local shift=D.body_clearance>0 and(p.guard_shift or 0)or 0
  if horizontal>=.25 then return ex+wb[4]/horizontal*shift,ey+wb[5]/horizontal*shift,ez end
  p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil;p.motion=nil;p.guard_posture=nil;p.crouch_since=nil;D.body_guard=false;D.body_shift=0;return ex,ey,ez
 end
 p.clearance_time=D.time
 local ok,rx,ry,rz,bx,by=pcall(function()
  local x,y,z=xyz(S.Unit.world_position(p.avatar.unit,1))
  local q=S.Unit.world_rotation(p.avatar.unit,1)
  local fx,fy,fz=xyz(S.Quaternion.forward(q))
  return x,y,z,fx,fy
 end)
 if not ok or not rx or not bx then
  if not p.guard_unavailable then p.guard_unavailable=true;log('BODY GUARD root pose unavailable; normal head anchor retained')end
  p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil;p.motion=nil;p.guard_posture=nil;p.crouch_since=nil;D.body_guard=false;D.body_shift=0;return ex,ey,ez
 end
 if D.smooth_camera then p.smooth_root={x=rx,y=ry,z=rz,time=D.time}end
 local hlen=math.sqrt(wb[4]^2+wb[5]^2);local blen=math.sqrt(bx*bx+by*by)
 if hlen<.25 or blen<.25 then p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil;p.motion=nil;p.guard_posture=nil;p.crouch_since=nil;D.body_guard=false;D.body_shift=0;return ex,ey,ez end
 local fx,fy=wb[4]/hlen,wb[5]/hlen
 local facing=(bx*fx+by*fy)/blen
 local dt=p.motion and D.time-p.motion.time or 0;local backward_speed=0;local lateral_speed=0;local planar_speed=0;local speed=0;local vz=0
 if p.motion and dt>0 and dt<=.25 then
  local vx,vy=(rx-p.motion.x)/dt,(ry-p.motion.y)/dt
  vz=p.motion.z and(rz-p.motion.z)/dt or 0
  backward_speed=-(vx*fx+vy*fy);lateral_speed=math.abs(vx*fy-vy*fx)
  planar_speed=math.sqrt(vx*vx+vy*vy);speed=math.sqrt(vx*vx+vy*vy+vz*vz)
 end
 if not p.motion or dt>0 then p.motion={x=rx,y=ry,z=rz,time=D.time}end
 -- A rearward view can put a shoulder in the eye even during pure strafing.
 -- Require opposed body/view directions and actual lateral motion; ordinary
 -- forward-facing left/right movement must retain the user's camera position.
 local rear_strafe=facing<-.55 and lateral_speed>.4 and math.abs(backward_speed)<planar_speed*.8
 local height=hz-rz;local reach=math.sqrt((hx-rx)^2+(hy-ry)^2)
 local old_posture=p.guard_posture;local posture_dt=old_posture and D.time-old_posture.time or 0
 local height_rate=posture_dt>0 and posture_dt<=.25 and(height-old_posture.height)/posture_dt or 0
 local descending=posture_dt>0 and posture_dt<=.25 and height_rate < -2.5
 p.guard_posture={height=height,time=D.time}
 -- Settled, compact, slow backward crouch-walking is distinct from a rapid
 -- dive transition. Prone/extended poses and fast lowered motion still yield.
 local compact=height>=.85 and height<1.45 and reach<=height*.65
 if compact and not descending and math.abs(height_rate)<=1.5 then p.crouch_since=p.crouch_since or D.time else p.crouch_since=nil end
 local crouch_walking=p.crouch_since and D.time-p.crouch_since>=.08 and speed<=3.5 and(backward_speed>.3 or rear_strafe)or false
 -- A settled rear-facing walking gait on a slope can also sit below the
 -- standing-height gate. Use planar movement without a walking/running speed
 -- gap; retain compact pose, minimum height and settling checks after a dive.
 local rear_running=dt>0 and dt<=.25 and compact and height>=1.38
  and not descending and math.abs(height_rate)<=1.5 and planar_speed>.25 and facing<-.35
 if rear_running then p.rear_run_since=p.rear_run_since or D.time else p.rear_run_since=nil end
 local rear_recovered=p.rear_run_since and D.time-p.rear_run_since>=.10 or false
 if height>=1.45 or crouch_walking or rear_recovered then p.lowered_lock=nil end
 if height<1.45 and descending then p.lowered_lock=true end
 -- Use total movement speed for sprint strength: diagonal and sloped travel
 -- reduce its backward projection. A rear-facing strafe also needs clearance.
 if not p.lowered_lock and speed>5.5 and(backward_speed>2 or rear_strafe)then p.sprint_back_until=D.time+.18 end
 local sprint_backwards=not p.lowered_lock and speed>4 and(backward_speed>1.5 or rear_strafe)and D.time<(p.sprint_back_until or 0)
 -- Recorded walking/strafe gait dips to 1.41m without a dive. Retain an
 -- already qualified guard through small compact dips, but never bridge a
 -- rapid descent, extended pose, prone height or a previous lowered lock.
 local gait_dip=p.guard_active and not p.lowered_lock and compact and height>=1.38 and not descending and math.abs(height_rate)<=2.5
 local low_limit=sprint_backwards and 1.30 or(gait_dip or rear_recovered)and 1.38 or 1.45
 -- A previously protected, settled crouch may ease out after movement stops.
 -- Rapid descent, extended/prone poses and previous lowered locks still reset.
 local crouch_exit=not crouch_walking and(p.guard_active or(p.guard_shift or 0)>0)and not p.lowered_lock
  and p.crouch_since and D.time-p.crouch_since>=.08 and compact and not descending and math.abs(height_rate)<=1.5 and speed<=3.5
 if finite(height)and height>=-.2 and((height<low_limit and not crouch_walking and not crouch_exit)or(height<1.45 and descending))then
  p.guard_shift=0;p.guard_active=false;p.guard_exit_since=nil;p.sprint_back_until=nil;p.lowered_lock=true
  D.body_guard=false;D.body_shift=0
  return ex,ey,ez
 end
 -- Start a rear-facing movement guard before the old walking-speed gate,
 -- retaining stationary free look and the existing eased displacement.
 local rear_motion=facing<-.35 and planar_speed>.25
 local active=p.guard_active or false
 if crouch_exit then active=false;p.guard_exit_since=nil
 elseif not active then active=rear_motion or(facing<-.15 and(backward_speed>2 or crouch_walking or rear_strafe));p.guard_exit_since=nil
 elseif facing>.45 and not(sprint_backwards or crouch_walking)then
  p.guard_exit_since=p.guard_exit_since or D.time
  if D.time-p.guard_exit_since>=.08 then active=false;p.guard_exit_since=nil end
 else p.guard_exit_since=nil end
 p.guard_active=active
 local desired=active and math.min(.65,math.max(0,D.body_clearance-((ex-rx)*fx+(ey-ry)*fy)))or 0
 if active and(crouch_walking or rear_strafe)then desired=math.max(desired,math.min(.25,D.body_clearance))end
 -- Ease rear-facing clearance independently of gait smoothing.
 -- Bound the travel rate as well as easing: a large requested clearance
 -- must not produce a large first-frame forward step when turning back.
 local previous=p.guard_shift or 0;local tau=desired>previous and .10 or .12
 local step=math.min(.05,math.max(0,dt))
 local alpha=1-math.exp(-step/tau)
 local change=(desired-previous)*alpha;local limit=2.4*step
 p.guard_shift=previous+math.max(-limit,math.min(limit,change))
 if math.abs(p.guard_shift-desired)<.001 then p.guard_shift=desired end
 D.body_guard=active;D.body_shift=p.guard_shift
 return ex+fx*p.guard_shift,ey+fy*p.guard_shift,ez
end

local function write_pulse(stage)
 if not pulse then return end
 -- A prior gameplay separation must also stop an existing attachment.
 -- Do not let a corpse returning within range bypass the selection guard.
 if player_anchor and player_anchor.world==world and player_anchor.avatar.unit==pulse.avatar.unit
  and(player_anchor.displaced or player_anchor.retired or retired(pulse.avatar.unit))then
  restore('avatar too far from authored camera');return
 end
 local c=camera(pulse.record)
 if not c or S.Unit.alive(pulse.avatar.unit)~=true then restore('camera/avatar unavailable');return end
 local hx,hy,hz=head_xyz(pulse.avatar.unit,pulse.avatar.node)
 if not hx then restore('avatar head unavailable');return end
 local x,y,z=xyz(S.Camera.local_position(c))
 local wx,wy,wz=camera_world_position(c)
 if not hx or not x or not wx then error('Invalid head/camera position')end
 if not anchor_in_range(c,pulse.avatar)then restore('avatar too far from authored camera');return end
 local wb=camera_world_basis(c)
 local lb=basis(S.Camera.local_rotation(c))
 -- Desired world-space eye point: head plus a small look-forward offset, with fixed world-up.
 local view=D.camera_profiles and D.camera_profiles.settings()or D
 local ex=hx+wb[4]*view.forward+wb[1]*view.right
 local ey=hy+wb[5]*view.forward+wb[2]*view.right
 local ez=hz+wb[6]*view.forward+wb[3]*view.right+view.up
 ex,ey,ez=body_clearance(pulse,c,ex,ey,ez,wb,hx,hy,hz)
 ez=D.smoothcam.safe(pulse,c,ez,hx,hy,hz)
 ex,ey=D.smoothcam.safe_horizontal(pulse,c,ex,ey,hx,hy,wb)
 -- Mech eye uses the original position; no extra lateral translation.
 local dx,dy,dz=ex-wx,ey-wy,ez-wz
 -- Rotate the world displacement into the camera parent's local space.
 -- R_parent^-1 = R_local * R_world^-1 for the camera's rigid transform.
 local r=dx*wb[1]+dy*wb[2]+dz*wb[3]
 local f=dx*wb[4]+dy*wb[5]+dz*wb[6]
 local u=dx*wb[7]+dy*wb[8]+dz*wb[9]
 local tx=x+lb[1]*r+lb[4]*f+lb[7]*u
 local ty=y+lb[2]*r+lb[5]*f+lb[8]*u
 local tz=z+lb[3]*r+lb[6]*f+lb[9]*u
 pulse.frame={x=x,y=y,z=z,tx=tx,ty=ty,tz=tz}
 S.Camera.set_local_position(c,pulse.record.unit,S.Vector3(tx,ty,tz))
 D.bf4_hud.active=true
 -- Numeric write provenance, reused without allocating another table/frame.
 local eye=pulse.last_written_eye
 if not eye then eye={};pulse.last_written_eye=eye end
 eye.camera=c;eye.time=D.time;eye.x=ex;eye.y=ey;eye.z=ez
 pulse.last_near=math.min(pulse.near,D.clip);S.Camera.set_near_range(c,pulse.last_near)
 sync_fov('after render')
 alignment_apply(pulse,c,wx,wy,wz,ex,ey,ez,wb,lb)
 S.World.update_unit(world,pulse.record.unit);authored_view=nil
 pcall(D.held_range.capture_display,pulse,c)

end
local function prune(list,is_unit)
 local out={}
 for _,r in ipairs(list)do if S.Unit.alive(is_unit and r or r.unit)==true then out[#out+1]=r end end
 return out
end
window_flag=function(name)
 local w=rawget(S,'Window');local fn=type(w)=='table'and rawget(w,name)
 if type(fn)~='function'then return nil end
 local ok,value=pcall(fn)
 if ok and type(value)=='boolean'then return value end
 return nil
end
local vehicle_scope={world=nil,avatar=nil,entries={},lookup_at=0,checked=-10,valid=false}
local function seated_scope_context(force)
 local state=vehicle_scope
 local a=pulse and pulse.avatar or(player_anchor and player_anchor.world==world and not player_anchor.retired and player_anchor.avatar)
 if not a or not world or S.Application.main_world()~=world or type(S.World.units_by_resource)~='function'then
  state.valid=false;D.vehicle_scope_blocked=false;D.vehicle_scope_kind=nil;return false
 end
 if state.world~=world or state.avatar~=a.unit then
  state.world=world;state.avatar=a.unit;state.entries={};state.lookup_at=0;state.checked=-10;state.valid=false
 end
 if not force and D.time-state.checked<.1 then return state.valid end
 state.checked=D.time;state.best=0
 local ok,result=pcall(function()
  if S.Unit.alive(a.unit)~=true then state.entries={};return false end
  if D.time>=state.lookup_at then
   state.lookup_at=D.time+.5;state.entries={}
   local specs={
    {'content/fac_helldivers/vehicles/frv/frv','cc21c7ffd3ebefb9','frv'},
    {'content/fac_helldivers/vehicles/frv_heavy/frv_flamer','2d85bfe3d8717fe5','frv'},
    {'content/fac_helldivers/vehicles/combat_walker/combat_walker','79e4b3d2da5e45e3','mech'},
    {'content/fac_helldivers/vehicles/combat_walker_missile/combat_walker_missile','a526dc7d89ff696d','mech'},
    {'content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian','c2d449ecf7facab1','mech'},
    {'content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher','35dbf54f016f3624','mech'}}
   local seen={};local count=0
   for _,spec in ipairs(specs)do
    local list=S.World.units_by_resource(world,spec[1])
    if type(list)~='table'then error('vehicle resource list unavailable')end
    for _,u in pairs(list)do
     if not seen[u]then
      seen[u]=true;count=count+1
      if count>8 then state.entries={};return false end
      if S.Unit.alive(u)==true then
       local name=S.Unit.debug_name(u)
       if type(name)=='string'and(name==spec[1]or name:lower()=='#id['..spec[2]..']')then state.entries[#state.entries+1]={unit=u,kind=spec[3],path=spec[1],hash=spec[2]}end
      end
     end
    end
   end
  end
  local function point(u,name)
   if S.Unit.has_node(u,name)~=true then return end
   local node=S.Unit.node(u,name)
   if not finite(node)or node<1 or node~=math.floor(node)then return end
   return xyz(S.Unit.world_position(u,node))
  end
  local function near(u,un,v,vn)
   local x,y,z=point(u,un);local sx,sy,sz=point(v,vn)
   return x and sx and(x-sx)^2+(y-sy)^2+(z-sz)^2<.0225 or false
  end
  local matches=0;local kind=nil
  for _,e in ipairs(state.entries)do
   if S.Unit.alive(e.unit)==true then
    local name=S.Unit.debug_name(e.unit)
    if type(name)=='string'and(name==e.path or name:lower()=='#id['..e.hash..']')then
     local seated=false
     if e.kind=='frv'then
      -- Confirm multiple steering/pedal targets, not proximity to a car.
      local lh=near(a.unit,'l_hand',e.unit,'driver_IK_hand_left')
      local rh=near(a.unit,'r_hand',e.unit,'driver_IK_hand_right')
      local lf=near(a.unit,'l_foot',e.unit,'driver_IK_foot_left')
      local rf=near(a.unit,'r_foot',e.unit,'driver_IK_foot_right')
      local count=(lh and 1 or 0)+(rh and 1 or 0)+(lf and 1 or 0)+(rf and 1 or 0)
      state.best=math.max(state.best,count)
      seated=count>=3 and(lh or rh)and(lf or rf)
     else seated=near(a.unit,'StingrayEntityRoot',e.unit,'attach_driver')end
     if seated then matches=matches+1;kind=e.kind end
    end
   end
  end
  state.kind=matches==1 and kind or nil
  return matches==1
 end)
 state.valid=ok and result==true;D.vehicle_scope_blocked=state.valid
 D.vehicle_scope_kind=state.valid and state.kind or nil
 if not ok then state.entries={};state.lookup_at=D.time+.5 end
 return state.valid
end
function D.range_vehicle_context()
 seated_scope_context(false)
 return D.vehicle_scope_kind
end
-- Independent preset selection. Never changes avatar ownership or ADS decisions.
D.camera_profiles=(function()
 local M={kind=nil,world=nil,owner=nil,next_scan=0,entries={}}
 local specs={
  {'content/fac_helldivers/hellpod/manned_turret/manned_turret','0e977c49db7604f9','emplacement','IK_left_turret','IK_right_turret'},
  {'content/fac_helldivers/hellpod/antitank_emplacement/antitank_emplacement','2b11c9e4980ec479','emplacement','IK_hand_left','IK_hand_right','IK_foot_left','IK_foot_right'},
  {'content/fac_helldivers/vehicles/frv/frv','cc21c7ffd3ebefb9','vehicle'},
  {'content/fac_helldivers/vehicles/frv/armaments/frv_mg/frv_mg','085c1edb038ec24e','emplacement','IK_left_turret','IK_right_turret'}}
 local function resource(u,s)
  local n=S.Unit.debug_name(u)
  return n==s[1]or(type(n)=='string'and n:lower()=='#id['..s[2]..']')
 end
 local function near(a,an,u,un)
  if S.Unit.has_node(a,an)~=true or S.Unit.has_node(u,un)~=true then return false end
  local ai,ui=S.Unit.node(a,an),S.Unit.node(u,un)
  if not finite(ai)or not finite(ui)or ai<1 or ui<1 then return false end
  local x,y,z=xyz(S.Unit.world_position(a,ai));local q,r,t=xyz(S.Unit.world_position(u,ui))
  return x and q and(x-q)^2+(y-r)^2+(z-t)^2<.0225 or false
 end
 local function seated(a,u,s)
  if s[4]then
   if not near(a,'l_hand',u,s[4])or not near(a,'r_hand',u,s[5])then return false end
   return not s[6]or(near(a,'l_foot',u,s[6])and near(a,'r_foot',u,s[7]))
  end
  for _,seat in ipairs({'passenger_front_r','passenger_rear_l','passenger_rear_r'})do
   if near(a,'l_hand',u,seat..'_IK_hand_left')and near(a,'r_hand',u,seat..'_IK_hand_right')
    and near(a,'l_foot',u,seat..'_IK_foot_left')and near(a,'r_foot',u,seat..'_IK_foot_right')then return true end
  end
  return false
 end
 function M.update()
  M.kind=nil
  local a=pulse and pulse.avatar and pulse.avatar.unit
  if not a or not wanted or not ui_ready or ui_blocked or not world or S.Application.main_world()~=world
   or not player_anchor or player_anchor.world~=world or player_anchor.retired or player_anchor.displaced
   or player_anchor.avatar.unit~=a or S.Unit.alive(a)~=true or retired(a)then
   M.owner=nil;M.entries={};M.next_scan=0;return
  end
  if not D.vehicle_enabled and not D.emplacement_enabled then return end
  if M.owner~=a or M.world~=world then M.owner=a;M.world=world;M.entries={};M.next_scan=0 end
  -- FRV gunner uses the emplacement profile even when no gun resource is exposed.
  -- A disabled emplacement override inherits on-foot settings, not the driver profile.
  if D.rig_driver and D.rig_driver.profile_gunner and D.rig_driver.profile_gunner(a)then
   M.kind=D.emplacement_enabled and 'emplacement'or nil;return
  end
  -- Existing driver/mech confirmation remains unchanged.
  if D.vehicle_enabled then
   local kind=D.range_vehicle_context()
   if kind=='mech'or kind=='frv'then M.kind='vehicle';return end
  end
  if type(S.World.units_by_resource)~='function'then return end
  if D.time>=M.next_scan then
   M.entries={};M.next_scan=D.time+.5;local seen={}
   for _,s in ipairs(specs)do
    if D[s[3]..'_enabled']then
     local list=S.World.units_by_resource(world,s[1]);if type(list)~='table'then error('preset resource list unavailable')end
     for _,u in pairs(list)do
      if not seen[u]and S.Unit.alive(u)==true and resource(u,s)then
       seen[u]=true;M.entries[#M.entries+1]={unit=u,spec=s}
       if #M.entries>32 then M.entries={};return end
      end
     end
    end
   end
  end
  local found=nil;local count=0
  for _,e in ipairs(M.entries)do
   if D[e.spec[3]..'_enabled']and S.Unit.alive(e.unit)==true and resource(e.unit,e.spec)and seated(a,e.unit,e.spec)then
    count=count+1;found=e.spec[3]
   end
  end
  if count==1 then M.kind=found end
 end
 -- Used only for the retained driver's verified exit-to-gunner transfer.
 local gunner={world=nil,owner=nil,next_scan=0,entries={}}
 function M.transfer_gunner(a)
  if not a or S.Unit.alive(a)~=true or S.Application.main_world()~=world then return false end
  local spec=specs[4]
  if gunner.world~=world or gunner.owner~=a then
   gunner={world=world,owner=a,next_scan=0,entries={}}
  end
  if D.time>=gunner.next_scan then
   gunner.next_scan=D.time+.5;gunner.entries={}
   local list=S.World.units_by_resource(world,spec[1]);if type(list)~='table'then return false end
   local seen={};local count=0
   for _,u in pairs(list)do
    count=count+1;if count>8 then gunner.entries={};return false end
    if not seen[u]and S.Unit.alive(u)==true and resource(u,spec)then
     seen[u]=true;gunner.entries[#gunner.entries+1]=u
    end
   end
  end
  local matches=0
  for _,u in ipairs(gunner.entries)do
   if S.Unit.alive(u)==true and resource(u,spec)and seated(a,u,spec)then matches=matches+1 end
  end
  return matches==1
 end
 function M.safe_update()
  if not pcall(M.update)then M.kind=nil;M.entries={};M.next_scan=D.time+.5 end
 end
 local value={}
 function M.settings()
  local k=M.kind
  if not k or not D[k..'_enabled']or M.owner~=(pulse and pulse.avatar.unit)or M.world~=world then return D end
  for _,name in ipairs({'forward','right','up','fov','fov_override'})do value[name]=D[k..'_'..name]end
  return value
 end
 return M
end)()

-- Read available game aim preferences without writing game settings. Manual
-- input-page values remain the fallback when native profile access is absent.
D.controller=(function()
 local C={clock=0,next_scan=0,revision=0,active=false,look=0,raw={},held={},edges={},nav_edges={},repeats={},blocked={}}
 local aliases={up={'d_up','up','dpad_up'},down={'d_down','down','dpad_down'},left={'d_left','left','dpad_left'},right={'d_right','right','dpad_right'},start={'start','options'},back={'back','share','view','select'},left_thumb={'left_thumb','l3'},right_thumb={'right_thumb','r3'},left_shoulder={'left_shoulder','l1'},right_shoulder={'right_shoulder','r1'},left_trigger={'left_trigger','l2'},right_trigger={'right_trigger','r2'},a={'a','cross'},b={'b','circle'},x={'x','square'},y={'y','triangle'},touch={'touch','touchpad'}}
 local order={'up','down','left','right','start','back','left_thumb','right_thumb','left_shoulder','right_shoulder','left_trigger','right_trigger','a','b','x','y','touch'}
 local nav={up='up',down='down',left='left',right='right',enter='a',back='b'}
 local function call(d,name,...)
  if type(d)~='table'or type(d[name])~='function'then return end
  local ok,v=pcall(d[name],...);if ok then return v end
 end
 local function connected(d)return call(d,'active')==true or call(d,'connected')==true end
 local function key(name)return type(name)=='string'and name:match('^pad:([%w_]+)$')or nil end
 function C.valid_binding(name,allow_off)
  local k=key(name);return k~=nil and(aliases[k]~=nil or(allow_off and k=='off'))or false
 end
 local function clear()
  if C.active then C.revision=C.revision+1 end
  C.active=false;C.device=nil;C.look=0;C.raw={};C.held={};C.edges={};C.nav_edges={};C.repeats={};C.blocked={};C.buttons={};C.choices={};C.menu_seen=false
 end
 local function find_look(d)
  C.axes_at=C.clock+1;C.look_axis=nil
  local axes=call(d,'num_axes')
  local aliases={right=true,right_stick=true,right_thumb=true,rightthumb=true,look=true}
  if finite(axes)and axes>=0 and axes<=16 and axes==math.floor(axes)then
   for id=0,axes-1 do
    local name=call(d,'axis_name',id)
    if type(name)=='string'and aliases[name:lower():gsub('[%s%-]','_')]then C.look_axis=id;return end
   end
  end
 end
 local function find()
  if C.clock<C.next_scan then return end
  C.next_scan=C.clock+1
  for _,family in ipairs({'Pad','PS4Pad','PS5Pad'})do
   for slot=1,(family=='Pad'and 8 or 4)do
    local name=family..slot;local d=S[name]
    if connected(d)then
     local n=call(d,'num_buttons')
     if finite(n)and n>=1 and n<=64 and n==math.floor(n)then
      local by={}
      for id=0,n-1 do local s=call(d,'button_name',id);if type(s)=='string'and #s<=64 then by[s:lower()]=id end end
      local buttons,choices={},{}
      for _,k in ipairs(order)do for _,alias in ipairs(aliases[k])do if by[alias]~=nil then buttons[k]=by[alias];choices[#choices+1]='pad:'..k;break end end end
      if #choices>0 then
       C.device=name;C.buttons=buttons;C.choices=choices;C.active=true;C.seed=true;C.revision=C.revision+1
       C.ps=by.cross~=nil;C.name=call(d,'name');C.check_at=C.clock+1;C.look_axis=nil
       find_look(d)
       return
      end
     end
    end
   end
  end
 end
 function C.down(name)
  local k=key(name);return C.active and k~=nil and C.held[k]==true or false
 end
 function C.shortcut(name)
  local k=key(name);return k~=nil and not C.blocked[k]and C.down(name)or false
 end
 -- Menu edges are handled by the unified shortcut.
 function C.nav(name)return C.nav_edges[name]==true end
 function C.begin(dt)
  C.clock=C.clock+(finite(dt)and dt>0 and math.min(dt,.25)or 1/60)
  if C.active then
   local d=S[C.device]
   if not connected(d)then clear();C.next_scan=C.clock+1
   elseif C.clock>=C.check_at then
    C.check_at=C.clock+1
    if call(d,'name')~=C.name then clear();C.next_scan=C.clock end
   end
  end
  if not C.active then find()end
  C.edges={};C.nav_edges={};C.look=0
  if not C.active then return end
  local d=S[C.device];local cache=C.key_cache
  if not cache or cache.buttons~=C.buttons or cache.revision~=C.revision or cache.menu~=D.panel_open
   or cache.aim~=D.aim_key or cache.scope~=D.scope_key or cache.toggle~=D.toggle_key
   or cache.open~=D.menu_key or cache.recovery~=D.recovery_key then
   cache={buttons=C.buttons,revision=C.revision,menu=D.panel_open,aim=D.aim_key,scope=D.scope_key,
    toggle=D.toggle_key,open=D.menu_key,recovery=D.recovery_key,keys={}}
   for _,name in ipairs({D.aim_key or'',D.scope_key or'',D.toggle_key or'',D.menu_key or'',D.recovery_key or''})do
    local k=key(name);if k and C.buttons[k]~=nil then cache.keys[k]=true end
   end
   if D.panel_open then for k in pairs(C.buttons)do cache.keys[k]=true end end
   C.key_cache=cache
  end
  local wanted_keys=cache.keys
  local raw,held={},{}
  for k in pairs(wanted_keys)do
   local value=call(d,'button',C.buttons[k]);if value==true then value=1 elseif value==false then value=0 end
   if finite(value)then
    value=math.max(0,math.min(1,value));raw[k]=value
    local threshold=(k=='left_trigger'or k=='right_trigger')and(C.held[k]and .25 or .5)or .5
    held[k]=value>threshold
    if held[k]and not C.held[k]and not C.seed then C.edges[k]=true end
    if C.seed and held[k]then C.blocked[k]=true elseif not held[k]then C.blocked[k]=nil end
   end
  end
  C.raw=raw;C.held=held;C.seed=false
  if D.panel_open then
   for action,k in pairs(nav)do
    if held[k]then
     if not C.menu_seen then C.repeats[action]=math.huge
     elseif C.edges[k]then C.nav_edges[action]=true;C.repeats[action]=C.clock+.35
     elseif(action=='up'or action=='down'or action=='left'or action=='right')and C.clock>=(C.repeats[action]or math.huge)then C.nav_edges[action]=true;C.repeats[action]=C.clock+.08 end
    else C.repeats[action]=nil end
   end
  else C.repeats={}end
  C.menu_seen=D.panel_open==true
  if not pulse and C.look_axis==nil and C.clock>=(C.axes_at or 0)then find_look(d)end
  if not pulse and C.look_axis~=nil then
   local v=call(d,'axis',C.look_axis)
   if v~=nil then local ok,x,y,z=pcall(S.Vector3.to_elements,v);if ok and finite(x)and finite(y)then local length=math.sqrt(x*x+y*y);if length>.08 then C.look=math.min(1.5,length)end end end
  end
 end
 function C.safe_begin(dt)
  if not pcall(C.begin,dt)then clear();C.next_scan=C.clock+1 end
 end
 return C
end)()

D.aim_settings=(function()
 local P={revision=0,ids={},source='manual',profile=nil,bindings={}}
 function P.valid_binding(name)
  if type(name)~='string'or #name>40 then return false end
  if name:sub(1,4)=='pad:'then return D.controller and D.controller.valid_binding(name,false)or false end
  if name:match('^mouse:[%w_]+$')then
   local part=name:sub(7);if part~='left'and part~='right'and part~='middle'and part~='extra_1'and part~='extra_2'then return false end
   return true
  end
  return D.keys and D.keys.ids[name]~=nil or false
 end
 function P.refresh(cursor)
  -- Legacy INI auto flags are ignored. Aim behaviour is configured manually.
  D.auto_aim_settings=false
  P.dynamic=D.dynamic_aim==true;P.remember=D.remember_aim==true;P.toggle=D.aim_toggle==true
  local signature='manual/'..tostring(P.dynamic)..'/'..tostring(P.remember)..'/'..tostring(D.aim_toggle)..'/'..tostring(D.aim_key)..'/'..tostring(D.scope_key)..'/aim=manual,scope=manual'
  if D.controller and D.controller.revision>0 then signature=signature..'/padrev='..D.controller.revision end
  if signature~=P.signature then
   P.signature=signature;P.revision=P.revision+1;P.ids={};P.last_aim_toggle=nil
  end
 end
 local function down(key)
  if key:sub(1,4)=='pad:'then return D.controller and D.controller.down(key)or false end
  local cached=P.ids[key]
  -- Resolve mouse handles from the current input context, not a prior seat.
  if key:sub(1,6)=='mouse:'then
   local device=S.Mouse;local name=key:sub(7)
   if type(device)~='table'or type(device.button_id)~='function'or type(device.button)~='function'then return false end
   local ok,id=pcall(device.button_id,name)
   if not ok or not finite(id)or id<0 then return false end
   local good,value=pcall(device.button,id)
   local held=good and(value==true or(type(value)=='number'and value>.5))or false
   if type(cached)=='table'and(cached.device~=device or cached.id~=id)then
    log('AIM input context refreshed '..key..' old='..tostring(cached.id)..' new='..tostring(id))
   end
   P.ids[key]={device=device,id=id};return held
  end
  if cached==nil then
   local device,name=S.Keyboard,key
   if key:sub(1,6)=='mouse:'then device=S.Mouse;name=key:sub(7)end
   if type(device)~='table'or type(device.button_id)~='function'or type(device.button)~='function'then P.ids[key]=false;return false end
   local ok,id=pcall(device.button_id,name)
   if device==S.Keyboard and D.keys then id=D.keys.ids[name];ok=id~=nil end
   cached=ok and finite(id)and id>=0 and{device=device,id=id}or false;P.ids[key]=cached
  end
  if cached==false then return false end
  local ok,v=pcall(cached.device.button,cached.id)
  return ok and(v==true or(type(v)=='number'and v>.5))or false
 end
 function P.button(action)
  return down((action=='aim'and D.aim_key or D.scope_key)or(action=='aim'and'mouse:right'or'mouse:middle'))
 end
 function P.safe_refresh(cursor)
  if not pcall(P.refresh,cursor)then P.dynamic=D.dynamic_aim==true;P.remember=D.remember_aim==true;P.toggle=D.aim_toggle==true end
 end
 return P
end)()

D.ads_input=(function()
 local A={}
 local function begin_exit(q)
  local confirmed=A.confirmed or q.native_scope
  A.active=nil;A.confirmed=nil;A.hip_since=nil;A.switch_until=nil;A.zoom_pose=nil
  if not confirmed then return false end
  A.exiting={at=q.time,distance=q.distance};A.camera=q.camera
  return true
 end
 function A.update(q)
  local edge=q.down and not A.down;local release=A.down and not q.down
  local scope=q.middle and not A.middle
  local changed=A.owner~=q.owner or A.world~=q.world or A.revision~=q.revision
  A.down=q.down;A.middle=q.middle
  if changed or not q.allowed or q.seated then
   A.owner=q.owner;A.world=q.world;A.revision=q.revision
   A.active=nil;A.press=nil;A.confirmed=nil;A.remembered=nil;A.camera=nil;A.exiting=nil;A.switch_until=nil;A.zoom_pose=nil
   return nil
  end
  if A.camera and A.camera~=q.camera then A.active=nil;A.confirmed=nil;A.camera=nil;A.exiting=nil;A.switch_until=nil;A.zoom_pose=nil;return nil end
  if A.exiting then
   local exit=A.exiting
   if edge or scope then
    -- A new deliberate aim request cancels the outgoing transition.
    A.exiting=nil;A.active=q.time;A.confirmed=nil;A.hip_since=nil
    A.press=q.time;A.cancel_tap=false
    return false
   end
   local cleared=q.distance and not q.optic and(q.distance>=.85
    or exit.distance and q.distance-exit.distance>=.20)
   if cleared or q.time-exit.at>=.20 then A.exiting=nil;return false end
   return true
  end
  if edge then
   A.press=q.time;A.cancel_tap=false
   if A.active and(q.dynamic or q.toggle)then A.cancel_tap=true;return begin_exit(q)end
   if q.remember and A.remembered then A.active=q.time;A.confirmed=nil;A.hip_since=nil;A.camera=q.camera end
  end
  if scope and(q.down or q.aiming or A.active)then
   if A.active or q.native_scope then A.remembered=false;return begin_exit(q)end
   A.active=q.time;A.confirmed=nil;A.hip_since=nil;A.camera=q.camera
  end
  if release and not q.toggle then
   if q.dynamic and A.press and q.time-A.press<=.35 and not A.active and not A.cancel_tap then
    A.active=q.time;A.confirmed=nil;A.hip_since=nil;A.camera=q.camera
   elseif A.active and not q.dynamic then return begin_exit(q)end
  end
  if not A.active then
   if q.native_scope then A.remembered=true end
   return nil
  end
  -- A strongly zoomed native optic can sit farther in front of the head
  -- during terrain-adjusted poses. Require a clean native preparation and
  -- stable, on-axis readings across distinct updates before accepting it.
  local optic=q.optic
  if not optic and q.zoom_candidate and(q.prepared or A.confirmed)then
   local sample=q.sample_time or q.time
   local z=A.zoom_pose
   if not z or sample<z.last or sample-z.last>.1
    or math.abs(q.distance-z.distance)>.03 or math.abs(q.projection-z.projection)>.03
    or math.abs(q.fov-z.fov)>.005 then
    z={since=sample,last=sample,count=1,distance=q.distance,projection=q.projection,fov=q.fov};A.zoom_pose=z
   elseif sample>z.last then z.last=sample;z.count=z.count+1 end
   optic=z.count>=3 and sample-z.since>=.10
  else A.zoom_pose=nil end
  -- Input starts clean native preparation immediately. Keep rendering FP
  -- until the native optic reaches the eye; shoulder transit is never ADS.
  -- A weapon switch can leave native ADS without another aim input edge.
  -- Resume rendered FP through that shoulder transit, with a bounded window
  -- for the replacement optic. Explicit release/cancel above takes priority.
  if A.confirmed and q.distance and q.distance>=.85 and not optic then
   A.confirmed=nil;A.active=q.time;A.switch_until=q.time+5;A.hip_since=nil
  end
  if optic then A.confirmed=true;A.remembered=true;A.hip_since=nil;A.switch_until=nil end
  if A.switch_until then
   if q.time>=A.switch_until then A.active=nil;A.confirmed=nil;A.switch_until=nil;return false end
   return false
  end
  if q.time-A.active>.4 and q.hip then
   A.hip_since=A.hip_since or q.time
   if q.time-A.hip_since>=.1 then A.active=nil;A.confirmed=nil;A.hip_since=nil;return false end
  elseif not q.hip then A.hip_since=nil end
  if not A.confirmed and q.time-A.active>1.25 then A.active=nil;A.hip_since=nil;return false end
  return A.confirmed==true
 end
 return A
end)()

local function aiming_state(known,focused,captured,cursor,c,fov,r)
 local view=D.camera_profiles and D.camera_profiles.settings()or D
 D.aim_settings.safe_refresh(cursor)
 local dynamic_mode=D.aim_settings.dynamic;local remember_mode=D.aim_settings.remember
 local input_changed=ads_recovery.input_revision~=nil and ads_recovery.input_revision~=D.aim_settings.revision
 ads_recovery.input_revision=D.aim_settings.revision
 if input_changed then scope_passive=nil;scope_recheck_until=0;ads_recovery.cancel_until=0;ads_recovery.released_scope=false end
 local owner=player_anchor and player_anchor.avatar.unit or nil
 if ads_recovery.avatar~=owner or ads_recovery.world~=world then
  ads_recovery.avatar=owner;ads_recovery.world=world;ads_recovery.hip_projection=nil
  ads_recovery.entry_at=-10;ads_recovery.cancel_until=0;ads_recovery.hip_fire=false;ads_recovery.released_scope=false
  if scope_passive and scope_passive.continuation then scope_passive=nil;scope_recheck_until=0 end
 end
 local previous_pose=native_pose
 local dynamic_start=false
 local right_edge=false
 local down=false
 down=D.aim_settings.button('aim')
 local toggle_mode=D.aim_settings.toggle
 if input_changed then aim_previous=down end
 right_edge=down and not aim_previous
 if known and focused and captured and not cursor and right_edge then
  ads_recovery.released_scope=false
  local leaving_scope=scope_hint or scope_exit_wait or(aim_hint and D.time-ads_recovery.entry_at<=2)
  dynamic_start=(dynamic_mode or remember_mode)and not scope_hint and not scope_exit_wait
  ads_recovery.hip_fire=false;ads_recovery.cancel_until=leaving_scope and not dynamic_start and D.time+.5 or 0
  scope_aim_at=D.time
  scope_recheck_until=0;scope_passive=nil
  scope_exit_wait=scope_hint or scope_exit_wait;scope_until=D.time+.25;scope_seen_close=false
  aim_hint=not aim_hint;scope_hint=false;aim_observed_native=false;hip_since=nil; 
 end
 if known and focused and captured and not cursor and aim_previous and not down and not toggle_mode and scope_hint and aim_observed_native and ads_recovery.entry_at>=0 then
  ads_recovery.cancel_until=D.time+.5
  if not dynamic_mode then ads_recovery.released_scope=true end
 end
 -- A deliberate held-aim release ends the infantry aim session even if
 -- no optic was ever confirmed. A later ping must not reopen it from a
 -- lingering shoulder/zoom pose. Preserve short Dynamic Aim taps and press aim.
 if known and focused and captured and not cursor and not input_changed and aim_previous and not down
  and not scope_hint and not scope_exit_wait and not aim_observed_native
  and not toggle_mode and scope_aim_at>=0 and D.time-scope_aim_at>=.35 then
  ads_recovery.hip_fire=true;ads_recovery.cancel_until=0;ads_recovery.released_scope=true
  aim_hint=false;scope_hint=false;scope_exit_wait=false;scope_seen_close=false;aim_observed_native=false
  scope_recheck_until=0;scope_passive=nil;hip_since=nil
 end
 aim_previous=down
 local middle=false
 middle=D.aim_settings.button('scope')
 if input_changed then middle_previous=middle end
 local middle_edge=middle and not middle_previous;middle_previous=middle
 -- Vehicle view controls must not become infantry scope requests. Consume
 -- the input edges even when blocked so leaving a seat cannot replay them.
 if(dynamic_mode or remember_mode)and known and focused and captured and not cursor and(right_edge or middle_edge or scope_passive or scope_hint or scope_exit_wait)
  and seated_scope_context(right_edge or middle_edge)then
  aim_hint=false;scope_hint=false;scope_exit_wait=false;scope_seen_close=false;scope_recheck_until=0;scope_passive=nil
  aim_observed_native=false;hip_since=nil;native_pose=nil
  ads_recovery.hip_fire=false;ads_recovery.cancel_until=0;ads_recovery.entry_at=-10;ads_recovery.released_scope=false
  D.ads_input.update({down=down,middle=middle,world=world,owner=owner,revision=D.aim_settings.revision,allowed=false})
  D.aim_hint=false;D.scope_hint=false
  return false
 end
 if cursor then ads_recovery.hip_fire=false;ads_recovery.cancel_until=0;ads_recovery.entry_at=-10;ads_recovery.released_scope=false;aim_hint=false;scope_hint=false;scope_exit_wait=false;scope_seen_close=false;scope_recheck_until=0;scope_passive=nil;scope_aim_at=-10;aim_observed_native=false;hip_since=nil end
 if c and(not pulse or not pulse.frame)then
  native_pose=nil
  local a=pulse and pulse.avatar or choose_avatar(c,r)
  if a and S.Unit.alive(a.unit)==true then
   local hx,hy,hz=head_xyz(a.unit,a.node)
   local x,y,z=camera_world_position(c)
   local fx,fy,fz=camera_world_forward(c)
   if hx and x and fx then
    local eye=pulse and pulse.last_written_eye
    local own_echo=eye and eye.camera==c and D.time-eye.time>=0 and D.time-eye.time<=.25
     and(x-eye.x)^2+(y-eye.y)^2+(z-eye.z)^2<=.000225 or false
    native_pose={distance=math.sqrt((x-hx)^2+(y-hy)^2+(z-hz)^2),projection=(x-hx)*fx+(y-hy)*fy+(z-hz)*fz,camera=c,time=D.time,fov=fov,own_fp_echo=own_echo}
   end
  end
 elseif not c then native_pose=nil end
 local fresh=native_pose and native_pose.camera==c and D.time-native_pose.time>=0 and D.time-native_pose.time<=.1 and not native_pose.own_fp_echo
 local input_handoff=D.ads_input.update({time=D.time,world=world,owner=owner,revision=D.aim_settings.revision,
  down=down,middle=middle,dynamic=dynamic_mode,toggle=toggle_mode,remember=remember_mode,
  aiming=aim_hint,native_scope=scope_hint,camera=c,
  allowed=wanted and owner~=nil and c~=nil and known and focused and captured and not cursor
   and player_anchor and not player_anchor.displaced and not player_anchor.retired and not retired(owner),
  seated=(D.camera_profiles and D.camera_profiles.kind and D.camera_profiles.kind~='foot')or seated_scope_context(false),
  distance=fresh and native_pose.distance or nil,
  prepared=scope_passive and scope_passive.input_entry and scope_passive.camera==c and scope_passive.prepared,
  sample_time=fresh and native_pose.time or nil,
  fov=fov,projection=fresh and native_pose.projection or nil,
  zoom_candidate=fresh and finite(fov)and fov>0 and fov<=.35
   and(not finite(hip_fov)or fov<=hip_fov*.60)
   and native_pose.distance<1.25 and native_pose.projection>-.5
   and native_pose.distance*native_pose.distance-native_pose.projection*native_pose.projection<=.1225,
  optic=fresh and finite(fov)and native_pose.distance<.65 and native_pose.projection>-.5,
  hip=fresh and finite(fov)and fov>=.6 and native_pose.distance>1.25})
 if input_handoff~=nil then
  scope_hint=input_handoff;scope_exit_wait=false
  if D.ads_input.active and not input_handoff then
   -- Reuse the established clean-input/rendered-FP bridge. Do not publish
   -- its native shoulder pose, nor overwrite the original preparation data.
   if not scope_passive or not scope_passive.input_entry or scope_passive.camera~=c then
    scope_passive={at=D.ads_input.active,camera=c,right=true,tap=true,input_entry=true,
     distance=native_pose and native_pose.distance,fov=fov}
   end
   scope_recheck_until=D.ads_input.switch_until or D.ads_input.active+1.25
  else scope_passive=nil;scope_recheck_until=0 end
  scope_seen_close=input_handoff;aim_observed_native=input_handoff
  if input_handoff then ads_recovery.entry_at=D.time;ads_recovery.hip_fire=false end
  D.aim_hint=aim_hint;D.scope_hint=scope_hint
  return input_handoff
 end
 -- Dynamic Aim Mode can open the native sights with a short right click.
 -- Prepare clean authored input on press, but retain the FP renderer until
 -- a released tap and actual optic movement confirm the hand-off.
 if dynamic_start and c and native_pose then
  local distance=native_pose.distance;local start_fov=fov
  if previous_pose and previous_pose.camera==c and finite(previous_pose.time)and D.time-previous_pose.time>=0 and D.time-previous_pose.time<=.10 then
   distance=math.max(distance,previous_pose.distance)
   if finite(start_fov)and finite(previous_pose.fov)then start_fov=math.max(start_fov,previous_pose.fov)end
  end
  -- A dive can transiently narrow the hip projection before the tap.
  -- Prefer the learned hip baseline only for that small (<=5%) deviation;
  -- genuinely zoomed projections and wider-than-hip transitions stay guarded.
  if dynamic_mode and finite(hip_fov)and finite(start_fov)
   and start_fov>=hip_fov*.95 and start_fov<hip_fov then start_fov=hip_fov end
  scope_passive={at=D.time,distance=distance,aim=false,fov=start_fov,camera=c,right=true,tap=remember_mode,remembered=remember_mode}
  scope_recheck_until=D.time+1.25;scope_until=D.time+.35
 end
 if scope_passive and scope_passive.right and not scope_passive.tap then
  if not dynamic_mode or D.time-scope_passive.at>.35 then scope_passive=nil;scope_recheck_until=0
  elseif not down then scope_passive.tap=true end
 end
 if scope_passive and scope_passive.camera~=c then scope_passive=nil;scope_recheck_until=0 end
 local pose_aim=native_pose and native_pose.distance<1.1 and native_pose.projection>-.3 or false
 local hip=native_pose and(native_pose.distance>1.25 or native_pose.projection<-.75)or false
 -- Learn only the restored native projection, never the mod's FOV target.
 -- Refresh a settled hip baseline after in-game FOV changes; pending ADS,
 -- menus and scoped cameras cannot teach a new baseline.
 if known and focused and captured and not cursor and hip and not aim_hint and not scope_hint and not scope_exit_wait
  and not scope_passive and not D.terminal_active and finite(fov)and fov>=.6 and fov<=1.8 then
  if not hip_fov then hip_fov=fov end
  local q=ads_recovery.hip_projection
  if not q or q.camera~=c or not finite(q.time)or D.time-q.time>.1 or math.abs(q.fov-fov)>.005 then
   ads_recovery.hip_projection={camera=c,fov=fov,since=D.time,time=D.time}
  else
   q.time=D.time
   if D.time-q.since>=.2 then hip_fov=fov end
  end
 else ads_recovery.hip_projection=nil end
 local zoom=hip_fov and finite(fov)and fov<hip_fov*.9 or false
 if not aim_hint and not scope_hint and not scope_exit_wait and not D.terminal_active and native_pose and native_pose.distance>=1.25 and native_pose.distance<=5 then
  hip_distance=math.max(hip_distance or 0,native_pose.distance)
 end
 -- A released Dynamic tap that is moving back OUT of an optic must not
 -- leave a pending-entry flag suppressing ordinary backward clearance.
 if dynamic_mode and scope_passive and scope_passive.right and scope_passive.tap
  and scope_passive.prepared and not scope_passive.continuation and not scope_passive.remembered
  and not down and not aim_hint and not scope_hint and not scope_exit_wait
  and hip and not zoom and native_pose and finite(scope_passive.distance)
  and native_pose.distance>scope_passive.distance+.4 then
  scope_passive=nil;scope_recheck_until=0
 end
 local narrow_zoom=zoom and finite(fov)and fov<.6
 local native_aim=pose_aim or(native_pose and hip_distance and native_pose.distance<hip_distance*.6 and native_pose.projection>-hip_distance*.65)or false
 -- A recent exit from a confirmed optic followed by released aim and a
 -- native hip pose is cancellation evidence, not permission to reopen ADS.
 if ads_recovery.cancel_until>0 and D.time<=ads_recovery.cancel_until and not down and hip and not native_aim and not zoom then
  ads_recovery.hip_fire=true;ads_recovery.cancel_until=0
  scope_hint=false;scope_exit_wait=false;scope_seen_close=false;aim_observed_native=false
  scope_recheck_until=0;scope_passive=nil;hip_since=nil
 elseif D.time>ads_recovery.cancel_until then ads_recovery.cancel_until=0 end
 if ads_recovery.hip_fire then
  scope_hint=false;scope_exit_wait=false;scope_recheck_until=0;scope_passive=nil
  D.aim_hint=aim_hint;D.scope_hint=false
  return false
 end
 -- Per-weapon/global remembered sights can reopen after a pickup or swap
 -- without a middle-click and without a previously confirmed scope.
 if remember_mode and not scope_hint and not scope_exit_wait and not scope_passive and native_pose and previous_pose
  and known and focused and captured and not cursor and(down or(toggle_mode or dynamic_mode)and aim_hint)
  and previous_pose.camera==c and finite(previous_pose.time)and D.time-previous_pose.time>=0 and D.time-previous_pose.time<=.1
  and previous_pose.distance>=1.1 and native_pose.distance<=.65 and previous_pose.distance-native_pose.distance>=.4 then
  scope_passive={at=D.time,distance=previous_pose.distance,fov=finite(hip_fov)and hip_fov or previous_pose.fov,camera=c,right=true,tap=true,remembered=true}
  scope_recheck_until=D.time+1.25;scope_until=D.time+.35
 end
 -- Recover toggle tracking when native aim is cancelled by sprinting/another action.
 if known and focused and captured and not cursor and middle_edge and(scope_hint or scope_exit_wait)then
  scope_hint=not scope_hint;aim_observed_native=false;hip_since=nil
  scope_exit_wait=not scope_hint;scope_until=D.time+(scope_hint and .35 or .25);scope_seen_close=false
  scope_recheck_until=scope_hint and D.time+1.25 or 0;scope_passive=nil
 elseif known and focused and captured and not cursor and middle_edge then
  -- Unaimed middle clicks may be pings. Watch for a subsequent real optic
  -- movement, but do not yield FP just because right-click happened recently.
  local request_distance=native_pose and native_pose.distance or nil
  local request_fov=fov
  -- While FP is OFF, the native update may open the optic before this poll.
  -- Use at most100ms of the SAME camera's prior numeric observation to keep
  -- the actual approach/zoom baseline, never a stale or foreign camera pose.
  if previous_pose and previous_pose.camera==c and finite(previous_pose.time)
   and D.time-previous_pose.time>=0 and D.time-previous_pose.time<=.10 then
   request_distance=math.max(request_distance or 0,previous_pose.distance)
   if finite(request_fov)and finite(previous_pose.fov)then request_fov=math.max(request_fov,previous_pose.fov)end
  end
  scope_passive={at=D.time,distance=request_distance,aim=aim_hint and native_aim,fov=request_fov,camera=c,entry_ceiling=hip_fov,middle_entry=(aim_hint and native_aim)or(finite(request_distance)and request_distance>=1.1)}
  scope_recheck_until=D.time+1.25;scope_until=D.time+.35
 end
 if scope_hint and pose_aim then scope_seen_close=true;aim_observed_native=true;ads_recovery.entry_at=D.time
 elseif scope_hint and finite(fov)and fov<.6 then aim_observed_native=true;ads_recovery.entry_at=D.time end
 -- Entry can briefly pass through both an eye pose and a shoulder pose before
 -- settling. Do not mistake that shoulder dip for a sprint cancellation.
 if scope_hint and scope_seen_close and D.time>=scope_until and hip and not pose_aim and not narrow_zoom then
  hip_since=hip_since or D.time
  if D.time-hip_since>=0 then
   scope_hint=false;hip_since=nil
   -- Weapon swaps can close and reopen a confirmed optic without an input
   -- edge. Keep clean native input during that bounded continuation, while
   -- rendering FP through the shoulder phase. A fresh approach/zoom is
   -- still required; cursor, aim cancellation and camera changes clear it.
   if not right_edge and not middle_edge then
    -- A weapon swap may expose the outgoing optic's projection during its
    -- shoulder phase. The next weapon can legitimately return to the game's
    -- native hip FOV; never use the mod's camera FOV as that reference.
    scope_passive={at=D.time,distance=native_pose.distance,fov=finite(hip_fov)and hip_fov or fov,camera=c,right=true,tap=true,continuation=true}
    scope_recheck_until=D.time+5
   end
  end
 else hip_since=nil end
 if scope_hint and not aim_observed_native and D.time>=scope_until and hip then
  scope_hint=false; 
 end
 if scope_exit_wait and not narrow_zoom and((native_pose and not pose_aim and(native_pose.distance>1.1 or native_pose.projection<-.3))or(not native_pose and D.time>=scope_until))then
  scope_exit_wait=false; 
 end
 -- A Dynamic Aim tap can narrow FOV while its native camera is still
 -- traversing the shoulder view. Do not hand off solely on that early zoom.
 local right_entry_ready=true
 if scope_passive and scope_passive.right then
  local q=scope_passive;local last=q.settle_pose
  if native_pose and native_pose.camera==c and finite(fov)then
   if not last or last.time~=D.time then
    local stable=last and D.time-last.time>0 and D.time-last.time<=.1
     and math.abs(native_pose.distance-last.distance)<.035
     and math.abs(native_pose.projection-last.projection)<.05 and math.abs(fov-last.fov)<.02
    q.settle_since=stable and(q.settle_since or last.time)or nil
    q.settle_count=stable and(q.settle_count or 1)+1 or 1
    -- A moving optic need not stop at a fixed head-relative point. For
    -- unchanged-projection continuations, require sustained samples inside
    -- the same small eye region, excluding our own written FP eye position.
    local forward=(view.forward or .12)+(D.body_shift or 0);local up=math.abs(view.up or .03)
    local own_distance=math.sqrt(forward^2+(view.right or 0)^2+(view.up or .03)^2)
    local own_point=math.abs(native_pose.distance-own_distance)<=.035
     and native_pose.projection>=forward-up-.002 and native_pose.projection<=forward+up+.002
    local eye_ok=(q.continuation or q.remembered)and q.prepared and finite(q.distance)and q.distance>=.9
     and native_pose.distance<=.55 and native_pose.projection>-.5 and q.distance-native_pose.distance>=.75
     and finite(q.fov)and fov<=q.fov+.005 and not own_point and not ads_recovery.released_scope
    local eye_continues=eye_ok and last and last.eye_ok and D.time-last.time>0 and D.time-last.time<=.1
    q.eye_since=eye_ok and(eye_continues and(q.eye_since or last.time)or D.time)or nil
    q.eye_count=eye_ok and(eye_continues and(q.eye_count or 1)+1 or 1)or 0
    q.settle_pose={time=D.time,distance=native_pose.distance,projection=native_pose.projection,fov=fov,eye_ok=eye_ok}
   end
   right_entry_ready=(pose_aim and not q.continuation)or(q.settle_since~=nil and(native_pose.distance<=1.1 or D.time-q.settle_since>=.05))
  else right_entry_ready=false end
  -- A widening transition is not the completed optic. Real Dynamic Aim
  -- captures briefly move near the head before their actual scope zoom.
  -- Preserve explicit unchanged-FOV optics; this is not a fixed delay.
 end
 -- The widening guard applies to explicit middle-mouse entries as well as
 -- Dynamic Aim taps. It never opens a scope or creates an input request.
 if scope_passive and finite(fov)then
  local ceiling=scope_passive.fov
  if finite(scope_passive.entry_ceiling)then ceiling=finite(ceiling)and math.min(ceiling,scope_passive.entry_ceiling)or scope_passive.entry_ceiling end
  if finite(ceiling)and fov>ceiling+.005 then right_entry_ready=false end
 end
 local passive_confirmed=not scope_passive or(native_pose and((scope_passive.aim and native_pose.distance<.35)or(D.time>scope_passive.at and scope_passive.distance and native_pose.distance<scope_passive.distance-.15)))
 -- Recorded MG/HMG optics reached0.698rad behind the projection cutoff,
 -- starting only1.15m from the head. Recognise a measured zoom reduction
 -- with actual headward movement. Low game FOV can leave very little zoom
 -- even in a real optic; use the existing native hip-zoom evidence plus a
 -- measurable pending-request reduction and head
 -- approach instead of a fixed15% magnification. The pending-input, widened
 -- projection, cancellation and same-camera guards remain in force.
 -- A middle click or an already narrow FOV alone still proves nothing.
 local zoom_entry=scope_passive and finite(fov)and finite(scope_passive.fov)
  and scope_passive.fov>=.6
  and native_pose and finite(scope_passive.distance)
  and native_pose.distance<scope_passive.distance-.15
  and((narrow_zoom and fov<scope_passive.fov*.9)or(native_pose.distance<=1.1 and zoom and fov<scope_passive.fov-.005))
 -- Fast movement/turning can keep the native optic behind the narrow
 -- forward-projection cutoff for several frames. A pending middle click
 -- plus a large camera approach into the head region is separate evidence;
 -- do not require that moving optic to finish blending before yielding.
 local approaching_optic=scope_passive and native_pose and finite(scope_passive.distance)
  and scope_passive.distance>=.9 and native_pose.distance<=.65
  and scope_passive.distance-native_pose.distance>=.75
 -- Iron sights can keep hip FOV; low-zoom optics may reduce it by less
 -- than the zoom threshold. Both require the same sustained eye evidence.
 -- Require a prepared same-camera continuation, a large fresh approach,
 -- and sustained distinct-time eye samples. A short rebound or our own FP
 -- point is not permission to reopen ADS after released hold-aim.
 local unzoomed_entry=false
 if scope_passive and(scope_passive.continuation or scope_passive.remembered)and scope_passive.prepared and native_pose
  and native_pose.camera==c and finite(fov)and finite(scope_passive.fov)
  and fov<=scope_passive.fov+.005 and approaching_optic
  and native_pose.distance<=.55 and native_pose.projection>-.5 and not ads_recovery.released_scope
  and scope_passive.eye_since and D.time-scope_passive.eye_since>=(native_pose.distance>.35 and .05 or .015)and(scope_passive.eye_count or 0)>=3
  and(native_pose.distance<=.35 or scope_passive.settle_since and D.time-scope_passive.settle_since>=.05)then
  local forward=(view.forward or .12)+(D.body_shift or 0)
  local own_distance=math.sqrt(forward^2+(view.right or 0)^2+(view.up or .03)^2)
  local up=math.abs(view.up or .03)
  local own_projection=native_pose.projection>=forward-up-.002 and native_pose.projection<=forward+up+.002
  local own_point=math.abs(native_pose.distance-own_distance)<=.035 and own_projection
  unzoomed_entry=not own_point
 end
 -- A deferred scene read can echo our last FP write during a sprint turn.
 -- That self-written position is not proof that the native optic arrived.
 -- A real, substantial optical zoom remains independent confirmation.
 if scope_passive and native_pose and native_pose.own_fp_echo then
  local ceiling=scope_passive.fov
  if finite(hip_fov)then ceiling=finite(ceiling)and math.min(ceiling,hip_fov)or hip_fov end
  local optical_zoom=finite(fov)and finite(ceiling)and fov<ceiling*.9
  if not optical_zoom then right_entry_ready=false;unzoomed_entry=false end
 end
 if not D.terminal_active and scope_passive and(right_entry_ready or unzoomed_entry)and(not scope_passive.right or scope_passive.tap)and not scope_hint and not scope_exit_wait and D.time<scope_recheck_until and(not(scope_passive.continuation or scope_passive.remembered)or zoom_entry or unzoomed_entry)and((pose_aim and passive_confirmed)or zoom_entry or approaching_optic)then
  if not scope_passive.continuation then ads_recovery.released_scope=false end
  scope_hint=true;scope_seen_close=true;aim_observed_native=true;scope_until=math.max(scope_until,D.time+.1);hip_since=nil
  scope_passive=nil;scope_recheck_until=0;ads_recovery.entry_at=D.time
 end
 if scope_passive and D.time>=scope_recheck_until then scope_passive=nil end
 D.aim_hint=aim_hint;D.scope_hint=scope_hint
 return scope_hint or scope_exit_wait
end
-- Terminal classification is disabled. Retain its saved preference for
-- compatibility, without calling the withdrawn animation snapshot APIs.
local function mission_terminal_active(c)
 D.terminal_active=false
 return false
end
-- Fast resume reuses only a still-valid, previously confirmed camera/owner.
function D.confirmed_resume(r,c)
 local a=player_anchor
 if not a or a.world~=world or a.record~=r or not c or a.retired or a.displaced
  or retired(a.avatar.unit)or S.Application.main_world()~=world then return false end
 if S.Unit.alive(a.avatar.unit)~=true or camera(r)~=c then return false end
 return anchor_in_range(c,a.avatar)==true
end
local ship_camera_state={world=nil,avatar=nil,active=false}
local function ship_camera_owned(c,selected)
 local state=ship_camera_state
 local a=selected or(player_anchor and player_anchor.world==world and player_anchor.avatar)
 if not a or not c or S.Unit.alive(a.unit)~=true then state.active=false;return false end
 -- These are the verified bridge galaxy-table / campaign interaction resources.
 -- Mission movement, vehicles and ragdolls do not use this ship-only guard.
 local ship=false
 for _,u in ipairs(ship_tables)do if S.Unit.alive(u)==true then ship=true;break end end
 if not ship then state.active=false;return false end
 if state.world~=world or state.avatar~=a.unit then state.world=world;state.avatar=a.unit;state.active=false end
 if pulse and pulse.frame then return state.active end
 local hx,hy,hz=head_xyz(a.unit,a.node)
 local cx,cy,cz=camera_world_position(c)
 if not hx or not cx then return state.active end
 local distance=math.sqrt((hx-cx)^2+(hy-cy)^2+(hz-cz)^2)
 local active=distance>(state.active and 4 or 5)

 state.active=active
 return active
end
-- A known rig or tank driver attachment is a separate authored camera context.
-- Never use this path to acquire an avatar or rescue a previously lost owner.
D.rig_driver=(function()
 local R={entries={},next_scan=0,blocked=false}
 local specs={
  {path='content/fac_helldivers/vehicles/oilrig/oil_rig',hash='#id[423ff97d57ab04f5]',node='attach_driver'},
  {path='content/fac_helldivers/vehicles/tank/tank',hash='#id[16474112801385b6]',node='attach_driver_final'},
  {path='content/fac_helldivers/vehicles/tank_storm/tank_storm',hash='#id[b0c9faf4af8903f9]',node='attach_driver_final'}
 }
 local function point(u,name)
  if S.Unit.alive(u)~=true or S.Unit.has_node(u,name)~=true then return end
  local n=S.Unit.node(u,name)
  if not finite(n)or n<1 or n%1~=0 then return end
  local x,y,z=xyz(S.Unit.world_position(u,n));if x then return{x=x,y=y,z=z}end
 end
 local function dist(a,b)return(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
 local function valid(u)
  if S.Unit.alive(u)~=true then return false end
  local n=S.Unit.debug_name(u)
  if type(n)=='string'then for _,spec in ipairs(specs)do
   if n==spec.path or n:lower()==spec.hash then return spec end
  end end
 end
 local function drop()R.session=nil;R.blocked=false;R.seated=false;R.foot=false end
 -- Read only the already established driver, never candidates or attachments.
 local function exit_state(u,strict)
  if type(S.Unit.has_animation_state_machine)~='function'or type(S.Unit.animation_get_state)~='function'then return strict and 'unconfirmed'or 'unknown'end
  if S.Unit.alive(u)~=true or S.Unit.has_animation_state_machine(u)~=true then return strict and 'unconfirmed'or 'unknown'end
  local st={pcall(S.Unit.animation_get_state,u)}
  if not st[1]then return strict and 'unconfirmed'or 'unknown'end
  local l5,l9,l14,l22=st[6],st[10],st[15],st[23]
  if l14==103 then return 'dead'end
  if l14==17 or l9==299 then return 'pod'end
  if l5==0 and l22==0 then return 'unconfirmed'end
  -- Existing FRV seated states; live capture confirms gunner60 and passenger68.
  -- These identify only the retained owner, never a new avatar candidate.
  if finite(l5)and l5>0 and finite(l22)and l22>0 then
   if l14==21 or l14==22 or l14==23 or l14==27 or l14==86 or l14==87 or l14==88 then return 'emplacement'end
   if l14==60 then return 'frv_gunner'end
   if l14==61 or l14==62 or l14==65 or l14==66 or l14==67 or l14==68 then return 'frv_passenger'end
  end
  if (l14==36 or l14==3 or l14==98 or l14==101)and finite(l5)and l5>0 and finite(l22)and l22>0 then return 'foot'end
  if strict and(not finite(l5)or l5<=0 or not finite(l22)or l22<=0)then return 'unconfirmed'end
  return 'unknown'
 end
 -- Retain the proven local pair BEFORE the vehicle camera can displace it.
 -- FRV animation states identify passengers/gunners; driver IK uses the existing
 -- multi-limb seat proof. Never acquire an avatar through this path.
 function R.track_frv()
  local a=player_anchor;local ticket=R.transfer
  if not a or a.world~=world or a.retired or retired(a.avatar.unit)
   or S.Unit.alive(a.avatar.unit)~=true then
   if ticket and ticket.frv then R.transfer=nil end;return
  end
  if ticket and ticket.frv and(ticket.anchor~=a or ticket.unit~=a.avatar.unit or ticket.view.record~=a.record)then R.transfer=nil;ticket=nil end
  if R.frv_check and D.time>=R.frv_check and D.time-R.frv_check<.1 then return end
  R.frv_check=D.time
  if not(ticket and ticket.frv)and(not pulse or pulse.avatar.unit~=a.avatar.unit or pulse.record~=a.record
   or a.displaced or ui_blocked or not ui_ready)then return end
  if window_flag('has_focus')~=true or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then return end
  local state=exit_state(a.avatar.unit,true)
  if state=='dead'or state=='pod'then if ticket and ticket.frv then R.transfer=nil end;return end
  local mounted=state=='frv_gunner'or state=='frv_passenger'
  if not mounted and state~='unconfirmed'then
   mounted=seated_scope_context(false)and D.vehicle_scope_kind=='frv'
  end
  if mounted then
   if ticket and ticket.frv then ticket.at=D.time
   elseif not R.session then
    R.transfer={anchor=a,unit=a.avatar.unit,view=pulse,at=D.time,frv=true}
    log('FRV recovery: retained confirmed local camera')
   end
  elseif ticket and ticket.frv and not wanted and state=='foot'then
   -- Keep identity while the user's camera preference is OFF; never activate it.
   ticket.at=D.time
  end
 end
 function R.update()
  R.seated=false;R.foot=false
  if R.world~=world then R.world=world;R.entries={};R.next_scan=0;R.transfer=nil;R.focus_lost_at=nil;drop()end
  local a=player_anchor
  if not a or a.world~=world or a.retired or retired(a.avatar.unit)then R.transfer=nil;drop();return end
  if not wanted then R.blocked=false;return end
  -- Focus loss suspends the display, not the retained driver's recovery lifetime.
  if window_flag('has_focus')~=true or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then
   R.focus_lost_at=R.focus_lost_at or D.time
   if R.session then R.session.native_stable=nil;R.session.watch=nil;R.session.confirm_at=nil end
   return
  end
  if R.focus_lost_at then
   local paused=math.max(0,D.time-R.focus_lost_at)
   if R.session and R.session.exit_at then R.session.exit_at=R.session.exit_at+paused end
   if R.transfer then R.transfer.at=R.transfer.at+paused end
   R.focus_lost_at=nil
  end
  -- A completed transfer keeps identity evidence for that vehicle's later exit.
  -- This is not permission to select or restore any other diver.
  local ticket=R.transfer
  if ticket then
   if ticket.anchor~=a or ticket.unit~=a.avatar.unit or ticket.view.record~=a.record
    or S.Unit.alive(ticket.unit)~=true or D.time-ticket.at>30 then
    R.transfer=nil
   elseif not R.session then
    local mounted=type(seated_scope_context)=='function'and seated_scope_context(true)
    if not mounted and D.camera_profiles and D.camera_profiles.transfer_gunner then
     mounted=D.camera_profiles.transfer_gunner(ticket.unit)
    end
    if mounted then ticket.at=D.time
    elseif (ticket.frv or(pulse==ticket.view and not a.displaced))
     and window_flag('has_focus')==true and window_flag('mouse_focus')==true
     and window_flag('show_cursor')==false then
     local state=exit_state(ticket.unit)
     if state=='dead'or state=='pod'then
      R.transfer=nil;a.displaced=true;restore('UI suspended');drop();return
     elseif state=='frv_gunner'or state=='frv_passenger'or state=='emplacement'then ticket.at=D.time
     elseif state=='foot'then
     R.session={anchor=a,unit=ticket.unit,view=ticket.view,exit_at=D.time,foot_verified=true,frv_exit=ticket.frv==true}
     R.transfer=nil
     restore('UI suspended');scope_visual_allowed=false;scope_visual=nil;a.displaced=true
     end
    end
   end
  end
  local session=R.session
  if session and session.anchor~=a then drop();session=nil end
  if not session and(a.displaced or not pulse or pulse.avatar.unit~=a.avatar.unit
   or ui_blocked==true or ui_ready==false)then return end
  if D.time>=R.next_scan then
   R.next_scan=D.time+.5;R.entries={}
   local seen={}
   for _,spec in ipairs(specs)do
    local list=S.World.units_by_resource(world,spec.path)
    local count=0
    if type(list)=='table'then for _,u in pairs(list)do
     count=count+1;if count>8 then break end
     if not seen[u]and valid(u)==spec then seen[u]=true;R.entries[#R.entries+1]=u end
    end end
   end
  end
  -- No seat candidate means no new avatar/root reads on the ship or in a hellpod.
  if not session and #R.entries==0 then return end
  if S.Unit.alive(a.avatar.unit)~=true then drop();return end
  local root=point(a.avatar.unit,'StingrayEntityRoot');if not root then drop();return end
  local seat,count=nil,0
  for _,u in ipairs(R.entries)do local spec=valid(u);if spec then
   local p=point(u,spec.node)
   if p and dist(root,p)<.0225 then seat=u;count=count+1 end
  end end
  if not session then
   if count~=1 then return end
   -- Entry is allowed only from the still-trusted first-person owner.
   session={anchor=a,unit=a.avatar.unit,seat=seat,view=pulse};R.session=session
   restore('UI suspended');scope_visual_allowed=false;scope_visual=nil
   a.displaced=true
  end
  R.blocked=true
  local c=camera(a.record);local cx,cy,cz
  if c then cx,cy,cz=camera_world_position(c)end
  if not cx then drop();return end
  local cp={x=cx,y=cy,z=cz}
  -- A new diver near the authored camera releases the normal respawn path.
  for _,other in ipairs(avatars)do if other.unit~=session.unit and not retired(other.unit)then
   local excluded=false;for _,old in ipairs(a.roster or{})do if old==other.unit or(type(old)=='table'and old.unit==other.unit)then excluded=true;break end end
   local p=point(other.unit,'StingrayEntityRoot')
   if not excluded and p and dist(p,cp)<64 and dist(p,root)>2.25 then drop();return end
  end end
  -- Exact seat attachment admits entry. Once seated, require clear separation
  -- from THAT seat before exit motion can qualify; vehicle speed/animation
  -- must not impersonate a walking diver's camera/body co-motion.
  local seat_spec=session.seat and valid(session.seat)
  local retained_seat=seat_spec and point(session.seat,seat_spec.node)
  R.seat_distance=retained_seat and math.sqrt(dist(root,retained_seat))or nil
  local still_seated=not session.manual and(count==1 or(retained_seat and dist(root,retained_seat)<1))
  if still_seated then
   R.seated=true
   if dist(root,cp)>1600 then drop();return end
   if count==1 then
    session.seat=seat;R.transfer=nil
    session.exit_at=nil;session.native_stable=nil;session.watch=nil;session.confirm_at=nil;session.progress=0;session.samples=0
    session.departure=false;session.foot_verified=nil
    return
   end
   -- Preserve evidence during the dismount animation. Relative-seat movement
   -- is mandatory before pre-exit samples may qualify; driving cannot count.
   session.departure=true
  end
  if session.departure and not retained_seat then session.departure=false;session.native_stable=nil;session.watch=nil;session.confirm_at=nil end
  session.exit_at=session.exit_at or D.time
  if D.time-session.exit_at>30 then drop();return end
  -- Require fresh authored-camera/body co-motion after exit. A static corpse
  -- near a new diver, a menu camera, or a moving camera alone cannot pass.
  if window_flag('has_focus')~=true or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then session.native_stable=nil;session.watch=nil;session.confirm_at=nil;session.progress=0;session.samples=0;return end
  for _,other in ipairs(avatars)do if other.unit~=session.unit then
   local p=point(other.unit,'StingrayEntityRoot');if p and dist(p,root)<16 then session.native_stable=nil;session.watch=nil;session.confirm_at=nil;session.progress=0;session.samples=0;return end
  end end
  for _,u in ipairs(retired_avatars)do if u~=session.unit then
   local p=point(u,'StingrayEntityRoot');if p and dist(p,root)<16 then session.native_stable=nil;session.watch=nil;session.confirm_at=nil;session.progress=0;session.samples=0;return end
  end end
  -- A known on-foot state bridges the native driver's distant camera shot.
  -- The general avatar selector remains unchanged and still rejects displaced owners.
  if not still_seated and dist(root,cp)<900 then
   local state=exit_state(session.unit,session.manual)
   if state=='dead'or state=='pod'then drop();return end
   if state=='unconfirmed'then
    session.native_stable=nil;session.watch=nil;session.confirm_at=nil;return end
   -- A verified exit may lead straight into a different confirmed vehicle.
   -- Reuse the same owner only; do not wait for an on-foot camera that cannot settle while seated.
   -- Manual reset retains the exact verified owner/view, but seated recovery
   -- must obtain fresh seat evidence rather than waiting for an on-foot state.
   if session.manual and count==1 and state~='foot' then
    session.manual=nil;session.seat=seat;session.exit_at=nil
    session.native_stable=nil;session.watch=nil;session.confirm_at=nil
    session.progress=0;session.samples=0;session.departure=false
    session.foot_verified=nil;R.transfer=nil;R.seated=true
    return
   end
   local transfer=false
   if session.foot_verified or session.manual then
    transfer=state=='frv_gunner'or state=='frv_passenger'or state=='emplacement'
    if not transfer then transfer=type(seated_scope_context)=='function'and seated_scope_context(true)
     and(D.vehicle_scope_kind=='frv'or D.vehicle_scope_kind=='mech')end
    if not transfer and D.camera_profiles and D.camera_profiles.transfer_gunner then
     transfer=D.camera_profiles.transfer_gunner(session.unit)
    end
   end
   if transfer then
    local view=session.view
    local fov=S.Camera.vertical_fov(c);local near=S.Camera.near_range(c)
    if view and view.record==a.record and view.avatar.unit==a.avatar.unit
     and anchor_in_range(c,a.avatar)and finite(fov)and fov>=.6 and fov<=1.8
     and finite(near)and near>0 and near<=1 then
     a.displaced=false;a.peer_watch=nil
     view.near=near;view.frame=nil;view.rotation_frame=nil;view.fov_frame=nil
     view.last_written_eye=nil;view.smooth_eye=nil;view.guard_shift=nil
     pulse=view;request=false;resume_avatar=nil;resume_roster=nil
     R.transfer={anchor=a,unit=a.avatar.unit,view=view,at=D.time}
     tracked_avatar=a.avatar;tracked_camera=a.record;drop();return
    end
   end
   if state~='foot'then session.native_stable=nil end
   if state=='foot'then
    R.foot=true;R.foot_at=D.time;session.foot_verified=true
    local view=session.view
    local fov=S.Camera.vertical_fov(c);local near=S.Camera.near_range(c)
    -- A transient pass near the diver is not a completed native camera transition.
    -- Keep displaying the verified foot view until the authored offset settles.
    local hx,hy,hz=head_xyz(a.avatar.unit,a.avatar.node)
    local offset=hx and{x=cx-hx,y=cy-hy,z=cz-hz}or nil
    local stable=session.native_stable
    local close=offset and dist(offset,{x=0,y=0,z=0})<16
     and finite(fov)and fov>=.6 and fov<=1.8 and finite(near)and near>0 and near<=1
    if not close then session.native_stable=nil
    elseif not stable or D.time-stable.last>.25 or dist(offset,stable.offset)>.0625
     or math.abs(fov-stable.fov)>.015 then
     session.native_stable={since=D.time,last=D.time,offset=offset,fov=fov,samples=1}
    else if D.time>stable.last then stable.samples=(stable.samples or 1)+1 end;stable.last=D.time end
    stable=session.native_stable
    if stable and (session.frv_exit and (stable.samples or 0)>=2 or not session.frv_exit and D.time-stable.since>=1) and view and view.record==a.record and view.avatar.unit==a.avatar.unit
     and anchor_in_range(c,a.avatar)and finite(fov)and fov>=.6 and fov<=1.8
     and finite(near)and near>0 and near<=1 then
     a.displaced=false;a.peer_watch=nil
     view.near=near;view.frame=nil;view.rotation_frame=nil;view.fov_frame=nil
     view.last_written_eye=nil;view.smooth_eye=nil;view.guard_shift=nil
     pulse=view;request=false;resume_avatar=nil;resume_roster=nil
     tracked_avatar=a.avatar;tracked_camera=a.record;drop()
    end
    return
   end
  end
  if session.manual then return end
  if dist(root,cp)>=64 then session.native_stable=nil;session.watch=nil;session.confirm_at=nil;return end
  -- Compare bounded movement windows, rather than resetting on every small
  -- animation/camera lag. Store scalar copies only; never engine pose objects.
  local history=session.watch
  if not history then history={};session.watch=history end
  local last=history[#history]
  if last and D.time-last.time<.05 then return end
  if last and(D.time-last.time>.3 or dist(root,last.root)>16 or dist(cp,last.cam)>25)then
   history={};session.watch=history;session.confirm_at=nil
  end
  while #history>0 and D.time-history[1].time>1 do table.remove(history,1)end
  local follows=false
  for _,w in ipairs(history)do
   local dt=D.time-w.time
   if dt>=.35 and dt<=.9 then
    local dx,dy,dz=root.x-w.root.x,root.y-w.root.y,root.z-w.root.z
    local vx,vy,vz=cp.x-w.cam.x,cp.y-w.cam.y,cp.z-w.cam.z
    local move=dx*dx+dy*dy+dz*dz;local cmove=vx*vx+vy*vy+vz*vz
    local err=(vx-dx)^2+(vy-dy)^2+(vz-dz)^2
    local allowance=math.min(.8,.35+.2*math.sqrt(move))
    local relative_ok=true
    if session.departure then
     relative_ok=false
     if retained_seat and w.relative then
      local rx,ry,rz=root.x-retained_seat.x,root.y-retained_seat.y,root.z-retained_seat.z
      relative_ok=(rx-w.relative.x)^2+(ry-w.relative.y)^2+(rz-w.relative.z)^2>=.36
       and last and dist(root,last.root)>.0001 and dist(cp,last.cam)>.0001
     end
    end
    if relative_ok and move>=.36 and move<=64 and cmove>=.16 and cmove<=64
     and dx*vx+dy*vy+dz*vz>=.9*math.sqrt(move*cmove)
     and err<=allowance*allowance then follows=true;break end
   end
  end
  history[#history+1]={root=root,cam=cp,time=D.time,relative=retained_seat and{x=root.x-retained_seat.x,y=root.y-retained_seat.y,z=root.z-retained_seat.z}}
  if follows then
   if session.confirm_at and D.time-session.confirm_at>=.1 and not still_seated then
    a.displaced=false;a.peer_watch=nil
    local view=session.view
    drop();request=true
    -- Reuse this exact verified camera/diver pair, never select a nearby one.
    if view and view.record==a.record and view.avatar.unit==a.avatar.unit
     and anchor_in_range(c,a.avatar)then
     local fov=S.Camera.vertical_fov(c);local near=S.Camera.near_range(c)
     if finite(fov)and fov>=.6 and fov<=1.8 and finite(near)and near>0 and near<=1 then
      view.near=near;view.frame=nil;view.rotation_frame=nil;view.fov_frame=nil
      view.last_written_eye=nil;view.smooth_eye=nil;view.guard_shift=nil
      pulse=view;request=false;resume_avatar=nil;resume_roster=nil
      tracked_avatar=a.avatar;tracked_camera=a.record
     end
    end
   else session.confirm_at=session.confirm_at or D.time end
  else session.confirm_at=nil end
 end
 function R.confirm_seat(q)
  if q~=R.session or not R.seated then return false end
  local spec=valid(q.seat);if not spec then return false end
  local root=point(q.unit,'StingrayEntityRoot');local seat=point(q.seat,spec.node)
  return root and seat and dist(root,seat)<1 or false
 end
 function R.confirm_foot(q)
  return q==R.session and R.foot==true and R.foot_at==D.time
   and q.anchor==player_anchor and q.anchor.world==world and not q.anchor.retired
   and not retired(q.unit)and S.Unit.alive(q.unit)==true
 end
 -- Profile-only query: caller must already own this exact active diver.
 function R.profile_gunner(u)
  return player_anchor and player_anchor.world==world and not player_anchor.displaced
   and not player_anchor.retired and player_anchor.avatar.unit==u and not retired(u)
   and pulse and pulse.avatar.unit==u and exit_state(u)=='frv_gunner'
 end
 function R.retry()
  local a=player_anchor
  if not a or a.world~=world or a.retired or retired(a.avatar.unit)
   or S.Unit.alive(a.avatar.unit)~=true then return false end
  local session=R.session
  if session and session.anchor==a and session.unit==a.avatar.unit then
   session.exit_at=nil;session.native_stable=nil;session.watch=nil;session.confirm_at=nil
   R.next_scan=0;return true
  end
  local saved=D.recovery_saved
  local view=pulse or(saved and saved.world==world and saved.anchor==a and saved.view)
  if not view or view.record~=a.record or view.avatar.unit~=a.avatar.unit then return false end
  -- Retry the same previously verified pair. Fresh foot/seat proof and normal safety
  -- checks must pass before any display; unknown states cannot use motion fallback.
  R.session={anchor=a,unit=a.avatar.unit,view=view,exit_at=D.time,manual=true}
  R.transfer=nil;R.next_scan=0;R.blocked=true;R.foot=false;R.seated=false
  a.displaced=true
  return true
 end
 function R.safe_update()
  local ok=pcall(R.update)
  if not ok then if not R.warned then R.warned=true;log('Vehicle recovery unavailable after Lua error; safe fallback')end;drop();R.next_scan=D.time+.5 end
 end
 return R
end)()

-- Mesh work may use only a freshly state-verified on-foot exit, never a seat.
function D.exit_mesh_view()
 local R=D.rig_driver;local q=R and R.session
 if pulse or not wanted or not q or not q.view or not R.confirm_foot(q)
  or S.Application.main_world()~=world or window_flag('has_focus')~=true
  or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then return end
 return q.view
end

-- Display-only driver view; native controls and exit ownership use the authored camera.
D.driver_view=(function()
 local V={}
 function V.restore()
  local p=V.view;V.view=nil;V.kind=nil
  if not p then return end
  if V.world~=world or S.Application.main_world()~=world then return end
  restore_hidden(p);remove_frame(p)
  local c=camera(p.record)
  if c and p.last_near and math.abs(S.Camera.near_range(c)-p.last_near)<.00001 then S.Camera.set_near_range(c,p.near)end
 end
 function V.write()
  V.restore()
  local R=D.rig_driver;local q=R and R.session
  if not q or not q.view or not R.blocked or not(R.seated or R.foot)or not wanted
   or q.anchor~=player_anchor or player_anchor.world~=world or player_anchor.retired
   or retired(q.unit)or S.Unit.alive(q.unit)~=true or pulse
   or S.Application.main_world()~=world or window_flag('has_focus')~=true
   or window_flag('mouse_focus')~=true or window_flag('show_cursor')~=false then return end
  if not R.confirm_seat(q)and not R.confirm_foot(q)then return end
  local p=q.view;local c=camera(p.record);if not c then return end
  local hx,hy,hz=head_xyz(p.avatar.unit,p.avatar.node);if not hx then return end
  local wx,wy,wz=camera_world_position(c);local x,y,z=xyz(S.Camera.local_position(c))
  if not wx or not x or (hx-wx)^2+(hy-wy)^2+(hz-wz)^2>1600 then return end
  local wb=camera_world_basis(c);local lb=basis(S.Camera.local_rotation(c))
  local forward,right,up=D.forward,D.right,D.up
  local override,fov=D.fov_override,D.fov
  if D.vehicle_enabled and not R.foot then
   forward,right,up=D.vehicle_forward,D.vehicle_right,D.vehicle_up
   override,fov=D.vehicle_fov_override,D.vehicle_fov
  end
  local ex=hx+wb[4]*forward+wb[1]*right
  local ey=hy+wb[5]*forward+wb[2]*right
  local ez=hz+wb[6]*forward+wb[3]*right+up
  local dx,dy,dz=ex-wx,ey-wy,ez-wz
  local r=dx*wb[1]+dy*wb[2]+dz*wb[3]
  local f=dx*wb[4]+dy*wb[5]+dz*wb[6]
  local u=dx*wb[7]+dy*wb[8]+dz*wb[9]
  local tx=x+lb[1]*r+lb[4]*f+lb[7]*u
  local ty=y+lb[2]*r+lb[5]*f+lb[8]*u
  local tz=z+lb[3]*r+lb[6]*f+lb[9]*u
  V.view=p;V.world=world;V.kind=R.foot and 'foot'or 'driver'
  p.frame={x=x,y=y,z=z,tx=tx,ty=ty,tz=tz}
  S.Camera.set_local_position(c,p.record.unit,S.Vector3(tx,ty,tz))
  D.bf4_hud.active=true
  p.last_near=math.min(p.near,D.clip);S.Camera.set_near_range(c,p.last_near)
  local base=S.Camera.vertical_fov(c)
  if override and finite(base)and base>0 and base<3.14 then
   p.fov_frame={base=base,written=math.rad(fov)};S.Camera.set_vertical_fov(c,p.fov_frame.written)
  end
  S.World.update_unit(world,p.record.unit);authored_view=nil
  -- Refresh existing registered attachments when the verified exit view begins.
  if R.foot then
   if not q.mesh_exit_started then
    q.mesh_exit_started=true;p.head_recovery_until=D.time+3;p.mesh_startup=true
   end
   inspect_head_meshes(p);inspect_neck_meshes(p,false);inspect_undergarment(p,false)
   p.mesh_startup=nil
  end
  hide_for_render(p)
 end
 function V.safe(method)
  local ok=pcall(V[method])
  if not ok then pcall(V.restore)end
 end
 return V
end)()

local function context_guard()
 if S.Application.main_world()~=world then
  restore('world changed');wanted=false;request=false;resume_avatar=nil;retired_avatars={};return
 end
 if D.rig_driver and D.rig_driver.blocked then
  if D.aim_settings and(D.aim_block_trace or 0)<4 and D.time>=(D.aim_block_next or 0)then
   local ok,down=pcall(D.aim_settings.button,'aim')
   if ok and down then
    D.aim_block_trace=(D.aim_block_trace or 0)+1;D.aim_block_next=D.time+5
    log('AIM skipped by vehicle recovery '..D.aim_block_trace..' seated='..tostring(D.rig_driver.seated)..' foot='..tostring(D.rig_driver.foot)..' pulse='..tostring(pulse~=nil)..' smooth='..tostring(D.smoothcam and D.smoothcam.status))
   end
  end
  ui_blocked=true;ui_ready=false;request=false;scope_visual_allowed=false;return
 end
 if wanted and resume_avatar and S.Unit.alive(resume_avatar)~=true then
  retire_current_avatars(resume_avatar,resume_roster);resume_avatar=nil;resume_roster=nil;tracked_avatar=nil
  units=nil;cursor=nil;scan_done=false;rescan=D.time+.1
 end
 local focused=window_flag('has_focus')
 local captured=window_flag('mouse_focus')
 local cursor=window_flag('show_cursor')
 local known=type(focused)=='boolean'and type(captured)=='boolean'and type(cursor)=='boolean'
 local r=pulse and pulse.record or choose();local c=r and camera(r)
 local fov=c and native_fov(c)
 local aiming=aiming_state(known,focused,captured,cursor,c,fov,r)
 local terminal=mission_terminal_active(c)
 -- Re-evaluate after terminal exit: an unchanged value written by this mod is
 -- the held gameplay FOV, not proof that the terminal's old zoom still applies.
 if c then fov=native_fov(c)end
 local ship_view=ship_camera_owned(c)
 if terminal then scope_hint=false;scope_exit_wait=false;scope_seen_close=false;aiming=false;hip_since=nil end
 -- Keep the head view during a prepared entry in either aim mode until the
 -- actual sight is confirmed. Cursor/focus/ship guards remain independent;
 -- an expired or foreign-camera request never suppresses a close-up guard.
 local pending=scope_passive
 local pending_right=pending and(pending.right or pending.middle_entry)and(pending.prepared or(pulse and r==pulse.record))and pending.camera==c
  and finite(fov)and fov>0 and D.time<scope_recheck_until and not aiming and known and focused and captured and not cursor and not terminal and not ship_view
  and native_pose and native_pose.camera==c and D.time-native_pose.time>=0 and D.time-native_pose.time<=.1
 -- FRV speed FOV can exceed the old103-degree UI cutoff. Only an
 -- established, fresh local gameplay camera may use this bounded exception;
 -- initial acquisition and unknown/foreign/menu cameras stay fail-closed.
 D.wide_gameplay_camera=nil;D.wide_gameplay_at=nil;D.wide_gameplay_record=nil
 local wide_view=finite(fov)and fov>1.8
 if wide_view and fov<=2.2 and wanted and player_anchor and player_anchor.world==world and player_anchor.record==r
  and not player_anchor.displaced and not player_anchor.retired and not retired(player_anchor.avatar.unit)
  and native_pose and native_pose.camera==c and finite(native_pose.time)and D.time-native_pose.time>=0 and D.time-native_pose.time<=.1 then
  local range=D.time<(player_anchor.travel_until or 0)and math.max(8,player_anchor.travel_limit or 8)or 8
  if native_pose.distance<range then wide_view=false;D.wide_gameplay_camera=c;D.wide_gameplay_at=D.time;D.wide_gameplay_record=r end
 end
 -- Event-only speed/FOV diagnostics; no camera guard thresholds are changed.
 if wide_view and not D.speed_trace_active and(D.speed_trace_count or 0)<4 then
  D.speed_trace_count=(D.speed_trace_count or 0)+1
  log('CAMERA SPEED GUARD '..D.speed_trace_count..' fov='..tostring(fov)..' profile='..tostring(D.camera_profiles and D.camera_profiles.kind)..' displaced='..tostring(player_anchor and player_anchor.displaced)..' pose_distance='..tostring(native_pose and native_pose.distance)..' pose_age='..tostring(native_pose and(D.time-native_pose.time))..' scope_kind='..tostring(D.vehicle_scope_kind))
 end
 D.speed_trace_active=not not wide_view
 local closeup=(not terminal and finite(fov)and((fov<.6 and not pending_right)or wide_view))or aiming or false
 local was_blocked=ui_blocked
 scope_visual_allowed=wanted and known and focused and captured and not cursor and aiming and not terminal and not ship_view
 if scope_visual and not scope_visual_allowed then restore_hidden(scope_visual);scope_visual=nil end
 if scope_visual_allowed and not scope_visual and not pulse and mesh_resume and player_anchor and mesh_resume.avatar==player_anchor.avatar.unit and not retired(mesh_resume.avatar)then
  scope_visual={avatar=player_anchor.avatar,hidden=mesh_resume.hidden,inspected=mesh_resume.inspected}
 end
 -- Unknown UI signals fail closed rather than resuming into an unobserved menu.
 ui_blocked=not known or not focused or not captured or cursor or closeup or ship_view or(terminal and not D.terminal_first_person)
 if not known and not ui_warning then ui_warning=true;log('UI SIGNALS unavailable/non-boolean; activation and automatic resume wait for readable flags')end
 if ui_blocked or not wanted or not D.auto_range or not D.aim_alignment then D.held_range.clear()end
 if ui_blocked then
  scope_return=known and focused and captured and not cursor and(closeup or terminal)
  controls_since=nil;ui_ready=false;request=false
  if pulse then resume_avatar=pulse.avatar.unit;resume_roster=pulse.roster;restore('UI suspended'); end
 else
  if was_blocked or not controls_since then controls_since=D.time end
  ui_ready=D.confirmed_resume(r,c)or D.time-controls_since>=(scope_return and 0 or .35)
  if ui_ready and wanted and not pulse then

   request=true
  end
 end
end
register_head=function(u,checked_alive)
 if not checked_alive and S.Unit.alive(u)~=true then return end
 local joint='head'
 if S.Unit.has_node(u,joint)~=true then
  -- Only named garment parts enter the registry without a head joint.
  if S.Unit.has_node(u,'StingrayEntityRoot')~=true then return end
  local garment=false
  for _,stem in ipairs({'g_torso_undergarment','g_torso_undergarment_male','g_torso_undergarment_female'})do
   for _,suffix in ipairs({'','_LOD1','_LOD2'})do
    if S.Unit.has_mesh(u,stem..suffix)==true then garment=true;break end
   end
   if garment then break end
  end
  if not garment then return end
  joint='StingrayEntityRoot'
 end
 local target=pulse or(scope_visual_allowed and scope_visual)
 for _,a in ipairs(attachments)do if a.unit==u then if target and not checked_alive then prime_known_head(target,a)end;return end end
 local node=S.Unit.node(u,joint)
 if type(node)=='number'and node>=1 and node==math.floor(node)then
  local a={unit=u,node=node}
  if #attachments<512 then attachments[#attachments+1]=a
  elseif target and matching_head(u,node,target.avatar)then
   -- Normal census and priority discovery share local-head admission policy.
   -- Keep replacement work bounded even in a corpse-filled mission.
   for _=1,16 do
    target.head_evict_cursor=(target.head_evict_cursor or 0)%#attachments+1
    local old=attachments[target.head_evict_cursor]
    if not matching_head(old.unit,old.node,target.avatar)then attachments[target.head_evict_cursor]=a;break end
   end
  end
  if target then prime_known_head(target,a)end
 end
end
-- Small head-only discovery lane after local camera ownership is established.
-- It skips equipment names and mesh probes for unrelated units; the normal
-- census still discovers armour/gear at its existing budget.
function D.startup_head_step(p)
 if not wanted or not D.hide_head or not p or not p.hidden or not player_anchor
  or player_anchor.world~=world or player_anchor.retired or player_anchor.displaced
  or player_anchor.avatar.unit~=p.avatar.unit or S.Application.main_world()~=world then return end
 p.head_seek_until=p.head_seek_until or D.time+3
 if D.time>=p.head_seek_until then p.head_seek=nil;return end
 for _,h in ipairs(p.hidden)do
  if h.kind==nil and h.unit~=p.avatar.unit and owned_head_mesh(p,h)and valid_mesh(h)then p.head_seek=nil;return end
 end
 local hx,hy,hz=head_xyz(p.avatar.unit,p.avatar.node);if not hx then return end
 local scan=p.head_seek
 if not scan then
  if D.time<(p.head_seek_next or 0)then return end
  p.head_seek_next=D.time+.25
  local list=D.discovery_snapshot()
  if type(list)~='table'then return end
  scan={list=list,index=#list};p.head_seek=scan
 end
 local matched=0
 for _=1,128 do
  if scan.index<1 then p.head_seek=nil;return end
  local u=scan.list[scan.index];scan.index=scan.index-1
  if type(u)=='userdata'or type(u)=='table'then
   local x,y,z=head_xyz(u,nil)
   if x and(x-hx)^2+(y-hy)^2+(z-hz)^2<.0025 then
    register_head(u);matched=matched+1
    -- At most two local candidates can trigger named mesh probing per tick.
    if matched>=2 then return end
   end
  end
 end
end
local function start_priority_heads()
 if priority or D.time<priority_next or S.Application.main_world()~=world then return end
 priority_next=D.time+.25
 local ok,list=pcall(D.discovery_snapshot)
 if ok and type(list)=='table'and #list>0 then
  priority={list=list,index=#list,minimum=1,started=D.time}
 end
end
local function priority_step()
 if not priority then return end
 for _=1,64 do
  if priority.index<priority.minimum then priority=nil;return end
  local u=priority.list[priority.index];priority.index=priority.index-1
  if type(u)=='userdata'or type(u)=='table'then
   register_head(u)
   if S.Unit.alive(u)==true then
    local resource=S.Unit.debug_name(u)
    D.held_range.observe(u,resource);if D.pickup_icons then D.pickup_icons.safe('observe',u,resource)end
    if gear_visibility then gear_visibility.safe('observe',u,resource)end;if D.armour_visibility then D.armour_visibility.safe('observe',u,resource)end
    if type(resource)=='string'and(resource=='core/units/camera'or resource:lower():find('465f4895f3dc98d1',1,true))then
     local n=S.Unit.num_cameras(u)
     if type(n)=='number'then for slot=1,math.min(n,4)do
      local exists=false;for _,r in ipairs(candidates)do if r.unit==u and r.slot==slot then exists=true;break end end
      if not exists and #candidates<64 then
       local c=S.Unit.camera(u,slot);local near=S.Camera.near_range(c)
       if finite(near)and near>0 and near<=1 then candidates[#candidates+1]={unit=u,slot=slot,turns=0,score=0}end
      end
     end end
    end
   end
  end
 end
end
local function fast_resources()
 if D.time<fast_next or fast_failed then return end
 fast_next=D.time+.5
 candidates=prune(candidates);avatars=prune(avatars);attachments=prune(attachments)
 local fn=S.World.units_by_resource
 if type(fn)~='function'then fast_failed=true;log('FAST RESOURCE API absent; incremental census fallback');return end
 local function fetch(resource)
  local ok,list=pcall(fn,world,resource)
  if not ok or type(list)~='table'then fast_failed=true;log('FAST RESOURCE read unavailable; incremental census fallback');return{}end
  return list
 end
 local list=fetch('content/fac_helldivers/cha_avatar/avatar_helldiver');local count=0;local added=false
 for _,u in pairs(list)do
  count=count+1;if count>64 then break end
  if S.Unit.alive(u)==true then
   local resource=S.Unit.debug_name(u)
   if type(resource)=='string'and(resource=='content/fac_helldivers/cha_avatar/avatar_helldiver'or resource:lower():find('4d1c334d294dfa97',1,true))and S.Unit.has_node(u,'head')==true then
    local exists=false;for _,a in ipairs(avatars)do if a.unit==u then exists=true end end
    local node=S.Unit.node(u,'head')
    if not exists and not retired(u)and type(node)=='number'and node>=1 and #avatars<16 then
     avatars[#avatars+1]={unit=u,node=node};added=true; 
    end
    register_head(u)
   end
  end
 end
 local cams=fetch('core/units/camera');local nc=0
 for _,u in pairs(cams)do
  nc=nc+1;if nc>128 then break end
  if S.Unit.alive(u)==true then
   local resource=S.Unit.debug_name(u);local n=S.Unit.num_cameras(u)
   if type(resource)=='string'and(resource=='core/units/camera'or resource:lower():find('465f4895f3dc98d1',1,true))and type(n)=='number'then
    for slot=1,math.min(n,4)do
     local exists=false;for _,r in ipairs(candidates)do if r.unit==u and r.slot==slot then exists=true end end
     if not exists and #candidates<64 then candidates[#candidates+1]={unit=u,slot=slot,turns=0,score=0}; end
    end
   end
  end
 end
 if added or wanted then start_priority_heads()end
 -- A sole verified near-avatar replacement camera can inherit qualification.
 if wanted and #retired_avatars>0 and #candidates==1 and candidates[1].turns<5 then
  local c=camera(candidates[1])
  if c and choose_avatar(c,candidates[1])then candidates[1].turns=5;candidates[1].score=.001; end
 end

end
-- Activation joins the existing bounded discovery pass. Never walk the full
-- world again in the camera-acquisition frame; priority_step already feeds
-- head, armour and gear registries and validates candidates incrementally.
function D.discover_spawn_meshes()
 start_priority_heads()
 if pulse then pulse.head_recovery_until=D.time+3 end
end
local binding_names,binding_allowed={},{}
D.keys={ids={},labels={}}
do
 local K=D.keys;local aliases={}
 local function add(name,label,...)
  binding_names[#binding_names+1]=name;binding_allowed[name]=true
  K.labels[name]=label or name:upper();aliases[name]={name,...}
 end
 for i=1,12 do add('f'..i)end
 for i=97,122 do add(string.char(i))end
 for i=0,9 do add(tostring(i))end
 for i=0,9 do add('numpad '..i,'NUM '..i,'numpad_'..i,'numpad'..i,'num '..i,'num_'..i,'num'..i,'keypad '..i,'kp_'..i)end
 add('numpad enter','NUM ENTER','num enter','num_enter','numpad_enter','keypad enter','kp_enter')
 add('numpad decimal','NUM DECIMAL','numpad .','num .','decimal','num decimal','num_decimal','numpad_decimal','keypad decimal','kp_decimal')
 add('numpad subtract','NUM MINUS','numpad -','num -','subtract','num subtract','num_subtract','numpad_subtract','keypad subtract','kp_subtract')
 add('numpad multiply','NUM MULTIPLY','numpad *','num *','multiply','num multiply','num_multiply','numpad_multiply','keypad multiply','kp_multiply')
 add('numpad divide','NUM DIVIDE','numpad /','num /','divide','num divide','num_divide','numpad_divide','keypad divide','kp_divide')
 add('home');add('end');add('insert','INSERT','ins');add('delete','DELETE','del')
 add('page up','PAGE UP','page_up','pageup','prior');add('page down','PAGE DOWN','page_down','pagedown','next')
 add('space');add('tab');add('backspace','BACKSPACE','back space')
 for _,k in ipairs({'left alt','right alt','left ctrl','right ctrl','left shift','right shift'})do add(k)end
 add('-','MINUS','minus');add('=','EQUALS','equals','equal','plus');add('+','NUM PLUS','numpad +','num +','add')
 add('/','SLASH','slash');add('\\','BACKSLASH','backslash');add(';','SEMICOLON','semicolon')
 add("'",'QUOTE','apostrophe','quote');add(',','COMMA','comma');add('.','PERIOD','period')
 add('[','L BRACKET','left bracket');add(']','R BRACKET','right bracket');add('`','BACKTICK','grave','backtick')
 function K.refresh()
  K.ids={};local by={}
  if type(S.Keyboard.num_buttons)=='function'and type(S.Keyboard.button_name)=='function'then
   local ok,n=pcall(S.Keyboard.num_buttons)
   if ok and finite(n)and n>=0 and n<=512 then
    for id=0,n-1 do local good,name=pcall(S.Keyboard.button_name,id)
     if good and type(name)=='string'then by[name:lower()]=id end
    end
   end
  end
  for _,name in ipairs(binding_names)do
   for _,alias in ipairs(aliases[name])do if by[alias]~=nil then K.ids[name]=by[alias];break end end
   if K.ids[name]==nil then
    for _,alias in ipairs(aliases[name])do
     for _,candidate in ipairs({alias,alias:upper()})do
      local ok,id=pcall(S.Keyboard.button_id,candidate)
      if ok and finite(id)and id>=0 then
       local valid=true
       if type(S.Keyboard.button_name)=='function'then
        local good,actual=pcall(S.Keyboard.button_name,id)
        if good and type(actual)=='string'then
         valid=false;for _,a in ipairs(aliases[name])do if actual:lower()==a then valid=true;break end end
        end
       end
       if valid then K.ids[name]=id;break end
      end
     end
     if K.ids[name]~=nil then break end
    end
   end
  end
 end
 K.refresh()
end
local function binding_id(name)return binding_allowed[name]and D.keys.ids[name]or nil end
local function binding_down(id)
 local ok,b=pcall(S.Keyboard.button,id)
 return ok and(b==true or(type(b)=='number'and b>.5))or false
end
D.menu_key=D.chef_api and'f10'or'f9';D.toggle_key='f3';D.recovery_key='off';D.smooth_camera=false
local bound_name=nil
local panel={binding=nil,open=false,row=1,gui=nil,world=nil,signature=nil,failed=false,repeat_at=0}
local settings_rows={
 {label='FORWARD / BACK',key='forward',min=-.5,max=.75,step=.01,default=.12},
 {label='LEFT / RIGHT',key='right',min=-.5,max=.5,step=.01,default=0},
 {label='HEIGHT',key='up',min=-.4,max=.4,step=.01,default=.03},
 {label='NEAR CLIPPING',key='clip',min=.005,max=.08,step=.005,default=.03},
 {label='HIDE HEAD / HELMET',key='hide_head',default=true},
 {label='BODY CLEARANCE',key='body_clearance',min=0,max=.65,step=.01,default=.40},
 {label='HIDE NECK',key='hide_neck',default=true},
 {label='OVERRIDE FOV',key='fov_override',default=false},
 {label='CAMERA FOV',key='fov',min=50,max=110,step=1,default=75},
 {label='HIDE UNDERGARMENT',key='hide_undergarment',default=true},
 {}, -- retired alignment toggle; alignment is always enabled
 {}, -- retired manual-distance slot; preserve other setting indices
 {label='RESET ALL SETTINGS',reset=true},
 {label='CAMERA TOGGLE KEY',key='toggle_key',binding=true,default='f3'},
 {label='TERMINAL VIEW',key='terminal_first_person',default=false,on='FIRST PERSON',off='THIRD PERSON'},
 {label='DYNAMIC AIM MODE',key='dynamic_aim',default=false},
 {}, -- retired automatic-settings slot; preserve the remaining setting indices
 {label='REMEMBER AIM MODE',key='remember_aim',default=false},
 {label='AIM BUTTON MODE',key='aim_toggle',default=false,on='PRESS',off='HOLD'},
 {label='AIM KEY',key='aim_key',binding=true,input_binding=true,default='mouse:right'},
 {label='SCOPE KEY',key='scope_key',binding=true,input_binding=true,default='mouse:middle'},
 {label='AIM / KEY SETTINGS',page='input'},
 {label='BACK TO CAMERA',page='camera'},
 {label='MENU BUTTON',key='menu_key',binding=true,default=D.chef_api and'f10'or'f9'},
 {label='SMOOTH CAMERA',key='smooth_camera',default=false},
 {label='AUTO RANGE',key='auto_range',default=false},
 {}, -- obsolete mech-side experiment; keep setting indices stable
 {label='CAMERA RECOVERY KEY',key='recovery_key',binding=true,optional_binding=true,default='off'},
 {label='MESH HIDING',page='meshes'}, -- reuse retired menu slot
 {label='HIDE BODY ARMOUR / KIT',key='hide_body_armour',default=false},
 {} --[[ Retired: kit follows body armour. ]],
 {label='HIDE SHOULDER ARMOUR',key='hide_shoulders',default=false},
 {label='HIDE ARM ARMOUR',key='hide_arm_armour',default=false},
 {} -- withdrawn after native crash report; keep subsequent indices stable
,
 {label='HIDE HIP ARMOUR',key='hide_hips',default=false},
 {label='HIDE HIP UNDERGARMENT',key='hide_hips_under',default=false},
 {label='HIDE LEG ARMOUR',key='hide_legs',default=false},
 {label='HIDE LEG UNDERGARMENT',key='hide_legs_under',default=false},
 {label='HIDE CAPE',key='hide_cape',default=false},
 {label='HIDE STOWED SUPPORT',key='hide_stowed_support',default=true},
 {label='HIDE BACKPACKS',key='hide_backpacks',default=true},
 {label='HIDE STOWED PRIMARY',key='hide_stowed_primary',default=false},
 {label='HIDE STOWED SECONDARY',key='hide_stowed_secondary',default=false},
 {label='HIDE HELD SUPPORT',key='hide_held_support',default=false},
 {label='HIDE HELD PRIMARY',key='hide_held_primary',default=false},
 {label='HIDE HELD SECONDARY',key='hide_held_secondary',default=false},
 {label='ARMOUR',page='armour'},
 {label='WEAPONS',page='gear'},
 {label='BACK TO MESH HIDING',page='meshes'},
 {label='UNDERGARMENTS',page='under'}
}
local camera_rows={{label='ON-FOOT CAMERA',page='foot'},{label='VEHICLE CAMERA',page='vehicle'},{label='EMPLACEMENT CAMERA',page='emplacement'},settings_rows[22],settings_rows[29],{label='FEATURES',page='features'},settings_rows[13]}
local foot_rows={settings_rows[1],settings_rows[2],settings_rows[3],settings_rows[8],settings_rows[9],settings_rows[23]}
local preset_rows={}
for _,kind in ipairs({'vehicle','emplacement'})do
 local rows={};preset_rows[kind]=rows
 local function add(row)rows[#rows+1]=row;settings_rows[#settings_rows+1]=row;if row.key then D[row.key]=row.default end end
 add({label='USE SEPARATE SETTINGS',key=kind..'_enabled',default=false})
 for _,source in ipairs({settings_rows[1],settings_rows[2],settings_rows[3],settings_rows[8],settings_rows[9]})do
  local row={};for k,v in pairs(source)do row[k]=v end
  row.key=kind..'_'..source.key;row.default=D[source.key]or source.default
  add(row)
 end
 rows[#rows+1]=settings_rows[23]
end
local input_rows={settings_rows[14],settings_rows[16],settings_rows[18],settings_rows[19],settings_rows[20],settings_rows[21],settings_rows[24],settings_rows[28],{label='BINDING CHECK',page='check'},settings_rows[23]}
local icon_row={label='INTERACTION ICONS',key='interaction_icons',default=false}
settings_rows[#settings_rows+1]=icon_row;D.interaction_icons=false
local feature_rows={settings_rows[25],settings_rows[26],icon_row,settings_rows[23]}
-- Features share existing settings and persistence on both loaders.
local mesh_rows={settings_rows[47],settings_rows[50],settings_rows[48],settings_rows[23]}
local armour_rows={settings_rows[5],settings_rows[30],settings_rows[32],settings_rows[33],settings_rows[35],settings_rows[37],settings_rows[39],settings_rows[49]}
local under_rows={settings_rows[7],settings_rows[10],settings_rows[36],settings_rows[38],settings_rows[49]}
local melee_row={label='HIDE STOWED MELEE',key='hide_stowed_melee',default=false}
settings_rows[#settings_rows+1]=melee_row
local gear_rows={settings_rows[40],settings_rows[41],settings_rows[42],settings_rows[43],melee_row,settings_rows[44],settings_rows[45],settings_rows[46],settings_rows[49]}
for _,r in ipairs(settings_rows)do if r.key and r.key:sub(1,5)=='hide_'and D[r.key]==nil then D[r.key]=r.default end end
local check_rows={{label='BACK TO AIM / KEYS',page='input'}}
local panel_rows=camera_rows
-- Ignore obsolete saved hands-hiding settings; no hand mesh discovery or writes.
D.hide_arms_hands=false
D.auto_range=false;D.auto_aim_settings=false;D.remember_aim=false;D.aim_toggle=false;D.aim_key='mouse:right';D.scope_key='mouse:middle'
D.dynamic_aim=false;D.terminal_first_person=false;D.clip=.03;D.hide_head=true;D.body_clearance=.40;D.hide_neck=true;D.hide_undergarment=true;D.fov_override=false;D.fov=75;D.aim_alignment=true;D.alignment_distance=30
local glyphs={
 A='01110/10001/10001/11111/10001/10001/10001',B='11110/10001/10001/11110/10001/10001/11110',
 C='01111/10000/10000/10000/10000/10000/01111',D='11110/10001/10001/10001/10001/10001/11110',
 E='11111/10000/10000/11110/10000/10000/11111',F='11111/10000/10000/11110/10000/10000/10000',
 G='01111/10000/10000/10111/10001/10001/01110',H='10001/10001/10001/11111/10001/10001/10001',
 I='11111/00100/00100/00100/00100/00100/11111',J='00111/00010/00010/00010/10010/10010/01100',
 K='10001/10010/10100/11000/10100/10010/10001',L='10000/10000/10000/10000/10000/10000/11111',
 M='10001/11011/10101/10101/10001/10001/10001',N='10001/11001/10101/10011/10001/10001/10001',
 O='01110/10001/10001/10001/10001/10001/01110',P='11110/10001/10001/11110/10000/10000/10000',
 Q='01110/10001/10001/10001/10101/10010/01101',R='11110/10001/10001/11110/10100/10010/10001',
 S='01111/10000/10000/01110/00001/00001/11110',T='11111/00100/00100/00100/00100/00100/00100',
 U='10001/10001/10001/10001/10001/10001/01110',V='10001/10001/10001/10001/10001/01010/00100',
 W='10001/10001/10001/10101/10101/11011/10001',X='10001/10001/01010/00100/01010/10001/10001',
 Y='10001/10001/01010/00100/00100/00100/00100',Z='11111/00001/00010/00100/01000/10000/11111',
 ['0']='01110/10001/10011/10101/11001/10001/01110',['1']='00100/01100/00100/00100/00100/00100/01110',
 ['2']='01110/10001/00001/00010/00100/01000/11111',['3']='11110/00001/00001/01110/00001/00001/11110',
 ['4']='00010/00110/01010/10010/11111/00010/00010',['5']='11111/10000/10000/11110/00001/00001/11110',
 ['6']='01110/10000/10000/11110/10001/10001/01110',['7']='11111/00001/00010/00100/01000/01000/01000',
 ['8']='01110/10001/10001/01110/10001/10001/01110',['9']='01110/10001/10001/01111/00001/00001/01110',
 ['-']='00000/00000/00000/11111/00000/00000/00000',['+']='00000/00100/00100/11111/00100/00100/00000',
 ['/']='00001/00001/00010/00100/01000/10000/10000',['.']='00000/00000/00000/00000/00000/00110/00110',
 ['>']='10000/01000/00100/00010/00100/01000/10000'
}
local function panel_release(close)
 if close then panel.open=false;panel.binding=nil;panel.failed=false;panel.repeat_at=0;D.panel_open=false end
 if panel.gui and panel.world then
  local alive=panel.world==S.Application.main_world()
  if not alive and type(S.Application.worlds)=='function'then
   local ok,list=pcall(S.Application.worlds)
   if ok and type(list)=='table'then for _,w in pairs(list)do if w==panel.world then alive=true;break end end end
  end
  -- A former main world may survive a loading screen. Remove our GUI only
  -- while that owner is still listed; never call into a destroyed world.
  if alive then pcall(S.World.destroy_gui,panel.world,panel.gui)end
 end
 panel.gui=nil;panel.world=nil;panel.signature=nil
end
D.menu_shortcut=(function()
 local M={active=false,open=false}
-- Optional main MODS-tab setting; input stays on each mod's existing path.
local function webbox_menu_binding(id, category, default_index, read_key)
 local names={'F1','F2','F3','F4','F5','F6','F7','F8','F9','F10','F11','F12','Home','End','Insert','Disabled'}
 local codes={112,113,114,115,116,117,118,119,120,121,122,123,36,35,45}
 local seen,registered,retry,blocked,focused,selected=nil,false,0,true,false,nil
 return function(has_focus)
  local menu=rawget(_G,'ModOptionsMenu')
  if type(menu)~='table' or menu.api~=1 then
   seen=nil;registered=false;focused=false;blocked=true;selected=nil
   return nil
  end
  if menu~=seen then
   seen=menu;registered=false;retry=0;blocked=true;selected=nil
   if type(menu.register_option)=='function' and type(menu.get)=='function' then
    local ok,value=pcall(menu.register_option,id..'.menu_key',{
     type='choice',label='Menu Key',mod=category,mod_id=id,choices=names,default=default_index,
     description='Opens and closes the original mod menu. Choose a key, then Apply. All other settings remain in the original menu.'})
    registered=ok and value==true
   end
  end
  if not registered then return nil end
  if retry>0 then retry=retry-1;return false,selected and names[selected] end
  local ok,index=pcall(menu.get,id..'.menu_key')
  if not ok then retry=300;blocked=true;return false,selected and names[selected] end
  if type(index)~='number' or index~=math.floor(index) or not names[index] then index=default_index end
  if index~=selected then selected=index;blocked=true end
  local label=names[index]
  if not has_focus then focused=false;blocked=true;return false,label end
  if not focused then focused=true;blocked=true end
  if index==16 then return false,label end
  local success,down=pcall(read_key,label:lower(),codes[index])
  if not success then retry=300;blocked=true;return false,label end
  down=down==true
  if blocked then if not down then blocked=false end;return false,label end
  return down,label
 end
end
 local shared_menu_down=webbox_menu_binding('webbox.first_person_camera','First Person Camera',10,function(name) local id=binding_id(name);return id~=nil and binding_down(id)end)
 local c=D.chef_api;local binding
 function M.is_open()
  if type(c)~='table'then return false end
  if type(c.menu_open)=='function'then local ok,v=pcall(c.menu_open);if ok then return v==true end end
  return M.open
 end
 function M.chef_key()
  if binding then local ok,v=pcall(binding.key);if ok and type(v)=='string'then return v:lower()end end
  return c and'f10'or nil
 end
 function M.reserved(name)
  local function same(a,b)local x,y=binding_id(a),binding_id(b);return a==b or(x~=nil and x==y)end
  return same(name,D.menu_key)or same(name,M.chef_key())or
   (D.controller.valid_binding(D.menu_key,false)and same(name,c and'f10'or'f9'))
 end
 function M.pressed()
  local shared,label=shared_menu_down(window_flag('has_focus')==true)
  M.shared_label=label
  if shared~=nil then
   M.shared_active=true
   local edge=shared and not M.shared_down;M.shared_down=shared
   return edge and not M.is_open()
  end
  M.shared_down=false;M.shared_active=false
  if M.is_open()then return false end
  local external=false
  if binding then local ok,v=pcall(binding.pressed);external=ok and v==true
  elseif c then external=pressed('f10')end
  local name=D.menu_key;local pad=D.controller.valid_binding(name,false)
  local id=binding_id(name);local down=pad and D.controller.shortcut(name)or(id~=nil and binding_down(id))
  local fallback_id=pad and binding_id(c and'f10'or'f9')or nil
  local fallback_down=fallback_id~=nil and binding_down(fallback_id)
  local fallback=fallback_down and not M.fallback_down;M.fallback_down=fallback_down
  if M.name~=name then M.name=name;M.down=down;return external or fallback end
  local edge=down and not M.down;M.down=down;return edge or external or fallback
 end
 function M.label()return M.shared_active and (M.shared_label or 'MODS KEY')or D.menu_key:upper()end
 if type(c)=='table'and type(c.bind)=='function'then
  local ok,result=pcall(function()
   if type(c.title)=='function'then c.title('First Person Camera by Webbox')end
   return c.bind('original_menu_key','f10','OPEN / CLOSE FIRST PERSON CAMERA MENU')
  end)
  if ok and type(result)=='table'and type(result.pressed)=='function'and type(result.key)=='function'then binding=result;M.active=true
  else log('CHEF menu shortcut unavailable; F10 opens original menu')end
  if type(c.on)=='function'then pcall(c.on,'menu',function(open)M.open=open==true end)end
 end
 return M
end)()

function D.recovery_key_allowed(name)
 if name=='off'then return false end
 if type(name)~='string'or not(binding_allowed[name]or D.controller.valid_binding(name,false))then return false end
 return name~=D.toggle_key and name~=D.aim_key and name~=D.scope_key and name~=D.menu_key
  and name~=D.menu_shortcut.label():lower()and(not D.menu_shortcut.reserved or not D.menu_shortcut.reserved(name))
end
function D.binding_allowed_for(target,name)
 local function same(a,b)
  if a==b then return true end
  local x,y=binding_id(a),binding_id(b);return x~=nil and x==y
 end
 if target=='menu_key' then
  if not(binding_id(name)or D.controller.valid_binding(name,false))then return false end
  for _,key in ipairs({'toggle_key','aim_key','scope_key','recovery_key'})do if same(name,D[key])then return false end end
 else
  if same(name,D.menu_shortcut.label():lower())or(D.menu_shortcut.reserved and D.menu_shortcut.reserved(name))then return false end
  if target=='toggle_key'and same(name,D.recovery_key)then return false end
  if target=='recovery_key'and not D.recovery_key_allowed(name)then return false end
 end
 return true
end
local function panel_tick()
 if D.menu_shortcut.is_open()then if panel.open then panel_release(true)end;return true end
 local suppress=panel.binding~=nil
 local pad_toggle=false -- unified shortcut handles both input devices
 local menu_pressed=D.menu_shortcut.pressed()
 local toggle=not panel.binding and(menu_pressed or pad_toggle)
 if pad_toggle then suppress=true end
 if toggle and window_flag('has_focus')==true then panel.open=not panel.open;if panel.open then panel_rows=camera_rows;panel.page='camera';panel.row=1 end;D.panel_open=panel.open;panel.failed=false;panel.signature=nil;if not panel.open then panel.binding=nil;panel_release()end end
 if toggle then return true end
 if not panel.open then return suppress end
 if window_flag('has_focus')~=true then
  if panel.binding then panel.binding=nil;panel.signature=nil end
  return suppress
 end
 if not panel.binding and D.controller.nav('back')then
  if panel.page=='check'then panel.page='input';panel_rows=input_rows;panel.row=9;panel.signature=nil
  elseif panel.page=='armour'or panel.page=='under'or panel.page=='gear'then local previous=panel.page;panel.page='meshes';panel_rows=mesh_rows;panel.row=previous=='armour'and 1 or(previous=='under'and 2 or 3);panel.signature=nil
  elseif panel.page=='foot'or panel.page=='vehicle'or panel.page=='emplacement'or panel.page=='features'then local previous=panel.page;panel.page='camera';panel_rows=camera_rows;panel.row=previous=='foot'and 1 or(previous=='vehicle'and 2 or(previous=='emplacement'and 3 or 6));panel.signature=nil
  elseif panel.page=='input'or panel.page=='meshes'then local previous=panel.page;panel.page='camera';panel_rows=camera_rows;panel.row=previous=='meshes'and 5 or 4;panel.signature=nil
  else panel_release(true)end
  return true
 end
 if panel.binding then
  if pressed('esc')then panel.binding=nil;panel.signature=nil;return true end
  local chosen=nil;local count=0
  for _,k in ipairs(panel.binding)do
   local down
   if k.controller then down=D.controller.down(k.name)elseif k.device then local ok,v=pcall(k.device.button,k.id);down=ok and(v==true or(type(v)=='number'and v>.5))or false else down=binding_down(k.id)end
   if down and not k.down then chosen=k.name;count=count+1 end
   k.down=down
  end
  if count==1 and not D.binding_allowed_for(panel.binding.target,chosen)then panel.binding_conflict=true;panel.signature=nil end
  if count==1 and D.binding_allowed_for(panel.binding.target,chosen)then
   if panel.binding.target=='menu_key'then D.menu_shortcut.name=nil end
   D[panel.binding.target or'toggle_key']=chosen;if panel.binding.target=='aim_key'or panel.binding.target=='scope_key'then D.auto_aim_settings=false end;panel.binding=nil;panel.signature=nil
  end
  return true
 end
 local up,down,left,right,enter=pressed('up'),pressed('down'),pressed('left'),pressed('right'),pressed('enter')
 up=up or D.controller.nav('up');down=down or D.controller.nav('down');left=left or D.controller.nav('left');right=right or D.controller.nav('right');enter=enter or D.controller.nav('enter')
 if up then panel.row=(panel.row-2)%#panel_rows+1 end
 if down then panel.row=panel.row%#panel_rows+1 end
 local row=panel_rows[panel.row]
 if row.min then
  local lk,rk=extra_keys.left,extra_keys.right
  if left or right then panel.repeat_at=D.time+.3
  elseif D.time>=panel.repeat_at and(lk and lk.down or rk and rk.down)then
   left=lk and lk.down or false;right=rk and rk.down or false;panel.repeat_at=D.time+.06
  end
 end
 if left or right or enter then
  if row.page then
   if enter then local previous=panel.page;panel.page=row.page;panel_rows=preset_rows[row.page]or(row.page=='foot'and foot_rows)or row.page=='features'and feature_rows or row.page=='check'and check_rows or row.page=='input'and input_rows or(row.page=='meshes'and mesh_rows or(row.page=='armour'and armour_rows or(row.page=='under'and under_rows or(row.page=='gear'and gear_rows or camera_rows))));panel.row=row.page=='meshes'and(previous=='under'and 2 or(previous=='gear'and 3 or 1))or(previous=='check'and row.page=='input'and 9 or(row.page=='camera'and(previous=='foot'and 1 or(previous=='vehicle'and 2 or(previous=='emplacement'and 3 or(previous=='features'and 6 or 1))))or 1)) end
  elseif row.reset then
   if enter then for _,r in ipairs(settings_rows)do if r.key then D[r.key]=r.default end end; end
  elseif row.binding then
   if row.pad_binding and left then D[row.key]='pad:off' end
   if row.optional_binding and left then D[row.key]='off' end
   if enter then
    panel.binding={target=row.key};panel.binding_conflict=false
    D.keys.refresh();local keyboard_seen={}
    local names={};if not row.pad_binding then for _,name in ipairs(binding_names)do names[#names+1]=name end end
    if not row.keyboard_only then for _,name in ipairs(D.controller.choices or{})do panel.binding[#panel.binding+1]={name=name,controller=true,down=D.controller.down(name)}end end
    -- Keyboard choices already include modifiers.
    for _,name in ipairs(names)do
     local id
     id=binding_id(name)
     if id and not keyboard_seen[id]then keyboard_seen[id]=true;panel.binding[#panel.binding+1]={name=name,id=id,down=binding_down(id)}end
    end
    if row.input_binding then
     for _,part in ipairs({'left','right','middle','extra_1','extra_2'})do
      local ok,id=pcall(S.Mouse.button_id,part)
      if ok and finite(id)and id>=0 then
       local good,v=pcall(S.Mouse.button,id);panel.binding[#panel.binding+1]={name='mouse:'..part,id=id,device=S.Mouse,down=good and(v==true or(type(v)=='number'and v>.5))or false}
      end
     end
    end
    suppress=true
   end
  elseif row.min then
   if left or right then D[row.key]=math.max(row.min,math.min(row.max,D[row.key]+(right and row.step or -row.step)));if row.key=='fov'then D.fov_override=true elseif row.key=='vehicle_fov'then D.vehicle_fov_override=true elseif row.key=='emplacement_fov'then D.emplacement_fov_override=true end end
  else
   local value=D[row.key]
   if D.aim_settings.profile then if row.key=='dynamic_aim'then value=D.aim_settings.dynamic elseif row.key=='remember_aim'then value=D.aim_settings.remember end end
   if row.key=='aim_toggle'and D.aim_settings.bindings.aim~=nil then value=D.aim_settings.toggle end
   D[row.key]=not value;if value==true and(row.key=='hide_arm_armour'or row.key=='hide_shoulders')then D.hide_arm_armour=false;D.hide_shoulders=false end;if row.key=='auto_range'then D.held_range.clear();if D.auto_range then scan_done=false;units=nil;cursor=nil;rescan=D.time end end;if row.key=='dynamic_aim'or row.key=='remember_aim'or row.key=='aim_toggle'then D.auto_aim_settings=false end
  end
  panel.signature=nil
 end
 D.panel_row=panel.row
 return suppress
end
local settings_path=dir and dir..'\\Webbox-FirstPerson-Camera.ini'or nil
local settings={seen=nil,saved=nil,due=nil,next_check=0,retry=0,warned=false}
local function settings_signature()
 local cached=settings.values
 local changed=cached==nil
 if not cached then cached={};settings.values=cached end
 for _,row in ipairs(settings_rows)do if row.key and cached[row.key]~=D[row.key]then
  cached[row.key]=D[row.key];changed=true
 end end
 if not changed then return settings.serialized end
 local values={}
 for _,row in ipairs(settings_rows)do if row.key then values[#values+1]=row.key..'='..tostring(D[row.key])end end
 settings.serialized=table.concat(values,'\n');return settings.serialized
end
local function load_settings()
 if not settings_path then log('SETTINGS local storage unavailable');return end
 local ok,text=pcall(function()
  local f=io.open(settings_path,'r');if not f then return nil end
  local good,value=pcall(f.read,f,8193);pcall(f.close,f)
  if good and type(value)=='string'and #value<=8192 then return value end
 end)
 if not ok or not text then return end
 local allowed={};for _,row in ipairs(settings_rows)do if row.key then allowed[row.key]=row end end
 do
  local old_pad,menu
  for line in (text..'\n'):gmatch('(.-)\n')do
   old_pad=line:match('^%s*pad_menu_key%s*=%s*(.-)%s*$')or old_pad
   menu=line:match('^%s*menu_key%s*=%s*(.-)%s*$')or menu
  end
  if old_pad and D.controller.valid_binding(old_pad:lower(),false)and(not menu or menu:lower()=='f9')then
   text=text:gsub('menu_key%s*=[^\n]*','menu_key='..old_pad)
   if not menu then text=text..'\nmenu_key='..old_pad end
  end
  for line in (text..'\n'):gmatch('(.-)\n')do
   local value=line:match('^%s*menu_key%s*=%s*(.-)%s*$')
   if value and(binding_id(value:lower())or D.controller.valid_binding(value:lower(),false))then D.menu_key=value:lower()end
  end
 end
 local applied=0
 for line in (text..'\n'):gmatch('(.-)\n')do
  local key,value=line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
  local row=key and allowed[key]
  if row then
   if key:match('^vehicle_')then D.vehicle_loaded=true elseif key:match('^emplacement_')then D.emplacement_loaded=true end
   if row.optional_binding then
    local name=type(value)=='string'and value:lower()or nil
    if name=='off'or D.recovery_key_allowed(name)then D[key]=name;applied=applied+1 end
   elseif row.pad_binding then
    local name=type(value)=='string'and value:lower()or nil
    if D.controller.valid_binding(name,true)then D[key]=name;applied=applied+1 end
   elseif row.input_binding then
    local name=type(value)=='string'and value:lower()or nil
    if D.aim_settings.valid_binding(name)then D[key]=name;applied=applied+1 end
   elseif row.binding then
    local name=type(value)=='string'and value:lower()or nil
    if name and(not row.keyboard_only or binding_id(name))and(D.controller.valid_binding(name,false)or binding_id(name))and D.binding_allowed_for(key,name)then D[key]=name;applied=applied+1 end
   elseif row.min then
    local n=tonumber(value)
    if finite(n)then
     n=math.max(row.min,math.min(row.max,n));n=row.min+math.floor((n-row.min)/row.step+.5)*row.step
     D[key]=math.max(row.min,math.min(row.max,n));applied=applied+1
    end
   elseif value=='true'or value=='false'then D[key]=value=='true';applied=applied+1 end
  end
 end
 --220 saved only the combined arm setting. Preserve it for both groups.
 if not text:match('hide_shoulders%s*=')then D.hide_shoulders=D.hide_arm_armour==true end
 if not D.binding_allowed_for('menu_key',D.menu_key)then
  for _,name in ipairs(binding_names)do
   if D.binding_allowed_for('menu_key',name)then D.menu_key=name;break end
  end
 end
end
load_settings()
for _,kind in ipairs({'vehicle','emplacement'})do
 if not D[kind..'_loaded']then
  for _,name in ipairs({'forward','right','up','fov','fov_override'})do D[kind..'_'..name]=D[name]end
 end
end
if D.toggle_key=='f6' then D.toggle_key='f3' end
settings.seen=settings_signature();settings.saved=settings.seen
local function settings_tick(force)
 if not settings_path then return end
 if not force and D.time<settings.next_check then return end
 settings.next_check=D.time+.1
 local signature=settings_signature()
 if signature~=settings.seen then settings.seen=signature;settings.due=D.time+.25 end
 if signature==settings.saved then settings.due=nil;return end
 if not force and(not settings.due or D.time<settings.due or D.time<settings.retry)then return end
 local ok,err=pcall(function()
  local f,why=io.open(settings_path,'w');if not f then error(why or 'cannot open settings')end
  local good,result=pcall(function()
   if not f:write('# Webbox first-person camera settings\n'..signature..'\n')then error('settings write rejected')end
  end)
  local closed,close_value=pcall(f.close,f)
  if not good then error(result)end
  if not closed or close_value==nil or close_value==false then error('settings close failed')end
 end)
 if ok then settings.saved=signature;settings.due=nil;settings.warned=false; 
 else settings.retry=D.time+5;if not settings.warned then settings.warned=true;log('SETTINGS save unavailable: '..tostring(err)..'; camera remains usable')end end
end

local function binding_check_snapshot()
 -- Observe the same level reads as gameplay; never consume edges or change aim state.
 local focused=window_flag('has_focus')==true
 local function state(action)
  if not focused then return 'UNFOCUSED' end
  local ok,v=pcall(D.aim_settings.button,action)
  if not ok then return 'UNAVAILABLE' end
  return v and 'PRESSED' or 'RELEASED'
 end
 return {aim=state('aim'),scope=state('scope')}
end

local function panel_draw()
 if not panel.open or panel.failed then return end
 if not world or S.Application.main_world()~=world then panel_release(true);return end
 if type(S.Gui)~='table'or type(S.Gui.rect)~='function'or type(S.Gui.resolution)~='function'or type(S.World.create_screen_gui)~='function'then error('Screen GUI API unavailable')end
 local width,height=S.Gui.resolution()
 if not finite(width)or not finite(height)or width<320 or height<240 then return end
 local visibility_signature={};for _,r in ipairs(settings_rows)do if r.key and r.key:sub(1,5)=='hide_'then visibility_signature[#visibility_signature+1]=tostring(D[r.key])end end
 local signature=table.concat({table.concat(visibility_signature,','),width,height,panel.row,D.forward,D.right,D.up,D.clip,tostring(D.hide_head),D.body_clearance,tostring(D.hide_neck),tostring(D.hide_undergarment),tostring(D.fov_override),D.fov,tostring(wanted),tostring(pulse~=nil),tostring(D.driver_view.view~=nil),D.driver_view.kind or'',D.recovery_feedback and D.recovery_feedback.status or'',tostring(D.aim_alignment),D.alignment_distance,tostring(D.smooth_camera),D.smoothcam.status or 'OFF',D.toggle_key,tostring(D.terminal_first_person),tostring(D.dynamic_aim),tostring(panel.binding~=nil),panel.page or'camera',tostring(D.auto_aim_settings),tostring(D.remember_aim),tostring(D.aim_toggle),D.aim_key,D.scope_key,D.menu_key,D.recovery_key,tostring(D.controller.active),tostring(D.controller.ps),D.aim_settings.source or'manual',tostring(D.aim_settings.profile~=nil),tostring(D.aim_settings.dynamic),tostring(D.aim_settings.remember),tostring(D.aim_settings.toggle),panel.binding and panel.binding.target or'',tostring(D.auto_range),D.held_range.status,tostring(D.interaction_icons)},'/')
 for _,kind in ipairs({'vehicle','emplacement'})do for _,name in ipairs({'enabled','forward','right','up','fov','fov_override'})do signature=signature..'/'..tostring(D[kind..'_'..name])end end
 local check=panel.page=='check'and binding_check_snapshot()or nil
 if check then signature=signature..'/'..check.aim..'/'..check.scope end
 if panel.gui and panel.world==world and signature==panel.signature then return end
 panel_release()
 panel.gui=S.World.create_screen_gui(world,'scale',1,1);panel.world=world
 if not panel.gui then error('Screen GUI creation failed')end
 local scale=math.min(height/960,width/1000,1.6);local ox=22*scale;local oy=height*.115
 local function color(r,g,b,a)return S.Color(a or 255,r,g,b)end
 local gold=color(255,213,70);local white=color(236,240,244);local muted=color(166,180,195)
 local function rect(x,y,w,h,c,z)
  S.Gui.rect(panel.gui,S.Vector3(ox+x*scale,height-oy-(y+h)*scale,z or 950),S.Vector2(w*scale,h*scale),c)
 end
 -- Selector-style rounded controls, using only the existing rectangle API.
 local function rounded(x,y,w,h,c,z,radius)
  local r=math.min(radius or h/2,w/2,h/2);local rows=math.ceil(r)
  for row=0,rows-1 do
   local dy=r-row-.5;local inset=r-math.sqrt(math.max(0,r*r-dy*dy))
   rect(x+inset,y+row,w-2*inset,1,c,z)
   if h-row-1>row then rect(x+inset,y+h-row-1,w-2*inset,1,c,z)end
  end
  if h>rows*2 then rect(x,y+rows,w,h-rows*2,c,z)end
 end
 local function control(x,y,w,h,selected)
  rounded(x,y,w,h,selected and gold or color(74,77,82),951)
  rounded(x+1,y+1,w-2,h-2,selected and color(38,36,26)or color(22,24,28),952)
 end
 local function checkmark(x,y,enabled)
  rounded(x,y,12,12,enabled and gold or color(100,106,113),953)
  rounded(x+1,y+1,10,10,color(22,24,28),954)
  if enabled then
   for _,p in ipairs({{2,6},{3,7},{4,8},{5,7},{6,6},{7,5},{8,4}})do rect(x+p[1],y+p[2],2,2,gold,955)end
  end
 end
 -- Resource-independent bitmap lettering: no font/material loading or memory access.
 local function text(value,x,y,pixel,c)
  value=tostring(value):upper();local advance=6*pixel
  for i=1,#value do
   local glyph=glyphs[value:sub(i,i)]
   if glyph then
    local gy=0
    for line in glyph:gmatch('[01]+')do
     local start=nil
     for gx=1,6 do
      if gx<=5 and line:sub(gx,gx)=='1'then start=start or gx
      elseif start then rect(x+(i-1)*advance+(start-1)*pixel,y+gy*pixel,(gx-start)*pixel,pixel,c,955);start=nil end
     end
     gy=gy+1
    end
   end
  end
 end
 local function centered(value,x,y,w,h,pixel,c)
  value=tostring(value)
  pixel=math.min(pixel,(w-10)/math.max(1,#value*6-1),(h-4)/7)
  text(value,x+(w-(#value*6-1)*pixel)/2,y+(h-7*pixel)/2,pixel,c)
 end
 rect(0,0,344,490,color(13,15,18,247));rect(0,0,344,3,gold)
 if check then
  text('BINDING CHECK',20,15,2.2,gold)
  text('LIVE BUTTON INPUT - NOT ADS STATE',20,43,1.2,muted)
  local function label(key)
   return (D.keys.labels[key]or tostring(key):upper()):gsub('MOUSE:','MOUSE '):gsub('PAD:','PAD '):gsub('_',' ')
  end
  for i,item in ipairs({{'AIM',D.aim_key,check.aim},{'SCOPE / ADS',D.scope_key,check.scope},
   {'FIRST PERSON',D.toggle_key},{'MENU',D.menu_key}})do
   local y=76+(i-1)*44
   text(item[1],20,y,1.3,white);text(label(item[2]),150,y,1.1,gold)
   if item[3]then text(item[3],150,y+17,1.1,item[3]=='PRESSED'and gold or muted)end
  end
  text('AIM BUTTON MODE - '..(D.aim_toggle and 'PRESS' or 'HOLD'),20,258,1.2,white)
  text('DYNAMIC AIM - '..(D.dynamic_aim and 'ON' or 'OFF'),20,277,1.2,white)
  text('REMEMBER AIM - '..(D.remember_aim and 'ON' or 'OFF'),20,296,1.2,white)
  text('MATCH AIM AND SCOPE TO GAME BINDINGS',20,328,1.1,muted)
  text('MATCH AIM MODE TO YOUR GAME SETTINGS',20,346,1.1,muted)
  text('GAME SETTINGS ARE NOT VERIFIED HERE',20,364,1.1,muted)
  text('MENU AND CAMERA SHORTCUTS STILL WORK',20,382,1.1,muted)
  control(11,415,322,32,true);text('> BACK TO AIM / KEYS',20,426,1.3,gold)
  text('ENTER / PAD SELECT - MENU KEY CLOSES',20,462,1.1,muted)
  panel.signature=signature;return
 end
 text(panel.page=='foot'and 'ON-FOOT CAMERA'or panel.page=='vehicle'and 'VEHICLE CAMERA'or panel.page=='emplacement'and 'EMPLACEMENT CAMERA'or panel.page=='features'and 'FEATURES'or panel.page=='input'and 'AIM / INPUT'or(panel.page=='meshes'and 'MESH HIDING'or(panel.page=='armour'and 'ARMOUR'or(panel.page=='under'and 'UNDERGARMENTS'or(panel.page=='gear'and 'WEAPONS'or 'FIRST PERSON')))),20,15,2.2,gold)
 text(panel.page=='features'and(D.auto_range and('AUTO RANGE - '..D.held_range.status)or 'OPTIONAL CAMERA FEATURES')or panel.page=='input'and(D.auto_range and('AUTO RANGE - '..D.held_range.status)or 'MATCH YOUR GAME CONTROLS')or(panel.page=='meshes'and 'CHOOSE A CATEGORY'or((panel.page=='armour'or panel.page=='under'or panel.page=='gear')and 'CHOOSE WHICH PARTS TO HIDE'or 'CAMERA SETTINGS')),20,42,1.3,muted)
 text(D.recovery_feedback and D.recovery_feedback.status or(wanted and(D.driver_view.view and(D.driver_view.kind=='foot'and 'ON-FOOT CAMERA ACTIVE'or 'DRIVER CAMERA ACTIVE')or pulse and(D.smooth_camera and('SMOOTH CAM - '..(D.smoothcam.status or 'SETTLING'))or 'CAMERA ACTIVE')or 'CAMERA WAITING')or 'CAMERA OFF'),20,61,D.recovery_feedback and 1.1 or 1.3,wanted and gold or muted)
 local row_top=84
 for i,row in ipairs(panel_rows)do
  local dense=panel.page=='input'
  local row_height=dense and(row.binding and 28 or 20)or 29
  local y=dense and row_top+4 or 91+(i-1)*(panel.page=='features'and 82 or 34)
  control(11,dense and row_top or y-7,322,row_height,i==panel.row)
  row_top=row_top+row_height+5
  if i==panel.row then text('>',16,y+1,1,gold)end
  text(row.label,23,y,math.min(1.5,240/math.max(1,#row.label*6)),i==panel.row and gold or white)
  if panel.page=='features'then
   if row.key=='smooth_camera'then
    text('REDUCES SIDEWAYS CAMERA SWAY',23,y+32,1.2,muted)
    text('KEEPS UP AND DOWN MOVEMENT',23,y+47,1.2,muted)
   elseif row.key=='auto_range'then
    text('ADJUSTS AIM ALIGNMENT TO THE',23,y+32,1.2,muted)
    text('DETECTED ENEMY DISTANCE',23,y+47,1.2,muted)
   elseif row.key=='interaction_icons'then
    text('NEARBY PICKUPS / DEFAULT KEY HINTS',23,y+32,1.2,muted)
    text('HINTS ONLY - NO WALL OR USE CHECK',23,y+47,1.1,muted)
   end
  end
  if row.min then
   local value=D[row.key];local ratio=(value-row.min)/(row.max-row.min)
   rounded(23,y+15,215,3,color(70,83,100),953);if ratio>0 then rounded(23,y+15,215*ratio,3,gold,953)end;rounded(20+215*ratio,y+12,6,9,gold,954)
   text((row.key=='fov'or row.key:match('_fov$'))and string.format('%d DEG',value)or row.key=='alignment_distance'and string.format('%d M',value)or string.format('%+.3f M',value),252,y,1.3,white)
  elseif row.binding then
   local label=(D.keys.labels[D[row.key]]or tostring(D[row.key]):upper()):gsub('MOUSE:','M:');if label:sub(1,4)=='PAD:'then local k=label:sub(5);local names={LEFT_TRIGGER='LT',RIGHT_TRIGGER='RT',LEFT_SHOULDER='LB',RIGHT_SHOULDER='RB',LEFT_THUMB='L3',RIGHT_THUMB='R3'};label='PAD '..(names[k]or k)end;local map=row.input_binding and D.aim_settings.bindings[row.key=='aim_key'and'aim'or'scope'];if map then label=#map==0 and'UNBOUND'or('AUTO '..map[1].key:upper():gsub('MOUSE:','M:'))end;rounded(201,y-3,126,15,color(74,77,82),953);rounded(202,y-2,124,13,color(22,24,28),954);centered(label,201,y-3,126,15,1.1,gold)
   text(panel.binding and panel.binding.target==row.key and 'PRESS BUTTON - ESC CANCEL'or((row.pad_binding or row.optional_binding)and 'ENTER CHANGE / LEFT OFF'or 'ENTER TO CHANGE BUTTON'),23,y+13,dense and .9 or 1.1,muted)
  elseif row.key then
   local value=D[row.key]
   if D.aim_settings.profile then if row.key=='dynamic_aim'then value=D.aim_settings.dynamic elseif row.key=='remember_aim'then value=D.aim_settings.remember end end
   if row.key=='aim_toggle'and D.aim_settings.bindings.aim~=nil then value=D.aim_settings.toggle end
   checkmark(268,y-2,value);text(value and(row.on or 'ON')or(row.off or 'OFF'),286,y,1.3,value and gold or muted)
  else rounded(246,y-4,75,19,color(74,77,82),953);rounded(247,y-3,73,17,color(22,24,28),954);centered('ENTER',246,y-4,75,19,1.3,i==panel.row and gold or muted)end
 end
 if panel.page=='features'then
  text('AUTO RANGE - HOLD AIM ON FOOT',20,390,1.1,muted)
  text('MECH - HOLD WASD TO UPDATE RANGE',20,405,1.1,muted)
 end
 if panel.page=='input'then
  text('THESE OPTIONS CHANGE THE MOD ONLY',20,390,1.1,muted)
  text(D.auto_range and 'MECH - HOLD WASD TO UPDATE RANGE'or 'MATCH YOUR IN-GAME AIM SETTINGS',20,405,1.1,muted)
 end
 if panel.page=='armour'or panel.page=='under'or panel.page=='gear'then
  text('ON HIDES THE PART - OFF SHOWS IT',20,390,1.1,muted)
  text('APPLIES TO YOUR FIRST PERSON VIEW',20,405,1.1,muted)
 end
 -- Keep the control guide inside the compact panel, above the squad HUD band.
 rect(11,428,322,58,color(25,29,34));rect(20,428,304,1,color(75,83,91))
 text(panel.binding and(panel.binding_conflict and 'KEY IN USE - CHOOSE ANOTHER'or 'PRESS A BUTTON TO ASSIGN')or 'UP/DOWN MOVE   LEFT/RIGHT ADJUST',20,437,1.2,white)
 text((panel.binding and 'ESC CANCEL'or(D.controller.active and(D.controller.ps and 'CROSS SELECT  CIRCLE BACK'or 'A SELECT  B BACK')or 'ENTER SELECT / TOGGLE'))..'   '..D.menu_shortcut.label()..' CLOSE',20,454,1.2,gold)
 text('CHANGES SAVE AUTOMATICALLY',20,475,1.1,muted)
 panel.signature=signature
end
local function panel_safe_draw()
 local ok,err=pcall(panel_draw)
 if not ok then panel_release();panel.failed=true;log('PANEL ERROR '..tostring(err)..'; camera remains enabled')end
end

function D.resume_camera()
 if pulse or not wanted then D.wait_started=nil;return end
 D.wait_started=D.wait_started or D.time
 if not ui_ready or ui_blocked then
  D.wait_reason='gameplay controls, scope or menu guard'
  if D.time-D.wait_started>=1 then log('CAMERA WAIT: '..D.wait_reason)end
  return
 end
  if request then
   local r=choose()
   if r then
    local c=camera(r);local near=S.Camera.near_range(c)
    local name=S.Unit.debug_name(r.unit)
    local named=type(name)=='string' and (name=='core/units/camera' or name:lower():find('465f4895f3dc98d1',1,true))
    if not named then request=false;log('REFUSED scene-graph refresh: owner is not the observed camera-only resource');return end
    local avatar=choose_avatar(c,r)
    if not avatar then D.wait_reason=D.avatar_wait_reason or 'local diver unresolved'end
    local fov=native_fov(c)
    if avatar then D.wait_reason='camera FOV or ship interaction guard'end
    -- Reuse the fresh, locally owned gameplay-camera proof from context_guard.
    -- A speed FOV may exceed the initial acquisition ceiling after a manual toggle.
    local wide_owned=D.wide_gameplay_camera==c and D.wide_gameplay_record==r and finite(D.wide_gameplay_at)and D.time-D.wide_gameplay_at>=0 and D.time-D.wide_gameplay_at<=.1 and player_anchor and player_anchor.world==world and player_anchor.record==r and avatar and player_anchor.avatar.unit==avatar.unit and not player_anchor.displaced and not player_anchor.retired and not retired(avatar.unit)and finite(fov)and fov>1.8 and fov<=2.2
    if avatar and not ship_camera_owned(c,avatar)and ui_ready and wanted and finite(fov)and((D.terminal_active and D.terminal_first_person and fov>0 and fov<3.14)or(fov>=.6 and fov<=1.8)or wide_owned)and finite(near)and near>0 and near<=1 then
     D.wait_reason=nil;D.wait_started=nil
     pulse={record=r,avatar=avatar,near=near,target_near=math.min(near,.03)};request=false;D.activations=D.activations+1
     if scope_visual then restore_hidden(scope_visual);scope_visual=nil end
     if not mesh_resume or mesh_resume.avatar~=avatar.unit then D.discover_spawn_meshes();pulse.mesh_startup=true end
     prime_head_meshes(pulse)
     tracked_avatar=avatar;tracked_camera=r;
     local previous_anchor=player_anchor
     if previous_anchor and previous_anchor.world==world and previous_anchor.avatar.unit==avatar.unit then
      pulse.roster=previous_anchor.roster
     else
      pulse.roster={};for _,a in ipairs(avatars)do pulse.roster[#pulse.roster+1]=a.unit end
     end
     if player_anchor and player_anchor.world==world and player_anchor.avatar.unit~=avatar.unit then
      local old=player_anchor.avatar.unit;local seen=false
      for _,u in ipairs(retired_avatars)do if u==old then seen=true;break end end
      if not seen then retired_avatars[#retired_avatars+1]=old end
     end
     player_anchor={world=world,avatar=avatar,record=r,roster=pulse.roster,retired=false,head_recovery_until=pulse.head_recovery_until,
      travel=previous_anchor and previous_anchor.avatar.unit==avatar.unit and previous_anchor.travel or nil,
      travel_limit=previous_anchor and previous_anchor.avatar.unit==avatar.unit and previous_anchor.travel_limit or nil,
      travel_until=previous_anchor and previous_anchor.avatar.unit==avatar.unit and previous_anchor.travel_until or nil,
      hop_until=previous_anchor and previous_anchor.avatar.unit==avatar.unit and previous_anchor.hop_until or nil,
      displaced=false,return_scan=nil}
    end
   end
  end
 if not pulse and D.wait_started and D.time-D.wait_started>=1 then log('CAMERA WAIT: '..(D.wait_reason or 'activation request'))end
end

-- Manual recovery is a rediscovery request, not a world reset or ownership override.
function D.recover_camera()
 if not world or S.Application.main_world()~=world or not(wanted or pulse or request)then return false end
 local keep_wanted=wanted or pulse~=nil or request
 gear_visibility.safe('restore');if D.armour_visibility then D.armour_visibility.safe('restore')end
 if D.driver_view then D.driver_view.safe('restore')end
 if D.rig_driver then D.rig_driver.retry()end
 restore('manual recovery')
 mesh_resume=nil;resume_avatar=nil;resume_roster=nil;tracked_avatar=nil;tracked_camera=nil
 paused_next=0;paused_samples=0;paused_failed=false
 -- Preserve the anchor identity, roster, retirement flags and all ambiguity
 -- evidence. Only per-camera observations and pending confirmations are reset.
 for _,r in ipairs(candidates)do
  r.x=nil;r.y=nil;r.z=nil;r.turns=0;r.score=0
  r.avatar_selection=nil;r.avatar_recovery=nil
 end
 if player_anchor then
  player_anchor.peer_watch=nil;player_anchor.return_scan=nil
 end
 local range=D.held_range
 range.clear();range.records={};range.seen={};range.overflow=false
 range.refresh_at=0;range.resource_index=0;range.status='READY';range.last_status=nil
 units=nil;cursor=nil;scan_done=false;sampled=0;rescan=D.time
 priority=nil;priority_next=0;fast_next=0;fast_failed=false
 vehicle_scope.lookup_at=0;vehicle_scope.checked=-10
 D.wait_started=nil;D.wait_reason=nil;D.avatar_wait_reason=nil
 wanted=keep_wanted;request=keep_wanted
 D.recovery_feedback={world=world,started=D.time,status='RECOVERY STARTED'}
 log('CAMERA RECOVERY: started; ownership verification required')
 -- Existing bounded discovery resumes through the normal update path.
 return true
end
function D.update_recovery_feedback()
 local f=D.recovery_feedback;if not f then return end
 if f.world~=world or not wanted then D.recovery_feedback=nil;return end
 if f.done then if D.time-f.done>5 then D.recovery_feedback=nil end;return end
 if pulse and player_anchor and not player_anchor.displaced and not player_anchor.retired
  and pulse.avatar.unit==player_anchor.avatar.unit and not retired(pulse.avatar.unit)then
  f.status='CAMERA RESTORED';f.done=D.time;log('CAMERA RECOVERY: camera restored')
 elseif D.time-f.started>=.3 then f.status='WAITING FOR OWNERSHIP CONFIRMATION'end
end
D.recovery_input={name=nil,held=true,next=0}
function D.poll_recovery(suppressed)
 local state=D.recovery_input;local name=D.recovery_key
 if state.name~=name then
  state.name=name;state.id=binding_id(name);state.held=true
 end
 local down=D.controller.valid_binding(name,false)and D.controller.shortcut(name)
  or(state.id~=nil and binding_down(state.id)or false)
 local pressed_now=down and not state.held;state.held=down
 if not pressed_now or suppressed or panel.open or D.menu_shortcut.is_open()
  or not D.recovery_key_allowed(name)or D.time<state.next
  or window_flag('has_focus')~=true or window_flag('mouse_focus')~=true
  or window_flag('show_cursor')~=false then return false end
 state.next=D.time+2
 return D.recover_camera()
end

local function tick(dt)
 if finite(dt) and dt>0 and dt<10 then D.time=D.time+dt end
 local w=S.Application.main_world()
 if w~=world then panel_release(true);reset(w)end
 if not world then return end
 if scan_done and D.time>=rescan then
  candidates=prune(candidates);avatars=prune(avatars);attachments=prune(attachments);ship_tables=prune(ship_tables,true)
  scan_done=false;units=nil;cursor=nil
 end
 if D.auto_range then local ok=pcall(D.held_range.refresh);if not ok then D.held_range.status='DISCOVERY DEFERRED'end end
 fast_resources()
 if D.rig_driver then local ok=pcall(D.rig_driver.track_frv);if not ok and D.rig_driver.transfer and D.rig_driver.transfer.frv then D.rig_driver.transfer=nil end;D.rig_driver.safe_update()end
 D.update_recovery_feedback()
 -- Observe the established object even while the camera preference is OFF.
 -- The native update has restored the authored camera at this point.
 if player_anchor and player_anchor.world==world then
  local c=camera(player_anchor.record);local a=player_anchor.avatar
  if c and S.Unit.alive(a.unit)==true then
   local x,y,z=camera_world_position(c);local hx,hy,hz=head_xyz(a.unit,a.node)
   if pulse and ui_ready and not ui_blocked and window_flag('has_focus')==true
    and window_flag('mouse_focus')==true and window_flag('show_cursor')==false
    and x and hx and not anchor_in_range(c,a)and not player_anchor.displaced then
    D.trace_camera_loss('tick range guard',c,a)
    player_anchor.displaced=true
   end
   if pulse and not player_anchor.displaced and x and hx then D.loss_trace_prior={unit=a.unit,time=D.time,hx=hx,hy=hy,hz=hz,cx=x,cy=y,cz=z}end
   if x and hx then D.remember_peer_roster(a,x,y,z,hx,hy,hz)else player_anchor.peer_watch=nil end
  end
 end
 -- Retained corpse objects must not fill all sixteen avatar registry slots.
 local current={};for _,a in ipairs(avatars)do if not retired(a.unit)then current[#current+1]=a end end;avatars=current
 if wanted then start_priority_heads()end
 priority_step()
 discover()
 D.camera_profiles.safe_update()
 context_guard()
 local suppress_toggle=panel_tick()
 if D.poll_recovery(suppress_toggle)then return end
 if bound_name~=D.toggle_key then
  local changed=bound_name~=nil;bound_name=D.toggle_key;button_id=binding_id(bound_name)
  keydown=changed and true or false
 end
 local down=D.controller.valid_binding(bound_name,false)and D.controller.shortcut(bound_name)or(button_id~=nil and binding_down(button_id)or false)
 if panel.open and D.controller.valid_binding(bound_name,false)then suppress_toggle=true end
 if down and not keydown and not suppress_toggle and window_flag('has_focus')==true then
  if wanted or pulse or request then
   wanted=false;request=false;resume_avatar=nil;tracked_avatar=nil;restore('F6 toggle'); 
  else
   wanted=true;request=ui_ready
   fast_next=0;fast_resources();rescan=math.min(rescan,D.time);start_priority_heads();discover()
  end
 end
 keydown=down
 if not pulse then

  if mouse_id==nil then mouse_id=S.Mouse.axis_id('mouse')end
  local mouse=0
  if type(mouse_id)=='number' then local x,y,z=xyz(S.Mouse.axis(mouse_id));if x then mouse=math.sqrt(x*x+y*y+z*z)end end
  observe(math.max(mouse,D.look_input.mouse,D.controller.look>0 and 1 or 0))
  D.resume_camera()
 end
 if pulse then resume_avatar=nil;resume_roster=nil;local ok=pcall(D.startup_head_step,pulse);if not ok then pulse.head_seek=nil;pulse.head_seek_next=D.time+.25 end;inspect_head_meshes(pulse);pulse.mesh_startup=nil;inspect_neck_meshes(pulse,false);inspect_undergarment(pulse,false)end
 -- Apply after update and render. Authored pose is recovered briefly for internal checks after prior callbacks.
end
local function before_update_view()
 if not pulse then return end
 local c=camera(pulse.record)
 if not c or S.Unit.alive(pulse.avatar.unit)~=true then remove_frame(pulse);return end
 -- Pause before callbacks if a menu/focus/scope signal already changed. Do
 -- not advance ordinary resume timers an extra time before tick advances dt.
 -- Read mouse edges before the game's Lua update can consume a head-modified
 -- camera as its starting scope pose. Ordinary right-mouse aim still keeps FP.
 context_guard()
 -- An optic can start several native updates after middle-click, especially
 -- while the stance/look pose is still blending. Keep its authored input
 -- clean throughout the bounded pending window, not just the first update.
 -- The normal FP renderer stays active until an optic is actually confirmed.
 if pulse and scope_passive and scope_passive.camera==c and D.time<scope_recheck_until then
  local current=camera(pulse.record)
  if current then
   scope_passive.prepared=true;scope_native_window=true
   -- Both input modes need clean native locals without publishing a
   -- shoulder scene pose while the actual optic is still opening.
   restore_fov(pulse,current);remove_frame(pulse,true);scope_passive.deferred_refresh=true
   S.Camera.set_near_range(current,pulse.near)
  end
 end
 -- An active aim/interaction callback must not inherit our prior head offset
 -- or alignment rotation after the short optic-entry window has expired.
 -- Keep the existing deferred-scene policy: publishing an intermediate shoulder
 -- pose here reintroduces the previously fixed ADS zoom-out flash.
 if pulse and(aim_previous or aim_hint or scope_passive)then remove_frame(pulse,true)end
end

-- Optional pickup overlay. These are proximity hints, never game interaction state.
D.pickup_icons=(function()
 local M={records={},seen={},cursor=0,ids={},used=0}
 -- Resource identifiers verified in the supplied POV reference; artwork is original.
 local kinds={
  ['79ccffd281e3f3a9']='AMMO',['49119612eb284a48']='SUPPLY',
  ['b4ca4c5b922f7965']='STIMS',['97af34fbf093409c']='GRENADES',
  ['773c4184e4bad0df']='MEDALS',['bd6f4de16b9aedcd']='CREDITS',['da3c547d0e0e442f']='REQ',
  ['4efcb7e844be9e93']='SAMPLE',['294eda665270ac42']='SAMPLE',['cf1ad44dedd1f257']='SAMPLE',
  ['beb2a0f09e36bf72']='SAMPLE',['defe062c2567c23d']='RARE',['bd30758426ed2566']='RARE',
  ['9d4935fa69b6b41a']='SUPER'
 }
 local item_names={};local item_heights={};local item_gear={}
 kinds["5f3ec9bda2bd8553"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/sledge_hammer/sledge_hammer"]="WEAPON";item_names["5f3ec9bda2bd8553"]="SLEDGE HAMMER";item_names["content/fac_helldivers/equipment/melee_weapons/sledge_hammer/sledge_hammer"]="SLEDGE HAMMER"
 item_gear["5f3ec9bda2bd8553"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/sledge_hammer/sledge_hammer"]=true
 kinds["75816077c139c850"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/hand_axe/hand_axe"]="WEAPON";item_names["75816077c139c850"]="HAND AXE";item_names["content/fac_helldivers/equipment/melee_weapons/hand_axe/hand_axe"]="HAND AXE"
 item_gear["75816077c139c850"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/hand_axe/hand_axe"]=true
 kinds["792d5d2a340fd6e6"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/machete/machete"]="WEAPON";item_names["792d5d2a340fd6e6"]="CQC-9 DEFOLIATION TOOL";item_names["content/fac_helldivers/equipment/melee_weapons/machete/machete"]="CQC-9 DEFOLIATION TOOL"
 item_gear["792d5d2a340fd6e6"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/machete/machete"]=true
 kinds["b0f1b354ba1d38d8"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/flag/melee_flag"]="WEAPON";item_names["b0f1b354ba1d38d8"]="CQC-1 ONE TRUE FLAG";item_names["content/fac_helldivers/equipment/melee_weapons/flag/melee_flag"]="CQC-1 ONE TRUE FLAG"
 item_gear["b0f1b354ba1d38d8"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/flag/melee_flag"]=true
 kinds["bf4cfd2aeabfb5a4"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/chainsaw_greatsword/chainsaw_greatsword"]="WEAPON";item_names["bf4cfd2aeabfb5a4"]="CHAINSAW GREATSWORD";item_names["content/fac_helldivers/equipment/melee_weapons/chainsaw_greatsword/chainsaw_greatsword"]="CHAINSAW GREATSWORD"
 item_gear["bf4cfd2aeabfb5a4"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/chainsaw_greatsword/chainsaw_greatsword"]=true
 kinds["c5793b23852109f0"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/electric_baton/electric_baton"]="WEAPON";item_names["c5793b23852109f0"]="CQC-30 STUN BATON";item_names["content/fac_helldivers/equipment/melee_weapons/electric_baton/electric_baton"]="CQC-30 STUN BATON"
 item_gear["c5793b23852109f0"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/electric_baton/electric_baton"]=true
 kinds["e3b6aedd07fcb464"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/stun_spear/stun_spear"]="WEAPON";item_names["e3b6aedd07fcb464"]="CQC-19 STUN LANCE";item_names["content/fac_helldivers/equipment/melee_weapons/stun_spear/stun_spear"]="CQC-19 STUN LANCE"
 item_gear["e3b6aedd07fcb464"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/stun_spear/stun_spear"]=true
 kinds["e85e623f93f96fb3"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/survival_shovel/survival_shovel"]="WEAPON";item_names["e85e623f93f96fb3"]="SURVIVAL SHOVEL";item_names["content/fac_helldivers/equipment/melee_weapons/survival_shovel/survival_shovel"]="SURVIVAL SHOVEL"
 item_gear["e85e623f93f96fb3"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/survival_shovel/survival_shovel"]=true
 kinds["fcd8a6e67eac635a"]="WEAPON";kinds["content/fac_helldivers/equipment/melee_weapons/ceremonial_saber/ceremonial_saber"]="WEAPON";item_names["fcd8a6e67eac635a"]="CQC-2 SABER";item_names["content/fac_helldivers/equipment/melee_weapons/ceremonial_saber/ceremonial_saber"]="CQC-2 SABER"
 item_gear["fcd8a6e67eac635a"]=true;item_gear["content/fac_helldivers/equipment/melee_weapons/ceremonial_saber/ceremonial_saber"]=true
 kinds["9ea89ceea6f8e766"]="PACK";kinds["content/objectives/obj_bugs/retrieve_larva/bug_larva_container_backpack"]="PACK";item_names["9ea89ceea6f8e766"]="LARVA CONTAINER";item_names["content/objectives/obj_bugs/retrieve_larva/bug_larva_container_backpack"]="LARVA CONTAINER"
 item_gear["9ea89ceea6f8e766"]=true;item_gear["content/objectives/obj_bugs/retrieve_larva/bug_larva_container_backpack"]=true
 kinds["006e44327bb953fe"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_grenade_launcher/pump_grenade_launcher"]="WEAPON";item_names["006e44327bb953fe"]="GL-15 EVICTOR";item_names["content/fac_helldivers/equipment/primary_weapons/pump_grenade_launcher/pump_grenade_launcher"]="GL-15 EVICTOR"
 item_gear["006e44327bb953fe"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_grenade_launcher/pump_grenade_launcher"]=true
 kinds["03e67a19b07c6523"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance/marksman_rifle_vigilance"]="WEAPON";item_names["03e67a19b07c6523"]="R-63 DILIGENCE";item_names["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance/marksman_rifle_vigilance"]="R-63 DILIGENCE"
 item_gear["03e67a19b07c6523"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance/marksman_rifle_vigilance"]=true
 kinds["05d8d8c073b9d502"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_plasma/pump_shotgun_plasma"]="WEAPON";item_names["05d8d8c073b9d502"]="SG-8P PUNISHER PLASMA";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_plasma/pump_shotgun_plasma"]="SG-8P PUNISHER PLASMA"
 item_gear["05d8d8c073b9d502"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_plasma/pump_shotgun_plasma"]=true
 kinds["076dd5d4f4360204"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/arc_shotgun/arc_shotgun"]="WEAPON";item_names["076dd5d4f4360204"]="ARC-12 BLITZER";item_names["content/fac_helldivers/equipment/primary_weapons/arc_shotgun/arc_shotgun"]="ARC-12 BLITZER"
 item_gear["076dd5d4f4360204"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/arc_shotgun/arc_shotgun"]=true
 kinds["0c197bbd8d2c725b"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_penetrator/assault_rifle_penetrator"]="WEAPON";item_names["0c197bbd8d2c725b"]="AR-23P LIBERATOR PENETRATOR";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_penetrator/assault_rifle_penetrator"]="AR-23P LIBERATOR PENETRATOR"
 item_gear["0c197bbd8d2c725b"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_penetrator/assault_rifle_penetrator"]=true
 kinds["0f83639ab8c86165"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/battle_rifle_ceremonial/battle_rifle_ceremonial"]="WEAPON";item_names["0f83639ab8c86165"]="R-2 AMENDMENT";item_names["content/fac_helldivers/equipment/primary_weapons/battle_rifle_ceremonial/battle_rifle_ceremonial"]="R-2 AMENDMENT"
 item_gear["0f83639ab8c86165"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/battle_rifle_ceremonial/battle_rifle_ceremonial"]=true
 kinds["11ec8e2296a3d662"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_02/pump_shotgun_02"]="WEAPON";item_names["11ec8e2296a3d662"]="SG-20 HALT";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_02/pump_shotgun_02"]="SG-20 HALT"
 item_gear["11ec8e2296a3d662"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_02/pump_shotgun_02"]=true
 kinds["186ea95de7306b1a"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_solvent/smg_solvent"]="WEAPON";item_names["186ea95de7306b1a"]="SMG-203 GALLANT";item_names["content/fac_helldivers/equipment/primary_weapons/smg_solvent/smg_solvent"]="SMG-203 GALLANT"
 item_gear["186ea95de7306b1a"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_solvent/smg_solvent"]=true
 kinds["27ee1ed8f6fb6356"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_rifle/laser_rifle"]="WEAPON";item_names["27ee1ed8f6fb6356"]="LAS-5 SCYTHE";item_names["content/fac_helldivers/equipment/primary_weapons/laser_rifle/laser_rifle"]="LAS-5 SCYTHE"
 item_gear["27ee1ed8f6fb6356"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_rifle/laser_rifle"]=true
 kinds["295beb26dc4f8ff1"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long_hotshot/laser_rifle_long_hotshot"]="WEAPON";item_names["295beb26dc4f8ff1"]="LAS-17 DOUBLE-EDGE SICKLE";item_names["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long_hotshot/laser_rifle_long_hotshot"]="LAS-17 DOUBLE-EDGE SICKLE"
 item_gear["295beb26dc4f8ff1"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long_hotshot/laser_rifle_long_hotshot"]=true
 kinds["2b28e17ffed05f7c"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/triple_barrel_breakshotgun/triple_barrel_breakshotgun"]="WEAPON";item_names["2b28e17ffed05f7c"]="TRIPLE BARREL BREAKSHOTGUN";item_names["content/fac_helldivers/equipment/primary_weapons/triple_barrel_breakshotgun/triple_barrel_breakshotgun"]="TRIPLE BARREL BREAKSHOTGUN"
 item_gear["2b28e17ffed05f7c"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/triple_barrel_breakshotgun/triple_barrel_breakshotgun"]=true
 kinds["30061f91af477f5e"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/sniper_rifle_helghast/sniper_rifle_helghast"]="WEAPON";item_names["30061f91af477f5e"]="PLAS-39 ACCELERATOR RIFLE";item_names["content/fac_helldivers/equipment/primary_weapons/sniper_rifle_helghast/sniper_rifle_helghast"]="PLAS-39 ACCELERATOR RIFLE"
 item_gear["30061f91af477f5e"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/sniper_rifle_helghast/sniper_rifle_helghast"]=true
 kinds["3c86e871923f3970"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_shotgun/laser_shotgun"]="WEAPON";item_names["3c86e871923f3970"]="LAS-13 TRIDENT";item_names["content/fac_helldivers/equipment/primary_weapons/laser_shotgun/laser_shotgun"]="LAS-13 TRIDENT"
 item_gear["3c86e871923f3970"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_shotgun/laser_shotgun"]=true
 kinds["41eac4a03987faa0"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun/pump_shotgun"]="WEAPON";item_names["41eac4a03987faa0"]="SG-8 PUNISHER";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun/pump_shotgun"]="SG-8 PUNISHER"
 item_gear["41eac4a03987faa0"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun/pump_shotgun"]=true
 kinds["41f2def484634b59"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle_simo/sniper_rifle_simo"]="WEAPON";item_names["41f2def484634b59"]="SNIPER RIFLE SIMO";item_names["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle_simo/sniper_rifle_simo"]="SNIPER RIFLE SIMO"
 item_gear["41f2def484634b59"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle_simo/sniper_rifle_simo"]=true
 kinds["46183b50961d1328"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_shotgun/assault_shotgun"]="WEAPON";item_names["46183b50961d1328"]="SG-225 BREAKER";item_names["content/fac_helldivers/equipment/primary_weapons/assault_shotgun/assault_shotgun"]="SG-225 BREAKER"
 item_gear["46183b50961d1328"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_shotgun/assault_shotgun"]=true
 kinds["4ba41b6f9f405cc2"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_helghast/smg_helghast"]="WEAPON";item_names["4ba41b6f9f405cc2"]="STA-11 SMG";item_names["content/fac_helldivers/equipment/primary_weapons/smg_helghast/smg_helghast"]="STA-11 SMG"
 item_gear["4ba41b6f9f405cc2"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_helghast/smg_helghast"]=true
 kinds["4dbd74f49c8ffc13"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_nacho/assault_rifle_nacho"]="WEAPON";item_names["4dbd74f49c8ffc13"]="MA5C ASSAULT RIFLE";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_nacho/assault_rifle_nacho"]="MA5C ASSAULT RIFLE"
 item_gear["4dbd74f49c8ffc13"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_nacho/assault_rifle_nacho"]=true
 kinds["4e4a613eb9bf5c24"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon/personal_defense_weapon"]="WEAPON";item_names["4e4a613eb9bf5c24"]="SMG-37 DEFENDER";item_names["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon/personal_defense_weapon"]="SMG-37 DEFENDER"
 item_gear["4e4a613eb9bf5c24"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon/personal_defense_weapon"]=true
 kinds["4fb0f8c02f55c82b"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/flamethrower_ripley/flamethrower_ripley"]="WEAPON";item_names["4fb0f8c02f55c82b"]="FLAM-66 TORCHER";item_names["content/fac_helldivers/equipment/primary_weapons/flamethrower_ripley/flamethrower_ripley"]="FLAM-66 TORCHER"
 item_gear["4fb0f8c02f55c82b"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/flamethrower_ripley/flamethrower_ripley"]=true
 kinds["53eebe75cd6e26df"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_slug/pump_shotgun_slug"]="WEAPON";item_names["53eebe75cd6e26df"]="SG-8S SLUGGER";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_slug/pump_shotgun_slug"]="SG-8S SLUGGER"
 item_gear["53eebe75cd6e26df"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_slug/pump_shotgun_slug"]=true
 kinds["5fecab819f96a3e8"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/battle_rifle/battle_rifle"]="WEAPON";item_names["5fecab819f96a3e8"]="BR-14 ADJUDICATOR";item_names["content/fac_helldivers/equipment/primary_weapons/battle_rifle/battle_rifle"]="BR-14 ADJUDICATOR"
 item_gear["5fecab819f96a3e8"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/battle_rifle/battle_rifle"]=true
 kinds["6228d0242bde56b6"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_sprayandpray/assault_shotgun_sprayandpray"]="WEAPON";item_names["6228d0242bde56b6"]="SG-225SP BREAKER SPRAY AND PRAY";item_names["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_sprayandpray/assault_shotgun_sprayandpray"]="SG-225SP BREAKER SPRAY AND PRAY"
 item_gear["6228d0242bde56b6"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_sprayandpray/assault_shotgun_sprayandpray"]=true
 kinds["6e68194b95d60145"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance_counter_sniper/marksman_rifle_vigilance_counter_sniper"]="WEAPON";item_names["6e68194b95d60145"]="R-63CS DILIGENCE COUNTER SNIPER";item_names["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance_counter_sniper/marksman_rifle_vigilance_counter_sniper"]="R-63CS DILIGENCE COUNTER SNIPER"
 item_gear["6e68194b95d60145"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_vigilance_counter_sniper/marksman_rifle_vigilance_counter_sniper"]=true
 kinds["708ea298c82093d0"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_whisper/assault_rifle_whisper"]="WEAPON";item_names["708ea298c82093d0"]="AR-59 SUPPRESSOR";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_whisper/assault_rifle_whisper"]="AR-59 SUPPRESSOR"
 item_gear["708ea298c82093d0"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_whisper/assault_rifle_whisper"]=true
 kinds["72170a55a1f37ff1"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/shotgun_double_freedom/shotgun_double_freedom"]="WEAPON";item_names["72170a55a1f37ff1"]="DBS-2 DOUBLE FREEDOM";item_names["content/fac_helldivers/equipment/primary_weapons/shotgun_double_freedom/shotgun_double_freedom"]="DBS-2 DOUBLE FREEDOM"
 item_gear["72170a55a1f37ff1"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/shotgun_double_freedom/shotgun_double_freedom"]=true
 kinds["7b75e5132ffd4ca6"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle/bolt_action_rifle"]="WEAPON";item_names["7b75e5132ffd4ca6"]="R-2124 CONSTITUTION";item_names["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle/bolt_action_rifle"]="R-2124 CONSTITUTION"
 item_gear["7b75e5132ffd4ca6"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/bolt_action_rifle/bolt_action_rifle"]=true
 kinds["7e3145a5baa4b948"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_rifle_charge/laser_rifle_charge"]="WEAPON";item_names["7e3145a5baa4b948"]="LASER RIFLE CHARGE";item_names["content/fac_helldivers/equipment/primary_weapons/laser_rifle_charge/laser_rifle_charge"]="LASER RIFLE CHARGE"
 item_gear["7e3145a5baa4b948"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_rifle_charge/laser_rifle_charge"]=true
 kinds["80f1a156d9fa1e36"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/jet_rifle/jet_rifle"]="WEAPON";item_names["80f1a156d9fa1e36"]="JAR-5 DOMINATOR";item_names["content/fac_helldivers/equipment/primary_weapons/jet_rifle/jet_rifle"]="JAR-5 DOMINATOR"
 item_gear["80f1a156d9fa1e36"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/jet_rifle/jet_rifle"]=true
 kinds["84354339522c932d"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_large_calibre_01/assault_rifle_large_calibre_01"]="WEAPON";item_names["84354339522c932d"]="ASSAULT RIFLE LARGE CALIBRE 01";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_large_calibre_01/assault_rifle_large_calibre_01"]="ASSAULT RIFLE LARGE CALIBRE 01"
 item_gear["84354339522c932d"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_large_calibre_01/assault_rifle_large_calibre_01"]=true
 kinds["8645f167b3c813a2"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long/laser_rifle_long"]="WEAPON";item_names["8645f167b3c813a2"]="LAS-16 SICKLE";item_names["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long/laser_rifle_long"]="LAS-16 SICKLE"
 item_gear["8645f167b3c813a2"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_rifle_long/laser_rifle_long"]=true
 kinds["8a307bd1811a5fe9"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_flamer/smg_flamer"]="WEAPON";item_names["8a307bd1811a5fe9"]="SMG/FLAM-34 STOKER";item_names["content/fac_helldivers/equipment/primary_weapons/smg_flamer/smg_flamer"]="SMG/FLAM-34 STOKER"
 item_gear["8a307bd1811a5fe9"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_flamer/smg_flamer"]=true
 kinds["8dc91f277c6096ee"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/jet_rifle_phoenix/jet_rifle_phoenix"]="WEAPON";item_names["8dc91f277c6096ee"]="R-36 ERUPTOR";item_names["content/fac_helldivers/equipment/primary_weapons/jet_rifle_phoenix/jet_rifle_phoenix"]="R-36 ERUPTOR"
 item_gear["8dc91f277c6096ee"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/jet_rifle_phoenix/jet_rifle_phoenix"]=true
 kinds["90ddc374f4e3d756"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/shotgun_nacho/shotgun_nacho"]="WEAPON";item_names["90ddc374f4e3d756"]="M90A SHOTGUN";item_names["content/fac_helldivers/equipment/primary_weapons/shotgun_nacho/shotgun_nacho"]="M90A SHOTGUN"
 item_gear["90ddc374f4e3d756"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/shotgun_nacho/shotgun_nacho"]=true
 kinds["94bd931b5fb4ee95"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_rhino/smg_rhino"]="WEAPON";item_names["94bd931b5fb4ee95"]="SMG-32 REPRIMAND";item_names["content/fac_helldivers/equipment/primary_weapons/smg_rhino/smg_rhino"]="SMG-32 REPRIMAND"
 item_gear["94bd931b5fb4ee95"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_rhino/smg_rhino"]=true
 kinds["9571ca51f0daf35b"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_defender/smg_defender"]="WEAPON";item_names["9571ca51f0daf35b"]="MP-98 KNIGHT";item_names["content/fac_helldivers/equipment/primary_weapons/smg_defender/smg_defender"]="MP-98 KNIGHT"
 item_gear["9571ca51f0daf35b"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_defender/smg_defender"]=true
 kinds["968211c0033dce64"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle/assault_rifle"]="WEAPON";item_names["968211c0033dce64"]="AR-23 LIBERATOR";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle/assault_rifle"]="AR-23 LIBERATOR"
 item_gear["968211c0033dce64"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle/assault_rifle"]=true
 kinds["a6a735accb4a327f"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/lmg_stalwart/lmg_stalwart"]="WEAPON";item_names["a6a735accb4a327f"]="M-105 STALWART";item_names["content/fac_helldivers/equipment/primary_weapons/lmg_stalwart/lmg_stalwart"]="M-105 STALWART"
 item_gear["a6a735accb4a327f"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/lmg_stalwart/lmg_stalwart"]=true
 kinds["a7ee1ebf58fcdf1f"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_patriot/assault_rifle_patriot"]="WEAPON";item_names["a7ee1ebf58fcdf1f"]="AR-23A LIBERATOR CARBINE";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_patriot/assault_rifle_patriot"]="AR-23A LIBERATOR CARBINE"
 item_gear["a7ee1ebf58fcdf1f"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_patriot/assault_rifle_patriot"]=true
 kinds["a8a91eb54892b6b2"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_risk/assault_rifle_risk"]="WEAPON";item_names["a8a91eb54892b6b2"]="AR-11 ARBITRATOR";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_risk/assault_rifle_risk"]="AR-11 ARBITRATOR"
 item_gear["a8a91eb54892b6b2"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_risk/assault_rifle_risk"]=true
 kinds["a955c4ea6f6d4203"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_grenadier/assault_rifle_grenadier"]="WEAPON";item_names["a955c4ea6f6d4203"]="AR/GL-21 ONE-TWO";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_grenadier/assault_rifle_grenadier"]="AR/GL-21 ONE-TWO"
 item_gear["a955c4ea6f6d4203"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_grenadier/assault_rifle_grenadier"]=true
 kinds["ab2a2b390c539f18"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_explosive/assault_rifle_explosive"]="WEAPON";item_names["ab2a2b390c539f18"]="AR-23C LIBERATOR CONCUSSIVE";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_explosive/assault_rifle_explosive"]="AR-23C LIBERATOR CONCUSSIVE"
 item_gear["ab2a2b390c539f18"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_explosive/assault_rifle_explosive"]=true
 kinds["b80951732a5f58f4"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_legacy/assault_rifle_legacy"]="WEAPON";item_names["b80951732a5f58f4"]="ASSAULT RIFLE LEGACY";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_legacy/assault_rifle_legacy"]="ASSAULT RIFLE LEGACY"
 item_gear["b80951732a5f58f4"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_legacy/assault_rifle_legacy"]=true
 kinds["bc29613666df696b"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_karbin/assault_rifle_karbin"]="WEAPON";item_names["bc29613666df696b"]="AR-32 PACIFIER";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_karbin/assault_rifle_karbin"]="AR-32 PACIFIER"
 item_gear["bc29613666df696b"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_karbin/assault_rifle_karbin"]=true
 kinds["be70ee0d8d44028e"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/smg_nacho/smg_nacho"]="WEAPON";item_names["be70ee0d8d44028e"]="M7S SMG";item_names["content/fac_helldivers/equipment/primary_weapons/smg_nacho/smg_nacho"]="M7S SMG"
 item_gear["be70ee0d8d44028e"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/smg_nacho/smg_nacho"]=true
 kinds["c12a34f375bd5a87"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_incendiary/assault_shotgun_incendiary"]="WEAPON";item_names["c12a34f375bd5a87"]="SG-225IE BREAKER INCENDIARY";item_names["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_incendiary/assault_shotgun_incendiary"]="SG-225IE BREAKER INCENDIARY"
 item_gear["c12a34f375bd5a87"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_shotgun_incendiary/assault_shotgun_incendiary"]=true
 kinds["c4232a0e62166d91"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon_pepper/personal_defense_weapon_pepper"]="WEAPON";item_names["c4232a0e62166d91"]="SMG-72 PUMMELER";item_names["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon_pepper/personal_defense_weapon_pepper"]="SMG-72 PUMMELER"
 item_gear["c4232a0e62166d91"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/personal_defense_weapon_pepper/personal_defense_weapon_pepper"]=true
 kinds["c85f576d5e086147"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/laser_smg_blaster/laser_smg_blaster"]="WEAPON";item_names["c85f576d5e086147"]="LAS-12 SAI";item_names["content/fac_helldivers/equipment/primary_weapons/laser_smg_blaster/laser_smg_blaster"]="LAS-12 SAI"
 item_gear["c85f576d5e086147"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/laser_smg_blaster/laser_smg_blaster"]=true
 kinds["cdf28be026bb7d84"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_helghast/assault_rifle_helghast"]="WEAPON";item_names["cdf28be026bb7d84"]="STA-52 ASSAULT RIFLE";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_helghast/assault_rifle_helghast"]="STA-52 ASSAULT RIFLE"
 item_gear["cdf28be026bb7d84"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_helghast/assault_rifle_helghast"]=true
 kinds["ce063aa33d95a812"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/assault_rifle_rico/assault_rifle_rico"]="WEAPON";item_names["ce063aa33d95a812"]="AR-61 TENDERIZER";item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_rico/assault_rifle_rico"]="AR-61 TENDERIZER"
 item_gear["ce063aa33d95a812"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/assault_rifle_rico/assault_rifle_rico"]=true
 kinds["d323de60855898ac"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_dragon/pump_shotgun_dragon"]="WEAPON";item_names["d323de60855898ac"]="SG-451 COOKOUT";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_dragon/pump_shotgun_dragon"]="SG-451 COOKOUT"
 item_gear["d323de60855898ac"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_dragon/pump_shotgun_dragon"]=true
 kinds["dcd1c835407ef7ba"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_trench/pump_shotgun_trench"]="WEAPON";item_names["dcd1c835407ef7ba"]="SG-97 SWEEPER";item_names["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_trench/pump_shotgun_trench"]="SG-97 SWEEPER"
 item_gear["dcd1c835407ef7ba"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/pump_shotgun_trench/pump_shotgun_trench"]=true
 kinds["e5796355a8fd67e0"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_drake/marksman_rifle_drake"]="WEAPON";item_names["e5796355a8fd67e0"]="R-4 HYENA";item_names["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_drake/marksman_rifle_drake"]="R-4 HYENA"
 item_gear["e5796355a8fd67e0"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_drake/marksman_rifle_drake"]=true
 kinds["e6d932be83729076"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/lever_action_rifle_01/lever_action_rifle_01"]="WEAPON";item_names["e6d932be83729076"]="LEVER ACTION RIFLE 01";item_names["content/fac_helldivers/equipment/primary_weapons/lever_action_rifle_01/lever_action_rifle_01"]="LEVER ACTION RIFLE 01"
 item_gear["e6d932be83729076"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/lever_action_rifle_01/lever_action_rifle_01"]=true
 kinds["eea5e3cef1e12c14"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/plasma_rifle/plasma_rifle"]="WEAPON";item_names["eea5e3cef1e12c14"]="PLAS-1 SCORCHER";item_names["content/fac_helldivers/equipment/primary_weapons/plasma_rifle/plasma_rifle"]="PLAS-1 SCORCHER"
 item_gear["eea5e3cef1e12c14"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/plasma_rifle/plasma_rifle"]=true
 kinds["efdcef306cea63fe"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/plasma_rifle_charge/plasma_rifle_charge"]="WEAPON";item_names["efdcef306cea63fe"]="PLAS-101 PURIFIER";item_names["content/fac_helldivers/equipment/primary_weapons/plasma_rifle_charge/plasma_rifle_charge"]="PLAS-101 PURIFIER"
 item_gear["efdcef306cea63fe"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/plasma_rifle_charge/plasma_rifle_charge"]=true
 kinds["f0338468dcdb6a6c"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_justice/marksman_rifle_justice"]="WEAPON";item_names["f0338468dcdb6a6c"]="R-72 CENSOR";item_names["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_justice/marksman_rifle_justice"]="R-72 CENSOR"
 item_gear["f0338468dcdb6a6c"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/marksman_rifle_justice/marksman_rifle_justice"]=true
 kinds["f49227a0630a3f7f"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/crossbow_greyfax/crossbow_greyfax"]="WEAPON";item_names["f49227a0630a3f7f"]="CB-9 EXPLODING CROSSBOW";item_names["content/fac_helldivers/equipment/primary_weapons/crossbow_greyfax/crossbow_greyfax"]="CB-9 EXPLODING CROSSBOW"
 item_gear["f49227a0630a3f7f"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/crossbow_greyfax/crossbow_greyfax"]=true
 kinds["f992ce97577c8a7f"]="WEAPON";kinds["content/fac_helldivers/equipment/primary_weapons/volley_gun/volley_gun"]="WEAPON";item_names["f992ce97577c8a7f"]="VG-70 VARIABLE";item_names["content/fac_helldivers/equipment/primary_weapons/volley_gun/volley_gun"]="VG-70 VARIABLE"
 item_gear["f992ce97577c8a7f"]=true;item_gear["content/fac_helldivers/equipment/primary_weapons/volley_gun/volley_gun"]=true
 kinds["02eecd0b1fa49630"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/grenade_launcher/grenade_launcher"]="WEAPON";item_names["02eecd0b1fa49630"]="GL-21 GRENADE LAUNCHER";item_names["content/fac_helldivers/equipment/support_weapons/grenade_launcher/grenade_launcher"]="GL-21 GRENADE LAUNCHER"
 item_gear["02eecd0b1fa49630"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/grenade_launcher/grenade_launcher"]=true
 kinds["056de1c5e21e723e"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/minigun_backpack/minigun_backpack"]="PACK";item_names["056de1c5e21e723e"]="MINIGUN BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/minigun_backpack/minigun_backpack"]="MINIGUN BACKPACK"
 item_gear["056de1c5e21e723e"]=true;item_gear["content/fac_helldivers/equipment/backpacks/minigun_backpack/minigun_backpack"]=true
 kinds["0949eeb3dc920324"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/sniper_rifle_duo_backpack/sniper_rifle_duo_backpack"]="PACK";item_names["0949eeb3dc920324"]="SNIPER RIFLE DUO BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/sniper_rifle_duo_backpack/sniper_rifle_duo_backpack"]="SNIPER RIFLE DUO BACKPACK"
 item_gear["0949eeb3dc920324"]=true;item_gear["content/fac_helldivers/equipment/backpacks/sniper_rifle_duo_backpack/sniper_rifle_duo_backpack"]=true
 kinds["0a55e504092b981d"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/medic_backpack/medic_backpack"]="PACK";item_names["0a55e504092b981d"]="MEDIC BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/medic_backpack/medic_backpack"]="MEDIC BACKPACK"
 item_gear["0a55e504092b981d"]=true;item_gear["content/fac_helldivers/equipment/backpacks/medic_backpack/medic_backpack"]=true
 kinds["11c27d3babb38956"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/machinegun/machinegun"]="WEAPON";item_names["11c27d3babb38956"]="MG-43 MACHINE GUN";item_names["content/fac_helldivers/equipment/support_weapons/machinegun/machinegun"]="MG-43 MACHINE GUN"
 item_gear["11c27d3babb38956"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/machinegun/machinegun"]=true
 kinds["12c8d71ac3897a5c"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/energy_shield_backpack/energy_shield_backpack"]="PACK";item_names["12c8d71ac3897a5c"]="SH-32 SHIELD GENERATOR PACK";item_names["content/fac_helldivers/equipment/backpacks/energy_shield_backpack/energy_shield_backpack"]="SH-32 SHIELD GENERATOR PACK"
 item_gear["12c8d71ac3897a5c"]=true;item_gear["content/fac_helldivers/equipment/backpacks/energy_shield_backpack/energy_shield_backpack"]=true
 kinds["2152d5147b0ac418"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/heavy_mg/heavy_mg"]="WEAPON";item_names["2152d5147b0ac418"]="MG-206 HEAVY MACHINE GUN";item_names["content/fac_helldivers/equipment/support_weapons/heavy_mg/heavy_mg"]="MG-206 HEAVY MACHINE GUN"
 item_gear["2152d5147b0ac418"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/heavy_mg/heavy_mg"]=true
 kinds["255ebc5767d7ceec"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg_backpack"]="PACK";item_names["255ebc5767d7ceec"]="GUARD DOG";item_names["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg_backpack"]="GUARD DOG"
 item_gear["255ebc5767d7ceec"]=true;item_gear["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg_backpack"]=true
 kinds["25aa2fd4643cf4ee"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher/faf_missile_launcher"]="WEAPON";item_names["25aa2fd4643cf4ee"]="FAF-14 SPEAR";item_names["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher/faf_missile_launcher"]="FAF-14 SPEAR"
 item_gear["25aa2fd4643cf4ee"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher/faf_missile_launcher"]=true
 kinds["26e40437ea275296"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/air_burst_rocket_launcher/air_burst_rocket_launcher"]="WEAPON";item_names["26e40437ea275296"]="RL-77 AIRBURST ROCKET LAUNCHER";item_names["content/fac_helldivers/equipment/support_weapons/air_burst_rocket_launcher/air_burst_rocket_launcher"]="RL-77 AIRBURST ROCKET LAUNCHER"
 item_gear["26e40437ea275296"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/air_burst_rocket_launcher/air_burst_rocket_launcher"]=true
 kinds["2a18f81c44a26771"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge_backpack"]="PACK";item_names["2a18f81c44a26771"]="C4 CHARGE BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge_backpack"]="C4 CHARGE BACKPACK"
 item_gear["2a18f81c44a26771"]=true;item_gear["content/fac_helldivers/equipment/backpacks/c4_charge_backpack/c4_charge_backpack"]=true
 kinds["2e9d0bdc48b09e60"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/railgun/railgun"]="WEAPON";item_names["2e9d0bdc48b09e60"]="RS-422 RAILGUN";item_names["content/fac_helldivers/equipment/support_weapons/railgun/railgun"]="RS-422 RAILGUN"
 item_gear["2e9d0bdc48b09e60"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/railgun/railgun"]=true
 kinds["3015626aa69f8d4d"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/drone_flamethrower_backpack/drone_flamethrower_backpack"]="PACK";item_names["3015626aa69f8d4d"]="GUARD DOG HOT DOG";item_names["content/fac_helldivers/equipment/backpacks/drone_flamethrower_backpack/drone_flamethrower_backpack"]="GUARD DOG HOT DOG"
 item_gear["3015626aa69f8d4d"]=true;item_gear["content/fac_helldivers/equipment/backpacks/drone_flamethrower_backpack/drone_flamethrower_backpack"]=true
 kinds["35a61296619cc47e"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/laser_pulse_cannon/laser_pulse_cannon"]="WEAPON";item_names["35a61296619cc47e"]="LAS-99 QUASAR CANNON";item_names["content/fac_helldivers/equipment/support_weapons/laser_pulse_cannon/laser_pulse_cannon"]="LAS-99 QUASAR CANNON"
 item_gear["35a61296619cc47e"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/laser_pulse_cannon/laser_pulse_cannon"]=true
 kinds["3828e2051aa9e897"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/harpoon_gun/harpoon_gun"]="WEAPON";item_names["3828e2051aa9e897"]="HARPOON GUN";item_names["content/fac_helldivers/equipment/support_weapons/harpoon_gun/harpoon_gun"]="HARPOON GUN"
 item_gear["3828e2051aa9e897"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/harpoon_gun/harpoon_gun"]=true
 kinds["39ab99895147a3bf"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/flamethrower/flamethrower"]="WEAPON";item_names["39ab99895147a3bf"]="FLAM-40 FLAMETHROWER";item_names["content/fac_helldivers/equipment/support_weapons/flamethrower/flamethrower"]="FLAM-40 FLAMETHROWER"
 item_gear["39ab99895147a3bf"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/flamethrower/flamethrower"]=true
 kinds["43a58cb89cfa197c"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/minigun/minigun"]="WEAPON";item_names["43a58cb89cfa197c"]="M-1000 MAXIGUN";item_names["content/fac_helldivers/equipment/support_weapons/minigun/minigun"]="M-1000 MAXIGUN"
 item_gear["43a58cb89cfa197c"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/minigun/minigun"]=true
 kinds["43b2d7766120203b"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/chemgun/chemgun"]="WEAPON";item_names["43b2d7766120203b"]="TX-41 STERILIZER";item_names["content/fac_helldivers/equipment/support_weapons/chemgun/chemgun"]="TX-41 STERILIZER"
 item_gear["43b2d7766120203b"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/chemgun/chemgun"]=true
 kinds["43eb1c3c1a1860e0"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/heavy_flamethrower_backpack/heavy_flamethrower_backpack"]="PACK";item_names["43eb1c3c1a1860e0"]="HEAVY FLAMETHROWER BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/heavy_flamethrower_backpack/heavy_flamethrower_backpack"]="HEAVY FLAMETHROWER BACKPACK"
 item_gear["43eb1c3c1a1860e0"]=true;item_gear["content/fac_helldivers/equipment/backpacks/heavy_flamethrower_backpack/heavy_flamethrower_backpack"]=true
 kinds["4ef9a47109239a58"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/ammo_backpack/ammo_backpack"]="PACK";item_names["4ef9a47109239a58"]="B-1 SUPPLY PACK";item_names["content/fac_helldivers/equipment/backpacks/ammo_backpack/ammo_backpack"]="B-1 SUPPLY PACK"
 item_gear["4ef9a47109239a58"]=true;item_gear["content/fac_helldivers/equipment/backpacks/ammo_backpack/ammo_backpack"]=true
 kinds["5990123d142b16cb"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/laser_guided_missile_launcher/laser_guided_missile_launcher"]="WEAPON";item_names["5990123d142b16cb"]="MLS-4X COMMANDO";item_names["content/fac_helldivers/equipment/support_weapons/laser_guided_missile_launcher/laser_guided_missile_launcher"]="MLS-4X COMMANDO"
 item_gear["5990123d142b16cb"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/laser_guided_missile_launcher/laser_guided_missile_launcher"]=true
 kinds["59c5ca839449b379"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/jumppack_backpack/jumppack_backpack"]="PACK";item_names["59c5ca839449b379"]="LIFT-850 JUMP PACK";item_names["content/fac_helldivers/equipment/backpacks/jumppack_backpack/jumppack_backpack"]="LIFT-850 JUMP PACK"
 item_gear["59c5ca839449b379"]=true;item_gear["content/fac_helldivers/equipment/backpacks/jumppack_backpack/jumppack_backpack"]=true
 kinds["5ec80f4f1cdb66cf"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/hover_backpack/hover_backpack"]="PACK";item_names["5ec80f4f1cdb66cf"]="HOVER BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/hover_backpack/hover_backpack"]="HOVER BACKPACK"
 item_gear["5ec80f4f1cdb66cf"]=true;item_gear["content/fac_helldivers/equipment/backpacks/hover_backpack/hover_backpack"]=true
 kinds["5f9aeac72b738298"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_small/ballistic_shield_backpack_small"]="PACK";item_names["5f9aeac72b738298"]="BALLISTIC SHIELD BACKPACK SMALL";item_names["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_small/ballistic_shield_backpack_small"]="BALLISTIC SHIELD BACKPACK SMALL"
 item_gear["5f9aeac72b738298"]=true;item_gear["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_small/ballistic_shield_backpack_small"]=true
 kinds["6cfcc7f8801a0266"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/energy_weapon_shark/energy_weapon_shark"]="WEAPON";item_names["6cfcc7f8801a0266"]="ENERGY WEAPON SHARK";item_names["content/fac_helldivers/equipment/support_weapons/energy_weapon_shark/energy_weapon_shark"]="ENERGY WEAPON SHARK"
 item_gear["6cfcc7f8801a0266"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/energy_weapon_shark/energy_weapon_shark"]=true
 kinds["73d84eaae8c75342"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/laser_rifle_ion/laser_rifle_ion"]="WEAPON";item_names["73d84eaae8c75342"]="LASER RIFLE ION";item_names["content/fac_helldivers/equipment/support_weapons/laser_rifle_ion/laser_rifle_ion"]="LASER RIFLE ION"
 item_gear["73d84eaae8c75342"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/laser_rifle_ion/laser_rifle_ion"]=true
 kinds["7617642765ac38c7"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/expendable_massive_rocket_launcher/expendable_massive_rocket_launcher"]="WEAPON";item_names["7617642765ac38c7"]="EXPENDABLE MASSIVE ROCKET LAUNCHER";item_names["content/fac_helldivers/equipment/support_weapons/expendable_massive_rocket_launcher/expendable_massive_rocket_launcher"]="EXPENDABLE MASSIVE ROCKET LAUNCHER"
 item_gear["7617642765ac38c7"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/expendable_massive_rocket_launcher/expendable_massive_rocket_launcher"]=true
 kinds["78a8185f63a70795"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/heavy_flamethrower/heavy_flamethrower"]="WEAPON";item_names["78a8185f63a70795"]="HEAVY FLAMETHROWER";item_names["content/fac_helldivers/equipment/support_weapons/heavy_flamethrower/heavy_flamethrower"]="HEAVY FLAMETHROWER"
 item_gear["78a8185f63a70795"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/heavy_flamethrower/heavy_flamethrower"]=true
 kinds["80932fa0ed6901d3"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/lat_oneshot/lat_oneshot"]="WEAPON";item_names["80932fa0ed6901d3"]="EAT-17 EXPENDABLE ANTI-TANK";item_names["content/fac_helldivers/equipment/support_weapons/lat_oneshot/lat_oneshot"]="EAT-17 EXPENDABLE ANTI-TANK"
 item_gear["80932fa0ed6901d3"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/lat_oneshot/lat_oneshot"]=true
 kinds["88c2d09ad85a7c9f"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/belt_fed_grenade_launcher/belt_fed_grenade_launcher"]="WEAPON";item_names["88c2d09ad85a7c9f"]="BELT FED GRENADE LAUNCHER";item_names["content/fac_helldivers/equipment/support_weapons/belt_fed_grenade_launcher/belt_fed_grenade_launcher"]="BELT FED GRENADE LAUNCHER"
 item_gear["88c2d09ad85a7c9f"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/belt_fed_grenade_launcher/belt_fed_grenade_launcher"]=true
 kinds["89c5493e08ca4207"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/sniper_rifle/sniper_rifle"]="WEAPON";item_names["89c5493e08ca4207"]="APW-1 ANTI-MATERIEL RIFLE";item_names["content/fac_helldivers/equipment/support_weapons/sniper_rifle/sniper_rifle"]="APW-1 ANTI-MATERIEL RIFLE"
 item_gear["89c5493e08ca4207"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/sniper_rifle/sniper_rifle"]=true
 kinds["8ec3026b5f2e579a"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_backpack/faf_missile_launcher_backpack"]="PACK";item_names["8ec3026b5f2e579a"]="SPEAR BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_backpack/faf_missile_launcher_backpack"]="SPEAR BACKPACK"
 item_gear["8ec3026b5f2e579a"]=true;item_gear["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_backpack/faf_missile_launcher_backpack"]=true
 kinds["967ed15e0bae363b"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack/ballistic_shield_backpack"]="PACK";item_names["967ed15e0bae363b"]="SH-20 BALLISTIC SHIELD BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack/ballistic_shield_backpack"]="SH-20 BALLISTIC SHIELD BACKPACK"
 item_gear["967ed15e0bae363b"]=true;item_gear["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack/ballistic_shield_backpack"]=true
 kinds["96de9cd50f7306e6"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/arc_thrower/arc_thrower"]="WEAPON";item_names["96de9cd50f7306e6"]="ARC-3 ARC THROWER";item_names["content/fac_helldivers/equipment/support_weapons/arc_thrower/arc_thrower"]="ARC-3 ARC THROWER"
 item_gear["96de9cd50f7306e6"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/arc_thrower/arc_thrower"]=true
 kinds["96dfc6542aa22980"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/recoilless_rifle_backpack/recoilless_rifle_backpack"]="PACK";item_names["96dfc6542aa22980"]="RECOILLESS RIFLE BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/recoilless_rifle_backpack/recoilless_rifle_backpack"]="RECOILLESS RIFLE BACKPACK"
 item_gear["96dfc6542aa22980"]=true;item_gear["content/fac_helldivers/equipment/backpacks/recoilless_rifle_backpack/recoilless_rifle_backpack"]=true
 kinds["9ace8638421abc8e"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/bomb_backpack/bomb_backpack"]="PACK";item_names["9ace8638421abc8e"]="BOMB BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/bomb_backpack/bomb_backpack"]="BOMB BACKPACK"
 item_gear["9ace8638421abc8e"]=true;item_gear["content/fac_helldivers/equipment/backpacks/bomb_backpack/bomb_backpack"]=true
 kinds["9f80d67a12a7e40f"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/recoilless_rifle/recoilless_rifle"]="WEAPON";item_names["9f80d67a12a7e40f"]="GR-8 RECOILLESS RIFLE";item_names["content/fac_helldivers/equipment/support_weapons/recoilless_rifle/recoilless_rifle"]="GR-8 RECOILLESS RIFLE"
 item_gear["9f80d67a12a7e40f"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/recoilless_rifle/recoilless_rifle"]=true
 kinds["a0ff2f9a0ca6992a"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg"]="PACK";item_names["a0ff2f9a0ca6992a"]="AX/AR-23 GUARD DOG";item_names["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg"]="AX/AR-23 GUARD DOG"
 item_gear["a0ff2f9a0ca6992a"]=true;item_gear["content/fac_helldivers/equipment/backpacks/drone_mg/drone_mg"]=true
 kinds["a1a026c8bb37a96e"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/drone_generic_backpack/drone_generic_backpack"]="PACK";item_names["a1a026c8bb37a96e"]="GUARD DOG ROVER";item_names["content/fac_helldivers/equipment/backpacks/drone_generic_backpack/drone_generic_backpack"]="GUARD DOG ROVER"
 item_gear["a1a026c8bb37a96e"]=true;item_gear["content/fac_helldivers/equipment/backpacks/drone_generic_backpack/drone_generic_backpack"]=true
 kinds["a4e796f84801b40a"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield_backpack"]="PACK";item_names["a4e796f84801b40a"]="SH-51 DIRECTIONAL SHIELD";item_names["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield_backpack"]="SH-51 DIRECTIONAL SHIELD"
 item_gear["a4e796f84801b40a"]=true;item_gear["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield_backpack"]=true
 kinds["a8cffb316f0b5c5f"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/automatic_cannon/automatic_cannon"]="WEAPON";item_names["a8cffb316f0b5c5f"]="AC-8 AUTOCANNON";item_names["content/fac_helldivers/equipment/support_weapons/automatic_cannon/automatic_cannon"]="AC-8 AUTOCANNON"
 item_gear["a8cffb316f0b5c5f"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/automatic_cannon/automatic_cannon"]=true
 kinds["b16c9d490aa59b77"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/expendable_machinegun/expendable_machinegun"]="WEAPON";item_names["b16c9d490aa59b77"]="EXPENDABLE MACHINEGUN";item_names["content/fac_helldivers/equipment/support_weapons/expendable_machinegun/expendable_machinegun"]="EXPENDABLE MACHINEGUN"
 item_gear["b16c9d490aa59b77"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/expendable_machinegun/expendable_machinegun"]=true
 kinds["b2b5e0d185605f9e"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/expendable_napalm_launcher/expendable_napalm_launcher"]="WEAPON";item_names["b2b5e0d185605f9e"]="EXPENDABLE NAPALM LAUNCHER";item_names["content/fac_helldivers/equipment/support_weapons/expendable_napalm_launcher/expendable_napalm_launcher"]="EXPENDABLE NAPALM LAUNCHER"
 item_gear["b2b5e0d185605f9e"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/expendable_napalm_launcher/expendable_napalm_launcher"]=true
 kinds["b49756795d9b0e68"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/displacement_backpack/displacement_backpack"]="PACK";item_names["b49756795d9b0e68"]="LIFT-860 WARP PACK";item_names["content/fac_helldivers/equipment/backpacks/displacement_backpack/displacement_backpack"]="LIFT-860 WARP PACK"
 item_gear["b49756795d9b0e68"]=true;item_gear["content/fac_helldivers/equipment/backpacks/displacement_backpack/displacement_backpack"]=true
 kinds["b56fa3f5510000ab"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield"]="PACK";item_names["b56fa3f5510000ab"]="SH-51 DIRECTIONAL SHIELD";item_names["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield"]="SH-51 DIRECTIONAL SHIELD"
 item_gear["b56fa3f5510000ab"]=true;item_gear["content/fac_helldivers/equipment/backpacks/directional_energy_shield/directional_energy_shield"]=true
 kinds["b814eece17533bc4"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/sniper_rifle_duo/sniper_rifle_duo"]="WEAPON";item_names["b814eece17533bc4"]="SNIPER RIFLE DUO";item_names["content/fac_helldivers/equipment/support_weapons/sniper_rifle_duo/sniper_rifle_duo"]="SNIPER RIFLE DUO"
 item_gear["b814eece17533bc4"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/sniper_rifle_duo/sniper_rifle_duo"]=true
 kinds["b8feb0cc191c1ef3"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_helghast_backpack/faf_missile_launcher_helghast_backpack"]="PACK";item_names["b8feb0cc191c1ef3"]="FAF MISSILE LAUNCHER HELGHAST BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_helghast_backpack/faf_missile_launcher_helghast_backpack"]="FAF MISSILE LAUNCHER HELGHAST BACKPACK"
 item_gear["b8feb0cc191c1ef3"]=true;item_gear["content/fac_helldivers/equipment/backpacks/faf_missile_launcher_helghast_backpack/faf_missile_launcher_helghast_backpack"]=true
 kinds["bb4b15b588f974fd"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/belt_fed_grenade_launcher_backpack/belt_fed_grenade_launcher_backpack"]="PACK";item_names["bb4b15b588f974fd"]="BELT FED GRENADE LAUNCHER BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/belt_fed_grenade_launcher_backpack/belt_fed_grenade_launcher_backpack"]="BELT FED GRENADE LAUNCHER BACKPACK"
 item_gear["bb4b15b588f974fd"]=true;item_gear["content/fac_helldivers/equipment/backpacks/belt_fed_grenade_launcher_backpack/belt_fed_grenade_launcher_backpack"]=true
 kinds["bffcb4cd971a8eda"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/drone_gas_projector_backpack/drone_gas_projector_backpack"]="PACK";item_names["bffcb4cd971a8eda"]="DRONE GAS PROJECTOR BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/drone_gas_projector_backpack/drone_gas_projector_backpack"]="DRONE GAS PROJECTOR BACKPACK"
 item_gear["bffcb4cd971a8eda"]=true;item_gear["content/fac_helldivers/equipment/backpacks/drone_gas_projector_backpack/drone_gas_projector_backpack"]=true
 kinds["c28da712b12e3dfa"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/guard_dog_stun_backpack/guard_dog_stun_backpack"]="PACK";item_names["c28da712b12e3dfa"]="GUARD DOG STUN BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/guard_dog_stun_backpack/guard_dog_stun_backpack"]="GUARD DOG STUN BACKPACK"
 item_gear["c28da712b12e3dfa"]=true;item_gear["content/fac_helldivers/equipment/backpacks/guard_dog_stun_backpack/guard_dog_stun_backpack"]=true
 kinds["cc786f6491fe7e65"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast"]="WEAPON";item_names["cc786f6491fe7e65"]="FAF MISSILE LAUNCHER HELGHAST";item_names["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast"]="FAF MISSILE LAUNCHER HELGHAST"
 item_gear["cc786f6491fe7e65"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast"]=true
 kinds["d54b9505c0f72873"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/laser_cannon/laser_cannon"]="WEAPON";item_names["d54b9505c0f72873"]="LAS-98 LASER CANNON";item_names["content/fac_helldivers/equipment/support_weapons/laser_cannon/laser_cannon"]="LAS-98 LASER CANNON"
 item_gear["d54b9505c0f72873"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/laser_cannon/laser_cannon"]=true
 kinds["e60ae045e0090f4c"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/automatic_cannon_backpack/automatic_cannon_backpack"]="PACK";item_names["e60ae045e0090f4c"]="AUTOCANNON BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/automatic_cannon_backpack/automatic_cannon_backpack"]="AUTOCANNON BACKPACK"
 item_gear["e60ae045e0090f4c"]=true;item_gear["content/fac_helldivers/equipment/backpacks/automatic_cannon_backpack/automatic_cannon_backpack"]=true
 kinds["e75cd68e858a12ac"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/air_burst_rocket_backpack/air_burst_rocket_backpack"]="PACK";item_names["e75cd68e858a12ac"]="AIRBURST ROCKET BACKPACK";item_names["content/fac_helldivers/equipment/backpacks/air_burst_rocket_backpack/air_burst_rocket_backpack"]="AIRBURST ROCKET BACKPACK"
 item_gear["e75cd68e858a12ac"]=true;item_gear["content/fac_helldivers/equipment/backpacks/air_burst_rocket_backpack/air_burst_rocket_backpack"]=true
 kinds["e8d5f49ad7780e54"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/plasma_blaster/plasma_blaster"]="WEAPON";item_names["e8d5f49ad7780e54"]="PLASMA BLASTER";item_names["content/fac_helldivers/equipment/support_weapons/plasma_blaster/plasma_blaster"]="PLASMA BLASTER"
 item_gear["e8d5f49ad7780e54"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/plasma_blaster/plasma_blaster"]=true
 kinds["f5c67aed5cb5aca0"]="PACK";kinds["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_mk2/ballistic_shield_backpack_mk2"]="PACK";item_names["f5c67aed5cb5aca0"]="BALLISTIC SHIELD BACKPACK MK2";item_names["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_mk2/ballistic_shield_backpack_mk2"]="BALLISTIC SHIELD BACKPACK MK2"
 item_gear["f5c67aed5cb5aca0"]=true;item_gear["content/fac_helldivers/equipment/backpacks/ballistic_shield_backpack_mk2/ballistic_shield_backpack_mk2"]=true
 kinds["fe3b29b2cfa63f9b"]="WEAPON";kinds["content/fac_helldivers/equipment/support_weapons/grenade_launcher_tactical/grenade_launcher_tactical"]="WEAPON";item_names["fe3b29b2cfa63f9b"]="GRENADE LAUNCHER TACTICAL";item_names["content/fac_helldivers/equipment/support_weapons/grenade_launcher_tactical/grenade_launcher_tactical"]="GRENADE LAUNCHER TACTICAL"
 item_gear["fe3b29b2cfa63f9b"]=true;item_gear["content/fac_helldivers/equipment/support_weapons/grenade_launcher_tactical/grenade_launcher_tactical"]=true
 kinds["a2414ed6e129c19f"]="SAMPLE";kinds["content/env_illuminate/samples/illuminate_enemy_sample_01"]="SAMPLE";item_names["a2414ed6e129c19f"]="SAMPLE";item_names["content/env_illuminate/samples/illuminate_enemy_sample_01"]="SAMPLE"
 kinds["700e9500e95541bf"]="SAMPLE";kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="SAMPLE";item_names["700e9500e95541bf"]="SAMPLE";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="SAMPLE"
 kinds["9e7543664e9d07c4"]="SAMPLE";kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="SAMPLE";item_names["9e7543664e9d07c4"]="SAMPLE";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="SAMPLE"
 kinds["4423c6d65edaa8ea"]="SAMPLE";kinds["content/env_shared_desert/assets/samples/mineral_sample_pickup_01"]="SAMPLE";item_names["4423c6d65edaa8ea"]="SAMPLE";item_names["content/env_shared_desert/assets/samples/mineral_sample_pickup_01"]="SAMPLE"
 kinds["8208ea6cb095be54"]="SAMPLE";kinds["content/env_shared_desert/assets/samples/mineral_sample_01"]="SAMPLE";item_names["8208ea6cb095be54"]="SAMPLE";item_names["content/env_shared_desert/assets/samples/mineral_sample_01"]="SAMPLE"
 kinds["294eda665270ac42"]="SAMPLE";kinds["content/env_super_earth/samples/research_bio_sample_01"]="SAMPLE";item_names["294eda665270ac42"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/research_bio_sample_01"]="SUPER SAMPLE"
 kinds["5016ee397fdcfb6c"]="SAMPLE";kinds["content/env_bugs/assets/samples/bug_sample_01"]="SAMPLE";item_names["5016ee397fdcfb6c"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_sample_01"]="SAMPLE"
 kinds["578703e92a36b752"]="SAMPLE";kinds["content/env_super_earth/samples/research_sample_pickup_01"]="SAMPLE";item_names["578703e92a36b752"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/research_sample_pickup_01"]="SUPER SAMPLE"
 kinds["b1b8aba96f2ceb7c"]="SAMPLE";kinds["content/env_bugs/assets/samples/bug_sample_pickup_01"]="SAMPLE";item_names["b1b8aba96f2ceb7c"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_sample_pickup_01"]="SAMPLE"
 kinds["d463836441cd0ba7"]="SAMPLE";kinds["content/env_bugs/assets/samples/bug_enemy_sample_01"]="SAMPLE";item_names["d463836441cd0ba7"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_enemy_sample_01"]="SAMPLE"
 kinds["1479c1e51a734baf"]="SAMPLE";kinds["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="SAMPLE";item_names["1479c1e51a734baf"]="SAMPLE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="SAMPLE"
 kinds["b4d6f2f83bde45a9"]="SAMPLE";kinds["content/env_shared_arctic/assets/samples/crystal_sample_01"]="SAMPLE";item_names["b4d6f2f83bde45a9"]="SAMPLE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_01"]="SAMPLE"
 kinds["15dcaadc11bf2113"]="SAMPLE";kinds["content/env_shared_forest/assets/samples/plant_sample_pickup_01"]="SAMPLE";item_names["15dcaadc11bf2113"]="SAMPLE";item_names["content/env_shared_forest/assets/samples/plant_sample_pickup_01"]="SAMPLE"
 kinds["86f3cb87d97942b4"]="SAMPLE";kinds["content/env_shared_forest/assets/samples/plant_sample_01"]="SAMPLE";item_names["86f3cb87d97942b4"]="SAMPLE";item_names["content/env_shared_forest/assets/samples/plant_sample_01"]="SAMPLE"
 kinds["2b5d3186ee3a4a84"]="SAMPLE";kinds["content/env_bugs/assets/samples/bug_egg_super_sample_01"]="SAMPLE";item_names["2b5d3186ee3a4a84"]="EGG";item_names["content/env_bugs/assets/samples/bug_egg_super_sample_01"]="EGG"
 kinds["769533b3827352b5"]="SAMPLE";kinds["content/env_bugs/assets/samples/bug_intel_sample_01"]="SAMPLE";item_names["769533b3827352b5"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_intel_sample_01"]="SAMPLE"
 kinds["cf1ad44dedd1f257"]="SAMPLE";kinds["content/env_super_earth/samples/research_artifact_sample_01"]="SAMPLE";item_names["cf1ad44dedd1f257"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/research_artifact_sample_01"]="SUPER SAMPLE"
 kinds["307e09e7698881ba"]="SAMPLE";kinds["content/env_super_earth/samples/research_sample_01"]="SAMPLE";item_names["307e09e7698881ba"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/research_sample_01"]="SUPER SAMPLE"
 kinds["4efcb7e844be9e93"]="SAMPLE";kinds["content/env_super_earth/samples/research_tech_sample_01"]="SAMPLE";item_names["4efcb7e844be9e93"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/research_tech_sample_01"]="SUPER SAMPLE"
 kinds["8379b174fa1fe9f0"]="SAMPLE";kinds["content/env_super_earth/samples/se_intel_sample_01"]="SAMPLE";item_names["8379b174fa1fe9f0"]="SUPER SAMPLE";item_names["content/env_super_earth/samples/se_intel_sample_01"]="SUPER SAMPLE"
 kinds["8c192707f20e5aed"]="SAMPLE";kinds["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_pickup_01"]="SAMPLE";item_names["8c192707f20e5aed"]="SAMPLE";item_names["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_pickup_01"]="SAMPLE"
 kinds["b39fcf5c73d5c383"]="SAMPLE";kinds["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_01"]="SAMPLE";item_names["b39fcf5c73d5c383"]="SAMPLE";item_names["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_01"]="SAMPLE"
 kinds["bd30758426ed2566"]="SAMPLE";kinds["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_01"]="SAMPLE";item_names["bd30758426ed2566"]="RARE SAMPLE";item_names["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_01"]="RARE SAMPLE"
 kinds["c5f01034c64868ea"]="SAMPLE";kinds["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_pickup_01"]="SAMPLE";item_names["c5f01034c64868ea"]="SAMPLE";item_names["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_pickup_01"]="SAMPLE"
 kinds["beb2a0f09e36bf72"]="SAMPLE";kinds["content/env_cyborg/samples/automaton_sample_01"]="SAMPLE";item_names["beb2a0f09e36bf72"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_sample_01"]="SAMPLE"
 kinds["c71c0c7b2e688b9b"]="SAMPLE";kinds["content/env_cyborg/samples/automaton_super_sample_01"]="SAMPLE";item_names["c71c0c7b2e688b9b"]="SUPER SAMPLE";item_names["content/env_cyborg/samples/automaton_super_sample_01"]="SUPER SAMPLE"
 kinds["cd0486d2baf5429e"]="SAMPLE";kinds["content/env_cyborg/samples/automaton_intel_sample_01"]="SAMPLE";item_names["cd0486d2baf5429e"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_intel_sample_01"]="SAMPLE"
 kinds["de2b96f43768d431"]="SAMPLE";kinds["content/env_cyborg/samples/automaton_sample_pickup_01"]="SAMPLE";item_names["de2b96f43768d431"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_sample_pickup_01"]="SAMPLE"
 kinds["e4eeb96023df6a99"]="SAMPLE";kinds["content/env_cyborg/samples/automaton_enemy_sample_01"]="SAMPLE";item_names["e4eeb96023df6a99"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_enemy_sample_01"]="SAMPLE"
 kinds["8f8b77eff73bbb0d"]="SAMPLE";kinds["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_pickup_01"]="SAMPLE";item_names["8f8b77eff73bbb0d"]="SAMPLE";item_names["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_pickup_01"]="SAMPLE"
 kinds["defe062c2567c23d"]="SAMPLE";kinds["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_01"]="SAMPLE";item_names["defe062c2567c23d"]="RARE SAMPLE";item_names["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_01"]="RARE SAMPLE"
 kinds["64b49b9d8a445266"]="SAMPLE";kinds["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="SAMPLE";item_names["64b49b9d8a445266"]="SAMPLE";item_names["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="SAMPLE"
 kinds["e8e8495123278aff"]="SAMPLE";kinds["content/env_shared/assets/samples/bio_sample_01/bio_sample_pickup_01"]="SAMPLE";item_names["e8e8495123278aff"]="SAMPLE";item_names["content/env_shared/assets/samples/bio_sample_01/bio_sample_pickup_01"]="SAMPLE"
 kinds["ad972a2e815a49aa"]="SAMPLE";kinds["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="SAMPLE";item_names["ad972a2e815a49aa"]="SAMPLE";item_names["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="SAMPLE"
 kinds["c73406df5c330fcd"]="SAMPLE";kinds["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_sample_pickup_01"]="SAMPLE";item_names["c73406df5c330fcd"]="SAMPLE";item_names["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_sample_pickup_01"]="SAMPLE"
 kinds["9d4935fa69b6b41a"]="SAMPLE";kinds["content/env_shared/assets/samples/super_uranium/super_uranium_sample_01"]="SAMPLE";item_names["9d4935fa69b6b41a"]="SUPER SAMPLE";item_names["content/env_shared/assets/samples/super_uranium/super_uranium_sample_01"]="SUPER SAMPLE"
 kinds["319388d1d8acb8f3"]="TERMINAL";kinds["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]="TERMINAL";item_names["319388d1d8acb8f3"]="TERMINAL";item_names["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]="TERMINAL"
 item_heights["319388d1d8acb8f3"]=1;item_heights["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]=1
 kinds["a09a19371fecd6a3"]="TERMINAL";kinds["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]="TERMINAL";item_names["a09a19371fecd6a3"]="TERMINAL";item_names["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]="TERMINAL"
 item_heights["a09a19371fecd6a3"]=1;item_heights["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]=1
 kinds["c066dcfaa61e740c"]="TERMINAL";kinds["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]="TERMINAL";item_names["c066dcfaa61e740c"]="TERMINAL";item_names["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]="TERMINAL"
 item_heights["c066dcfaa61e740c"]=1;item_heights["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]=1
 kinds["7e4876d0dbf9c981"]="TERMINAL";kinds["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]="TERMINAL";item_names["7e4876d0dbf9c981"]="TERMINAL";item_names["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]="TERMINAL"
 item_heights["7e4876d0dbf9c981"]=1;item_heights["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]=1
 kinds["d6a1019cf530fa1d"]="TERMINAL";kinds["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_tower_terminal"]="TERMINAL";item_names["d6a1019cf530fa1d"]="TERMINAL";item_names["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_tower_terminal"]="TERMINAL"
 item_heights["d6a1019cf530fa1d"]=1;item_heights["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_tower_terminal"]=1
 kinds["075e642e563781d0"]="TERMINAL";kinds["content/objectives/obj_common/colony_relay/colony_relay_04/objective_colony_relay_terminal"]="TERMINAL";item_names["075e642e563781d0"]="TERMINAL";item_names["content/objectives/obj_common/colony_relay/colony_relay_04/objective_colony_relay_terminal"]="TERMINAL"
 item_heights["075e642e563781d0"]=1;item_heights["content/objectives/obj_common/colony_relay/colony_relay_04/objective_colony_relay_terminal"]=1
 kinds["b7c9c0d0c39aa349"]="TERMINAL";kinds["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]="TERMINAL";item_names["b7c9c0d0c39aa349"]="TERMINAL";item_names["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]="TERMINAL"
 item_heights["b7c9c0d0c39aa349"]=1;item_heights["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]=1
 kinds["f8742abe9061fb16"]="TERMINAL";kinds["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]="TERMINAL";item_names["f8742abe9061fb16"]="TERMINAL";item_names["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]="TERMINAL"
 item_heights["f8742abe9061fb16"]=1;item_heights["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]=1
 kinds["e41334adbeaf0d12"]="TERMINAL";kinds["content/objectives/obj_common/gen_radar_terminal"]="TERMINAL";item_names["e41334adbeaf0d12"]="RADAR TERMINAL";item_names["content/objectives/obj_common/gen_radar_terminal"]="RADAR TERMINAL"
 item_heights["e41334adbeaf0d12"]=1;item_heights["content/objectives/obj_common/gen_radar_terminal"]=1
 kinds["9a6a60cf4bad9fa5"]="TERMINAL";kinds["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]="TERMINAL";item_names["9a6a60cf4bad9fa5"]="TERMINAL";item_names["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]="TERMINAL"
 item_heights["9a6a60cf4bad9fa5"]=1;item_heights["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]=1
 kinds["badba9174caee9ff"]="TERMINAL";kinds["content/objectives/obj_common/icbm_silo/icbm_terminal"]="TERMINAL";item_names["badba9174caee9ff"]="ICBM TERMINAL";item_names["content/objectives/obj_common/icbm_silo/icbm_terminal"]="ICBM TERMINAL"
 item_heights["badba9174caee9ff"]=1;item_heights["content/objectives/obj_common/icbm_silo/icbm_terminal"]=1
 kinds["6845b56d77e61b9f"]="TERMINAL";kinds["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]="TERMINAL";item_names["6845b56d77e61b9f"]="TERMINAL";item_names["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]="TERMINAL"
 item_heights["6845b56d77e61b9f"]=1;item_heights["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]=1
 kinds["54b66a0d35fdf785"]="TERMINAL";kinds["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]="TERMINAL";item_names["54b66a0d35fdf785"]="OIL TERMINAL";item_names["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]="OIL TERMINAL"
 item_heights["54b66a0d35fdf785"]=1;item_heights["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]=1
 kinds["def983c174b8e083"]="TERMINAL";kinds["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]="TERMINAL";item_names["def983c174b8e083"]="OIL TERMINAL";item_names["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]="OIL TERMINAL"
 item_heights["def983c174b8e083"]=1;item_heights["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]=1
 kinds["2b581bbb45da1225"]="TERMINAL";kinds["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]="TERMINAL";item_names["2b581bbb45da1225"]="OIL TERMINAL";item_names["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]="OIL TERMINAL"
 item_heights["2b581bbb45da1225"]=1;item_heights["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]=1
 kinds["12cb16626acd340d"]="TERMINAL";kinds["content/objectives/obj_common/oil_pump/objective_oil_pickup_terminal"]="TERMINAL";item_names["12cb16626acd340d"]="OIL TERMINAL";item_names["content/objectives/obj_common/oil_pump/objective_oil_pickup_terminal"]="OIL TERMINAL"
 item_heights["12cb16626acd340d"]=1;item_heights["content/objectives/obj_common/oil_pump/objective_oil_pickup_terminal"]=1
 kinds["9b75a86003c2a1f4"]="TERMINAL";kinds["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]="TERMINAL";item_names["9b75a86003c2a1f4"]="OIL TERMINAL";item_names["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]="OIL TERMINAL"
 item_heights["9b75a86003c2a1f4"]=1;item_heights["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]=1
 kinds["542a14ba4d755f4e"]="TERMINAL";kinds["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]="TERMINAL";item_names["542a14ba4d755f4e"]="RADAR TERMINAL";item_names["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]="RADAR TERMINAL"
 item_heights["542a14ba4d755f4e"]=1;item_heights["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]=1
 kinds["d86b3f92dd4aaedc"]="TERMINAL";kinds["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]="TERMINAL";item_names["d86b3f92dd4aaedc"]="REFUELING TERMINAL";item_names["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]="REFUELING TERMINAL"
 item_heights["d86b3f92dd4aaedc"]=1;item_heights["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]=1
 kinds["d564f4e9e3a98599"]="TERMINAL";kinds["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]="TERMINAL";item_names["d564f4e9e3a98599"]="REFUELING TERMINAL";item_names["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]="REFUELING TERMINAL"
 item_heights["d564f4e9e3a98599"]=1;item_heights["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]=1
 kinds["ba80e8d1331d8489"]="TERMINAL";kinds["content/objectives/obj_common/restore_power/restore_power_terminal"]="TERMINAL";item_names["ba80e8d1331d8489"]="POWER TERMINAL";item_names["content/objectives/obj_common/restore_power/restore_power_terminal"]="POWER TERMINAL"
 item_heights["ba80e8d1331d8489"]=1;item_heights["content/objectives/obj_common/restore_power/restore_power_terminal"]=1
 kinds["f1c4856cc0eaf603"]="TERMINAL";kinds["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]="TERMINAL";item_names["f1c4856cc0eaf603"]="SAM SITE TERMINAL";item_names["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]="SAM SITE TERMINAL"
 item_heights["f1c4856cc0eaf603"]=1;item_heights["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]=1
 kinds["c2f0cc038e724374"]="TERMINAL";kinds["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]="TERMINAL";item_names["c2f0cc038e724374"]="ARTILLERY TERMINAL";item_names["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]="ARTILLERY TERMINAL"
 item_heights["c2f0cc038e724374"]=1;item_heights["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]=1
 kinds["927f0eb8d641607d"]="TERMINAL";kinds["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]="TERMINAL";item_names["927f0eb8d641607d"]="TERMINAL";item_names["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]="TERMINAL"
 item_heights["927f0eb8d641607d"]=1;item_heights["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]=1
 kinds["12447e81db664a05"]="TERMINAL";kinds["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]="TERMINAL";item_names["12447e81db664a05"]="TERMINAL";item_names["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]="TERMINAL"
 item_heights["12447e81db664a05"]=1;item_heights["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]=1
 kinds["eecb5c13ae48637b"]="TERMINAL";kinds["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]="TERMINAL";item_names["eecb5c13ae48637b"]="DATA UPLOAD TERMINAL";item_names["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]="DATA UPLOAD TERMINAL"
 item_heights["eecb5c13ae48637b"]=1;item_heights["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]=1
 kinds["16d7ba33ed511664"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]="TERMINAL";item_names["16d7ba33ed511664"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]="TERMINAL"
 item_heights["16d7ba33ed511664"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]=1
 kinds["973a2984f0ca6a30"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]="TERMINAL";item_names["973a2984f0ca6a30"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]="TERMINAL"
 item_heights["973a2984f0ca6a30"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]=1
 kinds["162256bd224f6265"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]="TERMINAL";item_names["162256bd224f6265"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]="TERMINAL"
 item_heights["162256bd224f6265"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]=1
 kinds["8504aad5d6404d79"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_generic_objective_terminal/cy_objective_terminal"]="TERMINAL";item_names["8504aad5d6404d79"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_generic_objective_terminal/cy_objective_terminal"]="TERMINAL"
 item_heights["8504aad5d6404d79"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_generic_objective_terminal/cy_objective_terminal"]=1
 kinds["01a88312c8889d5f"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]="TERMINAL";item_names["01a88312c8889d5f"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]="TERMINAL"
 item_heights["01a88312c8889d5f"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]=1
 kinds["346c42fd9c915904"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]="TERMINAL";item_names["346c42fd9c915904"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]="TERMINAL"
 item_heights["346c42fd9c915904"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]=1
 kinds["bd20741e0225bd33"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]="TERMINAL";item_names["bd20741e0225bd33"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]="TERMINAL"
 item_heights["bd20741e0225bd33"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]=1
 kinds["b44f8d33e16202fb"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]="TERMINAL";item_names["b44f8d33e16202fb"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]="TERMINAL"
 item_heights["b44f8d33e16202fb"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]=1
 kinds["913b7d337e61ee4c"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]="TERMINAL";item_names["913b7d337e61ee4c"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]="TERMINAL"
 item_heights["913b7d337e61ee4c"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]=1
 kinds["68bfac3c8a03bb83"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]="TERMINAL";item_names["68bfac3c8a03bb83"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]="TERMINAL"
 item_heights["68bfac3c8a03bb83"]=1;item_heights["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]=1
 kinds["d3ceb59066593fbd"]="TERMINAL";kinds["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]="TERMINAL";item_names["d3ceb59066593fbd"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]="TERMINAL"
 item_heights["d3ceb59066593fbd"]=1;item_heights["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]=1
 kinds["1a3b52a4d3f166f7"]="TERMINAL";kinds["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]="TERMINAL";item_names["1a3b52a4d3f166f7"]="TERMINAL";item_names["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]="TERMINAL"
 item_heights["1a3b52a4d3f166f7"]=1;item_heights["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]=1
 kinds["619fe0bc340913b8"]="TERMINAL";kinds["content/env_super_earth/tutorial/sprint_room_terminal_01/sprint_room_terminal_01"]="TERMINAL";item_names["619fe0bc340913b8"]="TERMINAL";item_names["content/env_super_earth/tutorial/sprint_room_terminal_01/sprint_room_terminal_01"]="TERMINAL"
 item_heights["619fe0bc340913b8"]=1;item_heights["content/env_super_earth/tutorial/sprint_room_terminal_01/sprint_room_terminal_01"]=1
 kinds["content/env_illuminate/samples/illuminate_enemy_sample_01"]="SAMPLE";item_names["content/env_illuminate/samples/illuminate_enemy_sample_01"]="SAMPLE";item_heights["content/env_illuminate/samples/illuminate_enemy_sample_01"]=0.25
 kinds["a2414ed6e129c19f"]="SAMPLE";item_names["a2414ed6e129c19f"]="SAMPLE";item_heights["a2414ed6e129c19f"]=0.25
 kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="SAMPLE";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]=0.25
 kinds["700e9500e95541bf"]="SAMPLE";item_names["700e9500e95541bf"]="SAMPLE";item_heights["700e9500e95541bf"]=0.25
 kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="SAMPLE";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]=0.25
 kinds["9e7543664e9d07c4"]="SAMPLE";item_names["9e7543664e9d07c4"]="SAMPLE";item_heights["9e7543664e9d07c4"]=0.25
 kinds["content/env_shared_desert/assets/samples/mineral_sample_pickup_01"]="SAMPLE";item_names["content/env_shared_desert/assets/samples/mineral_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared_desert/assets/samples/mineral_sample_pickup_01"]=0.25
 kinds["4423c6d65edaa8ea"]="SAMPLE";item_names["4423c6d65edaa8ea"]="SAMPLE";item_heights["4423c6d65edaa8ea"]=0.25
 kinds["content/env_shared_desert/assets/samples/mineral_sample_01"]="SAMPLE";item_names["content/env_shared_desert/assets/samples/mineral_sample_01"]="SAMPLE";item_heights["content/env_shared_desert/assets/samples/mineral_sample_01"]=0.25
 kinds["8208ea6cb095be54"]="SAMPLE";item_names["8208ea6cb095be54"]="SAMPLE";item_heights["8208ea6cb095be54"]=0.25
 kinds["content/env_super_earth/samples/research_bio_sample_01"]="COMMON";item_names["content/env_super_earth/samples/research_bio_sample_01"]="COMMON SAMPLE";item_heights["content/env_super_earth/samples/research_bio_sample_01"]=0.25
 kinds["294eda665270ac42"]="COMMON";item_names["294eda665270ac42"]="COMMON SAMPLE";item_heights["294eda665270ac42"]=0.25
 kinds["content/env_bugs/assets/samples/bug_sample_01"]="COMMON";item_names["content/env_bugs/assets/samples/bug_sample_01"]="COMMON SAMPLE";item_heights["content/env_bugs/assets/samples/bug_sample_01"]=0.25
 kinds["5016ee397fdcfb6c"]="COMMON";item_names["5016ee397fdcfb6c"]="COMMON SAMPLE";item_heights["5016ee397fdcfb6c"]=0.25
 kinds["content/env_super_earth/samples/research_sample_pickup_01"]="COMMON";item_names["content/env_super_earth/samples/research_sample_pickup_01"]="COMMON SAMPLE";item_heights["content/env_super_earth/samples/research_sample_pickup_01"]=0.25
 kinds["578703e92a36b752"]="COMMON";item_names["578703e92a36b752"]="COMMON SAMPLE";item_heights["578703e92a36b752"]=0.25
 kinds["content/env_bugs/assets/samples/bug_sample_pickup_01"]="COMMON";item_names["content/env_bugs/assets/samples/bug_sample_pickup_01"]="COMMON SAMPLE";item_heights["content/env_bugs/assets/samples/bug_sample_pickup_01"]=0.25
 kinds["b1b8aba96f2ceb7c"]="COMMON";item_names["b1b8aba96f2ceb7c"]="COMMON SAMPLE";item_heights["b1b8aba96f2ceb7c"]=0.25
 kinds["content/env_bugs/assets/samples/bug_enemy_sample_01"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_enemy_sample_01"]="SAMPLE";item_heights["content/env_bugs/assets/samples/bug_enemy_sample_01"]=0.25
 kinds["d463836441cd0ba7"]="SAMPLE";item_names["d463836441cd0ba7"]="SAMPLE";item_heights["d463836441cd0ba7"]=0.25
 kinds["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="SAMPLE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]=0.25
 kinds["1479c1e51a734baf"]="SAMPLE";item_names["1479c1e51a734baf"]="SAMPLE";item_heights["1479c1e51a734baf"]=0.25
 kinds["content/env_shared_arctic/assets/samples/crystal_sample_01"]="SAMPLE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_01"]="SAMPLE";item_heights["content/env_shared_arctic/assets/samples/crystal_sample_01"]=0.25
 kinds["b4d6f2f83bde45a9"]="SAMPLE";item_names["b4d6f2f83bde45a9"]="SAMPLE";item_heights["b4d6f2f83bde45a9"]=0.25
 kinds["content/env_shared_forest/assets/samples/plant_sample_pickup_01"]="SAMPLE";item_names["content/env_shared_forest/assets/samples/plant_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared_forest/assets/samples/plant_sample_pickup_01"]=0.25
 kinds["15dcaadc11bf2113"]="SAMPLE";item_names["15dcaadc11bf2113"]="SAMPLE";item_heights["15dcaadc11bf2113"]=0.25
 kinds["content/env_shared_forest/assets/samples/plant_sample_01"]="SAMPLE";item_names["content/env_shared_forest/assets/samples/plant_sample_01"]="SAMPLE";item_heights["content/env_shared_forest/assets/samples/plant_sample_01"]=0.25
 kinds["86f3cb87d97942b4"]="SAMPLE";item_names["86f3cb87d97942b4"]="SAMPLE";item_heights["86f3cb87d97942b4"]=0.25
 kinds["content/env_bugs/assets/samples/bug_egg_super_sample_01"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_egg_super_sample_01"]="EGG";item_heights["content/env_bugs/assets/samples/bug_egg_super_sample_01"]=0.25
 kinds["2b5d3186ee3a4a84"]="SAMPLE";item_names["2b5d3186ee3a4a84"]="EGG";item_heights["2b5d3186ee3a4a84"]=0.25
 kinds["content/env_bugs/assets/samples/bug_intel_sample_01"]="SAMPLE";item_names["content/env_bugs/assets/samples/bug_intel_sample_01"]="SAMPLE";item_heights["content/env_bugs/assets/samples/bug_intel_sample_01"]=0.25
 kinds["769533b3827352b5"]="SAMPLE";item_names["769533b3827352b5"]="SAMPLE";item_heights["769533b3827352b5"]=0.25
 kinds["content/env_super_earth/samples/research_artifact_sample_01"]="COMMON";item_names["content/env_super_earth/samples/research_artifact_sample_01"]="COMMON SAMPLE";item_heights["content/env_super_earth/samples/research_artifact_sample_01"]=0.25
 kinds["cf1ad44dedd1f257"]="COMMON";item_names["cf1ad44dedd1f257"]="COMMON SAMPLE";item_heights["cf1ad44dedd1f257"]=0.25
 kinds["content/env_super_earth/samples/research_sample_01"]="COMMON";item_names["content/env_super_earth/samples/research_sample_01"]="COMMON SAMPLE";item_heights["content/env_super_earth/samples/research_sample_01"]=0.25
 kinds["307e09e7698881ba"]="COMMON";item_names["307e09e7698881ba"]="COMMON SAMPLE";item_heights["307e09e7698881ba"]=0.25
 kinds["content/env_super_earth/samples/research_tech_sample_01"]="COMMON";item_names["content/env_super_earth/samples/research_tech_sample_01"]="COMMON SAMPLE";item_heights["content/env_super_earth/samples/research_tech_sample_01"]=0.25
 kinds["4efcb7e844be9e93"]="COMMON";item_names["4efcb7e844be9e93"]="COMMON SAMPLE";item_heights["4efcb7e844be9e93"]=0.25
 kinds["content/env_super_earth/samples/se_intel_sample_01"]="SAMPLE";item_names["content/env_super_earth/samples/se_intel_sample_01"]="SAMPLE";item_heights["content/env_super_earth/samples/se_intel_sample_01"]=0.25
 kinds["8379b174fa1fe9f0"]="SAMPLE";item_names["8379b174fa1fe9f0"]="SAMPLE";item_heights["8379b174fa1fe9f0"]=0.25
 kinds["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_pickup_01"]="COMMON";item_names["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_pickup_01"]="COMMON SAMPLE";item_heights["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_pickup_01"]=0.25
 kinds["8c192707f20e5aed"]="COMMON";item_names["8c192707f20e5aed"]="COMMON SAMPLE";item_heights["8c192707f20e5aed"]=0.25
 kinds["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_01"]="COMMON";item_names["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_01"]="COMMON SAMPLE";item_heights["content/env_shared/assets/samples/artifact_sample_01/artifact_sample_01"]=0.25
 kinds["b39fcf5c73d5c383"]="COMMON";item_names["b39fcf5c73d5c383"]="COMMON SAMPLE";item_heights["b39fcf5c73d5c383"]=0.25
 kinds["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_01"]="RARE";item_names["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_01"]="RARE SAMPLE";item_heights["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_01"]=0.25
 kinds["bd30758426ed2566"]="RARE";item_names["bd30758426ed2566"]="RARE SAMPLE";item_heights["bd30758426ed2566"]=0.25
 kinds["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_pickup_01"]="RARE";item_names["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_pickup_01"]="RARE SAMPLE";item_heights["content/env_shared/assets/samples/blacksaffron_sample_01/blacksaffron_sample_pickup_01"]=0.25
 kinds["c5f01034c64868ea"]="RARE";item_names["c5f01034c64868ea"]="RARE SAMPLE";item_heights["c5f01034c64868ea"]=0.25
 kinds["content/env_cyborg/samples/automaton_sample_01"]="COMMON";item_names["content/env_cyborg/samples/automaton_sample_01"]="COMMON SAMPLE";item_heights["content/env_cyborg/samples/automaton_sample_01"]=0.25
 kinds["beb2a0f09e36bf72"]="COMMON";item_names["beb2a0f09e36bf72"]="COMMON SAMPLE";item_heights["beb2a0f09e36bf72"]=0.25
 kinds["content/env_cyborg/samples/automaton_super_sample_01"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_super_sample_01"]="SAMPLE";item_heights["content/env_cyborg/samples/automaton_super_sample_01"]=0.25
 kinds["c71c0c7b2e688b9b"]="SAMPLE";item_names["c71c0c7b2e688b9b"]="SAMPLE";item_heights["c71c0c7b2e688b9b"]=0.25
 kinds["content/env_cyborg/samples/automaton_intel_sample_01"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_intel_sample_01"]="SAMPLE";item_heights["content/env_cyborg/samples/automaton_intel_sample_01"]=0.25
 kinds["cd0486d2baf5429e"]="SAMPLE";item_names["cd0486d2baf5429e"]="SAMPLE";item_heights["cd0486d2baf5429e"]=0.25
 kinds["content/env_cyborg/samples/automaton_sample_pickup_01"]="COMMON";item_names["content/env_cyborg/samples/automaton_sample_pickup_01"]="COMMON SAMPLE";item_heights["content/env_cyborg/samples/automaton_sample_pickup_01"]=0.25
 kinds["de2b96f43768d431"]="COMMON";item_names["de2b96f43768d431"]="COMMON SAMPLE";item_heights["de2b96f43768d431"]=0.25
 kinds["content/env_cyborg/samples/automaton_enemy_sample_01"]="SAMPLE";item_names["content/env_cyborg/samples/automaton_enemy_sample_01"]="SAMPLE";item_heights["content/env_cyborg/samples/automaton_enemy_sample_01"]=0.25
 kinds["e4eeb96023df6a99"]="SAMPLE";item_names["e4eeb96023df6a99"]="SAMPLE";item_heights["e4eeb96023df6a99"]=0.25
 kinds["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_pickup_01"]="RARE";item_names["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_pickup_01"]="RARE SAMPLE";item_heights["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_pickup_01"]=0.25
 kinds["8f8b77eff73bbb0d"]="RARE";item_names["8f8b77eff73bbb0d"]="RARE SAMPLE";item_heights["8f8b77eff73bbb0d"]=0.25
 kinds["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_01"]="RARE";item_names["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_01"]="RARE SAMPLE";item_heights["content/env_shared/assets/samples/legendarium_sample_01/legendarium_sample_01"]=0.25
 kinds["defe062c2567c23d"]="RARE";item_names["defe062c2567c23d"]="RARE SAMPLE";item_heights["defe062c2567c23d"]=0.25
 kinds["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="SAMPLE";item_names["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]=0.25
 kinds["64b49b9d8a445266"]="SAMPLE";item_names["64b49b9d8a445266"]="SAMPLE";item_heights["64b49b9d8a445266"]=0.25
 kinds["content/env_shared/assets/samples/bio_sample_01/bio_sample_pickup_01"]="SAMPLE";item_names["content/env_shared/assets/samples/bio_sample_01/bio_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/bio_sample_01/bio_sample_pickup_01"]=0.25
 kinds["e8e8495123278aff"]="SAMPLE";item_names["e8e8495123278aff"]="SAMPLE";item_heights["e8e8495123278aff"]=0.25
 kinds["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="SAMPLE";item_names["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]=0.25
 kinds["ad972a2e815a49aa"]="SAMPLE";item_names["ad972a2e815a49aa"]="SAMPLE";item_heights["ad972a2e815a49aa"]=0.25
 kinds["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_sample_pickup_01"]="SAMPLE";item_names["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_sample_pickup_01"]="SAMPLE";item_heights["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_sample_pickup_01"]=0.25
 kinds["c73406df5c330fcd"]="SAMPLE";item_names["c73406df5c330fcd"]="SAMPLE";item_heights["c73406df5c330fcd"]=0.25
 kinds["content/env_shared/assets/samples/super_uranium/super_uranium_sample_01"]="SUPER";item_names["content/env_shared/assets/samples/super_uranium/super_uranium_sample_01"]="SUPER SAMPLE";item_heights["content/env_shared/assets/samples/super_uranium/super_uranium_sample_01"]=0.25
 kinds["9d4935fa69b6b41a"]="SUPER";item_names["9d4935fa69b6b41a"]="SUPER SAMPLE";item_heights["9d4935fa69b6b41a"]=0.25
 kinds["content/env_ship/generic/galactic_campaign_interact_point/galactic_campaign_interact_point"]="TERMINAL";item_names["content/env_ship/generic/galactic_campaign_interact_point/galactic_campaign_interact_point"]="GALACTIC WAR";item_heights["content/env_ship/generic/galactic_campaign_interact_point/galactic_campaign_interact_point"]=0.15
 kinds["2acb27102212ae91"]="TERMINAL";item_names["2acb27102212ae91"]="GALACTIC WAR";item_heights["2acb27102212ae91"]=0.15
 kinds["content/objectives/obj_common/gen_radar_terminal"]="TERMINAL";item_names["content/objectives/obj_common/gen_radar_terminal"]="LIDAR TERMINAL";item_heights["content/objectives/obj_common/gen_radar_terminal"]=1
 kinds["e41334adbeaf0d12"]="TERMINAL";item_names["e41334adbeaf0d12"]="LIDAR TERMINAL";item_heights["e41334adbeaf0d12"]=1
 kinds["content/env_super_earth/military_base/utilities/radar_wagon_button"]="TERMINAL";item_names["content/env_super_earth/military_base/utilities/radar_wagon_button"]="TOWER CONTROL";item_heights["content/env_super_earth/military_base/utilities/radar_wagon_button"]=0.25
 kinds["b9aaae21ad68b51c"]="TERMINAL";item_names["b9aaae21ad68b51c"]="TOWER CONTROL";item_heights["b9aaae21ad68b51c"]=0.25
 kinds["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_antenna_crank_01"]="TERMINAL";item_names["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_antenna_crank_01"]="ANTENNA CONTROL";item_heights["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_antenna_crank_01"]=0.25
 kinds["ea014a7f47052935"]="TERMINAL";item_names["ea014a7f47052935"]="ANTENNA CONTROL";item_heights["ea014a7f47052935"]=0.25
 kinds["b4d6f2f83bde45a9"]="RARE";item_names["b4d6f2f83bde45a9"]="RARE SAMPLE"
 kinds["1479c1e51a734baf"]="RARE";item_names["1479c1e51a734baf"]="RARE SAMPLE"
 kinds["content/env_shared_arctic/assets/samples/crystal_sample_01"]="RARE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_01"]="RARE SAMPLE"
 kinds["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="RARE";item_names["content/env_shared_arctic/assets/samples/crystal_sample_pickup_01"]="RARE SAMPLE"
 kinds["a9936cbe561e8180"]="CONTAINER";item_names["a9936cbe561e8180"]="SAMPLE CONTAINER"
 item_gear["a9936cbe561e8180"]=true
 -- Captured crystal AD972A2E; exact SEAF shell resources only, excluding scenery.
 kinds["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="RARE";item_names["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]="RARE SAMPLE";item_gear["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]=false;item_heights["content/env_shared/assets/samples/crystalized_e710_sample_01/crystalized_e710_sample_01"]=0.25
 kinds["ad972a2e815a49aa"]="RARE";item_names["ad972a2e815a49aa"]="RARE SAMPLE";item_gear["ad972a2e815a49aa"]=false;item_heights["ad972a2e815a49aa"]=0.25
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_regular"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_regular"]="EXPLOSIVE SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_regular"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_regular"]=0.5
 kinds["677f2a846800309a"]="OTHER";item_names["677f2a846800309a"]="EXPLOSIVE SHELL";item_gear["677f2a846800309a"]=true;item_heights["677f2a846800309a"]=0.5
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_high_yield"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_high_yield"]="HIGH-YIELD EXPLOSIVE SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_high_yield"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_high_yield"]=0.5
 kinds["c97a2e50e33a33a9"]="OTHER";item_names["c97a2e50e33a33a9"]="HIGH-YIELD EXPLOSIVE SHELL";item_gear["c97a2e50e33a33a9"]=true;item_heights["c97a2e50e33a33a9"]=0.5
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_mini_nuke"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_mini_nuke"]="MINI-NUKE SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_mini_nuke"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_mini_nuke"]=0.5
 kinds["2553aec0eb6547ee"]="OTHER";item_names["2553aec0eb6547ee"]="MINI-NUKE SHELL";item_gear["2553aec0eb6547ee"]=true;item_heights["2553aec0eb6547ee"]=0.5
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_napalm"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_napalm"]="NAPALM SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_napalm"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_napalm"]=0.5
 kinds["58d1655e5a32c274"]="OTHER";item_names["58d1655e5a32c274"]="NAPALM SHELL";item_gear["58d1655e5a32c274"]=true;item_heights["58d1655e5a32c274"]=0.5
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_smoke"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_smoke"]="SMOKE SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_smoke"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_smoke"]=0.5
 kinds["54d1de83c7b4d84e"]="OTHER";item_names["54d1de83c7b4d84e"]="SMOKE SHELL";item_gear["54d1de83c7b4d84e"]=true;item_heights["54d1de83c7b4d84e"]=0.5
 kinds["content/objectives/obj_common/seaf_artillery/seaf_shell_static_field"]="OTHER";item_names["content/objectives/obj_common/seaf_artillery/seaf_shell_static_field"]="STATIC FIELD SHELL";item_gear["content/objectives/obj_common/seaf_artillery/seaf_shell_static_field"]=true;item_heights["content/objectives/obj_common/seaf_artillery/seaf_shell_static_field"]=0.5
 kinds["d8110093e04399e1"]="OTHER";item_names["d8110093e04399e1"]="STATIC FIELD SHELL";item_gear["d8110093e04399e1"]=true;item_heights["d8110093e04399e1"]=0.5
 -- Audited exact unit models: proximity hints, not proof of interaction availability.
 kinds["content/objectives/obj_common/black_box/black_box_01"]="OTHER";item_names["content/objectives/obj_common/black_box/black_box_01"]="BLACK BOX";item_gear["content/objectives/obj_common/black_box/black_box_01"]=true;item_heights["content/objectives/obj_common/black_box/black_box_01"]=0.25
 kinds["3de2415ea33b6897"]="OTHER";item_names["3de2415ea33b6897"]="BLACK BOX";item_gear["3de2415ea33b6897"]=true;item_heights["3de2415ea33b6897"]=0.25
 kinds["content/objectives/obj_common/briefcase/briefcase"]="OTHER";item_names["content/objectives/obj_common/briefcase/briefcase"]="BRIEFCASE";item_gear["content/objectives/obj_common/briefcase/briefcase"]=true;item_heights["content/objectives/obj_common/briefcase/briefcase"]=0.25
 kinds["90001feac563d6a1"]="OTHER";item_names["90001feac563d6a1"]="BRIEFCASE";item_gear["90001feac563d6a1"]=true;item_heights["90001feac563d6a1"]=0.25
 kinds["content/objectives/obj_common/carry_data/carry_data"]="OTHER";item_names["content/objectives/obj_common/carry_data/carry_data"]="DATA CASE";item_gear["content/objectives/obj_common/carry_data/carry_data"]=true;item_heights["content/objectives/obj_common/carry_data/carry_data"]=0.25
 kinds["f41432892465c5fd"]="OTHER";item_names["f41432892465c5fd"]="DATA CASE";item_gear["f41432892465c5fd"]=true;item_heights["f41432892465c5fd"]=0.25
 kinds["content/objectives/obj_common/carry_warhead/warhead_01"]="OTHER";item_names["content/objectives/obj_common/carry_warhead/warhead_01"]="WARHEAD";item_gear["content/objectives/obj_common/carry_warhead/warhead_01"]=true;item_heights["content/objectives/obj_common/carry_warhead/warhead_01"]=0.25
 kinds["705b0136a9a9d73a"]="OTHER";item_names["705b0136a9a9d73a"]="WARHEAD";item_gear["705b0136a9a9d73a"]=true;item_heights["705b0136a9a9d73a"]=0.25
 kinds["content/objectives/obj_common/generic_intel/generic_intel"]="OTHER";item_names["content/objectives/obj_common/generic_intel/generic_intel"]="INTEL";item_gear["content/objectives/obj_common/generic_intel/generic_intel"]=true;item_heights["content/objectives/obj_common/generic_intel/generic_intel"]=0.25
 kinds["f48e9dec9cc20d8a"]="OTHER";item_names["f48e9dec9cc20d8a"]="INTEL";item_gear["f48e9dec9cc20d8a"]=true;item_heights["f48e9dec9cc20d8a"]=0.25
 kinds["content/objectives/obj_common/raise_flag/carry_flag_01"]="OTHER";item_names["content/objectives/obj_common/raise_flag/carry_flag_01"]="MISSION FLAG";item_gear["content/objectives/obj_common/raise_flag/carry_flag_01"]=true;item_heights["content/objectives/obj_common/raise_flag/carry_flag_01"]=0.25
 kinds["19ec43eff0ef043f"]="OTHER";item_names["19ec43eff0ef043f"]="MISSION FLAG";item_gear["19ec43eff0ef043f"]=true;item_heights["19ec43eff0ef043f"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/cyborg_carry_data"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/cyborg_carry_data"]="DATA CASE";item_gear["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/cyborg_carry_data"]=true;item_heights["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/cyborg_carry_data"]=0.25
 kinds["3e993c23a25e6b88"]="OTHER";item_names["3e993c23a25e6b88"]="DATA CASE";item_gear["3e993c23a25e6b88"]=true;item_heights["3e993c23a25e6b88"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_carry_data/cy_carry_data"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_carry_data/cy_carry_data"]="DATA CASE";item_gear["content/objectives/obj_cyborgs/cyborg_carry_data/cy_carry_data"]=true;item_heights["content/objectives/obj_cyborgs/cyborg_carry_data/cy_carry_data"]=0.25
 kinds["9e0e5e86a44c62a1"]="OTHER";item_names["9e0e5e86a44c62a1"]="DATA CASE";item_gear["9e0e5e86a44c62a1"]=true;item_heights["9e0e5e86a44c62a1"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_battery_carry_2h/cy_battery_carry_2h"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_battery_carry_2h/cy_battery_carry_2h"]="BATTERY";item_gear["content/objectives/obj_cyborgs/cyborg_battery_carry_2h/cy_battery_carry_2h"]=true;item_heights["content/objectives/obj_cyborgs/cyborg_battery_carry_2h/cy_battery_carry_2h"]=0.25
 kinds["4aff102712823c1e"]="OTHER";item_names["4aff102712823c1e"]="BATTERY";item_gear["4aff102712823c1e"]=true;item_heights["4aff102712823c1e"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_generic_intel/cy_generic_intel"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_generic_intel/cy_generic_intel"]="INTEL";item_gear["content/objectives/obj_cyborgs/cyborg_generic_intel/cy_generic_intel"]=true;item_heights["content/objectives/obj_cyborgs/cyborg_generic_intel/cy_generic_intel"]=0.25
 kinds["8a25a08b7d4a2653"]="OTHER";item_names["8a25a08b7d4a2653"]="INTEL";item_gear["8a25a08b7d4a2653"]=true;item_heights["8a25a08b7d4a2653"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_chemicals_backpack/cy_chemicals_backpack"]="PACK";item_names["content/objectives/obj_cyborgs/cyborg_chemicals_backpack/cy_chemicals_backpack"]="CHEMICALS BACKPACK";item_gear["content/objectives/obj_cyborgs/cyborg_chemicals_backpack/cy_chemicals_backpack"]=true;item_heights["content/objectives/obj_cyborgs/cyborg_chemicals_backpack/cy_chemicals_backpack"]=0.25
 kinds["43ec60f66e7e046b"]="PACK";item_names["43ec60f66e7e046b"]="CHEMICALS BACKPACK";item_gear["43ec60f66e7e046b"]=true;item_heights["43ec60f66e7e046b"]=0.25
 kinds["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]="OTHER";item_names["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]="OIL CONNECTION";item_gear["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]=false;item_heights["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]=0.25
 kinds["47de712d8c63c0c5"]="OTHER";item_names["47de712d8c63c0c5"]="OIL CONNECTION";item_gear["47de712d8c63c0c5"]=false;item_heights["47de712d8c63c0c5"]=0.25
 kinds["content/objectives/obj_common/oil_pump/oil_pump_valve"]="OTHER";item_names["content/objectives/obj_common/oil_pump/oil_pump_valve"]="OIL VALVE";item_gear["content/objectives/obj_common/oil_pump/oil_pump_valve"]=false;item_heights["content/objectives/obj_common/oil_pump/oil_pump_valve"]=0.25
 kinds["813d73b22b65eb2d"]="OTHER";item_names["813d73b22b65eb2d"]="OIL VALVE";item_gear["813d73b22b65eb2d"]=false;item_heights["813d73b22b65eb2d"]=0.25
 kinds["content/objectives/obj_common/icbm_silo/icbm_lock"]="OTHER";item_names["content/objectives/obj_common/icbm_silo/icbm_lock"]="MISSILE LOCK";item_gear["content/objectives/obj_common/icbm_silo/icbm_lock"]=false;item_heights["content/objectives/obj_common/icbm_silo/icbm_lock"]=0.25
 kinds["b8a49f22d83d52cf"]="OTHER";item_names["b8a49f22d83d52cf"]="MISSILE LOCK";item_gear["b8a49f22d83d52cf"]=false;item_heights["b8a49f22d83d52cf"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]="OIL CONNECTION";item_gear["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]=false;item_heights["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]=0.25
 kinds["7b5d7a0e4d0c368c"]="OTHER";item_names["7b5d7a0e4d0c368c"]="OIL CONNECTION";item_gear["7b5d7a0e4d0c368c"]=false;item_heights["7b5d7a0e4d0c368c"]=0.25
 kinds["content/objectives/obj_cyborgs/cyborg_generic_valve/cy_generic_valve"]="OTHER";item_names["content/objectives/obj_cyborgs/cyborg_generic_valve/cy_generic_valve"]="VALVE";item_gear["content/objectives/obj_cyborgs/cyborg_generic_valve/cy_generic_valve"]=false;item_heights["content/objectives/obj_cyborgs/cyborg_generic_valve/cy_generic_valve"]=0.25
 kinds["4a4bb603a28f40ef"]="OTHER";item_names["4a4bb603a28f40ef"]="VALVE";item_gear["4a4bb603a28f40ef"]=false;item_heights["4a4bb603a28f40ef"]=0.25
 kinds["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_01"]="OTHER";item_names["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_01"]="CANNON CRANK";item_gear["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_01"]=false;item_heights["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_01"]=0.25
 kinds["b18c84d2bbd5e1b5"]="OTHER";item_names["b18c84d2bbd5e1b5"]="CANNON CRANK";item_gear["b18c84d2bbd5e1b5"]=false;item_heights["b18c84d2bbd5e1b5"]=0.25
 kinds["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_02"]="OTHER";item_names["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_02"]="CANNON CRANK";item_gear["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_02"]=false;item_heights["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_02"]=0.25
 kinds["c6f7a29cc86eeb66"]="OTHER";item_names["c6f7a29cc86eeb66"]="CANNON CRANK";item_gear["c6f7a29cc86eeb66"]=false;item_heights["c6f7a29cc86eeb66"]=0.25
 kinds["content/objectives/obj_super_earth/se_orbital_cannon/se_orbital_cannon_lock"]="OTHER";item_names["content/objectives/obj_super_earth/se_orbital_cannon/se_orbital_cannon_lock"]="CANNON LOCK";item_gear["content/objectives/obj_super_earth/se_orbital_cannon/se_orbital_cannon_lock"]=false;item_heights["content/objectives/obj_super_earth/se_orbital_cannon/se_orbital_cannon_lock"]=0.25
 kinds["ec78da1825e15a1d"]="OTHER";item_names["ec78da1825e15a1d"]="CANNON LOCK";item_gear["ec78da1825e15a1d"]=false;item_heights["ec78da1825e15a1d"]=0.25
 kinds["content/env_shared/assets/exploration_rewards/cache_interactable_box"]="CONTAINER";item_names["content/env_shared/assets/exploration_rewards/cache_interactable_box"]="LOOT CACHE";item_gear["content/env_shared/assets/exploration_rewards/cache_interactable_box"]=false;item_heights["content/env_shared/assets/exploration_rewards/cache_interactable_box"]=0.25
 kinds["217c82164bd80a13"]="CONTAINER";item_names["217c82164bd80a13"]="LOOT CACHE";item_gear["217c82164bd80a13"]=false;item_heights["217c82164bd80a13"]=0.25
 kinds["content/env_super_earth/economy_items/super_credit/super_credit"]="CREDITS";item_names["content/env_super_earth/economy_items/super_credit/super_credit"]="SUPER CREDITS";item_gear["content/env_super_earth/economy_items/super_credit/super_credit"]=false;item_heights["content/env_super_earth/economy_items/super_credit/super_credit"]=0.25
 kinds["84073f8fa2099560"]="CREDITS";item_names["84073f8fa2099560"]="SUPER CREDITS";item_gear["84073f8fa2099560"]=false;item_heights["84073f8fa2099560"]=0.25
 kinds["content/fac_helldivers/hellpod/hellbomb/hellbomb"]="TERMINAL";item_names["content/fac_helldivers/hellpod/hellbomb/hellbomb"]="HELLBOMB";item_gear["content/fac_helldivers/hellpod/hellbomb/hellbomb"]=false;item_heights["content/fac_helldivers/hellpod/hellbomb/hellbomb"]=1
 kinds["c6a87c428fd3c7a3"]="TERMINAL";item_names["c6a87c428fd3c7a3"]="HELLBOMB";item_gear["c6a87c428fd3c7a3"]=false;item_heights["c6a87c428fd3c7a3"]=1
 kinds["content/env_ship/bridge/bridge_galaxy_table_01"]="TERMINAL";item_names["content/env_ship/bridge/bridge_galaxy_table_01"]="GALACTIC WAR";item_gear["content/env_ship/bridge/bridge_galaxy_table_01"]=false;item_heights["content/env_ship/bridge/bridge_galaxy_table_01"]=1.2
 kinds["3b9bcf29e38da0a6"]="TERMINAL";item_names["3b9bcf29e38da0a6"]="GALACTIC WAR";item_gear["3b9bcf29e38da0a6"]=false;item_heights["3b9bcf29e38da0a6"]=1.2
 kinds["content/env_bugs/assets/samples/bug_intel_sample_01_pickup"]="OTHER";item_names["content/env_bugs/assets/samples/bug_intel_sample_01_pickup"]="INTEL PICKUP";item_gear["content/env_bugs/assets/samples/bug_intel_sample_01_pickup"]=true;item_heights["content/env_bugs/assets/samples/bug_intel_sample_01_pickup"]=0.25
 kinds["ddef0de93d3defcc"]="OTHER";item_names["ddef0de93d3defcc"]="INTEL PICKUP";item_gear["ddef0de93d3defcc"]=true;item_heights["ddef0de93d3defcc"]=0.25
 kinds["content/env_cyborg/samples/automaton_intel_sample_01_pickup"]="OTHER";item_names["content/env_cyborg/samples/automaton_intel_sample_01_pickup"]="INTEL PICKUP";item_gear["content/env_cyborg/samples/automaton_intel_sample_01_pickup"]=true;item_heights["content/env_cyborg/samples/automaton_intel_sample_01_pickup"]=0.25
 kinds["e5b6a001b8918fd8"]="OTHER";item_names["e5b6a001b8918fd8"]="INTEL PICKUP";item_gear["e5b6a001b8918fd8"]=true;item_heights["e5b6a001b8918fd8"]=0.25
 kinds["content/env_super_earth/samples/se_intel_sample_01_pickup"]="OTHER";item_names["content/env_super_earth/samples/se_intel_sample_01_pickup"]="INTEL PICKUP";item_gear["content/env_super_earth/samples/se_intel_sample_01_pickup"]=true;item_heights["content/env_super_earth/samples/se_intel_sample_01_pickup"]=0.25
 kinds["70b522c06c776682"]="OTHER";item_names["70b522c06c776682"]="INTEL PICKUP";item_gear["70b522c06c776682"]=true;item_heights["70b522c06c776682"]=0.25
 kinds["content/fac_helldivers/discoverables/ammo_box_discoverable_01/ammo_box_discoverable_01"]="AMMO";item_names["content/fac_helldivers/discoverables/ammo_box_discoverable_01/ammo_box_discoverable_01"]="AMMUNITION";item_gear["content/fac_helldivers/discoverables/ammo_box_discoverable_01/ammo_box_discoverable_01"]=false;item_heights["content/fac_helldivers/discoverables/ammo_box_discoverable_01/ammo_box_discoverable_01"]=0.25
 kinds["79ccffd281e3f3a9"]="AMMO";item_names["79ccffd281e3f3a9"]="AMMUNITION";item_gear["79ccffd281e3f3a9"]=false;item_heights["79ccffd281e3f3a9"]=0.25
 kinds["content/fac_helldivers/hellpod/ammo_rack/ammo_box"]="SUPPLY";item_names["content/fac_helldivers/hellpod/ammo_rack/ammo_box"]="SUPPLIES";item_gear["content/fac_helldivers/hellpod/ammo_rack/ammo_box"]=false;item_heights["content/fac_helldivers/hellpod/ammo_rack/ammo_box"]=0.25
 kinds["49119612eb284a48"]="SUPPLY";item_names["49119612eb284a48"]="SUPPLIES";item_gear["49119612eb284a48"]=false;item_heights["49119612eb284a48"]=0.25
 kinds["content/env_super_earth/economy_items/super_credit/super_credit_stack"]="CREDITS";item_names["content/env_super_earth/economy_items/super_credit/super_credit_stack"]="SUPER CREDITS";item_gear["content/env_super_earth/economy_items/super_credit/super_credit_stack"]=false;item_heights["content/env_super_earth/economy_items/super_credit/super_credit_stack"]=0.25
 kinds["bd6f4de16b9aedcd"]="CREDITS";item_names["bd6f4de16b9aedcd"]="SUPER CREDITS";item_gear["bd6f4de16b9aedcd"]=false;item_heights["bd6f4de16b9aedcd"]=0.25
 -- Game icon artwork from helldivers.wiki.gg (Arrowhead); source URLs and conversion manifest retained in development assets.
 local icon_palette={{184,184,184,51},{248,248,248,204},{240,240,240,204},{240,240,240,153},{248,248,248,255},{255,255,255,255},{240,240,240,102},{240,240,240,255},{248,248,248,51},{184,184,184,102},{240,240,240,51},{168,216,208,51},{248,248,240,102},{168,216,208,153},{168,216,208,102},{248,248,240,153},{248,248,240,255},{248,248,240,51},{248,248,240,204},{88,144,152,51},{96,184,200,51},{96,184,200,255},{96,184,200,204},{96,184,200,153},{96,184,200,102},{88,144,152,153},{88,144,152,204},{88,144,152,102},{152,224,224,51},{80,128,152,51},{152,224,224,102},{152,224,224,153},{80,128,152,102},{96,176,200,204},{96,176,200,153},{96,176,200,51},{96,176,200,255},{80,128,152,204},{96,176,200,102},{80,128,152,153},{248,248,232,153},{104,200,216,51},{248,248,232,102},{248,248,232,204},{248,248,232,51},{248,248,232,255},{104,200,216,102},{88,160,176,51},{88,160,176,153},{104,200,216,255},{88,160,176,204},{88,160,176,102},{88,160,176,255},{104,200,216,204},{88,152,168,51},{128,224,224,255},{255,255,248,255},{128,224,224,153},{255,255,248,204},{255,255,248,51},{255,255,248,153},{128,224,224,102},{128,224,224,51},{88,184,208,102},{88,184,208,204},{88,184,208,153},{88,184,208,255},{88,184,208,51},{88,152,168,153},{88,152,168,102},{88,152,168,204},{80,192,208,204},{80,192,208,255},{80,192,208,153},{88,136,144,153},{80,192,208,102},{88,136,144,102},{88,136,144,51},{88,136,144,204},{224,240,232,51},{224,240,232,102},{224,240,232,153},{224,240,232,204},{224,240,232,255},{0,0,0,51},{96,144,160,51},{176,224,216,204},{176,224,216,51},{255,255,248,102},{176,224,216,102},{176,224,216,153},{96,184,208,255},{96,144,160,102},{96,144,160,153},{96,184,208,153},{96,184,208,51},{96,184,208,204},{200,224,216,102},{96,160,176,51},{200,224,216,153},{200,224,216,51},{255,255,240,255},{255,255,240,204},{200,224,216,255},{200,224,216,204},{0,0,16,51},{255,255,240,153},{255,255,240,102},{255,255,240,51},{96,160,176,102},{96,160,176,255},{96,160,176,204},{96,160,176,153},{168,168,168,102},{232,232,232,255},{168,168,168,51},{232,232,232,153},{255,255,255,204},{232,232,232,51},{232,232,232,204},{48,96,112,102},{200,232,232,153},{200,232,232,204},{200,232,232,102},{48,96,112,51},{200,232,232,51},{200,232,232,255},{48,96,112,153},{96,192,200,51},{96,192,200,255},{112,248,255,255},{112,248,255,204},{96,192,200,204},{96,192,200,153},{96,192,200,102},{16,0,8,51},{112,248,255,153},{160,216,216,51},{160,216,216,153},{160,216,216,204},{160,216,216,102},{88,152,168,255},{64,224,128,51},{64,224,128,153},{64,224,128,204},{72,255,144,204},{64,255,144,255},{80,255,152,255},{72,255,144,255},{64,255,144,153},{64,224,128,102},{64,255,144,102},{64,255,144,204},{64,224,128,255},{248,248,224,153},{248,248,224,51},{248,248,224,204},{248,248,224,255},{248,248,224,102},{80,160,176,51},{80,160,176,102},{80,160,176,153},{96,200,216,51},{80,160,176,204},{96,200,216,255},{80,160,176,255},{96,200,216,153},{96,200,216,204},{96,200,216,102},{112,200,216,153},{80,112,120,51},{112,200,216,102},{112,200,216,51},{96,176,192,51},{96,176,192,102},{96,176,192,153},{112,200,216,255},{96,176,192,255},{96,176,192,204},{96,248,255,51},{96,248,255,255},{128,255,255,51},{128,255,255,255},{88,184,192,51},{88,184,192,102},{96,248,255,204},{96,248,255,153},{128,255,255,153},{96,248,255,102},{88,184,192,153},{88,184,192,255},{128,255,255,102},{88,184,192,204},{48,0,0,51},{80,192,216,255},{88,144,152,255},{80,192,216,153},{80,192,216,204},{80,192,216,102},{232,240,232,51},{232,240,232,102},{232,240,232,153},{232,240,232,204},{232,240,232,255},{96,128,136,153},{96,128,136,51},{96,128,136,102},{216,240,232,51},{216,240,232,255},{216,240,232,204},{216,240,232,102},{216,240,232,153},{144,208,216,51},{144,208,216,102},{144,208,216,153},{72,0,0,51},{255,255,232,102},{255,255,232,255},{255,255,232,153},{144,208,216,204},{255,255,232,51},{255,255,232,204},{96,152,160,51},{88,192,208,51},{88,192,208,102},{96,152,160,102},{96,152,160,153},{88,192,208,255},{96,152,160,204},{88,192,208,204},{88,192,208,153},{104,216,224,153},{88,160,184,51},{88,160,184,102},{104,216,224,51},{88,160,184,153},{88,160,184,204},{88,160,184,255},{104,216,224,255},{0,0,24,51},{176,176,176,204},{176,176,176,102},{176,176,176,51},{176,176,176,153},{176,176,176,255},{184,232,232,153},{184,232,232,255},{184,232,232,204},{184,232,232,102},{184,232,232,51},{168,216,216,204},{168,216,216,153},{168,216,216,102},{168,216,216,51},{168,216,216,255},{160,144,112,255},{160,144,112,204},{208,200,176,255},{160,144,112,51},{208,200,176,204},{208,200,176,102},{248,248,216,204},{248,248,216,255},{248,248,216,51},{208,200,176,51},{248,248,216,153},{248,248,216,102},{160,144,112,102},{255,255,255,153},{255,255,255,102},{255,255,255,51},{208,200,176,153},{96,184,208,102},{104,168,184,153},{104,168,184,51},{240,240,232,255},{104,168,184,204},{104,168,184,255},{104,168,184,102},{16,16,16,51},{240,240,232,204},{240,240,232,153},{240,240,232,102},{240,240,232,51},{80,160,184,255},{80,160,184,204},{80,160,184,51},{8,8,48,51},{80,160,184,153},{80,160,184,102},{16,0,0,51},{96,136,144,153},{96,136,144,51},{96,136,144,102},{96,136,144,255},{96,136,144,204},{216,224,216,51},{216,224,216,204},{216,224,216,102},{216,224,216,255},{216,224,216,153},{96,152,168,102},{96,152,168,51},{96,152,168,153},{80,192,216,51},{96,152,168,204},{96,152,168,255},{88,160,168,51},{112,240,248,204},{112,240,248,255},{120,255,255,255},{112,240,248,102},{88,160,168,102},{112,248,255,102},{112,240,248,51},{88,160,168,255},{120,255,255,102},{112,232,240,204},{112,232,240,51},{112,232,240,102},{120,248,255,255},{112,232,240,255},{80,160,160,102},{80,160,160,153},{112,232,240,153},{80,160,160,51},{80,160,160,255},{176,224,216,255},{88,192,216,51},{88,192,216,255},{88,192,216,153},{88,192,216,204},{88,192,216,102},{184,184,184,153},{152,200,200,204},{152,200,200,102},{152,200,200,255},{152,200,200,51},{152,200,200,153},{80,144,160,51},{80,144,160,102},{88,176,192,153},{88,176,192,102},{88,176,192,51},{88,176,192,204},{88,176,192,255},{80,144,160,153},{80,144,160,204},{208,200,96,51},{240,232,96,255},{240,232,96,204},{240,232,96,153},{208,200,96,102},{176,160,88,51},{208,200,96,153},{208,200,96,255},{208,200,96,204},{176,160,88,102},{176,160,88,204},{176,160,88,153},{176,160,88,255},{120,192,208,102},{120,192,208,153},{120,192,208,51},{80,112,120,153},{80,112,120,102},{120,192,208,255},{120,192,208,204},{80,184,208,204},{80,184,208,255},{80,184,208,102},{80,184,208,153},{80,184,208,51},{80,104,112,51},{80,104,112,102},{200,224,224,51},{200,224,224,102},{200,224,224,255},{200,224,224,153},{200,224,224,204},{232,232,232,102},{96,200,208,102},{96,200,208,204},{96,200,208,255},{96,200,208,153},{120,248,255,153},{32,0,32,51},{96,200,208,51},{120,248,255,204},{120,248,255,102},{120,248,255,51},{232,232,208,51},{232,232,208,204},{232,232,208,102},{232,232,208,255},{232,232,208,153},{88,144,160,51},{96,208,216,255},{88,144,160,153},{96,208,216,102},{88,144,160,102},{96,208,216,51},{88,144,160,255},{88,144,160,204},{88,168,184,102},{88,168,184,51},{88,168,184,255},{88,168,184,204},{88,168,184,153},{255,128,40,255},{255,136,48,255},{255,128,40,153},{255,128,40,204},{80,136,160,51},{104,208,224,102},{104,208,224,51},{80,136,160,102},{104,208,224,255},{80,136,160,153},{80,136,160,204},{248,248,88,255},{255,255,96,255},{208,208,80,153},{208,208,80,102},{248,248,88,102},{248,248,88,204},{255,255,96,153},{255,255,96,204},{208,208,80,51},{255,255,96,102},{248,248,88,51},{248,248,88,153},{208,208,80,204},{176,152,104,255},{176,152,104,204},{176,152,104,51},{224,216,176,51},{176,152,104,153},{255,255,208,51},{255,255,208,255},{224,216,176,255},{255,255,208,204},{176,152,104,102},{224,216,176,102},{255,255,208,102},{224,216,176,153},{224,216,176,204},{255,255,208,153},{96,192,192,102},{96,192,192,153},{104,240,248,153},{96,192,192,255},{96,192,192,204},{104,240,248,204},{96,192,192,51},{104,240,248,102},{104,240,248,51},{104,240,248,255},{224,216,168,153},{224,216,168,255},{224,216,168,204},{168,152,104,51},{224,216,168,51},{224,216,168,102},{168,152,104,102},{168,152,104,204},{168,152,104,255},{168,152,104,153},{88,176,184,153},{88,176,184,51},{88,176,184,102},{88,176,184,204},{120,255,255,51},{88,176,184,255},{200,200,200,102},{200,200,200,255},{96,96,96,51},{200,200,200,51},{200,200,200,153},{200,200,200,204},{80,144,152,153},{80,144,152,51},{104,216,224,204},{80,144,152,204},{80,144,152,102},{104,216,224,102},{80,144,160,255},{192,232,216,102},{192,232,216,51},{192,232,216,204},{192,232,216,153},{112,184,200,102},{112,184,200,51},{192,232,216,255},{112,184,200,153},{112,184,200,204},{96,144,160,255},{96,144,160,204},{112,184,200,255},{240,240,224,102},{240,240,224,255},{240,240,224,204},{240,240,224,153},{240,240,224,51},{96,168,184,51},{96,168,184,153},{96,168,184,102},{80,208,224,51},{96,168,184,204},{80,208,224,204},{96,168,184,255},{80,208,224,255},{80,208,224,153},{80,208,224,102},{136,216,216,51},{136,216,216,102},{40,0,0,51},{136,216,216,153},{80,152,168,51},{80,152,168,102},{80,152,168,153},{80,152,168,204},{80,152,168,255},{136,216,216,255},{112,248,255,51},{152,144,104,255},{152,144,104,204},{216,216,184,255},{152,144,104,51},{216,216,184,102},{216,216,184,51},{255,255,216,204},{255,255,216,255},{216,216,184,153},{216,216,184,204},{255,255,216,102},{255,255,216,153},{152,144,104,102},{255,255,216,51},{255,88,200,255},{255,96,208,255},{255,88,200,153},{240,88,184,204},{240,88,184,153},{64,120,128,153},{64,120,128,51},{64,120,128,102},{176,216,224,204},{176,216,224,102},{176,216,224,51},{176,216,224,255},{160,208,208,102},{160,208,208,204},{160,208,208,51},{160,208,208,153},{32,0,0,51},{184,216,216,153},{184,216,216,51},{184,216,216,102},{80,136,152,102},{184,216,216,204},{80,136,152,51},{184,216,216,255},{104,184,200,255},{104,184,200,204},{104,184,200,153},{104,184,200,102},{104,184,200,51}}
 local icon_sprites={{{14,2,1,1,1},{15,2,1,1,2},{16,2,1,1,3},{17,2,1,1,1},{12,3,1,1,1},{13,3,1,1,4},{14,3,1,1,5},{15,3,2,1,6},{17,3,1,1,5},{18,3,1,1,4},{19,3,1,1,1},{11,4,1,1,7},{12,4,1,1,5},{13,4,6,1,6},{19,4,1,1,5},{20,4,1,1,7},{9,5,1,1,7},{10,5,1,1,2},{11,5,10,1,6},{21,5,1,1,3},{22,5,1,1,7},{7,6,1,1,1},{8,6,1,1,3},{9,6,14,1,6},{23,6,1,1,3},{24,6,1,1,1},{5,7,1,1,1},{6,7,1,1,4},{7,7,1,1,5},{8,7,7,1,6},{15,7,2,1,8},{17,7,7,1,6},{24,7,1,1,5},{25,7,1,1,4},{26,7,1,1,1},{4,8,1,1,7},{5,8,1,1,5},{6,8,9,1,6},{15,8,1,1,9},{16,8,1,1,10},{17,8,9,1,6},{26,8,1,1,5},{27,8,1,1,7},{4,9,11,1,6},{16,9,1,1,1},{17,9,11,1,6},{4,10,1,12,5},{5,10,10,3,6},{16,10,1,1,10},{17,10,10,3,6},{27,10,1,12,5},{16,11,1,1,1},{16,12,1,1,10},{5,13,6,3,6},{11,13,1,3,5},{12,13,1,1,3},{13,13,2,1,4},{16,13,1,1,1},{17,13,3,1,4},{20,13,1,2,3},{21,13,6,2,6},{12,14,2,1,3},{14,14,1,1,4},{15,14,1,1,7},{12,15,2,1,11},{14,15,1,1,7},{15,15,3,1,3},{18,15,1,2,4},{19,15,1,1,7},{20,15,7,3,6},{5,16,7,1,6},{12,16,1,1,3},{13,16,1,1,1},{17,16,1,1,11},{19,16,1,2,5},{5,17,8,3,6},{13,17,1,1,5},{14,17,1,1,3},{15,17,1,2,4},{16,17,1,1,7},{13,18,1,1,7},{14,18,1,1,11},{16,18,3,1,3},{19,18,8,3,6},{13,19,1,1,3},{17,19,1,1,1},{18,19,1,2,5},{5,20,9,2,6},{14,20,1,1,3},{15,20,1,1,4},{16,20,2,1,11},{14,21,1,1,8},{15,21,2,1,3},{17,21,1,2,5},{18,21,9,1,6},{4,22,10,1,6},{14,22,1,1,5},{16,22,1,1,1},{18,22,10,1,6},{4,23,1,1,7},{5,23,1,1,3},{6,23,9,1,6},{15,23,2,1,7},{17,23,9,1,6},{26,23,1,1,3},{27,23,1,1,7},{6,24,1,1,4},{7,24,1,1,5},{8,24,7,1,6},{15,24,1,1,3},{16,24,1,1,8},{17,24,7,1,6},{24,24,1,1,5},{25,24,1,1,4},{7,25,1,1,1},{8,25,1,1,4},{9,25,14,1,6},{23,25,1,1,4},{24,25,1,1,1},{9,26,1,1,11},{10,26,1,1,3},{11,26,10,1,6},{21,26,1,1,3},{22,26,1,1,11},{11,27,1,1,7},{12,27,1,1,5},{13,27,6,1,6},{19,27,1,1,5},{20,27,1,1,7},{13,28,1,1,4},{14,28,1,1,5},{15,28,2,1,6},{17,28,1,1,5},{18,28,1,1,4},{14,29,1,1,1},{15,29,1,1,2},{16,29,1,1,3},{17,29,1,1,1}},{{5,6,1,1,12},{6,6,1,2,13},{7,6,3,1,14},{10,6,1,1,12},{4,7,1,1,12},{5,7,1,1,14},{7,7,1,1,15},{8,7,1,1,14},{9,7,1,1,13},{10,7,1,1,14},{11,7,1,1,12},{4,8,1,1,14},{5,8,1,1,13},{6,8,2,1,14},{8,8,1,1,15},{9,8,1,1,16},{10,8,1,3,15},{11,8,1,2,14},{14,8,1,1,14},{15,8,1,1,15},{16,8,2,1,16},{21,8,1,1,12},{22,8,1,1,13},{23,8,1,1,14},{24,8,1,1,13},{25,8,1,1,12},{3,9,1,2,12},{4,9,3,1,15},{7,9,2,2,17},{9,9,1,2,13},{12,9,1,2,18},{14,9,2,1,19},{16,9,2,1,17},{18,9,2,1,19},{20,9,7,1,17},{27,9,1,1,19},{28,9,1,2,20},{4,10,1,1,13},{5,10,1,1,15},{6,10,1,1,16},{11,10,1,1,13},{14,10,1,1,15},{15,10,13,1,17},{4,11,1,1,14},{5,11,2,1,15},{7,11,2,1,14},{9,11,2,1,15},{11,11,1,1,14},{14,11,2,1,19},{16,11,2,1,17},{18,11,1,1,14},{19,11,1,1,15},{20,11,2,1,19},{22,11,4,1,17},{26,11,1,1,19},{27,11,1,1,13},{4,12,1,1,15},{5,12,1,1,14},{6,12,1,1,15},{7,12,2,1,13},{9,12,1,1,15},{10,12,1,1,16},{11,12,1,1,15},{14,12,1,1,15},{15,12,1,1,12},{16,12,1,1,14},{17,12,1,1,15},{22,12,1,1,12},{23,12,1,1,18},{24,12,1,1,12},{5,13,1,1,15},{6,13,4,1,14},{10,13,1,1,15},{7,14,2,1,15},{9,18,1,1,21},{10,18,3,1,20},{13,18,3,1,21},{16,18,2,1,20},{18,18,2,1,21},{21,18,2,1,20},{2,19,1,1,22},{3,19,2,1,23},{5,19,2,1,22},{7,19,2,1,23},{9,19,13,1,22},{22,19,1,1,23},{23,19,2,1,24},{25,19,2,1,23},{27,19,1,1,24},{28,19,1,1,25},{29,19,1,1,21},{2,20,21,1,22},{23,20,1,1,23},{24,20,4,1,22},{28,20,1,1,23},{29,20,1,1,24},{2,21,1,1,25},{3,21,1,1,21},{4,21,2,1,20},{6,21,2,1,25},{8,21,1,1,20},{9,21,1,1,24},{10,21,1,1,26},{11,21,1,1,27},{12,21,1,3,23},{13,21,7,1,22},{20,21,1,1,26},{21,21,1,1,21},{22,21,1,1,28},{25,21,2,1,20},{11,22,1,1,28},{13,22,1,1,28},{14,22,1,1,25},{15,22,1,1,24},{16,22,1,1,25},{17,22,1,1,22},{18,22,1,1,26},{19,22,1,1,20},{20,22,1,1,25},{11,23,1,1,21},{16,23,2,1,25},{20,23,1,1,28},{12,24,1,1,24},{16,24,1,1,20}},{{15,5,1,1,16},{16,5,1,1,13},{14,6,1,1,29},{15,6,1,1,19},{16,6,1,1,16},{17,6,1,1,30},{13,7,1,1,16},{14,7,4,1,17},{18,7,1,1,13},{12,8,2,1,19},{14,8,1,1,29},{15,8,1,3,19},{16,8,1,1,16},{17,8,1,1,31},{18,8,1,1,17},{19,8,1,1,16},{11,9,1,1,13},{12,9,1,1,19},{16,9,1,1,13},{18,9,1,1,29},{19,9,1,1,17},{20,9,1,1,29},{10,10,1,1,29},{11,10,1,1,17},{12,10,1,1,16},{13,10,1,1,18},{14,10,1,1,29},{16,10,1,1,16},{17,10,2,1,29},{19,10,1,1,19},{20,10,1,1,16},{21,10,1,1,29},{10,11,1,1,19},{11,11,10,1,17},{21,11,1,1,32},{11,12,1,1,19},{12,12,1,1,16},{15,12,1,3,19},{16,12,1,1,16},{19,12,1,1,19},{20,12,1,1,16},{11,13,1,1,13},{12,13,1,1,17},{16,13,1,1,13},{18,13,1,1,18},{19,13,1,1,17},{20,13,1,1,29},{12,14,2,1,19},{14,14,1,1,18},{16,14,1,1,16},{17,14,1,1,13},{18,14,1,1,17},{19,14,1,1,32},{13,15,1,1,16},{14,15,3,1,17},{17,15,1,1,19},{18,15,1,1,13},{15,16,1,1,19},{16,16,1,1,16},{15,17,2,1,29},{8,20,1,1,33},{9,20,1,1,34},{10,20,3,1,35},{7,21,1,1,36},{8,21,1,1,35},{9,21,2,1,37},{11,21,2,1,34},{13,21,3,1,35},{16,21,1,1,30},{2,22,1,2,37},{3,22,2,1,34},{5,22,14,1,37},{19,22,7,1,38},{26,22,1,1,34},{27,22,2,1,37},{29,22,1,1,34},{3,23,1,1,39},{4,23,1,1,34},{5,23,1,1,35},{6,23,1,1,39},{7,23,1,3,34},{8,23,5,1,37},{13,23,3,1,34},{16,23,2,1,37},{18,23,1,1,34},{19,23,1,1,33},{20,23,6,1,30},{26,23,4,1,36},{2,24,2,1,34},{4,24,1,1,35},{8,24,1,1,35},{9,24,1,1,40},{10,24,3,1,37},{13,24,1,1,30},{16,24,1,3,30},{17,24,1,2,34},{6,25,1,1,36},{10,25,1,1,35},{11,25,1,1,34},{12,25,1,1,39},{17,26,1,1,37},{18,26,1,1,30}},{{18,6,1,1,41},{8,7,1,1,42},{9,7,1,1,43},{10,7,2,1,41},{12,7,2,1,44},{14,7,1,1,45},{16,7,1,1,42},{17,7,2,1,46},{3,8,1,1,42},{4,8,1,1,41},{5,8,2,1,44},{7,8,4,1,46},{11,8,1,1,44},{12,8,1,1,41},{13,8,1,1,46},{14,8,1,1,42},{15,8,1,1,45},{16,8,1,1,46},{17,8,1,1,44},{18,8,1,2,46},{19,8,1,1,42},{27,8,1,1,47},{28,8,1,1,45},{3,9,1,1,45},{4,9,2,1,44},{6,9,1,1,41},{7,9,1,1,43},{8,9,1,1,45},{13,9,2,1,44},{15,9,1,1,46},{16,9,1,1,41},{19,9,1,1,41},{20,9,1,1,43},{21,9,1,1,41},{22,9,2,1,44},{24,9,4,1,46},{28,9,1,1,41},{13,10,1,1,44},{14,10,1,1,46},{15,10,1,1,43},{18,10,1,1,44},{19,10,2,1,46},{21,10,2,1,44},{23,10,1,1,41},{24,10,2,1,43},{26,10,2,1,45},{13,11,1,1,41},{14,11,1,1,43},{12,15,3,1,42},{10,16,1,1,48},{11,16,2,1,49},{13,16,1,1,50},{14,16,1,1,51},{15,16,2,1,49},{2,17,1,1,48},{3,17,1,1,52},{4,17,4,1,49},{8,17,1,1,52},{9,17,1,1,51},{10,17,1,1,53},{11,17,2,1,51},{13,17,2,1,50},{15,17,1,1,53},{16,17,2,1,51},{18,17,10,1,49},{28,17,1,1,52},{2,18,26,1,50},{28,18,2,1,53},{2,19,1,3,53},{3,19,25,1,50},{28,19,1,1,49},{29,19,1,1,48},{3,20,3,1,50},{6,20,3,1,51},{9,20,1,1,53},{10,20,7,1,50},{17,20,2,1,53},{19,20,1,1,50},{20,20,1,1,53},{21,20,1,1,51},{22,20,1,1,53},{23,20,4,1,51},{27,20,1,1,50},{28,20,1,1,48},{3,21,2,1,50},{5,21,1,1,48},{9,21,1,1,48},{10,21,1,1,52},{11,21,2,1,50},{13,21,1,1,51},{14,21,1,1,49},{15,21,1,1,50},{16,21,1,1,52},{19,21,1,2,51},{20,21,1,2,52},{2,22,2,1,50},{4,22,1,1,48},{10,22,1,1,48},{11,22,1,2,50},{12,22,1,1,54},{13,22,1,1,49},{14,22,1,1,51},{15,22,1,1,52},{2,23,1,1,52},{3,23,1,1,48},{10,23,1,1,51},{13,23,1,1,48},{14,23,1,1,49},{19,23,2,1,48},{10,24,1,1,54},{11,24,1,1,49},{13,24,1,1,49},{11,25,1,1,52},{12,25,1,1,51},{13,25,1,1,48}},{{8,7,1,5,55},{9,7,1,1,56},{10,7,7,1,57},{17,7,1,1,58},{19,7,1,1,59},{20,7,2,1,57},{22,7,1,1,59},{23,7,1,1,60},{9,8,7,1,57},{16,8,1,1,61},{18,8,1,1,59},{19,8,5,1,57},{24,8,1,1,60},{9,9,6,1,57},{15,9,1,1,61},{17,9,1,1,59},{18,9,6,1,57},{24,9,1,2,61},{9,10,5,1,57},{14,10,1,1,61},{16,10,1,1,59},{17,10,7,1,57},{9,11,4,1,57},{13,11,1,1,61},{15,11,1,2,59},{16,11,8,1,57},{24,11,1,1,55},{9,12,1,1,58},{10,12,2,1,59},{12,12,1,1,61},{14,12,1,1,62},{16,12,1,1,61},{17,12,5,1,59},{22,12,1,1,61},{23,12,1,1,63},{7,17,1,1,64},{8,17,1,1,65},{9,17,1,1,66},{10,17,1,1,65},{11,17,1,1,66},{7,18,1,1,66},{8,18,1,1,56},{9,18,3,1,67},{12,18,1,1,68},{2,19,1,1,66},{3,19,20,1,67},{23,19,1,1,65},{24,19,1,1,66},{25,19,1,1,65},{26,19,1,1,69},{27,19,2,1,68},{29,19,1,1,70},{2,20,25,1,67},{27,20,3,1,65},{2,21,1,1,71},{3,21,3,1,67},{6,21,2,1,69},{8,21,4,1,67},{12,21,2,1,65},{14,21,2,1,67},{16,21,2,1,65},{18,21,2,1,67},{20,21,2,1,65},{22,21,1,1,69},{23,21,1,1,70},{24,21,2,1,55},{2,22,1,1,55},{3,22,1,1,64},{4,22,1,1,66},{5,22,1,1,55},{8,22,1,1,70},{9,22,2,1,67},{11,22,1,1,65},{13,22,1,1,64},{14,22,1,1,67},{15,22,1,1,55},{18,22,2,1,70},{8,23,1,1,55},{9,23,1,1,65},{10,23,1,1,64},{13,23,1,1,67},{14,23,1,1,69},{13,24,1,1,66},{14,24,1,1,70}},{{14,3,1,1,72},{15,3,15,1,73},{14,4,16,1,73},{14,5,1,1,74},{15,5,14,1,73},{29,5,1,1,72},{15,6,1,1,74},{16,6,12,1,73},{28,6,1,1,72},{14,7,1,1,75},{16,7,1,1,74},{17,7,10,1,73},{27,7,1,1,72},{29,7,1,1,76},{14,8,1,1,73},{15,8,1,1,72},{17,8,1,2,77},{18,8,9,1,75},{28,8,1,1,76},{29,8,1,1,73},{14,9,1,1,72},{15,9,1,1,73},{16,9,1,1,72},{18,9,1,1,76},{19,9,1,1,78},{21,9,1,1,77},{22,9,1,1,76},{24,9,1,1,78},{25,9,1,1,76},{26,9,1,1,77},{27,9,1,1,76},{28,9,2,1,73},{14,10,5,1,73},{19,10,1,3,79},{20,10,1,2,78},{21,10,2,2,73},{23,10,1,1,77},{24,10,1,1,75},{25,10,5,3,73},{7,11,1,1,80},{8,11,2,1,81},{10,11,1,1,80},{14,11,1,1,76},{15,11,2,1,72},{17,11,2,1,73},{23,11,2,1,77},{2,12,1,1,80},{3,12,1,1,81},{4,12,1,1,82},{5,12,1,1,83},{6,12,6,1,84},{12,12,1,1,83},{13,12,1,1,82},{14,12,1,1,81},{15,12,1,1,78},{17,12,1,1,72},{18,12,1,1,73},{21,12,2,1,78},{24,12,1,1,75},{2,13,14,2,84},{17,13,1,12,74},{18,13,2,1,73},{20,13,4,1,79},{24,13,6,1,73},{18,14,12,9,73},{2,15,3,9,84},{5,15,1,1,75},{6,15,1,1,77},{7,15,1,9,84},{8,15,2,1,75},{10,15,1,9,84},{11,15,1,3,81},{12,15,1,1,75},{13,15,3,9,84},{5,16,1,1,82},{6,16,1,2,81},{8,16,2,1,82},{12,16,1,1,82},{5,17,1,1,77},{8,17,2,1,81},{12,17,1,1,77},{5,18,1,5,78},{8,18,1,4,80},{9,18,1,4,78},{12,18,1,1,85},{12,19,1,4,78},{6,22,1,1,80},{8,22,2,1,78},{11,22,1,1,80},{5,23,1,1,83},{6,23,1,1,82},{8,23,1,1,83},{9,23,1,1,82},{11,23,1,1,83},{12,23,1,1,82},{18,23,11,1,73},{29,23,1,1,77},{2,24,13,1,84},{15,24,1,1,83},{18,24,10,1,73},{28,24,1,1,77},{3,25,1,1,82},{4,25,10,1,84},{14,25,1,1,82},{15,25,1,1,78},{4,26,1,1,80},{5,26,1,1,83},{6,26,6,1,84},{12,26,1,1,83},{13,26,1,1,80},{6,27,1,1,81},{7,27,1,1,83},{8,27,2,1,84},{10,27,1,1,83},{11,27,1,1,81},{8,28,2,1,83}},{{9,7,1,4,86},{10,7,1,1,57},{11,7,1,1,59},{12,7,3,1,87},{15,7,1,1,88},{16,7,4,1,87},{20,7,1,1,61},{10,8,5,3,57},{15,8,1,1,89},{16,8,5,3,57},{21,8,1,1,61},{15,9,1,1,60},{21,9,1,1,59},{15,10,1,1,89},{21,10,1,1,88},{10,11,1,2,89},{11,11,1,1,88},{12,11,3,1,86},{16,11,4,1,86},{11,12,1,1,90},{12,12,1,1,88},{13,12,1,1,90},{14,12,1,1,88},{16,12,1,1,88},{17,12,1,1,90},{18,12,1,1,88},{19,12,1,1,90},{20,12,1,1,88},{9,13,1,4,86},{10,13,5,3,57},{15,13,1,1,89},{16,13,5,3,57},{21,13,1,1,89},{15,14,1,1,60},{21,14,1,1,59},{15,15,1,1,89},{21,15,1,1,61},{10,16,1,1,59},{11,16,1,1,61},{12,16,3,1,91},{15,16,1,1,88},{16,16,4,1,91},{20,16,1,1,89},{21,18,1,1,86},{20,19,1,1,86},{21,19,1,1,92},{22,19,1,1,93},{7,20,1,1,93},{8,20,1,1,94},{9,20,1,1,95},{10,20,3,1,94},{13,20,1,1,95},{14,20,1,1,93},{15,20,5,1,86},{20,20,1,1,95},{21,20,1,1,93},{4,21,1,1,96},{5,21,1,1,95},{6,21,15,1,92},{21,21,1,1,97},{22,21,1,2,86},{2,22,1,1,95},{3,22,1,2,97},{4,22,1,1,92},{5,22,2,1,97},{7,22,15,2,92},{2,23,1,1,92},{4,23,3,1,86},{22,23,5,1,97},{27,23,3,1,92},{2,24,5,1,95},{7,24,1,1,97},{8,24,8,1,92},{16,24,2,1,97},{18,24,2,1,92},{20,24,1,1,97},{21,24,6,1,95},{27,24,3,1,97}},{{19,4,2,1,98},{26,4,1,1,99},{27,4,1,1,100},{19,5,1,1,101},{20,5,1,1,102},{21,5,1,1,99},{25,5,1,1,99},{26,5,1,2,103},{27,5,1,1,98},{20,6,1,1,103},{21,6,1,2,102},{22,6,1,1,101},{24,6,1,1,99},{25,6,1,1,104},{8,7,2,1,101},{20,7,1,1,101},{22,7,1,1,105},{23,7,1,1,106},{24,7,1,1,105},{25,7,1,1,102},{26,7,1,1,101},{8,8,1,1,100},{9,8,1,1,101},{21,8,1,1,101},{22,8,1,1,99},{23,8,1,1,105},{24,8,1,1,102},{25,8,1,1,98},{8,9,1,1,105},{9,9,1,1,98},{22,9,1,1,105},{23,9,1,1,102},{24,9,1,1,98},{5,10,2,1,98},{8,10,1,2,102},{9,10,1,1,107},{11,10,1,1,105},{12,10,1,2,99},{21,10,1,1,104},{22,10,1,1,102},{23,10,1,1,98},{24,10,1,1,101},{25,10,1,1,103},{26,10,1,1,99},{3,11,1,1,101},{4,11,1,1,99},{5,11,1,1,108},{6,11,1,1,102},{7,11,1,1,100},{9,11,1,1,103},{10,11,1,1,105},{11,11,1,1,102},{13,11,1,1,109},{18,11,1,1,107},{19,11,1,1,103},{20,11,1,1,99},{21,11,2,1,100},{24,11,1,1,98},{25,11,1,1,105},{27,11,1,1,103},{28,11,1,1,107},{3,12,1,1,98},{4,12,1,1,105},{5,12,1,1,100},{6,12,6,1,102},{12,12,1,1,100},{13,12,1,1,103},{18,12,1,1,98},{19,12,2,2,102},{21,12,1,1,99},{26,12,1,1,107},{27,12,1,1,102},{28,12,1,1,100},{2,13,1,1,107},{3,13,1,2,103},{4,13,10,2,102},{14,13,1,1,103},{15,13,1,1,98},{18,13,1,1,107},{21,13,1,1,104},{25,13,1,1,107},{26,13,2,1,102},{28,13,1,1,105},{29,13,1,1,99},{2,14,1,1,109},{14,14,1,1,100},{17,14,1,1,105},{18,14,1,1,102},{19,14,1,1,100},{20,14,1,1,98},{21,14,1,1,100},{25,14,2,1,108},{27,14,1,1,98},{28,14,1,1,102},{29,14,1,1,104},{4,15,10,1,109},{17,15,2,1,100},{28,15,2,1,100},{24,17,3,1,99},{23,18,1,3,110},{24,18,2,4,111},{26,18,1,5,112},{4,21,1,1,110},{5,21,5,1,113},{10,21,12,1,110},{22,21,1,1,113},{23,21,1,1,112},{4,22,22,1,111},{4,23,1,1,99},{5,23,17,1,110},{22,23,1,1,113},{23,23,3,1,111},{26,23,1,1,113},{23,24,1,2,110},{24,24,2,1,111},{26,24,1,1,112},{24,25,3,1,113},{23,26,1,1,99},{24,26,2,1,113},{26,26,1,1,110}},{{5,6,1,12,114},{6,6,20,1,115},{26,6,1,12,114},{6,7,20,11,6},{5,18,1,1,116},{6,18,20,1,117},{26,18,1,1,116},{2,19,3,1,114},{5,19,22,1,116},{27,19,3,1,114},{2,20,28,2,6},{2,22,1,1,118},{3,22,26,1,6},{29,22,1,1,118},{2,23,1,1,119},{3,23,1,1,118},{4,23,24,1,6},{28,23,1,1,118},{29,23,1,1,119},{4,24,1,1,120},{5,24,22,1,115},{27,24,1,1,120}},{{14,3,1,2,121},{15,3,15,2,37},{14,5,1,1,36},{15,5,1,1,34},{16,5,13,1,37},{29,5,1,1,34},{16,6,1,1,34},{17,6,11,1,37},{28,6,1,1,34},{9,7,1,1,36},{14,7,1,2,39},{15,7,1,1,35},{17,7,1,1,34},{18,7,9,1,37},{27,7,1,1,34},{29,7,1,1,35},{5,8,1,2,122},{6,8,1,1,123},{8,8,1,1,124},{9,8,1,2,123},{15,8,1,1,37},{16,8,1,1,39},{18,8,2,1,125},{20,8,1,1,121},{21,8,3,1,125},{24,8,1,1,121},{25,8,2,1,125},{28,8,1,1,35},{29,8,1,1,37},{3,9,1,1,126},{6,9,1,1,127},{7,9,1,1,123},{8,9,1,1,127},{11,9,1,1,36},{12,9,1,1,126},{14,9,1,1,121},{15,9,2,1,37},{17,9,1,1,34},{18,9,2,1,35},{21,9,1,1,39},{22,9,1,1,35},{23,9,1,1,39},{24,9,1,1,125},{25,9,2,1,35},{27,9,1,1,34},{28,9,2,1,37},{2,10,1,1,36},{3,10,1,1,127},{4,10,1,1,123},{5,10,1,1,127},{6,10,1,1,123},{7,10,1,1,127},{8,10,1,1,123},{9,10,1,1,127},{10,10,1,1,123},{11,10,1,1,127},{12,10,1,1,124},{14,10,1,1,39},{15,10,5,3,37},{20,10,1,2,125},{21,10,1,1,34},{22,10,1,1,37},{23,10,1,1,34},{24,10,1,1,39},{25,10,5,3,37},{3,11,1,1,124},{4,11,1,2,127},{5,11,1,1,123},{6,11,1,1,122},{7,11,1,1,125},{8,11,1,1,39},{9,11,1,1,123},{10,11,1,2,127},{11,11,1,1,122},{14,11,1,1,121},{21,11,1,1,39},{22,11,1,1,35},{23,11,1,1,39},{24,11,1,1,36},{2,12,1,1,126},{3,12,1,1,122},{5,12,1,1,122},{9,12,1,1,36},{11,12,1,1,123},{12,12,1,1,124},{14,12,1,1,39},{20,12,1,1,121},{21,12,3,1,125},{24,12,1,1,35},{2,13,1,1,35},{3,13,1,1,123},{4,13,1,1,124},{5,13,1,1,126},{10,13,1,1,126},{11,13,1,1,122},{12,13,1,1,35},{15,13,1,1,35},{16,13,1,1,128},{17,13,1,1,35},{18,13,1,1,34},{19,13,11,9,37},{6,14,1,1,126},{7,14,4,1,124},{13,14,4,1,124},{17,14,1,1,126},{18,14,1,2,125},{6,15,1,1,124},{7,15,4,1,127},{11,15,1,1,122},{13,15,4,1,127},{17,15,1,1,123},{6,16,1,1,126},{7,16,4,1,124},{11,16,1,1,126},{13,16,5,1,124},{18,16,1,2,121},{6,18,1,1,126},{7,18,4,1,122},{11,18,1,1,126},{13,18,4,1,122},{17,18,1,1,124},{18,18,1,6,125},{6,19,1,1,124},{7,19,4,6,127},{11,19,1,6,124},{13,19,4,6,127},{17,19,1,1,123},{6,20,1,5,126},{17,20,1,4,122},{19,22,10,1,37},{29,22,1,1,39},{19,23,9,1,37},{28,23,1,1,39},{17,24,1,1,123},{7,25,5,1,36},{13,25,5,1,36},{6,27,1,2,126},{7,27,4,1,123},{11,27,1,2,124},{13,27,4,1,123},{17,27,1,1,122},{7,28,4,1,127},{13,28,4,1,127},{17,28,1,1,123}},{{9,2,1,1,129},{10,2,1,1,130},{11,2,9,1,131},{20,2,1,1,132},{21,2,1,1,129},{9,3,1,1,133},{10,3,11,1,131},{21,3,1,1,134},{9,4,1,3,130},{10,4,1,3,131},{11,4,1,1,133},{12,4,7,1,134},{19,4,1,1,133},{20,4,1,3,131},{21,4,1,3,130},{11,5,1,1,135},{19,5,1,1,135},{8,6,1,1,136},{11,6,1,1,134},{19,6,1,1,134},{22,6,1,1,136},{6,7,1,1,133},{7,7,2,1,130},{9,7,2,1,131},{11,7,9,1,130},{20,7,2,1,131},{22,7,2,1,130},{24,7,1,1,133},{6,8,1,1,130},{7,8,17,1,131},{24,8,1,1,130},{6,9,19,1,135},{6,11,1,1,133},{7,11,17,1,130},{24,11,1,1,133},{6,12,1,1,130},{7,12,17,1,131},{24,12,1,1,130},{6,13,19,1,134},{6,15,1,1,134},{7,15,17,1,137},{24,15,1,1,134},{6,16,1,13,130},{7,16,17,13,131},{24,16,1,13,130},{6,29,1,1,133},{7,29,1,1,131},{8,29,1,1,130},{9,29,13,1,131},{22,29,1,1,130},{23,29,1,1,131},{24,29,1,1,133}},{{4,2,1,1,138},{5,2,1,1,139},{5,3,1,1,57},{6,3,1,1,61},{5,4,2,1,57},{7,4,1,1,61},{5,5,3,1,140},{8,5,1,1,70},{5,6,3,1,55},{8,6,1,1,138},{9,6,16,1,60},{5,7,21,1,57},{26,7,1,1,141},{5,8,11,1,140},{16,8,11,1,57},{27,8,1,1,55},{5,9,11,1,55},{16,9,1,1,59},{17,9,10,1,57},{27,9,1,1,141},{5,10,22,1,57},{5,11,1,1,61},{6,11,1,1,59},{7,11,1,1,61},{8,11,17,1,59},{25,11,1,1,61},{26,11,1,1,138},{5,12,4,1,55},{5,13,3,1,57},{8,13,1,1,141},{5,14,2,1,57},{7,14,1,1,141},{5,15,1,1,57},{6,15,1,1,141},{5,16,1,1,138},{12,18,1,1,55},{13,18,10,1,70},{23,18,1,1,55},{2,19,9,1,65},{11,19,1,1,142},{12,19,11,1,67},{23,19,5,1,65},{28,19,1,1,69},{2,20,27,4,67},{2,24,5,1,70},{7,24,1,1,69},{8,24,18,1,67},{26,24,2,1,65},{28,24,1,1,70},{8,25,2,1,65},{10,25,7,1,67},{17,25,3,1,71},{20,25,2,1,67},{22,25,1,1,69},{23,25,2,1,65},{25,25,1,1,70},{10,26,1,1,55},{11,26,1,1,66},{12,26,4,1,67},{16,26,1,1,65},{19,26,1,1,65},{20,26,1,1,67},{21,26,1,1,70},{23,26,1,1,69},{24,26,1,1,65},{12,27,1,1,65},{13,27,4,1,67},{17,27,1,1,68},{18,27,1,1,66},{19,27,1,1,67},{20,27,1,1,69},{23,27,1,1,55},{24,27,1,1,64},{12,28,1,1,71},{13,28,1,2,67},{14,28,1,1,65},{15,28,1,1,64},{16,28,1,1,55},{17,28,2,1,68},{19,28,1,1,65},{20,28,1,1,55},{12,29,1,1,70},{14,29,1,1,70}},{{10,2,1,1,143},{11,2,1,1,144},{12,2,1,1,145},{13,2,1,28,146},{18,2,1,28,146},{19,2,1,1,145},{20,2,1,1,144},{21,2,1,1,143},{8,3,1,1,143},{9,3,1,1,144},{10,3,1,1,147},{11,3,2,1,148},{19,3,2,1,148},{21,3,1,1,149},{22,3,1,1,150},{23,3,1,1,143},{7,4,1,1,151},{8,4,1,1,149},{9,4,1,1,148},{10,4,3,1,149},{19,4,3,1,149},{22,4,1,1,148},{23,4,1,1,149},{24,4,1,1,151},{6,5,1,1,152},{7,5,1,1,148},{8,5,5,1,149},{19,5,6,2,149},{25,5,1,1,152},{5,6,1,1,152},{6,6,1,1,148},{7,6,6,1,149},{25,6,1,1,148},{26,6,1,1,151},{4,7,1,1,151},{5,7,8,3,149},{19,7,8,1,149},{27,7,1,1,151},{4,8,1,1,146},{19,8,7,1,149},{26,8,1,1,148},{27,8,1,1,153},{3,9,1,1,144},{4,9,1,1,148},{19,9,8,1,149},{27,9,1,1,148},{28,9,1,1,151},{3,10,1,1,146},{4,10,9,1,149},{19,10,9,1,149},{28,10,1,1,153},{2,11,1,1,151},{3,11,10,1,149},{19,11,10,1,149},{29,11,1,1,151},{2,12,1,1,144},{3,12,1,1,148},{4,12,9,1,149},{19,12,9,1,149},{28,12,1,1,148},{29,12,1,1,144},{2,13,1,1,145},{3,13,10,1,149},{19,13,10,2,149},{29,13,1,1,153},{2,14,11,3,149},{29,14,1,1,154},{19,15,11,2,149},{2,17,1,1,154},{3,17,10,2,149},{19,17,10,2,149},{29,17,1,1,154},{2,18,1,1,145},{29,18,1,1,145},{2,19,1,1,144},{3,19,1,1,148},{4,19,9,1,149},{19,19,9,1,149},{28,19,1,1,148},{29,19,1,1,144},{2,20,1,1,151},{3,20,10,1,149},{19,20,10,1,149},{29,20,1,1,151},{3,21,1,1,146},{4,21,9,1,149},{19,21,9,1,149},{28,21,1,1,153},{3,22,1,1,144},{4,22,1,1,148},{5,22,8,3,149},{19,22,8,1,149},{27,22,1,1,148},{28,22,1,1,151},{4,23,1,1,146},{19,23,7,1,149},{26,23,1,1,148},{27,23,1,1,153},{4,24,1,1,151},{19,24,8,1,149},{27,24,1,1,151},{5,25,1,1,151},{6,25,1,1,148},{7,25,6,2,149},{19,25,6,2,149},{25,25,1,1,148},{26,25,1,1,151},{6,26,1,1,144},{25,26,1,1,151},{7,27,1,1,151},{8,27,1,1,149},{9,27,1,1,148},{10,27,3,1,149},{19,27,3,1,149},{22,27,1,1,148},{23,27,1,1,149},{24,27,1,1,151},{8,28,1,1,143},{9,28,1,1,144},{10,28,1,1,149},{11,28,2,1,148},{19,28,2,1,148},{21,28,1,1,149},{22,28,1,1,144},{23,28,1,1,143},{10,29,1,1,143},{11,29,1,1,144},{12,29,1,1,145},{19,29,1,1,145},{20,29,1,1,144},{21,29,1,1,143}},{{14,6,1,1,155},{15,6,1,1,156},{14,7,2,1,157},{14,8,1,1,157},{15,8,1,1,158},{16,8,1,1,157},{13,9,1,1,159},{14,9,3,1,158},{17,9,1,1,159},{12,10,1,1,159},{13,10,4,1,158},{17,10,1,1,155},{18,10,1,1,159},{11,11,1,2,160},{12,11,3,1,158},{15,11,1,1,155},{16,11,2,1,158},{18,11,1,1,157},{12,12,2,1,158},{14,12,1,1,159},{16,12,3,1,158},{19,12,1,2,156},{12,13,1,1,158},{13,13,1,1,157},{16,13,1,1,156},{17,13,2,1,158},{12,14,1,1,156},{13,14,1,1,158},{14,14,1,1,155},{16,14,1,1,155},{17,14,1,1,158},{18,14,1,1,159},{13,15,1,1,156},{14,15,1,1,157},{16,15,1,1,157},{17,15,1,1,159},{16,16,1,1,160},{8,18,2,1,160},{10,18,1,1,161},{13,18,1,1,161},{15,18,1,1,160},{16,18,1,1,162},{17,18,1,2,160},{6,19,1,1,163},{7,19,1,1,164},{8,19,1,1,165},{9,19,1,1,166},{10,19,1,1,164},{11,19,1,1,167},{12,19,1,1,168},{13,19,1,1,166},{14,19,1,1,161},{15,19,1,1,162},{16,19,1,1,161},{26,19,1,1,160},{27,19,2,1,163},{3,20,1,1,161},{4,20,1,1,162},{5,20,1,1,168},{6,20,8,1,165},{14,20,1,1,166},{15,20,1,1,168},{16,20,10,1,167},{26,20,3,3,165},{29,20,1,2,160},{2,21,1,1,166},{3,21,2,1,164},{5,21,1,1,162},{6,21,1,1,168},{7,21,7,1,165},{14,21,4,1,166},{18,21,5,1,164},{23,21,2,1,166},{25,21,1,1,164},{2,22,1,1,162},{3,22,1,2,161},{4,22,2,1,160},{6,22,1,1,161},{7,22,2,1,168},{9,22,6,1,165},{15,22,1,1,162},{16,22,1,1,169},{17,22,1,1,164},{18,22,2,1,165},{20,22,1,1,166},{21,22,1,1,164},{22,22,4,1,162},{29,22,1,1,164},{4,23,1,1,169},{5,23,1,1,161},{6,23,1,1,169},{7,23,1,1,160},{9,23,1,1,160},{10,23,1,1,166},{11,23,4,2,165},{15,23,1,1,168},{16,23,1,1,161},{17,23,1,1,160},{22,23,1,1,160},{23,23,2,1,161},{25,23,1,1,160},{28,23,1,1,162},{29,23,1,1,168},{10,24,1,1,164},{15,24,1,1,169},{16,24,1,1,160}},{{12,6,1,1,170},{13,6,1,1,171},{18,6,1,1,171},{19,6,1,1,170},{12,7,1,1,16},{13,7,1,1,19},{18,7,1,1,19},{19,7,1,1,16},{12,8,1,1,171},{13,8,1,1,17},{14,8,1,2,19},{17,8,1,1,19},{18,8,1,1,17},{13,9,1,1,13},{15,9,1,1,171},{16,9,1,1,19},{17,9,1,1,17},{18,9,1,1,18},{15,10,1,1,19},{16,10,1,1,17},{17,10,1,1,172},{13,11,1,1,173},{14,11,1,1,19},{15,11,1,1,17},{16,11,1,1,13},{17,11,1,1,18},{18,11,1,1,173},{11,12,1,1,16},{12,12,1,1,18},{13,12,1,1,172},{14,12,1,1,17},{15,12,1,1,13},{17,12,1,1,17},{18,12,1,1,172},{19,12,1,1,18},{20,12,1,1,16},{11,13,1,2,19},{12,13,1,1,17},{13,13,1,1,18},{14,13,1,1,174},{17,13,1,1,173},{18,13,1,1,18},{19,13,1,1,17},{20,13,1,2,19},{12,14,2,1,17},{14,14,1,2,18},{17,14,1,2,18},{18,14,2,1,17},{9,15,1,2,171},{10,15,1,2,19},{11,15,1,1,17},{12,15,1,1,16},{13,15,1,1,19},{18,15,1,1,19},{19,15,1,1,13},{20,15,1,1,17},{21,15,1,2,19},{22,15,1,2,171},{11,16,1,1,13},{20,16,1,1,13},{6,19,3,1,175},{13,19,1,1,175},{14,19,4,1,176},{18,19,1,1,171},{5,20,1,1,175},{6,20,1,1,177},{7,20,1,1,178},{8,20,1,1,177},{9,20,1,1,179},{10,20,2,1,175},{12,20,2,1,179},{14,20,3,1,175},{17,20,1,1,178},{18,20,1,1,179},{4,21,1,1,171},{5,21,1,1,179},{6,21,4,1,178},{10,21,3,1,177},{13,21,1,1,178},{14,21,3,1,179},{17,21,2,3,178},{19,21,2,1,176},{21,21,1,1,175},{22,21,2,1,176},{24,21,3,1,175},{27,21,1,1,176},{28,21,1,1,175},{29,21,1,1,174},{2,22,1,1,175},{3,22,1,1,176},{4,22,10,1,178},{14,22,3,1,177},{19,22,10,1,177},{29,22,1,1,178},{2,23,1,1,178},{3,23,1,1,177},{4,23,5,1,178},{9,23,1,1,177},{10,23,1,1,178},{11,23,2,1,179},{13,23,1,1,178},{14,23,3,1,179},{19,23,6,1,179},{25,23,1,1,178},{26,23,3,1,179},{29,23,1,1,176},{2,24,7,1,178},{9,24,1,1,175},{10,24,1,1,174},{2,25,2,1,179},{4,25,1,1,176},{5,25,3,1,175},{8,25,1,1,171}},{{11,2,1,1,180},{12,2,7,1,181},{19,2,1,1,180},{11,3,1,2,182},{12,3,7,1,183},{19,3,1,2,182},{12,4,1,1,183},{13,4,5,1,181},{18,4,1,1,183},{11,5,1,1,184},{12,5,7,1,181},{19,5,1,1,184},{12,6,1,1,185},{13,6,1,7,183},{14,6,3,7,181},{17,6,1,7,183},{18,6,1,1,185},{12,7,1,1,182},{18,7,1,1,182},{12,8,1,2,180},{18,8,1,2,180},{12,10,1,1,182},{18,10,1,1,182},{12,11,1,1,185},{18,11,1,1,185},{12,12,1,1,186},{18,12,1,1,186},{11,13,1,1,184},{12,13,7,1,183},{19,13,1,1,184},{11,14,1,1,186},{12,14,1,1,183},{13,14,1,1,186},{14,14,4,1,187},{18,14,1,1,183},{19,14,1,1,186},{10,15,1,1,184},{11,15,1,2,183},{12,15,1,2,186},{18,15,1,1,181},{19,15,1,2,183},{20,15,1,1,184},{10,16,1,1,186},{13,16,1,1,188},{14,16,1,1,189},{18,16,1,1,190},{20,16,1,1,186},{9,17,1,1,185},{10,17,4,1,183},{14,17,1,1,187},{19,17,1,1,181},{20,17,1,2,183},{21,17,1,1,184},{9,18,1,1,191},{10,18,1,1,183},{11,18,1,1,190},{12,18,1,1,189},{13,18,1,1,192},{14,18,1,1,180},{19,18,1,1,190},{21,18,1,1,186},{8,19,1,1,185},{9,19,1,2,183},{10,19,1,1,191},{20,19,1,1,181},{21,19,1,2,183},{22,19,1,1,185},{8,20,1,1,193},{10,20,1,1,181},{11,20,3,1,186},{14,20,1,1,185},{20,20,1,1,190},{22,20,1,1,193},{7,21,1,1,185},{8,21,6,1,183},{14,21,1,1,187},{20,21,1,1,194},{21,21,1,1,181},{22,21,1,2,183},{23,21,1,1,185},{7,22,1,1,186},{8,22,1,1,183},{9,22,3,1,190},{12,22,2,1,185},{14,22,1,1,184},{21,22,1,1,185},{23,22,1,1,186},{6,23,1,1,185},{7,23,1,2,183},{8,23,1,1,186},{22,23,1,1,186},{23,23,1,2,183},{24,23,1,1,185},{6,24,1,1,186},{8,24,1,1,181},{9,24,4,1,191},{13,24,1,1,181},{14,24,1,1,190},{22,24,1,1,185},{24,24,1,1,186},{5,25,1,1,185},{6,25,1,1,183},{7,25,6,1,181},{13,25,1,1,183},{14,25,1,1,187},{22,25,1,1,184},{23,25,1,1,181},{24,25,1,1,183},{25,25,1,1,185},{5,26,1,1,186},{6,26,2,2,183},{8,26,1,1,193},{9,26,5,1,184},{22,26,1,1,193},{23,26,2,1,183},{25,26,1,1,193},{5,27,1,1,185},{8,27,1,1,181},{9,27,1,1,185},{10,27,5,1,184},{15,27,7,1,185},{22,27,2,1,181},{24,27,1,1,183},{25,27,1,1,185},{6,28,1,1,193},{7,28,8,1,183},{15,28,6,1,181},{21,28,3,1,183},{24,28,1,1,193},{6,29,1,1,184},{7,29,17,1,181},{24,29,1,1,184}},{{14,3,1,1,27},{15,3,15,2,195},{14,4,1,1,196},{14,5,1,1,197},{15,5,14,1,195},{29,5,1,1,198},{15,6,1,1,197},{16,6,12,1,195},{28,6,1,1,198},{14,7,1,1,26},{16,7,1,1,197},{17,7,10,1,195},{27,7,1,1,198},{29,7,1,1,199},{14,8,1,1,196},{15,8,1,1,198},{17,8,1,2,28},{18,8,9,1,26},{28,8,1,1,199},{29,8,1,1,195},{14,9,1,1,27},{15,9,1,1,195},{16,9,1,1,198},{18,9,1,1,199},{19,9,1,1,20},{21,9,1,1,28},{22,9,1,1,199},{24,9,1,1,20},{25,9,1,1,199},{26,9,1,1,28},{27,9,1,1,199},{28,9,2,1,195},{14,10,1,1,196},{15,10,4,1,195},{19,10,1,3,27},{20,10,1,2,20},{21,10,2,2,195},{23,10,1,1,28},{24,10,1,1,26},{25,10,5,3,195},{7,11,1,1,200},{8,11,2,1,201},{10,11,1,1,200},{14,11,1,1,28},{15,11,2,1,198},{17,11,2,1,195},{23,11,2,1,28},{2,12,1,1,200},{3,12,1,1,201},{4,12,1,1,202},{5,12,1,1,203},{6,12,6,1,204},{12,12,1,1,203},{13,12,1,1,202},{14,12,1,1,201},{15,12,1,1,20},{17,12,1,1,198},{18,12,1,1,195},{21,12,2,1,20},{24,12,1,1,26},{2,13,14,1,204},{17,13,1,12,197},{18,13,2,1,195},{20,13,4,1,27},{24,13,6,1,195},{2,14,5,1,204},{7,14,1,1,203},{8,14,2,1,201},{10,14,1,1,203},{11,14,5,1,204},{18,14,12,9,195},{2,15,2,3,204},{4,15,1,1,203},{5,15,1,1,202},{6,15,2,1,20},{8,15,1,1,200},{9,15,1,1,28},{10,15,1,1,20},{12,15,1,1,202},{13,15,3,1,204},{4,16,1,1,202},{6,16,1,1,201},{7,16,4,1,204},{11,16,1,1,202},{13,16,1,1,26},{14,16,2,2,204},{4,17,1,1,203},{5,17,1,1,202},{6,17,1,1,203},{7,17,5,1,204},{12,17,1,1,202},{13,17,1,1,203},{2,18,7,1,204},{9,18,1,1,203},{10,18,6,3,204},{2,19,6,1,204},{8,19,2,1,202},{2,20,5,2,204},{7,20,1,1,203},{9,20,1,1,203},{7,21,1,1,28},{8,21,1,1,20},{9,21,2,1,200},{11,21,5,2,204},{2,22,7,1,204},{10,22,1,1,202},{2,23,6,2,204},{8,23,1,1,202},{9,23,1,1,201},{10,23,6,1,204},{18,23,11,1,195},{29,23,1,1,28},{8,24,1,1,203},{9,24,6,1,204},{15,24,1,1,203},{18,24,10,1,195},{28,24,1,1,28},{3,25,1,1,202},{4,25,10,1,204},{14,25,1,1,202},{15,25,1,1,20},{4,26,1,1,200},{5,26,1,1,203},{6,26,6,1,204},{12,26,1,1,203},{13,26,1,1,200},{6,27,1,1,201},{7,27,1,1,203},{8,27,2,1,204},{10,27,1,1,203},{11,27,1,1,201},{8,28,2,1,203}},{{14,2,1,1,23},{15,2,15,1,22},{14,3,16,1,22},{14,4,1,1,24},{15,4,14,1,22},{29,4,1,1,23},{15,5,1,1,24},{16,5,12,1,22},{28,5,1,1,23},{14,6,1,1,205},{16,6,1,1,24},{17,6,10,1,22},{27,6,1,1,23},{29,6,1,1,25},{8,7,2,1,206},{14,7,1,1,22},{15,7,1,1,23},{17,7,3,1,207},{20,7,1,1,205},{21,7,6,1,207},{28,7,1,1,25},{29,7,1,1,22},{7,8,1,1,208},{8,8,2,1,209},{10,8,1,1,210},{14,8,1,1,25},{15,8,1,1,22},{16,8,1,1,23},{17,8,2,1,25},{19,8,1,1,206},{21,8,2,1,25},{23,8,2,1,206},{25,8,2,1,25},{27,8,1,1,24},{28,8,2,1,22},{4,9,2,1,206},{7,9,1,1,211},{8,9,3,2,209},{11,9,1,1,208},{13,9,1,1,207},{15,9,1,1,23},{16,9,4,1,22},{20,9,1,2,206},{21,9,2,2,22},{23,9,1,2,207},{24,9,1,1,205},{25,9,5,3,22},{4,10,1,1,210},{5,10,1,1,206},{7,10,1,1,210},{11,10,1,1,211},{13,10,1,1,24},{14,10,1,1,212},{15,10,1,1,206},{16,10,3,1,22},{19,10,1,2,23},{24,10,1,1,25},{3,11,1,1,212},{4,11,1,1,209},{5,11,1,1,205},{6,11,1,1,24},{7,11,4,1,209},{11,11,1,1,210},{12,11,1,1,205},{13,11,1,1,210},{14,11,1,1,209},{15,11,1,1,208},{16,11,1,1,25},{17,11,2,1,22},{21,11,2,1,206},{24,11,1,1,205},{2,12,1,1,208},{3,12,5,1,209},{8,12,2,1,210},{10,12,5,1,209},{15,12,1,1,210},{17,12,1,1,23},{18,12,2,1,22},{20,12,4,1,23},{24,12,6,1,22},{2,13,1,1,210},{3,13,3,1,209},{6,13,1,1,210},{7,13,1,1,211},{11,13,1,1,212},{12,13,4,1,209},{16,13,1,1,211},{17,13,1,1,206},{18,13,12,9,22},{2,14,4,1,209},{6,14,1,1,21},{12,14,1,1,212},{13,14,3,2,209},{16,14,1,9,212},{2,15,3,5,209},{5,15,1,1,210},{7,15,4,1,207},{11,15,1,1,206},{12,15,1,1,208},{6,16,1,2,211},{7,16,5,2,209},{13,16,1,3,208},{14,16,2,4,209},{6,18,1,1,208},{7,18,1,1,210},{8,18,1,1,212},{9,18,1,1,211},{10,18,2,1,210},{5,19,1,1,212},{7,19,1,2,208},{8,19,1,2,211},{9,19,1,1,25},{10,19,1,2,211},{12,19,1,1,206},{13,19,1,1,210},{2,20,4,1,209},{6,20,1,1,212},{9,20,1,1,207},{11,20,1,1,208},{12,20,4,1,209},{2,21,3,2,209},{5,21,2,1,212},{7,21,1,1,211},{8,21,2,1,207},{10,21,1,1,25},{11,21,1,1,212},{12,21,1,2,211},{13,21,3,2,209},{5,22,1,1,210},{7,22,1,1,208},{8,22,1,2,210},{9,22,2,1,212},{18,22,11,1,22},{29,22,1,1,206},{2,23,1,1,212},{3,23,4,1,209},{7,23,1,1,206},{9,23,1,1,209},{10,23,1,1,24},{11,23,1,1,211},{12,23,4,1,209},{16,23,1,1,208},{18,23,10,1,23},{28,23,1,1,206},{3,24,1,1,210},{4,24,6,1,209},{10,24,1,1,210},{11,24,4,1,209},{15,24,1,1,212},{3,25,1,1,211},{4,25,1,1,209},{5,25,1,1,211},{6,25,1,1,208},{7,25,4,1,209},{11,25,1,1,210},{12,25,1,1,208},{13,25,1,1,212},{14,25,1,1,209},{4,26,1,1,210},{5,26,1,1,207},{7,26,1,1,210},{8,26,3,2,209},{11,26,1,1,211},{13,26,1,1,24},{14,26,1,1,211},{5,27,1,1,206},{7,27,1,1,211},{13,27,1,1,206},{8,28,2,1,209},{10,28,1,1,212}},{{4,6,1,1,213},{5,6,1,1,102},{6,6,1,1,103},{7,6,1,2,214},{8,6,3,2,102},{16,6,1,1,213},{17,6,1,1,108},{18,6,2,1,103},{20,6,1,1,102},{21,6,1,1,103},{22,6,1,1,107},{23,6,1,1,214},{24,6,1,1,213},{5,7,1,1,103},{6,7,1,1,102},{11,7,1,1,103},{12,7,1,1,215},{13,7,1,1,107},{14,7,1,1,103},{15,7,10,1,102},{25,7,2,1,103},{27,7,1,1,214},{5,8,1,2,108},{6,8,22,2,102},{5,10,1,1,103},{6,10,1,1,102},{7,10,1,1,214},{8,10,3,2,102},{11,10,1,1,103},{12,10,1,1,107},{13,10,1,1,103},{14,10,12,1,102},{26,10,1,1,103},{27,10,1,1,215},{4,11,1,1,213},{5,11,1,1,102},{6,11,1,1,103},{7,11,1,1,215},{11,11,1,1,213},{15,11,1,1,213},{16,11,1,1,108},{17,11,2,1,103},{19,11,3,1,102},{22,11,1,1,103},{23,11,1,1,107},{24,11,1,1,214},{25,11,1,1,213},{5,12,1,1,214},{6,12,2,1,213},{8,12,2,1,214},{10,12,1,1,213},{19,12,2,1,213},{6,17,1,1,174},{7,17,1,1,179},{8,17,1,1,174},{3,18,1,1,176},{4,18,2,1,179},{6,18,2,1,178},{8,18,1,1,179},{9,18,1,1,175},{10,18,1,1,174},{14,18,1,1,216},{15,18,1,1,174},{16,18,1,1,176},{17,18,7,1,179},{24,18,1,1,174},{2,19,1,1,175},{3,19,22,1,178},{25,19,5,1,175},{2,20,28,4,178},{2,24,1,1,176},{3,24,5,1,179},{8,24,6,1,178},{14,24,9,1,179},{23,24,1,1,178},{24,24,5,1,179},{29,24,1,1,176}},{{5,4,1,3,214},{6,4,1,1,217},{6,5,1,1,218},{7,5,1,1,217},{6,6,2,2,218},{8,6,1,1,214},{5,7,1,1,219},{8,7,1,2,220},{13,7,3,1,221},{16,7,1,1,217},{17,7,1,1,213},{23,7,2,1,213},{4,8,1,1,219},{5,8,3,1,218},{9,8,1,1,219},{13,8,1,1,221},{14,8,1,1,218},{15,8,1,1,215},{16,8,2,1,218},{18,8,1,1,217},{19,8,1,1,214},{20,8,1,1,219},{21,8,1,1,222},{22,8,4,1,218},{26,8,1,1,222},{27,8,1,1,219},{28,8,1,1,214},{3,9,1,1,213},{4,9,2,1,218},{6,9,1,1,215},{7,9,1,1,222},{8,9,2,2,218},{10,9,1,1,213},{14,9,1,1,222},{15,9,14,1,218},{29,9,1,2,223},{3,10,1,1,214},{4,10,1,2,218},{5,10,1,1,219},{7,10,1,1,217},{10,10,1,1,215},{14,10,15,1,218},{3,11,1,1,213},{5,11,1,1,221},{8,11,1,1,219},{9,11,1,1,218},{10,11,1,1,214},{13,11,1,1,213},{14,11,1,1,218},{15,11,1,1,215},{16,11,1,1,218},{17,11,1,1,222},{18,11,2,1,213},{20,11,1,1,214},{21,11,2,1,219},{23,11,2,1,222},{25,11,2,1,219},{27,11,1,1,214},{28,11,1,1,213},{4,12,1,1,217},{5,12,1,1,218},{7,12,1,1,213},{8,12,1,1,218},{9,12,1,1,214},{14,12,1,1,223},{16,12,1,1,223},{5,13,1,1,217},{6,13,1,1,221},{7,13,2,1,214},{2,19,1,1,224},{3,19,2,1,225},{5,19,3,1,226},{8,19,1,1,225},{9,19,4,1,226},{13,19,1,1,225},{14,19,6,1,226},{20,19,1,1,225},{21,19,3,1,226},{24,19,1,1,225},{25,19,3,1,226},{28,19,1,1,227},{29,19,1,1,226},{2,20,28,3,228},{2,23,1,1,224},{3,23,1,1,225},{4,23,2,1,226},{6,23,2,1,225},{8,23,1,1,226},{9,23,4,1,225},{13,23,1,1,226},{14,23,2,1,225},{16,23,1,1,226},{17,23,1,1,225},{18,23,1,1,227},{19,23,2,1,228},{21,23,2,1,229},{23,23,1,1,227},{24,23,1,4,228},{25,23,1,1,229},{26,23,2,1,226},{28,23,2,1,227},{19,24,1,1,228},{20,24,1,1,229},{25,24,1,1,226},{18,25,2,1,230},{20,25,1,1,223},{25,25,1,2,231},{17,26,1,1,224},{18,26,1,1,228},{19,26,1,1,223},{18,27,1,1,226},{24,27,1,1,229},{25,27,1,1,225}},{{15,4,1,1,232},{15,5,2,1,19},{15,6,1,2,19},{16,6,1,1,17},{17,6,1,1,19},{16,7,2,1,17},{18,7,1,3,16},{14,8,1,1,16},{15,8,3,1,17},{19,8,1,1,233},{13,9,1,1,16},{14,9,4,1,17},{19,9,1,1,19},{20,9,1,1,18},{12,10,1,3,234},{13,10,3,1,17},{16,10,1,1,13},{17,10,1,1,19},{18,10,2,1,17},{20,10,1,1,13},{13,11,2,1,17},{15,11,1,1,13},{17,11,3,1,17},{20,11,1,1,16},{13,12,1,1,17},{14,12,1,1,16},{17,12,1,1,18},{18,12,1,2,19},{19,12,1,2,17},{20,12,1,1,19},{13,13,1,1,16},{14,13,1,1,17},{15,13,1,1,18},{17,13,1,1,233},{20,13,1,1,18},{14,14,2,1,19},{17,14,1,1,16},{18,14,1,1,17},{19,14,1,1,18},{15,15,1,1,13},{17,15,1,1,234},{18,15,1,1,18},{4,19,1,1,233},{6,19,1,1,233},{7,19,1,1,235},{8,19,1,1,233},{9,19,1,1,235},{10,19,1,1,233},{11,19,1,1,236},{12,19,1,1,237},{13,19,1,1,234},{14,19,3,1,237},{17,19,2,1,236},{19,19,1,1,234},{20,19,1,1,233},{2,20,1,1,238},{3,20,3,1,237},{6,20,1,1,238},{7,20,14,1,239},{21,20,7,1,238},{28,20,1,1,236},{2,21,1,1,239},{3,21,1,1,237},{4,21,1,1,240},{5,21,1,1,233},{6,21,1,1,236},{7,21,1,1,239},{8,21,3,1,236},{11,21,1,1,237},{12,21,1,1,239},{13,21,1,1,237},{14,21,2,1,236},{16,21,1,1,238},{17,21,1,2,239},{18,21,1,2,238},{19,21,1,2,239},{20,21,1,3,237},{21,21,6,1,236},{27,21,2,1,237},{29,21,1,1,236},{2,22,1,1,234},{3,22,1,1,236},{4,22,2,1,235},{6,22,2,1,236},{12,22,1,1,237},{13,22,1,1,236},{16,22,1,1,234},{21,22,6,1,235},{27,22,1,1,233},{28,22,1,1,235},{29,22,1,1,233},{12,23,1,1,233},{13,23,1,1,239},{14,23,2,1,234},{16,23,4,1,239},{13,24,1,1,236},{14,24,5,1,239},{19,24,1,1,234},{13,25,1,1,234},{14,25,3,1,239},{17,25,1,1,238},{18,25,1,1,234},{14,26,1,1,236},{15,26,1,1,239},{16,26,1,1,237},{17,26,1,1,233}},{{11,2,1,2,241},{12,2,8,1,6},{20,2,1,1,241},{12,3,9,1,6},{21,3,1,1,241},{11,4,1,1,242},{12,4,1,1,4},{13,4,1,1,8},{14,4,1,3,6},{15,4,1,1,8},{16,4,3,1,4},{19,4,1,1,8},{20,4,2,1,6},{22,4,1,1,3},{13,5,1,1,3},{15,5,1,1,3},{19,5,1,1,243},{20,5,3,1,6},{23,5,1,1,3},{11,6,1,1,242},{12,6,1,1,3},{13,6,1,1,8},{15,6,1,1,8},{16,6,1,1,3},{17,6,1,1,244},{20,6,1,1,243},{21,6,3,1,6},{24,6,1,1,3},{11,7,1,1,241},{12,7,5,2,6},{17,7,1,1,241},{21,7,1,1,243},{22,7,2,1,6},{24,7,1,1,4},{10,8,1,1,243},{11,8,1,1,3},{17,8,1,1,3},{18,8,1,1,243},{22,8,1,1,11},{23,8,1,1,4},{9,9,1,1,7},{10,9,1,1,8},{11,9,7,1,6},{18,9,1,1,8},{19,9,1,1,7},{8,10,1,1,4},{9,10,11,1,6},{20,10,1,1,4},{7,11,1,1,7},{8,11,13,2,6},{21,11,1,1,7},{6,12,1,1,243},{7,12,1,1,8},{21,12,1,1,118},{6,13,1,1,242},{7,13,15,3,6},{22,13,1,1,7},{6,14,1,2,3},{22,14,1,2,3},{6,17,1,1,243},{7,17,15,1,242},{22,17,1,1,243},{6,18,1,2,8},{7,18,15,2,6},{22,18,1,1,245},{22,19,1,1,8},{6,20,1,1,242},{7,20,15,1,244},{22,20,1,1,242},{6,22,1,1,3},{7,22,15,1,8},{22,22,1,1,3},{6,23,1,1,118},{7,23,15,2,6},{22,23,1,1,118},{6,24,1,1,244},{22,24,1,1,244},{7,25,14,1,6},{21,25,1,1,8},{7,26,1,1,7},{8,26,13,1,6},{21,26,1,1,7},{8,27,1,1,241},{9,27,11,1,6},{20,27,1,1,4},{9,28,1,1,7},{10,28,1,1,8},{11,28,7,1,6},{18,28,1,1,8},{19,28,1,1,7},{10,29,1,1,243},{11,29,1,1,4},{12,29,1,1,8},{13,29,3,1,6},{16,29,1,1,8},{17,29,1,1,4},{18,29,1,1,243}},{{7,6,1,6,246},{8,6,2,1,247},{10,6,5,1,248},{15,6,1,6,233},{16,6,1,1,246},{17,6,4,1,248},{21,6,1,1,246},{22,6,1,1,249},{23,6,1,1,233},{8,7,7,4,247},{16,7,7,1,247},{23,7,1,1,248},{16,8,1,2,248},{17,8,7,2,247},{24,8,1,2,246},{16,10,8,1,247},{24,10,1,1,249},{8,11,2,1,247},{10,11,5,1,248},{16,11,7,1,248},{23,11,1,1,249},{7,12,1,1,250},{8,12,1,1,249},{9,12,1,1,234},{9,15,2,1,233},{22,15,2,1,233},{25,15,1,1,233},{2,16,2,1,237},{4,16,1,1,236},{6,16,2,1,233},{8,16,1,1,234},{9,16,2,1,238},{11,16,2,1,237},{13,16,1,1,238},{14,16,8,1,237},{22,16,4,1,238},{26,16,1,1,237},{27,16,1,1,236},{28,16,1,1,233},{2,17,26,2,238},{28,17,1,1,237},{28,18,1,1,236},{2,19,3,4,238},{5,19,2,1,236},{7,19,1,1,237},{8,19,21,1,238},{29,19,1,1,237},{8,20,1,1,234},{9,20,9,1,238},{18,20,2,1,237},{20,20,7,1,238},{27,20,2,1,237},{29,20,1,1,238},{5,21,1,2,233},{9,21,3,1,233},{12,21,1,2,237},{13,21,5,1,238},{20,21,1,1,233},{21,21,1,1,236},{22,21,4,1,238},{26,21,1,1,234},{13,22,2,1,238},{15,22,1,1,234},{16,22,1,1,236},{17,22,1,1,238},{22,22,2,2,238},{24,22,1,1,236},{25,22,1,1,233},{2,23,2,1,238},{4,23,1,1,236},{11,23,1,1,234},{12,23,1,1,238},{13,23,1,1,237},{14,23,3,1,234},{24,23,1,1,237},{25,23,1,2,234},{10,24,1,2,233},{11,24,2,1,238},{13,24,1,1,234},{22,24,3,1,237},{11,25,2,1,237}},{{14,2,1,1,23},{15,2,15,1,22},{14,3,16,1,22},{14,4,1,1,24},{15,4,14,1,22},{29,4,1,1,23},{15,5,1,1,24},{16,5,12,1,22},{28,5,1,1,23},{14,6,1,1,205},{16,6,1,1,24},{17,6,10,1,22},{27,6,1,1,23},{29,6,1,1,25},{8,7,2,1,206},{14,7,1,1,22},{15,7,1,1,23},{17,7,3,1,207},{20,7,1,1,205},{21,7,6,1,207},{28,7,1,1,25},{29,7,1,1,22},{7,8,1,1,208},{8,8,2,1,209},{10,8,1,1,210},{14,8,1,1,25},{15,8,1,1,22},{16,8,1,1,23},{17,8,2,1,25},{19,8,1,1,21},{21,8,2,1,25},{23,8,2,1,206},{25,8,2,1,25},{27,8,1,1,24},{28,8,2,1,22},{4,9,2,1,206},{7,9,1,1,211},{8,9,3,2,209},{11,9,1,1,208},{13,9,1,1,207},{15,9,1,1,23},{16,9,4,1,22},{20,9,1,2,206},{21,9,2,2,22},{23,9,1,2,207},{24,9,1,1,205},{25,9,5,3,22},{4,10,1,1,210},{5,10,1,1,206},{7,10,1,1,210},{11,10,1,1,211},{13,10,1,1,24},{14,10,1,1,212},{15,10,1,1,206},{16,10,3,1,22},{19,10,1,2,23},{24,10,1,1,25},{3,11,1,1,212},{4,11,1,1,209},{5,11,1,1,205},{6,11,1,1,24},{7,11,4,1,209},{11,11,1,1,210},{12,11,1,1,205},{13,11,1,1,210},{14,11,1,1,209},{15,11,1,1,208},{16,11,1,1,25},{17,11,2,1,22},{21,11,2,1,206},{24,11,1,1,205},{2,12,1,1,208},{3,12,12,1,209},{15,12,1,1,210},{17,12,1,1,23},{18,12,2,1,22},{20,12,4,1,23},{24,12,6,1,22},{2,13,1,1,210},{3,13,2,1,209},{5,13,1,1,210},{6,13,2,1,23},{8,13,1,1,210},{9,13,7,1,209},{16,13,1,1,211},{17,13,1,1,206},{18,13,12,9,22},{2,14,3,2,209},{5,14,1,1,206},{12,14,1,1,21},{13,14,3,2,209},{16,14,1,9,212},{5,15,1,1,205},{6,15,3,1,207},{9,15,4,1,212},{2,16,14,1,209},{2,17,3,3,209},{5,17,1,1,25},{6,17,1,1,21},{7,17,1,1,25},{8,17,1,1,208},{9,17,3,1,212},{12,17,1,1,210},{13,17,3,1,209},{5,18,1,1,85},{12,18,1,1,206},{13,18,1,1,210},{14,18,2,1,209},{5,19,1,1,212},{6,19,2,1,211},{8,19,1,1,212},{9,19,7,1,209},{2,20,14,1,209},{2,21,3,2,209},{5,21,1,2,206},{9,21,1,2,206},{10,21,2,2,207},{12,21,1,2,211},{13,21,1,2,210},{14,21,2,2,209},{18,22,11,1,22},{29,22,1,1,206},{2,23,1,1,212},{3,23,2,1,209},{5,23,4,1,210},{9,23,7,1,209},{16,23,1,1,208},{18,23,10,1,23},{28,23,1,1,206},{3,24,1,1,210},{4,24,11,1,209},{15,24,1,1,212},{3,25,1,1,211},{4,25,1,1,209},{5,25,1,1,25},{6,25,1,1,208},{7,25,4,1,209},{11,25,1,1,210},{12,25,1,1,208},{13,25,1,1,212},{14,25,1,1,209},{4,26,1,1,210},{5,26,1,1,207},{7,26,1,1,210},{8,26,3,2,209},{11,26,1,1,211},{13,26,1,1,24},{14,26,1,1,211},{5,27,1,1,206},{7,27,1,1,211},{13,27,1,1,206},{8,28,2,1,209},{10,28,1,1,212}},{{8,5,1,1,251},{9,5,2,1,252},{11,5,8,1,57},{19,5,1,1,61},{20,5,1,1,89},{21,5,1,1,253},{22,5,1,1,254},{8,6,1,1,255},{9,6,1,1,252},{10,6,1,1,61},{11,6,11,1,57},{22,6,1,1,252},{8,7,1,1,252},{9,7,2,1,253},{11,7,8,1,61},{19,7,1,1,89},{20,7,2,1,60},{8,8,1,1,254},{9,8,1,1,233},{10,8,1,1,254},{11,8,8,1,253},{8,9,1,2,255},{9,9,2,1,252},{11,9,9,2,57},{20,9,1,1,255},{21,9,1,1,59},{22,9,1,2,89},{9,10,1,1,252},{10,10,1,1,61},{20,10,2,1,59},{8,11,3,1,254},{11,11,1,1,89},{12,11,6,1,253},{18,11,1,1,89},{8,12,1,1,252},{9,12,2,1,253},{11,12,8,1,251},{19,12,1,1,253},{20,12,2,1,254},{8,13,1,1,255},{9,13,1,1,252},{10,13,1,1,61},{11,13,11,1,57},{22,13,1,1,61},{8,14,1,1,251},{9,14,1,1,253},{10,14,1,1,89},{11,14,8,1,59},{19,14,3,1,252},{22,14,1,1,254},{8,18,4,1,233},{12,18,1,1,234},{13,18,3,1,236},{16,18,1,1,233},{2,19,2,1,237},{4,19,4,1,236},{8,19,12,1,238},{20,19,1,1,237},{2,20,1,1,238},{3,20,1,1,237},{4,20,17,1,238},{21,20,2,1,237},{23,20,1,1,236},{24,20,4,1,233},{28,20,1,1,236},{29,20,1,1,237},{2,21,2,1,237},{4,21,3,1,238},{7,21,1,1,237},{8,21,12,1,238},{20,21,1,1,237},{21,21,1,1,238},{22,21,1,1,237},{23,21,1,1,234},{2,22,1,1,233},{3,22,1,1,234},{4,22,1,1,236},{5,22,1,1,237},{6,22,1,1,238},{7,22,1,1,236},{8,22,1,1,237},{9,22,2,1,236},{11,22,1,1,234},{12,22,1,2,237},{13,22,7,1,238},{20,22,1,1,233},{21,22,1,3,237},{22,22,1,1,233},{6,23,1,1,236},{7,23,1,1,238},{8,23,1,1,236},{9,23,1,1,234},{13,23,6,1,238},{19,23,1,1,234},{22,23,1,1,234},{8,24,2,1,233},{12,24,6,1,238},{18,24,1,1,236},{22,24,1,2,236},{12,25,1,1,236},{13,25,3,1,237},{16,25,1,1,234},{17,25,1,1,233},{21,25,1,1,234},{22,26,1,1,237},{23,26,1,1,233}},{{2,2,3,1,256},{5,2,1,1,257},{26,2,1,1,257},{27,2,3,1,256},{2,3,1,2,256},{3,3,1,1,258},{4,3,1,1,257},{5,3,1,1,259},{26,3,1,1,259},{27,3,1,1,257},{28,3,1,1,258},{29,3,1,2,256},{3,4,1,1,257},{28,4,1,1,257},{2,5,1,1,257},{14,5,1,1,259},{15,5,2,1,260},{17,5,1,1,259},{29,5,1,1,257},{12,6,1,1,259},{13,6,1,1,261},{14,6,1,1,262},{15,6,2,1,6},{17,6,1,1,262},{18,6,1,1,261},{19,6,1,1,259},{12,7,1,1,262},{13,7,6,1,6},{19,7,1,1,262},{10,8,1,1,261},{11,8,9,1,6},{20,8,1,1,263},{21,8,1,1,264},{10,9,1,1,263},{11,9,10,2,6},{21,9,1,1,262},{10,10,1,1,262},{21,10,1,1,260},{10,11,1,1,265},{11,11,1,1,266},{12,11,2,1,118},{14,11,4,1,6},{18,11,2,1,118},{20,11,1,1,266},{21,11,1,1,265},{14,12,1,1,267},{15,12,2,1,6},{17,12,1,2,261},{14,13,1,1,261},{15,13,2,1,263},{9,14,1,1,265},{10,14,1,1,266},{11,14,2,1,262},{13,14,4,1,263},{17,14,1,1,258},{18,14,1,1,263},{19,14,2,1,262},{21,14,1,1,266},{22,14,1,1,265},{9,15,1,1,263},{10,15,1,1,6},{11,15,1,2,262},{12,15,2,1,261},{14,15,1,1,259},{15,15,2,1,262},{17,15,1,1,259},{18,15,1,1,268},{19,15,1,1,261},{20,15,1,2,262},{21,15,1,1,6},{22,15,1,1,262},{9,16,1,1,265},{10,16,1,1,266},{12,16,3,1,263},{15,16,2,1,6},{17,16,3,1,263},{21,16,1,1,266},{22,16,1,1,265},{13,17,2,1,265},{15,17,2,1,262},{17,17,2,1,265},{15,18,2,1,269},{11,19,1,1,265},{12,19,1,1,268},{15,19,2,3,262},{19,19,2,1,265},{11,20,1,1,270},{12,20,1,1,263},{13,20,1,1,259},{18,20,1,1,265},{19,20,1,1,118},{20,20,1,1,270},{8,21,1,3,259},{9,21,1,1,268},{11,21,1,2,271},{12,21,1,1,6},{13,21,1,1,263},{14,21,1,1,268},{17,21,1,1,259},{18,21,1,1,262},{19,21,1,1,6},{20,21,1,2,271},{22,21,1,1,268},{23,21,1,3,259},{9,22,1,1,263},{10,22,1,1,261},{12,22,2,1,6},{14,22,4,1,263},{18,22,2,1,6},{21,22,1,1,261},{22,22,1,1,263},{9,23,2,1,263},{11,23,1,1,272},{12,23,8,1,6},{20,23,1,1,272},{21,23,2,1,263},{6,24,1,1,268},{7,24,3,1,263},{10,24,12,1,6},{22,24,3,1,263},{25,24,1,1,268},{7,25,1,1,261},{8,25,16,1,6},{24,25,1,1,261},{2,26,1,1,257},{8,26,1,1,261},{9,26,1,1,262},{10,26,12,1,260},{22,26,1,1,262},{23,26,1,1,261},{29,26,1,1,257},{2,27,1,2,256},{3,27,1,1,257},{28,27,1,1,257},{29,27,1,2,256},{3,28,1,1,258},{4,28,1,1,257},{5,28,1,1,259},{26,28,1,1,259},{27,28,1,1,257},{28,28,1,1,258},{2,29,3,1,256},{5,29,1,1,257},{26,29,1,1,257},{27,29,3,1,256}},{{14,2,1,1,97},{15,2,15,1,92},{14,3,16,1,92},{14,4,1,1,95},{15,4,14,1,92},{29,4,1,1,97},{15,5,1,1,95},{16,5,12,1,92},{28,5,1,1,97},{14,6,1,1,205},{16,6,1,1,95},{17,6,10,1,92},{27,6,1,1,97},{29,6,1,1,273},{8,7,2,1,206},{14,7,1,1,92},{15,7,1,1,97},{17,7,3,1,207},{20,7,1,1,205},{21,7,6,1,207},{28,7,1,1,273},{29,7,1,1,92},{7,8,1,1,200},{8,8,2,1,204},{10,8,1,1,203},{14,8,1,1,273},{15,8,1,1,92},{16,8,1,1,97},{17,8,2,1,273},{19,8,1,1,206},{21,8,2,1,273},{23,8,2,1,206},{25,8,2,1,273},{27,8,1,1,95},{28,8,2,1,92},{4,9,2,1,206},{7,9,1,1,201},{8,9,3,2,204},{11,9,1,1,200},{13,9,1,1,207},{15,9,1,1,97},{16,9,4,1,92},{20,9,1,2,206},{21,9,2,2,92},{23,9,1,2,207},{24,9,1,1,205},{25,9,5,3,92},{4,10,1,1,203},{5,10,1,1,206},{7,10,1,1,203},{11,10,1,1,201},{13,10,1,1,95},{14,10,1,1,202},{15,10,1,1,206},{16,10,3,1,92},{19,10,1,2,97},{24,10,1,1,273},{3,11,1,1,202},{4,11,1,1,204},{5,11,2,1,205},{7,11,4,1,204},{11,11,1,1,203},{12,11,1,1,205},{13,11,1,1,203},{14,11,1,1,204},{15,11,1,1,200},{16,11,1,1,273},{17,11,2,1,92},{21,11,2,1,206},{24,11,1,1,205},{2,12,1,1,200},{3,12,4,2,204},{7,12,2,1,203},{9,12,6,1,204},{15,12,1,1,203},{17,12,1,1,97},{18,12,2,1,92},{20,12,4,1,97},{24,12,6,1,92},{2,13,1,1,203},{7,13,1,3,203},{9,13,1,1,203},{10,13,6,1,204},{16,13,1,1,201},{17,13,1,1,206},{18,13,12,9,92},{2,14,5,3,204},{10,14,1,1,203},{11,14,5,2,204},{16,14,1,9,202},{7,16,1,1,201},{11,16,1,1,203},{12,16,4,1,204},{2,17,4,1,204},{6,17,1,1,202},{11,17,1,1,97},{12,17,1,1,202},{13,17,3,2,204},{2,18,3,3,204},{5,18,1,3,203},{9,18,1,1,201},{11,18,1,1,206},{12,18,1,1,200},{8,19,1,1,202},{9,19,1,1,203},{13,19,1,1,203},{14,19,2,3,204},{7,20,1,1,202},{8,20,2,2,204},{10,20,1,1,201},{13,20,1,1,202},{2,21,4,2,204},{7,21,1,1,273},{10,21,1,1,203},{12,21,1,1,200},{13,21,1,1,203},{6,22,1,1,202},{8,22,1,1,202},{9,22,1,2,204},{10,22,1,1,206},{11,22,1,1,200},{12,22,4,2,204},{18,22,11,1,92},{29,22,1,1,206},{2,23,1,1,202},{3,23,4,1,204},{7,23,1,1,202},{8,23,1,1,201},{10,23,1,1,201},{11,23,1,1,203},{16,23,1,1,200},{18,23,10,1,97},{28,23,1,1,206},{3,24,1,1,203},{4,24,11,1,204},{15,24,1,1,202},{3,25,1,1,201},{4,25,1,1,204},{5,25,1,1,273},{6,25,1,1,200},{7,25,4,1,204},{11,25,1,1,203},{12,25,1,1,200},{13,25,1,1,202},{14,25,1,1,204},{4,26,1,1,203},{5,26,1,1,207},{7,26,1,1,203},{8,26,3,2,204},{11,26,1,1,201},{13,26,1,1,95},{14,26,1,1,201},{5,27,1,1,206},{7,27,1,1,201},{13,27,1,1,206},{8,28,2,1,204},{10,28,1,1,202}},{{7,2,5,1,274},{12,2,1,1,275},{14,2,4,1,276},{19,2,1,1,275},{20,2,5,1,274},{7,3,1,10,277},{8,3,4,10,278},{12,3,1,10,279},{14,3,4,12,57},{19,3,1,10,279},{20,3,4,10,278},{24,3,1,10,277},{8,13,4,1,280},{20,13,4,1,280},{5,14,3,1,281},{8,14,3,1,282},{11,14,3,1,281},{18,14,3,1,281},{21,14,3,1,282},{24,14,3,1,281},{5,15,1,6,276},{6,15,20,3,57},{26,15,1,6,276},{6,18,3,3,57},{9,18,1,1,276},{10,18,12,1,281},{22,18,1,1,276},{23,18,3,3,57},{9,19,1,2,282},{11,19,1,1,275},{12,19,8,1,280},{20,19,1,1,275},{22,19,1,2,282},{10,20,1,2,275},{11,20,10,1,278},{21,20,1,2,275},{5,21,1,1,281},{6,21,3,1,59},{9,21,1,1,283},{11,21,1,1,278},{12,21,1,1,277},{13,21,1,1,278},{14,21,1,1,277},{15,21,2,1,278},{17,21,1,1,277},{18,21,1,1,278},{19,21,1,1,277},{20,21,1,1,278},{22,21,1,1,283},{23,21,3,1,59},{26,21,1,1,281},{5,23,2,1,281},{8,23,1,1,281},{9,23,1,1,274},{13,23,1,1,274},{14,23,1,1,276},{15,23,2,1,284},{17,23,1,1,276},{18,23,1,1,274},{22,23,1,1,274},{23,23,1,1,281},{25,23,2,1,281},{5,24,2,1,59},{7,24,1,1,284},{8,24,1,2,57},{9,24,1,1,283},{13,24,1,1,282},{14,24,1,5,57},{15,24,2,5,60},{17,24,1,5,57},{18,24,1,1,282},{22,24,1,1,283},{23,24,1,2,57},{24,24,1,1,284},{25,24,2,1,59},{5,25,1,1,281},{6,25,1,1,59},{7,25,1,1,60},{9,25,1,1,284},{13,25,1,1,283},{18,25,1,1,283},{22,25,1,1,284},{24,25,1,1,60},{25,25,1,1,59},{26,25,1,1,281},{5,26,1,1,284},{6,26,1,1,89},{8,26,1,1,61},{9,26,1,1,275},{13,26,1,2,279},{18,26,1,2,279},{22,26,1,1,275},{23,26,1,1,61},{25,26,1,1,89},{26,26,1,1,284},{13,28,1,1,60},{18,28,1,1,60},{13,29,1,1,275},{14,29,1,1,276},{15,29,2,1,284},{17,29,1,1,276},{18,29,1,1,275}},{{7,2,18,3,285},{7,5,7,1,286},{14,5,4,16,285},{18,5,7,1,286},{13,6,1,1,287},{18,6,1,1,287},{7,7,1,1,281},{8,7,4,1,276},{12,7,1,1,282},{13,7,1,15,288},{18,7,1,15,288},{19,7,1,1,282},{20,7,4,1,276},{24,7,1,1,281},{7,8,5,13,276},{12,8,1,13,281},{19,8,1,13,281},{20,8,5,13,276},{5,15,1,1,289},{6,15,1,1,288},{25,15,1,1,288},{26,15,1,1,289},{4,16,1,1,290},{5,16,1,2,285},{26,16,1,2,285},{27,16,1,1,290},{4,17,1,1,286},{27,17,1,1,286},{3,18,1,1,287},{4,18,1,2,285},{5,18,1,2,286},{26,18,1,2,286},{27,18,1,2,285},{28,18,1,1,287},{3,19,1,1,286},{28,19,1,1,286},{2,20,1,1,289},{3,20,3,1,285},{26,20,3,1,285},{29,20,1,1,289},{2,21,4,1,286},{7,21,5,1,281},{12,21,1,1,282},{14,21,4,1,286},{19,21,1,1,282},{20,21,5,1,281},{26,21,4,1,286},{8,22,1,1,291},{11,22,1,1,291},{20,22,1,1,291},{23,22,1,1,291},{7,23,1,1,281},{8,23,1,7,276},{9,23,1,7,290},{10,23,1,5,284},{11,23,1,7,276},{12,23,1,2,282},{19,23,1,2,282},{20,23,1,7,276},{21,23,1,5,284},{22,23,1,7,290},{23,23,1,7,276},{24,23,1,1,281},{7,24,1,3,282},{24,24,1,3,282},{12,25,1,2,283},{19,25,1,2,283},{7,27,1,1,283},{12,27,1,1,290},{19,27,1,1,290},{24,27,1,1,283},{7,28,1,1,284},{10,28,1,2,283},{12,28,1,1,287},{19,28,1,1,287},{21,28,1,2,283},{24,28,1,1,284},{7,29,1,1,287},{24,29,1,1,287}},{{14,2,1,1,65},{15,2,15,1,67},{14,3,16,1,67},{14,4,1,1,66},{15,4,14,1,67},{29,4,1,1,65},{15,5,1,1,66},{16,5,12,1,67},{28,5,1,1,65},{14,6,1,1,292},{16,6,1,1,66},{17,6,10,1,67},{27,6,1,1,65},{29,6,1,1,64},{8,7,2,1,293},{14,7,1,1,67},{15,7,1,1,65},{17,7,3,1,294},{20,7,1,1,292},{21,7,6,1,294},{28,7,1,1,64},{29,7,1,1,67},{7,8,1,1,284},{8,8,2,1,276},{10,8,1,1,281},{14,8,1,1,64},{15,8,1,1,67},{16,8,1,1,65},{17,8,2,1,64},{19,8,1,1,293},{21,8,2,1,64},{23,8,2,1,293},{25,8,2,1,64},{27,8,1,1,66},{28,8,2,1,67},{4,9,2,1,293},{7,9,1,1,283},{8,9,3,2,276},{11,9,1,1,284},{13,9,1,1,294},{15,9,1,1,65},{16,9,3,2,67},{19,9,1,1,295},{20,9,1,2,293},{21,9,2,2,67},{23,9,1,1,294},{24,9,1,1,292},{25,9,5,3,67},{4,10,1,1,281},{5,10,1,1,293},{7,10,1,1,281},{11,10,1,1,283},{13,10,1,1,292},{14,10,1,1,282},{15,10,1,1,293},{19,10,1,2,296},{23,10,2,1,294},{3,11,1,1,282},{4,11,1,1,276},{5,11,2,1,292},{7,11,4,1,276},{11,11,1,1,281},{12,11,1,1,292},{13,11,1,1,281},{14,11,1,1,276},{15,11,1,1,284},{16,11,1,1,64},{17,11,2,1,67},{21,11,2,1,293},{24,11,1,1,292},{2,12,1,1,284},{3,12,12,1,276},{15,12,1,1,281},{17,12,1,1,65},{18,12,2,1,67},{20,12,4,1,65},{24,12,6,1,67},{2,13,1,1,281},{3,13,7,1,276},{10,13,1,1,281},{11,13,5,3,276},{16,13,1,1,283},{17,13,1,1,293},{18,13,12,9,67},{2,14,7,1,276},{9,14,1,1,283},{10,14,1,1,282},{16,14,1,9,282},{2,15,6,2,276},{8,15,1,1,281},{10,15,1,1,281},{9,16,1,1,284},{10,16,2,1,276},{12,16,1,1,281},{13,16,3,1,276},{2,17,5,1,276},{7,17,1,1,284},{12,17,1,1,284},{13,17,1,1,281},{14,17,2,1,276},{2,18,4,1,276},{6,18,1,1,283},{12,18,1,1,281},{13,18,3,1,276},{2,19,3,1,276},{5,19,1,1,281},{6,19,1,1,294},{7,19,2,1,283},{11,19,1,1,282},{12,19,4,1,276},{2,20,7,1,276},{10,20,1,1,283},{11,20,5,1,276},{2,21,6,2,276},{8,21,1,1,282},{9,21,1,1,293},{10,21,6,2,276},{8,22,1,1,292},{9,22,1,1,281},{18,22,11,1,67},{29,22,1,1,293},{2,23,1,1,282},{3,23,5,1,276},{8,23,1,1,281},{9,23,7,1,276},{16,23,1,1,284},{18,23,10,1,65},{28,23,1,1,293},{3,24,1,1,281},{4,24,11,1,276},{15,24,1,1,282},{3,25,1,1,283},{4,25,1,1,276},{5,25,1,2,294},{6,25,1,1,284},{7,25,4,1,276},{11,25,1,1,281},{12,25,1,1,284},{13,25,1,1,282},{14,25,1,1,276},{4,26,1,1,281},{7,26,1,1,281},{8,26,3,2,276},{11,26,1,1,283},{13,26,1,1,292},{14,26,1,1,283},{5,27,1,1,293},{7,27,1,1,283},{13,27,1,1,293},{8,28,2,1,276},{10,28,1,1,282}},{{19,4,1,1,297},{20,4,1,1,298},{16,5,1,1,299},{17,5,1,1,297},{19,5,1,1,299},{20,5,1,1,300},{23,5,1,1,299},{24,5,1,2,297},{16,6,1,1,301},{17,6,1,1,300},{18,6,1,2,297},{20,6,1,1,302},{22,6,1,1,301},{23,6,1,1,300},{17,7,1,1,299},{19,7,1,1,299},{20,7,1,1,301},{21,7,1,1,297},{22,7,1,1,299},{23,7,1,1,297},{7,8,10,1,303},{17,8,1,1,194},{18,8,1,1,301},{19,8,3,1,300},{22,8,1,1,297},{24,8,1,1,303},{6,9,1,1,298},{7,9,15,1,300},{22,9,2,1,299},{24,9,1,1,300},{25,9,1,1,301},{6,10,1,1,303},{7,10,10,1,297},{17,10,1,1,303},{18,10,1,1,301},{19,10,3,1,300},{22,10,1,1,297},{24,10,1,1,297},{25,10,1,1,303},{17,11,1,1,299},{18,11,1,2,297},{19,11,2,1,301},{21,11,3,1,297},{16,12,1,1,301},{17,12,1,1,300},{20,12,1,1,302},{22,12,1,1,301},{23,12,1,1,300},{24,12,1,2,297},{16,13,1,1,299},{17,13,1,1,297},{19,13,1,1,299},{20,13,1,1,300},{23,13,1,1,299},{19,14,1,1,297},{20,14,1,1,298},{12,16,2,1,303},{15,16,1,1,303},{10,17,1,1,304},{11,17,6,3,195},{17,17,1,2,305},{10,18,1,1,306},{2,19,1,1,304},{3,19,1,1,198},{4,19,3,1,302},{7,19,1,1,304},{8,19,1,1,198},{9,19,1,1,302},{10,19,1,1,198},{17,19,1,1,197},{18,19,1,1,199},{19,19,1,1,302},{20,19,5,1,303},{25,19,1,1,302},{26,19,1,1,197},{27,19,2,1,304},{29,19,1,1,302},{2,20,28,3,195},{2,23,1,1,302},{3,23,1,1,198},{4,23,1,1,302},{5,23,2,1,305},{7,23,1,1,304},{8,23,1,1,306},{9,23,1,1,198},{10,23,16,1,195},{26,23,1,1,304},{27,23,2,1,302},{29,23,1,1,303},{10,24,1,1,199},{11,24,1,1,198},{12,24,2,1,195},{14,24,1,1,306},{15,24,1,1,302},{16,24,2,1,198},{18,24,3,1,195},{21,24,1,1,198},{22,24,3,1,195},{25,24,1,1,302},{11,25,1,1,303},{12,25,1,1,195},{13,25,1,1,198},{14,25,1,1,199},{18,25,1,1,303},{19,25,2,1,195},{21,25,1,2,306},{22,25,1,1,195},{23,25,1,1,307},{24,25,1,1,195},{12,26,1,1,306},{13,26,1,1,195},{14,26,1,2,303},{18,26,2,1,198},{20,26,1,1,303},{22,26,1,1,304},{23,26,1,1,302},{24,26,1,1,198},{12,27,1,1,302},{13,27,1,1,198},{18,27,2,1,306},{20,27,1,1,304},{21,27,1,1,199},{23,27,1,1,303},{24,27,1,1,302}},{{13,2,1,1,308},{14,2,1,1,309},{15,2,2,1,310},{17,2,1,1,309},{18,2,1,1,308},{12,3,1,1,308},{13,3,1,1,309},{14,3,1,1,311},{15,3,2,1,131},{17,3,1,1,311},{18,3,1,1,309},{19,3,1,1,85},{12,4,1,1,312},{13,4,1,25,311},{14,4,4,12,131},{18,4,1,25,311},{19,4,1,1,313},{12,5,1,23,314},{19,5,1,23,314},{14,16,1,13,131},{15,16,2,14,315},{17,16,1,13,131},{9,25,1,1,308},{10,25,1,1,316},{21,25,1,1,316},{22,25,1,1,308},{8,26,1,1,308},{9,26,2,1,310},{21,26,2,1,310},{23,26,1,1,308},{7,27,1,1,308},{8,27,1,1,310},{9,27,1,1,311},{10,27,1,2,310},{21,27,1,2,310},{22,27,1,1,311},{23,27,1,1,310},{24,27,1,1,308},{6,28,1,1,308},{7,28,1,1,310},{8,28,1,1,311},{9,28,1,1,131},{12,28,1,1,317},{19,28,1,1,317},{22,28,1,1,131},{23,28,1,1,311},{24,28,1,1,310},{25,28,1,1,308},{6,29,1,1,316},{7,29,4,1,310},{12,29,1,1,312},{13,29,2,1,310},{17,29,2,1,310},{19,29,1,1,312},{21,29,4,1,310},{25,29,1,1,316}},{{10,2,1,1,318},{11,2,1,1,319},{9,3,1,1,320},{10,3,1,1,321},{11,3,1,1,322},{12,3,1,1,319},{9,4,1,1,318},{10,4,2,1,321},{12,4,1,1,322},{13,4,1,1,319},{8,5,1,1,319},{9,5,4,1,321},{13,5,1,1,322},{14,5,1,1,319},{8,6,1,1,323},{9,6,5,1,321},{14,6,1,1,322},{15,6,1,1,319},{17,6,1,1,320},{8,7,1,2,324},{9,7,6,1,321},{15,7,1,1,318},{16,7,1,1,325},{17,7,1,1,321},{18,7,1,1,325},{9,8,8,2,321},{17,8,1,2,322},{18,8,1,1,320},{8,9,1,1,319},{18,9,1,1,326},{8,10,1,1,326},{9,10,1,1,322},{10,10,8,1,321},{18,10,1,1,322},{19,10,1,1,326},{9,11,1,1,318},{10,11,9,1,321},{19,11,1,1,318},{20,11,1,1,326},{9,12,1,1,326},{10,12,1,1,322},{11,12,9,1,321},{20,12,1,1,318},{21,12,1,1,326},{10,13,1,1,323},{11,13,10,1,321},{21,13,1,1,318},{22,13,1,1,326},{11,14,1,1,320},{12,14,10,1,321},{22,14,1,1,322},{23,14,1,1,326},{12,15,1,1,326},{13,15,1,1,322},{14,15,7,1,321},{21,15,1,1,322},{22,15,1,1,325},{11,16,1,1,323},{14,16,1,1,323},{15,16,1,1,325},{16,16,1,1,318},{17,16,2,1,322},{19,16,1,1,318},{20,16,1,1,324},{21,16,1,1,326},{10,17,1,2,85},{11,17,1,2,322},{12,17,1,1,318},{13,17,1,1,323},{17,17,1,1,326},{18,17,1,1,85},{12,18,2,1,321},{14,18,1,1,323},{11,19,1,1,327},{12,19,1,2,321},{13,19,1,2,322},{14,19,1,1,326},{7,20,1,1,326},{8,20,2,1,323},{10,20,1,1,324},{11,20,1,1,322},{14,20,1,1,324},{15,20,9,1,323},{24,20,1,1,326},{7,21,1,1,318},{8,21,16,1,321},{24,21,1,1,318},{6,22,1,1,326},{7,22,18,5,321},{25,22,1,1,326},{6,23,1,1,320},{25,23,1,1,320},{6,24,1,1,325},{25,24,1,1,325},{6,25,1,1,318},{25,25,1,1,318},{5,26,1,1,326},{6,26,1,1,322},{25,26,1,1,322},{26,26,1,1,326},{5,27,1,1,323},{6,27,20,2,321},{26,27,1,1,323},{5,28,1,1,325},{26,28,1,1,325},{5,29,1,1,327},{6,29,20,1,322},{26,29,1,1,327}},{{8,5,1,1,87},{9,5,1,1,91},{10,5,1,2,90},{11,5,2,1,57},{13,5,5,1,328},{18,5,1,1,57},{19,5,1,1,59},{20,5,2,1,90},{22,5,1,1,88},{8,6,2,1,87},{11,6,12,1,57},{23,6,1,1,303},{8,7,2,1,91},{10,7,1,1,88},{11,7,8,1,59},{19,7,1,1,61},{20,7,2,1,89},{22,7,1,1,88},{8,8,2,1,303},{11,8,8,1,303},{8,9,2,2,87},{10,9,1,2,90},{11,9,8,1,57},{19,9,1,1,59},{20,9,2,1,91},{22,9,1,1,90},{11,10,11,1,57},{22,10,1,1,59},{23,10,1,1,88},{8,11,2,1,90},{10,11,1,1,88},{11,11,8,1,61},{19,11,1,1,91},{20,11,2,1,60},{8,12,2,1,303},{11,12,8,1,302},{19,12,1,1,303},{8,13,2,2,87},{10,13,1,2,90},{11,13,9,1,57},{20,13,2,1,59},{22,13,1,1,61},{11,14,11,1,57},{22,14,1,1,59},{23,14,1,1,88},{8,15,1,1,90},{9,15,2,1,88},{11,15,8,1,89},{19,15,1,1,90},{20,15,2,1,85},{3,18,1,1,303},{13,18,2,1,303},{15,18,1,1,329},{2,19,2,1,330},{4,19,1,1,306},{5,19,1,1,331},{6,19,6,1,332},{12,19,5,1,330},{17,19,1,1,332},{18,19,11,1,331},{29,19,1,1,333},{2,20,28,1,330},{2,21,3,1,330},{5,21,1,1,304},{6,21,4,1,302},{10,21,1,1,332},{11,21,1,2,330},{12,21,1,1,332},{13,21,4,1,330},{17,21,1,1,331},{18,21,12,1,333},{2,22,1,1,331},{3,22,1,1,302},{4,22,1,1,331},{10,22,1,1,333},{12,22,1,1,302},{13,22,1,1,331},{14,22,3,1,330},{10,23,1,1,330},{11,23,1,1,332},{13,23,1,1,329},{14,23,2,4,330},{16,23,1,4,304},{10,24,1,1,332},{11,24,1,1,333},{13,24,1,1,333},{13,25,1,1,329},{13,26,1,1,303}},{{6,2,17,1,6},{23,2,1,3,270},{6,3,1,1,8},{7,3,16,1,6},{6,4,17,1,6},{6,5,1,1,334},{7,5,16,1,4},{23,5,1,1,11},{6,8,3,1,3},{9,8,1,1,10},{13,8,3,1,3},{16,8,1,1,10},{20,8,3,1,3},{23,8,1,1,11},{6,9,3,1,6},{9,9,1,2,4},{12,9,1,1,11},{13,9,3,2,6},{16,9,1,3,4},{20,9,3,3,6},{23,9,1,2,334},{6,10,1,2,8},{7,10,2,5,6},{9,11,1,1,269},{12,11,1,1,1},{13,11,1,1,8},{14,11,2,5,6},{23,11,1,1,4},{6,12,1,1,118},{9,12,1,2,3},{13,12,1,1,3},{16,12,1,1,269},{20,12,1,1,8},{21,12,2,4,6},{23,12,1,1,269},{6,13,1,2,3},{13,13,1,1,118},{16,13,1,1,3},{20,13,1,2,3},{23,13,1,2,3},{9,14,1,1,118},{13,14,1,1,3},{16,14,1,1,118},{6,15,1,1,4},{7,15,3,4,6},{10,15,1,1,1},{13,15,1,1,4},{16,15,1,1,8},{20,15,1,2,4},{23,15,1,1,118},{6,16,1,1,7},{10,16,1,1,11},{13,16,1,1,7},{14,16,3,3,6},{17,16,1,1,1},{21,16,3,3,6},{24,16,1,1,1},{6,17,1,1,11},{10,17,1,1,7},{13,17,1,1,11},{17,17,1,1,7},{20,17,1,1,7},{24,17,1,1,11},{6,18,1,1,1},{10,18,1,1,4},{13,18,1,1,1},{17,18,1,1,4},{20,18,1,1,1},{24,18,1,1,7},{7,19,1,1,3},{8,19,2,1,6},{10,19,1,1,3},{14,19,1,2,3},{15,19,2,2,6},{17,19,1,1,3},{21,19,1,1,8},{22,19,2,2,6},{24,19,1,1,4},{7,20,1,1,4},{8,20,3,3,6},{11,20,1,1,1},{17,20,1,1,8},{21,20,1,1,3},{24,20,1,1,3},{7,21,1,1,7},{11,21,1,1,7},{14,21,1,1,4},{15,21,3,3,6},{18,21,1,1,10},{21,21,1,1,4},{22,21,3,3,6},{25,21,1,1,11},{7,22,1,1,1},{11,22,1,1,4},{14,22,1,1,1},{18,22,1,1,4},{21,22,1,1,10},{25,22,1,1,7},{8,23,1,1,8},{9,23,2,1,6},{11,23,1,1,8},{18,23,1,1,3},{21,23,1,1,1},{25,23,1,1,8},{8,24,1,1,4},{9,24,3,2,6},{12,24,1,1,10},{15,24,1,1,3},{16,24,3,3,6},{19,24,1,1,1},{22,24,1,1,3},{23,24,1,1,6},{24,24,1,1,3},{25,24,1,1,4},{8,25,1,1,7},{12,25,1,1,3},{15,25,1,1,7},{19,25,1,2,4},{22,25,1,1,11},{23,25,1,1,10},{9,26,1,1,3},{10,26,3,3,6},{13,26,1,1,1},{15,26,1,1,1},{9,27,1,1,4},{13,27,1,1,4},{16,27,2,1,7},{18,27,1,1,1},{9,28,1,1,1},{13,28,1,1,3},{10,29,2,1,4},{12,29,1,1,11}},{{9,7,1,1,335},{10,7,1,2,336},{11,7,1,2,44},{12,7,6,1,46},{18,7,1,1,44},{19,7,2,1,41},{21,7,1,1,43},{9,8,1,1,337},{12,8,9,1,46},{21,8,1,1,41},{9,9,1,1,336},{10,9,1,2,338},{11,9,1,1,336},{12,9,1,1,43},{13,9,4,1,336},{17,9,1,1,43},{18,9,1,1,336},{9,10,1,1,339},{11,10,8,1,41},{19,10,2,1,336},{21,10,1,1,338},{9,11,1,1,337},{10,11,1,1,336},{11,11,1,1,44},{12,11,9,1,46},{21,11,1,1,41},{9,12,1,1,339},{10,12,1,2,338},{11,12,1,1,43},{12,12,7,1,41},{19,12,2,1,45},{9,13,1,1,336},{11,13,1,1,336},{12,13,6,1,339},{18,13,1,1,336},{9,14,1,1,337},{10,14,1,2,336},{11,14,1,1,44},{12,14,9,1,46},{21,14,1,1,41},{9,15,1,1,335},{11,15,1,1,41},{12,15,7,1,44},{19,15,2,1,339},{21,15,1,1,45},{7,19,1,1,340},{8,19,8,1,341},{16,19,1,1,340},{17,19,1,1,342},{18,19,1,1,343},{4,20,1,1,344},{5,20,1,2,342},{6,20,1,1,345},{7,20,1,1,346},{8,20,1,1,345},{9,20,9,2,346},{18,20,1,1,347},{19,20,1,1,341},{20,20,4,1,347},{24,20,1,1,341},{25,20,1,1,343},{26,20,1,1,341},{27,20,1,1,343},{28,20,1,1,341},{29,20,1,1,343},{2,21,1,1,342},{3,21,2,1,345},{6,21,1,1,347},{7,21,2,1,345},{18,21,6,1,348},{24,21,2,2,346},{26,21,1,1,348},{27,21,3,2,346},{2,22,1,1,346},{3,22,1,1,342},{4,22,1,1,341},{5,22,3,1,347},{8,22,10,1,346},{18,22,6,1,345},{26,22,1,1,345},{2,23,2,1,340},{4,23,3,1,341},{7,23,1,1,340},{8,23,1,1,343},{9,23,1,1,342},{10,23,8,1,346},{18,23,6,1,341},{24,23,2,1,343},{26,23,1,1,341},{27,23,3,1,343},{10,24,1,1,345},{11,24,5,1,346},{16,24,1,1,345},{17,24,1,1,340}},{{9,2,1,3,349},{10,2,1,1,350},{11,2,1,1,351},{12,2,1,1,352},{13,2,1,1,353},{14,2,1,1,354},{17,2,1,1,354},{18,2,1,1,353},{19,2,1,1,355},{20,2,1,1,351},{21,2,1,1,356},{22,2,1,3,354},{10,3,5,1,350},{15,3,2,1,355},{17,3,5,1,350},{10,4,3,1,350},{13,4,1,1,352},{14,4,1,1,349},{17,4,1,1,349},{18,4,1,1,352},{19,4,3,1,350},{9,5,1,1,354},{10,5,1,1,351},{11,5,1,1,355},{12,5,1,1,349},{19,5,1,1,354},{20,5,1,1,353},{21,5,1,1,357},{22,5,1,1,358},{13,6,1,1,349},{14,6,1,1,353},{15,6,2,1,351},{17,6,1,1,353},{18,6,1,1,354},{11,7,1,1,349},{12,7,1,1,355},{13,7,6,1,350},{19,7,1,1,355},{20,7,1,1,349},{9,8,1,1,353},{10,8,1,1,351},{11,8,10,1,350},{21,8,1,1,357},{22,8,1,1,353},{8,9,1,1,353},{9,9,6,1,350},{15,9,2,1,357},{17,9,6,1,350},{23,9,1,1,353},{8,10,1,1,357},{9,10,3,1,350},{12,10,1,1,351},{13,10,1,1,352},{14,10,1,1,349},{17,10,1,1,349},{18,10,1,1,355},{19,10,1,1,357},{20,10,1,1,350},{21,10,1,1,356},{22,10,1,1,350},{23,10,1,1,357},{7,11,1,1,349},{8,11,3,3,350},{11,11,1,1,353},{20,11,1,1,353},{21,11,3,1,356},{24,11,1,1,354},{7,12,1,1,355},{11,12,1,1,349},{20,12,1,1,349},{21,12,2,1,356},{23,12,1,1,350},{24,12,1,1,355},{7,13,1,1,356},{11,13,1,1,358},{20,13,1,1,358},{21,13,3,1,356},{24,13,1,1,357},{6,14,1,1,353},{7,14,4,2,350},{11,14,1,2,353},{20,14,1,2,353},{21,14,4,3,356},{25,14,1,1,358},{6,15,1,2,357},{13,15,1,1,349},{18,15,1,1,354},{25,15,1,1,357},{7,16,1,2,350},{8,16,1,2,356},{9,16,1,2,350},{10,16,1,1,356},{11,16,1,1,354},{12,16,1,2,357},{13,16,1,2,350},{14,16,1,2,353},{17,16,1,1,353},{18,16,1,2,350},{19,16,1,2,357},{20,16,1,1,354},{25,16,1,1,359},{6,17,1,1,353},{10,17,1,1,349},{17,17,1,1,358},{21,17,1,1,354},{22,17,3,1,356},{25,17,1,1,358},{7,18,1,1,357},{8,18,1,2,350},{9,18,1,2,356},{10,18,1,1,353},{13,18,1,1,358},{15,18,2,1,349},{18,18,1,1,358},{21,18,1,1,358},{22,18,2,1,356},{24,18,1,1,359},{7,19,1,1,355},{10,19,1,1,350},{11,19,1,1,353},{15,19,2,1,353},{20,19,1,1,358},{21,19,3,1,356},{24,19,1,1,360},{7,20,1,1,354},{8,20,5,1,356},{13,20,1,1,355},{18,20,1,1,360},{19,20,4,1,356},{23,20,1,1,361},{24,20,1,1,354},{8,21,1,1,357},{9,21,4,1,356},{13,21,1,1,357},{14,21,1,1,354},{17,21,1,1,354},{18,21,1,1,359},{19,21,2,1,356},{21,21,1,1,361},{22,21,1,1,356},{23,21,1,1,359},{8,22,1,1,358},{9,22,6,1,356},{15,22,2,1,357},{17,22,2,1,356},{19,22,2,1,361},{21,22,2,1,356},{23,22,1,1,358},{9,23,1,1,358},{10,23,1,1,357},{11,23,9,1,356},{20,23,1,1,361},{21,23,1,1,359},{22,23,1,1,358},{11,24,1,1,354},{12,24,1,1,360},{13,24,5,1,356},{18,24,1,1,361},{19,24,1,1,360},{20,24,1,1,354},{13,25,1,1,354},{14,25,1,1,358},{15,25,2,1,359},{17,25,1,1,358},{18,25,1,1,354},{9,26,1,4,354},{10,26,1,1,359},{11,26,1,1,358},{12,26,1,1,354},{19,26,1,1,354},{20,26,1,1,358},{21,26,1,1,359},{22,26,1,4,354},{10,27,2,1,356},{12,27,1,1,361},{13,27,1,1,360},{14,27,1,1,354},{17,27,1,1,354},{18,27,1,1,360},{19,27,3,1,361},{10,28,4,1,356},{14,28,1,1,361},{15,28,2,1,360},{17,28,5,1,361},{10,29,1,1,361},{11,29,2,1,360},{13,29,1,1,354},{18,29,1,1,354},{19,29,2,1,360},{21,29,1,1,361}},{{11,3,1,1,362},{12,3,1,1,363},{19,3,1,1,363},{20,3,1,1,362},{12,4,1,1,46},{13,4,1,1,41},{18,4,1,1,41},{19,4,1,1,46},{12,5,1,1,41},{13,5,1,1,46},{14,5,1,1,363},{17,5,1,1,363},{18,5,1,1,46},{19,5,1,1,43},{13,6,1,1,44},{14,6,1,1,46},{16,6,1,1,363},{17,6,1,1,46},{18,6,1,1,44},{13,7,2,1,364},{15,7,1,1,363},{16,7,2,1,46},{18,7,1,1,99},{14,8,1,1,362},{15,8,1,1,46},{16,8,1,1,44},{17,8,1,1,171},{13,9,1,2,41},{14,9,1,2,46},{15,9,1,1,44},{16,9,1,1,364},{17,9,1,1,43},{18,9,1,2,41},{10,10,1,2,43},{11,10,1,1,44},{15,10,1,1,99},{17,10,1,1,46},{20,10,1,1,44},{21,10,1,2,43},{11,11,1,1,46},{12,11,1,1,44},{19,11,1,1,44},{20,11,1,1,46},{10,12,1,1,362},{11,12,2,1,46},{13,12,1,2,44},{18,12,1,2,44},{19,12,2,1,46},{21,12,1,1,362},{9,13,1,1,363},{10,13,1,2,46},{11,13,1,1,44},{12,13,1,1,41},{19,13,1,1,41},{20,13,1,1,44},{21,13,1,2,46},{22,13,1,1,363},{9,14,1,1,44},{11,14,1,1,364},{20,14,1,1,364},{22,14,1,1,44},{10,15,1,1,171},{21,15,1,1,99},{2,17,1,1,113},{3,17,17,1,112},{20,17,2,1,113},{22,17,1,1,365},{23,17,1,1,113},{24,17,1,1,365},{25,17,2,1,113},{27,17,1,1,111},{28,17,1,1,112},{29,17,1,1,366},{2,18,1,1,171},{3,18,1,1,99},{4,18,14,1,171},{18,18,1,1,99},{19,18,1,1,171},{20,18,1,1,112},{21,18,1,1,367},{22,18,3,1,111},{25,18,1,1,367},{26,18,1,1,112},{27,18,2,1,110},{29,18,1,1,171},{20,19,1,10,113},{21,19,5,10,367},{26,19,1,10,368}},{{9,2,1,1,129},{10,2,1,1,130},{11,2,9,1,131},{20,2,1,1,132},{21,2,1,1,129},{9,3,1,1,133},{10,3,11,1,131},{21,3,1,1,134},{9,4,1,3,130},{10,4,1,3,131},{11,4,1,1,133},{12,4,7,1,134},{19,4,1,1,133},{20,4,1,3,131},{21,4,1,3,130},{11,5,1,1,135},{19,5,1,1,135},{8,6,1,1,136},{11,6,1,1,134},{19,6,1,1,134},{22,6,1,1,136},{6,7,1,1,133},{7,7,2,1,130},{9,7,2,1,131},{11,7,9,1,130},{20,7,2,1,131},{22,7,2,1,130},{24,7,1,1,133},{6,8,1,1,130},{7,8,17,1,131},{24,8,1,1,130},{6,9,19,1,135},{6,11,1,1,133},{7,11,17,1,130},{24,11,1,1,133},{6,12,1,1,130},{7,12,17,1,131},{24,12,1,1,130},{6,13,19,1,134},{6,15,1,1,134},{7,15,17,1,137},{24,15,1,1,134},{6,16,1,13,130},{7,16,17,13,131},{24,16,1,13,130},{6,29,1,1,133},{7,29,1,1,131},{8,29,1,1,130},{9,29,13,1,131},{22,29,1,1,130},{23,29,1,1,131},{24,29,1,1,133}},{{14,3,1,2,369},{15,3,15,2,370},{14,5,1,1,371},{15,5,14,1,370},{29,5,1,1,369},{15,6,1,1,371},{16,6,12,1,370},{28,6,1,1,369},{14,7,1,1,372},{15,7,2,1,373},{17,7,10,1,370},{27,7,1,1,369},{29,7,1,1,371},{14,8,1,2,369},{15,8,1,1,370},{16,8,2,1,374},{18,8,9,1,375},{28,8,1,1,372},{29,8,1,1,370},{9,9,1,1,376},{10,9,1,1,377},{15,9,2,1,370},{17,9,2,1,372},{19,9,1,1,371},{21,9,2,1,372},{23,9,2,1,374},{25,9,2,1,372},{27,9,1,1,369},{28,9,2,1,370},{8,10,1,1,377},{9,10,2,1,378},{11,10,1,1,379},{12,10,1,1,376},{14,10,1,1,372},{15,10,5,1,370},{20,10,1,1,374},{21,10,2,1,370},{23,10,1,1,372},{24,10,1,1,371},{25,10,5,3,370},{6,11,1,1,376},{7,11,6,1,378},{13,11,1,1,377},{15,11,1,1,372},{16,11,4,1,370},{21,11,2,1,369},{23,11,2,1,371},{5,12,1,1,379},{6,12,8,1,378},{14,12,1,1,380},{16,12,1,1,369},{17,12,3,1,370},{20,12,4,1,374},{24,12,1,1,372},{5,13,10,1,378},{15,13,1,1,376},{16,13,1,1,372},{17,13,13,2,370},{5,14,1,1,377},{6,14,8,1,378},{14,14,1,1,380},{16,14,1,1,369},{6,15,1,1,374},{7,15,1,1,375},{8,15,1,1,371},{9,15,2,1,378},{11,15,1,1,379},{12,15,2,1,375},{15,15,1,1,372},{16,15,14,1,370},{8,16,1,1,376},{9,16,1,1,380},{10,16,1,2,378},{11,16,1,1,376},{15,16,1,1,371},{16,16,1,1,369},{17,16,13,1,370},{4,17,1,1,376},{5,17,1,1,379},{6,17,4,1,380},{11,17,3,1,380},{14,17,1,1,379},{15,17,1,1,376},{17,17,1,2,369},{18,17,12,2,370},{4,18,1,1,379},{5,18,2,1,378},{7,18,2,1,379},{9,18,2,1,380},{11,18,2,1,379},{13,18,1,1,380},{14,18,2,1,378},{5,19,1,1,376},{6,19,1,1,377},{7,19,1,1,379},{8,19,2,1,380},{10,19,1,1,378},{11,19,1,1,380},{12,19,1,1,379},{13,19,1,1,377},{14,19,1,1,376},{16,19,1,1,371},{17,19,13,1,370},{9,20,1,1,376},{10,20,1,3,380},{15,20,1,1,369},{16,20,1,1,370},{17,20,1,1,369},{18,20,12,2,370},{6,21,1,1,376},{9,21,1,1,377},{13,21,2,1,374},{15,21,1,1,370},{16,21,1,1,373},{17,21,1,1,371},{6,22,2,1,379},{9,22,1,2,379},{12,22,1,1,377},{13,22,1,1,378},{14,22,2,1,374},{17,22,1,2,372},{18,22,11,1,370},{29,22,1,1,372},{4,23,1,1,377},{6,23,1,1,377},{7,23,1,1,378},{8,23,1,1,377},{10,23,1,1,378},{11,23,1,1,371},{12,23,1,1,378},{13,23,1,2,380},{15,23,2,1,376},{18,23,10,1,370},{28,23,1,1,372},{4,24,1,2,380},{5,24,2,1,377},{7,24,6,1,378},{14,24,1,1,371},{15,24,1,1,378},{16,24,1,1,376},{18,24,10,1,373},{2,25,2,1,379},{5,25,11,1,378},{16,25,2,1,379},{18,25,1,1,376},{2,26,1,1,376},{3,26,14,1,378},{17,26,1,1,379},{3,27,1,1,376},{4,27,12,1,378},{16,27,1,1,379}},{{16,9,1,1,118},{17,9,4,1,6},{21,9,1,1,118},{16,10,1,1,117},{17,10,1,1,115},{18,10,3,1,6},{21,10,1,1,269},{2,11,12,1,243},{14,11,1,1,242},{15,11,1,1,120},{16,11,1,1,241},{17,11,1,1,120},{18,11,4,1,6},{22,11,6,1,120},{28,11,1,1,244},{2,12,1,4,115},{3,12,26,2,6},{29,12,1,1,242},{29,13,1,1,120},{3,14,25,1,6},{28,14,1,1,115},{29,14,1,3,243},{3,15,26,1,6},{2,16,2,1,6},{4,16,5,1,120},{9,16,2,4,6},{11,16,1,1,244},{12,16,2,1,242},{14,16,1,1,120},{15,16,1,1,6},{16,16,1,1,115},{17,16,1,1,117},{18,16,1,1,118},{19,16,2,1,6},{21,16,3,1,117},{24,16,1,1,120},{25,16,3,2,6},{28,16,1,1,117},{2,17,1,1,120},{3,17,1,1,117},{8,17,1,1,381},{11,17,1,2,381},{13,17,1,1,243},{14,17,2,2,6},{16,17,1,1,117},{18,17,1,1,119},{19,17,1,1,6},{20,17,1,1,117},{24,17,1,1,242},{8,18,1,1,242},{13,18,1,1,117},{16,18,1,1,243},{18,18,1,1,118},{19,18,1,1,120},{24,18,1,1,243},{25,18,3,1,244},{8,19,1,1,119},{11,19,1,1,117},{13,19,1,1,115},{14,19,1,1,6},{15,19,1,1,117},{17,19,1,1,117},{18,19,1,1,6},{19,19,1,1,243},{9,20,1,1,115},{10,20,1,1,6},{11,20,1,1,115},{13,20,1,1,381},{14,20,2,1,120},{16,20,1,1,381},{17,20,1,1,6},{18,20,1,1,381},{9,21,2,1,120},{11,21,1,1,381},{15,21,1,1,381},{16,21,1,1,115},{17,21,1,1,117}},{{13,5,1,1,382},{14,5,1,1,383},{15,5,1,1,321},{16,5,1,1,384},{17,5,1,1,382},{12,6,1,1,385},{13,6,5,1,321},{18,6,1,1,386},{19,6,1,1,387},{11,7,1,1,383},{12,7,7,1,321},{19,7,1,1,383},{10,8,1,1,382},{11,8,9,1,321},{20,8,1,1,385},{6,9,1,1,388},{7,9,1,1,385},{9,9,1,1,388},{10,9,11,2,321},{21,9,1,1,388},{23,9,1,1,382},{24,9,1,1,385},{25,9,1,1,388},{5,10,1,1,382},{6,10,1,1,321},{7,10,1,1,389},{9,10,1,1,383},{21,10,1,1,383},{23,10,1,1,386},{24,10,2,1,321},{26,10,1,1,382},{4,11,1,1,382},{5,11,2,1,321},{7,11,2,1,388},{9,11,13,2,321},{22,11,1,1,388},{24,11,3,1,321},{27,11,1,1,388},{4,12,1,1,384},{5,12,1,1,321},{6,12,1,1,389},{8,12,1,1,385},{22,12,1,1,385},{24,12,1,1,383},{25,12,2,1,321},{27,12,1,1,389},{3,13,1,1,385},{4,13,2,1,321},{6,13,1,1,385},{8,13,15,8,321},{24,13,1,1,382},{25,13,3,1,321},{28,13,1,1,385},{2,14,1,1,388},{3,14,3,2,321},{6,14,2,1,388},{23,14,1,1,382},{25,14,4,2,321},{29,14,1,1,388},{2,15,1,1,385},{7,15,1,1,382},{23,15,1,1,390},{29,15,1,1,385},{2,16,1,1,383},{3,16,2,1,321},{5,16,1,3,384},{7,16,1,3,385},{23,16,1,3,383},{25,16,1,3,384},{26,16,3,2,321},{29,16,1,1,389},{2,17,3,2,321},{29,17,1,1,384},{26,18,4,1,321},{2,19,1,1,384},{3,19,3,4,321},{7,19,1,1,391},{23,19,1,1,390},{25,19,4,4,321},{29,19,1,2,384},{2,20,1,1,389},{6,20,2,1,388},{23,20,1,1,382},{24,20,1,1,388},{2,21,1,1,385},{6,21,1,1,385},{8,21,1,1,383},{9,21,13,2,321},{22,21,1,1,384},{24,21,1,1,382},{29,21,1,1,385},{2,22,1,1,388},{6,22,1,1,389},{8,22,1,1,382},{22,22,1,1,385},{24,22,1,1,383},{29,22,1,1,388},{3,23,1,1,385},{4,23,3,1,321},{7,23,1,1,382},{9,23,1,1,383},{10,23,11,1,321},{21,23,1,1,384},{23,23,1,1,388},{24,23,4,1,321},{28,23,1,1,385},{4,24,1,1,383},{5,24,3,1,321},{8,24,2,1,388},{10,24,1,1,389},{11,24,10,1,321},{21,24,1,1,388},{23,24,1,1,389},{24,24,3,1,321},{27,24,1,1,383},{5,25,1,1,388},{6,25,1,1,385},{7,25,1,1,389},{8,25,1,1,382},{10,25,1,1,388},{11,25,1,1,389},{12,25,7,1,321},{19,25,1,1,383},{20,25,1,1,388},{22,25,1,1,382},{23,25,2,1,389},{25,25,1,1,383},{26,25,1,1,388},{12,26,1,1,385},{13,26,1,1,386},{14,26,3,1,384},{17,26,1,1,389},{18,26,1,1,382}},{{19,4,1,2,392},{20,4,1,1,393},{16,5,1,1,394},{17,5,1,1,392},{20,5,1,1,395},{23,5,1,1,394},{24,5,1,1,392},{16,6,1,1,393},{17,6,1,1,395},{18,6,1,2,392},{20,6,1,1,394},{22,6,1,1,394},{23,6,1,1,395},{24,6,1,1,394},{17,7,1,1,396},{19,7,2,1,394},{21,7,2,1,392},{23,7,1,1,394},{18,8,1,1,396},{19,8,3,1,395},{22,8,1,1,392},{6,9,1,1,393},{7,9,15,1,395},{22,9,1,1,396},{23,9,1,1,394},{24,9,1,1,395},{25,9,1,1,393},{6,10,12,1,394},{18,10,1,1,393},{19,10,3,1,395},{22,10,1,1,394},{23,10,1,1,397},{24,10,2,1,394},{18,11,1,2,392},{19,11,2,1,393},{21,11,1,1,396},{22,11,1,1,392},{16,12,1,1,394},{17,12,1,1,395},{20,12,1,1,397},{22,12,1,1,394},{23,12,1,1,395},{24,12,1,1,392},{16,13,1,1,393},{17,13,1,1,396},{19,13,1,2,392},{20,13,1,2,395},{23,13,1,1,393},{24,13,1,1,394},{20,15,1,1,397},{4,17,1,1,397},{11,17,2,1,397},{3,18,1,2,397},{4,18,1,1,398},{5,18,5,1,67},{10,18,1,1,65},{11,18,1,1,67},{12,18,1,2,65},{4,19,7,1,67},{11,19,1,1,398},{2,20,1,1,66},{3,20,1,1,65},{4,20,9,2,67},{13,20,1,1,65},{14,20,1,1,66},{15,20,2,1,397},{17,20,1,1,66},{18,20,1,1,65},{19,20,1,1,66},{20,20,2,1,397},{2,21,2,1,398},{13,21,2,1,398},{15,21,2,1,67},{17,21,3,1,398},{20,21,9,1,67},{29,21,1,1,65},{2,22,22,1,67},{24,22,6,1,398},{2,23,5,1,67},{7,23,1,1,398},{8,23,6,1,67},{14,23,1,1,398},{15,23,6,1,67},{21,23,3,1,398},{24,23,1,1,65},{25,23,5,1,66},{2,24,5,1,68},{7,24,1,1,66},{8,24,4,1,67},{12,24,1,1,398},{13,24,1,1,65},{14,24,1,1,64},{15,24,1,1,65},{16,24,5,1,67},{21,24,1,1,65},{22,24,1,1,64},{23,24,1,1,68},{24,24,1,1,397},{8,25,1,1,397},{9,25,1,1,399},{10,25,1,1,398},{11,25,1,1,65},{12,25,1,1,400},{13,25,1,1,397},{15,25,1,1,401},{16,25,1,1,398},{17,25,1,1,66},{18,25,1,1,402},{19,25,1,1,397},{20,25,1,1,403},{21,25,1,2,397},{10,26,1,1,67},{11,26,1,1,399},{15,26,2,1,65},{20,26,1,1,404},{10,27,1,1,404},{11,27,1,1,401},{14,27,1,1,397},{15,27,1,1,67},{16,27,1,1,397}},{{4,7,1,1,19},{5,7,1,1,16},{7,7,1,1,214},{8,7,2,1,19},{10,7,1,1,16},{12,7,1,1,18},{13,7,1,1,19},{14,7,1,1,214},{15,7,1,1,13},{16,7,5,1,17},{21,7,1,1,19},{22,7,3,1,405},{25,7,1,1,214},{26,7,1,1,406},{4,8,1,1,214},{5,8,2,1,19},{7,8,1,1,17},{8,8,1,1,16},{9,8,1,1,214},{10,8,3,1,19},{13,8,1,1,16},{14,8,1,1,406},{15,8,1,3,16},{16,8,10,1,17},{26,8,1,1,19},{27,8,1,1,213},{5,9,1,1,213},{6,9,1,1,17},{7,9,1,2,19},{10,9,1,1,405},{11,9,1,1,17},{12,9,1,2,19},{16,9,11,1,17},{27,9,1,1,16},{4,10,1,1,220},{5,10,1,1,17},{6,10,1,1,16},{8,10,1,1,17},{9,10,1,1,19},{10,10,1,1,17},{11,10,1,1,215},{13,10,1,1,17},{14,10,1,1,214},{16,10,6,1,17},{22,10,4,1,19},{26,10,1,1,16},{4,11,1,1,214},{5,11,1,1,18},{8,11,1,1,13},{9,11,1,1,16},{10,11,1,1,213},{13,11,1,1,13},{14,11,1,1,406},{15,11,1,1,18},{16,11,5,1,13},{21,11,1,1,18},{2,17,11,1,406},{13,17,2,1,405},{15,17,15,1,406},{2,18,27,2,407},{29,18,1,2,408},{2,20,17,1,407},{19,20,1,1,408},{20,20,10,1,407},{2,21,5,1,407},{7,21,1,1,408},{8,21,1,1,406},{9,21,2,1,407},{11,21,1,1,408},{12,21,1,1,409},{13,21,5,1,406},{20,21,10,1,406},{2,22,1,1,406},{3,22,1,1,405},{4,22,2,1,409},{6,22,1,1,407},{7,22,2,1,408},{9,22,1,1,407},{10,22,1,1,406},{6,23,1,1,406},{7,23,1,1,408},{8,23,1,1,407},{9,23,1,1,406}},{{2,2,28,10,410},{2,12,16,1,411},{18,12,12,1,410},{2,13,16,1,412},{18,13,1,1,413},{19,13,11,1,410},{18,14,1,16,412},{19,14,1,16,411},{20,14,10,16,410},{2,18,11,1,413},{13,18,1,12,412},{2,19,9,1,411},{11,19,1,1,410},{12,19,1,11,411},{2,20,10,10,410}},{{5,6,1,1,16},{6,6,2,1,17},{8,6,1,1,19},{17,6,1,1,414},{18,6,1,1,18},{19,6,2,1,13},{21,6,1,1,68},{5,7,1,1,18},{6,7,3,1,17},{9,7,1,1,13},{13,7,1,1,68},{14,7,1,1,13},{15,7,1,1,16},{16,7,1,1,19},{17,7,5,1,17},{22,7,1,1,19},{23,7,1,1,16},{24,7,1,1,13},{25,7,1,1,18},{6,8,1,2,19},{7,8,19,1,17},{26,8,1,2,19},{7,9,3,1,17},{10,9,3,1,19},{13,9,13,1,17},{5,10,1,1,18},{6,10,3,1,17},{9,10,1,1,415},{13,10,1,1,416},{14,10,1,1,13},{15,10,1,1,16},{16,10,1,1,19},{17,10,6,1,17},{23,10,1,1,19},{24,10,1,1,13},{25,10,1,1,18},{5,11,1,1,16},{6,11,2,1,17},{8,11,1,1,19},{18,11,1,1,18},{19,11,1,1,16},{20,11,1,1,13},{21,11,1,1,18},{6,12,2,1,414},{2,16,2,1,64},{4,16,1,1,414},{10,16,1,1,414},{11,16,11,1,417},{22,16,1,1,414},{2,17,1,1,67},{3,17,1,1,418},{4,17,1,1,67},{5,17,5,1,65},{10,17,1,1,67},{11,17,1,1,418},{12,17,9,1,67},{21,17,1,1,418},{22,17,1,1,67},{23,17,7,1,65},{2,18,28,2,67},{2,20,1,1,67},{3,20,1,1,418},{4,20,2,1,67},{6,20,1,1,65},{7,20,18,1,67},{25,20,2,1,65},{27,20,2,1,67},{29,20,1,1,65},{2,21,1,1,419},{3,21,1,1,66},{4,21,1,1,68},{7,21,1,1,68},{8,21,1,1,414},{9,21,1,1,66},{10,21,1,1,65},{11,21,2,2,67},{13,21,1,1,417},{14,21,1,1,414},{15,21,3,1,68},{18,21,1,1,417},{19,21,1,1,418},{20,21,1,1,65},{21,21,1,1,419},{22,21,1,1,418},{23,21,1,1,65},{24,21,1,1,417},{25,21,1,1,414},{27,21,1,1,414},{10,22,1,1,414},{13,22,1,1,416},{18,22,2,1,65},{20,22,1,1,420},{21,22,2,1,67},{23,22,1,1,414},{11,23,1,1,65},{12,23,1,2,418},{13,23,1,2,68},{17,23,1,1,419},{18,23,1,1,418},{19,23,2,1,414},{21,23,1,1,415},{22,23,1,1,68},{11,24,1,1,64},{17,24,1,1,417},{18,24,1,1,66}},{{3,2,1,23,421},{4,2,23,2,422},{27,2,1,23,421},{4,4,5,21,422},{9,4,1,1,423},{10,4,7,1,424},{17,4,2,1,425},{19,4,1,1,426},{20,4,7,1,422},{9,5,1,19,424},{20,5,1,1,426},{21,5,6,1,422},{21,6,1,1,426},{22,6,5,3,422},{12,7,1,1,427},{13,7,5,1,428},{18,7,1,1,425},{21,7,1,1,425},{12,8,1,5,428},{13,8,5,1,422},{18,8,1,1,421},{21,8,1,1,429},{13,9,6,3,422},{19,9,1,1,429},{22,9,1,1,421},{23,9,4,3,422},{19,10,1,1,424},{22,10,1,1,426},{19,11,1,1,429},{22,11,1,1,421},{13,12,5,1,422},{18,12,1,1,426},{21,12,1,1,429},{22,12,5,3,422},{12,13,1,1,430},{13,13,5,1,427},{18,13,1,1,431},{21,13,1,1,432},{20,14,1,1,429},{21,14,1,1,421},{19,15,1,1,431},{20,15,1,1,426},{21,15,6,1,422},{12,16,1,1,425},{13,16,3,1,432},{16,16,1,1,424},{19,16,1,1,425},{20,16,7,1,422},{12,17,1,7,428},{13,17,4,4,422},{17,17,1,1,429},{19,17,1,1,429},{20,17,1,1,421},{21,17,6,4,422},{17,18,1,1,432},{20,18,1,1,426},{17,19,1,1,426},{20,19,1,1,425},{17,20,1,1,421},{18,20,1,1,429},{20,20,1,1,429},{13,21,5,3,422},{18,21,1,1,425},{21,21,1,1,426},{22,21,5,4,422},{18,22,1,1,432},{21,22,1,1,432},{18,23,1,1,426},{21,23,1,1,424},{9,24,3,1,426},{12,24,7,1,422},{19,24,3,1,426},{3,25,25,1,422},{3,26,1,1,432},{4,26,5,1,427},{9,26,4,1,430},{13,26,6,1,427},{19,26,3,1,430},{22,26,5,1,427},{27,26,1,1,432},{3,28,23,1,433},{26,28,1,1,426},{27,28,1,1,433},{3,29,25,1,422}},{{2,2,3,1,434},{5,2,1,1,435},{26,2,1,1,435},{27,2,3,1,434},{2,3,2,1,434},{4,3,1,1,435},{5,3,1,1,436},{26,3,1,1,436},{27,3,1,1,435},{28,3,2,1,434},{2,4,1,1,434},{3,4,1,1,435},{28,4,1,1,435},{29,4,1,1,434},{2,5,1,1,435},{29,5,1,1,435},{5,6,7,1,436},{13,6,2,1,437},{17,6,2,1,437},{20,6,7,1,436},{5,7,6,1,434},{11,7,1,5,438},{12,7,1,6,439},{13,7,1,1,440},{14,7,1,1,441},{15,7,1,1,436},{17,7,1,2,442},{18,7,1,2,440},{19,7,1,6,443},{20,7,1,6,438},{21,7,6,1,434},{5,8,1,1,443},{6,8,5,1,434},{13,8,2,1,440},{15,8,1,1,443},{16,8,1,1,436},{21,8,5,1,434},{26,8,1,1,443},{6,9,1,1,435},{7,9,4,2,434},{13,9,6,4,440},{21,9,4,2,434},{25,9,1,1,435},{6,10,1,1,436},{25,10,1,1,436},{7,11,1,1,438},{8,11,3,1,434},{21,11,3,1,434},{24,11,1,1,438},{7,12,1,1,436},{8,12,2,1,434},{10,12,1,1,441},{11,12,1,1,435},{21,12,1,1,441},{22,12,2,1,434},{24,12,1,1,436},{8,13,1,1,436},{9,13,2,1,443},{11,13,1,1,436},{13,13,5,1,444},{18,13,1,1,445},{20,13,1,1,436},{21,13,2,1,443},{23,13,1,1,436},{9,14,2,1,446},{13,14,1,1,444},{14,14,1,1,446},{15,14,2,1,437},{17,14,1,1,446},{18,14,1,1,444},{21,14,2,1,446},{8,15,1,6,436},{9,15,2,2,440},{11,15,1,1,439},{13,15,1,1,447},{14,15,1,2,440},{15,15,2,5,445},{17,15,1,2,440},{18,15,1,1,447},{20,15,1,1,439},{21,15,2,2,440},{23,15,1,6,436},{11,16,1,1,448},{12,16,1,1,445},{13,16,1,1,442},{18,16,1,1,442},{19,16,1,1,445},{20,16,1,1,448},{9,17,6,3,440},{17,17,6,3,440},{9,20,6,1,442},{15,20,2,1,439},{17,20,6,1,442},{13,22,1,1,443},{14,22,4,1,434},{18,22,1,1,443},{14,23,1,1,435},{15,23,2,2,434},{17,23,1,1,435},{14,24,1,1,443},{17,24,1,1,443},{15,25,2,1,435},{2,26,1,1,435},{15,26,2,1,436},{29,26,1,1,435},{2,27,1,1,434},{3,27,1,1,435},{28,27,1,1,435},{29,27,1,1,434},{2,28,2,1,434},{4,28,1,1,435},{5,28,1,1,436},{26,28,1,1,436},{27,28,1,1,435},{28,28,2,1,434},{2,29,3,1,434},{5,29,1,1,435},{26,29,1,1,435},{27,29,3,1,434}},{{10,2,1,1,449},{11,2,1,1,450},{12,2,1,1,451},{13,2,6,1,452},{19,2,1,1,451},{20,2,1,1,450},{21,2,1,1,449},{9,3,1,1,453},{10,3,12,1,183},{22,3,1,1,454},{9,4,1,1,455},{10,4,13,1,449},{8,5,1,1,455},{9,5,14,1,453},{23,5,1,1,455},{8,6,1,1,450},{9,6,14,1,183},{23,6,1,1,450},{9,7,1,15,451},{10,7,1,15,454},{12,7,1,1,449},{13,7,4,1,456},{17,7,1,1,192},{18,7,1,1,456},{19,7,1,1,449},{21,7,1,15,454},{22,7,1,15,451},{16,9,1,1,455},{17,9,1,1,453},{18,9,1,1,457},{16,10,1,1,450},{17,10,1,2,183},{18,10,1,2,458},{14,11,2,1,455},{16,11,1,1,458},{19,11,1,1,455},{14,12,1,1,449},{15,12,3,1,458},{18,12,1,3,183},{19,12,1,1,450},{14,13,1,1,455},{15,13,1,2,183},{16,13,2,2,458},{19,13,1,1,454},{13,14,1,1,455},{14,14,1,1,454},{19,14,1,1,453},{13,15,1,1,453},{14,15,1,1,183},{15,15,2,1,458},{17,15,1,1,183},{18,15,1,1,458},{19,15,1,1,455},{12,16,1,1,455},{13,16,2,1,458},{15,16,1,1,183},{16,16,1,1,458},{17,16,1,1,453},{18,16,1,1,449},{12,17,1,1,457},{13,17,1,1,458},{14,17,1,1,183},{15,17,1,1,454},{16,17,1,1,449},{13,18,1,1,454},{14,18,1,1,458},{15,18,1,1,455},{13,19,1,1,450},{14,19,1,1,449},{13,20,1,1,455},{11,21,1,1,450},{12,21,1,1,455},{19,21,1,1,455},{20,21,1,1,450},{8,22,1,1,455},{9,22,1,1,458},{10,22,2,1,183},{12,22,1,1,450},{19,22,1,1,450},{20,22,2,1,183},{22,22,1,1,458},{23,22,1,1,455},{8,23,1,1,453},{9,23,1,3,183},{10,23,3,2,458},{13,23,6,1,452},{19,23,3,2,458},{22,23,1,3,183},{23,23,1,1,453},{8,24,1,1,454},{13,24,6,1,183},{23,24,1,1,454},{8,25,1,1,450},{10,25,12,1,458},{23,25,1,1,450},{8,26,1,1,449},{9,26,14,1,183},{23,26,1,1,449},{8,27,1,1,455},{9,27,1,1,450},{10,27,1,1,451},{11,27,2,1,450},{13,27,6,1,451},{19,27,2,1,450},{21,27,1,1,451},{22,27,1,1,450},{23,27,1,1,455},{10,28,1,1,449},{11,28,1,1,450},{12,28,1,1,451},{13,28,6,1,449},{19,28,1,1,451},{20,28,1,1,450},{21,28,1,1,449},{10,29,1,1,455},{11,29,1,1,453},{12,29,1,1,454},{13,29,6,1,183},{19,29,1,1,454},{20,29,1,1,453},{21,29,1,1,455}},{{9,2,1,1,129},{10,2,1,1,130},{11,2,9,1,131},{20,2,1,1,132},{21,2,1,1,129},{9,3,1,1,133},{10,3,11,1,131},{21,3,1,1,134},{9,4,1,3,130},{10,4,1,3,131},{11,4,1,1,133},{12,4,7,1,134},{19,4,1,1,133},{20,4,1,3,131},{21,4,1,3,130},{11,5,1,1,135},{19,5,1,1,135},{8,6,1,1,136},{11,6,1,1,134},{19,6,1,1,134},{22,6,1,1,136},{6,7,1,1,133},{7,7,2,1,130},{9,7,2,1,131},{11,7,9,1,130},{20,7,2,1,131},{22,7,2,1,130},{24,7,1,1,133},{6,8,1,1,130},{7,8,17,1,131},{24,8,1,1,130},{6,9,19,1,135},{6,11,1,1,133},{7,11,17,1,130},{24,11,1,1,133},{6,12,1,1,130},{7,12,17,1,131},{24,12,1,1,130},{6,13,19,1,134},{6,15,1,1,134},{7,15,17,1,137},{24,15,1,1,134},{6,16,1,13,130},{7,16,17,13,131},{24,16,1,13,130},{6,29,1,1,133},{7,29,1,1,131},{8,29,1,1,130},{9,29,13,1,131},{22,29,1,1,130},{23,29,1,1,131},{24,29,1,1,133}},{{14,2,1,1,97},{15,2,15,1,92},{14,3,16,1,92},{14,4,1,1,95},{15,4,14,1,92},{29,4,1,1,97},{15,5,1,1,95},{16,5,12,1,92},{28,5,1,1,97},{14,6,1,1,205},{16,6,1,1,95},{17,6,10,1,92},{27,6,1,1,97},{29,6,1,1,273},{8,7,2,1,206},{14,7,1,1,92},{15,7,1,1,97},{17,7,3,1,207},{20,7,1,1,205},{21,7,6,1,207},{28,7,1,1,273},{29,7,1,1,92},{7,8,1,1,80},{8,8,2,1,84},{10,8,1,1,83},{14,8,1,1,273},{15,8,1,1,92},{16,8,1,1,97},{17,8,2,1,273},{19,8,1,1,206},{21,8,2,1,273},{23,8,2,1,206},{25,8,2,1,273},{27,8,1,1,95},{28,8,2,1,92},{4,9,2,1,206},{7,9,1,1,81},{8,9,3,2,84},{11,9,1,1,80},{13,9,1,1,207},{15,9,1,1,97},{16,9,4,1,92},{20,9,1,2,206},{21,9,2,2,92},{23,9,1,2,207},{24,9,1,1,205},{25,9,5,3,92},{4,10,1,1,83},{5,10,1,1,206},{7,10,1,1,83},{11,10,1,1,81},{13,10,1,1,95},{14,10,1,1,82},{15,10,1,1,206},{16,10,3,1,92},{19,10,1,2,97},{24,10,1,1,273},{3,11,1,1,82},{4,11,1,1,84},{5,11,2,1,205},{7,11,4,1,84},{11,11,1,1,83},{12,11,1,1,205},{13,11,1,1,83},{14,11,1,1,84},{15,11,1,1,80},{16,11,1,1,273},{17,11,2,1,92},{21,11,2,1,206},{24,11,1,1,205},{2,12,1,1,80},{3,12,12,1,84},{15,12,1,1,83},{17,12,1,1,97},{18,12,2,1,92},{20,12,4,1,97},{24,12,6,1,92},{2,13,1,1,83},{3,13,6,1,84},{9,13,1,1,83},{10,13,6,1,84},{16,13,1,1,81},{17,13,1,1,206},{18,13,12,9,92},{2,14,3,2,84},{5,14,2,1,83},{7,14,1,1,84},{8,14,1,1,83},{10,14,2,1,84},{12,14,1,1,83},{13,14,3,3,84},{16,14,1,9,82},{5,15,1,1,82},{7,15,1,1,82},{8,15,1,1,84},{9,15,1,1,205},{10,15,1,1,84},{11,15,1,2,81},{2,16,4,1,84},{6,16,2,1,82},{8,16,1,1,83},{9,16,1,1,82},{10,16,1,1,83},{12,16,1,1,83},{2,17,4,1,83},{6,17,1,1,84},{7,17,1,1,83},{10,17,1,1,81},{11,17,1,1,84},{12,17,2,1,83},{14,17,2,2,84},{2,18,5,1,206},{11,18,1,1,82},{12,18,2,1,206},{2,19,5,1,84},{7,19,1,1,83},{8,19,1,1,80},{10,19,1,1,81},{11,19,5,1,84},{2,20,4,1,84},{6,20,1,1,81},{7,20,1,1,80},{8,20,1,1,84},{9,20,1,1,82},{10,20,1,1,83},{12,20,1,1,82},{13,20,3,2,84},{2,21,3,1,84},{5,21,1,1,83},{6,21,1,1,206},{7,21,2,1,83},{9,21,1,2,206},{10,21,1,1,84},{11,21,1,1,82},{12,21,1,1,206},{2,22,6,1,84},{8,22,1,1,83},{10,22,6,2,84},{18,22,11,1,92},{29,22,1,1,206},{2,23,1,1,82},{3,23,6,1,84},{9,23,1,1,83},{16,23,1,1,80},{18,23,10,1,97},{28,23,1,1,206},{3,24,1,1,83},{4,24,11,1,84},{15,24,1,1,82},{3,25,1,1,81},{4,25,1,1,84},{5,25,1,1,273},{6,25,1,1,80},{7,25,4,1,84},{11,25,1,1,83},{12,25,1,1,80},{13,25,1,1,82},{14,25,1,1,84},{4,26,1,1,83},{5,26,1,1,207},{7,26,1,1,83},{8,26,3,2,84},{11,26,1,1,81},{13,26,1,1,95},{14,26,1,1,81},{5,27,1,1,206},{7,27,1,1,81},{13,27,1,1,206},{8,28,2,1,84},{10,28,1,1,82}},{{7,2,1,1,459},{8,2,5,2,460},{13,2,1,7,461},{14,2,1,6,462},{15,2,2,9,460},{17,2,1,5,463},{18,2,1,6,461},{19,2,5,2,460},{24,2,1,1,459},{7,3,1,1,462},{24,3,1,1,462},{8,4,1,1,464},{9,4,4,1,460},{19,4,4,1,460},{23,4,1,1,464},{9,5,1,1,459},{10,5,3,2,460},{19,5,3,2,460},{22,5,1,1,459},{10,7,1,1,464},{11,7,2,1,460},{17,7,1,1,462},{19,7,2,1,460},{21,7,1,1,464},{11,8,1,1,459},{12,8,1,1,460},{14,8,1,2,463},{17,8,1,2,463},{18,8,1,1,459},{19,8,1,1,460},{20,8,1,1,459},{12,9,2,1,462},{19,9,1,1,462},{12,10,1,1,463},{13,10,2,1,461},{17,10,2,1,461},{19,10,1,1,463},{13,11,1,1,461},{14,11,4,2,460},{18,11,1,1,461},{14,13,1,1,464},{15,13,2,1,460},{17,13,1,1,464},{15,14,2,1,461},{14,16,1,1,465},{15,16,2,1,462},{17,16,1,1,465},{10,17,1,1,465},{12,17,1,1,462},{13,17,1,1,466},{14,17,1,1,460},{15,17,2,5,465},{17,17,1,1,460},{18,17,1,1,466},{19,17,1,1,462},{21,17,1,2,465},{8,18,1,1,465},{9,18,1,1,466},{10,18,2,1,462},{12,18,3,1,467},{17,18,3,1,467},{20,18,1,1,462},{22,18,1,1,466},{23,18,1,1,465},{7,19,1,1,468},{8,19,1,1,460},{9,19,1,1,468},{10,19,1,1,462},{11,19,4,1,467},{17,19,4,1,467},{21,19,1,1,462},{22,19,1,1,468},{23,19,1,1,460},{24,19,1,1,468},{6,20,1,1,466},{7,20,1,1,460},{8,20,1,1,466},{10,20,1,1,466},{11,20,3,1,467},{14,20,1,1,460},{17,20,1,1,460},{18,20,3,1,467},{21,20,1,1,466},{23,20,1,1,466},{24,20,1,1,460},{25,20,1,1,466},{5,21,1,1,466},{6,21,2,1,467},{8,21,2,1,465},{10,21,5,1,467},{17,21,5,1,467},{22,21,1,1,462},{23,21,1,1,465},{24,21,2,1,467},{26,21,1,1,466},{5,22,3,1,462},{9,22,6,1,462},{17,22,6,1,462},{24,22,3,1,462},{3,23,1,1,462},{4,23,3,1,466},{7,23,1,1,465},{8,23,1,1,462},{9,23,6,1,466},{15,23,2,1,462},{17,23,6,1,466},{23,23,1,1,462},{24,23,1,1,465},{25,23,3,1,466},{28,23,1,1,462},{3,24,1,1,466},{4,24,1,1,460},{5,24,1,1,467},{6,24,1,1,460},{7,24,2,1,465},{9,24,1,1,460},{10,24,4,1,467},{14,24,1,1,460},{15,24,2,6,465},{17,24,1,1,460},{18,24,4,1,467},{22,24,1,1,460},{23,24,2,1,465},{25,24,1,1,460},{26,24,1,1,467},{27,24,1,1,460},{28,24,1,1,466},{2,25,1,1,462},{3,25,4,2,467},{7,25,1,1,462},{8,25,1,1,468},{9,25,6,1,467},{17,25,6,1,467},{23,25,1,1,468},{24,25,1,1,462},{25,25,4,2,467},{29,25,1,1,462},{2,26,1,1,468},{8,26,1,1,466},{9,26,5,1,467},{14,26,1,4,460},{17,26,1,4,460},{18,26,5,1,467},{23,26,1,1,466},{29,26,1,1,468},{2,27,1,1,466},{3,27,3,1,467},{6,27,1,1,466},{7,27,1,1,462},{8,27,6,3,467},{18,27,6,3,467},{24,27,1,1,462},{25,27,1,1,466},{26,27,3,1,467},{29,27,1,1,466},{2,28,4,2,467},{6,28,1,2,468},{25,28,1,2,468},{26,28,4,2,467}},{{17,2,1,1,469},{18,2,1,1,458},{19,2,1,1,469},{20,2,1,1,470},{17,3,1,1,458},{18,3,2,1,311},{20,3,1,1,458},{21,3,1,1,451},{22,3,1,1,470},{16,4,1,1,471},{17,4,5,1,311},{22,4,1,1,471},{16,5,1,1,472},{17,5,1,1,311},{18,5,2,1,458},{20,5,1,2,311},{21,5,1,1,454},{15,6,1,1,470},{16,6,3,1,311},{19,6,1,1,458},{21,6,1,1,469},{15,7,1,1,471},{16,7,1,2,454},{17,7,1,1,311},{18,7,1,1,458},{19,7,2,1,311},{21,7,1,1,470},{17,8,3,1,311},{20,8,1,1,472},{15,9,1,1,471},{16,9,3,1,311},{19,9,1,1,471},{20,9,1,1,470},{15,10,1,1,472},{16,10,2,1,311},{18,10,1,1,454},{14,11,1,1,470},{15,11,3,1,311},{18,11,1,1,471},{14,12,1,1,472},{15,12,2,2,311},{17,12,1,1,458},{18,12,1,1,470},{14,13,1,1,458},{17,13,1,1,472},{13,14,1,1,469},{14,14,4,1,311},{18,14,1,1,454},{19,14,1,1,471},{13,15,1,1,454},{14,15,1,1,311},{15,15,3,1,458},{18,15,2,1,311},{20,15,1,1,469},{12,16,1,1,471},{13,16,7,1,311},{20,16,1,1,472},{13,17,7,1,473},{20,17,1,1,470},{7,19,1,4,469},{8,19,15,1,454},{23,19,1,4,469},{8,20,15,1,311},{8,21,2,1,311},{10,21,11,1,458},{21,21,2,1,311},{8,22,1,1,311},{9,22,13,1,458},{22,22,1,1,311},{7,23,1,1,472},{8,23,15,1,311},{23,23,1,1,472},{7,24,1,1,469},{8,24,15,1,458},{23,24,1,1,469},{8,25,15,1,470},{9,26,13,1,470},{7,27,1,1,471},{8,27,1,1,454},{9,27,13,1,458},{22,27,1,1,454},{23,27,1,1,471},{5,28,1,1,471},{6,28,1,1,458},{7,28,17,1,311},{24,28,1,1,458},{25,28,1,1,471},{3,29,1,1,471},{4,29,1,1,474},{5,29,21,1,458},{26,29,1,1,474},{27,29,1,1,471}},{{3,2,1,1,475},{4,2,15,1,8},{19,2,1,1,476},{20,2,1,1,477},{2,3,1,1,475},{3,3,1,1,8},{4,3,16,1,6},{20,3,1,1,8},{21,3,1,1,478},{2,4,19,1,6},{21,4,1,9,3},{2,5,8,1,6},{10,5,1,1,118},{11,5,10,1,6},{2,6,7,4,6},{9,6,1,2,3},{11,6,1,1,8},{12,6,9,3,6},{11,7,1,1,3},{9,8,1,1,7},{11,8,1,1,4},{9,9,1,1,475},{11,9,1,1,479},{12,9,2,1,6},{14,9,1,1,3},{15,9,6,1,6},{2,10,6,2,6},{8,10,1,1,8},{9,10,1,2,478},{10,10,1,1,475},{11,10,1,1,7},{12,10,1,2,6},{13,10,1,1,8},{15,10,1,1,479},{16,10,5,3,6},{8,11,1,1,4},{10,11,1,1,480},{11,11,1,1,475},{13,11,1,1,4},{15,11,1,1,7},{27,11,1,1,4},{2,12,5,1,6},{7,12,1,1,4},{9,12,1,1,475},{10,12,1,1,3},{11,12,1,1,478},{12,12,1,1,7},{14,12,1,1,478},{15,12,1,1,475},{27,12,1,1,8},{28,12,1,1,3},{2,13,5,1,475},{7,13,1,1,477},{8,13,1,1,4},{9,13,1,1,6},{10,13,1,2,8},{11,13,2,1,477},{13,13,1,1,4},{14,13,1,1,3},{16,13,6,1,475},{26,13,1,1,478},{27,13,2,1,8},{29,13,1,1,3},{2,14,6,1,269},{8,14,2,1,6},{13,14,1,1,8},{14,14,1,1,6},{15,14,1,1,3},{16,14,5,1,269},{21,14,1,1,271},{23,14,1,1,478},{25,14,1,1,478},{26,14,1,1,8},{27,14,1,1,7},{29,14,1,1,478},{2,15,9,3,6},{11,15,2,2,478},{13,15,7,1,6},{20,15,1,1,4},{22,15,2,1,3},{24,15,1,1,479},{25,15,1,1,3},{26,15,1,1,7},{13,16,6,1,6},{19,16,1,1,7},{21,16,1,1,3},{22,16,3,1,6},{25,16,1,1,480},{11,17,1,1,4},{12,17,1,1,3},{13,17,5,1,6},{18,17,1,1,7},{20,17,1,1,3},{21,17,4,1,6},{25,17,1,1,3},{26,17,1,2,478},{2,18,15,1,6},{17,18,1,1,7},{19,18,1,1,478},{20,18,1,1,8},{21,18,5,1,6},{2,19,14,1,6},{16,19,1,1,7},{18,19,1,1,3},{19,19,1,1,271},{20,19,1,1,475},{21,19,4,1,6},{25,19,1,1,11},{2,20,1,1,475},{3,20,1,1,8},{4,20,11,1,6},{15,20,1,1,7},{17,20,1,1,475},{18,20,1,1,478},{19,20,1,1,3},{20,20,1,1,118},{21,20,2,1,6},{23,20,1,1,8},{24,20,1,1,11},{3,21,1,1,475},{4,21,10,1,3},{14,21,1,1,7},{16,21,1,1,271},{17,21,1,1,3},{18,21,1,1,479},{19,21,1,1,118},{20,21,2,1,6},{22,21,1,1,8},{23,21,1,1,11},{15,22,1,1,3},{16,22,1,1,475},{17,22,1,1,11},{18,22,3,1,6},{21,22,1,1,8},{22,22,1,1,11},{14,23,1,1,480},{15,23,1,1,6},{16,23,2,1,8},{18,23,2,1,6},{20,23,1,1,8},{21,23,1,1,478},{14,24,1,1,477},{15,24,1,1,3},{16,24,3,1,6},{19,24,1,1,8},{20,24,1,1,11},{13,25,1,1,478},{14,25,1,1,475},{16,25,1,1,3},{17,25,1,1,6},{18,25,1,1,8},{19,25,1,1,478},{13,26,1,1,7},{14,26,1,1,6},{15,26,1,1,479},{17,26,1,1,4},{18,26,1,1,478},{12,27,1,1,478},{13,27,1,1,8},{14,27,1,1,4},{15,27,1,1,475},{11,28,1,1,478},{12,28,1,1,8},{13,28,1,1,7},{11,29,1,1,480},{12,29,1,1,7}},{{2,6,28,1,239},{2,7,1,1,310},{3,7,18,1,311},{21,7,7,1,310},{28,7,1,1,311},{29,7,1,4,310},{2,8,3,1,310},{5,8,13,1,311},{18,8,2,1,310},{20,8,1,2,311},{21,8,1,1,481},{22,8,1,1,85},{23,8,1,1,482},{24,8,4,1,85},{28,8,1,2,239},{2,9,2,14,310},{4,9,1,14,311},{5,9,1,1,310},{6,9,11,1,483},{17,9,1,1,310},{18,9,1,2,311},{19,9,1,1,310},{21,9,1,1,484},{22,9,5,1,485},{27,9,1,1,481},{5,10,1,12,484},{17,10,1,1,486},{19,10,2,1,310},{21,10,8,1,311},{17,11,1,1,235},{18,11,3,2,311},{21,11,1,1,483},{22,11,6,1,232},{28,11,2,1,310},{17,12,1,8,486},{21,12,1,1,481},{27,12,1,1,85},{28,12,1,1,239},{29,12,1,1,310},{18,13,1,2,311},{19,13,2,2,310},{21,13,7,1,239},{28,13,2,1,310},{21,14,8,1,311},{29,14,1,4,310},{18,15,3,2,311},{21,15,1,2,481},{22,15,1,2,315},{23,15,1,2,235},{24,15,1,2,315},{25,15,1,2,235},{26,15,1,2,315},{27,15,1,2,482},{28,15,1,2,239},{18,17,1,2,311},{19,17,2,2,310},{21,17,8,1,311},{21,18,7,1,239},{28,18,2,1,310},{18,19,3,2,311},{21,19,1,1,481},{27,19,1,1,85},{28,19,1,1,239},{29,19,1,1,310},{17,20,1,1,235},{21,20,1,1,483},{22,20,6,1,232},{28,20,2,1,310},{17,21,1,1,486},{18,21,1,2,311},{19,21,2,1,310},{21,21,8,1,311},{29,21,1,4,310},{5,22,1,1,310},{6,22,11,1,483},{17,22,1,1,310},{19,22,1,1,310},{20,22,1,2,311},{21,22,1,1,484},{22,22,5,1,485},{27,22,1,1,481},{28,22,1,2,239},{2,23,3,1,310},{5,23,13,1,311},{18,23,2,1,310},{21,23,1,1,481},{22,23,1,1,85},{23,23,1,1,482},{24,23,4,1,85},{2,24,1,1,310},{3,24,18,1,311},{21,24,7,1,310},{28,24,1,1,311},{2,25,28,1,239}},{{14,3,1,1,348},{15,3,15,2,195},{14,4,1,1,487},{14,5,1,1,197},{15,5,14,1,195},{29,5,1,1,198},{15,6,1,1,197},{16,6,12,1,195},{28,6,1,1,198},{14,7,1,1,347},{16,7,1,1,197},{17,7,10,1,195},{27,7,1,1,198},{29,7,1,1,199},{14,8,1,1,487},{15,8,1,1,198},{17,8,1,2,341},{18,8,9,1,347},{28,8,1,1,199},{29,8,1,1,195},{14,9,1,1,348},{15,9,1,1,195},{16,9,1,1,198},{18,9,1,1,199},{19,9,1,1,340},{21,9,1,1,341},{22,9,1,1,199},{24,9,1,1,340},{25,9,1,1,199},{26,9,1,1,341},{27,9,1,1,199},{28,9,2,1,195},{14,10,1,1,487},{15,10,4,1,195},{19,10,1,3,348},{20,10,1,2,340},{21,10,2,2,195},{23,10,1,1,341},{24,10,1,1,347},{25,10,5,3,195},{7,11,1,1,200},{8,11,2,1,201},{10,11,1,1,200},{14,11,1,1,341},{15,11,2,1,198},{17,11,2,1,195},{23,11,2,1,341},{2,12,1,1,200},{3,12,1,1,201},{4,12,1,1,202},{5,12,1,1,203},{6,12,6,1,204},{12,12,1,1,203},{13,12,1,1,202},{14,12,1,1,201},{15,12,1,1,340},{17,12,1,1,198},{18,12,1,1,195},{21,12,2,1,340},{24,12,1,1,347},{2,13,14,1,204},{17,13,1,12,197},{18,13,2,1,195},{20,13,4,1,348},{24,13,6,1,195},{2,14,7,2,204},{9,14,1,1,203},{10,14,6,4,204},{18,14,12,9,195},{9,15,1,1,201},{2,16,6,1,204},{8,16,2,1,201},{2,17,5,1,204},{7,17,1,1,202},{9,17,1,1,203},{2,18,4,3,204},{6,18,1,1,203},{9,18,3,1,203},{12,18,4,3,204},{6,19,1,1,341},{11,19,1,1,200},{6,20,3,1,203},{9,20,1,1,340},{11,20,1,1,203},{2,21,6,4,204},{8,21,1,1,203},{10,21,1,1,202},{11,21,5,1,204},{8,22,1,1,202},{9,22,1,1,200},{10,22,6,2,204},{8,23,1,1,201},{9,23,1,1,203},{18,23,11,1,195},{29,23,1,1,341},{8,24,1,1,203},{9,24,6,1,204},{15,24,1,1,203},{18,24,10,1,195},{28,24,1,1,341},{3,25,1,1,202},{4,25,10,1,204},{14,25,1,1,202},{15,25,1,1,340},{4,26,1,1,200},{5,26,1,1,203},{6,26,6,1,204},{12,26,1,1,203},{13,26,1,1,200},{6,27,1,1,201},{7,27,1,1,203},{8,27,2,1,204},{10,27,1,1,203},{11,27,1,1,201},{8,28,2,1,203}},{{4,2,1,1,254},{5,2,1,1,252},{5,3,1,1,102},{6,3,1,1,252},{5,4,2,1,102},{7,4,1,1,107},{5,5,3,1,251},{8,5,1,1,405},{5,6,2,1,254},{7,6,1,1,406},{8,6,1,1,254},{9,6,16,1,109},{5,7,21,1,102},{26,7,1,1,253},{5,8,18,2,102},{23,8,1,1,103},{24,8,1,1,109},{25,8,1,1,107},{26,8,1,3,102},{27,8,1,1,406},{23,9,1,1,251},{25,9,1,1,406},{27,9,1,1,253},{5,10,19,1,102},{24,10,1,1,107},{25,10,1,1,103},{5,11,1,1,107},{6,11,20,1,103},{26,11,1,1,254},{5,12,2,1,85},{7,12,2,1,406},{5,13,3,1,102},{8,13,1,1,253},{5,14,2,1,102},{7,14,1,1,253},{5,15,1,1,102},{6,15,1,1,253},{5,16,1,1,254},{21,18,5,1,85},{26,18,1,1,406},{9,19,11,1,406},{20,19,1,1,409},{21,19,6,1,407},{27,19,1,1,408},{7,20,1,1,405},{8,20,1,1,409},{9,20,19,1,407},{28,20,1,1,405},{2,21,5,1,408},{7,21,22,1,407},{2,22,27,2,407},{2,24,5,1,405},{7,24,1,1,408},{8,24,21,1,407},{8,25,3,1,406},{11,25,1,1,405},{12,25,3,1,407},{15,25,2,1,408},{17,25,8,1,407},{25,25,1,1,409},{26,25,3,1,405},{12,26,1,1,408},{13,26,2,1,407},{16,26,1,1,405},{17,26,2,1,407},{19,26,2,1,408},{21,26,3,1,407},{24,26,1,1,408},{12,27,1,1,405},{13,27,1,1,407},{14,27,1,1,408},{15,27,1,1,409},{16,27,2,1,407},{18,27,1,1,408},{19,27,1,1,409},{20,27,2,1,408},{22,27,1,1,409},{23,27,1,1,407},{24,27,1,1,405},{13,28,1,1,409},{14,28,2,1,407},{16,28,1,1,408},{17,28,1,1,406},{19,28,1,1,406},{20,28,1,1,405},{21,28,1,1,406},{23,28,1,1,405},{24,28,1,1,406},{14,29,1,1,409},{15,29,1,1,408}},{{6,7,1,1,488},{7,7,1,1,59},{8,7,2,1,57},{10,7,1,1,488},{5,8,1,1,488},{6,8,5,1,57},{11,8,1,1,489},{4,9,1,1,86},{5,9,1,1,490},{6,9,5,1,59},{11,9,1,1,490},{21,9,1,1,489},{22,9,1,1,491},{24,9,1,2,489},{25,9,1,1,491},{4,10,1,2,492},{5,10,1,2,57},{6,10,1,1,489},{10,10,1,1,93},{11,10,1,2,57},{12,10,1,2,60},{22,10,1,1,490},{23,10,1,1,59},{25,10,1,1,490},{26,10,1,1,59},{27,10,1,1,489},{6,11,1,1,488},{8,11,1,1,488},{10,11,1,1,492},{16,11,1,2,488},{17,11,6,1,490},{23,11,2,2,57},{25,11,1,1,491},{26,11,1,1,488},{27,11,1,2,57},{28,11,1,2,491},{4,12,1,1,493},{5,12,2,1,57},{7,12,1,1,490},{8,12,1,1,494},{9,12,1,1,490},{10,12,1,1,57},{11,12,1,1,59},{12,12,1,1,489},{17,12,5,1,491},{22,12,1,1,490},{25,12,2,1,488},{5,13,1,1,493},{6,13,1,2,59},{7,13,1,1,57},{8,13,1,1,490},{9,13,1,1,57},{10,13,1,1,59},{22,13,2,1,59},{24,13,1,1,493},{25,13,1,1,61},{26,13,1,1,59},{27,13,1,1,489},{5,14,1,1,491},{7,14,1,1,490},{8,14,1,1,494},{9,14,1,1,59},{10,14,1,1,61},{11,14,1,1,488},{21,14,1,1,489},{22,14,1,1,491},{24,14,1,1,489},{25,14,1,1,488},{5,15,1,1,60},{6,15,1,1,57},{7,15,2,1,488},{9,15,1,1,491},{10,15,1,1,57},{11,15,1,1,60},{6,16,1,1,489},{7,16,1,1,488},{9,16,1,1,488},{10,16,1,1,489},{2,21,1,1,93},{3,21,3,1,86},{10,21,1,1,495},{11,21,2,1,496},{13,21,1,1,495},{14,21,1,1,497},{15,21,1,1,498},{16,21,1,1,496},{17,21,1,1,495},{18,21,1,1,496},{19,21,8,1,495},{27,21,1,2,94},{28,21,1,2,498},{29,21,1,1,93},{2,22,1,2,497},{3,22,1,1,496},{4,22,3,1,499},{7,22,1,1,94},{8,22,1,1,492},{9,22,1,1,496},{10,22,17,1,499},{29,22,1,1,94},{3,23,2,1,499},{5,23,1,1,497},{6,23,1,1,496},{7,23,1,1,499},{8,23,2,1,94},{10,23,1,1,496},{11,23,7,1,499},{18,23,1,1,498},{19,23,1,1,93},{20,23,4,1,493},{24,23,1,1,495},{25,23,2,1,496},{27,23,1,1,93},{2,24,1,1,498},{3,24,1,1,94},{4,24,3,1,497},{7,24,1,1,86},{11,24,1,1,86},{12,24,1,1,493},{13,24,4,1,93},{17,24,1,1,86}},{{11,6,1,2,500},{12,6,6,1,501},{18,6,2,1,502},{20,6,1,1,500},{12,7,8,1,501},{20,7,1,1,503},{12,8,1,1,504},{13,8,5,1,505},{11,9,1,2,500},{12,9,6,1,502},{18,9,2,1,503},{20,9,1,1,504},{12,10,8,1,501},{20,10,1,1,503},{11,11,7,1,504},{11,12,1,2,500},{12,12,6,1,502},{18,12,2,1,500},{20,12,1,1,504},{12,13,8,1,501},{20,13,1,1,503},{11,14,1,1,505},{12,14,6,1,506},{18,14,1,1,504},{10,18,1,1,505},{11,18,6,1,507},{17,18,1,1,508},{18,18,1,1,505},{19,18,1,1,508},{2,19,1,1,509},{3,19,7,1,510},{10,19,1,1,511},{11,19,9,1,512},{20,19,1,1,509},{21,19,7,1,507},{28,19,1,1,505},{2,20,1,3,511},{3,20,25,1,512},{28,20,1,1,511},{29,20,1,2,507},{3,21,4,1,512},{7,21,1,1,511},{8,21,1,1,510},{9,21,1,1,511},{10,21,18,1,512},{28,21,1,1,509},{3,22,1,1,512},{4,22,3,1,510},{7,22,1,1,505},{9,22,1,1,505},{10,22,1,1,507},{11,22,2,1,511},{13,22,1,1,506},{14,22,2,1,509},{16,22,1,1,511},{17,22,2,2,512},{19,22,1,1,511},{20,22,2,1,509},{22,22,6,1,506},{2,23,2,1,505},{10,23,1,1,505},{11,23,1,1,512},{12,23,1,1,506},{13,23,1,1,507},{16,23,1,1,507},{19,23,1,1,506},{9,24,1,2,505},{10,24,1,1,512},{11,24,1,1,509},{16,24,1,1,508},{17,24,2,1,513},{19,24,1,1,514},{10,25,2,1,506}},{{13,3,1,1,18},{14,3,1,1,19},{15,3,2,1,17},{17,3,1,1,19},{18,3,1,1,18},{12,4,1,1,18},{13,4,6,2,17},{19,4,1,1,515},{12,5,1,1,19},{19,5,1,1,19},{11,6,1,1,516},{12,6,1,1,17},{13,6,6,1,19},{19,6,1,1,17},{20,6,1,1,516},{10,7,1,3,517},{11,7,2,3,17},{19,7,2,3,17},{21,7,1,3,517},{13,9,1,1,516},{14,9,1,1,18},{15,9,2,1,19},{17,9,1,1,18},{18,9,1,1,516},{11,10,1,1,16},{12,10,2,1,17},{14,10,4,3,19},{18,10,2,1,17},{20,10,1,1,16},{12,11,1,1,16},{13,11,1,1,17},{18,11,1,1,17},{19,11,1,1,16},{11,12,1,1,18},{12,12,1,1,515},{13,12,1,1,16},{18,12,1,1,16},{19,12,1,1,18},{11,13,1,1,13},{12,13,1,1,17},{13,13,6,1,19},{19,13,1,1,17},{20,13,1,1,18},{12,14,1,1,518},{13,14,1,1,17},{14,14,1,1,13},{15,14,1,1,515},{16,14,1,1,516},{17,14,1,1,16},{18,14,1,1,17},{19,14,1,1,13},{13,15,1,1,518},{14,15,1,1,16},{17,15,1,1,19},{18,15,1,1,13},{10,19,1,1,519},{11,19,1,1,515},{12,19,8,1,519},{2,20,2,1,520},{4,20,1,1,516},{5,20,1,1,520},{6,20,3,1,521},{9,20,1,1,522},{10,20,1,1,523},{11,20,1,1,524},{12,20,2,1,523},{14,20,1,1,524},{15,20,1,1,523},{16,20,4,1,524},{20,20,1,1,521},{23,20,2,1,520},{29,20,1,1,519},{2,21,1,1,524},{3,21,3,1,522},{6,21,1,2,523},{7,21,4,1,524},{11,21,1,2,523},{12,21,4,1,524},{16,21,4,1,523},{20,21,3,1,524},{23,21,1,1,523},{24,21,1,1,522},{25,21,1,1,519},{26,21,1,1,520},{27,21,1,1,519},{28,21,1,1,520},{29,21,1,1,522},{2,22,1,1,523},{3,22,1,1,519},{5,22,1,1,519},{7,22,1,1,521},{8,22,2,1,520},{10,22,1,1,521},{12,22,1,1,522},{13,22,3,1,521},{16,22,1,1,523},{17,22,1,1,524},{18,22,2,1,523},{20,22,1,1,522},{21,22,1,1,521},{22,22,1,1,520},{23,22,1,1,519},{2,23,1,1,519},{3,23,1,1,520},{4,23,1,1,519},{5,23,1,1,520},{6,23,1,1,521},{11,23,1,1,520},{12,23,1,1,524},{13,23,1,1,519},{16,23,1,1,522},{17,23,2,1,523},{19,23,1,2,524},{20,23,1,2,521},{12,24,2,1,522},{14,24,1,1,519},{15,24,1,1,522},{16,24,1,1,523},{17,24,1,1,522},{18,24,1,1,523},{12,25,1,1,519},{13,25,1,3,524},{14,25,3,1,523},{17,25,1,1,524},{18,25,1,1,522},{19,25,1,1,519},{12,26,1,1,521},{14,26,1,2,523},{15,26,1,1,524},{16,26,1,1,523},{17,26,1,1,520},{12,27,1,1,522},{15,27,1,1,521},{16,27,1,1,519},{12,28,2,1,522},{14,28,1,1,519}},{{3,2,1,23,458},{4,2,23,1,131},{27,2,1,24,458},{4,3,9,2,131},{13,3,5,1,311},{18,3,9,1,131},{13,4,6,1,458},{19,4,8,1,131},{4,5,7,1,131},{11,5,1,1,311},{12,5,1,1,456},{13,5,5,1,388},{18,5,1,1,385},{19,5,1,6,311},{20,5,7,6,131},{4,6,6,1,131},{10,6,1,1,311},{11,6,1,1,456},{18,6,1,2,382},{4,7,5,2,131},{9,7,1,1,311},{10,7,1,1,456},{9,8,1,1,456},{18,8,1,1,385},{4,9,3,6,131},{7,9,1,6,311},{8,9,1,1,451},{18,9,1,1,382},{8,10,1,5,382},{14,10,4,1,382},{18,10,1,1,385},{14,11,1,1,458},{15,11,1,5,311},{16,11,1,2,131},{17,11,2,1,311},{19,11,8,1,131},{14,12,1,3,132},{17,12,6,1,458},{23,12,4,1,131},{16,13,1,4,132},{17,13,5,1,388},{22,13,1,1,382},{23,13,1,7,311},{24,13,3,7,131},{22,14,1,5,456},{4,15,4,2,131},{8,15,1,1,383},{9,15,5,1,385},{14,15,1,1,131},{8,16,8,1,311},{4,17,8,1,131},{12,17,1,1,454},{13,17,4,1,383},{4,18,7,6,131},{11,18,1,6,311},{12,18,1,1,457},{12,19,1,2,525},{22,19,1,1,454},{21,20,1,1,454},{22,20,1,1,311},{23,20,4,1,131},{12,21,1,1,457},{20,21,1,1,454},{21,21,1,1,311},{22,21,5,1,131},{12,22,1,1,525},{19,22,1,1,454},{20,22,1,1,311},{21,22,6,1,131},{12,23,6,1,451},{18,23,1,1,454},{19,23,1,1,311},{20,23,7,1,131},{4,24,8,1,131},{12,24,6,1,311},{18,24,9,1,131},{3,25,1,1,131},{4,25,23,1,311},{3,26,1,1,451},{4,26,23,1,137},{27,26,1,1,451},{3,28,1,1,383},{4,28,23,1,454},{27,28,1,1,383},{3,29,1,1,131},{4,29,23,1,311},{27,29,1,1,458}},{{2,2,3,1,526},{5,2,1,1,527},{26,2,1,1,527},{27,2,3,1,526},{2,3,1,2,526},{3,3,1,1,528},{4,3,1,1,527},{5,3,1,1,529},{26,3,1,1,529},{27,3,1,1,527},{28,3,1,1,528},{29,3,1,2,526},{3,4,1,1,527},{28,4,1,1,527},{2,5,1,1,527},{29,5,1,1,527},{14,6,2,1,529},{20,6,1,1,530},{21,6,1,1,531},{12,7,1,1,530},{13,7,1,1,532},{14,7,2,1,533},{16,7,1,1,532},{17,7,2,1,534},{19,7,1,1,535},{20,7,1,1,6},{21,7,1,1,534},{9,8,1,1,531},{10,8,1,2,6},{11,8,1,1,536},{12,8,1,1,534},{13,8,8,4,6},{21,8,1,1,535},{9,9,1,1,529},{11,9,1,1,534},{12,9,1,1,530},{21,9,1,1,532},{10,10,1,2,533},{11,10,1,1,537},{12,10,1,1,538},{21,10,1,1,528},{11,11,1,1,532},{12,11,1,1,531},{21,11,1,1,533},{10,12,1,1,532},{11,12,1,1,533},{12,12,1,1,529},{13,12,2,1,6},{15,12,2,1,533},{17,12,4,1,6},{21,12,1,1,537},{10,13,1,1,535},{11,13,1,5,6},{12,13,1,2,531},{13,13,1,1,530},{14,13,1,1,531},{15,13,2,1,529},{17,13,1,1,530},{18,13,1,1,270},{19,13,1,1,536},{20,13,1,1,531},{10,14,1,1,536},{10,15,1,2,530},{12,15,1,1,271},{12,16,1,1,534},{10,17,1,1,539},{12,17,1,1,530},{13,17,1,1,531},{10,18,1,1,529},{11,18,1,1,534},{13,18,1,1,6},{14,18,1,1,537},{12,19,1,1,118},{13,19,2,1,6},{15,19,1,1,537},{16,19,2,1,531},{11,20,1,1,535},{12,20,6,1,6},{18,20,1,1,535},{10,21,1,1,537},{11,21,8,1,6},{19,21,1,1,535},{9,22,1,1,534},{10,22,10,1,6},{20,22,1,1,535},{8,23,1,1,530},{9,23,12,1,6},{21,23,1,1,535},{7,24,1,1,531},{8,24,14,1,6},{22,24,1,1,535},{23,24,1,1,529},{7,25,2,1,271},{9,25,1,1,539},{10,25,13,1,271},{2,26,1,1,527},{29,26,1,1,527},{2,27,1,2,526},{3,27,1,1,527},{28,27,1,1,527},{29,27,1,2,526},{3,28,1,1,528},{4,28,1,1,527},{5,28,1,1,529},{26,28,1,1,529},{27,28,1,1,527},{28,28,1,1,528},{2,29,3,1,526},{5,29,1,1,527},{26,29,1,1,527},{27,29,3,1,526}},{{2,2,10,10,540},{12,2,1,10,541},{13,2,1,11,542},{18,2,1,11,542},{19,2,1,10,541},{20,2,10,10,540},{2,12,11,1,541},{19,12,11,1,541},{2,13,11,1,543},{13,13,1,1,544},{18,13,1,1,544},{19,13,11,1,543},{2,18,11,1,543},{13,18,1,1,544},{18,18,1,1,544},{19,18,11,1,543},{2,19,11,1,541},{13,19,1,11,542},{18,19,1,11,542},{19,19,11,1,541},{2,20,10,10,540},{12,20,1,10,541},{19,20,1,10,541},{20,20,10,10,540}},{{14,3,1,2,545},{15,3,15,2,370},{14,5,1,1,373},{15,5,14,1,370},{29,5,1,1,369},{15,6,1,1,373},{16,6,12,1,370},{28,6,1,1,369},{14,7,1,6,545},{15,7,1,1,546},{16,7,1,2,373},{17,7,10,1,370},{27,7,1,1,369},{29,7,1,1,371},{15,8,1,1,370},{17,8,1,1,546},{18,8,9,1,547},{28,8,1,1,371},{29,8,1,1,370},{15,9,2,1,370},{17,9,2,1,372},{19,9,1,1,371},{21,9,1,1,371},{22,9,1,1,372},{23,9,2,1,546},{25,9,1,1,372},{26,9,1,1,371},{27,9,1,1,372},{28,9,2,1,370},{15,10,5,3,370},{20,10,1,2,546},{21,10,2,1,370},{23,10,1,1,372},{24,10,1,3,547},{25,10,5,3,370},{21,11,2,1,369},{23,11,1,1,371},{20,12,4,1,546},{15,13,2,1,546},{17,13,1,1,372},{18,13,12,9,370},{2,14,1,1,548},{3,14,3,1,59},{6,14,1,1,61},{11,14,1,1,549},{12,14,4,1,59},{16,14,1,11,60},{17,14,1,10,371},{2,15,4,4,57},{6,15,1,4,59},{11,15,1,4,89},{12,15,4,4,57},{2,19,14,3,57},{2,22,2,1,57},{4,22,4,1,550},{8,22,1,1,549},{9,22,4,1,548},{13,22,3,1,57},{18,22,11,1,370},{29,22,1,1,369},{2,23,1,2,57},{3,23,1,2,59},{13,23,1,1,550},{14,23,2,2,57},{18,23,10,1,370},{28,23,1,1,369},{29,23,1,1,546},{13,24,1,1,549},{17,24,1,1,373},{18,24,1,1,372},{19,24,1,1,371},{20,24,8,1,372},{2,25,2,1,57},{4,25,4,1,60},{8,25,1,1,89},{9,25,4,1,59},{13,25,3,1,57},{16,25,1,3,89},{2,26,14,2,57},{2,28,14,1,551},{16,28,1,1,549}},{{10,5,1,1,552},{11,5,4,1,102},{15,5,1,1,553},{8,6,2,1,109},{10,6,6,1,552},{16,6,2,1,554},{18,6,1,1,555},{19,6,1,1,552},{20,6,1,1,555},{21,6,3,1,552},{24,6,1,1,554},{7,7,1,1,107},{8,7,2,1,102},{10,7,5,1,103},{15,7,1,1,102},{16,7,1,4,107},{17,7,1,5,555},{18,7,6,1,102},{24,7,1,1,103},{7,8,3,1,102},{10,8,5,1,552},{15,8,1,1,555},{18,8,3,3,102},{21,8,1,1,103},{22,8,1,1,555},{23,8,1,1,102},{24,8,1,1,107},{7,9,9,1,102},{23,9,1,1,553},{24,9,1,3,103},{7,10,3,1,102},{10,10,5,1,555},{15,10,1,1,553},{21,10,1,1,555},{22,10,1,1,552},{23,10,1,1,102},{7,11,1,1,103},{8,11,2,1,102},{10,11,7,1,103},{18,11,6,1,102},{8,12,2,1,108},{10,12,5,1,555},{15,12,1,1,107},{16,12,2,1,552},{18,12,5,1,553},{23,12,1,1,108},{24,12,1,1,554},{10,13,1,1,552},{11,13,1,1,103},{12,13,2,1,553},{14,13,1,1,103},{15,13,1,1,553},{11,14,5,1,109},{8,18,4,1,509},{12,18,1,1,506},{13,18,1,1,507},{6,19,1,1,505},{7,19,1,1,556},{8,19,6,1,511},{14,19,1,1,507},{16,19,1,1,505},{5,20,1,1,505},{6,20,1,2,511},{7,20,1,1,507},{8,20,1,1,509},{9,20,5,2,511},{14,20,1,1,509},{16,20,5,1,509},{21,20,1,1,506},{5,21,1,1,507},{7,21,2,1,509},{14,21,1,1,506},{15,21,1,1,509},{16,21,1,1,511},{17,21,1,2,509},{18,21,4,1,506},{3,22,1,1,505},{4,22,1,1,507},{5,22,12,1,511},{18,22,3,1,506},{21,22,3,1,509},{24,22,2,1,511},{26,22,3,1,509},{29,22,1,1,507},{2,23,1,1,506},{3,23,26,1,511},{29,23,1,2,509},{2,24,27,1,511},{2,25,1,1,509},{3,25,7,1,511},{10,25,1,1,509},{11,25,2,1,506},{13,25,6,1,509},{19,25,9,1,511},{28,25,1,1,509},{29,25,1,1,507},{3,26,1,1,505},{4,26,1,1,509},{5,26,4,1,511},{9,26,1,1,506},{10,26,1,1,507},{11,26,1,1,505},{20,26,6,1,505},{27,26,1,1,505}},{{12,2,1,1,557},{13,2,5,1,17},{18,2,1,1,557},{10,3,1,1,558},{11,3,1,2,19},{12,3,1,1,17},{13,3,1,1,16},{14,3,1,2,559},{15,3,1,1,558},{16,3,1,2,559},{17,3,1,1,16},{18,3,1,1,17},{19,3,1,2,19},{20,3,1,1,558},{9,4,1,1,559},{10,4,1,1,17},{15,4,1,1,13},{20,4,1,1,17},{21,4,1,1,558},{9,5,1,2,17},{10,5,1,1,16},{12,5,1,1,559},{13,5,5,1,17},{18,5,1,1,559},{20,5,1,1,16},{21,5,1,1,19},{8,6,1,1,557},{11,6,1,1,13},{12,6,1,1,17},{13,6,1,1,16},{14,6,1,1,558},{15,6,1,1,560},{16,6,1,1,558},{17,6,1,1,557},{18,6,1,1,17},{19,6,1,1,559},{21,6,1,1,17},{22,6,1,1,557},{8,7,1,5,17},{9,7,1,1,13},{11,7,1,2,17},{12,7,1,1,557},{15,7,1,1,561},{18,7,1,1,557},{19,7,1,2,17},{21,7,1,1,557},{22,7,1,5,17},{7,8,1,1,558},{10,8,1,1,557},{14,8,1,1,557},{15,8,1,1,17},{16,8,1,1,557},{18,8,1,2,562},{20,8,1,1,559},{21,8,1,1,558},{23,8,1,1,562},{7,9,1,1,18},{10,9,1,1,16},{11,9,1,1,563},{12,9,1,1,560},{13,9,1,1,19},{14,9,3,1,17},{17,9,1,1,561},{19,9,1,1,563},{20,9,1,1,16},{23,9,1,2,558},{7,10,1,1,558},{10,10,1,1,557},{11,10,1,2,17},{13,10,1,1,558},{14,10,1,1,563},{15,10,1,2,17},{16,10,1,1,19},{17,10,1,1,558},{19,10,1,2,17},{20,10,1,1,557},{9,11,1,1,559},{10,11,1,1,558},{12,11,1,1,559},{14,11,1,1,558},{16,11,1,1,558},{18,11,1,1,559},{20,11,1,1,558},{21,11,1,1,559},{8,12,1,1,16},{9,12,1,1,19},{11,12,1,1,19},{12,12,1,1,17},{13,12,1,1,559},{15,12,1,1,560},{17,12,1,1,559},{18,12,1,1,17},{19,12,1,1,19},{21,12,1,1,19},{22,12,1,1,16},{6,13,2,1,560},{8,13,1,1,18},{9,13,1,1,17},{10,13,1,1,559},{12,13,1,1,19},{13,13,1,1,17},{14,13,1,1,19},{15,13,1,1,561},{16,13,1,1,19},{17,13,1,1,17},{18,13,1,1,19},{20,13,1,1,559},{21,13,1,1,17},{22,13,1,1,558},{23,13,2,1,560},{6,14,1,1,562},{7,14,1,2,564},{9,14,1,1,13},{10,14,1,1,17},{11,14,1,1,559},{13,14,1,1,559},{14,14,1,1,16},{15,14,1,1,17},{16,14,1,1,16},{17,14,1,1,559},{19,14,1,1,559},{20,14,1,1,17},{21,14,1,1,559},{23,14,1,2,564},{24,14,1,1,562},{8,15,1,1,565},{10,15,1,1,13},{11,15,1,1,17},{12,15,1,2,19},{13,15,1,1,558},{17,15,1,1,558},{18,15,1,2,19},{19,15,1,1,17},{20,15,1,1,13},{22,15,1,1,565},{5,16,1,1,566},{6,16,1,1,562},{7,16,1,1,566},{8,16,1,1,564},{9,16,1,1,566},{11,16,1,1,18},{13,16,2,1,17},{15,16,1,1,19},{16,16,2,1,17},{19,16,1,1,558},{21,16,1,1,566},{22,16,1,1,564},{23,16,1,1,566},{24,16,1,1,562},{25,16,1,1,566},{4,17,1,1,566},{5,17,1,1,564},{6,17,2,1,560},{8,17,2,1,564},{10,17,1,1,565},{11,17,1,1,562},{13,17,1,1,558},{14,17,3,1,559},{17,17,1,1,562},{19,17,1,1,562},{20,17,1,1,565},{21,17,2,1,564},{23,17,2,1,560},{25,17,1,1,564},{26,17,1,1,566},{4,18,2,1,564},{6,18,1,1,566},{7,18,1,3,562},{8,18,4,1,564},{12,18,1,1,565},{13,18,1,1,566},{14,18,1,1,562},{16,18,1,1,562},{17,18,1,1,566},{18,18,1,1,565},{19,18,4,1,564},{23,18,1,3,562},{24,18,1,1,566},{25,18,2,1,564},{4,19,1,1,565},{5,19,1,1,564},{6,19,1,1,565},{8,19,1,1,565},{9,19,6,1,564},{16,19,6,1,564},{22,19,1,1,565},{24,19,1,1,565},{25,19,1,1,564},{26,19,1,1,565},{4,20,1,1,567},{5,20,2,2,564},{8,20,1,1,566},{9,20,5,3,564},{14,20,1,4,565},{16,20,1,4,565},{17,20,5,3,564},{22,20,1,1,566},{24,20,2,2,564},{26,20,1,1,567},{4,21,1,1,562},{7,21,1,1,567},{8,21,1,1,560},{22,21,1,1,560},{23,21,1,1,567},{26,21,1,1,562},{5,22,1,1,565},{6,22,1,1,564},{7,22,1,1,566},{8,22,1,1,562},{22,22,1,1,562},{23,22,1,1,566},{24,22,1,1,564},{25,22,1,1,565},{5,23,1,1,566},{6,23,2,1,564},{9,23,1,1,565},{10,23,4,1,564},{17,23,4,1,564},{21,23,1,1,565},{23,23,2,1,564},{25,23,1,1,566},{6,24,2,1,568},{9,24,1,1,562},{10,24,3,1,568},{13,24,2,1,562},{16,24,2,1,562},{18,24,3,1,568},{21,24,1,1,562},{23,24,2,1,568},{12,25,3,1,13},{15,25,1,1,16},{16,25,3,1,13},{12,26,1,1,557},{13,26,5,2,17},{18,26,1,1,557},{13,28,1,1,16},{14,28,3,1,17},{17,28,1,1,16},{13,29,1,1,559},{14,29,3,1,563},{17,29,1,1,559}}}
 local category_icons={["CONTAINER"]=39,["AMMO"]=35,["SUPPLY"]=48,["STIMS"]=54,["GRENADES"]=22,["COMMON"]=13,["RARE"]=45,["SUPER"]=63,["SAMPLE"]=16,["PACK"]=64,["WEAPON"]=41,["TERMINAL"]=9,["OTHER"]=39,["MEDALS"]=37,["CREDITS"]=61,["REQ"]=47}
 local named_icons={["AC-8 AUTOCANNON"]=5,["AUTOCANNON BACKPACK"]=5,["RL-77 AIRBURST ROCKET LAUNCHER"]=2,["AIRBURST ROCKET BACKPACK"]=2,["APW-1 ANTI-MATERIEL RIFLE"]=3,["ARC-3 ARC THROWER"]=4,["B-1 SUPPLY PACK"]=64,["SH-20 BALLISTIC SHIELD BACKPACK"]=6,["BALLISTIC SHIELD BACKPACK MK2"]=6,["BALLISTIC SHIELD BACKPACK SMALL"]=6,["BELT FED GRENADE LAUNCHER"]=7,["BELT FED GRENADE LAUNCHER BACKPACK"]=7,["C4 CHARGE BACKPACK"]=10,["BOMB BACKPACK"]=40,["AX/AR-23 GUARD DOG"]=24,["GUARD DOG"]=24,["GUARD DOG ROVER"]=51,["GUARD DOG HOT DOG"]=27,["DRONE GAS PROJECTOR BACKPACK"]=18,["GUARD DOG STUN BACKPACK"]=30,["LIFT-850 JUMP PACK"]=29,["LIFT-860 WARP PACK"]=66,["HOVER BACKPACK"]=28,["SH-32 SHIELD GENERATOR PACK"]=56,["SH-51 DIRECTIONAL SHIELD"]=17,["EAT-17 EXPENDABLE ANTI-TANK"]=19,["EXPENDABLE NAPALM LAUNCHER"]=20,["FLAM-40 FLAMETHROWER"]=21,["HEAVY FLAMETHROWER"]=14,["HEAVY FLAMETHROWER BACKPACK"]=14,["GL-21 GRENADE LAUNCHER"]=23,["GR-8 RECOILLESS RIFLE"]=46,["RECOILLESS RIFLE BACKPACK"]=46,["FAF-14 SPEAR"]=57,["SPEAR BACKPACK"]=57,["FAF MISSILE LAUNCHER HELGHAST"]=65,["FAF MISSILE LAUNCHER HELGHAST BACKPACK"]=65,["LAS-98 LASER CANNON"]=31,["LAS-99 QUASAR CANNON"]=43,["RS-422 RAILGUN"]=44,["MG-43 MACHINE GUN"]=34,["MG-206 HEAVY MACHINE GUN"]=25,["M-105 STALWART"]=59,["M-1000 MAXIGUN"]=36,["MINIGUN BACKPACK"]=36,["MLS-4X COMMANDO"]=12,["TX-41 STERILIZER"]=60,["HARPOON GUN"]=58,["CQC-1 ONE TRUE FLAG"]=38,["CQC-9 DEFOLIATION TOOL"]=15,["SLEDGE HAMMER"]=8,["HELLBOMB"]=26,["MISSION FLAG"]=62,["EXPLOSIVE SHELL"]=52,["HIGH-YIELD EXPLOSIVE SHELL"]=52,["MINI-NUKE SHELL"]=52,["NAPALM SHELL"]=52,["SMOKE SHELL"]=52,["STATIC FIELD SHELL"]=52,["EGG"]=42,["LARVA CONTAINER"]=49,["SAMPLE CONTAINER"]=39,["LOOT CACHE"]=39,["BATTERY"]=39,["BRIEFCASE"]=39,["CHEMICALS BACKPACK"]=39,["BLACK BOX"]=11,["DATA CASE"]=50,["INTEL"]=50,["INTEL PICKUP"]=50,["DATA UPLOAD TERMINAL"]=50,["ICBM TERMINAL"]=32,["MISSILE LOCK"]=32,["WARHEAD"]=32,["ARTILLERY TERMINAL"]=53,["CANNON CRANK"]=53,["CANNON LOCK"]=53,["ANTENNA CONTROL"]=33,["LIDAR TERMINAL"]=33,["RADAR TERMINAL"]=33,["TOWER CONTROL"]=33,["OIL TERMINAL"]=1,["OIL VALVE"]=1,["OIL CONNECTION"]=1,["REFUELING TERMINAL"]=1,["GALACTIC WAR"]=9,["TERMINAL"]=9,["POWER TERMINAL"]=9,["SAM SITE TERMINAL"]=55,["MEDIC BACKPACK"]=54}
 local smooth_letters={["A"]={["advance"]=9.0,["rects"]={{3,0,1,1,3},{4,0,1,1,5},{3,1,1,2,5},{4,1,1,1,4},{5,1,1,1,2},{2,2,1,1,2},{4,2,1,1,2},{5,2,1,1,4},{2,3,2,1,3},{4,3,1,1,1},{5,3,1,1,5},{6,3,1,1,1},{2,4,1,1,5},{3,4,1,1,1},{5,4,1,1,4},{6,4,1,1,3},{1,5,1,1,2},{2,5,1,1,4},{5,5,1,1,2},{6,5,1,1,5},{1,6,1,1,4},{2,6,5,1,5},{7,6,1,1,2},{0,7,1,1,1},{1,7,1,1,5},{2,7,1,1,1},{6,7,1,1,3},{7,7,1,1,4},{0,8,1,1,2},{1,8,1,1,4},{6,8,1,1,1},{7,8,1,1,5},{8,8,1,1,1},{0,9,1,1,4},{1,9,1,1,2},{7,9,1,1,4},{8,9,1,1,2}}},["B"]={["advance"]=9.0,["rects"]={{1,0,4,1,5},{5,0,1,1,4},{6,0,1,1,2},{1,1,1,3,5},{2,1,1,3,1},{5,1,1,1,1},{6,1,1,1,5},{7,1,1,2,2},{6,2,1,1,4},{5,3,1,1,1},{6,3,1,1,5},{7,3,1,1,1},{1,4,5,1,5},{6,4,1,1,3},{1,5,1,4,5},{2,5,1,4,1},{5,5,1,1,1},{6,5,1,1,4},{7,5,1,1,3},{6,6,1,2,2},{7,6,1,2,5},{5,8,1,1,1},{6,8,1,1,4},{7,8,1,1,3},{1,9,5,1,5},{6,9,1,1,3}}},["C"]={["advance"]=9.0,["rects"]={{2,0,1,1,1},{3,0,1,1,4},{4,0,2,1,5},{6,0,1,1,4},{7,0,1,1,1},{1,1,1,1,1},{2,1,1,1,5},{3,1,1,1,2},{6,1,1,1,3},{7,1,1,1,5},{8,1,1,1,1},{1,2,1,1,4},{2,2,1,1,2},{7,2,1,1,4},{8,2,1,1,2},{0,3,1,1,1},{1,3,1,4,5},{0,4,1,2,2},{0,6,1,1,1},{2,6,1,1,1},{7,6,2,1,1},{1,7,1,1,4},{2,7,1,1,2},{7,7,1,1,4},{8,7,1,1,3},{1,8,1,1,1},{2,8,1,1,5},{3,8,1,1,2},{6,8,1,2,3},{7,8,1,1,5},{8,8,1,1,1},{2,9,1,1,1},{3,9,1,1,4},{4,9,2,1,5},{7,9,1,1,1}}},["D"]={["advance"]=9.0,["rects"]={{1,0,5,1,5},{6,0,1,1,3},{1,1,1,8,5},{2,1,1,8,1},{5,1,1,1,1},{6,1,2,1,4},{7,2,1,1,5},{8,2,1,1,1},{7,3,1,1,4},{8,3,1,1,3},{7,4,2,2,3},{7,6,1,1,4},{8,6,1,1,3},{7,7,1,1,5},{8,7,1,1,1},{5,8,1,1,1},{6,8,2,1,4},{1,9,4,1,5},{5,9,1,1,4},{6,9,1,1,3}}},["E"]={["advance"]=9.0,["rects"]={{1,0,6,1,5},{7,0,1,1,4},{1,1,1,3,5},{2,1,1,3,1},{1,4,6,1,5},{7,4,1,1,2},{1,5,1,4,5},{2,5,1,4,1},{1,9,7,1,5}}},["F"]={["advance"]=8.0,["rects"]={{1,0,6,1,5},{7,0,1,1,2},{1,1,1,3,5},{2,1,1,3,1},{1,4,5,1,5},{6,4,1,1,3},{1,5,1,5,5},{2,5,1,5,1}}},["G"]={["advance"]=10.0,["rects"]={{2,0,1,1,1},{3,0,1,2,3},{4,0,2,1,5},{6,0,1,1,4},{7,0,1,1,2},{1,1,1,1,1},{2,1,1,1,5},{4,1,1,1,1},{6,1,1,1,1},{7,1,1,1,4},{8,1,1,1,3},{1,2,1,1,4},{2,2,1,1,3},{7,2,1,1,1},{8,2,1,1,5},{0,3,1,4,1},{1,3,1,4,5},{2,3,1,1,1},{5,5,1,1,3},{6,5,3,1,5},{9,5,1,4,1},{2,6,1,1,1},{8,6,1,3,5},{1,7,1,1,4},{2,7,1,1,3},{1,8,1,1,1},{2,8,1,1,5},{3,8,1,2,3},{4,8,1,1,1},{6,8,1,1,1},{7,8,1,2,3},{2,9,1,1,1},{4,9,1,1,4},{5,9,1,1,5},{6,9,1,1,4},{8,9,1,1,1}}},["H"]={["advance"]=9.0,["rects"]={{1,0,1,4,5},{2,0,1,4,1},{7,0,1,4,4},{8,0,1,10,2},{1,4,7,1,5},{1,5,1,5,5},{2,5,1,5,1},{7,5,1,5,4}}},["I"]={["advance"]=4.0,["rects"]={{1,0,1,10,4},{2,0,1,10,2}}},["J"]={["advance"]=7.0,["rects"]={{4,0,1,8,4},{5,0,1,8,2},{0,7,2,1,3},{0,8,1,1,2},{1,8,1,1,4},{3,8,1,1,1},{4,8,1,1,5},{5,8,1,1,1},{1,9,1,1,3},{2,9,2,1,5},{4,9,1,1,2}}},["K"]={["advance"]=9.0,["rects"]={{1,0,1,5,5},{2,0,1,4,1},{6,0,1,1,3},{7,0,1,1,5},{8,0,1,1,1},{5,1,1,1,3},{6,1,1,1,5},{7,1,1,1,1},{4,2,1,1,2},{5,2,1,1,5},{6,2,1,1,1},{3,3,1,1,2},{4,3,1,1,5},{5,3,1,1,2},{2,4,1,1,2},{3,4,1,1,5},{4,4,1,1,4},{1,5,2,1,5},{3,5,1,1,3},{4,5,1,1,5},{5,5,1,1,2},{1,6,1,4,5},{2,6,1,1,3},{4,6,1,1,2},{5,6,1,1,5},{6,6,1,1,1},{2,7,1,3,1},{5,7,2,1,4},{5,8,1,1,1},{6,8,1,1,5},{7,8,1,1,3},{6,9,1,1,2},{7,9,1,1,5},{8,9,1,1,1}}},["L"]={["advance"]=7.0,["rects"]={{1,0,1,9,5},{2,0,1,9,1},{1,9,5,1,5},{6,9,1,1,4}}},["M"]={["advance"]=11.0,["rects"]={{1,0,2,1,5},{8,0,1,1,5},{9,0,1,1,4},{1,1,1,9,5},{2,1,1,1,4},{3,1,1,1,2},{7,1,1,1,2},{8,1,2,1,4},{2,2,2,1,3},{7,2,2,1,3},{9,2,1,8,4},{2,3,1,3,1},{3,3,1,1,5},{7,3,1,1,4},{8,3,1,2,2},{3,4,1,1,4},{4,4,1,1,2},{6,4,1,1,2},{7,4,1,1,3},{3,5,2,1,3},{6,5,1,1,3},{7,5,2,1,2},{2,6,2,1,1},{4,6,1,2,5},{6,6,1,1,5},{8,6,1,4,2},{2,7,1,3,1},{5,7,1,1,3},{6,7,1,1,4},{4,8,1,1,3},{5,8,1,2,5},{6,8,1,1,2},{4,9,1,1,2},{6,9,1,1,1}}},["N"]={["advance"]=9.0,["rects"]={{1,0,1,10,5},{2,0,1,1,3},{7,0,1,8,4},{8,0,1,10,2},{2,1,1,1,4},{3,1,1,1,1},{2,2,1,1,2},{3,2,1,2,3},{2,3,1,1,1},{4,3,1,1,1},{2,4,2,1,1},{4,4,1,1,4},{2,5,1,5,1},{4,5,1,1,3},{5,5,1,1,2},{5,6,1,1,4},{5,7,1,1,2},{6,7,1,1,3},{6,8,1,1,4},{7,8,1,2,5},{6,9,1,1,1}}},["O"]={["advance"]=10.0,["rects"]={{2,0,1,1,1},{3,0,1,1,4},{4,0,2,1,5},{6,0,1,1,4},{7,0,1,1,1},{1,1,1,1,1},{2,1,1,1,5},{3,1,1,1,2},{4,1,1,1,1},{6,1,1,1,2},{7,1,1,1,5},{8,1,1,1,2},{1,2,1,1,4},{2,2,1,1,2},{7,2,1,1,2},{8,2,1,2,5},{0,3,1,1,1},{1,3,1,4,5},{9,3,1,4,2},{0,4,1,2,2},{8,4,1,2,4},{0,6,1,1,1},{8,6,1,2,5},{1,7,1,1,4},{2,7,1,1,3},{7,7,1,1,2},{1,8,1,1,1},{2,8,1,1,5},{3,8,1,1,2},{6,8,1,1,2},{7,8,1,1,5},{8,8,1,1,2},{2,9,1,1,1},{3,9,1,1,3},{4,9,2,1,5},{6,9,1,1,4},{7,9,1,1,1}}},["P"]={["advance"]=9.0,["rects"]={{1,0,5,1,5},{6,0,1,2,3},{7,0,1,1,1},{1,1,1,4,5},{2,1,1,4,1},{7,1,1,1,4},{6,2,1,2,1},{7,2,1,2,5},{5,4,1,1,1},{6,4,1,1,4},{7,4,1,1,3},{1,5,5,1,5},{6,5,1,1,3},{1,6,1,4,5},{2,6,1,4,1}}},["Q"]={["advance"]=10.0,["rects"]={{2,0,1,1,1},{3,0,1,1,4},{4,0,2,1,5},{6,0,1,1,4},{7,0,1,1,1},{1,1,1,1,1},{2,1,1,1,5},{3,1,1,1,2},{4,1,1,1,1},{6,1,1,1,2},{7,1,1,1,5},{8,1,1,1,1},{1,2,1,1,4},{2,2,1,1,2},{7,2,1,1,2},{8,2,1,1,4},{0,3,1,1,1},{1,3,1,1,5},{8,3,1,1,5},{9,3,1,1,1},{0,4,1,2,2},{1,4,1,2,4},{8,4,1,2,4},{9,4,1,2,2},{0,6,1,1,1},{1,6,1,1,5},{8,6,1,2,5},{9,6,1,1,1},{1,7,1,1,4},{2,7,1,1,2},{5,7,1,1,3},{6,7,1,1,1},{7,7,1,1,2},{1,8,1,1,1},{2,8,1,1,5},{3,8,1,1,2},{5,8,1,1,2},{6,8,2,1,5},{8,8,1,1,2},{2,9,1,1,1},{3,9,1,1,4},{4,9,2,1,5},{6,9,2,1,4},{8,9,1,1,5},{9,9,1,1,2},{8,10,2,1,1}}},["R"]={["advance"]=9.0,["rects"]={{1,0,5,1,5},{6,0,1,1,4},{7,0,1,1,2},{1,1,1,4,5},{2,1,1,4,1},{6,1,1,1,2},{7,1,1,1,5},{8,1,1,1,1},{7,2,1,1,4},{8,2,1,2,2},{7,3,1,2,5},{6,4,1,1,2},{8,4,1,1,1},{1,5,5,1,5},{6,5,1,1,4},{7,5,1,1,1},{1,6,1,4,5},{2,6,1,4,1},{4,6,1,1,1},{5,6,1,1,4},{6,6,1,1,2},{5,7,1,1,1},{6,7,1,1,5},{7,7,1,1,2},{6,8,1,1,2},{7,8,1,1,5},{8,8,1,1,1},{7,9,1,1,3},{8,9,1,1,4}}},["S"]={["advance"]=9.0,["rects"]={{2,0,1,2,3},{3,0,2,1,5},{5,0,1,1,4},{6,0,1,1,2},{1,1,1,1,4},{3,1,1,1,1},{5,1,1,1,2},{6,1,1,1,5},{7,1,1,1,1},{1,2,1,1,5},{2,2,1,1,1},{6,2,2,1,3},{1,3,1,1,4},{2,3,1,1,3},{3,3,1,1,1},{1,4,1,1,1},{2,4,1,1,4},{3,4,1,1,5},{4,4,1,1,4},{5,4,1,1,3},{6,4,1,1,1},{3,5,1,1,1},{4,5,1,1,3},{5,5,1,1,4},{6,5,1,1,5},{7,5,1,1,2},{6,6,1,1,3},{7,6,1,1,4},{0,7,1,1,2},{1,7,1,1,5},{6,7,1,1,1},{7,7,1,1,5},{1,8,1,1,4},{2,8,1,2,3},{3,8,1,1,1},{5,8,1,1,1},{6,8,1,1,4},{7,8,1,1,3},{1,9,1,1,1},{3,9,2,1,5},{5,9,1,1,4},{6,9,1,1,3}}},["T"]={["advance"]=8.0,["rects"]={{0,0,1,1,3},{1,0,6,1,5},{7,0,1,1,3},{3,1,2,9,3}}},["U"]={["advance"]=9.0,["rects"]={{1,0,1,7,5},{2,0,1,7,1},{7,0,1,6,4},{8,0,1,6,2},{7,6,1,2,5},{8,6,1,2,1},{1,7,1,1,4},{2,7,1,1,2},{1,8,1,1,2},{2,8,1,1,5},{3,8,1,1,1},{5,8,1,1,1},{6,8,1,2,3},{7,8,1,1,4},{2,9,1,1,2},{3,9,1,1,4},{4,9,2,1,5}}},["V"]={["advance"]=9.0,["rects"]={{0,0,1,1,4},{1,0,1,1,3},{7,0,1,1,4},{8,0,1,1,2},{0,1,1,1,2},{1,1,1,2,5},{6,1,1,1,1},{7,1,1,1,5},{2,2,1,1,1},{6,2,2,1,3},{1,3,2,1,3},{6,3,1,2,5},{7,3,1,1,1},{1,4,1,1,2},{2,4,1,2,5},{5,4,1,1,2},{3,5,1,1,2},{5,5,2,1,3},{2,6,2,1,3},{5,6,1,1,5},{6,6,1,1,1},{2,7,1,1,1},{3,7,1,1,5},{4,7,1,1,2},{5,7,1,1,4},{3,8,1,1,4},{4,8,1,2,5},{5,8,1,1,2},{3,9,1,1,3},{5,9,1,1,1}}},["W"]={["advance"]=12.0,["rects"]={{0,0,1,1,4},{1,0,1,1,3},{5,0,1,1,4},{6,0,1,1,5},{10,0,1,1,1},{11,0,1,1,5},{0,1,1,1,2},{1,1,1,1,4},{5,1,2,1,5},{7,1,1,1,1},{10,1,1,1,2},{11,1,1,1,4},{0,2,1,1,1},{1,2,1,2,5},{4,2,1,1,1},{5,2,1,1,5},{6,2,2,1,3},{10,2,1,1,3},{11,2,1,1,2},{2,3,1,1,1},{4,3,1,1,2},{5,3,1,1,3},{6,3,1,1,2},{7,3,1,1,4},{10,3,1,1,4},{11,3,1,1,1},{1,4,1,1,4},{2,4,1,1,2},{4,4,1,1,4},{5,4,1,1,2},{6,4,1,1,1},{7,4,1,1,5},{10,4,1,1,5},{1,5,1,1,2},{2,5,1,1,3},{4,5,1,1,5},{5,5,1,1,1},{7,5,1,1,4},{8,5,1,1,1},{9,5,1,1,2},{10,5,1,1,4},{1,6,1,1,1},{2,6,1,1,4},{3,6,1,1,1},{4,6,1,1,4},{7,6,3,1,3},{10,6,1,1,2},{2,7,1,1,5},{3,7,2,1,3},{7,7,1,1,2},{8,7,2,1,4},{10,7,1,1,1},{2,8,1,1,4},{3,8,1,2,5},{4,8,1,1,2},{8,8,2,1,5},{2,9,1,1,3},{8,9,2,1,4}}},["X"]={["advance"]=9.0,["rects"]={{0,0,1,1,1},{1,0,1,1,5},{2,0,1,1,1},{6,0,1,1,2},{7,0,1,1,5},{1,1,1,1,3},{2,1,1,2,4},{6,1,1,1,4},{7,1,1,1,2},{3,2,1,1,2},{5,2,2,1,3},{2,3,1,1,1},{3,3,1,1,5},{4,3,1,1,2},{5,3,1,1,4},{3,4,1,1,3},{4,4,1,2,5},{5,4,1,1,2},{3,5,1,1,4},{5,5,1,1,3},{2,6,1,1,3},{3,6,1,1,5},{4,6,1,1,2},{5,6,1,1,5},{6,6,1,1,1},{1,7,1,1,1},{2,7,1,1,5},{3,7,1,1,2},{5,7,1,1,3},{6,7,1,1,4},{1,8,1,2,4},{2,8,1,1,3},{6,8,1,1,5},{7,8,1,1,3},{0,9,1,1,3},{6,9,1,1,1},{7,9,1,1,5},{8,9,1,1,1}}},["Y"]={["advance"]=9.0,["rects"]={{0,0,1,1,3},{1,0,1,1,4},{6,0,1,1,1},{7,0,1,1,5},{8,0,1,1,1},{1,1,1,1,5},{2,1,1,1,2},{6,1,2,1,3},{1,2,1,1,2},{2,2,1,2,4},{5,2,1,1,1},{6,2,1,1,4},{3,3,1,1,2},{5,3,1,1,4},{6,3,1,1,2},{2,4,1,1,1},{3,4,1,1,5},{4,4,1,1,4},{5,4,1,1,3},{3,5,1,1,3},{4,5,1,1,5},{3,6,1,4,2},{4,6,1,4,4}}},["Z"]={["advance"]=8.0,["rects"]={{0,0,1,1,1},{1,0,6,1,5},{7,0,1,1,2},{5,1,1,1,1},{6,1,1,1,5},{7,1,1,1,1},{5,2,1,1,4},{6,2,1,1,2},{4,3,2,1,3},{3,4,1,1,2},{4,4,1,1,4},{2,5,1,1,1},{3,5,1,1,5},{4,5,1,1,1},{2,6,1,2,4},{3,6,1,1,2},{1,7,1,1,3},{0,8,1,1,2},{1,8,1,1,5},{2,8,1,1,1},{0,9,1,1,4},{1,9,6,1,5},{7,9,1,1,3}}},["0"]={["advance"]=7.0,["rects"]={{1,0,1,1,1},{2,0,1,1,4},{3,0,1,1,5},{4,0,1,1,4},{5,0,1,1,1},{1,1,1,1,4},{2,1,1,1,3},{4,1,1,1,2},{5,1,1,1,5},{0,2,1,1,1},{1,2,1,1,5},{5,2,1,1,4},{6,2,1,1,2},{0,3,1,4,2},{1,3,1,4,4},{5,3,2,4,3},{0,7,1,1,1},{1,7,1,1,5},{5,7,1,1,4},{6,7,1,1,2},{1,8,1,1,4},{2,8,1,1,3},{4,8,1,1,2},{5,8,1,1,5},{1,9,1,1,1},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,1}}},["1"]={["advance"]=7.0,["rects"]={{3,0,1,1,1},{4,0,1,10,4},{2,1,1,1,1},{3,1,1,1,5},{1,2,1,2,2},{2,2,1,1,5},{3,2,1,1,3},{2,3,2,1,1},{3,4,1,6,1}}},["2"]={["advance"]=7.0,["rects"]={{1,0,1,1,2},{2,0,1,1,4},{3,0,1,1,5},{4,0,1,1,4},{5,0,1,1,2},{0,1,1,1,1},{1,1,1,1,5},{2,1,1,1,1},{4,1,1,1,1},{5,1,1,1,5},{6,1,1,1,1},{5,2,1,2,4},{6,2,1,2,2},{4,4,1,1,1},{5,4,1,1,5},{3,5,1,1,1},{4,5,1,1,5},{5,5,1,1,2},{2,6,1,1,1},{3,6,1,1,4},{4,6,1,1,2},{1,7,1,1,1},{2,7,1,1,4},{3,7,1,1,2},{1,8,1,1,4},{2,8,1,1,2},{0,9,1,1,2},{1,9,5,1,5},{6,9,1,1,3}}},["3"]={["advance"]=7.0,["rects"]={{1,0,1,1,2},{2,0,1,1,4},{3,0,1,1,5},{4,0,1,1,4},{5,0,1,1,1},{0,1,1,1,1},{1,1,1,1,5},{2,1,1,1,1},{4,1,1,1,2},{5,1,1,2,5},{6,2,1,1,1},{4,3,1,1,3},{5,3,1,1,4},{2,4,1,1,1},{3,4,2,1,5},{5,4,1,1,2},{4,5,1,1,1},{5,5,1,1,5},{6,5,1,1,1},{5,6,2,1,3},{5,7,1,1,4},{6,7,1,1,3},{0,8,1,1,1},{1,8,1,1,5},{2,8,1,1,1},{4,8,1,1,2},{5,8,1,1,5},{6,8,1,1,1},{1,9,1,1,2},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,1}}},["4"]={["advance"]=7.0,["rects"]={{4,0,1,1,4},{5,0,1,7,2},{3,1,1,1,3},{4,1,1,1,5},{2,2,1,1,1},{3,2,2,1,4},{2,3,1,2,4},{3,3,1,1,2},{4,3,1,4,4},{1,4,1,1,2},{1,5,1,1,4},{2,5,1,1,1},{0,6,2,1,3},{0,7,1,1,4},{1,7,5,1,5},{6,7,1,1,3},{4,8,1,2,4},{5,8,1,2,2}}},["5"]={["advance"]=7.0,["rects"]={{1,0,1,1,2},{2,0,4,1,5},{6,0,1,1,1},{1,1,1,1,3},{2,1,1,2,2},{1,2,1,2,4},{2,3,1,1,1},{1,4,1,2,5},{2,4,1,1,4},{3,4,1,1,5},{4,4,1,1,4},{5,4,1,1,2},{0,5,1,1,1},{2,5,1,1,2},{4,5,1,1,1},{5,5,1,1,5},{6,5,1,1,2},{5,6,2,2,3},{0,8,1,1,1},{1,8,1,1,5},{2,8,1,1,1},{4,8,1,1,2},{5,8,1,1,5},{6,8,1,1,1},{1,9,1,1,2},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,2}}},["6"]={["advance"]=7.0,["rects"]={{2,0,1,1,3},{3,0,2,1,5},{5,0,1,1,2},{1,1,2,1,4},{4,1,1,1,1},{5,1,1,1,5},{6,1,1,1,1},{0,2,1,1,1},{1,2,1,1,5},{2,2,1,1,1},{0,3,1,2,2},{1,3,1,1,4},{1,4,2,1,3},{3,4,1,1,5},{4,4,1,1,4},{5,4,1,1,2},{0,5,1,1,3},{1,5,1,1,5},{2,5,1,1,2},{4,5,1,1,1},{5,5,1,1,5},{6,5,1,1,1},{0,6,1,1,2},{1,6,1,1,4},{5,6,2,2,3},{0,7,1,1,1},{1,7,1,1,5},{1,8,1,1,4},{2,8,1,1,3},{4,8,1,1,1},{5,8,1,1,5},{6,8,1,1,1},{1,9,1,1,1},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,2}}},["7"]={["advance"]=7.0,["rects"]={{0,0,1,1,2},{1,0,5,1,5},{6,0,1,1,3},{4,1,1,1,1},{5,1,1,1,5},{6,1,1,1,1},{4,2,1,2,4},{5,2,1,1,2},{3,3,1,1,2},{3,4,1,1,4},{4,4,1,1,2},{2,5,1,1,1},{3,5,1,1,5},{2,6,1,1,2},{3,6,1,1,4},{2,7,1,1,4},{3,7,1,2,2},{2,8,1,2,5},{3,9,1,1,1}}},["8"]={["advance"]=7.0,["rects"]={{1,0,1,1,1},{2,0,1,1,4},{3,0,1,1,5},{4,0,1,1,4},{5,0,1,1,1},{1,1,1,1,4},{2,1,1,1,3},{4,1,1,1,2},{5,1,1,3,5},{1,2,1,1,5},{2,2,1,1,1},{6,2,1,1,1},{1,3,1,1,4},{2,3,1,1,3},{4,3,1,1,2},{1,4,1,1,1},{2,4,3,1,5},{5,4,1,1,2},{0,5,1,1,1},{1,5,1,1,5},{2,5,1,1,2},{4,5,1,1,1},{5,5,1,1,5},{6,5,1,1,1},{0,6,1,2,2},{1,6,1,2,4},{5,6,2,2,3},{1,8,1,1,5},{2,8,1,1,2},{4,8,1,1,1},{5,8,1,1,5},{6,8,1,1,1},{1,9,1,1,1},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,2}}},["9"]={["advance"]=7.0,["rects"]={{1,0,1,1,1},{2,0,1,1,4},{3,0,1,1,5},{4,0,1,1,4},{5,0,1,1,1},{1,1,1,1,5},{2,1,1,1,2},{4,1,1,1,2},{5,1,1,1,5},{0,2,1,2,2},{1,2,1,2,4},{5,2,1,1,4},{6,2,1,1,2},{5,3,2,1,3},{0,4,1,1,1},{1,4,1,1,5},{2,4,1,1,2},{4,4,1,1,1},{5,4,1,1,5},{6,4,1,1,3},{1,5,1,1,1},{2,5,1,1,4},{3,5,1,1,5},{4,5,3,1,3},{5,6,2,1,3},{5,7,1,1,5},{6,7,1,1,2},{0,8,1,1,1},{1,8,1,1,5},{2,8,1,1,1},{4,8,1,1,3},{5,8,1,1,4},{1,9,1,1,2},{2,9,1,1,4},{3,9,1,1,5},{4,9,1,1,4},{5,9,1,1,1}}},[" "]={["advance"]=4.0,["rects"]={}},["/"]={["advance"]=4.0,["rects"]={{2,0,2,1,2},{2,1,1,2,4},{3,1,1,1,1},{1,3,1,1,1},{2,3,1,1,3},{1,4,1,1,3},{2,4,1,1,2},{1,5,1,2,4},{2,5,1,1,1},{0,7,1,1,2},{1,7,1,1,3},{0,8,1,1,3},{1,8,1,1,2},{0,9,1,1,4}}},["."]={["advance"]=4.0,["rects"]={{1,9,1,1,4},{2,9,1,1,2}}},["-"]={["advance"]=4.0,["rects"]={{0,6,1,1,3},{1,6,3,1,5}}}}
 local marker_anchors={
  ["content/env_ship/bridge/bridge_galaxy_table_01"]={{0.0,-1.75,0.55},{-1.75,-0.3,0.55},{-1.1,-1.3,0.55},{1.1,-1.3,0.55},{1.75,-0.3,0.55}},
  ["3b9bcf29e38da0a6"]={{0.0,-1.75,0.55},{-1.75,-0.3,0.55},{-1.1,-1.3,0.55},{1.1,-1.3,0.55},{1.75,-0.3,0.55}},
  ["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]={{0.00897,-0.49917,1.28501}},
  ["47de712d8c63c0c5"]={{0.00897,-0.49917,1.28501}},
  ["content/objectives/obj_cyborgs/cyborg_generic_valve/cy_generic_valve"]={{0.0,0.0,0.99438}},
  ["4a4bb603a28f40ef"]={{0.0,0.0,0.99438}},
  ["content/env_super_earth/tutorial/sprint_room_terminal_01/sprint_room_terminal_01"]={{-0.00022,-0.11072,1.23297}},
  ["619fe0bc340913b8"]={{-0.00022,-0.11072,1.23297}},
  ["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]={{0.00897,-0.49917,1.28501}},
  ["7b5d7a0e4d0c368c"]={{0.00897,-0.49917,1.28501}},
  ["content/objectives/obj_common/oil_pump/oil_pump_valve"]={{0.0,-0.00692,0.98167}},
  ["813d73b22b65eb2d"]={{0.0,-0.00692,0.98167}},
  ["content/objectives/obj_cyborgs/cyborg_generic_objective_terminal/cy_objective_terminal"]={{-0.0,-0.07113,1.13776}},
  ["8504aad5d6404d79"]={{-0.0,-0.07113,1.13776}},
  ["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_01"]={{0.84019,0.0,0.86013}},
  ["b18c84d2bbd5e1b5"]={{0.84019,0.0,0.86013}},
  ["content/objectives/obj_common/icbm_silo/icbm_lock"]={{-9.94743,0.0,1.40273}},
  ["b8a49f22d83d52cf"]={{-9.94743,0.0,1.40273}},
  ["content/fac_helldivers/hellpod/hellbomb/hellbomb"]={{0.0,0.54253,1.52021}},
  ["c6a87c428fd3c7a3"]={{0.0,0.54253,1.52021}},
  ["content/objectives/obj_super_earth/se_orbital_cannon/objective_city_cannon_crank_02"]={{0.0,-0.00692,0.98167}},
  ["c6f7a29cc86eeb66"]={{0.0,-0.00692,0.98167}},
  ["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_antenna_crank_01"]={{0.84019,0.0,0.86013}},
  ["ea014a7f47052935"]={{0.84019,0.0,0.86013}},
  ["content/objectives/obj_super_earth/se_orbital_cannon/se_orbital_cannon_lock"]={{-9.94743,0.0,1.40273}},
  ["ec78da1825e15a1d"]={{-9.94743,0.0,1.40273}},
 }
 kinds["content/env_ship/bridge/weapon_wall_01"]="TERMINAL";item_names["content/env_ship/bridge/weapon_wall_01"]="ARMOURY";item_gear["content/env_ship/bridge/weapon_wall_01"]=false;marker_anchors["content/env_ship/bridge/weapon_wall_01"]={{-0.45,-1.45,1.15},{-0.45,1.45,1.15}}
 kinds["be0be6b1875a4a66"]="TERMINAL";item_names["be0be6b1875a4a66"]="ARMOURY";item_gear["be0be6b1875a4a66"]=false;marker_anchors["be0be6b1875a4a66"]={{-0.45,-1.45,1.15},{-0.45,1.45,1.15}}
 kinds["content/env_ship/bridge/bureau_terminals"]="TERMINAL";item_names["content/env_ship/bridge/bureau_terminals"]="HIGH COMMAND";item_gear["content/env_ship/bridge/bureau_terminals"]=false;marker_anchors["content/env_ship/bridge/bureau_terminals"]={{0.35,-1.65,1.15},{0.35,-0.55,1.15},{0.35,0.55,1.15},{0.35,1.65,1.15}}
 kinds["6d8760f25faf666e"]="TERMINAL";item_names["6d8760f25faf666e"]="HIGH COMMAND";item_gear["6d8760f25faf666e"]=false;marker_anchors["6d8760f25faf666e"]={{0.35,-1.65,1.15},{0.35,-0.55,1.15},{0.35,0.55,1.15},{0.35,1.65,1.15}}
 kinds["content/env_ship/hangar/props/store_screen_large"]="TERMINAL";item_names["content/env_ship/hangar/props/store_screen_large"]="SHIP TERMINAL";item_gear["content/env_ship/hangar/props/store_screen_large"]=false;marker_anchors["content/env_ship/hangar/props/store_screen_large"]={{-0.9,0,0}}
 kinds["d2b2cb6aa4043b77"]="TERMINAL";item_names["d2b2cb6aa4043b77"]="SHIP TERMINAL";item_gear["d2b2cb6aa4043b77"]=false;marker_anchors["d2b2cb6aa4043b77"]={{-0.9,0,0}}
 kinds["content/env_ship/hangar/props/store_screen_large"]=nil
 kinds["d2b2cb6aa4043b77"]=nil
 -- Additional objective controls: authored screen/valve pivots, root-relative.
 kinds["content/objectives/obj_common/seismic_probe/seismic_probe"]="TERMINAL";item_names["content/objectives/obj_common/seismic_probe/seismic_probe"]="SEISMIC PROBE";item_gear["content/objectives/obj_common/seismic_probe/seismic_probe"]=false;item_heights["content/objectives/obj_common/seismic_probe/seismic_probe"]=0;marker_anchors["content/objectives/obj_common/seismic_probe/seismic_probe"]={{-0.00127825,0.63491315,1.10505784}}
 kinds["22c5179731f8e503"]="TERMINAL";item_names["22c5179731f8e503"]="SEISMIC PROBE";item_gear["22c5179731f8e503"]=false;item_heights["22c5179731f8e503"]=0;marker_anchors["22c5179731f8e503"]={{-0.00127825,0.63491315,1.10505784}}
 kinds["content/objectives/obj_common/prospecting_drill/prospecting_drill_01"]="TERMINAL";item_names["content/objectives/obj_common/prospecting_drill/prospecting_drill_01"]="PROSPECTING DRILL";item_gear["content/objectives/obj_common/prospecting_drill/prospecting_drill_01"]=false;item_heights["content/objectives/obj_common/prospecting_drill/prospecting_drill_01"]=0;marker_anchors["content/objectives/obj_common/prospecting_drill/prospecting_drill_01"]={{0.00027148,0.66523701,1.11169887}}
 kinds["7d8498cc8b90135b"]="TERMINAL";item_names["7d8498cc8b90135b"]="PROSPECTING DRILL";item_gear["7d8498cc8b90135b"]=false;item_heights["7d8498cc8b90135b"]=0;marker_anchors["7d8498cc8b90135b"]={{0.00027148,0.66523701,1.11169887}}
 kinds["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve_horizontal"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve_horizontal"]="COOLING VALVE";item_gear["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve_horizontal"]=false;item_heights["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve_horizontal"]=0;marker_anchors["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve_horizontal"]={{0.84018749,0.00000015,0.86012733}}
 kinds["af1bbff0be7d35de"]="TERMINAL";item_names["af1bbff0be7d35de"]="COOLING VALVE";item_gear["af1bbff0be7d35de"]=false;item_heights["af1bbff0be7d35de"]=0;marker_anchors["af1bbff0be7d35de"]={{0.84018749,0.00000015,0.86012733}}
 kinds["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve"]="COOLING VALVE";item_gear["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve"]=false;item_heights["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve"]=0;marker_anchors["content/objectives/obj_cyborgs/cyborg_cooling_structure/cyborg_cooling_pipe_valve"]={{0.00000000,0.00000000,0.99438184}}
 kinds["fe8b306de9948f67"]="TERMINAL";item_names["fe8b306de9948f67"]="COOLING VALVE";item_gear["fe8b306de9948f67"]=false;item_heights["fe8b306de9948f67"]=0;marker_anchors["fe8b306de9948f67"]={{0.00000000,0.00000000,0.99438184}}
 -- Verified faction samples and high-value head; internal super_sample is not Super Uranium.
 kinds["content/env_illuminate/samples/illuminate_enemy_sample_01"]="COMMON";item_names["content/env_illuminate/samples/illuminate_enemy_sample_01"]="COMMON SAMPLE"
 kinds["a2414ed6e129c19f"]="COMMON";item_names["a2414ed6e129c19f"]="COMMON SAMPLE"
 kinds["content/env_bugs/assets/samples/bug_enemy_sample_01"]="COMMON";item_names["content/env_bugs/assets/samples/bug_enemy_sample_01"]="COMMON SAMPLE"
 kinds["d463836441cd0ba7"]="COMMON";item_names["d463836441cd0ba7"]="COMMON SAMPLE"
 kinds["content/env_cyborg/samples/automaton_super_sample_01"]="OTHER";item_names["content/env_cyborg/samples/automaton_super_sample_01"]="CONFIDENTIAL DATA"
 kinds["c71c0c7b2e688b9b"]="OTHER";item_names["c71c0c7b2e688b9b"]="CONFIDENTIAL DATA"
 kinds["content/env_cyborg/samples/automaton_enemy_sample_01"]="COMMON";item_names["content/env_cyborg/samples/automaton_enemy_sample_01"]="COMMON SAMPLE"
 kinds["e4eeb96023df6a99"]="COMMON";item_names["e4eeb96023df6a99"]="COMMON SAMPLE"
 named_icons["CONFIDENTIAL DATA"]=50
 -- Immediate primitives live for the render pass, not across HUD changes.
 -- Keep one GUI in the current world; never touch an old-world GUI during
 -- teardown. The engine owns its world lifetime (as in the loader GUI path).
 function M.release()
  if M.gui_world~=S.Application.main_world()then M.gui=nil;M.gui_world=nil end
  M.ids={};M.rect_cache={};M.used=0
 end
 function M.clear()
  M.release();M.records={};M.seen={};M.cursor=0;M.owner=nil;M.npcs={};M.npc_seen={};M.npc_cursor=0;M.discovery_list=nil;M.discovery_index=0;M.discovery_names=nil;M.world=world;M.bodies={};M.body_cursor=0;M.current_bodies=nil;M.bodies_ready=false
 end
 -- Authored screen pivots from offline models; aliases verified by entity model component.
 -- Only existing terminal classifications receive anchors. No extra runtime discovery.
 if kinds["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["01a88312c8889d5f"]=="TERMINAL" and not marker_anchors["01a88312c8889d5f"]then marker_anchors["01a88312c8889d5f"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_filling_station/objective_filling_station_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["162256bd224f6265"]=="TERMINAL" and not marker_anchors["162256bd224f6265"]then marker_anchors["162256bd224f6265"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]then marker_anchors["content/objectives/obj_common/refueling_station/objective_evacuate_civilians_main_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["d86b3f92dd4aaedc"]=="TERMINAL" and not marker_anchors["d86b3f92dd4aaedc"]then marker_anchors["d86b3f92dd4aaedc"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]then marker_anchors["content/objectives/obj_common/horde_mode_defend/defend_horde_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["9a6a60cf4bad9fa5"]=="TERMINAL" and not marker_anchors["9a6a60cf4bad9fa5"]then marker_anchors["9a6a60cf4bad9fa5"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_orbital_cannon/objective_orbital_cannon_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["346c42fd9c915904"]=="TERMINAL" and not marker_anchors["346c42fd9c915904"]then marker_anchors["346c42fd9c915904"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_destroy_communication/objective_destroy_communication_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["973a2984f0ca6a30"]=="TERMINAL" and not marker_anchors["973a2984f0ca6a30"]then marker_anchors["973a2984f0ca6a30"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]then marker_anchors["content/objectives/obj_common/military_uplink/objective_military_uplink_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["6845b56d77e61b9f"]=="TERMINAL" and not marker_anchors["6845b56d77e61b9f"]then marker_anchors["6845b56d77e61b9f"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]then marker_anchors["content/objectives/obj_common/oil_pickup/objective_oil_pickup_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["2b581bbb45da1225"]=="TERMINAL" and not marker_anchors["2b581bbb45da1225"]then marker_anchors["2b581bbb45da1225"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]then marker_anchors["content/objectives/obj_bugs/entities/bug_tcs_01/bug_tcs_01_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["319388d1d8acb8f3"]=="TERMINAL" and not marker_anchors["319388d1d8acb8f3"]then marker_anchors["319388d1d8acb8f3"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_shutdown_grinder/objective_grinder_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["913b7d337e61ee4c"]=="TERMINAL" and not marker_anchors["913b7d337e61ee4c"]then marker_anchors["913b7d337e61ee4c"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]then marker_anchors["content/objectives/obj_common/truth_transmitter/truth_transmitter_tower_terminal"]={{0.00000000,0.08500000,1.10000002}}end
 if kinds["12447e81db664a05"]=="TERMINAL" and not marker_anchors["12447e81db664a05"]then marker_anchors["12447e81db664a05"]={{0.00000000,0.08500000,1.10000002}}end
 if kinds["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]then marker_anchors["content/objectives/obj_common/colony_relay/colony_relay_01/objective_colony_relay_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["7e4876d0dbf9c981"]=="TERMINAL" and not marker_anchors["7e4876d0dbf9c981"]then marker_anchors["7e4876d0dbf9c981"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/gen_radar_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/gen_radar_terminal"]then marker_anchors["content/objectives/obj_common/gen_radar_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["e41334adbeaf0d12"]=="TERMINAL" and not marker_anchors["e41334adbeaf0d12"]then marker_anchors["e41334adbeaf0d12"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_strategem_blocker/objective_stratagem_blocker_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["68bfac3c8a03bb83"]=="TERMINAL" and not marker_anchors["68bfac3c8a03bb83"]then marker_anchors["68bfac3c8a03bb83"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/objective_control_tower_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["16d7ba33ed511664"]=="TERMINAL" and not marker_anchors["16d7ba33ed511664"]then marker_anchors["16d7ba33ed511664"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]then marker_anchors["content/objectives/obj_common/sam_site/sam_site_launcher_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["f1c4856cc0eaf603"]=="TERMINAL" and not marker_anchors["f1c4856cc0eaf603"]then marker_anchors["f1c4856cc0eaf603"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]then marker_anchors["content/objectives/obj_illuminate/il_mothership/il_city_cannon_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["1a3b52a4d3f166f7"]=="TERMINAL" and not marker_anchors["1a3b52a4d3f166f7"]then marker_anchors["1a3b52a4d3f166f7"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]then marker_anchors["content/objectives/obj_common/entities/il_collect_black_box/il_collect_black_box_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["b7c9c0d0c39aa349"]=="TERMINAL" and not marker_anchors["b7c9c0d0c39aa349"]then marker_anchors["b7c9c0d0c39aa349"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]then marker_anchors["content/objectives/obj_common/ship_hub/ship_hub_arcade_terminal"]={{0.00000000,0.08500000,1.10000002}}end
 if kinds["927f0eb8d641607d"]=="TERMINAL" and not marker_anchors["927f0eb8d641607d"]then marker_anchors["927f0eb8d641607d"]={{0.00000000,0.08500000,1.10000002}}end
 if kinds["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]then marker_anchors["content/objectives/obj_common/oil_pickup/objective_extract_oil_hive_world_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["def983c174b8e083"]=="TERMINAL" and not marker_anchors["def983c174b8e083"]then marker_anchors["def983c174b8e083"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]then marker_anchors["content/objectives/obj_common/oil_pickup/cy_extract_organic_soup_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["54b66a0d35fdf785"]=="TERMINAL" and not marker_anchors["54b66a0d35fdf785"]then marker_anchors["54b66a0d35fdf785"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/icbm_silo/icbm_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/icbm_silo/icbm_terminal"]then marker_anchors["content/objectives/obj_common/icbm_silo/icbm_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["badba9174caee9ff"]=="TERMINAL" and not marker_anchors["badba9174caee9ff"]then marker_anchors["badba9174caee9ff"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]then marker_anchors["content/objectives/obj_common/refueling_station/objective_refueling_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["d564f4e9e3a98599"]=="TERMINAL" and not marker_anchors["d564f4e9e3a98599"]then marker_anchors["d564f4e9e3a98599"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]then marker_anchors["content/objectives/obj_common/entities/tut_intro_mission/tut_intro_mission_terminal/objective_tut_intro_mission_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["f8742abe9061fb16"]=="TERMINAL" and not marker_anchors["f8742abe9061fb16"]then marker_anchors["f8742abe9061fb16"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_refinery/refinery_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["b44f8d33e16202fb"]=="TERMINAL" and not marker_anchors["b44f8d33e16202fb"]then marker_anchors["b44f8d33e16202fb"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]then marker_anchors["content/objectives/obj_common/oil_pump/objective_oil_pump_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["9b75a86003c2a1f4"]=="TERMINAL" and not marker_anchors["9b75a86003c2a1f4"]then marker_anchors["9b75a86003c2a1f4"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborgs_destroy_factories/cy_objective_destroy_factory_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["d3ceb59066593fbd"]=="TERMINAL" and not marker_anchors["d3ceb59066593fbd"]then marker_anchors["d3ceb59066593fbd"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]then marker_anchors["content/objectives/obj_common/seaf_gun/seaf_gun_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["c2f0cc038e724374"]=="TERMINAL" and not marker_anchors["c2f0cc038e724374"]then marker_anchors["c2f0cc038e724374"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/restore_power/restore_power_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/restore_power/restore_power_terminal"]then marker_anchors["content/objectives/obj_common/restore_power/restore_power_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["ba80e8d1331d8489"]=="TERMINAL" and not marker_anchors["ba80e8d1331d8489"]then marker_anchors["ba80e8d1331d8489"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]then marker_anchors["content/objectives/obj_bugs/entities/bug_tcs_02/bug_tcs_02_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["a09a19371fecd6a3"]=="TERMINAL" and not marker_anchors["a09a19371fecd6a3"]then marker_anchors["a09a19371fecd6a3"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]then marker_anchors["content/objectives/obj_common/radar_station/objective_radar_station_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["542a14ba4d755f4e"]=="TERMINAL" and not marker_anchors["542a14ba4d755f4e"]then marker_anchors["542a14ba4d755f4e"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]then marker_anchors["content/objectives/obj_common/collect_data/objective_collect_data_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["c066dcfaa61e740c"]=="TERMINAL" and not marker_anchors["c066dcfaa61e740c"]then marker_anchors["c066dcfaa61e740c"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]then marker_anchors["content/objectives/obj_common/upload_data/objective_upload_data_main_terminal"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["eecb5c13ae48637b"]=="TERMINAL" and not marker_anchors["eecb5c13ae48637b"]then marker_anchors["eecb5c13ae48637b"]={{-0.00000061,-0.07113279,1.13776374}}end
 if kinds["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]=="TERMINAL" and not marker_anchors["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]then marker_anchors["content/objectives/obj_cyborgs/cyborg_organic_assembly_site/cy_assembly_site_terminal"]={{0.00000000,-0.07113000,1.13776000}}end
 if kinds["bd20741e0225bd33"]=="TERMINAL" and not marker_anchors["bd20741e0225bd33"]then marker_anchors["bd20741e0225bd33"]={{0.00000000,-0.07113000,1.13776000}}end
 -- Ship interaction aliases. Launcher point follows authored hellpod_pad.
 kinds["content/env_ship/bridge/hellpod_launcher"]="TERMINAL";item_names["content/env_ship/bridge/hellpod_launcher"]="HELLPOD";item_gear["content/env_ship/bridge/hellpod_launcher"]=false;marker_anchors["content/env_ship/bridge/hellpod_launcher"]={{0,0.009,0.599}}
 kinds["685337c9ccf0e45c"]="TERMINAL";item_names["685337c9ccf0e45c"]="HELLPOD";item_gear["685337c9ccf0e45c"]=false;marker_anchors["685337c9ccf0e45c"]={{0,0.009,0.599}}
 -- Decorative engineering monitor: deliberately has no interaction mapping.
 -- Wide Ship Management: lower panel centers from computer_hub_01 mesh and authored transform.
 kinds["content/env_ship/upgrade_modules/computer_hub_01"]="TERMINAL";item_names["content/env_ship/upgrade_modules/computer_hub_01"]="SHIP MANAGEMENT";item_gear["content/env_ship/upgrade_modules/computer_hub_01"]=false;marker_anchors["content/env_ship/upgrade_modules/computer_hub_01"]={{0.417117,-1.657937,1.044813},{0.417116,1.80731,1.044813},{0.417246,0.075855,1.044772}}
 kinds["5c520ffe0e6567ef"]="TERMINAL";item_names["5c520ffe0e6567ef"]="SHIP MANAGEMENT";item_gear["5c520ffe0e6567ef"]=false;marker_anchors["5c520ffe0e6567ef"]={{0.417117,-1.657937,1.044813},{0.417116,1.80731,1.044813},{0.417246,0.075855,1.044772}}
 -- Verified receiver/control model mappings. Proximity hints do not infer mission eligibility.
 kinds["9a61cd939a7e0256"]="TERMINAL";item_names["9a61cd939a7e0256"]="ARTILLERY LOADER";item_gear["9a61cd939a7e0256"]=false;marker_anchors["9a61cd939a7e0256"]={{1.7023188,2.6137135,1.2486984},{2.0068669,2.3805032,1.2486986},{2.256686,2.1446803,1.2486984},{2.4788442,1.8712165,1.2486985},{2.6710052,1.6087331,1.2486984}}
 kinds["a3d5f183f8a2b768"]="TERMINAL";item_names["a3d5f183f8a2b768"]="ARTILLERY LOADER";item_gear["a3d5f183f8a2b768"]=false;marker_anchors["a3d5f183f8a2b768"]={{1.7023188,2.6137135,1.2486984},{2.0068669,2.3805032,1.2486986},{2.256686,2.1446803,1.2486984},{2.4788442,1.8712165,1.2486985},{2.6710052,1.6087331,1.2486984}}
 kinds["content/objectives/obj_common/fire_artillery/ready_rack"]="TERMINAL";item_names["content/objectives/obj_common/fire_artillery/ready_rack"]="ARTILLERY LOADER";item_gear["content/objectives/obj_common/fire_artillery/ready_rack"]=false;marker_anchors["content/objectives/obj_common/fire_artillery/ready_rack"]={{1.7023188,2.6137135,1.2486984},{2.0068669,2.3805032,1.2486986},{2.256686,2.1446803,1.2486984},{2.4788442,1.8712165,1.2486985},{2.6710052,1.6087331,1.2486984}}
 kinds["content/objectives/obj_common/seaf_artillery/seaf_drop_off"]="TERMINAL";item_names["content/objectives/obj_common/seaf_artillery/seaf_drop_off"]="ARTILLERY LOADER";item_gear["content/objectives/obj_common/seaf_artillery/seaf_drop_off"]=false;marker_anchors["content/objectives/obj_common/seaf_artillery/seaf_drop_off"]={{1.7023188,2.6137135,1.2486984},{2.0068669,2.3805032,1.2486986},{2.256686,2.1446803,1.2486984},{2.4788442,1.8712165,1.2486985},{2.6710052,1.6087331,1.2486984}}
 kinds["245f7d8792cd23e5"]="TERMINAL";item_names["245f7d8792cd23e5"]="DATA RECEIVER";item_gear["245f7d8792cd23e5"]=false;marker_anchors["245f7d8792cd23e5"]={{0.0,0.0,1.2}}
 kinds["content/objectives/obj_common/dropoff/dropoff_01"]="TERMINAL";item_names["content/objectives/obj_common/dropoff/dropoff_01"]="DATA RECEIVER";item_gear["content/objectives/obj_common/dropoff/dropoff_01"]=false;marker_anchors["content/objectives/obj_common/dropoff/dropoff_01"]={{0.0,0.0,1.2}}
 kinds["content/objectives/obj_common/military_uplink/military_uplink_drop_off"]="TERMINAL";item_names["content/objectives/obj_common/military_uplink/military_uplink_drop_off"]="DATA RECEIVER";item_gear["content/objectives/obj_common/military_uplink/military_uplink_drop_off"]=false;marker_anchors["content/objectives/obj_common/military_uplink/military_uplink_drop_off"]={{0.0,0.0,1.2}}
 kinds["e6d3a961347be4e3"]="TERMINAL";item_names["e6d3a961347be4e3"]="DATA RECEIVER";item_gear["e6d3a961347be4e3"]=false;marker_anchors["e6d3a961347be4e3"]={{0.0,0.0,1.2}}
 kinds["317b2c0e4d10e293"]="TERMINAL";item_names["317b2c0e4d10e293"]="DATA RECEIVER";item_gear["317b2c0e4d10e293"]=false;marker_anchors["317b2c0e4d10e293"]={{0.0,0.0,1.2}}
 kinds["4c182656063f121a"]="TERMINAL";item_names["4c182656063f121a"]="DATA RECEIVER";item_gear["4c182656063f121a"]=false;marker_anchors["4c182656063f121a"]={{0.0,0.0,1.2}}
 kinds["6ef13a2eaca2f67a"]="TERMINAL";item_names["6ef13a2eaca2f67a"]="DATA RECEIVER";item_gear["6ef13a2eaca2f67a"]=false;marker_anchors["6ef13a2eaca2f67a"]={{0.0,0.0,1.2}}
 kinds["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/control_tower_delivery_drop_off"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/control_tower_delivery_drop_off"]="DATA RECEIVER";item_gear["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/control_tower_delivery_drop_off"]=false;marker_anchors["content/objectives/obj_cyborgs/cyborg_airbase_control_tower/control_tower_delivery_drop_off"]={{0.0,0.0,1.2}}
 kinds["content/objectives/obj_cyborgs/cyborg_dropoff/cyborg_dropoff_01"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_dropoff/cyborg_dropoff_01"]="DATA RECEIVER";item_gear["content/objectives/obj_cyborgs/cyborg_dropoff/cyborg_dropoff_01"]=false;marker_anchors["content/objectives/obj_cyborgs/cyborg_dropoff/cyborg_dropoff_01"]={{0.0,0.0,1.2}}
 kinds["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_dropoff"]="TERMINAL";item_names["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_dropoff"]="DATA RECEIVER";item_gear["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_dropoff"]=false;marker_anchors["content/objectives/obj_cyborgs/cyborg_hack_turrets/cy_obj_asset_hack_turrets_dropoff"]={{0.0,0.0,1.2}}
 kinds["a21f08920052c27e"]="TERMINAL";item_names["a21f08920052c27e"]="POWER LEVER";item_gear["a21f08920052c27e"]=false;marker_anchors["a21f08920052c27e"]={{-1.0266285,-3.4081864,1.823813}}
 kinds["content/objectives/obj_common/power_station/power_station"]="TERMINAL";item_names["content/objectives/obj_common/power_station/power_station"]="POWER LEVER";item_gear["content/objectives/obj_common/power_station/power_station"]=false;marker_anchors["content/objectives/obj_common/power_station/power_station"]={{-1.0266285,-3.4081864,1.823813}}
 kinds["206ac4aff536b8ff"]="TERMINAL";item_names["206ac4aff536b8ff"]="RELAY CONTROL";item_gear["206ac4aff536b8ff"]=false;marker_anchors["206ac4aff536b8ff"]={{-2.7391124,-0.0,1.1865618}}
 kinds["content/objectives/obj_common/communications_relay/communications_relay"]="TERMINAL";item_names["content/objectives/obj_common/communications_relay/communications_relay"]="RELAY CONTROL";item_gear["content/objectives/obj_common/communications_relay/communications_relay"]=false;marker_anchors["content/objectives/obj_common/communications_relay/communications_relay"]={{-2.7391124,-0.0,1.1865618}}
 kinds["b31073e494a0643a"]="TERMINAL";item_names["b31073e494a0643a"]="DRILL TERMINAL";item_gear["b31073e494a0643a"]=false;marker_anchors["b31073e494a0643a"]={{0.3530125,-1.1111436,1.0583428}}
 kinds["content/objectives/obj_bugs/central_core/central_core_drill_01"]="TERMINAL";item_names["content/objectives/obj_bugs/central_core/central_core_drill_01"]="DRILL TERMINAL";item_gear["content/objectives/obj_bugs/central_core/central_core_drill_01"]=false;marker_anchors["content/objectives/obj_bugs/central_core/central_core_drill_01"]={{0.3530125,-1.1111436,1.0583428}}
 kinds["content/objectives/obj_illuminate/il_poison_water_temple/poison_drill_01"]="TERMINAL";item_names["content/objectives/obj_illuminate/il_poison_water_temple/poison_drill_01"]="DRILL TERMINAL";item_gear["content/objectives/obj_illuminate/il_poison_water_temple/poison_drill_01"]=false;marker_anchors["content/objectives/obj_illuminate/il_poison_water_temple/poison_drill_01"]={{0.3530125,-1.1111436,1.0583428}}
 kinds["df3c4f91e298bfa4"]="TERMINAL";item_names["df3c4f91e298bfa4"]="DRILL TERMINAL";item_gear["df3c4f91e298bfa4"]=false;marker_anchors["df3c4f91e298bfa4"]={{0.3530125,-1.1111436,1.0583428}}
 kinds["content/objectives/obj_common/armory_generator"]=kinds["content/objectives/obj_common/restore_power/restore_power_terminal"];item_names["content/objectives/obj_common/armory_generator"]=item_names["content/objectives/obj_common/restore_power/restore_power_terminal"];item_gear["content/objectives/obj_common/armory_generator"]=false;marker_anchors["content/objectives/obj_common/armory_generator"]=marker_anchors["content/objectives/obj_common/restore_power/restore_power_terminal"]
 kinds["460576bbdcf770d0"]=kinds["content/objectives/obj_common/restore_power/restore_power_terminal"];item_names["460576bbdcf770d0"]=item_names["content/objectives/obj_common/restore_power/restore_power_terminal"];item_gear["460576bbdcf770d0"]=false;marker_anchors["460576bbdcf770d0"]=marker_anchors["content/objectives/obj_common/restore_power/restore_power_terminal"]
 -- Actual terminal model identifiers, verified in installed HellForge assets.
 kinds["3468f975cf61a436"]="TERMINAL";item_names["3468f975cf61a436"]="TERMINAL";item_gear["3468f975cf61a436"]=false;marker_anchors["3468f975cf61a436"]={{-6.103515488575795e-07,-0.07113278657197952,1.1377637386322021}}
 kinds["de9cc6b15b5544c5"]="TERMINAL";item_names["de9cc6b15b5544c5"]="TERMINAL";item_gear["de9cc6b15b5544c5"]=false;marker_anchors["de9cc6b15b5544c5"]={{0.0,0.08500000089406967,1.100000023841858}}
 local npc_kinds={["content/fac_super_earth/cha_seaf/cha_battlefront_seaf"]=true,["75f7e96af7dcd303"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_2"]=true,["6b22ae8e5f669d4f"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_3"]=true,["a00331f24deef2ee"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_4"]=true,["548136f66f5c9b5c"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_leader"]=true,["bcfc57848f206106"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_leader_2"]=true,["78dabc7344e50234"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_medic"]=true,["14453b8fcb040099"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_medic_2"]=true,["6fb1e73e00a84329"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_medic_3"]=true,["c47287d738be91c3"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_specialist"]=true,["bfb5c88d557595d8"]=true,["content/fac_super_earth/cha_seaf/cha_battlefront_seaf_specialist_2"]=true,["a6dcc225e1263606"]=true,["content/fac_super_earth/cha_seaf/cha_seaf"]=true,["7a3637cd33a54e4c"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_2"]=true,["7bb964a9db5ee774"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_3"]=true,["76ac2c791ce6eb5b"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_4"]=true,["9ecfea53bcb158bf"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_5"]=true,["76070813b0d1c473"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_6"]=true,["ea6959232bb47d4b"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_7"]=true,["4ea134679a235be0"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_8"]=true,["975927d040d1543d"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_city_civ"]=true,["4abcf54464695efa"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_civ"]=true,["021eaecf4ca267dc"]=true,["content/fac_super_earth/cha_seaf/cha_seaf_soldier_male"]=true,["0ce1dbf2b2191d63"]=true}
 item_gear["a9936cbe561e8180"]=true
 -- Oil connection uses interaction nodes, not clamp hinges.
 kinds["64b49b9d8a445266"]="COMMON";item_names["64b49b9d8a445266"]="COMMON SAMPLE"
 kinds["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="COMMON";item_names["content/env_shared/assets/samples/bio_sample_01/bio_sample_01"]="COMMON SAMPLE"
 kinds["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]="TERMINAL";item_gear["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]=false;marker_anchors["content/objectives/obj_common/oil_hose_connection/oil_hose_connection"]={{6.458953124592121e-17,0.6000000238418579,1.2000000476837158}}
 kinds["47de712d8c63c0c5"]="TERMINAL";item_gear["47de712d8c63c0c5"]=false;marker_anchors["47de712d8c63c0c5"]={{6.458953124592121e-17,0.6000000238418579,1.2000000476837158}}
 kinds["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]="TERMINAL";item_gear["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]=false;marker_anchors["content/objectives/obj_cyborgs/cyborg_oil_hose_connection/cy_oil_hose_connection"]={{6.458953124592121e-17,0.6000000238418579,1.2000000476837158}}
 kinds["7b5d7a0e4d0c368c"]="TERMINAL";item_gear["7b5d7a0e4d0c368c"]=false;marker_anchors["7b5d7a0e4d0c368c"]={{6.458953124592121e-17,0.6000000238418579,1.2000000476837158}}
 -- Tech sample model and pickup use common-sample presentation.
 kinds["700e9500e95541bf"]="COMMON";item_names["700e9500e95541bf"]="COMMON SAMPLE"
 kinds["9e7543664e9d07c4"]="COMMON";item_names["9e7543664e9d07c4"]="COMMON SAMPLE"
 kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="COMMON";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_01"]="COMMON SAMPLE"
 kinds["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="COMMON";item_names["content/env_shared/assets/samples/tech_sample_01/tech_sample_pickup_01"]="COMMON SAMPLE"
 -- Display names cross-checked against installed HellForge weapon catalogue.
 item_names["84354339522c932d"]="AR-2 COYOTE"
 item_names["content/fac_helldivers/equipment/primary_weapons/assault_rifle_large_calibre_01/assault_rifle_large_calibre_01"]="AR-2 COYOTE"
 named_icons["AR-2 COYOTE"]=named_icons["ASSAULT RIFLE LARGE CALIBRE 01"]
 item_names["7617642765ac38c7"]="EAT-411 LEVELLER"
 item_names["content/fac_helldivers/equipment/support_weapons/expendable_massive_rocket_launcher/expendable_massive_rocket_launcher"]="EAT-411 LEVELLER"
 named_icons["EAT-411 LEVELLER"]=named_icons["EXPENDABLE MASSIVE ROCKET LAUNCHER"]
 item_names["b2b5e0d185605f9e"]="EAT-700 EXPENDABLE NAPALM"
 item_names["content/fac_helldivers/equipment/support_weapons/expendable_napalm_launcher/expendable_napalm_launcher"]="EAT-700 EXPENDABLE NAPALM"
 named_icons["EAT-700 EXPENDABLE NAPALM"]=named_icons["EXPENDABLE NAPALM LAUNCHER"]
 item_names["88c2d09ad85a7c9f"]="GL-28 BELT-FED GRENADE LAUNCHER"
 item_names["content/fac_helldivers/equipment/support_weapons/belt_fed_grenade_launcher/belt_fed_grenade_launcher"]="GL-28 BELT-FED GRENADE LAUNCHER"
 named_icons["GL-28 BELT-FED GRENADE LAUNCHER"]=named_icons["BELT FED GRENADE LAUNCHER"]
 item_names["3828e2051aa9e897"]="S-11 SPEARGUN"
 item_names["content/fac_helldivers/equipment/support_weapons/harpoon_gun/harpoon_gun"]="S-11 SPEARGUN"
 named_icons["S-11 SPEARGUN"]=named_icons["HARPOON GUN"]
 item_names["cc786f6491fe7e65"]="STA-X3 W.A.S.P. LAUNCHER"
 item_names["content/fac_helldivers/equipment/support_weapons/faf_missile_launcher_helghast/faf_missile_launcher_helghast"]="STA-X3 W.A.S.P. LAUNCHER"
 named_icons["STA-X3 W.A.S.P. LAUNCHER"]=named_icons["FAF MISSILE LAUNCHER HELGHAST"]
 -- Super Earth ground-pickup weapon; distinct from DBS-2 Double Freedom.
 kinds["52071f49263415e4"]="WEAPON";item_names["52071f49263415e4"]="BREAK-ACTION SHOTGUN";item_gear["52071f49263415e4"]=true
 kinds["content/fac_super_earth/equipment/support_weapons/shotgun_doublebarrel/shotgun_doublebarrel"]="WEAPON";item_names["content/fac_super_earth/equipment/support_weapons/shotgun_doublebarrel/shotgun_doublebarrel"]="BREAK-ACTION SHOTGUN";item_gear["content/fac_super_earth/equipment/support_weapons/shotgun_doublebarrel/shotgun_doublebarrel"]=true
 -- Player vehicle roots only: no mounted guns, NPC vehicles or decorative wreck paths.
 kinds["cc21c7ffd3ebefb9"]="VEHICLE";item_names["cc21c7ffd3ebefb9"]="FAST RECON VEHICLE";item_heights["cc21c7ffd3ebefb9"]=1.1
 kinds["content/fac_helldivers/vehicles/frv/frv"]="VEHICLE";item_names["content/fac_helldivers/vehicles/frv/frv"]="FAST RECON VEHICLE";item_heights["content/fac_helldivers/vehicles/frv/frv"]=1.1
 kinds["2d85bfe3d8717fe5"]="VEHICLE";item_names["2d85bfe3d8717fe5"]="M-104 INCINERATOR FRV";item_heights["2d85bfe3d8717fe5"]=1.1
 kinds["content/fac_helldivers/vehicles/frv_heavy/frv_flamer"]="VEHICLE";item_names["content/fac_helldivers/vehicles/frv_heavy/frv_flamer"]="M-104 INCINERATOR FRV";item_heights["content/fac_helldivers/vehicles/frv_heavy/frv_flamer"]=1.1
 kinds["9b2140378640432e"]="VEHICLE";item_names["9b2140378640432e"]="M-103 SUPPLY FRV";item_heights["9b2140378640432e"]=1.1
 kinds["79e4b3d2da5e45e3"]="VEHICLE";item_names["79e4b3d2da5e45e3"]="EXO-45 PATRIOT EXOSUIT";item_heights["79e4b3d2da5e45e3"]=1.1
 kinds["content/fac_helldivers/vehicles/combat_walker/combat_walker"]="VEHICLE";item_names["content/fac_helldivers/vehicles/combat_walker/combat_walker"]="EXO-45 PATRIOT EXOSUIT";item_heights["content/fac_helldivers/vehicles/combat_walker/combat_walker"]=1.1
 kinds["c2d449ecf7facab1"]="VEHICLE";item_names["c2d449ecf7facab1"]="EXO-49 EMANCIPATOR EXOSUIT";item_heights["c2d449ecf7facab1"]=1.1
 kinds["content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian"]="VEHICLE";item_names["content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian"]="EXO-49 EMANCIPATOR EXOSUIT";item_heights["content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian"]=1.1
 kinds["7b2326f6fd9c8069"]="VEHICLE";item_names["7b2326f6fd9c8069"]="EXO-51 LUMBERER EXOSUIT";item_heights["7b2326f6fd9c8069"]=1.1
 kinds["35dbf54f016f3624"]="VEHICLE";item_names["35dbf54f016f3624"]="EXO-55 BREAKTHROUGH EXOSUIT";item_heights["35dbf54f016f3624"]=1.1
 kinds["content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher"]="VEHICLE";item_names["content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher"]="EXO-55 BREAKTHROUGH EXOSUIT";item_heights["content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher"]=1.1
 kinds["a526dc7d89ff696d"]="VEHICLE";item_names["a526dc7d89ff696d"]="MISSILE EXOSUIT";item_heights["a526dc7d89ff696d"]=1.1
 kinds["content/fac_helldivers/vehicles/combat_walker_missile/combat_walker_missile"]="VEHICLE";item_names["content/fac_helldivers/vehicles/combat_walker_missile/combat_walker_missile"]="MISSILE EXOSUIT";item_heights["content/fac_helldivers/vehicles/combat_walker_missile/combat_walker_missile"]=1.1
 category_icons.VEHICLE=67
 icon_palette[569]={245,245,245,255}
 icon_sprites[67]={{9,5,14,3,569},{6,8,3,7,569},{23,8,3,7,569},{7,14,18,3,569},{4,17,24,6,569},{5,23,5,5,569},{22,23,5,5,569},{3,13,4,3,569},{25,13,4,3,569}}
 local vehicle_zones={}
 vehicle_zones["cc21c7ffd3ebefb9"]={{"b10b8ce4",-0.1,-0.75,0.8,0.6000000238418579,5.0},{"02e8c349",0.1,-0.75,0.8,0.6000000238418579,5.0},{"1bec92c7",0.0,0.3,0.7,0.6000000238418579,5.0},{"9c11bc59",0.1,-0.75,0.8,0.800000011920929,5.0},{"2b131d4f",-0.1,-0.75,0.8,0.6000000238418579,5.0}}
 vehicle_zones["content/fac_helldivers/vehicles/frv/frv"]=vehicle_zones["cc21c7ffd3ebefb9"]
 kinds["content/fac_helldivers/vehicles/frv/frv"]="VEHICLE"
 vehicle_zones["16474112801385b6"]={{"ce9f2db6",0.0,0.0,0.0,1.600000023841858,4.0},{"95c8f8ec",0.0,0.0,0.0,1.600000023841858,4.0},{"a5ee3aef",0.0,0.0,0.0,1.600000023841858,4.0},{"a9a2c71f",0.0,0.0,0.0,1.600000023841858,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/tank/tank"]=vehicle_zones["16474112801385b6"]
 kinds["content/fac_helldivers/vehicles/tank/tank"]="VEHICLE"
 kinds["16474112801385b6"]="VEHICLE";item_names["16474112801385b6"]="TD-220 BASTION MK XVI"
 kinds["content/fac_helldivers/vehicles/tank/tank"]="VEHICLE";item_names["content/fac_helldivers/vehicles/tank/tank"]="TD-220 BASTION MK XVI"
 vehicle_zones["2d85bfe3d8717fe5"]={{"1bec92c7",0.0,0.3,0.7,0.6000000238418579,5.0},{"9c11bc59",0.1,-0.75,0.8,0.800000011920929,5.0},{"2b131d4f",-0.1,-0.75,0.8,0.6000000238418579,5.0}}
 vehicle_zones["content/fac_helldivers/vehicles/frv_heavy/frv_flamer"]=vehicle_zones["2d85bfe3d8717fe5"]
 kinds["content/fac_helldivers/vehicles/frv_heavy/frv_flamer"]="VEHICLE"
 vehicle_zones["b0c9faf4af8903f9"]={{"ce9f2db6",0.0,0.0,0.0,1.600000023841858,4.0},{"95c8f8ec",0.0,0.0,0.0,1.600000023841858,4.0},{"a5ee3aef",0.0,0.0,0.0,1.600000023841858,4.0},{"a9a2c71f",0.0,0.0,0.0,1.600000023841858,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/tank_storm/tank_storm"]=vehicle_zones["b0c9faf4af8903f9"]
 kinds["content/fac_helldivers/vehicles/tank_storm/tank_storm"]="VEHICLE"
 kinds["b0c9faf4af8903f9"]="VEHICLE";item_names["b0c9faf4af8903f9"]="TD-110 MAELSTROM"
 kinds["content/fac_helldivers/vehicles/tank_storm/tank_storm"]="VEHICLE";item_names["content/fac_helldivers/vehicles/tank_storm/tank_storm"]="TD-110 MAELSTROM"
 vehicle_zones["79e4b3d2da5e45e3"]={{"75d7bce6",0.0,-0.8,-1.2,1.2000000476837158,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/combat_walker/combat_walker"]=vehicle_zones["79e4b3d2da5e45e3"]
 kinds["content/fac_helldivers/vehicles/combat_walker/combat_walker"]="VEHICLE"
 vehicle_zones["9b2140378640432e"]={{"b10b8ce4",-0.1,-0.75,0.8,0.6000000238418579,5.0},{"02e8c349",0.1,-0.75,0.8,0.6000000238418579,5.0},{"1bec92c7",0.0,0.3,0.7,0.6000000238418579,5.0},{"9c11bc59",0.1,-0.75,0.8,0.800000011920929,5.0},{"2b131d4f",-0.1,-0.75,0.8,0.6000000238418579,5.0},{"e0cd4a83",0.3,0.0,-0.2,0.75,3.0},{"24fcd47e",-0.3,0.0,-0.2,0.75,3.0}}
 vehicle_zones["content/fac_helldivers/vehicles/frv_supply/frv_supply"]=vehicle_zones["9b2140378640432e"]
 kinds["content/fac_helldivers/vehicles/frv_supply/frv_supply"]="VEHICLE"
 vehicle_zones["e9cd1d0d118886af"]={{"b10b8ce4",-0.1,-0.75,0.8,0.6000000238418579,5.0},{"02e8c349",0.1,-0.75,0.8,0.6000000238418579,5.0},{"1bec92c7",0.0,0.3,0.7,0.6000000238418579,5.0},{"9c11bc59",0.1,-0.75,0.8,0.800000011920929,5.0},{"2b131d4f",-0.1,-0.75,0.8,0.6000000238418579,5.0}}
 vehicle_zones["content/fac_helldivers/vehicles/frv/frv_superearth"]=vehicle_zones["e9cd1d0d118886af"]
 kinds["content/fac_helldivers/vehicles/frv/frv_superearth"]="VEHICLE"
 kinds["e9cd1d0d118886af"]="VEHICLE";item_names["e9cd1d0d118886af"]="FAST RECON VEHICLE"
 kinds["content/fac_helldivers/vehicles/frv/frv_superearth"]="VEHICLE";item_names["content/fac_helldivers/vehicles/frv/frv_superearth"]="FAST RECON VEHICLE"
 vehicle_zones["35dbf54f016f3624"]={{"75d7bce6",0.0,-0.8,-1.2,1.2000000476837158,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher"]=vehicle_zones["35dbf54f016f3624"]
 kinds["content/fac_helldivers/vehicles/combat_walker_breacher/combat_walker_breacher"]="VEHICLE"
 vehicle_zones["c2d449ecf7facab1"]={{"75d7bce6",0.0,-0.8,-1.2,1.2000000476837158,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian"]=vehicle_zones["c2d449ecf7facab1"]
 kinds["content/fac_helldivers/vehicles/combat_walker_obsidian/combat_walker_obsidian"]="VEHICLE"
 vehicle_zones["7b2326f6fd9c8069"]={{"75d7bce6",0.0,-0.8,-1.2,1.2000000476837158,4.0}}
 vehicle_zones["content/fac_helldivers/vehicles/combat_walker_lumberer/combat_walker_lumberer"]=vehicle_zones["7b2326f6fd9c8069"]
 kinds["content/fac_helldivers/vehicles/combat_walker_lumberer/combat_walker_lumberer"]="VEHICLE"
 -- Optional HellForge registry bridge. Enumeration occurs only in update, never draw.
 local dynamic_names={};local dynamic_rows={};local dynamic_cursor=0;local dynamic_done=false
 local dynamic_zones;local zone_buffer
 local dynamic_identity;local identity_buffer;local identity_cursor=0
 local dynamic_next=0;local dynamic_api;local dynamic_buffer;local dynamic_ffi
 local function dynamic_open()
  local ffi=require('ffi')
  pcall(ffi.cdef,[[void *GetModuleHandleA(const char *); void *GetProcAddress(void *,const char *);
   typedef struct {char entity[17],base[17],model[17],title[160],identity[192];uint32_t kind;} FpcNameRow328;]])
  local k=ffi.load('kernel32');local h=k.GetModuleHandleA('fpc_names.dll');if h==nil then return end
  local fn=k.GetProcAddress(h,'fpc_name_row_v1');if fn==nil then return end
  dynamic_ffi=ffi;dynamic_buffer=ffi.new('FpcNameRow328[1]')
  dynamic_api=ffi.cast('int (*)(uint32_t,FpcNameRow328 *,uint32_t)',fn)
  pcall(ffi.cdef,[[typedef struct {uint32_t node;float x,y,z,radius,distance;} FpcVehicleZone332;]])
  local z=k.GetProcAddress(h,'fpc_vehicle_zones_v1');if z~=nil then dynamic_zones=ffi.cast('int (*)(const char *,FpcVehicleZone332 *,uint32_t)',z);zone_buffer=ffi.new('FpcVehicleZone332[8]')end
  local id=k.GetProcAddress(h,'fpc_unit_resource_v1');if id~=nil then dynamic_identity=ffi.cast('int (*)(uint32_t,char *,uint32_t)',id);identity_buffer=ffi.new('char[17]')end
 end
 local function dynamic_finish()
  local resolved={};local aliases={}
  -- Resolve ancestry, including a mod copying another mod. Bounded eight hops.
  for _=1,8 do
   for _,r in ipairs(dynamic_rows)do
    local parent=resolved[r.base];local label=parent and parent.label or kinds[r.base]
    if r.kind==1 then label='WEAPON'end
    if label=='WEAPON'or label=='PACK'or label=='VEHICLE'then
     local title=r.title~=''and r.title or(parent and parent.name or item_names[r.base])
     if title and title~=''then resolved[r.entity]={label=label,name=title:upper(),gear=label~='VEHICLE',zones=parent and parent.zones or vehicle_zones[r.base]}end
    end
   end
  end
  for _,r in ipairs(dynamic_rows)do
   local v=resolved[r.entity]
   if v then
    if v.label=='VEHICLE'and dynamic_zones then
     local n=dynamic_zones(r.entity,zone_buffer,dynamic_ffi.sizeof(zone_buffer))
     if n>=0 and n<=8 then local z={};for i=0,n-1 do local q=zone_buffer[i];z[#z+1]={string.format('%08x',tonumber(q.node)),tonumber(q.x),tonumber(q.y),tonumber(q.z),tonumber(q.radius),tonumber(q.distance)}end;v.zones=z end
    end
    dynamic_names[r.entity]=v
    if r.identity~=''then dynamic_names[r.identity:lower()]=v end
    if r.model~=''and r.model~='0000000000000000'and not kinds[r.model]then
     local old=aliases[r.model]
     if old==nil then aliases[r.model]=v elseif old==false or old.name~=v.name or old.label~=v.label then aliases[r.model]=false end
    end
   end
  end
  for key,v in pairs(aliases)do if v then dynamic_names[key]=v end end
  dynamic_rows={};dynamic_done=true
 end
 local function dynamic_tick()
  if dynamic_done or D.time<dynamic_next then return end
  if not dynamic_api then dynamic_next=D.time+2;pcall(dynamic_open);if not dynamic_api then return end end
  dynamic_next=D.time+.05
  local ffi=dynamic_ffi
  for _=1,16 do
   local status=dynamic_api(dynamic_cursor,dynamic_buffer,ffi.sizeof(dynamic_buffer[0]))
   if status<0 then return end
   if status==0 or dynamic_cursor>=8192 then dynamic_finish();return end
   dynamic_cursor=dynamic_cursor+1
   local r=dynamic_buffer[0]
   if r.kind==1 or r.kind==5 then
    dynamic_rows[#dynamic_rows+1]={kind=tonumber(r.kind),entity=ffi.string(r.entity),base=ffi.string(r.base),model=ffi.string(r.model),title=ffi.string(r.title),identity=ffi.string(r.identity)}
   end
  end
 end

 local function dynamic_instances()
  if not dynamic_done or not dynamic_identity or #M.records==0 then return end
  for _=1,math.min(4,#M.records)do
   identity_cursor=identity_cursor%#M.records+1;local e=M.records[identity_cursor]
   if not e.identity_checked and(e.gear or e.label=='VEHICLE')then
    e.identity_checked=true
    local ok,v=pcall(function()
     if S.Unit.alive(e.unit)~=true then return end
     local tagged=tonumber(dynamic_ffi.cast('uintptr_t',e.unit));if not tagged or tagged<0 or tagged>=4294967296 then return end
     if dynamic_identity(math.floor(tagged/4),identity_buffer,17)==1 then return dynamic_names[dynamic_ffi.string(identity_buffer)]end
    end)
    if ok and v then e.label=v.label;e.name=v.name;e.gear=v.gear;e.zones=v.zones or e.zones;e.icon=named_icons[v.name]or category_icons[v.label]or category_icons.OTHER end
   end
  end
 end
 local function vehicle_points(e,ox,oy,oz,budget)
  if not e.zones or budget<2 then return 0 end
  e.points=e.points or{};local used=0
  for _=1,math.min(2,#e.zones,math.floor(budget/2))do
   e.zone_cursor=(e.zone_cursor or 0)%#e.zones+1;local i=e.zone_cursor;local q=e.zones[i];e.points[i]=false
   used=used+2
   local ok,v=pcall(function()
    local key=S.IdString32.from_hex(q[1]);if S.Unit.has_node(e.unit,key)~=true then return end
    local node=S.Unit.node(e.unit,key);local x,y,z=xyz(S.Unit.world_position(e.unit,node));if not x then return end
    local b=basis(S.Unit.world_rotation(e.unit,node));x=x+b[1]*q[2]+b[4]*q[3]+b[7]*q[4];y=y+b[2]*q[2]+b[5]*q[3]+b[8]*q[4];z=z+b[3]*q[2]+b[6]*q[3]+b[9]*q[4]
    local d=math.sqrt((x-ox)^2+(y-oy)^2+(z-oz)^2)
    local pose=e.pose;if not pose then return end
    local r=pose.b;local dx,dy,dz=x-pose.x,y-pose.y,z-pose.z
    local lx=dx*r[1]+dy*r[2]+dz*r[3];local ly=dx*r[4]+dy*r[5]+dz*r[6];local lz=dx*r[7]+dy*r[8]+dz*r[9]
    return{view_distance=math.min(8,q[6]),lx=lx,ly=ly,lz=lz,unit=e.unit,label='VEHICLE_POINT',name='',x=x,y=y,z=z,mx=x,my=y,mz=z,at=D.time,near=d<=math.min(8,q[6]),distance=d,height=0}
   end)
   if ok and v then e.points[i]=v end
  end
  return used
 end
 -- Follow nearby vehicle roots every frame; authored node discovery remains staggered.
 local function follow_vehicles(ox,oy,oz)
  local list={}
  for _,e in ipairs(M.records)do
   if e.label=='VEHICLE'and not e.dead and e.points and e.at and D.time-e.at<=.5 and e.distance and e.distance<=12 then list[#list+1]=e end
  end
  table.sort(list,function(a,b)return a.distance<b.distance end)
  for i=1,math.min(1,#list)do
   local e=list[i]
   local ok=pcall(function()
    if S.Unit.alive(e.unit)~=true then e.points={};return end
    local x,y,z=xyz(S.Unit.world_position(e.unit,1));local b=basis(S.Unit.world_rotation(e.unit,1))
    assert(finite(x)and finite(y)and finite(z));for j=1,9 do assert(finite(b[j]))end
    for _,q in pairs(e.points)do if q and q.lx then
     q.x=x+b[1]*q.lx+b[4]*q.ly+b[7]*q.lz;q.y=y+b[2]*q.lx+b[5]*q.ly+b[8]*q.lz;q.z=z+b[3]*q.lx+b[6]*q.ly+b[9]*q.lz
     q.mx,q.my,q.mz=q.x,q.y,q.z
     q.distance=math.sqrt((q.x-ox)^2+(q.y-oy)^2+(q.z-oz)^2);q.near=q.distance<=(q.view_distance or 8)
    end end
   end)
   if not ok then e.points={}end
  end
 end
 local unresolved_samples={};local unresolved_count=0
 function M.observe(u,name)
  if not D.interaction_icons or M.failed then return end
  if M.world~=world then M.clear()end
  if M.seen[u]then return end
  local key=type(name)=='string'and(name:match('^#ID%[(%x+)%]$')or name):lower()
  if key and npc_kinds[key]then
   M.npcs=M.npcs or{};M.npc_seen=M.npc_seen or{}
   if not M.npc_seen[u]then
    local slot
    if #M.npcs<64 then slot=#M.npcs+1 else
     if D.time>=(M.npc_replace_at or 0)then
      M.npc_replace_at=D.time+.1
      for _=1,8 do M.npc_replace=(M.npc_replace or 0)%64+1;local v=M.npcs[M.npc_replace];if S.Unit.alive(v.unit)~=true then M.npc_seen[v.unit]=nil;slot=M.npc_replace;break end end
     end
    end
    if slot then M.npcs[slot]={unit=u};M.npc_seen[u]=true end
   end
   return
  end
  local dyn=key and dynamic_names[key]
  local label=dyn and dyn.label or(key and kinds[key]);if not label then return end
  local display_name=dyn and dyn.name or item_names[key]or label
  if label=='SAMPLE'and display_name=='SAMPLE'and not unresolved_samples[key]and unresolved_count<32 then
   unresolved_samples[key]=true;unresolved_count=unresolved_count+1
   log('MARKER unresolved sample resource '..key)
  end
  local e={unit=u,zones=dyn and dyn.zones or vehicle_zones[key],label=label,name=display_name,icon=named_icons[display_name]or category_icons[label]or category_icons.OTHER,armoury=display_name=="ARMOURY",anchors=marker_anchors[key],gear=dyn and dyn.gear or item_gear[key],height=item_heights[key]or(label=='VEHICLE'and 1.1 or .25)}
  if #M.records>=128 then
   -- Evict one cold record, without a synchronous pruning/position sweep.
   local slot
   for _=1,8 do
    M.replace=(M.replace or 0)%128+1
    local old=M.records[M.replace]
    if old.dead or not old.near or D.time-(old.at or -100)>=.5 then slot=M.replace;break end
   end
   if not slot then return end
   local old=M.records[slot];M.seen[old.unit]=nil;M.records[slot]=e
  else M.records[#M.records+1]=e end
  M.seen[u]=true
 end
 local function allowed()
  return D.interaction_icons and wanted and world and S.Application.main_world()==world
   and pulse and player_anchor and player_anchor.world==world and not player_anchor.retired
   and pulse.avatar.unit==player_anchor.avatar.unit and S.Unit.alive(pulse.avatar.unit)==true
   and ui_ready and not ui_blocked and not D.panel_open and not D.menu_shortcut.is_open()
   and not scope_hint and not scope_exit_wait and not scope_passive and not scope_visual_allowed
   and window_flag('has_focus')==true and window_flag('mouse_focus')==true and window_flag('show_cursor')==false
 end
 -- Shared by discovery and drawing: a held rifle can extend beyond the torso.
 local function near_body(e,x,y,z,bodies,ready)
  if not e.gear then return false end
  if not ready then return true end
  local radius2=e.label=='WEAPON'and 1.21 or .3025
  for _,b in ipairs(bodies or{})do
   if e.label=='CONTAINER'and b.prone and (x-b[1])^2+(y-b[2])^2<1.44 and z-b[3]>-.25 and z-b[3]<.8 then return true end
   if (x-b[1])^2+(y-b[2])^2<radius2 and z-b[3]>.3 and z-b[3]<2.4 then return true end
  end
  return false
 end
 local function root(u)
  if S.Unit.alive(u)~=true then return end
  return xyz(S.Unit.world_position(u,1))
 end
 -- Root-relative authored control points; never probe unknown unit nodes.
 local function anchor(e,x,y,z,ox,oy,oz)
  if not e.anchors then return x,y,z+(e.height or .25)end
  local ok,b=pcall(function()return basis(S.Unit.world_rotation(e.unit,1))end)
  if not ok or not b then return end
  for i=1,9 do if not finite(b[i])then return end end
  if e.armoury then e.wall_basis=b end
  local best,ax,ay,az
  for _,p in ipairs(e.anchors)do
   local px=x+b[1]*p[1]+b[4]*p[2]+b[7]*p[3]
   local py=y+b[2]*p[1]+b[5]*p[2]+b[8]*p[3]
   local pz=z+b[3]*p[1]+b[6]*p[2]+b[9]*p[3]
   local d=(px-ox)^2+(py-oy)^2+(pz-oz)^2
   if not best or d<best then best,ax,ay,az=d,px,py,pz end
  end
  return ax,ay,az
 end
 -- Reuse the camera census snapshot; no extra World.units calls or mesh probes.
 function M.discover()
  local cache=D.discovery_cache
  if not cache or cache.world~=world or type(cache.list)~='table' or not S.Unit.debug_name then return end
  if M.discovery_list~=cache.list then M.discovery_list=cache.list;M.discovery_index=M.discovery_index or 0 end
  M.discovery_names=M.discovery_names or setmetatable({},{__mode='k'})
  local list=M.discovery_list
  for _=1,math.min(128,#list)do
   M.discovery_index=M.discovery_index%#list+1
   local u=list[M.discovery_index]
   if u and not M.seen[u] and S.Unit.alive(u)==true then
    local name=M.discovery_names[u]
    if name==nil then name=S.Unit.debug_name(u);M.discovery_names[u]=name or false end
    if name then M.observe(u,name)end
   end
  end
 end
 function M.step()
  if D.interaction_icons then dynamic_instances()end
  if D.interaction_icons then local ok=pcall(dynamic_tick);if not ok then dynamic_done=true;log("MARKER dynamic registry unavailable; retaining standard markers")end end
  if M.world~=world then M.clear()end
  if not D.interaction_icons then
   if M.owner or M.gui or #M.records>0 or M.failed then M.clear()end
   M.failed=nil;return
  end
  if M.failed then return end
  if not allowed()then
   M.release()
   if not wanted or not player_anchor or S.Unit.alive(player_anchor.avatar.unit)~=true then M.clear()end
   return
  end
  if M.owner and M.owner~=pulse.avatar.unit then M.clear()end
  M.owner=pulse.avatar.unit
  M.discover()
  local ox,oy,oz=root(M.owner);if not ox then M.release();return end
  M.ox,M.oy,M.oz=ox,oy,oz
  -- At most sixteen root reads per frame, including peer roots. No world enumeration here.
  local bodies={{ox,oy,oz}};local budget=15
  local node=pulse.avatar.node
  if type(node)=='number'and node>1 then
   local hx,hy,hz=xyz(S.Unit.world_position(M.owner,node));budget=budget-1
   if hz and hz-oz<.8 then bodies[1].prone=true end
  end
  M.npcs=M.npcs or{}
  for _=1,math.min(4,#M.npcs)do
   M.npc_cursor=(M.npc_cursor or 0)%#M.npcs+1
   local v=M.npcs[M.npc_cursor];local x,y,z=root(v.unit);budget=budget-1
   v.body=x and{x,y,z}or nil;v.at=D.time
  end
  for _,v in ipairs(M.npcs)do if v.body and D.time-(v.at or -100)<=1.2 and S.Unit.alive(v.unit)==true then bodies[#bodies+1]=v.body end end
  M.bodies=M.bodies or{}
  for _=1,math.min(4,#avatars)do
   M.body_cursor=(M.body_cursor or 0)%#avatars+1
   local u=avatars[M.body_cursor].unit
   if u~=M.owner then
    local x,y,z=root(u);budget=budget-1
    M.bodies[u]={x,y,z,at=D.time}
   end
  end
  local bodies_ready=true;local keep={}
  for _,a in ipairs(avatars)do if a.unit~=M.owner then
   local b=M.bodies[a.unit];keep[a.unit]=b
   if not b or D.time-b.at>.5 then bodies_ready=false elseif b[1]then bodies[#bodies+1]=b end
  end end
  M.bodies=keep;M.current_bodies=bodies;M.bodies_ready=bodies_ready
  local owned={}
  for _,c in ipairs(gear_visibility and not gear_visibility.disabled and gear_visibility.records or{})do if c.owner==M.owner then owned[c.unit]=true end end
  local remaining=math.max(0,budget-2)
  for _=1,#M.records do
   if remaining<=0 then break end
   M.cursor=M.cursor%#M.records+1
   local e=M.records[M.cursor]
   local cost=(e.anchors or e.label=='VEHICLE')and 2 or 1
   if remaining>=cost and(not e.at or D.time-e.at>=.1)then
    remaining=remaining-cost
    local x,y,z=root(e.unit);e.near=false
    if x then
     local moved=e.x and((x-e.x)^2+(y-e.y)^2+(z-e.z)^2)>.0025
     if moved or not e.still then e.still=D.time end
     e.x,e.y,e.z=x,y,z
     local ax,ay,az=anchor(e,x,y,z,ox,oy,oz)
     e.mx,e.my,e.mz=ax,ay,az
     -- Existing pickup distance remains root-based; offset controls use the actual control point.
     local dx,dy,dz=x,y,z
     if e.anchors and ax then dx,dy,dz=ax,ay,az end
     local d=(dx-ox)^2+(dy-oy)^2+(dz-oz)^2
     e.distance=math.sqrt(d)
     if e.label=='VEHICLE'then e.pose={x=x,y=y,z=z,b=basis(S.Unit.world_rotation(e.unit,1))};remaining=remaining-vehicle_points(e,ox,oy,oz,remaining)end
     if e.gear and owned[e.unit]then e.carried_until=D.time+.35 end
     -- A short, non-renewing grace period only follows confirmed ownership.
     -- New pod/ground items never enter it; dropped gear expires naturally.
     local carried=e.gear and(owned[e.unit]or(e.carried_until and D.time<e.carried_until and d<=6.25))
     if near_body(e,x,y,z,bodies,bodies_ready)then carried=true end
     e.near=ax~=nil and d<=64 and (e.label=='TERMINAL'or e.label=='VEHICLE'or D.time-e.still>=.3)and not carried
    else M.seen[e.unit]=nil;e.dead=true end
    e.at=D.time
   end
  end
  follow_vehicles(ox,oy,oz)
 end
 -- Full displayed basis (including roll) and current vertical FOV, not authored third-person pose.
 function M.project(v,x,y,z,width,height)
  local dx,dy,dz=x-v.x,y-v.y,z-v.z;local b=v.b
  local depth=dx*b[4]+dy*b[5]+dz*b[6]
  if depth<=.3 or not finite(v.fov)or v.fov<=.01 or v.fov>=3.13 then return end
  local f=height/(2*math.tan(v.fov*.5))
  local sx=width*.5+(dx*b[1]+dy*b[2]+dz*b[3])*f/depth
  local sy=height*.5+(dx*b[7]+dy*b[8]+dz*b[9])*f/depth
  if sx<60 or sx>width-60 or sy<55 or sy>height-55 then return end
  return sx,sy
 end
 local pattern_costs={}
 local function pattern_cost(pattern)
  if not pattern then return 0 end
  local n=pattern_costs[pattern]
  if n then return n end
  n=0;for _ in pattern:gmatch('1+')do n=n+1 end
  pattern_costs[pattern]=n;return n
 end
 function M.label_lines(name)
  name=name:upper():gsub('[^A-Z0-9 /%.%-]',' '):gsub('%s+',' ')
  if #name<=22 then return {name}end
  local at=22
  for i=22,10,-1 do if name:sub(i,i)==' 'then at=i;break end end
  local a=name:sub(1,at):gsub('%s+$','');local b=name:sub(at+1):gsub('^%s+','')
  if #b>26 then b=b:sub(1,23)..'...'end
  return {a,b}
 end
 function M.draw()
  if M.failed or not allowed()then M.release();return end
  if M.world~=world or M.owner~=pulse.avatar.unit then M.release();return end
  local c=camera(pulse.record);if not c then M.release();return end
  local x,y,z=xyz(S.Camera.world_position(c));if not x then M.release();return end
  local v={x=x,y=y,z=z,b=basis(S.Camera.world_rotation(c)),fov=S.Camera.vertical_fov(c)}
  local width,height=S.Gui.resolution()
  if not finite(width)or not finite(height)or width<320 or height<240 then M.release();return end
  local walls={}
  for _,e in ipairs(M.records)do if e.armoury and not e.dead and e.wall_basis and e.x and e.at and D.time-e.at<=.5 then walls[#walls+1]=e end end
  local function display_weapon(e)
   if e.label~='WEAPON' then return false end
   for _,w in ipairs(walls)do
    local b=w.wall_basis;local x,y,z=e.x-w.x,e.y-w.y,e.z-w.z
    local lx=x*b[1]+y*b[2]+z*b[3];local ly=x*b[4]+y*b[5]+z*b[6];local lz=x*b[7]+y*b[8]+z*b[9]
    if lx>=-.8 and lx<=.5 and math.abs(ly)<=2.5 and lz>=1.65 and lz<=3.8 then return true end
   end
   return false
  end
  local list={}
  local label_scale=math.max(.8,math.min(1.8,height/1080))
  local draw_records={}
  for _,e in ipairs(M.records)do if e.label=='VEHICLE'then if not e.dead then for _,q in pairs(e.points or{})do if q then draw_records[#draw_records+1]=q end end end else draw_records[#draw_records+1]=e end end
  for _,e in ipairs(draw_records)do
   if e.near and not e.dead and D.time-e.at<=.5 and not display_weapon(e)and not near_body(e,e.x,e.y,e.z,M.current_bodies,M.bodies_ready)then
    local sx,sy=M.project(v,e.mx or e.x,e.my or e.y,e.mz or(e.z+(e.height or .25)),width,height)
    if sx then
     local lines=(e.label=='TERMINAL'or e.label=='VEHICLE_POINT')and{}or M.label_lines(e.name or e.label);local width_chars=0
     for _,line in ipairs(lines)do width_chars=math.max(width_chars,#line)end
     local half=(e.label=='VEHICLE_POINT'and 5 or math.max(40,width_chars*4.5+5))*label_scale
     if sx>half and sx<width-half and sy>(#lines==2 and 75 or 60)*label_scale then
      list[#list+1]={e=e,x=sx,y=sy,lines=lines,half=half}
     end
    end
   end
  end
  table.sort(list,function(a,b)return a.e.distance<b.e.distance end)
  if #list==0 then M.release();return end
  if not M.gui then
   M.gui=S.World.create_screen_gui(world,'immediate','scale',1,1);M.gui_world=world;assert(M.gui,'Icon GUI unavailable')
  end
  local scale=math.max(.8,math.min(1.8,height/1080));local count=0;M.rect_cache=M.rect_cache or{}
  local white=S.Color(245,240,240,220);local dark=S.Color(210,12,16,20);local yellow=S.Color(255,255,213,70)
  local green=S.Color(255,65,220,120);local orange=S.Color(255,245,130,25);local pink=S.Color(255,235,70,165)
  local function rect(rx,ry,w,h,color,icon_style)
   count=count+1;assert(count<=4096,'Icon rectangle budget exceeded')
   local style=icon_style or(color==white and 1 or(color==dark and 2 or(color==yellow and 3 or(color==green and 4 or(color==orange and 5 or 6)))))
   -- No retained IDs or update_rect calls: submit this pass's primitives.
   S.Gui.rect(M.gui,S.Vector3(rx,ry,880),S.Vector2(w,h),color)
  end
  local function pixels(pattern,px,py,s,color)
   local row=0
   for line in pattern:gmatch('[^/]+')do
    local start=1
    while true do local a,b=line:find('1+',start);if not a then break end;rect(px+(a-1)*s,py-row*s,(b-a+1)*s,s,color);start=b+1 end
    row=row+1
   end
  end
  local function text_width(value)
   local w=0;for i=1,#value do local g=smooth_letters[value:sub(i,i)];w=w+(g and g.advance or 7)end;return w
  end
  local function text(value,px,py,s,color)
   local x=px
   for i=1,#value do
    local g=smooth_letters[value:sub(i,i)]
    if g then
     for _,r in ipairs(g.rects)do
      local a=r[5]*51;local hint_color=color==yellow
      local tint=hint_color and S.Color(a,255,213,70)or S.Color(a,245,245,245)
      rect(x+r[1]*s,py-(r[2]+r[4])*s,r[3]*s,r[4]*s,tint,10000+r[5]+(hint_color and 10 or 0))
     end
     x=x+g.advance*s
    end
   end
  end
  local hint=false;local placed={};local icon_colors={}
  local function icon_color(id)
   if not icon_colors[id]then local c=icon_palette[id];icon_colors[id]=S.Color(c[4],c[1],c[2],c[3])end
   return icon_colors[id]
  end
  for i=1,math.min(16,#list)do
   local q=list[i];local e=q.e;local overlap=false
   for _,p in ipairs(placed)do if math.abs(q.x-p.x)<q.half+p.half and math.abs(q.y-p.y)<((q.e.label=='VEHICLE_POINT'and p.vehicle)and 8 or 80)*scale then overlap=true;break end end
   if not overlap and S.Unit.alive(e.unit)==true then
    local sprite=icon_sprites[e.icon or category_icons.OTHER]
    local dot=e.label=='TERMINAL'or e.label=='VEHICLE_POINT';local cost=dot and 3 or #sprite
    for _,line in ipairs(q.lines)do
     for j=1,#line do local g=smooth_letters[line:sub(j,j)];cost=cost+(g and #g.rects or 0)end
    end
    -- Reserve enough for either controller symbol or the keyboard hint.
    cost=cost+1+math.max(4,#smooth_letters.E.rects,#smooth_letters.X.rects)
    if count+cost>4096 then break end
    q.vehicle=e.label=='VEHICLE_POINT';placed[#placed+1]=q
    if dot then
     rect(q.x-1.5*scale,q.y-1.5*scale,3*scale,3*scale,white)
     rect(q.x-2*scale,q.y-scale,4*scale,2*scale,white)
     rect(q.x-scale,q.y-2*scale,2*scale,4*scale,white)
    else
     for _,r in ipairs(sprite)do
      rect(q.x+(r[1]-16)*scale*.75,q.y+(16-r[2]-r[4])*scale*.75,r[3]*scale*.75,r[4]*scale*.75,icon_color(r[5]),6+r[5])
     end
    end
    for li,line in ipairs(q.lines)do
     text(line,q.x-text_width(line)*.5*scale,q.y-(15+(li-1)*15)*scale,scale,white)
    end
    -- A default-key hint only: proximity/centering is not a can-interact signal.
    if e.label~='VEHICLE'and not hint and e.distance<=2 and math.abs(q.x-width*.5)<width*.12 and math.abs(q.y-height*.5)<height*.2 then
     hint=true;local hint_y=q.y+(dot and 20 or(-12-(#q.lines-1)*15))*scale;local ps=D.controller.active and D.controller.ps
     rect(q.x-8*scale,hint_y-41*scale,16*scale,15*scale,dark)
     if ps then
      rect(q.x-4*scale,hint_y-30*scale,8*scale,scale,yellow);rect(q.x-4*scale,hint_y-38*scale,8*scale,scale,yellow)
      rect(q.x-4*scale,hint_y-38*scale,scale,9*scale,yellow);rect(q.x+3*scale,hint_y-38*scale,scale,9*scale,yellow)
     else text(D.controller.active and'X'or'E',q.x-text_width(D.controller.active and'X'or'E')*.5*scale,hint_y-27*scale,scale,yellow)end
    end
   end
  end
  M.used=count
 end
 function M.safe(method,...)
  if M.failed and method~='step'and method~='clear'then return end
  local ok,err=pcall(M[method],...)
  if not ok then pcall(M.release);M.failed=true;log('PICKUP ICONS disabled: '..tostring(err))end
 end
 return M
end)()

local disabled=false
local function guard(fn,...)
 if disabled then return end
 local ok,err=pcall(fn,...)
 if not ok then log('ERROR '..tostring(err));pcall(restore,'Lua error');disabled=true end
end
local function pack(...)return{n=select('#',...),...}end
local update,render,shutdown=rawget(G,'update'),rawget(G,'render'),rawget(G,'shutdown')
rawset(G,'update',function(...)
 D.driver_view.safe('restore')
 D.controller.safe_begin(select(1,...))
 D.look_input.capture()
 gear_visibility.safe('restore');if D.armour_visibility then D.armour_visibility.safe('restore')end
 guard(restore_hidden,pulse)
 guard(restore_hidden,scope_visual)
 guard(before_update_view)
 guard(sync_fov,'before Lua update')
 local r={n=0};if type(update)=='function'then r=pack(update(...))end
 scope_native_window=false
 -- Briefly recover authored view for selection and scope/UI decisions, then
 -- reapply the head view before returning to the engine. Newer native writes
 -- are preserved by remove_frame's existing comparison.
 guard(remove_frame,pulse,true)
 -- A camera fault must not strand an open settings panel without its close key.
 if disabled then pcall(panel_tick)end
 guard(tick,select(1,...));guard(sync_fov,'after Lua update');guard(write_pulse,'after update');if pulse then guard(hide_for_render,pulse)end;guard(hide_scope_visual);gear_visibility.safe('step',true);if D.armour_visibility then D.armour_visibility.safe('step',true)end;pcall(settings_tick,false);D.driver_view.safe('write');D.pickup_icons.safe('step');return unpack(r,1,r.n)
end)
rawset(G,'render',function(...)
 D.bf4_hud.tick=D.bf4_hud.tick+1;D.bf4_hud.active=false
 D.driver_view.safe('restore')
 local previous_pulse=pulse
 guard(context_guard);guard(D.resume_camera);guard(sync_fov,'before Lua render')
 -- Only a newly resumed view needs a pre-render write. An existing pulse
 -- already owns a frame from update; rewriting it would lose its native base.
 if pulse and pulse~=previous_pulse then guard(write_pulse,'before render')end
 guard(hide_scope_visual)
 if pulse then
  for _,a in ipairs(pulse.local_parts or{})do guard(prime_known_head,pulse,a)end
 end
 guard(rehide_before_render,pulse)
 gear_visibility.safe('step',false);if D.armour_visibility then D.armour_visibility.safe('step',false)end
 D.driver_view.safe('write')
 D.bf4_hud.active=(pulse and pulse.frame~=nil)or(D.driver_view and D.driver_view.view~=nil)or false
 local r={n=0};if type(render)=='function'then r=pack(render(...))end
 D.driver_view.safe('restore')
 guard(remove_frame,pulse,true)
 guard(context_guard)
 guard(write_pulse,'after render');if pulse then guard(hide_for_render,pulse)end;guard(hide_scope_visual);gear_visibility.safe('step',false);if D.armour_visibility then D.armour_visibility.safe('step',false)end;D.driver_view.safe('write');D.pickup_icons.safe('draw');panel_safe_draw();return unpack(r,1,r.n)
end)
rawset(G,'shutdown',function(...)
 D.bf4_hud.active=false
 D.driver_view.safe('restore')
 gear_visibility.safe('restore');if D.armour_visibility then D.armour_visibility.safe('restore')end;pcall(settings_tick,true);panel_release();D.pickup_icons.safe('clear');pcall(restore,'shutdown');disabled=true; 
 if file then pcall(file.close,file);file=nil end
 if type(shutdown)=='function'then return shutdown(...)end
end)
log('BOOT First Person Camera 1.0.347-bf4.1')











