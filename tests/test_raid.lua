local _, ns = ...
local T, Q, Id = ns.T, ns.Query, ns.Log.Id

local A, B = "Anna Alpha", "Bert Beta"

T.add("REQ-RAID-01 REQ-RAID-02", "start and close by staff only", function()
    local w = T.World()
    T.Roster(w)
    T.eq(w:okay(w:ev(A, "RAID_START")), false)
    local r = w:ev(T.OFFICER, "RAID_START")
    T.eq(w:okay(r), true)
    T.eq(w:state().activeRaid, Id(r.a, r.n))
    T.eq(w:verdict(w:ev(T.OWNER, "RAID_START")).reason, "raid running")
    T.eq(w:okay(w:ev(A, "RAID_CLOSE", { raid = Id(r.a, r.n) })), false)
    T.eq(w:okay(w:ev(T.OWNER, "RAID_CLOSE", { raid = "nope#1" })), false)
    T.eq(w:okay(w:ev(T.OWNER, "RAID_CLOSE", { raid = Id(r.a, r.n) })), true)
    T.eq(w:okay(w:ev(T.OWNER, "RAID_CLOSE", { raid = Id(r.a, r.n) })), false)
    T.eq(w:state().activeRaid, nil)
end)

T.add("REQ-RAID-03 REQ-RAID-07", "duplicate attendance counts once", function()
    local w = T.World()
    T.Roster(w)
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    w:ev(A, "ATTEND", { raid = rid, players = { A } })
    w:ev(T.OFFICER, "ATTEND", { raid = rid, players = { A, B } })
    w:ev(B, "ATTEND", { raid = rid, players = { B } })
    local s = w:state()
    T.same(Q.RaidAttendees(s.raids[rid])[2], { player = B, present = true, auto = true, bench = false })
    T.eq(#Q.RaidAttendees(s.raids[rid]), 2)
    local att, total = Q.Attendance(s, A, w.t)
    T.eq(att, 1); T.eq(total, 1)
end)

T.add("REQ-RAID-04", "attendance only near the raid's time", function()
    local w = T.World()
    T.Roster(w)
    local r = w:ev(T.OFFICER, "RAID_START", nil, 10000000)
    local rid = Id(r.a, r.n)
    T.eq(w:okay(w:ev(A, "ATTEND", { raid = rid, players = { A } }, 10000000 + 3 * 3600)), true)
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid }, 10000000 + 4 * 3600)
    T.eq(w:okay(w:ev(B, "ATTEND", { raid = rid, players = { B } }, 10000000 + 4 * 3600 + 1800)), true)
    T.eq(w:verdict(w:ev(B, "ATTEND", { raid = rid, players = { B } }, 10000000 + 6 * 3600)).reason, "outside raid time")
    T.eq(w:verdict(w:ev(B, "ATTEND", { raid = "x#1", players = { B } })).reason, "unknown raid")
end)

T.add("REQ-RAID-08", "bench counts as attended; unbench undoes it", function()
    local w = T.World()
    T.Roster(w)
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    T.eq(w:okay(w:ev(A, "BENCH", { raid = rid, player = B })), false)
    w:ev(T.OFFICER, "BENCH", { raid = rid, player = B })
    T.eq((Q.Attendance(w:state(), B, w.t)), 1)
    w:ev(T.OFFICER, "UNBENCH", { raid = rid, player = B })
    T.eq((Q.Attendance(w:state(), B, w.t)), 0)
end)

T.add("REQ-RAID-17", "members bench themselves while the raid runs", function()
    local w = T.World()
    T.Roster(w)
    local X = "Xena Outsider"
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    T.eq(w:okay(w:ev(A, "BENCH", { raid = rid, player = A })), true)
    T.eq((Q.Attendance(w:state(), A, w.t)), 1)
    T.eq(w:verdict(w:ev(A, "BENCH", { raid = rid, player = B })).reason, "officer only")
    T.eq(w:verdict(w:ev(X, "BENCH", { raid = rid, player = X })).reason, "not on roster")
    T.eq(w:okay(w:ev(A, "UNBENCH", { raid = rid, player = A })), true)
    T.eq((Q.Attendance(w:state(), A, w.t)), 0)
    w:ev(A, "BENCH", { raid = rid, player = A })
    w:ev(T.OFFICER, "ATTEND_SET", { raid = rid, player = A, present = false }) -- REQ-RAID-13 overrides it
    T.eq((Q.Attendance(w:state(), A, w.t)), 0)
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    T.eq(w:verdict(w:ev(B, "BENCH", { raid = rid, player = B })).reason, "raid not running")
    T.eq(w:verdict(w:ev(A, "UNBENCH", { raid = rid, player = A })).reason, "raid not running")
    T.eq(w:okay(w:ev(T.OFFICER, "BENCH", { raid = rid, player = B })), true) -- staff: any time
end)

