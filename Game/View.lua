-- What the main window shows (REQ-UI-31): the character's own roster or, view only, a saved roster that another
-- character of this account belongs to. Pages use View in place of Store: the same functions, but while viewing they
-- read the viewed log and nothing can be changed. Sync, raids and loot never look at the view; they use Store.
local _, ns = ...
local Env, Store = ns.Env, ns.Store

local View = {}
ns.View = View

local choice -- guild key picked with the header button, this session only
local cache = {} -- [guild key] = { log, state } of guilds other than the character's own; their logs don't change

local function saved(key)
    local g = Store.DB().guilds[key]
    if not (g and g.log and g.log.events and next(g.log.events)) then return nil end
    if not cache[key] then
        local log = ns.Log.New(g.log)
        cache[key] = { log = log, state = ns.Replay.Run(log:Sorted()) }
    end
    return cache[key]
end

-- The own character through whom a guild other than the current one can be viewed, or nil. That can be the current
-- character, if they are on that roster but in another guild now.
local function viewerOf(key)
    if Store.TestMode() or ns.Rules.IsTestKey(key) or key == Store.Guild() then return nil end
    local v = saved(key)
    if not (v and v.state.roster) then return nil end
    if ns.Query.IsInsider(v.state, Env.Me()) then return Env.Me() end
    return ns.SyncLogic.Viewer(v.state, Env.Me(), Store.DB().chars)
end

-- Everything the header button switches between: the own guild first, then the viewable ones by name.
function View.Options()
    local out = { Store.Guild() }
    for _, key in ipairs(ns.U.Keys(Store.DB().guilds)) do
        if viewerOf(key) then out[#out + 1] = key end
    end
    return out
end

-- A raid of my own roster needs the window: no other roster until it ends.
local function busy()
    return Store.Guild() ~= nil and Store.State().activeRaid ~= nil and Store.IsInsider()
end

-- Guild key and, while viewing, the own character whose roster it is.
local function current()
    local own = Store.Guild()
    if choice and choice ~= own and not busy() then
        local who = viewerOf(choice)
        if who then return choice, who end
    end
    if own then return own, Store.Viewer() end
    if not IsInGuild() then
        local first = View.Options()[1]
        if first then return first, viewerOf(first) end
    end
    return nil
end

function View.Guild() return (current()) end
function View.Viewing() return (select(2, current())) end

-- The next roster for the header button, or nil if there is nothing to switch to.
function View.Next()
    if busy() then return nil end
    local options, now = View.Options(), View.Guild()
    if #options < 2 then return nil end
    for i, key in ipairs(options) do
        if key == now then return options[i % #options + 1] end
    end
    return options[1]
end

function View.Select(key)
    choice = key
end

function View.Log()
    local key = current()
    if not key or key == Store.Guild() then return Store.Log() end
    return saved(key).log
end

function View.State()
    local key = current()
    if not key or key == Store.Guild() then return Store.State() end
    return saved(key).state
end

-- When the newest event was made: how old the shown data may be.
function View.AsOf()
    local log = View.Log()
    local sorted = log and log:Sorted()
    return sorted and #sorted > 0 and sorted[#sorted].t or nil
end

-- Whose list My BiS shows.
function View.Me() return View.Viewing() or Env.Me() end

-- The prio lookup compares the whole roster while viewing, else the group.
function View.Present()
    if View.Viewing() then return ns.Query.Raiders(View.State()) end
    return ns.Loot.Present()
end

function View.IsStaff(name) return not View.Viewing() and Store.IsStaff(name) end
function View.IsOwner(name) return not View.Viewing() and Store.IsOwner(name) end
function View.IsOutsider() return not View.Viewing() and Store.IsOutsider() end
function View.MayCreateRoster() return not View.Viewing() and Store.MayCreateRoster() end

function View.Author(...)
    if View.Viewing() then return nil, "view only" end
    return Store.Author(...)
end

setmetatable(View, { __index = function(_, k)
    if k == "ready" then return Store.ready and not View.Viewing() end
    return Store[k]
end })

Env.On("TBD_GUILD", function()
    choice = nil
    cache = {}
end)
