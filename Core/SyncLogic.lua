-- Pure sync decisions (specs/sync.md). The transport is in Comm/Sync.lua.
local _, ns = ...
local U = ns.U

local SyncLogic = {}
ns.SyncLogic = SyncLogic

SyncLogic.BATCH = 25

local function validSummary(remote)
    if type(remote) ~= "table" then return false end
    for a, s in pairs(remote) do
        if not U.IsName(a) or type(s) ~= "table" or not U.IsInt(s.n) or s.n < 0 or type(s.d) ~= "string" then return false end
    end
    return true
end
SyncLogic.ValidSummary = validSummary

-- What to request after a remote summary (REQ-SYNC-03, -04), and whether the remote lacks something we have (REQ-SYNC-06).
-- Returns { requests = { {a, f, u} }, behind = bool }
function SyncLogic.Plan(log, remote)
    local out = { requests = {}, behind = false }
    if not validSummary(remote) then return out end
    local mine = log:Summary()
    for _, a in ipairs(U.Keys(remote)) do
        local r = remote[a]
        local n, d = log:AuthorState(a)
        if r.n > n then
            out.requests[#out.requests + 1] = { a = a, f = n + 1, u = r.n }
        elseif r.n == n and n > 0 and r.d ~= d then
            out.requests[#out.requests + 1] = { a = a, f = 1, u = n }
            out.behind = true
        end
    end
    for a, s in pairs(mine) do
        local r = remote[a]
        if not r or r.n < s.n then out.behind = true end
    end
    return out
end

-- The events to send for a request, in batches (REQ-SYNC-05).
function SyncLogic.Answer(log, a, f, u)
    if not (U.IsName(a) and U.IsPosInt(f) and U.IsPosInt(u)) or u < f then return {} end
    if u - f > 2000 then u = f + 2000 end
    local evs = log:Range(a, f, u)
    local batches, cur = {}, {}
    for _, ev in ipairs(evs) do
        cur[#cur + 1] = ev
        if #cur >= SyncLogic.BATCH then
            batches[#batches + 1] = cur
            cur = {}
        end
    end
    if #cur > 0 then batches[#batches + 1] = cur end
    return batches
end

-- REQ-SYNC-12: answer requests and pings only between insiders.
function SyncLogic.Serves(S, me, sender)
    local Q = ns.Query
    return Q.IsInsider(S, me) and Q.IsInsider(S, sender)
end

-- REQ-SYNC-13: a roster exists and I am not an insider.
function SyncLogic.IsOutsider(S, me)
    return S.roster ~= nil and not ns.Query.IsInsider(S, me)
end

-- REQ-SYNC-14: never offer a new roster while others clearly have a log we can't get.
function SyncLogic.MayCreateRoster(S, logCount, outsiderMarker, remoteHasLog)
    if S.roster then return false end
    if logCount == 0 and (outsiderMarker or remoteHasLog) then return false end
    return true
end

-- REQ-SYNC-17: how the other online insiders compare with me.
-- peers: { [name] = { c, cnt, ver, at } } as last heard; mine: { c, cnt }.
-- opts: now, maxAge (seconds a peer counts as online after its last message), serves(name) -> bool,
-- online(name) -> true / false / nil (nil: not known, e.g. guild roster not loaded).
-- Returns { list = { { name, state, ver } } sorted by name, online = n, same = k };
-- state: "same", "behind" (they lack events I have), "ahead" (I lack theirs), "differs" (same count, other data).
function SyncLogic.PeerStatus(peers, mine, opts)
    local out = { list = {}, online = 0, same = 0 }
    for _, name in ipairs(U.Keys(peers or {})) do
        local p = peers[name]
        local fresh = type(p) == "table" and type(p.at) == "number" and opts.now - p.at <= opts.maxAge
        if fresh and opts.online and opts.online(name) == false then fresh = false end
        if fresh and opts.serves and not opts.serves(name) then fresh = false end
        if fresh and p.c ~= nil then
            local state
            if p.c == mine.c then
                state = "same"
            elseif type(p.cnt) == "number" and type(mine.cnt) == "number" and p.cnt ~= mine.cnt then
                state = p.cnt < mine.cnt and "behind" or "ahead"
            else
                state = "differs"
            end
            out.online = out.online + 1
            if state == "same" then out.same = out.same + 1 end
            out.list[#out.list + 1] = { name = name, state = state, ver = p.ver }
        end
    end
    return out
end

-- Store received events (REQ-SYNC-07). Returns counts by status.
function SyncLogic.Ingest(log, evs)
    local counts = { new = 0, dup = 0, fork = 0, tampered = 0, malformed = 0 }
    if type(evs) ~= "table" then return counts end
    for _, ev in ipairs(evs) do
        local status = log:Add(ev)
        counts[status] = counts[status] + 1
    end
    return counts
end
