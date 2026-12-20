local Motion={}
function Motion.new()
    local self={prev_pos={x=0,y=0,z=0},out_pose={x=0,y=0,depth=.15}}
    function self:reset()
        self.x=nil;self.y=nil;self.yaw=0;self.has_prev=false;self.phase=0;self.kick=0;self.context=nil
        self.speed=0;self.rounds=nil;self.weapon=nil
    end
    self:reset()
    function self:update(target,position,aim,rounds,key,dt,screen,settings)
        if settings and settings.follow_motion==false then
            if self.context~=key then self:reset();self.context=key end
            self.speed=0;self.kick=0;self.yaw=0;self.rounds=rounds;self.weapon=settings.weapon;self.has_prev=false
            local scale=settings.scale or 1
            local tx=(target and target.x or screen.w/2)+(settings.offset_x or 180)
            local ty=(target and target.y or screen.h/2)+(settings.offset_y or -110)
            tx=Core.clamp(tx,24,math.max(24,screen.w-Render.width*scale-24))
            ty=Core.clamp(ty,24+25*scale,math.max(24+25*scale,screen.h-Render.height*scale-24))
            self.x,self.y=tx,ty
            local out=self.out_pose;out.x,out.y,out.depth=tx,ty,.15
            return out,true
        end
        if not target and not aim then self:reset();return nil,false end
        dt=Core.clamp(Core.number(dt) and dt or 1/60,0,.1)
        if self.context~=key then self:reset();self.context=key end
        local speed=0
        if position and self.has_prev and dt>0 then
            local dx,dy=position.x-self.prev_pos.x,position.y-self.prev_pos.y
            speed=math.sqrt(dx*dx+dy*dy)/dt
            if dx*dx+dy*dy>math.max(2.5,25*dt)^2 then
                self.x=nil;self.y=nil;self.speed=0;speed=0 -- teleport/reinforcement
            end
        end
        if position then
            self.prev_pos.x,self.prev_pos.y,self.prev_pos.z=position.x,position.y,position.z
            self.has_prev=true
        else
            self.has_prev=false
        end
        -- Cached movement arrives in steps. Filter the sway speed independently of the anchor.
        self.speed=self.speed+(math.min(speed,10)-self.speed)*(1-math.exp(-14*dt))
        local sway=(settings.sway or 1)*(aim and .3 or 1)
        self.phase=self.phase+self.speed*dt*2.3
        if rounds and self.rounds and rounds<self.rounds and self.weapon==settings.weapon then self.kick=math.min(5,self.kick+1.8) end
        self.rounds=rounds;self.weapon=settings.weapon;self.kick=self.kick*math.exp(-16*dt)
        local amplitude=math.min(self.speed/4,1)*2.2*sway
        local scale=settings.scale or 1
        local tx=aim and ((target and target.x or screen.w/2)+(settings.aim_offset_x or 110)) or target.x+(settings.offset_x or 180)
        local ty=aim and ((target and target.y or screen.h/2)+(settings.aim_offset_y or 55)) or target.y+(settings.offset_y or -110)
        tx=tx+math.sin(self.phase)*amplitude
        ty=ty+math.cos(self.phase*2)*amplitude*.5-self.kick*sway
        -- Only the aiming layout is screen-anchored; hip-fire attachment stays unchanged.
        if aim then
            tx=Core.clamp(tx,24,math.max(24,screen.w-Render.width*scale-24))
            ty=Core.clamp(ty,24+25*scale,math.max(24+25*scale,screen.h-Render.height*scale-24))
        end
        if not self.x or math.abs(tx-self.x)+math.abs(ty-self.y)>screen.h*.5 then self.x,self.y=tx,ty end
        local lag=Core.clamp((tx-self.x)*.0008,-.045,.045)*sway
        self.x,self.y=tx,ty
        self.yaw=self.yaw+(lag-self.yaw)*(1-math.exp(-10*dt))
        -- Horizontal perspective only. Never roll or shear the vertical sides.
        local out=self.out_pose;out.x,out.y,out.depth=self.x,self.y,.15+self.yaw*1.2
        return out,target~=nil
    end
    return self
end

local function read_vec_fields(v) return v.x,v.y,v.z end
local function read_anim_layers(fn,u)
    local _,_,_,_,_,_,_,_,_,l9,_,_,_,_,l14=fn(u)
    return l9,l14
end

