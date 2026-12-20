local Mod={name='BF4 Holo HUD',version='release1.1',author='Local',
    description='MDL 3.6 (3.6.0-dev.1+) / GUI API 1 / HD2 Data Hub 0.7.5+. Perspective HUD.'}
local active=false
local canvas,mode_canvas,reload_canvas,provider,reader,projection,motion,avatar_state,clockwork,pov
local clock,frame_elapsed,next_data,next_log,next_build,next_diagnostic=0,0,0,0,0,0
local last_draw_clock,hud_off_cleared
local tube,center_target={},{x=0,y=0}
local sample_world, missing_since, using_fallback, waist_restored_at
local visibility_state, visibility_logged
local AMMO_GRACE=.30
local last_status,last_context,last_hub,last_detail,cached_build=nil,nil,nil,nil,nil
local current_player,current_aim,current_view=nil,nil,nil
local detail_status=nil
local rate_hub,rate_hz=nil,nil
local config={opacity=.93,sway=1,diagnostics=0}
local limits={opacity={.1,1},sway={0,2},diagnostics={0,1}}
local option_menu
local OWNER='mods/local/bf4_holo_hud'
local function write_log(message)
    pcall(function()
        local base=os.getenv('APPDATA');if not base then return end
        local f=io.open(base..'/Arrowhead/Helldivers2/BF4-HoloHUD.log','a')
        if f then f:write(string.format('%.3f %s\n',clock,message));f:close() end
    end)
end
local function log(message)
    if message==last_status then return end
    local lifecycle=message:match('^START') or message=='STOP'
    if not lifecycle and clock<next_log then return end
    next_log=clock+10;last_status=message
    write_log(message)
end
local function visibility(state,reason)
    local key=state
    if state=='HIDDEN' and reason then key=reason:match('^ERROR') or reason end
    if key==visibility_state then return end
    local first_visible=visibility_state==nil and state=='VISIBLE'
    visibility_state=key
    if first_visible then return end
    local at=visibility_logged[key]
    if at and clock-at<2 then return end
    visibility_logged[key]=clock
    write_log('HUD '..state..(reason and (' '..reason) or ''))
end
local function world()
    local E=rawget(_G,'stingray') or rawget(_G,'s3d')
    return Core.call(E and E.Application and E.Application.main_world)
end
local function is_dead(p)
    return type(p)=='table' and (p.alive==false or p.life=='dead')
end
local function avatar_context(mission,p)
    if type(p)=='table' and p.entity then
        return tostring(mission.epoch)..'/'..tostring(p.peer)..'/'..tostring(p.entity)
    end
end
local function release_rate()
    if rate_hub then Core.call(rate_hub.set_rate,'backpacks',nil,OWNER) end
    rate_hub=nil;rate_hz=nil
end
local function clear_all()
    if canvas then Core.call(canvas.clear,canvas) end
    if mode_canvas then Core.call(mode_canvas.clear,mode_canvas) end
    if reload_canvas then Core.call(reload_canvas.clear,reload_canvas) end
    Render.reset_cache()
end
local function drop_canvas()
    if canvas then Core.call(canvas.destroy,canvas) end
    if mode_canvas then Core.call(mode_canvas.destroy,mode_canvas) end
    if reload_canvas then Core.call(reload_canvas.destroy,reload_canvas) end
    canvas=nil;mode_canvas=nil;reload_canvas=nil;provider=nil
    Render.reset_cache()
end
local function reset_context()
    last_context=nil;last_detail=nil;current_player=nil;current_aim=nil;current_view=nil
    sample_world=nil;missing_since=nil;using_fallback=false;waist_restored_at=nil
    if reader then reader:reset() end
    if motion then motion:reset() end
    if avatar_state then avatar_state:reset() end
    if projection then projection:reset() end
    if clockwork then clockwork:reset() end
    if pov then pov:reset() end
end
local function hide(reason)
    if reason=='AVATAR DEAD' then tube.avatar=nil end
    clear_all()
    reset_context();visibility('HIDDEN',reason)
