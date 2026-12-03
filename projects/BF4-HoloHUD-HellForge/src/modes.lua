-- Read-only, version-scoped network settings adapter.
-- Field/type facts derive from NarrowHUD by luka189 (license included).
-- Never use Hub entity IDs as GameSession network object IDs.
local Modes={}
function Modes.new(engine)
    local self={next_scan=0,session=nil,context=nil,candidates={},classified={},verified={},rates={},selectors={}}
    local G,N=engine.GameSession or {},engine.Network or {}
    local slots={primary=1,secondary=2,support=3}
    local groups={[0]={},[1]={},[2]={},[3]={}}
    for _,t in ipairs(WeaponData.types) do
        if t.roles:find('n',1,true) then groups[t.slot][#groups[t.slot]+1]=t end
    end
    local barrels={['3244dc49']={'步枪','榴弹'},['8fcdd35c']={'步枪','霰弹'}}
    local programmed={['7bfb2e06']={'高爆反坦','高射'},['8a3c6fee']={'高射','集束炸弹'},b2bfd847={'高爆反坦','高爆'}}
    local function norm(value)
        if type(value)=='number' then value=string.format('%x',value) end
        if type(value)=='string' then return value:lower():gsub('^0x',''):gsub('^0+','') end
    end
    local function field(session,id,t,key)
        local r=WeaponData.roles[key]
        if r and t.roles:find(r.letter,1,true) then return Core.call(G.game_object_field,session,id,r.name) end
    end
    local function valid(t)
        if self.verified[t.id]~=nil then return self.verified[t.id] end
        local info=Core.call(N.object_info,t.name)
        if type(info)~='table' or type(info.fields)~='table' then return false end
        local available={}
        for _,v in pairs(info.fields) do if type(v)=='table' and norm(v.id) then available[norm(v.id)]=true end end
        for _,key in ipairs({'carry','owner','floor','fire_mode','rpm','options','rounds','chamber','slot0','slot1','selected','heat','underbarrel','magazines','spare'}) do
            local role=WeaponData.roles[key]
            if t.roles:find(role.letter,1,true) and not available[norm(role.id)] then self.verified[t.id]=false;return false end
        end
        self.verified[t.id]=true;return true
    end
    function self:reset()
        self.next_scan=0;self.candidates={};self.classified={};self.verified={};self.session=nil;self.context=nil;self.rates={};self.selectors={}
        self.binding=nil;self.weapon=nil;self.phase=1;self.scanning=false;self.bindings={};self.children={}
    end
    function self:read(p,clock,build,context)
        -- Decline supplemental reads after a game update; the normal Hub HUD still works.
        if not WeaponData.builds[tostring(build)] then return nil,'network-build-mismatch' end
        local w=p.weapon
        if type(w)~='table' or not slots[w.slot] then return nil,'no-weapon-slot' end
        local session=Core.call(N.game_session)
        if not session or Core.call(G.in_session,session)~=true then return nil,'no-session' end
        if self.session~=session or self.context~=context then self:reset();self.session=session;self.context=context end
        local owner=Core.call(N.peer_id)
        if not norm(owner) or norm(owner)~=norm(p.peer) then return nil,'owner-unavailable' end
        -- A Hub-held support entity with no local ammo pool may consume its backpack directly.
        -- Network IDs are still classified/owned/carried below; never equate Hub and network IDs.
        local inventory=type(p.loadout)=='table' and p.loadout.support
        local direct_pack=w.slot=='support' and w.ammo_type==nil and w.category==3
            and type(p.weapons)=='table' and p.weapons.support==w.entity
            and type(inventory)=='table' and inventory.entity==w.entity and inventory.held==true
            and inventory.ammo_type==nil and inventory.rounds==nil

        if self.weapon~=w.entity then self.binding=self.bindings[w.entity];self.weapon=w.entity;self.phase=1;self.scanning=false end
        if p.source=='hellforge-sdk' and w.network_id and w.network_type then
            for _,t in ipairs(WeaponData.types) do if t.id==w.network_type then
                self.binding={id=w.network_id,type=t};break
            end end
        end
        local bound=self.binding
        if bound then
            local t,id=bound.type,bound.id
            local identity_ok=Core.call(G.game_object_exists,session,id)==true and
                Core.call(G.game_object_is_type,session,id,t.name)==true and valid(t)
            if identity_ok then
                local carry=field(session,id,t,'carry');local floor=field(session,id,t,'floor')
                local inv=p.loadout and p.loadout[w.slot]
                local carried=t.roles:find('k',1,true) and Core.number(carry) and carry%4==0
                if not t.roles:find('k',1,true) then
                    carried=type(inv)=='table' and inv.entity==w.entity and inv.held==true
                    if t.slot==0 then
                        for slot,other in pairs(p.loadout or {}) do
                            if slot~=w.slot and type(other)=='table' and other.rounds==w.rounds then carried=false end
                        end
                    end
                end
                identity_ok=carried and norm(field(session,id,t,'owner'))==norm(owner) and (floor==nil or floor==32767)
            end
            if not identity_ok then self.bindings[w.entity]=nil;self.binding=nil;bound=nil end
        end
        -- Once corroborated, retain identity while firing/reloading changes ammo between samples.
        -- Drop it on weapon, owner, type, carry state, session or avatar changes.
        if not bound and p.source=='hellforge-sdk' then return nil,'sdk-binding-invalid' end
        if not bound then
        if not self.scanning and clock<self.next_scan then return nil,'retry-backoff' end
        if not self.scanning and clock>=self.next_scan then
            self.scanning=true;self.phase=1
            self.next_scan=clock+.5
            local ids=Core.call(G.objects_owned_by,session,owner)
            local present={};for _,v in pairs(p.loadout or {}) do if type(v)=='table' then present[v.entity or false]=true end end
            for key in pairs(self.bindings) do if not present[key] and key~=w.entity then self.bindings[key]=nil end end
            self.candidates={}
            local seen={}
            for _,id in pairs(type(ids)=='table' and ids or {}) do
                if Core.number(id) and id>=0 and id<32767 and id==math.floor(id) and not seen[id] then
                    seen[id]=true
                    -- Enumerate IDs only. Never probe fields on an untyped object:
                    -- native field lookup is not protected by Lua pcall from engine faults.
                    self.candidates[#self.candidates+1]=id
                end
            end
            for id in pairs(self.classified) do if not seen[id] then self.classified[id]=nil end end
            for id in pairs(self.children) do if not seen[id] then self.children[id]=nil end end
        end
        local found,budget,pending=nil,256,false
        local typed,owned,ammo_matches=0,0,0
        for _,id in ipairs(self.candidates) do
            if Core.call(G.game_object_exists,session,id)==true then
                local record=self.classified[id] or {progress={}};self.classified[id]=record
                if record.type and Core.call(G.game_object_is_type,session,id,record.type.name)~=true then record={progress={}};self.classified[id]=record end
                if not record.type then
                    local group=self.phase==1 and slots[w.slot] or 0
                    local list=groups[group]
                    local cursor=record.progress[group] or 1
                    while cursor<=#list do
                        if budget<=0 then pending=true;break end
                        local t=list[cursor];cursor=cursor+1;budget=budget-1
                        if Core.call(G.game_object_is_type,session,id,t.name)==true then record.type=t;break end
                    end
                    record.progress[group]=cursor
                end
                local t=record.type
                if t and (t.slot==0 or t.slot==slots[w.slot]) and valid(t) then
                    typed=typed+1
                    local carry=field(session,id,t,'carry');local floor=field(session,id,t,'floor')
                    local local_owner=field(session,id,t,'owner')
                    local rounds=field(session,id,t,'rounds')
                    if not Core.number(rounds) then
                        local selected=field(session,id,t,'selected')
                        rounds=field(session,id,t,selected==1 and 'slot1' or 'slot0')
                    end
                    if Core.number(rounds) and field(session,id,t,'chamber')==false then rounds=rounds+1 end
                    local same=Core.number(rounds) and rounds==w.rounds
                    if direct_pack and t.slot==3 and t.roles:find('l',1,true)
                        and not t.roles:find('r',1,true) and not t.roles:find('a',1,true)
                        and not t.roles:find('h',1,true) then same=true end

                    if w.ammo_type=='heat' then
                        local h=field(session,id,t,'heat')
                        local hv=type(w.heat)=='table' and w.heat.value
                        same=Core.number(h) and Core.number(hv) and math.abs(h-hv)<.001
                    end
                    if norm(local_owner)==norm(owner) then owned=owned+1;if same then ammo_matches=ammo_matches+1 end end
                    local exclusive=true
                    -- Unmapped types require a unique inventory-ammo signature as well.
                    -- Never guess if another equipped weapon has the same current count.
                    if t.slot==0 then
                        if type(p.loadout)~='table' then exclusive=false end
                        for slot,other in pairs(p.loadout or {}) do
                            if slot~=w.slot and type(other)=='table' and
                                ((w.ammo_type=='heat' and other.ammo_type=='heat') or
                                 (w.ammo_type~='heat' and other.rounds==w.rounds)) then exclusive=false end
                        end
                    end
                    local has_carry=t.roles:find('k',1,true)~=nil
                    local inv=type(p.loadout)=='table' and p.loadout[w.slot]
                    local carry_ok=has_carry and Core.number(carry) and carry%4==0
                    if not has_carry then
                        -- Some pistol types have no carry field. Only mapped inventory slots
                        -- with the held Hub entity may use ownership + unique ammo correlation.
                        carry_ok=(t.slot==0 or t.slot==slots[w.slot]) and type(inv)=='table' and inv.held==true and inv.entity==w.entity
                    end
                    if exclusive and carry_ok and norm(local_owner)==norm(owner)
                        and (floor==nil or floor==32767) and same then
                        if found then return nil,'ambiguous-weapon' end
                        found={id=id,type=t}
                    end
                end
            else self.classified[id]=nil end
        end
        self.diagnostic='typed:'..typed..',owned:'..owned..',ammo:'..ammo_matches
        if pending then return nil,'classifying' end
        if not found and self.phase==1 then self.phase=2;return nil,'classifying-generic' end
        self.scanning=false
        if not found then
            -- Failed lookups during spawn/linking must not be cached for the whole mission.
            -- Back off before a new pass, so retries do not hammer the native API.
            self.next_scan=clock+2
            for _,record in pairs(self.classified) do
                if not record.type then record.progress={} end
            end
            return nil,'unmatched-weapon'
        end
        self.binding=found;self.bindings[w.entity]=found
        end
        local t,id=self.binding.type,self.binding.id
        local fm=field(session,id,t,'fire_mode')
        local options=field(session,id,t,'options')
        local rpm=field(session,id,t,'rpm')
        local d={hash=t.id,network_id=id,packfed=WeaponData.packres[t.id]==true,raw_fire=fm}
        local known=WeaponData.modes[t.id] or self.selectors[t.id] or ''
        if Core.number(fm) and fm%8>=1 and fm%8<=4 then
            local token=tostring(fm%8)
            if not (','..known..','):find(','..token..',',1,true) then known=known=='' and token or known..','..token end
            self.selectors[t.id]=known
        end
        -- Fixed selectors are still meaningful. Ammo-only weapons retain their ammo page.
        if Core.number(fm) and math.floor(fm/8)%2==0 then
            local selected=fm%8
            if (selected>=1 and selected<=4) or (t.id=='26acc614' and (selected==5 or selected==6)) then
                d.fire={kind='fire',value=selected}
            end
        end
        if t.id=='6b2c3bed' then
            d.fire=nil
            if Core.number(options) then
                local choice=math.floor(options/256)%4
                if choice<=1 then d.extra={kind='ammo',value=choice+1,label=choice==0 and '部署' or '引爆'} end
            end
        elseif programmed[t.id] and Core.number(options) then
            local selected=math.floor(options/4)%4
            if selected==0 or selected==1 then d.extra={kind='ammo',value=selected+1,label=programmed[t.id][selected+1]} end
        elseif Core.number(rpm) and rpm>0 then
            local rate=self.rates[t.id] or {value=rpm,fm=fm,stable=0,known={}}
            if rate.fm~=fm then rate.value=rpm;rate.fm=fm;rate.stable=0 end
            if math.abs(rate.value-rpm)<1.5 then rate.stable=rate.stable+1
            else
                local cold=math.abs(rate.value*.9-rpm)<1.5 or math.abs(rpm*.9-rate.value)<1.5
                if rate.stable>=3 and not cold then rate.known[math.floor(rate.value+.5)]=true;rate.pending=true end
                rate.value=rpm;rate.stable=0
            end
            if rate.pending and rate.stable>=3 then rate.known[math.floor(rpm+.5)]=true;rate.adjustable=true;rate.pending=nil end
            self.rates[t.id]=rate
            local exact,cold=nil,nil
            for token in tostring(WeaponData.rpmbase[t.id] or ''):gmatch('[^,]+') do
                local base=tonumber(token)
                if base and math.abs(base-rpm)<1.5 then exact=base end
                if base and math.abs(base*.9-rpm)<1.5 then cold=base end
            end
            -- Use known settings only; instantaneous or debuffed RPM is not a setting.
            for base in pairs(rate.known) do
                if math.abs(base-rpm)<1.5 then exact=base end
                if math.abs(base*.9-rpm)<1.5 then cold=base end
            end
            local selected_rate=exact or cold
            -- Known adjustable weapons remain readable when a patch/attachment changes their RPM presets.
            -- The verified field is the actual rate; do not wait for two user switches to learn new presets.
            if not selected_rate and WeaponData.rpmadj[t.id] and rpm<=9999 then selected_rate=rpm end
            if (WeaponData.rpmadj[t.id] or rate.adjustable) and selected_rate then
                d.extra={kind='rpm',value=selected_rate}
            end
        end
        if programmed[t.id] and not known:find(',',1,true) then d.fire=nil end
        local names=barrels[t.id]
        if names and Core.number(fm) then
            local secondary=math.floor(fm/8)%2==1
            d.extra={kind='ammo',value=secondary and 2 or 1,label=names[secondary and 2 or 1]}
            if secondary then
                d.alternate=true;d.fire=nil
                local child=field(session,id,t,'underbarrel')
                if Core.number(child) and child>=0 and child<32767 and child==math.floor(child)
                    and Core.call(G.game_object_exists,session,child)==true then
                    local c=self.children[id]
                    if not c or c.id~=child then c={id=child,cursor=1};self.children[id]=c end
                    if c.type and Core.call(G.game_object_is_type,session,child,c.type.name)~=true then c={id=child,cursor=1};self.children[id]=c end
                    if not c.type then
                        for i=1,32 do
                            local candidate=WeaponData.types[c.cursor];if not candidate then break end
                            c.cursor=c.cursor+1
                            if Core.call(G.game_object_is_type,session,child,candidate.name)==true then c.type=candidate;break end
                        end
                    end
                    if c.type and valid(c.type) then
                        local ct=c.type
                        local n=field(session,child,ct,'rounds')
                        if not Core.number(n) then
                            local selection=field(session,child,ct,'selected')
                            n=field(session,child,ct,selection==1 and 'slot1' or 'slot0')
                        end
                        if Core.number(n) and field(session,child,ct,'chamber')==false then n=n+1 end
                        local mags=Core.count(field(session,child,ct,'magazines'))
                        local spare=Core.count(field(session,child,ct,'spare'))
                        local capacity=WeaponData.mag and tonumber(WeaponData.mag[ct.id])
                        d.ammo={rounds=Core.count(n),capacity=capacity,reserve=spare,magazines=mags}
                        if mags~=nil then
                            d.ammo.reserve=mags==0 and 0 or (capacity and capacity>0 and mags*capacity or nil)
                        end
                        local child_mode=field(session,child,ct,'fire_mode')
                        if Core.number(child_mode) and child_mode%8>=1 and child_mode%8<=4 then
                            d.fire={kind='fire',value=child_mode%8}
                        end
                        d.child_id=child;d.child_type=ct.id
                    end
                end
            end
        end
        return d,'matched'
    end
    return self
end
