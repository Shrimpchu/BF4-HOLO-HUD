-- BF4 Holo HUD for HellForge 25480438. Loaded by Bingus Shared Loader.
local HFMod={name='BF4 Holo HUD (HellForge)',version='0.1.0-test6'}
local E=rawget(_G,'stingray') or rawget(_G,'s3d') or {}
local config={scale=1,opacity=.93,sway=1,offset_x=180,offset_y=-110,aim_offset_x=110,aim_offset_y=55,hud_hz=30,data_hz=10}
local active=false
local tube={}
local clock,next_data,elapsed,next_log=0,0,0,0
local previous_data_hz=10
local data,reader,scene,motion,mode_clock,settings,panel,canvas,mode_canvas
local player,aim,view,context,last_status=nil,nil,nil,nil,nil
local camera_bridge,last_camera_tick,camera_seen=nil,nil,nil
local function log(message)
    if message==last_status or(clock<next_log and not message:match('^START')and not message:match('^PANEL'))then return end
    next_log=clock+10;last_status=message
    pcall(function()
        local base=os.getenv('LOCALAPPDATA');if not base then return end
        local f=io.open(base..'/BF4-HoloHUD-HellForge.log','a')
        if f then f:write(string.format('%.3f %s\n',clock,message));f:close()end
    end)
end
local function clear(reason)
    player,aim,view,context=nil,nil,nil,nil
    if canvas then canvas:clear()end;if mode_canvas then mode_canvas:clear()end
    if motion then motion:reset()end;if mode_clock then mode_clock:reset()end
    if reason then log(reason)end
end
local function first_person()
    local ref=rawget(_G,'__webbox_first_person')
    local state=type(ref)=='table'and ref.bf4_hud
    if type(state)~='table'or state.api~=1 then return false end
    if state~=camera_bridge or state.tick~=last_camera_tick then camera_bridge=state;last_camera_tick=state.tick;camera_seen=clock end
    return state.active==true and camera_seen and clock-camera_seen<=.75
end
local function sample()
    local p,status=data:sample(clock)
    if not p or p.alive==false then
        if (p and p.life and p.life>=2) or status=='native-status-1' then tube.avatar=nil end
        clear('WAIT '..tostring(status));return
    end
    local key=tostring(p.epoch)..'/'..tostring(p.entity)..'/'..p.peer
    if key~=context then reader:reset();motion:reset();mode_clock:reset();context=key end
    local detail,mode_status=reader:read(p,clock,'25480438',context)
    if detail and detail.child_id and detail.ammo then
        local capacity=data:child_capacity(detail.child_id)
        if capacity then
            detail.ammo.capacity=capacity
            if detail.ammo.magazines~=nil then detail.ammo.reserve=detail.ammo.magazines*capacity end
        end
    end
    local snapshot=Core.snapshot(p,detail)
    if not snapshot then clear('NO SNAPSHOT');return end
    Core.backpack_reserve(snapshot,p,data:backpacks())
    player,aim,view=p,data.aim_data,snapshot
    if not p.weapon then log('WAIT WEAPON '..data:diagnostic())elseif not detail then log('MODE '..tostring(mode_status))end
end
function HFMod.on_enable(services)
    tube={}
    clock=0;next_data=0;elapsed=1/30;next_log=0;last_status=nil
    local bridge=services and services.bridge or HFBridge.new()
    data=HFData.new(E,bridge);reader=Modes.new(E);scene=HFScene.new(E);motion=Motion.new();mode_clock=Core.mode_clock()
    settings=HFSettings.new(config);panel=HFPanel.new(E,settings,config)
    canvas=HFCanvas.new(E,70);mode_canvas=HFCanvas.new(E,90)
    active=true;clear();log('START HellForge '..HFMod.version..'; game 25480438; no MDL/Data Hub')
end
function HFMod.on_update(dt)
    if not active then return end
    dt=Core.number(dt)and math.max(0,dt)or 1/60;clock=clock+dt;elapsed=elapsed+dt
    local ok,err=pcall(function()
        settings:update(clock);local was_open=panel.open;panel:update(clock)
        if panel.open~=was_open then log(panel.open and 'PANEL OPEN F4' or 'PANEL CLOSED F4')end
        if previous_data_hz~=config.data_hz then previous_data_hz=config.data_hz;next_data=clock end
        if clock+1e-6>=next_data then next_data=clock+1/config.data_hz;sample()end
        if player then scene:update(player,clock)end
    end)
    if not ok then clear('ERROR '..tostring(err))end
end
function HFMod.on_render()
    if not active then return end
    local ok,err=pcall(function()
        local window=Core.call(E.Window and E.Window.get_main_window)
        local menu=window and Core.call(E.Window and E.Window.show_cursor,window)==true
        if not menu and view and player and scene.world==Core.call(E.Application and E.Application.main_world)then
            if elapsed+1e-6>=1/config.hud_hz then
                local dt=elapsed;elapsed=math.max(0,elapsed-1/config.hud_hz)
                if elapsed>=1/config.hud_hz then elapsed=elapsed%(1/config.hud_hz)end
                local screen=canvas:screen()
                if screen then
                    local fp=first_person()or scene.first_person;local aiming=aim and aim.aiming==true;local anchor=fp or aiming
                    local target,status
                    if anchor then target={x=screen.w/2,y=screen.h/2}else target,status=scene:project(player,screen)end
                    local weapon=player.weapon or {};config.weapon=weapon.entity
                    view.mode=mode_clock:update(context..'/'..tostring(weapon.entity),clock,view.fire,view.extra)
                    view.mode_alpha=mode_clock.alpha;Core.alerts(view,clock)
                    local pose=motion:update(target,scene:position(player),anchor,view.heat and nil or view.rounds,context,dt,screen,config)
                    if pose then
                        Render.crt(tube,pose,clock,data.context,scene.world,config)
                        Render.draw(canvas,view,pose,config.scale,config.opacity)
                        Render.draw_mode(mode_canvas,view,pose,config.scale,config.opacity)
                    else canvas:clear();mode_canvas:clear();log('WAIT ANCHOR '..tostring(status))end
                end
            end
            canvas:emit();mode_canvas:emit()
        else canvas:clear();mode_canvas:clear()end
        panel:draw(clock)
    end)
    if not ok then clear('DRAW ERROR '..tostring(err))end
end
function HFMod.on_disable()
    active=false
    if settings then settings:save()end
    clear();if panel then panel:destroy()end
    if canvas then canvas:destroy()end;if mode_canvas then mode_canvas:destroy()end
    if data then data:reset()end;log('STOP')
end
-- The test harness supplies this marker to exercise lifecycle without patching its globals.
if rawget(_G,'BF4_HF_TEST')then return HFMod end
if rawget(_G,'__bf4_holHud_hf')then return end
rawset(_G,'__bf4_holHud_hf',HFMod)
HFMod.on_enable()
local previous_update,previous_render,previous_shutdown=rawget(_G,'update'),rawget(_G,'render'),rawget(_G,'shutdown')
local function pack(...)return{n=select('#',...),...}end
rawset(_G,'update',function(dt,...)
    local r={n=0};if type(previous_update)=='function'then r=pack(previous_update(dt,...))end
    HFMod.on_update(dt);return unpack(r,1,r.n)
end)
rawset(_G,'render',function(...)
    local r={n=0};if type(previous_render)=='function'then r=pack(previous_render(...))end
    HFMod.on_render();return unpack(r,1,r.n)
end)
rawset(_G,'shutdown',function(...)
    HFMod.on_disable();if type(previous_shutdown)=='function'then return previous_shutdown(...)end
end)
return HFMod
