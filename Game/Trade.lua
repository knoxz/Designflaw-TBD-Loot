-- Trade tracking (REQ-ITEM-05): read slots during the trade, commit when it completes.
-- Trade to the winner (REQ-LOOT-40..43): open a trade with a roll-off winner, put the items owed to them in.
local _, ns = ...
local Env, Store, Q, L = ns.Env, ns.Store, ns.Query, ns.L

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

------------------------------------------------------------------------
-- Trade to the winner (REQ-LOOT-40..43). Never AcceptTrade, never UseContainerItem.
------------------------------------------------------------------------
local NUM_BAGS = _G.NUM_BAG_SLOTS or 4
local FILL_SLOTS, FILL_STEP = 6, 0.3

-- Bag functions, looked up when used: C_Container on the modern client, the old globals otherwise.
local function container() return _G.C_Container or {} end
local function numSlots(bag)
    local f = container().GetContainerNumSlots or _G.GetContainerNumSlots
    return f and f(bag) or 0
end
local function pickupFn() return container().PickupContainerItem or _G.PickupContainerItem end

local function itemAt(bag, slot)
    local Container = container()
    if Container.GetContainerItemInfo then
        local info = Container.GetContainerItemInfo(bag, slot)
        if type(info) == "table" then return info.itemID, info.isLocked end
        return nil
    end
    if _G.GetContainerItemInfo then
        local _, _, locked, _, _, _, link = _G.GetContainerItemInfo(bag, slot)
        return link and Env.ItemIDFromLink(link), locked
    end
end

-- An unlocked bag slot with this item (a slot already put into the trade is locked).
local function findInBags(item)
    for bag = 0, NUM_BAGS do
        for slot = 1, numSlots(bag) do
            local id, locked = itemAt(bag, slot)
            if id == item and not locked then return bag, slot end
        end
    end
end

function Trade.OwedTo(player)
    local me = Env.Me()
    if not me or not player then return {} end
    return Q.OwedTo(Store.State(), me, player)
end

-- The open trade is still the one with this partner (REQ-LOOT-42).
local function tradeWith(token)
    if current ~= token then return false end
    local f = _G.TradeFrame
    return not (type(f) == "table" and f.IsShown and not f:IsShown())
end

local function tradeItems()
    local out, free = {}, {}
    for i = 1, FILL_SLOTS do
        local link = GetTradePlayerItemLink and Env.Safe(GetTradePlayerItemLink(i))
        local id = link and Env.ItemIDFromLink(link)
        if id then out[id] = (out[id] or 0) + 1 else free[#free + 1] = i end
    end
    return out, free
end

-- REQ-LOOT-42: put every item owed to the partner into the trade, one step at a time.
function Trade.Fill()
    local token = current
    local pickup = pickupFn()
    if not token or not token.partner or not ClickTradeButton or not pickup then return end
    local owed = Trade.OwedTo(token.partner)
    if #owed == 0 then return end
    local present = tradeItems()
    local queue = {}
    for _, o in ipairs(owed) do
        if (present[o.item] or 0) > 0 then present[o.item] = present[o.item] - 1 else queue[#queue + 1] = o.item end
    end
    if #queue == 0 then return end
    local added = {}
    local function done()
        if #added > 0 then
            local links = {}
            for i, item in ipairs(added) do links[i] = Env.ChatLink(item) end
            Env.Print(L.TRADE_FILLED:format(table.concat(links, " "), token.partner))
        end
    end
    local function step(i)
        local item = queue[i]
        if not item or not tradeWith(token) or (GetCursorInfo and GetCursorInfo()) then return done() end
        local _, free = tradeItems()
        if not free[1] then return done() end
        local bag, slot = findInBags(item)
        if bag then
            pickup(bag, slot)
            if GetCursorInfo and GetCursorInfo() then
                ClickTradeButton(free[1])
                if GetCursorInfo() then ClearCursor() else added[#added + 1] = item end
            end
        else
            Env.Print(L.TRADE_NOT_IN_BAGS:format(Env.ChatLink(item)))
        end
        C_Timer.After(FILL_STEP, function() step(i + 1) end)
    end
    C_Timer.After(FILL_STEP, function() step(1) end)
end

-- REQ-LOOT-41: open a trade with the winner's group unit.
function Trade.Open(player)
    if InCombatLockdown() then
        Env.Print(L.NOT_IN_COMBAT)
        return false
    end
    if current and current.partner == player then -- already trading with them: just fill
        Trade.Fill()
        return true
    end
    for _, m in ipairs(Env.GroupMembers()) do
        if m.name == player and m.unit ~= "player" and InitiateTrade then
            InitiateTrade(m.unit)
            return true
        end
    end
    Env.Print(L.TRADE_NOT_IN_GROUP:format(player))
    return false
end

Env.On("TRADE_SHOW", function()
    current = { partner = partnerName(), mine = {}, theirs = {} }
    Trade.Fill() -- REQ-LOOT-42: whoever opened the trade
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
    if me == d.p1 then
        Store.Author("TRADE", d)
        return
    end
    -- REQ-ITEM-24: p1 records it; I do only if p1's event doesn't arrive
    local at, guild = Env.Now(), Store.Guild()
    C_Timer.After(3, function()
        if Store.Guild() == guild and not Q.TradeKnown(Store.State(), d, me, at) then Store.Author("TRADE", d) end
    end)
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
