-- Append-only event log with Lamport order, hash chains and a store for counters used twice (REQ-LOG-*).
-- Every installation numbers its events in its own stream (REQ-LOG-17). A stream key is "First Last~<token>", or just
-- "First Last" for events from before 1.6; functions that take a stream accept that key.
-- store (SavedVariables table): { events = { [id] = ev }, forks = { [id] = { [h] = ev } }, tampered = n }
local _, ns = ...
local U = ns.U

local Log = {}
Log.__index = Log
ns.Log = Log

local concat, sort = table.concat, table.sort

function Log.Id(stream, n)
    return stream .. "#" .. n
end

function Log.StreamKey(author, token)
    return token and (author .. "~" .. token) or author
end

function Log.StreamOf(ev) return Log.StreamKey(ev.a, ev.s) end
function Log.IdOf(ev) return Log.Id(Log.StreamOf(ev), ev.n) end

-- The id of every event in a list. Events that share a counter (REQ-LOG-08) all count: the lowest hash has the
-- plain id, the others get their hash appended.
function Log.Ids(list)
    local lowest, ids = {}, {}
    for _, ev in ipairs(list) do
        local id = Log.IdOf(ev)
        if not lowest[id] or ev.h < lowest[id].h then lowest[id] = ev end
    end
    for _, ev in ipairs(list) do
        local id = Log.IdOf(ev)
        ids[ev] = lowest[id] == ev and id or (id .. "~" .. ev.h)
    end
    return ids
end

-- Hash over the event's content fields (REQ-LOG-05).
function Log.HashOf(ev)
    return ns.Hash(ns.Codec.Encode({ a = ev.a, s = ev.s, n = ev.n, l = ev.l, t = ev.t, p = ev.p, k = ev.k, d = ev.d }))
end

