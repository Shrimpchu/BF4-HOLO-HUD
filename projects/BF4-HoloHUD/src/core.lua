-- Shared pure logic; no game calls and no screen text.
local Core = {}
function Core.number(v)
    return type(v)=='number' and v==v and math.abs(v)<1e9
end
function Core.count(v)
    if Core.number(v) and v>=0 then return math.floor(v+.5) end
end
function Core.clamp(v,a,b) return math.max(a,math.min(b,v)) end
function Core.call(fn,...)
    if type(fn)~='function' then return nil end
    local ok,a,b,c=pcall(fn,...)
    if ok then return a,b,c end
end
function Core.version_ok(v,minimum)
    local a,b,c=tostring(v or ''):match('(%d+)%.(%d+)%.(%d+)')
    if not a then return false end
    local n=tonumber(a)*1000000+tonumber(b)*1000+tonumber(c)
    return n>=minimum
end

-- Consume the POV companion's actual camera state, not its saved enabled preference.
-- Stale state after an unload must never lock the HUD into its first-person layout.
function Core.pov_tracker()
    local s={}
    function s:reset() self.bridge=nil;self.frame=nil;self.changed=nil end
    function s:active(engine,now)
        local b=type(engine)=='table' and engine.HelldiverPOVHUD or nil
        if type(b)~='table' then b=rawget(_G,'HelldiverPOVHUD') end
        if type(b)~='table' or b.api~=1 or b.owner~='helldiver_pov' or not Core.number(b.frame) then
            self:reset();return false
        end
        if b~=self.bridge or b.frame~=self.frame then self.bridge=b;self.frame=b.frame;self.changed=now end
        return b.active==true and self.changed~=nil and now-self.changed<=.75
    end
    s:reset();return s
end

-- The selection is a category, not an automatic change of the weapon setting.
function Core.mode_clock()
    local s={}
    function s:reset() self.key=nil;self.signature=nil;self.start=nil;self.page=1;self.alpha=1 end
    s:reset()
    function s:update(key,now,fire,extra)
        local both=fire~=nil and extra~=nil
        local fs=fire and (fire.kind..':'..tostring(fire.value)) or ''
        local es=extra and (extra.kind..':'..tostring(extra.value)) or ''
        if self.key~=key or not self.start or now<self.start then
            self.key=key;self.start=now;self.page=fire and 1 or 2
        elseif self.fs~=fs or self.es~=es then
            self.page=(self.es~=es and extra) and 2 or (fire and 1 or 2)
            self.start=now
        end
        self.fs,self.es=fs,es
        local page=self.page
        local elapsed=math.max(0,now-self.start)
        local phase=elapsed%3
        if both and math.floor(elapsed/3)%2==1 then page=3-page end
        self.alpha=1
        if both then
            -- 250 ms fade-out before each boundary, 250 ms fade-in after it.
            local edge=math.min(phase/.25,(3-phase)/.25,1)
            self.alpha=.5-.5*math.cos(math.pi*Core.clamp(edge,0,1))
        end
        if not both then return fire or extra end
        return page==1 and fire or extra
    end
    return s
end

