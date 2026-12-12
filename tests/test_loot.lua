local _, ns = ...
local T, Id, LR = ns.T, ns.Log.Id, ns.LootRules

local A, B, C, D = "Anna Alpha", "Bert Beta", "Carl Gamma", "Dora Delta"

local function raidWorld(startData)
    local w = T.World()
    T.Roster(w)
    local r = w:ev(T.OFFICER, "RAID_START", startData)
    return w, Id(r.a, r.n), r
end

T.add("REQ-LOOT-03", "RAID_START mode and loot officer, defaults", function()
    local w, rid = raidWorld()
    local raid = w:state().raids[rid]
    T.eq(raid.mode, "gate")
    T.eq(raid.lead, T.OFFICER)
    local w2, rid2 = raidWorld({ mode = "collect", lead = T.OWNER })
    T.eq(w2:state().raids[rid2].mode, "collect")
    T.eq(w2:state().raids[rid2].lead, T.OWNER)
end)

T.add("REQ-LOOT-03", "RAID_START with a lead who is not an officer, or a bad mode, is denied", function()
    local w, _, r = raidWorld({ lead = A })
    T.eq(w:verdict(r).reason, "lead not an officer")
    local w2, _, r2 = raidWorld({ mode = "council" })
    T.eq(w2:verdict(r2).reason, "invalid data")
end)

T.add("REQ-LOOT-03", "RAID_MODE changes mode and lead of the running raid only", function()
    local w, rid = raidWorld()
    local e = w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "collect", lead = T.OWNER })
    T.ok(w:okay(e))
    T.eq(w:state().raids[rid].mode, "collect")
    T.eq(w:state().raids[rid].lead, T.OWNER)
    T.eq(w:verdict(w:ev(A, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER })).reason, "officer only")
    T.eq(w:verdict(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = B })).reason, "lead not an officer")
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    T.eq(w:verdict(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER })).reason, "raid not running")
end)

T.add("REQ-LOOT-01", "decision: best-prio tie group, or free roll", function()
    local w, rid = raidWorld()
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    for _, p in ipairs({ A, B, C }) do w:ev(p, "BIS_ADD", { item = 100 }) end
    w:ev(T.OFFICER, "LOOT_ADD", { raid = rid, item = 200, player = C }) -- C has received one item... not on list
    w:ev(C, "BIS_ADD", { item = 200 })                                -- now C has 1 received
    local S = w:state()
    local d = LR.Decide(S, 100, { A, B, C, D }, w.t)
    T.eq(d.kind, "prio")
    T.same(d.allowed, { A, B })
    T.eq(d.prio, 3)
    T.ok(LR.NeedsRollOff(d), "tie needs a roll-off")
    local single = LR.Decide(S, 100, { A, C }, w.t)
    T.same(single.allowed, { A })
    T.ok(not LR.NeedsRollOff(single), "single candidate: no roll-off")
    local free = LR.Decide(S, 999, { A, B }, w.t)
    T.eq(free.kind, "free")
    T.ok(LR.NeedsRollOff(free))
end)

T.add("REQ-LOOT-02", "decisions from other clients are checked and compared", function()
    T.eq(LR.CleanDecision({ item = 5, kind = "prio", allowed = {} }), nil)
    T.eq(LR.CleanDecision({ item = 5, kind = "x", allowed = {} }), nil)
    local d = LR.CleanDecision({ item = 5, kind = "prio", allowed = { B, A }, prio = 2 })
    T.same(d.allowed, { A, B })
    T.ok(LR.Same(d, { item = 5, kind = "prio", allowed = { A, B } }))
    T.ok(not LR.Same(d, { item = 5, kind = "prio", allowed = { A } }))
end)

