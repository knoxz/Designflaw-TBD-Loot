-- Guild sync transport (specs/sync.md): AceComm on GUILD, AceSerializer + LibDeflate.
local _, ns = ...
local Env, Store, SL = ns.Env, ns.Store, ns.SyncLogic

local AceComm = LibStub("AceComm-3.0")
local AceSerializer = LibStub("AceSerializer-3.0")
local LibDeflate = LibStub("LibDeflate")

local PREFIX = "TBDLoot"
local Sync = { peers = {}, pending = {}, lastSummaryReply = 0, lastHeal = 0, pingId = nil }
ns.Sync = Sync

local comm = {}
AceComm:Embed(comm)

local function encode(msg)
    local s = AceSerializer:Serialize(msg)
    return LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(s))
end

local function decode(payload)
    local compressed = LibDeflate:DecodeForWoWAddonChannel(payload)
    if not compressed then return nil end
    local s = LibDeflate:DecompressDeflate(compressed)
    if not s then return nil end
    local ok, msg = AceSerializer:Deserialize(s)
    if not ok or type(msg) ~= "table" then return nil end
    return msg
end

Sync.Encode, Sync.Decode = encode, decode

local function send(msg, prio)
    local guild = Store.Guild()
    if not guild or not IsInGuild() then return end
    msg.g = guild
    msg.v = msg.v or ns.PROTOCOL
    local payload = encode(msg)
    Env.WhenChatFree(function() -- REQ-SYNC-21
        comm:SendCommMessage(PREFIX, payload, "GUILD", nil, prio or "NORMAL", function(_, sent, total)
            if sent == total then Env.Debug("sent " .. msg.t .. " (" .. total .. " bytes)") end
        end)
    end)
end

-- REQ-SYNC-20: requested events this client still waits for.
function Sync.Waiting()
    local log = Store.Log()
    if not log then return 0 end
    return (SL.UpdatePending(Sync.pending, log, GetTime()))
end

-- REQ-SYNC-01
function Sync.Broadcast(evs)
    send({ t = "E", evs = evs }, "ALERT")
end

function Sync.SendSummary()
    local log = Store.Log()
    if not log then return end
    local c, cnt = log:Checksum()
    Sync.replyToken = nil -- a scheduled answer is covered by this summary (REQ-SYNC-06)
    send({ t = "S", sum = log:Summary(), c = c, cnt = cnt, ver = ns.VERSION, w = Sync.Waiting() })
    Sync.announced = c
    Sync.coveredAt = GetTime()
    Sync.summarySentAt = Sync.summarySentAt or GetTime()
end

-- REQ-SYNC-08: every online insider answers with its state; replies land in Sync.peers.
function Sync.Ping()
    local log = Store.Log()
    if not log then return end
    Sync.pingId = tostring(Env.Now()) .. math.random(1000, 9999)
    send({ t = "P", id = Sync.pingId })
    Env.Fire("TBD_SYNC")
end

local function notePeer(sender, msg)
    Sync.peers[sender] = SL.NotePeer(Sync.peers[sender], msg, Env.Now()) -- REQ-SYNC-19
    Env.Fire("TBD_SYNC")
end

-- REQ-LOG-18: a peer with the same data for my stream proves that I can go on writing in it.
local function confirmStream(msg)
    local stream = Store.MyStream()
    if stream and SL.ConfirmsStream(Store.Log(), stream, msg.c, msg.sum) then Store.ConfirmStream() end
end

-- REQ-SYNC-18: after the local log changed, tell the others the new state (coalesced, a few seconds later),
-- so their sync status stays right without a full summary.
local announcePending = false
local function announce()
    announcePending = false
    local log = Store.Log()
    if not log then return end
    local c, cnt = log:Checksum()
    if c == Sync.announced then return end
    Sync.announced = c
    send({ t = "H", c = c, cnt = cnt, ver = ns.VERSION, w = Sync.Waiting() })
end

Env.On("TBD_STATE", function()
    if announcePending or not Store.Log() or not Sync.started then return end
    announcePending = true
    C_Timer.After(3 + math.random() * 4, announce)
end)

