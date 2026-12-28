-- SavedVariables, the guild's log, the replayed state and authoring of local events.
-- TBDLootDB = { version, guilds = { [guild] = { log = {events, forks, tampered}, runtime = { seq, outsider, streams = { [author] = token } } } }, dev = {...}, ui = {...}, classes = { [name] = "DRUID" }, chars = { [name] = time last played } }
local _, ns = ...
local Env = ns.Env

-- streamSafe: [log key] = my stream in that log can be continued; resumed: this session began with a /reload (REQ-LOG-18)
local Store = { ready = false, remoteHasLog = false, streamSafe = {}, resumed = false }
ns.Store = Store

local db, guildDB, log, state, guild, realGuild

function Store.Init()
    _G.TBDLootDB = _G.TBDLootDB or {}
    db = _G.TBDLootDB
    db.version = 1
    db.guilds = db.guilds or {}
    db.dev = db.dev or {}
    db.ui = db.ui or {}
    db.classes = db.classes or {} -- REQ-UI-19: name -> class file, account-wide, not synced
    ns.Env.UseClassCache(db.classes)
    db.chars = db.chars or {} -- REQ-SYNC-23: this account's characters, not synced
    for _, g in pairs(db.guilds) do -- whoever wrote events here is one of them
        for name in pairs(g.runtime and g.runtime.streams or {}) do db.chars[name] = db.chars[name] or 0 end
    end
end

function Store.NoteCharacter()
    local me = Env.Me()
    if db and me then db.chars[me] = Env.Now() end
end

function Store.DB() return db end
function Store.Guild() return guild end -- the log's key: the guild name, or "<guild> [Test]" in test mode
function Store.RealGuild() return realGuild end
function Store.Log() return log end

-- REQ-TEST-01
function Store.TestMode() return db ~= nil and db.test == true end

-- Called when the guild name is known (it can arrive late after login).
function Store.SelectGuild(name)
    if not name then return end
    realGuild = name
    if Store.TestMode() then name = ns.Rules.TestKey(name) end
    if name == guild then return end
    guild = name
    db.guilds[name] = db.guilds[name] or {}
    guildDB = db.guilds[name]
    guildDB.log = guildDB.log or {}
    guildDB.runtime = guildDB.runtime or {}
    log = ns.Log.New(guildDB.log)
    state = nil
    Env.Debug("guild " .. name .. ": " .. log:Count() .. " events")
    Env.Fire("TBD_GUILD")
    Store.Changed()
end

function Store.Runtime()
    return guildDB and guildDB.runtime
end

-- Replayed state, cached until the log changes.
function Store.State()
    if not log then return ns.Replay.Fresh() end
    if not state then state = ns.Replay.Run(log:Sorted()) end
    return state
end

local pending = false
function Store.Changed()
    state = nil
    if pending then return end
    pending = true
    C_Timer.After(0.2, function()
        pending = false
        Env.Fire("TBD_STATE")
    end)
end

-- REQ-TEST-02: the roster belongs to the real guild; in test mode it starts with test settings.
function Store.CreateRoster()
    if not realGuild then return nil end
    local settings = Store.TestMode() and ns.Rules.TEST_SETTINGS or nil
    return Store.Author("ROSTER_CREATE", { guild = realGuild, settings = settings })
end

-- REQ-TEST-01: switch logs; authoring waits for a sync round on the other log (REQ-LOG-15).
function Store.SetTestMode(on)
    db.test = on and true or nil
    Store.ready, Store.remoteHasLog = false, false
    if realGuild then Store.SelectGuild(realGuild) end
    if ns.Sync then
        ns.Sync.peers, ns.Sync.pending = {}, {}
        C_Timer.After(1, ns.Sync.SendSummary)
    end
    C_Timer.After(10, Store.SetReady)
    Env.Fire("TBD_STATE")
end

-- REQ-TEST-07: empty this client's test log.
function Store.ResetTestLog()
    if not Store.TestMode() or not guild then return false end
    db.guilds[guild] = nil
    Store.streamSafe[guild] = nil
    local name = realGuild
    guild = nil
    Store.SelectGuild(name)
    return true
end

-- Events received from others.
function Store.Ingest(evs)
    if not log then return nil end
    local counts = ns.SyncLogic.Ingest(log, evs)
    if counts.new + counts.fork > 0 then Store.Changed() end
    if counts.tampered + counts.malformed > 0 then
        Env.Debug(("rejected %d tampered, %d malformed events"):format(counts.tampered, counts.malformed))
    end
    return counts
