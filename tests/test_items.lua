local _, ns = ...
local T, Q, Id = ns.T, ns.Query, ns.Log.Id

local A, B, C = "Anna Alpha", "Bert Beta", "Carl Gamma"

local function raid(w)
    T.Roster(w)
    local r = w:ev(T.OFFICER, "RAID_START")
    return Id(r.a, r.n)
end

local function copies(s)
    return ns.U.Count(s.copies)
end

T.add("REQ-ITEM-01 REQ-ITEM-02", "several reporters create one copy", function()
    local w = T.World()
    local rid = raid(w)
    w:ev(A, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    w:ev(B, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    T.eq(copies(w:state()), 1)
    w:ev(B, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 2 })
    T.eq(copies(w:state()), 2)
end)

T.add("REQ-ITEM-03", "assignment merges with the receive and needs staff", function()
    local w = T.World()
    local rid = raid(w)
    w:ev(A, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    T.eq(w:verdict(w:ev(B, "LOOT_ASSIGN", { raid = rid, item = 5, player = B, seq = 1 })).reason, "officer only")
    w:ev(T.OFFICER, "LOOT_ASSIGN", { raid = rid, item = 5, player = A, seq = 1 })
    local s = w:state()
    T.eq(copies(s), 1)
    T.eq(s.copies[ns.Replay.CopyKey(rid, 5, A, 1)].assignedBy, T.OFFICER)
end)

T.add("REQ-ITEM-04", "loot for unknown raids or outside raid time is denied", function()
    local w = T.World()
    local rid = raid(w)
    T.eq(w:verdict(w:ev(A, "LOOT_RECEIVE", { raid = "x#1", item = 5, player = A, seq = 1 })).reason, "unknown raid")
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    local late = w:ev(A, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 }, w.t + 2 * 3600)
    T.eq(w:verdict(late).reason, "outside raid time")
end)

T.add("REQ-ITEM-05 REQ-ITEM-06", "trade parties only, p1 < p2", function()
    local w = T.World()
    raid(w)
    T.eq(w:verdict(w:ev(C, "TRADE", { p1 = A, p2 = B, i1 = { 5 }, i2 = {} })).reason, "not a trade party")
    T.eq(w:verdict(w:ev(A, "TRADE", { p1 = B, p2 = A, i1 = { 5 }, i2 = {} })).invalid, true)
    T.eq(w:verdict(w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = {}, i2 = {} })).invalid, true)
end)

T.add("REQ-ITEM-07 REQ-ITEM-08", "both sides report: one move; untracked items ignored", function()
    local w = T.World()
    local rid = raid(w)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 2 })
    w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 5, 77 }, i2 = {} })
    local dup = w:ev(B, "TRADE", { p1 = A, p2 = B, i1 = { 77, 5 }, i2 = {} }, w.t + 30)
    T.ok(w:verdict(dup).note:find("duplicate"), "paired")
    local s = w:state()
    T.eq(#Q.Holdings(s, A), 1); T.eq(#Q.Holdings(s, B), 1)
    -- same trade again much later is a new trade
    w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 5 }, i2 = {} }, w.t + 600)
    s = w:state()
    T.eq(#Q.Holdings(s, A), 0); T.eq(#Q.Holdings(s, B), 2)
end)

T.add("REQ-ITEM-09", "copies are followed outside raids", function()
    local w = T.World()
    local rid = raid(w)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 5 }, i2 = {} }, w.t + 5 * ns.DAY)
    w:ev(C, "TRADE", { p1 = B, p2 = C, i1 = { 5 }, i2 = {} }, w.t + 5 * ns.DAY)
    T.eq(#Q.Holdings(w:state(), C), 1)
end)

T.add("REQ-ITEM-10 REQ-ITEM-11 REQ-ITEM-12", "received count follows trades", function()
    local w = T.World()
    T.Roster(w)
    w:ev(A, "BIS_ADD", { item = 5 })
    w:ev(B, "BIS_ADD", { item = 5 })
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    local s = w:state()
    T.eq(Q.ReceivedCount(s, A), 1); T.eq(Q.ReceivedCount(s, B), 0)
    w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 5 }, i2 = {} })
    s = w:state()
    T.eq(Q.ReceivedCount(s, A), 0); T.eq(Q.ReceivedCount(s, B), 1)
    T.eq(Q.Received(s, A, 5), false)
    local prio = ns.Prio.ForItem(s, 5, { A, B }, w.t)
    T.eq(#prio.candidates, 1); T.eq(prio.candidates[1].player, A)
end)

