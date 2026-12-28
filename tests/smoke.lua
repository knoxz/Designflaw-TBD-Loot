-- Offline smoke test: loads every addon file (not Libs) against a stubbed WoW API, fires login,
-- opens every tab and drives a few actions. Catches runtime errors in our own code paths;
-- it says nothing about real WoW API behaviour (that is what specs/ingame-checks.md is for).
local ns = {}
local now = 1765000000
local frames = {}

local function newObject(kind)
    local o = { __kind = kind, scripts = {}, events = {}, shown = true, text = "", w = 100, h = 100, enabled = true,
        children = {}, regions = {} }
    local methods = {
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        GetScript = function(self, name) return self.scripts[name] end,
        HookScript = function(self, name, fn)
            local old = self.scripts[name]
            self.scripts[name] = function(...) if old then old(...) end fn(...) end
        end,
        Show = function(self) self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end,
        Hide = function(self) self.shown = false end,
        SetShown = function(self, v) if v then self:Show() else self:Hide() end end,
        IsShown = function(self) return self.shown end,
        IsVisible = function(self) return self.shown end,
        SetText = function(self, t) self.text = t == nil and "" or tostring(t) end,
        GetText = function(self) return self.text end,
        GetHeight = function(self) return self.h end,
        GetWidth = function(self) return self.w end,
        SetHeight = function(self, v) self.h = v end,
        SetWidth = function(self, v) self.w = v end,
        SetSize = function(self, w, h) self.w, self.h = w, h end,
        GetVerticalScroll = function(self) return self.vscroll or 0 end,
        SetVerticalScroll = function(self, v) self.vscroll = v end,
        HasFocus = function() return false end,
        IsEnabled = function(self) return self.enabled end,
        SetEnabled = function(self, v) self.enabled = v and true or false end,
        GetFrameLevel = function() return 1 end,
        SetScale = function(self, v) self.scale = v end,
        GetScale = function(self) return self.scale or 1 end,
        GetEffectiveScale = function() return 1 end,
        GetLeft = function() return 100 end,
        GetTop = function() return 700 end,
        GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
        CreateTexture = function(self)
            local r = newObject("Texture"); self.regions[#self.regions + 1] = r; return r
        end,
        CreateFontString = function(self)
            local r = newObject("FontString"); self.regions[#self.regions + 1] = r; return r
        end,
        GetChildren = function(self) return unpack(self.children) end,
        GetRegions = function(self) return unpack(self.regions) end,
        RegisterEvent = function(self, e) self.events[e] = true end,
        IsItemEmpty = function() return false end,
        ContinueOnItemLoad = function(self, fn) fn() end,
        GetItemName = function() return "Item" end,
        GetItemLink = function(self) return "|cffa335ee|Hitem:" .. (self.id or 1) .. "|h[Item]|h|r" end,
        GetItemIcon = function() return 134400 end,
    }
    return setmetatable(o, { __index = function(_, k)
        if methods[k] then return methods[k] end
        if type(k) == "string" and k:match("^%u") then return function() end end -- WoW methods are capitalized
        return nil
    end })
end

local G = _G
G.CreateFrame = function(kind, name, parent)
    local f = newObject(kind)
    if name then G[name] = f end
    if type(parent) == "table" and parent.children then parent.children[#parent.children + 1] = f end
    frames[#frames + 1] = f
    return f
end
G.UIParent = newObject("Frame")
local cursor = { 0, 0 }
G.GetCursorPosition = function() return cursor[1], cursor[2] end
G.GameTooltip = newObject("GameTooltip")
local tip = {}
G.GameTooltip.SetOwner = function() tip = {} end
G.GameTooltip.SetText = function(_, t) tip[#tip + 1] = tostring(t) end
G.GameTooltip.AddLine = function(_, t) tip[#tip + 1] = tostring(t) end
G.GameTooltip.AddDoubleLine = function(_, l, r) tip[#tip + 1] = tostring(l) .. " | " .. tostring(r) end
G.DEFAULT_CHAT_FRAME = newObject("Frame")
local printed = {}
G.DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) printed[#printed + 1] = msg end
G.GetBuildInfo = function() return "1.60.0", "1", "Dec 1 2026", 16001 end
G.GetServerTime = function() return now end
G.GetTime = function() return now end
G.date = os.date
G.GetRealmName = function() return "Classic Beta PvP 2" end
G.GetLocale = function() return "deDE" end
G.UnitName = function(unit)
    if unit == "player" then return "Design", "Paws" end
    return nil
end
G.IsInGuild = function() return true end
G.GetGuildInfo = function() return "TBD" end
G.GetNumGroupMembers = function() return 0 end
G.IsInRaid = function() return false end
G.IsModifiedClick = function() return false end
G.IsInGroup = function() return false end
G.InCombatLockdown = function() return false end
-- the guild roster: me (mage) and an offline druid alt (REQ-UI-19: class from the 11th return)
local guildRoster = { { "Design-Paws", "MAGE" }, { "Design-Frost", "DRUID" } }
G.GetNumGuildMembers = function() return #guildRoster end
G.GetGuildRosterInfo = function(i)
    local m = guildRoster[i]
    return m[1], "Rank", 1, 60, "Class", "Zone", "", "", false, 0, m[2]
end
G.UnitClass = function() return "Mage", "MAGE", 8 end
G.RAID_CLASS_COLORS = {
    MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" },
    DRUID = { r = 1, g = 0.49, b = 0.04 }, -- no colorStr: built from r, g, b
}
-- Like Forever (checked in game 2026-12-12): no GetItemInfo/GetItemIcon/GetLootMethod globals,
-- C_Item links without colour codes.
G.GetItemInfo, G.GetItemIcon, G.GetLootMethod = nil, nil, nil
local itemQuality = {} -- item id -> quality; everything else is epic
local itemType = {} -- item id -> { classID, subclassID, equipLoc }, false = not known yet; everything else is a dagger
G.C_Item = {
    GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "::::::::27:1482:::::::::|h[Item " .. id .. "]|h", 4 end,
    GetItemIconByID = function() return 134400 end,
    GetItemQualityByID = function(id) return itemQuality[id] or 4 end,
    GetItemInfoInstant = function(id)
        local t = itemType[id]
        if t == false then return nil end
        t = t or { 2, 15, "INVTYPE_WEAPON" }
        return id, "Type", "Subtype", t[3], 134400, t[1], t[2]
    end,
}
G.C_PartyInfo = { GetLootMethod = function() return 3 end }
G.Enum = { LootMethod = { Masterlooter = 2 } }
G.ITEM_QUALITY_COLORS = { [4] = { hex = "|cffa335ee" } }
G.Item = { CreateFromItemID = function(_, id) local o = newObject("Item"); o.id = id; return o end }
G.C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return {} end }
G.C_GuildInfo = { GuildRoster = function() end }
G.PlaySound = function() end
G.SOUNDKIT = {}
G.hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then return end
    local old = t[name]
    t[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
end
G.UISpecialFrames = {}
G.tinsert = table.insert
G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
G.geterrorhandler = function() return function(e) error(e, 0) end end
G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
G.LOOT_ITEM = "%s bekommt Beute: %s."
G.LOOT_ITEM_MULTIPLE = "%s bekommt Beute: %sx%d."
G.LOOT_ITEM_SELF = "Ihr erhaltet Beute: %s."
G.LOOT_ITEM_SELF_MULTIPLE = "Ihr erhaltet Beute: %sx%d."
G.LOOT_ROLL_ALL_PASSED = "Alle haben bei %s gepasst."
G.LOOT_ROLL_WON = "%s gewinnt: %s"
G.RANDOM_ROLL_RESULT = "%s würfelt. Ergebnis: %d (%d-%d)"
G.ERR_TRADE_COMPLETE = "Handel abgeschlossen."
G.GetNumLootItems = function() return 0 end
-- loot inside the raid (specs/loot.md)
G.LOOT_ROLL_NEED = "%s hat 'Bedarf' für %s ausgewählt"
G.LOOT_ROLL_NEED_SELF = "Ihr habt 'Bedarf' für %s ausgewählt"
G.LOOT_ROLL_GREED_SELF = "Ihr habt 'Gier' für %s ausgewählt"
G.LOOT_ROLL_PASSED_SELF = "Ihr habt für %s gepasst"
local rolled, lootRolls, confirmed, chat = {}, {}, {}, {}
G.RandomRoll = function(low, high) rolled[#rolled + 1] = low .. "-" .. high end
G.RollOnLoot = function(id, choice) lootRolls[id] = choice end
G.ConfirmLootRoll = function(id, roll) confirmed[id] = roll end
G.SendChatMessage = function(msg, ch) chat[#chat + 1] = ch .. ": " .. msg end
G.UnitIsConnected = function() return true end
local rollLinks = {}
G.GetLootRollItemLink = function(id) return rollLinks[id] end
G.GetLootRollItemInfo = function() return 134400, "Item", 1, 4, true, true end
G.GetLootRollTimeLeft = function() return 60000 end
G.SlashCmdList = {}
G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end

local sent = {}
local fakeLib = setmetatable({}, { __index = function() return function() return "x" end end })
G.LibStub = function(name)
    if name == "AceComm-3.0" then
        return { Embed = function(_, t)
            t.RegisterComm = function() end
            t.SendCommMessage = function(_, prefix, text) sent[#sent + 1] = text end
        end }
    end
    return fakeLib
end

local files = {}
for line in io.lines("Designflaw TBD Loot.toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^##") and not line:match("^Libs\\") then
        files[#files + 1] = (line:gsub("\\", "/"))
    end
end
for _, file in ipairs(files) do
    local chunk, err = loadfile(file)
    if not chunk then error("LOAD " .. err) end
    chunk("Designflaw TBD Loot", ns)
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events and f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

fire("ADDON_LOADED", "Designflaw TBD Loot")
fire("PLAYER_LOGIN")
assert(ns.Store.Guild() == "TBD", "guild selected")
assert(ns.Env.Me() == "Design Paws", "name: " .. tostring(ns.Env.Me()))
assert(ns.Store.ready, "ready after timers")

for _, key in ipairs(ns.UI.order) do ns.UI.Show(key) end
G.SlashCmdList.TBDLOOT("")
G.SlashCmdList.TBDLOOT("")

-- create roster, add BiS item, start raid, loot, close, trade
local function click(b) assert(b.enabled, "button enabled"); b.scripts.OnClick(b) end
local Q = ns.Query
local nav = G.TBDLootFrame.nav
assert(not nav.raid.shown and not ns.UI.Visible("raid"), "no Manage tab without a roster (REQ-UI-17)")
ns.UI.Show("raid")
assert(ns.UI.pages.bis.frame.shown and not ns.UI.pages.raid.frame.shown, "hidden page falls back to My BiS")
-- REQ-UI-14: the notice hides the page behind it, so its buttons can't be seen or clicked
local bf = ns.UI.pages.bis.frame
assert(bf.noRoster.shown and not bf.add.shown and not bf.edit.shown and not bf.list.shown and not bf.title.shown,
    "page content hidden behind the no-roster notice")
for _, key in ipairs(ns.UI.order) do
    local pf = ns.UI.pages[key].frame
    if pf.noRoster and pf.noRoster.shown then
        for _, c in ipairs(pf.children) do assert(c == pf.noRoster or not c.shown, "covered: " .. key) end
    end
end
-- REQ-SYNC-17: the footer shows the sync state with the online players, never a checksum
do
    local footer = G.TBDLootFrame.status
    local L = ns.L
    ns.UI.Refresh()
    assert(footer.text:find(L.SYNC_ALONE, 1, true), "alone: " .. footer.text)
    local c, cnt = ns.Store.Log():Checksum()
    local now = ns.Env.Now()
    ns.Sync.peers = {
        ["Bert Beta"] = { c = c, cnt = cnt, ver = ns.VERSION, at = now },
        ["Cara Gamma"] = { c = "old", cnt = cnt - 1, at = now },
        ["Design Frost"] = { c = c, cnt = cnt, at = now }, -- offline in the guild roster: not counted
        ["Emil Gone"] = { c = c, cnt = cnt, at = now - 700 }, -- silent for too long: not counted
    }
    ns.UI.Refresh()
    assert(footer.text:find(L.SYNC_SOME:format(1, 2), 1, true), "1 of 2: " .. footer.text)
    assert(not footer.text:find(c, 1, true), "no checksum in the footer")
    G.TBDLootFrame.statusHit.scripts.OnEnter(G.TBDLootFrame.statusHit)
    assert(#tip == 4 and tip[2]:find("Bert Beta", 1, true) and tip[2]:find(L.SYNC_STATE_same, 1, true)
        and tip[3]:find(L.SYNC_STATE_behind, 1, true) and tip[4] == L.SYNC_TIP_HINT, "sync tooltip: " .. table.concat(tip, " / "))
    ns.Sync.peers["Cara Gamma"] = nil
    ns.UI.Refresh()
    assert(footer.text:find(L.SYNC_ONE, 1, true), "one other, in sync: " .. footer.text)
    ns.Sync.peers = {}
end
assert(ns.Store.Author("ROSTER_CREATE", { guild = "TBD" }))
ns.UI.Show("bis")
-- REQ-SYNC-19: officers see counts and progress in the tooltip and the Manage tab
do
    local L = ns.L
    local c, cnt = ns.Store.Log():Checksum()
    local now = ns.Env.Now()
    ns.Sync.peers = {
        ["Bert Beta"] = { c = "old", cnt = cnt - 3, w = 3, ver = ns.VERSION, at = now, movedAt = now - 2 },
        ["Cara Gamma"] = { c = "older", cnt = cnt - 5, ver = "0.1.12", at = now - 30 }, -- older addon: no w
    }
    local realStatus = ns.Sync.Status
    ns.Sync.Status = function() -- both count as insiders here
        local st = ns.SyncLogic.PeerStatus(ns.Sync.peers, { c = c, cnt = cnt }, { now = now, maxAge = 660 })
        st.cnt, st.wait = cnt, 0
        return st
    end
    tip = {}
    G.TBDLootFrame.statusHit.scripts.OnEnter(G.TBDLootFrame.statusHit)
    local all = table.concat(tip, " / ")
    assert(all:find(L.SYNC_MINE:format(cnt), 1, true), "own count: " .. all)
    assert(all:find(L.SYNC_D_behind:format(cnt - 3, cnt, 3), 1, true), "missing count: " .. all)
    assert(all:find(L.SYNC_RECEIVING:format(3), 1, true), "receiving: " .. all)
    assert(all:find(L.SYNC_STILL:format(L.SYNC_SEC:format(30)), 1, true), "old version, no change: " .. all)
    ns.UI.Show("raid")
    local mf = ns.UI.pages.raid.frame
    assert(mf.peers.text:find("Cara Gamma", 1, true) and mf.peers.text:find(L.SYNC_D_behind:format(cnt - 5, cnt, 5), 1, true),
        "manage tab: " .. tostring(mf.peers.text))
    assert(mf.syncState.text:find(L.SYNC_MINE:format(cnt), 1, true), "manage own line: " .. tostring(mf.syncState.text))
    ns.Sync.Status = realStatus
    ns.Sync.peers = {}
end
assert(not bf.noRoster.shown and bf.add.shown and bf.edit.shown and bf.list.shown and bf.title.shown,
    "page content back once a roster exists")
assert(nav.raid.shown, "owner sees Manage")
-- REQ-UI-18: drag the grip to 120 %, right-click back to 100 %, /tbd scale 80
do
    local fr, grip = G.TBDLootFrame, G.TBDLootFrame.grip
    grip.scripts.OnMouseDown(grip, "LeftButton")
    cursor[1], cursor[2] = 100 + fr:GetWidth() * 1.2, 700 - 540 * 1.1
    grip.scripts.OnUpdate(grip)
    grip.scripts.OnMouseUp(grip)
    assert(math.abs(fr:GetScale() - 1.2) < 0.001 and G.TBDLootDB.ui.scale == fr:GetScale(), "dragged to 120 %: " .. fr:GetScale())
    assert(G.TBDLootDB.ui.pos[1] == "TOPLEFT", "position kept as top-left")
    cursor[1] = 100 + fr:GetWidth() * 3
    grip.scripts.OnMouseDown(grip, "LeftButton"); grip.scripts.OnUpdate(grip); grip.scripts.OnMouseUp(grip)
    assert(fr:GetScale() == 1.5, "clamped to 150 %")
    grip.scripts.OnEnter(grip)
    assert(tip[1]:find("150", 1, true), "grip tooltip shows the size")
    grip.scripts.OnClick(grip, "RightButton")
    assert(fr:GetScale() == 1, "right-click resets")
    G.SlashCmdList.TBDLOOT("scale 80")
    assert(math.abs(fr:GetScale() - 0.8) < 0.001, "/tbd scale 80")
    G.SlashCmdList.TBDLOOT("scale")
    assert(fr:GetScale() == 1, "/tbd scale resets")
end
-- roster members (REQ-ROLE-10, REQ-RAID-14, REQ-UI-03, -13): not a member yet, so no list
local denied = assert(ns.Store.Author("BIS_ADD", { item = 19019 }))
assert(ns.Store.State().verdicts[ns.Log.IdOf(denied)].reason == "not on roster", "non-member can't list")
ns.UI.Show("bis")
assert(ns.UI.pages.bis.frame.notice.text == ns.L.NOT_MEMBER_BIS and not ns.UI.pages.bis.frame.add.enabled, "bis notice")
ns.UI.Show("roster")
local ro = ns.UI.pages.roster.frame
assert(ro.empty.shown and ro.bar.shown, "empty roster, staff bar")
click(ro.fill) -- solo: adds me
assert(Q.IsMember(ns.Store.State(), "Design Paws"), "filled from group")
click(ro.fill)
assert(printed[#printed]:find(ns.L.FILL_NOTHING, 1, true), "nothing new: " .. tostring(printed[#printed]))
-- suggestions while typing, pick by click
ro.name:SetText("design p"); ns.W.ShowSuggestions(ro.name)
assert(G.TBDLootSuggest.shown and G.TBDLootSuggest.rows[1].name == "Design Paws", "suggestion shown")
click(G.TBDLootSuggest.rows[1])
assert(ro.name.text == "Design Paws" and not G.TBDLootSuggest.shown, "suggestion picked")
ro.name:SetText("Bert Beta"); click(ro.addMember)
-- prio explained (REQ-UI-15)
ns.UI.Show("roster")
assert(ro.legend.text:find("75 %", 1, true) and ro.legend.text:find("8", 1, true), "legend: " .. ro.legend.text)
ro.heads.COL_TIER.hit.scripts.OnEnter(ro.heads.COL_TIER.hit)
assert(tip[2] and tip[2]:find("75 %", 1, true), "tier header tip")
ro.heads.COL_PENALTY.hit.scripts.OnEnter(ro.heads.COL_PENALTY.hit)
assert(tip[2]:find("4", 1, true), "penalty header tip uses penaltyWeeks: " .. tip[2])
ro.list.rows[1].scripts.OnEnter(ro.list.rows[1])
assert(#tip == 9 and tip[8] == ns.L.TIP_OTHER:format(0) and tip[2]:find(ns.L.TIER_N:format(1), 1, true) and tip[3] == ns.L.TIP_ATT_NONE, -- REQ-PRIO-13
    "row breakdown: " .. table.concat(tip, " / "))
ro.heads.COL_ATTENDANCE.hit.scripts.OnEnter(ro.heads.COL_ATTENDANCE.hit)
assert(tip[3] == ns.L.TIP_GRACE:format(2), "attendance header names the uncounted weeks")
ro.heads.COL_TIER.hit.scripts.OnEnter(ro.heads.COL_TIER.hit)
assert(tip[3] == ns.L.TIP_MIN_WEEKS:format(4), "tier header names the wait")
ro.heads.COL_OTHER.hit.scripts.OnEnter(ro.heads.COL_OTHER.hit)
assert(tip[2] == ns.L.TIP_COL_OTHER, "other header tip")
do -- REQ-UI-19: class colours, role tag, nesting
    fire("GUILD_ROSTER_UPDATE")
    assert(G.TBDLootDB.classes["Design Paws"] == "MAGE" and G.TBDLootDB.classes["Design Frost"] == "DRUID", "classes learnt")
    assert(ns.UI.Name("Design Frost") == "|cffff7d0aDesign Frost|r", "druid orange: " .. ns.UI.Name("Design Frost"))
    assert(ns.UI.Name("Nobody Known") == "Nobody Known", "unknown class stays white")
    ns.UI.Show("roster")
    local mine
    for _, row in ipairs(ro.list.rows) do if row.player == "Design Paws" then mine = row.cells.COL_PLAYER.text end end
    assert(mine:find("|cff3fc7ebDesign Paws|r", 1, true) and mine:find("(" .. ns.L.TAG_OWNER .. ")", 1, true), "roster name: " .. mine)
    assert(not ns.UI.PlayerText(ns.Store.State(), "Design Paws"):find(ns.L.TAG_OWNER, 1, true), "no tag outside Roster/Manage")
    assert(ns.Theme.Color("warn", "a " .. ns.UI.Name("Design Frost") .. " b"):find("|r|c" .. ns.Theme.Hex("warn") .. " b", 1, true), "outer colour reopened")
end
ns.UI.Show("roster")
assert(Q.IsMember(ns.Store.State(), "Bert Beta") and ro.list.rows[2].remove.shown, "added by name, remove button")
assert(ns.Store.Author("BIS_ADD", { item = 19019 }))
-- request removal and cancel it through the My BiS button (REQ-BIS-13)
local function pending() return #ns.Query.PendingRequests(ns.Store.State()) end
ns.UI.Show("bis")
local bisRow = ns.UI.pages.bis.frame.list.rows[1]
assert(bisRow.remove.text.text == ns.L.REQUEST_REMOVAL, "request label: " .. tostring(bisRow.remove.text.text))
click(bisRow.remove) -- asks for a reason first (REQ-BIS-16)
local ask = G.TBDLootConfirm
assert(ask.shown and ask.edit.shown and not ask.yes.enabled and pending() == 0, "reason asked, Yes waits")
local function giveReason(text)
    ask.edit:SetText(text); ask.edit.scripts.OnTextChanged(ask.edit, true)
    click(ask.yes)
end
giveReason(" better with 8/8 ")
assert(pending() == 1, "request pending")
assert(ns.Query.LastRequest(ns.Store.State(), "Design Paws", 19019).why == "better with 8/8", "reason recorded")
ns.UI.Show("bis")
assert(bisRow.remove.text.text == ns.L.CANCEL_REQUEST, "cancel label")
click(bisRow.remove)
assert(pending() == 0, "request cancelled")
-- and again from the Raid tab, where the own request shows "Cancel"
ns.UI.Show("bis"); click(bisRow.remove); giveReason("nerfed")
ns.UI.Show("raid")
local reqRow = ns.UI.pages.raid.frame.requests[1]
assert(reqRow.approve.text.text == ns.L.CANCEL_REQUEST_SHORT, "raid tab cancel label")
assert(reqRow.why.text == "nerfed", "reason shown to officers: " .. reqRow.why.text)
reqRow.scripts.OnEnter(reqRow)
assert(tip[2] == "nerfed", "whole reason on hover")
click(reqRow.approve)
assert(pending() == 0, "request cancelled from raid tab")
assert(ns.Query.OnList(ns.Store.State(), "Design Paws", 19019), "item stays listed")
assert(not reqRow.decline.shown, "no decline on own request")
-- a request from another player: the owner declines it in the Raid tab (REQ-BIS-14)
local B = "Bert Beta"
local other = ns.Log.New({ events = {}, forks = {}, tampered = {} })
for _, ev in ipairs(ns.Store.Log():Sorted()) do other:Add(ev) end
local e1 = other:Create(B, "BIS_ADD", { item = 19019 }, ns.Env.Now())
local e2 = other:Create(B, "BIS_REMOVE_REQ", { item = 19019, why = "x" }, ns.Env.Now())
assert(ns.Store.Ingest({ e1, e2 }).new == 2, "foreign events ingested")
assert(pending() == 1, "foreign request pending")
ns.UI.Show("raid")
assert(reqRow.approve.text.text == ns.L.APPROVE and reqRow.decline.shown, "approve and decline shown")
click(reqRow.decline)
local last = ns.Query.LastRequest(ns.Store.State(), B, 19019)
assert(last.status == "declined" and last.by == "Design Paws", "declined by owner")
assert(ns.Query.OnList(ns.Store.State(), B, 19019), "declined item stays listed")
-- Bert asks again before the raid; the item then drops (REQ-BIS-17)
for _, ev in ipairs(ns.Store.Log():Sorted()) do other:Add(ev) end
ns.Store.Ingest({ other:Create(B, "BIS_REMOVE_REQ", { item = 19019, why = "x" }, ns.Env.Now()) })
assert(pending() == 1, "asked again")
ns.UI.Show("raid")
assert(reqRow.approve.enabled, "not dropped yet: can be approved")
ns.Raid.Start()
local S = ns.Store.State()
assert(S.activeRaid, "raid started")
fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: |cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r.")
S = ns.Store.State()
assert(ns.Query.ReceivedCount(S, "Design Paws") == 1, "received via loot message")
ns.UI.Show("bis") -- REQ-BIS-17
assert(not bisRow.remove.enabled and bisRow.state.text:find(ns.L.DROPPED_NO_REMOVAL, 1, true), "dropped: no removal")
do -- a request from before the drop: decline only
    ns.UI.Show("raid")
    assert(pending() == 1, "request from before the drop is pending")
    assert(not reqRow.approve.enabled and reqRow.decline.enabled, "dropped: decline only")
    click(reqRow.decline)
    assert(pending() == 0, "declined after the drop")
end
for _, key in ipairs(ns.UI.order) do ns.UI.Show(key) end
do -- REQ-UI-16: received icons carry a check badge and a tooltip line; open ones stay in full colour
    ns.UI.Show("roster")
    local got, open
    for _, row in ipairs(ro.list.rows) do
        if row.player == "Design Paws" and row.shown then
            for _, b in ipairs(row.icons) do
                if b.shown and b.item == 19019 then got = b elseif b.shown then open = b end
            end
        end
    end
    assert(got and got.check.shown and got.ring.shown and got.mark == true, "received icon marked")
    got.scripts.OnEnter(got)
    assert(tip[#tip]:find(ns.L.ICON_RECEIVED, 1, true), "received tooltip line")
    if open then
        assert(not open.check.shown and not open.ring.shown, "open icon unmarked")
        open.scripts.OnEnter(open)
        assert(tip[#tip]:find(ns.L.ICON_OPEN, 1, true), "open tooltip line")
    end
    ro.heads.COL_LIST.hit.scripts.OnEnter(ro.heads.COL_LIST.hit)
    assert(tip[2] == ns.L.TIP_COL_LIST, "BiS list header tip")
    ns.UI.Show("bis")
    local bisIcon = ns.UI.pages.bis.frame.list.rows[1].icon
    assert(bisIcon.mark ~= nil and bisIcon.check.shown == (bisIcon.mark == true), "My BiS icon marked")
end
assert(ns.W.ItemLink(19019):find("|cffa335ee", 1, true), "item link coloured: " .. ns.W.ItemLink(19019))
assert(G.TBDLootDB.dev.api["C_Item.GetItemInfo"] == "function" and G.TBDLootDB.dev.api.GetItemInfo == "nil", "api probe")
assert(ns.Loot.CanMasterLoot() == false, "no master loot with group loot")
G.SlashCmdList.TBDLOOT("prio 19019")
G.SlashCmdList.TBDLOOT("selftest")
-- REQ-RAID-17: a member signs onto the running raid's bench from My BiS, and leaves it with /tbd bench
do
    local BS = ns.Store.State()
    assert(ns.Query.IsMember(BS, ns.Env.Me()), "player is a member")
    ns.UI.Show("bis")
    local bb = ns.UI.pages.bis.frame.bench
    assert(bb.shown, "bench button shown while a raid runs")
    assert(bb.text:GetText() == ns.L.BENCH_JOIN, "bench label")
    click(bb)
    assert(ns.Store.State().raids[BS.activeRaid].bench[ns.Env.Me()] == true, "self-benched")
    ns.UI.Show("bis")
    assert(bb.text:GetText() == ns.L.BENCH_LEAVE, "leave label")
    G.SlashCmdList.TBDLOOT("bench")
    assert(ns.Store.State().raids[BS.activeRaid].bench[ns.Env.Me()] == nil, "left bench")
end
-- loot inside the raid (REQ-LOOT-*): free roll-off with the popup, through the Loot tab
local LS = ns.Store.State()
local lraid = LS.raids[LS.activeRaid]
assert(lraid.mode == "gate" and lraid.lead == "Design Paws", "raid mode/lead: " .. tostring(lraid.mode))
ns.LootTab.Show(30000)
local lt = ns.UI.pages.loot.frame
assert(lt.request.shown and lt.request.enabled, "request rolls shown during a raid")
click(lt.request)
assert(ns.RollOff.current and ns.RollOff.current.kind == "free", "free roll-off running")
assert(printed[#printed]:find("Item 30000", 1, true), "announced (solo: printed): " .. tostring(printed[#printed]))
assert(G.TBDLootRollPopup and G.TBDLootRollPopup.shown, "popup for me")
click(G.TBDLootRollPopup.ms)
assert(rolled[#rolled] == "1-100" and not G.TBDLootRollPopup.shown, "rolled MS from the popup")
fire("CHAT_MSG_SYSTEM", "Design würfelt. Ergebnis: 77 (1-100)")
fire("CHAT_MSG_SYSTEM", "Design würfelt. Ergebnis: 99 (1-100)") -- repeated: ignored
ns.UI.Show("loot")
assert(lt.stop.shown, "officer can end the roll-off")
click(lt.stop)
LS = ns.Store.State()
local rr = LS.raids[LS.activeRaid].rolls[1]
assert(rr and rr.winner == "Design Paws" and rr.rolls[1].r == 77, "ROLL_RESULT recorded")
local saidWinner = false
for _, m in ipairs(printed) do if m:find("Design Paws (77)", 1, true) then saidWinner = true end end
assert(saidWinner, "winner announced")
ns.UI.Show("loot")
assert(#ns.RollOff.last.ignored == 1 and ns.RollOff.last.ignored[1].reason == "repeated", "ignored roll kept")
-- group loot, prio gate: the loot officer's decision says Need is for Bert (REQ-LOOT-02, -30, -35)
ns.GroupLoot.decisions[19020] = { d = { item = 19020, kind = "prio", allowed = { "Bert Beta" }, prio = 3 }, at = G.GetTime() }
local nb = newObject("Button")
nb.Disable = function(self) self.enabled = false end
G.GroupLootFrame1 = newObject("Frame"); G.GroupLootFrame1.rollID = 5; G.GroupLootFrame1.NeedButton = nb
rollLinks[5] = "|cffa335ee|Hitem:19020::::|h[Axe]|h|r"
fire("START_LOOT_ROLL", 5, 60000)
local bar = ns.RollUI.bars[5]
assert(bar and bar.shown and not bar.need.enabled, "own bar, Need disabled")
assert(not nb.enabled, "Blizzard Need button disabled")
click(bar.greed)
assert(lootRolls[5] == 2 and not ns.RollUI.bars[5], "greed through the bar")
-- wrong Need seen by the loot officer (REQ-LOOT-33)
fire("CHAT_MSG_LOOT", "Carl Gamma hat 'Bedarf' für |cffa335ee|Hitem:19020::::|h[Axe]|h|r ausgewählt")
LS = ns.Store.State()
local wn = LS.raids[LS.activeRaid].wrongNeeds[1]
assert(wn and wn.player == "Carl Gamma" and wn.allowed[1] == "Bert Beta", "WRONG_NEED recorded")
assert(printed[#printed]:find("Carl Gamma", 1, true), "wrong Need posted")
fire("CHAT_MSG_LOOT", "Carl Gamma hat 'Bedarf' für |cffa335ee|Hitem:19020::::|h[Axe]|h|r ausgewählt")
assert(#ns.Store.State().raids[LS.activeRaid].wrongNeeds == 1, "flagged once")
-- collect mode: I am the loot officer, so I Need and confirm BoP (REQ-LOOT-31)
ns.UI.Show("raid")
local mf = ns.UI.pages.raid.frame
click(mf.mode)
assert(mf.mode.text.text:find(ns.L.MODE_COLLECT, 1, true), "mode toggled: " .. mf.mode.text.text)
-- REQ-UI-23, REQ-LOOT-56: the game's loot method, and the leader makes themselves master looter
do
    local setTo
    local oldInGroup, oldLeader, oldSet = G.IsInGroup, G.UnitIsGroupLeader, G.C_PartyInfo.SetLootMethod
    G.IsInGroup = function() return true end
    G.UnitIsGroupLeader = function() return true end
    G.C_PartyInfo.SetLootMethod = function(method, name) setTo = method .. ":" .. name end
    ns.UI.Refresh()
    assert(mf.lootGame.text:find(ns.L.LOOT_METHOD_group, 1, true), "game loot method shown: " .. mf.lootGame.text)
    assert(mf.makeML.shown, "leader gets Make me master looter")
    click(mf.makeML)
    assert(setTo == "2:" .. ns.Env.Me(), "master loot set for me: " .. tostring(setTo))
    G.IsInGroup, G.UnitIsGroupLeader, G.C_PartyInfo.SetLootMethod = oldInGroup, oldLeader, oldSet
    ns.UI.Refresh()
    assert(not mf.makeML.shown, "only for the group leader")
end
assert(ns.Store.State().raids[LS.activeRaid].mode == "collect", "RAID_MODE applied")
rollLinks[6] = "|cffa335ee|Hitem:19021::::|h[Ring]|h|r"
fire("START_LOOT_ROLL", 6, 60000)
assert(lootRolls[6] == 1, "loot officer needs in collect mode")
fire("CONFIRM_LOOT_ROLL", 6, 1)
assert(confirmed[6] == 1, "BoP confirmed for the addon's own roll")
-- loot panel next to the loot window (REQ-LOOT-20)
ns.Loot.slots[1] = { slot = 1, link = rollLinks[6], item = 19021 }
ns.Env.Fire("TBD_LOOT")
assert(G.TBDLootLootPanel and G.TBDLootLootPanel.shown and G.TBDLootLootPanel.rows[1].shown, "loot panel shown")
-- candidates with a Give button right in the panel (REQ-LOOT-20)
do
    local given = {}
    G.GiveMasterLoot = function(slot, ci) given[#given + 1] = slot .. ":" .. ci end
    G.GetMasterLootCandidate = function(_, ci) return ci == 1 and ns.Env.Me() or nil end
    G.C_PartyInfo.GetLootMethod = function() return 2 end
    local oldSlotLink = G.GetLootSlotLink
    G.GetLootSlotLink = function(slot) return ns.Loot.slots[slot] and ns.Loot.slots[slot].link end
    ns.Loot.slots[2] = { slot = 2, link = "|cffa335ee|Hitem:30000::::|h[Won]|h|r", item = 30000 } -- free roll I won
    ns.Env.Fire("TBD_LOOT")
    local block = G.TBDLootLootPanel.rows[2]
    local line = block.lines[1]
    assert(block.shown and line.shown and line.cand and line.cand.player == ns.Env.Me(), "candidate line in the panel")
    do -- REQ-UI-28: items outside the prio on a free roll, in the panel, the Loot tab and the Roster tab
        local real = ns.Query.OtherItems
        ns.Query.OtherItems = function()
            local out = {}
            for i = 1, 14 do out[i] = { item = 30000, key = tostring(i), t = 1700000000 } end
            return out
        end
        ns.LootPanel.Refresh()
        assert(line.other.text.text == ns.L.PANEL_OTHER:format(14), "panel count: " .. line.other.text.text)
        local function checkTip(row, where)
            row.scripts.OnEnter(row)
            local all = table.concat(tip, "\n")
            assert(all:find(ns.L.TIP_OTHER:format(14), 1, true) and tip[#tip - 1] == ns.L.TIP_OTHER_MORE:format(2), where .. ": " .. all)
            assert(tip[#tip - 2] == ns.W.ItemLink(30000) .. " | " .. ns.UI.Time(1700000000), where .. " item and date: " .. tip[#tip - 2])
        end
        checkTip(line, "panel")
        ns.LootTab.Show(30000)
        local row = lt.list.rows[1]
        assert(row.info.player == ns.Env.Me() and not row.info.tier, "free roll row")
        assert(row.other.text.text == "14" and row.cells[8].text:find("77", 1, true), "Loot tab count and roll")
        checkTip(row, "Loot tab")
        ns.UI.Show("roster")
        assert(ro.list.rows[1].other.text.text == "14", "Roster count")
        checkTip(ro.list.rows[1], "Roster tab")
        ns.Query.OtherItems = real
        ns.LootPanel.Refresh()
        -- REQ-UI-29: the window behind the number; Bert has nothing yet
        ns.UI.Show("roster")
        local bert
        for _, r in ipairs(ro.list.rows) do if r.player == "Bert Beta" then bert = r end end
        bert.other.scripts.OnEnter(bert.other)
        assert(tip[1]:find("Bert Beta", 1, true), "the number keeps the row's tooltip")
        click(bert.other)
        local win = G.TBDLootOtherItems
        assert(win.shown and win.empty.shown and win.add.shown and not win.hidden.shown, "empty window, staff controls")
        local function counted() return #ns.Query.OtherItems(ns.Store.State(), "Bert Beta") end
        win.edit:SetText("nonsense"); click(win.add)
        assert(counted() == 0 and printed[#printed]:find(ns.L.ADD_ITEM_HINT, 1, true), "no item typed")
        win.edit:SetText("30077"); click(win.add)
        local w1 = win.list.rows[1]
        assert(counted() == 1 and w1.shown and win.edit.text == "" and bert.other.text.text == "1", "added, number follows")
        assert(w1.info.text:find("Design Paws", 1, true) and w1.remove.shown and not w1.back.shown, "who added it: " .. w1.info.text)
        click(w1.remove)
        assert(counted() == 0 and win.hidden.shown and not w1.shown, "removed")
        click(win.hidden)
        assert(w1.shown and w1.back.shown and not w1.remove.shown, "removed entry listed")
        click(w1.back)
        assert(counted() == 1 and w1.ignore.shown, "back again")
        click(w1.ignore)
        assert(counted() == 1 and G.TBDLootConfirm.shown, "ignoring asks first")
        click(G.TBDLootConfirm.yes)
        assert(counted() == 0 and w1.back.entry.state == "ignored", "ignored for everyone")
        win.edit:SetText("30077"); click(win.add)
        assert(printed[#printed]:find("30077", 1, true), "says it is ignored")
        click(w1.back)
        assert(counted() == 1, "counts again")
        local realStaff = ns.Store.IsStaff
        ns.Store.IsStaff = function() return false end
        ns.OtherItems.Refresh()
        assert(win.shown and w1.shown and not (w1.remove.shown or w1.ignore.shown or win.add.shown or win.edit.shown), "members only look")
        ns.Store.IsStaff = realStaff
        click(w1.remove)
        click(win.close)
        assert(not win.shown, "closed")
        do -- REQ-UI-30: the ignored items in the Manage tab
            ns.UI.Show("raid")
            local m = ns.UI.pages.raid.frame
            assert(m.noIgnored.shown and #m.ignored == 0, "nothing ignored")
            local height = m.scroll.content.h
            m.ignoreEdit:SetText("nonsense"); click(m.ignoreAdd)
            assert(m.noIgnored.shown, "no item typed")
            for _, id in ipairs({ "30077", "30078", "30078" }) do m.ignoreEdit:SetText(id); click(m.ignoreAdd) end
            assert(#ns.Query.IgnoredItems(ns.Store.State()) == 2 and m.ignoreEdit.text == "", "two ignored")
            assert(not m.noIgnored.shown and m.ignored[2].shown and m.ignored[2].name.text:find("30078", 1, true), "listed")
            assert(m.scroll.content.h > height, "page grows with the list")
            click(m.ignored[1].back)
            assert(m.ignored[1].back.item == 30078 and not m.ignored[2].shown, "counts again, list closes the gap")
            click(m.ignored[1].back)
            assert(m.noIgnored.shown and m.scroll.content.h == height, "empty again")
        end
        for _, ev in ipairs(ns.Store.Log():Sorted()) do
            if ev.k:find("^OTHER_") then assert(ns.UI.Describe(ev):find("3007[78]"), "log text: " .. ns.UI.Describe(ev)) end
        end
    end
    assert(line.roll.text:find("77", 1, true) and line.roll.text:find(ns.L.RO_WINNER_MARK, 1, true), "roll and winner mark")
    assert(line.give.shown and line.give.style == "primary", "Give for the roll-off winner")
    click(line.give)
    assert(given[1] == "2:1", "panel Give hands the item out: " .. tostring(given[1]))
    block.expected = {} -- not the addon's pick: asks first
    click(line.give)
    assert(#given == 1 and G.TBDLootConfirm.shown, "confirm before giving against the decision")
    click(G.TBDLootConfirm.yes)
    assert(given[2] == "2:1", "given after confirm")
    G.GiveMasterLoot, G.GetMasterLootCandidate, G.GetLootSlotLink = nil, nil, oldSlotLink
    G.C_PartyInfo.GetLootMethod = function() return 3 end
    ns.Loot.slots[2] = nil
    ns.Env.Fire("TBD_LOOT")
end
click(G.TBDLootLootPanel.rows[1].details)
assert(ns.UI.pages.loot.frame.shown, "details open the Loot tab")
wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")
assert(not G.TBDLootLootPanel.shown, "panel hides with the loot window")
for _, key in ipairs(ns.UI.order) do ns.UI.Show(key) end
ns.Raid.Close()
assert(not ns.Store.State().activeRaid, "raid closed")
-- without a raid: no roll requests, no gating (REQ-LOOT-04)
ns.LootTab.Show(30000)
assert(not lt.request.shown and lt.info.text == ns.L.RO_NO_RAID, "prio lookup only")
rollLinks[7] = rollLinks[5]
fire("START_LOOT_ROLL", 7, 60000)
assert(not ns.GroupLoot.rolls[7] and lootRolls[7] == nil, "no group-loot action without a raid")

-- REQ-UI-21: a long BiS list ends in a "+n" chip whose flyout lists every item; REQ-UI-20, -22: tooltips
do
    assert(ns.Store.Author("SETTING", { key = "bisSize", value = 9 }))
    for id = 40001, 40008 do ns.Store.Author("BIS_ADD", { item = id }) end
    local list = Q.List(ns.Store.State(), "Design Paws")
    assert(#list == 9, "nine items listed: " .. #list)
    ns.UI.Show("roster")
    local row
    for _, r in ipairs(ro.list.rows) do if r.player == "Design Paws" and r.shown then row = r end end
    local icons = 0
    for _, b in ipairs(row.icons) do if b.shown then icons = icons + 1 end end
    assert(icons == 4 and row.more.shown and row.more.text.text == "+5", "4 icons + chip for staff: " .. icons)
    row.more.scripts.OnEnter(row.more)
    local fly = G.TBDLootItemFlyout
    assert(fly.shown and fly.rows[9].shown and fly.rows[9].item == list[9] and not (fly.rows[10] and fly.rows[10].shown),
        "flyout lists the whole list")
    assert(fly.title.text:find(ns.L.BIS_LIST_N:format(9, 9), 1, true), "flyout title: " .. fly.title.text)
    fly.rows[1].scripts.OnEnter(fly.rows[1])
    -- item names in text show the item tooltip
    for _, key in ipairs({ "bis", "loot", "log" }) do
        ns.UI.Show(key)
        local page = ns.UI.pages[key].frame
        local host = key == "loot" and page or page.list.rows[1]
        assert(host.scripts.OnHyperlinkEnter, "item links hoverable: " .. key)
        host.scripts.OnHyperlinkEnter(host, "item:19019")
        host.scripts.OnHyperlinkLeave(host)
    end
    -- every setting explains itself
    ns.UI.Show("raid")
    local mf = ns.UI.pages.raid.frame
    for key in pairs(ns.Rules.SETTINGS) do
        assert(ns.L["SET_TIP_" .. key] ~= "SET_TIP_" .. key, "setting tip text: " .. key)
        local w = mf.settings[key].edit or mf.settings[key].check
        w.scripts.OnEnter(w)
        assert(tip[1] == ns.L["SET_" .. key] and tip[2] == ns.L["SET_TIP_" .. key], "setting tooltip: " .. key)
    end
    mf.settings.minQuality.set.scripts.OnEnter(mf.settings.minQuality.set)
    assert(tip[3]:find(ns.L.QUALITY_4, 1, true), "quality names: " .. tostring(tip[3]))
    assert(tip[#tip - 1]:find(ns.L.SET_TIP_CURRENT, 1, true), "current value line")
    mf.mode.scripts.OnEnter(mf.mode)
    assert(tip[1] == ns.L.GL_MODE_TIP_TITLE, "mode tooltip")
end

-- Raids tab (REQ-UI-12): history and officer corrections after the raid
ns.UI.Show("raids")
local rf = ns.UI.pages.raids.frame
local rid = ns.Store.State().raidList[1]
assert(rf.selected == rid, "newest raid selected")
assert(not rf.sub.text:find(ns.L.RAID_NOT_COUNTED, 1, true), "first raid of the phase counts: " .. rf.sub.text) -- REQ-RAID-18
do -- REQ-RAID-19: an officer marks the raid as not counting and back
    assert(rf.count.shown and rf.count.text.text == ns.L.UNCOUNT_RAID, "count button")
    click(rf.count)
    assert(ns.Store.State().raids[rid].uncounted == true, "raid marked")
    assert(rf.sub.text:find(ns.L.RAID_NOT_COUNTED, 1, true), "header mark: " .. rf.sub.text)
    assert(rf.list.rows[1].info.text:find(ns.L.NOT_COUNTED_SHORT, 1, true), "row mark: " .. rf.list.rows[1].info.text)
    assert(rf.count.text.text == ns.L.COUNT_RAID, "button flips")
    local S = ns.Store.State()
    local last = S.raids[rid] and ns.UI.Describe({ k = "RAID_ATTENDANCE", d = { raid = rid, counts = false } })
    assert(last and last:find(ns.L.RAID_NOT_COUNTED, 1, true), "log line: " .. tostring(last))
    click(rf.count)
    assert(not ns.Store.State().raids[rid].uncounted and rf.count.text.text == ns.L.UNCOUNT_RAID, "counts again")
end
assert(rf.list.rows[1].info.text == ns.L.RAID_COUNTS:format(0, 1), "raid row: " .. tostring(rf.list.rows[1].info.text))
local lootRow = rf.loot[1]
assert(lootRow.line1.text:find("Design Paws", 1, true), "receiver shown")
-- REQ-UI-12: the row shows only the time; how it got there and the BiS names show on hover
local function rowTip(row)
    row.scripts.OnEnter(row)
    return table.concat(tip, "\n")
end
assert(lootRow.line2.text == ns.UI.Time(ns.Query.RaidLoot(ns.Store.State(), rid)[1].t), "only the time: " .. lootRow.line2.text)
assert(rowTip(lootRow):find(ns.L.HOW_IT_GOT_THERE, 1, true) and rowTip(lootRow):find("Bert Beta", 1, true),
    "wanted by on hover: " .. rowTip(lootRow))
lootRow.icon.scripts.OnEnter(lootRow.icon)
assert(table.concat(tip, "\n"):find(ns.L.HOW_IT_GOT_THERE, 1, true), "icon hover adds the details")
-- REQ-UI-12: one row per roll-off, collapsed; a click opens the rolls in a grid with the winner marked
local rollRow = rf.rollRows[1]
assert(rollRow and rollRow.shown and rollRow.line1.text:find("Design Paws", 1, true), "roll-off row")
assert(rollRow.line1.text:find("(77)", 1, true), "top roll in the summary")
assert(not (rollRow.cells[1] and rollRow.cells[1].shown) and rollRow.toggle.text == "+", "collapsed by default")
click(rollRow)
assert(rf.openRoll == rollRow.id and rollRow.cells[1].shown, "opened")
assert(rollRow.cells[1].roll.text:find("77", 1, true) and rollRow.cells[1].hl.shown, "roll cell with winner marked")
rf.openRoll = "other"; ns.UI.Show("raids")
assert(not rollRow.cells[1].shown, "opening another closes this one")
click(rollRow); click(rollRow)
assert(rf.openRoll == nil and not rollRow.cells[1].shown, "second click closes")
-- REQ-UI-12: a traded item shows its holder in the large line and the trade in the history
local lootItemId = lootRow.icon.item
ns.Store.Author("TRADE", { p1 = "Bert Beta", p2 = "Design Paws", i1 = {}, i2 = { lootItemId } })
ns.UI.Show("raids")
assert(lootRow.line1.text:find("Bert Beta", 1, true), "holder in the large line: " .. lootRow.line1.text)
local looted = rowTip(lootRow):find(ns.L.H_LOOT:format(ns.UI.Name("Design Paws")), 1, true)
local traded = rowTip(lootRow):find(ns.L.H_TRADE:match("%%s(.-)%%s"), 1, true)
assert(looted and traded and looted < traded, "history in order: " .. rowTip(lootRow))
assert(traded < rowTip(lootRow):find(ns.L.WANTED_BY:format(""), 1, true), "history before the BiS names")
ns.Store.Author("TRADE", { p1 = "Bert Beta", p2 = "Design Paws", i1 = { lootItemId }, i2 = {} })
ns.UI.Show("raids")
assert(lootRow.line1.text:find("Design Paws", 1, true) and not lootRow.line1.text:find("Bert Beta", 1, true), "traded back")
-- add an attendee, then remove them again
rf.attName:SetText("Bert Beta"); click(rf.attAdd)
ns.UI.Show("raids")
assert(ns.Query.Attended(ns.Store.State().raids[rid], "Bert Beta"), "attendee added")
assert(rf.cells[1].toggle.text.text == ns.L.REMOVE and rf.cells[1].mark.text:find(ns.L.MARK_ADDED, 1, true), "added mark")
click(rf.cells[1].toggle)
ns.UI.Show("raids")
assert(not ns.Query.Attended(ns.Store.State().raids[rid], "Bert Beta"), "attendee removed")
assert(rf.cells[1].toggle.text.text == ns.L.ADD_BACK, "removed shows add back")
-- change the receiver through the dialog
click(lootRow.fix)
assert(G.TBDLootConfirm and G.TBDLootConfirm.edit.text == "Design Paws", "dialog prefilled")
G.TBDLootConfirm.edit:SetText("Bert Beta"); click(G.TBDLootConfirm.yes)
assert(ns.Query.ReceivedCount(ns.Store.State(), "Bert Beta") == 1, "receiver changed")
assert(ns.Query.ReceivedCount(ns.Store.State(), "Design Paws") == 0, "old receiver lost it")
ns.UI.Show("raids")
assert(rowTip(lootRow):find(ns.L.H_FIX:format(ns.UI.Name("Bert Beta"), ns.UI.Name("Design Paws")), 1, true), "corrected step")
-- nobody
click(lootRow.fix); G.TBDLootConfirm.edit:SetText(""); click(G.TBDLootConfirm.yes)
assert(ns.Query.ReceivedCount(ns.Store.State(), "Bert Beta") == 0, "nobody received it")
-- add a missed item
rf.lootItem:SetText("12345"); rf.lootPlayer:SetText("Bert Beta"); click(rf.lootAdd)
ns.UI.Show("raids")
assert(#ns.Query.RaidLoot(ns.Store.State(), rid) == 2 and rf.loot[2]:IsShown() ~= false, "missed item added")
local addedRow = rf.loot[1].icon.item == 12345 and rf.loot[1] or rf.loot[2]
assert(addedRow.icon.item == 12345 and rowTip(addedRow):find(ns.L.WANTED_BY_NOBODY, 1, true), "no-list item marked")
assert(rowTip(addedRow):find(ns.L.H_ADDED:format(ns.UI.Name("Bert Beta"), ns.UI.Name("Design Paws")), 1, true), "added step")
-- outside test mode an unlisted blue stays hidden (REQ-UI-12: epic or better)
itemQuality[12346] = 3
rf.lootItem:SetText("12346"); rf.lootPlayer:SetText("Bert Beta"); click(rf.lootAdd)
ns.UI.Show("raids")
assert(#ns.Query.RaidLoot(ns.Store.State(), rid) == 3, "blue recorded")
for _, row in ipairs(rf.loot) do assert(not (row:IsShown() and row.icon.item == 12346), "blue hidden outside test mode") end
for _, key in ipairs(ns.UI.order) do ns.UI.Show(key) end
do -- REQ-UI-32, -33: bench column and sorting
    ns.UI.Show("roster")
    local real = ns.Query.Bench
    ns.Query.Bench = function(S, p)
        local b = { benched = {}, raided = 2, missed = 1 }
        for i = 1, p == "Bert Beta" and 13 or 1 do b.benched[i] = { t = 1700000000, inRaid = true, uncounted = true } end
        return b
    end
    local heads, rows = ro.heads, ro.list.rows
    assert(heads.COL_PRIO.arrow.shown and not heads.COL_BENCH.arrow.shown, "sorted by prio at first")
    click(heads.COL_BENCH.hit)
    assert(rows[1].player == "Bert Beta" and rows[1].cells.COL_BENCH.text == "13", "most benched on top")
    assert(heads.COL_BENCH.arrow.shown and not heads.COL_PRIO.arrow.shown, "arrow moved")
    rows[1].bench.scripts.OnEnter(rows[1].bench)
    local all = table.concat(tip, "\n")
    assert(all:find(ns.L.TIP_BENCH:format(13), 1, true) and all:find(ns.L.TIP_BENCH_IN_RAID, 1, true)
        and all:find(ns.L.RAID_NOT_COUNTED, 1, true) and all:find(ns.L.TIP_OTHER_MORE:format(1), 1, true)
        and tip[#tip] == ns.L.TIP_BENCH_REST:format(2, 1), "bench tooltip: " .. all)
    click(heads.COL_BENCH.hit)
    assert(rows[1].player == "Design Paws", "second click reverses")
    click(heads.COL_PLAYER.hit)
    assert(rows[1].player == "Bert Beta", "name A-Z")
    click(heads.COL_PLAYER.hit)
    assert(rows[1].player == "Design Paws", "name Z-A")
    heads.COL_PLAYER.hit.scripts.OnEnter(heads.COL_PLAYER.hit)
    assert(tip[#tip] == ns.L.TIP_SORT, "sort hint")
    click(heads.COL_OTHER.hit)
    assert(heads.COL_OTHER.arrow.shown, "sorted by other items")
    ns.Query.Bench = real
    click(heads.COL_PRIO.hit)
end
-- remove Bert from the roster in the Roster tab; then he can't be added to a raid any more
ns.UI.Show("roster")
local bertRow = ro.list.rows[1].player == "Bert Beta" and ro.list.rows[1] or ro.list.rows[2]
click(bertRow.remove); click(G.TBDLootConfirm.yes)
assert(not Q.IsMember(ns.Store.State(), "Bert Beta"), "member removed")
assert(Q.List(ns.Store.State(), "Bert Beta")[1] == 19019, "removed member keeps the list")
ns.UI.Show("raids")
local before = ns.Store.Log():Count()
rf.attName:SetText("Bert Beta"); click(rf.attAdd)
assert(ns.Store.Log():Count() == before and printed[#printed]:find(ns.L.NOT_A_MEMBER:format("Bert Beta"), 1, true), "non-member not added")
assert(rf.cells[1].toggle.text.text == ns.L.ADD_BACK and not rf.cells[1].toggle.enabled, "add back disabled for non-member")
-- delete and restore the raid (REQ-RAID-15, -16, REQ-UI-12)
ns.UI.Show("raids")
local function received() return ns.Query.ReceivedCount(ns.Store.State(), "Design Paws") end
local recBefore = received()
assert(rf.delete.shown and rf.delete.text.text == ns.L.DELETE_RAID, "delete button")
click(rf.delete); click(G.TBDLootConfirm.yes)
assert(ns.Store.State().raids[rid].deleted, "raid deleted")
ns.UI.Show("raids")
assert(rf.selected == nil and rf.toggleDeleted.shown and rf.toggleDeleted.text.text == ns.L.SHOW_DELETED:format(1), "hidden, toggle shown")
click(rf.toggleDeleted)
ns.UI.Show("raids")
assert(rf.list.rows[1].date.text:find(ns.L.DELETED, 1, true), "deleted row marked")
assert(rf.delete.text.text == ns.L.RESTORE_RAID and not rf.attAdd.shown and not rf.lootAdd.shown, "restore, no corrections")
click(rf.delete)
assert(not ns.Store.State().raids[rid].deleted and received() == recBefore, "restored")
ns.UI.Show("raids")
click(rf.delete); click(G.TBDLootConfirm.yes)
ns.UI.Show("log")
assert(#sent > 0, "messages sent")
local st = G.TBDLootDB.dev.selftest
assert(st and st.failed == 0, "selftest in game env: " .. tostring(st and st.failed))
-- test mode (REQ-TEST-*): separate log, small-group raid, simulated rolls, real log untouched
local realCount, realRaids = ns.Store.Log():Count(), #ns.Store.State().raidList
G.SlashCmdList.TBDLOOT("test")
assert(ns.Store.TestMode() and ns.Store.Guild() == "TBD [Test]" and ns.Store.Log():Count() == 0, "test log selected")
assert(ns.Store.ready, "ready after the sync wait (timers run at once here)")
ns.UI.Show("bis")
click(ns.UI.pages.bis.frame.noRoster.button) -- create the test roster
local TS = ns.Store.State()
assert(TS.roster and TS.roster.guild == "TBD" and ns.Query.Setting(TS, "minGuild") == 1, "test roster: real guild, test settings")
ns.Raid.Fill()
-- REQ-RAID-11: no start prompt solo or in a party (even in test mode, minGuild 1), only in a raid group
-- with 15+ guild members, and only once per raid group
do
    local function prompt() return G.TBDLootConfirm and G.TBDLootConfirm.shown end
    if G.TBDLootConfirm then G.TBDLootConfirm:Hide() end
    ns.Raid.Scan()
    assert(not prompt(), "no prompt solo in test mode")
    local realMembers, realInRaid = ns.Raid.GuildMembersInGroup, G.IsInRaid
    local count = 14
    ns.Raid.GuildMembersInGroup = function()
        local out = {}
        for i = 1, count do out[i] = "Raider " .. string.char(64 + i) end
        return out
    end
    ns.Raid.Scan()
    assert(not prompt(), "no prompt outside a raid group")
    G.IsInRaid = function() return true end
    ns.Raid.Scan()
    assert(not prompt(), "no prompt with 14 guild members")
    count = 15
    ns.Raid.Scan()
    assert(prompt() and G.TBDLootConfirm.text.text == ns.L.START_RAID_PROMPT:format(15), "prompt at 15 in a raid group")
    G.TBDLootConfirm:Hide() -- "No": we're going to Onyxia
    fire("GROUP_ROSTER_UPDATE")
    ns.Raid.Scan()
    assert(not prompt() and G.TBDLootDB.ui.raidPrompted["Design Paws"], "asked once, kept in SavedVariables")
    G.IsInRaid = realInRaid
    fire("GROUP_ROSTER_UPDATE")
    assert(not G.TBDLootDB.ui.raidPrompted["Design Paws"], "left the raid group: ask again next time")
    ns.Raid.GuildMembersInGroup = realMembers
end
G.TBDLootDB.ui.lootMode = "gate" -- the Manage tab choice from above was "collect"
ns.Raid.Start()
TS = ns.Store.State()
assert(TS.activeRaid and TS.raids[TS.activeRaid].attendees["Design Paws"], "solo test raid with attendance")
-- simulated roll, free item: plain bar, no RollOnLoot
local before = 0; for _ in pairs(lootRolls) do before = before + 1 end
G.SlashCmdList.TBDLOOT("test drop 30001")
local simBar
for id, b in pairs(ns.RollUI.bars) do if id < 0 then simBar = b end end
assert(simBar and simBar.need.enabled and not simBar.force.shown, "simulated free roll bar: " .. tostring(simBar) .. " " .. tostring(printed[#printed]) .. " " .. tostring(simBar and simBar.need.enabled) .. tostring(simBar and simBar.force.shown))
click(simBar.greed)
local after = 0; for _ in pairs(lootRolls) do after = after + 1 end
assert(after == before and printed[#printed]:find("[Test]", 1, true), "simulated choice only printed: " .. after .. "/" .. before .. " " .. tostring(printed[#printed]))
-- simulated gated roll: "Need anyway (test)" runs the wrong-Need path
ns.GroupLoot.decisions[30002] = { d = { item = 30002, kind = "prio", allowed = { "Bert Beta" }, prio = 3 }, at = G.GetTime() }
G.SlashCmdList.TBDLOOT("test drop 30002")
simBar = nil
for id, b in pairs(ns.RollUI.bars) do if id < 0 then simBar = b end end
assert(simBar and not simBar.need.enabled and simBar.force.shown, "gated simulated bar with Need anyway")
click(simBar.force)
TS = ns.Store.State()
assert(TS.raids[TS.activeRaid].wrongNeeds[1].player == "Design Paws", "WRONG_NEED in the test log")
local tagged = false
for _, m in ipairs(printed) do if m:find("[Test] Designflaw <TBD> Loot", 1, true) then tagged = true end end
assert(tagged, "group lines tagged [Test]")
-- Raids tab in test mode (REQ-TEST-09): greens and blues show, items below minQuality don't
itemQuality[30005], itemQuality[30006], itemQuality[30007] = 2, 3, 1
for i, item in ipairs({ 30005, 30006, 30007 }) do
    ns.Store.Author("LOOT_RECEIVE", { raid = TS.activeRaid, item = item, player = "Design Paws", seq = 1, how = "loot" })
end
ns.UI.Show("raids")
local trf, seen = ns.UI.pages.raids.frame, {}
for _, row in ipairs(trf.loot) do if row:IsShown() ~= false and row.icon.item then seen[row.icon.item] = true end end
assert(seen[30005] and seen[30006] and not seen[30007], "test raid shows green and blue, not white")
assert(trf.noLoot.text == ns.L.NO_LOOT_TEST, "test-mode empty text")
-- pretend loot window
G.SlashCmdList.TBDLOOT("test loot 30003 30004")
assert(G.TBDLootLootPanel.shown and G.TBDLootLootPanel.rows[2].shown, "pretend loot window in the panel")
G.SlashCmdList.TBDLOOT("test loot")
assert(not G.TBDLootLootPanel.shown, "closed")
-- master loot "hold, roll later" in the test raid: unclear items go to me, held, rolled out later (REQ-LOOT-22..27)
do
    ns.UI.Show("raid")
    click(mf.ml)
    assert(mf.ml.text.text:find(ns.L.ML_LATER, 1, true), "ml toggled: " .. mf.ml.text.text)
    LS = ns.Store.State()
    assert(LS.raids[LS.activeRaid].ml == "later", "RAID_MODE carries ml")
    local given = {}
    G.GiveMasterLoot = function(slot, ci) given[#given + 1] = slot .. ":" .. ci end
    G.GetMasterLootCandidate = function(_, ci) return ci == 1 and ns.Env.Me() or nil end
    G.C_PartyInfo.GetLootMethod = function() return 2 end
    local oldSlotLink = G.GetLootSlotLink
    G.GetLootSlotLink = function(slot) return ns.Loot.slots[slot] and ns.Loot.slots[slot].link end
    local heldLink = "|cffa335ee|Hitem:30011::::|h[Held]|h|r"
    ns.Loot.slots[1] = { slot = 1, link = heldLink, item = 30011 } -- on no list: held by me
    ns.Env.Fire("TBD_LOOT")
    local panel = G.TBDLootLootPanel
    assert(panel.rows[1].status.text:find(ns.L.PANEL_HOLD, 1, true), "target in the status: " .. panel.rows[1].status.text)
    assert(panel.distribute.shown, "Distribute all under later")
    click(panel.distribute)
    local gaveHeld = false
    for _, g in ipairs(given) do if g == "1:1" then gaveHeld = true end end
    assert(gaveHeld, "Distribute all gave the free item to me: " .. table.concat(given, ","))
    fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. heldLink .. ".")
    LS = ns.Store.State()
    local held = Q.Held(LS, ns.Env.Me())
    assert(#held == 1 and held[1].item == 30011, "LOOT_ASSIGN with hold: copy held")
    G.GiveMasterLoot, G.GetMasterLootCandidate, G.GetLootSlotLink = nil, nil, oldSlotLink
    G.C_PartyInfo.GetLootMethod = function() return 3 end
    wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")
    -- the Loot tab lists it for the roll-off; "Keep" ends the hold
    ns.UI.Show("loot")
    assert(lt.slots[1].shown and lt.slots[1].copy == held[1].key and lt.slotsLabel.text == ns.L.HELD_ITEMS, "held strip")
    click(lt.slots[1])
    ns.UI.Refresh()
    assert(lt.keep.shown and lt.info.text:find(ns.L.HELD_INFO, 1, true), "Keep and hint for a held item")
    ns.UI.Show("raids")
    -- closing with a held item asks first (REQ-LOOT-27)
    ns.Raid.Close()
    assert(G.TBDLootConfirm.shown and ns.Store.State().activeRaid, "close asks first")
    click(G.TBDLootConfirm.no)
    ns.UI.Show("loot")
    click(lt.keep)
    click(G.TBDLootConfirm.yes)
    assert(#Q.Held(ns.Store.State(), ns.Env.Me()) == 0, "kept: hold ended")
    ns.UI.Refresh()
    assert(not lt.keep.shown, "Keep gone")
    -- an item I already hold joins the roll-off list from the Raids tab (REQ-ITEM-20)
    ns.UI.Show("raids")
    local holdRow
    for _, row in ipairs(ns.UI.pages.raids.frame.loot) do
        if row:IsShown() ~= false and row.icon.item == 30011 then holdRow = row end
    end
    assert(holdRow and holdRow.hold.shown, "Hold offered on my own item")
    click(holdRow.hold); click(G.TBDLootConfirm.yes)
    assert(#Q.Held(ns.Store.State(), ns.Env.Me()) == 1, "LOOT_HOLD: held again")
    ns.UI.Show("raids")
    assert(not holdRow.hold.shown and rowTip(holdRow):find(ns.L.H_HOLD:match("%%s(.*)$"), 1, true),
        "held mark in the Raids tab: " .. rowTip(holdRow))
    ns.UI.Show("log")
    -- trade to the winner (REQ-LOOT-40..42): a roll-off for the held item, won by Bert
    local TS2 = ns.Store.State()
    assert(ns.Store.Author("ROLL_RESULT", { raid = TS2.activeRaid, item = 30011, kind = "free",
        rolls = { { p = "Bert Beta", r = 88 } }, winner = "Bert Beta" }))
    assert(#Q.OwedTo(ns.Store.State(), ns.Env.Me(), "Bert Beta") == 1, "owed to Bert")
    local realGroup, realUnit = ns.Env.GroupMembers, ns.Env.UnitCanonical
    ns.Env.GroupMembers = function()
        return { { unit = "party1", name = "Bert Beta", guild = "TBD" }, { unit = "player", name = ns.Env.Me(), guild = "TBD" } }
    end
    local initiated, tradeSlots, cursor, locked = nil, {}, nil, false
    G.InitiateTrade = function(unit) initiated = unit end
    G.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemInfo = function(bag, slot)
            if bag == 0 and slot == 2 then return { itemID = 30011, isLocked = locked } end
        end,
        PickupContainerItem = function(bag, slot) cursor = bag .. ":" .. slot end,
    }
    G.GetCursorInfo = function() return cursor and "item" or nil end
    G.ClearCursor = function() cursor = nil end
    G.ClickTradeButton = function(i) tradeSlots[i] = "|cffa335ee|Hitem:30011::::|h[Held]|h|r"; cursor = nil; locked = true end
    G.GetTradePlayerItemLink = function(i) return tradeSlots[i] end
    ns.UI.Show("loot")
    click(lt.slots[1]); ns.UI.Refresh()
    assert(lt.trade.shown and lt.trade.text.text:find("Bert Beta", 1, true), "Trade to Bert: " .. tostring(lt.trade.text.text))
    click(lt.trade)
    assert(initiated == "party1", "trade opened with the group unit")
    ns.Env.UnitCanonical = function(unit) if unit == "NPC" then return "Bert Beta" end return realUnit(unit) end
    fire("TRADE_SHOW")
    assert(tradeSlots[1] and not tradeSlots[2] and cursor == nil, "the owed item went into trade slot 1")
    assert(printed[#printed]:find("Bert Beta", 1, true), "chat names what was added: " .. printed[#printed])
    fire("TRADE_ACCEPT_UPDATE", 1, 1)
    fire("UI_INFO_MESSAGE", 0, G.ERR_TRADE_COMPLETE)
    fire("TRADE_CLOSED")
    TS2 = ns.Store.State()
    assert(#Q.Held(TS2, ns.Env.Me()) == 0 and #Q.Owed(TS2, ns.Env.Me()) == 0, "traded: no longer held or owed")
    ns.UI.Refresh()
    assert(not lt.trade.shown, "Trade button gone after the trade")
    ns.Env.GroupMembers, ns.Env.UnitCanonical = realGroup, realUnit
    G.InitiateTrade, G.C_Container, G.GetCursorInfo, G.ClearCursor, G.ClickTradeButton, G.GetTradePlayerItemLink =
        nil, nil, nil, nil, nil, nil
    -- disenchanter (REQ-LOOT-50..55): set in the Manage tab, nobody rolls, "DE" in the panel, everyone passed
    ns.UI.Show("raid")
    mf.de:SetText("Bert Beta")
    ns.UI.Refresh()
    assert(mf.de.text == "Bert Beta", "a refresh keeps the typed name")
    click(mf.setDE)
    TS2 = ns.Store.State()
    assert(TS2.raids[TS2.activeRaid].de == "Bert Beta", "its own Set records the disenchanter")
    assert(TS2.raids[TS2.activeRaid].ml == "later", "mode and handling unchanged")
    ns.UI.Refresh()
    assert(mf.de.text == "Bert Beta", "the name stays")
    assert(mf.deInfo.text:find("Bert Beta", 1, true), "disenchanter shown: " .. mf.deInfo.text)
    assert(ns.RollOff.Start(30012, "free", {}))
    ns.RollOff.Finish()
    TS2 = ns.Store.State()
    assert(Q.OpenDisenchant(TS2, TS2.activeRaid, 30012), "nobody rolled: DISENCHANT for the disenchanter")
    assert(printed[#printed]:find("Bert Beta", 1, true), "raid chat names the disenchanter: " .. printed[#printed])
    local given = {}
    G.GiveMasterLoot = function(slot, ci) given[#given + 1] = slot .. ":" .. ci end
    G.GetMasterLootCandidate = function(_, ci) return ({ ns.Env.Me(), "Bert Beta" })[ci] end
    G.C_PartyInfo.GetLootMethod = function() return 2 end
    local oldSlotLink = G.GetLootSlotLink
    G.GetLootSlotLink = function(slot) return ns.Loot.slots[slot] and ns.Loot.slots[slot].link end
    local deLink = "|cffa335ee|Hitem:30012::::|h[Shard]|h|r"
    ns.Loot.slots[1] = { slot = 1, link = deLink, item = 30012 }
    ns.Env.Fire("TBD_LOOT")
    local deRow = G.TBDLootLootPanel.rows[1]
    assert(deRow.de.shown and deRow.de.style == "primary", "DE highlighted after nobody rolled")
    assert(deRow.status.text:find("Bert Beta", 1, true), "status names the disenchanter: " .. deRow.status.text)
    -- "Me" (REQ-LOOT-29): an item on no list goes to me, held for a later roll-off
    local meLink = "|cffa335ee|Hitem:30014::::|h[Mine]|h|r"
    ns.Loot.slots[2] = { slot = 2, link = meLink, item = 30014 }
    ns.Env.Fire("TBD_LOOT")
    local meRow = G.TBDLootLootPanel.rows[2]
    assert(meRow.me.shown and meRow.me.enabled and meRow.meHold, "Me button, held")
    click(meRow.me)
    assert(given[#given] == "2:1", "Me gives it to me: " .. tostring(given[#given]))
    fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. meLink .. ".")
    TS2 = ns.Store.State()
    local meKey = ns.Replay.CopyKey(TS2.activeRaid, 30014, ns.Env.Me(), 1)
    assert(TS2.copies[meKey] and TS2.copies[meKey].held, "LOOT_ASSIGN with hold from Me")
    assert(ns.Store.Author("LOOT_FIX", { key = meKey, player = ns.Env.Me() })) -- keep it, so the raid closes plainly
    ns.Loot.slots[2] = nil
    ns.Env.Fire("TBD_LOOT")
    click(deRow.de); click(G.TBDLootConfirm.yes)
    assert(given[#given] == "1:2", "given to the disenchanter: " .. tostring(given[#given]))
    fire("CHAT_MSG_LOOT", "Bert Beta bekommt Beute: " .. deLink .. ".")
    TS2 = ns.Store.State()
    local deCopy = TS2.copies[ns.Replay.CopyKey(TS2.activeRaid, 30012, "Bert Beta", 1)]
    assert(deCopy and deCopy.de and not Q.OpenDisenchant(TS2, TS2.activeRaid, 30012), "disenchanted copy, decision settled")
    G.GiveMasterLoot, G.GetMasterLootCandidate, G.GetLootSlotLink = nil, nil, oldSlotLink
    G.C_PartyInfo.GetLootMethod = function() return 3 end
    wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")
    ns.UI.Show("raids")
    ns.UI.Show("log")
    fire("CHAT_MSG_LOOT", "Alle haben bei |cffa335ee|Hitem:30013::::|h[Dust]|h|r gepasst.")
    TS2 = ns.Store.State()
    assert(Q.OpenDisenchant(TS2, TS2.activeRaid, 30013), "everyone passed: DISENCHANT by the loot officer")
    G.TBDLootDB.ui.mlMode = "spot"
    G.TBDLootDB.ui.deName = nil
end

-- several copies of one item and changing the winner (REQ-LOOT-60..68), in every way an officer hands out loot
do
    local L, me, C = ns.L, ns.Env.Me(), "Carl Gamma"
    local O = ns.RollOff
    local function state() return ns.Store.State() end
    local function raid() return state().raids[state().activeRaid] end
    local function lastRoll() return raid().rolls[#raid().rolls] end
    local realGroup, realUnit = ns.Env.GroupMembers, ns.Env.UnitCanonical
    ns.Env.GroupMembers = function()
        return { { unit = "party1", name = B, guild = "TBD" }, { unit = "party2", name = C, guild = "TBD" },
            { unit = "player", name = me, guild = "TBD" } }
    end
    local given = {}
    G.GiveMasterLoot = function(slot, ci) given[#given + 1] = slot .. ":" .. ci end
    G.GetMasterLootCandidate = function(_, ci) return ({ me, B, C })[ci] end
    G.C_PartyInfo.GetLootMethod = function() return 2 end
    local oldSlotLink = G.GetLootSlotLink
    local function lnk(item) return "|cffa335ee|Hitem:" .. item .. "::::|h[Twin]|h|r" end
    G.GetLootSlotLink = function(slot)
        for _, s in ipairs(ns.Loot.slots) do if s.slot == slot then return s.link end end
    end
    local function open(...)
        wipe(ns.Loot.slots); wipe(ns.Loot.given)
        for i, item in ipairs({ ... }) do ns.Loot.slots[i] = { slot = i, item = item, link = lnk(item) } end
        ns.Env.Fire("TBD_LOOT")
        return G.TBDLootLootPanel
    end
    local function taken(slot, player, item) -- the slot clears and the loot message arrives
        for i, s in ipairs(ns.Loot.slots) do if s.slot == slot then table.remove(ns.Loot.slots, i) break end end
        if player == me then fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lnk(item) .. ".")
        else fire("CHAT_MSG_LOOT", player .. " bekommt Beute: " .. lnk(item) .. ".") end
        ns.Env.Fire("TBD_LOOT")
    end
    local function lineOf(row, player)
        for _, l in ipairs(row.lines) do if l.shown and l.cand and l.cand.player == player then return l end end
    end
    local function yes() click(G.TBDLootConfirm.yes) end
    local function roll(...)
        for _, e in ipairs({ ... }) do
            fire("CHAT_MSG_SYSTEM", ("%s würfelt. Ergebnis: %d (1-100)"):format(e[1], e[2]))
        end
        O.Finish()
    end

    -- roll on the spot: one block "2x", one roll-off, the two highest rolls win
    ns.Store.Author("RAID_MODE", { raid = state().activeRaid, mode = "gate", lead = me, ml = "spot", de = false })
    local panel = open(32001, 32002, 32001)
    local row = panel.rows[1]
    assert(row.shown and panel.rows[2].shown and not panel.rows[3].shown, "equal items share a block")
    assert(row.name.text:find("2x ", 1, true) and not panel.rows[2].name.text:find("2x", 1, true), "count in the name: " .. row.name.text)
    printed = {}
    click(row.rolls)
    assert(O.current and O.current.count == 2, "one roll-off for both")
    assert(table.concat(printed, "\n"):find(L.RO_TOP_N:format(2, 2), 1, true), "chat says two win")
    assert(G.TBDLootRollPopup.title.text:find("2x ", 1, true) and G.TBDLootRollPopup.status.text:find(L.RO_TOP_N:format(2, 2), 1, true), "popup")
    roll({ B, 90 }, { C, 80 }, { me, 70 })
    assert(lastRoll().winners[1] == B and lastRoll().winners[2] == C and lastRoll().count == 2, "both winners recorded")
    assert(table.concat(printed, "\n"):find(B .. " (90), " .. C .. " (80)", 1, true), "both announced")
    assert(lineOf(row, B).give.style == "primary" and lineOf(row, C).give.style == "primary" and lineOf(row, me).give.style ~= "primary", "both highlighted")
    -- C doesn't want it: "×" moves me up
    assert(lineOf(row, C).win.shown and lineOf(row, C).win.text.text == "×" and lineOf(row, me).win.text.text == "+", "strike / make winner")
    G.TBDLootConfirm:Hide()
    click(lineOf(row, C).win)
    assert(G.TBDLootConfirm.shown and G.TBDLootConfirm.text.text == L.CONFIRM_STRIKE_NEXT:format(ns.UI.Name(C), ns.W.ItemLink(32001), ns.UI.Name(me)),
        "asks and names the next: " .. G.TBDLootConfirm.text.text)
    yes()
    assert(lastRoll().winners[2] == me and lastRoll().out[1] == C, "next highest roll moved up")
    assert(lineOf(row, C).roll.text:find(L.RO_OUT, 1, true), "struck player marked")
    -- "+" on C again: replaces the last winner
    click(lineOf(row, C).win); yes()
    assert(lastRoll().winners[1] == B and lastRoll().winners[2] == C and #lastRoll().out == 0, "picked")
    -- give both: each from its own slot
    given = {}
    click(lineOf(row, B).give); click(lineOf(row, C).give)
    assert(table.concat(given, ",") == "1:2,3:3", "two slots: " .. table.concat(given, ","))
    taken(1, B, 32001)
    for _, r in ipairs(panel.rows) do if r.shown and r.item == 32001 then row = r end end -- blocks move up
    assert(row.name.text:find("Item", 1, true) and not row.name.text:find("2x", 1, true), "one copy left")
    assert(row.expected[C] and not row.expected[B], "only C is still waiting")
    -- giving the last copy to a non-winner changes the winner
    G.TBDLootConfirm:Hide()
    click(lineOf(row, me).give)
    assert(G.TBDLootConfirm.shown, "not a winner: asks")
    yes()
    assert(lastRoll().winners[1] == B and lastRoll().winners[2] == me, "winner follows the gift")
    taken(3, me, 32001)
    assert(not O.For(32001), "all handed out: nothing open")
    assert(O.Plan(32001).free == 1, "the next drop starts over")

    -- a tie for the second copy: the re-roll keeps the first winner
    open(32003, 32003)
    O.Request(32003)
    roll({ B, 90 }, { C, 50 }, { me, 50 })
    assert(O.For(32003).result.tie and O.For(32003).result.winners[1] == B and panel.rows[1].status.text:find(L.TIE, 1, true), "tie shown")
    ns.LootTab.Show(32003, 1)
    assert(lt.reroll.shown and not lt.request.shown, "re-roll offered")
    click(lt.reroll)
    assert(O.current and #O.current.allowed == 2 and O.current.sure[1] == B, "only the tied players roll")
    roll({ C, 10 }, { me, 20 })
    assert(lastRoll().winners[1] == B and lastRoll().winners[2] == me and raid().rolls[#raid().rolls - 1].replacedBy, "re-roll result")
    ns.LootTab.Show(32003, 1)
    assert(lt.title.text:find("2x ", 1, true) and lt.slots[1].count.text == "2x", "count in the Loot tab")

    -- hold and roll later: both copies held, one roll-off, two trades
    ns.Store.Author("RAID_MODE", { raid = state().activeRaid, mode = "gate", lead = me, ml = "later" })
    panel = open(32004, 32004)
    given = {}
    click(panel.distribute)
    assert(table.concat(given, ",") == "1:1,2:1", "both to me: " .. table.concat(given, ","))
    taken(1, me, 32004); taken(2, me, 32004)
    assert(#Q.Held(state(), me) == 2, "both copies held: " .. #Q.Held(state(), me)) -- REQ-LOOT-68
    ns.UI.Show("loot")
    local strip
    for _, b in ipairs(lt.slots) do if b.shown and b.item == 32004 then assert(not strip, "one icon"); strip = b end end
    assert(strip and strip.count.text == "2x", "strip count")
    click(strip); ns.UI.Refresh()
    click(lt.request)
    assert(O.current.count == 2, "one roll-off for both held copies")
    roll({ B, 90 }, { C, 80 }, { me, 70 })
    ns.UI.Refresh()
    assert(#Q.Owed(state(), me) == 2, "owed to both winners")
    local function tabRow(player)
        for _, r in ipairs(lt.list.rows) do if r.shown and r.info and r.info.player == player then return r end end
    end
    assert(tabRow(C).give.shown and tabRow(C).give.text.text == L.TRADE and not tabRow(me).give.shown, "Trade on each winner's line")
    local initiated
    G.InitiateTrade = function(unit) initiated = unit end
    click(tabRow(C).give)
    assert(initiated == "party2", "trade with the second winner")
    G.TBDLootConfirm:Hide()
    click(tabRow(B).win); yes() -- B was trolling
    ns.UI.Refresh()
    assert(#Q.OwedTo(state(), me, B) == 0 and #Q.OwedTo(state(), me, C) == 1 and lastRoll().winners[2] == me, "owed follows the change")
    ns.Store.Author("TRADE", { p1 = C, p2 = me, i1 = {}, i2 = { 32004 } })
    ns.UI.Refresh()
    assert(lt.keep.shown, "I won the other one")
    click(lt.keep); yes()
    assert(#Q.Held(state(), me) == 0 and not O.For(32004), "everything settled")

    -- officer collects: two copies, two best-prio players: no roll, still tradeable
    ns.Store.Author("RAID_MODE", { raid = state().activeRaid, mode = "collect", lead = me, ml = "spot" })
    wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")
    fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lnk(32005) .. ".")
    fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lnk(32005) .. ".")
    local realPrio = ns.Prio.ForItem
    ns.Prio.ForItem = function(S, item, present, t)
        if item ~= 32005 then return realPrio(S, item, present, t) end
        local cands, names = {}, {}
        for _, p in ipairs(present) do
            if p ~= me then
                names[#names + 1] = p
                cands[#cands + 1] = { player = p, prio = 1, tier = 1, pct = 0, att = 0, total = 0, received = 0, penalty = 0 }
            end
        end
        return { item = item, candidates = cands, groups = { { prio = 1, players = names } }, roll = #cands == 0 }
    end
    ns.UI.Show("loot")
    for _, b in ipairs(lt.slots) do if b.shown and b.item == 32005 then click(b) end end
    ns.UI.Refresh()
    assert(lt.request.shown and lt.request.enabled and lt.request.text.text == L.RO_AWARD, "assign without a roll: " .. lt.request.text.text)
    click(lt.request)
    assert(not O.current and #Q.Owed(state(), me) == 2, "both owed without a roll")
    ns.Prio.ForItem = realPrio

    -- disenchanter: two copies, one roll: the other copy goes to them
    ns.Store.Author("RAID_MODE", { raid = state().activeRaid, mode = "gate", lead = me, ml = "spot", de = C })
    open(32006, 32006)
    O.Request(32006)
    roll({ B, 40 })
    assert(#Q.OpenDisenchants(state(), state().activeRaid, 32006) == 1, "the rest to the disenchanter")
    assert(panel.rows[1].expected[B] and panel.rows[1].expected[C] and panel.rows[1].de.style == "primary", "both copies have a target")
    G.TBDLootConfirm:Hide()
    given = {}
    click(panel.rows[1].de); yes()
    assert(given[1] == "1:3" and lastRoll().winners[1] == B, "DE doesn't cost the winner their copy")
    assert(#Q.OpenDisenchants(state(), state().activeRaid, 32006) == 1, "no second decision")

    -- Raids tab: change the winner there, also to someone who didn't roll
    wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")
    ns.UI.Show("raids")
    local rf2 = ns.UI.pages.raids.frame
    local n = #raid().rolls
    click(rf2.rollRows[n])
    local rr2 = rf2.rollRows[n]
    assert(rr2.cells[1].shown and rr2.other.shown, "opened with Other player")
    click(rr2.cells[1])
    assert(G.TBDLootConfirm.text.text == L.CONFIRM_STRIKE_NONE:format(ns.UI.Name(B), ns.W.ItemLink(32006)), "nobody else rolled")
    yes()
    assert(#lastRoll().winners == 0 and rr2.line1.text:find(L.NOBODY, 1, true), "no winner: " .. rr2.line1.text)
    click(rr2.other)
    G.TBDLootConfirm.edit:SetText(me); yes() -- the name, then the question
    yes()
    assert(lastRoll().winners[1] == me and rr2.line2.text:find(L.WINNER_CHANGED_BY:format(ns.UI.Name(me)), 1, true), "picked by name")
    ns.UI.Show("log")

    G.InitiateTrade = nil
    G.GiveMasterLoot, G.GetMasterLootCandidate, G.GetLootSlotLink = nil, nil, oldSlotLink
    G.C_PartyInfo.GetLootMethod = function() return 3 end
    ns.Env.GroupMembers, ns.Env.UnitCanonical = realGroup, realUnit
    ns.Raid.Close()
    if state().activeRaid then yes() end
end

-- armor class rule (REQ-LOOT-57, -58, REQ-UI-24, -25): me = mage, Bert = warrior, 31001 = a cloth robe on both lists
do
    local L, me = ns.L, ns.Env.Me()
    local function plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    G.SlashCmdList.TBDLOOT("test reset")
    assert(ns.Store.CreateRoster())
    assert(ns.Store.Author("MEMBER_ADD", { players = { me, B } }))
    assert(ns.Store.Author("SETTING", { key = "bisSize", value = 20 }))
    itemType[31001], itemType[31002] = { 4, 1, "INVTYPE_ROBE" }, { 4, 1, "INVTYPE_CLOAK" }
    itemType[31004] = { 4, 4, "INVTYPE_CHEST" } -- plate: Bert matches, I don't
    for _, item in ipairs({ 31001, 31002, 31003, 31004, 31009 }) do assert(ns.Store.Author("BIS_ADD", { item = item })) end
    local tlog = ns.Log.New({ events = {}, forks = {}, tampered = {} })
    for _, ev in ipairs(ns.Store.Log():Sorted()) do tlog:Add(ev) end
    local evs = {}
    for _, item in ipairs({ 31001, 31002, 31003, 31004 }) do evs[#evs + 1] = tlog:Create(B, "BIS_ADD", { item = item }, ns.Env.Now()) end
    assert(ns.Store.Ingest(evs).new == 4)

    local realGroup = ns.Env.GroupMembers
    ns.Env.GroupMembers = function()
        return { { unit = "party1", name = B, guild = "TBD" }, { unit = "player", name = me, guild = "TBD" } }
    end
    G.TBDLootDB.ui.mlMode = "later"
    ns.Raid.Start()
    local AS = ns.Store.State()
    ns.Store.Author("LOOT_RECEIVE", { raid = AS.activeRaid, item = 31009, player = me, seq = 1 }) -- me: prio 2
    local p = ns.Prio.ForItem(ns.Store.State(), 31001, { me, B }, ns.Env.Now())
    assert(p.candidates[1].player == B and p.candidates[1].prio == 1 and p.candidates[2].prio == 2, "Bert 1, me 2")

    local given = {}
    G.GiveMasterLoot = function(slot, ci) given[#given + 1] = slot .. ":" .. ci end
    G.GetMasterLootCandidate = function(_, ci) return ({ me, B })[ci] end
    G.C_PartyInfo.GetLootMethod = function() return 2 end
    local oldSlotLink = G.GetLootSlotLink
    G.GetLootSlotLink = function(slot) return ns.Loot.slots[slot] and ns.Loot.slots[slot].link end
    local function open(...)
        wipe(ns.Loot.slots)
        for i, item in ipairs({ ... }) do
            ns.Loot.slots[i] = { slot = i, item = item, link = "|cffa335ee|Hitem:" .. item .. "::::|h[X]|h|r" }
        end
        ns.Env.Fire("TBD_LOOT")
        return G.TBDLootLootPanel
    end
    local function answer(b) click(b); assert(not G.TBDLootConfirm.shown, "dialog closed") end

    -- rule off: nothing shows, Give and Distribute all work as before
    G.TBDLootConfirm:Hide()
    local panel = open(31001, 31002, 31003)
    local robe = panel.rows[1]
    assert(not robe.armor.shown and robe.status.text:find(B, 1, true), "off: no warning, target named: " .. robe.status.text)
    click(robe.lines[1].give)
    assert(given[1] == "1:2" and not G.TBDLootConfirm.shown, "off: Give to Bert asks nothing")
    ns.LootTab.Show(31001, 1)
    assert(not lt.armor.shown and lt.list.rows[1].armor.text == "", "off: Loot tab unchanged")

    -- the checkbox: off, tooltip, click on
    ns.UI.Show("raid")
    local box = mf.settings.armorRule.check
    assert(box and box.enabled and not box.checked and not box.mark.shown, "checkbox off")
    box.scripts.OnEnter(box)
    local all = table.concat(tip, " / ")
    assert(all:find(L.SET_TIP_CURRENT .. " | " .. L.OFF, 1, true) and all:find(L.OFF .. " / " .. L.ON, 1, true)
        and all:find(L.SET_TIP_SYNCED_CHECK, 1, true), "checkbox tooltip says on/off: " .. all)
    assert(L.SET_TIP_armorRule:find(L.MODE_GATE, 1, true), "tooltip names the prio gate limit")
    click(box)
    assert(Q.Setting(ns.Store.State(), "armorRule") == 1, "SETTING recorded")
    assert(table.concat(tip, " / "):find(L.SET_TIP_CURRENT .. " | " .. L.ON, 1, true), "open tooltip follows")
    ns.UI.Refresh()
    assert(box.checked and box.mark.shown, "checkbox on")

    -- the panel warns on the robe, not on the cloak or the dagger
    panel = open(31001, 31002, 31003)
    local warning = L.ARMOR_WARN:format(
        L.ARMOR_WHO:format(ns.UI.Name(me), L.ARMOR_1, 2), L.ARMOR_WHO:format(ns.UI.Name(B), L.ARMOR_4, 1))
    assert(ns.Env.ClassOf(B) == nil and not robe.armor.shown, "Bert's class unknown: nothing guessed")
    ns.Env.LearnClass(B, "WARRIOR")
    ns.Env.Fire("TBD_CLASSES")
    assert(robe.armor.shown and robe.armor.text:find(warning, 1, true), "warning once the class is known: " .. robe.armor.text)
    assert(robe.armor.text:find(L.ARMOR_LEFT, 1, true) and not robe.status.text:find(B, 1, true), "says it stays in the window")
    assert(not panel.rows[2].armor.shown and not panel.rows[3].armor.shown, "cloak and dagger exempt")
    assert(robe.lines[1].cand.player == B and robe.lines[2].cand.player == me, "candidate order unchanged")

    -- Distribute all hands out the rest, leaves the robe and says why; also when only such items are left
    given, printed = {}, {}
    click(panel.distribute)
    assert(table.concat(given, ",") == "2:2,3:2", "robe skipped: " .. table.concat(given, ","))
    local why = L.ARMOR_SKIPPED:format(ns.W.ItemLink(31001), L.ARMOR_WHO:format(me, L.ARMOR_1, 2))
    assert(#printed == 1 and printed[1]:find(why, 1, true), "told why: " .. tostring(printed[1]))
    panel = open(31001)
    given, printed = {}, {}
    assert(panel.distribute.enabled, "still clickable")
    click(panel.distribute)
    assert(#given == 0 and #printed == 1, "nothing given, told again")

    -- Give in the panel: the warrior after a question that names me; cancel gives nothing
    click(robe.lines[1].give)
    assert(#given == 0 and G.TBDLootConfirm.shown and plain(G.TBDLootConfirm.text.text):find(L.ARMOR_WHO:format(me, L.ARMOR_1, 2), 1, true),
        "asks first: " .. G.TBDLootConfirm.text.text)
    answer(G.TBDLootConfirm.no)
    assert(#given == 0, "cancelled")
    click(robe.lines[1].give); answer(G.TBDLootConfirm.yes)
    assert(given[1] == "1:2", "given after the question")
    click(robe.lines[2].give) -- me: matching, only the usual "picked someone else"
    assert(G.TBDLootConfirm.shown and G.TBDLootConfirm.text.text == L.CONFIRM_GIVE:format(ns.W.ItemLink(31001), ns.UI.Name(me)),
        "no armor line for a matching candidate")
    answer(G.TBDLootConfirm.no)

    -- a target that matches is handed out; "Me" asks when the item is not held and my class doesn't match
    panel = open(31004)
    given, printed = {}, {}
    assert(robe.armor.shown and not robe.armor.text:find(L.ARMOR_LEFT, 1, true), "plate: warned, not left behind")
    click(robe.me)
    assert(#given == 0 and G.TBDLootConfirm.shown and plain(G.TBDLootConfirm.text.text):find(L.ARMOR_WHO:format(B, L.ARMOR_4, 1), 1, true),
        "Me asks and names Bert")
    answer(G.TBDLootConfirm.no)
    click(panel.distribute)
    assert(table.concat(given, ",") == "1:2" and #printed == 0, "matching target handed out")
    open(31001)

    -- Loot tab: warning, a mark in words per candidate, Give asks
    ns.LootTab.Show(31001, 1)
    local r1, r2 = lt.list.rows[1], lt.list.rows[2]
    assert(lt.armor.shown and lt.armor.text == warning, "Loot tab warning: " .. lt.armor.text)
    assert(r1.info.player == B and r1.armor.text:find(L.ARMOR_FITS_NOT:format(L.ARMOR_4), 1, true), "warrior marked: " .. r1.armor.text)
    assert(r2.info.player == me and r2.armor.text:find(L.ARMOR_FITS:format(L.ARMOR_1), 1, true), "mage marked: " .. r2.armor.text)
    given = {}
    click(r1.give)
    assert(#given == 0 and G.TBDLootConfirm.shown, "Loot tab Give asks")
    answer(G.TBDLootConfirm.yes)
    assert(given[1] == "1:2", "given from the Loot tab")
    click(r2.give)
    assert(given[2] == "1:1" and not G.TBDLootConfirm.shown, "matching: no question")
    ns.LootTab.Show(31002, 2)
    assert(not lt.armor.shown and r1.armor.text == "", "cloak: no warning")

    -- an item type that arrives late: the client is asked once, then both windows draw again
    itemType[31001] = false
    local later, realAfter = {}, G.C_Timer.After
    G.C_Timer.After = function(_, fn) later[#later + 1] = fn end
    ns.LootTab.Show(31001, 1)
    ns.Env.Fire("TBD_LOOT")
    assert(not lt.armor.shown and not robe.armor.shown and #later == 1, "unknown item type: no warning, one request")
    itemType[31001] = { 4, 1, "INVTYPE_ROBE" }
    G.C_Timer.After = realAfter
    later[1]()
    assert(lt.armor.shown and robe.armor.shown, "warning once the item type is known")

    -- a pretend loot window shows the warning too (/tbd test loot)
    G.SlashCmdList.TBDLOOT("test loot 31001")
    assert(robe.armor.shown and robe.armor.text:find(warning, 1, true) and not robe.lines[1].give.enabled, "pretend window")
    G.SlashCmdList.TBDLOOT("test loot")

    -- off again
    ns.UI.Show("raid"); click(box)
    assert(Q.Setting(ns.Store.State(), "armorRule") == 0, "switched off")
    open(31001)
    assert(not robe.armor.shown, "off: no warning")
    wipe(ns.Loot.slots); ns.Env.Fire("TBD_LOOT")

    ns.Raid.Close()
    ns.Env.GroupMembers = realGroup
    G.GiveMasterLoot, G.GetMasterLootCandidate, G.GetLootSlotLink = nil, nil, oldSlotLink
    G.C_PartyInfo.GetLootMethod = function() return 3 end
    G.TBDLootDB.ui.mlMode = "spot"
end
G.SlashCmdList.TBDLOOT("test reset")
assert(ns.Store.Log():Count() == 0, "test log emptied")
G.SlashCmdList.TBDLOOT("test")
assert(not ns.Store.TestMode() and ns.Store.Guild() == "TBD", "back to the real log")
assert(ns.Store.Log():Count() == realCount and #ns.Store.State().raidList == realRaids, "real log untouched")
G.SlashCmdList.TBDLOOT("test drop 30001")
assert(printed[#printed]:find(ns.L.TEST_ONLY, 1, true), "drop only in test mode")

-- the scroll bar can be dragged and clicked (REQ-UI-26); the stub's track top is at 700
do
    local down = true
    local oldDown = G.IsMouseButtonDown
    G.IsMouseButtonDown = function() return down end
    local s = ns.W.Scroll(G.UIParent)
    local track = s.track
    s:SetHeight(200)
    s:SetContentHeight(100)
    assert(not track.shown, "nothing to scroll: no bar")
    s:SetContentHeight(1000) -- thumb 40 of 200, scroll range 800: 1 px of mouse = 5 px of content
    assert(track.shown, "bar shown")
    cursor[2] = 690 -- 10 px below the thumb's top edge
    track.scripts.OnMouseDown(track, "LeftButton")
    assert(s:GetVerticalScroll() == 0, "taking the thumb doesn't move it")
    cursor[2] = 610
    track.scripts.OnUpdate(track)
    assert(math.abs(s:GetVerticalScroll() - 400) < 0.01, "dragged to the middle")
    cursor[2] = 0
    track.scripts.OnUpdate(track)
    assert(s:GetVerticalScroll() == 800, "stops at the end")
    track.scripts.OnMouseUp(track, "LeftButton")
    assert(not track.scripts.OnUpdate, "released")
    cursor[2] = 600 -- a click on the bar above the thumb: the thumb centres on the mouse
    track.scripts.OnMouseDown(track, "LeftButton")
    assert(math.abs(s:GetVerticalScroll() - 400) < 0.01, "click jumps there")
    down = false
    track.scripts.OnUpdate(track)
    assert(not track.scripts.OnUpdate, "a missed mouse-up releases too")
    s.scripts.OnMouseWheel(s, 1)
    assert(math.abs(s:GetVerticalScroll() - 360) < 0.01, "the wheel still works")
    G.IsMouseButtonDown = oldDown
    cursor[1], cursor[2] = 0, 0
end

-- one report per drop and trade, own streams, clients on protocol 1 (REQ-ITEM-23, -24, REQ-LOG-18, REQ-SYNC-22, REQ-UI-27)
do
    local Store, me = ns.Store, ns.Env.Me()
    local function state() return Store.State() end
    if state().activeRaid then assert(Store.Author("RAID_CLOSE", { raid = state().activeRaid })) end
    ns.Raid.Start()
    local rid = state().activeRaid
    assert(rid and rid:find("^Design Paws~%x+#%d+$"), "my events are numbered in my own stream: " .. tostring(rid))
    local peer = ns.Log.New({})
    for _, ev in ipairs(Store.Log():Sorted()) do peer:Add(ev) end

    local later, realAfter = {}, G.C_Timer.After
    G.C_Timer.After = function(_, fn) later[#later + 1] = fn end
    local function flush()
        local list = later
        later = {}
        for _, fn in ipairs(list) do fn() end
    end
    local function loot(item) fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: |cffa335ee|Hitem:" .. item .. "::::|h[X]|h|r.") end
    local function reports(item)
        local n = 0
        for _, ev in ipairs(Store.Log():Sorted()) do if ev.k == "LOOT_RECEIVE" and ev.d.item == item then n = n + 1 end end
        return n
    end
    loot(33001)
    assert(reports(33001) == 0, "waits for its turn")
    Store.Ingest({ peer:Create(B, "LOOT_RECEIVE", { raid = rid, item = 33001, player = me, seq = 1, how = "loot" }, ns.Env.Now(), "b1") })
    flush()
    assert(reports(33001) == 1, "someone else reported it: no second report")
    loot(33002)
    flush()
    assert(reports(33002) == 1, "nobody did: I report")

    -- a trade as p2: only when p1's event doesn't arrive
    local realUnit, realLink = ns.Env.UnitCanonical, G.GetTradePlayerItemLink
    ns.Env.UnitCanonical = function(unit) if unit == "NPC" then return B end return realUnit(unit) end
    local function trades(item)
        local n = 0
        for _, ev in ipairs(Store.Log():Sorted()) do if ev.k == "TRADE" and ev.d.i2[1] == item then n = n + 1 end end
        return n
    end
    local function trade(item)
        G.GetTradePlayerItemLink = function(i) return i == 1 and "|cffa335ee|Hitem:" .. item .. "::::|h[X]|h|r" or nil end
        fire("TRADE_SHOW"); fire("TRADE_ACCEPT_UPDATE", 1, 1); fire("UI_INFO_MESSAGE", 0, G.ERR_TRADE_COMPLETE)
    end
    trade(33001)
    assert(trades(33001) == 0, "p2 waits")
    Store.Ingest({ peer:Create(B, "TRADE", { p1 = B, p2 = me, i1 = {}, i2 = { 33001 } }, ns.Env.Now(), "b1") })
    flush()
    assert(trades(33001) == 1, "p1 recorded it")
    trade(33002)
    flush()
    assert(trades(33002) == 1, "p1 did not: p2 records it")
    ns.Env.UnitCanonical, G.GetTradePlayerItemLink = realUnit, realLink
    G.C_Timer.After = realAfter

    -- repeated reports share a row in the Log tab until "Show repeats"
    assert(Store.Author("LOOT_RECEIVE", { raid = rid, item = 33001, player = me, seq = 1, how = "loot" }))
    ns.UI.Show("log")
    local lf = ns.UI.pages.log.frame
    local function rows33001()
        local n, also = 0, nil
        for _, r in ipairs(lf.list.rows) do
            if r.shown and r.ev and r.ev.k == "LOOT_RECEIVE" and r.ev.d.item == 33001 then n, also = n + 1, r.also or also end
        end
        return n, also
    end
    local n, also = rows33001()
    assert(n == 1 and #also == 1, "one row for both reports: " .. n)
    click(lf.all)
    assert(rows33001() == 2, "every report")
    click(lf.all)

    -- protocol 1: its events are taken, it is shown as outdated, and it isn't sent a summary
    local before = Store.Log():Count()
    local old = peer:Create(B, "BENCH", { raid = rid, player = B }, ns.Env.Now())
    local msg
    local AS = LibStub("AceSerializer-3.0")
    local realDe, realLib = AS.Deserialize, {}
    AS.Deserialize = function() return true, msg end
    local LD = LibStub("LibDeflate")
    for _, k in ipairs({ "DecodeForWoWAddonChannel", "DecompressDeflate" }) do
        realLib[k] = LD[k]
        LD[k] = function() return "x" end
    end
    msg = { t = "E", v = 1, g = Store.Guild(), evs = { old } }
    ns.Sync.Receive("TBDLoot", "x", "GUILD", "Bert-Beta")
    assert(Store.Log():Count() == before + 1, "event from an old client taken")
    local count = #sent
    msg = { t = "H", v = 1, g = Store.Guild(), c = "zzz", cnt = 3, ver = "1.5.1" }
    ns.Sync.Receive("TBDLoot", "x", "GUILD", "Bert-Beta")
    assert(ns.Sync.peers[B].old and #sent == count, "outdated, nothing sent")

    -- the next login: my stream goes on only after a peer confirmed it
    local rt, key = Store.Runtime(), Store.Guild()
    local token = rt.streams[me]
    Store.streamSafe[key] = nil
    msg = { t = "H", v = 2, g = key, c = (Store.Log():Checksum()), cnt = 3 }
    ns.Sync.Receive("TBDLoot", "x", "GUILD", "Bert-Beta")
    assert(Store.streamSafe[key], "same checksum confirms")
    Store.Author("RAID_ATTENDANCE", { raid = rid, counts = true })
    assert(rt.streams[me] == token, "same stream")
    Store.streamSafe[key] = nil
    Store.Author("RAID_ATTENDANCE", { raid = rid, counts = true })
    assert(rt.streams[me] ~= token, "not confirmed: a new stream")
    AS.Deserialize = realDe
    for k, fn in pairs(realLib) do LD[k] = fn end
    ns.Sync.peers = {}
    assert(#Store.Log():Issues() == 0, "no double numbers, breaks or gaps")
    assert(Store.Author("RAID_CLOSE", { raid = rid }))
end

-- outsider (REQ-SYNC-13, -14, REQ-UI-14): the owner hands over to Bert, who removes me
assert(ns.Store.Author("MEMBER_ADD", { players = { B } }))
assert(ns.Store.Author("OFFICER_ADD", { player = B }))
assert(ns.Store.Author("OWNER_TRANSFER", { to = B }))
for _, ev in ipairs(ns.Store.Log():Sorted()) do other:Add(ev) end
local x1 = other:Create(B, "OFFICER_REMOVE", { player = "Design Paws" }, ns.Env.Now())
local x2 = other:Create(B, "MEMBER_REMOVE", { player = "Design Paws" }, ns.Env.Now())
ns.Store.Ingest({ x1, x2 })
assert(ns.Store.IsOutsider(), "now an outsider")
assert(not ns.UI.Visible("raid"), "outsider: no Manage tab")
for _, key in ipairs(ns.UI.order) do
    if not ns.UI.Visible(key) then key = "bis" end
    ns.UI.Show(key)
    local nr = ns.UI.pages[key].frame.noRoster
    assert(nr and nr.shown and nr.text.text == ns.L.NOT_ON_ROSTER:format("TBD") and not nr.button.shown, "outsider notice on " .. key)
end
assert(ns.Store.Author("BIS_ADD", { item = 1 }) == nil, "outsiders author nothing")
local events = ns.Store.Log():Count()

-- REQ-UI-31, REQ-SYNC-23: Bert is another character of this account, so I may view
do
    local L, View, Store, me = ns.L, ns.View, ns.Store, ns.Env.Me()
    local fr = G.TBDLootFrame
    local db = G.TBDLootDB
    assert(db.chars[me], "own character remembered")
    db.chars[B] = 1
    local function everyTab(what)
        assert(not ns.UI.Visible("raid"), what .. ": no Manage tab")
        for _, key in ipairs(ns.UI.order) do
            if ns.UI.Visible(key) then
                ns.UI.Show(key)
                local nr = ns.UI.pages[key].frame.noRoster
                assert(not nr.shown, what .. ": page shown: " .. key)
            end
        end
        ns.UI.Show("bis")
        assert(bf.title.text == L.VIEW_LIST:format(B, #Q.List(View.State(), B), Q.Setting(View.State(), "bisSize")), bf.title.text)
        assert(not bf.add.enabled and not bf.edit.enabled and not bf.bench.shown, what .. ": nothing to add")
        for _, row in ipairs(bf.list.rows) do assert(not row.shown or not row.remove.enabled, "no removal") end
        ns.UI.Show("roster")
        assert(not ro.bar.shown and not ro.list.rows[1].remove.shown, what .. ": no staff controls")
        ns.LootTab.Show(19019)
        local lf = ns.UI.pages.loot.frame
        assert(lf.list.rows[1] and lf.list.rows[1].shown and not lf.request.shown and not lf.announce.shown, what .. ": prio lookup only")
        assert(fr.chip.text:find(B, 1, true) and fr.status.text:find(L.VIEW_ONLY, 1, true), what .. ": marked view only")
        assert(View.Author("BIS_ADD", { item = 1 }) == nil, "authors nothing")
        assert(not View.IsStaff() and not View.ready, "read only")
    end
    everyTab("same guild")
    assert(Store.Author("BIS_ADD", { item = 1 }) == nil, "still an outsider")
    assert(not fr.switch.shown, "nothing to switch to")
    fire("PLAYER_LOGOUT")
    assert(next(db.guilds.TBD.log.events) and not db.guilds.TBD.runtime.outsider, "the main's log is kept")
    assert(Store.Log():Count() == events, "nothing added")

    -- the twink is in another guild without a roster: own guild first, the button switches
    G.GetGuildInfo = function() return "Other" end
    fire("PLAYER_GUILD_UPDATE")
    ns.UI.Show("bis")
    assert(View.Guild() == "Other" and not View.Viewing() and bf.noRoster.shown, "own guild first")
    assert(fr.switch.shown and fr.switch.text.text == L.VIEW_SWITCH:format("TBD"), "switch offered")
    click(fr.switch)
    assert(View.Guild() == "TBD" and Store.Guild() == "Other" and Store.Log():Count() == 0, "only the view changes")
    everyTab("other guild")
    -- a running raid of the own roster takes the window back
    assert(Store.CreateRoster() and Store.Author("MEMBER_ADD", { players = { me } }))
    assert(View.Viewing() == B, "still viewing")
    local rev = assert(Store.Author("RAID_START", { mode = "gate", lead = me, ml = "spot" }))
    assert(Store.State().activeRaid and View.Guild() == "Other" and not View.Viewing(), "own raid first")
    ns.UI.Refresh()
    assert(not fr.switch.shown, "no switching during the own raid")
    Store.Author("RAID_CLOSE", { raid = Store.State().activeRaid })
    assert(rev and View.Viewing() == B, "view back")
    ns.UI.Refresh()
    click(fr.switch)
    assert(View.Guild() == "Other" and not View.Viewing() and View.ready and View.IsOwner(), "back to the own roster")
    db.chars[B] = nil
    assert(#View.Options() == 1, "no insider on the account: not offered")

    -- and the other way round: on the character in TBD, the roster of the one in the other guild
    local alt = "Alma Alt"
    assert(Store.Author("MEMBER_ADD", { players = { alt } }))
    assert(Store.Author("OFFICER_ADD", { player = alt }))
    assert(Store.Author("OWNER_TRANSFER", { to = alt }))
    local altLog = ns.Log.New({})
    for _, ev in ipairs(Store.Log():Sorted()) do altLog:Add(ev) end
    local function byAlt(kind) return altLog:Create(alt, kind, { player = me }, ns.Env.Now()) end
    db.chars[alt], db.chars[B] = 2, 1
    Store.Ingest({ byAlt("OFFICER_REMOVE"), byAlt("MEMBER_REMOVE") })
    assert(not Store.IsInsider() and View.Viewing() == alt, "only the alt is on it")
    G.GetGuildInfo = function() return "TBD" end
    fire("PLAYER_GUILD_UPDATE")
    ns.UI.Show("roster")
    assert(View.Guild() == "TBD" and fr.switch.shown and fr.switch.text.text == L.VIEW_SWITCH:format("Other"), "other roster offered")
    click(fr.switch)
    assert(View.Guild() == "Other" and View.Viewing() == alt and ro.list.rows[1].shown, "the alt's roster, view only")
    click(fr.switch)
    assert(View.Guild() == "TBD", "and back")
    db.chars[alt] = nil

    -- a twink without a guild sees the saved roster at once
    db.chars[B] = 1
    G.IsInGuild = function() return false end
    local realGuild = Store.Guild
    Store.Guild = function() return nil end
    db.guilds.Other = nil
    everyTab("no guild")
    Store.Guild = realGuild
    G.IsInGuild = function() return true end
    G.GetGuildInfo = function() return "TBD" end
    fire("PLAYER_GUILD_UPDATE")
    db.chars[B] = nil
end
fire("PLAYER_LOGOUT")
local gdb = G.TBDLootDB.guilds.TBD
assert(next(gdb.log) == nil and gdb.runtime.outsider == true and gdb.runtime.streams == nil, "outsider keeps no log")
print(("smoke ok: %d events, %d messages, %d chat lines"):format(events, #sent, #printed))
return 0
