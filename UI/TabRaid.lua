-- Manage tab, formerly "Raid" (REQ-UI-05, shown to staff only: REQ-UI-17): raid start/close, bench, removal approvals, phase, settings, sync status.
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI -- Store: the view (REQ-UI-31)

local SETTING_KEYS = { "bisSize", "penaltyWeeks", "windowWeeks", "graceWeeks", "minWeeks", "minGuild", "minQuality", "rollSeconds",
    "armorRule" }

-- REQ-UI-22: every setting explains itself on hover --------------------------------------------
local QUALITY_HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

local function quality(q)
    local hex = QUALITY_HEX[q]
    local name = L["QUALITY_" .. tostring(q)]
    if not hex or name == "QUALITY_" .. tostring(q) then return tostring(q) end
    return ("|cff%s%d %s|r"):format(hex, q, name)
end

local function settingValue(key, v)
    if key == "minQuality" then return quality(v) end
    if ns.Rules.SETTINGS[key].toggle then return v == 1 and L.ON or L.OFF end -- REQ-UI-24
    return tostring(v)
end

local function settingTooltip(owner, key)
    local s = ns.Rules.SETTINGS[key]
    local def = Store.TestMode() and ns.Rules.TEST_SETTINGS[key] or s.default
    local text, value = Theme.C.text, Theme.C.accent2
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["SET_" .. key], 1, 1, 1)
    GameTooltip:AddLine(L["SET_TIP_" .. key], 0.8, 0.8, 0.9, true)
    if key == "minQuality" then
        local names = {}
        for q = s.min, s.max do names[#names + 1] = quality(q) end
        GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    local function line(left, right)
        GameTooltip:AddDoubleLine(left, right, text[1], text[2], text[3], value[1], value[2], value[3])
    end
    line(L.SET_TIP_RANGE, (s.toggle and "%s / %s" or "%s – %s"):format(settingValue(key, s.min), settingValue(key, s.max)))
    line(Store.TestMode() and L.SET_TIP_DEFAULT_TEST or L.SET_TIP_DEFAULT, settingValue(key, def))
    line(L.SET_TIP_CURRENT, settingValue(key, Q.Setting(Store.State(), key)))
    GameTooltip:AddLine(s.toggle and L.SET_TIP_SYNCED_CHECK or L.SET_TIP_SYNCED, 0.6, 0.6, 0.7, true)
    GameTooltip:Show()
end

-- A plain tooltip (title + wrapped text) on hover; hooks so a button's own hover look stays.
local function hoverTip(widget, fn)
    widget:HookScript("OnEnter", fn)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function textTip(title, body)
    return function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(body, 0.8, 0.8, 0.9, true)
        GameTooltip:Show()
    end
end

-- An invisible frame over a font string, for labels that explain themselves.
local function labelHit(parent, label)
    local hit = CreateFrame("Frame", nil, parent)
    hit:SetPoint("TOPLEFT", label, "TOPLEFT", -4, 5)
    hit:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 4, -5)
    hit:EnableMouse(true)
    return hit
end

-- REQ-UI-30: the i-th line of the ignored items, made on demand.
local IGNORED_H = 28
local function ignoredRow(f, i)
    local row = f.ignored[i]
    if row then return row end
    row = CreateFrame("Frame", nil, f.lower)
    row:SetSize(620, IGNORED_H - 4)
    row:SetPoint("TOPLEFT", 0, -(f.ignoredTop + (i - 1) * IGNORED_H))
    row.icon = W.ItemIconButton(row, 22)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = W.Text(row, 12, "text")
    row.name:SetPoint("LEFT", 32, 0)
    row.name:SetWidth(440)
    W.ItemHover(row) -- REQ-UI-20
    row.back = W.Button(row, L.OTHER_BACK, 120, function(self)
        Store.Author("OTHER_IGNORE", { item = self.item, ignored = false })
    end)
    row.back:SetPoint("RIGHT")
    row.back:SetHeight(22)
    f.ignored[i] = row
    return row
end

local REQUEST_H = 42 -- a removal request: player and item, the reason below

