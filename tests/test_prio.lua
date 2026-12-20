local _, ns = ...
local T, Q, Id, Prio = ns.T, ns.Query, ns.Log.Id, ns.Prio

local A, B, C, D = "Anna Alpha", "Bert Beta", "Carl Gamma", "Dora Delta"

T.add("REQ-PRIO-02", "tier boundaries are strict", function()
    T.eq(Q.Tier(4, 5), 1)  -- 80 %
    T.eq(Q.Tier(3, 4), 2)  -- 75 % exactly
    T.eq(Q.Tier(3, 5), 2)  -- 60 %
    T.eq(Q.Tier(2, 4), 3)  -- 50 % exactly
    T.eq(Q.Tier(1, 4), 3)
    T.eq(Q.Tier(0, 0), 3)
    T.eq(Q.Tier(1, 1), 1)
end)

-- Weekly raids; attendance per player given as a set of raid indexes (1-based).
local function season(weeks, attendance, opts)
    local w = T.World()
    T.Roster(w, opts and opts.settings)
    local t0 = 30000000
    for p, items in pairs(opts and opts.lists or {}) do
        for _, item in ipairs(items) do w:ev(p, "BIS_ADD", { item = item }, t0 - 3600) end
    end
    local rids = {}
    for i = 1, weeks do
        local start = t0 + (i - 1) * ns.WEEK
        local r = w:ev(T.OFFICER, "RAID_START", nil, start)
        local rid = Id(r.a, r.n)
        rids[i] = rid
        local present = {}
        for p, set in pairs(attendance) do
            if set[i] then present[#present + 1] = p end
        end
        table.sort(present)
        if #present > 0 then w:ev(T.OFFICER, "ATTEND", { raid = rid, players = present }, start + 60) end
        if opts and opts.loot and opts.loot[i] then
            for _, l in ipairs(opts.loot[i]) do
                w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = l[2], player = l[1], seq = 1 }, start + 120)
            end
        end
        if i < weeks or not (opts and opts.open) then
            w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid }, start + 3 * 3600)
        end
    end
    return w, rids, t0
end

local function range(a, b)
    local s = {}
    for i = a, b do s[i] = true end
    return s
end

