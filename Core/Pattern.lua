-- Blizzard format strings ("%s receives loot: %s.", "%2$s ... %1$s") to matchers (REQ-ITEM-02).
local _, ns = ...

local Pattern = {}
ns.Pattern = Pattern

-- Returns a function(msg) -> captures in argument order (table), or nil.
function Pattern.FromFormat(fmt)
    if type(fmt) ~= "string" or fmt == "" then return function() return nil end end
    local order, i = {}, 0
    local p = fmt:gsub("%%(%d)%$([sd])", function(pos, kind)
        order[#order + 1] = tonumber(pos)
        return kind == "d" and "\1" or "\2"
    end)
    p = p:gsub("%%([sd])", function(kind)
        i = i + 1
        order[#order + 1] = i
        return kind == "d" and "\1" or "\2"
    end)
    p = p:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("\1", "(%%d+)"):gsub("\2", "(.+)")
    p = "^" .. p .. "$"
    return function(msg)
        if type(msg) ~= "string" then return nil end
        local caps = { msg:match(p) }
        if #caps == 0 then return nil end
        local out = {}
        for k, pos in ipairs(order) do out[pos] = caps[k] end
        return out
    end
end
