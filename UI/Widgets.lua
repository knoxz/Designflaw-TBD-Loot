-- Small widget kit in the Void look: panels, borders, text, buttons, edit boxes, scroll lists, item lines, dialogs.
local _, ns = ...
local Theme = ns.Theme
local Env = ns.Env

local W = {}
ns.W = W

function W.Fill(frame, colorName, alpha, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints()
    Theme.Paint(t, colorName, alpha)
    return t
end

-- 1 px border made of four textures. Returns a table with :SetColor(name, alpha).
function W.Border(frame, colorName, alpha)
    local edges = {}
    local function edge(p1, p2, horizontal)
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horizontal then t:SetHeight(1) else t:SetWidth(1) end
        edges[#edges + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
    local b = {}
    function b:SetColor(name, a)
        for _, t in ipairs(edges) do Theme.Paint(t, name, a) end
    end
    b:SetColor(colorName or "borderDim", alpha)
    return b
end

function W.Panel(parent, colorName, borderName)
    local f = CreateFrame("Frame", nil, parent)
    f.bg = W.Fill(f, colorName or "panel")
    f.border = W.Border(f, borderName or "borderDim")
    return f
end

function W.Text(parent, size, colorName, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Theme.Font(fs, size, colorName)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

------------------------------------------------------------------------
-- Buttons: flat, violet on hover; "primary" is filled with the accent, "danger" is red.
------------------------------------------------------------------------
function W.Button(parent, label, width, onClick, style)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 110, 24)
    b.bg = W.Fill(b, style == "primary" and "accent" or "button", style == "primary" and 0.85 or 1)
    b.border = W.Border(b, style == "danger" and "bad" or (style == "primary" and "accent" or "border"), style == "danger" and 0.7 or 1)
    b.text = W.Text(b, 12, style == "primary" and "title" or "text", "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b.style = style
    b:SetScript("OnEnter", function(self)
        if not self:IsEnabled() then return end
        if self.style == "primary" then self.bg:SetAlpha(1) else Theme.Paint(self.bg, "buttonHover") end
        self.border:SetColor(self.style == "danger" and "bad" or "accent")
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        if self.style == "primary" then self.bg:SetAlpha(0.85) else Theme.Paint(self.bg, "button") end
        self.border:SetColor(self.style == "danger" and "bad" or (self.style == "primary" and "accent" or "border"), self.style == "danger" and 0.7 or 1)
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON or 1115)
        if onClick then onClick(self) end
    end)
    hooksecurefunc(b, "SetEnabled", function(self, enabled)
        self:SetAlpha(enabled and 1 or 0.4)
    end)
    function b:SetLabel(text) self.text:SetText(text) end
    function b:SetStyle(s)
        if self.style == s then return end
        self.style = s
        Theme.Paint(self.bg, s == "primary" and "accent" or "button", s == "primary" and 0.85 or 1)
        self.border:SetColor(s == "danger" and "bad" or (s == "primary" and "accent" or "border"), s == "danger" and 0.7 or 1)
        Theme.Font(self.text, 12, s == "primary" and "title" or "text")
    end
    return b
end

------------------------------------------------------------------------
-- Checkbox (REQ-UI-24): a flat box with a check mark. A click only calls onClick; the owner sets the mark with
-- :SetChecked from the saved state, so the box never shows a value that was not recorded.
------------------------------------------------------------------------
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

function W.Check(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(20, 20)
    b.bg = W.Fill(b, "field")
    b.border = W.Border(b, "border")
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetPoint("TOPLEFT", 2, -2)
    b.mark:SetPoint("BOTTOMRIGHT", -2, 2)
    b.mark:SetTexture(CHECK)
    b.mark:Hide()
    b:SetScript("OnEnter", function(self)
        if not self:IsEnabled() then return end
        Theme.Paint(self.bg, "fieldHover")
        self.border:SetColor("accent")
    end)
    b:SetScript("OnLeave", function(self)
        Theme.Paint(self.bg, "field")
        self.border:SetColor("border")
    end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON or 1115)
        if onClick then onClick(self) end
    end)
    hooksecurefunc(b, "SetEnabled", function(self, enabled)
        self:SetAlpha(enabled and 1 or 0.4)
    end)
    function b:SetChecked(on)
        self.checked = on and true or false
        self.mark:SetShown(self.checked)
    end
    return b
end

------------------------------------------------------------------------
-- Edit box with placeholder; shift-clicked item links go into the focused one.
------------------------------------------------------------------------
local focused

function W.Edit(parent, width, placeholder)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width or 160, 24)
    e:SetAutoFocus(false)
    e:SetTextInsets(8, 8, 0, 0)
    e:SetFont(Theme.FONT, 12, "")
    e:SetTextColor(unpack(Theme.C.text))
    e.bg = W.Fill(e, "field")
    e.border = W.Border(e, "border")
    e.hint = W.Text(e, 12, "dim")
    e.hint:SetPoint("LEFT", 8, 0)
    e.hint:SetText(placeholder or "")
    local function update(self) self.hint:SetShown(self:GetText() == "" and not self:HasFocus()) end
    e:SetScript("OnEditFocusGained", function(self)
        focused = self
        self.border:SetColor("accent")
        update(self)
    end)
    e:SetScript("OnEditFocusLost", function(self)
        if focused == self then focused = nil end
        self.border:SetColor("border")
        update(self)
    end)
    e:SetScript("OnTextChanged", update)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnHide", function(self) if self:HasFocus() then self:ClearFocus() end end)
    e:SetScript("OnEnterPressed", function(self)
        if self.onEnter then self.onEnter(self) end
        self:ClearFocus()
    end)
    return e
end

local lastLink, lastLinkTime
local function insertLink(link)
    if not focused or not link then return end
    if link == lastLink and lastLinkTime == GetTime() then return end
    lastLink, lastLinkTime = link, GetTime()
    if focused.freeText then -- a sentence: add the item's name, keep the rest
        focused:Insert(link:match("%[.-%]") or "")
        return
    end
    focused:SetText(link)
    focused:SetCursorPosition(0)
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", insertLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink) end

------------------------------------------------------------------------
-- Suggestion dropdown under an edit box (REQ-UI-13). source() returns candidate names.
-- Click or Tab fills the edit; edit.onPick(edit, name) runs after a pick.
------------------------------------------------------------------------
local suggestBox, SUGGEST_MAX, SUGGEST_H = nil, 8, 20

local function pick(edit, name)
    edit:SetText(name)
    edit:SetCursorPosition(#name)
    if suggestBox then suggestBox:Hide() end
    if edit.onPick then edit.onPick(edit, name) end
end

local function suggestFrame()
    if suggestBox then return suggestBox end
    local b = CreateFrame("Frame", "TBDLootSuggest", UIParent)
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    b:SetClampedToScreen(true)
    b:EnableMouse(true)
    W.Fill(b, "frame", 1)
    W.Border(b, "accent", 0.8)
    b.rows = {}
    for i = 1, SUGGEST_MAX do
        local r = CreateFrame("Button", nil, b)
        r:SetHeight(SUGGEST_H)
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * SUGGEST_H)
        r:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * SUGGEST_H)
        r.hover = W.Fill(r, "accent", 0.2, "ARTWORK")
        r.hover:Hide()
        r.text = W.Text(r, 12, "text")
        r.text:SetPoint("LEFT", 8, 0)
        r:SetScript("OnEnter", function(self) self.hover:Show() end)
        r:SetScript("OnLeave", function(self) self.hover:Hide() end)
        r:SetScript("OnClick", function(self)
            if b.owner and self.name then pick(b.owner, self.name) end
        end)
        b.rows[i] = r
    end
    b:Hide()
    suggestBox = b
    return b
