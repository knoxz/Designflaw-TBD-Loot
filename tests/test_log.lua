local _, ns = ...
local T, Log = ns.T, ns.Log

local function newLog() return Log.New({}) end

local function seal(ev)
    ev.h = Log.HashOf(ev)
    return ev
end

T.add("REQ-LOG-02 REQ-LOG-07", "counter, lamport and chain of new events", function()
    local log = newLog()
    local e1 = log:Create("Anna Alpha", "BIS_ADD", { item = 1 }, 100)
    local e2 = log:Create("Anna Alpha", "BIS_ADD", { item = 2 }, 101)
    local e3 = log:Create("Bert Beta", "BIS_ADD", { item = 3 }, 102)
    T.eq(e1.n, 1); T.eq(e2.n, 2); T.eq(e3.n, 1)
    T.eq(e1.l, 1); T.eq(e2.l, 2); T.eq(e3.l, 3)
    T.eq(e1.p, ""); T.eq(e2.p, e1.h); T.eq(e3.p, "")
    T.eq(#log:Issues(), 0)
end)

T.add("REQ-LOG-03", "received events raise the lamport clock", function()
    local a, b = newLog(), newLog()
    for i = 1, 5 do a:Create("Anna Alpha", "BIS_ADD", { item = i }, 100 + i) end
    T.eq(b:Add(a:Get("Anna Alpha#5")), "new")
    local e = b:Create("Bert Beta", "BIS_ADD", { item = 9 }, 200)
    T.eq(e.l, 6)
end)

T.add("REQ-LOG-04", "global order is lamport, author, counter", function()
    local log = newLog()
    local evs = {
        seal({ a = "Zed Z", n = 1, l = 1, t = 1, p = "", k = "X", d = {} }),
        seal({ a = "Amy A", n = 1, l = 2, t = 1, p = "", k = "X", d = {} }),
        seal({ a = "Bob B", n = 1, l = 1, t = 1, p = "", k = "X", d = {} }),
    }
    for _, ev in ipairs(evs) do log:Add(ev) end
    local s = log:Sorted()
    T.eq(s[1].a, "Bob B"); T.eq(s[2].a, "Zed Z"); T.eq(s[3].a, "Amy A")
end)

T.add("REQ-LOG-05 REQ-LOG-14", "hash is deterministic and independent of key order", function()
    local d1, d2 = {}, {}
    d1.x = 1; d1.y = "a"; d1.z = { 3, 2, 1 }
    d2.z = { 3, 2, 1 }; d2.y = "a"; d2.x = 1
    T.eq(ns.Codec.Encode(d1), ns.Codec.Encode(d2))
    local h = ns.Hash(ns.Codec.Encode(d1))
    T.eq(#h, 16)
    T.ok(h:match("^[0-9a-f]+$"), "hex")
    T.ok(ns.Hash("abc") ~= ns.Hash("acb"), "order matters")
    T.ok(ns.Codec.Encode({ 1 }) ~= ns.Codec.Encode({ "1" }), "types tagged")
end)

T.add("REQ-LOG-06", "tampered events are rejected", function()
    local a, b = newLog(), newLog()
    local e = a:Create("Anna Alpha", "BIS_ADD", { item = 1 }, 100)
    local bad = ns.U.CopyData(e)
    bad.d.item = 2
    T.eq(b:Add(bad), "tampered")
    T.eq(b:Count(), 0)
    local _, tampered = b:Issues()
    T.eq(tampered, 1)
end)

T.add("REQ-LOG-07", "a wrong previous hash is a chain break, but kept", function()
    local log = newLog()
    log:Create("Anna Alpha", "BIS_ADD", { item = 1 }, 100)
    local e2 = seal({ a = "Anna Alpha", n = 2, l = 2, t = 101, p = "0000000000000000", k = "BIS_ADD", d = { item = 2 } })
    T.eq(log:Add(e2), "new")
    local issues = log:Issues()
    T.eq(#issues, 1); T.eq(issues[1].kind, "chain"); T.eq(issues[1].id, "Anna Alpha#2")
end)

T.add("REQ-LOG-08", "forks: both kept, lowest hash used, same on every client", function()
    local x = seal({ a = "Anna Alpha", n = 1, l = 1, t = 1, p = "", k = "BIS_ADD", d = { item = 1 } })
    local y = seal({ a = "Anna Alpha", n = 1, l = 1, t = 1, p = "", k = "BIS_ADD", d = { item = 2 } })
    local a, b = newLog(), newLog()
    T.eq(a:Add(x), "new"); T.eq(a:Add(y), "fork")
    T.eq(b:Add(y), "new"); T.eq(b:Add(x), "fork")
    local low = x.h < y.h and x.h or y.h
    T.eq(a:Get("Anna Alpha#1").h, low)
    T.eq(b:Get("Anna Alpha#1").h, low)
    T.eq(a:Checksum(), b:Checksum())
    local issues = a:Issues()
    T.eq(issues[1].kind, "fork")
    T.eq(#a:Range("Anna Alpha", 1, 1), 2)
end)

T.add("REQ-LOG-09 REQ-LOG-01", "known events are ignored; nothing is removed", function()
    local a, b = newLog(), newLog()
    local e = a:Create("Anna Alpha", "BIS_ADD", { item = 1 }, 100)
    T.eq(b:Add(e), "new")
    T.eq(b:Add(e), "dup")
    T.eq(b:Count(), 1)
    T.eq(Log.Remove, nil, "no remove API")
end)

T.add("REQ-LOG-10 REQ-LOG-13", "arrival order does not change state or checksum", function()
    local w = T.World()
    T.Roster(w)
    w:ev("Anna Alpha", "BIS_ADD", { item = 10 })
    w:ev(T.OFFICER, "RAID_START")
    w:ev("Anna Alpha", "ATTEND", { raid = "Otto Officer#1", players = { "Anna Alpha", "Bert Beta" } })
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = "Otto Officer#1", item = 10, player = "Anna Alpha", seq = 1 })
    local evs = w.log:Sorted()
    local other = newLog()
    for i = #evs, 1, -1 do other:Add(evs[i]) end
    T.eq(other:Checksum(), w.log:Checksum())
    local s1, s2 = ns.Replay.Run(w.log:Sorted()), ns.Replay.Run(other:Sorted())
    T.eq(ns.Codec.Encode(s1), ns.Codec.Encode(s2))
    T.eq(ns.Query.ReceivedCount(s1, "Anna Alpha"), 1)
    local c1 = w.log:Checksum()
    w:ev("Bert Beta", "BIS_ADD", { item = 11 })
    T.ok(w.log:Checksum() ~= c1, "checksum changes")
end)

T.add("REQ-LOG-11", "denied events stay in the log without effect", function()
    local w = T.World()
    T.Roster(w)
    local e = w:ev("Mallory M", "OFFICER_ADD", { player = "Mallory M" })
    local s = w:state()
    T.eq(s.verdicts[Log.Id(e.a, e.n)].ok, false)
    T.eq(s.verdicts[Log.Id(e.a, e.n)].reason, "owner only")
    T.eq(s.roster.officers["Mallory M"], nil)
    T.ok(w.log:Get(Log.Id(e.a, e.n)), "still stored")
end)

T.add("REQ-LOG-12", "malformed data gets the verdict invalid", function()
    local w = T.World()
    T.Roster(w)
    local e1 = w:ev("Anna Alpha", "BIS_ADD", { item = "abc" })
    local e2 = w:ev("Anna Alpha", "NOPE", {})
    local s = w:state()
    T.eq(s.verdicts[Log.Id(e1.a, e1.n)].invalid, true)
    T.eq(s.verdicts[Log.Id(e2.a, e2.n)].invalid, true)
    T.eq(newLog():Add({ a = "x" }), "malformed")
end)
