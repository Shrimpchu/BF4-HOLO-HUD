local HFPanel={}
function HFPanel.new(E,settings,config)
    local self={open=false,row=1,held={},repeat_at=0,canvas=HFCanvas.new(E,120,8000),dirty=true,next_draw=0}
    local labels={'SIZE','HIP X','HIP Y','AIM X','AIM Y','HUD HZ','DATA HZ','TEXT SCAN','SCAN SPEED','BG LINES','LINE COUNT'}
    local width,height=446,92+31*#labels
    local track,span=160,165
    local function origin(s) return math.max(0,(s.w-width)/2),math.max(0,(s.h-height)/2) end
    local function pointer()
        local m=E.Mouse
        if not m then return end
        if self.mouse_axis==nil then
            self.mouse_axis=Core.call(m.axis_id,'mouse') or false
            self.mouse_left=Core.call(m.button_id,'left') or false
        end
        if not self.mouse_axis or not self.mouse_left then return end
        local screen=self.canvas:screen()
        if not screen then return end
        local pos=Core.call(m.axis,self.mouse_axis)
        local dx,dy=Core.call(E.Vector3.to_elements,pos)
        if not Core.number(dx) or not Core.number(dy) then return end
        local x,y=origin(screen)
        self.mx=Core.clamp((self.mx or x+track+span/2)+dx/screen.scale,x,x+width)
        self.my=Core.clamp((self.my or y+68)-dy/screen.scale,y,y+height)
        local button=Core.call(m.button,self.mouse_left)
        local down=button==true or (Core.number(button) and button>.5)
        if down and not self.mouse_down then
            local row=math.floor((self.my-y-53)/31)+1
            if settings.specs[row] and self.mx>=x+track-6 and self.mx<=x+track+span+6 then
                self.row=row
                local s=settings.specs[row]
                if s.step then self.drag=row else settings:set(s.key,not config[s.key]) end
            end
        end
        if down and self.drag then
            local s=settings.specs[self.drag]
            settings:set(s.key,s.min+(s.max-s.min)*Core.clamp((self.mx-x-track)/span,0,1))
        else self.drag=nil end
        if down or self.mouse_down or dx~=0 or dy~=0 then self.dirty=true end
        self.mouse_down=down
    end
    local keys,next_keys={},0
    local aliases={up={'up','cursor up'},down={'down','cursor down'},left={'left','cursor left'},right={'right','cursor right'},f4={'f4'}}
    local function refresh(now)
        if keys.f4~=nil and keys.up~=nil and keys.down~=nil and keys.left~=nil and keys.right~=nil then return end
        if now<next_keys then return end;next_keys=now+2
        local K=E.Keyboard or {};local by={}
        local count=Core.call(K.num_buttons)
        if Core.number(count)and count>=0 and count<=512 then
            for i=0,count-1 do local name=Core.call(K.button_name,i)
                if type(name)=='string'then by[name:lower()]=i end
            end
        end
        for name,list in pairs(aliases)do if keys[name]==nil then
            for _,alias in ipairs(list)do
                local id=by[alias]
                if id==nil then id=Core.call(K.button_index,alias)end
                if id==nil then id=Core.call(K.button_id,alias)end
                if id==nil then id=Core.call(K.button_id,alias:upper())end
                if Core.number(id)and id>=0 then
                    local actual=Core.call(K.button_name,id)
                    if actual==nil or(type(actual)=='string'and actual:lower()==alias)then keys[name]=id;break end
                end
            end
        end end
    end
    local function key(name)
        local index=keys[name]
        if index==nil then return false end
        local v=Core.call(E.Keyboard and E.Keyboard.button,index)
        return v==true or (Core.number(v) and v>.5)
    end
    function self:update(now)
        refresh(now)
        local window=Core.call(E.Window and E.Window.get_main_window)
        if window and Core.call(E.Window and E.Window.has_focus,window)==false then self.held={};self.drag=nil;return end
        local current={f4=key('f4'),up=key('up'),down=key('down'),left=key('left'),right=key('right')}
        if current.f4 and not self.held.f4 then
            self.open=not self.open;self.dirty=true
            self.mouse_down=true;self.drag=nil
            if not self.open then settings:save() end
        end
        if self.open then
            pointer()
            if current.up and not self.held.up then self.row=(self.row-2)%#labels+1;self.dirty=true end
            if current.down and not self.held.down then self.row=self.row%#labels+1;self.dirty=true end
            local direction=current.right and 1 or current.left and -1 or 0
            if direction~=0 and (now>=self.repeat_at or (current.right and not self.held.right) or(current.left and not self.held.left)) then
                self.repeat_at=now+.12;local spec=settings.specs[self.row]
                if spec.step then settings:set(spec.key,config[spec.key]+direction*spec.step)
                else settings:set(spec.key,direction>0) end
                self.dirty=true
            end
        end
        self.held=current
    end
    local function text(canvas,label,x,y,size,ink)
        for i=1,#label do local glyph=PanelGlyphs.glyphs[label:sub(i,i)]
            if glyph then
                for _,t in ipairs(glyph.triangles) do canvas:triangle(x+t[1]*size,y+t[2]*size,x+t[3]*size,y+t[4]*size,x+t[5]*size,y+t[6]*size,ink) end
                x=x+glyph.advance*size
            end
        end
    end
    function self:draw(now)
        local canvas=self.canvas
        if not self.open then canvas:clear();return end
        if self.dirty or now>=self.next_draw then
            self.next_draw=now+.1;self.dirty=false;canvas:begin()
            local screen=canvas:screen();if not screen then canvas:clear();return end
            local x,y=origin(screen)
            local bg={10,15,18,235};local white={225,230,228,245};local yellow={250,210,90,255}
            local function rect(a,b,w,h,ink)
                canvas:triangle(a,b,a+w,b,a,b+h,ink);canvas:triangle(a+w,b,a+w,b+h,a,b+h,ink)
            end
            rect(x,y,width,height,bg)
            text(canvas,'BF4 HUD',x+24,y+14,24,white)
            for i,spec in ipairs(settings.specs) do
                local ink=i==self.row and yellow or white;local yy=y+60+(i-1)*31
                text(canvas,(i==self.row and '> ' or '  ')..labels[i],x+18,yy,18,ink)
                local value=config[spec.key]
                if spec.step then
                    local fraction=(value-spec.min)/(spec.max-spec.min)
                    rect(x+track,yy+8,span,3,white)
                    rect(x+track+span*fraction-3,yy+3,6,13,ink)
                    text(canvas,string.format(spec.step<1 and '%.2f' or '%.0f',value),x+340,yy,18,ink)
                else text(canvas,value and 'ON' or 'OFF',x+track,yy,18,ink) end
            end
            text(canvas,'F4 CLOSE / DRAG OR ARROWS',x+20,y+height-30,15,white)
            if self.mx then canvas:triangle(self.mx,self.my,self.mx+3,self.my+12,self.mx+9,self.my+8,yellow) end
            canvas:finish()
        end
        canvas:emit()
    end
    function self:destroy() self.open=false;self.canvas:destroy() end
    return self
end