-- REQ-SYNC-18: a peer that still differs a while after its state arrived gets our summary, so the side that
-- lacks events requests them (at most every 10 s); not while it is catching up, not if someone answered already.
local function healLater(sender)
    local before, asked = Sync.peers[sender], GetTime()
    C_Timer.After(8, function()
        local log = Store.Log()
        if Store.Viewer() then return end -- REQ-SYNC-23: the others may not serve me, so asking again is no use
        if not log or (Sync.coveredAt or 0) > asked or GetTime() - Sync.lastHeal < 10 then return end
        if not SL.ShouldHeal(before, Sync.peers[sender], (log:Checksum())) then return end
        Sync.lastHeal = GetTime()
        Sync.SendSummary()
    end)
end

-- REQ-SYNC-20: a request without progress is dropped; ask again with our own summary so the others answer.
C_Timer.NewTicker(5, function()
    local log = Store.Log()
    if not log or not next(Sync.pending) then return end
    local _, lost = SL.UpdatePending(Sync.pending, log, GetTime())
    if lost > 0 and not Store.Viewer() and GetTime() - Sync.lastHeal >= 10 then
        Env.Debug("sync request without progress, asking again")
        Sync.lastHeal = GetTime()
        Sync.SendSummary()
    end
    Env.Fire("TBD_SYNC")
end)

local handlers = {}

handlers.E = function(msg, sender)
    local counts = Store.Ingest(msg.evs)
    if counts and (counts.new > 0 or next(Sync.pending)) then
        Env.Debug(("got E from %s: %d new, %d known"):format(sender, counts.new, counts.dup))
    end
    if next(Sync.pending) then
        SL.UpdatePending(Sync.pending, Store.Log(), GetTime())
        if not next(Sync.pending) then Store.SetReady() end -- REQ-LOG-15: everything requested has arrived
    end
end

