-- Roll-offs with roll requests (specs/loot.md, REQ-LOOT-10..16, -60..66). Active only while a raid runs.
local _, ns = ...
local Env, Store, Q, L, LR = ns.Env, ns.Store, ns.Query, ns.L, ns.LootRules

local RollOff = { current = nil, last = nil, request = nil }
ns.RollOff = RollOff

local rollMatch = ns.Pattern.FromFormat(_G.RANDOM_ROLL_RESULT)

local function link(item) return Env.ChatLink(item) end -- chat and prints

local function names(list) return table.concat(list, ", ") end

-- "2x [Item]" when there are several copies (REQ-LOOT-61).
local function links(item, n) return (n > 1 and (n .. "x ") or "") .. link(item) end

-- "Anna Alpha (95), Bert Beta (88 OS), Carl Gamma": winners with their rolls, for chat.
local function winnerText(rolls, winners)
    local out = {}
    for i, w in ipairs(LR.WinnerRolls(rolls, winners)) do
        out[i] = w.p .. (w.r and (" (" .. w.r .. (w.os and " OS" or "") .. ")") or "")
    end
    return names(out)
end

local function activeRaid()
    local S = Store.State()
    return S.activeRaid and S.raids[S.activeRaid], S
end

-- REQ-LOOT-60: copies of an item to hand out now: loot-window slots and what I hold from the running raid.
function RollOff.Copies(item)
    local raid, S = activeRaid()
    if not raid then return 0 end
    return #ns.Loot.SlotsOf(item) + #Q.ToHandOut(S, Env.Me(), raid.id, item)
end

-- The plan for an item (LR.Plan); nil while no raid runs.
function RollOff.Plan(item)
    local raid, S = activeRaid()
    if not raid or not item then return nil end
    return LR.Plan(S, raid.id, item, RollOff.Copies(item), ns.Loot.Present(), Env.Now())
end

-- The roll-off to show for an item: the running one, else the recorded one that still decides something
-- (REQ-LOOT-62), with its winners as they are now. nil when there is none.
function RollOff.For(item)
    local cur = RollOff.current
    if cur and cur.item == item then return cur end
    local raid, S = activeRaid()
    local r = raid and Q.OpenRoll(S, raid.id, item)
    if not r then return nil end
    local rolls, order = {}, {}
    for i, e in ipairs(r.rolls) do rolls[e.p], order[i] = e, e.p end
    local last = RollOff.last
    return {
        item = item, kind = r.kind, allowed = r.allowed or {}, rolls = rolls, order = order, count = r.count, sure = r.sure,
        ignored = last and last.event == r.id and last.ignored or {}, -- only this client saw them
        ended = true, result = LR.RecordResult(r), record = r, by = r.by,
    }
end

-- REQ-LOOT-10, -61: may I start a roll-off now? ro: RollOff.For(item), a tie is re-rolled.
function RollOff.CanStart(plan, ro)
    if not plan or RollOff.current or not Store.IsStaff() then return false end
    return ro ~= nil and ro.ended == true and ro.result.tie or LR.NeedsRollOff(plan.decision)
end

local ticker
local function stopTicker()
    if ticker and ticker.Cancel then ticker:Cancel() end
    ticker = nil
end