end

function W.ShowSuggestions(edit)
    if not edit.suggest then return end
    local b = suggestFrame()
    local text = edit:GetText() or ""
    local list = ns.Names.Match(edit.suggest() or {}, text, SUGGEST_MAX)
    if #list == 0 or (#list == 1 and list[1] == text) then
        if b.owner == edit then b:Hide() end
        return
    end
    b.owner, b.first = edit, list[1]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -2)
    b:SetWidth(math.max(edit:GetWidth(), 180))
    b:SetHeight(#list * SUGGEST_H + 2)
    for i, r in ipairs(b.rows) do
        r.name = list[i]
        r:SetShown(list[i] ~= nil)
        if list[i] then r.text:SetText(ns.UI and ns.UI.Name(list[i]) or list[i]) end -- class colour (REQ-UI-19)
    end
    b:Show()
end

function W.SuggestShown(edit)
    return suggestBox ~= nil and suggestBox:IsShown() and suggestBox.owner == edit
end

function W.Suggest(edit, source)
    edit.suggest = source
    if edit.suggestHooked then return end
    edit.suggestHooked = true
    edit:HookScript("OnTextChanged", function(self, userInput)
        if userInput then W.ShowSuggestions(self) end
    end)
    local function hide(self)
        if suggestBox and suggestBox.owner == self then suggestBox:Hide() end
    end
    edit:HookScript("OnEditFocusLost", function(self)
        -- a click on a suggestion takes the focus first; let that click land
        if suggestBox and suggestBox.owner == self and suggestBox:IsMouseOver() then return end
        hide(self)
    end)
    edit:HookScript("OnHide", hide)
    edit:SetScript("OnTabPressed", function(self)
        if W.SuggestShown(self) and suggestBox.first then pick(self, suggestBox.first) end
    end)
end

------------------------------------------------------------------------
-- Scroll area with a slim violet thumb: mouse wheel, drag the thumb, or click the bar (REQ-UI-26).
------------------------------------------------------------------------
function W.Scroll(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, s)
    content:SetSize(1, 1)
    s:SetScrollChild(content)
    s.content = content
    -- the track fills the 8 px the content leaves free; the thumb in it is drawn slimmer
    local track = CreateFrame("Frame", nil, s)
    track:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
    track:SetWidth(8)
    track:SetHitRectInsets(0, -4, 0, 0) -- easier to hit: also a little right of the bar
    track:EnableMouse(true)
    local thumb = track:CreateTexture(nil, "OVERLAY")
    s.track, s.thumb = track, thumb
    local grab -- while dragging: how far below the thumb's top edge the mouse holds it

    local function paint()
        local active = grab or track.hovered
        Theme.Paint(thumb, "accent", active and 1 or 0.6)
        thumb:SetWidth(active and 6 or 4)
    end
    paint()

    -- height of the view, height of the thumb, largest scroll offset
    local function metrics()
        local view, total = s:GetHeight(), content:GetHeight()
        local h = total > 0 and math.min(view, math.max(20, view * view / total)) or view
        return view, h, math.max(0, total - view)
    end

    local function layout()
        local view, h, max = metrics()
        if s:GetVerticalScroll() > max then s:SetVerticalScroll(max) end
        if max <= 0 or view <= 0 then
            track:Hide()
            return
        end
        track:Show()
        thumb:SetHeight(h)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -(view - h) * s:GetVerticalScroll() / max)
    end
    s.Layout = layout

    local function scrollTo(v)
        local _, _, max = metrics()
        s:SetVerticalScroll(math.min(max, math.max(0, v)))
        layout()
    end

    -- how far the mouse is below the top of the track
    local function mouseY()
        local top = track:GetTop()
        if not top then return nil end
        local _, y = GetCursorPosition()
        return top - y / track:GetEffectiveScale()
    end
    local function drag()
        local y = mouseY()
        local view, h, max = metrics()
        if not y or view <= h then return end
        scrollTo((y - grab) / (view - h) * max)
    end
    local function release()
        grab = nil
        track:SetScript("OnUpdate", nil)
        paint()
    end
    track:SetScript("OnMouseDown", function(_, button)
        local y = mouseY()
        local view, h, max = metrics()
        if button ~= "LeftButton" or not y or max <= 0 then return end
        local thumbTop = (view - h) * s:GetVerticalScroll() / max
        -- on the thumb: keep hold of that spot; beside it: the thumb jumps to the mouse
        grab = (y >= thumbTop and y <= thumbTop + h) and (y - thumbTop) or h / 2
        paint()
        drag()
        track:SetScript("OnUpdate", function()
            if IsMouseButtonDown("LeftButton") then drag() else release() end
        end)
    end)
    track:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then release() end
    end)
    track:SetScript("OnEnter", function() track.hovered = true; paint() end)
    track:SetScript("OnLeave", function() track.hovered = nil; paint() end)
    track:SetScript("OnHide", function() track.hovered = nil; release() end)

    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        scrollTo(self:GetVerticalScroll() - delta * 40)
    end)
    s:SetScript("OnSizeChanged", function(self, w)
        content:SetWidth(math.max(1, w - 8))
        layout()
    end)
    function s:SetContentHeight(h)
        content:SetWidth(math.max(1, (s:GetWidth() or 0) - 8))
        content:SetHeight(math.max(1, h))
        layout()
    end
    return s
