-- Loot tracking: receives from CHAT_MSG_LOOT, master-loot assignments, loot window (specs/items.md).
local _, ns = ...
local Env, Store, Q = ns.Env, ns.Store, ns.Query

-- pendingAssign: [item|player] = { { at, hold }, ... }, oldest first: the same item can go to one player twice.
-- given: [slot] = when I last gave it; the slot clears a moment later (REQ-LOOT-67).
local Loot = { slots = {}, pendingAssign = {}, given = {}, rollWins = {} }
ns.Loot = Loot

local matcher = ns.Pattern.FromFormat

local M = {
    otherMulti = matcher(_G.LOOT_ITEM_MULTIPLE),
    other = matcher(_G.LOOT_ITEM),
    selfMulti = matcher(_G.LOOT_ITEM_SELF_MULTIPLE),
    self = matcher(_G.LOOT_ITEM_SELF),
    won = matcher(_G.LOOT_ROLL_WON),
}

-- The oldest assignment I made for this item and player in the last minute, taken off the queue (REQ-LOOT-68).
local function takeAssign(key)
    local queue = Loot.pendingAssign[key]
    while queue and queue[1] do
        local e = table.remove(queue, 1)
        if GetTime() - e.at < 60 then return e end
    end
    return nil
end

-- Parse a loot message: returns player (canonical), item link; nil when it isn't a receive.
function Loot.Parse(msg)
    local c = M.otherMulti(msg) or M.other(msg)
    if c then return Env.ResolveName(c[1]), c[2] end
    c = M.selfMulti(msg) or M.self(msg)
    if c then return Env.Me(), c[1] end
    return nil
end

local function nextSeq(rid, item, player)
    local rt = Store.Runtime()
    rt.seq = rt.seq or {}
    rt.seq[rid] = rt.seq[rid] or {}
    local key = item .. "|" .. player
    rt.seq[rid][key] = (rt.seq[rid][key] or 0) + 1
    return rt.seq[rid][key]
end

-- REQ-ITEM-23: one report per drop. Wait for my turn, then report only if nobody else has.
local function reportReceive(d, delay)
    local key = ns.Replay.CopyKey(d.raid, d.item, d.player, d.seq)
    local guild = Store.Guild()
    C_Timer.After(delay, function()
        if Store.Guild() ~= guild then return end
        local S = Store.State()
        local raid = S.raids[d.raid]
        if S.copies[key] or not raid or raid.deleted then return end
        Store.Author("LOOT_RECEIVE", d)
    end)
end

local function onLootMessage(_, msg)
    if not Env.Readable(msg) then -- REQ-ITEM-15
        local dev = Store.DB().dev
        dev.secretLoot = (dev.secretLoot or 0) + 1
        return
    end
    local S = Store.State()
    if not S.activeRaid then return end
    local won = M.won(msg)
    if won then
        local player, link = Env.ResolveName(won[1]), won[2]
        local id = Env.ItemIDFromLink(link)
        if player and id then Loot.rollWins[id .. "|" .. player] = GetTime() end
        return
    end
    local player, link = Loot.Parse(msg)
    local item = Env.ItemIDFromLink(link)
    if not player or not item then return end
    local quality = Env.ItemQuality(link)
    if quality and quality < Q.Setting(S, "minQuality") then return end

    local rid = S.activeRaid
    local seq = nextSeq(rid, item, player) -- every client counts, so the key matches (REQ-ITEM-01)
    local me = Env.Me()
    local staff = Store.IsStaff()
    local assignKey = item .. "|" .. player
    local assigned = staff and takeAssign(assignKey)
    if assigned then
        local hold = assigned.hold and player == me or nil -- REQ-LOOT-25: held for a roll-off
        Store.Author("LOOT_ASSIGN", { raid = rid, item = item, player = player, seq = seq, hold = hold }) -- REQ-ITEM-03
    elseif staff or player == me then
        -- Assumption (log size): staff clients and the receiver report
        local how = Loot.rollWins[assignKey] and GetTime() - Loot.rollWins[assignKey] < 60 and "roll" or "loot"
        reportReceive({ raid = rid, item = item, player = player, seq = seq, how = how },
            Q.ReportDelay(ns.Raid.StaffNames(), me, player))
    end
end
Env.On("CHAT_MSG_LOOT", onLootMessage)

