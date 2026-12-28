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

-- REQ-SYNC-22: what to fetch from a client on protocol 1. It knows only streams without a token, and its digests
-- ignore counters used twice, so only a higher counter says that something is missing.
function SyncLogic.PlanOld(log, remote)
    local out = {}
    for _, r in ipairs(SyncLogic.Plan(log, remote).requests) do
        if r.u > (log:AuthorState(r.a)) then out[#out + 1] = r end
    end
    return out
end

-- REQ-LOG-18: does a peer's message prove that my stream has no events I lack? c: its checksum, sum: its summary.
function SyncLogic.ConfirmsStream(log, stream, c, sum)
    if c == (log:Checksum()) then return true end
    local r = validSummary(sum) and sum[stream]
    if not r or r.n == 0 then return false end
    local n, d = log:AuthorState(stream)
    return r.n == n and r.d == d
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

-- REQ-SYNC-23: the character of this account through whom an outsider may view the roster: another own character who is
-- an insider, members before staff without a list, then the one played last, then by name. nil: nobody, or no outsider.
-- chars: { [name] = time last played }
function SyncLogic.Viewer(S, me, chars)
    if not SyncLogic.IsOutsider(S, me) then return nil end
    local best, bestMember
    for _, name in ipairs(ns.U.Keys(chars or {})) do
        if name ~= me and ns.Query.IsInsider(S, name) then
            local member = ns.Query.IsMember(S, name) and true or false
            if not best or (member and not bestMember) or (member == bestMember and chars[name] > chars[best]) then
                best, bestMember = name, member
            end
        end
    end
    return best
end

-- REQ-SYNC-14: never offer a new roster while others clearly have a log we can't get.
function SyncLogic.MayCreateRoster(S, logCount, outsiderMarker, remoteHasLog)
    if S.roster then return false end
    if logCount == 0 and (outsiderMarker or remoteHasLog) then return false end
    return true
end

-- REQ-SYNC-20: requests in flight. pending: { [author] = { u = up to, n = author's counter at the last progress,
-- at = time of the last progress } }. A request that made no progress for STALL seconds counts as lost.
SyncLogic.STALL = 20

-- Drop finished and lost requests, note progress. Returns the number of events still expected and
-- the number of requests dropped as lost.
function SyncLogic.UpdatePending(pending, log, now)
    local left, lost = 0, 0
    for _, a in ipairs(U.Keys(pending)) do
        local p = pending[a]
        local n = log:AuthorState(a)
        if n >= p.u then
            pending[a] = nil
        else
            if n > p.n then p.n, p.at = n, now end
            if now - p.at >= SyncLogic.STALL then
                pending[a] = nil
                lost = lost + 1
            else
                left = left + (p.u - n)
            end
        end
    end
    return left, lost
end

-- The requests of a plan that are not already in flight; records the ones returned as in flight.
function SyncLogic.FilterRequests(pending, log, requests, now)
    SyncLogic.UpdatePending(pending, log, now)
    local out = {}
    for _, r in ipairs(requests) do
        local p = pending[r.a]
        if not (p and p.u >= r.u) then
            out[#out + 1] = r
            local n = log:AuthorState(r.a)
            if r.u > n then pending[r.a] = { u = math.max(r.u, p and p.u or 0), n = n, at = now } end
        end
    end
    return out
end

-- REQ-SYNC-17, -19: how the other online insiders compare with me.
-- peers: { [name] = { c, cnt, ver, at, w, movedAt } } as last heard; mine: { c, cnt }.
-- opts: now, maxAge (seconds a peer counts as online after its last message), serves(name) -> bool,
-- online(name) -> true / false / nil (nil: not known, e.g. guild roster not loaded).
-- Returns { list = { { name, state, ver, cnt, diff, wait, heard, still, receiving } } sorted by name, online = n, same = k };
-- state: "same", "old" (addon too old to sync), "behind" (they lack events I have), "ahead" (I lack theirs), "differs" (same count, other data).
-- diff = their count - mine; wait = requested events they still wait for; heard = seconds since their last message;
-- still = seconds their count has not moved; receiving = they wait for events and their count moved lately.
function SyncLogic.PeerStatus(peers, mine, opts)
    local out = { list = {}, online = 0, same = 0 }
    for _, name in ipairs(U.Keys(peers or {})) do
        local p = peers[name]
        local fresh = type(p) == "table" and type(p.at) == "number" and opts.now - p.at <= opts.maxAge
        if fresh and opts.online and opts.online(name) == false then fresh = false end
        if fresh and opts.serves and not opts.serves(name) then fresh = false end
        if fresh and p.c ~= nil then
            local state
            local counted = type(p.cnt) == "number" and type(mine.cnt) == "number"
            if p.old then
                state = "old" -- REQ-SYNC-22: it can't follow until it updates
            elseif p.c == mine.c then
                state = "same"
            elseif counted and p.cnt ~= mine.cnt then
                state = p.cnt < mine.cnt and "behind" or "ahead"
            else
                state = "differs"
            end
            out.online = out.online + 1
            if state == "same" then out.same = out.same + 1 end
            local wait = type(p.w) == "number" and p.w > 0 and p.w or 0
            local still = opts.now - (type(p.movedAt) == "number" and p.movedAt or p.at)
            out.list[#out.list + 1] = {
                name = name, state = state, ver = p.ver,
                cnt = counted and p.cnt or nil, diff = counted and (p.cnt - mine.cnt) or nil,
                wait = wait, heard = opts.now - p.at, still = still,
                receiving = state ~= "same" and state ~= "old" and wait > 0 and still < SyncLogic.STALL,
            }
        end
    end
    return out
end

-- REQ-SYNC-19: a peer's entry after a new message: keeps the time its count last moved.
function SyncLogic.NotePeer(old, msg, now)
    local moved = not old or old.cnt ~= msg.cnt
    return {
        c = msg.c, cnt = msg.cnt, w = msg.w, at = now,
        ver = msg.ver or (old and old.ver), old = type(msg.v) == "number" and msg.v < 2 or nil,
        movedAt = moved and now or old.movedAt or old.at,
    }
end

-- REQ-SYNC-18: answer a differing peer with a summary? Not while it is visibly catching up.
-- before: the peer's entry when the answer was scheduled; now: its entry at answer time; myC: my checksum.
function SyncLogic.ShouldHeal(before, now, myC)
    if not now or now.c == myC then return false end
    local catchingUp = before and now.cnt ~= before.cnt and type(now.w) == "number" and now.w > 0
    return not catchingUp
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
