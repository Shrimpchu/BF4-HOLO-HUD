local HFSettings={}
function HFSettings.new(config)
    local self={specs=Core.hud_options}
    local menu=Core.option_menu(config,'bf4.holo-hud')
    local by_key={}
    for _,s in ipairs(self.specs) do
        by_key[s.key]=s
        if config[s.key]==nil then config[s.key]=s.default end
    end
    local base=type(os)=='table' and type(os.getenv)=='function' and os.getenv('LOCALAPPDATA')
    local path=base and (base..'/BF4-HoloHUD-HellForge.ini')
    local function load()
        if not path then return end
        local f=io.open(path,'r');if not f then return end
        local content=f:read(8192) or '';f:close()
        for key,text in content:gmatch('([%w_]+)%s*=%s*([^\r\n]+)') do
            local s=by_key[key]
            if s then
                local v=tonumber(text)
                if text=='true' then v=true elseif text=='false' then v=false end
                v=Core.option_value(s,v)
                if v~=nil then config[key]=v end
            end
        end
    end
    Core.call(load)
    function self:save()
        if not path then return end
        pcall(function()
            local lines={}
            for _,s in ipairs(self.specs) do lines[#lines+1]=s.key..'='..tostring(config[s.key]) end
            local f=io.open(path,'w');if f then f:write(table.concat(lines,'\n')..'\n');f:close() end
        end)
    end
    function self:set(key,value)
        local v=Core.option_value(by_key[key],value)
        if v==nil or v==config[key] then return end
        config[key]=v
        if menu.api and type(menu.api.set)=='function' then Core.call(menu.api.set,'bf4.holo-hud.'..key,v) end
    end
    function self:update(now) menu:update(now) end
    return self
end