------------------------------------------------------------------------
-- Loot window and master loot (REQ-PRIO-11)
------------------------------------------------------------------------
local function readSlots()
    wipe(Loot.slots)
    local S = Store.State()
    for slot = 1, GetNumLootItems() do
        local link = Env.Safe(GetLootSlotLink(slot))
        if link then
            local q = Env.ItemQuality(link)
            if not q or q >= Q.Setting(S, "minQuality") then
                Loot.slots[#Loot.slots + 1] = { slot = slot, link = link, item = Env.ItemIDFromLink(link) }
            end
        end
    end
    Env.Fire("TBD_LOOT")
end

Env.On("LOOT_OPENED", function() -- staff during a raid get the loot panel (UI/LootPanel.lua, REQ-LOOT-20)
    wipe(Loot.given)
    readSlots()
end)
Env.On("LOOT_SLOT_CLEARED", function() if #Loot.slots > 0 then readSlots() end end)
Env.On("LOOT_CLOSED", function()
    wipe(Loot.slots)
    Env.Fire("TBD_LOOT")
end)

function Loot.CanMasterLoot()
    return type(GiveMasterLoot) == "function" and type(GetMasterLootCandidate) == "function" and Env.IsMasterLoot() ~= false
end

-- Hand a loot slot to a player through native master loot. Returns true on success.
-- hold: I give it to myself to roll it out later (REQ-LOOT-25).
function Loot.Give(slot, player, hold)
    if not Loot.CanMasterLoot() then
        Env.Print(ns.L.ML_UNAVAILABLE)
        return false
    end
    for ci = 1, 40 do
        local candidate = Env.Safe(GetMasterLootCandidate(slot, ci))
        if candidate and Env.ResolveName(candidate) == player then
            local link = GetLootSlotLink(slot)
            local item = Env.ItemIDFromLink(link)
            if item then
                local key = item .. "|" .. player
                Loot.pendingAssign[key] = Loot.pendingAssign[key] or {}
                table.insert(Loot.pendingAssign[key], { at = GetTime(), hold = hold and player == Env.Me() or nil })
            end
            Loot.given[slot] = GetTime()
            GiveMasterLoot(slot, ci)
            Env.Debug("GiveMasterLoot " .. tostring(link) .. " -> " .. player)
            return true
        end
    end
    Env.Print(ns.L.ML_UNAVAILABLE)
    return false
end

-- Present players for prio: the raid group (or just me when solo).
function Loot.Present()
    if InCombatLockdown() then return Loot.lastPresent or {} end
    Loot.lastPresent = Env.GroupNames()
    return Loot.lastPresent
end

-- REQ-PRIO-15: the armor class conflict for an item among the players present, or nil (Core/Armor.lua).
-- handout: who gets the copies now (LR.Handout); no conflict when the copies suffice for both sides (REQ-LOOT-69).
function Loot.ArmorConflict(item, handout)
    local armor = ns.Armor.OfItem(Env.ItemType(item))
    local conflict = ns.Armor.ForItem(Store.State(), item, Loot.Present(), Env.Now(), armor, Env.ClassOf)
    if conflict and handout and ns.Armor.Settled(conflict, function(p) return ns.LootRules.GetsCopy(handout, p) end) then
        return nil
    end
    return conflict
end

-- The loot-window entries with this item, in slot order (REQ-LOOT-60).
function Loot.SlotsOf(item)
    local out = {}
    for _, s in ipairs(Loot.slots) do
        if s.item == item then out[#out + 1] = s end
    end
    return out
end

-- The next slot to give the item from: one I didn't just give away, else the first; nil without one (REQ-LOOT-67).
function Loot.NextSlot(item)
    local first
    for _, s in ipairs(Loot.SlotsOf(item)) do
        if s.slot then
            first = first or s.slot
            if not Loot.given[s.slot] or GetTime() - Loot.given[s.slot] > 3 then return s.slot end
        end
    end
    return first
end

-- Is the slot still in the loot window with the same item? (a confirm dialog can outlive it)
function Loot.SlotHolds(slot, item)
    for _, s in ipairs(Loot.slots) do
        if s.slot == slot and s.item == item then return true end
    end
    return false
end

-- REQ-TEST-06: a pretend loot window for the loot panel (no slot, so nothing can be given).
function Loot.Simulate(items)
    if not Store.TestMode() then return false, "TEST_ONLY" end
    local S = Store.State()
    if not S.activeRaid or not Store.IsStaff() then return false, "TEST_NEED_RAID" end
    wipe(Loot.slots)
    for _, item in ipairs(items) do Loot.slots[#Loot.slots + 1] = { item = item, simulated = true } end
    Env.Fire("TBD_LOOT")
    return true
end

-- Group-loot rolls: Game/GroupLoot.lua
