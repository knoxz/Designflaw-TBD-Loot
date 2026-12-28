-- Main window: header, left navigation, pages, footer status (REQ-UI-01).
local _, ns = ...
local Theme, W, Env, Store, L = ns.Theme, ns.W, ns.Env, ns.View, ns.L -- Store: the view (REQ-UI-31)

local UI = { pages = {}, order = {} }
ns.UI = UI

UI.Confirm = W.Confirm

-- Pages register themselves: UI.Register(key, label, build(frame), refresh(frame), visible())
-- visible: optional; a page whose visible() is false has no nav button and can't be shown (REQ-UI-17).
function UI.Register(key, label, build, refresh, visible)
    UI.pages[key] = { key = key, label = label, build = build, refresh = refresh, visible = visible }
    UI.order[#UI.order + 1] = key
end

local frame, current

local function visible(key)
    local page = UI.pages[key]
    return page ~= nil and (not page.visible or page.visible())
end
UI.Visible = visible

-- stack the nav buttons of the visible pages without gaps
local function layoutNav()
    local i = 0
    for _, key in ipairs(UI.order) do
        local b = frame.nav[key]
        local shown = visible(key)
        b:SetShown(shown)
        if shown then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 0, -12 - i * 36)
            i = i + 1
        end
    end
end

local function navButton(parent, page, index)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(150, 34)
    b.fill = W.Fill(b, "accent", 0, "ARTWORK")
    b.bar = b:CreateTexture(nil, "OVERLAY")
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(3)
    Theme.Fade(b.bar, "accent2", "VERTICAL", 1, 1)
    b.glow = b:CreateTexture(nil, "ARTWORK")
    b.glow:SetAllPoints()
    Theme.Fade(b.glow, "accent", "HORIZONTAL", 0.22, 0)
    b.text = W.Text(b, 13, "dim")
    b.text:SetPoint("LEFT", 18, 0)
    b.text:SetText(page.label)
    b:SetScript("OnEnter", function(self) if current ~= page.key then self.text:SetTextColor(1, 1, 1) end end)
    b:SetScript("OnLeave", function(self) if current ~= page.key then self.text:SetTextColor(unpack(Theme.C.dim)) end end)
    b:SetScript("OnClick", function() UI.Show(page.key) end)
    function b:SetActive(active)
        self.bar:SetShown(active)
        self.glow:SetShown(active)
        self.text:SetTextColor(unpack(active and Theme.C.title or Theme.C.dim))
    end
    return b
end

