-- Loot tab (REQ-UI-04, REQ-LOOT-21): prio for an item, roll-offs with roll requests, master loot.
-- Roll-offs and announcements only while a raid runs (specs/loot.md); otherwise a prio lookup.
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI, LR = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI, ns.LootRules -- Store: the view (REQ-UI-31)

local view = { item = nil, slot = nil, copy = nil, ro = nil, owed = {} } -- copy: a held copy picked from the strip (REQ-LOOT-26)
local conflict -- armor class conflict of the shown item, or nil (REQ-UI-25)

local COLS = {
    { key = "COL_PRIO", x = 6 }, { key = "COL_PLAYER", x = 44 }, { key = "COL_ATTENDANCE", x = 206 },
    { key = "COL_TIER", x = 288 }, { key = "COL_RECEIVED", x = 328 }, { key = "COL_OTHER", x = 390 }, -- REQ-UI-28
    { key = "COL_PENALTY", x = 436 }, { key = "COL_ROLL", x = 464 },
}

-- Open the tab on an item (from the loot panel, REQ-LOOT-20).
ns.LootTab = {}
function ns.LootTab.Show(item, slot)
    view.item, view.slot, view.copy = item, slot, nil
    UI.Show("loot")
end

-- The prio decision to show: for all copies there are to hand out (REQ-LOOT-60), one without a raid.
local function decision(plan)
    if not view.item then return nil end
    return LR.Decide(Store.State(), view.item, Store.Present(), Env.Now(), plan and plan.copies)
end

-- While viewing, the tab is only a prio lookup over the whole roster (REQ-UI-31).
local function active() return not Store.Viewing() and Store.State().activeRaid ~= nil end

-- The copy picked from the strip while I still hold it to hand out, else the next one of that item (the picked one
-- may have been traded already).
local function myCopy()
    local S, me = Store.State(), Env.Me()
    local c = view.copy and S.copies[view.copy]
    if not c then return nil end
    for _, x in ipairs(Q.ToHandOut(S, me, c.raid, c.item)) do
        if x.key == c.key then return x end
    end
    return Q.ToHandOut(S, me, c.raid, c.item)[1]
end

-- That copy, if it is held for a roll-off (REQ-LOOT-26).
local function heldCopy()
    local c = myCopy()
    return c and c.held and c or nil
end

-- "Keep": a held copy, or a collected one I won myself.
local function keepCopy()
    local c = myCopy()
    if not c or c.held then return c end
    for _, w in ipairs(Q.PendingWins(Store.State(), c.raid, c.item)) do
        if w.player == Env.Me() then return c end
    end
    return nil
end

-- REQ-LOOT-41: the winner I owe the selected item to (the picked copy first, else any copy of the item).
local function owedFor()
    if not view.item then return nil end
    local any
    for _, o in ipairs(Q.Owed(Store.State(), Env.Me())) do
        if view.copy and o.key == view.copy then return o end
        if o.item == view.item and not any then any = o end
    end
    return any
end

