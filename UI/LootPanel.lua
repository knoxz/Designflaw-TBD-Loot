-- Master-loot helper panel next to the loot window (REQ-LOOT-20). Owner/officers, running raid only.
-- One block per item: name, status, "Rolls" and "Details", then the candidates, each with a "Give" button.
-- Under master-loot handling "later" (REQ-LOOT-22..24) each item has a target and "Distribute all" gives them out.
local _, ns = ...
local Theme, W, Env, Store, L, LR, Q = ns.Theme, ns.W, ns.Env, ns.Store, ns.L, ns.LootRules, ns.Query
local Armor = ns.Armor

local Panel = {}
ns.LootPanel = Panel

local ITEMS, LINES = 8, 6 -- blocks, and candidate lines per block (the last one may be "+n more")
local WIDTH, PAD = 440, 10
local HEAD_H, LINE_H, GAP = 38, 20, 8
local frame

-- The loot window that is shown: Blizzard's, ElvUI's or SpeedyAutoLoot's. nil = stand alone.
local LOOT_FRAMES = { "LootFrame", "ElvLootFrame", "SpeedyAutoLoot_LootDisplayAnchor", "XLootFrame" }
local function lootWindow()
    for _, name in ipairs(LOOT_FRAMES) do
        local f = _G[name]
        if type(f) == "table" and f.IsVisible and f:IsVisible() then return f end
    end
end

-- Lines per item, fewer when many items drop, so the panel stays on screen.
local function maxLines(n)
    if n <= 3 then return 5 elseif n <= 5 then return 3 end
    return 2
end

local slotHolds = ns.Loot.SlotHolds

local function give(button)
    local line = button.line
    local r, c = line.block, line.cand
    if not (r and c and r.slot) then return end
    local slot, item, player = r.slot, r.item, c.player
    local hold = r.hold and player == Env.Me() -- REQ-LOOT-25
    local function go()
        if slotHolds(slot, item) then ns.Loot.Give(slot, player, hold) end
    end
    local picked = r.expected and r.expected[player]
    local conflict = ns.Loot.ArmorConflict(item)
    if picked and not Armor.IsMismatch(conflict, player) then
        go()
    else -- not who the addon picked, or the wrong armor class (REQ-LOOT-57): ask first
        W.Confirm(ns.UI.GiveQuestion(item, player, conflict, picked), go)
    end
end

local function buildLine(r)
    local l = CreateFrame("Frame", nil, r)
    l:SetSize(WIDTH - 2 * PAD - 36, LINE_H)
    l:EnableMouse(true)
    l.prio = W.Text(l, 12, "accent2", "CENTER")
    l.prio:SetPoint("LEFT", 0, 0)
    l.prio:SetWidth(20)
    l.name = W.Text(l, 12, "text")
    l.name:SetPoint("LEFT", 24, 0)
    l.name:SetWidth(170)
    l.roll = W.Text(l, 12, "text")
    l.roll:SetPoint("LEFT", 198, 0)
    l.roll:SetWidth(84)
    l.give = W.Button(l, L.GIVE, 56, give)
    l.give:SetPoint("RIGHT", 0, 0)
    l.give:SetHeight(18)
    l.give.line = l
    l:SetScript("OnEnter", function(self)
        if self.cand and self.cand.tier then ns.UI.PrioTooltip(self, self.cand) end
    end)
    l:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return l
end

local function tellSkipped(item, conflict)
    Env.Print(L.ARMOR_SKIPPED:format(W.ItemLink(item), ns.UI.ArmorFirst(conflict, true)))
end

-- REQ-LOOT-24: every item of the loot window to its target, one slot after another. Items with an armor class
-- conflict stay unless their target matches (REQ-LOOT-58); checked again before each item is given.
local function distribute()
    for _, p in ipairs(frame.skipped or {}) do tellSkipped(p.item, p.conflict) end
    for i, p in ipairs(frame.plan or {}) do
        C_Timer.After((i - 1) * 0.3, function()
            if not slotHolds(p.slot, p.item) then return end
            local conflict = ns.Loot.ArmorConflict(p.item)
            if not Armor.MayDistribute(conflict, p.player) then return tellSkipped(p.item, conflict) end
            ns.Loot.Give(p.slot, p.player, p.hold)
        end)
    end
end

