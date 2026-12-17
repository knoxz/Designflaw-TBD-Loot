-- Roll request popup (REQ-LOOT-11) and Designflaw <TBD> Loot's own group-loot roll bars (REQ-LOOT-30).
-- Own frames only, so they look and work the same with any UI (Blizzard, ElvUI, EllesmereUI ...).
local _, ns = ...
local Theme, W, Env, Store, L = ns.Theme, ns.W, ns.Env, ns.Store, ns.L

local RollUI = { bars = {} }
ns.RollUI = RollUI

local function movable(f, key)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        Store.DB().ui[key] = { point, rel, x, y }
    end)
end

local function place(f, key, default)
    local p = Store.DB() and Store.DB().ui[key]
    f:ClearAllPoints()
    if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint(unpack(default)) end
end

local function card(name, w, h)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h)
    f:SetFrameStrata("DIALOG")
    W.Fill(f, "frame", 0.96)
    W.Border(f, "accent", 0.9)
    f.icon = W.ItemIconButton(f, 36)
    f.icon:SetPoint("TOPLEFT", 10, -10)
    f.title = W.Text(f, 13, "title")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetPoint("RIGHT", -10, 0)
    f.status = W.Text(f, 11, "text")
    f.status:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.status:SetPoint("RIGHT", -10, 0)
    f.status:SetWordWrap(true)
    f.bar = f:CreateTexture(nil, "ARTWORK")
    f.bar:SetPoint("BOTTOMLEFT", 1, 1)
    f.bar:SetHeight(3)
    Theme.Paint(f.bar, "accent", 0.9)
    W.ItemHover(f) -- the item name in the title (REQ-UI-20)
    f:Hide()
    return f
end

local function timerBar(f, untilT, total)
    f:SetScript("OnUpdate", function(self)
        local left = untilT - GetTime()
        if left <= 0 then
            self:SetScript("OnUpdate", nil)
            if self.onTimeout then self.onTimeout() end
            return
        end
        self.bar:SetWidth(math.max(1, (self:GetWidth() - 2) * left / total))
    end)
end

------------------------------------------------------------------------
-- Roll request popup
------------------------------------------------------------------------
local popup
function RollUI.ShowRequest(r)
    if not popup then
        popup = card("TBDLootRollPopup", 330, 96)
        movable(popup, "rollPopup")
        popup.ms = W.Button(popup, L.RO_BTN_MS, 96, function() ns.RollOff.RollMine(false) end, "primary")
        popup.ms:SetPoint("BOTTOMLEFT", 56, 10)
        popup.os = W.Button(popup, L.RO_BTN_OS, 96, function() ns.RollOff.RollMine(true) end)
        popup.os:SetPoint("LEFT", popup.ms, "RIGHT", 8, 0)
        popup.close = W.Button(popup, "×", 24, function() RollUI.HideRequest() end)
        popup.close:SetPoint("TOPRIGHT", -6, -6)
        popup.onTimeout = function() RollUI.HideRequest() end
        tinsert(UISpecialFrames, "TBDLootRollPopup")
    end
    place(popup, "rollPopup", { "CENTER", UIParent, "CENTER", 0, 180 })
    popup.icon:SetItem(r.item)
    popup.title:SetText(ns.UI.ItemCount(r.item, r.n))
    local top = r.n > 1 and (" " .. L.RO_TOP_N:format(r.n, r.n)) or "" -- REQ-LOOT-61
    if r.kind == "prio" then
        popup.status:SetText(L.RO_YOUR_TURN:format(ns.UI.Names(r.allowed)) .. top)
        popup.ms:SetLabel(L.RO_BTN_ROLL)
        popup.os:Hide()
    else
        popup.status:SetText(L.RO_FREE_STATUS .. top)
        popup.ms:SetLabel(L.RO_BTN_MS)
        popup.os:Show()
    end
    popup:SetHeight(60 + math.max(36, (popup.status:GetStringHeight() or 0) + 22)) -- a long text needs more room
    timerBar(popup, r.until_, r.secs)
    popup:Show()
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end

