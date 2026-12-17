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
    T.same(res.winners, {}, "one copy, two top rolls: nobody has won yet")
    T.same(res.tied, { B, C })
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

T.add("REQ-LOOT-22", "master-loot handling: spot by default, later on start, RAID_MODE keeps it without ml", function()
    local w, rid = raidWorld()
    T.eq(w:state().raids[rid].ml, "spot")
    local w2, rid2 = raidWorld({ ml = "later" })
    T.eq(w2:state().raids[rid2].ml, "later")
    T.ok(w2:okay(w2:ev(T.OWNER, "RAID_MODE", { raid = rid2, mode = "gate", lead = T.OWNER })))
    T.eq(w2:state().raids[rid2].ml, "later", "an older client's RAID_MODE keeps ml")
    T.ok(w2:okay(w2:ev(T.OWNER, "RAID_MODE", { raid = rid2, mode = "gate", lead = T.OWNER, ml = "spot" })))
    T.eq(w2:state().raids[rid2].ml, "spot")
    T.eq(w2:verdict(w2:ev(T.OWNER, "RAID_MODE", { raid = rid2, mode = "gate", lead = T.OWNER, ml = "council" })).invalid, true)
    local w3, _, r3 = raidWorld({ ml = "soon" })
    T.eq(w3:verdict(r3).invalid, true)
end)

-- A plan without a log: nothing promised, `decision` for all copies.
local function plainPlan(decision)
    return { copies = decision.count, free = decision.count, pending = {}, disenchants = {}, decision = decision }
end

T.add("REQ-LOOT-23 REQ-LOOT-67", "hold and roll later: solo prio goes to its player, everything else is held by me", function()
    local solo = plainPlan({ item = 1, kind = "prio", allowed = { A }, sure = { A }, count = 1, places = 1 })
    local tie = plainPlan({ item = 2, kind = "prio", allowed = { A, B }, sure = {}, count = 1, places = 1 })
    local free = plainPlan({ item = 3, kind = "free", allowed = {}, sure = {}, count = 1, places = 1 })
    T.same(LR.Handout(solo, 1, "later", C), { { player = A } })
    T.same(LR.Handout(tie, 1, "later", C), { { player = C, hold = true } })
    T.same(LR.Handout(free, 1, "later", C), { { player = C, hold = true } })
    local own = LR.Handout(plainPlan({ item = 4, kind = "prio", allowed = { C }, sure = { C }, count = 1, places = 1 }), 1, "later", C)
    T.same(own, { { player = C } }, "my own solo prio is a real receive, not held")
    T.ok(LR.GetsCopy(own, C))
    T.ok(not LR.GetsCopy(LR.Handout(tie, 1, "later", C), C), "held is not my own copy")
    T.same(LR.Handout(tie, 1, "spot", C), {}, "spot: undecided copies have no target")
    T.same(LR.Handout(plainPlan({ item = 1, kind = "prio", allowed = { B, C }, sure = { A }, count = 2, places = 1 }), 2, "later", D),
        { { player = A }, { player = D, hold = true } }, "two copies: one sure, one held")
end)

T.add("REQ-LOOT-25", "LOOT_ASSIGN with hold: only for oneself", function()
    local w, rid = raidWorld({ ml = "later" })
    T.eq(w:verdict(w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 5, player = A, seq = 1, hold = true })).reason,
        "hold for self only")
    T.eq(w:verdict(w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 5, player = T.OFFICER, seq = 1, hold = 1 })).invalid,
        true)
    T.ok(w:okay(w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 5, player = T.OFFICER, seq = 1, hold = true })))
end)

local function rollResult(w, rid, item, winner, t)
    return w:ev(T.OFFICER, "ROLL_RESULT", { raid = rid, item = item, kind = "free",
        rolls = { { p = winner, r = 50 } }, winner = winner }, t)
end

