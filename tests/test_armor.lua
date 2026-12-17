-- Armor class rule (specs/prio.md, REQ-PRIO-14..16; REQ-LOOT-58).
local _, ns = ...
local T, Id, Armor, Prio, LR = ns.T, ns.Log.Id, ns.Armor, ns.Prio, ns.LootRules

local A, B, C, D = "Anna Alpha", "Bert Beta", "Carl Gamma", "Dora Delta"
local ITEM = 100

-- Everyone in `listed` has ITEM on the list; `received` (name -> n) = other BiS items received, so prio = 1 + n.
-- Returns the state and the time, with a raid running that all test members attend.
local function world(listed, received, armorRule)
    local w = T.World()
    T.Roster(w, { armorRule = armorRule or 1 })
    for _, p in ipairs(listed) do
        w:ev(p, "BIS_ADD", { item = ITEM })
        for i = 1, received and received[p] or 0 do w:ev(p, "BIS_ADD", { item = 200 + i }) end
    end
    local r = w:ev(T.OFFICER, "RAID_START")
    local rid = Id(r.a, r.n)
    w:ev(T.OFFICER, "ATTEND", { raid = rid, players = T.MEMBERS })
    for _, p in ipairs(listed) do
        for i = 1, received and received[p] or 0 do
            w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = 200 + i, player = p, seq = 1 })
        end
    end
    return w:state(), w.t, w, rid
end

local function classes(map) return function(name) return map[name] end end

local function names(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = c.player end
    return out
end

T.add("REQ-PRIO-14", "armor class of every player class", function()
    local want = {
        WARRIOR = Armor.PLATE, PALADIN = Armor.PLATE, HUNTER = Armor.MAIL, SHAMAN = Armor.MAIL,
        ROGUE = Armor.LEATHER, DRUID = Armor.LEATHER, PRIEST = Armor.CLOTH, MAGE = Armor.CLOTH, WARLOCK = Armor.CLOTH,
    }
    for class, armor in pairs(want) do T.eq(Armor.OfClass(class), armor, class) end
    T.eq(Armor.OfClass(nil), nil)
    T.eq(Armor.OfClass("BARD"), nil)
end)

T.add("REQ-PRIO-14", "armor class of items; cloaks, weapons and the rest are exempt", function()
    T.eq(Armor.OfItem(4, 1, "INVTYPE_ROBE"), Armor.CLOTH)
    T.eq(Armor.OfItem(4, 2, "INVTYPE_HAND"), Armor.LEATHER)
    T.eq(Armor.OfItem(4, 3, "INVTYPE_LEGS"), Armor.MAIL)
    T.eq(Armor.OfItem(4, 4, "INVTYPE_CHEST"), Armor.PLATE)
    for _, slot in ipairs({ "HEAD", "SHOULDER", "CHEST", "ROBE", "WAIST", "LEGS", "FEET", "WRIST", "HAND" }) do
        T.eq(Armor.OfItem(4, 4, "INVTYPE_" .. slot), Armor.PLATE, slot)
    end
    T.eq(Armor.OfItem(4, 1, "INVTYPE_CLOAK"), nil, "cloak")
    T.eq(Armor.OfItem(2, 1, "INVTYPE_2HWEAPON"), nil, "weapon (subclass 1 is an axe, not cloth)")
    T.eq(Armor.OfItem(2, 4, "INVTYPE_WEAPON"), nil, "mace")
    T.eq(Armor.OfItem(4, 6, "INVTYPE_SHIELD"), nil, "shield")
    T.eq(Armor.OfItem(4, 0, "INVTYPE_HOLDABLE"), nil, "off-hand")
    T.eq(Armor.OfItem(4, 0, "INVTYPE_FINGER"), nil, "ring")
    T.eq(Armor.OfItem(4, 0, "INVTYPE_NECK"), nil, "neck")
    T.eq(Armor.OfItem(4, 0, "INVTYPE_TRINKET"), nil, "trinket")
    T.eq(Armor.OfItem(4, 8, "INVTYPE_RELIC"), nil, "relic")
    T.eq(Armor.OfItem(4, 1, "INVTYPE_BODY"), nil, "shirt")
    T.eq(Armor.OfItem(4, 1, "INVTYPE_TABARD"), nil, "tabard")
end)

T.add("REQ-PRIO-14", "unknown item type: nothing guessed", function()
    T.eq(Armor.OfItem(nil, nil, nil), nil)
    T.eq(Armor.OfItem(4, 1, nil), nil, "could be a cloak")
    T.eq(Armor.OfItem(4, nil, "INVTYPE_CHEST"), nil)
end)

T.add("REQ-PRIO-15", "conflict in each armor class: matching and lower-class candidates", function()
    local S, now = world({ A, B }, { [A] = 1 })
    for _, c in ipairs({
        { Armor.CLOTH, "MAGE", "WARRIOR" }, { Armor.LEATHER, "ROGUE", "PALADIN" },
        { Armor.MAIL, "SHAMAN", "WARRIOR" }, { Armor.PLATE, "PALADIN", "HUNTER" },
    }) do
        local k = Armor.ForItem(S, ITEM, { A, B }, now, c[1], classes({ [A] = c[2], [B] = c[3] }))
        T.ok(k, "conflict for " .. c[2])
        T.eq(k.armor, c[1])
        T.eq(#k.match, 1); T.eq(#k.other, 1)
        T.eq(k.match[1].player, A); T.eq(k.match[1].prio, 2); T.eq(k.match[1].armor, c[1])
        T.eq(k.other[1].player, B); T.eq(k.other[1].prio, 1); T.eq(k.other[1].armor, Armor.OfClass(c[3]))
        T.eq(k.fit[A], true); T.eq(k.fit[B], false)
    end
end)

T.add("REQ-PRIO-15", "only matching or only non-matching candidates: no conflict", function()
    local S, now = world({ A, B })
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, classes({ [A] = "WARRIOR", [B] = "ROGUE" })), nil)
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, classes({ [A] = "MAGE", [B] = "PRIEST" })), nil)
    T.eq(Armor.ForItem(S, 999, { A, B }, now, Armor.CLOTH, classes({ [A] = "MAGE", [B] = "WARRIOR" })), nil, "on no list")
