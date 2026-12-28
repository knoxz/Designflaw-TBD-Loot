-- Deterministic replay of the sorted log into state, with permission checks per event (REQ-LOG-10, -11, -12).
local _, ns = ...
local U, Rules = ns.U, ns.Rules

local Replay = {}
ns.Replay = Replay

local function fresh(verdicts)
    return {
        roster = nil,         -- { id, owner, officers = {}, guild, settings, createdT }
        raids = {},           -- [raidId] = { id, startT, closeT, startedBy, attendees = {}, bench = {}, manual = {}, phase, phaseT, uncounted }
        raidList = {},        -- raid ids in start order
        activeRaid = nil,
        firstRaidT = nil,
        phase = { n = 0 },    -- { n, startT, id, name }
        lists = {},           -- [player] = { items = { [item] = true }, order = { item, ... } }
        requests = {},        -- [reqId] = { id, player, item, status = "pending" | "approved" | "lapsed" | "cancelled" | "declined", by, why }
        reasonRule = nil,     -- true once a request came with a reason (REQ-BIS-16)
        copies = {},          -- [key] = { key, item, holder, receiver, phase, raid, t, wanted, assignedBy, addedBy, fixedBy, via, otherOff }
        ignored = {},         -- [item] = true: never counted as an item outside the prio (REQ-ITEM-26)
        otherAdded = {},      -- [eventId] = { id, player, item, t, phase, by, off }: added by staff (REQ-ITEM-28)
        trades = {},          -- applied trades, for pairing duplicates
        members = {},         -- [player] = true: roster members (REQ-ROLE-10)
        verdicts = verdicts or {}, -- [eventId] = { ok, reason, invalid, note, dup = id of the event it repeats }
        count = 0,
    }
end
Replay.Fresh = fresh

local function isOwner(S, name) return S.roster and S.roster.owner == name end
local function isStaff(S, name) return S.roster and (S.roster.owner == name or S.roster.officers[name] == true) end
local function isMember(S, name) return S.members[name] == true end
Replay.IsOwner, Replay.IsStaff, Replay.IsMember = isOwner, isStaff, isMember

local function setting(S, key)
    local v = S.roster and S.roster.settings[key]
    if v == nil then v = Rules.SETTINGS[key].default end
    return v
end
Replay.Setting = setting

local function list(S, player)
    local l = S.lists[player]
    if not l then
        l = { items = {}, order = {} }
        S.lists[player] = l
    end
    return l
end

local function inRaidWindow(raid, t)
    if t < raid.startT - Rules.LOOT_GRACE then return false end
    if raid.closeT and t > raid.closeT + Rules.LOOT_GRACE then return false end
    return true
end

local isName, isItem = U.IsName, U.IsPosInt

local function isRaidId(v) return type(v) == "string" and v ~= "" and #v <= 80 end

-- Each kind: check(d) validates data shape; apply(S, ev, id) returns nil on success or a deny reason.
local K = {}

K.ROSTER_CREATE = {
    check = function(d) return isName(d.guild) and (d.settings == nil or type(d.settings) == "table") end,
    apply = function(S, ev, id)
        if S.roster then return "roster exists" end
        local settings = Rules.DefaultSettings()
        for key, value in pairs(ev.d.settings or {}) do
            if Rules.ValidSetting(key, value) then settings[key] = value end
        end
        S.roster = { id = id, owner = ev.a, officers = {}, guild = ev.d.guild, settings = settings, createdT = ev.t }
    end,
}

K.ROSTER_DELETE = {
    check = function() return true end,
    apply = function(S, ev)
        if not isOwner(S, ev.a) then return "owner only" end
        return "reset"
    end,
}

K.OFFICER_ADD = {
    check = function(d) return isName(d.player) end,
    apply = function(S, ev)
        if not isOwner(S, ev.a) then return "owner only" end
        if ev.d.player == S.roster.owner then return "is owner" end
        if S.roster.officers[ev.d.player] then return "already officer" end
        S.roster.officers[ev.d.player] = true
    end,
}