local function build()
    frame = CreateFrame("Frame", "TBDLootLootPanel", UIParent)
    frame:SetSize(WIDTH, 100)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        Store.DB().ui.lootPanel = { point, rel, x, y }
        self.docked = false
    end)
    W.Fill(frame, "frame", 0.96)
    W.Border(frame, "accent", 0.9)
    frame.title = W.Text(frame, 13, "title")
    frame.title:SetPoint("TOPLEFT", PAD, -10)
    frame.title:SetText(L.TITLE .. " · " .. L.LOOT_HELP)
    frame.close = W.Button(frame, "×", 24, function() frame:Hide() end)
    frame.close:SetPoint("TOPRIGHT", -6, -6)
    frame.distribute = W.Button(frame, L.DISTRIBUTE_ALL, 120, distribute, "primary")
    frame.distribute:SetPoint("RIGHT", frame.close, "LEFT", -6, 0)
    frame.distribute:SetHeight(22)
    frame.distribute:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.DISTRIBUTE_ALL, 1, 1, 1)
        GameTooltip:AddLine(L.DISTRIBUTE_TIP, 0.8, 0.8, 0.9, true)
        GameTooltip:Show()
    end)
    frame.distribute:HookScript("OnLeave", function() GameTooltip:Hide() end)
    frame.note = W.Text(frame, 11, "warn")
    frame.note:SetPoint("BOTTOMLEFT", PAD, 8)
    frame.note:SetPoint("BOTTOMRIGHT", -PAD, 8)
    frame.note:SetWordWrap(true)
    frame.rows = {}
    for i = 1, ITEMS do
        local r = CreateFrame("Frame", nil, frame)
        r:SetWidth(WIDTH - 2 * PAD)
        r.icon = W.ItemIconButton(r, 30)
        r.icon:SetPoint("TOPLEFT", 0, -2)
        r.name = W.Text(r, 12, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 0)
        r.name:SetWidth(WIDTH - 2 * PAD - 36) -- the whole width: item names are never cut
        r.details = W.Button(r, L.DETAILS, 60, function(self)
            ns.LootTab.Show(self.row.item, self.row.slot)
        end)
        r.details:SetPoint("TOPRIGHT", 0, -HEAD_H + 20)
        r.details:SetHeight(18)
        r.rolls = W.Button(r, L.RO_ROLLS, 60, function(self)
            local d = self.row.decision
            if d and ns.RollOff.CanStart(d) then ns.RollOff.Start(d.item, d.kind, d.allowed) end
        end, "primary")
        r.rolls:SetPoint("RIGHT", r.details, "LEFT", -4, 0)
        r.rolls:SetHeight(18)
        r.de = W.Button(r, L.DE_SHORT, 40, function(self) -- REQ-LOOT-53
            local row = self.row
            local S = Store.State()
            local raid = S.activeRaid and S.raids[S.activeRaid]
            if not (raid and raid.de and row.slot) then return end
            local slot, item, de, rid = row.slot, row.item, raid.de, raid.id
            W.Confirm(L.CONFIRM_DE:format(W.ItemLink(item), ns.UI.Name(de)), function()
                if not slotHolds(slot, item) then return end
                if not Q.OpenDisenchant(Store.State(), rid, item) then
                    Store.Author("DISENCHANT", { raid = rid, item = item, player = de })
                end
                ns.Loot.Give(slot, de)
            end)
        end)
        r.me = W.Button(r, L.TO_ME, 40, function(self) -- REQ-LOOT-29
            local row = self.row
            local slot, item, hold, me = row.slot, row.item, row.meHold, Env.Me()
            local function go()
                if slot and slotHolds(slot, item) then ns.Loot.Give(slot, me, hold) end
            end
            local conflict = ns.Loot.ArmorConflict(item)
            if hold or not Armor.IsMismatch(conflict, me) then return go() end
            W.Confirm(ns.UI.GiveQuestion(item, me, conflict, true), go) -- REQ-LOOT-57
        end)
        r.me:SetPoint("RIGHT", r.rolls, "LEFT", -4, 0)
        r.me:SetHeight(18)
        r.me.row = r
        r.me:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L.TO_ME, 1, 1, 1)
            GameTooltip:AddLine(L.TO_ME_TIP, 0.8, 0.8, 0.9, true)
            GameTooltip:Show()
        end)
        r.me:HookScript("OnLeave", function() GameTooltip:Hide() end)
        r.de:SetPoint("RIGHT", r.me, "LEFT", -4, 0)
        r.de:SetHeight(18)
        r.de.row = r
        r.status = W.Text(r, 11, "dim")
        r.status:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -6)
        r.status:SetWidth(WIDTH - 2 * PAD - 36 - 216) -- left of "DE", "Me", "Rolls" and "Details"
        r.armor = W.Text(r, 11, "warn") -- REQ-LOOT-57: above the candidates, only with a conflict
        r.armor:SetPoint("TOPLEFT", 36, -HEAD_H)
        r.armor:SetWidth(WIDTH - 2 * PAD - 36)
        r.armor:SetWordWrap(true)
        r.armor:Hide()
        W.ItemHover(r) -- REQ-UI-20
        r.rolls.row, r.details.row = r, r
        r.lines = {}
        for j = 1, LINES do
            local l = buildLine(r)
            l:SetPoint("TOPLEFT", 36, -HEAD_H - (j - 1) * LINE_H)
            l.block = r
            r.lines[j] = l
        end
        frame.rows[i] = r
    end
    frame:Hide()
