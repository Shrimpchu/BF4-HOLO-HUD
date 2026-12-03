local Motion={}
function Motion.new()
    local self={}
    function self:reset() self.x=nil;self.y=nil;self.yaw=0;self.previous=nil;self.phase=0;self.kick=0;self.context=nil end
    self:reset()
    function self:update(target,position,aim,rounds,key,dt,screen,settings)
        if not target and not aim then self:reset();return nil,false end
        dt=Core.clamp(Core.number(dt) and dt or 1/60,0,.1)
        if self.context~=key then self:reset();self.context=key end
        local speed=0
        if position and self.previous and dt>0 then
            local dx,dy=position.x-self.previous.x,position.y-self.previous.y
            speed=math.sqrt(dx*dx+dy*dy)/dt
            if speed>25 then self.x=nil;self.y=nil;speed=0 end -- teleport/reinforcement
        end
        if position then self.previous={x=position.x,y=position.y,z=position.z} else self.previous=nil end
        local sway=(settings.sway or 1)*(aim and .3 or 1)
        self.phase=self.phase+math.min(speed,10)*dt*2.3
        if rounds and self.rounds and rounds<self.rounds and self.weapon==settings.weapon then self.kick=math.min(5,self.kick+1.8) end
        self.rounds=rounds;self.weapon=settings.weapon;self.kick=self.kick*math.exp(-16*dt)
        local amplitude=math.min(speed/4,1)*2.2*sway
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
        return {x=self.x,y=self.y,depth=.15+self.yaw*1.2},target~=nil
    end
    return self
end

local Projection={}
function Projection.new(E)
    local self={next_search=0,world=nil,camera=nil}
    local A,W,U,C=E.Application or {},E.World or {},E.Unit or {},E.Camera or {}
    local function xyz(v)
        if v==nil then return nil end
        local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
        if ok and Core.number(x) and Core.number(y) and Core.number(z) then return x,y,z end
        if type(E.Vector3)=='table' then return Core.call(E.Vector3.to_elements,v) end
    end
    function self:reset() self.next_search=0;self.world=nil;self.camera=nil end
    function self:project(player,aim,screen,clock)
        local world=Core.call(A.main_world)
        if not world then self:reset();return nil,'no-world' end
        if self.world~=world then self:reset();self.world=world end
        if clock>=self.next_search then
            self.next_search=clock+.5;self.camera=nil
            local units=Core.call(W.units_by_resource,world,'core/units/camera')
            local nearest,best=nil,math.huge
            local count=0
            for _,unit in pairs(type(units)=='table' and units or {}) do
                count=count+1;if count>32 then break end
                local cam=Core.call(U.camera,unit,1)
                local pos=Core.call(U.world_position,unit,1)
                local x,y,z=xyz(pos)
                local ap=type(aim)=='table' and aim.camera
                if cam and x and type(ap)=='table' and Core.number(ap.x) and Core.number(ap.y) and Core.number(ap.z) then
                    local distance=(x-ap.x)^2+(y-ap.y)^2+(z-ap.z)^2
                    if distance<best then best=distance;nearest=cam end
                end
            end
            if best<4 then self.camera=nearest end -- don't project through an unrelated scene camera
        end
        if not self.camera then return nil,'no-matching-camera' end
        local pos=player.position
        if type(pos)~='table' or not (Core.number(pos.x) and Core.number(pos.y) and Core.number(pos.z)) then return nil,'no-player-position' end
        -- Vector3 may be a callable table (with to_elements), not a Lua function.
        local ok,vector=pcall(function() return E.Vector3(pos.x,pos.y,pos.z+.8) end)
        if not ok or not vector then return nil,'vector-construction-failed' end
        local projected=Core.call(C.world_to_screen,self.camera,vector)
        local x,y,depth=xyz(projected)
        if not x or not y then return nil,'projection-result-unreadable' end
        if not depth or depth<=0 then return nil,'anchor-behind-camera' end
        -- Stingray world_to_screen uses physical pixels; GUI reference units use 1080 high.
        local factor=screen.pixel_h and screen.pixel_h/screen.h or screen.scale or 1
        if factor<=0 then return nil,'invalid-screen-scale' end
        -- Engine projection is bottom-up; the GUI canvas is top-down.
        return {x=x/factor,y=screen.h-y/factor}
    end
    return self
end
