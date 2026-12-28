-- Raids tab (REQ-UI-12): raid history with attendees and loot; officer corrections (REQ-RAID-13, REQ-ITEM-17, -18).
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI, Names = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI, ns.Names -- Store: the view (REQ-UI-31)

local LIST_W = 176
local CELL_W, CELL_H = 236, 24
local LOOT_H = 42
local EPIC = 4
local ICON_X = 42 -- text starts right of the 30 px icon
local RO_CELL_MIN, RO_CELL_H = 200, 18 -- roll cells: at least this wide, so full names fit
local DETAIL_W = 480 -- detail width until the scroll area has its real size

-- Usable width of the detail column.
local function detailWidth(c)
    local w = c:GetWidth()
    if not w or w < 300 then w = DETAIL_W end
    return w - 6
end

local function textHeight(fs, fallback)
    local h = fs:GetStringHeight()
    return (h and h > 0) and h or fallback
end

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
    end, c.holder or "", receivers)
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
        local info = L.RAID_COUNTS:format(r.players, r.items)
        if r.uncounted and not r.deleted then info = info .. "  ·  " .. Theme.Color("warn", L.NOT_COUNTED_SHORT) end -- REQ-RAID-19
        row.info:SetText(info)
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
    W.ItemHover(c) -- item links in the roll-off and wrong-Need lines (REQ-UI-20)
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
    -- REQ-RAID-19: holidays and other raids that shouldn't count for attendance
    f.count = W.Button(c, L.UNCOUNT_RAID, 120, function(self)
        if f.selected then Store.Author("RAID_ATTENDANCE", { raid = f.selected, counts = self.uncounted == true }) end
    end)
    f.count:SetHeight(22)
    f.count:SetPoint("RIGHT", f.delete, "LEFT", -6, 0)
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
    f.rollRows = {}
    f.wrongHead = UI.Heading(c, "")
    f.wrongText = W.Text(c, 12, "text")
    f.wrongText:SetJustifyV("TOP")
    f.wrongText:SetWordWrap(true)
end

-- One row per roll-off (REQ-UI-12): icon, item » winner, a dim info line, then the rolls in a grid.
-- Owner and officers click a name to strike a winner or make someone one (REQ-LOOT-66).
local function newRollCell(row)
    local cell = CreateFrame("Button", nil, row)
    cell:SetHeight(RO_CELL_H - 2)
    cell.hover = W.Fill(cell, "accent", 0.14, "ARTWORK")
    cell.hover:Hide()
    cell:SetScript("OnEnter", function(self)
        if not row.staff then return end
        self.hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.won and L.STRIKE_TIP or L.PICK_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function(self)
        self.hover:Hide()
        GameTooltip:Hide()
    end)
    cell:SetScript("OnClick", function(self)
        if row.staff then UI.ChangeWinner(row.raid, row.id, self.player) end
    end)
    cell.hl = W.Fill(cell, "good", 0.14)
    cell.rank = W.Text(cell, 10, "dim", "RIGHT")
    cell.rank:SetWidth(18)
    cell.rank:SetPoint("LEFT", 0, 0)
    cell.roll = W.Text(cell, 12, "title", "RIGHT")
    cell.roll:SetWidth(46)
    cell.roll:SetPoint("RIGHT", -6, 0)
    cell.name = W.Text(cell, 12, "text")
    cell.name:SetPoint("LEFT", cell.rank, "RIGHT", 5, 0)
    cell.name:SetPoint("RIGHT", cell.roll, "LEFT", -4, 0)
    return cell
end

