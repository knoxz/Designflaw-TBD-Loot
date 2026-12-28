-- Read-only views on replayed state: attendance, received, penalty (specs/raid.md, items.md, prio.md).
local _, ns = ...
local U, Replay = ns.U, ns.Replay

local Q = {}
ns.Query = Q

Q.Setting = Replay.Setting
Q.IsOwner = Replay.IsOwner
Q.IsStaff = Replay.IsStaff
Q.IsMember = Replay.IsMember
Q.Dropped = Replay.Dropped -- REQ-BIS-17

-- Roster members, sorted (REQ-ROLE-10).
function Q.Raiders(S)
    return U.Keys(S.members)
end

-- REQ-ROLE-13: members, owner and officers; everyone before a roster exists.
function Q.IsInsider(S, name)
    if not S.roster then return true end
    if type(name) ~= "string" then return false end
    return Q.IsMember(S, name) or Q.IsStaff(S, name) or false
end

-- REQ-RAID-13: an officer correction overrides ATTEND and bench.
function Q.Attended(raid, player)
    local m = raid.manual and raid.manual[player]
    if m ~= nil then return m end
    return raid.attendees[player] == true or raid.bench[player] == true
end

-- Everyone connected to a raid, sorted by name: { player, present, auto, bench, manual }.
function Q.RaidAttendees(raid)
    local seen = {}
    for _, t in ipairs({ raid.attendees, raid.bench, raid.manual or {} }) do
        for p in pairs(t) do seen[p] = true end
    end
    local out = {}
    for _, p in ipairs(U.Keys(seen)) do
        local m = raid.manual and raid.manual[p]
        out[#out + 1] = {
            player = p, present = Q.Attended(raid, p), auto = raid.attendees[p] == true,
            bench = raid.bench[p] == true, manual = m,
        }
    end
    return out
end

-- REQ-RAID-15: copies from a deleted raid don't count anywhere.
local function live(S, c)
    local raid = c.raid and S.raids[c.raid]
    return not (raid and raid.deleted)
end
Q.LiveCopy = live

