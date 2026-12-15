-- WoW adapters: events, time, names, guild, group, secret-value guards, debug log.
local _, ns = ...
local Names = ns.Names

local Env = {}
ns.Env = Env

local build = select(4, GetBuildInfo())
Env.isForever = build and build >= 16000 and build < 17000 or false

------------------------------------------------------------------------
-- Events and internal callbacks
------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, event, ...)
        if not ok then
            Env.Debug("error in " .. event .. ": " .. tostring(err))
            geterrorhandler()(err)
        end
    end
end)

function Env.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        if not event:find("^TBD_") then frame:RegisterEvent(event) end
    end
    table.insert(handlers[event], fn)
end

-- Internal messages (names start with TBD_), e.g. TBD_STATE after the state changed.
function Env.Fire(event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, event, ...)
        if not ok then geterrorhandler()(err) end
    end
end

------------------------------------------------------------------------
-- Secret values (CLAUDE.md: guard every value that may be secret)
------------------------------------------------------------------------
local canaccess = _G.canaccessvalue
local issecret = _G.issecretvalue

function Env.Readable(v)
    if v == nil then return true end
    if issecret then
        local ok, secret = pcall(issecret, v)
        if ok and secret then return false end
    end
    if canaccess then
        local ok, can = pcall(canaccess, v)
        if ok and not can then return false end
    end
    return true
end

-- The value if readable, else nil.
function Env.Safe(v)
    if Env.Readable(v) then return v end
    return nil
end

------------------------------------------------------------------------
-- Time, identity
------------------------------------------------------------------------
function Env.Now()
    return GetServerTime()
end

function Env.ServerLabel()
    return GetRealmName and GetRealmName() or nil
end

function Env.Normalize(name)
    return Names.Normalize(Env.Safe(name), Env.ServerLabel())
end

-- "First Last" of a unit. A server label in place of a last name is dropped.
function Env.UnitCanonical(unit)
    local first, last = UnitName(unit)
    first, last = Env.Safe(first), Env.Safe(last)
    if type(first) ~= "string" or first == "" or first == UNKNOWNOBJECT then return nil end
    local label = Env.ServerLabel()
    if type(last) == "string" and last ~= "" and not first:find("[ %-]")
        and not (label and Names.Normalize("x-" .. last, label) == "x") then
        return first .. " " .. last
    end
    return Env.Normalize(first)
end

local me
function Env.Me()
    if not me then me = Env.UnitCanonical("player") end
    return me
end

function Env.GuildName()
    if not IsInGuild() then return nil end
    local name = Env.Safe((GetGuildInfo("player")))
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

------------------------------------------------------------------------
-- Classes (REQ-UI-19): name -> class file ("DRUID"), kept account-wide in TBDLootDB.classes
------------------------------------------------------------------------
local classes, classesChanged = {}, false
function Env.UseClassCache(t) classes = t end

function Env.LearnClass(name, classFile)
    classFile = Env.Safe(classFile)
    if type(name) ~= "string" or type(classFile) ~= "string" or classFile == "" then return end
    classFile = classFile:upper()
    if classes[name] ~= classFile then
        classes[name] = classFile
        classesChanged = true
    end
end

function Env.LearnUnitClass(unit, name)
    name = name or Env.UnitCanonical(unit)
    if name and UnitClass then Env.LearnClass(name, select(2, UnitClass(unit))) end
end

function Env.ClassOf(name) return classes[name] end

-- "ffrrggbb" of a class, or nil
function Env.ClassHex(classFile)
    local c = classFile and (_G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS or {})[classFile]
    if not c then return nil end
    if c.colorStr then return c.colorStr end
    return ("ff%02x%02x%02x"):format(c.r * 255 + 0.5, c.g * 255 + 0.5, c.b * 255 + 0.5)
end

-- tell the UI once per batch that classes were learnt
local function classesDone()
    if classesChanged then
        classesChanged = false
        Env.Fire("TBD_CLASSES")
    end
