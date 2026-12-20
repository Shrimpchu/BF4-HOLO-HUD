-- Numeric readouts, icons and bold mode glyphs are perspective-projected geometry.
-- Fixed primitive slots let MDL3 update positions without rebuilding canvases.
-- Hot draw paths reuse module-level buffers and inline frame-invariant projection math
-- to minimize Lua GC churn and native triangle submission overhead.
local Render={width=204,height=88,MAIN_BUDGET=2200,MAIN_STATIC_BUDGET=1600,MODE_BUDGET=900,RELOAD_BUDGET=900}
local W=Render.width
local HALF_H=44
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
    local remaining=W-x
    local perspective=1/(1+depth*remaining/W)
    local projected_x=W/(1+depth)-remaining*perspective
    -- x is independent of y, so both sides stay exactly vertical.
    return pose.x+projected_x*scale,pose.y+(HALF_H+(y-HALF_H)*(pose.crt_height or 1)*perspective)*scale,perspective
end

-- Precomputed glyph bounds and direct digit/label tables avoid per-frame UTF-8 parsing.
local GLYPHS=ModeGlyphs.glyphs
for _,g in pairs(GLYPHS) do
    local tris=g.triangles
    local n=#tris
    g.n=n
    if n>0 then
        local ymin,ymax=math.huge,-math.huge
        for i=1,n do
            local tr=tris[i]
            local y1,y2,y3=tr[2],tr[4],tr[6]
            if y1<ymin then ymin=y1 end; if y2<ymin then ymin=y2 end; if y3<ymin then ymin=y3 end
            if y1>ymax then ymax=y1 end; if y2>ymax then ymax=y2 end; if y3>ymax then ymax=y3 end
        end
        g.ymin,g.ymax=ymin,ymax
    else
        g.ymin,g.ymax=0,0
    end