T.add("REQ-ITEM-11", "item held before listing counts once listed", function()
    local w = T.World()
    local rid = raid(w)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 9, player = A, seq = 1 })
    T.eq(Q.ReceivedCount(w:state(), A), 0)
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    w:ev(A, "BIS_ADD", { item = 9 })
    T.eq(Q.ReceivedCount(w:state(), A), 1)
end)

T.add("REQ-ITEM-14", "two copies count once", function()
    local w = T.World()
    T.Roster(w)
    w:ev(A, "BIS_ADD", { item = 5 })
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 2 })
    T.eq(Q.ReceivedCount(w:state(), A), 1)
end)

T.add("REQ-ITEM-13", "new phase: counts reset, lists empty, not during a raid", function()
    local w = T.World()
    T.Roster(w)
    w:ev(A, "BIS_ADD", { item = 5 })
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 })
    T.eq(w:verdict(w:ev(T.OFFICER, "PHASE_START", { name = "P2" })).reason, "raid running")
    w:ev(T.OFFICER, "RAID_CLOSE", { raid = rid })
    T.eq(w:okay(w:ev(A, "PHASE_START", { name = "P2" })), false)
    T.eq(w:okay(w:ev(T.OFFICER, "PHASE_START", { name = "P2" })), true)
    w:ev(A, "BIS_ADD", { item = 5 })
    local s = w:state()
    T.eq(Q.Received(s, A, 5), false)
    T.eq(Q.ReceivedCount(s, A), 0)
    T.eq(s.phase.n, 1)
end)

-- Roster with the officer as a member, item 5 on the given lists, then a running raid.
local function heldWorld(listers)
    local w = T.World()
    T.Roster(w)
    w:ev(T.OFFICER, "MEMBER_ADD", { players = { T.OFFICER } })
    for _, p in ipairs(listers) do w:ev(p, "BIS_ADD", { item = 5 }) end
    local r = w:ev(T.OFFICER, "RAID_START", { ml = "later" })
    return w, Id(r.a, r.n)
end

T.add("REQ-ITEM-19 REQ-ITEM-10", "a held copy counts as received for nobody; its holder stays a candidate", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ A, B, O })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1, hold = true })
    w:ev(A, "LOOT_RECEIVE", { raid = rid, item = 5, player = O, seq = 1 }) -- another client's report merges
    local S = w:state()
    local c = S.copies[ns.Replay.CopyKey(rid, 5, O, 1)]
    T.ok(c.held and c.holder == O, "held by the master looter")
    T.ok(not Q.Received(S, O, 5))
    T.eq(Q.ReceivedCount(S, O), 0)
    local cands = ns.Prio.ForItem(S, 5, { A, B, O }, w.t).candidates
    T.eq(#cands, 3, "the master looter is still a candidate")
end)

T.add("REQ-ITEM-19 REQ-ITEM-08", "a trade ends the hold; held copies are traded first", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ A })
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 5, player = O, seq = 1 })                  -- O's own
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 2, hold = true })      -- held
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 5 } })
    local S = w:state()
    local held = S.copies[ns.Replay.CopyKey(rid, 5, O, 2)]
    local own = S.copies[ns.Replay.CopyKey(rid, 5, O, 1)]
    T.eq(held.holder, A, "the held copy moved")
    T.ok(not held.held, "hold ended")
    T.eq(own.holder, O, "O's own copy stays")
    T.ok(Q.Received(S, A, 5))
    T.eq(Q.ReceivedCount(S, A), 1)
end)

T.add("REQ-ITEM-19 REQ-ITEM-17", "LOOT_FIX ends the hold (keep); a late hold after a trade changes nothing", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ O })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1, hold = true })
    local key = ns.Replay.CopyKey(rid, 5, O, 1)
    T.ok(w:okay(w:ev(O, "LOOT_FIX", { key = key, player = O })))
    local S = w:state()
    T.ok(not S.copies[key].held, "kept: no longer held")
    T.ok(Q.Received(S, O, 5))
    -- a hold that sorts after a trade of the same copy is ignored
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 6, player = O, seq = 1 })
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 6 } })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 6, player = O, seq = 1, hold = true })
    local c6 = w:state().copies[ns.Replay.CopyKey(rid, 6, O, 1)]
    T.eq(c6.holder, A)
    T.ok(not c6.held)
