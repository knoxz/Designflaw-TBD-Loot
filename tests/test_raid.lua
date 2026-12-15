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

T.add("REQ-RAID-18", "raids in the first weeks of a phase don't count for attendance", function()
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
    local function att(p)
        local a, n = Q.Attendance(w:state(), p, w.t)
        return a .. "/" .. n
    end
    local t0 = 20000000
    local first = raid(t0, { A })
    raid(t0 + ns.WEEK, { A })
    raid(t0 + 2 * ns.WEEK - 1, { A })
    T.eq(att(A), "0/0"); T.eq(att(B), "0/0")
    raid(t0 + 2 * ns.WEEK, { A, B }) -- exactly 2 weeks after the start counts
    T.eq(att(A), "1/1"); T.eq(att(B), "1/1")
    T.eq((Q.Penalty(w:state(), A, w.t)), 0) -- uncounted raids are still join raids
    T.eq(Q.JoinT(w:state(), A, w.t), t0)
    -- a new phase starts its own weeks; the raids before it keep their verdict
    local p = t0 + 3 * ns.WEEK
    w:ev(T.OFFICER, "PHASE_START", { name = "P2" }, p)
    raid(p + ns.DAY, { A })
    T.eq(att(A), "1/1")
    raid(p + 2 * ns.WEEK, { A })
    T.eq(att(A), "2/2"); T.eq(att(B), "1/2")
    -- before the first phase event the weeks start with the first raid that is not deleted
    w:ev(T.OFFICER, "RAID_DELETE", { raid = first })
    T.eq(att(A), "1/1"); T.eq(att(B), "0/1")
    w:ev(T.OFFICER, "RAID_RESTORE", { raid = first })
    T.eq(att(A), "2/2")
    -- 0 = off, also for past raids
    w:ev(T.OFFICER, "SETTING", { key = "graceWeeks", value = 0 })
    T.eq(att(A), "6/6")
end)