function Core.snapshot(p,detail)
    if type(p)~='table' or p.alive==false or p.life=='dead' then return nil end
    local result={health=Core.number(p.health_frac) and math.floor(Core.clamp(p.health_frac,0,1)*100+.5),
        grenades=Core.count(p.grenades),stims=Core.count(p.stims),player=p.entity}
    if not result.health and Core.number(p.health) and Core.number(p.health_max) and p.health_max>0 then
        result.health=math.floor(Core.clamp(p.health/p.health_max,0,1)*100+.5)
    end
    local w=p.weapon
    if type(w)~='table' or not w.entity then return result end
    result.weapon=w.entity;result.reloading=type(w.reload)=='table' and w.reload.active==true
    local packfed=w.backpack_fed==true or (detail and detail.packfed==true)
    result.packfed=packfed
    if w.ammo_type=='heat' then
        local h=w.heat
        if type(h)=='table' then
            local fraction=h.frac
            local maximum=Core.number(h.max) and h.max>0 and h.max or w.capacity
            if not Core.number(fraction) and Core.number(h.value) and Core.number(maximum) and maximum>0 then fraction=h.value/maximum end
            result.rounds=Core.number(fraction) and math.floor(Core.clamp(fraction,0,1)*100+.5) or nil
            result.reserve=Core.count(h.sinks);result.heat=true
            result.heat_fraction=Core.number(fraction) and Core.clamp(fraction,0,1) or nil
        end
    elseif w.ammo_type=='magazine' or w.ammo_type=='rounds' then
        result.rounds=Core.count(w.rounds)
        result.ammo_capacity=Core.number(w.capacity) and w.capacity>0 and w.capacity or nil
        if Core.number(w.capacity) and w.capacity>0 and result.rounds then
            result.ammo_fraction=Core.clamp(result.rounds/w.capacity,0,1)
        end
        if packfed then
            -- The correlated backpack count must not be added a second time.
            -- mags_backpack is the weapon-correlated count, not any nearby pack.
            result.reserve=Core.count(w.mags_backpack)
            -- Missing backpack-specific data is unknown, not the aggregate mags.
        elseif w.ammo_type=='magazine' then
            local mags,capacity=Core.count(w.mags),Core.count(w.capacity)
            if mags==0 then result.reserve=0
            elseif mags and capacity and capacity>0 then result.reserve=mags*capacity end
        else
            result.reserve=Core.count(w.mags)
        end
        result.magazines=w.ammo_type=='magazine'
    end
    if detail and detail.alternate then
        -- The base weapon snapshot describes the parent rifle, not its active underbarrel.
        -- Missing verified child data stays unknown; never display the parent's pool here.
        local a=detail.ammo or {}
        result.rounds=a.rounds;result.reserve=a.reserve;result.heat=false;result.packfed=false
        result.ammo_fraction=nil
        result.ammo_capacity=Core.number(a.capacity) and a.capacity>0 and a.capacity or nil
        if Core.number(a.rounds) and Core.number(a.capacity) and a.capacity>0 then
            result.ammo_fraction=Core.clamp(a.rounds/a.capacity,0,1)
        end
    end
    if detail then result.fire=detail.fire;result.extra=detail.extra end
    return result
end

function Core.alerts(v,now)
    v.health_red=Core.number(v.health) and v.health<50
    if v.heat then
        v.ammo_low=Core.number(v.heat_fraction) and v.heat_fraction>=.66
        v.ammo_red=Core.number(v.heat_fraction) and v.heat_fraction>=.90
    else
        v.ammo_low=Core.number(v.ammo_fraction) and v.ammo_fraction<.33
        local capacity=v.ammo_capacity
        local rounds=Core.number(v.rounds) and v.rounds>=0 and v.rounds or nil
        if capacity==1 then
            v.ammo_red=rounds==0
        else
            v.ammo_red=rounds==0 or (Core.number(v.ammo_fraction) and v.ammo_fraction<=.10)
                or (Core.number(capacity) and capacity>1 and capacity<=11 and rounds~=nil and rounds<=2)
        end
    end
    -- Smooth periodic fade with zero slope at both the bright and dark endpoints.
    v.blink_alpha=.5+.5*math.cos(2*math.pi*(now or 0))
    v.blink_on=v.blink_alpha>.5
    v.reload_prompt=v.ammo_low and not v.heat and not v.reloading
    return v
end

-- Consume only a provider-confirmed owned backpack snapshot.
function Core.backpack_reserve(v,p,packs)
    local w=type(p.weapon)=='table' and p.weapon or {}
    if w.slot~='support' then return end
    local inv=p.loadout and p.loadout.support
    local connected=w.ammo_type==nil and w.category==3 and p.weapons and p.weapons.support==w.entity
        and type(inv)=='table' and inv.entity==w.entity and inv.held==true and inv.ammo_type==nil and inv.rounds==nil
    if not connected and not v.packfed then return end
    if not connected and v.reserve~=nil then v.reserve_source='weapon-backpack';return end
    local match,count=nil,0
    for _,r in pairs(type(packs)=='table' and packs or {}) do
        local b=type(r)=='table' and r.backpack
        if type(b)=='table' and r.is_local==true and r.peer==p.peer and not r.error
            and b.owned==true and b.type=='deposit' and p.backpack and b.entity==p.backpack.entity then
            match=b;count=count+1
        end
    end
    if count~=1 then return end
    local n=Core.count(match.count)
    if n==nil then n=Core.count(p.backpack.count) end
    if n==nil then return end
    v.reserve=n;v.reserve_source='equipped-backpack'
    if connected then
        v.rounds=n;v.reserve=nil;v.magazines=false;v.direct_backpack=true;v.ammo_in_reserve=nil
        v.ammo_capacity=Core.number(match.max) and match.max>0 and match.max or nil
        if Core.number(match.max) and match.max>0 then v.ammo_fraction=Core.clamp(n/match.max,0,1) end
    end