end

-- REQ-LOG-15: no authoring before the first sync round.
function Store.SetReady()
    if Store.ready then return end
    Store.ready = true
    Env.Debug("sync ready, authoring allowed")
    Env.Fire("TBD_STATE")
end

------------------------------------------------------------------------
-- My stream: this installation's own event numbers (REQ-LOG-17, -18)
------------------------------------------------------------------------
local function streams()
    guildDB.runtime.streams = guildDB.runtime.streams or {}
    return guildDB.runtime.streams
end

-- The key of the stream I would continue, or nil.
function Store.MyStream()
    local me = Env.Me()
    local token = guildDB and me and streams()[me]
    return token and ns.Log.StreamKey(me, token) or nil
end

function Store.ConfirmStream()
    if guild then Store.streamSafe[guild] = true end
end

-- /reload saves everything, so the stream just goes on. After a login the saved data may be older than what others
-- have (crash, copied or restored WTF folder).
Env.On("PLAYER_ENTERING_WORLD", function(_, _, isReload)
    if isReload == true then Store.resumed = true end
end)

local function myToken(me)
    local token = log:PickStream(streams(), me, Store.resumed or Store.streamSafe[guild] == true, Env.Now())
    Store.ConfirmStream() -- from here on only this session writes in it
    return token
end

-- Create a local event, broadcast it, refresh. Returns the event or nil, reason.
function Store.Author(kind, data)
    if not log then return nil, "no guild" end
    if not Store.ready then return nil, "not synced" end
    local me = Env.Me()
    if not me then return nil, "no name" end
    if kind == "ROSTER_CREATE" then
        if not Store.MayCreateRoster() then return nil, "roster exists" end -- REQ-SYNC-14
    elseif Store.IsOutsider() then
        return nil, "not on roster" -- REQ-SYNC-13: outsiders author nothing
    end
    local ev = log:Create(me, kind, data or {}, Env.Now(), myToken(me))
    Env.Debug("authored " .. kind .. " " .. ns.Log.IdOf(ev))
    Store.Changed()
    if ns.Sync then
        ns.Sync.Broadcast({ ev })
        if kind == "MEMBER_ADD" then ns.Sync.SendSummary() end -- REQ-SYNC-15
    end
    local verdict = Store.State().verdicts[ns.Log.IdOf(ev)]
    if verdict and not verdict.ok then
        Env.Print(kind .. ": " .. ns.L.DENIED .. " (" .. tostring(verdict.reason) .. ")")
    end
    return ev
end

-- Convenience views
function Store.IsStaff(name) return ns.Query.IsStaff(Store.State(), name or Env.Me()) end
function Store.IsOwner(name) return ns.Query.IsOwner(Store.State(), name or Env.Me()) end
function Store.IsMember(name) return ns.Query.IsMember(Store.State(), name or Env.Me()) end
function Store.IsInsider(name) return ns.Query.IsInsider(Store.State(), name or Env.Me()) end

-- REQ-SYNC-13
function Store.IsOutsider()
    return ns.SyncLogic.IsOutsider(Store.State(), Env.Me())
end

-- REQ-SYNC-23: the own character through whom this outsider may view the roster, or nil.
function Store.Viewer()
    return ns.SyncLogic.Viewer(Store.State(), Env.Me(), db and db.chars)
end

-- REQ-SYNC-14
function Store.MayCreateRoster()
    if not log then return false end
    return ns.SyncLogic.MayCreateRoster(Store.State(), log:Count(), guildDB.runtime.outsider == true, Store.remoteHasLog)
end

-- REQ-SYNC-13: once inside, forget the outsider marker.
Env.On("TBD_STATE", function()
    if guildDB and guildDB.runtime.outsider and Store.State().roster and Store.IsInsider() then
        guildDB.runtime.outsider = nil
    end
end)

-- REQ-SYNC-13: an outsider keeps no roster data in SavedVariables (written right after PLAYER_LOGOUT), unless another
-- character of the account is an insider: the saved data is theirs too (REQ-SYNC-23).
Env.On("PLAYER_LOGOUT", function()
    Store.NoteCharacter()
    if not (guildDB and log) or not Store.IsOutsider() or Store.Viewer() then return end
    wipe(guildDB.log)
    guildDB.runtime.streams = nil -- its numbers are gone with the log (REQ-LOG-18)
    guildDB.runtime.outsider = true
end)
