-- Raid sessions and automatic attendance (specs/raid.md).
local _, ns = ...
local Env, Store, Q, L = ns.Env, ns.Store, ns.Query, ns.L

local Raid = { dirty = true }
ns.Raid = Raid

-- A raid group; in test mode also a party or solo (REQ-TEST-03).
function Raid.InRaidGroup()
    return IsInRaid() or Store.TestMode()
end

-- Guild members of the roster's guild in the raid group. Out of combat only (REQ-RAID-12).
function Raid.GuildMembersInGroup()
    local S = Store.State()
    local guild = S.roster and S.roster.guild or Store.RealGuild()
    local out = {}
    if not Raid.InRaidGroup() then return out end
    for _, m in ipairs(Env.GroupMembers()) do
        if m.guild == guild then out[#out + 1] = m.name end
    end
    return out
end

-- REQ-RAID-14: group members in the roster's guild who are not members yet (solo: just me).
function Raid.FillCandidates()
    local S = Store.State()
    local out = {}
    if not S.roster then return out end
    for _, m in ipairs(Env.GroupMembers()) do
        if m.guild == S.roster.guild and not Q.IsMember(S, m.name) then out[#out + 1] = m.name end
    end
    table.sort(out)
    return out
end

function Raid.Fill()
    if InCombatLockdown() then -- REQ-RAID-12
        Env.Print(L.NOT_IN_COMBAT)
        return
    end
    local list = Raid.FillCandidates()
    if #list == 0 then
        Env.Print(L.FILL_NOTHING)
        return
    end
    if Store.Author("MEMBER_ADD", { players = list }) then Env.Print(L.FILL_DONE:format(#list)) end
end

-- REQ-LOOT-03: the mode and loot officer picked in the Manage tab (defaults: prio gate, me).
function Raid.LootMode()
    local m = Store.DB() and Store.DB().ui.lootMode
    return m == "collect" and "collect" or "gate"
end

-- REQ-LOOT-22: master-loot handling picked in the Manage tab (default: roll on the spot).
function Raid.MLMode()
    local m = Store.DB() and Store.DB().ui.mlMode
    return m == "later" and "later" or "spot"
end

-- REQ-LOOT-50: the disenchanter picked in the Manage tab, or nil.
function Raid.DEName()
    local p = Store.DB() and Store.DB().ui.deName
    return type(p) == "string" and p ~= "" and p or nil
end

function Raid.LootLead()
    local p = Store.DB() and Store.DB().ui.lootLead
    if p and Store.IsStaff(p) then return p end
    return Env.Me()
end

function Raid.StaffNames()
    local S = Store.State()
    local out = {}
    if S.roster then
        out[1] = S.roster.owner
        for p in pairs(S.roster.officers) do out[#out + 1] = p end
    end
    table.sort(out)
    return out
end

-- REQ-RAID-11: the start prompt needs a real raid group (never a party or solo, also in test mode) with at
-- least minGuild guild members. Test mode lowers minGuild for attendance only: its prompt keeps the default (15).
function Raid.PromptThreshold(S)
    if Store.TestMode() then return ns.Rules.SETTINGS.minGuild.default end
    return Q.Setting(S, "minGuild")
end

function Raid.ShouldPrompt(S, guildMembers)
    return IsInRaid() and not S.activeRaid and guildMembers >= Raid.PromptThreshold(S)
end

-- REQ-RAID-11: once per raid group. The mark is kept per character in SavedVariables, so /reload or a
-- relog inside the same group doesn't ask again; it is cleared only when the character is in no raid group.
local function promptMarks()
    local ui = Store.DB() and Store.DB().ui
    if not ui then return nil end
    ui.raidPrompted = ui.raidPrompted or {}
    return ui.raidPrompted
end

function Raid.Prompted()
    local marks, me = promptMarks(), Env.Me()
    return marks ~= nil and me ~= nil and marks[me] == true
end

function Raid.SetPrompted(on)
    local marks, me = promptMarks(), Env.Me()
    if marks and me then marks[me] = on or nil end
end

function Raid.Start()
    local ev = Store.Author("RAID_START", { mode = Raid.LootMode(), lead = Raid.LootLead(), ml = Raid.MLMode(),
        de = Raid.DEName() })
    if ev then
        ns.Sync.SendSummary() -- REQ-RAID-10
        ns.Sync.Ping()
        Raid.dirty = true
        C_Timer.After(2, Raid.Scan)
    end
end

function Raid.Close()
    local S = Store.State()
    if not S.activeRaid then return end
    local rid = S.activeRaid
    local function close()
        if Store.State().activeRaid ~= rid then return end
        Store.Author("RAID_CLOSE", { raid = rid })
        ns.Sync.SendSummary() -- REQ-SYNC-11: catch up after the raid
    end
    local held = #Q.Held(S, nil, rid) -- REQ-LOOT-27: roll-offs need a running raid
    if held > 0 then
        ns.UI.Confirm(L.CONFIRM_CLOSE_HELD:format(held), close)
    else
        close()
    end
end

-- Report attendance for the running raid (REQ-RAID-05, -06).
function Raid.Scan()
    if InCombatLockdown() then
        Raid.dirty = true
        return
    end
    Raid.dirty = false
    local S = Store.State()
    if not S.roster or not Store.ready or not Raid.InRaidGroup() then return end
    local members = Raid.GuildMembersInGroup()
    if not S.activeRaid then
        -- REQ-RAID-11
        if Store.IsStaff() and not Raid.Prompted() and Raid.ShouldPrompt(S, #members) then
            Raid.SetPrompted(true)
            ns.UI.Confirm(ns.L.START_RAID_PROMPT:format(#members), Raid.Start)
        end
        return
    end
    -- a raid running in this group (started by hand or by someone else) counts as asked: closing it brings no prompt
    if IsInRaid() then Raid.SetPrompted(true) end
    if #members < Q.Setting(S, "minGuild") then return end -- REQ-RAID-05

    local raid = S.raids[S.activeRaid]
    local me = Env.Me()
    local report = {}
    if Store.IsStaff() then
        for _, name in ipairs(members) do -- REQ-RAID-05: roster members only
            if not raid.attendees[name] and Q.IsMember(S, name) then report[#report + 1] = name end
        end
    elseif not raid.attendees[me] and Q.IsMember(S, me) then
        for _, name in ipairs(members) do
            if name == me then report[1] = me end
        end
    end
    if #report > 0 then
        table.sort(report)
        Store.Author("ATTEND", { raid = S.activeRaid, players = report })
    end
end

Env.On("GROUP_ROSTER_UPDATE", function()
    Raid.dirty = true
    if not IsInRaid() then Raid.SetPrompted(false) end -- the prompt comes again in the next raid group
end)
Env.On("PLAYER_REGEN_ENABLED", function()
    if Raid.dirty then C_Timer.After(1, Raid.Scan) end
end)
Env.On("TBD_STATE", function()
    -- a raid started or changed elsewhere: report again for the active raid
    local S = Store.State()
    if S.activeRaid ~= Raid.lastActive then
        Raid.lastActive = S.activeRaid
        Raid.dirty = true
    end
    local members = #Q.Raiders(S) -- REQ-RAID-14: membership changed, report again
    if members ~= Raid.lastMembers then
        Raid.lastMembers = members
        Raid.dirty = true
    end
end)

function Raid.Init()
    -- logged in outside any raid group (left it while offline): ask again next time. Checked a little
    -- later, because the group may not be known yet right after login.
    C_Timer.After(10, function() if not IsInRaid() then Raid.SetPrompted(false) end end)
    C_Timer.NewTicker(15, function()
        if Raid.dirty then Raid.Scan() end
    end)
end