end

local reticle_out={x=0,y=0}
function Core.reticle(aim,screen)
    local s=type(aim)=='table' and aim.screen
    local factor=screen.pixel_h and screen.pixel_h/screen.h or screen.scale or 1
    if type(s)=='table' and Core.number(s.x) and Core.number(s.y) and factor>0 then
        reticle_out.x,reticle_out.y=s.x/factor,s.y/factor
        return reticle_out
    end
    reticle_out.x,reticle_out.y=screen.w/2,screen.h/2
    return reticle_out
end

Core.hud_options={
    {key='hud_enabled',id='bf4.holo-hud.hud_enabled',label='启用 HUD（性能测试开关）',default=true},
    {key='scale',id='bf4.holo-hud.scale',label='HUD 大小倍率',default=1,min=.5,max=2,step=.05},
    {key='offset_x',id='bf4.holo-hud.offset_x',label='腰侧水平偏移（右为正）',default=180,min=-500,max=500,step=5},
    {key='offset_y',id='bf4.holo-hud.offset_y',label='腰侧垂直偏移（下为正）',default=-110,min=-500,max=500,step=5},
    {key='aim_offset_x',id='bf4.holo-hud.aim_offset_x',label='瞄准水平偏移（右为正）',default=110,min=-500,max=500,step=5},
    {key='aim_offset_y',id='bf4.holo-hud.aim_offset_y',label='瞄准垂直偏移（下为正）',default=55,min=-500,max=500,step=5},
    {key='hud_hz',id='bf4.holo-hud.hud_hz',label='HUD 绘制频率（Hz）',default=30,min=10,max=120,step=5},
    {key='data_hz',id='bf4.holo-hud.data_hz',label='数据更新频率（Hz）',default=10,min=1,max=60,step=1},
    {key='follow_motion',id='bf4.holo-hud.follow_motion',label='动态跟随角色',default=true},
    {key='scan_enabled',id='bf4.holo-hud.scan_enabled',label='文字扫描',default=true},
    {key='scan_speed',id='bf4.holo-hud.scan_speed',label='文字扫描速度（倍率）',default=1,min=.25,max=4,step=.25},
    {key='raster_enabled',id='bf4.holo-hud.raster_enabled',label='背景横纹',default=true},
    {key='raster_count',id='bf4.holo-hud.raster_count',label='背景横纹数量',default=21,min=1,max=40,step=1},
}
function Core.option_value(spec,v)
    if not spec.step then
        if type(v)=='boolean' then return v end
    elseif Core.number(v) then
        local ticks=math.floor((Core.clamp(v,spec.min,spec.max)-spec.min)/spec.step+.5)
        return Core.clamp(spec.min+ticks*spec.step,spec.min,spec.max)
    end
end
-- Read the public menu's in-memory values. A bounded poll avoids retaining
-- callbacks from older addon instances after a live disable / reload.
function Core.option_menu(config,group)
    local self={next_poll=0,registered=false}
    function self:update(now)
        local api=rawget(_G,'ModOptionsMenu')
        if self.api~=api then self.api=api;self.next_poll=0;self.registered=false end
        if type(api)~='table' or type(api.get)~='function' or type(api.register_option)~='function' then return end
        if now<self.next_poll then return end
        local complete=true
        for _,s in ipairs(Core.hud_options) do
            local id=s.id or ('bf4.holo-hud.'..s.key)
            local value=Core.call(api.get,id)
            if value==nil and not self.registered then
                Core.call(api.register_option,id,{type=s.step and 'slider' or 'toggle',label=s.label,
                    mod='BF4 Holo HUD',mod_id=group,min=s.min,max=s.max,step=s.step,default=config[s.key]})
                value=Core.call(api.get,id)
            end
            value=Core.option_value(s,value)
            if value~=nil then config[s.key]=value else complete=false end
        end
        self.registered=complete;self.next_poll=now+(complete and .15 or 1)
    end
    return self
end