K.OFFICER_REMOVE = {
    check = function(d) return isName(d.player) end,
    apply = function(S, ev)
        if not isOwner(S, ev.a) then return "owner only" end
        if not S.roster.officers[ev.d.player] then return "not an officer" end
        S.roster.officers[ev.d.player] = nil
    end,
}

K.OWNER_TRANSFER = {
    check = function(d) return isName(d.to) end,
    apply = function(S, ev)
        if not isOwner(S, ev.a) then return "owner only" end
        if not S.roster.officers[ev.d.to] then return "target not an officer" end
        S.roster.officers[ev.d.to] = nil
        S.roster.officers[ev.a] = true -- REQ-ROLE-05 (assumption)
        S.roster.owner = ev.d.to
    end,
}

-- REQ-ROLE-10: explicit roster members, kept by staff.
K.MEMBER_ADD = {
    check = function(d) return U.IsArrayOf(d.players, isName, 40) and #d.players > 0 end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local added = 0
        for _, p in ipairs(ev.d.players) do
            if not S.members[p] then
                S.members[p] = true
                added = added + 1
            end
        end
        if added == 0 then return "already members" end
    end,
}

K.MEMBER_REMOVE = {
    check = function(d) return isName(d.player) end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        if not S.members[ev.d.player] then return "not a member" end
        S.members[ev.d.player] = nil -- REQ-ROLE-12: history stays
    end,
}

K.SETTING = {
    check = function(d) return type(d.key) == "string" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        if not Rules.ValidSetting(ev.d.key, ev.d.value) then return "invalid setting" end
        S.roster.settings[ev.d.key] = ev.d.value
    end,
}

