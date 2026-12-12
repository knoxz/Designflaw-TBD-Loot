-- Loot tab (REQ-UI-04, REQ-LOOT-21): prio for an item, roll-offs with roll requests, master loot.
-- Roll-offs and announcements only while a raid runs (specs/loot.md); otherwise a prio lookup.
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI, LR = ns.Theme, ns.W, ns.Env, ns.Store, ns.Query, ns.L, ns.UI, ns.LootRules

local view = { item = nil, slot = nil }

local COLS = {
    { key = "COL_PRIO", x = 6 }, { key = "COL_PLAYER", x = 52 }, { key = "COL_ATTENDANCE", x = 230 },
    { key = "COL_TIER", x = 320 }, { key = "COL_RECEIVED", x = 362 }, { key = "COL_PENALTY", x = 430 },
    { key = "COL_ROLL", x = 476 },
}

-- Open the tab on an item (from the loot panel, REQ-LOOT-20).
ns.LootTab = {}
function ns.LootTab.Show(item, slot)
    view.item, view.slot = item, slot
    UI.Show("loot")
end

local function decision()
    if not view.item then return nil end
    return LR.Decide(Store.State(), view.item, ns.Loot.Present(), Env.Now())
end

local function active() return Store.State().activeRaid ~= nil end

local function announce()
    local r = view.item and ns.Prio.ForItem(Store.State(), view.item, ns.Loot.Present(), Env.Now())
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
    local d = decision()
    if d and ns.RollOff.CanStart(d) then ns.RollOff.Start(d.item, d.kind, d.allowed) end
end

-- Rows: prio candidates (by prio, then roll) or, for a free roll, the rolls; ignored rolls dimmed at the end.
local function rows(d, ro)
    local out = {}
    local res = ro and (ro.result or LR.Result(ro))
    local winners = {}
    if ro and ro.ended and res then
        for _, p in ipairs(res.winners) do winners[p] = true end
    end
    local listed = {}
    if d.kind == "prio" then
        local r = ns.Prio.ForItem(Store.State(), d.item, ns.Loot.Present(), Env.Now())
        for _, c in ipairs(r.candidates) do
            local e = ro and ro.rolls[c.player]
            c.roll, c.os, c.winner = e and e.r, e and e.os, winners[c.player]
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
            out[#out + 1] = { player = e.p, roll = e.r, os = e.os, winner = winners[e.p] }
            listed[e.p] = true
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
        view.slot = nil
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
            view.item, view.slot = self.item, self.slot
            UI.Refresh()
        end)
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
        row.cells[7]:SetWidth(150)
        row.give = W.Button(row, L.GIVE, 70, function(self)
            if view.slot then ns.Loot.Give(view.slot, self.player) end
        end, "primary")
        row.give:SetPoint("RIGHT", -6, 0)
        row.give:SetHeight(20)
        row:HookScript("OnEnter", function(self) if self.info and self.info.tier then UI.PrioTooltip(self, self.info) end end)
        row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, c)
        row.info = c
        local name = UI.PlayerText(Store.State(), c.player)
        if c.ignored then
            for i = 1, 6 do row.cells[i]:SetText("") end
            row.cells[2]:SetText(Theme.Color("dim", c.player)) -- ignored rolls stay dimmed
            row.cells[7]:SetText(Theme.Color("dim", ("%d (1-%s) %s"):format(c.roll or 0, tostring(c.range),
                L[REASONS[c.ignored] or "RO_IGNORED_RANGE"])))
            row.give:Hide()
            return
        end
        local tieMark = c.tie and Theme.Color("warn", " (" .. L.TIE .. ")") or ""
        local winMark = c.winner and Theme.Color("good", "  « " .. L.RO_WINNER_MARK) or ""
        row.cells[1]:SetText(c.prio and Theme.Color("accent2", c.prio) or "")
        row.cells[2]:SetText(name .. tieMark)
        row.cells[3]:SetText(c.pct and ("%d%% (%d/%d)"):format(c.pct, c.att, c.total) or "")
        row.cells[4]:SetText(c.tier or "")
        row.cells[5]:SetText(c.received or "")
        row.cells[6]:SetText(c.penalty and (c.penalty > 0 and ("+" .. c.penalty) or "0") or "")
        local roll = c.roll and Theme.Color(c.winner and "good" or "title", c.roll .. (c.os and " OS" or "")) or ""
        row.cells[7]:SetText(roll .. winMark)
        row.give.player = c.player
        row.give:SetShown(view.slot ~= nil and Store.IsStaff())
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
    f.reroll = W.Button(f, L.RO_REROLL, 150, function() ns.RollOff.Reroll() end, "primary")
    f.reroll:SetPoint("LEFT", f.announce, "RIGHT", 8, 0)
    f.stop = W.Button(f, L.STOP_ROLL, 120, function() ns.RollOff.Finish() end, "primary")
    f.stop:SetPoint("BOTTOMRIGHT")
    f.cancel = W.Button(f, L.CANCEL, 90, function() ns.RollOff.Finish(true) end)
    f.cancel:SetPoint("RIGHT", f.stop, "LEFT", -8, 0)
    f.timer = W.Text(f, 12, "text")
    f.timer:SetPoint("RIGHT", f.cancel, "LEFT", -10, 0)