-- Envelope check: can the event be stored at all? "~" and "#" separate the parts of an id.
function Log.WellFormed(ev)
    return type(ev) == "table" and U.IsName(ev.a) and not ev.a:find("[~#]")
        and (ev.s == nil or (type(ev.s) == "string" and #ev.s <= 16 and ev.s:match("^%x+$") ~= nil)) and U.IsPosInt(ev.n) and U.IsPosInt(ev.l)
        and U.IsInt(ev.t) and type(ev.p) == "string" and type(ev.k) == "string" and #ev.k <= 32
        and type(ev.d) == "table" and type(ev.h) == "string"
end

function Log.New(store)
    store.events = store.events or {}
    store.forks = store.forks or {}
    store.tampered = store.tampered or 0
    local self = setmetatable({ store = store, maxN = {}, lamport = 0 }, Log)
    for _, ev in pairs(store.events) do self:_track(ev) end
    for _, variants in pairs(store.forks) do
        for _, ev in pairs(variants) do self:_track(ev) end
    end
    return self
end

function Log:_track(ev)
    local stream = Log.StreamOf(ev)
    if (self.maxN[stream] or 0) < ev.n then self.maxN[stream] = ev.n end
    if self.lamport < ev.l then self.lamport = ev.l end -- REQ-LOG-03
    self.sorted = nil
    self.checksum = nil
    self.digests = nil
end

function Log:Get(id) return self.store.events[id] end
function Log:MaxCounter(stream) return self.maxN[stream] or 0 end

-- Store an event. Returns "new", "dup", "fork", "tampered" or "malformed".
function Log:Add(ev)
    if not Log.WellFormed(ev) then return "malformed" end
    local copy = U.CopyData(ev)
    if not copy or Log.HashOf(copy) ~= copy.h then -- REQ-LOG-06
        self.store.tampered = self.store.tampered + 1
        return "tampered"
    end
    ev = copy
    local id = Log.IdOf(ev)
    local events, forks = self.store.events, self.store.forks
    local existing = events[id]
    if not existing then
        events[id] = ev
        self:_track(ev)
        return "new"
    end
    if existing.h == ev.h then return "dup" end -- REQ-LOG-09
    -- REQ-LOG-08: keep every variant
    local variants = forks[id]
    if not variants then
        variants = { [existing.h] = existing }
        forks[id] = variants
    end
    if variants[ev.h] then return "dup" end
    variants[ev.h] = ev
    if ev.h < existing.h then events[id] = ev end
    self:_track(ev)
    return "fork"
end

-- REQ-LOG-18: the stream token to write with. streams: { [author] = token } from this installation's saved data;
-- safe: nobody can have later events of that stream. Otherwise a new stream starts, named after the time.
function Log:PickStream(streams, author, safe, now)
    local token = streams[author]
    if token and safe then return token end
    repeat
        token = ("%x"):format(now)
        now = now + 1
    until self:MaxCounter(Log.StreamKey(author, token)) == 0
    streams[author] = token
    return token
end

-- Create, store and return a new local event (REQ-LOG-02) in the author's stream with this token.
function Log:Create(author, kind, data, t, token)
    local stream = Log.StreamKey(author, token)
    local n = self:MaxCounter(stream) + 1
    local prev = self.store.events[Log.Id(stream, n - 1)]
    local ev = { a = author, s = token, n = n, l = self.lamport + 1, t = t, p = prev and prev.h or "", k = kind, d = U.CopyData(data or {}) or {} }
    ev.h = Log.HashOf(ev)
    local status = self:Add(ev)
    return self.store.events[Log.Id(stream, n)], status
end

local function before(x, y)
    if x.l ~= y.l then return x.l < y.l end
    if x.a ~= y.a then return x.a < y.a end
    if x.s ~= y.s then return (x.s or "") < (y.s or "") end
    if x.n ~= y.n then return x.n < y.n end
    return x.h < y.h
end
Log.Before = before

-- All events in global order (l, a, s, n, h) (REQ-LOG-04), every event of a counter used twice included (REQ-LOG-08).
function Log:Sorted()
    if not self.sorted then
        local list = {}
        local forks = self.store.forks
        for id, ev in pairs(self.store.events) do
            if forks[id] then
                for _, variant in pairs(forks[id]) do list[#list + 1] = variant end
            else
                list[#list + 1] = ev
            end
        end
        sort(list, before)
        self.sorted = list
    end
    return self.sorted
end

function Log:Count() return #self:Sorted() end

-- REQ-LOG-13
function Log:Checksum()
    local list = self:Sorted()
    if not self.checksum then -- cleared with the sorted list whenever an event is added
        local hs = {}
        for i = 1, #list do hs[i] = list[i].h end
        self.checksum = ns.Hash(concat(hs))
    end
    return self.checksum, #list
end

-- Highest contiguous counter of a stream and the digest of its events 1..n.
function Log:AuthorState(a)
    self.digests = self.digests or {}
    local cached = self.digests[a]
    if cached then return cached.n, cached.d end
    local events = self.store.events
    local hs, n = {}, 0
    while events[Log.Id(a, n + 1)] do
        n = n + 1
        local id = Log.Id(a, n)
        local variants = self.store.forks[id]
        hs[n] = variants and concat(U.Keys(variants)) or events[id].h
    end
    local d = ns.Hash(concat(hs))
    self.digests[a] = { n = n, d = d }
    return n, d
end

function Log:Streams()
    return U.Keys(self.maxN)
end

-- { [stream] = { n = contiguous, d = digest } }
function Log:Summary()
    local sum = {}
    for _, a in ipairs(self:Streams()) do
        local n, d = self:AuthorState(a)
        if n > 0 then sum[a] = { n = n, d = d } end
    end
    return sum
end

-- Events f..u of a stream, every variant included (REQ-SYNC-05).
function Log:Range(a, f, u)
    local out = {}
    local events, forks = self.store.events, self.store.forks
    for i = f, u do
        local id = Log.Id(a, i)
        if forks[id] then
            for _, h in ipairs(U.Keys(forks[id])) do out[#out + 1] = forks[id][h] end
        elseif events[id] then
            out[#out + 1] = events[id]
        end
    end
    return out
end

-- Counters used twice ("fork"), chain breaks and gaps, for the audit log (REQ-LOG-07, -08).
function Log:Issues()
    local issues = {}
    local events, forks = self.store.events, self.store.forks
    for _, id in ipairs(U.Keys(forks)) do
        issues[#issues + 1] = { kind = "fork", id = id }
    end
    local ids = Log.Ids(self:Sorted())
    for _, ev in ipairs(self:Sorted()) do
        if ev.n == 1 then
            if ev.p ~= "" then issues[#issues + 1] = { kind = "chain", id = ids[ev] } end
        else
            local prevId = Log.Id(Log.StreamOf(ev), ev.n - 1)
            local prev = events[prevId]
            if prev then
                local ok = prev.h == ev.p or (forks[prevId] and forks[prevId][ev.p])
                if not ok then issues[#issues + 1] = { kind = "chain", id = ids[ev] } end
            else
                issues[#issues + 1] = { kind = "gap", id = prevId }
            end
        end
    end
    return issues, self.store.tampered
end