local function build()
    frame = CreateFrame("Frame", "TBDLootFrame", UIParent)
    frame:SetSize(934, 540)
    frame:SetScale(Store.DB().ui.scale or 1) -- REQ-UI-18; before the position, whose offsets are in scaled units
    local pos = Store.DB().ui.pos
    if pos then
        frame:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3])
    else
        frame:SetPoint("CENTER")
    end
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, _, x, y = self:GetPoint()
        Store.DB().ui.pos = { p, x, y }
    end)
    tinsert(UISpecialFrames, "TBDLootFrame")

    W.Fill(frame, "frame", 1)
    W.Border(frame, "border")
    -- violet glows in two corners
    -- soft violet light from the top and a magenta hint from the bottom; both fade out, no hard edges
    local g1 = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    g1:SetPoint("TOPLEFT", 1, -47)
    g1:SetPoint("TOPRIGHT", -1, -47)
    g1:SetHeight(220)
    Theme.Fade(g1, "accent", "VERTICAL", 0, 0.06)
    local g2 = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    g2:SetPoint("BOTTOMLEFT", 1, 1)
    g2:SetPoint("BOTTOMRIGHT", -1, 1)
    g2:SetHeight(160)
    Theme.Fade(g2, "accent2", "VERTICAL", 0.04, 0)

    -- header
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(46)
    W.Fill(header, "header", 1)
    local line = header:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    Theme.Fade(line, "accent", "HORIZONTAL", 0.9, 0.05)
    local logo = W.Text(header, 18, "title")
    logo:SetPoint("LEFT", 18, 0)
    logo:SetText("Designflaw <TBD> " .. Theme.Color("accent", "Loot"))
    frame.subtitle = W.Text(header, 12, "dim")
    frame.subtitle:SetPoint("LEFT", logo, "RIGHT", 14, -1)
    frame.chip = W.Text(header, 12, "accent2", "RIGHT")
    frame.chip:SetPoint("RIGHT", -52, 0)
    frame.switch = W.Button(header, "", 180, function(self) -- REQ-UI-31
        if self.key then UI.SwitchView(self.key) end
    end)
    frame.switch:SetPoint("LEFT", frame.subtitle, "RIGHT", 14, 1)
    frame.switch.text:SetWidth(170)
    frame.switch.text:SetWordWrap(false)
    frame.switch.tooltip = L.VIEW_SWITCH_TIP
    local close = CreateFrame("Button", nil, header)
    close:SetSize(28, 28)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.Text(close, 16, "dim", "CENTER")
    close.text:SetPoint("CENTER")
    close.text:SetText("×")
    close:SetScript("OnEnter", function(self) self.text:SetTextColor(unpack(Theme.C.accent2)) end)
    close:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(Theme.C.dim)) end)
    close:SetScript("OnClick", function() frame:Hide() end)

    -- sidebar
    local side = CreateFrame("Frame", nil, frame)
    side:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    side:SetPoint("BOTTOMLEFT", 1, 1)
    side:SetWidth(150)
    W.Fill(side, "sidebar", 1)
    local sep = side:CreateTexture(nil, "BORDER")
    sep:SetPoint("TOPRIGHT")
    sep:SetPoint("BOTTOMRIGHT")
    sep:SetWidth(1)
    Theme.Paint(sep, "borderDim")
    frame.nav = {}
    for i, key in ipairs(UI.order) do frame.nav[key] = navButton(side, UI.pages[key], i) end
    frame.version = W.Text(side, 10, "dim")
    frame.version:SetPoint("BOTTOMLEFT", 12, 10)
    frame.version:SetText("v" .. ns.VERSION)

    -- footer
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(24)
    W.Fill(footer, "header", 1)
    frame.status = W.Text(footer, 11, "dim")
    frame.status:SetPoint("LEFT", 12, 0)
    -- hovering the sync line lists the online players and their state (REQ-SYNC-17)
    local hit = CreateFrame("Frame", nil, footer)
    hit:SetPoint("TOPLEFT", frame.status, "TOPLEFT", -4, 6)
    hit:SetPoint("BOTTOMRIGHT", frame.status, "BOTTOMRIGHT", 4, -6)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self) UI.SyncTooltip(self) end)
    hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.statusHit = hit

    UI.ScaleGrip(frame)

    -- page host
    local host = CreateFrame("Frame", nil, frame)
    host:SetPoint("TOPLEFT", side, "TOPRIGHT", 16, -14)
    host:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -16, 10)
    frame.host = host
    for _, key in ipairs(UI.order) do
        local page = UI.pages[key]
        local f = CreateFrame("Frame", nil, host)
        f:SetAllPoints()
        f:Hide()
        page.frame = f
        page.build(f)
    end
    frame:SetScript("OnShow", function() UI.Refresh() end)
end

-- Scale grip (REQ-UI-18) ------------------------------------------------
local MIN_SCALE, MAX_SCALE = 0.6, 1.5

-- the frame's top-left corner in UIParent units
local function topLeft(f)
    local s = f:GetScale()
    return f:GetLeft() * s, f:GetTop() * s
end

-- keep the top-left corner where it is and store the position in the frame's own (scaled) units
local function place(f, left, top, scale)
    f:SetScale(scale)
    f:ClearAllPoints()
    local x, y = left / scale, (top - UIParent:GetHeight()) / scale
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
    local ui = Store.DB().ui
    ui.scale, ui.pos = scale, { "TOPLEFT", x, y }
end

function UI.SetScale(scale)
    if not frame then build() end
    scale = math.max(MIN_SCALE, math.min(MAX_SCALE, scale))
    local left, top = topLeft(frame)
    place(frame, left, top, scale)
end