function RollUI.HideRequest()
    if popup then
        popup:SetScript("OnUpdate", nil)
        popup:Hide()
    end
end

------------------------------------------------------------------------
-- Group loot bars, stacked (REQ-LOOT-30)
------------------------------------------------------------------------
local anchor
local function layout()
    local i = 0
    for _, b in pairs(RollUI.bars) do
        if b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("TOP", anchor, "TOP", 0, -i * 104)
            i = i + 1
        end
    end
end

local pool = {}
local function newBar()
    local b = table.remove(pool)
    if b then return b end
    b = card(nil, 340, 98)
    b:SetParent(anchor)
    b.need = W.Button(b, L.GL_NEED, 90, function(self) ns.GroupLoot.Choose(self.bar.rollID, ns.GroupLoot.NEED) end, "primary")
    b.need:SetPoint("BOTTOMLEFT", 56, 10)
    b.greed = W.Button(b, L.GL_GREED, 90, function(self) ns.GroupLoot.Choose(self.bar.rollID, ns.GroupLoot.GREED) end)
    b.greed:SetPoint("LEFT", b.need, "RIGHT", 6, 0)
    b.pass = W.Button(b, L.GL_PASS, 80, function(self) ns.GroupLoot.Choose(self.bar.rollID, ns.GroupLoot.PASS) end)
    b.pass:SetPoint("LEFT", b.greed, "RIGHT", 6, 0)
    -- REQ-TEST-05: play a player who ignores the gate (simulated rolls only)
    b.force = W.Button(b, L.TEST_NEED_ANYWAY, 120, function(self) ns.GroupLoot.Choose(self.bar.rollID, ns.GroupLoot.NEED, true) end, "danger")
    b.force:SetPoint("TOPRIGHT", -8, -8)
    b.force:SetHeight(20)
    b.need.bar, b.greed.bar, b.pass.bar, b.force.bar = b, b, b, b
    return b
end

function RollUI.ShowBar(entry)
    if not anchor then
        anchor = CreateFrame("Frame", "TBDLootRollBars", UIParent)
        anchor:SetSize(340, 20)
        movable(anchor, "rollBars")
        place(anchor, "rollBars", { "TOP", UIParent, "TOP", 0, -160 })
    end
    local b = newBar()
    b.rollID = entry.rollID
    b.icon:SetItem(entry.item)
    b.title:SetText(W.ItemLink(entry.item))
    local names = ns.UI.Names(entry.allowed)
    if entry.decision.kind == "prio" then
        b.status:SetText(entry.gateNeed and Theme.Color("warn", L.GL_RESERVED:format(names, entry.decision.prio))
            or Theme.Color("good", L.GL_YOU_MAY:format(entry.decision.prio)))
    else
        b.status:SetText(L.GL_FREE)
    end
    b.need:SetEnabled(not entry.gateNeed and entry.canNeed ~= false)
    b.force:SetShown(entry.simulated and entry.gateNeed or false)
    b.title:SetText((entry.simulated and Theme.Color("warn", "[Test] ") or "") .. W.ItemLink(entry.item))
    local total = 60
    if GetLootRollTimeLeft then
        local ms = Env.Safe(GetLootRollTimeLeft(entry.rollID))
        if type(ms) == "number" and ms > 0 then total = ms / 1000 end
    end
    b.onTimeout = function() RollUI.HideBar(entry.rollID) end
    timerBar(b, GetTime() + total, total)
    RollUI.bars[entry.rollID] = b
    b:Show()
    layout()
end

function RollUI.HideBar(rollID)
    local b = RollUI.bars[rollID]
    if not b then return end
    RollUI.bars[rollID] = nil
    b:SetScript("OnUpdate", nil)
    b:Hide()
    pool[#pool + 1] = b
    layout()
end
