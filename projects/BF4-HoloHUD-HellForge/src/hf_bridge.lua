-- Safe, lazy access to the HellForge-owned bridge DLL. Never load an arbitrary DLL into the game.
local HFBridge={}
function HFBridge.new()
    local self={next_retry=0,status='waiting-native-bridge'}
    function self:open(now)
        if self.api then return true end
        if now<self.next_retry then return false end
        self.next_retry=now+2
        local ok,err=pcall(function()
            local ffi=require('ffi')
            pcall(ffi.cdef,[[void *GetModuleHandleA(const char*);void *GetProcAddress(void*,const char*);
                typedef struct Bf4Item {uint32_t entity,network,unit,flags;char resource[24];float magazine,feed0,feed1,heat,deposit;} Bf4Item;
                typedef struct Bf4Snapshot {uint32_t size,abi,status,in_mission;uint32_t avatar,network,unit,life,selection,held;
                    int32_t health,health_max;char peer[24];Bf4Item inventory[4];Bf4Item weapon;uint32_t read_calls;} Bf4Snapshot;]])
            local k=ffi.load('kernel32');local h=k.GetModuleHandleA('bf4hud_hf.dll')
            assert(h~=nil,'HellForge native bridge has not loaded')
            local function symbol(n,t)local p=k.GetProcAddress(h,n);assert(p~=nil,n..' unavailable');return ffi.cast(t,p)end
            local abi=symbol('bf4hud_bridge_abi','uint32_t (*)(void)');assert(abi()==1,'bridge ABI/build unavailable')
            self.ffi=ffi;self.buffer=ffi.new('Bf4Snapshot[1]');self.item_buffer=ffi.new('Bf4Item[1]')
            self.api=symbol('bf4hud_snapshot','int (*)(Bf4Snapshot*,uint32_t,double)')
            self.item_api=symbol('bf4hud_network_item','int (*)(uint32_t,Bf4Item*,uint32_t)')
        end)
        if not ok then self.status=tostring(err);return false end
        self.status='ready';return true
    end
    local function valid(v)local n=tonumber(v);if Core.number(n) and n>=0 then return n end end
    function self:item(v)
        if tonumber(v.entity)==0 then return nil end
        return {entity=tonumber(v.entity),network=tonumber(v.network),unit=tonumber(v.unit),resource=self.ffi.string(v.resource),
            magazine=valid(v.magazine),feed0=valid(v.feed0),feed1=valid(v.feed1),heat=valid(v.heat),deposit=valid(v.deposit)}
    end
    function self:read(now)
        if not self:open(now) then return nil,self.status end
        if self.api(self.buffer,self.ffi.sizeof(self.buffer[0]),now)~=1 then return nil,'native-read-failed' end
        local v=self.buffer[0];local inventory={}
        for i=0,3 do inventory[i+1]=self:item(v.inventory[i]) end
        return {status=tonumber(v.status),in_mission=v.in_mission==1,avatar=tonumber(v.avatar),network=tonumber(v.network),
            unit=tonumber(v.unit),life=tonumber(v.life),health=valid(v.health),health_max=valid(v.health_max),
            peer=self.ffi.string(v.peer),selection=tonumber(v.selection),held=tonumber(v.held),inventory=inventory,
            weapon=self:item(v.weapon),read_calls=tonumber(v.read_calls)}
    end
    function self:network_item(network)
        if not self.item_api then return nil end
        if self.item_api(network,self.item_buffer,self.ffi.sizeof(self.item_buffer[0]))~=1 then return nil end
        return self:item(self.item_buffer[0])
    end
    return self
end