end)

T.add("REQ-PRIO-15", "several matching candidates, in candidate order", function()
    local S, now = world({ A, B, C, D }, { [A] = 2, [C] = 1 })
    local k = Armor.ForItem(S, ITEM, { A, B, C, D }, now, Armor.CLOTH,
        classes({ [A] = "MAGE", [B] = "WARRIOR", [C] = "PRIEST", [D] = "ROGUE" }))
    T.same(names(k.match), { C, A })
    T.same(names(k.other), { B, D })
end)

T.add("REQ-PRIO-14 REQ-PRIO-15", "cloak, weapon and unknown item type: no conflict", function()
    local S, now = world({ A, B })
    local who = classes({ [A] = "MAGE", [B] = "WARRIOR" })
    T.ok(Armor.ForItem(S, ITEM, { A, B }, now, Armor.OfItem(4, 1, "INVTYPE_CHEST"), who), "robe: conflict")
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.OfItem(4, 1, "INVTYPE_CLOAK"), who), nil)
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.OfItem(2, 15, "INVTYPE_WEAPON"), who), nil)
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.OfItem(nil), who), nil)
end)

T.add("REQ-PRIO-14 REQ-PRIO-15", "unknown class is neither match nor mismatch", function()
    local S, now = world({ A, B, C })
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, classes({ [A] = "MAGE" })), nil)
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, classes({ [B] = "WARRIOR" })), nil)
    local k = Armor.ForItem(S, ITEM, { A, B, C }, now, Armor.CLOTH, classes({ [A] = "MAGE", [B] = "WARRIOR" }))
    T.same(names(k.match), { A }); T.same(names(k.other), { B })
    T.eq(k.fit[C], nil)
end)

T.add("REQ-PRIO-15", "a matching player who is absent or has received the item doesn't count", function()
    local S, now, w, rid = world({ A, B })
    local who = classes({ [A] = "MAGE", [B] = "WARRIOR" })
    T.ok(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, who))
    T.eq(Armor.ForItem(S, ITEM, { B }, now, Armor.CLOTH, who), nil, "absent")
    w:ev(T.OFFICER, "LOOT_RECEIVE", { raid = rid, item = ITEM, player = A, seq = 1 })
    T.eq(Armor.ForItem(w:state(), ITEM, { A, B }, w.t, Armor.CLOTH, who), nil, "received")