function UI.ScaleGrip(f)
    local g = CreateFrame("Button", nil, f)
    g:SetSize(16, 16)
    g:SetPoint("BOTTOMRIGHT", -2, 2)
    g:SetFrameLevel(f:GetFrameLevel() + 20)
    g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    g:RegisterForClicks("RightButtonUp")
    g:SetScript("OnClick", function() UI.SetScale(1) end)
    g:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.SCALE_TITLE:format(math.floor(f:GetScale() * 100 + 0.5)), 1, 1, 1)
        GameTooltip:AddLine(L.SCALE_TIP, 0.8, 0.8, 0.9, true)
        GameTooltip:Show()
    end)
    g:SetScript("OnLeave", function() GameTooltip:Hide() end)
    g:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local left, top = topLeft(f)
        local w, h = f:GetWidth(), f:GetHeight()
        self:SetScript("OnUpdate", function()
            local ui = UIParent:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / ui, cy / ui
            -- the larger of the two drag directions decides, so the window follows the cursor
            local scale = math.max((cx - left) / w, (top - cy) / h)
            place(f, left, top, math.max(MIN_SCALE, math.min(MAX_SCALE, scale)))
        end)
    end)
    g:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    g:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    f.grip = g
    return g
end

function UI.Show(key)
    if not frame then build() end
    key = key or current or "bis"
    if not visible(key) then key = "bis" end
    current = key
    for k, page in pairs(UI.pages) do
        page.frame:SetShown(k == key)
        frame.nav[k]:SetActive(k == key)
    end
    frame:Show()
    UI.Refresh()
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide() else UI.Show() end
end

function UI.IsShown() return frame and frame:IsShown() end

-- REQ-SYNC-17: one line on how this client compares with the other online addon users; no checksums.
local STATE_COLOR = { same = "good", behind = "warn", ahead = "warn", differs = "bad", old = "bad" }

UI.SYNC_COLOR = STATE_COLOR

-- REQ-SYNC-19: "45 s" / "3 min"
local function duration(sec)
    sec = math.max(0, math.floor(sec or 0))
    if sec < 120 then return L.SYNC_SEC:format(sec) end
    return L.SYNC_MIN:format(math.floor(sec / 60))
end