local Projection={}
function Projection.new(E)
    local HOLD_SECONDS=.18
    local self={out_pt={x=0,y=0,at=0}}
    local A,W,U,C=E.Application or {},E.World or {},E.Unit or {},E.Camera or {}
    local vec_to_el=type(E.Vector3)=='table' and E.Vector3.to_elements or nil
    local function xyz(v)
        if v==nil then return nil end
        if type(v)=='table' then
            local x,y,z=v.x,v.y,v.z
            if Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
        elseif vec_to_el then
            local ok,x,y,z=pcall(vec_to_el,v)
            if ok and Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
        end
        local ok,x,y,z=pcall(read_vec_fields,v)
        if ok and Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
    end
    local function position_valid(p)
        return type(p)=='table' and Core.number(p.x) and Core.number(p.y) and Core.number(p.z)
    end
    function self:forget_anchor()
        self.last=nil;self.pending=nil
    end
    function self:reset()
        self.next_search=0;self.next_check=0;self.world=nil;self.camera=nil;self.unit=nil
        self.width=nil;self.height=nil;self.factor=nil
        self:forget_anchor()
    end
    self:reset()
    local function camera_distance(camera,unit,reference)
        if not position_valid(reference) then return nil end
        local x,y,z=xyz(Core.call(C.world_position,camera))
        if not Core.number(x) or not Core.number(y) or not Core.number(z) then
            x,y,z=xyz(Core.call(U.world_position,unit,1))
        end
        if Core.number(x) and Core.number(y) and Core.number(z) then
            return (x-reference.x)^2+(y-reference.y)^2+(z-reference.z)^2
        end
    end
    local function project(camera,vector,screen,factor)
        local x,y,depth=xyz(Core.call(C.world_to_screen,camera,vector))
        if not Core.number(x) or not Core.number(y) then return nil,'projection-result-unreadable' end
        if not Core.number(depth) or depth<=0 then return nil,'anchor-behind-camera' end
        -- Physical pixels, bottom-up, to the canvas's top-down reference coordinates.
        return {x=x/factor,y=screen.h-y/factor}
    end
    function self:hold(clock,reason)
        if self.last and clock-self.last.at<=HOLD_SECONDS then return self.last,reason end
        self:forget_anchor()
        return nil,reason
    end
    function self:project(player,aim,screen,clock,live_position)
        local world=Core.call(A.main_world)
        if not world then self:reset();return nil,'no-world' end
        if self.world~=world then self:reset();self.world=world end
        local factor=screen.pixel_h and screen.pixel_h/screen.h or screen.scale or 1
        if not Core.number(factor) or factor<=0 then self:forget_anchor();return nil,'invalid-screen-scale' end
        if self.width~=screen.w or self.height~=screen.h or self.factor~=factor then
            self:forget_anchor();self.width=screen.w;self.height=screen.h;self.factor=factor
        end
        local pos=position_valid(live_position) and live_position or player.position
        if not position_valid(pos) then self.pending=nil;return self:hold(clock,'no-player-position') end
        local ok,vector=pcall(E.Vector3,pos.x,pos.y,pos.z+.8)
        if not ok or not vector then self.pending=nil;return self:hold(clock,'vector-construction-failed') end
        local reference=type(aim)=='table' and aim.camera
        local point,status
        if self.camera and Core.call(U.alive,self.unit)~=false then
            point,status=project(self.camera,vector,screen,factor)
        end
        -- Prefer the existing camera when it still agrees with the game view.
        -- A transient Hub pose mismatch must not clear an otherwise valid projection.
        if clock>=self.next_search and (not point or clock>=self.next_check) then
            self.next_check=clock+.25
            local distance=point and camera_distance(self.camera,self.unit,reference)
            if not point or (distance and distance>=4) then
                self.next_search=clock+.15
                local units=Core.call(W.units_by_resource,world,'core/units/camera')
                local best=4
                local tested_camera=self.camera
                local tested_point=point
                local count=0
                for _,unit in pairs(type(units)=='table' and units or {}) do
                    count=count+1;if count>32 then break end
                    local camera=Core.call(U.alive,unit)~=false and Core.call(U.camera,unit,1)
                    if camera then
                        local candidate_distance=camera_distance(camera,unit,reference)
                        if candidate_distance and candidate_distance<best then
                            local candidate,why
                            if camera==tested_camera then candidate=tested_point
                            else candidate,why=project(camera,vector,screen,factor) end
                            if candidate then
                                point=candidate;best=candidate_distance;self.camera=camera;self.unit=unit
                            else status=status or why end
                        end
                    end
                end
            end
        end
        if not point then self.pending=nil;return self:hold(clock,status or 'no-matching-camera') end
        -- A single extreme projection can precede a behind-camera result near terrain.
        -- Confirm a large move on the next draw, while ordinary tracking stays immediate.
        if self.last and clock-self.last.at<=HOLD_SECONDS
            and math.abs(point.x-self.last.x)+math.abs(point.y-self.last.y)>screen.h*.2 then
            local pending=self.pending
            if not pending or math.abs(point.x-pending.x)+math.abs(point.y-pending.y)>screen.h*.12 then
                self.pending=point
                return self.last,'projection-jump'
            end
        end
        self.pending=nil;point.at=clock;self.last=point
        return point
    end
    return self
