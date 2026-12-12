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

-- REQ-RAID-09: attended / roster raids started within the window.
function Q.Attendance(S, player, now)
    local from = now - Q.Setting(S, "windowWeeks") * ns.WEEK
    local att, total = 0, 0
    for _, id in ipairs(S.raidList) do
        local raid = S.raids[id]
        if not raid.deleted and raid.startT >= from and raid.startT <= now then -- REQ-RAID-15
            total = total + 1
            if Q.Attended(raid, player) then att = att + 1 end
        end
    end
    return att, total
end

-- REQ-PRIO-02 (integer math, strict boundaries)
function Q.Tier(att, total)
    if total > 0 and 4 * att > 3 * total then return 1 end
    if total > 0 and 2 * att > total then return 2 end
    return 3
end

-- REQ-ITEM-10
function Q.Received(S, player, item)
    for _, c in pairs(S.copies) do
        if c.holder == player and c.item == item and c.phase == S.phase.n and live(S, c) then return true end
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
    for _, id in ipairs(S.raidList) do -- the first raid that is not deleted (REQ-RAID-15)
        if not S.raids[id].deleted then return S.raids[id].startT end
    end
    return nil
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
    local att, total = Q.Attendance(S, player, now)
    local tier = Q.Tier(att, total)
    local received = Q.ReceivedCount(S, player)
    local penalty, weeks = Q.Penalty(S, player, now)
    return {
        player = player, att = att, total = total, pct = total > 0 and math.floor(att * 100 / total) or 0,
        tier = tier, received = received, penalty = penalty, weeks = weeks, base = tier + received + penalty,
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

function Q.Holdings(S, player)
    local out = {}
    for _, c in pairs(S.copies) do
        if c.holder == player and live(S, c) then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end