end

-- Status line: best prio or free roll, then the roll-off state; under "later" the target (REQ-LOOT-24).
local function statusText(d, ro, target, hold)
    local parts = {}
    if d.kind == "prio" then
        parts[1] = Theme.Color("accent2", L.PANEL_PRIO:format(d.prio))
    else
        parts[1] = Theme.Color("warn", L.FREE_ROLL)
    end
    local res = ro and (ro.result or LR.Result(ro))
    if ro and not ro.ended then
        local left = math.max(0, math.ceil(ro.startedAt + ro.seconds - GetTime()))
        parts[#parts + 1] = Theme.Color("title", L.RO_LEFT:format(left))
    elseif ro and res and res.tie then
        parts[#parts + 1] = Theme.Color("warn", L.TIE)
    elseif ro and res and res.rolls[1] then
        parts[#parts + 1] = Theme.Color("good", L.RO_WINNER_MARK .. " " .. ns.UI.Name(res.rolls[1].p))
    elseif d.kind == "prio" and LR.NeedsRollOff(d) and not target then
        parts[#parts + 1] = Theme.Color("warn", L.PANEL_ROLL_NEEDED)
    end
    if target then
        parts[#parts + 1] = Theme.Color(hold and "warn" or "good", "→ " .. (hold and L.PANEL_HOLD or ns.UI.Name(target)))
    end
    return table.concat(parts, "  ·  ")
end

-- Who may get the item without a question: the roll-off winner, or the only best-prio candidate, or under
-- "later" the target (REQ-LOOT-23). Returns the set and the one player "Distribute all" gives it to.
local function expected(d, ro, target, de)
    local res = ro and ro.ended and (ro.result or LR.Result(ro))
    if res and #res.rolls == 0 and not ro.cancelled and d.kind == "free" and de then -- REQ-LOOT-52, -53
        return { [de] = true }, de, true, true
    end
    if res and #res.winners > 0 then
        if res.tie and not target then return {} end
        if not res.tie then return { [res.winners[1]] = true }, res.winners[1], true end
    end
    if target then return { [target] = true }, target end
    if d.kind == "prio" and not LR.NeedsRollOff(d) and d.allowed[1] then return { [d.allowed[1]] = true } end
    return {}
end

local function fillLine(l, c, d, canGive)
    l.cand = c
    l:Show()
    if c.prio then
        l.prio:SetText(Theme.Color(c.prio == d.prio and "accent2" or "dim", c.prio))
    else
        l.prio:SetText("")
    end
    local tie = c.tie and not c.roll and Theme.Color("warn", " (" .. L.TIE .. ")") or ""
    l.name:SetText(ns.UI.Name(c.player) .. tie)
    local roll = ""
    if c.roll then
        roll = Theme.Color(c.winner and "good" or (c.os and "dim" or "title"), c.roll .. (c.os and " OS" or ""))
        if c.winner then roll = roll .. Theme.Color("good", " « " .. L.RO_WINNER_MARK) end
    end
    l.roll:SetText(roll)
    l.give:Show()
    l.give:SetEnabled(canGive)
    l.give:SetStyle(l.block.expected[c.player] and "primary" or nil)
end

local function textLine(l, text)
    l.cand = nil
    l:Show()
    l.prio:SetText("")
    l.name:SetText(Theme.Color("dim", text))
    l.roll:SetText("")
    l.give:Hide()
end

function Panel.Refresh()
    if not frame or not frame:IsShown() then return end
    local S = Store.State()
    local present = ns.Loot.Present()
    local canML = ns.Loot.CanMasterLoot()
    local count = math.min(#ns.Loot.slots, ITEMS)
    local perItem = maxLines(count)
    local y, pretend, noML = -34, false, false
    local raid = S.activeRaid and S.raids[S.activeRaid]
    local ml, me = raid and raid.ml, Env.Me()
    local plan, skipped = {}, {}
    for i, r in ipairs(frame.rows) do
        local s = ns.Loot.slots[i]
        r:SetShown(s ~= nil)
        if s then
            local d = LR.Decide(S, s.item, present, Env.Now())
            local ro = ns.RollOff.For(s.item)
            local target, held = LR.MLTarget(d, ml, me) -- REQ-LOOT-23
            local to, rolled
            r.item, r.slot, r.decision = s.item, s.slot, d
            local toDE
            r.expected, to, rolled, toDE = expected(d, ro, target, raid and raid.de)
            r.hold = held and not rolled and to == me -- a roll-off winner on the spot is a real receive
            local conflict = ns.Loot.ArmorConflict(s.item)
            local goes = to ~= nil and (target or toDE) and true or false -- "Distribute all" has a target for it
            local leave = goes and not Armor.MayDistribute(conflict, to) -- REQ-LOOT-58
            if goes and s.slot then
                local list = leave and skipped or plan
                list[#list + 1] = { slot = s.slot, item = s.item, player = to, hold = r.hold, conflict = conflict }
            end
            r.icon:SetItem(s.item)
            r.name:SetText(W.ItemLink(s.item))
            r.status:SetText(statusText(d, ro, not rolled and not leave and target or nil, held)
                .. (toDE and Theme.Color("warn", "  ·  → " .. L.DE_SHORT .. " " .. ns.UI.Name(raid.de)) or ""))
            -- REQ-LOOT-29: "Me" holds it, unless I am its only best-prio candidate or won its roll-off
            local _, unclear = LR.MLTarget(d, "later", me)
            local res = ro and ro.ended and (ro.result or LR.Result(ro))
            local iWon = res and not res.tie and res.winners[1] == me
            r.meHold = unclear and not iWon or nil
            r.me:SetEnabled(s.slot ~= nil and canML)
            r.de:SetShown(raid ~= nil and raid.de ~= nil)
            r.de:SetEnabled(s.slot ~= nil and canML)
            r.de:SetStyle(toDE and "primary" or nil)
            r.rolls:SetEnabled(ns.RollOff.CanStart(d))
            local cands = {}
            for _, c in ipairs(ns.LootTab.Rows(d, ro)) do
                if not c.ignored then cands[#cands + 1] = c end
            end
            local canGive = s.slot ~= nil and canML
            if s.simulated then pretend = true elseif not canML and #cands > 0 then noML = true end
            local shown = #cands > perItem and perItem - 1 or #cands
            local used = 0
            local head = HEAD_H
            r.armor:SetShown(conflict ~= nil)
            if conflict then -- REQ-LOOT-57
                r.armor:SetText(ns.UI.ArmorWarning(conflict) .. (leave and (". " .. L.ARMOR_LEFT) or ""))
                head = head + math.max(14, r.armor:GetStringHeight() or 0) + 4
            end
            for j, l in ipairs(r.lines) do
                l:ClearAllPoints()
                l:SetPoint("TOPLEFT", 36, -head - (j - 1) * LINE_H)
                if j <= shown then
                    fillLine(l, cands[j], d, canGive)
                    used = j
                elseif j == shown + 1 and #cands > shown then
                    textLine(l, L.PANEL_MORE:format(#cands - shown))
                    used = j
                elseif j == 1 and #cands == 0 then
                    textLine(l, d.kind == "free" and L.PANEL_NO_ROLLS or "")
                    used = 1
                else
                    l:Hide()
                end
            end
            local h = head + used * LINE_H
            r:SetHeight(h)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", PAD, y)
            y = y - h - GAP
        end
    end
    frame.plan, frame.skipped = plan, skipped
    frame.distribute:SetShown(ml == "later")
    frame.distribute:SetEnabled(#plan + #skipped > 0 and canML and not pretend)
    local note = pretend and L.PANEL_PRETEND or (noML and L.ML_UNAVAILABLE) or ""
    frame.note:SetText(note)
    local noteH = note ~= "" and (frame.note:GetStringHeight() or 14) + 8 or 0
    frame:SetHeight(-y + 4 + noteH)
end

function Panel.Show()
    if not frame then build() end
    local win = lootWindow()
    frame:ClearAllPoints()
    local saved = Store.DB().ui.lootPanel
    if win then
        frame:SetPoint("TOPLEFT", win, "TOPRIGHT", 6, 0)
    elseif saved then
        frame:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    else
        frame:SetPoint("LEFT", UIParent, "LEFT", 420, 80)
    end
    frame:Show()
    Panel.Refresh()
end

function Panel.Hide()
    if frame then frame:Hide() end
end

Env.On("TBD_LOOT", function()
    local S = Store.State()
    if #ns.Loot.slots > 0 and S.activeRaid and Store.IsStaff() then
        if not (frame and frame:IsShown()) then Panel.Show() else Panel.Refresh() end
    elseif #ns.Loot.slots == 0 then
        Panel.Hide()
    end
end)
Env.On("TBD_ROLL", Panel.Refresh)
Env.On("TBD_STATE", Panel.Refresh)
Env.On("TBD_CLASSES", Panel.Refresh) -- a class or item type arrived (REQ-LOOT-57)
Env.On("TBD_ITEM", Panel.Refresh)
C_Timer.NewTicker(1, function() -- seconds left while a roll-off runs
    if ns.RollOff.current then Panel.Refresh() end
end)