T.add("REQ-RAID-09", "attendance window of N weeks", function()
    local w = T.World()
    T.Roster(w, { windowWeeks = 4 })
    local t0 = 20000000
    -- 6 weekly raids; A attends all but the first two
    for i = 0, 5 do
        local r = w:ev(T.OFFICER, "RAID_START", nil, t0 + i * ns.WEEK)
        if i >= 2 then w:ev(A, "ATTEND", { raid = Id(r.a, r.n), players = { A } }, t0 + i * ns.WEEK + 60) end
        w:ev(T.OFFICER, "RAID_CLOSE", { raid = Id(r.a, r.n) }, t0 + i * ns.WEEK + 3600)
    end
    local now = t0 + 5 * ns.WEEK + 7200
    local att, total = Q.Attendance(w:state(), A, now)
    -- window [now - 4 weeks, now] holds raids 2..5
    T.eq(total, 4); T.eq(att, 4)
    local att2, total2 = Q.Attendance(w:state(), B, now)
    T.eq(att2, 0); T.eq(total2, 4)
    local s = ns.Replay.Run({})
    T.same({ Q.Attendance(s, A, now) }, { 0, 0 })
end)

T.add("REQ-RAID-18", "in the first weeks of a phase attendance is shown but everyone is Tier 1", function()
    T.eq(ns.Rules.SETTINGS.graceWeeks.default, 2)
    local w = T.World()
    T.Roster(w, { graceWeeks = 2, windowWeeks = 52 })
    local function raid(t, players)
        local r = w:ev(T.OFFICER, "RAID_START", nil, t)
        local rid = Id(r.a, r.n)
        if players then w:ev(T.OFFICER, "ATTEND", { raid = rid, players = players }, t + 60) end
        w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid }, t + 3600)
        return rid
    end
    local function info(p, now) return Q.PlayerInfo(w:state(), p, now) end
    local t0 = 20000000
    local first = raid(t0, { A })
    raid(t0 + ns.WEEK, { A, B })
    -- the raids of the first weeks are counted and shown
    local b = info(B, t0 + ns.WEEK + 7200)
    T.eq(b.att .. "/" .. b.total, "1/2"); T.eq(b.pct, 50)
    T.eq(b.counts, false); T.eq(b.tier, 1); T.eq(b.countsFrom, t0 + 2 * ns.WEEK)
    T.eq(info(B, t0 + 2 * ns.WEEK - 1).tier, 1)
    -- exactly graceWeeks after the start they count for the tier, the first weeks included
    b = info(B, t0 + 2 * ns.WEEK)
    T.eq(b.counts, true); T.eq(b.tier, 3)
    T.eq(info(A, t0 + 2 * ns.WEEK).tier, 1)
    T.eq((Q.Penalty(w:state(), A, w.t)), 0) -- join raids as before
    T.eq(Q.JoinT(w:state(), A, w.t), t0)
    -- before the first phase event the weeks start with the first raid that is not deleted
    w:ev(T.OFFICER, "RAID_DELETE", { raid = first }, t0 + 2 * ns.WEEK)
    T.eq(Q.GraceEndT(w:state()), t0 + 3 * ns.WEEK)
    T.eq(info(B, t0 + 2 * ns.WEEK + 60).counts, false)
    w:ev(T.OFFICER, "RAID_RESTORE", { raid = first }, t0 + 2 * ns.WEEK + 60)
    T.eq(Q.GraceEndT(w:state()), t0 + 2 * ns.WEEK)
    -- a new phase starts its own weeks; earlier raids in the window are still shown
    local p = t0 + 3 * ns.WEEK
    w:ev(T.OFFICER, "PHASE_START", { name = "P2" }, p)
    raid(p + ns.DAY, { A })
    b = info(B, p + ns.DAY + 7200)
    T.eq(b.att .. "/" .. b.total, "1/3"); T.eq(b.counts, false); T.eq(b.tier, 1)
    b = info(B, p + 2 * ns.WEEK)
    T.eq(b.counts, true); T.eq(b.tier, 3)
    -- 0 = off
    w:ev(T.OFFICER, "SETTING", { key = "graceWeeks", value = 0 }, p + ns.DAY + 7300)
    T.eq(info(B, p + ns.DAY + 7400).counts, true)
end)