-- REQ-SYNC-19: officer detail for one peer of Sync.Status(): counts, progress, last heard.
function UI.SyncDetail(p)
    local parts = {}
    if p.state == "same" then
        if p.cnt then parts[1] = L.SYNC_D_same:format(p.cnt) end
    elseif p.state == "behind" and p.cnt then
        parts[1] = L.SYNC_D_behind:format(p.cnt, p.cnt - p.diff, -p.diff)
    elseif p.state == "ahead" and p.cnt then
        parts[1] = L.SYNC_D_ahead:format(p.cnt, p.diff)
    elseif p.state == "differs" then
        parts[1] = L.SYNC_D_differs
    end
    if p.state ~= "same" and p.state ~= "old" then
        if p.receiving then
            parts[#parts + 1] = Theme.Color("good", L.SYNC_RECEIVING:format(p.wait))
        else
            parts[#parts + 1] = Theme.Color("warn", L.SYNC_STILL:format(duration(p.still)))
        end
    end
    parts[#parts + 1] = Theme.Color("dim", L.SYNC_HEARD:format(duration(p.heard)))
    return table.concat(parts, " · ")
end

-- REQ-SYNC-19: this client's own count and what it still waits for.
function UI.SyncMine(st)
    local s = L.SYNC_MINE:format(st.cnt or 0)
    if (st.wait or 0) > 0 then s = s .. " · " .. Theme.Color("good", L.SYNC_RECEIVING:format(st.wait)) end
    return s
end

function UI.SyncText()
    if Store.Viewing() then -- REQ-UI-31
        return Theme.Color("warn", L.VIEW_ONLY) .. "  " .. Theme.Color("dim", L.VIEW_AS_OF:format(UI.Time(Store.AsOf())))
    end
    if not Store.ready then return Theme.Color("warn", L.WAITING_SYNC) end
    local st = ns.Sync.Status()
    if not st then return "" end
    local togo = (Store.IsStaff() and (st.wait or 0) > 0) and ("  " .. L.SYNC_TO_GO:format(st.wait)) or "" -- REQ-SYNC-19
    if st.online == 0 then return Theme.Color("dim", L.SYNC_ALONE) .. togo end
    if st.same == st.online then
        return Theme.Color("good", st.online == 1 and L.SYNC_ONE or L.SYNC_ALL:format(st.online)) .. togo
    end
    return Theme.Color("warn", L.SYNC_SOME:format(st.same, st.online)) .. togo
end

function UI.SyncTooltip(owner)
    if Store.Viewing() then return end
    local st = ns.Sync.Status()
    if not st then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(L.SYNC_TIP_TITLE, 1, 1, 1)
    local staff = Store.IsStaff() -- REQ-SYNC-19
    if staff then GameTooltip:AddLine(UI.SyncMine(st), 0.8, 0.8, 0.9) end
    if st.online == 0 then
        GameTooltip:AddLine(L.SYNC_TIP_ALONE, 0.8, 0.8, 0.9, true)
    else
        local text = Theme.C.text
        local old = false
        for _, p in ipairs(st.list) do
            old = old or p.state == "old"
            local state = Theme.Color(STATE_COLOR[p.state], L["SYNC_STATE_" .. p.state])
            GameTooltip:AddDoubleLine(UI.Name(p.name), state, text[1], text[2], text[3])
            if staff then GameTooltip:AddLine("   " .. UI.SyncDetail(p), 0.7, 0.7, 0.8) end
        end
        if old then GameTooltip:AddLine(L.SYNC_TIP_OLD, 1, 0.6, 0.4, true) end -- REQ-SYNC-22
        if st.same < st.online then GameTooltip:AddLine(L.SYNC_TIP_HINT, 0.6, 0.6, 0.7, true) end
    end
    GameTooltip:Show()
end

local function refreshStatus()
    frame.status:SetText(UI.SyncText())
end

-- REQ-UI-31: show another roster of this account.
function UI.SwitchView(key)
    Store.Select(key)
    ns.OtherItems.Hide() -- it belongs to the roster shown before
    UI.Refresh()
end

function UI.Refresh()
    ns.OtherItems.Refresh() -- its own window, also while this one is closed (REQ-UI-29)
    if not frame or not frame:IsShown() then return end
    local S = Store.State()
    local guild = Store.Guild()
    frame.subtitle:SetText(guild and ("<" .. guild .. ">") or L.NO_GUILD)
    local viewing = Store.Viewing()
    local chip = viewing and Theme.Color("warn", L.VIEW_CHIP:format(viewing)) or S.activeRaid and ("» " .. L.TAB_RAID) or ""
    if Store.TestMode() then chip = Theme.Color("warn", L.TEST_MODE) .. (chip ~= "" and ("  " .. chip) or "") end -- REQ-TEST-04
    frame.chip:SetText(chip)
    local nextKey = Store.Next()
    frame.switch.key = nextKey
    frame.switch:SetShown(nextKey ~= nil)
    if nextKey then frame.switch:SetLabel(L.VIEW_SWITCH:format(nextKey)) end
    refreshStatus()
    layoutNav()
    if current and not visible(current) then return UI.Show("bis") end -- lost staff rights (REQ-UI-17)
    local page = UI.pages[current]
    if page and page.refresh then page.refresh(page.frame) end
end

Env.On("TBD_STATE", UI.Refresh)
Env.On("TBD_SYNC", UI.Refresh)
Env.On("TBD_LOOT", UI.Refresh)
Env.On("TBD_CLASSES", UI.Refresh)
Env.On("TBD_ITEM", UI.Refresh) -- an item type arrived (REQ-LOOT-57, REQ-UI-25)
-- players who log off drop out of the sync line without any message: redraw it now and then
C_Timer.NewTicker(30, function() if frame and frame:IsShown() then refreshStatus() end end)

-- Shared bits for pages ------------------------------------------------

function UI.Heading(parent, text)
    local fs = W.Text(parent, 14, "title")
    fs:SetText(text)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -5)
    line:SetSize(220, 1)
    Theme.Fade(line, "accent", "HORIZONTAL", 0.8, 0)
    return fs
end

function UI.Time(t)
    return t and date("%d.%m. %H:%M", t) or "-"
end

-- "Name" coloured by role
-- A name in its class colour; unknown classes stay white (REQ-UI-19).
function UI.Name(name)
    if type(name) ~= "string" then return tostring(name) end
    local hex = Env.ClassHex(Env.ClassOf(name))
    return hex and ("|c" .. hex .. name .. "|r") or name
end

-- Several names, class-coloured, joined with ", "
function UI.Names(list, sep)
    local out = {}
    for i, name in ipairs(list or {}) do out[i] = UI.Name(name) end
    return table.concat(out, sep or ", ")
end

-- A name in its class colour; roles: add a dim "(Owner)" / "(Officer)" tag (Roster and Manage tabs).
function UI.PlayerText(S, name, roles)
    local text = UI.Name(name)
    if roles then
        if ns.Query.IsOwner(S, name) then
            text = text .. " " .. Theme.Color("dim", "(" .. L.TAG_OWNER .. ")")
        elseif ns.Query.IsStaff(S, name) then
            text = text .. " " .. Theme.Color("dim", "(" .. L.TAG_OFFICER .. ")")
        end
    end
    return text
end

-- REQ-UI-15: what prio numbers mean -------------------------------------

local HEADER_TIPS = {
    COL_ATTENDANCE = "TIP_COL_ATTENDANCE", COL_TIER = "TIP_COL_TIER", COL_RECEIVED = "TIP_COL_RECEIVED",
    COL_OTHER = "TIP_COL_OTHER", -- REQ-UI-28
    COL_BENCH = "TIP_COL_BENCH", -- REQ-UI-32
    COL_PENALTY = "TIP_COL_PENALTY", COL_PRIO = "TIP_COL_PRIO", COL_LIST = "TIP_COL_LIST", -- REQ-UI-16
}

local function settings()
    local S = Store.State()
    return ns.Query.Setting(S, "windowWeeks"), ns.Query.Setting(S, "penaltyWeeks")
end

-- "80% (4/5)", dimmed while attendance doesn't affect the prio yet (REQ-PRIO-13); "–" while no raid counts.
function UI.AttendanceText(info)
    if info.total == 0 then return Theme.Color("dim", "–") end
    local s = ("%d%% (%d/%d)"):format(info.pct, info.att, info.total)
    return info.counts and s or Theme.Color("dim", s)
end

-- Legend line for tables that show prio.
function UI.PrioLegend()
    return L.PRIO_LEGEND:format((settings()))
end

-- A column label in a table header; columns that feed prio explain themselves on hover.
-- onSort (optional): called on a click; t:SetSort(nil | "asc" | "desc") shows the arrow (REQ-UI-33).
function UI.ColumnHeader(header, key, x, onSort)
    local t = W.Text(header, 11, "accent")
    t:SetPoint("LEFT", x, 0)
    t:SetText(L[key]:upper())
    local tip = HEADER_TIPS[key]
    if not tip and not onSort then return t end
    local hit = CreateFrame(onSort and "Button" or "Frame", nil, header)
    hit:SetPoint("TOPLEFT", t, "TOPLEFT", -4, 5)
    hit:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", onSort and 12 or 4, -5)
    if onSort then
        hit:SetScript("OnClick", onSort)
        t.arrow = header:CreateTexture(nil, "OVERLAY")
        t.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        t.arrow:SetSize(9, 8)
        t.arrow:SetPoint("LEFT", t, "RIGHT", 2, 0)
        t.arrow:Hide()
        function t:SetSort(dir)
            self.arrow:SetShown(dir ~= nil)
            if dir == "asc" then -- the texture points down
                self.arrow:SetTexCoord(0, 0.5625, 1, 0)
            else
                self.arrow:SetTexCoord(0, 0.5625, 0, 1)
            end
        end
    end
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L[key], 1, 1, 1)
        local window, per = settings()
        if tip then GameTooltip:AddLine(L[tip]:format(key == "COL_PENALTY" and per or window), 0.8, 0.8, 0.9, true) end
        local S = Store.State()
        local grace, wait = ns.Query.Setting(S, "graceWeeks"), ns.Query.Setting(S, "minWeeks")
        if key == "COL_ATTENDANCE" and grace > 0 then -- REQ-RAID-18
            GameTooltip:AddLine(L.TIP_GRACE:format(grace), 0.8, 0.8, 0.9, true)
        elseif key == "COL_TIER" and wait > 0 then -- REQ-PRIO-13
            GameTooltip:AddLine(L.TIP_MIN_WEEKS:format(wait), 0.8, 0.8, 0.9, true)
        end
        if onSort then GameTooltip:AddLine(L.TIP_SORT, 0.6, 0.6, 0.7, true) end
        GameTooltip:Show()
    end)
    hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t.hit = hit
    return t
