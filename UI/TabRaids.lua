-- Raids tab (REQ-UI-12): raid history with attendees and loot; officer corrections (REQ-RAID-13, REQ-ITEM-17, -18).
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI, Names = ns.Theme, ns.W, ns.Env, ns.Store, ns.Query, ns.L, ns.UI, ns.Names

local LIST_W = 176
local CELL_W, CELL_H = 236, 24
local LOOT_H = 42
local EPIC = 4

-- Anyone an item may have gone to: group, roster members, guild (REQ-UI-13).
local function receivers()
    local out = Env.GroupNames()
    for _, src in ipairs({ Q.Raiders(Store.State()), Env.GuildNames() }) do
        for _, p in ipairs(src) do out[#out + 1] = p end
    end
    return out
end

-- Full "First Last" name from input: first names resolve against the given names.
local function resolve(text, known)
    local n = Env.Normalize(text)
    if not n then return nil end
    if n:find(" ", 1, true) then return n end
    n = Names.ResolveFirst(n, known or receivers())
    if n and n:find(" ", 1, true) then return n end
    Env.Print(L.NEED_FULL_NAME)
    return nil
end

-- REQ-RAID-13, REQ-UI-12: only roster members can be added to a raid.
local function resolveMember(text)
    local S = Store.State()
    local p = resolve(text, Q.Raiders(S))
    if p and not Q.IsMember(S, p) then
        Env.Print(L.NOT_A_MEMBER:format(p))
        return nil
    end
    return p
end

-- REQ-UI-12: epic or better, anything someone listed, and anything whose quality is not known yet.
-- REQ-TEST-09: test mode lowers the bar to the minQuality setting (greens and blues from dungeons).
local function minShown(S)
    return Store.TestMode() and Q.Setting(S, "minQuality") or EPIC
end

local function shown(c, min)
    if #(c.wanted or {}) > 0 then return true end
    local q = Env.ItemQuality(c.item)
    return q == nil or q >= min
end

local function visibleLoot(S, raidId)
    local out, min = {}, minShown(S)
    for _, c in ipairs(Q.RaidLoot(S, raidId)) do
        if shown(c, min) then out[#out + 1] = c end
    end
    return out
end

local function presentCount(raid)
    local n = 0
    for _, a in ipairs(Q.RaidAttendees(raid)) do
        if a.present then n = n + 1 end
    end
    return n
end

local function pool(list, i, create)
    if not list[i] then list[i] = create() end
    return list[i]
end

local function fixReceiver(c)
    UI.Confirm(L.FIX_PROMPT:format(W.ItemLink(c.item)), function(text)
        if not text or text:match("^%s*$") then
            Store.Author("LOOT_FIX", { key = c.key }) -- nobody received it
            return
        end
        local p = resolve(text)
        if p then Store.Author("LOOT_FIX", { key = c.key, player = p }) end
    end, c.receiver or "", receivers)
end

local function build(f)
    -- raid list (left)
    local h = UI.Heading(f, L.TAB_RAIDS)
    h:SetPoint("TOPLEFT", 0, 0)
    f.list = W.List(f, 40, function(row)
        row.sel = W.Fill(row, "accent", 0.16, "ARTWORK")
        row.sel:Hide()
        row.date = W.Text(row, 12, "text")
        row.date:SetPoint("TOPLEFT", 8, -5)
        row.info = W.Text(row, 11, "dim")
        row.info:SetPoint("BOTTOMLEFT", 8, 5)
        row:SetScript("OnClick", function(self)
            f.selected = self.raid
            UI.Refresh()
        end)
    end, function(row, r)
        row.raid = r.id
        row.sel:SetShown(r.id == f.selected)
        local date = UI.Time(r.startT) .. (r.running and ("  " .. Theme.Color("good", "»")) or "")
        if r.deleted then date = Theme.Color("dim", UI.Time(r.startT)) .. "  " .. Theme.Color("bad", L.DELETED) end
        row.date:SetText(date)
        row.info:SetText(L.RAID_COUNTS:format(r.players, r.items))
    end)
    f.list:SetPoint("TOPLEFT", 0, -28)
    f.list:SetPoint("BOTTOMLEFT", 0, 30)
    f.list:SetWidth(LIST_W)
    -- REQ-UI-12: deleted raids are hidden unless asked for
    f.showDeleted = false
    f.toggleDeleted = W.Button(f, "", LIST_W - 4, function()
        f.showDeleted = not f.showDeleted
        UI.Refresh()
    end)
    f.toggleDeleted:SetHeight(22)
    f.toggleDeleted:SetPoint("BOTTOMLEFT", 0, 2)
    f.empty = W.Text(f, 12, "dim")
    f.empty:SetPoint("TOPLEFT", 4, -34)
    f.empty:SetText(L.NO_RAIDS)

    local sep = f:CreateTexture(nil, "BORDER")
    sep:SetPoint("TOPLEFT", LIST_W + 6, 0)
    sep:SetPoint("BOTTOMLEFT", LIST_W + 6, 0)
    sep:SetWidth(1)
    Theme.Paint(sep, "borderDim")

    -- detail (right), laid out in refresh
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT", LIST_W + 16, 0)
    scroll:SetPoint("BOTTOMRIGHT", 0, 0)
    f.scroll = scroll
    local c = scroll.content
    f.title = W.Text(c, 14, "title")
    -- REQ-RAID-15, -16
    f.delete = W.Button(c, L.DELETE_RAID, 120, function(self)
        local id = f.selected
        if not id then return end
        if self.restore then
            Store.Author("RAID_RESTORE", { raid = id })
        else
            local raid = Store.State().raids[id]
            UI.Confirm(L.CONFIRM_DELETE_RAID:format(UI.Time(raid and raid.startT)), function()
                Store.Author("RAID_DELETE", { raid = id })
            end)
        end
    end, "danger")
    f.delete:SetHeight(22)
    f.delete:SetPoint("TOPRIGHT", c, "TOPRIGHT", -6, 0)
    f.sub = W.Text(c, 11, "dim")
    f.sub:SetWidth(470)
    f.sub:SetWordWrap(true)
    f.attHead = UI.Heading(c, "")
    f.cells = {}
    f.attName = W.Edit(c, 180, L.PLAYER_NAME)
    -- suggestions: roster members not present in the selected raid
    W.Suggest(f.attName, function()
        local S = Store.State()
        local raid = f.selected and S.raids[f.selected]
        local out = {}
        for _, p in ipairs(Q.Raiders(S)) do
            if not (raid and Q.Attended(raid, p)) then out[#out + 1] = p end
        end
        return out
    end)
    f.attAdd = W.Button(c, L.ADD_ATTENDEE, 120, function()
        local p = resolveMember(f.attName:GetText())
        if p and f.selected then
            Store.Author("ATTEND_SET", { raid = f.selected, player = p, present = true })
            f.attName:SetText("")
        end
    end)
    f.attAdd:SetPoint("LEFT", f.attName, "RIGHT", 8, 0)
    f.lootHead = UI.Heading(c, "")
    f.lootItem = W.Edit(c, 170, L.ITEM_INPUT)
    f.lootPlayer = W.Edit(c, 130, L.PLAYER_NAME)
    W.Suggest(f.lootPlayer, receivers)
    f.lootPlayer:SetPoint("LEFT", f.lootItem, "RIGHT", 8, 0)
    f.lootAdd = W.Button(c, L.ADD_LOOT, 110, function()
        local item = Env.ParseItem(f.lootItem:GetText())
        if not item then Env.Print(L.BAD_ITEM) return end
        local p = resolve(f.lootPlayer:GetText())
        if p and f.selected then
            Store.Author("LOOT_ADD", { raid = f.selected, item = item, player = p })
            f.lootItem:SetText("")
            f.lootPlayer:SetText("")
        end
    end)
    f.lootAdd:SetPoint("LEFT", f.lootPlayer, "RIGHT", 8, 0)
    f.loot = {}
    f.noLoot = W.Text(c, 12, "dim")
    f.noLoot:SetText(L.NO_LOOT)
    -- roll-offs (REQ-LOOT-15) and wrong Needs (REQ-LOOT-33)
    f.rollHead = UI.Heading(c, "")
    f.rollText = W.Text(c, 12, "text")
    f.rollText:SetJustifyV("TOP")
    f.rollText:SetWordWrap(true)
    f.wrongHead = UI.Heading(c, "")
    f.wrongText = W.Text(c, 12, "text")
    f.wrongText:SetJustifyV("TOP")
    f.wrongText:SetWordWrap(true)
end

-- One line per roll-off: item » winner (or tie), then the rolls.
local function rollLines(S, raid)
    local out = {}
    for _, r in ipairs(raid.rolls or {}) do
        local parts = {}
        for _, e in ipairs(r.rolls) do parts[#parts + 1] = UI.Name(e.p) .. " " .. e.r .. (e.os and " OS" or "") end
        local who = r.winner and UI.PlayerText(S, r.winner) or Theme.Color("warn", L.TIE)
        local kind = r.kind == "prio" and L.RO_KIND_PRIO or L.FREE_ROLL
        out[#out + 1] = ("%s  %s  »  %s   %s"):format(UI.Time(r.t), W.ItemLink(r.item), who,
            Theme.Color("dim", kind .. ": " .. table.concat(parts, ", ")))
    end
    return out
end

local function wrongLines(S, raid)
    local out = {}
    for _, w in ipairs(raid.wrongNeeds or {}) do
        out[#out + 1] = ("%s  %s  %s   %s"):format(UI.Time(w.t), UI.Name(w.player), W.ItemLink(w.item),
            Theme.Color("dim", L.WRONG_NEED_ALLOWED:format(UI.Names(w.allowed))))
    end
    return out
end

local function newCell(c)
    local cell = CreateFrame("Frame", nil, c)
    cell:SetSize(CELL_W, CELL_H - 2)
    cell.name = W.Text(cell, 12, "text")
    cell.name:SetPoint("LEFT", 4, 0)
    cell.mark = W.Text(cell, 10, "dim")
    cell.mark:SetPoint("LEFT", cell.name, "RIGHT", 6, 0)
    cell.toggle = W.Button(cell, "", 64, function(self)
        Store.Author("ATTEND_SET", { raid = self.raid, player = self.player, present = not self.present })
    end)
    cell.toggle:SetHeight(20)
    cell.toggle:SetPoint("RIGHT", -6, 0)
    return cell
end

local function newLootRow(c)
    local row = CreateFrame("Frame", nil, c)
    row:SetHeight(LOOT_H - 4)
    row.stripe = W.Fill(row, "panel", 0.35)
    row.icon = W.ItemIconButton(row, 30)
    row.icon:SetPoint("LEFT", 4, 0)
    row.line1 = W.Text(row, 12, "text")
    row.line1:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.line1:SetPoint("RIGHT", -84, 0)
    row.line1:SetWordWrap(false)
    row.line2 = W.Text(row, 10, "dim")
    row.line2:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 0)
    row.line2:SetPoint("RIGHT", -84, 0)
    row.line2:SetWordWrap(false)
    row.fix = W.Button(row, L.CHANGE, 72, function(self) fixReceiver(self.copy) end)
    row.fix:SetHeight(22)
    row.fix:SetPoint("RIGHT", -4, 0)
    return row
end

local function lootInfo(S, c)
    local parts = { UI.Time(c.t) }
    if #(c.wanted or {}) > 0 then
        local names = {}
        for i, p in ipairs(c.wanted) do
            names[i] = UI.Name(p) .. (p == c.receiver and Theme.Color("good", " (" .. L.RECEIVED .. ")") or "")
        end
        parts[#parts + 1] = L.WANTED_BY:format(table.concat(names, ", "))
    else
        parts[#parts + 1] = Theme.Color("warn", L.WANTED_BY_NOBODY)
    end
    if c.fixedBy then
        parts[#parts + 1] = L.FIXED_BY:format(UI.Name(c.fixedBy))
    elseif c.addedBy then
        parts[#parts + 1] = L.ADDED_BY:format(UI.Name(c.addedBy))
    elseif c.assignedBy then
        parts[#parts + 1] = L.ASSIGNED_BY:format(UI.Name(c.assignedBy))
    elseif c.via == "roll" then
        parts[#parts + 1] = L.VIA_ROLL
    end
    if c.holder and c.holder ~= c.receiver then parts[#parts + 1] = L.NOW_WITH:format(UI.Name(c.holder)) end
    return table.concat(parts, "  ·  ")
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local S = Store.State()
    local staffAny = Store.IsStaff() and Store.ready
    local staff = staffAny

    -- raid list, newest first; deleted ones only on request
    local data, deleted = {}, 0
    for i = #S.raidList, 1, -1 do
        local raid = S.raids[S.raidList[i]]
        if raid.deleted then deleted = deleted + 1 end
        if not raid.deleted or f.showDeleted then
            data[#data + 1] = {
                id = raid.id, startT = raid.startT, running = S.activeRaid == raid.id, deleted = raid.deleted,
                players = presentCount(raid), items = #visibleLoot(S, raid.id),
            }
        end
    end
    if deleted == 0 then f.showDeleted = false end
    f.toggleDeleted:SetShown(deleted > 0)
    f.toggleDeleted.text:SetText(f.showDeleted and L.HIDE_DELETED or L.SHOW_DELETED:format(deleted))
    if f.selected and S.raids[f.selected] and S.raids[f.selected].deleted and not f.showDeleted then f.selected = nil end
    if not (f.selected and S.raids[f.selected]) then f.selected = data[1] and data[1].id or nil end
    f.list:SetData(data)
    f.empty:SetShown(#data == 0)
    f.scroll:SetShown(f.selected ~= nil)
    if not f.selected then return end

    local raid = S.raids[f.selected]
    local c = f.scroll.content
    local y = 0
    local function at(widget, x, dy)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", c, "TOPLEFT", x or 0, -(y + (dy or 0)))
    end

    -- header
    at(f.title)
    f.title:SetText(L.RAID_OF:format(UI.Time(raid.startT)))
    y = y + 22
    at(f.sub)
    local sub = L.STARTED_BY:format(UI.Name(raid.startedBy))
    if raid.closeT then
        sub = sub .. "  ·  " .. L.CLOSED_AT:format(UI.Time(raid.closeT), raid.closedBy and UI.Name(raid.closedBy) or "?")
    else
        sub = sub .. "  ·  " .. Theme.Color("good", L.RUNNING)
    end
    sub = sub .. "  ·  " .. L.PHASE_N:format(raid.phase)
    if raid.deleted then sub = sub .. "  ·  " .. Theme.Color("bad", L.DELETED_BY:format(raid.deletedBy and UI.Name(raid.deletedBy) or "?")) end
    f.sub:SetText(sub)
    f.delete.restore = raid.deleted == true
    f.delete:SetStyle(raid.deleted and "primary" or "danger")
    f.delete.text:SetText(raid.deleted and L.RESTORE_RAID or L.DELETE_RAID)
    f.delete:SetShown(staffAny)
    staff = staffAny and not raid.deleted -- a deleted raid takes no corrections
    y = y + 28

    -- attendees, two columns
    local att = Q.RaidAttendees(raid)
    at(f.attHead)
    f.attHead:SetText(L.ATTENDEES:format(presentCount(raid)))
    y = y + 26
    for i, a in ipairs(att) do
        local cell = pool(f.cells, i, function() return newCell(c) end)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", c, "TOPLEFT", ((i - 1) % 2) * (CELL_W + 6), -(y + math.floor((i - 1) / 2) * CELL_H))
        cell:Show()
        cell.name:SetText(a.present and UI.PlayerText(S, a.player) or Theme.Color("dim", a.player))
        local mark = ""
        if a.manual == true and not a.auto and not a.bench then
            mark = Theme.Color("accent", L.MARK_ADDED)
        elseif a.manual == false then
            mark = Theme.Color("bad", L.MARK_REMOVED)
        elseif a.bench then
            mark = L.BENCHED
        end
        cell.mark:SetText(mark)
        cell.toggle.raid, cell.toggle.player, cell.toggle.present = raid.id, a.player, a.present
        cell.toggle.text:SetText(a.present and L.REMOVE or L.ADD_BACK)
        cell.toggle:SetShown(staff)
        -- a removed roster member can't be added back (REQ-RAID-13)
        local canAdd = a.present or Q.IsMember(S, a.player)
        cell.toggle:SetEnabled(canAdd)
        cell.toggle.tooltip = not canAdd and L.NOT_A_MEMBER:format(a.player) or nil
    end
    for i = #att + 1, #f.cells do f.cells[i]:Hide() end
    y = y + math.ceil(#att / 2) * CELL_H + 6
    f.attName:SetShown(staff)
    f.attAdd:SetShown(staff)
    if staff then
        at(f.attName)
        y = y + 34
    end

    -- loot
    y = y + 8
    local loot = visibleLoot(S, raid.id)
    at(f.lootHead)
    f.lootHead:SetText(L.RAID_LOOT:format(#loot))
    y = y + 26
    f.lootItem:SetShown(staff)
    f.lootPlayer:SetShown(staff)
    f.lootAdd:SetShown(staff)
    if staff then
        at(f.lootItem)
        y = y + 32
    end
    f.noLoot:SetShown(#loot == 0)
    f.noLoot:SetText(Store.TestMode() and L.NO_LOOT_TEST or L.NO_LOOT)
    if #loot == 0 then
        at(f.noLoot)
        y = y + 22
    end
    for i, copy in ipairs(loot) do
        local row = pool(f.loot, i, function() return newLootRow(c) end)
        at(row)
        row:SetPoint("RIGHT", c, "RIGHT", -6, 0)
        row:Show()
        row.stripe:SetAlpha(i % 2 == 0 and 0.35 or 0.15)
        row.icon:SetItem(copy.item)
        local who = copy.receiver and UI.PlayerText(S, copy.receiver) or Theme.Color("bad", L.NOBODY)
        row.line1:SetText(W.ItemLink(copy.item) .. "  »  " .. who)
        row.line2:SetText(lootInfo(S, copy))
        row.fix.copy = copy
        row.fix:SetShown(staff)
        y = y + LOOT_H
    end
    for i = #loot + 1, #f.loot do f.loot[i]:Hide() end

    for _, sec in ipairs({ { f.rollHead, f.rollText, rollLines(S, raid), L.RAID_ROLLS },
        { f.wrongHead, f.wrongText, wrongLines(S, raid), L.WRONG_NEEDS_N } }) do
        local head, text, lines, label = sec[1], sec[2], sec[3], sec[4]
        head:SetShown(#lines > 0)
        text:SetShown(#lines > 0)
        if #lines > 0 then
            y = y + 10
            at(head)
            head:SetText(label:format(#lines))
            y = y + 26
            at(text)
            text:SetPoint("RIGHT", c, "RIGHT", -6, 0)
            text:SetText(table.concat(lines, "\n"))
            y = y + #lines * 30
        end
    end
    f.scroll:SetContentHeight(y + 10)
end

UI.Register("raids", L.TAB_RAIDS, build, refresh)
