-- Bounded discovery of gameplay cameras and the exact local avatar.
local HFScene={}
function HFScene.new(E)
    local ffi_ok,ffi=pcall(require,'ffi');if not ffi_ok then ffi=nil end
    local self={};local A,W,U,C=E.Application or {},E.World or {},E.Unit or {},E.Camera or {}
    local AVATAR='content/fac_helldivers/cha_avatar/avatar_helldiver'
    local function xyz(v)
        if not v then return nil end
        local x,y,z=Core.call(E.Vector3 and E.Vector3.to_elements,v)
        if Core.number(x)and Core.number(y)and Core.number(z)then return{x=x,y=y,z=z}end
    end
    local function dist(a,b)return(a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
    local function named(unit,path,hash)
        local name=Core.call(U.debug_name,unit)
        return type(name)=='string'and(name==path or name:lower():find(hash,1,true)~=nil)
    end
    function self:reset()
        self.world=nil;self.world_time=nil;self.avatar=nil;self.camera=nil;self.camera_unit=nil
        self.units=nil;self.cursor=1;self.next_search=0;self.avatars={};self.best_avatar=nil
        self.cameras={};self.next_pick=0;self.first_person=false
    end
    self:reset()
    function self:position(p)
        if self.world~=Core.call(A.main_world)then self:reset();return nil end
        if self.best_avatar and Core.call(U.alive,self.best_avatar)==true then
            local root=xyz(Core.call(U.world_position,self.best_avatar,1));if root then return root end
        end
        local best,d=nil,.25
        for _,unit in ipairs(self.avatars)do if Core.call(U.alive,unit)==true then
            local q=xyz(Core.call(U.world_position,unit,1))
            if q and p.position then local distance=dist(q,p.position);if distance<d then best=q;d=distance;self.best_avatar=unit end end
        end end
        return best or p.position
    end
    local function head()
        local unit=self.best_avatar
        if unit and Core.call(U.alive,unit)==true and Core.call(U.has_node,unit,'head')==true then
            local node=Core.call(U.node,unit,'head')
            if Core.number(node)and node>=1 then return xyz(Core.call(U.world_position,unit,node))end
        end
    end
    local function basis(cam)
        local pos=xyz(Core.call(C.world_position,cam))
        local rotation=Core.call(C.world_rotation,cam)
        local forward=rotation and xyz(Core.call(E.Quaternion and E.Quaternion.forward,rotation))
        return pos,forward
    end
    function self:pick(p,now)
        local root=self:position(p);if not root then return end
        local h=head();local webbox=type(rawget(_G,'__webbox_first_person'))=='table'
        local best,score=nil,math.huge
        for _,r in ipairs(self.cameras)do if Core.call(U.alive,r.unit)==true then
            local cam=Core.call(U.camera,r.unit,r.slot);local pos,forward=basis(cam)
            if pos and forward then
                local depth=(root.x-pos.x)*forward.x+(root.y-pos.y)*forward.y+(root.z+.8-pos.z)*forward.z
                -- Original Webbox support: camera must be at this local head.
                local fp=webbox and h and dist(pos,h)<=.49 or false
                local distance=dist(pos,root)
                if(depth>.05 or fp)and distance<400 then
                    local q=distance+(fp and -1000 or 0)
                    if q<score then best={unit=r.unit,camera=cam,fp=fp};score=q end
                end
            end
        end end
        self.camera=best and best.camera;self.camera_unit=best and best.unit
        self.first_person=best and best.fp or false;self.next_pick=now+.25
    end
    function self:update(p,now)
        local world=Core.call(A.main_world);local wt=world and Core.call(W.time,world)
        if not world then self:reset();return false end
        if world~=self.world or(Core.number(wt)and self.world_time and wt<self.world_time)then self:reset();self.world=world end
        self.world_time=Core.number(wt)and wt or self.world_time
        if self.avatar~=p.entity then self.avatar=p.entity;self.best_avatar=nil;self.avatars={};self.next_search=0;self.next_pick=0 end
        if self.camera_unit and Core.call(U.alive,self.camera_unit)~=true then self.camera=nil;self.camera_unit=nil;self.next_search=0 end
        if not self.units and now>=self.next_search and(not self.camera or not self.best_avatar)then
            self.next_search=now+.5;self.units=Core.call(W.units,world);self.cursor=1
            self.pending_avatars={};self.pending_cameras={}
        end
        if type(self.units)=='table'then
            local last=math.min(#self.units,self.cursor+199)
            for i=self.cursor,last do local unit=self.units[i]
                if Core.call(U.alive,unit)==true then
                    if named(unit,AVATAR,'4d1c334d294dfa97')then
                        self.pending_avatars[#self.pending_avatars+1]=unit
                        if ffi and p.unit then
                            local ok,id=pcall(function()return math.floor(tonumber(ffi.cast('uintptr_t',unit))/4)end)
                            if ok and id==p.unit then self.best_avatar=unit end
                        end
                    end
                    if named(unit,'core/units/camera','465f4895f3dc98d1')then
                        local count=Core.call(U.num_cameras,unit)
                        if Core.number(count)then for slot=1,math.min(count,4)do
                            if #self.pending_cameras<64 then self.pending_cameras[#self.pending_cameras+1]={unit=unit,slot=slot}end
                        end end
                    end
                end
            end
            self.cursor=last+1
            if last>=#self.units then
                self.avatars=self.pending_avatars;self.cameras=self.pending_cameras;self.units=nil;self.next_pick=0
            end
        end
        if now>=self.next_pick then self:pick(p,now)end
        return true
    end
    function self:project(p,screen)
        if self.world~=Core.call(A.main_world)then self:reset();return nil,'world-changed'end
        if not self.camera or Core.call(U.alive,self.camera_unit)~=true then return nil,'waiting-gameplay-camera'end
        local pos=self:position(p);if not pos then return nil,'waiting-position'end
        local camera_pos,forward=basis(self.camera)
        if not camera_pos or not forward then return nil,'waiting-camera-basis'end
        local z=pos.z+.8
        if(pos.x-camera_pos.x)*forward.x+(pos.y-camera_pos.y)*forward.y+(z-camera_pos.z)*forward.z<=.05 then
            self.next_pick=0;return nil,'anchor-behind-camera'
        end
        local ok,v=pcall(function()return E.Vector3(pos.x,pos.y,z)end)
        if not ok then return nil,'vector-unavailable'end
        local projected=xyz(Core.call(C.world_to_screen,self.camera,v))
        if not projected then return nil,'projection-unavailable'end
        local scale=screen.scale or 1
        return{x=projected.x/scale,y=screen.h-projected.y/scale}
    end
    return self
end