T.add("REQ-PRIO-01 REQ-PRIO-03 REQ-PRIO-09", "prio = tier + received; candidates filtered", function()
    local w = season(4, { [A] = range(1, 4), [B] = range(1, 4), [C] = range(2, 4), [D] = range(1, 4) }, {
        lists = { [A] = { 1, 2 }, [B] = { 1, 3 }, [C] = { 1 }, [D] = { 9 } },
        loot = { [1] = { { B, 3 } } },
        open = true,
    })
    local s = w:state()
    local now = w.t
    -- A: 4/4 tier1, 0 recv = 1; B: tier1 + 1 recv = 2; C: 3/4 = 75 % tier 2, 0 recv = 2; D not listed
    local p = Prio.ForItem(s, 1, { A, B, C, D, "Erik Absent" }, now)
    T.eq(#p.candidates, 3)
    T.eq(p.candidates[1].player, A); T.eq(p.candidates[1].prio, 1)
    T.eq(p.candidates[2].player, B); T.eq(p.candidates[2].prio, 2)
    T.eq(p.candidates[3].player, C); T.eq(p.candidates[3].prio, 2)
    T.eq(p.candidates[3].tier, 2)
    -- not present: no candidate
    T.eq(#Prio.ForItem(s, 1, { B }, now).candidates, 1)
end)

T.add("REQ-PRIO-08", "same prio forms a tie group", function()
    local w = season(2, { [A] = range(1, 2), [B] = range(1, 2) }, { lists = { [A] = { 1 }, [B] = { 1 } }, open = true })
    local p = Prio.ForItem(w:state(), 1, { A, B }, w.t)
    T.eq(#p.groups, 1)
    T.same(p.groups[1].players, { A, B })
    T.eq(p.candidates[1].tie, true)
    T.same((Prio.RollWinner({ A, B }, { [A] = 12, [B] = 80 })), { B })
    T.same((Prio.RollWinner({ A, B }, { [A] = 50, [B] = 50 })), { A, B })
end)

T.add("REQ-PRIO-10", "no candidates: roll", function()
    local w = season(1, { [A] = range(1, 1) }, { open = true })
    T.eq(Prio.ForItem(w:state(), 42, { A }, w.t).roll, true)
end)

T.add("REQ-PRIO-04 REQ-PRIO-05 REQ-PRIO-06", "new-raider penalty from the first raid", function()
    -- A from week 1, B joins in week 9 (8 weeks later), C in week 8 (7 weeks later)
    local w = season(9, { [A] = range(1, 9), [B] = range(9, 9), [C] = range(8, 9) }, { open = true })
    local s, now = w:state(), w.t
    T.eq((Q.Penalty(s, A, now)), 0)
    T.eq((Q.Penalty(s, B, now)), 2)
    T.eq((Q.Penalty(s, C, now)), 1)
    -- D has not attended yet: joins at the running raid (week 9) -> 8 weeks -> +2
    T.eq((Q.Penalty(s, D, now)), 2)
    -- no raids at all: no penalty
    T.eq((Q.Penalty(ns.Replay.Run({}), A, now)), 0)
end)

T.add("REQ-PRIO-07", "penalty fixed after joining", function()
    local w = season(13, { [B] = range(5, 13) }, {})
    -- joined week 5: 4 weeks after start -> +1, even 12 weeks later
    T.eq((Q.Penalty(w:state(), B, w.t)), 1)
end)

T.add("REQ-PRIO-05 REQ-ITEM-13", "new phase restarts the penalty", function()
    local w = season(9, { [A] = range(1, 9), [B] = range(9, 9) }, {})
    T.eq((Q.Penalty(w:state(), B, w.t)), 2)
    w:ev(T.OFFICER, "PHASE_START", { name = "P2" }, w.t + ns.DAY)
    local p0 = w.t
    local r = w:ev(T.OFFICER, "RAID_START", nil, p0 + ns.WEEK)
    w:ev(T.OFFICER, "ATTEND", { raid = Id(r.a, r.n), players = { A, B } }, p0 + ns.WEEK + 60)
    local s = w:state()
    T.eq((Q.Penalty(s, B, w.t)), 0)
    -- C joins 5 weeks into the new phase -> +1
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = Id(r.a, r.n) }, p0 + ns.WEEK + 3600)
    local r2 = w:ev(T.OFFICER, "RAID_START", nil, p0 + 5 * ns.WEEK)
    w:ev(T.OFFICER, "ATTEND", { raid = Id(r2.a, r2.n), players = { C } }, p0 + 5 * ns.WEEK + 60)
    T.eq((Q.Penalty(w:state(), C, w.t)), 1)
end)

T.add("REQ-PRIO-03", "spec example: tier 1 with 1 item ties with tier 2 with 0; tier drop adds", function()
    -- A: 5/5 (tier 1) with one item received; B: 3/5 (tier 2) with none
    local w = season(5, { [A] = range(1, 5), [B] = { [1] = true, [3] = true, [5] = true } }, {
        lists = { [A] = { 1, 2 }, [B] = { 1 } },
        loot = { [2] = { { A, 2 } } },
        open = true,
    })
    local p = Prio.ForItem(w:state(), 1, { A, B }, w.t)
    T.eq(p.candidates[1].prio, 2); T.eq(p.candidates[2].prio, 2)
    T.eq(#p.groups, 1)
end)

T.add("REQ-PRIO-13", "attendance affects the prio only after minWeeks of counted raids", function()
    T.eq(ns.Rules.SETTINGS.minWeeks.default, 4)
    -- A attends every raid, B misses the second
    local function info(weeks, settings, player, later)
        local w = season(weeks, { [A] = range(1, weeks), [B] = { [1] = true } }, { settings = settings })
        return Q.PlayerInfo(w:state(), player, w.t + (later or 0))
    end
    local set = { minWeeks = 4 }
    local b = info(2, set, B)
    T.eq(b.pct, 50); T.eq(b.tier, 1); T.eq(b.base, 1); T.eq(b.counts, false)
    T.eq(b.countsFrom, 30000000 + 4 * ns.WEEK)
    T.eq(info(4, set, B).tier, 1)  -- 3 weeks after the first counted raid
    b = info(5, set, B)            -- 4 weeks after it: 1 of 5
    T.eq(b.counts, true); T.eq(b.tier, 3)
    T.eq(info(5, set, A).tier, 1)
    T.eq(info(2, { minWeeks = 0 }, B).tier, 3) -- off
    -- the first weeks of the phase are counted; attendance waits for the later of both (REQ-RAID-18)
    local both = { graceWeeks = 2, minWeeks = 4 }
    b = info(1, both, B)
    T.eq(b.total, 1); T.eq(b.tier, 1); T.eq(b.countsFrom, 30000000 + 4 * ns.WEEK)
    T.eq(info(4, both, B).tier, 1)
    T.eq(info(5, both, B).tier, 3)
    local long = { graceWeeks = 6, minWeeks = 0 }
    b = info(5, long, B)
    T.eq(b.total, 5); T.eq(b.tier, 1); T.eq(b.countsFrom, 30000000 + 6 * ns.WEEK)
    b = info(7, long, B)
    T.eq(b.att .. "/" .. b.total, "1/7"); T.eq(b.tier, 3)
    -- a wait as long as the window still ends
    T.eq(info(4, { minWeeks = 4, windowWeeks = 4 }, B).tier, 3)
    T.eq(info(1, { minWeeks = 52, windowWeeks = 1 }, C).tier, 3)
    -- no raid left in the window: nobody is punished
    T.eq(info(5, set, B, 20 * ns.WEEK).tier, 1)
end)

T.add("REQ-PRIO-13", "candidates carry whether attendance counts", function()
    local w = season(2, { [A] = range(1, 2), [B] = range(1, 1) },
        { lists = { [A] = { 1 }, [B] = { 1 } }, settings = { minWeeks = 4 }, open = true })
    local p = Prio.ForItem(w:state(), 1, { A, B }, w.t)
    T.same(p.groups[1].players, { A, B })
    T.eq(p.candidates[2].counts, false)
    T.ok(p.candidates[2].countsFrom)
end)