-- All copies that dropped in a raid, by time, then key (REQ-ITEM-16).
function Q.RaidLoot(S, raidId)
    local out = {}
    for _, c in pairs(S.copies) do
        if c.raid == raidId then out[#out + 1] = c end
    end
    table.sort(out, function(a, b)
        if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end
        return a.key < b.key
    end)
    return out
end

-- The first raid that is not deleted (REQ-RAID-15), or nil.
local function firstRaidT(S)
    for _, id in ipairs(S.raidList) do
        if not S.raids[id].deleted then return S.raids[id].startT end
    end
    return nil
end

-- REQ-RAID-19: false for raids an officer marked as not counting for attendance.
function Q.CountsForAttendance(S, raid)
    return not raid.uncounted
end

-- REQ-RAID-09: attended / counted roster raids started within the window, and the start of the oldest of them.
function Q.Attendance(S, player, now)
    local from = now - Q.Setting(S, "windowWeeks") * ns.WEEK
    local att, total, oldest = 0, 0, nil
    for _, id in ipairs(S.raidList) do
        local raid = S.raids[id]
        if not raid.deleted and raid.startT >= from and raid.startT <= now -- REQ-RAID-15
            and Q.CountsForAttendance(S, raid) then
            total = total + 1
            if not oldest or raid.startT < oldest then oldest = raid.startT end
            if Q.Attended(raid, player) then att = att + 1 end
        end
    end
    return att, total, oldest
end

-- REQ-RAID-20: how often a player was on the bench, over all phases and also in raids that don't count for attendance.
-- { benched = { { raid, t, inRaid, uncounted } } newest first, raided = attended without bench, missed = closed raids
-- not attended since their first one }
function Q.Bench(S, player)
    local out = { benched = {}, raided = 0, missed = 0 }
    local joined = false
    for _, id in ipairs(S.raidList) do
        local raid = S.raids[id]
        if not raid.deleted then
            if not Q.Attended(raid, player) then
                if joined and raid.closeT then out.missed = out.missed + 1 end
            else
                joined = true
                if raid.bench[player] then
                    table.insert(out.benched, 1, {
                        raid = id, t = raid.startT, inRaid = raid.attendees[player] == true,
                        uncounted = not Q.CountsForAttendance(S, raid),
                    })
                else
                    out.raided = out.raided + 1
                end
            end
        end
    end
    return out
end

-- REQ-UI-33: sort Roster rows by "player", "base" (prio), "bench" or "other"; equal values by prio, then name.
function Q.SortRoster(rows, key, desc)
    table.sort(rows, function(a, b)
        if a[key] ~= b[key] then
            if desc then return a[key] > b[key] end
            return a[key] < b[key]
        end
        if a.base ~= b.base then return a.base < b.base end
        return a.player < b.player
    end)
    return rows
end

-- REQ-RAID-18: the end of the first graceWeeks of the current phase, or nil before the first raid.
function Q.GraceEndT(S)
    local startT = Q.PhaseStartT(S)
    return startT and startT + Q.Setting(S, "graceWeeks") * ns.WEEK
end

-- REQ-PRIO-13, REQ-RAID-18: when attendance starts to affect the prio, given the oldest counted raid; nil while no
-- raid counts. The later of: minWeeks after the oldest counted raid, and the end of the phase's first graceWeeks.
function Q.AttendanceFrom(S, oldest)
    if not oldest then return nil end
    local from = oldest + math.min(Q.Setting(S, "minWeeks"), Q.Setting(S, "windowWeeks") - 1) * ns.WEEK
    local grace = Q.GraceEndT(S)
    if grace and grace > from then from = grace end
    return from
end

-- REQ-PRIO-02 (integer math, strict boundaries)
function Q.Tier(att, total)
    if total > 0 and 4 * att > 3 * total then return 1 end
    if total > 0 and 2 * att > total then return 2 end
    return 3
end

-- REQ-ITEM-10; a copy held for a roll-off counts for nobody (REQ-ITEM-19)
function Q.Received(S, player, item)
    for _, c in pairs(S.copies) do
        if c.holder == player and c.item == item and c.phase == S.phase.n and not c.held and not c.de and live(S, c) then
            return true
        end
    end
    return false
end

function Q.List(S, player)
    local l = S.lists[player]
    local out = {}
    if l then
        for i, item in ipairs(l.order) do out[i] = item end
    end
    return out
end

function Q.OnList(S, player, item)
    local l = S.lists[player]
    return l and l.items[item] == true or false
end

-- REQ-ITEM-11, -14
function Q.ReceivedCount(S, player)
    local n = 0
    for _, item in ipairs(Q.List(S, player)) do
        if Q.Received(S, player, item) then n = n + 1 end
    end
    return n
end

-- REQ-PRIO-05
function Q.PhaseStartT(S)
    if S.phase.n > 0 then return S.phase.startT end
    return firstRaidT(S)
end

-- REQ-PRIO-06
function Q.JoinT(S, player, now)
    for _, id in ipairs(S.raidList) do
        local raid = S.raids[id]
        if not raid.deleted and raid.phase == S.phase.n and Q.Attended(raid, player) then return raid.startT end
    end
    if S.activeRaid then return S.raids[S.activeRaid].startT end
    return now
end

-- REQ-PRIO-04: returns penalty, weeks
function Q.Penalty(S, player, now)
    local startT = Q.PhaseStartT(S)
    if not startT then return 0, 0 end
    local joinT = Q.JoinT(S, player, now)
    local weeks = math.floor((joinT - startT) / ns.WEEK)
    if weeks < 0 then weeks = 0 end
    return math.floor(weeks / Q.Setting(S, "penaltyWeeks")), weeks
end

-- Everything the roster tab shows for one player.
function Q.PlayerInfo(S, player, now)
    local att, total, oldest = Q.Attendance(S, player, now)
    local countsFrom = Q.AttendanceFrom(S, oldest)
    local counts = countsFrom ~= nil and now >= countsFrom
    local tier = counts and Q.Tier(att, total) or 1 -- REQ-PRIO-13
    local received = Q.ReceivedCount(S, player)
    local penalty, weeks = Q.Penalty(S, player, now)
    return {
        player = player, att = att, total = total, pct = total > 0 and math.floor(att * 100 / total) or 0,
        counts = counts, countsFrom = countsFrom, tier = tier, received = received, penalty = penalty, weeks = weeks, base = tier + received + penalty,
        list = Q.List(S, player), role = Q.IsOwner(S, player) and "owner" or (Q.IsStaff(S, player) and "officer" or nil),
    }
end

function Q.PendingRequests(S)
    local out = {}
    for _, r in pairs(S.requests) do
        if r.status == "pending" then out[#out + 1] = r end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- The player's newest removal request for the item (any status), or nil. Newest = later time, then higher id.
function Q.LastRequest(S, player, item)
    local best
    for _, r in pairs(S.requests) do
        if r.player == player and r.item == item then
            if not best or r.t > best.t or (r.t == best.t and r.id > best.id) then best = r end
        end
    end
    return best
end

-- REQ-LOOT-26, -27: copies held for a later roll-off, by key; player and raid are optional filters.
function Q.Held(S, player, raidId)
    local out = {}
    for _, c in pairs(S.copies) do
        if c.held and live(S, c) and (not player or c.holder == player) and (not raidId or c.raid == raidId) then
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- REQ-LOOT-40: a copy I hold to hand out: held for a roll-off, or collected as the loot officer.
local function toHandOut(S, me, c)
    if c.holder ~= me or c.de or not live(S, c) then return false end
    if c.held then return true end
    local raid = c.raid and S.raids[c.raid]
    return raid ~= nil and raid.mode == "collect" and raid.lead == me and c.receiver == me
        and c.via ~= "trade" and not c.fixedBy
end

-- The copies I hold to hand out, by key; raid and item are optional filters (REQ-LOOT-60).
function Q.ToHandOut(S, me, raidId, item)
    local out = {}
    for _, c in pairs(S.copies) do
        if (not raidId or c.raid == raidId) and (not item or c.item == item) and toHandOut(S, me, c) then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- When the holder got a copy (REQ-ITEM-25).
local function gotT(S, c)
    if c.via == "trade" then
        for i = #(c.history or {}), 1, -1 do
            if c.history[i].k == "trade" then return c.history[i].t end
        end
    end
    local raid = c.addedBy and c.raid and S.raids[c.raid]
    return raid and raid.startT or c.t or 0
end

-- REQ-ITEM-25: what a player got this phase outside their prio: { { item, key, t, by } }, newest first; by: the officer
-- who added it by hand. Second result: the entries an officer removed (REQ-ITEM-27). Third: this player's
-- entries whose item is ignored for everyone (REQ-ITEM-26).
function Q.OtherItems(S, player)
    local got = {}
    for _, c in pairs(S.copies) do
        if c.holder == player and c.phase == S.phase.n and not c.held and not c.de and live(S, c)
            and not toHandOut(S, player, c) then
            got[#got + 1] = { item = c.item, key = c.key, t = gotT(S, c), off = c.otherOff }
        end
    end
    for id, e in pairs(S.otherAdded) do -- REQ-ITEM-28
        if e.player == player and e.phase == S.phase.n then
            got[#got + 1] = { item = e.item, key = id, t = e.t, by = e.by, off = e.off }
        end
    end
    table.sort(got, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.key < b.key
    end)
    local out, removed, ignored, counted = {}, {}, {}, {}
    for _, e in ipairs(got) do
        if not e.by and Q.OnList(S, player, e.item) and not counted[e.item] then
            counted[e.item] = true -- the received BiS item (REQ-ITEM-14)
        else
            table.insert(S.ignored[e.item] and ignored or e.off and removed or out, 1, e)
        end
    end
    return out, removed, ignored
end

-- REQ-ITEM-26: sorted item ids.
function Q.IgnoredItems(S) return U.Keys(S.ignored) end

-- When copies of the item from the raid reached each player for good: { [player] = { times, ascending } }. A copy
-- that is then held for a roll-off or disenchanted doesn't count (REQ-LOOT-62).
local function arrivals(S, raidId, item)
    local out = {}
    for _, c in pairs(S.copies) do
        if c.raid == raidId and c.item == item then
            local h = c.history or {}
            for i, e in ipairs(h) do
                local after = h[i + 1] and h[i + 1].k
                if (e.k == "drop" or e.k == "trade" or e.k == "fix") and e.p and after ~= "hold" and after ~= "de" then
                    out[e.p] = out[e.p] or {}
                    table.insert(out[e.p], e.t)
                end
            end
        end
    end
    for _, list in pairs(out) do table.sort(list) end
    return out
end

-- REQ-LOOT-62: roll-off wins whose copy has not reached the winner yet, in log order: { { player, roll } }.
function Q.PendingWins(S, raidId, item)
    local raid = raidId and S.raids[raidId]
    local out = {}
    if not raid then return out end
    local came = arrivals(S, raidId, item)
    for _, r in ipairs(raid.rolls or {}) do
        if r.item == item and not r.replacedBy then
            local sure = {}
            for _, p in ipairs(r.sure) do sure[p] = true end
            for _, p in ipairs(r.winners) do
                local since, settled = sure[p] and r.sureT or r.t, false
                for i, t in ipairs(came[p] or {}) do
                    if t >= since then
                        table.remove(came[p], i) -- each copy settles one win
                        settled = true
                        break
                    end
                end
                if not settled then out[#out + 1] = { player = p, roll = r } end
            end
        end
    end
    return out
end

-- A recorded roll-off by its event id, or nil.
function Q.FindRoll(S, raidId, id)
    local raid = raidId and S.raids[raidId]
    for _, r in ipairs(raid and raid.rolls or {}) do
        if r.id == id then return r end
    end
    return nil
end

-- The roll-off that still decides something for an item: the newest with a winner waiting for the item, or the last one
-- while it has no winner (a tie, everyone struck). nil: nothing open.
function Q.OpenRoll(S, raidId, item)
    local raid = raidId and S.raids[raidId]
    if not raid then return nil end
    local waiting = {}
    for _, w in ipairs(Q.PendingWins(S, raidId, item)) do waiting[w.roll.id] = true end
    local newest = true
    for i = #(raid.rolls or {}), 1, -1 do
        local r = raid.rolls[i]
        if r.item == item and not r.replacedBy then
            if waiting[r.id] then return r end
            if newest and (#r.winners == 0 or ns.LootRules.RecordResult(r).tie) then return r end
            newest = false
        end
    end
    return nil
end

-- REQ-LOOT-40, -54: copies I hold to hand out, each paired with a roll-off winner or a disenchanter:
-- { player, de, item, key, raid }, by key.
function Q.Owed(S, me)
    local groups, order = {}, {}
    for _, c in ipairs(Q.ToHandOut(S, me)) do
        local g = c.raid .. "|" .. c.item
        if not groups[g] then
            groups[g] = { raid = c.raid, item = c.item, copies = {} }
            order[#order + 1] = g
        end
        table.insert(groups[g].copies, c)
    end
    local out = {}
    for _, g in ipairs(order) do
        local grp = groups[g]
        local cands = {}
        for i, w in ipairs(Q.PendingWins(S, grp.raid, grp.item)) do
            if w.player ~= me then cands[#cands + 1] = { t = w.roll.t, id = w.roll.id, i = i, player = w.player } end
        end
        for i, dd in ipairs(Q.OpenDisenchants(S, grp.raid, grp.item)) do
            if dd.player ~= me then cands[#cands + 1] = { t = dd.t, id = dd.id, i = i, player = dd.player, de = true } end
        end
        -- the newest decisions count when there are more than copies; within one roll-off the better place first
        local function order2(newestFirst)
            return function(a, b)
                if a.t ~= b.t then return (a.t > b.t) == newestFirst end
                if a.id ~= b.id then return (a.id > b.id) == newestFirst end
                return a.i < b.i
            end
        end
        table.sort(cands, order2(true))
        local picked = {}
        for i = 1, math.min(#cands, #grp.copies) do picked[i] = cands[i] end
        table.sort(picked, order2(false)) -- the oldest of them gets the lowest copy
        for i, e in ipairs(picked) do
            local c = grp.copies[i]
            out[#out + 1] = { player = e.player, de = e.de, item = c.item, key = c.key, raid = c.raid }
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- The raid's open DISENCHANTs for an item, in log order (REQ-LOOT-51).
function Q.OpenDisenchants(S, raidId, item)
    local raid = raidId and S.raids[raidId]
    local out = {}
    for _, dd in ipairs(raid and raid.disenchants or {}) do
        if dd.item == item and not dd.key then out[#out + 1] = dd end
    end
    return out
end

-- REQ-LOOT-53: the first of them, or nil.
function Q.OpenDisenchant(S, raidId, item)
    return Q.OpenDisenchants(S, raidId, item)[1]
end

function Q.OwedTo(S, me, player)
    local out = {}
    for _, o in ipairs(Q.Owed(S, me)) do
        if o.player == player then out[#out + 1] = o end
    end
    return out
end

function Q.Holdings(S, player)
    local out = {}
    for _, c in pairs(S.copies) do
        if c.holder == player and live(S, c) then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- REQ-ITEM-23: seconds to wait before reporting that `receiver` got an item. The master looter's LOOT_ASSIGN comes at
-- once, then the receiver, then one owner/officer after the other. staff: sorted names.
function Q.ReportDelay(staff, me, receiver)
    if me == receiver then return 1 end
    for i, name in ipairs(staff) do
        if name == me then return 1 + i end
    end
    return 2 + #staff
end

-- REQ-ITEM-24: has the other side recorded this trade, completed at time t?
function Q.TradeKnown(S, d, me, t)
    local sig = ns.Replay.TradeSignature(d)
    for _, tr in ipairs(S.trades) do
        if tr.sig == sig and tr.author ~= me and math.abs(tr.t - t) <= 10 then return true end
    end
    return false
end

-- REQ-UI-27: the Log tab's rows in log order: { ev, id, also = { events that only repeat this one } or nil }.
-- all: a row for every event instead.
function Q.LogRows(sorted, verdicts, all)
    local ids, rows, byId = ns.Log.Ids(sorted), {}, {}
    for _, ev in ipairs(sorted) do
        local id = ids[ev]
        local v = verdicts[id]
        local first = not all and v and v.dup and byId[v.dup]
        if first then
            first.also = first.also or {}
            first.also[#first.also + 1] = ev
        else
            local row = { ev = ev, id = id }
            rows[#rows + 1], byId[id] = row, row
        end
    end
    return rows
end