end
local function suspend(reason)
    tube.avatar=nil
    if projection then projection:forget_anchor() end
    using_fallback=false;waist_restored_at=nil
    if motion then motion:reset() end
    clear_all()
    visibility('HIDDEN',reason)
end
local function gui()
    local host=rawget(_G,'MDL3') or rawget(_G,'MDL')
    local api=type(host)=='table' and host.gui
    local ver=type(host)=='table' and tostring(host.version or '') or ''
    if ver~='' then
        if ver:match('^%d+%.%d+%.%d+') and not Core.version_ok(ver,3000000) then return nil end
        local dev=tonumber(ver:match('^3%.0%.0%-dev%.(%d+)'))
        if dev and dev<70 then return nil end
    end
    if type(api)~='table' or not Core.number(api.api) or api.api<1 or type(api.canvas)~='function' then return nil end
    return api
end
local function settings(ctx)
    local old_rate=config.data_hz
    local old_enabled=config.hud_enabled
    local saved=ctx and ctx.settings
    if type(saved)=='table' then
        if not option_menu.registered then
            for _,s in ipairs(Core.hud_options) do
                local value=Core.option_value(s,saved[s.key])
                if value~=nil then config[s.key]=value end
            end
        end
        for key,range in pairs(limits) do
            local v=saved[key]
            if Core.number(v) then config[key]=Core.clamp(v,range[1],range[2]) end
        end
    end
    option_menu:update(clock)
    if config.data_hz~=old_rate then next_data=clock end
    if config.hud_enabled~=old_enabled and config.hud_enabled~=false then
        hud_off_cleared=false;next_data=clock;frame_elapsed=1/config.hud_hz
    end
end
local function hub()
    local D=rawget(_G,'HD2Data')
    if D~=last_hub then
        release_rate();reset_context();last_hub=D;cached_build=nil;next_build=0;next_data=clock
    end
    if type(D)~='table' or not Core.version_ok(D.version,7005) then next_data=clock;hide('REQUIRES HD2 Data Hub 0.7.5');return nil end
    if Core.call(D.ready)~=true then next_data=clock;hide('WAIT HUB '..tostring(Core.call(D.state)));return nil end
    return D
end
local function sample(D)
    local mission=Core.call(D.mission)
    if type(mission)~='table' or mission.in_mission~=true then
        if type(mission)=='table' and mission.in_mission==false then tube.avatar=nil end
        hide('NO MISSION');return
    end
    local p=Core.call(D.player_ammo)
    if is_dead(p) then hide('AVATAR DEAD');return end
    local context=avatar_context(mission,p)
    local current_world=world()
    if not context then
        local live=Core.call(D.player)
        if is_dead(live) then hide('AVATAR DEAD');return end
        local live_context=avatar_context(mission,live)
        if not current_view or not live_context or live_context~=last_context
            or not current_world or current_world~=sample_world then
            hide('AVATAR UNAVAILABLE');return
        end
        missing_since=missing_since or clock
        if clock-missing_since>=AMMO_GRACE then hide('AMMO SNAPSHOT UNAVAILABLE');return end
        next_data=math.min(next_data,clock+.1)
        return
    end
    if context~=last_context then reset_context();last_context=context end
    missing_since=nil;sample_world=current_world
    if clock>=next_build or not cached_build then cached_build=Core.call(D.build);next_build=clock+5 end
    last_detail,detail_status=reader:read(p,clock,type(cached_build)=='table' and cached_build.build,context)
    local view=Core.snapshot(p,last_detail)
    if not view then hide('NO SNAPSHOT');return end
    local w=type(p.weapon)=='table' and p.weapon or {}
    if w.slot=='support' and (view.packfed or w.ammo_type==nil) then
        if rate_hub~=D or rate_hz~=config.data_hz then
            release_rate();Core.call(D.set_rate,'backpacks',config.data_hz,OWNER);rate_hub=D;rate_hz=config.data_hz
        end
        Core.backpack_reserve(view,p,Core.call(D.backpacks))
    elseif rate_hub then release_rate() end
    current_player,current_aim,current_view=p,Core.call(D.aim),view
    if config.diagnostics==1 and clock>=next_diagnostic then
        next_diagnostic=clock+10
        log('DATA entity='..tostring(w.entity)..' profile='..tostring(last_detail and last_detail.hash)
            ..' mode_status='..tostring(detail_status)..' ammo_type='..tostring(w.ammo_type)
            ..' rounds='..tostring(view.rounds)..' capacity='..tostring(w.capacity)..' reserve='..tostring(view.reserve)
            ..' direct_pack='..tostring(view.direct_backpack)..' heat='..tostring(view.heat_fraction)
            ..' fire='..tostring(view.fire and view.fire.value)..' hud_hz='..config.hud_hz..' data_hz='..config.data_hz)
    end
