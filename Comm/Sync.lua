-- Guild sync transport (specs/sync.md): AceComm on GUILD, AceSerializer + LibDeflate.
local _, ns = ...
local Env, Store, SL = ns.Env, ns.Store, ns.SyncLogic

local AceComm = LibStub("AceComm-3.0")
local AceSerializer = LibStub("AceSerializer-3.0")
local LibDeflate = LibStub("LibDeflate")

local PREFIX = "TBDLoot"
local Sync = { peers = {}, lastSummaryReply = 0, pingId = nil }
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
    msg.v = ns.PROTOCOL
    comm:SendCommMessage(PREFIX, encode(msg), "GUILD", nil, prio or "NORMAL", function(_, sent, total)
        if sent == total then Env.Debug("sent " .. msg.t .. " (" .. total .. " bytes)") end
    end)
end

-- REQ-SYNC-01
function Sync.Broadcast(evs)
    send({ t = "E", evs = evs }, "ALERT")
end

function Sync.SendSummary()
    local log = Store.Log()
    if not log then return end
    local c, cnt = log:Checksum()
    send({ t = "S", sum = log:Summary(), c = c, cnt = cnt, ver = ns.VERSION })
    Sync.announced = c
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
    Sync.peers[sender] = { c = msg.c, cnt = msg.cnt, ver = msg.ver or (Sync.peers[sender] or {}).ver, at = Env.Now() }
    Env.Fire("TBD_SYNC")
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
    send({ t = "H", c = c, cnt = cnt, ver = ns.VERSION })
end

Env.On("TBD_STATE", function()
    if announcePending or not Store.Log() or not Sync.started then return end
    announcePending = true
    C_Timer.After(3 + math.random() * 4, announce)
end)

-- A peer that still differs a while after its state arrived gets our summary, so the side that lacks
-- events requests them (at most every 30 s).
local lastHeal = 0
local function healLater(sender)
    C_Timer.After(15, function()
        local p, log = Sync.peers[sender], Store.Log()
        if not p or not log or p.c == (log:Checksum()) or GetTime() - lastHeal < 30 then return end
        lastHeal = GetTime()
        Sync.SendSummary()
    end)
end

local handlers = {}

handlers.E = function(msg)
    Store.Ingest(msg.evs)
end

handlers.S = function(msg, sender)
    local log = Store.Log()
    if SL.ValidSummary(msg.sum) then -- REQ-SYNC-14: someone has a log
        for _, s in pairs(msg.sum) do
            if s.n > 0 then Store.remoteHasLog = true end
        end
    end
    local plan = SL.Plan(log, msg.sum)
    for _, r in ipairs(plan.requests) do -- REQ-SYNC-03, -04
        send({ t = "R", to = sender, a = r.a, f = r.f, u = r.u })
    end
    if plan.behind and GetTime() - Sync.lastSummaryReply > 30 then -- REQ-SYNC-06
        Sync.lastSummaryReply = GetTime()
        C_Timer.After(1 + math.random() * 3, Sync.SendSummary)
    end
    if #plan.requests == 0 then Store.SetReady() end
    local c = log:Checksum()
    notePeer(sender, msg)
    if msg.c == c then Store.SetReady() end
end

handlers.H = function(msg, sender) -- REQ-SYNC-18
    notePeer(sender, msg)
    if msg.c ~= (Store.Log():Checksum()) then healLater(sender) end
end

-- REQ-SYNC-12: serve only between insiders.
local function serves(sender)
    return SL.Serves(Store.State(), Env.Me(), sender)
end

handlers.R = function(msg, sender) -- REQ-SYNC-05: only the addressed target answers
    if Env.Normalize(msg.to) ~= Env.Me() then return end
    if not serves(sender) then
        Env.Debug("request from " .. tostring(sender) .. " ignored: not on the roster")
        return
    end
    for _, batch in ipairs(SL.Answer(Store.Log(), msg.a, msg.f, msg.u)) do
        send({ t = "E", evs = batch, to = sender }, "BULK")
    end
end

handlers.P = function(msg, sender)
    if not serves(sender) then return end
    local c, cnt = Store.Log():Checksum()
    C_Timer.After(math.random() * 2, function()
        send({ t = "C", id = msg.id, c = c, cnt = cnt, ver = ns.VERSION })
    end)
end

handlers.C = function(msg, sender)
    if not Sync.pingId or msg.id ~= Sync.pingId or not serves(sender) then return end
    notePeer(sender, msg)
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
    if msg.g ~= Store.Guild() or type(msg.v) ~= "number" or msg.v > ns.PROTOCOL then return end -- REQ-SYNC-10
    local h = handlers[msg.t]
    if h and Store.Log() then h(msg, sender) end
end

function Sync.Start()
    Sync.started = true
    comm:RegisterComm(PREFIX, onComm)
    -- REQ-SYNC-02
    C_Timer.After(10, Sync.SendSummary)
    C_Timer.After(20, Store.SetReady) -- REQ-LOG-15 fallback without replies
    C_Timer.NewTicker(300, Sync.SendSummary)
end

-- REQ-SYNC-17: how the other online insiders compare with this client; nil without a log.
-- A peer counts as online for 11 minutes after its last message (summaries come every 5).
Sync.PEER_MAX_AGE = 660
function Sync.Status()
    local log = Store.Log()
    if not log then return nil end
    local c, cnt = log:Checksum()
    return SL.PeerStatus(Sync.peers, { c = c, cnt = cnt }, {
        now = Env.Now(), maxAge = Sync.PEER_MAX_AGE, online = Env.GuildOnline, serves = serves,
    })
end
