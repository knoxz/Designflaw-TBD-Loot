-- Roster tab (REQ-UI-03): roster members with attendance, tier, received, penalty and list;
-- staff keep the member list (REQ-ROLE-10, REQ-RAID-14), the owner keeps the officers.
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI, Names = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI, ns.Names -- Store: the view (REQ-UI-31)

local COLS = {
    { key = "COL_PLAYER", x = 6, w = 158 },
    { key = "COL_ATTENDANCE", x = 168, w = 78 },
    { key = "COL_BENCH", x = 250, w = 50 }, -- REQ-UI-32
    { key = "COL_TIER", x = 304, w = 36 },
    { key = "COL_RECEIVED", x = 344, w = 60 },
    { key = "COL_OTHER", x = 408, w = 44 }, -- REQ-UI-28
    { key = "COL_PENALTY", x = 468, w = 30 },
    { key = "COL_PRIO", x = 502, w = 42 },
    { key = "COL_LIST", x = 548, w = 170 },
}
-- REQ-UI-33: sortable columns: the row's field, and whether the first click puts the highest value on top
local SORTS = {
    COL_PLAYER = { field = "player" }, COL_PRIO = { field = "base" },
    COL_BENCH = { field = "bench", desc = true }, COL_OTHER = { field = "other", desc = true },
}
local sortKey, sortDesc = "COL_PRIO", false -- until /reload

local function sortBy(key)
    if key == sortKey then
        sortDesc = not sortDesc
    else
        sortKey, sortDesc = key, SORTS[key].desc == true
    end
    UI.Refresh()
end