end)

T.add("REQ-ITEM-20 REQ-LOOT-28", "LOOT_HOLD marks an item I already hold as held", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ O })
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1 }) -- given to myself the plain way
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 7, player = A, seq = 1 })
    local key, other = ns.Replay.CopyKey(rid, 5, O, 1), ns.Replay.CopyKey(rid, 7, A, 1)
    T.ok(Q.Received(w:state(), O, 5))
    T.eq(w:verdict(w:ev(A, "LOOT_HOLD", { key = key })).reason, "officer only")
    T.eq(w:verdict(w:ev(O, "LOOT_HOLD", { key = other })).reason, "own items only")
    T.eq(w:verdict(w:ev(O, "LOOT_HOLD", { key = "nope" })).reason, "unknown item copy")
    T.ok(w:okay(w:ev(O, "LOOT_HOLD", { key = key })))
    T.eq(w:verdict(w:ev(O, "LOOT_HOLD", { key = key })).reason, "already held")
    local S = w:state()
    T.ok(S.copies[key].held and not Q.Received(S, O, 5), "held: counts for nobody")
    T.eq(#Q.Held(S, O), 1)
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 5 } })
    T.ok(not w:state().copies[key].held, "the trade ends the hold")
end)

T.add("REQ-ITEM-22", "a copy's history: drop, hold, trade, correction, disenchant", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ A })
    w:ev(B, "LOOT_RECEIVE", { raid = rid, item = 5, player = O, seq = 1 })               -- reported first ...
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 5, player = O, seq = 1, hold = true })   -- ... then the assignment
    w:ev(O, "TRADE", { p1 = A, p2 = O, i1 = {}, i2 = { 5 } })
    local key = ns.Replay.CopyKey(rid, 5, O, 1)
    w:ev(O, "LOOT_FIX", { key = key, player = B })
    w:ev(O, "DISENCHANT", { raid = rid, item = 5, player = B })
    local h = w:state().copies[key].history
    local kinds = {}
    for i, e in ipairs(h) do kinds[i] = e.k end
    T.same(kinds, { "drop", "hold", "trade", "fix", "de" })
    T.eq(h[1].how, "master")
    T.eq(h[1].p, O)
    T.eq(h[1].by, O)
    T.same({ h[3].from, h[3].p }, { O, A })
    T.same({ h[4].p, h[4].by }, { B, O })
    T.eq(h[5].p, B)
    -- a group-loot roll and a manual add
    w:ev(A, "LOOT_RECEIVE", { raid = rid, item = 6, player = A, seq = 1, how = "roll" })
    T.eq(w:state().copies[ns.Replay.CopyKey(rid, 6, A, 1)].history[1].how, "roll")
    w:ev(O, "LOOT_ADD", { raid = rid, item = 7, player = A })
    local add = w:state().copies[ns.Replay.CopyKey(rid, 7, A, 1)].history[1]
    T.same({ add.how, add.by }, { "manual", O })
end)