end

local AvatarState={}
function AvatarState.new(E)
    local RESOURCE='content/fac_helldivers/cha_avatar/avatar_helldiver'
    local MECH={[25]=true,[26]=true}
    local EMPLACEMENT={[21]=true,[22]=true,[23]=true,[27]=true,[86]=true,[87]=true,[88]=true}
    local W,U=E.World or {},E.Unit or {}
    local vec_to_el=type(E.Vector3)=='table' and E.Vector3.to_elements or nil
    local function xyz(v)
        if v==nil then return nil end
        if type(v)=='table' then
            local x,y,z=v.x,v.y,v.z
            if Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
        elseif vec_to_el then
            local ok,x,y,z=pcall(vec_to_el,v)
            if ok and Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
        end
        local ok,x,y,z=pcall(read_vec_fields,v)
        if ok and Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
    end
    local function position_valid(p)
        return type(p)=='table' and Core.number(p.x) and Core.number(p.y) and Core.number(p.z)
    end
    local self={}
    function self:reset()
        self.world=nil;self.context=nil;self.unit=nil;self.next_scan=0;self.next_read=0
        self.last_state='foot';self.failed=false
    end
    self:reset()
    local function find_unit(world,pos)
        local units=Core.call(W.units_by_resource,world,RESOURCE)
        local best_u,best_d=nil,2.25
        for _,u in pairs(type(units)=='table' and units or {}) do
            if Core.call(U.alive,u)~=false
                and (type(U.has_animation_state_machine)~='function' or Core.call(U.has_animation_state_machine,u)~=false) then
                local x,y,z=xyz(Core.call(U.world_position,u,1))
                if Core.number(x) and Core.number(y) and Core.number(z) then
                    local h2=(x-pos.x)^2+(y-pos.y)^2
                    local dz=math.abs(z-pos.z)
                    if h2<=best_d and dz<=6 then
                        best_d=h2;best_u=u
                    end
                end
            end
        end
        return best_u
    end
    function self:read(world,context,pos,clock)
        if self.failed or type(U.animation_get_state)~='function' or not world or not position_valid(pos) then
            return 'foot'
        end
        if self.world~=world or self.context~=context then
            self.world=world;self.context=context;self.unit=nil;self.next_scan=0;self.next_read=0;self.last_state='foot'
        end
        -- Throttle animation state machine polling to 10 Hz instead of hud_hz (60-120 Hz).
        if clock<self.next_read then return self.last_state end
        self.next_read=clock+.10
        local u=self.unit
        if u then
            if Core.call(U.alive,u)==false then
                u=nil
            else
                local x,y,z=xyz(Core.call(U.world_position,u,1))
                if not Core.number(x) or not Core.number(y) or not Core.number(z)
                    or (x-pos.x)^2+(y-pos.y)^2>9 or math.abs(z-pos.z)>12 then
                    u=nil
                end
            end
            self.unit=u
        end
        if not u and clock>=self.next_scan then
            self.next_scan=clock+.25
            u=find_unit(world,pos)
            self.unit=u
        end
        if not u then self.last_state='foot';return 'foot' end
        local ok,l9,l14=pcall(read_anim_layers,U.animation_get_state,u)
        if not ok then self.failed=true;self.last_state='foot';return 'foot' end
        local res='foot'
        if l14==17 or l9==299 then res='hellpod'
        elseif MECH[l14] then res='mech'
        elseif EMPLACEMENT[l14] then res='emplacement' end
        self.last_state=res
        return res
    end
    return self
end
