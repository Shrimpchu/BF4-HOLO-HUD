-- Numeric readouts, icons and bold mode glyphs are perspective-projected geometry.
-- Fixed primitive slots let MDL3 update positions without rebuilding canvases.
local Render={width=204,height=88}
-- The clock starts on the first drawable frame of a life. A temporary loss
-- of data or a change of camera must not restart the tube.
function Render.crt(state,pose,now,avatar,world,config)
    if state.avatar~=avatar or state.world~=world then
        state.avatar,state.world,state.started=avatar,world,now
        state.scan_at,state.phase=now,0
    end
    local age=now-state.started
    local t=Core.clamp((age-.10)/.62,0,1)
    local aperture=t*t*(3-2*t)
    pose.crt_height=.035+.965*aperture
    pose.crt_gain=.10+.90*aperture
    local decay=Core.clamp(1-age/.96,0,1)
    pose.crt_bloom=decay*decay
    pose.crt_ignition=Core.clamp(age/.12,0,1)
    local speed=config and config.scan_speed or 1
    state.phase=(state.phase+(now-state.scan_at)*(state.speed or speed)/2.25)%1
    state.scan_at,state.speed=now,speed
    pose.crt_phase=state.phase
    pose.scan_enabled=not config or config.scan_enabled~=false
    pose.raster_count=config and (config.raster_enabled==false and 0 or config.raster_count) or 21
end
function Render.project(x,y,pose,scale)
    -- Right edge is nearest. Preserve the footprint and reading direction.
    local depth=Core.clamp(pose.depth or .15,.05,.35)
    local remaining=Render.width-x
    local perspective=1/(1+depth*remaining/Render.width)
    local projected_x=Render.width/(1+depth)-remaining*perspective
    -- x is independent of y, so both sides stay exactly vertical.
    return pose.x+projected_x*scale,pose.y+(44+(y-44)*(pose.crt_height or 1)*perspective)*scale,perspective
end
local clear_ink={225,230,228,0}
local palettes={white={},red={}}
for a=0,255 do palettes.white[a]={225,230,228,a};palettes.red[a]={246,100,86,a} end
local cached_label,cached_glyphs,cached_width=nil,{},0
-- Split only the ink crossed by the sweep. Local-space clipping keeps the
-- cut aligned with the glass after perspective projection and boot expansion.
local source_xy,lower_xy,band_xy={},{},{}
local function clip_y(input,n,output,y,above)
    local count=0
    local ax,ay=input[n-1],input[n]
    for i=1,n,2 do
        local bx,by=input[i],input[i+1]
        if (ay<y and by>y) or (ay>y and by<y) then
            output[count+1],output[count+2]=ax+(bx-ax)*(y-ay)/(by-ay),y
            count=count+2
        end
        if (above and by>=y) or (not above and by<=y) then
            output[count+1],output[count+2]=bx,by
            count=count+2
        end
        ax,ay=bx,by
    end
    return count
end
local dim_palettes={}
local function dim(ink,factor)
    local key=ink[1]*100+factor*100
    local levels=dim_palettes[key]
    if not levels then levels={};dim_palettes[key]=levels end
    local alpha=ink[4]
    if not levels[alpha] then
        levels[alpha]={math.floor(ink[1]*factor),math.floor(ink[2]*factor),math.floor(ink[3]*factor),alpha}
    end
    return levels[alpha]