T.add("REQ-LOOT-40", "owed items: held copies paired with their roll-off winners", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later" })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1, hold = true })
    T.same(ns.Query.Owed(w:state(), O), {}, "no roll-off yet")
    rollResult(w, rid, 5, A)
    local owed = ns.Query.Owed(w:state(), O)
    T.eq(#owed, 1)
    T.eq(owed[1].player, A)
    T.eq(owed[1].item, 5)
    T.eq(owed[1].key, ns.Replay.CopyKey(rid, 5, O, 1))
    T.eq(#ns.Query.OwedTo(w:state(), O, A), 1)
    T.eq(#ns.Query.OwedTo(w:state(), O, B), 0)
    -- a re-roll won by someone else: the newest winner counts
    rollResult(w, rid, 5, B)
    T.eq(ns.Query.Owed(w:state(), O)[1].player, B)
    -- traded: nothing owed any more
    w:ev(O, "TRADE", { p1 = B, p2 = O, i1 = {}, i2 = { 5 } })
    T.same(ns.Query.Owed(w:state(), O), {})
end)

T.add("REQ-LOOT-40", "owed items: two copies, two winners; my own win and delivered winners don't count", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later" })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1, hold = true })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 2, hold = true })
    rollResult(w, rid, 5, A)
    rollResult(w, rid, 5, O) -- I won one myself: keep it, not owed
    rollResult(w, rid, 5, B)
    local owed = ns.Query.Owed(w:state(), O)
    T.eq(#owed, 2)
    T.same({ owed[1].player, owed[2].player }, { A, B })
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 5 } })
    owed = ns.Query.Owed(w:state(), O)
    T.eq(#owed, 1, "A got theirs")
    T.eq(owed[1].player, B)
end)

T.add("REQ-LOOT-40", "owed items: collect-mode loot officer, not plain items or deleted raids", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ mode = "collect" })
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 6, player = O, seq = 1, how = "roll" })
    rollResult(w, rid, 6, A)
    T.eq(#ns.Query.Owed(w:state(), O), 1, "collected by the loot officer")
    local w2, rid2 = raidWorld()
    w2:ev(O, "LOOT_RECEIVE", { raid = rid2, item = 6, player = O, seq = 1 })
    rollResult(w2, rid2, 6, A)
    T.eq(#ns.Query.Owed(w2:state(), O), 0, "a plain item of mine is not owed")
    w:ev(O, "RAID_DELETE", { raid = rid })
    T.eq(#ns.Query.Owed(w:state(), O), 0, "deleted raid")
end)

T.add("REQ-LOOT-50", "disenchanter on RAID_START; RAID_MODE sets, keeps or removes it", function()
    local w, rid = raidWorld({ de = C })
    T.eq(w:state().raids[rid].de, C)
    T.ok(w:okay(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER })))
    T.eq(w:state().raids[rid].de, C, "kept without de")
    T.ok(w:okay(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER, de = D })))
    T.eq(w:state().raids[rid].de, D)
    T.ok(w:okay(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER, de = false })))
    T.eq(w:state().raids[rid].de, nil, "removed")
    T.eq(w:verdict(w:ev(T.OWNER, "RAID_MODE", { raid = rid, mode = "gate", lead = T.OWNER, de = 5 })).invalid, true)
    local w2, _, r2 = raidWorld({ de = false })
    T.eq(w2:verdict(r2).invalid, true, "RAID_START takes a name only")
end)

T.add("REQ-LOOT-51 REQ-ITEM-21", "DISENCHANT: staff only; settled by the next copy reaching the disenchanter", function()
    local w, rid = raidWorld({ de = C })
    T.eq(w:verdict(w:ev(A, "DISENCHANT", { raid = rid, item = 9, player = C })).reason, "officer only")
    T.eq(w:verdict(w:ev(T.OFFICER, "DISENCHANT", { raid = "nope", item = 9, player = C })).reason, "unknown raid")
    T.ok(w:okay(w:ev(T.OFFICER, "DISENCHANT", { raid = rid, item = 9, player = C })))
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 9, player = A, seq = 1 })
    local S = w:state()
    T.ok(not S.copies[ns.Replay.CopyKey(rid, 9, A, 1)].de, "someone else's copy is not touched")
    w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 9, player = C, seq = 1 })
    S = w:state()
    local key = ns.Replay.CopyKey(rid, 9, C, 1)
    T.ok(S.copies[key].de, "disenchanted")
    T.eq(S.raids[rid].disenchants[1].key, key, "decision settled")
    w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 9, player = C, seq = 2 })
    T.ok(not w:state().copies[ns.Replay.CopyKey(rid, 9, C, 2)].de, "one decision, one copy")
end)