end

-- REQ-UI-28: the player's items outside the prio with the time they got them, added to the open tooltip.
local MAX_OTHER = 12
local function addOther(player)
    local items = ns.Query.OtherItems(Store.State(), player)
    local title, dim = Theme.C.title, Theme.C.dim
    GameTooltip:AddLine(L.TIP_OTHER:format(#items), title[1], title[2], title[3])
    for i = 1, math.min(#items, MAX_OTHER) do
        GameTooltip:AddDoubleLine(W.ItemLink(items[i].item), UI.Time(items[i].t), 1, 1, 1, dim[1], dim[2], dim[3])
    end
    if #items > MAX_OTHER then
        GameTooltip:AddLine(L.TIP_OTHER_MORE:format(#items - MAX_OTHER), dim[1], dim[2], dim[3])
    end
    GameTooltip:AddLine(L.TIP_OTHER_CLICK, 0.6, 0.6, 0.7, true) -- REQ-UI-29
end

-- REQ-UI-32: when a player was on the bench. bench: Query.Bench.
function UI.BenchTooltip(owner, player, bench)
    local dim = Theme.C.dim
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(UI.Name(player), 1, 1, 1)
    GameTooltip:AddLine(L.TIP_BENCH:format(#bench.benched), 1, 1, 1)
    for i = 1, math.min(#bench.benched, MAX_OTHER) do
        local e = bench.benched[i]
        local notes = {}
        if e.inRaid then notes[1] = L.TIP_BENCH_IN_RAID end
        if e.uncounted then notes[#notes + 1] = L.RAID_NOT_COUNTED end
        GameTooltip:AddDoubleLine(UI.Time(e.t), table.concat(notes, ", "), 1, 1, 1, dim[1], dim[2], dim[3])
    end
    if #bench.benched > MAX_OTHER then
        GameTooltip:AddLine(L.TIP_OTHER_MORE:format(#bench.benched - MAX_OTHER), dim[1], dim[2], dim[3])
    end
    GameTooltip:AddLine(L.TIP_BENCH_REST:format(bench.raided, bench.missed), 0.6, 0.6, 0.7, true)
    GameTooltip:Show()
end

-- One player's prio, added up, then their items outside the prio. info: Query.PlayerInfo, a Prio candidate or, for a
-- free roll, just { player }.
function UI.PrioTooltip(owner, info)
    if not info then return end
    if not info.tier then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(UI.Name(info.player), 1, 1, 1)
        addOther(info.player)
        GameTooltip:Show()
        return
    end
    local window, per = settings()
    local text, accent = Theme.C.text, Theme.C.accent2
    local function line(left, right)
        GameTooltip:AddDoubleLine(left, right, text[1], text[2], text[3], accent[1], accent[2], accent[3])
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(UI.Name(info.player), 1, 1, 1)
    line(L.TIP_ATTENDANCE:format(info.pct, info.att, info.total, window), L.TIER_N:format(info.tier))
    if not info.counts then -- REQ-PRIO-13
        GameTooltip:AddLine(info.countsFrom and L.TIP_ATT_FROM:format(UI.Time(info.countsFrom)) or L.TIP_ATT_NONE,
            0.6, 0.6, 0.7, true)
    end
    line(L.TIP_RECEIVED:format(info.received), "+" .. info.received)
    line(L.TIP_PENALTY:format(info.weeks or 0, per), "+" .. info.penalty)
    line(Theme.Color("title", L.COL_PRIO), Theme.Color("title", info.base or info.prio))
    GameTooltip:AddLine(L.TIP_LOWEST, 0.6, 0.6, 0.7, true)
    addOther(info.player)
    GameTooltip:Show()
end

-- Armor class rule (REQ-LOOT-57, REQ-UI-25). conflict: Loot.ArmorConflict ------------------

local function armorNames(list, plain)
    local out = {}
    for i, c in ipairs(list) do
        out[i] = L.ARMOR_WHO:format(plain and c.player or UI.Name(c.player), L["ARMOR_" .. c.armor], c.prio)
    end
    return table.concat(out, ", ")
end

-- The matching candidates: "Anna (cloth, prio 2), ..."; plain: without colour codes, for chat.
function UI.ArmorFirst(conflict, plain) return armorNames(conflict.match, plain) end

function UI.ArmorWarning(conflict)
    return (#conflict.match == 1 and L.ARMOR_WARN or L.ARMOR_WARN_N):format(UI.ArmorFirst(conflict), armorNames(conflict.other))
end

-- One candidate's armor class with an icon and words; nil without a conflict or for an unknown class.
function UI.ArmorMark(conflict, player)
    local fits = conflict and conflict.fit[player]
    if fits == nil then return nil end
    local armor = L["ARMOR_" .. ns.Armor.OfClass(Env.ClassOf(player))]
    if fits then return "|TInterface\\RaidFrame\\ReadyCheck-Ready:10|t " .. Theme.Color("good", L.ARMOR_FITS:format(armor)) end
    return "|TInterface\\RaidFrame\\ReadyCheck-NotReady:10|t " .. Theme.Color("warn", L.ARMOR_FITS_NOT:format(armor))
end

-- The question before giving an item. picked: the addon chose this player (or nothing says otherwise).
function UI.GiveQuestion(item, player, conflict, picked)
    local text = (picked and L.CONFIRM_GIVE_PLAIN or L.CONFIRM_GIVE):format(W.ItemLink(item), UI.Name(player))
    if ns.Armor.IsMismatch(conflict, player) then
        text = text .. "\n\n" .. Theme.Color("warn", L.ARMOR_FIRST:format(UI.ArmorFirst(conflict)))
    end
    return text
end

-- Roll-off winners (REQ-LOOT-61, -65, -66) ------------------------------------------------

-- "2x [Item]" when there are several copies.
function UI.ItemCount(item, n) return ((n or 1) > 1 and (n .. "x ") or "") .. W.ItemLink(item) end

-- "Anna (95), Bert (88 OS), Carl": winners in class colours with their rolls.
function UI.WinnerNames(rolls, winners)
    local out = {}
    for i, w in ipairs(ns.LootRules.WinnerRolls(rolls, winners)) do
        out[i] = UI.Name(w.p) .. (w.r and Theme.Color("dim", " (" .. w.r .. (w.os and " OS" or "") .. ")") or "")
    end
    return table.concat(out, ", ")
end

-- Ask, then strike a winner or make the player one. The change is worked out again when the dialog is answered.
function UI.ChangeWinner(raidId, rollId, player)
    if not Store.IsStaff() or not Store.ready then return end
    local ch = ns.RollOff.Change(raidId, rollId, player)
    if not ch then return end
    local link, name, text = W.ItemLink(ch.item), UI.Name(player), nil
    if ch.strike then
        if ch.next then
            text = L.CONFIRM_STRIKE_NEXT:format(name, link, UI.Name(ch.next))
        elseif #ch.tied > 0 then
            text = L.CONFIRM_STRIKE_TIE:format(name, link, UI.Names(ch.tied))
        else
            text = L.CONFIRM_STRIKE_NONE:format(name, link)
        end
    elseif ch.replaced then
        text = L.CONFIRM_PICK_INSTEAD:format(name, link, UI.Name(ch.replaced))
    else
        text = L.CONFIRM_PICK:format(name, link)
    end
    if ch.has then text = text .. "\n\n" .. Theme.Color("warn", L.WINNER_HAS_IT:format(UI.Name(ch.has))) end
    UI.Confirm(text, function()
        local now = ns.RollOff.Change(raidId, rollId, player)
        if now and now.strike == ch.strike then ns.RollOff.SetWinners(raidId, rollId, now.winners, now.out) end
    end)
end

-- The small "×" (strike the winner) / "+" (make winner) button of a candidate line. :SetRoll(ro, player) shows it
-- for a recorded roll-off and hides it otherwise.
function UI.WinnerButton(parent)
    local b = W.Button(parent, "+", 20, function(self)
        local S = Store.State()
        if self.rollId and S.activeRaid then UI.ChangeWinner(S.activeRaid, self.rollId, self.player) end
    end)
    b:SetHeight(18)
    function b:SetRoll(ro, player)
        local r = ro and ro.ended and ro.record
        self.rollId, self.player = r and r.id, player
        self:SetShown(r ~= nil and r ~= false and player ~= nil and Store.IsStaff())
        if not r then return end
        local won = ns.LootRules.Contains(r.winners, player)
        self:SetLabel(won and "×" or "+")
        self.tooltip = won and L.STRIKE_TIP or L.PICK_TIP
    end
    b:Hide()
    return b
end

-- While the notice covers a page, the page's own frames and regions are hidden so nothing behind it shows
-- or takes clicks (REQ-UI-14). Only what was shown is hidden, and only that comes back; the page's refresh
-- then sets the real state.
local function coverPage(f, cover)
    local hidden = f.noRoster.hidden
    if cover then
        local function hide(obj)
            if obj ~= f.noRoster and obj:IsShown() then
                obj:Hide()
                hidden[#hidden + 1] = obj
            end
        end
        for _, child in ipairs({ f:GetChildren() }) do hide(child) end
        for _, region in ipairs({ f:GetRegions() }) do hide(region) end
    else
        for i = #hidden, 1, -1 do
            hidden[i]:Show()
            hidden[i] = nil
        end
    end
end

-- Shown on a page while no roster exists, or to outsiders (REQ-UI-14); returns true if the page should stop drawing.
-- outsiderOnly: pages that may draw without a roster (the log) block only outsiders.
function UI.NoRoster(f, outsiderOnly)
    local S = Store.State()
    if not f.noRoster then
        f.noRoster = CreateFrame("Frame", nil, f)
        f.noRoster:SetAllPoints()
        f.noRoster:SetFrameLevel(f:GetFrameLevel() + 20)
        f.noRoster:EnableMouse(true) -- swallow clicks and the wheel even if something is left behind it
        f.noRoster:EnableMouseWheel(true)
        f.noRoster:SetScript("OnMouseWheel", function() end)
        f.noRoster.hidden = {}
        W.Fill(f.noRoster, "frame", 1)
        local text = W.Text(f.noRoster, 14, "text", "CENTER")
        text:SetPoint("CENTER", 0, 30)
        f.noRoster.text = text
        f.noRoster.button = W.Button(f.noRoster, L.CREATE_ROSTER, 160, function()
            Store.CreateRoster() -- REQ-TEST-02: the real guild, test settings in test mode
        end, "primary")
        f.noRoster.button:SetPoint("TOP", text, "BOTTOM", 0, -16)
    end
    local guild = Store.Guild()
    local outsider = Store.IsOutsider()
    local mayCreate = Store.MayCreateRoster()
    local show = outsider or (not S.roster and not outsiderOnly)
    f.noRoster:SetShown(show)
    coverPage(f, show)
    if show then
        if not guild then
            f.noRoster.text:SetText(L.NO_GUILD)
        elseif outsider or not mayCreate then
            f.noRoster.text:SetText(L.NOT_ON_ROSTER:format(guild)) -- REQ-SYNC-13, -14
        else
            f.noRoster.text:SetText(L.NO_ROSTER)
        end
        f.noRoster.button:SetShown(guild ~= nil and not outsider and mayCreate)
        f.noRoster.button:SetEnabled(Store.ready)
    end
    return show
end