-- Start a roll-off (officer). kind "prio" with allowed names, or "free".
-- opts: places (copies to roll for, default 1), sure (players who get one besides), replaces (REQ-LOOT-60, -61).
function RollOff.Start(item, kind, allowed, opts)
    local S = Store.State()
    if not S.activeRaid or not Store.IsStaff() or RollOff.current then return nil end
    opts = opts or {}
    local places, sure = opts.places or 1, opts.sure or {}
    local seconds = Q.Setting(S, "rollSeconds")
    local ro = LR.NewRollOff(item, kind, kind == "prio" and allowed or {}, GetTime(), seconds, places, sure)
    ro.id = tostring(Env.Now()) .. "-" .. math.random(1000, 9999)
    ro.by, ro.replaces = Env.Me(), opts.replaces
    RollOff.current = ro
    local msg = { t = "Q", id = ro.id, item = item, kind = kind, allowed = ro.allowed, secs = seconds, n = places }
    ns.RaidComm.Send(msg)
    if kind == "prio" then
        Env.SayGroup(L.RO_ANNOUNCE_PRIO:format(links(item, places), names(ro.allowed), seconds))
    else
        Env.SayGroup(L.RO_ANNOUNCE_FREE:format(links(item, places), seconds))
    end
    -- a line of its own: long name lists must not push it over the chat limit
    if places > 1 then Env.SayGroup(L.RO_TOP_N:format(places, places)) end
    if #sure > 0 then Env.SayGroup(L.RO_SURE:format(link(item), names(sure))) end
    RollOff.OnRequest(msg, ro.by) -- the officer may be allowed to roll too
    stopTicker()
    ticker = C_Timer.NewTicker(0.5, function()
        if RollOff.current == ro and LR.Done(ro, GetTime()) then RollOff.Finish() end
    end)
    Env.Fire("TBD_ROLL")
    return ro
end