end

-- Canonical names of the player's guild roster, cached for 60 s (empty until the client has loaded it).
-- The scan also learns every member's class, offline members included.
local guildNames, guildOnline, guildScanned = {}, {}, nil
function Env.GuildNames(force)
    if force or not guildScanned or GetTime() - guildScanned > 60 then
        guildScanned = GetTime()
        guildNames, guildOnline = {}, {}
        local n = GetNumGuildMembers and GetGuildRosterInfo and GetNumGuildMembers() or 0
        for i = 1, n do
            local name, _, _, _, _, _, _, _, online, _, classFile = GetGuildRosterInfo(i)
            local full = Env.Normalize(name)
            if full then
                guildNames[#guildNames + 1] = full
                if Env.Readable(online) then guildOnline[full] = online and true or false end
                Env.LearnClass(full, classFile)
            end
        end
        classesDone()
    end
    return guildNames
end

-- Whether a guild member is online per the last guild roster scan; nil while the roster is not loaded
-- or the name is not in it (REQ-SYNC-17).
function Env.GuildOnline(name)
    Env.GuildNames()
    return guildOnline[name]
end

-- the guild roster arrives after login and changes over time: rescan at most every 10 s
local lastRosterScan = 0
Env.On("GUILD_ROSTER_UPDATE", function()
    if GetTime() - lastRosterScan < 10 and #guildNames > 0 then return end
    lastRosterScan = GetTime()
    Env.GuildNames(true)
end)
local function learnGroup()
    if InCombatLockdown and InCombatLockdown() then return end -- GroupMembers is for out of combat
    for _, m in ipairs(Env.GroupMembers()) do Env.LearnUnitClass(m.unit, m.name) end
    classesDone()
end
Env.On("GROUP_ROSTER_UPDATE", learnGroup)
Env.On("PLAYER_REGEN_ENABLED", learnGroup)
Env.On("PLAYER_LOGIN", function()
    Env.LearnUnitClass("player", Env.Me())
    classesDone()
end)

------------------------------------------------------------------------
-- Group
------------------------------------------------------------------------
-- { { unit, name, guild } } of the current group, the player included. Call out of combat.
function Env.GroupMembers()
    local out = {}
    local n = GetNumGroupMembers()
    if n == 0 then
        out[1] = { unit = "player", name = Env.Me(), guild = Env.GuildName() }
        return out
    end
    local prefix = IsInRaid() and "raid" or "party"
    local count = IsInRaid() and n or n - 1
    for i = 1, count do
        local unit = prefix .. i
        local name = Env.UnitCanonical(unit)
        if name then
            out[#out + 1] = { unit = unit, name = name, guild = Env.Safe((GetGuildInfo(unit))) }
        end
    end
    if not IsInRaid() then
        out[#out + 1] = { unit = "player", name = Env.Me(), guild = Env.GuildName() }
    end
    return out
end

function Env.GroupNames()
    local names = {}
    for _, m in ipairs(Env.GroupMembers()) do names[#names + 1] = m.name end
    return names
end

-- Resolve any name spelling against the group (REQ-NAME-05).
function Env.ResolveName(name)
    local n = Env.Normalize(name)
    if not n then return nil end
    if n:find(" ", 1, true) then return n end
    if InCombatLockdown() then return n end
    return Names.ResolveFirst(n, Env.GroupNames())
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
function Env.ItemIDFromLink(link)
    if type(link) ~= "string" then return nil end
    local id = link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

-- Item ID from a link or a number typed by the player.
function Env.ParseItem(text)
    if type(text) == "number" then return text > 0 and text or nil end
    if type(text) ~= "string" then return nil end
    local id = Env.ItemIDFromLink(text) or tonumber(text:match("^%s*(%d+)%s*$") or "")
    if id and id > 0 then return id end
    return nil
end

-- Forever runs the modern client: item functions live in C_Item; the old globals may be gone.
local GetItemInfoAPI = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo

-- name, link, quality, icon of a cached item (nil when not cached yet).
function Env.ItemInfo(id)
    if not id or not GetItemInfoAPI then return nil end
    local name, link, quality, _, _, _, _, _, _, icon = GetItemInfoAPI(id)
    return name, link, quality, icon
end

-- REQ-PRIO-14: class ID, subclass ID and equip location of an item; nil while the client doesn't know them.
-- Then the item is loaded and TBD_ITEM fires once, so windows can draw again.
local GetItemInfoInstantAPI = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
local typeRequested = {}
function Env.ItemType(id)
    if not id or not GetItemInfoInstantAPI then return nil end
    local itemID, _, _, equipLoc, _, classID, subclassID = GetItemInfoInstantAPI(id)
    if itemID and classID then return classID, subclassID, equipLoc end
    if not typeRequested[id] then
        typeRequested[id] = true
        Env.WithItem(id, function() C_Timer.After(0, function() Env.Fire("TBD_ITEM", id) end) end)
    end
    return nil
end

function Env.ItemIcon(id)
    if not id then return 134400 end
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
    if not icon and _G.GetItemIcon then icon = _G.GetItemIcon(id) end
    return icon or 134400
end

local QUALITY_BY_COLOR = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5,
}

-- Quality from an item link or an item ID (the log stores IDs).
function Env.ItemQuality(link)
    local id = type(link) == "number" and link or Env.ItemIDFromLink(link)
    if id and C_Item and C_Item.GetItemQualityByID then
        local q = C_Item.GetItemQualityByID(id)
        if q then return q end
    end
    if type(link) == "string" then
        local iq = link:match("|cnIQ(%d):")
        if iq then return tonumber(iq) end
        local color = link:match("|c%x%x(%x%x%x%x%x%x)")
        if color and QUALITY_BY_COLOR[color:lower()] then return QUALITY_BY_COLOR[color:lower()] end
    end
    if id then
        local _, _, q = Env.ItemInfo(id)
        return q
    end
    return nil
end

-- On Forever links from C_Item.GetItemInfo carry no colour code (checked in game 2026-12-12): add it.
function Env.ColorLink(link, quality)
    if type(link) ~= "string" or link:find("|c", 1, true) then return link end
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if not c then return link end
    local hex = c.hex or (c.color and c.color.GenerateHexColorMarkup and c.color:GenerateHexColorMarkup())
    if not hex then return link end
    return hex .. link .. "|r"
end

-- Calls fn(name, link, icon) once the item is in the client's cache (REQ-BIS-11).
function Env.WithItem(id, fn)
    if not id then return end
    if Item and Item.CreateFromItemID then
        local item = Item:CreateFromItemID(id)
        if item:IsItemEmpty() then return end
        item:ContinueOnItemLoad(function()
            local _, link, quality = Env.ItemInfo(id)
            fn(item:GetItemName(), Env.ColorLink(link or item:GetItemLink(), quality), item:GetItemIcon())
        end)
    else
        local name, link, quality, icon = Env.ItemInfo(id)
        if name then fn(name, Env.ColorLink(link, quality), icon) end
    end
end

------------------------------------------------------------------------
-- Chat and loot method
------------------------------------------------------------------------
function Env.SendChat(msg, channel)
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        C_ChatInfo.SendChatMessage(msg, channel)
    elseif _G.SendChatMessage then
        _G.SendChatMessage(msg, channel)
    end
end

-- An item for chat: the client's own link when cached, else plain text (no hand-made escape codes in chat).
function Env.ChatLink(id)
    local name, link = Env.ItemInfo(id)
    if type(link) == "string" and link:find("|Hitem:", 1, true) then return link end
    if name then return "[" .. name .. "]" end
    return "[item " .. tostring(id) .. "]"
end

-- REQ-LOOT-16: the modern client blocks chat and addon messages during encounters.
function Env.ChatLocked()
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not f then return false end
    local ok, locked = pcall(f)
    return ok and Env.Safe(locked) == true
end

-- Run fn now, or once the chat lockdown has ended (checked every second, in order).
local chatQueue, chatTicker = {}, nil
function Env.WhenChatFree(fn)
    if not Env.ChatLocked() and #chatQueue == 0 then return fn() end
    chatQueue[#chatQueue + 1] = fn
    if chatTicker then return end
    chatTicker = C_Timer.NewTicker(1, function()
        if Env.ChatLocked() then return end
        local q = chatQueue
        chatQueue = {}
        if chatTicker and chatTicker.Cancel then chatTicker:Cancel() end
        chatTicker = nil
        for _, f in ipairs(q) do
            local ok, err = pcall(f)
            if not ok then geterrorhandler()(err) end
        end
    end)
end

-- The group chat channel, or nil when not in a group.
function Env.GroupChannel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

-- Post to the group (or print when solo), after any chat lockdown.
function Env.SayGroup(msg)
    if ns.Store and ns.Store.TestMode() then msg = "[Test] " .. msg end -- REQ-TEST-04
    Env.WhenChatFree(function()
        local ch = Env.GroupChannel()
        if ch then Env.SendChat(msg, ch) else Env.Print(msg) end
    end)
end

-- REQ-LOOT-11: a roll through the server, so the result comes back as a system message.
function Env.Roll(low, high)
    if C_RandomRoll and C_RandomRoll.RandomRoll then return C_RandomRoll.RandomRoll(low, high) end
    if _G.RandomRoll then return _G.RandomRoll(low, high) end
end

-- Group member online? (unknown counts as online)
function Env.IsOnline(name)
    for _, m in ipairs(Env.GroupMembers()) do
        if m.name == name then
            local c = UnitIsConnected and Env.Safe(UnitIsConnected(m.unit))
            return c ~= false
        end
    end
    return false
end

-- true / false, or nil when the client can't tell. GetLootMethod() does not exist on Forever.
function Env.IsMasterLoot()
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local method = C_PartyInfo.GetLootMethod()
        local master = Enum and Enum.LootMethod and (Enum.LootMethod.Masterlooter or Enum.LootMethod.MasterLooter) or 2
        return method == master
    end
    if _G.GetLootMethod then return (_G.GetLootMethod()) == "master" end
    return nil
end

-- REQ-UI-23: the game's loot method ("master", "group", ...) and, for master loot, the looter's name.
local METHOD_NAMES = { [0] = "freeforall", [1] = "roundrobin", [2] = "master", [3] = "group", [4] = "needbeforegreed",
    [5] = "personalloot" }
function Env.LootMethod()
    local method, partyID, raidID
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        method, partyID, raidID = C_PartyInfo.GetLootMethod()
    elseif _G.GetLootMethod then
        method, partyID, raidID = _G.GetLootMethod()
    end
    method, partyID, raidID = Env.Safe(method), Env.Safe(partyID), Env.Safe(raidID)
    if type(method) == "number" then method = METHOD_NAMES[method] end
    local looter
    if method == "master" then
        if type(raidID) == "number" and raidID > 0 then
            looter = Env.UnitCanonical("raid" .. raidID)
        elseif partyID == 0 then
            looter = Env.Me()
        elseif type(partyID) == "number" then
            looter = Env.UnitCanonical("party" .. partyID)
        end
    end
    return method, looter
end

-- REQ-LOOT-56: make `name` master looter (group leader only). Returns true if a call went through.
function Env.SetMasterLooter(name)
    local ok = false
    if _G.SetLootMethod then ok = pcall(_G.SetLootMethod, "master", name) end
    if not ok and C_PartyInfo and C_PartyInfo.SetLootMethod then
        local enum = Enum and Enum.LootMethod and (Enum.LootMethod.Masterlooter or Enum.LootMethod.MasterLooter) or 2
        ok = pcall(C_PartyInfo.SetLootMethod, enum, name)
    end
    return ok
end

-- Which APIs this client has, written to TBDLootDB.dev.api for Claude to read after /reload.
Env.PROBE = {
    "GetItemInfo", "C_Item.GetItemInfo", "GetItemIcon", "C_Item.GetItemIconByID", "C_Item.GetItemQualityByID",
    "SendChatMessage", "C_ChatInfo.SendChatMessage", "GetLootMethod", "C_PartyInfo.GetLootMethod",
    "GiveMasterLoot", "GetMasterLootCandidate", "GetNumLootItems", "GetLootSlotLink", "GetLootRollItemLink",
    "GetTradePlayerItemLink", "GetTradeTargetItemLink", "GetGuildRosterInfo", "GetNumGuildMembers",
    "C_GuildInfo.GuildRoster", "GuildRoster", "ChatEdit_InsertLink", "ChatFrameUtil.InsertLink",
    "IsModifiedClick", "canaccessvalue", "issecretvalue", "Item.CreateFromItemID", "CreateColor",
    "C_ChatInfo.InChatMessagingLockdown", "ITEM_QUALITY_COLORS", "LOOT_ITEM", "LOOT_ITEM_SELF",
    "LOOT_ROLL_WON", "RANDOM_ROLL_RESULT", "ERR_TRADE_COMPLETE", "MAX_TRADABLE_ITEMS",
    -- loot inside the raid (specs/loot.md)
    "RandomRoll", "C_RandomRoll.RandomRoll", "RollOnLoot", "ConfirmLootRoll", "GetLootRollItemInfo",
    "LOOT_ROLL_NEED", "LOOT_ROLL_NEED_SELF", "NUM_GROUP_LOOT_FRAMES", "GroupLootFrame1", "GroupLootContainer",
    "GroupLootContainer_RemoveFrame", "LootFrame", "ElvLootFrame", "SpeedyAutoLoot_LootDisplayAnchor",
    "EllesmereUILootRolls", "MasterLooterFrame", "UnitIsConnected",
    -- trade to the winner (REQ-LOOT-41, -42)
    "InitiateTrade", "ClickTradeButton", "C_Container.PickupContainerItem", "PickupContainerItem",
    "C_Container.GetContainerItemInfo", "C_Container.GetContainerNumSlots", "GetCursorInfo", "ClearCursor", "TradeFrame",
    "LOOT_ROLL_ALL_PASSED", -- REQ-LOOT-55
    "C_PartyInfo.SetLootMethod", "SetLootMethod", "UnitIsGroupLeader", -- REQ-LOOT-56
    "C_Item.GetItemInfoInstant", "GetItemInfoInstant", -- REQ-PRIO-14
}

function Env.ProbeAPI()
    local out = {}
    for _, name in ipairs(Env.PROBE) do
        local space, key = name:match("^([%w_]+)%.([%w_]+)$")
        local v
        if space then
            local t = _G[space]
            v = type(t) == "table" and t[key] or nil
        else
            v = _G[name]
        end
        out[name] = type(v) == "string" and v or type(v)
    end
    return out
end

------------------------------------------------------------------------
-- Output and debug log (REQ-UI-10)
------------------------------------------------------------------------
function Env.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff8575ffDesignflaw <TBD>|r |cffd94dffLoot|r: " .. tostring(msg))
end

function Env.Debug(msg)
    local db = _G.TBDLootDB
    if not db then return end
    db.dev = db.dev or {}
    db.dev.log = db.dev.log or {}
    local log = db.dev.log
    log[#log + 1] = date("%H:%M:%S ") .. tostring(msg)
    while #log > 200 do table.remove(log, 1) end
    if db.dev.debug then Env.Print("|cff888888" .. tostring(msg) .. "|r") end
end
