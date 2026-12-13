-- Group loot during a running raid (specs/loot.md, REQ-LOOT-02, -30..35): prio gate, officer collects,
-- wrong-Need detection. Never replaces or hooks Blizzard functions (REQ-LOOT-34).
local _, ns = ...
local Env, Store, Q, L, LR = ns.Env, ns.Store, ns.Query, ns.L, ns.LootRules

local GroupLoot = { rolls = {}, decisions = {}, flagged = {}, leadPresent = {} }
ns.GroupLoot = GroupLoot

local NEED, GREED, PASS = 1, 2, 0
local matcher = ns.Pattern.FromFormat
local M = {
    need = matcher(_G.LOOT_ROLL_NEED),
    needSelf = matcher(_G.LOOT_ROLL_NEED_SELF),
    greedSelf = matcher(_G.LOOT_ROLL_GREED_SELF),
    passSelf = matcher(_G.LOOT_ROLL_PASSED_SELF),
    passAutoSelf = matcher(_G.LOOT_ROLL_PASSED_SELF_AUTO),
    allPassed = _G.LOOT_ROLL_ALL_PASSED and matcher(_G.LOOT_ROLL_ALL_PASSED) or function() end,
}

-- REQ-LOOT-55: everyone passed: the disenchanter loots it from the corpse.
function GroupLoot.AllPassed(link)
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    local item = Env.ItemIDFromLink(link)
    if not raid or not raid.de or not item then return end
    local quality = Env.ItemQuality(link)
    if quality and quality < Q.Setting(S, "minQuality") then return end
    local me = Env.Me()
    if raid.lead == me then
        Env.SayGroup(L.DE_ALL_PASSED:format(Env.ChatLink(item), raid.de))
        Store.Author("DISENCHANT", { raid = raid.id, item = item, player = raid.de })
    end
    if raid.de == me then Env.Print(L.DE_LOOT_IT:format(Env.ChatLink(item))) end
end

------------------------------------------------------------------------
-- Decisions (REQ-LOOT-01, -02)
------------------------------------------------------------------------
function GroupLoot.DecisionFor(item)
    local S = Store.State()
    local own = LR.Decide(S, item, ns.Loot.Present(), Env.Now())
    local o = GroupLoot.decisions[item]
    if o and GetTime() - o.at < 600 then
        if not LR.Same(o.d, own) then Env.Debug("decision for " .. item .. " from loot officer differs from mine") end
        return o.d
    end
    return own
end

ns.RaidComm.On("D", function(msg, sender)
    local S = Store.State()
    local raid = S.raids[S.activeRaid]
    if not raid or raid.lead ~= sender then return end -- only the loot officer's decision counts
    local d = LR.CleanDecision(msg)
    if not d then return end
    GroupLoot.decisions[d.item] = { d = d, at = GetTime() }
    -- the roll started on every client at once: update bars that are already open
    for _, entry in pairs(GroupLoot.rolls) do
        if entry.item == d.item and not entry.closed and not entry.action and not LR.Same(entry.decision, d) then
            GroupLoot.Apply(entry, d)
        end
    end
end)

-- Send my decision when I am the loot officer.
function GroupLoot.Publish(decision)
    local S = Store.State()
    local raid = S.raids[S.activeRaid]
    if raid and raid.lead == Env.Me() then
        ns.RaidComm.Send({ t = "D", item = decision.item, kind = decision.kind, allowed = decision.allowed, prio = decision.prio })
    end
end

-- REQ-LOOT-32: loot officer in the group and online. In combat the last answer is used.
local function leadPresent(lead)
    if not InCombatLockdown() then GroupLoot.leadPresent[lead] = Env.IsOnline(lead) end
    return GroupLoot.leadPresent[lead] == true
end

local function raidCtx()
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if not raid then return nil end
    return { mode = raid.mode or "gate", lead = raid.lead or raid.startedBy, me = Env.Me(), leadPresent = leadPresent(raid.lead or raid.startedBy) }