end

-- Loot window slots, or in collect mode the items I hold from the running raid (REQ-UI-04).
local function slotItems()
    if #ns.Loot.slots > 0 then return ns.Loot.slots, L.LOOT_WINDOW end
    local S = Store.State()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if not raid or raid.mode ~= "collect" or raid.lead ~= Env.Me() then return {}, "" end
    local out = {}
    for _, c in ipairs(Q.Holdings(S, Env.Me())) do
        if c.raid == raid.id then out[#out + 1] = { item = c.item } end
    end
    return out, #out > 0 and L.COLLECTED_ITEMS or ""
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local items, label = slotItems()
    for i, b in ipairs(f.slots) do
        local s = items[i]
        b:SetShown(s ~= nil)
        if s then
            b:SetItem(s.item, s.item == view.item and "selected" or nil)
            b.slot = s.slot
        end
    end
    f.slotsLabel:SetText(label)
    local S = Store.State()
    local d = decision()
    local ro = view.item and ns.RollOff.For(view.item)
    local running = ro ~= nil and ns.RollOff.current == ro
    local staff = Store.IsStaff()
    f.title:SetText(view.item and L.PRIO_FOR:format(W.ItemLink(view.item)) or L.TAB_LOOT)
    f.announce:SetShown(d ~= nil and staff and active())
    f.request:SetShown(d ~= nil and not running and not (ro and ro.result and ro.result.tie) and staff and active())
    f.request:SetEnabled(d ~= nil and ns.RollOff.CanStart(d))
    f.reroll:SetShown(not running and ro ~= nil and ro.result ~= nil and ro.result.tie and staff and active())
    f.stop:SetShown(running and ro.by == Env.Me())
    f.cancel:SetShown(running and ro.by == Env.Me())
    f.timer:SetText(running and L.RO_LEFT:format(math.max(0, math.ceil(ro.startedAt + ro.seconds - GetTime()))) or "")
    if not d then
        f.info:SetText("")
    elseif not active() then
        f.info:SetText(L.RO_NO_RAID) -- prio lookup only
    elseif d.kind == "free" then
        f.info:SetText(Theme.Color("warn", L.NO_CANDIDATES))
    elseif not LR.NeedsRollOff(d) then
        f.info:SetText(L.RO_SINGLE:format(d.allowed[1]))
    elseif view.slot and not ns.Loot.CanMasterLoot() then
        f.info:SetText(L.ML_UNAVAILABLE)
    else
        f.info:SetText("")
    end
    local wrong = {}
    local raid = S.activeRaid and S.raids[S.activeRaid]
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