end
local DIGIT_GLYPHS={
    [0]=GLYPHS['0'],[1]=GLYPHS['1'],[2]=GLYPHS['2'],[3]=GLYPHS['3'],[4]=GLYPHS['4'],
    [5]=GLYPHS['5'],[6]=GLYPHS['6'],[7]=GLYPHS['7'],[8]=GLYPHS['8'],[9]=GLYPHS['9'],
    dash=GLYPHS['-'],
}
local function build_glyph_run(str)
    local list,width={},0
    for ch in str:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        local g=GLYPHS[ch]
        if not g then return {},0 end
        list[#list+1]=g;width=width+g.advance
    end
    return list,width
end
local RELOAD_KEY_GLYPHS,RELOAD_KEY_ADV=build_glyph_run('R')
local RELOAD_TEXT_GLYPHS,RELOAD_TEXT_ADV=build_glyph_run('填补弹药')

local FIRE_LABELS={[1]='全自动',[2]='半自动',[3]='连发',[4]='齐射',[5]='安全',[6]='不安全'}
local FRAME_LINES={
    {0,0,204,0},{204,0,204,88},{204,88,0,88},{0,88,0,0},
    {0,58,204,58},{56,58,56,88},{146,58,146,88},
}
local RELOAD_BOX_LINES={
    {2,-25,20,-25},{20,-25,20,-5},{20,-5,2,-5},{2,-5,2,-25},
}

local clear_ink={225,230,228,0}
local palettes={white={},red={}}
for a=0,255 do palettes.white[a]={225,230,228,a};palettes.red[a]={246,100,86,a} end
local dim_palettes={}
local function dim(ink,factor)
    local key=ink[1]*100+factor*100
    local levels=dim_palettes[key]
    if not levels then levels={};dim_palettes[key]=levels end
    local alpha=ink[4]
    local entry=levels[alpha]
    if not entry then
        entry={math.floor(ink[1]*factor),math.floor(ink[2]*factor),math.floor(ink[3]*factor),alpha}
        levels[alpha]=entry
    end
    return entry
end

-- Reusable single-use color tables mutated in place (never aliased across distinct colors in a frame).
local bg_outer={54,54,54,0}
local bg_inner={67,67,67,0}
local raster_ink={12,12,12,0}
local strip_inks={{93,238,255,0},{159,136,254,0},{221,255,255,0},{209,222,255,0}}
local fil_inks={{110,225,255,0},{233,255,255,0}}
local mode_ink={225,230,228,0}
local hint_ink={225,230,228,0}
local digit_buf={}
local rpm_cache_val,rpm_cache_str=nil,nil

local cached_label,cached_glyphs,cached_width=nil,{},0

-- Active per-draw frame state to avoid allocating closures on every draw call.
local cur_canvas,cur_used=nil,0
local base_x,base_y,proj_w,x_scale,y_scale,proj_k=0,0,0,1,1,0
local floor,min,max,sqrt,abs,ceil=math.floor,math.min,math.max,math.sqrt,math.abs,math.ceil
local RS={
    main_cap=0,mode_cap=0,reload_cap=0,
    mode_active=false,reload_active=false,
    last_scan=nil,last_raster=nil,
    tri_fn=nil,bx_off=0,by_off=0,
    ms={},mds={},rls={},
}
function Render.reset_cache()
    RS.main_cap=0;RS.mode_cap=0;RS.reload_cap=0
    RS.mode_active=false;RS.reload_active=false
    RS.last_scan=nil;RS.last_raster=nil
    RS.ms.v=nil;RS.mds.v=nil;RS.rls.v=nil
end

local function begin_frame(canvas,px,py,depth,crt_h,scale)
    cur_canvas=canvas
    RS.tri_fn=canvas.triangle
    cur_used=0
    proj_k=depth/W
    proj_w=W/(1+depth)
    x_scale=scale
    y_scale=crt_h*scale
    base_x=px
    base_y=py
    RS.bx_off=px+proj_w*scale
    RS.by_off=py+HALF_H*scale
    canvas:begin()
end
local function emit_tri(x1,y1,x2,y2,x3,y3,ink)
    local r1=W-x1; local p1=1/(1+proj_k*r1)
    local r2=W-x2; local p2=1/(1+proj_k*r2)
    local r3=W-x3; local p3=1/(1+proj_k*r3)
    RS.tri_fn(cur_canvas,
        base_x+(proj_w-r1*p1)*x_scale, RS.by_off+(y1-HALF_H)*p1*y_scale,
        base_x+(proj_w-r2*p2)*x_scale, RS.by_off+(y2-HALF_H)*p2*y_scale,
        base_x+(proj_w-r3*p3)*x_scale, RS.by_off+(y3-HALF_H)*p3*y_scale,
        ink)
    cur_used=cur_used+1
end
local function draw_box(x,y,w,h,ink)
    local rL=W-x; local pL=1/(1+proj_k*rL)
    local rR=W-(x+w); local pR=1/(1+proj_k*rR)
    local sxL=base_x+(proj_w-rL*pL)*x_scale
    local sxR=base_x+(proj_w-rR*pR)*x_scale
    local dyT=y-HALF_H; local dyB=y+h-HALF_H
    local syLT=RS.by_off+dyT*pL*y_scale; local syLB=RS.by_off+dyB*pL*y_scale
    local syRT=RS.by_off+dyT*pR*y_scale; local syRB=RS.by_off+dyB*pR*y_scale
    local fn=RS.tri_fn
    fn(cur_canvas,sxL,syLT,sxR,syRT,sxL,syLB,ink)
    fn(cur_canvas,sxR,syRT,sxR,syRB,sxL,syLB,ink)
    cur_used=cur_used+2
end
local function draw_strip(idx,y,h,alpha,tube_opacity)
    local top=Core.clamp(y,1,86.99)
    local bottom=Core.clamp(y+h,1,87)
    local ink=strip_inks[idx]
    ink[4]=(bottom>top and y<87 and y+h>1) and floor(alpha*tube_opacity) or 0
    draw_box(1,top,202,max(.01,bottom-top),ink)
end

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
local function slice_portion(src_n,low,high,bottom,top,ink,factor)
    if high<=bottom or low>=top then return end
    local poly,n=source_xy,src_n
    if low<bottom then n=clip_y(poly,n,lower_xy,bottom,true);poly=lower_xy end
    if high>top and n>=6 then n=clip_y(poly,n,band_xy,top,false);poly=band_xy end
    local shade=factor==1 and ink or dim(ink,factor)
    for i=3,n-3,2 do
        local a,b,c,d,e,f=poly[1],poly[2],poly[i],poly[i+1],poly[i+2],poly[i+3]
        if abs((c-a)*(f-b)-(e-a)*(d-b))>1e-7 then emit_tri(a,b,c,d,e,f,shade) end
    end
end
local function sliced_ink(edge,x1,y1,x2,y2,x3,y3,ink,x4,y4)
    local low,high=min(y1,y2,y3),max(y1,y2,y3)
    if x4 then low=min(low,y4);high=max(high,y4) end
    if high<0 then edge=edge-88 end -- reload lettering sits above the top edge
    local tail,core=edge-3.2,edge-1.55
    if high<=tail or low>=edge then
        emit_tri(x1,y1,x2,y2,x3,y3,ink)
        if x4 then emit_tri(x1,y1,x3,y3,x4,y4,ink) end
        return
    end
    source_xy[1],source_xy[2],source_xy[3],source_xy[4],source_xy[5],source_xy[6]=x1,y1,x2,y2,x3,y3
    local src_n=6
    if x4 then source_xy[7],source_xy[8]=x4,y4; src_n=8 end
    slice_portion(src_n,low,high,-math.huge,tail,ink,1)
    slice_portion(src_n,low,high,tail,core,ink,.72)
    slice_portion(src_n,low,high,core,edge,ink,.38)
    slice_portion(src_n,low,high,edge,math.huge,ink,1)
end
local function draw_line(x1,y1,x2,y2,width,ink,edge,scan)
    if edge and scan and ink[4]==0 then return end
    local dx,dy=x2-x1,y2-y1;local len=sqrt(dx*dx+dy*dy)
    if len<.001 then len=1 end
    local nx,ny=-dy/len*width/2,dx/len*width/2
    if edge and scan then
        sliced_ink(edge,x1+nx,y1+ny,x2+nx,y2+ny,x2-nx,y2-ny,ink,x1-nx,y1-ny)
    else
        emit_tri(x1+nx,y1+ny,x2+nx,y2+ny,x1-nx,y1-ny,ink)
        emit_tri(x2+nx,y2+ny,x2-nx,y2-ny,x1-nx,y1-ny,ink)
    end
end
local function draw_glyph_run(glyphs,x,y,size,ink,edge)
    local gn=#glyphs
    for i=1,gn do
        local g=glyphs[i]
        local tris,tn=g.triangles,g.n
        if tn>0 then
            local check_scan=false
            if edge then
                local low=y+g.ymin*size
                local high=y+g.ymax*size
                local e=high<0 and edge-88 or edge
                check_scan=not (high<=e-3.2 or low>=e)
            end
            if check_scan then
                for j=1,tn do
                    local tr=tris[j]
                    sliced_ink(edge,x+tr[1]*size,y+tr[2]*size,x+tr[3]*size,y+tr[4]*size,x+tr[5]*size,y+tr[6]*size,ink)
                end
            else
                for j=1,tn do
                    local tr=tris[j]
                    emit_tri(x+tr[1]*size,y+tr[2]*size,x+tr[3]*size,y+tr[4]*size,x+tr[5]*size,y+tr[6]*size,ink)
                end
            end
        end
        x=x+g.advance*size
    end
end
local function draw_digits(value,slots,x,y,height,red,alpha,opacity,edge)
    local a=alpha or 1
    if a<=0 then return end
    local ink=(red and palettes.red or palettes.white)[Core.clamp(floor(240*a*opacity),0,255)]
    local pitch=height*(20/30)
    local size=pitch/.62
    local y0=y+.5*height-.5195*size
    if value~=nil then
        local max_val=10^slots-1
        local n=Core.clamp(floor(value),0,max_val)
        for i=slots,1,-1 do
            if n>0 or i==slots then
                digit_buf[i]=DIGIT_GLYPHS[n%10]
                n=floor(n/10)
            else
                digit_buf[i]=nil
            end
        end
    else
        for i=1,slots-1 do digit_buf[i]=nil end
        digit_buf[slots]=DIGIT_GLYPHS.dash
    end
    for i=1,slots do
        local g=digit_buf[i]
        if g then
            local tris,tn=g.triangles,g.n
            if tn>0 then
                local x0=x+(i-1)*pitch+(pitch-g.advance*size)*.5
                local check_scan=false
                if edge then
                    local low=y0+g.ymin*size
                    local high=y0+g.ymax*size
                    local e=high<0 and edge-88 or edge
                    check_scan=not (high<=e-3.2 or low>=e)
                end
                if check_scan then
                    for j=1,tn do
                        local tr=tris[j]
                        sliced_ink(edge,x0+tr[1]*size,y0+tr[2]*size,x0+tr[3]*size,y0+tr[4]*size,x0+tr[5]*size,y0+tr[6]*size,ink)
                    end
                else
                    for j=1,tn do
                        local tr=tris[j]
                        emit_tri(x0+tr[1]*size,y0+tr[2]*size,x0+tr[3]*size,y0+tr[4]*size,x0+tr[5]*size,y0+tr[6]*size,ink)
                    end
                end
            end
        end
    end
end
-- Static (0, 0) padding lets MDL3 diff-skip all unused slots instead of updating native Gui every frame.
local function pad(canvas,count,budget)
    local fn=RS.tri_fn or canvas.triangle
    for i=count+1,budget do
        fn(canvas,0,0,.01,0,0,.01,clear_ink)
    end
end
local function bucket_cap(used,cur_cap,base_cap,step,max_cap)
    local cap=cur_cap
    if cap<base_cap then cap=base_cap end
    if used>cap then
        cap=min(max_cap,ceil(used/step)*step)
    end
    return cap
end
function Render.layout(label)
    if label~=cached_label then
        cached_label=label
        if label then
            cached_glyphs,cached_width=build_glyph_run(label)
        else
            cached_glyphs,cached_width={},0
        end
    end
    return cached_glyphs,cached_width
end
function Render.draw(canvas,v,pose,scale,opacity)
    local tube_opacity=opacity
    local crt_phase=pose.crt_phase
    local scan_on=(pose.scan_enabled~=false) and (crt_phase~=nil)
    local edge=scan_on and (crt_phase*88) or nil
    local crt_h=pose.crt_height or 1
    local bloom=crt_phase and (pose.crt_bloom or 0) or 0
    local raster_n=crt_phase and (pose.raster_count or 21) or 0
    opacity=opacity*(pose.crt_gain or 1)

    local qx=floor(pose.x*4+.5)
    local qy=floor(pose.y*4+.5)
    local qd=floor(Core.clamp(pose.depth or .15,.05,.35)*1000+.5)
    local sc_q=floor(scale*1000+.5)
    local op_q=floor(opacity*255+.5)
    local crt_h_q=floor(crt_h*1000+.5)
    local bloom_q=bloom>.001 and floor(bloom*255+.5) or 0
    local edge_q=edge and floor(edge*4+.5) or -1
    local blink_q=v.ammo_low and floor((v.blink_alpha or 1)*100+.5) or -1
    local flags=(v.health_red and 1 or 0)+(v.ammo_red and 2 or 0)+(v.ammo_low and 4 or 0)
        +(v.ammo_in_reserve and 8 or 0)+(v.stims==0 and 16 or 0)+(v.grenades==0 and 32 or 0)+(v.reserve==0 and 64 or 0)

    local label=Render.mode_label(v.mode)
    local _,advance=Render.layout(label)
    local width=min(advance*13,68)
    local br_a=Core.clamp(floor((label and width>0 and 240*(v.mode_alpha or 1) or 0)*opacity),0,255)
    local br_w=floor(width*4+.5)

    local ms=RS.ms
    if ms.v and RS.main_cap>0 and ms.qx==qx and ms.qy==qy and ms.qd==qd and ms.sc==sc_q
        and ms.op==op_q and ms.ch==crt_h_q and ms.bl==bloom_q and ms.eg==edge_q
        and ms.rn==raster_n and ms.bk==blink_q and ms.fl==flags
        and ms.rd==v.rounds and ms.rs==v.reserve and ms.gr==v.grenades and ms.hp==v.health and ms.st==v.stims
        and ms.ba==br_a and ms.bw==br_w then
        return
    end
    ms.v=true;ms.qx=qx;ms.qy=qy;ms.qd=qd;ms.sc=sc_q;ms.op=op_q;ms.ch=crt_h_q;ms.bl=bloom_q
    ms.eg=edge_q;ms.rn=raster_n;ms.bk=blink_q;ms.fl=flags
    ms.rd=v.rounds;ms.rs=v.reserve;ms.gr=v.grenades;ms.hp=v.health;ms.st=v.stims
    ms.ba=br_a;ms.bw=br_w

    if RS.last_scan~=scan_on or RS.last_raster~=raster_n then
        RS.last_scan=scan_on;RS.last_raster=raster_n
        RS.main_cap=0;RS.mode_cap=0;RS.reload_cap=0
    end

    local white=palettes.white
    local line_ink=white[Core.clamp(floor(115*opacity),0,255)]
    local slash_ink=white[Core.clamp(floor(180*opacity),0,255)]
    local icon_ink=white[Core.clamp(floor(220*opacity),0,255)]
    local hp_icon_ink=(v.health_red and palettes.red or white)[Core.clamp(floor(235*opacity),0,255)]
    local stim_icon_ink=(v.stims==0 and palettes.red or white)[Core.clamp(floor(220*opacity),0,255)]

    begin_frame(canvas,qx*.25,qy*.25,qd*.001,crt_h,scale)
    bg_outer[4]=floor(165*opacity)
    bg_inner[4]=floor(35*opacity)
    draw_box(0,0,204,88,bg_outer)
    draw_box(1,1,202,55,bg_inner)
    if crt_phase then
        if raster_n>0 then
            raster_ink[4]=floor(85*opacity)
            -- Precompute left/right perspective factors once for all horizontal raster bars.
            local rL=W-1; local pL=1/(1+proj_k*rL)
            local rR=W-203; local pR=1/(1+proj_k*rR)
            local sxL=base_x+(proj_w-rL*pL)*x_scale
            local sxR=base_x+(proj_w-rR*pR)*x_scale
            local pyL=pL*y_scale; local pyR=pR*y_scale
            local by=RS.by_off; local fn=RS.tri_fn
            local step_y=84/raster_n
            for i=1,raster_n do
                local dyT=1+(i-.5)*step_y-HALF_H
                local dyB=dyT+.85
                local yLT=by+dyT*pyL; local yLB=by+dyB*pyL
                local yRT=by+dyT*pyR; local yRB=by+dyB*pyR
                fn(cur_canvas,sxL,yLT,sxR,yRT,sxL,yLB,raster_ink)
                fn(cur_canvas,sxR,yRT,sxR,yRB,sxL,yLB,raster_ink)
            end
            cur_used=cur_used+raster_n*2
        end
        if bloom>.001 then
            draw_strip(1,1,5,185*bloom,tube_opacity)
            draw_strip(2,82,5,175*bloom,tube_opacity)
            draw_strip(3,1,1.6,245*bloom,tube_opacity)
            draw_strip(4,85.4,1.6,240*bloom,tube_opacity)
            local length=36+164*(pose.crt_ignition or 1)
            local filament=bloom*(1-(pose.crt_ignition or 1)*.84)*tube_opacity
            fil_inks[1][4]=floor(118*filament)
            fil_inks[2][4]=floor(255*filament)
            draw_box((204-length)/2,32,length,24,fil_inks[1])
            draw_box((204-length)/2,39,length,10,fil_inks[2])
        end
    end
    for i=1,7 do
        local a=FRAME_LINES[i]
        draw_line(a[1],a[2],a[3],a[4],.9,line_ink,edge,false)
    end
    -- Current ammo / reserve, matching the reference hierarchy.
    local large=Core.number(v.rounds) and v.rounds>=1000
    draw_digits(v.rounds,large and 4 or 3,8,large and 12 or 8,large and 28.5 or 38,
        v.ammo_red and not v.ammo_in_reserve,v.ammo_low and not v.ammo_in_reserve and v.blink_alpha or 1,opacity,edge)
    draw_line(94,8,89,40,1.3,slash_ink,edge,true)
    draw_digits(v.reserve,5,103,10,24,v.reserve==0 or (v.ammo_in_reserve and v.ammo_red),
        v.ammo_in_reserve and v.ammo_low and v.blink_alpha or 1,opacity,edge)
    -- Grenade: rectangular body, cap and pin; plus sign for health, smaller plus for stims.
    draw_box(9,68,7,12,icon_ink);draw_box(10,65,5,2,icon_ink);draw_line(15,65,19,67,1,icon_ink,edge,false)
    draw_digits(v.grenades,2,24,65,19,v.grenades==0,1,opacity,edge)
    draw_box(66,70,14,5,hp_icon_ink);draw_box(70.5,65.5,5,14,hp_icon_ink)
    draw_digits(v.health,3,87,65,19,v.health_red,1,opacity,edge)
    draw_box(154,71,10,3,stim_icon_ink);draw_box(157.5,67.5,3,10,stim_icon_ink)
    draw_digits(v.stims,2,171,65,19,v.stims==0,1,opacity,edge)
    -- Projected square brackets, with a 10-unit gap either side of the text.
    if br_a>0 then
        local left,right=146-width/2-10,146+width/2+10
        local bracket=white[br_a]
        draw_line(left+3,38,left,38,1.2,bracket,edge,true)
        draw_line(left,38,left,51,1.2,bracket,edge,true)
        draw_line(left,51,left+3,51,1.2,bracket,edge,true)
        draw_line(right-3,38,right,38,1.2,bracket,edge,true)
        draw_line(right,38,right,51,1.2,bracket,edge,true)
        draw_line(right,51,right-3,51,1.2,bracket,edge,true)
    end
    local cap=bucket_cap(cur_used,RS.main_cap,scan_on and 960 or 768,128,scan_on and Render.MAIN_BUDGET or Render.MAIN_STATIC_BUDGET)
    RS.main_cap=cap
    pad(canvas,cur_used,cap)
    canvas:finish()
end

function Render.mode_label(mode)
    if not mode then return nil end
    local kind=mode.kind
    if kind=='fire' then return FIRE_LABELS[mode.value] end
    if kind=='rpm' and Core.number(mode.value) then
        local v=Core.clamp(floor(mode.value+.5),0,9999)
        if v~=rpm_cache_val then rpm_cache_val=v;rpm_cache_str=tostring(v)..' RPM' end
        return rpm_cache_str
    end
    if kind=='ammo' then return mode.label end
end
function Render.draw_mode(canvas,v,pose,scale,opacity)
    local crt_h=pose.crt_height or 1
    opacity=opacity*(pose.crt_gain or 1)
    local label=Render.mode_label(v.mode)
    local mode_a=label and floor(240*opacity*(v.mode_alpha or 1)) or 0
    if mode_a<=0 then
        if RS.mode_active then
            canvas:clear();RS.mode_active=false;RS.mode_cap=0;RS.mds.v=nil
        end
        return
    end
    local scan_on=(pose.scan_enabled~=false) and (pose.crt_phase~=nil)
    local raw_edge=scan_on and (pose.crt_phase*88) or nil
    -- Mode text lives in y=[37,51]; outside [36,57.5] scan line cannot touch it.
    local edge=(raw_edge and raw_edge>36 and raw_edge<57.5) and raw_edge or nil

    local qx=floor(pose.x*4+.5)
    local qy=floor(pose.y*4+.5)
    local qd=floor(Core.clamp(pose.depth or .15,.05,.35)*1000+.5)
    local sc_q=floor(scale*1000+.5)
    local crt_h_q=floor(crt_h*1000+.5)
    local edge_q=edge and floor(edge*4+.5) or -1
    local mds=RS.mds
    if mds.v and RS.mode_active and RS.mode_cap>0 and mds.qx==qx and mds.qy==qy and mds.qd==qd
        and mds.sc==sc_q and mds.ch==crt_h_q and mds.lb==label and mds.ma==mode_a and mds.eg==edge_q then
        return
    end
    mds.v=true;mds.qx=qx;mds.qy=qy;mds.qd=qd;mds.sc=sc_q;mds.ch=crt_h_q;mds.lb=label;mds.ma=mode_a;mds.eg=edge_q

    begin_frame(canvas,qx*.25,qy*.25,qd*.001,crt_h,scale)
    local glyphs,adv=Render.layout(label)
    local size=13
    local width=adv*size
    if width>0 then
        if width>68 then size=size*68/width;width=68 end
        mode_ink[4]=mode_a
        draw_glyph_run(glyphs,146-width/2,44-13/2,size,mode_ink,edge)
    end
    local cap=bucket_cap(cur_used,RS.mode_cap,scan_on and 384 or 256,128,scan_on and Render.MODE_BUDGET or ModeGlyphs.budget)
    RS.mode_cap=cap
    RS.mode_active=true
    pad(canvas,cur_used,cap)
    canvas:finish()
end
function Render.draw_reload(canvas,v,pose,scale,opacity)
    if not canvas then return end
    local crt_h=pose.crt_height or 1
    opacity=opacity*(pose.crt_gain or 1)
    local hint_a=v.reload_prompt and floor(240*opacity*(v.blink_alpha or 1)) or 0
    if hint_a<=0 then
        if RS.reload_active then
            canvas:clear();RS.reload_active=false;RS.reload_cap=0;RS.rls.v=nil
        end
        return
    end
    local scan_on=(pose.scan_enabled~=false) and (pose.crt_phase~=nil)
    local raw_edge=scan_on and (pose.crt_phase*88) or nil
    -- Reload prompt sits in y=[-25,-5] (wrapped edge-88), crossed only when raw_edge in (62, 87.5).
    local edge=(raw_edge and raw_edge>62 and raw_edge<87.5) and raw_edge or nil

    local qx=floor(pose.x*4+.5)
    local qy=floor(pose.y*4+.5)
    local qd=floor(Core.clamp(pose.depth or .15,.05,.35)*1000+.5)
    local sc_q=floor(scale*1000+.5)
    local crt_h_q=floor(crt_h*1000+.5)
    local edge_q=edge and floor(edge*4+.5) or -1
    local red=v.ammo_red==true
    local rls=RS.rls
    if rls.v and RS.reload_active and RS.reload_cap>0 and rls.qx==qx and rls.qy==qy and rls.qd==qd
        and rls.sc==sc_q and rls.ch==crt_h_q and rls.ha==hint_a and rls.rd==red and rls.eg==edge_q then
        return
    end
    rls.v=true;rls.qx=qx;rls.qy=qy;rls.qd=qd;rls.sc=sc_q;rls.ch=crt_h_q;rls.ha=hint_a;rls.rd=red;rls.eg=edge_q

    begin_frame(canvas,qx*.25,qy*.25,qd*.001,crt_h,scale)
    if red then hint_ink[1],hint_ink[2],hint_ink[3]=246,100,86
    else hint_ink[1],hint_ink[2],hint_ink[3]=225,230,228 end
    hint_ink[4]=hint_a
    for i=1,4 do
        local a=RELOAD_BOX_LINES[i]
        draw_line(a[1],a[2],a[3],a[4],1.2,hint_ink,edge,false)
    end
    local key_sz=RELOAD_KEY_ADV*16>12 and 16*12/(RELOAD_KEY_ADV*16) or 16
    draw_glyph_run(RELOAD_KEY_GLYPHS,6,-23,key_sz,hint_ink,edge)
    local txt_sz=RELOAD_TEXT_ADV*15>90 and 15*90/(RELOAD_TEXT_ADV*15) or 15
    draw_glyph_run(RELOAD_TEXT_GLYPHS,27,-22,txt_sz,hint_ink,edge)
    local cap=bucket_cap(cur_used,RS.reload_cap,scan_on and 576 or 448,64,Render.RELOAD_BUDGET)
    RS.reload_cap=cap
    RS.reload_active=true
    pad(canvas,cur_used,cap)
    canvas:finish()
end