end)

T.add("REQ-PRIO-15 REQ-ROLE-08", "armorRule: off by default, 0 or 1, officers only", function()
    T.eq(ns.Rules.DefaultSettings().armorRule, 0)
    T.ok(ns.Rules.ValidSetting("armorRule", 0)); T.ok(ns.Rules.ValidSetting("armorRule", 1))
    T.eq(ns.Rules.ValidSetting("armorRule", 2), false)
    T.eq(ns.Rules.ValidSetting("armorRule", true), false)
    local S, now, w = world({ A, B }, nil, 0)
    local who = classes({ [A] = "MAGE", [B] = "WARRIOR" })
    T.eq(Armor.ForItem(S, ITEM, { A, B }, now, Armor.CLOTH, who), nil, "off")
    T.eq(w:verdict(w:ev(A, "SETTING", { key = "armorRule", value = 1 })).reason, "officer only")
    T.ok(w:okay(w:ev(T.OFFICER, "SETTING", { key = "armorRule", value = 1 })))
    T.ok(Armor.ForItem(w:state(), ITEM, { A, B }, w.t, Armor.CLOTH, who), "on")
end)

T.add("REQ-PRIO-16", "prio numbers, order, tie groups and decision are the same with the rule on", function()
    local received = { [A] = 2 }
    local on, now1 = world({ A, B, C }, received, 1)
    local off, now2 = world({ A, B, C }, received, 0)
    local who = classes({ [A] = "MAGE", [B] = "WARRIOR", [C] = "ROGUE" })
    T.ok(Armor.ForItem(on, ITEM, { A, B, C }, now1, Armor.CLOTH, who), "there is a conflict")
    local p = Prio.ForItem(on, ITEM, { A, B, C }, now1)
    T.same(names(p.candidates), { B, C, A })
    T.same(p, Prio.ForItem(off, ITEM, { A, B, C }, now2))
    local d = LR.Decide(on, ITEM, { A, B, C }, now1)
    T.same(d, LR.Decide(off, ITEM, { A, B, C }, now2))
    T.same(d.allowed, { B, C })
end)

T.add("REQ-LOOT-57 REQ-LOOT-58", "asking before Give, and what Distribute all may hand out", function()
    local S, now = world({ A, B, C })
    local k = Armor.ForItem(S, ITEM, { A, B, C }, now, Armor.CLOTH, classes({ [A] = "MAGE", [B] = "WARRIOR" }))
    T.eq(Armor.IsMismatch(k, B), true)
    T.eq(Armor.IsMismatch(k, A), false)
    T.eq(Armor.IsMismatch(k, C), false, "unknown class: no question")
    T.eq(Armor.IsMismatch(nil, B), false, "no conflict")
    T.eq(Armor.MayDistribute(k, A), true)
    T.eq(Armor.MayDistribute(k, B), false)
    T.eq(Armor.MayDistribute(k, C), false, "unknown class: the officer decides")
    T.eq(Armor.MayDistribute(k, T.OFFICER), false, "held by a master looter who is no candidate")
    T.eq(Armor.MayDistribute(nil, B), true, "no conflict")
end)

T.add("REQ-LOOT-69", "no conflict when the copies suffice for matching and non-matching candidates", function()
    local conflict = { match = { { player = "Anna Alpha" }, { player = "Dora Delta" } }, other = { { player = "Bert Beta" } }, fit = {} }
    local function among(...)
        local set = {}
        for _, p in ipairs({ ... }) do set[p] = true end
        return function(p) return set[p] == true end
    end
    T.ok(not ns.Armor.Settled(conflict, among("Anna Alpha", "Bert Beta")))
    T.ok(not ns.Armor.Settled(conflict, among("Anna Alpha", "Dora Delta")), "both copies to matching players: still warned")
    T.ok(ns.Armor.Settled(conflict, among("Anna Alpha", "Dora Delta", "Bert Beta")))
end)
