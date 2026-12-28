-- Window with one player's items outside the prio (REQ-UI-29). Everyone sees it; the owner and officers ignore,
-- remove and add items (REQ-ITEM-26..28).
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI -- Store: the view (REQ-UI-31)

local Other = {}
ns.OtherItems = Other

local WIDTH, HEIGHT, PAD, ROW_H = 500, 380, 12, 36
local frame, player
local showHidden = false

-- The rows: what counts, then, with showHidden, what was removed from this player and what is ignored for everyone.
local function rows(S)
    local out = {}
    local counted, removed = Q.OtherItems(S, player)
    local ignored = Q.IgnoredItems(S)
    for _, e in ipairs(counted) do out[#out + 1] = e end
    if showHidden then
        for _, e in ipairs(removed) do
            out[#out + 1] = { item = e.item, key = e.key, t = e.t, by = e.by, state = "removed" }
        end
        for _, item in ipairs(ignored) do out[#out + 1] = { item = item, state = "ignored" } end
    end
    return out, #counted, #removed + #ignored
end

local function setRemoved(key, removed)
    Store.Author("OTHER_REMOVE", { key = key, player = player, removed = removed })
end

local function buildRow(row)
    row.icon = W.ItemIconButton(row, 24)
    row.icon:SetPoint("LEFT", 6, 0)
    row.name = W.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", 40, -5)
    row.info = W.Text(row, 11, "dim")
    row.info:SetPoint("TOPLEFT", 40, -20)
    W.ItemHover(row)
    row.remove = W.Button(row, L.REMOVE, 88, function(self) setRemoved(self.entry.key, true) end, "danger")
    row.remove:SetPoint("RIGHT", -6, 0)
    row.remove:SetHeight(20)
    row.remove.tooltip = L.OTHER_REMOVE_TIP
    row.ignore = W.Button(row, L.OTHER_IGNORE, 88, function(self)
        local item = self.entry.item
        UI.Confirm(L.CONFIRM_OTHER_IGNORE:format(W.ItemLink(item)), function()
            Store.Author("OTHER_IGNORE", { item = item, ignored = true })
        end)
    end)
    row.ignore:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
    row.ignore:SetHeight(20)
    row.ignore.tooltip = L.OTHER_IGNORE_TIP
    row.back = W.Button(row, L.OTHER_BACK, 120, function(self)
        local e = self.entry
        if e.state == "ignored" then
            Store.Author("OTHER_IGNORE", { item = e.item, ignored = false })
        else
            setRemoved(e.key, false)
        end
    end)
    row.back:SetPoint("RIGHT", -6, 0)
    row.back:SetHeight(20)
end

local function fillRow(row, e)
    local staff = Store.IsStaff()
    local textW = WIDTH - 2 * PAD - 54 - (staff and 190 or 0) -- left of the buttons
    row.name:SetWidth(textW)
    row.info:SetWidth(textW)
    row.icon:SetItem(e.item)
    row.name:SetText(W.ItemLink(e.item))
    local info = {}
    if e.t then info[1] = UI.Time(e.t) end
    if e.by then info[#info + 1] = L.ADDED_BY:format(UI.Name(e.by)) end
    if e.state == "removed" then info[#info + 1] = Theme.Color("warn", L.MARK_REMOVED) end
    if e.state == "ignored" then info[#info + 1] = Theme.Color("warn", L.OTHER_IGNORED) end
    row.info:SetText(table.concat(info, "  ·  "))
    for _, b in ipairs({ row.remove, row.ignore, row.back }) do
        b.entry = e
        b:SetEnabled(Store.ready)
    end
    row.remove:SetShown(staff and not e.state)
    row.ignore:SetShown(staff and not e.state)
    row.back:SetShown(staff and e.state ~= nil)
end

local function add()
    if not Store.IsStaff() or not Store.ready then return end
    local item = Env.ParseItem(frame.edit:GetText())
    if not item then return Env.Print(L.ADD_ITEM_HINT) end
    if Store.State().ignored[item] then return Env.Print(L.OTHER_IS_IGNORED:format(W.ItemLink(item))) end
    if Store.Author("OTHER_ADD", { player = player, item = item }) then frame.edit:SetText("") end
end

local function build()
    frame = CreateFrame("Frame", "TBDLootOtherItems", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", 0, -60)
    frame:SetFrameStrata("DIALOG") -- above the main window and the loot panel, below questions
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "TBDLootOtherItems")
    W.Fill(frame, "frame", 1)
    W.Border(frame, "accent", 0.9)
    frame.title = W.Text(frame, 13, "title")
    frame.title:SetPoint("TOPLEFT", PAD, -12)
    frame.title:SetWidth(WIDTH - PAD - 40)
    frame.close = W.Button(frame, "×", 24, function() frame:Hide() end)
    frame.close:SetPoint("TOPRIGHT", -6, -6)
    frame.list = W.List(frame, ROW_H, buildRow, fillRow)
    frame.list:SetPoint("TOPLEFT", PAD, -38)
    frame.list:SetPoint("BOTTOMRIGHT", -PAD, 78)
    frame.empty = W.Text(frame, 12, "dim")
    frame.empty:SetPoint("TOPLEFT", PAD + 6, -48)
    frame.empty:SetText(L.OTHER_EMPTY)
    frame.hidden = W.Button(frame, "", 220, function()
        showHidden = not showHidden
        Other.Refresh()
    end)
    frame.hidden:SetPoint("BOTTOMLEFT", PAD, 44)
    frame.edit = W.Edit(frame, 340, L.ADD_ITEM_HINT)
    frame.edit:SetPoint("BOTTOMLEFT", PAD, 12)
    frame.edit.onEnter = add
    frame.add = W.Button(frame, L.ADD_ITEM, 110, add, "primary")
    frame.add:SetPoint("LEFT", frame.edit, "RIGHT", 8, 0)
    frame:Hide()
end

function Other.Refresh()
    if not frame or not frame:IsShown() then return end
    local S = Store.State()
    if not S.roster or Store.IsOutsider() then return frame:Hide() end
    local staff = Store.IsStaff()
    local data, counted, hidden = rows(S)
    frame.title:SetText(L.OTHER_TITLE:format(UI.Name(player), counted))
    frame.empty:SetShown(#data == 0)
    frame.hidden:SetShown(hidden > 0)
    frame.hidden:SetLabel((showHidden and L.OTHER_HIDE or L.OTHER_SHOW):format(hidden))
    frame.edit:SetShown(staff)
    frame.add:SetShown(staff)
    frame.add:SetEnabled(Store.ready)
    frame.list:SetData(data)
end

function Other.Hide()
    if frame then frame:Hide() end
end

function Other.Show(name)
    if not name then return end
    if not frame then build() end
    if player ~= name then
        frame.edit:SetText("")
        showHidden = false
    end
    player = name
    frame:Show()
    Other.Refresh()
end

-- The clickable number of a player's line: :SetPlayer(name, format) shows it, :SetPlayer(nil) hides it. Hovering it
-- keeps the line's own hover and tooltip.
function Other.Button(row, width, size)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(width, 20)
    b.hover = W.Fill(b, "accent", 0.25)
    b.hover:Hide()
    b.text = W.Text(b, size or 12, "accent")
    b.text:SetPoint("LEFT", 0, 0)
    b.text:SetWidth(width)
    local function rowScript(name)
        local fn = row:GetScript(name)
        if fn then fn(row) end
    end
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        rowScript("OnEnter")
    end)
    b:SetScript("OnLeave", function(self)
        self.hover:Hide()
        rowScript("OnLeave")
    end)
    b:SetScript("OnClick", function(self) Other.Show(self.player) end)
    function b:SetPlayer(name, format)
        self.player = name
        self:SetShown(name ~= nil)
        if name then self.text:SetText((format or "%d"):format(#Q.OtherItems(Store.State(), name))) end
    end
    return b
end

Env.On("TBD_STATE", Other.Refresh)
Env.On("TBD_CLASSES", Other.Refresh)
