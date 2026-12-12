-- Canonical encoding for hashing (REQ-LOG-05): sorted keys, tagged types, same bytes on every client.
local _, ns = ...

local Codec = {}
ns.Codec = Codec

local format, floor, sort, concat = string.format, math.floor, table.sort, table.concat

local function keyLess(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    return a < b
end

local function encode(v, out)
    local tv = type(v)
    if tv == "string" then
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif tv == "number" then
        if v == floor(v) and v > -2 ^ 53 and v < 2 ^ 53 then
            out[#out + 1] = "i" .. format("%.0f", v) .. ";"
        else
            out[#out + 1] = "f" .. format("%.17g", v) .. ";"
        end
    elseif tv == "boolean" then
        out[#out + 1] = v and "T" or "F"
    elseif tv == "nil" then
        out[#out + 1] = "N"
    elseif tv == "table" then
        local keys = {}
        for k in pairs(v) do
            local tk = type(k)
            if tk ~= "string" and tk ~= "number" then error("Codec: bad key type " .. tk) end
            keys[#keys + 1] = k
        end
        sort(keys, keyLess)
        out[#out + 1] = "{"
        for i = 1, #keys do
            encode(keys[i], out)
            encode(v[keys[i]], out)
        end
        out[#out + 1] = "}"
    else
        error("Codec: cannot encode " .. tv)
    end
end

function Codec.Encode(v)
    local out = {}
    encode(v, out)
    return concat(out)
end