T.add("REQ-RAID-19", "officers mark a raid as not counting for attendance", function()
    local w = T.World()
    T.Roster(w, { windowWeeks = 52 })
    local C = "Carl Gamma"
    local t0 = 20000000
    local function raid(t, players)
        local r = w:ev(T.OFFICER, "RAID_START", nil, t)
        local rid = Id(r.a, r.n)
        w:ev(T.OFFICER, "ATTEND", { raid = rid, players = players }, t + 60)
        w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid }, t + 3600)
        return rid
    end
    local r1 = raid(t0, { A, B })
    local r2 = raid(t0 + ns.WEEK, { A, C })
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = r2, item = 5, player = A, seq = 1 }, t0 + ns.WEEK + 120)
    local function att(p)
        local a, n = Q.Attendance(w:state(), p, w.t)
        return a .. "/" .. n
    end
    T.eq(att(B), "1/2")
    -- permissions and checks
    T.eq(w:verdict(w:ev(A, "RAID_ATTENDANCE", { raid = r2, counts = false })).reason, "officer only")
    T.eq(w:verdict(w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = "Nobody Here#9", counts = false })).reason, "unknown raid")
    T.eq(w:verdict(w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = r2 })).invalid, true)
    T.eq(att(B), "1/2")
    -- left out entirely: neither attended nor a roster raid
    T.eq(w:okay(w:ev(T.OWNER, "RAID_ATTENDANCE", { raid = r2, counts = false })), true)
    local S = w:state()
    T.eq(S.raids[r2].uncounted, true); T.eq(S.raids[r2].uncountedBy, T.OWNER)
    T.eq(Q.CountsForAttendance(S, S.raids[r2]), false)
    T.eq(att(A), "1/1"); T.eq(att(B), "1/1"); T.eq(att(C), "0/1")
    -- still a join raid, its loot still counts
    T.eq(Q.JoinT(S, C, w.t), t0 + ns.WEEK)
    T.eq(Q.Received(S, A, 5), true)
    -- not the oldest counted raid (REQ-PRIO-13)
    w:ev(T.OFFICER, "SETTING", { key = "minWeeks", value = 4 })
    w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = r1, counts = false })
    w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = r2, counts = true })
    local a = Q.PlayerInfo(w:state(), A, w.t)
    T.eq(a.total, 1); T.eq(a.countsFrom, t0 + ns.WEEK + 4 * ns.WEEK)
    -- latest wins, also back
    w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = r1, counts = true })
    T.eq(att(B), "1/2"); T.eq(w:state().raids[r1].uncounted, nil)
    -- the running raid can be marked; a deleted one can't
    local r3 = w:ev(T.OFFICER, "RAID_START", nil, t0 + 2 * ns.WEEK)
    local rid3 = Id(r3.a, r3.n)
    T.eq(w:okay(w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = rid3, counts = false })), true)
    w:ev(T.OFFICER, "RAID_DELETE", { raid = rid3 })
    T.eq(w:verdict(w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = rid3, counts = true })).reason, "raid deleted")
end)

T.add("REQ-RAID-20", "bench overview: all raids but deleted ones, also uncounted", function()
    local w = T.World()
    T.Roster(w)
    local C = "Cora Gamma"
    w:ev(T.OFFICER, "MEMBER_ADD", { players = { C } })
    local t0 = w.t
    local function raid(n, players, bench)
        local t = t0 + n * ns.WEEK
        local r = w:ev(T.OFFICER, "RAID_START", nil, t)
        local rid = Id(r.a, r.n)
        w:ev(T.OFFICER, "ATTEND", { raid = rid, players = players }, t + 60)
        for _, p in ipairs(bench) do w:ev(T.OFFICER, "BENCH", { raid = rid, player = p }, t + 90) end
        w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid }, t + 3600)
        return rid
    end
    local function sum(p)
        local b = Q.Bench(w:state(), p)
        return #b.benched .. "/" .. b.raided .. "/" .. b.missed
    end
    local r1 = raid(0, { A }, { B })
    local r2 = raid(1, { A, B }, { B }) -- benched and in the group
    local r3 = raid(2, { A, C }, {})
    T.eq(sum(A), "0/3/0"); T.eq(sum(B), "2/0/1")
    T.eq(sum(C), "0/1/0") -- raids before the first one aren't missed
    w:ev(T.OFFICER, "RAID_ATTENDANCE", { raid = r2, counts = false })
    w:ev(T.OFFICER, "PHASE_START", { name = "P2" })
    local b = Q.Bench(w:state(), B).benched
    T.same(b[1], { raid = r2, t = t0 + ns.WEEK, inRaid = true, uncounted = true })
    T.same(b[2], { raid = r1, t = t0, inRaid = false, uncounted = false })
    -- corrected to absent: no bench; deleted: as if it never happened
    w:ev(T.OFFICER, "ATTEND_SET", { raid = r2, player = B, present = false })
    T.eq(sum(B), "1/0/2")
    w:ev(T.OFFICER, "RAID_DELETE", { raid = r1 })
    T.eq(sum(B), "0/0/0")
    w:ev(T.OFFICER, "RAID_DELETE", { raid = r3 })
    T.eq(sum(A), "0/1/0")
end)

T.add("REQ-UI-33", "roster sorting: ties by prio, then name, in both directions", function()
    local function order(key, desc)
        local out = {}
        for i, r in ipairs(Q.SortRoster({
            { player = "D", base = 1, bench = 0, other = 2 }, { player = "C", base = 2, bench = 3, other = 0 },
            { player = "B", base = 1, bench = 0, other = 0 }, { player = "A", base = 3, bench = 0, other = 1 },
        }, key, desc)) do out[i] = r.player end
        return table.concat(out)
    end
    T.eq(order("player"), "ABCD"); T.eq(order("player", true), "DCBA")
    T.eq(order("base"), "BDCA"); T.eq(order("base", true), "ACBD")
    T.eq(order("bench", true), "CBDA"); T.eq(order("bench"), "BDAC")
    T.eq(order("other", true), "DABC"); T.eq(order("other"), "BCAD")
end)