T.add("REQ-LOOT-51 REQ-ITEM-21", "DISENCHANT after the disenchanter already has it; a disenchanted copy counts for nobody", function()
    local w = T.World()
    T.Roster(w)
    w:ev(C, "BIS_ADD", { item = 9 })
    local r = w:ev(T.OFFICER, "RAID_START", { de = C })
    local rid = Id(r.a, r.n)
    w:ev(C, "LOOT_RECEIVE", { raid = rid, item = 9, player = C, seq = 1 })
    T.ok(ns.Query.Received(w:state(), C, 9))
    w:ev(T.OFFICER, "DISENCHANT", { raid = rid, item = 9, player = C })
    local S = w:state()
    T.ok(S.copies[ns.Replay.CopyKey(rid, 9, C, 1)].de)
    T.ok(not ns.Query.Received(S, C, 9), "disenchanted: not received")
end)

T.add("REQ-LOOT-54 REQ-LOOT-40", "held item with a DISENCHANT is owed to the disenchanter; the trade settles it", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later", de = C })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 9, player = O, seq = 1, hold = true })
    w:ev(O, "DISENCHANT", { raid = rid, item = 9, player = C })
    local owed = ns.Query.Owed(w:state(), O)
    T.eq(#owed, 1)
    T.eq(owed[1].player, C)
    w:ev(O, "TRADE", { p1 = C, p2 = O, i1 = {}, i2 = { 9 } })
    local S = w:state()
    local c = S.copies[ns.Replay.CopyKey(rid, 9, O, 1)]
    T.ok(c.holder == C and c.de and not c.held, "with the disenchanter, disenchanted")
    T.same(ns.Query.Owed(S, O), {})
end)

T.add("REQ-LOOT-54", "I am the disenchanter: my held copy settles at once", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later", de = O })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 9, player = O, seq = 1, hold = true })
    w:ev(O, "DISENCHANT", { raid = rid, item = 9, player = O })
    local c = w:state().copies[ns.Replay.CopyKey(rid, 9, O, 1)]
    T.ok(c.de and not c.held)
    T.same(ns.Query.Owed(w:state(), O), {})
end)

------------------------------------------------------------------------
-- Several copies of one item, changing the winner (REQ-LOOT-60..69)
------------------------------------------------------------------------
-- A, B and C list item 100; C has received another listed item, so A and B are prio 3 and C is prio 4 (D: no list).
local function copiesWorld(startData)
    local w = T.World()
    T.Roster(w)
    for _, p in ipairs({ A, B, C }) do w:ev(p, "BIS_ADD", { item = 100 }) end
    w:ev(C, "BIS_ADD", { item = 200 })
    local r = w:ev(T.OFFICER, "RAID_START", startData)
    local rid = Id(r.a, r.n)
    w:ev(T.OFFICER, "LOOT_ADD", { raid = rid, item = 200, player = C })
    return w, rid
end

local function roll(kind, allowed, places, sure, rolls)
    local ro = LR.NewRollOff(100, kind, allowed, 0, 30, places, sure)
    for _, e in ipairs(rolls) do T.ok(LR.AddRoll(ro, e[1], e[2], 1, e[3] or 100)) end
    return ro
end

local function names(pending)
    local out = {}
    for i, w in ipairs(pending) do out[i] = w.player end
    return out
end

T.add("REQ-LOOT-60", "decision for several copies: groups that fit get one each, the next group rolls for the rest", function()
    local w = copiesWorld()
    local S = w:state()
    local all = { A, B, C, D }
    local one = LR.Decide(S, 100, all, w.t)
    T.same({ one.allowed, one.sure, one.places }, { { A, B }, {}, 1 })
    local two = LR.Decide(S, 100, all, w.t, 2)
    T.same({ two.allowed, two.sure, two.places }, { { A, B }, { A, B }, 2 })
    T.ok(not LR.NeedsRollOff(two), "two copies, two best-prio players: no roll")
    local four = LR.Decide(S, 100, all, w.t, 4)
    T.same({ four.sure, four.places, four.count }, { { A, B, C }, 3, 4 }, "more copies than candidates")
    local free = LR.Decide(S, 999, all, w.t, 3)
    T.same({ free.kind, free.places }, { "free", 3 })
    T.ok(LR.NeedsRollOff(free))
end)

T.add("REQ-LOOT-60", "a better prio gets a copy without a roll, the next group rolls for the other", function()
    local w = T.World()
    T.Roster(w)
    for _, p in ipairs({ A, B, C }) do w:ev(p, "BIS_ADD", { item = 100 }) end
    for _, p in ipairs({ B, C }) do w:ev(p, "BIS_ADD", { item = 200 }) end
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    for _, p in ipairs({ B, C }) do w:ev(T.OFFICER, "LOOT_ADD", { raid = rid, item = 200, player = p }) end
    local d = LR.Decide(w:state(), 100, { A, B, C }, w.t, 2)
    T.same({ d.sure, d.allowed, d.places }, { { A }, { B, C }, 1 })
    T.ok(LR.NeedsRollOff(d))
    local ro = LR.NewRollOff(100, "prio", d.allowed, 0, 30, d.places, d.sure)
    T.ok(not LR.AddRoll(ro, A, 99, 1, 100), "a sure player doesn't roll")
    LR.AddRoll(ro, B, 20, 1, 100)
    LR.AddRoll(ro, C, 80, 1, 100)
    T.same(LR.Result(ro).winners, { A, C })
end)

T.add("REQ-LOOT-61", "one roll for two copies: highest and second highest win; ties count only for the last copy", function()
    T.same(LR.Result(roll("free", {}, 2, nil, { { A, 50 }, { B, 90 }, { C, 70 } })).winners, { B, C })
    local top = LR.Result(roll("free", {}, 2, nil, { { A, 90 }, { B, 90 }, { C, 70 } }))
    T.same({ top.winners, top.tie }, { { A, B }, false }, "equal rolls that both win are no tie")
    local last = LR.Result(roll("free", {}, 2, nil, { { A, 90 }, { B, 50 }, { C, 50 }, { D, 10 } }))
    T.same({ last.winners, last.tied, last.tie }, { { A }, { B, C }, true })
    local mixed = LR.Result(roll("free", {}, 2, nil, { { A, 99, 99 }, { B, 5 }, { C, 98, 99 } }))
    T.same(mixed.winners, { B, A }, "MS first, then the best OS")
    local os = LR.Result(roll("free", {}, 1, nil, { { A, 50, 99 }, { B, 50 } }))
    T.same({ os.winners, os.tie }, { { B }, false }, "equal MS and OS rolls are no tie")
    T.same(LR.Result(roll("free", {}, 3, nil, { { A, 50 } })).winners, { A }, "fewer rolls than copies")
end)

T.add("REQ-LOOT-62", "ROLL_RESULT with several winners; older events count as one copy; bad data is invalid", function()
    local w, rid = copiesWorld()
    local data = LR.ResultEvent(roll("free", {}, 2, nil, { { A, 50 }, { B, 90 }, { D, 70 } }), rid)
    T.same({ data.winner, data.winners, data.count }, { B, { B, D }, 2 })
    T.ok(w:okay(w:ev(T.OFFICER, "ROLL_RESULT", data)))
    local old = w:ev(T.OFFICER, "ROLL_RESULT", { raid = rid, item = 7, kind = "free", rolls = { { p = A, r = 5 } }, winner = A })
    T.ok(w:okay(old))
    local r = w:state().raids[rid].rolls[2]
    T.same({ r.count, r.winners, r.sure, r.out }, { 1, { A }, {}, {} })
    local function bad(change)
        local d = { raid = rid, item = 7, kind = "free", rolls = { { p = A, r = 5 } }, count = 2, winners = { A } }
        for k, v in pairs(change) do d[k] = v end
        T.eq(w:verdict(w:ev(T.OFFICER, "ROLL_RESULT", d)).invalid, true)
    end
    bad({ winners = { A, B, C } })
    bad({ winners = { A, A } })
    bad({ count = 0 })
    bad({ rolls = {}, winners = {} })
end)

T.add("REQ-LOOT-62", "a win is pending until a copy reaches the winner after the roll-off; each copy settles one win", function()
    local O = T.OFFICER
    local w, rid = raidWorld()
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = A, seq = 1 }) -- before the roll-off: doesn't settle it
    w:ev(O, "ROLL_RESULT", LR.ResultEvent(roll("free", {}, 2, nil, { { A, 90 }, { B, 80 } }), rid))
    T.same(names(ns.Query.PendingWins(w:state(), rid, 100)), { A, B })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = A, seq = 2 })
    T.same(names(ns.Query.PendingWins(w:state(), rid, 100)), { B })
    T.ok(ns.Query.OpenRoll(w:state(), rid, 100), "still open for B")
    w:ev(O, "ROLL_RESULT", LR.ResultEvent(roll("free", {}, 1, nil, { { A, 40 } }), rid))
    T.same(names(ns.Query.PendingWins(w:state(), rid, 100)), { B, A }, "a second win of A is a new one")
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = B, seq = 1 })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = A, seq = 3 })
    T.same(ns.Query.PendingWins(w:state(), rid, 100), {})
    T.eq(ns.Query.OpenRoll(w:state(), rid, 100), nil, "everything handed out")
