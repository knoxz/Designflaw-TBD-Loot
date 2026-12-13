-- Roll-offs with roll requests (specs/loot.md, REQ-LOOT-10..16). Active only while a raid runs.
local _, ns = ...
local Env, Store, Q, L, LR = ns.Env, ns.Store, ns.Query, ns.L, ns.LootRules

local RollOff = { current = nil, last = nil, request = nil }
ns.RollOff = RollOff

local rollMatch = ns.Pattern.FromFormat(_G.RANDOM_ROLL_RESULT)

local function link(item) return Env.ChatLink(item) end -- chat and prints

local function names(list) return table.concat(list, ", ") end

-- REQ-LOOT-10: an officer may start one for this decision now?
function RollOff.CanStart(decision)
    local S = Store.State()
    return S.activeRaid ~= nil and Store.IsStaff() and not RollOff.current and decision ~= nil
        and LR.NeedsRollOff(decision)
end

local ticker
local function stopTicker()
    if ticker and ticker.Cancel then ticker:Cancel() end
    ticker = nil
end

-- Start a roll-off (officer). kind "prio" with allowed names, or "free".
function RollOff.Start(item, kind, allowed)
    local S = Store.State()
    if not S.activeRaid or not Store.IsStaff() or RollOff.current then return nil end
    local seconds = Q.Setting(S, "rollSeconds")
    local ro = LR.NewRollOff(item, kind, kind == "prio" and allowed or {}, GetTime(), seconds)
    ro.id = tostring(Env.Now()) .. "-" .. math.random(1000, 9999)
    ro.by = Env.Me()
    RollOff.current = ro
    local msg = { t = "Q", id = ro.id, item = item, kind = kind, allowed = ro.allowed, secs = seconds }
    ns.RaidComm.Send(msg)
    if kind == "prio" then
        Env.SayGroup(L.RO_ANNOUNCE_PRIO:format(link(item), names(ro.allowed), seconds))
    else
        Env.SayGroup(L.RO_ANNOUNCE_FREE:format(link(item), seconds))
    end
    RollOff.OnRequest(msg, ro.by) -- the officer may be allowed to roll too
    stopTicker()
    ticker = C_Timer.NewTicker(0.5, function()
        if RollOff.current == ro and LR.Done(ro, GetTime()) then RollOff.Finish() end
    end)
    Env.Fire("TBD_ROLL")
    return ro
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
    if not cancel then
        local S0 = Store.State()
        local raid0 = S0.activeRaid and S0.raids[S0.activeRaid]
        if #res.winners == 0 and ro.kind == "free" and raid0 and raid0.de then -- REQ-LOOT-52: nobody wants it
            Env.SayGroup(L.DE_NOBODY:format(link(ro.item), raid0.de))
            if not Q.OpenDisenchant(S0, raid0.id, ro.item) then
                Store.Author("DISENCHANT", { raid = raid0.id, item = ro.item, player = raid0.de })
            end
        elseif #res.winners == 0 then
            Env.SayGroup(L.RO_NOBODY:format(link(ro.item)))
        elseif res.tie then
            Env.SayGroup(L.RO_TIE:format(link(ro.item), names(res.winners), res.rolls[1].r))
        else
            Env.SayGroup(L.RO_WINNER:format(link(ro.item), res.winners[1], res.rolls[1].r))
        end
        local S = Store.State()
        local data = S.activeRaid and LR.ResultEvent(ro, S.activeRaid)
        if data then
            Store.Author("ROLL_RESULT", data)
            if data.winner and #Q.OwedTo(Store.State(), Env.Me(), data.winner) > 0 then -- REQ-LOOT-41
                Env.Print(L.TRADE_HINT:format(link(ro.item), data.winner))
            end
        end
    end
    ro.cancelled = cancel or nil
    RollOff.last = ro
    ns.RaidComm.Send({ t = "X", id = ro.id })
    RollOff.OnEnd({ id = ro.id })
    Env.Fire("TBD_ROLL")
end

-- REQ-LOOT-13: re-roll limited to the tied winners of the last roll-off.
function RollOff.Reroll()
    local last = RollOff.last
    if not (last and last.result and last.result.tie) then return nil end
    return RollOff.Start(last.item, "prio", last.result.winners)
end

-- The roll-off to show for an item: the running one, else the last one for it.
function RollOff.For(item)
    if RollOff.current and RollOff.current.item == item then return RollOff.current end
    if RollOff.last and RollOff.last.item == item then return RollOff.last end
    return nil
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
        secs = secs, by = sender }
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