-- Collapsed by default; a click opens the rolls, and opening one closes the one open before (REQ-UI-12).
local function newRollRow(f, c)
    local row = CreateFrame("Button", nil, c)
    row.stripe = W.Fill(row, "panel", 0.35)
    row.hover = W.Fill(row, "accent", 0.10, "ARTWORK")
    row.hover:Hide()
    row.toggle = W.Text(row, 16, "accent", "CENTER")
    row.toggle:SetWidth(20)
    row.toggle:SetPoint("TOPRIGHT", -6, -10)
    row.icon = W.ItemIconButton(row, 30)
    row.icon:SetPoint("TOPLEFT", 4, -4)
    row.line1 = W.Text(row, 12, "text")
    row.line1:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.line1:SetPoint("RIGHT", -30, 0)
    row.line2 = W.Text(row, 10, "dim")
    row.line2:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 0)
    row.line2:SetPoint("RIGHT", -30, 0)
    W.ItemHover(row) -- REQ-UI-20
    row:SetScript("OnEnter", function(self) self.hover:Show() end)
    row:SetScript("OnLeave", function(self) self.hover:Hide() end)
    row:SetScript("OnClick", function(self)
        f.openRoll = f.openRoll ~= self.id and self.id or nil
        UI.Refresh()
    end)
    row.cells = {}
    -- REQ-LOOT-66: anyone can be made the winner, also someone who didn't roll
    row.other = W.Button(row, L.OTHER_PLAYER, 140, function()
        local raid, id = row.raid, row.id
        UI.Confirm(L.PICK_PROMPT:format(W.ItemLink(row.icon.item)), function(text)
            local p = resolve(text)
            local r = p and Q.FindRoll(Store.State(), raid, id)
            if r and not ns.LootRules.Contains(r.winners, p) then UI.ChangeWinner(raid, id, p) end
        end, "", receivers)
    end)
    row.other:SetHeight(20)
    return row
end

