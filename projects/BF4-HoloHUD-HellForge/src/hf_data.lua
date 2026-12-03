-- HellForge-native identity + typed network values. No MDL or Data Hub globals.
local HFData={}
function HFData.new(E,bridge)
    local self={epoch=0};local G,N=E.GameSession or {},E.Network or {}
    local types,by_resource={},{}
    local slots={'primary','secondary','support'}
    for _,t in ipairs(WeaponData.types) do types[#types+1]=t;local r=EngineData.units[t.id];if r then by_resource[r]=t end end
    for _,t in ipairs(EngineData.packs) do types[#types+1]=t end
    local AT={name=EngineData.avatar.name,fields=EngineData.avatar_fields}
    local function norm(v)
        if type(v)=='number' then v=string.format('%x',v) end
        return type(v)=='string' and v:lower():gsub('^0x',''):gsub('^0+','') or nil
    end
    local function has(t,k)local r=WeaponData.roles[k];return r and t.roles:find(r.letter,1,true)~=nil end
    function self:reset()
        self.epoch=self.epoch+1;self.avatar=nil;self.player=nil;self.context=nil;self.session=nil
        self.classified={};self.classified_count=0;self.schemas={};self.status='waiting';self.next_read=0
        self.last_snapshot=nil;self.weapon_reasons={}
    end
    self:reset()
    local function schema(t)
        if self.schemas[t.name]~=nil then return self.schemas[t.name] end
        local info=Core.call(N.object_info,t.name)
        if type(info)~='table' or type(info.fields)~='table' then return false end
        local f={};for _,v in pairs(info.fields) do if type(v)=='table' and norm(v.id) then f[norm(v.id)]=true end end
        local need=t.fields or {}
        if t.roles then need={};for _,r in pairs(WeaponData.roles) do if t.roles:find(r.letter,1,true) then need[r.name]=r.id end end end
        for _,id in pairs(need) do if not f[norm(id)] then self.schemas[t.name]=false;return false end end
        self.schemas[t.name]=true;return true
    end
    local function alive(id,t)
        return id~=nil and id>=0 and id<32767 and Core.call(G.game_object_exists,self.session,id)==true
            and Core.call(G.game_object_is_type,self.session,id,t.name)==true and schema(t)
    end
    local function raw(id,t,name)
        if alive(id,t) then return Core.call(G.game_object_field,self.session,id,name) end
    end
    local function field(id,t,k)
        if has(t,k) then return raw(id,t,WeaponData.roles[k].name) end
    end
    local function xyz(v)
        if not v then return nil end
        local x,y,z=Core.call(E.Vector3 and E.Vector3.to_elements,v)
        if Core.number(x) and Core.number(y) and Core.number(z) then return {x=x,y=y,z=z} end
    end
    local function classify(item)
        if not item or not item.network then return nil end
        local key=tostring(item.entity)..'/'..tostring(item.network)..'/'..tostring(item.resource)
        local o=self.classified[key]
        if not o then
            if self.classified_count>=128 then self.classified={};self.classified_count=0 end
            o={cursor=1};self.classified[key]=o;self.classified_count=self.classified_count+1
        end
        if o.type then if alive(item.network,o.type) then return o.type end;o.type=nil;o.cursor=1 end
        local likely=by_resource[item.resource]
        if likely and alive(item.network,likely) then o.type=likely;return likely end
        for _=1,32 do
            local t=types[o.cursor];if not t then o.cursor=1;break end;o.cursor=o.cursor+1
            if alive(item.network,t) then o.type=t;return t end
        end
    end
    local function count(v)return Core.number(v) and v>=0 and math.floor(v+.5) or nil end
    local function positive(v)return Core.number(v) and v>0 and v or nil end
    local function weapon(item,slot,peer)
        local t=classify(item)
        if not t or t.pack or not alive(item.network,t) then
            self.weapon_reasons[item.entity]='type/schema pending';return nil
        end
        local actual_owner=has(t,'owner')and field(item.network,t,'owner')or nil
        if has(t,'owner')and norm(actual_owner)~=norm(peer)then
            self.weapon_reasons[item.entity]='owner='..tostring(actual_owner)..' expected='..tostring(peer);return nil
        end
        slot=slots[t.slot]or slot
        if not slot then self.weapon_reasons[item.entity]='selection has no weapon slot';return nil end
        local id=item.network
        local w={entity=item.entity,network_id=id,network_type=t.id,resource=item.resource,slot=slot,held=true}
        local selected=field(id,t,'selected');local n=field(id,t,'rounds');local chamber=field(id,t,'chamber')
        local mags=count(field(id,t,'magazines'));local spare=count(field(id,t,'spare'))
        local heat=has(t,'heat') and not has(t,'rounds')
        local fed=not heat and not has(t,'rounds') and not has(t,'slot0') and has(t,'reload_stage')
        w.backpack_fed=fed or WeaponData.packres[t.id]==true;w.direct_backpack=fed
        if heat then
            w.ammo_type='heat';w.heat={value=field(id,t,'heat'),max=positive(item.heat),sinks=mags}
            w.capacity=positive(item.heat)
        else
            if not Core.number(n) and has(t,'slot0') then
                n=field(id,t,selected==1 and 'slot1' or 'slot0')
                if t.id=='bd5f17dd' then local other=field(id,t,'slot1');if Core.number(n) and Core.number(other) then n=n+other end end
            end
            if Core.number(n) then
                w.rounds=count(n+(chamber==false and 1 or 0));w.ammo_type=has(t,'magazines') and 'magazine' or 'rounds'
                w.mags=mags or spare
                w.capacity=has(t,'rounds') and positive(item.magazine) or positive(selected==1 and item.feed1 or item.feed0)
                if t.id=='bd5f17dd' and positive(item.feed0) and positive(item.feed1) then w.capacity=item.feed0+item.feed1 end
                -- Capacity is a runtime HellForge record, not a nominal weapon-name lookup.
                if not w.capacity then w.capacity=positive(item.magazine) end
            end
        end
        local reload=field(id,t,'reload_stage');w.reload={active=Core.number(reload) and reload~=0}
        return w
    end
    function self:sample(now)
        local snap,why=bridge:read(now)
        if not snap or not snap.in_mission or snap.status~=10 or not snap.avatar or snap.avatar==0 then
            if self.player then self:reset() end
            self.status=why or ('native-status-'..tostring(snap and snap.status));return nil,self.status
        end
        local session=Core.call(N.game_session)
        if not session or Core.call(G.in_session,session)~=true then self:reset();self.status='no-session';return nil,self.status end
        local context=tostring(session)..'/'..tostring(snap.avatar)..'/'..snap.peer
        if self.context~=context then self:reset();self.context=context;self.session=session;self.avatar=snap.avatar end
        self.last_snapshot=snap;self.weapon_reasons={}
        if norm(Core.call(N.peer_id))~=norm(snap.peer) then self.player=nil;self.status='local-peer-mismatch';return nil,self.status end
        if not alive(snap.network,AT) then self.player=nil;self.status='avatar-schema-mismatch';return nil,self.status end
        local p={entity=snap.avatar,network=snap.network,unit=snap.unit,peer=snap.peer,epoch=self.epoch,source='hellforge-sdk',loadout={},weapons={},
            alive=snap.health~=nil and snap.health>=0 and snap.life<2,life=snap.life,health=snap.health,health_max=snap.health_max,
            position=xyz(raw(snap.network,AT,'position')),stims=raw(snap.network,AT,'ei6_t2'),grenades=raw(snap.network,AT,'du7kbt')}
        for i,slot in ipairs(slots) do
            local item=snap.inventory[i]
            if item then
                local w=weapon(item,slot,snap.peer)
                if w then w.held=item.entity==snap.held;p.loadout[w.slot]=w;p.weapons[w.slot]=w.entity end
            end
        end
        local item=snap.weapon
        if item and item.entity==snap.held then
            for slot,w in pairs(p.loadout) do if w.entity==item.entity then p.weapon=w end end
            if not p.weapon then p.weapon=weapon(item,slots[snap.selection],snap.peer)end
            if p.weapon then
                p.weapon.held=true;p.loadout[p.weapon.slot]=p.weapon;p.weapons[p.weapon.slot]=p.weapon.entity
            end
        end
        local pack=snap.inventory[4];local pt=classify(pack)
        if pack and pt and pt.pack and alive(pack.network,pt) then
            local carry=field(pack.network,pt,'carry');local own=field(pack.network,pt,'owner')
            if (not has(pt,'owner') or norm(own)==norm(p.peer)) and (not has(pt,'carry') or (Core.number(carry) and carry%4==0)) and has(pt,'remaining') then
                p.backpack={entity=pack.entity,count=count(field(pack.network,pt,'remaining')),max=positive(pack.deposit)}
                -- Vanilla capacity is only a hint for packs whose SDK has no Deposit layout; keep it explicit.
                if not p.backpack.max then p.backpack.max=positive(EngineData.seed.pack[pt.id]);p.backpack.max_source='vanilla-observation' end
                if p.weapon and p.weapon.backpack_fed then p.weapon.mags_backpack=p.backpack.count end
                if p.weapon and p.weapon.direct_backpack then
                    p.weapon.category=3;p.weapon.ammo_type=nil;p.weapon.rounds=nil
                end
            end
        end
        local flags=raw(snap.network,AT,'gz3n3yj');local word=type(flags)=='table' and flags[2]
        local aiming=type(word)=='string' and #word==16 and math.floor((tonumber(word:sub(12,12),16) or 0)/4)%2==1
        self.aim_data={aiming=aiming};self.player=p;self.status='ready';return p,'ready'
    end
    function self:backpacks()
        local p=self.player;local b=p and p.backpack
        if not b then return {} end
        return {{peer=p.peer,is_local=true,backpack={entity=b.entity,count=b.count,max=b.max,owned=true,type='deposit'}}}
    end
    function self:child_capacity(network)
        local item=bridge:network_item(network)
        return item and (positive(item.magazine) or positive(item.feed0)) or nil
    end
    function self:diagnostic()
        local s=self.last_snapshot;if not s then return self.status end
        local w=s.weapon
        return 'held='..tostring(s.held)..' selection='..tostring(s.selection)
            ..' item='..tostring(w and w.entity)..' network='..tostring(w and w.network)
            ..' resource='..tostring(w and w.resource)..' reason='..tostring(w and self.weapon_reasons[w.entity])
    end
    return self
end