-- REQ-UI-21: the list column holds as many icons as fit before the remove button; longer lists end in a "+n" chip.
local MAX_ICONS = 7
local ICON, ICON_STEP = 22, 28
local LIST_X = COLS[#COLS].x + 2 -- room for the received ring (REQ-UI-16)
local ROW_W = 742 -- the row's width in the window, used until the row knows its own

-- How many icons fit in a row: up to the remove button (staff) or the row's right edge.
local function iconsThatFit(row, staff)
    local w = row:GetWidth()
    if type(w) ~= "number" or w < 300 then w = ROW_W end
    local right = w - (staff and 36 or 6)
    return math.max(1, math.min(MAX_ICONS, math.floor((right - LIST_X - ICON) / ICON_STEP) + 1))
end

local function inGuild(name)
    if Store.Guild() ~= ns.Store.Guild() then return true end -- viewing another guild's roster (REQ-UI-31)
    local names = Env.GuildNames()
    if #names == 0 then return true end -- guild roster not loaded yet: don't flag anyone
    for _, n in ipairs(names) do
        if n == name then return true end
    end
    return false
end

-- REQ-UI-13: guild and group members who are not on the roster; the owner (officer controls) sees everyone.
local function candidates()
    local S = Store.State()
    local all = Store.IsOwner()
    local out = {}
    for _, src in ipairs({ Env.GuildNames(), Env.GroupNames() }) do
        for _, n in ipairs(src) do
            if all or not Q.IsMember(S, n) then out[#out + 1] = n end
        end
    end
    return out
end

-- Full "First Last" from the field; a first name resolves against the suggestions and the roster.
local function target(f)
    local n = Env.Normalize(f.name:GetText())
    if not n then return nil end
    if n:find(" ", 1, true) then return n end
    local known = candidates()
    for _, p in ipairs(Q.Raiders(Store.State())) do known[#known + 1] = p end
    n = Names.ResolveFirst(n, known)
    if n and n:find(" ", 1, true) then return n end
    Env.Print(L.NEED_FULL_NAME)
    return nil
end

local function build(f)
    -- staff controls: members (row 1), officers for the owner (row 2)
    f.bar = CreateFrame("Frame", nil, f)
    f.bar:SetPoint("TOPLEFT")
    f.bar:SetPoint("TOPRIGHT")
    f.bar:SetHeight(62)
    f.name = W.Edit(f.bar, 190, L.PLAYER_NAME)
    f.name:SetPoint("TOPLEFT")
    W.Suggest(f.name, candidates)
    local function addMember()
        local p = target(f)
        if not p then return end
        if Q.IsMember(Store.State(), p) then
            Env.Print(L.ALREADY_MEMBER:format(p))
        elseif Store.Author("MEMBER_ADD", { players = { p } }) then
            f.name:SetText("")
        end
    end
    f.addMember = W.Button(f.bar, L.ADD_MEMBER, 130, addMember, "primary")
    f.addMember:SetPoint("LEFT", f.name, "RIGHT", 8, 0)
    f.name.onEnter = addMember
    f.fill = W.Button(f.bar, L.FILL_FROM_RAID, 150, function() ns.Raid.Fill() end)
    f.fill:SetPoint("LEFT", f.addMember, "RIGHT", 6, 0)
    f.fill.tooltip = L.FILL_TOOLTIP

    f.addOfficer = W.Button(f.bar, L.ADD_OFFICER, 130, function()
        local p = target(f)
        if p then Store.Author("OFFICER_ADD", { player = p }) end
    end)
    f.addOfficer:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -6)
    f.removeOfficer = W.Button(f.bar, L.REMOVE_OFFICER, 130, function()
        local p = target(f)
        if p then Store.Author("OFFICER_REMOVE", { player = p }) end
    end)
    f.removeOfficer:SetPoint("LEFT", f.addOfficer, "RIGHT", 6, 0)
    f.transfer = W.Button(f.bar, L.TRANSFER_OWNER, 140, function()
        local p = target(f)
        if p then UI.Confirm(L.CONFIRM_TRANSFER:format(p), function() Store.Author("OWNER_TRANSFER", { to = p }) end) end
    end, "danger")
    f.transfer:SetPoint("LEFT", f.removeOfficer, "RIGHT", 6, 0)

    f.roles = W.Text(f, 12, "dim")
    f.roles:SetWidth(640)
    f.roles:SetWordWrap(true)

    f.header = CreateFrame("Frame", nil, f)
    f.header:SetHeight(22)
    W.Fill(f.header, "header", 0.8)
    f.heads = {}
    for _, c in ipairs(COLS) do
        f.heads[c.key] = UI.ColumnHeader(f.header, c.key, c.x, SORTS[c.key] and function() sortBy(c.key) end)
    end
    -- REQ-UI-15
    f.legend = W.Text(f, 11, "dim")
    f.legend:SetPoint("BOTTOMLEFT", 0, 0)
    f.legend:SetPoint("BOTTOMRIGHT", 0, 0)
    f.legend:SetWordWrap(true)

    f.empty = W.Text(f, 12, "dim")
    f.empty:SetWidth(620)
    f.empty:SetWordWrap(true)

    f.list = W.List(f, 30, function(row)
        row.cells = {}
        for i, c in ipairs(COLS) do
            if i < #COLS and c.key ~= "COL_OTHER" then
                local t = W.Text(row, 12, "text")
                t:SetPoint("LEFT", c.x, 0)
                t:SetWidth(c.w)
                row.cells[c.key] = t
            end
        end
        for _, c in ipairs(COLS) do
            if c.key == "COL_OTHER" then
                row.other = ns.OtherItems.Button(row, c.w) -- REQ-UI-29
                row.other:SetPoint("LEFT", c.x, 0)
            elseif c.key == "COL_BENCH" then -- REQ-UI-32: its own tooltip; a click still picks the row
                row.bench = CreateFrame("Button", nil, row)
                row.bench:SetSize(c.w, 28)
                row.bench:SetPoint("LEFT", c.x, 0)
                row.bench:SetScript("OnEnter", function(self)
                    row.hover:Show()
                    UI.BenchTooltip(self, row.player, row.info.benchInfo)
                end)
                row.bench:SetScript("OnLeave", function()
                    row.hover:Hide()
                    GameTooltip:Hide()
                end)
                row.bench:SetScript("OnClick", function() f.name:SetText(row.player or "") end)
            end
        end
        row.icons = {}
        for i = 1, MAX_ICONS do
            local b = W.ItemIconButton(row, ICON)
            b:SetPoint("LEFT", LIST_X + (i - 1) * ICON_STEP, 0)
            row.icons[i] = b
        end
        -- "+n" chip: hovering it opens the whole list (REQ-UI-21)
        row.more = CreateFrame("Button", nil, row)
        row.more:SetSize(ICON, ICON)
        row.more.bg = W.Fill(row.more, "button", 1)
        row.more.border = W.Border(row.more, "accent", 0.8)
        row.more.text = W.Text(row.more, 11, "title", "CENTER")
        row.more.text:SetPoint("CENTER", 1, 0)
        row.more:SetScript("OnEnter", function(self)
            Theme.Paint(self.bg, "buttonHover")
            if self.items then W.ItemFlyout(self, self.title, self.items) end
        end)
        row.more:SetScript("OnLeave", function(self) Theme.Paint(self.bg, "button") end)
        row.remove = W.Button(row, "×", 24, function(self)
            local p = self.player
            UI.Confirm(L.CONFIRM_REMOVE_MEMBER:format(p), function()
                Store.Author("MEMBER_REMOVE", { player = p })
            end)
        end, "danger")
        row.remove:SetHeight(22)
        row.remove:SetPoint("RIGHT", -6, 0)
        row.remove.tooltip = L.REMOVE_MEMBER
        row:SetScript("OnClick", function(self) f.name:SetText(self.player or "") end)
        row:HookScript("OnEnter", function(self) UI.PrioTooltip(self, self.info) end)
        row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, info)
        local S = Store.State()
        row.player, row.info = info.player, info
        local name = UI.PlayerText(S, info.player, true) -- class colour + role tag (REQ-UI-19)
        if not inGuild(info.player) then name = name .. Theme.Color("bad", " (" .. L.NOT_IN_GUILD .. ")") end
        row.cells.COL_PLAYER:SetText(name)
        row.cells.COL_ATTENDANCE:SetText(UI.AttendanceText(info))
        local tierColor = info.tier == 1 and "good" or (info.tier == 2 and "warn" or "dim")
        row.cells.COL_BENCH:SetText(info.bench > 0 and info.bench or Theme.Color("dim", 0))
        row.cells.COL_TIER:SetText(Theme.Color(tierColor, info.tier))
        row.cells.COL_RECEIVED:SetText(info.received)
        row.other:SetPlayer(info.player)
        row.cells.COL_PENALTY:SetText(info.penalty > 0 and ("+" .. info.penalty) or "0")
        row.cells.COL_PRIO:SetText(Theme.Color("accent2", info.base))
        local staff = Store.IsStaff()
        local list = info.list
        local fit = iconsThatFit(row, staff)
        local shown = #list <= fit and #list or fit - 1
        for i, b in ipairs(row.icons) do
            local id = i <= shown and list[i] or nil
            b:SetShown(id ~= nil)
            if id then b:SetItem(id, Q.Received(S, info.player, id)) end
        end
        row.more:SetShown(shown < #list)
        if shown < #list then
            local items = {}
            for i, id in ipairs(list) do items[i] = { id = id, mark = Q.Received(S, info.player, id) } end
            row.more.items = items
            row.more.title = UI.Name(info.player) .. "  " .. Theme.Color("dim", L.BIS_LIST_N:format(#list, Q.Setting(S, "bisSize")))
            row.more.text:SetText("+" .. (#list - shown))
            row.more:ClearAllPoints()
            row.more:SetPoint("LEFT", LIST_X + shown * ICON_STEP, 0)
        end
        row.remove.player = info.player
        row.remove:SetShown(staff)
        row.remove:SetEnabled(Store.ready)
    end)
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local S = Store.State()
    local staff, owner = Store.IsStaff(), Store.IsOwner()
    f.bar:SetShown(staff)
    for _, b in ipairs({ f.addMember, f.fill, f.addOfficer, f.removeOfficer, f.transfer }) do b:SetEnabled(Store.ready) end
    for _, b in ipairs({ f.addOfficer, f.removeOfficer, f.transfer }) do b:SetShown(owner) end

    local officers = ns.U.Keys(S.roster.officers)
    local ownerText = UI.Name(S.roster.owner)
    if not inGuild(S.roster.owner) then ownerText = ownerText .. Theme.Color("bad", " (" .. L.NOT_IN_GUILD .. ")") end
    local members = Q.Raiders(S)
    f.roles:SetText(L.OWNER .. ": " .. ownerText .. "    " .. L.OFFICERS .. ": " ..
        (#officers > 0 and UI.Names(officers) or "-") ..
        "    " .. L.MEMBERS:format(#members) ..
        "    " .. L.PHASE_CURRENT:format(S.phase.n, S.phase.name or "-")) -- phase for everyone (REQ-UI-17)
    local top = staff and (owner and 68 or 36) or 0
    f.roles:ClearAllPoints()
    f.roles:SetPoint("TOPLEFT", 0, -top)
    f.header:ClearAllPoints()
    f.header:SetPoint("TOPLEFT", 0, -(top + 26))
    f.header:SetPoint("TOPRIGHT", 0, -(top + 26))
    f.list:ClearAllPoints()
    f.list:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", 0, 46)
    f.legend:SetText(UI.PrioLegend())
    f.empty:ClearAllPoints()
    f.empty:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 6, -10)
    f.empty:SetText(staff and L.NO_MEMBERS_STAFF or L.NO_MEMBERS)
    f.empty:SetShown(#members == 0)

    local now = Env.Now()
    local rows = {}
    for _, p in ipairs(members) do
        local info = Q.PlayerInfo(S, p, now)
        info.benchInfo = Q.Bench(S, p)
        info.bench = #info.benchInfo.benched
        info.other = #Q.OtherItems(S, p)
        rows[#rows + 1] = info
    end
    for key in pairs(SORTS) do
        f.heads[key]:SetSort(key == sortKey and (sortDesc and "desc" or "asc") or nil)
    end
    f.list:SetData(Q.SortRoster(rows, SORTS[sortKey].field, sortDesc))
end

UI.Register("roster", L.TAB_ROSTER, build, refresh)