-- The winners of a recorded roll-off, or tie / nobody.
local function winnersText(r)
    local parts = {}
    if #r.winners > 0 then parts[1] = UI.WinnerNames(r.rolls, r.winners) end
    if ns.LootRules.RecordResult(r).tie then parts[#parts + 1] = Theme.Color("warn", L.TIE) end
    if #parts == 0 then parts[1] = Theme.Color("bad", L.NOBODY) end
    return table.concat(parts, ", ")
end

-- Fills a roll-off row and returns its height; the rolls only when open.
local function fillRollRow(row, r, width, open, raidId, staff)
    row.id, row.raid, row.staff = r.id, raidId, staff
    row.icon:SetItem(r.item)
    row.toggle:SetText(open and "\226\128\147" or "+") -- en dash / plus
    row.line1:SetText(UI.ItemCount(r.item, r.count) .. "  »  " .. winnersText(r))
    local info = { UI.Time(r.t), r.kind == "prio" and L.RO_KIND_PRIO or L.FREE_ROLL, L.RO_ROLLS_N:format(#r.rolls) }
    if r.kind == "prio" and r.allowed and #r.allowed > 0 then info[#info + 1] = L.RO_FOR:format(UI.Names(r.allowed)) end
    if r.changedBy then table.insert(info, 2, Theme.Color("warn", L.WINNER_CHANGED_BY:format(UI.Name(r.changedBy)))) end
    if r.replacedBy then table.insert(info, 2, L.ROLL_REPLACED) end
    row.line2:SetText(table.concat(info, "  ·  "))
    row.other:SetShown(open and staff)
    if not open then
        for _, cell in ipairs(row.cells) do cell:Hide() end
        row:SetHeight(LOOT_H - 4)
        return LOOT_H - 4
    end
    -- rolls arrive sorted (main spec first, highest first); winners are marked, on a tie the tied rolls; winners who
    -- didn't roll follow at the end
    local LR = ns.LootRules
    local tied = LR.RecordResult(r).tied
    local list = {}
    for i, e in ipairs(r.rolls) do list[i] = e end
    for _, w in ipairs(LR.WinnerRolls(r.rolls, r.winners)) do
        if not w.r then list[#list + 1] = w end
    end
    local cols = math.max(1, math.floor((width - ICON_X - 4) / RO_CELL_MIN))
    local cellW = math.floor((width - ICON_X - 4) / cols)
    for i, e in ipairs(list) do
        local cell = pool(row.cells, i, function() return newRollCell(row) end)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", row, "TOPLEFT", ICON_X + ((i - 1) % cols) * cellW,
            -(40 + math.floor((i - 1) / cols) * RO_CELL_H))
        cell:SetWidth(cellW - 4)
        cell:Show()
        local won = LR.Contains(r.winners, e.p)
        local isTied = LR.Contains(tied, e.p)
        cell.player, cell.won = e.p, won
        cell.hl:SetShown(won or isTied)
        Theme.Paint(cell.hl, won and "good" or "warn", 0.14)
        cell.rank:SetText(e.r and (i .. ".") or "")
        local out = LR.Contains(r.out, e.p) and Theme.Color("dim", " " .. L.RO_OUT) or ""
        cell.name:SetText((e.os and Theme.Color("dim", e.p) or UI.Name(e.p)) .. out)
        local roll = (e.r or "-") .. (e.os and " OS" or "")
        cell.roll:SetText((won or isTied) and Theme.Color(won and "good" or "warn", roll)
            or (e.os and Theme.Color("dim", roll) or roll))
    end
    for i = #list + 1, #row.cells do row.cells[i]:Hide() end
    local h = 40 + math.ceil(#list / cols) * RO_CELL_H + 4
    if staff then
        row.other:ClearAllPoints()
        row.other:SetPoint("TOPLEFT", ICON_X, -h)
        h = h + 26
    end
    row:SetHeight(h)
    return h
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

-- REQ-ITEM-22, REQ-UI-12: how the copy got to its holder, in time order, with the raid's roll-offs for the item
local ROLL_BEFORE = 600 -- a roll-off on the spot comes a few minutes before the item is handed out
local function stepText(e)
    local n = UI.Name
    if e.k == "drop" then
        if e.how == "master" then return e.by and L.H_MASTER:format(n(e.p), n(e.by)) or L.H_MASTER_SHORT:format(n(e.p)) end
        if e.how == "roll" then return L.H_ROLL:format(n(e.p)) end
        if e.how == "manual" then return L.H_ADDED:format(n(e.p), n(e.by or "?")) end
        return L.H_LOOT:format(n(e.p))
    elseif e.k == "hold" then
        return Theme.Color("warn", L.H_HOLD:format(n(e.p)))
    elseif e.k == "trade" then
        return Theme.Color("accent", L.H_TRADE:format(n(e.from or "?"), n(e.p)))
    elseif e.k == "fix" then
        return e.p and L.H_FIX:format(n(e.p), n(e.by)) or L.H_FIX_NOBODY:format(n(e.by))
    elseif e.k == "de" then
        return Theme.Color("warn", L.H_DE:format(n(e.p)))
    end
    return ""
end

-- The steps as text lines, in time order.
local function historyLines(raid, c)
    local list = {}
    for i, e in ipairs(c.history or {}) do list[#list + 1] = { t = e.t or 0, n = i, text = stepText(e) } end
    for i, r in ipairs(raid and raid.rolls or {}) do
        if r.item == c.item and (r.t or 0) >= (c.t or 0) - ROLL_BEFORE then
            list[#list + 1] = { t = r.t or 0, n = 1000 + i, text = L.H_ROLLOFF:format(winnersText(r)) }
            if r.changedBy then
                list[#list + 1] = { t = r.changedT or 0, n = 2000 + i, text = L.WINNER_CHANGED_BY:format(UI.Name(r.changedBy)) }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.n < b.n
    end)
    local out = {}
    for _, x in ipairs(list) do out[#out + 1] = x.text end
    return out
end

local function wantedText(c)
    if #(c.wanted or {}) == 0 then return Theme.Color("warn", L.WANTED_BY_NOBODY) end
    local names = {}
    for i, p in ipairs(c.wanted) do
        names[i] = UI.Name(p) .. (p == c.holder and not c.de and Theme.Color("good", " (" .. L.HAS_IT .. ")") or "")
    end
    return L.WANTED_BY:format(table.concat(names, ", "))
end

-- REQ-UI-12: how it got there, on hover. Appends to the tooltip that is open.
local function addDetails(c)
    if not c then return end
    local S = Store.State()
    local raid = c.raid and S.raids[c.raid]
    local tc = Theme.C.text
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.HOW_IT_GOT_THERE, 1, 0.82, 0)
    for _, line in ipairs(historyLines(raid, c)) do GameTooltip:AddLine(line, tc[1], tc[2], tc[3], true) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(wantedText(c), tc[1], tc[2], tc[3], true)
end

local function rowTooltip(row)
    local c = row.copy
    if not c then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(W.ItemLink(c.item), 1, 1, 1)
    addDetails(c)
    GameTooltip:Show()
end

local function newLootRow(c)
    local row = CreateFrame("Frame", nil, c)
    row:SetHeight(LOOT_H - 4)
    row.stripe = W.Fill(row, "panel", 0.35)
    row.icon = W.ItemIconButton(row, 30)
    row.icon:SetPoint("TOPLEFT", 4, -4)
    row.line1 = W.Text(row, 12, "text")
    row.line1:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.line1:SetPoint("RIGHT", -84, 0)
    row.line1:SetWordWrap(false)
    -- details wrap instead of being cut off (REQ-UI-12); the width is set in refresh
    row.line2 = W.Text(row, 10, "dim") -- only the time; the details show on hover (REQ-UI-12)
    row.line2:SetPoint("TOPLEFT", row.line1, "BOTTOMLEFT", 0, -4)
    row.line2:SetWordWrap(false)
    W.ItemHover(row) -- REQ-UI-20
    row:EnableMouse(true)
    row:SetScript("OnEnter", rowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:HookScript("OnHyperlinkEnter", function(self) -- the item name: item tooltip, details under it
        if self.copy and GameTooltip:IsShown() then
            addDetails(self.copy)
            GameTooltip:Show()
        end
    end)
    row.icon.row = row
    row.icon:HookScript("OnEnter", function(self)
        local r = self.row
        if r and r.copy and self.item then
            addDetails(r.copy)
            GameTooltip:Show()
        end
    end)
    row.fix = W.Button(row, L.CHANGE, 72, function(self) fixReceiver(self.copy) end)
    row.fix:SetHeight(22)
    row.fix:SetPoint("TOPRIGHT", -4, -8)
    -- REQ-ITEM-20: an item I hold joins the roll-off list ("hold, roll later")
    row.hold = W.Button(row, L.HOLD, 72, function(self)
        local key = self.copy and self.copy.key
        if key then
            UI.Confirm(L.CONFIRM_HOLD:format(W.ItemLink(self.copy.item)), function()
                Store.Author("LOOT_HOLD", { key = key })
            end)
        end
    end, "primary")
    row.hold:SetHeight(22)
    row.hold:SetPoint("TOPRIGHT", row.fix, "BOTTOMRIGHT", 0, -4)
    row.hold:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.HOLD, 1, 1, 1)
        GameTooltip:AddLine(L.HOLD_TIP, 0.8, 0.8, 0.9, true)
        GameTooltip:Show()
    end)
    row.hold:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return row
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
                players = presentCount(raid), items = #visibleLoot(S, raid.id), uncounted = not Q.CountsForAttendance(S, raid),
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
    if not raid.deleted and not Q.CountsForAttendance(S, raid) then -- REQ-RAID-19
        sub = sub .. "  ·  " .. Theme.Color("warn", L.RAID_NOT_COUNTED)
        if raid.uncountedBy then sub = sub .. " (" .. UI.Name(raid.uncountedBy) .. ")" end
    end
    if raid.deleted then sub = sub .. "  ·  " .. Theme.Color("bad", L.DELETED_BY:format(raid.deletedBy and UI.Name(raid.deletedBy) or "?")) end
    f.sub:SetText(sub)
    f.delete.restore = raid.deleted == true
    f.delete:SetStyle(raid.deleted and "primary" or "danger")
    f.delete.text:SetText(raid.deleted and L.RESTORE_RAID or L.DELETE_RAID)
    f.delete:SetShown(staffAny)
    f.count.uncounted = raid.uncounted == true
    f.count.text:SetText(raid.uncounted and L.COUNT_RAID or L.UNCOUNT_RAID)
    f.count.tooltip = raid.uncounted and L.COUNT_RAID_TIP or L.UNCOUNT_RAID_TIP
    f.count:SetShown(staffAny and not raid.deleted)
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
    local width = detailWidth(c)
    for i, copy in ipairs(loot) do
        local row = pool(f.loot, i, function() return newLootRow(c) end)
        at(row)
        row:SetPoint("RIGHT", c, "RIGHT", -6, 0)
        row:Show()
        row.stripe:SetAlpha(i % 2 == 0 and 0.35 or 0.15)
        row.icon:SetItem(copy.item)
        -- REQ-UI-12: who has it now; held or disenchanted marked
        local who = copy.holder and UI.PlayerText(S, copy.holder) or Theme.Color("bad", L.NOBODY)
        if copy.de then
            who = who .. Theme.Color("dim", "  (" .. L.DISENCHANTED .. ")")
        elseif copy.held then
            who = who .. Theme.Color("warn", "  (" .. L.HELD_SHORT .. ")")
        end
        row.line1:SetText(W.ItemLink(copy.item) .. "  »  " .. who)
        row.copy = copy
        row.line2:SetText(UI.Time(copy.t))
        row.fix.copy = copy
        row.fix:SetShown(staff)
        local canHold = staff and copy.holder == Env.Me() and not copy.held and not copy.de and not raid.deleted
        row.hold.copy = copy
        row.hold:SetShown(canHold)
        local h = canHold and 62 or (LOOT_H - 4)
        row:SetHeight(h)
        y = y + h + 4
    end
    for i = #loot + 1, #f.loot do f.loot[i]:Hide() end

    -- roll-offs, one row each (REQ-LOOT-15, REQ-UI-12)
    local rolls = raid.rolls or {}
    f.rollHead:SetShown(#rolls > 0)
    if #rolls > 0 then
        y = y + 10
        at(f.rollHead)
        f.rollHead:SetText(L.RAID_ROLLS:format(#rolls))
        y = y + 26
    end
    for i, r in ipairs(rolls) do
        local row = pool(f.rollRows, i, function() return newRollRow(f, c) end)
        at(row)
        row:SetPoint("RIGHT", c, "RIGHT", -6, 0)
        row:Show()
        row.stripe:SetAlpha(i % 2 == 0 and 0.35 or 0.15)
        y = y + fillRollRow(row, r, width, f.openRoll == r.id, raid.id, staff) + 4
    end
    for i = #rolls + 1, #f.rollRows do f.rollRows[i]:Hide() end

    -- wrong Needs (REQ-LOOT-33)
    local wrong = wrongLines(S, raid)
    f.wrongHead:SetShown(#wrong > 0)
    f.wrongText:SetShown(#wrong > 0)
    if #wrong > 0 then
        y = y + 10
        at(f.wrongHead)
        f.wrongHead:SetText(L.WRONG_NEEDS_N:format(#wrong))
        y = y + 26
        at(f.wrongText)
        f.wrongText:SetWidth(width)
        f.wrongText:SetText(table.concat(wrong, "\n"))
        y = y + textHeight(f.wrongText, #wrong * 30) + 6
    end
    f.scroll:SetContentHeight(y + 10)
end

UI.Register("raids", L.TAB_RAIDS, build, refresh)
