-- Trade tracking (REQ-ITEM-05): read slots during the trade, commit when it completes.
local _, ns = ...
local Env, Store, Q = ns.Env, ns.Store, ns.Query

local Trade = {}
ns.Trade = Trade

local current -- { partner, mine = {items}, theirs = {items} }
local MAX_SLOTS = _G.MAX_TRADABLE_ITEMS or 6

local function partnerName()
    local name = Env.UnitCanonical("NPC")
    if name then return name end
    local text = _G.TradeFrameRecipientNameText and _G.TradeFrameRecipientNameText:GetText()
    return Env.ResolveName(text)
end

local function snapshot()
    if not current then return end
    local S = Store.State()
    local minQ = Q.Setting(S, "minQuality")
    local mine, theirs = {}, {}
    for i = 1, MAX_SLOTS do
        local a = GetTradePlayerItemLink and Env.Safe(GetTradePlayerItemLink(i))
        local b = GetTradeTargetItemLink and Env.Safe(GetTradeTargetItemLink(i))
        local qa, qb = a and Env.ItemQuality(a), b and Env.ItemQuality(b)
        if a and (not qa or qa >= minQ) then mine[#mine + 1] = Env.ItemIDFromLink(a) end
        if b and (not qb or qb >= minQ) then theirs[#theirs + 1] = Env.ItemIDFromLink(b) end
    end
    current.mine, current.theirs = mine, theirs
end

Env.On("TRADE_SHOW", function()
    current = { partner = partnerName(), mine = {}, theirs = {} }
end)
Env.On("TRADE_PLAYER_ITEM_CHANGED", snapshot)
Env.On("TRADE_TARGET_ITEM_CHANGED", snapshot)
Env.On("TRADE_ACCEPT_UPDATE", snapshot)

local function commit()
    local t = current
    current = nil
    if not t or not t.partner or not Store.State().roster then return end
    if #t.mine + #t.theirs == 0 then return end
    local me = Env.Me()
    local d
    if me < t.partner then
        d = { p1 = me, p2 = t.partner, i1 = t.mine, i2 = t.theirs }
    else
        d = { p1 = t.partner, p2 = me, i1 = t.theirs, i2 = t.mine }
    end
    Store.Author("TRADE", d)
end

Env.On("UI_INFO_MESSAGE", function(_, _, message)
    if message == _G.ERR_TRADE_COMPLETE then commit() end
end)
Env.On("TRADE_CLOSED", function()
    -- TRADE_CLOSED comes before the completion message; keep the snapshot a moment
    local t = current
    C_Timer.After(2, function()
        if current == t then current = nil end
    end)
end)