-- Who gets the copies in the loot window now (REQ-LOOT-67); empty without a raid or an open slot.
local function handout(plan)
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if not (raid and plan) then return {} end
    return LR.Handout(plan, #ns.Loot.SlotsOf(plan.item), raid.ml, Env.Me())
end

-- REQ-LOOT-25: under "later", giving an unclear item to myself holds it for a roll-off.
local function holdFor(player)
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if not raid or raid.ml ~= "later" or player ~= Env.Me() then return nil end
    local out = handout(ns.RollOff.Plan(view.item))
    return LR.HasHeld(out) and not LR.GetsCopy(out, player) or nil
end

local function announce()
    local r = view.item and ns.Prio.ForItem(Store.State(), view.item, Store.Present(), Env.Now())
    if not r then return end
    local link = Env.ChatLink(view.item)
    if r.roll then
        Env.SayGroup(L.ANNOUNCE_FREE:format(link))
        return
    end
    local parts = {}
    for _, g in ipairs(r.groups) do
        parts[#parts + 1] = g.prio .. ": " .. table.concat(g.players, ", ")
        if #parts >= 3 then break end
    end
    Env.SayGroup(L.ANNOUNCE_PRIO:format(link, table.concat(parts, " | ")))
end

local function requestRolls()
    if not view.item then return end
    if not ns.RollOff.Award(view.item) then ns.RollOff.Request(view.item) end -- REQ-LOOT-63: no roll when none is needed
end

-- Rows: prio candidates (by prio, then roll) or, for a free roll, the rolls; ignored rolls dimmed at the end.
local function rows(d, ro)
    local out = {}
    local res = ro and (ro.result or LR.Result(ro))
    local winners, tied, struck = {}, {}, {}
    if ro and ro.ended and res then
        for _, p in ipairs(res.winners) do winners[p] = true end
        for _, p in ipairs(res.tied) do tied[p] = true end
        for _, p in ipairs(ro.record and ro.record.out or {}) do struck[p] = true end
    end
    local listed = {}
    if d.kind == "prio" then
        local r = ns.Prio.ForItem(Store.State(), d.item, Store.Present(), Env.Now())
        for _, c in ipairs(r.candidates) do
            local e = ro and ro.rolls[c.player]
            c.roll, c.os, c.winner = e and e.r, e and e.os, winners[c.player]
            c.tied, c.out = tied[c.player], struck[c.player]
            out[#out + 1] = c
            listed[c.player] = true
        end
        table.sort(out, function(a, b)
            if a.prio ~= b.prio then return a.prio < b.prio end
            if (a.roll or -1) ~= (b.roll or -1) then return (a.roll or -1) > (b.roll or -1) end
            return a.player < b.player
        end)
    elseif res then
        for _, e in ipairs(res.rolls) do
            out[#out + 1] = { player = e.p, roll = e.r, os = e.os, winner = winners[e.p], tied = tied[e.p], out = struck[e.p] }
            listed[e.p] = true
        end
    end
    for _, p in ipairs(ro and ro.ended and res.winners or {}) do
        if not listed[p] then -- an officer may have picked someone who is no candidate (REQ-LOOT-65)
            local e = ro.rolls[p]
            out[#out + 1] = { player = p, roll = e and e.r, os = e and e.os, winner = true }
        end
    end
    for _, ig in ipairs(ro and ro.ignored or {}) do
        out[#out + 1] = { player = ig.p, roll = ig.r, ignored = ig.reason, range = ig.high }
    end
    return out
end
ns.LootTab.Rows = rows -- the loot panel lists the same candidates (REQ-LOOT-20)

local REASONS = { ["not allowed"] = "RO_IGNORED_NOT_ALLOWED", range = "RO_IGNORED_RANGE", repeated = "RO_IGNORED_REPEATED" }

local function build(f)
    W.ItemHover(f) -- item links in the title and the wrong-Need line (REQ-UI-20)
    f.edit = W.Edit(f, 300, L.ITEM_INPUT)
    f.edit:SetPoint("TOPLEFT")
    local function show()
        view.item = Env.ParseItem(f.edit:GetText())
        view.slot, view.copy = nil, nil
        UI.Refresh()
    end
    f.edit.onEnter = show
    f.show = W.Button(f, L.SHOW, 90, show, "primary")
    f.show:SetPoint("LEFT", f.edit, "RIGHT", 8, 0)

    -- items of the open loot window, or in collect mode the items I hold from this raid
    f.slots = {}
    for i = 1, 8 do
        local b = W.ItemIconButton(f, 30)
        b:SetPoint("TOPLEFT", (i - 1) * 36, -36)
        b:HookScript("OnClick", function(self)
            view.item, view.slot, view.copy = self.item, self.slot, self.copy
            UI.Refresh()
        end)
        b.count = W.Text(b, 12, "title", "RIGHT") -- REQ-LOOT-67: several copies, one icon
        b.count:SetPoint("BOTTOMRIGHT", -1, 1)
        f.slots[i] = b
    end
    f.slotsLabel = W.Text(f, 11, "dim")
    f.slotsLabel:SetPoint("TOPLEFT", 0, -70)

    f.title = UI.Heading(f, "")
    f.title:SetPoint("TOPLEFT", 0, -86)
    f.info = W.Text(f, 12, "dim")
    f.info:SetPoint("TOPLEFT", 0, -110)
    f.info:SetWidth(640)
    f.info:SetWordWrap(true)

    f.armor = W.Text(f, 12, "warn") -- REQ-UI-25: placed above the table in refresh
    f.armor:SetWidth(640)
    f.armor:SetWordWrap(true)
    f.armor:Hide()

    f.header = CreateFrame("Frame", nil, f)
    f.header:SetPoint("TOPLEFT", 0, -130)
    f.header:SetPoint("TOPRIGHT", 0, -130)
    f.header:SetHeight(22)
    W.Fill(f.header, "header", 0.8)
    f.heads = {}
    for _, c in ipairs(COLS) do f.heads[c.key] = UI.ColumnHeader(f.header, c.key, c.x) end

    f.list = W.List(f, 28, function(row)
        row.cells = {}
        for i, c in ipairs(COLS) do
            local t = W.Text(row, 12, "text")
            t:SetPoint("LEFT", c.x, 0)
            row.cells[i] = t
        end
        row.cells[2]:SetWidth(158) -- up to the attendance column
        row.other = ns.OtherItems.Button(row, 40) -- REQ-UI-29
        row.other:SetPoint("LEFT", COLS[6].x, 0)
        row.armor = W.Text(row, 10, "dim") -- REQ-UI-25: second line under the name
        row.armor:SetPoint("LEFT", COLS[2].x, -7)
        row.give = W.Button(row, L.GIVE, 70, function(self)
            if self.trade then return ns.Trade.Open(self.player) end -- REQ-LOOT-67: I owe them a copy
            if not view.slot then return end
            local item, player, hold = view.item, self.player, holdFor(self.player)
            local slot = ns.Loot.NextSlot(item) or view.slot
            local armor = ns.Loot.ArmorConflict(item, handout(ns.RollOff.Plan(item)))
            if not ns.Armor.IsMismatch(armor, player) then return ns.RollOff.Give(slot, item, player, hold) end
            UI.Confirm(UI.GiveQuestion(item, player, armor, true), function() -- REQ-LOOT-57
                if ns.Loot.SlotHolds(slot, item) then ns.RollOff.Give(slot, item, player, hold) end
            end)
        end, "primary")
        row.give:SetPoint("RIGHT", -6, 0)
        row.give:SetHeight(20)
        row.win = UI.WinnerButton(row) -- REQ-LOOT-66
        row.win:SetPoint("RIGHT", row.give, "LEFT", -4, 0)
        row:HookScript("OnEnter", function(self) if self.info and not self.info.ignored then UI.PrioTooltip(self, self.info) end end)
        row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, c)
        row.info = c
        local name = UI.PlayerText(Store.State(), c.player)
        local mark = not c.ignored and UI.ArmorMark(conflict, c.player) or nil
        row.armor:SetText(mark or "")
        row.cells[2]:ClearAllPoints()
        row.cells[2]:SetPoint("LEFT", COLS[2].x, mark and 6 or 0)
        if c.ignored then
            for i = 1, 7 do row.cells[i]:SetText("") end
            row.cells[2]:SetText(Theme.Color("dim", c.player)) -- ignored rolls stay dimmed
            row.cells[8]:SetText(Theme.Color("dim", ("%d (1-%s) %s"):format(c.roll or 0, tostring(c.range),
                L[REASONS[c.ignored] or "RO_IGNORED_RANGE"])))
            row.cells[8]:SetWidth(200) -- no buttons on this line
            row.other:SetPlayer(nil)
            row.give:Hide()
            row.win:Hide()
            return
        end
        row.cells[8]:SetWidth(106) -- left of the buttons
        local tieMark = (c.tied or c.tie and not c.winner) and Theme.Color("warn", " (" .. L.TIE .. ")") or ""
        local winMark = c.winner and Theme.Color("good", " « " .. L.RO_WINNER_MARK)
            or (c.out and Theme.Color("dim", " " .. L.RO_OUT)) or ""
        row.cells[1]:SetText(c.prio and Theme.Color("accent2", c.prio) or "")
        row.cells[2]:SetText(name .. tieMark)
        row.cells[3]:SetText(c.pct and UI.AttendanceText(c) or "")
        row.cells[4]:SetText(c.tier or "")
        row.cells[5]:SetText(c.received or "")
        row.other:SetPlayer(c.player)
        row.cells[7]:SetText(c.penalty and (c.penalty > 0 and ("+" .. c.penalty) or "0") or "")
        local roll = c.roll and Theme.Color(c.winner and "good" or "title", c.roll .. (c.os and " OS" or "")) or ""
        row.cells[8]:SetText(roll .. winMark)
        row.give.player = c.player
        row.give.trade = view.slot == nil and view.owed[c.player] == true
        row.give:SetLabel(row.give.trade and L.TRADE or L.GIVE)
        row.give:SetShown((view.slot ~= nil or row.give.trade) and Store.IsStaff())
        row.win:SetRoll(view.ro, c.player)
    end)
    f.list:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", 0, 96)
    f.wrong = W.Text(f, 11, "bad") -- REQ-LOOT-33: wrong Needs of the running raid
    f.wrong:SetPoint("BOTTOMLEFT", 0, 72)
    f.wrong:SetPoint("BOTTOMRIGHT", 0, 72)
    f.wrong:SetWordWrap(true)
    f.legend = W.Text(f, 11, "dim") -- REQ-UI-15
    f.legend:SetPoint("BOTTOMLEFT", 0, 34)
    f.legend:SetPoint("BOTTOMRIGHT", 0, 34)
    f.legend:SetWordWrap(true)

    f.announce = W.Button(f, L.ANNOUNCE, 110, announce)
    f.announce:SetPoint("BOTTOMLEFT")
    f.request = W.Button(f, L.RO_REQUEST, 150, requestRolls, "primary")
    f.request:SetPoint("LEFT", f.announce, "RIGHT", 8, 0)
    f.reroll = W.Button(f, L.RO_REROLL, 150, function()
        if view.item then ns.RollOff.Reroll(view.item) end
    end, "primary")
    f.reroll:SetPoint("LEFT", f.announce, "RIGHT", 8, 0)
    f.stop = W.Button(f, L.STOP_ROLL, 120, function() ns.RollOff.Finish() end, "primary")
    f.stop:SetPoint("BOTTOMRIGHT")
    f.cancel = W.Button(f, L.CANCEL, 90, function() ns.RollOff.Finish(true) end)
    f.cancel:SetPoint("RIGHT", f.stop, "LEFT", -8, 0)
    f.keep = W.Button(f, L.KEEP, 150, function() -- REQ-LOOT-26: I won it myself
        local c = keepCopy()
        if not c then return end
        local key = c.key
        UI.Confirm(L.CONFIRM_KEEP:format(W.ItemLink(c.item)), function()
            local now = Store.State().copies[key]
            if now and now.holder == Env.Me() and not now.de then
                Store.Author("LOOT_FIX", { key = key, player = Env.Me() })
            end
        end)
    end)
    f.keep:SetPoint("BOTTOMRIGHT")
    f.disenchant = W.Button(f, L.DISENCHANT, 120, function() -- REQ-LOOT-54
        local S = Store.State()
        local c = myCopy()
        local raid = S.activeRaid and S.raids[S.activeRaid]
        if not (c and raid and raid.de) then return end
        local key = c.key
        UI.Confirm(L.CONFIRM_DE_LATER:format(W.ItemLink(c.item), UI.Name(raid.de)), function()
            local now = Store.State().copies[key]
            if now and now.holder == Env.Me() and not now.de then
                Store.Author("DISENCHANT", { raid = now.raid, item = now.item, player = raid.de })
            end
        end)
    end)
    f.disenchant:SetPoint("BOTTOMLEFT", 276, 0)
    f.trade = W.Button(f, "", 190, function(self) -- REQ-LOOT-41
        if self.player then ns.Trade.Open(self.player) end
    end, "primary")
    f.trade:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.text and self.text:GetText() or "", 1, 1, 1)
        GameTooltip:AddLine(L.TRADE_TIP, 0.8, 0.8, 0.9, true)
        GameTooltip:Show()
    end)
    f.trade:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.timer = W.Text(f, 12, "text")
    f.timer:SetPoint("RIGHT", f.cancel, "LEFT", -10, 0)
end

-- Equal items put together: the first entry of each with its number of copies (REQ-LOOT-67).
local function merge(list)
    local out, by = {}, {}
    for _, s in ipairs(list) do
        local e = s.item and by[s.item]
        if e then
            e.n = e.n + 1
        elseif s.item then
            e = { item = s.item, slot = s.slot, copy = s.copy, n = 1 }
            by[s.item] = e
            out[#out + 1] = e
        end
    end
    return out
end

-- Loot window slots; else the copies I hold for a roll-off (REQ-LOOT-26) and, in collect mode, the items I
-- hold from the running raid (REQ-UI-04).
local function slotItems()
    if Store.Viewing() then return {}, "" end
    if #ns.Loot.slots > 0 then return ns.Loot.slots, L.LOOT_WINDOW end
    local S = Store.State()
    local me = Env.Me()
    local out, seen = {}, {}
    for _, c in ipairs(Q.Held(S, me)) do
        out[#out + 1] = { item = c.item, copy = c.key }
        seen[c.key] = true
    end
    local held = #out > 0
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if raid and raid.mode == "collect" and raid.lead == me then
        for _, c in ipairs(Q.Holdings(S, me)) do
            if c.raid == raid.id and not seen[c.key] then out[#out + 1] = { item = c.item, copy = c.key } end
        end
    end
    if #out == 0 then return out, "" end
    return out, held and L.HELD_ITEMS or L.COLLECTED_ITEMS
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local items, label = slotItems()
    items = merge(items)
    for i, b in ipairs(f.slots) do
        local s = items[i]
        b:SetShown(s ~= nil)
        if s then
            local selected = s.item == view.item and (s.copy == nil or view.copy ~= nil)
            b:SetItem(s.item, selected and "selected" or nil)
            b.slot, b.copy = s.slot, s.copy
            b.count:SetText(s.n > 1 and (s.n .. "x") or "")
        end
    end
    f.slotsLabel:SetText(label)
    local S = Store.State()
    local viewing = Store.Viewing()
    local plan = not viewing and view.item and ns.RollOff.Plan(view.item) or nil
    local d = decision(plan)
    local ro = not viewing and view.item and ns.RollOff.For(view.item)
    ro = ro or nil
    local running = ro ~= nil and ns.RollOff.current == ro
    local staff = Store.IsStaff()
    view.ro, view.owed = ro, {}
    if not running then
        for _, o in ipairs(Q.Owed(S, Env.Me())) do
            if o.item == view.item then view.owed[o.player] = true end
        end
    end
    local tie = not running and ro ~= nil and ro.result.tie
    local award = ns.RollOff.CanAward(plan) -- REQ-LOOT-63
    f.title:SetText(view.item and L.PRIO_FOR:format(UI.ItemCount(view.item, plan and plan.copies)) or L.TAB_LOOT)
    f.announce:SetShown(d ~= nil and staff and active())
    f.request:SetShown(d ~= nil and not running and not tie and staff and active())
    f.request:SetEnabled(award or ns.RollOff.CanStart(plan, ro))
    f.request:SetLabel(award and L.RO_AWARD or L.RO_REQUEST)
    f.reroll:SetShown(tie and staff and active())
    f.stop:SetShown(running and ro.by == Env.Me())
    f.cancel:SetShown(running and ro.by == Env.Me())
    f.keep:SetShown(keepCopy() ~= nil and staff and not running)
    f.keep:SetEnabled(Store.ready)
    local owed = not running and not viewing and owedFor()
    local raidNow = S.activeRaid and S.raids[S.activeRaid]
    local mine = myCopy()
    f.disenchant:SetShown(staff and not running and not owed and raidNow ~= nil and raidNow.de ~= nil
        and mine ~= nil)
    f.disenchant:SetEnabled(Store.ready)
    f.trade:SetShown(owed ~= nil and owed ~= false)
    if owed then
        f.trade.player = owed.player
        f.trade:SetLabel(L.TRADE_TO:format(UI.Name(owed.player)) .. (owed.de and (" (" .. L.DE_SHORT .. ")") or ""))
        f.trade:ClearAllPoints()
        if f.keep:IsShown() then f.trade:SetPoint("RIGHT", f.keep, "LEFT", -8, 0) else f.trade:SetPoint("BOTTOMRIGHT") end
    end
    f.timer:SetText(running and L.RO_LEFT:format(math.max(0, math.ceil(ro.startedAt + ro.seconds - GetTime()))) or "")
    if not d then
        f.info:SetText("")
    elseif not active() then
        f.info:SetText(heldCopy() and L.HELD_NO_RAID or L.RO_NO_RAID) -- prio lookup only
    elseif heldCopy() then
        f.info:SetText(Theme.Color("warn", L.HELD_INFO)) -- REQ-LOOT-26
    elseif d.kind == "free" then
        f.info:SetText(Theme.Color("warn", L.NO_CANDIDATES))
    elseif not LR.NeedsRollOff(d) then
        f.info:SetText(#d.allowed == 1 and L.RO_SINGLE:format(d.allowed[1]) or L.RO_ALL_GET_ONE:format(UI.Names(d.allowed)))
    elseif #d.sure > 0 then -- REQ-LOOT-60
        f.info:SetText(L.RO_SURE_INFO:format(UI.Names(d.sure), d.places, UI.Names(d.allowed)))
    elseif view.slot and not ns.Loot.CanMasterLoot() then
        f.info:SetText(L.ML_UNAVAILABLE)
    else
        f.info:SetText("")
    end
    -- REQ-UI-25: the warning sits between the info line and the table; without one the table keeps its place
    conflict = d and not viewing and ns.Loot.ArmorConflict(view.item, handout(plan)) or nil
    local top = 130
    f.armor:SetShown(conflict ~= nil)
    if conflict then
        f.armor:SetText(UI.ArmorWarning(conflict))
        local y = 110 + math.max(14, f.info:GetStringHeight() or 0) + 4
        f.armor:ClearAllPoints()
        f.armor:SetPoint("TOPLEFT", 0, -y)
        top = y + math.max(14, f.armor:GetStringHeight() or 0) + 6
    end
    f.header:ClearAllPoints()
    f.header:SetPoint("TOPLEFT", 0, -top)
    f.header:SetPoint("TOPRIGHT", 0, -top)
    local wrong = {}
    local raid = active() and S.raids[S.activeRaid]
    for _, w in ipairs(raid and raid.wrongNeeds or {}) do
        wrong[#wrong + 1] = L.WRONG_NEED_SHORT:format(UI.Name(w.player), W.ItemLink(w.item))
    end
    f.wrong:SetText(#wrong > 0 and (L.WRONG_NEEDS .. ": " .. table.concat(wrong, ", ")) or "")
    f.legend:SetText(UI.PrioLegend())
    f.list:SetData(d and rows(d, ro) or {})
end

Env.On("TBD_ROLL", UI.Refresh)
C_Timer.NewTicker(1, function()
    if ns.RollOff.current and UI.IsShown() then UI.Refresh() end
end)

UI.Register("loot", L.TAB_LOOT, build, refresh)
