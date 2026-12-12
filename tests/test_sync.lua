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
