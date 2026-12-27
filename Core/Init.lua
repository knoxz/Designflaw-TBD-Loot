-- Designflaw <TBD> Loot: namespace and constants. Core files use no WoW API (see specs/README.md).
local _, ns = ...

ns.VERSION = "1.5.1" -- keep equal to the TOC's ## Version (tests/run.py checks it)
ns.PROTOCOL = 2 -- 2: events carry a stream (REQ-LOG-17, REQ-SYNC-22)

ns.DAY = 86400
ns.WEEK = 7 * 86400
ns.HOUR = 3600

-- Plain helpers shared by Core files.
local U = {}
ns.U = U

function U.IsInt(v)
    return type(v) == "number" and v == math.floor(v) and v > -2 ^ 53 and v < 2 ^ 53
end

function U.IsPosInt(v)
    return U.IsInt(v) and v > 0
end

function U.IsName(v)
    return type(v) == "string" and v ~= "" and #v <= 64
end

function U.Keys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

function U.Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- Deep copy of plain data (strings, numbers, booleans, tables). Returns nil for anything else or too deep.
function U.CopyData(v, depth)
    depth = depth or 0
    local tv = type(v)
    if tv == "string" or tv == "number" or tv == "boolean" then return v end
    if tv ~= "table" or depth > 5 then return nil end
    local out = {}
    for k, item in pairs(v) do
        local tk = type(k)
        if tk ~= "string" and tk ~= "number" then return nil end
        local copy = U.CopyData(item, depth + 1)
        if copy == nil then return nil end
        out[k] = copy
    end
    return out
end

function U.IsArrayOf(v, check, maxLen)
    if type(v) ~= "table" then return false end
    local n = #v
    if maxLen and n > maxLen then return false end
    local count = 0
    for k in pairs(v) do
        count = count + 1
        if not U.IsPosInt(k) or k > n then return false end
    end
    if count ~= n then return false end
    for i = 1, n do
        if not check(v[i]) then return false end
    end
    return true
end
