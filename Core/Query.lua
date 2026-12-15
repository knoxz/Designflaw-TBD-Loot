-- Read-only views on replayed state: attendance, received, penalty (specs/raid.md, items.md, prio.md).
local _, ns = ...
local U, Replay = ns.U, ns.Replay

local Q = {}
ns.Query = Q

Q.Setting = Replay.Setting
Q.IsOwner = Replay.IsOwner
Q.IsStaff = Replay.IsStaff
Q.IsMember = Replay.IsMember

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

-- REQ-RAID-18: false for raids in the first graceWeeks of their phase.
function Q.CountsForAttendance(S, raid)
    local phaseT = raid.phaseT or firstRaidT(S) or raid.startT
    return raid.startT >= phaseT + Q.Setting(S, "graceWeeks") * ns.WEEK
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

-- REQ-PRIO-13: when attendance starts to affect the prio, given the oldest counted raid; nil while no raid counts.
function Q.AttendanceFrom(S, oldest)
    if not oldest then return nil end
    return oldest + math.min(Q.Setting(S, "minWeeks"), Q.Setting(S, "windowWeeks") - 1) * ns.WEEK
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

-- REQ-LOOT-40: copies I hold to hand out, each paired with a roll-off winner: { player, item, key, raid }, by key.
local function toHandOut(S, me, c)
    if c.holder ~= me or c.de or not live(S, c) then return false end
    if c.held then return true end
    local raid = c.raid and S.raids[c.raid]
    return raid ~= nil and raid.mode == "collect" and raid.lead == me and c.receiver == me
        and c.via ~= "trade" and not c.fixedBy
end

function Q.Owed(S, me)
    local groups, order = {}, {}
    for _, c in pairs(S.copies) do
        if toHandOut(S, me, c) then
            local g = c.raid .. "|" .. c.item
            if not groups[g] then
                groups[g] = { raid = c.raid, item = c.item, copies = {} }
                order[#order + 1] = g
            end
            local list = groups[g].copies
            list[#list + 1] = c
        end
    end
    local out = {}
    for _, g in ipairs(order) do
        local grp = groups[g]
        table.sort(grp.copies, function(a, b) return a.key < b.key end)
        local delivered = {}
        for _, c in pairs(S.copies) do
            if c.raid == grp.raid and c.item == grp.item and c.holder then delivered[c.holder] = true end
        end
        -- roll-off winners and open DISENCHANTs (REQ-LOOT-54) for the item, newest first
        local raid = S.raids[grp.raid]
        local cands = {}
        for _, r in ipairs(raid.rolls or {}) do
            if r.item == grp.item and r.winner then cands[#cands + 1] = { t = r.t, id = r.id, player = r.winner } end
        end
        for _, dd in ipairs(raid.disenchants or {}) do
            if dd.item == grp.item and not dd.key then cands[#cands + 1] = { t = dd.t, id = dd.id, player = dd.player, de = true } end
        end
        table.sort(cands, function(a, b)
            if a.t ~= b.t then return a.t > b.t end
            return a.id > b.id
        end)
        local picked, seen = {}, {}
        for _, e in ipairs(cands) do
            local p = e.player
            if p ~= me and (e.de or (not seen[p] and not delivered[p])) then
                if not e.de then seen[p] = true end
                picked[#picked + 1] = e
                if #picked == #grp.copies then break end
            end
        end
        for i = 1, #picked do -- oldest of the picked winners gets the lowest copy
            local c = grp.copies[i]
            local e = picked[#picked + 1 - i]
            out[#out + 1] = { player = e.player, de = e.de, item = c.item, key = c.key, raid = c.raid }
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- REQ-LOOT-53: the raid's first open DISENCHANT for an item, or nil.
function Q.OpenDisenchant(S, raidId, item)
    local raid = raidId and S.raids[raidId]
    for _, dd in ipairs(raid and raid.disenchants or {}) do
        if dd.item == item and not dd.key then return dd end
    end
    return nil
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