end)

T.add("REQ-LOOT-60 REQ-LOOT-62", "plan: promised copies are taken off; rolling again replaces the roll-off", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later" })
    for seq = 1, 2 do w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = O, seq = seq, hold = true }) end
    local present = { A, B, C, O }
    local p = LR.Plan(w:state(), rid, 100, 2, present, w.t)
    T.same({ p.free, p.decision.places, p.replaces }, { 2, 2 })
    local e1 = w:ev(O, "ROLL_RESULT", LR.ResultEvent(roll("free", {}, 2, nil, { { A, 90 }, { B, 80 } }), rid))
    p = LR.Plan(w:state(), rid, 100, 2, present, w.t)
    T.same({ p.free, p.replaces, names(p.pending) }, { 0, { Id(e1.a, e1.n) }, { A, B } })
    T.same(LR.Handout(p, 2, "later", O), { { player = A, won = true }, { player = B, won = true } })
    -- a third copy drops: only that one is rolled for, the earlier wins stand
    p = LR.Plan(w:state(), rid, 100, 3, present, w.t)
    T.same({ p.free, p.replaces }, { 1 })
    T.same(LR.Handout(p, 3, "later", O)[3], { player = O, hold = true })
    -- rolled again for both: the first result no longer counts
    local data = LR.ResultEvent(roll("free", {}, 2, nil, { { C, 70 }, { B, 60 } }), rid, { Id(e1.a, e1.n) })
    w:ev(O, "ROLL_RESULT", data)
    T.same(names(ns.Query.PendingWins(w:state(), rid, 100)), { C, B })
    T.eq(#ns.Query.Owed(w:state(), O), 2)
end)