handlers.S = function(msg, sender)
    local log = Store.Log()
    if SL.ValidSummary(msg.sum) then -- REQ-SYNC-14: someone has a log
        for _, s in pairs(msg.sum) do
            if s.n > 0 then Store.remoteHasLog = true end
        end
    end
    local plan = SL.Plan(log, msg.sum)
    local requests = SL.FilterRequests(Sync.pending, log, plan.requests, GetTime()) -- REQ-SYNC-20
    Env.Debug(("got S from %s: %s events, I request %d of %d ranges%s"):format(sender, tostring(msg.cnt),
        #requests, #plan.requests, plan.behind and ", it lacks some of mine" or ""))
    for _, r in ipairs(requests) do -- REQ-SYNC-03, -04
        send({ t = "R", to = sender, a = r.a, f = r.f, u = r.u })
    end
    local c = log:Checksum()
    if msg.c == c then Sync.replyToken = nil; Sync.coveredAt = GetTime() end -- someone answered for us
    if plan.behind and GetTime() - Sync.lastSummaryReply > 10 then -- REQ-SYNC-06
        Sync.lastSummaryReply = GetTime()
        local token = {}
        Sync.replyToken = token
        C_Timer.After(1 + math.random() * 3, function()
            if Sync.replyToken == token then Sync.SendSummary() end
        end)
    end
    if #plan.requests == 0 and not next(Sync.pending) then Store.SetReady() end -- REQ-LOG-15
    confirmStream(msg)
    notePeer(sender, msg)
    if msg.c == c then Store.SetReady() end
    if #requests > 0 then Env.Fire("TBD_SYNC") end
end

handlers.H = function(msg, sender) -- REQ-SYNC-18
    Env.Debug(("got H from %s: %s events"):format(sender, tostring(msg.cnt)))
    confirmStream(msg)
    notePeer(sender, msg)
    if msg.c ~= (Store.Log():Checksum()) then healLater(sender) end
end

-- REQ-SYNC-12: serve only between insiders.
local function serves(sender)
    return SL.Serves(Store.State(), Env.Me(), sender)
end

handlers.R = function(msg, sender) -- REQ-SYNC-05: only the addressed target answers
    if Env.Normalize(msg.to) ~= Env.Me() then
        Env.Debug(("R from %s to %s (not me): %s %s-%s"):format(sender, tostring(msg.to), tostring(msg.a), tostring(msg.f), tostring(msg.u)))
        return
    end
    if not SL.Serves(Store.State(), Store.Viewer() or Env.Me(), sender) then -- REQ-SYNC-23: a viewer serves insiders
        Env.Debug("request from " .. tostring(sender) .. " ignored: not on the roster")
        return
    end
    local batches = SL.Answer(Store.Log(), msg.a, msg.f, msg.u)
    local n = 0
    for _, batch in ipairs(batches) do
        n = n + #batch
        send({ t = "E", evs = batch, to = sender }, "BULK")
    end
    Env.Debug(("R from %s: %s %s-%s, answering %d events"):format(sender, tostring(msg.a), tostring(msg.f), tostring(msg.u), n))
end

handlers.P = function(msg, sender)
    if not serves(sender) then return end
    local c, cnt = Store.Log():Checksum()
    C_Timer.After(math.random() * 2, function()
        send({ t = "C", id = msg.id, c = c, cnt = cnt, ver = ns.VERSION, w = Sync.Waiting() })
    end)
end

handlers.C = function(msg, sender) -- REQ-SYNC-18: any ping reply counts, whoever pinged
    if not serves(sender) then return end
    Env.Debug(("got C from %s: %s events"):format(sender, tostring(msg.cnt)))
    confirmStream(msg)
    notePeer(sender, msg)
    if msg.c ~= (Store.Log():Checksum()) then healLater(sender) end
end

-- REQ-SYNC-22: a client on protocol 1 can't read our messages. Take its events, fetch the ones we lack, and show it as
-- outdated; no healing, it couldn't follow.
local function fromOld(msg, sender)
    if msg.t == "E" then return handlers.E(msg, sender) end
    if msg.t == "S" and SL.ValidSummary(msg.sum) then
        for _, s in pairs(msg.sum) do
            if s.n > 0 then Store.remoteHasLog = true end -- REQ-SYNC-14
        end
        local log = Store.Log()
        for _, r in ipairs(SL.FilterRequests(Sync.pending, log, SL.PlanOld(log, msg.sum), GetTime())) do
            send({ t = "R", v = 1, to = sender, a = r.a, f = r.f, u = r.u })
        end
    end
    if msg.c ~= nil then notePeer(sender, msg) end
end

local function onComm(prefix, payload, channel, senderRaw)
    if prefix ~= PREFIX or channel ~= "GUILD" then return end
    local sender = Env.Normalize(senderRaw)
    if not sender or sender == Env.Me() then return end
    local msg = decode(payload)
    if not msg then
        Env.Debug("undecodable message from " .. tostring(sender))
        return
    end
    if msg.g ~= Store.Guild() or type(msg.v) ~= "number" or msg.v > ns.PROTOCOL then -- REQ-SYNC-10
        if msg.t ~= "E" then Env.Debug(("ignored %s from %s: log %s, protocol %s"):format(tostring(msg.t), sender, tostring(msg.g), tostring(msg.v))) end
        return
    end
    local h = handlers[msg.t]
    if not h or not Store.Log() then return end
    if msg.v < 2 then return fromOld(msg, sender) end
    h(msg, sender)
end
Sync.Receive = onComm

-- REQ-LOG-15: without an answer authoring starts after 20 s; while requested events still arrive, up to 40 s later.
local function readyFallback(tries)
    if tries > 0 and Sync.Waiting() > 0 then
        return C_Timer.After(5, function() readyFallback(tries - 1) end)
    end
    Store.SetReady()
end

function Sync.Start()
    Sync.started = true
    comm:RegisterComm(PREFIX, onComm)
    -- REQ-SYNC-02
    C_Timer.After(10, function()
        Sync.SendSummary()
        Sync.Ping() -- everyone answers, so a peer with the same data confirms my stream (REQ-LOG-18)
    end)
    C_Timer.After(20, function() readyFallback(8) end)
    C_Timer.NewTicker(300, Sync.SendSummary)
end

-- REQ-SYNC-17: how the other online insiders compare with this client; nil without a log.
-- A peer counts as online for 11 minutes after its last message (summaries come every 5).
Sync.PEER_MAX_AGE = 660
function Sync.Status()
    local log = Store.Log()
    if not log then return nil end
    local c, cnt = log:Checksum()
    local st = SL.PeerStatus(Sync.peers, { c = c, cnt = cnt }, {
        now = Env.Now(), maxAge = Sync.PEER_MAX_AGE, online = Env.GuildOnline, serves = serves,
    })
    st.cnt, st.wait = cnt, Sync.Waiting() -- REQ-SYNC-19
    return st
end