K.BIS_ADD = {
    check = function(d) return isItem(d.item) end,
    apply = function(S, ev)
        if not isMember(S, ev.a) then return "not on roster" end -- REQ-BIS-15
        if S.activeRaid then return "raid running" end -- REQ-BIS-09
        local l = list(S, ev.a)
        if l.items[ev.d.item] then return "already on list" end
        if #l.order >= setting(S, "bisSize") then return "list full" end
        l.items[ev.d.item] = true
        l.order[#l.order + 1] = ev.d.item
    end,
}

-- REQ-BIS-17: has the item dropped in a raid of the current phase? A copy without a holder was wrongly recorded.
local function dropped(S, item)
    for _, c in pairs(S.copies) do
        local raid = c.item == item and c.holder and c.raid and S.raids[c.raid]
        if raid and not raid.deleted and raid.phase == S.phase.n then return true end
    end
    return false
end
Replay.Dropped = dropped

K.BIS_REMOVE_REQ = {
    check = function(d) return isItem(d.item) and (d.why == nil or Rules.IsReason(d.why)) end,
    apply = function(S, ev, id)
        if not isMember(S, ev.a) then return "not on roster" end -- REQ-BIS-15
        if ev.d.why then S.reasonRule = true elseif S.reasonRule then return "reason missing" end -- REQ-BIS-16
        local l = S.lists[ev.a]
        if not (l and l.items[ev.d.item]) then return "not on list" end
        if ev.d.why and dropped(S, ev.d.item) then return "item dropped" end -- REQ-BIS-17, -18
        for _, r in pairs(S.requests) do
            if r.status == "pending" and r.player == ev.a and r.item == ev.d.item then return "already requested" end
        end
        S.requests[id] = { id = id, player = ev.a, item = ev.d.item, status = "pending", t = ev.t, why = ev.d.why }
    end,
}

K.BIS_REMOVE_OK = {
    check = function(d) return type(d.req) == "string" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local r = S.requests[ev.d.req]
        if not r or r.status ~= "pending" then return "no pending request" end
        if r.player == ev.a then return "own request" end -- REQ-BIS-07 (assumption)
        if r.why and dropped(S, r.item) then return "item dropped" end -- REQ-BIS-17, -18
        local l = S.lists[r.player]
        if l and l.items[r.item] then
            l.items[r.item] = nil
            for i, item in ipairs(l.order) do
                if item == r.item then table.remove(l.order, i) break end
            end
        end
        r.status, r.by = "approved", ev.a
    end,
}

-- REQ-BIS-13: only the requester cancels; the item stays on the list.
K.BIS_REMOVE_CANCEL = {
    check = function(d) return type(d.req) == "string" end,
    apply = function(S, ev)
        local r = S.requests[ev.d.req]
        if not r or r.status ~= "pending" then return "no pending request" end
        if r.player ~= ev.a then return "own request only" end
        r.status, r.by = "cancelled", ev.a
    end,
}

-- REQ-BIS-14: staff decline other players' requests; the item stays on the list.
K.BIS_REMOVE_DECLINE = {
    check = function(d) return type(d.req) == "string" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local r = S.requests[ev.d.req]
        if not r or r.status ~= "pending" then return "no pending request" end
        if r.player == ev.a then return "own request" end
        r.status, r.by = "declined", ev.a
    end,
}

local function isMode(v) return v == nil or Rules.LOOT_MODES[v] == true end
local function isML(v) return v == nil or Rules.ML_MODES[v] == true end -- REQ-LOOT-22

-- REQ-ITEM-22: one step in a copy's history.
local function step(copy, e)
    copy.history = copy.history or {}
    copy.history[#copy.history + 1] = e
end

-- REQ-LOOT-51: a copy reaching a disenchanter settles that raid's first open DISENCHANT for its item.
local function deSettle(S, copy, t)
    local raid = copy.raid and S.raids[copy.raid]
    if not raid or copy.de or not copy.holder then return end
    for _, d in ipairs(raid.disenchants or {}) do
        if not d.key and d.item == copy.item and d.player == copy.holder then
            d.key, copy.de, copy.held = copy.key, true, nil -- REQ-ITEM-21
            step(copy, { k = "de", t = t, p = copy.holder })
            return
        end
    end
end

K.RAID_START = {
    check = function(d)
        return isMode(d.mode) and isML(d.ml) and (d.lead == nil or isName(d.lead)) and (d.de == nil or isName(d.de))
    end,
    apply = function(S, ev, id)
        if not isStaff(S, ev.a) then return "officer only" end
        if S.activeRaid then return "raid running" end
        local lead = ev.d.lead or ev.a
        if not isStaff(S, lead) then return "lead not an officer" end -- REQ-LOOT-03
        S.raids[id] = {
            id = id, startT = ev.t, startedBy = ev.a, attendees = {}, bench = {}, manual = {}, phase = S.phase.n,
            phaseT = S.phase.startT, -- REQ-RAID-18; nil before the first phase
            mode = ev.d.mode or "gate", lead = lead, ml = ev.d.ml or "spot", rolls = {}, wrongNeeds = {},
            de = ev.d.de, disenchants = {}, -- REQ-LOOT-50
        }
        S.raidList[#S.raidList + 1] = id
        S.activeRaid = id
        if not S.firstRaidT then S.firstRaidT = ev.t end
    end,
}

K.RAID_CLOSE = {
    check = function(d) return isRaidId(d.raid) end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        if S.activeRaid ~= ev.d.raid then return "raid not running" end
        S.raids[ev.d.raid].closeT = ev.t
        S.raids[ev.d.raid].closedBy = ev.a
        S.activeRaid = nil
    end,
}

K.ATTEND = {
    check = function(d) return isRaidId(d.raid) and U.IsArrayOf(d.players, isName, 40) and #d.players > 0 end,
    apply = function(S, ev)
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        if not inRaidWindow(raid, ev.t) then return "outside raid time" end -- REQ-RAID-04
        local recorded = 0
        for _, p in ipairs(ev.d.players) do
            if isMember(S, p) then -- REQ-RAID-03: non-members are skipped
                raid.attendees[p] = true
                recorded = recorded + 1
            end
        end
        if recorded == 0 then return "not on roster" end
    end,
}

-- REQ-RAID-08: staff bench anyone; REQ-RAID-17: a member benches themselves while the raid runs.
local function benchApply(value)
    return function(S, ev)
        local self = ev.d.player == ev.a
        if not isStaff(S, ev.a) and not self then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        if not isStaff(S, ev.a) and S.activeRaid ~= raid.id then return "raid not running" end
        if value and not isMember(S, ev.d.player) then return "not on roster" end -- REQ-RAID-08
        raid.bench[ev.d.player] = value
    end
end
K.BENCH = { check = function(d) return isRaidId(d.raid) and isName(d.player) end, apply = benchApply(true) }
K.UNBENCH = { check = function(d) return isRaidId(d.raid) and isName(d.player) end, apply = benchApply(nil) }

-- REQ-RAID-13: officer correction, any time; overrides ATTEND and bench; latest wins.
K.ATTEND_SET = {
    check = function(d) return isRaidId(d.raid) and isName(d.player) and type(d.present) == "boolean" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        if ev.d.present and not isMember(S, ev.d.player) then return "not on roster" end
        raid.manual[ev.d.player] = ev.d.present
    end,
}

-- REQ-RAID-15: a deleted raid counts as if it never happened; deleting the running raid ends it.
K.RAID_DELETE = {
    check = function(d) return isRaidId(d.raid) end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "already deleted" end
        raid.deleted, raid.deletedBy, raid.deletedT = true, ev.a, ev.t
        if S.activeRaid == raid.id then
            raid.closeT, raid.closedBy = ev.t, ev.a
            S.activeRaid = nil
        end
    end,
}

-- REQ-RAID-16
K.RAID_RESTORE = {
    check = function(d) return isRaidId(d.raid) end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if not raid.deleted then return "not deleted" end
        raid.deleted, raid.deletedBy, raid.deletedT = nil, nil, nil
        raid.restoredBy = ev.a
    end,
}

-- REQ-RAID-19: an officer marks a raid as (not) counting for attendance, at any time; latest wins.
K.RAID_ATTENDANCE = {
    check = function(d) return isRaidId(d.raid) and type(d.counts) == "boolean" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        raid.uncounted = not ev.d.counts or nil
        raid.uncountedBy = raid.uncounted and ev.a or nil
    end,
}

-- REQ-LOOT-03: group-loot mode and loot officer of the running raid; REQ-LOOT-22: master-loot handling.
K.RAID_MODE = {
    check = function(d)
        return isRaidId(d.raid) and d.mode ~= nil and isMode(d.mode) and isML(d.ml) and isName(d.lead)
            and (d.de == nil or d.de == false or isName(d.de))
    end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        if S.activeRaid ~= ev.d.raid then return "raid not running" end
        if not isStaff(S, ev.d.lead) then return "lead not an officer" end
        local raid = S.raids[ev.d.raid]
        raid.mode, raid.lead = ev.d.mode, ev.d.lead
        raid.ml = ev.d.ml or raid.ml or "spot" -- without ml (older clients): keep it
        if ev.d.de == false then raid.de = nil elseif ev.d.de then raid.de = ev.d.de end -- REQ-LOOT-50
    end,
}

-- Staff event about a known raid that is not deleted, within its time window (REQ-LOOT-15, -33).
local function raidNote(S, ev)
    if not isStaff(S, ev.a) then return nil, "officer only" end
    local raid = S.raids[ev.d.raid]
    if not raid then return nil, "unknown raid" end
    if raid.deleted then return nil, "raid deleted" end
    if not inRaidWindow(raid, ev.t) then return nil, "outside raid time" end
    raid.rolls = raid.rolls or {}
    raid.wrongNeeds = raid.wrongNeeds or {}
    return raid
end

local function isRoll(v)
    return type(v) == "table" and isName(v.p) and U.IsPosInt(v.r) and v.r <= Rules.MS_HIGH
        and (v.os == nil or type(v.os) == "boolean")
end

-- Up to 40 different names.
local function isNameSet(v)
    if not U.IsArrayOf(v, isName, 40) then return false end
    local seen = {}
    for _, p in ipairs(v) do
        if seen[p] then return false end
        seen[p] = true
    end
    return true
end

-- REQ-LOOT-15, -62; rolls may be empty when nobody had to roll (REQ-LOOT-63)
K.ROLL_RESULT = {
    check = function(d)
        return isRaidId(d.raid) and isItem(d.item) and (d.kind == "prio" or d.kind == "free")
            and (d.allowed == nil or U.IsArrayOf(d.allowed, isName, 40))
            and U.IsArrayOf(d.rolls, isRoll, 40) and (d.winner == nil or isName(d.winner))
            and (d.count == nil or (U.IsPosInt(d.count) and d.count <= 40)) and (d.sure == nil or isNameSet(d.sure))
            and (d.winners == nil or (isNameSet(d.winners) and #d.winners <= (d.count or 1)))
            and (d.replaces == nil or U.IsArrayOf(d.replaces, isRaidId, 40))
            and (#d.rolls > 0 or (d.winners ~= nil and #d.winners > 0))
    end,
    apply = function(S, ev, id)
        local raid, reason = raidNote(S, ev)
        if not raid then return reason end
        local d = ev.d
        local r = {
            id = id, t = ev.t, by = ev.a, item = d.item, kind = d.kind, allowed = d.allowed, rolls = d.rolls, winner = d.winner,
            count = d.count or 1, sure = d.sure or {}, winners = d.winners or { d.winner }, out = {},
        }
        for _, old in ipairs(raid.rolls) do
            for _, rid in ipairs(d.replaces or {}) do
                if old.id == rid and old.item == r.item and not old.replacedBy then
                    old.replacedBy = id
                    r.sureT = math.min(r.sureT or r.t, old.sureT or old.t) -- sure winners won back then
                end
            end
        end
        raid.rolls[#raid.rolls + 1] = r
    end,
}

-- REQ-LOOT-64: an officer changes who won a roll-off, any time; the rolls stay.
K.ROLL_WINNERS = {
    check = function(d)
        return isRaidId(d.raid) and isRaidId(d.roll) and isNameSet(d.winners) and (d.out == nil or isNameSet(d.out))
    end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end
        for _, r in ipairs(raid.rolls or {}) do
            if r.id == ev.d.roll then
                if #ev.d.winners > r.count then return "more winners than copies" end
                r.winners, r.winner, r.out = ev.d.winners, ev.d.winners[1], ev.d.out or {}
                r.changedBy, r.changedT = ev.a, ev.t
                return
            end
        end
        return "unknown roll-off"
    end,
}

-- REQ-LOOT-33: recorded only; changes no count.
K.WRONG_NEED = {
    check = function(d)
        return isRaidId(d.raid) and isItem(d.item) and isName(d.player) and U.IsArrayOf(d.allowed, isName, 40)
    end,
    apply = function(S, ev, id)
        local raid, reason = raidNote(S, ev)
        if not raid then return reason end
        local d = ev.d
        raid.wrongNeeds[#raid.wrongNeeds + 1] = { id = id, t = ev.t, by = ev.a, item = d.item, player = d.player, allowed = d.allowed }
    end,
}

local function lootCheck(d)
    return isRaidId(d.raid) and isItem(d.item) and isName(d.player) and U.IsPosInt(d.seq)
        and (d.how == nil or type(d.how) == "string") and (d.hold == nil or d.hold == true)
end

function Replay.CopyKey(raid, item, player, seq)
    return raid .. "|" .. item .. "|" .. player .. "|" .. seq
end

-- REQ-ITEM-16: players whose list holds the item at this point in the log, sorted.
local function wantedBy(S, item)
    local out = {}
    for player, l in pairs(S.lists) do
        if l.items[item] then out[#out + 1] = player end
    end
    table.sort(out)
    return out
end

local function newCopy(S, key, d, t, phase, via, id)
    local copy = {
        key = key, src = id, item = d.item, holder = d.player, receiver = d.player, phase = phase, raid = d.raid,
        t = t, wanted = wantedBy(S, d.item), via = via,
    }
    S.copies[key] = copy
    return copy
end

local function lootApply(assign)
    return function(S, ev, id)
        if assign and not isStaff(S, ev.a) then return "officer only" end
        local d = ev.d
        if assign and d.hold and d.player ~= ev.a then return "hold for self only" end -- REQ-LOOT-25
        local raid = S.raids[d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        if not inRaidWindow(raid, ev.t) then return "outside raid time" end
        local key = Replay.CopyKey(d.raid, d.item, d.player, d.seq)
        local copy = S.copies[key]
        local known = copy and not assign and copy.src
        if not copy then
            copy = newCopy(S, key, d, ev.t, S.phase.n, d.how or "loot", id)
            step(copy, { k = "drop", t = ev.t, p = d.player, how = assign and "master" or (d.how or "loot"),
                by = assign and ev.a or nil })
        elseif assign and copy.history and copy.history[1] and copy.history[1].k == "drop" then
            copy.history[1].how, copy.history[1].by = "master", ev.a -- the receive and the assignment are one drop
        end
        if assign then copy.assignedBy = ev.a end
        -- REQ-ITEM-19: held for a later roll-off, unless it already moved on or was corrected
        if assign and d.hold and copy.holder == d.player and copy.via ~= "trade" and not copy.fixedBy and not copy.de
            and not copy.held then
            copy.held = true
            step(copy, { k = "hold", t = ev.t, p = copy.holder })
        end
        deSettle(S, copy, ev.t)
        if known then return nil, "already recorded", known end -- REQ-ITEM-23
    end
end
K.LOOT_RECEIVE = { check = lootCheck, apply = lootApply(false) }
K.LOOT_ASSIGN = { check = lootCheck, apply = lootApply(true) }

-- REQ-ITEM-17: officer sets a copy's receiver and holder (or nobody), any time.
K.LOOT_FIX = {
    check = function(d)
        return type(d.key) == "string" and d.key ~= "" and #d.key <= 200 and (d.player == nil or isName(d.player))
    end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local copy = S.copies[ev.d.key]
        if not copy then return "unknown item copy" end
        copy.holder, copy.receiver = ev.d.player, ev.d.player
        copy.fixedBy, copy.via, copy.held = ev.a, "fix", nil -- REQ-ITEM-19: a fix ends the hold
        copy.otherOff = nil -- REQ-ITEM-27
        step(copy, { k = "fix", t = ev.t, p = ev.d.player, by = ev.a })
        if copy.de then -- REQ-LOOT-51: the correction decides again who has it
            local raid = copy.raid and S.raids[copy.raid]
            for _, dd in ipairs(raid and raid.disenchants or {}) do
                if dd.key == copy.key then dd.key = nil end
            end
            copy.de = nil
        end
        deSettle(S, copy, ev.t)
    end,
}

-- REQ-ITEM-20: staff mark a copy they hold as held for a later roll-off, any time.
K.LOOT_HOLD = {
    check = function(d) return type(d.key) == "string" and d.key ~= "" and #d.key <= 200 end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local copy = S.copies[ev.d.key]
        if not copy then return "unknown item copy" end
        local raid = copy.raid and S.raids[copy.raid]
        if raid and raid.deleted then return "raid deleted" end
        if copy.holder ~= ev.a then return "own items only" end
        if copy.held then return "already held" end
        copy.held = true
        step(copy, { k = "hold", t = ev.t, p = copy.holder })
    end,
}

-- REQ-LOOT-51: one copy of this item from this raid goes to `player` to be disenchanted.
K.DISENCHANT = {
    check = function(d) return isRaidId(d.raid) and isItem(d.item) and isName(d.player) end,
    apply = function(S, ev, id)
        if not isStaff(S, ev.a) then return "officer only" end
        local raid = S.raids[ev.d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end
        raid.disenchants = raid.disenchants or {}
        local dd = { id = id, t = ev.t, by = ev.a, item = ev.d.item, player = ev.d.player }
        raid.disenchants[#raid.disenchants + 1] = dd
        local best -- the disenchanter already holds one: settled at once
        for _, c in pairs(S.copies) do
            if c.raid == raid.id and c.item == dd.item and c.holder == dd.player and not c.de
                and (not best or c.key < best.key) then
                best = c
            end
        end
        if best then deSettle(S, best, ev.t) end
    end,
}

-- REQ-ITEM-18: officer records a missed drop; lowest free seq so a late automatic report merges.
K.LOOT_ADD = {
    check = function(d) return isRaidId(d.raid) and isItem(d.item) and isName(d.player) end,
    apply = function(S, ev, id)
        if not isStaff(S, ev.a) then return "officer only" end
        local d = ev.d
        local raid = S.raids[d.raid]
        if not raid then return "unknown raid" end
        if raid.deleted then return "raid deleted" end -- REQ-RAID-15
        local seq = 1
        while S.copies[Replay.CopyKey(d.raid, d.item, d.player, seq)] do seq = seq + 1 end
        local copy = newCopy(S, Replay.CopyKey(d.raid, d.item, d.player, seq), d, ev.t, raid.phase, "manual", id)
        copy.addedBy = ev.a
        step(copy, { k = "drop", t = ev.t, p = d.player, how = "manual", by = ev.a })
        deSettle(S, copy, ev.t)
    end,
}

local function sortedCopy(items)
    local out = {}
    for i, v in ipairs(items) do out[i] = v end
    table.sort(out)
    return out
end

function Replay.TradeSignature(d)
    return d.p1 .. "|" .. d.p2 .. "|" .. table.concat(sortedCopy(d.i1), ",") .. "|" .. table.concat(sortedCopy(d.i2), ",")
end

-- Pick the copy a giver hands over: held copies first (REQ-ITEM-19), then current-phase copies, then the
-- lowest key (REQ-ITEM-08).
local function better(S, c, best)
    if (c.held or false) ~= (best.held or false) then return c.held == true end
    local cur, bcur = c.phase == S.phase.n, best.phase == S.phase.n
    if cur ~= bcur then return cur end
    return c.key < best.key
end

local function pickCopy(S, holder, item)
    local best
    for _, c in pairs(S.copies) do
        if c.holder == holder and c.item == item and (not best or better(S, c, best)) then best = c end
    end
    return best
end

K.TRADE = {
    check = function(d)
        return isName(d.p1) and isName(d.p2) and d.p1 < d.p2
            and U.IsArrayOf(d.i1, isItem, 8) and U.IsArrayOf(d.i2, isItem, 8) and (#d.i1 + #d.i2) > 0
    end,
    apply = function(S, ev, id)
        local d = ev.d
        if ev.a ~= d.p1 and ev.a ~= d.p2 then return "not a trade party" end -- REQ-ITEM-06
        local sig = Replay.TradeSignature(d)
        for _, tr in ipairs(S.trades) do -- REQ-ITEM-07
            if tr.sig == sig and not tr.paired and tr.author ~= ev.a and math.abs(tr.t - ev.t) <= Rules.TRADE_PAIR then
                tr.paired = id
                return nil, "duplicate of " .. tr.id, tr.id
            end
        end
        local moved = {}
        local function move(from, to, items)
            for _, item in ipairs(items) do
                local c = pickCopy(S, from, item)
                if c then
                    step(c, { k = "trade", t = ev.t, from = from, p = to })
                    c.holder, c.phase, c.via, c.held, c.de = to, S.phase.n, "trade", nil, nil
                    c.otherOff = nil -- REQ-ITEM-27
                    deSettle(S, c, ev.t) -- REQ-LOOT-54: traded to the disenchanter
                    moved[#moved + 1] = item
                end
            end
        end
        move(d.p1, d.p2, d.i1)
        move(d.p2, d.p1, d.i2)
        S.trades[#S.trades + 1] = { id = id, sig = sig, t = ev.t, author = ev.a, moved = moved }
    end,
}

K.PHASE_START = {
    check = function(d) return d.name == nil or (type(d.name) == "string" and #d.name <= 64) end,
    apply = function(S, ev, id)
        if not isStaff(S, ev.a) then return "officer only" end
        if S.activeRaid then return "raid running" end
        S.phase = { n = S.phase.n + 1, startT = ev.t, id = id, name = ev.d.name }
        S.lists = {} -- REQ-BIS-10
        for _, r in pairs(S.requests) do
            if r.status == "pending" then r.status = "lapsed" end
        end
    end,
}

-- REQ-ITEM-26: an item that never counts as outside the prio, for everyone (crafting materials); latest wins.
K.OTHER_IGNORE = {
    check = function(d) return isItem(d.item) and type(d.ignored) == "boolean" end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        S.ignored[ev.d.item] = ev.d.ignored or nil
    end,
}

-- REQ-ITEM-27: one entry off a player's list of items outside the prio, or back on it. key: copy key or OTHER_ADD id.
K.OTHER_REMOVE = {
    check = function(d)
        return type(d.key) == "string" and d.key ~= "" and #d.key <= 200 and isName(d.player) and type(d.removed) == "boolean"
    end,
    apply = function(S, ev)
        if not isStaff(S, ev.a) then return "officer only" end
        local d = ev.d
        local copy, added = S.copies[d.key], S.otherAdded[d.key]
        if not copy and not added then return "unknown item copy" end
        if (copy and copy.holder or added and added.player) ~= d.player then return "not this player's item" end
        if copy then copy.otherOff = d.removed or nil else added.off = d.removed or nil end
    end,
}

-- REQ-ITEM-28
K.OTHER_ADD = {
    check = function(d) return isItem(d.item) and isName(d.player) end,
    apply = function(S, ev, id)
        if not isStaff(S, ev.a) then return "officer only" end
        if S.ignored[ev.d.item] then return "item ignored" end
        S.otherAdded[id] = { id = id, player = ev.d.player, item = ev.d.item, t = ev.t, phase = S.phase.n, by = ev.a }
    end,
}

Replay.KINDS = K

-- Apply one event to S under this id. Returns S (possibly a new table after a roster delete).
function Replay.Step(S, ev, id)
    S.count = S.count + 1
    local h = K[ev.k]
    if not h or not h.check(ev.d) then
        S.verdicts[id] = { ok = false, invalid = true, reason = h and "invalid data" or "unknown kind" }
        return S
    end
    if not S.roster and ev.k ~= "ROSTER_CREATE" then
        S.verdicts[id] = { ok = false, reason = "no roster" }
        return S
    end
    local ok, reason, note, dup = pcall(h.apply, S, ev, id)
    if not ok then
        S.verdicts[id] = { ok = false, invalid = true, reason = "error: " .. tostring(reason) }
    elseif reason == "reset" then -- ROSTER_DELETE
        local count = S.count
        S = fresh(S.verdicts)
        S.count = count
        S.verdicts[id] = { ok = true, note = "roster deleted" }
    elseif reason then
        S.verdicts[id] = { ok = false, reason = reason }
    else
        S.verdicts[id] = { ok = true, note = note, dup = dup }
    end
    return S
end

function Replay.Run(sorted)
    local S, ids = fresh(), ns.Log.Ids(sorted)
    for i = 1, #sorted do S = Replay.Step(S, sorted[i], ids[sorted[i]]) end
    return S
end
