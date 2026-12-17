-- Loot inside the raid (specs/loot.md): decisions, roll-offs, group-loot actions. No WoW API.
local _, ns = ...
local Rules = ns.Rules

local LR = {}
ns.LootRules = LR

local function contains(list, name)
    for _, p in ipairs(list or {}) do
        if p == name then return true end
    end
    return false
end
LR.Contains = contains

local function copyList(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

-- REQ-LOOT-01, -60: who gets `count` copies (default 1) of an item.
-- { item, kind = "prio" | "free", allowed = {sorted names}, prio = n | nil, count, sure = {names}, places = n }
-- sure: they get a copy without a roll. allowed: who rolls for the `places` left, or = sure when no roll is needed.
function LR.Decide(S, item, present, now, count)
    count = math.max(1, count or 1)
    local r = ns.Prio.ForItem(S, item, present, now)
    if r.roll then return { item = item, kind = "free", allowed = {}, count = count, sure = {}, places = count } end
    local sure, rollers = {}, nil
    for _, g in ipairs(r.groups) do
        local left = count - #sure
        if left == 0 then break end
        if #g.players > left then
            rollers = g.players
            break
        end
        for _, p in ipairs(g.players) do sure[#sure + 1] = p end
    end
    local allowed = copyList(rollers or sure)
    table.sort(allowed)
    return {
        item = item, kind = "prio", allowed = allowed, prio = r.groups[1].prio, count = count, sure = sure,
        places = rollers and count - #sure or #sure,
    }
end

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
    return decision.kind == "free" or #decision.allowed > (decision.places or 1)
end

-- REQ-LOOT-60: everything needed to hand out `copies` copies of an item from a raid:
-- { copies, pending = {{player, roll}}, disenchants = {...}, free = copies not promised yet,
--   decision = for the free copies (all of them when none is free), replaces = {roll ids} | nil when none is free }
function LR.Plan(S, raidId, item, copies, present, now)
    copies = math.max(1, copies or 1)
    local pending = ns.Query.PendingWins(S, raidId, item)
    local disenchants = ns.Query.OpenDisenchants(S, raidId, item)
    local free = math.max(0, copies - #pending - #disenchants)
    local plan = { item = item, copies = copies, pending = pending, disenchants = disenchants, free = free }
    if free > 0 then
        local won, rest = {}, {}
        for _, w in ipairs(pending) do won[w.player] = true end
        for _, p in ipairs(present) do
            if not won[p] then rest[#rest + 1] = p end
        end
        plan.decision = LR.Decide(S, item, rest, now, free)
    else
        local seen = {}
        plan.replaces = {}
        for _, w in ipairs(pending) do
            if not seen[w.roll.id] then
                seen[w.roll.id] = true
                plan.replaces[#plan.replaces + 1] = w.roll.id
            end
        end
        plan.decision = LR.Decide(S, item, present, now, math.max(1, copies - #disenchants))
    end
    return plan
end

-- REQ-LOOT-23, -67: who gets each of the next n copies: { player, won | de | hold = true }, at most n entries.
-- Under "later" the copies nobody has a claim on go to me, held for a roll-off; under "spot" they are left out.
function LR.Handout(plan, n, ml, me)
    local out = {}
    local function add(e)
        if #out < n then out[#out + 1] = e end
    end
    for _, w in ipairs(plan.pending) do add({ player = w.player, won = true }) end
    for _, d in ipairs(plan.disenchants) do add({ player = d.player, de = true }) end
    if plan.free > 0 then
        for _, p in ipairs(plan.decision.sure) do add({ player = p }) end
    end
    while ml == "later" and #out < n do add({ player = me, hold = true }) end
    return out
end

-- Does this hand-out give the player a copy of their own (not one to hold)?
function LR.GetsCopy(handout, player)
    for _, e in ipairs(handout) do
        if e.player == player and not e.hold then return true end
    end
    return false
end

-- Is a copy held for a roll-off in this hand-out, so giving the item to me now means holding it (REQ-LOOT-25)?
function LR.HasHeld(handout)
    for _, e in ipairs(handout) do
        if e.hold then return true end
    end
    return false
end

------------------------------------------------------------------------
-- Roll-offs (REQ-LOOT-12, -13, -14)
------------------------------------------------------------------------
-- kind "prio": only `allowed` may roll, 1-100. kind "free": everyone, 1-100 (MS) or 1-99 (OS).
-- places: copies to roll for (default 1). sure: players who get a copy besides, without rolling (REQ-LOOT-61).
function LR.NewRollOff(item, kind, allowed, startedAt, seconds, places, sure)
    return {
        item = item, kind = kind, allowed = allowed or {}, startedAt = startedAt, seconds = seconds,
        sure = sure or {}, count = (places or 1) + #(sure or {}),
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

local function sameRoll(a, b) return a.r == b.r and (a.os or false) == (b.os or false) end

-- REQ-LOOT-61: who gets `count` copies, from sorted rolls. keep: players who have a place already; out: players who
-- don't want it. tied: the players sharing the deciding place, when a re-roll has to settle it.
function LR.Rank(rolls, count, keep, out)
    local winners, tied, cands = copyList(keep), {}, {}
    local places = count - #winners
    for _, e in ipairs(rolls) do
        if not contains(winners, e.p) and not contains(out, e.p) then cands[#cands + 1] = e end
    end
    if places > 0 then
        local last, nxt = cands[places], cands[places + 1]
        local cut = nxt and sameRoll(last, nxt) and last or nil
        for i, e in ipairs(cands) do
            if cut and sameRoll(e, cut) then
                tied[#tied + 1] = e.p
            elseif i <= places and #tied == 0 then
                winners[#winners + 1] = e.p
            end
        end
    end
    return { rolls = rolls, winners = winners, tied = tied, tie = #tied > 0 }
end

-- Sorted accepted rolls, the winners, and who is tied for the last place (REQ-LOOT-13, -61).
function LR.Result(ro)
    local list = {}
    for _, p in ipairs(ro.order) do list[#list + 1] = ro.rolls[p] end
    table.sort(list, function(a, b)
        if (a.os or false) ~= (b.os or false) then return not a.os end -- MS before OS
        if a.r ~= b.r then return a.r > b.r end
        return a.p < b.p
    end)
    return LR.Rank(list, ro.count, ro.sure)
end

-- The result of a recorded roll-off (a raid.rolls entry): its winners now, and a tie that is still open.
function LR.RecordResult(r)
    local res = LR.Rank(r.rolls, r.count, r.winners, r.out)
    res.winners = r.winners
    return res
end

-- Winners with their rolls, in order: { { p, r | nil, os } }.
function LR.WinnerRolls(rolls, winners)
    local by, out = {}, {}
    for _, e in ipairs(rolls) do by[e.p] = e end
    for i, p in ipairs(winners) do out[i] = by[p] or { p = p } end
    return out
end

local function without(list, name)
    local out = {}
    for _, p in ipairs(list or {}) do
        if p ~= name then out[#out + 1] = p end
    end
    return out
end

-- REQ-LOOT-65: strike a winner of a recorded roll-off; the next highest roll moves up.
-- Returns winners, out, next (who moved up, or nil), tied (players tied for the place); nil if not a winner.
function LR.Strike(r, player)
    if not contains(r.winners, player) then return nil end
    local keep, out = without(r.winners, player), without(r.out, player)
    out[#out + 1] = player
    local res = LR.Rank(r.rolls, r.count, keep, out)
    return res.winners, out, res.winners[#keep + 1], res.tied
end

-- REQ-LOOT-65: make someone a winner: a free place, else instead of the last winner who hasn't got the item yet.
-- pending: { [player] = true } for winners still waiting. Returns winners, out, replaced; nil if already a winner.
function LR.Pick(r, player, pending)
    if contains(r.winners, player) then return nil end
    local winners, replaced = copyList(r.winners), nil
    if #winners >= r.count then
        local at = #winners
        for i = #winners, 1, -1 do
            if pending and pending[winners[i]] then at = i break end
        end
        replaced = table.remove(winners, at)
    end
    winners[#winners + 1] = player
    return winners, without(r.out, player), replaced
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
function LR.ResultEvent(ro, raid, replaces)
    local res = LR.Result(ro)
    if #res.rolls == 0 then return nil end
    local rolls = {}
    for i, e in ipairs(res.rolls) do rolls[i] = { p = e.p, r = e.r, os = e.os } end
    return {
        raid = raid, item = ro.item, kind = ro.kind, allowed = ro.kind == "prio" and ro.allowed or nil,
        rolls = rolls, winner = not res.tie and res.winners[1] or nil, -- winner: for older clients (REQ-LOOT-62)
        count = ro.count, sure = #ro.sure > 0 and ro.sure or nil, winners = res.winners, replaces = replaces,
    }
end

-- REQ-LOOT-63: the ROLL_RESULT data when every copy goes to a sure player; nil when a roll is needed.
function LR.AwardEvent(decision, raid, replaces)
    if LR.NeedsRollOff(decision) then return nil end
    return {
        raid = raid, item = decision.item, kind = "prio", allowed = decision.allowed, rolls = {},
        winner = decision.sure[1], count = #decision.sure, sure = decision.sure, winners = decision.sure,
        replaces = replaces,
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