local function build(f)
    local scroll = W.Scroll(f)
    scroll:SetAllPoints()
    local c = scroll.content
    f.scroll = scroll
    local y = 0
    local function at(widget, x, dy)
        widget:SetPoint("TOPLEFT", c, "TOPLEFT", x or 0, -(y + (dy or 0)))
    end

    -- raid
    local h = UI.Heading(c, L.TAB_RAID); at(h); y = y + 26
    f.raidStatus = W.Text(c, 12, "text"); at(f.raidStatus); y = y + 22
    f.start = W.Button(c, L.START_RAID, 130, function()
        -- the typed loot officer and disenchanter count from the start (REQ-LOOT-03, -50)
        local ui = Store.DB().ui
        ui.lootLead = Env.ResolveName(f.lead:GetText())
        ui.deName = Env.ResolveName(f.de:GetText())
        ns.Raid.Start()
    end, "primary"); at(f.start)
    f.close = W.Button(c, L.CLOSE_RAID, 130, ns.Raid.Close); at(f.close, 138)
    y = y + 34
    -- loot rules of the raid (REQ-UI-23): one labelled row each, the explanation on the line below it
    -- (the content is only ~660 wide: text beside the controls was cut off, user 2026-12-13)
    local LABEL_W, CTRL_X, SET_X, INFO_W = 120, 124, 352, 520
    local function label(text)
        local t = W.Text(c, 12, "text"); at(t, 0, 7); t:SetText(text); t:SetWidth(LABEL_W)
        return t
    end
    local function info(dy) -- up to two lines under the control
        local t = W.Text(c, 11, "dim"); at(t, CTRL_X, dy or 30); t:SetWidth(INFO_W); t:SetWordWrap(true)
        t:SetJustifyV("TOP")
        return t
    end
    -- change one value of the running raid (RAID_MODE with everything else unchanged)
    local function applyRaid(change)
        local S = Store.State()
        local raid = S.activeRaid and S.raids[S.activeRaid]
        if not raid then return end
        local d = { raid = raid.id, mode = raid.mode, lead = raid.lead, ml = raid.ml, de = raid.de or false }
        for k, v in pairs(change) do d[k] = v end
        Store.Author("RAID_MODE", d)
    end
    local function current()
        local S = Store.State()
        return S.activeRaid and S.raids[S.activeRaid]
    end

    h = W.Text(c, 12, "accent2"); at(h); h:SetText(L.LOOT_RULES); y = y + 22

    label(L.ROW_GROUP_LOOT)
    f.mode = W.Button(c, "", 220, function() -- REQ-LOOT-03: at once while a raid runs
        local raid = current()
        local mode = ((raid and raid.mode) or ns.Raid.LootMode()) == "collect" and "gate" or "collect"
        Store.DB().ui.lootMode = mode
        applyRaid({ mode = mode })
        UI.Refresh()
    end); at(f.mode, CTRL_X)
    hoverTip(f.mode, textTip(L.GL_MODE_TIP_TITLE, L.GL_MODE_TIP))
    f.modeInfo = info()
    y = y + 62

    label(L.ROW_MASTER_LOOT)
    f.ml = W.Button(c, "", 220, function() -- REQ-LOOT-22: at once while a raid runs
        local raid = current()
        local ml = ((raid and raid.ml) or ns.Raid.MLMode()) == "later" and "spot" or "later"
        Store.DB().ui.mlMode = ml
        applyRaid({ ml = ml })
        UI.Refresh()
    end); at(f.ml, CTRL_X)
    hoverTip(f.ml, textTip(L.ML_MODE_TIP_TITLE, L.ML_MODE_TIP))
    f.mlInfo = info()
    -- the game's loot method; the leader can make themselves master looter (REQ-LOOT-56)
    f.lootGame = info(58)
    f.makeML = W.Button(c, L.MAKE_ME_ML, 190, function()
        if InCombatLockdown() then return Env.Print(L.NOT_IN_COMBAT) end
        if not Env.SetMasterLooter(Env.Me()) then Env.Print(L.MAKE_ME_ML_FAILED) end
        C_Timer.After(1, UI.Refresh)
    end, "primary"); at(f.makeML, SET_X)
    y = y + 92

    label(L.LOOT_OFFICER)
    f.lead = W.Edit(c, 220, L.LOOT_OFFICER); at(f.lead, CTRL_X)
    hoverTip(f.lead, textTip(L.LOOT_OFFICER, L.LOOT_OFFICER_TIP))
    W.Suggest(f.lead, function() return ns.Raid.StaffNames() end)
    local function applyLead()
        local p = Env.ResolveName(f.lead:GetText())
        if p and not Store.IsStaff(p) then
            Env.Print(L.LEAD_NOT_OFFICER:format(p))
            return
        end
        Store.DB().ui.lootLead = p
        local raid = current()
        if raid and raid.lead ~= (p or Env.Me()) then applyRaid({ lead = p or Env.Me() }) end
        if f.lead.ClearFocus then f.lead:ClearFocus() end
        f.leadShown = nil
        UI.Refresh()
    end
    f.lead.onEnter = applyLead
    f.setMode = W.Button(c, L.SET, 70, applyLead); at(f.setMode, SET_X)
    hoverTip(f.setMode, textTip(L.SET, L.SET_LEAD_TIP))
    f.leadInfo = info()
    y = y + 62

    -- disenchanter (REQ-LOOT-50): items nobody wants go to them, in every loot mode
    label(L.DISENCHANTER)
    f.de = W.Edit(c, 220, L.DISENCHANTER); at(f.de, CTRL_X)
    hoverTip(f.de, textTip(L.DISENCHANTER, L.DISENCHANTER_TIP))
    W.Suggest(f.de, function() return Env.GroupNames() end)
    local function applyDE()
        local de = Env.ResolveName(f.de:GetText())
        Store.DB().ui.deName = de
        local raid = current()
        if raid and raid.de ~= de then applyRaid({ de = de or false }) end
        if f.de.ClearFocus then f.de:ClearFocus() end
        f.deShown = nil -- follow the saved value again
        UI.Refresh()
    end
    f.de.onEnter = applyDE
    f.setDE = W.Button(c, L.SET, 70, applyDE); at(f.setDE, SET_X)
    hoverTip(f.setDE, textTip(L.SET, L.SET_DE_TIP))
    f.deInfo = info()
    y = y + 66

    f.benchName = W.Edit(c, 190, L.PLAYER_NAME); at(f.benchName)
    W.Suggest(f.benchName, function() return Q.Raiders(Store.State()) end) -- only members can be benched
    f.bench = W.Button(c, L.BENCH, 110, function()
        local p = Env.ResolveName(f.benchName:GetText())
        local S = Store.State()
        if p and S.activeRaid then Store.Author("BENCH", { raid = S.activeRaid, player = p }) end
    end); at(f.bench, 198)
    f.unbench = W.Button(c, L.UNBENCH, 130, function()
        local p = Env.ResolveName(f.benchName:GetText())
        local S = Store.State()
        if p and S.activeRaid then Store.Author("UNBENCH", { raid = S.activeRaid, player = p }) end
    end); at(f.unbench, 314)
    y = y + 30
    f.benched = W.Text(c, 11, "dim"); at(f.benched); f.benched:SetWidth(620); y = y + 30

    -- removal requests
    h = UI.Heading(c, L.PENDING_REMOVALS); at(h); y = y + 26
    f.requests = {}
    f.requestsTop = y
    for i = 1, 6 do
        local row = CreateFrame("Frame", nil, c)
        row:SetSize(620, REQUEST_H - 4)
        at(row)
        row.text = W.Text(row, 12, "text")
        row.text:SetPoint("TOPLEFT", 0, -3)
        row.why = W.Text(row, 11, "dim") -- REQ-BIS-16
        row.why:SetPoint("TOPLEFT", 0, -21)
        row.why:SetWidth(400)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self) -- the whole reason
            if self.reason then textTip(L.REASON, self.reason)(self) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        W.ItemHover(row) -- REQ-UI-20
        row.approve = W.Button(row, L.APPROVE, 100, function(self)
            Store.Author(self.own and "BIS_REMOVE_CANCEL" or "BIS_REMOVE_OK", { req = self.req })
        end, "primary")
        row.approve:SetPoint("RIGHT")
        row.approve:SetHeight(22)
        row.decline = W.Button(row, L.DECLINE, 100, function(self)
            Store.Author("BIS_REMOVE_DECLINE", { req = self.req }) -- REQ-BIS-14
        end, "danger")
        row.decline:SetPoint("RIGHT", row.approve, "LEFT", -8, 0)
        row.decline:SetHeight(22)
        f.requests[i] = row
        y = y + REQUEST_H
    end
    f.noRequests = W.Text(c, 12, "dim"); f.noRequests:SetText("-")
    f.noRequests:SetPoint("TOPLEFT", f.requests[1], "TOPLEFT", 0, -4)

    -- everything below the requests moves up or down with their number (see refresh)
    local lower = CreateFrame("Frame", nil, c)
    lower:SetPoint("RIGHT", c, "RIGHT")
    f.lower = lower
    c = lower
    y = 0

    -- phase
    h = UI.Heading(c, L.PHASE); at(h); y = y + 26
    f.phase = W.Text(c, 12, "text"); at(f.phase); y = y + 22
    f.phaseName = W.Edit(c, 190, L.PHASE_NAME); at(f.phaseName)
    f.startPhase = W.Button(c, L.START_PHASE, 160, function()
        local name = f.phaseName:GetText()
        UI.Confirm(L.CONFIRM_PHASE, function()
            Store.Author("PHASE_START", { name = name ~= "" and name or nil })
            f.phaseName:SetText("")
        end)
    end, "danger"); at(f.startPhase, 198)
    y = y + 40

    -- settings
    h = UI.Heading(c, L.SETTINGS); at(h); y = y + 26
    f.settings = {}
    for _, key in ipairs(SETTING_KEYS) do
        local label = W.Text(c, 12, "text"); at(label, 0, 5); label:SetText(L["SET_" .. key])
        local tip = function(self) settingTooltip(self, key) end
        if ns.Rules.SETTINGS[key].toggle then -- REQ-UI-24
            local check = W.Check(c, function(self)
                Store.Author("SETTING", { key = key, value = Q.Setting(Store.State(), key) == 1 and 0 or 1 })
                tip(self) -- the tooltip is open: show the new value
            end); at(check, 240, 2)
            for _, w in ipairs({ labelHit(c, label), check }) do hoverTip(w, tip) end
            f.settings[key] = { check = check }
        else
            local edit = W.Edit(c, 60, ""); at(edit, 240)
            local set = W.Button(c, L.SET, 70, function()
                local v = tonumber(edit:GetText())
                if v then Store.Author("SETTING", { key = key, value = v }) end
            end); at(set, 308)
            for _, w in ipairs({ labelHit(c, label), edit, set }) do hoverTip(w, tip) end
            f.settings[key] = { edit = edit, set = set }
        end
        y = y + 28
    end
    y = y + 10

    -- ignored items (REQ-UI-30)
    h = UI.Heading(c, L.IGNORED_ITEMS); at(h); y = y + 26
    local note = W.Text(c, 11, "dim"); at(note); note:SetWidth(620); note:SetWordWrap(true)
    note:SetJustifyV("TOP"); note:SetHeight(28); note:SetText(L.IGNORED_ITEMS_INFO); y = y + 34
    f.ignoreEdit = W.Edit(c, 340, L.ADD_ITEM_HINT); at(f.ignoreEdit)
    local function ignore()
        if not Store.IsStaff() or not Store.ready then return end
        local item = Env.ParseItem(f.ignoreEdit:GetText())
        if not item then return Env.Print(L.ADD_ITEM_HINT) end
        if Store.State().ignored[item] or Store.Author("OTHER_IGNORE", { item = item, ignored = true }) then
            f.ignoreEdit:SetText("")
        end
    end
    f.ignoreEdit.onEnter = ignore
    f.ignoreAdd = W.Button(c, L.OTHER_IGNORE, 110, ignore, "primary"); at(f.ignoreAdd, 348)
    f.ignoreAdd.tooltip = L.OTHER_IGNORE_TIP
    y = y + 34
    f.ignored, f.ignoredTop = {}, y
    f.noIgnored = W.Text(c, 12, "dim"); at(f.noIgnored, 0, 4); f.noIgnored:SetText("-")

    -- everything below moves with the number of ignored items (see refresh)
    local tail = CreateFrame("Frame", nil, c)
    tail:SetPoint("RIGHT", c, "RIGHT")
    f.tail = tail
    c = tail
    y = 0

    -- sync
    h = UI.Heading(c, L.SYNC); at(h); y = y + 26
    f.syncState = W.Text(c, 12, "text"); at(f.syncState); y = y + 22
    f.syncNow = W.Button(c, L.SYNC_NOW, 130, function()
        ns.Sync.SendSummary()
        ns.Sync.Ping()
    end); at(f.syncNow); y = y + 32
    f.peers = W.Text(c, 12, "text"); at(f.peers); f.peers:SetWidth(620); f.peers:SetWordWrap(true)
    f.peers:SetJustifyV("TOP"); f.peers:SetHeight(400); y = y + 410

    f.delete = W.Button(c, L.DELETE_ROSTER, 150, function()
        UI.Confirm(L.CONFIRM_DELETE, function() Store.Author("ROSTER_DELETE") end)
    end, "danger"); at(f.delete); y = y + 40
    tail:SetHeight(y)
    f.tailHeight = y
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local S = Store.State()
    local staff, owner, ready = Store.IsStaff(), Store.IsOwner(), Store.ready
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if raid then
        f.raidStatus:SetText(Theme.Color("good", "» ") .. L.RAID_RUNNING:format(UI.Time(raid.startT), UI.Name(raid.startedBy)))
        local names = {}
        for p in pairs(raid.bench) do names[#names + 1] = p end
        table.sort(names)
        local att = ns.U.Count(raid.attendees)
        f.benched:SetText(L.COL_ATTENDANCE .. ": " .. att .. "    " .. L.BENCHED .. ": " .. (#names > 0 and UI.Names(names) or "-"))
    else
        f.raidStatus:SetText(Theme.Color("dim", L.NO_RAID))
        f.benched:SetText("")
    end
    f.start:SetEnabled(staff and ready and not raid)
    f.close:SetEnabled(staff and ready and raid ~= nil)
    if raid and f.modeRaid ~= raid.id then -- a running raid: start from its values
        f.modeRaid = raid.id
        local ui = Store.DB().ui
        ui.lootMode, ui.lootLead, ui.mlMode, ui.deName = raid.mode, raid.lead, raid.ml, raid.de
    end
    -- REQ-UI-23: the running raid's values, else what the next start will use
    local mode = raid and raid.mode or ns.Raid.LootMode()
    f.mode:SetLabel(mode == "collect" and L.MODE_COLLECT or L.MODE_GATE)
    f.mode:SetEnabled(staff and ready)
    f.modeInfo:SetText(mode == "collect" and L.MODE_COLLECT_INFO or L.MODE_GATE_INFO)
    local ml = raid and raid.ml or ns.Raid.MLMode()
    f.ml:SetLabel(ml == "later" and L.ML_LATER or L.ML_SPOT)
    f.ml:SetEnabled(staff and ready)
    f.mlInfo:SetText(ml == "later" and L.ML_LATER_INFO or L.ML_SPOT_INFO)
    local method, looter = Env.LootMethod()
    local me = Env.Me()
    if method == "master" then
        f.lootGame:SetText(Theme.Color("good", L.GAME_ML_ON:format(looter and UI.Name(looter) or "?")))
    else
        local name = method and L["LOOT_METHOD_" .. method] or "?"
        if name == "LOOT_METHOD_" .. tostring(method) then name = tostring(method) end
        f.lootGame:SetText(Theme.Color("warn", L.GAME_ML_OFF:format(name)))
    end
    local leader = IsInGroup() and UnitIsGroupLeader and UnitIsGroupLeader("player")
    f.makeML:SetShown(leader and not (method == "master" and looter == me) and true or false)

    local leadWant = raid and raid.lead or ns.Raid.LootLead() or ""
    if not f.lead:HasFocus() and leadWant ~= f.leadShown then -- typed text is never overwritten
        f.lead:SetText(leadWant)
        f.leadShown = leadWant
    end
    f.setMode:SetEnabled(staff and ready)
    f.leadInfo:SetText(L.LOOT_OFFICER_INFO)
    local deWant = raid and (raid.de or "") or (ns.Raid.DEName() or "")
    if not f.de:HasFocus() and deWant ~= f.deShown then
        f.de:SetText(deWant)
        f.deShown = deWant
    end
    f.setDE:SetEnabled(staff and ready)
    local de = raid and raid.de or (not raid and ns.Raid.DEName())
    f.deInfo:SetText(L.DE_INFO .. " " .. (de and L.DE_NOW:format(UI.Name(de)) or L.DE_NONE))
    for _, b in ipairs({ f.bench, f.unbench }) do b:SetEnabled(staff and ready and raid ~= nil) end

    local reqs = Q.PendingRequests(S)
    f.noRequests:SetShown(#reqs == 0)
    local lowerTop = f.requestsTop + math.max(1, math.min(#reqs, #f.requests)) * REQUEST_H + 12
    f.lower:ClearAllPoints()
    f.lower:SetPoint("TOPLEFT", f.scroll.content, "TOPLEFT", 0, -lowerTop)
    f.lower:SetPoint("RIGHT", f.scroll.content, "RIGHT")
    local ignored = Q.IgnoredItems(S) -- REQ-UI-30
    f.noIgnored:SetShown(#ignored == 0)
    f.ignoreAdd:SetEnabled(staff and ready)
    for i, item in ipairs(ignored) do
        local row = ignoredRow(f, i)
        row:Show()
        row.icon:SetItem(item)
        row.name:SetText(W.ItemLink(item))
        row.back.item = item
        row.back:SetEnabled(staff and ready)
    end
    for i = #ignored + 1, #f.ignored do f.ignored[i]:Hide() end
    local tailTop = f.ignoredTop + math.max(1, #ignored) * IGNORED_H + 12
    f.tail:ClearAllPoints()
    f.tail:SetPoint("TOPLEFT", f.lower, "TOPLEFT", 0, -tailTop)
    f.tail:SetPoint("RIGHT", f.lower, "RIGHT")
    f.lower:SetHeight(tailTop + f.tailHeight)
    f.scroll:SetContentHeight(lowerTop + tailTop + f.tailHeight)
    for i, row in ipairs(f.requests) do
        local r = reqs[i]
        row:SetShown(r ~= nil)
        if r then
            row.text:SetText(UI.PlayerText(S, r.player, true) .. ": " .. W.ItemLink(r.item))
            local gone = Q.Dropped(S, r.item) -- REQ-BIS-17: can only be declined or cancelled
            row.reason = r.why
            row.why:SetText((gone and Theme.Color("warn", L.DROPPED_NO_REMOVAL) .. "  ·  " or "") .. (r.why or L.NO_REASON))
            -- own request: cancel it (REQ-BIS-13); nobody approves their own (REQ-BIS-07)
            local own = r.player == Env.Me()
            row.approve.req, row.approve.own = r.id, own
            row.approve.text:SetText(own and L.CANCEL_REQUEST_SHORT or L.APPROVE)
            row.approve:SetEnabled(ready and (own or (staff and not gone)))
            row.decline.req = r.id
            row.decline:SetShown(staff and not own)
            row.decline:SetEnabled(ready)
        end
    end

    local phaseName = S.phase.name or (S.phase.n == 0 and "-" or "")
    f.phase:SetText(L.PHASE_CURRENT:format(S.phase.n, phaseName) .. (S.phase.startT and ("  ·  " .. UI.Time(S.phase.startT)) or ""))
    f.startPhase:SetEnabled(staff and ready and not raid)

    for key, s in pairs(f.settings) do
        if s.check then
            s.check:SetChecked(Q.Setting(S, key) == 1)
            s.check:SetEnabled(staff and ready)
        else
            if not s.edit:HasFocus() then s.edit:SetText(tostring(Q.Setting(S, key))) end
            s.set:SetEnabled(staff and ready)
        end
    end

    -- REQ-SYNC-08, -17, -19: the same line as the footer with this client's count, then every online player's
    -- state, counts, progress and addon version
    local st, lines = ns.Sync.Status(), {}
    f.syncState:SetText(UI.SyncText() .. (st and ("    " .. UI.SyncMine(st)) or ""))
    for _, p in ipairs(st and st.list or {}) do
        lines[#lines + 1] = ("%s  %s  %s  %s"):format(UI.Name(p.name),
            Theme.Color(UI.SYNC_COLOR[p.state], L["SYNC_STATE_" .. p.state]), UI.SyncDetail(p),
            p.ver and Theme.Color("dim", "v" .. p.ver) or "")
    end
    f.peers:SetText(table.concat(lines, "\n"))
    f.delete:SetShown(owner)
    f.delete:SetEnabled(ready)
end

-- owner and officers only (REQ-UI-17)
UI.Register("raid", L.TAB_MANAGE, build, refresh, function() return Store.IsStaff() end)
