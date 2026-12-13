-- Loot inside the raid (specs/loot.md): decisions, roll-offs, group-loot actions. No WoW API.
local _, ns = ...
local Rules = ns.Rules

local LR = {}
ns.LootRules = LR

-- REQ-LOOT-01: { item, kind = "prio" | "free", allowed = {sorted names}, prio = n | nil }
function LR.Decide(S, item, present, now)
    local r = ns.Prio.ForItem(S, item, present, now)
    if r.roll then return { item = item, kind = "free", allowed = {} } end
    local g = r.groups[1]
    local allowed = {}
    for i, p in ipairs(g.players) do allowed[i] = p end
    table.sort(allowed)
    return { item = item, kind = "prio", allowed = allowed, prio = g.prio }
end

local function contains(list, name)
    for _, p in ipairs(list or {}) do
        if p == name then return true end
    end
    return false
end
LR.Contains = contains

-- Two decisions say the same (REQ-LOOT-02).
function LR.Same(a, b)
    if not a or not b or a.kind ~= b.kind or #a.allowed ~= #b.allowed then return false end
    for i, p in ipairs(a.allowed) do
        if b.allowed[i] ~= p then return false end
    end
    return true
end

-- A decision from another client, checked for shape. Returns a clean copy or nil.
function LR.CleanDecision(d)
    if type(d) ~= "table" or (d.kind ~= "prio" and d.kind ~= "free") or not ns.U.IsPosInt(d.item) then return nil end
    if not ns.U.IsArrayOf(d.allowed, ns.U.IsName, 40) then return nil end
    if d.kind == "prio" and #d.allowed == 0 then return nil end
    local allowed = {}
    for i, p in ipairs(d.allowed) do allowed[i] = p end
    table.sort(allowed)
    return { item = d.item, kind = d.kind, allowed = allowed, prio = ns.U.IsPosInt(d.prio) and d.prio or nil }
end

-- REQ-LOOT-10: may an officer start a roll-off for this decision?
function LR.NeedsRollOff(decision)
    return decision.kind == "free" or #decision.allowed > 1
end

-- REQ-LOOT-23: under master-loot handling "later", who gets the item and whether I hold it for a roll-off.
-- Returns target, held; nil under "spot" (the panel works as REQ-LOOT-20).
function LR.MLTarget(decision, ml, me)
    if ml ~= "later" or not decision then return nil end
    if decision.kind == "prio" and #decision.allowed == 1 then return decision.allowed[1], false end
    return me, true
end

------------------------------------------------------------------------
-- Roll-offs (REQ-LOOT-12, -13, -14)
------------------------------------------------------------------------
-- kind "prio": only `allowed` may roll, 1-100. kind "free": everyone, 1-100 (MS) or 1-99 (OS).
function LR.NewRollOff(item, kind, allowed, startedAt, seconds)
    return {
        item = item, kind = kind, allowed = allowed or {}, startedAt = startedAt, seconds = seconds,
        rolls = {}, order = {}, ignored = {},
    }
end

-- Feed one roll from the system message. Returns true if accepted, or false, reason.
function LR.AddRoll(ro, player, roll, low, high)
    if type(player) ~= "string" or type(roll) ~= "number" then return false, "invalid" end
    local function ignore(reason)
        ro.ignored[#ro.ignored + 1] = { p = player, r = roll, low = low, high = high, reason = reason }
        return false, reason
    end
    if ro.rolls[player] then return ignore("repeated") end
    if low ~= 1 then return ignore("range") end
    local os
    if high == Rules.MS_HIGH then
        os = false
    elseif high == Rules.OS_HIGH and ro.kind == "free" then
        os = true
    else
        return ignore("range")
    end
    if ro.kind == "prio" and not contains(ro.allowed, player) then return ignore("not allowed") end
    ro.rolls[player] = { p = player, r = roll, os = os or nil }
    ro.order[#ro.order + 1] = player
    return true
end

-- Sorted accepted rolls, the winners (everyone sharing the top place) and whether it is a tie.
function LR.Result(ro)
    local list = {}
    for _, p in ipairs(ro.order) do list[#list + 1] = ro.rolls[p] end
    table.sort(list, function(a, b)
        if (a.os or false) ~= (b.os or false) then return not a.os end -- MS before OS
        if a.r ~= b.r then return a.r > b.r end
        return a.p < b.p
    end)
    local winners = {}
    local top = list[1]
    if not top then return { rolls = list, winners = winners, tie = false } end
    for _, e in ipairs(list) do
        if e.r == top.r and (e.os or false) == (top.os or false) then winners[#winners + 1] = e.p end
    end
    return { rolls = list, winners = winners, tie = #winners > 1 }
end

-- REQ-LOOT-14: ends by time, or once every allowed player of a prio roll-off has rolled.
function LR.Done(ro, now)
    if now >= ro.startedAt + ro.seconds then return true end
    if ro.kind == "prio" and #ro.allowed > 0 then
        for _, p in ipairs(ro.allowed) do
            if not ro.rolls[p] then return false end
        end
        return true
    end
    return false
end

-- REQ-LOOT-15: the ROLL_RESULT data, or nil without accepted rolls.
function LR.ResultEvent(ro, raid)
    local res = LR.Result(ro)
    if #res.rolls == 0 then return nil end
    local rolls = {}
    for i, e in ipairs(res.rolls) do rolls[i] = { p = e.p, r = e.r, os = e.os } end
    return {
        raid = raid, item = ro.item, kind = ro.kind, allowed = ro.kind == "prio" and ro.allowed or nil,
        rolls = rolls, winner = not res.tie and res.winners[1] or nil,
    }
end

------------------------------------------------------------------------
-- Group loot (REQ-LOOT-30..33)
------------------------------------------------------------------------
-- What this client does when a group-loot roll starts.
-- ctx = { mode, lead, me, leadPresent (in group and online), canNeed }
-- Returns { action = "need" | "greed" | "pass" | nil (player decides), gateNeed = bool (disable Need), allowed }
function LR.GroupAction(decision, ctx)
    if ctx.mode == "collect" and ctx.leadPresent then -- REQ-LOOT-31, -32
        if ctx.me == ctx.lead then
            return { action = ctx.canNeed ~= false and "need" or "greed", allowed = { ctx.lead } }
        end
        return { action = "pass", allowed = { ctx.lead } }
    end
    if decision.kind == "prio" then -- REQ-LOOT-30
        return { gateNeed = not contains(decision.allowed, ctx.me), allowed = decision.allowed }
    end
    return { gateNeed = false, allowed = {} }
end

-- REQ-LOOT-33: who may Need under the raid's mode; nil = anyone (free item in gate mode).
function LR.NeedAllowed(decision, mode, lead, leadPresent)
    if mode == "collect" and leadPresent then return { lead } end
    if decision.kind == "prio" then return decision.allowed end
    return nil
end

function LR.IsWrongNeed(decision, mode, lead, leadPresent, player)
    local allowed = LR.NeedAllowed(decision, mode, lead, leadPresent)
    return allowed ~= nil and not contains(allowed, player), allowed
end