T.add("REQ-LOOT-12", "prio roll-off: only allowed players, 1-100, first roll counts", function()
    local ro = LR.NewRollOff(100, "prio", { A, B }, 0, 30)
    T.ok(LR.AddRoll(ro, A, 40, 1, 100))
    T.same({ LR.AddRoll(ro, A, 90, 1, 100) }, { false, "repeated" })
    T.same({ LR.AddRoll(ro, C, 99, 1, 100) }, { false, "not allowed" })
    T.same({ LR.AddRoll(ro, B, 50, 1, 99) }, { false, "range" })
    T.same({ LR.AddRoll(ro, B, 50, 1, 1000) }, { false, "range" })
    T.ok(LR.AddRoll(ro, B, 70, 1, 100))
    T.eq(#ro.ignored, 4)
    local res = LR.Result(ro)
    T.same(res.winners, { B })
    T.ok(not res.tie)
end)

T.add("REQ-LOOT-13", "free roll-off: any MS roll beats any OS roll; ties found", function()
    local ro = LR.NewRollOff(999, "free", {}, 0, 30)
    LR.AddRoll(ro, A, 99, 1, 99)  -- OS
    LR.AddRoll(ro, B, 12, 1, 100) -- MS
    LR.AddRoll(ro, C, 12, 1, 100) -- MS
    local res = LR.Result(ro)
    T.same(res.winners, { B, C })
    T.ok(res.tie)
    T.eq(res.rolls[3].p, A)
    T.eq(res.rolls[3].os, true)
    T.same(LR.Result(LR.NewRollOff(1, "free", {}, 0, 30)).winners, {})
end)

T.add("REQ-LOOT-14", "a roll-off ends by time, or when all allowed players rolled", function()
    local ro = LR.NewRollOff(100, "prio", { A, B }, 1000, 30)
    T.ok(not LR.Done(ro, 1010))
    LR.AddRoll(ro, A, 5, 1, 100)
    T.ok(not LR.Done(ro, 1010))
    LR.AddRoll(ro, B, 6, 1, 100)
    T.ok(LR.Done(ro, 1010))
    local free = LR.NewRollOff(999, "free", {}, 1000, 30)
    LR.AddRoll(free, A, 5, 1, 100)
    T.ok(not LR.Done(free, 1029))
    T.ok(LR.Done(free, 1030))
    T.eq(ns.Rules.SETTINGS.rollSeconds.default, 30)
end)

T.add("REQ-LOOT-15", "ROLL_RESULT is stored on the raid; staff only; no event without rolls", function()
    local w, rid = raidWorld()
    local ro = LR.NewRollOff(100, "prio", { A, B }, 0, 30)
    T.eq(LR.ResultEvent(ro, rid), nil)
    LR.AddRoll(ro, A, 40, 1, 100); LR.AddRoll(ro, B, 70, 1, 100)
    local data = LR.ResultEvent(ro, rid)
    T.eq(data.winner, B)
    local e = w:ev(T.OFFICER, "ROLL_RESULT", data)
    T.ok(w:okay(e))
    local stored = w:state().raids[rid].rolls[1]
    T.eq(stored.winner, B)
    T.eq(stored.rolls[1].p, B)
    T.eq(w:verdict(w:ev(A, "ROLL_RESULT", data)).reason, "officer only")
    w:ev(T.OFFICER, "RAID_DELETE", { raid = rid })
    T.eq(w:verdict(w:ev(T.OFFICER, "ROLL_RESULT", data)).reason, "raid deleted")
end)

T.add("REQ-LOOT-15", "a tied ROLL_RESULT has no winner", function()
    local ro = LR.NewRollOff(999, "free", {}, 0, 30)
    LR.AddRoll(ro, A, 50, 1, 100); LR.AddRoll(ro, B, 50, 1, 100)
    local data = LR.ResultEvent(ro, "x#1")
    T.eq(data.winner, nil)
    T.eq(data.allowed, nil)
    T.eq(#data.rolls, 2)
end)

T.add("REQ-LOOT-30", "prio gate: Need disabled outside the tie group; free items not gated", function()
    local prio = { item = 1, kind = "prio", allowed = { A, B } }
    T.eq(LR.GroupAction(prio, { mode = "gate", me = A }).gateNeed, false)
    T.eq(LR.GroupAction(prio, { mode = "gate", me = C }).gateNeed, true)
    T.eq(LR.GroupAction(prio, { mode = "gate", me = C }).action, nil)
    T.eq(LR.GroupAction({ item = 1, kind = "free", allowed = {} }, { mode = "gate", me = C }).gateNeed, false)
end)

T.add("REQ-LOOT-31, REQ-LOOT-32", "collect: lead needs (greed if not allowed), others pass; fallback without lead", function()
    local free = { item = 1, kind = "free", allowed = {} }
    local ctx = { mode = "collect", lead = T.OFFICER, leadPresent = true }
    ctx.me = T.OFFICER
    T.eq(LR.GroupAction(free, ctx).action, "need")
    ctx.canNeed = false
    T.eq(LR.GroupAction(free, ctx).action, "greed")
    ctx.me, ctx.canNeed = A, nil
    T.eq(LR.GroupAction(free, ctx).action, "pass")
    ctx.leadPresent = false
    local fallback = LR.GroupAction({ item = 1, kind = "prio", allowed = { B } }, ctx)
    T.eq(fallback.action, nil)
    T.eq(fallback.gateNeed, true)
end)

T.add("REQ-LOOT-33", "wrong Need: by mode; WRONG_NEED recorded, staff only, changes no count", function()
    local prio = { item = 100, kind = "prio", allowed = { A } }
    T.ok(LR.IsWrongNeed(prio, "gate", T.OFFICER, true, B))
    T.ok(not LR.IsWrongNeed(prio, "gate", T.OFFICER, true, A))
    T.ok(not LR.IsWrongNeed({ item = 1, kind = "free", allowed = {} }, "gate", T.OFFICER, true, B))
    T.ok(LR.IsWrongNeed({ item = 1, kind = "free", allowed = {} }, "collect", T.OFFICER, true, B))
    T.ok(not LR.IsWrongNeed({ item = 1, kind = "free", allowed = {} }, "collect", T.OFFICER, false, B))
    local w, rid = raidWorld()
    local before = ns.Query.ReceivedCount(w:state(), B)
    local e = w:ev(T.OFFICER, "WRONG_NEED", { raid = rid, item = 100, player = B, allowed = { A } })
    T.ok(w:okay(e))
    T.eq(w:state().raids[rid].wrongNeeds[1].player, B)
    T.eq(ns.Query.ReceivedCount(w:state(), B), before)
    T.eq(w:verdict(w:ev(B, "WRONG_NEED", { raid = rid, item = 100, player = C, allowed = { A } })).reason, "officer only")
end)