T.add("REQ-LOOT-60", "plan: a player with a pending win doesn't roll for another copy of a listed item", function()
    local w, rid = copiesWorld()
    w:ev(T.OFFICER, "ROLL_RESULT", LR.ResultEvent(roll("prio", { A, B }, 1, nil, { { A, 90 }, { B, 80 } }), rid))
    local p = LR.Plan(w:state(), rid, 100, 2, { A, B, C, D }, w.t)
    T.same({ p.free, p.decision.allowed }, { 1, { B } })
end)

T.add("REQ-LOOT-61 REQ-LOOT-62", "tie for the second copy: re-roll keeps the clear winner, even if they got the item meanwhile", function()
    local O = T.OFFICER
    local w, rid = raidWorld()
    local first = roll("free", {}, 2, nil, { { A, 90 }, { B, 50 }, { C, 50 } })
    local res = LR.Result(first)
    local data = LR.ResultEvent(first, rid)
    T.same({ data.winner, data.winners }, { nil, { A } })
    local e1 = w:ev(O, "ROLL_RESULT", data)
    local id1 = Id(e1.a, e1.n)
    T.eq(ns.Query.OpenRoll(w:state(), rid, 100).id, id1)
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = A, seq = 1 })
    T.ok(ns.Query.OpenRoll(w:state(), rid, 100), "the tie is still open")
    local again = roll("prio", res.tied, first.count - #res.winners, res.winners, { { B, 10 }, { C, 20 } })
    w:ev(O, "ROLL_RESULT", LR.ResultEvent(again, rid, { id1 }))
    local S = w:state()
    T.same(S.raids[rid].rolls[2].winners, { A, C })
    T.ok(S.raids[rid].rolls[1].replacedBy)
    T.same(names(ns.Query.PendingWins(S, rid, 100)), { C })
end)

T.add("REQ-LOOT-63", "no roll needed: the sure players are recorded as winners and owed the copies", function()
    local O = T.OFFICER
    local w, rid = copiesWorld({ mode = "collect" })
    for seq = 1, 2 do w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 100, player = O, seq = seq, how = "roll" }) end
    local p = LR.Plan(w:state(), rid, 100, 2, { A, B, C, O }, w.t)
    T.ok(not LR.NeedsRollOff(p.decision))
    T.ok(w:okay(w:ev(O, "ROLL_RESULT", LR.AwardEvent(p.decision, rid))))
    local owed = ns.Query.Owed(w:state(), O)
    T.same({ owed[1].player, owed[2].player }, { A, B })
    T.eq(LR.AwardEvent(LR.Decide(w:state(), 999, { A }, w.t), rid), nil, "a free item needs a roll")