end
local function sliced_ink(emit,edge,x1,y1,x2,y2,x3,y3,ink,x4,y4)
    local low,high=math.min(y1,y2,y3),math.max(y1,y2,y3)
    if x4 then low=math.min(low,y4);high=math.max(high,y4) end
    if high<0 then edge=edge-88 end -- reload lettering sits above the top edge
    local tail,core=edge-3.2,edge-1.55
    if high<=tail or low>=edge then
        emit(x1,y1,x2,y2,x3,y3,ink)
        if x4 then emit(x1,y1,x3,y3,x4,y4,ink) end
        return
    end
    source_xy[1],source_xy[2],source_xy[3],source_xy[4],source_xy[5],source_xy[6]=x1,y1,x2,y2,x3,y3
    if x4 then source_xy[7],source_xy[8]=x4,y4 end
    local function portion(bottom,top,factor)
        if high<=bottom or low>=top then return end
        local poly,n=source_xy,x4 and 8 or 6
        if low<bottom then n=clip_y(poly,n,lower_xy,bottom,true);poly=lower_xy end
        if high>top and n>=6 then n=clip_y(poly,n,band_xy,top,false);poly=band_xy end
        local shade=factor==1 and ink or dim(ink,factor)
        for i=3,n-3,2 do
            local a,b,c,d,e,f=poly[1],poly[2],poly[i],poly[i+1],poly[i+2],poly[i+3]
            if math.abs((c-a)*(f-b)-(e-a)*(d-b))>1e-7 then emit(a,b,c,d,e,f,shade) end
        end
    end
    portion(-math.huge,tail,1)
    portion(tail,core,.72)
    portion(core,edge,.38)
    portion(edge,math.huge,1)
end
local function pad(canvas,pose,count,budget)
    for i=count+1,budget do
        canvas:triangle(pose.x,pose.y,pose.x+.01,pose.y,pose.x,pose.y+.01,clear_ink)
    end