end
GroupLoot.Ctx = raidCtx

------------------------------------------------------------------------
-- Roll windows of Blizzard and EllesmereUI (REQ-LOOT-35), every access guarded
------------------------------------------------------------------------
local function blizzardFrame(rollID)
    for i = 1, (_G.NUM_GROUP_LOOT_FRAMES or 4) do
        local f = _G["GroupLootFrame" .. i]
        if f and f.rollID == rollID and f:IsShown() then return f end
    end
end

local function needButtons(rollID)
    local out = {}
    local f = blizzardFrame(rollID)
    if f then
        local nb = f.NeedButton or (f.GetName and f:GetName() and _G[f:GetName() .. "NeedButton"])
        if nb then out[#out + 1] = nb end
    end
    local anchor = _G.EllesmereUILootRolls
    if anchor and anchor.GetChildren then
        for _, r in ipairs({ anchor:GetChildren() }) do
            if type(r) == "table" and type(r.data) == "table" and r.data.rollID == rollID and type(r.buttons) == "table"
                and r.buttons.need then
                out[#out + 1] = r.buttons.need
            end
        end
    end
    return out
end

local function gate(entry)
    local ok, err = pcall(function()
        for _, b in ipairs(needButtons(entry.rollID)) do
            if b:IsEnabled() then
                b:Disable()
                b:SetAlpha(0.35)
            end
        end
    end)
    if not ok then Env.Debug("gate failed: " .. tostring(err)) end
end

local function hideBlizzard(rollID)
    pcall(function()
        local f = blizzardFrame(rollID)
        if not f then return end
        if _G.GroupLootContainer and _G.GroupLootContainer_RemoveFrame then
            _G.GroupLootContainer_RemoveFrame(_G.GroupLootContainer, f)
        else
            f:Hide()
        end
    end)
end

------------------------------------------------------------------------
-- Roll lifecycle
------------------------------------------------------------------------
local function close(entry)
    if not entry or entry.closed then return end
    entry.closed = true
    if entry.ticker and entry.ticker.Cancel then entry.ticker:Cancel() end
    if ns.RollUI then ns.RollUI.HideBar(entry.rollID) end
    Env.Fire("TBD_GROUPLOOT")
end

local CHOICE_KEY = { [NEED] = "GL_NEED", [GREED] = "GL_GREED", [PASS] = "GL_PASS" }

-- The player's own choice, from Designflaw <TBD> Loot's bar. force: "Need anyway (test)" on a simulated roll (REQ-TEST-05).
function GroupLoot.Choose(rollID, choice, force)
    local entry = GroupLoot.rolls[rollID]
    if not entry or entry.closed then return end
    if choice == NEED and entry.gateNeed and not (force and entry.simulated) then return end -- REQ-LOOT-30
    if entry.simulated then
        Env.Print(L.TEST_CHOICE:format(L[CHOICE_KEY[choice]], ns.W.ItemLink(entry.item)))
        ns.RaidComm.Send({ t = "TC", item = entry.item, choice = choice })
        if choice == NEED then GroupLoot.CheckNeed(Env.Me(), entry.link) end
    else
        RollOnLoot(rollID, choice)
    end
    close(entry)
end
GroupLoot.NEED, GroupLoot.GREED, GroupLoot.PASS = NEED, GREED, PASS

-- Show the bar and gate Need for an entry under a decision (again, when the loot officer's arrives).
function GroupLoot.Apply(entry, decision)
    local ctx = raidCtx()
    if not ctx then return end
    ctx.canNeed = entry.canNeed
    local act = LR.GroupAction(decision, ctx)
    entry.decision, entry.allowed, entry.gateNeed = decision, act.allowed, act.gateNeed
    if ns.RollUI then
        ns.RollUI.HideBar(entry.rollID)
        ns.RollUI.ShowBar(entry)
    end
    if entry.gateNeed then
        gate(entry)
        if not entry.ticker then
            entry.ticker = C_Timer.NewTicker(0.5, function() -- EllesmereUI redraws its buttons
                if entry.closed then return end
                gate(entry)
            end)
        end
    end
    Env.Fire("TBD_GROUPLOOT")
end

-- sim = { item } for a simulated roll in test mode (REQ-TEST-05): same gate, no RollOnLoot.
function GroupLoot.OnStart(rollID, sim)
    for id, e in pairs(GroupLoot.rolls) do -- simulated rolls get no CANCEL_LOOT_ROLL: drop them after 90 s
        if e.simulated and GetTime() - e.started > 90 then
            close(e)
            GroupLoot.rolls[id] = nil
        end
    end
    local S = Store.State()
    if not S.activeRaid or not S.roster or Store.IsOutsider() then return end -- REQ-LOOT-04
    local link
    if sim then
        link = select(2, Env.ItemInfo(sim.item)) or ("item:" .. sim.item)
    else
        link = GetLootRollItemLink and Env.Safe(GetLootRollItemLink(rollID))
    end
    local item = Env.ItemIDFromLink(link)
    if not item then return end
    local quality = Env.ItemQuality(link)
    if quality and quality < Q.Setting(S, "minQuality") then return end
    local canNeed = sim and true or nil
    if not sim and GetLootRollItemInfo then canNeed = select(6, GetLootRollItemInfo(rollID)) end
    local decision = GroupLoot.DecisionFor(item)
    GroupLoot.Publish(decision)
    local ctx = raidCtx()
    ctx.canNeed = canNeed
    local act = LR.GroupAction(decision, ctx)
    local entry = {
        rollID = rollID, item = item, link = link, decision = decision, allowed = act.allowed,
        gateNeed = act.gateNeed, action = act.action, mode = ctx.mode, lead = ctx.lead, leadPresent = ctx.leadPresent,
        canNeed = canNeed, started = GetTime(), simulated = sim ~= nil,
    }
    GroupLoot.rolls[rollID] = entry
    if act.action and sim then
        entry.closed = true
        Env.Print(L.TEST_AUTO:format(L[act.action == "need" and "GL_NEED" or (act.action == "greed" and "GL_GREED" or "GL_PASS")],
            ns.W.ItemLink(item)))
        ns.RaidComm.Send({ t = "TC", item = item, choice = act.action == "need" and NEED or (act.action == "greed" and GREED or PASS) })
    elseif act.action then -- REQ-LOOT-31
        entry.rolledByUs = true
        RollOnLoot(rollID, act.action == "need" and NEED or (act.action == "greed" and GREED or PASS))
        C_Timer.After(0, function() hideBlizzard(rollID) end)
        C_Timer.After(0.3, function() hideBlizzard(rollID) end)
        entry.closed = true
        Env.Debug(("group loot %s: %s (collect)"):format(tostring(link), act.action))
    else
        GroupLoot.Apply(entry, decision)
        return
    end
    Env.Fire("TBD_GROUPLOOT")
end

-- Keep the group list for prio fresh out of combat, so rolls in combat use it (REQ-RAID-12).
local function refreshPresent()
    if not InCombatLockdown() then ns.Loot.Present() end
end
Env.On("GROUP_ROSTER_UPDATE", refreshPresent)
Env.On("PLAYER_ENTERING_WORLD", refreshPresent)
Env.On("TBD_STATE", refreshPresent)

Env.On("START_LOOT_ROLL", function(_, rollID) GroupLoot.OnStart(rollID) end)

-- REQ-TEST-05: a simulated roll for the whole test group.
local simCount = 0
function GroupLoot.Simulate(item)
    local S = Store.State()
    if not Store.TestMode() then return false, "TEST_ONLY" end
    if not S.activeRaid or not Store.IsStaff() then return false, "TEST_NEED_RAID" end
    simCount = simCount + 1
    local id = -(Env.Now() % 100000 * 100 + simCount)
    ns.RaidComm.Send({ t = "T", item = item, id = id })
    GroupLoot.OnStart(id, { item = item })
    return true
end

ns.RaidComm.On("T", function(msg)
    if Store.TestMode() and ns.U.IsPosInt(msg.item) and type(msg.id) == "number" and msg.id < 0 then
        GroupLoot.OnStart(msg.id, { item = msg.item })
    end
end)

-- A tester's choice on a simulated roll: the loot officer checks a Need (REQ-TEST-05, REQ-LOOT-33).
ns.RaidComm.On("TC", function(msg, sender)
    if Store.TestMode() and msg.choice == NEED and ns.U.IsPosInt(msg.item) then
        GroupLoot.CheckNeed(sender, "item:" .. msg.item)
    end
end, true)

Env.On("CANCEL_LOOT_ROLL", function(_, rollID)
    close(GroupLoot.rolls[rollID])
    GroupLoot.rolls[rollID] = nil
end)

-- BoP confirmation, only for rolls the addon made (REQ-LOOT-31).
Env.On("CONFIRM_LOOT_ROLL", function(_, rollID, roll)
    local entry = GroupLoot.rolls[rollID]
    if entry and entry.rolledByUs and ConfirmLootRoll then
        ConfirmLootRoll(rollID, roll)
        if StaticPopup_Hide then StaticPopup_Hide("CONFIRM_LOOT_ROLL") end
    end
end)

-- The oldest roll for an item (openOnly: one whose bar is still open).
local function openEntryFor(item, openOnly)
    local best
    for _, e in pairs(GroupLoot.rolls) do
        if e.item == item and not (openOnly and e.closed) and (not best or e.started < best.started) then best = e end
    end
    return best
end

-- REQ-LOOT-33: the loot officer's client flags a wrong Need once.
function GroupLoot.CheckNeed(player, link)
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    local item = Env.ItemIDFromLink(link)
    if not raid or not player or not item or raid.lead ~= Env.Me() then return end
    local quality = Env.ItemQuality(link)
    if quality and quality < Q.Setting(S, "minQuality") then return end
    local entry = openEntryFor(item)
    local decision = entry and entry.decision or GroupLoot.DecisionFor(item)
    local ctx = raidCtx()
    local wrong, allowed = LR.IsWrongNeed(decision, ctx.mode, ctx.lead, ctx.leadPresent, player)
    if not wrong then return end
    local key = (entry and entry.rollID or item) .. "|" .. player
    if GroupLoot.flagged[key] then return end
    GroupLoot.flagged[key] = true
    Env.Print(ns.Theme.Color("bad", L.WRONG_NEED_CHAT:format(player, ns.W.ItemLink(item), table.concat(allowed, ", "))))
    Env.SayGroup(L.WRONG_NEED_CHAT:format(player, Env.ChatLink(item), table.concat(allowed, ", ")))
    Store.Author("WRONG_NEED", { raid = S.activeRaid, item = item, player = player, allowed = allowed })
end

Env.On("CHAT_MSG_LOOT", function(_, msg)
    if not Env.Readable(msg) or not Store.State().activeRaid then return end
    local c = M.need(msg)
    if c then return GroupLoot.CheckNeed(Env.ResolveName(c[1]), c[2]) end
    c = M.allPassed(msg)
    if c then return GroupLoot.AllPassed(c[1]) end
    c = M.needSelf(msg)
    if c then
        GroupLoot.CheckNeed(Env.Me(), c[1])
        local e = openEntryFor(Env.ItemIDFromLink(c[1]), true)
        if e then close(e) end
        return
    end
    c = M.greedSelf(msg) or M.passSelf(msg) or M.passAutoSelf(msg) -- rolled in another window: close our bar
    if c then
        local e = openEntryFor(Env.ItemIDFromLink(c[1]), true)
        if e then close(e) end
    end
end)