end)

T.add("REQ-LOOT-64", "ROLL_WINNERS: staff only, known roll-off, not more than copies; rolls stay; Owed follows", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later" })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = O, seq = 1, hold = true })
    local e = w:ev(O, "ROLL_RESULT", LR.ResultEvent(roll("free", {}, 1, nil, { { A, 90 }, { B, 80 } }), rid))
    local id = Id(e.a, e.n)
    local function change(author, d)
        d.raid, d.roll = d.raid or rid, d.roll or id
        return w:verdict(w:ev(author, "ROLL_WINNERS", d))
    end
    T.eq(change(A, { winners = { B } }).reason, "officer only")
    T.eq(change(O, { winners = { B }, raid = "nope" }).reason, "unknown raid")
    T.eq(change(O, { winners = { B }, roll = "nope" }).reason, "unknown roll-off")
    T.eq(change(O, { winners = { A, B } }).reason, "more winners than copies")
    T.eq(change(O, { winners = { A, A } }).invalid, true)
    T.ok(change(O, { winners = { B }, out = { A } }).ok)
    local S = w:state()
    local r = S.raids[rid].rolls[1]
    T.same({ r.winner, r.winners, r.out, r.changedBy, #r.rolls }, { B, { B }, { A }, O, 2 })
    T.eq(ns.Query.Owed(S, O)[1].player, B)
    w:ev(O, "RAID_CLOSE", { raid = rid })
    w:ev(O, "ROLL_WINNERS", { raid = rid, roll = id, winners = { D } }, w.t + 10 * ns.DAY)
    T.eq(ns.Query.Owed(w:state(), O)[1].player, D, "any time, latest wins")
    w:ev(O, "RAID_DELETE", { raid = rid })
    T.eq(change(O, { winners = { B } }).reason, "raid deleted")
end)

T.add("REQ-LOOT-65", "striking a winner: next highest roll moves up, struck players stay out, ties re-roll", function()
    local r = { item = 100, count = 2, rolls = { { p = A, r = 90 }, { p = B, r = 80 }, { p = C, r = 50 }, { p = D, r = 10 } },
        winners = { A, B }, out = {} }
    local winners, out, nxt = LR.Strike(r, A)
    T.same({ winners, out, nxt }, { { B, C }, { A }, C })
    r.winners, r.out = winners, out
    winners, out, nxt = LR.Strike(r, C)
    T.same({ winners, out, nxt }, { { B, D }, { A, C }, D })
    r.winners, r.out = winners, out
    winners, out, nxt = LR.Strike(r, B)
    T.same({ winners, out, nxt or "none" }, { { D }, { A, C, B }, "none" }, "nobody left to move up")
    T.eq(LR.Strike(r, A), nil, "not a winner")
    local tie = { item = 100, count = 1, rolls = { { p = A, r = 90 }, { p = B, r = 50 }, { p = C, r = 50 } }, winners = { A }, out = {} }
    local w2, _, n2, tied = LR.Strike(tie, A)
    T.same({ w2, n2 or "none", tied }, { {}, "none", { B, C } })
    T.same({ tie.winners, tie.out }, { { A }, {} }, "the record itself is untouched")
end)

T.add("REQ-LOOT-65", "making someone the winner: a free place, else the last winner still waiting is replaced", function()
    local r = { item = 100, count = 2, rolls = { { p = A, r = 90 }, { p = B, r = 80 } }, winners = { A, B }, out = { C } }
    T.same({ LR.Pick(r, C, { [A] = true, [B] = true }) }, { { A, C }, {}, B })
    T.same({ LR.Pick(r, D, { [A] = true }) }, { { B, D }, { C }, A }, "B has the item already")
    T.eq(LR.Pick(r, A), nil, "already a winner")
    r.winners = { A }
    T.same({ LR.Pick(r, D, {}) }, { { A, D }, { C } }, "a free place replaces nobody")
end)

T.add("REQ-LOOT-40 REQ-LOOT-62", "the same player can be owed two copies from two roll-offs", function()
    local O = T.OFFICER
    local w, rid = raidWorld({ ml = "later" })
    for seq = 1, 2 do
        w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 100, player = O, seq = seq, hold = true })
        rollResult(w, rid, 100, A)
    end
    T.eq(#ns.Query.OwedTo(w:state(), O, A), 2)
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 100 } })
    T.eq(#ns.Query.OwedTo(w:state(), O, A), 1)
end)