T.add("REQ-ITEM-23 REQ-UI-27", "repeated reports of a drop count once and share a row in the log", function()
    local w = T.World()
    T.Roster(w)
    local raid = Id(T.OFFICER, 1)
    w:ev(T.OFFICER, "RAID_START")
    local d = { raid = raid, item = 10, player = "Anna Alpha", seq = 1 }
    local e1 = w:ev("Anna Alpha", "LOOT_RECEIVE", d)
    local e2 = w:ev(T.OFFICER, "LOOT_RECEIVE", d)
    local e3 = w:ev(T.OWNER, "LOOT_RECEIVE", d)
    T.eq(w:verdict(e1).dup, nil)
    T.eq(w:verdict(e2).dup, ns.Log.IdOf(e1)); T.eq(w:verdict(e3).dup, ns.Log.IdOf(e1))
    d.seq = 2
    T.eq(w:verdict(w:ev(T.OFFICER, "LOOT_RECEIVE", d)).dup, nil, "a second copy is its own drop")
    local sorted, verdicts = w.log:Sorted(), w:state().verdicts
    T.eq(#Q.LogRows(sorted, verdicts, true), #sorted)
    local rows = Q.LogRows(sorted, verdicts)
    T.eq(#rows, #sorted - 2)
    T.eq(rows[#rows - 1].ev, e1); T.eq(#rows[#rows - 1].also, 2)
end)

T.add("REQ-ITEM-23", "reporting order: receiver, then staff one after the other", function()
    local staff = { "Olga Owner", "Otto Officer" }
    T.eq(Q.ReportDelay(staff, "Anna Alpha", "Anna Alpha"), 1)
    T.eq(Q.ReportDelay(staff, "Otto Officer", "Otto Officer"), 1)
    T.eq(Q.ReportDelay(staff, "Olga Owner", "Anna Alpha"), 2)
    T.eq(Q.ReportDelay(staff, "Otto Officer", "Anna Alpha"), 3)
end)

T.add("REQ-ITEM-24", "the second party sees that a trade is recorded", function()
    local w = T.World()
    T.Roster(w)
    local d = { p1 = "Anna Alpha", p2 = "Bert Beta", i1 = { 10 }, i2 = {} }
    T.eq(Q.TradeKnown(w:state(), d, "Bert Beta", w.t), false)
    w:ev("Anna Alpha", "TRADE", d)
    T.eq(Q.TradeKnown(w:state(), d, "Bert Beta", w.t - 2), true)
    T.eq(Q.TradeKnown(w:state(), d, "Anna Alpha", w.t), false, "my own event doesn't count")
    T.eq(Q.TradeKnown(w:state(), d, "Bert Beta", w.t + 60), false, "an earlier trade")
    T.eq(Q.TradeKnown(w:state(), { p1 = "Anna Alpha", p2 = "Bert Beta", i1 = { 11 }, i2 = {} }, "Bert Beta", w.t), false)
end)

T.add("REQ-ITEM-25", "items outside the prio: unlisted ones and further copies, with the time received", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ A })
    local function others(p)
        local out = {}
        for i, e in ipairs(Q.OtherItems(w:state(), p)) do out[i] = e.item end
        return out
    end
    local start = w.t
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 1 }) -- on the list: prio
    T.same(others(A), {})
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 5, player = A, seq = 2 }) -- a second one isn't
    local e7 = w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 7, player = A, seq = 1 })
    T.same(others(A), { 7, 5 }, "newest first")
    T.eq(Q.OtherItems(w:state(), A)[1].t, e7.t)
    T.eq(Q.ReceivedCount(w:state(), A), 1, "the received count is unchanged")
    -- a trade moves it and sets the time
    local tr = w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 7 }, i2 = {} }, w.t + 600)
    T.same(others(A), { 5 }); T.same(others(B), { 7 })
    T.eq(Q.OtherItems(w:state(), B)[1].t, tr.t)
    -- held and disenchanted copies count for nobody
    w:ev(O, "LOOT_ASSIGN", { raid = rid, item = 8, player = O, seq = 1, hold = true })
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 9, player = C, seq = 1 })
    w:ev(O, "DISENCHANT", { raid = rid, item = 9, player = C })
    T.same(others(O), {}); T.same(others(C), {})
    -- added afterwards: the raid's start
    w:ev(O, "RAID_CLOSE", { raid = rid })
    w:ev(O, "LOOT_ADD", { raid = rid, item = 11, player = C }, w.t + ns.DAY)
    T.eq(Q.OtherItems(w:state(), C)[1].t, start)
    -- a deleted raid doesn't count, a new phase starts again
    w:ev(O, "RAID_DELETE", { raid = rid })
    T.same(others(B), {})
    w:ev(O, "RAID_RESTORE", { raid = rid })
    T.same(others(B), { 7 })
    w:ev(O, "PHASE_START", {})
    T.same(others(B), {})
end)