end
local function draw(D,dt)
    local api=gui()
    if api~=provider then drop_canvas() end
    if not api then log('REQUIRES MDL 3.6 (or 3.0.0-dev.70+) GUI api 1');return end
    if not canvas then
        canvas=api.canvas({layer=70,units='reference'})
        mode_canvas=api.canvas({layer=90,units='reference'})
        reload_canvas=api.canvas({layer=95,units='reference'})
        provider=api
        Render.reset_cache()
    end
    local E=rawget(_G,'stingray') or rawget(_G,'s3d') or {}
    if Core.call(E.Window and E.Window.show_cursor)==true then
        projection:forget_anchor();using_fallback=false;waist_restored_at=nil
        clear_all();visibility('MENU');return
    end
    local p,aim,view=current_player,current_aim,current_view
    if not view or not p or p.alive==false or p.life=='dead' then clear_all();return end
    local current_world=world()
    if current_world~=sample_world then
        next_data=clock;hide('WORLD CHANGED');return
    end
    -- Geometry follows Hub's already-cached pose at draw rate; ammo/mode sampling stays independent.
    local position=p.position
    local live=Core.call(D.player)
    if is_dead(live) then next_data=clock;hide('AVATAR DEAD');return end
    if type(live)=='table' then
        if live.entity~=p.entity or (live.peer and p.peer and live.peer~=p.peer) then
            next_data=clock;hide('AVATAR CHANGED');return
        end
        local live_position=live.position
        if type(live_position)=='table' and Core.number(live_position.x)
            and Core.number(live_position.y) and Core.number(live_position.z) then position=live_position end
    end
    if missing_since and (type(live)~='table' or clock-missing_since>=AMMO_GRACE) then
        hide('AMMO SNAPSHOT UNAVAILABLE');return
    end
    local state=avatar_state and avatar_state:read(current_world,last_context,position,clock) or 'foot'
    if state=='hellpod' or state=='mech' or state=='emplacement' then
        suspend(state=='hellpod' and 'IN HELLPOD' or (state=='mech' and 'IN EXOSUIT' or 'IN EMPLACEMENT'))
        return
    end
    aim=Core.call(D.aim) or aim
    local w=type(p.weapon)=='table' and p.weapon or {}
    view.mode=clockwork:update(last_context..'/'..tostring(w.entity),clock,view.fire,view.extra)
    view.mode_alpha=clockwork.alpha;Core.alerts(view,clock)
    local screen=canvas:screen()
    if not screen or not Core.number(screen.w) or not Core.number(screen.h) then hide('WAIT SCREEN');return end
    local first_person=pov:active(E,clock)
    local aiming=type(aim)=='table' and aim.aiming==true
    local screen_anchor=aiming or first_person
    local target,status
    if config.follow_motion==false then
        projection:forget_anchor();using_fallback=false;waist_restored_at=nil
        screen_anchor=false
        center_target.x,center_target.y=screen.w/2,screen.h/2
        target=center_target
    elseif screen_anchor then
        projection:forget_anchor();using_fallback=false;waist_restored_at=nil
        if first_person then
            -- POV relocates the camera after the game's aim snapshot; its reticle is screen-centred.
            center_target.x,center_target.y=screen.w/2,screen.h/2
            target=center_target
        else target=Core.reticle(aim,screen) end
    else
        if not current_world then hide('WORLD UNAVAILABLE');return end
        target,status=projection:project(p,aim,screen,clock,position)
        if not target then using_fallback=true end
        if using_fallback then
            -- Require a short stretch of good projections before switching back to the waist.
            if target and not status then waist_restored_at=waist_restored_at or clock
            else waist_restored_at=nil end
            if waist_restored_at and clock-waist_restored_at>=.12 then
                using_fallback=false;waist_restored_at=nil
            else
                screen_anchor=true
                center_target.x,center_target.y=screen.w/2,screen.h/2
                target=center_target
            end
        end
    end
    config.weapon=w.entity
    local pose=motion:update(target,position,screen_anchor,view.heat and nil or view.rounds,last_context,dt,screen,config)
    if not pose then clear_all();visibility('HIDDEN','ROLE ANCHOR '..tostring(status));return end
    if status and config.diagnostics==1 then log('HOLD ROLE ANCHOR; '..status) end
    if rawget(_G,'HD2Data')~=D or Core.call(D.ready)~=true then hide('HUB CHANGED');return end
    Render.crt(tube,pose,clock,last_context,current_world,config)
    Render.draw(canvas,view,pose,config.scale,config.opacity)
    Render.draw_mode(mode_canvas,view,pose,config.scale,config.opacity)
    Render.draw_reload(reload_canvas,view,pose,config.scale,config.opacity)
    if using_fallback then visibility('FALLBACK',status)
    elseif missing_since then visibility('HOLD','AMMO SNAPSHOT')
    else visibility('VISIBLE') end