end

------------------------------------------------------------------------
-- Pooled rows in a scroll area. build(row) once per row, fill(row, data, index) per refresh.
------------------------------------------------------------------------
function W.List(parent, rowHeight, build, fill)
    local scroll = W.Scroll(parent)
    local rows = {}
    scroll.rows = rows
    function scroll:SetData(data)
        for i, item in ipairs(data) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Button", nil, scroll.content)
                row:SetHeight(rowHeight)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
                row:SetPoint("TOPRIGHT", 0, -(i - 1) * rowHeight)
                row.stripe = W.Fill(row, "panel", (i % 2 == 0) and 0.35 or 0)
                row.hover = W.Fill(row, "accent", 0.08, "ARTWORK")
                row.hover:Hide()
                row:SetScript("OnEnter", function(self) self.hover:Show() end)
                row:SetScript("OnLeave", function(self) self.hover:Hide() end)
                build(row)
                rows[i] = row
            end
            row:Show()
            fill(row, item, i)
        end
        for i = #data + 1, #rows do rows[i]:Hide() end
        scroll:SetContentHeight(#data * rowHeight)
    end
    return scroll
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
local pendingItems, known = {}, {}

-- Link of a cached item, or a placeholder; refreshes the UI once the item loads (asynchronously,
-- never from inside a refresh, so a load callback that fires at once can't recurse).
function W.ItemLink(id)
    if not id then return "?" end
    if known[id] then return known[id] end
    local _, link, quality = Env.ItemInfo(id)
    if link then
        known[id] = Env.ColorLink(link, quality)
        return known[id]
    end
    if not pendingItems[id] then
        pendingItems[id] = true
        Env.WithItem(id, function(name, loadedLink)
            known[id] = loadedLink or (name and ("[" .. name .. "]"))
            C_Timer.After(0, function()
                if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
            end)
        end)
    end
    return Theme.Color("dim", "[" .. id .. "]")
end

function W.ItemIcon(id)
    return Env.ItemIcon(id)
end

-- Item tooltip for an item ID (REQ-UI-20). mark: true/false adds the received line of a BiS item (REQ-UI-16).
-- anchor: optional GameTooltip anchor, "ANCHOR_RIGHT" by default.
function W.ItemTooltip(owner, id, mark, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. id)
    if mark == true then
        GameTooltip:AddLine(Theme.Color("good", ns.L.ICON_RECEIVED))
    elseif mark == false then
        GameTooltip:AddLine(Theme.Color("dim", ns.L.ICON_OPEN))
    end
    GameTooltip:Show()
end

-- Put an item's link into the chat box (shift-click). item: an ID or a full link.
function W.ChatLink(item)
    local link = item
    if type(item) == "number" then
        local _, l, quality = Env.ItemInfo(item)
        link = Env.ColorLink(l, quality)
    end
    if not link then return end
    if ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    elseif ChatFrameUtil and ChatFrameUtil.InsertLink then
        ChatFrameUtil.InsertLink(link)
    end
end

-- Item links inside the frame's own font strings show the item tooltip on hover and go into the chat box on
-- shift-click (REQ-UI-20). Works without EnableMouse, so the frame doesn't start catching clicks. When the
-- mouse leaves a link but is still on the frame, the frame's own OnEnter runs again (row tooltips come back).
local function itemLink(link) return type(link) == "string" and link:match("^item:") ~= nil end

function W.ItemHover(frame)
    if frame.itemHover or not frame.SetHyperlinksEnabled then return frame end
    frame.itemHover = true
    frame:SetHyperlinksEnabled(true)
    frame:SetScript("OnHyperlinkEnter", function(self, link)
        if not itemLink(link) then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end)
    frame:SetScript("OnHyperlinkLeave", function(self)
        GameTooltip:Hide()
        local enter = self:GetScript("OnEnter")
        if enter and self.IsMouseOver and self:IsMouseOver() then enter(self) end
    end)
    frame:SetScript("OnHyperlinkClick", function(_, link, text)
        if itemLink(link) and IsModifiedClick and IsModifiedClick("CHATLINK") then W.ChatLink(text) end
    end)
    return frame
end

-- Icon with tooltip; :SetItem(id, mark). mark: true = received BiS item (green check badge and
-- ring), false = open BiS item (plain), "selected" = picked item (accent ring), nil = plain (REQ-UI-16).
function W.ItemIconButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    -- the ring sits outside the icon, so the icon never hides it
    b.ring = b:CreateTexture(nil, "BACKGROUND")
    b.ring:SetPoint("TOPLEFT", -2, 2)
    b.ring:SetPoint("BOTTOMRIGHT", 2, -2)
    b.ring:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.border = W.Border(b, "borderDim")
    local badge = math.max(12, math.floor(size * 0.6))
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetSize(badge, badge)
    b.check:SetPoint("BOTTOMRIGHT", math.floor(badge / 4), -math.floor(badge / 4))
    b.check:SetTexture(CHECK)
    b.check:Hide()
    b:SetScript("OnEnter", function(self)
        if self.item then W.ItemTooltip(self, self.item, self.mark) end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        if self.item and IsModifiedClick("CHATLINK") then W.ChatLink(self.item) end
    end)
    function b:SetItem(id, mark)
        self.item, self.mark = id, mark
        self.icon:SetTexture(W.ItemIcon(id))
        local ring = (mark == true and "good") or (mark == "selected" and "accent") or nil
        if ring then Theme.Paint(self.ring, ring) end
        self.ring:SetShown(ring ~= nil)
        self.check:SetShown(mark == true)
        self.border:SetColor(ring or "borderDim")
        W.ItemLink(id)
    end
    return b
end

------------------------------------------------------------------------
-- Item flyout (REQ-UI-21): a panel next to an anchor listing items with icon, name and received state, each
-- with its item tooltip. W.ItemFlyout(anchor, title, items) with items = { { id = n, mark = true/false/nil } }.
-- It stays open while the mouse is over the anchor or the panel and closes shortly after it leaves both.
------------------------------------------------------------------------
local flyout
local FLY_W, FLY_ROW = 280, 26

local function flyoutRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(FLY_ROW)
    r.hover = W.Fill(r, "accent", 0.12, "ARTWORK")
    r.hover:Hide()
    r.icon = W.ItemIconButton(r, 20)
    r.icon:SetPoint("LEFT", 6, 0)
    r.icon:EnableMouse(false) -- the row shows the tooltip
    r.name = W.Text(r, 12, "text")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
    r.name:SetPoint("RIGHT", -96, 0)
    r.state = W.Text(r, 11, "dim", "RIGHT")
    r.state:SetPoint("RIGHT", -8, 0)
    r.state:SetWidth(86)
    r:SetScript("OnEnter", function(self)
        self.hover:Show()
        if not self.item then return end
        GameTooltip:SetOwner(flyout, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", flyout, "TOPRIGHT", 4, 0)
        GameTooltip:SetHyperlink("item:" .. self.item)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self)
        if self.item and IsModifiedClick("CHATLINK") then W.ChatLink(self.item) end
    end)
    return r
end

function W.ItemFlyout(anchor, title, items)
    if not flyout then
        flyout = CreateFrame("Frame", "TBDLootItemFlyout", UIParent)
        flyout:SetFrameStrata("FULLSCREEN_DIALOG")
        flyout:SetClampedToScreen(true)
        flyout:EnableMouse(true)
        W.Fill(flyout, "frame", 1)
        W.Border(flyout, "accent", 0.8)
        flyout.title = W.Text(flyout, 12, "title")
        flyout.title:SetPoint("TOPLEFT", 8, -8)
        flyout.title:SetPoint("TOPRIGHT", -8, -8)
        flyout.rows = {}
        flyout:SetScript("OnUpdate", function(self, elapsed)
            local a = self.anchor
            if a and a:IsVisible() and (a:IsMouseOver() or self:IsMouseOver()) then
                self.away = 0
                return
            end
            self.away = (self.away or 0) + elapsed
            if self.away > 0.25 or not (a and a:IsVisible()) then
                self:Hide()
                self.anchor = nil
                if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
            end
        end)
    end
    local f = flyout
    f.anchor, f.away = anchor, 0
    f:SetScale(anchor:GetEffectiveScale() / UIParent:GetEffectiveScale())
    f.title:SetText(title or "")
    for i, it in ipairs(items) do
        local r = f.rows[i]
        if not r then
            r = flyoutRow(f)
            r:SetPoint("TOPLEFT", 1, -26 - (i - 1) * FLY_ROW)
            r:SetPoint("TOPRIGHT", -1, -26 - (i - 1) * FLY_ROW)
            f.rows[i] = r
        end
        r.item = it.id
        r.icon:SetItem(it.id, it.mark)
        r.name:SetText(W.ItemLink(it.id))
        if it.mark == true then
            r.state:SetText(Theme.Color("good", ns.L.ICON_RECEIVED))
        elseif it.mark == false then
            r.state:SetText(Theme.Color("dim", ns.L.ICON_OPEN))
        else
            r.state:SetText("")
        end
        r:Show()
    end
    for i = #items + 1, #f.rows do f.rows[i]:Hide() end
    f:SetSize(FLY_W, 32 + #items * FLY_ROW)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, 0)
    f:Show()
    return f
end

------------------------------------------------------------------------
-- Confirm dialog (themed). input: show an edit box and pass its text to onYes.
-- reason: the edit box takes a required free text (REQ-BIS-16); "Yes" waits for it and onYes gets it cleaned.
------------------------------------------------------------------------
local dialog

local function updateYes()
    dialog.yes:SetEnabled(not dialog.reason or ns.Rules.CleanReason(dialog.edit:GetText()) ~= nil)
end

function W.Confirm(text, onYes, input, suggest, reason)
    if not dialog then
        dialog = CreateFrame("Frame", "TBDLootConfirm", UIParent)
        dialog:SetSize(380, 150)
        dialog:SetPoint("CENTER", 0, 120)
        dialog:SetFrameStrata("FULLSCREEN") -- above windows that ask (REQ-UI-29), below the suggestions
        dialog:EnableMouse(true)
        W.Fill(dialog, "frame", 1)
        W.Border(dialog, "accent", 0.9)
        local glow = dialog:CreateTexture(nil, "BORDER")
        glow:SetPoint("TOPLEFT", 1, -1)
        glow:SetPoint("TOPRIGHT", -1, -1)
        glow:SetHeight(40)
        Theme.Fade(glow, "accent", "VERTICAL", 0, 0.14)
        dialog.text = W.Text(dialog, 13, "text", "CENTER")
        dialog.text:SetPoint("TOPLEFT", 16, -18)
        dialog.text:SetPoint("TOPRIGHT", -16, -18)
        dialog.text:SetWordWrap(true)
        dialog.edit = W.Edit(dialog, 240, "")
        dialog.edit:SetPoint("BOTTOM", 0, 50)
        dialog.yes = W.Button(dialog, ns.L.YES, 110, function()
            local typed = dialog.edit:GetText()
            if dialog.reason then typed = ns.Rules.CleanReason(typed) end
            dialog:Hide()
            if dialog.onYes then dialog.onYes(typed) end
        end, "primary")
        dialog.yes:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -6, 14)
        dialog.no = W.Button(dialog, ns.L.CANCEL, 110, function() dialog:Hide() end)
        dialog.no:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 6, 14)
        dialog.edit:HookScript("OnTextChanged", updateYes)
        tinsert(UISpecialFrames, "TBDLootConfirm")
        W.ItemHover(dialog) -- item links in the question (REQ-UI-20)
    end
    dialog.text:SetText(text)
    dialog.onYes = onYes
    dialog.reason = reason
    dialog.edit.freeText = reason
    dialog.edit:SetMaxLetters(reason and ns.Rules.REASON_LETTERS or 0)
    dialog.edit:SetWidth(reason and 340 or 240)
    dialog.edit.hint:SetText(reason and ns.L.REASON or "")
    dialog.edit:SetShown(input ~= nil)
    dialog.edit:SetText(type(input) == "string" and input or "")
    if suggest then W.Suggest(dialog.edit, suggest) else dialog.edit.suggest = nil end
    -- taller for a long question, e.g. one that names players (REQ-LOOT-57)
    dialog:SetHeight(math.max(input and 170 or 140, (dialog.text:GetStringHeight() or 0) + (input and 100 or 70)))
    updateYes()
    dialog:Show()
    if reason then dialog.edit:SetFocus() end
end
