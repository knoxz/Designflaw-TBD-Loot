-- Master-loot helper panel next to the loot window (REQ-LOOT-20). Owner/officers, running raid only.
local _, ns = ...
local Theme, W, Env, Store, L, LR = ns.Theme, ns.W, ns.Env, ns.Store, ns.L, ns.LootRules

local Panel = {}
ns.LootPanel = Panel

local ROWS, ROW_H = 8, 44
local frame

-- The loot window that is shown: Blizzard's, ElvUI's or SpeedyAutoLoot's. nil = stand alone.
local LOOT_FRAMES = { "LootFrame", "ElvLootFrame", "SpeedyAutoLoot_LootDisplayAnchor", "XLootFrame" }
local function lootWindow()
    for _, name in ipairs(LOOT_FRAMES) do
        local f = _G[name]
        if type(f) == "table" and f.IsVisible and f:IsVisible() then return f end
    end
end

local function build()
    frame = CreateFrame("Frame", "TBDLootLootPanel", UIParent)
    frame:SetSize(330, 40 + ROWS * ROW_H)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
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
    frame.title:SetPoint("TOPLEFT", 10, -10)
    frame.title:SetText(L.TITLE .. " · " .. L.LOOT_HELP)
    frame.close = W.Button(frame, "×", 24, function() frame:Hide() end)
    frame.close:SetPoint("TOPRIGHT", -6, -6)
    frame.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, frame)
        r:SetSize(310, ROW_H - 4)
        r:SetPoint("TOPLEFT", 10, -34 - (i - 1) * ROW_H)
        r.icon = W.ItemIconButton(r, 30)
        r.icon:SetPoint("LEFT")
        r.name = W.Text(r, 12, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
        r.name:SetPoint("RIGHT", -112, 0)
        r.info = W.Text(r, 11, "dim")
        r.info:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 0)
        r.info:SetPoint("RIGHT", -112, 0)
        r.rolls = W.Button(r, L.RO_ROLLS, 52, function(self)
            local d = self.row.decision
            if d and ns.RollOff.CanStart(d) then ns.RollOff.Start(d.item, d.kind, d.allowed) end
        end, "primary")
        r.rolls:SetPoint("RIGHT", -56, 0)
        r.rolls:SetHeight(22)
        r.details = W.Button(r, L.DETAILS, 52, function(self)
            ns.LootTab.Show(self.row.item, self.row.slot)
        end)
        r.details:SetPoint("RIGHT")
        r.details:SetHeight(22)
        r.rolls.row, r.details.row = r, r
        frame.rows[i] = r
    end
    frame:Hide()
end

function Panel.Refresh()
    if not frame or not frame:IsShown() then return end
    local S = Store.State()
    local present = ns.Loot.Present()
    local n = 0
    for i, r in ipairs(frame.rows) do
        local s = ns.Loot.slots[i]
        r:SetShown(s ~= nil)
        if s then
            n = i
            local d = LR.Decide(S, s.item, present, Env.Now())
            r.item, r.slot, r.decision = s.item, s.slot, d
            r.icon:SetItem(s.item)
            r.name:SetText(W.ItemLink(s.item))
            local text
            if d.kind == "prio" then
                text = Theme.Color("accent2", L.PRIO_N:format(d.prio)) .. " " .. ns.UI.Names(d.allowed)
            else
                text = Theme.Color("warn", L.FREE_ROLL)
            end
            local ro = ns.RollOff.For(s.item)
            if ro then
                local res = ro.result or LR.Result(ro)
                local top = res.rolls[1]
                if top then
                    local mark = ro.ended and (res.tie and L.TIE or L.RO_WINNER_MARK) or L.RO_LEADING
                    text = text .. "  ·  " .. Theme.Color(ro.ended and "good" or "title", ("%s %s (%d)"):format(mark, ns.UI.Name(top.p), top.r))
                end
            end
            r.info:SetText(text)
            r.rolls:SetEnabled(ns.RollOff.CanStart(d))
        end
    end
    frame:SetHeight(40 + math.max(1, n) * ROW_H)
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
