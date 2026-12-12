-- Forever player identity (REQ-NAME-*). Canonical id: "First Last".
local _, ns = ...

local Names = {}
ns.Names = Names

local gsub, match, find, lower = string.gsub, string.match, string.find, string.lower

local function squash(s)
    return lower((gsub(s, "[%s%-]", "")))
end

local function trim(s)
    s = gsub(s, "^%s+", "")
    s = gsub(s, "%s+$", "")
    return (gsub(s, "%s+", " "))
end

-- name: any spelling; serverLabel: GetRealmName() (optional). Returns "First Last", a bare first name, or nil.
function Names.Normalize(name, serverLabel)
    if type(name) ~= "string" then return nil end
    name = trim(name)
    if name == "" then return nil end

    -- drop a trailing "-ServerLabel"
    local before, after = match(name, "^(.*)%-([^%-]+)$")
    if before and before ~= "" and type(serverLabel) == "string" and serverLabel ~= ""
        and squash(after) == squash(serverLabel) then
        name = trim(before)
    end

    if not find(name, " ", 1, true) then
        local first, last, rest = match(name, "^([^%-]+)%-([^%-]+)%-(.+)$")
        if first then
            -- three parts and no known label: the third part is a server label
            name = first .. " " .. last
        else
            first, last = match(name, "^([^%-]+)%-(.+)$")
            if first then name = first .. " " .. last end
        end
    end
    if name == "" then return nil end
    return name
end

-- Spelling for whispers, invites and mail: "First-Last".
function Names.ForWhisper(name)
    local n = Names.Normalize(name)
    if not n then return nil end
    return (gsub(n, " ", "-", 1))
end

-- Spelling for Unit* and group functions: "First Last".
function Names.ForUnit(name)
    return Names.Normalize(name)
end

function Names.FirstName(name)
    local n = Names.Normalize(name)
    return n and match(n, "^(%S+)")
end

-- A bare first name becomes "First Last" if exactly one of the given full names has it (REQ-NAME-05).
function Names.ResolveFirst(name, fullNames)
    local n = Names.Normalize(name)
    if not n or find(n, " ", 1, true) then return n end
    local found
    for _, full in ipairs(fullNames or {}) do
        if Names.FirstName(full) == n then
            if found then return n end
            found = Names.Normalize(full)
        end
    end
    return found or n
end

-- REQ-UI-13: names containing the typed text (case-insensitive, "-" counts as a space), names where a word starts
-- with it first; each group sorted, duplicates dropped, at most max (default 8).
function Names.Match(names, text, max)
    if type(text) ~= "string" then return {} end
    local q = text:lower():gsub("%-", " "):match("^%s*(.-)%s*$")
    if q == "" then return {} end
    local first, rest, seen = {}, {}, {}
    for _, n in ipairs(names or {}) do
        if type(n) == "string" and not seen[n] then
            seen[n] = true
            local l = n:lower()
            local pos = l:find(q, 1, true)
            if pos then
                if pos == 1 or l:sub(pos - 1, pos - 1) == " " then first[#first + 1] = n else rest[#rest + 1] = n end
            end
        end
    end
    table.sort(first)
    table.sort(rest)
    local out = {}
    for _, group in ipairs({ first, rest }) do
        for _, n in ipairs(group) do
            if #out < (max or 8) then out[#out + 1] = n end
        end
    end
    return out
end