end
local function update_step()
    if config.hud_enabled==false then
        if not hud_off_cleared then
            release_rate()
            clear_all()
            visibility('HIDDEN','HUD DISABLED')
            hud_off_cleared=true
        end
        return
    end
    hud_off_cleared=false
    local D=hub();if not D then return end
    -- Never burst to catch up after stalls: at most one sample and one draw per game frame.
    if clock+1e-6>=next_data then next_data=clock+1/config.data_hz;sample(D) end
    if frame_elapsed+1e-6>=1/config.hud_hz then
        local elapsed=last_draw_clock and clock-last_draw_clock or frame_elapsed
        last_draw_clock=clock
        frame_elapsed=math.max(0,frame_elapsed-1/config.hud_hz)
        if frame_elapsed>=1/config.hud_hz then frame_elapsed=frame_elapsed%(1/config.hud_hz) end
        draw(D,elapsed)
    end
end
function Mod.on_enable(ctx)
    for _,s in ipairs(Core.hud_options) do config[s.key]=s.default end
    option_menu=Core.option_menu(config,OWNER)
    tube={}
    release_rate();drop_canvas();reset_context();clock=0;last_status=nil;last_hub=nil;cached_build=nil
    next_data=0;next_build=0;next_diagnostic=0;next_log=0;last_draw_clock=nil;hud_off_cleared=false
    visibility_state=nil;visibility_logged={}
    local E=rawget(_G,'stingray') or rawget(_G,'s3d') or {}
    reader=Modes.new(E);projection=Projection.new(E);motion=Motion.new();avatar_state=AvatarState.new(E);clockwork=Core.mode_clock();pov=Core.pov_tracker()
    settings(ctx);active=true;frame_elapsed=1/config.hud_hz
    log('START '..Mod.version..'; MDL 3.6 / GUI 1 / Hub 0.7.5+; stable waist projection; POV companion support')
end
function Mod.on_update(ctx,dt)
    if not active then return end
    dt=Core.number(dt) and math.max(0,dt) or 1/60
    clock=clock+dt;frame_elapsed=frame_elapsed+dt;settings(nil)
    local ok,err=pcall(update_step)
    if not ok then drop_canvas();reset_context();visibility('HIDDEN','ERROR '..tostring(err)) end
end
function Mod.on_disable()
    active=false;release_rate();drop_canvas();reset_context();last_hub=nil;log('STOP')
end
function Mod.on_setting(ctx,key,value) if active then settings(ctx) end end
return Mod