-- REQ-LOOT-13, -61: re-roll between the tied players for what is left; the others keep their win.
function RollOff.Reroll(item)
    local ro = RollOff.For(item)
    if not (ro and ro.ended and ro.result.tie) then return nil end
    local res = ro.result
    return RollOff.Start(item, "prio", res.tied,
        { places = ro.count - #res.winners, sure = res.winners, replaces = { ro.record.id } })
end

-- The "Request rolls" buttons: one roll-off for all copies that are not promised yet (REQ-LOOT-60).
function RollOff.Request(item)
    local ro, plan = RollOff.For(item), RollOff.Plan(item)
    if not RollOff.CanStart(plan, ro) then return nil end
    if ro and ro.result.tie then return RollOff.Reroll(item) end
    local d = plan.decision
    return RollOff.Start(item, d.kind, d.allowed, { places = d.places, sure = d.sure, replaces = plan.replaces })
end

-- Winners I owe the item to: say how it gets to them (REQ-LOOT-41).
local function hintTrades(item, winners)
    for _, p in ipairs(winners) do
        for _, o in ipairs(Q.OwedTo(Store.State(), Env.Me(), p)) do
            if o.item == item then
                Env.Print(L.TRADE_HINT:format(link(item), p))
                break
            end
        end
    end
end

-- REQ-LOOT-52, -61: copies of a free item nobody rolled for go to the raid's disenchanter. Returns how many.
local function restToDisenchanter(ro, raid)
    local S = Store.State()
    local n = math.max(ro.count, RollOff.Copies(ro.item)) - #Q.PendingWins(S, raid.id, ro.item)
        - #Q.OpenDisenchants(S, raid.id, ro.item)
    for _ = 1, n do Store.Author("DISENCHANT", { raid = raid.id, item = ro.item, player = raid.de }) end
    return n
end

-- End the running roll-off: announce, record (REQ-LOOT-14, -15). cancel = no result.
function RollOff.Finish(cancel)
    local ro = RollOff.current
    if not ro then return end
    stopTicker()
    RollOff.current = nil
    ro.ended = true
    local res = LR.Result(ro)
    ro.result = res
    local raid = activeRaid()
    if not cancel and raid then
        local de = ro.kind == "free" and raid.de
        if #res.rolls == 0 then
            if de then
                Env.SayGroup(L.DE_NOBODY:format(links(ro.item, ro.count), de))
                restToDisenchanter(ro, raid)
            else
                Env.SayGroup(L.RO_NOBODY:format(links(ro.item, ro.count)))
            end
        else
            if #res.winners > 1 then
                Env.SayGroup(L.RO_WINNERS:format(links(ro.item, ro.count), winnerText(res.rolls, res.winners)))
            elseif #res.winners == 1 then
                local w = LR.WinnerRolls(res.rolls, res.winners)[1]
                if w.r then
                    Env.SayGroup(L.RO_WINNER:format(link(ro.item), w.p, w.r))
                end
            end
            if res.tie then
                Env.SayGroup(L.RO_TIE:format(link(ro.item), names(res.tied), LR.WinnerRolls(res.rolls, res.tied)[1].r))
            end
            local ev = Store.Author("ROLL_RESULT", LR.ResultEvent(ro, raid.id, ro.replaces))
            ro.event = ev and ns.Log.Id(ev.a, ev.n)
            if de and not res.tie and #res.winners < ro.count and restToDisenchanter(ro, raid) > 0 then
                Env.SayGroup(L.DE_REST:format(link(ro.item), de))
            end
            hintTrades(ro.item, res.winners)
        end
    end
    ro.cancelled = cancel or nil
    RollOff.last = ro
    ns.RaidComm.Send({ t = "X", id = ro.id })
    RollOff.OnEnd({ id = ro.id })
    Env.Fire("TBD_ROLL")
end

------------------------------------------------------------------------
-- Winners without a roll, and changing them (REQ-LOOT-63..66)
------------------------------------------------------------------------
-- REQ-LOOT-63: may the copies I hold be assigned to the sure players without a roll?
function RollOff.CanAward(plan)
    local raid, S = activeRaid()
    return raid ~= nil and plan ~= nil and not RollOff.current and Store.IsStaff() and plan.free > 0
        and not LR.NeedsRollOff(plan.decision) and #Q.ToHandOut(S, Env.Me(), raid.id, plan.item) > 0
end

function RollOff.Award(item)
    local plan = RollOff.Plan(item)
    if not RollOff.CanAward(plan) then return nil end
    local winners = plan.decision.sure
    Env.SayGroup(L.RO_AWARDED:format(links(item, #winners), names(winners)))
    Store.Author("ROLL_RESULT", LR.AwardEvent(plan.decision, Store.State().activeRaid))
    hintTrades(item, winners)
    Env.Fire("TBD_ROLL")
    return true
end

-- Winners of the recorded roll-off r who still wait for the item: { [player] = true }.
function RollOff.Waiting(raidId, r)
    local out = {}
    for _, w in ipairs(Q.PendingWins(Store.State(), raidId, r.item)) do
        if w.roll.id == r.id then out[w.player] = true end
    end
    return out
end

-- What striking or picking a player would do (REQ-LOOT-65): { winners, out, strike, next, tied, replaced, has }.
-- has: the winner who loses the item has received it already. nil: unknown roll-off or a deleted raid.
function RollOff.Change(raidId, rollId, player)
    local S = Store.State()
    local r = Q.FindRoll(S, raidId, rollId)
    if not r or S.raids[raidId].deleted then return nil end
    local waiting = RollOff.Waiting(raidId, r)
    if LR.Contains(r.winners, player) then
        local winners, out, nxt, tied = LR.Strike(r, player)
        return { item = r.item, winners = winners, out = out, strike = true, next = nxt, tied = tied, has = not waiting[player] and player }
    end
    local winners, out, replaced = LR.Pick(r, player, waiting)
    return { item = r.item, winners = winners, out = out, replaced = replaced, has = replaced and not waiting[replaced] and replaced }
end

-- Record new winners (REQ-LOOT-64) and post them.
function RollOff.SetWinners(raidId, rollId, winners, out)
    local r = Q.FindRoll(Store.State(), raidId, rollId)
    if not r or not Store.IsStaff() then return nil end
    local ev = Store.Author("ROLL_WINNERS", { raid = raidId, roll = rollId, winners = winners, out = #out > 0 and out or nil })
    if not ev then return nil end
    if #winners > 0 then
        Env.SayGroup(L.RO_CHANGED:format(link(r.item), winnerText(r.rolls, winners)))
    else
        Env.SayGroup(L.RO_CHANGED_NONE:format(link(r.item)))
    end
    hintTrades(r.item, winners)
    Env.Fire("TBD_ROLL")
    return ev
end

-- REQ-LOOT-66: give a loot slot to a player. When every copy has a winner and this player isn't one, they take the
-- last waiting winner's place; given to the disenchanter (de), that winner is struck without a successor.
function RollOff.Give(slot, item, player, hold, de)
    local raid = activeRaid()
    local plan = RollOff.Plan(item)
    if not ns.Loot.Give(slot, player, hold) then return false end
    local last = plan and plan.free == 0 and plan.pending[#plan.pending]
    if not last or hold then return true end
    for _, d in ipairs(plan.disenchants) do
        if d.player == player then return true end -- this copy was decided already; the winners keep theirs
    end
    if not de then
        for _, w in ipairs(plan.pending) do
            if w.player == player then return true end
        end
    end
    local r, winners, out = last.roll, {}, {}
    for _, p in ipairs(r.winners) do
        if p ~= last.player then
            winners[#winners + 1] = p
        elseif not de and not LR.Contains(r.winners, player) then
            winners[#winners + 1] = player
        end
    end
    for _, p in ipairs(r.out) do
        if p ~= player then out[#out + 1] = p end
    end
    if de then -- no raid chat line: the item is already on its way
        out[#out + 1] = last.player
        Store.Author("ROLL_WINNERS", { raid = raid.id, roll = r.id, winners = winners, out = out })
    else
        RollOff.SetWinners(raid.id, r.id, winners, out)
    end
    return true
end

-- REQ-LOOT-12: rolls only from the server's system message.
Env.On("CHAT_MSG_SYSTEM", function(_, msg)
    local ro = RollOff.current
    if not ro or not Env.Readable(msg) then return end
    local c = rollMatch(msg)
    if not c then return end
    local player = Env.ResolveName(c[1])
    LR.AddRoll(ro, player, tonumber(c[2]), tonumber(c[3]), tonumber(c[4]))
    Env.Fire("TBD_ROLL")
    if LR.Done(ro, GetTime()) then RollOff.Finish() end
end)

------------------------------------------------------------------------
-- Player side (REQ-LOOT-11)
------------------------------------------------------------------------
function RollOff.OnRequest(msg, sender)
    local item = ns.U.IsPosInt(msg.item) and msg.item
    if not item or (msg.kind ~= "prio" and msg.kind ~= "free") or not ns.U.IsArrayOf(msg.allowed, ns.U.IsName, 40) then
        return
    end
    if Store.IsOutsider() then return end
    local me = Env.Me()
    local secs = ns.U.IsPosInt(msg.secs) and math.min(msg.secs, 120) or 30
    if msg.kind == "prio" and not LR.Contains(msg.allowed, me) then
        Env.Print(L.RO_RESERVED:format(link(item), names(msg.allowed)))
        return
    end
    RollOff.request = { id = msg.id, item = item, kind = msg.kind, allowed = msg.allowed, until_ = GetTime() + secs,
        secs = secs, by = sender, n = ns.U.IsPosInt(msg.n) and math.min(msg.n, 40) or 1 }
    if ns.RollUI then ns.RollUI.ShowRequest(RollOff.request) end
end

function RollOff.OnEnd(msg)
    if RollOff.request and RollOff.request.id == msg.id then
        RollOff.request = nil
        if ns.RollUI then ns.RollUI.HideRequest() end
    end
end

-- Button in the popup: MS (1-100) or OS (1-99).
function RollOff.RollMine(os)
    local r = RollOff.request
    if not r or r.rolled then return end
    r.rolled = true
    Env.Roll(1, os and ns.Rules.OS_HIGH or ns.Rules.MS_HIGH)
    if ns.RollUI then ns.RollUI.HideRequest() end
end

ns.RaidComm.On("Q", RollOff.OnRequest)
ns.RaidComm.On("X", RollOff.OnEnd)

-- A raid that ends also ends its roll-off.
Env.On("TBD_STATE", function()
    if not Store.State().activeRaid then
        if RollOff.current then RollOff.Finish(true) end
        RollOff.OnEnd({ id = RollOff.request and RollOff.request.id })
    end
end)
