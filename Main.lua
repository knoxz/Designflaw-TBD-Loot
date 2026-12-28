-- Entry point: init, guild detection, slash commands, self test (REQ-UI-08, -09).
local ADDON, ns = ...
local Env, Store, L = ns.Env, ns.Store, ns.L

local function detectGuild()
    local guild = Env.GuildName()
    if guild then Store.SelectGuild(guild) end
end

local function selftest()
    local result = ns.T.Run()
    local dev = Store.DB().dev
    dev.selftest = {
        at = date("%Y-%m-%d %H:%M:%S"), version = ns.VERSION, build = select(4, GetBuildInfo()),
        passed = result.passed, failed = result.failed, total = result.total, failures = result.failures,
    }
    Env.Print(L.SELFTEST_RESULT:format(result.passed, result.failed))
    for _, f in ipairs(result.failures) do Env.Print("|cffff6b73" .. f.req .. "|r " .. f.name .. ": " .. f.err) end
end

local function printPrio(text)
    local id = Env.ParseItem(text)
    if not id then
        Env.Print(L.BAD_ITEM)
        return
    end
    local r = ns.Prio.ForItem(ns.View.State(), id, ns.View.Present(), Env.Now()) -- REQ-UI-31
    Env.Print(L.PRIO_FOR:format(ns.W.ItemLink(id)))
    if r.roll then Env.Print(L.NO_CANDIDATES) end
    for _, c in ipairs(r.candidates) do
        Env.Print(("%d  %s  (T%d %d%%, +%d, +%d)%s"):format(c.prio, c.player, c.tier, c.pct, c.received, c.penalty,
            c.tie and (" " .. L.TIE) or ""))
    end
end

-- Test mode for small groups (specs/test.md)
local function testCommand(rest)
    local sub, args = rest:match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()
    if sub == "" then -- REQ-TEST-01
        Store.SetTestMode(not Store.TestMode())
        Env.Print(Store.TestMode() and L.TEST_ON or L.TEST_OFF)
        return
    end
    local function fail(key) Env.Print(L[key]) end
    if sub == "drop" then -- REQ-TEST-05
        local item = Env.ParseItem(args)
        if not item then return fail("BAD_ITEM") end
        local ok, why = ns.GroupLoot.Simulate(item)
        if not ok then fail(why) end
    elseif sub == "loot" then -- REQ-TEST-06
        local items = {}
        for part in args:gmatch("|Hitem:%d+") do items[#items + 1] = tonumber(part:match("%d+")) end
        if #items == 0 then
            for id in args:gmatch("%d+") do items[#items + 1] = tonumber(id) end
        end
        local ok, why = ns.Loot.Simulate(items)
        if not ok then fail(why) end
    elseif sub == "reset" then -- REQ-TEST-07
        if Store.ResetTestLog() then Env.Print(L.TEST_RESET) else fail("TEST_ONLY") end
    else
        Env.Print(L.TEST_HELP)
    end
end

SLASH_TBDLOOT1 = "/tbd"
SLASH_TBDLOOT2 = "/tbdloot"
SlashCmdList.TBDLOOT = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" then
        ns.UI.Toggle()
    elseif cmd == "selftest" then
        selftest()
    elseif cmd == "sync" then
        ns.Sync.SendSummary()
        ns.Sync.Ping()
    elseif cmd == "prio" then
        printPrio(rest)
    elseif cmd == "bench" then -- REQ-RAID-17
        ns.UI.ToggleBench()
    elseif cmd == "scale" then -- REQ-UI-18: /tbd scale 80 (percent); no number resets to 100
        local pct = tonumber(rest) or 100
        ns.UI.SetScale(pct / 100)
        ns.UI.Show()
    elseif cmd == "test" then
        testCommand(rest)
    elseif cmd == "debug" then
        local dev = Store.DB().dev
        dev.debug = not dev.debug
        Env.Print(dev.debug and L.DEBUG_ON or L.DEBUG_OFF)
    else
        Env.Print(L.HELP)
    end
end

Env.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    Store.Init()
    local dev = Store.DB().dev
    dev.lastLoad = { at = date("%Y-%m-%d %H:%M:%S"), version = ns.VERSION, build = select(4, GetBuildInfo()), forever = Env.isForever }
    dev.api = Env.ProbeAPI()
end)

Env.On("PLAYER_LOGIN", function()
    Store.NoteCharacter()
    detectGuild()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
    ns.Sync.Start()
    ns.Raid.Init()
    Env.Print("v" .. ns.VERSION .. " " .. L.LOADED)
    if Store.TestMode() then Env.Print(ns.Theme.Color("warn", L.TEST_REMINDER)) end -- REQ-TEST-04
end)
Env.On("PLAYER_GUILD_UPDATE", detectGuild)
Env.On("GUILD_ROSTER_UPDATE", detectGuild)
