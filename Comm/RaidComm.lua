-- Raid addon channel for loot inside the raid (specs/loot.md, REQ-LOOT-02): decisions and roll requests.
-- Separate prefix from the guild sync; never carries log events.
local _, ns = ...
local Env, Store = ns.Env, ns.Store

local AceComm = LibStub("AceComm-3.0")
local PREFIX = "TBDLootR"

local RaidComm = { handlers = {} }
ns.RaidComm = RaidComm

local comm = {}
AceComm:Embed(comm)

-- Send { t = type, ... } to the group, after any chat lockdown (REQ-LOOT-16).
function RaidComm.Send(msg)
    local ch = Env.GroupChannel()
    local S = Store.State()
    if not ch or not S.activeRaid then return end
    msg.raid = S.activeRaid
    msg.v = ns.PROTOCOL
    local payload = ns.Sync.Encode(msg)
    Env.WhenChatFree(function()
        comm:SendCommMessage(PREFIX, payload, ch, nil, "ALERT")
    end)
end

-- handler(msg, sender) for messages of type t. anyInsider: accept from every insider, not only owner/officers
-- (a tester's choice on a simulated roll, REQ-TEST-05).
function RaidComm.On(t, fn, anyInsider)
    RaidComm.handlers[t] = fn
    if anyInsider then RaidComm.open = RaidComm.open or {}; RaidComm.open[t] = true end
end

-- REQ-LOOT-02: only from owner/officer, only for the running raid, only for insiders.
function RaidComm.Receive(payload, channel, senderRaw)
    if channel ~= "RAID" and channel ~= "PARTY" then return end
    local sender = Env.Normalize(senderRaw)
    if not sender or sender == Env.Me() then return end
    local S = Store.State()
    if not S.activeRaid or Store.IsOutsider() or not Store.IsInsider(sender) then return end
    local msg = ns.Sync.Decode(payload)
    if not msg or msg.raid ~= S.activeRaid or type(msg.v) ~= "number" or msg.v > ns.PROTOCOL then return end
    if not Store.IsStaff(sender) and not (RaidComm.open and RaidComm.open[msg.t]) then return end
    local h = RaidComm.handlers[msg.t]
    if h then h(msg, sender) end
end

comm:RegisterComm(PREFIX, function(prefix, payload, channel, sender)
    if prefix == PREFIX then RaidComm.Receive(payload, channel, sender) end
end)