T.add("REQ-ITEM-25", "loot a collecting officer still hands out is not theirs", function()
    local O = T.OFFICER
    local w = T.World()
    T.Roster(w)
    local r = w:ev(O, "RAID_START", { mode = "collect" })
    local rid = Id(r.a, r.n)
    w:ev(O, "LOOT_RECEIVE", { raid = rid, item = 7, player = O, seq = 1 })
    T.eq(#Q.OtherItems(w:state(), O), 0)
    w:ev(O, "LOOT_FIX", { key = ns.Replay.CopyKey(rid, 7, O, 1), player = O }) -- "Keep"
    T.eq(#Q.OtherItems(w:state(), O), 1)
end)

T.add("REQ-ITEM-26 REQ-ITEM-27 REQ-ITEM-28", "officers ignore, remove and add items outside the prio", function()
    local O = T.OFFICER
    local w, rid = heldWorld({ A })
    local function others(p)
        local out, off = {}, {}
        local a, b = Q.OtherItems(w:state(), p)
        for i, e in ipairs(a) do out[i] = e.item end
        for i, e in ipairs(b) do off[i] = e.item end
        return out, off
    end
    local function key(item, p) return ns.Replay.CopyKey(rid, item, p, 1) end
    for _, item in ipairs({ 5, 7, 8 }) do w:ev(O, "LOOT_RECEIVE", { raid = rid, item = item, player = A, seq = 1 }) end
    T.same(others(A), { 8, 7 })
    -- ignore: for everyone, not for the received count, undone by the latest event
    T.eq(w:verdict(w:ev(A, "OTHER_IGNORE", { item = 7, ignored = true })).reason, "officer only")
    T.eq(w:verdict(w:ev(O, "OTHER_IGNORE", { item = 7 })).invalid, true)
    w:ev(O, "OTHER_IGNORE", { item = 7, ignored = true })
    w:ev(O, "OTHER_IGNORE", { item = 5, ignored = true })
    T.same(others(A), { 8 })
    T.same(Q.IgnoredItems(w:state()), { 5, 7 })
    -- the ignored entries are listed only for the player who received them
    local _, _, ign = Q.OtherItems(w:state(), A)
    T.eq(#ign, 1); T.eq(ign[1].item, 7); T.eq(ign[1].key, key(7, A))
    T.eq(#select(3, Q.OtherItems(w:state(), B)), 0)
    T.eq(Q.ReceivedCount(w:state(), A), 1)
    T.eq(w:verdict(w:ev(O, "OTHER_ADD", { player = B, item = 7 })).reason, "item ignored")
    w:ev(O, "OTHER_IGNORE", { item = 7, ignored = false })
    T.same(others(A), { 8, 7 })
    -- remove one entry and put it back
    T.eq(w:verdict(w:ev(A, "OTHER_REMOVE", { key = key(8, A), player = A, removed = true })).reason, "officer only")
    T.eq(w:verdict(w:ev(O, "OTHER_REMOVE", { key = "nope", player = A, removed = true })).reason, "unknown item copy")
    T.eq(w:verdict(w:ev(O, "OTHER_REMOVE", { key = key(8, A), player = B, removed = true })).reason, "not this player's item")
    w:ev(O, "OTHER_REMOVE", { key = key(8, A), player = A, removed = true })
    local on, off = others(A)
    T.same(on, { 7 }); T.same(off, { 8 })
    T.eq(#Q.Holdings(w:state(), A), 3, "the loot itself stays")
    w:ev(O, "OTHER_REMOVE", { key = key(8, A), player = A, removed = false })
    T.same(others(A), { 8, 7 })
    -- a removed item that is traded counts for the new owner
    w:ev(O, "OTHER_REMOVE", { key = key(8, A), player = A, removed = true })
    w:ev(A, "TRADE", { p1 = A, p2 = B, i1 = { 8 }, i2 = {} })
    T.same(others(B), { 8 })
    -- add by hand, also an item on the list; no received count
    T.eq(w:verdict(w:ev(A, "OTHER_ADD", { player = C, item = 9 })).reason, "officer only")
    local e = w:ev(O, "OTHER_ADD", { player = C, item = 9 })
    T.eq(Q.OtherItems(w:state(), C)[1].by, O)
    T.eq(Q.OtherItems(w:state(), C)[1].t, e.t)
    w:ev(O, "OTHER_REMOVE", { key = ns.Log.IdOf(e), player = C, removed = true })
    on, off = others(C)
    T.same(on, {}); T.same(off, { 9 })
    w:ev(O, "OTHER_ADD", { player = A, item = 5 }) -- ignored above
    w:ev(O, "OTHER_IGNORE", { item = 5, ignored = false })
    w:ev(O, "OTHER_ADD", { player = A, item = 5 })
    T.same(others(A), { 5, 7 })
    T.eq(Q.ReceivedCount(w:state(), A), 1)
    -- a new phase clears the entries but keeps the ignored items
    w:ev(O, "OTHER_IGNORE", { item = 7, ignored = true })
    w:ev(O, "RAID_CLOSE", { raid = rid })
    w:ev(O, "PHASE_START", {})
    T.same(others(A), {}); T.same(Q.IgnoredItems(w:state()), { 7 })
end)
