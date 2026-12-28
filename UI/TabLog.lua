-- Audit log (REQ-UI-06): every event in global order, newest first, with verdicts and integrity issues.
-- Repeated reports of one drop or trade share a row (REQ-UI-27).
local _, ns = ...
local Theme, W, Store, L, UI = ns.Theme, ns.W, ns.View, ns.L, ns.UI -- Store: the view (REQ-UI-31)

local PAGE = 100
local page = 1
local showAll = false

local function describe(ev)
    local d = ev.d
    local k = ev.k
    if k == "BIS_ADD" then return W.ItemLink(d.item) end
    if k == "BIS_REMOVE_REQ" then
        return W.ItemLink(d.item) .. (ns.Rules.IsReason(d.why) and ": " .. d.why or "") -- REQ-BIS-16
    end
    if k == "BIS_REMOVE_OK" or k == "BIS_REMOVE_CANCEL" or k == "BIS_REMOVE_DECLINE" then return tostring(d.req) end
    if k == "OFFICER_ADD" or k == "OFFICER_REMOVE" then return UI.Name(d.player) end
    if k == "OWNER_TRANSFER" then return "-> " .. UI.Name(d.to) end
    if k == "SETTING" then return tostring(d.key) .. " = " .. tostring(d.value) end
    if k == "ATTEND" and type(d.players) == "table" then return UI.Names(d.players) end
    if k == "BENCH" or k == "UNBENCH" then return UI.Name(d.player) end
    if k == "LOOT_RECEIVE" or k == "LOOT_ASSIGN" then
        return W.ItemLink(d.item) .. " -> " .. UI.Name(d.player) .. (d.how and (" (" .. d.how .. ")") or "")
    end
    if k == "TRADE" and type(d.i1) == "table" and type(d.i2) == "table" then
        local a, b = {}, {}
        for _, i in ipairs(d.i1) do a[#a + 1] = W.ItemLink(i) end
        for _, i in ipairs(d.i2) do b[#b + 1] = W.ItemLink(i) end
        return ("%s: %s <-> %s: %s"):format(UI.Name(d.p1), table.concat(a, " "), UI.Name(d.p2), table.concat(b, " "))
    end
    if k == "PHASE_START" then return tostring(d.name or "") end
    if k == "ATTEND_SET" then return UI.Name(d.player) .. (d.present and " +" or " -") end
    if k == "LOOT_ADD" then return W.ItemLink(d.item) .. " -> " .. UI.Name(d.player) end
    if k == "LOOT_FIX" and type(d.key) == "string" then
        local item = tonumber(d.key:match("|(%d+)|"))
        return (item and W.ItemLink(item) or d.key) .. " -> " .. (d.player and UI.Name(d.player) or L.NOBODY)
    end
    if k == "DISENCHANT" then return W.ItemLink(d.item) .. " -> " .. UI.Name(d.player) end
    if k == "ROLL_RESULT" and type(d.rolls) == "table" then
        return UI.ItemCount(d.item, d.count) .. " -> " .. UI.Names(d.winners or { d.winner })
    end
    if k == "ROLL_WINNERS" and type(d.winners) == "table" then
        local r = ns.Query.FindRoll(Store.State(), d.raid, d.roll)
        return (r and W.ItemLink(r.item) or tostring(d.roll)) .. " -> " .. (#d.winners > 0 and UI.Names(d.winners) or L.NOBODY)
    end
    if k == "LOOT_HOLD" and type(d.key) == "string" then
        local item = tonumber(d.key:match("|(%d+)|"))
        return item and W.ItemLink(item) or d.key
    end
    if k == "ROSTER_CREATE" then return tostring(d.guild) end
    if k == "RAID_DELETE" or k == "RAID_RESTORE" then
        local raid = Store.State().raids[d.raid]
        return raid and L.RAID_OF:format(UI.Time(raid.startT)) or tostring(d.raid)
    end
    if k == "RAID_ATTENDANCE" then -- REQ-RAID-19
        local raid = Store.State().raids[d.raid]
        return (raid and L.RAID_OF:format(UI.Time(raid.startT)) or tostring(d.raid)) .. ": "
            .. (d.counts and L.RAID_COUNTED or L.RAID_NOT_COUNTED)
    end
    if k == "OTHER_IGNORE" then return W.ItemLink(d.item) .. ": " .. (d.ignored and L.OTHER_IGNORED or L.OTHER_COUNTS) end
    if k == "OTHER_ADD" then return "+ " .. W.ItemLink(d.item) .. " -> " .. UI.Name(d.player) end
    if k == "OTHER_REMOVE" and type(d.key) == "string" then
        local S = Store.State()
        local e = S.copies[d.key] or S.otherAdded[d.key]
        return (d.removed and "- " or "+ ") .. (e and W.ItemLink(e.item) or d.key) .. " -> " .. UI.Name(d.player)
    end
    if k == "MEMBER_ADD" and type(d.players) == "table" then return "+ " .. UI.Names(d.players) end
    if k == "MEMBER_REMOVE" then return "- " .. UI.Name(d.player) end
    return ""
end
ns.UI.Describe = describe

local function build(f)
    f.issues = W.Text(f, 12, "dim")
    f.issues:SetPoint("TOPLEFT")
    f.all = W.Button(f, L.LOG_SHOW_ALL, 150, function() showAll = not showAll; page = 1; UI.Refresh() end)
    f.all:SetPoint("TOPRIGHT", -150, 2)
    f.issues:SetPoint("RIGHT", f.all, "LEFT", -8, 0)
    f.issues:SetJustifyH("LEFT")
    f.issues:SetWordWrap(true)
    f.prev = W.Button(f, L.PREV, 30, function() page = math.max(1, page - 1); UI.Refresh() end)
    f.prev:SetPoint("TOPRIGHT", -110, 2)
    f.next = W.Button(f, L.NEXT, 30, function() page = page + 1; UI.Refresh() end)
    f.next:SetPoint("TOPRIGHT", 0, 2)
    f.page = W.Text(f, 11, "dim", "CENTER")
    f.page:SetPoint("RIGHT", f.next, "LEFT", -8, 0)
    f.page:SetWidth(64)

    f.list = W.List(f, 22, function(row)
        row.time = W.Text(row, 11, "dim"); row.time:SetPoint("LEFT", 4, 0); row.time:SetWidth(78)
        row.author = W.Text(row, 11, "text"); row.author:SetPoint("LEFT", 86, 0); row.author:SetWidth(120)
        row.kind = W.Text(row, 11, "accent"); row.kind:SetPoint("LEFT", 210, 0); row.kind:SetWidth(110)
        row.detail = W.Text(row, 11, "text"); row.detail:SetPoint("LEFT", 324, 0); row.detail:SetWidth(250)
        row.verdict = W.Text(row, 11, "good", "RIGHT"); row.verdict:SetPoint("RIGHT", -6, 0); row.verdict:SetWidth(110)
        row:SetScript("OnEnter", function(self)
            self.hover:Show()
            if not self.ev then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:AddLine(self.ev.k .. "  " .. self.id, 1, 1, 1)
            GameTooltip:AddLine("lamport " .. self.ev.l .. "  hash " .. self.ev.h, 0.7, 0.7, 0.7)
            if self.ev.k == "BIS_REMOVE_REQ" and ns.Rules.IsReason(self.ev.d.why) then
                GameTooltip:AddLine(L.REASON .. ": " .. self.ev.d.why, 0.8, 0.8, 0.9, true)
            end
            if self.double then GameTooltip:AddLine(L.LOG_DOUBLE, 0.8, 0.8, 0.9, true) end
            if self.also then
                local names = {}
                for i, e in ipairs(self.also) do names[i] = e.a end
                GameTooltip:AddLine(L.LOG_ALSO:format(UI.Names(names)), 0.8, 0.8, 0.9, true)
            end
            if self.flag then GameTooltip:AddLine(self.flag, 1, 0.4, 0.4) end
            if self.reason then GameTooltip:AddLine(self.reason, 1, 0.6, 0.4) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
        W.ItemHover(row) -- items in the detail text; the row tooltip comes back after (REQ-UI-20)
    end, function(row, item)
        local ev, v = item.ev, item.verdict
        row.ev, row.id, row.flag, row.double, row.also = ev, item.id, item.flag, item.double, item.also
        row.reason = v and not v.ok and v.reason or (v and v.note)
        row.time:SetText(UI.Time(ev.t))
        row.author:SetText(UI.Name(ev.a))
        row.kind:SetText(ev.k)
        row.detail:SetText((item.also and Theme.Color("dim", (#item.also + 1) .. "x ") or "") .. describe(ev))
        local text
        if item.flag then
            text = Theme.Color("bad", item.flag)
        elseif v and v.ok then
            text = Theme.Color("good", L.OK)
        else
            text = Theme.Color("bad", L.DENIED .. (v and v.reason and (": " .. v.reason) or ""))
        end
        row.verdict:SetText(text)
    end)
    f.list:SetPoint("TOPLEFT", 0, -30)
    f.list:SetPoint("BOTTOMRIGHT")
end

local function refresh(f)
    if UI.NoRoster(f, true) then return end -- REQ-UI-14: outsiders see no events
    local log = Store.Log()
    if not log then
        f.list:SetData({})
        return
    end
    local S = Store.State()
    local issues, tampered = log:Issues()
    local counts, flags, doubles = { fork = 0, chain = 0, gap = 0 }, {}, {}
    for _, i in ipairs(issues) do
        counts[i.kind] = counts[i.kind] + 1
        if i.kind == "chain" then flags[i.id] = i.kind elseif i.kind == "fork" then doubles[i.id] = true end
    end
    f.issues:SetText(L.LOG_ISSUES:format(counts.chain, counts.gap, tampered, counts.fork))
    f.all.text:SetText(showAll and L.LOG_SHOW_GROUPED or L.LOG_SHOW_ALL)
    local sorted = ns.Query.LogRows(log:Sorted(), S.verdicts, showAll)
    local pages = math.max(1, math.ceil(#sorted / PAGE))
    page = math.min(page, pages)
    f.page:SetText(L.PAGE:format(page, pages))
    local data = {}
    local first = #sorted - (page - 1) * PAGE
    for i = first, math.max(1, first - PAGE + 1), -1 do
        local r = sorted[i]
        data[#data + 1] = { ev = r.ev, id = r.id, also = r.also, verdict = S.verdicts[r.id], flag = flags[r.id],
            double = doubles[ns.Log.IdOf(r.ev)] }
    end
    f.list:SetData(data)
end

UI.Register("log", L.TAB_LOG, build, refresh)