end
function Render.layout(label)
    if label~=cached_label then
        cached_label=label;cached_glyphs={};cached_width=0
        if label then
            for ch in label:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
                local g=ModeGlyphs.glyphs[ch]
                if not g then cached_glyphs={};cached_width=0;break end
                cached_glyphs[#cached_glyphs+1]=g;cached_width=cached_width+g.advance
            end
        end
    end
    return cached_glyphs,cached_width
end
function Render.draw(canvas,v,pose,scale,opacity)
    local tube_opacity=opacity
    local edge=pose.scan_enabled~=false and pose.crt_phase and pose.crt_phase*88
    local used=0
    opacity=opacity*(pose.crt_gain or 1)
    local function point(x,y)
        return Render.project(x,y,pose,scale)
    end
    local function color(a,red)
        return (red and palettes.red or palettes.white)[Core.clamp(math.floor(a*opacity),0,255)]
    end
    local function tri(x1,y1,x2,y2,x3,y3,ink)
        local a,b=point(x1,y1);local d,e=point(x2,y2);local f,g=point(x3,y3)
        canvas:triangle(a,b,d,e,f,g,ink)
        used=used+1
    end
    local function box(x,y,w,h,ink)
        tri(x,y,x+w,y,x,y+h,ink);tri(x+w,y,x+w,y+h,x,y+h,ink)
    end
    local function line(x1,y1,x2,y2,width,ink,scan)
        if pose.crt_phase and ink[4]==0 then return end
        local dx,dy=x2-x1,y2-y1;local len=math.sqrt(dx*dx+dy*dy)
        if len<.001 then len=1 end
        local nx,ny=-dy/len*width/2,dx/len*width/2
        if edge and scan then
            sliced_ink(tri,edge,x1+nx,y1+ny,x2+nx,y2+ny,x2-nx,y2-ny,ink,x1-nx,y1-ny)
        else
            tri(x1+nx,y1+ny,x2+nx,y2+ny,x1-nx,y1-ny,ink)
            tri(x2+nx,y2+ny,x2-nx,y2-ny,x1-nx,y1-ny,ink)
        end
    end
    local function digits(value,slots,x,y,height,red,visible,alpha,reserved_slots)
        local str=value~=nil and tostring(Core.clamp(math.floor(value),0,10^slots-1)) or '-'
        str=string.rep(' ',math.max(0,slots-#str))..str
        local pitch=height*(20/30)
        local size=pitch/.62
        local y0=y+.5*height-.5195*size
        local a=visible~=false and 240*(alpha or 1) or 0
        if a<=0 then return end
        local ink=color(a,red)
        for i=1,(reserved_slots or slots) do
            local ch=str:sub(i,i)
            local g=ch~='' and ModeGlyphs.glyphs[ch]
            if g and g.triangles then
                local x0=x+(i-1)*pitch+(pitch-g.advance*size)*.5
                for _,t in ipairs(g.triangles) do
                    if edge then
                        sliced_ink(tri,edge,x0+t[1]*size,y0+t[2]*size,x0+t[3]*size,y0+t[4]*size,x0+t[5]*size,y0+t[6]*size,ink)
                    else
                        tri(x0+t[1]*size,y0+t[2]*size,x0+t[3]*size,y0+t[4]*size,x0+t[5]*size,y0+t[6]*size,ink)
                    end
                end
            end
        end
    end
    canvas:begin()
    box(0,0,204,88,{54,54,54,math.floor(165*opacity)})
    box(1,1,202,55,{67,67,67,math.floor(35*opacity)})
    if pose.crt_phase then
        -- Constant slot count. Draw the raster beneath symbols so warnings stay legible.
        local bloom=pose.crt_bloom
        local raster={12,12,12,math.floor(85*opacity)}
        local count=pose.raster_count or 21
        for i=1,count do box(1,1+(i-.5)*84/count,202,.85,raster) end
        local function strip(y,h,r,g,b,alpha)
            local top=Core.clamp(y,1,86.99)
            local bottom=Core.clamp(y+h,1,87)
            local visible=bottom>top and y<87 and y+h>1
            box(1,top,202,math.max(.01,bottom-top),
                {r,g,b,visible and math.floor(alpha*tube_opacity) or 0})
        end
        -- Split cyan/violet edge echoes, followed by a white-hot centre filament.
        strip(1,5,93,238,255,185*bloom)
        strip(82,5,159,136,254,175*bloom)
        strip(1,1.6,221,255,255,245*bloom)
        strip(85.4,1.6,209,222,255,240*bloom)
        local length=36+164*pose.crt_ignition
        local filament=bloom*(1-pose.crt_ignition*.84)*tube_opacity
        box((204-length)/2,32,length,24,{110,225,255,math.floor(118*filament)})
        box((204-length)/2,39,length,10,{233,255,255,math.floor(255*filament)})
    end
    for _,a in ipairs({{0,0,204,0},{204,0,204,88},{204,88,0,88},{0,88,0,0},
        {0,58,204,58},{56,58,56,88},{146,58,146,88}}) do
        line(a[1],a[2],a[3],a[4],.9,color(115))
    end
    -- Current ammo / reserve, matching the reference hierarchy.
    local large=Core.number(v.rounds) and v.rounds>=1000
    digits(v.rounds,large and 4 or 3,8,large and 12 or 8,large and 28.5 or 38,
        v.ammo_red and not v.ammo_in_reserve,true,v.ammo_low and not v.ammo_in_reserve and v.blink_alpha or 1,4)
    line(94,8,89,40,1.3,color(180),true)
    digits(v.reserve,5,103,10,24,v.reserve==0 or (v.ammo_in_reserve and v.ammo_red),true,v.ammo_in_reserve and v.ammo_low and v.blink_alpha or 1)
    -- Grenade: rectangular body, cap and pin; plus sign for health, smaller plus for stims.
    box(9,68,7,12,color(220));box(10,65,5,2,color(220));line(15,65,19,67,1,color(220))
    digits(v.grenades,2,24,65,19,v.grenades==0)
    box(66,70,14,5,color(235,v.health_red));box(70.5,65.5,5,14,color(235,v.health_red))
    digits(v.health,3,87,65,19,v.health_red)
    box(154,71,10,3,color(220,v.stims==0));box(157.5,67.5,3,10,color(220,v.stims==0))
    digits(v.stims,2,171,65,19,v.stims==0)
    -- Projected square brackets, with a 10-unit gap either side of the text.
    if not pose.crt_phase then pad(canvas,pose,used,1600) end
    local label=Render.mode_label(v.mode)
    local _,advance=Render.layout(label)
    local width=advance*13
    width=math.min(width,68)
    local left,right=146-width/2-10,146+width/2+10
    local bracket=color(label and width>0 and 240*(v.mode_alpha or 1) or 0)
    for _,a in ipairs({{left+3,38,left,38},{left,38,left,51},{left,51,left+3,51},
        {right-3,38,right,38},{right,38,right,51},{right,51,right-3,51}}) do
        line(a[1],a[2],a[3],a[4],1.2,bracket,true)
    end
    -- Reload key cap above the ammo number; text shares the same perspective plane.
    local hint=color(v.reload_prompt and 240*(v.blink_alpha or 1) or 0,v.ammo_red)
    for _,a in ipairs({{2,-25,20,-25},{20,-25,20,-5},{20,-5,2,-5},{2,-5,2,-25}}) do
        line(a[1],a[2],a[3],a[4],1.2,hint)
    end
    if pose.crt_phase then pad(canvas,pose,used,2200) end
    canvas:finish()
end

function Render.mode_label(mode)
    if not mode then return nil end
    if mode.kind=='fire' then return ({[1]='全自动',[2]='半自动',[3]='连发',[4]='齐射',[5]='安全',[6]='不安全'})[mode.value] end
    if mode.kind=='rpm' and Core.number(mode.value) then return tostring(Core.clamp(math.floor(mode.value+.5),0,9999))..' RPM' end
    if mode.kind=='ammo' then return mode.label end
end
function Render.draw_mode(canvas,v,pose,scale,opacity)
    opacity=opacity*(pose.crt_gain or 1)
    canvas:begin()
    local label=Render.mode_label(v.mode)
    local used=0
    local edge=pose.scan_enabled~=false and pose.crt_phase and pose.crt_phase*88
    local function emit(a,b,c,d,e,f,color)
        local x1,y1=Render.project(a,b,pose,scale)
        local x2,y2=Render.project(c,d,pose,scale)
        local x3,y3=Render.project(e,f,pose,scale)
        canvas:triangle(x1,y1,x2,y2,x3,y3,color)
        used=used+1
    end
    local ink={225,230,228,math.floor(240*opacity*(v.mode_alpha or 1))}
    local function text(label,x,y,size,max_width,color)
        if not label or color[4]==0 then return end
        local glyphs={};local width=0
        for ch in label:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            local glyph=ModeGlyphs.glyphs[ch]
            if not glyph then return end
            glyphs[#glyphs+1]=glyph;width=width+glyph.advance*size
        end
        if width<=0 then return end
        if width>max_width then size=size*max_width/width;width=max_width end
        if x==nil then x=146-width/2 end
        for _,glyph in ipairs(glyphs) do
            for _,t in ipairs(glyph.triangles) do
                if edge then
                    sliced_ink(emit,edge,x+t[1]*size,y+t[2]*size,x+t[3]*size,y+t[4]*size,x+t[5]*size,y+t[6]*size,color)
                else
                    emit(x+t[1]*size,y+t[2]*size,x+t[3]*size,y+t[4]*size,x+t[5]*size,y+t[6]*size,color)
                end
            end
            x=x+glyph.advance*size
        end
    end
    text(label,nil,44-13/2,13,68,ink)
    local hint=v.ammo_red and {246,100,86,0} or {225,230,228,0}
    hint[4]=v.reload_prompt and math.floor(240*opacity*(v.blink_alpha or 1)) or 0
    text('R',6,-23,16,12,hint)
    text('填补弹药',27,-22,15,90,hint)
    pad(canvas,pose,used,edge and 1500 or ModeGlyphs.budget)
    canvas:finish()
end
