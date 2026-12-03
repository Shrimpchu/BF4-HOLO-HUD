-- Immediate GUI emission every render; geometry is recomputed only at the chosen HUD rate.
-- Cached commands prevent low HUD rates from flickering in an immediate engine GUI.
local HFCanvas={}
function HFCanvas.new(E,layer,budget)
    local self={commands={},count=0,committed=0,world=nil,gui=nil};local A,W,G=E.Application or {},E.World or {},E.Gui or {}
    function self:screen()
        local w,h=Core.call(G.resolution)
        if not Core.number(w)or not Core.number(h)or w<=0 or h<=0 then w,h=Core.call(A.back_buffer_size)end
        if not Core.number(w) or not Core.number(h) or w<=0 or h<=0 then return nil end
        return {w=w/h*1080,h=1080,pixel_w=w,pixel_h=h,scale=h/1080}
    end
    function self:begin() self.count=0 end
    function self:triangle(a,b,c,d,e,f,color)
        self.count=self.count+1;assert(self.count<=(budget or 2400),'HUD command budget exceeded')
        local q=self.commands[self.count];if not q then q={};self.commands[self.count]=q end
        q[1],q[2],q[3],q[4],q[5],q[6]=a,b,c,d,e,f
        q[7],q[8],q[9],q[10]=color[1],color[2],color[3],color[4]
    end
    function self:finish() self.committed=self.count end
    function self:clear() self.count=0;self.committed=0 end
    function self:destroy()
        -- A world owns immediate GUIs. Drop handles; never destroy through a possibly retired world.
        self:clear();self.gui=nil;self.world=nil
    end
    function self:emit()
        local world=Core.call(A.main_world)
        if self.world~=world then self.gui=nil;self.world=world end
        if not world or self.committed==0 then return end
        local screen=self:screen();if not screen then return end
        if not self.gui then
            self.gui=Core.call(W.create_screen_gui,world,'immediate','scale',1,1,'material','core/performance_hud/debug','material','core/performance_hud/gui')
            assert(self.gui,'World.create_screen_gui returned no HUD GUI')
        end
        local temp=E.Script or {};local scoped=type(temp.temp_byte_count)=='function' and type(temp.set_temp_byte_count)=='function'
        local used=scoped and temp.temp_byte_count();local scale=screen.scale
        local ok,why=pcall(function()
            for i=1,self.committed do local q=self.commands[i]
                if q[10]>0 then
                    -- Gui.triangle consumes the X/Z plane (unlike Gui.rect's position).
                    local a,b,c=E.Vector3(q[1]*scale,0,(1080-q[2])*scale),E.Vector3(q[3]*scale,0,(1080-q[4])*scale),E.Vector3(q[5]*scale,0,(1080-q[6])*scale)
                    G.triangle(self.gui,a,b,c,layer or 70,E.Color(q[10],q[7],q[8],q[9]))
                end
            end
        end)
        if scoped then temp.set_temp_byte_count(used) end
        if not ok then error(why,0) end
    end
    return self
end
