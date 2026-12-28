local _, ns = ...
local T, SL, Log = ns.T, ns.SyncLogic, ns.Log

local A, B = "Anna Alpha", "Bert Beta"

-- Simulated clients exchanging summaries and answering requests until nothing changes.
local function converge(logs)
    for _ = 1, 10 do
        local changed = false
        for i, from in ipairs(logs) do
            local summary = from:Summary()
            for j, to in ipairs(logs) do
                if i ~= j then
                    local plan = SL.Plan(to, summary)
                    for _, r in ipairs(plan.requests) do
                        for _, batch in ipairs(SL.Answer(from, r.a, r.f, r.u)) do
                            local c = SL.Ingest(to, batch)
                            if c.new + c.fork > 0 then changed = true end
                        end
                    end
                end
            end
        end
        if not changed then return end
    end
end

T.add("REQ-SYNC-03 REQ-SYNC-06", "plan requests what is missing and notices when remote is behind", function()
    local a, b = Log.New({}), Log.New({})
    for i = 1, 3 do a:Create(A, "BIS_ADD", { item = i }, i) end
    b:Add(a:Get(A .. "#1"))
    local plan = SL.Plan(b, a:Summary())
    T.eq(#plan.requests, 1)
    T.same(plan.requests[1], { a = A, f = 2, u = 3 })
    T.eq(plan.behind, false)
    T.eq(SL.Plan(a, b:Summary()).behind, true)
end)

T.add("REQ-SYNC-04", "equal counter but different digest requests the whole range", function()
    local x = { a = A, n = 1, l = 1, t = 1, p = "", k = "BIS_ADD", d = { item = 1 } }
    local y = { a = A, n = 1, l = 1, t = 1, p = "", k = "BIS_ADD", d = { item = 2 } }
    x.h, y.h = Log.HashOf(x), Log.HashOf(y)
    local a, b = Log.New({}), Log.New({})
    a:Add(x); b:Add(y)
    local plan = SL.Plan(b, a:Summary())
    T.same(plan.requests[1], { a = A, f = 1, u = 1 })
    converge({ a, b })
    T.eq(a:Checksum(), b:Checksum())
end)

T.add("REQ-SYNC-05 REQ-LOG-10", "clients that were online alone converge to the same events", function()
    local logs = { Log.New({}), Log.New({}), Log.New({}) }
    logs[1]:Create(A, "ROSTER_CREATE", { guild = "TBD" }, 1)
    for i = 1, 30 do logs[1]:Create(A, "BIS_ADD", { item = i }, 10 + i) end
    for i = 1, 7 do logs[2]:Create(B, "BIS_ADD", { item = 100 + i }, 20 + i) end
    logs[3]:Create("Carl Gamma", "BIS_ADD", { item = 500 }, 99)
    converge(logs)
    local c1 = logs[1]:Checksum()
    T.eq(logs[2]:Checksum(), c1); T.eq(logs[3]:Checksum(), c1)
    T.eq(logs[3]:Count(), 39)
    T.eq(#SL.Answer(logs[1], A, 1, 31), 2, "batched")
end)

T.add("REQ-SYNC-07", "a relay can forward but not alter events", function()
    local a, relay, b = Log.New({}), Log.New({}), Log.New({})
    a:Create(A, "BIS_ADD", { item = 1 }, 1)
    a:Create(A, "BIS_ADD", { item = 2 }, 2)
    converge({ a, relay })
    local forwarded = SL.Answer(relay, A, 1, 2)[1]
    local altered = ns.U.CopyData(forwarded)
    altered[2].d.item = 3
    local c = SL.Ingest(b, altered)
    T.eq(c.new, 1); T.eq(c.tampered, 1)
    c = SL.Ingest(b, forwarded)
    T.eq(c.new, 1)
    T.eq(b:Checksum(), a:Checksum())
    T.eq(#b:Issues(), 0)
end)

T.add("REQ-SYNC-03", "bad summaries are ignored", function()
    local a = Log.New({})
    T.eq(#SL.Plan(a, "x").requests, 0)
    T.eq(#SL.Plan(a, { [A] = { n = "1" } }).requests, 0)
end)

-- REQ-SYNC-12..14: roster data only for insiders.
T.add("REQ-SYNC-12", "requests and pings are served only between insiders", function()
    local w = T.World()
    local X = "Xena Outsider"
    T.eq(SL.Serves(w:state(), A, X), true, "no roster: everyone")
    T.Roster(w, nil, { A, B })
    local s = w:state()
    T.eq(SL.Serves(s, A, B), true)
    T.eq(SL.Serves(s, A, T.OWNER), true)
    T.eq(SL.Serves(s, A, X), false, "outsider asks")
    T.eq(SL.Serves(s, X, A), false, "outsider never serves")
    w:ev(T.OWNER, "MEMBER_REMOVE", { player = B })
    T.eq(SL.Serves(w:state(), A, B), false, "removed member")
end)

T.add("REQ-SYNC-13 REQ-SYNC-14", "outsider detection and when a roster may be created", function()
    local w = T.World()
    local X = "Xena Outsider"
    local s0 = w:state()
    T.eq(SL.IsOutsider(s0, X), false, "no roster")
    T.eq(SL.MayCreateRoster(s0, 0, false, false), true, "fresh guild")
    T.eq(SL.MayCreateRoster(s0, 0, true, false), false, "marker from an earlier session")
    T.eq(SL.MayCreateRoster(s0, 0, false, true), false, "others have a log")
    T.Roster(w, nil, { A })
    local s = w:state()
    T.eq(SL.IsOutsider(s, X), true); T.eq(SL.IsOutsider(s, A), false); T.eq(SL.IsOutsider(s, T.OFFICER), false)
    T.eq(SL.MayCreateRoster(s, 5, false, false), false, "roster exists")
    w:ev(T.OWNER, "ROSTER_DELETE")
    T.eq(SL.MayCreateRoster(w:state(), 4, true, true), true, "deleted roster with a full log")
end)

T.add("REQ-SYNC-23", "an outsider views through another own character who is an insider", function()
    local w = T.World()
    local X, Y = "Xena Outsider", "Yara Outsider"
    T.eq(SL.Viewer(w:state(), X, { [A] = 1 }), nil, "no roster")
    T.Roster(w, nil, { A, B })
    local s = w:state()
    T.eq(SL.Viewer(s, X, { [X] = 9, [Y] = 8 }), nil, "no insider on the account")
    T.eq(SL.Viewer(s, X, nil), nil)
    T.eq(SL.Viewer(s, X, { [X] = 9, [A] = 1 }), A)
    T.eq(SL.Viewer(s, A, { [A] = 1, [B] = 2 }), nil, "insiders are no viewers")
    T.eq(SL.Viewer(s, X, { [A] = 1, [B] = 2 }), B, "played last")
    T.eq(SL.Viewer(s, X, { [A] = 1, [T.OFFICER] = 2 }), A, "a member before an officer without a list")
    T.eq(SL.Viewer(s, X, { [T.OFFICER] = 2 }), T.OFFICER)
    w:ev(T.OWNER, "MEMBER_REMOVE", { player = A })
    T.eq(SL.Viewer(w:state(), X, { [A] = 1 }), nil, "removed from the roster")
end)

T.add("REQ-SYNC-17", "peer status: only fresh, online insiders count; same, behind, ahead, differs", function()
    local peers = {
        [A] = { c = "x", cnt = 5, ver = "1", at = 1000 },             -- same
        [B] = { c = "y", cnt = 3, at = 1000 },                        -- behind me
        ["Cara Gamma"] = { c = "z", cnt = 7, at = 1000 },             -- ahead of me
        ["Dora Delta"] = { c = "w", cnt = 5, at = 1000 },             -- same count, other data
        ["Emil Old"] = { c = "x", cnt = 5, at = 1000 - 700 },         -- not heard from: gone
        ["Finn Off"] = { c = "x", cnt = 5, at = 1000 },               -- guild roster says offline
        ["Gina Out"] = { c = "x", cnt = 5, at = 1000 },               -- not an insider
        ["Hugo Ping"] = { at = 1000 },                                -- no checksum yet
    }
    local r = SL.PeerStatus(peers, { c = "x", cnt = 5 }, {
        now = 1000, maxAge = 660,
        online = function(n) if n == "Finn Off" then return false end return nil end,
        serves = function(n) return n ~= "Gina Out" end,
    })
    T.eq(r.online, 4)
    T.eq(r.same, 1)
    local states = {}
    for _, p in ipairs(r.list) do states[#states + 1] = p.name .. "=" .. p.state end
    T.eq(table.concat(states, ","), "Anna Alpha=same,Bert Beta=behind,Cara Gamma=ahead,Dora Delta=differs")
    T.eq(r.list[1].ver, "1")
    T.eq(SL.PeerStatus({}, { c = "x", cnt = 0 }, { now = 1, maxAge = 660 }).online, 0)
end)

T.add("REQ-SYNC-20", "a range in flight is not requested twice while it makes progress", function()
    local a, b = Log.New({}), Log.New({})
    for i = 1, 6 do a:Create(A, "BIS_ADD", { item = i }, i) end
    local pending = {}
    local first = SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 100)
    T.eq(#first, 1)
    T.eq(SL.UpdatePending(pending, b, 100), 6)
    -- a second summary (another peer) for the same range: skipped
    T.eq(#SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 105), 0)
    -- progress: two events arrive
    SL.Ingest(b, { a:Get(A .. "#1"), a:Get(A .. "#2") })
    T.eq(SL.UpdatePending(pending, b, 110), 4)
    T.eq(#SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 125), 0, "progress at 110 keeps it alive")
    -- no progress for 20 s: dropped as lost, may be requested again
    local left, lost = SL.UpdatePending(pending, b, 130)
    T.eq(left, 0); T.eq(lost, 1)
    local again = SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 131)
    T.eq(#again, 1); T.eq(again[1].f, 3); T.eq(again[1].u, 6)
    -- done once the counter reaches the end
    SL.Ingest(b, a:Range(A, 3, 6))
    T.eq(SL.UpdatePending(pending, b, 132), 0)
    T.eq(next(pending), nil)
end)

T.add("REQ-SYNC-20", "a larger range than the one in flight is requested", function()
    local a, b = Log.New({}), Log.New({})
    for i = 1, 3 do a:Create(A, "BIS_ADD", { item = i }, i) end
    local pending = {}
    SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 1)
    for i = 4, 5 do a:Create(A, "BIS_ADD", { item = i }, i) end
    local more = SL.FilterRequests(pending, b, SL.Plan(b, a:Summary()).requests, 2)
    T.eq(#more, 1); T.eq(more[1].u, 5); T.eq(pending[A].u, 5)
end)

T.add("REQ-SYNC-19", "peer detail: counts, difference, receiving, time without change, last heard", function()
    local now = 1000
    local peers = {
        [A] = SL.NotePeer(nil, { c = "y", cnt = 118, w = 22, ver = "0.1.13" }, 990),
        [B] = SL.NotePeer(nil, { c = "z", cnt = 152 }, 900),
    }
    peers[A] = SL.NotePeer(peers[A], { c = "y2", cnt = 120, w = 20 }, 995) -- count moved
    peers[B] = SL.NotePeer(peers[B], { c = "z", cnt = 152 }, 990)          -- same count again
    local r = SL.PeerStatus(peers, { c = "x", cnt = 140 }, { now = now, maxAge = 660 })
    local pa, pb = r.list[1], r.list[2]
    T.eq(pa.state, "behind"); T.eq(pa.cnt, 120); T.eq(pa.diff, -20); T.eq(pa.wait, 20)
    T.eq(pa.receiving, true); T.eq(pa.heard, 5); T.eq(pa.still, 5); T.eq(pa.ver, "0.1.13")
    T.eq(pb.state, "ahead"); T.eq(pb.diff, 12); T.eq(pb.receiving, false); T.eq(pb.still, 100); T.eq(pb.heard, 10)
end)

T.add("REQ-SYNC-19", "a peer on an older version (no w field) still shows its counts", function()
    local peers = { [A] = SL.NotePeer(nil, { c = "y", cnt = 100, ver = "0.1.12" }, 950) }
    local p = SL.PeerStatus(peers, { c = "x", cnt = 140 }, { now = 1000, maxAge = 660 }).list[1]
    T.eq(p.state, "behind"); T.eq(p.diff, -40); T.eq(p.wait, 0); T.eq(p.receiving, false); T.eq(p.still, 50)
    -- a very old entry without movedAt or count
    local q = SL.PeerStatus({ [B] = { c = "y", at = 990 } }, { c = "x", cnt = 5 }, { now = 1000, maxAge = 660 }).list[1]
    T.eq(q.state, "differs"); T.eq(q.cnt, nil); T.eq(q.still, 10)
end)

T.add("REQ-SYNC-18", "heal a differing peer, but not while it is catching up", function()
    local before = { c = "y", cnt = 100, w = 40 }
    T.eq(SL.ShouldHeal(before, { c = "y2", cnt = 110, w = 30 }, "x"), false, "moving and waiting")
    T.eq(SL.ShouldHeal(before, { c = "y", cnt = 100, w = 40 }, "x"), true, "stuck")
    T.eq(SL.ShouldHeal(before, { c = "y2", cnt = 110 }, "x"), true, "moved but waits for nothing (older version or done)")
    T.eq(SL.ShouldHeal(before, { c = "x", cnt = 140 }, "x"), false, "caught up")
    T.eq(SL.ShouldHeal(nil, nil, "x"), false)
end)

T.add("REQ-LOG-18", "which messages confirm my stream", function()
    local mine, peer = Log.New({}), Log.New({})
    local key = Log.StreamKey(A, "a1")
    for i = 1, 2 do peer:Add(mine:Create(A, "BIS_ADD", { item = i }, i, "a1")) end
    T.eq(SL.ConfirmsStream(mine, key, (peer:Checksum()), nil), true, "same checksum")
    peer:Create(B, "BIS_ADD", { item = 9 }, 9, "b1")
    T.eq(SL.ConfirmsStream(mine, key, (peer:Checksum()), nil), false)
    T.eq(SL.ConfirmsStream(mine, key, "x", peer:Summary()), true, "same events in my stream")
    -- after a crash the others have an event that my saved data lacks
    peer:Create(A, "BIS_ADD", { item = 3 }, 10, "a1")
    T.eq(SL.ConfirmsStream(mine, key, "x", peer:Summary()), false)
    converge({ peer, mine })
    T.eq(SL.ConfirmsStream(mine, key, "x", peer:Summary()), true, "fetched: safe again")
    T.eq(SL.ConfirmsStream(mine, key, "x", { [B] = { n = 1, d = "y" } }), false, "peer doesn't know my stream")
end)

T.add("REQ-SYNC-04 REQ-LOG-08", "clients that each lack one event of a double number notice and exchange it", function()
    local function first(item)
        local log = Log.New({})
        log:Create(A, "BIS_ADD", { item = item }, 1)
        return log
    end
    local a, b, both = first(1), first(2), first(1)
    both:Add(b:Get(A .. "#1"))
    local plain = b:Get(A .. "#1").h < a:Get(A .. "#1").h and b or a -- has the event that also gets the plain id
    T.ok(plain:Checksum() ~= both:Checksum(), "the difference shows in the checksum")
    converge({ both, a, b })
    T.eq(a:Checksum(), both:Checksum()); T.eq(b:Checksum(), both:Checksum()); T.eq(a:Count(), 2)
end)

T.add("REQ-SYNC-22", "a client on protocol 1: fetch what is missing, ignore other differences, show it as outdated", function()
    local new, old = Log.New({}), Log.New({})
    for i = 1, 3 do old:Create(A, "BIS_ADD", { item = i }, i) end
    new:Add(old:Get(A .. "#1"))
    T.same(SL.PlanOld(new, old:Summary()), { { a = A, f = 2, u = 3 } })
    T.eq(#SL.PlanOld(new, { [A] = { n = 1, d = "other" } }), 0, "no endless requests for a different digest")
    local peers = { [A] = SL.NotePeer(nil, { v = 1, c = "x", cnt = 5, w = 3 }, 10) }
    local r = SL.PeerStatus(peers, { c = "x", cnt = 5 }, { now = 10, maxAge = 60 })
    T.eq(r.list[1].state, "old"); T.eq(r.same, 0); T.eq(r.list[1].receiving, false)
end)
