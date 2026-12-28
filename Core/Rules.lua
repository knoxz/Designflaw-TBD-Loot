-- Settings and event kinds (specs/roles.md, specs/log.md).
local _, ns = ...

local Rules = {}
ns.Rules = Rules

Rules.SETTINGS = {
    bisSize      = { default = 5,  min = 1, max = 20 },
    penaltyWeeks = { default = 4,  min = 1, max = 52 },
    windowWeeks  = { default = 8,  min = 1, max = 52 },
    graceWeeks   = { default = 2,  min = 0, max = 52 }, -- REQ-RAID-18
    minWeeks     = { default = 4,  min = 0, max = 52 }, -- REQ-PRIO-13
    minGuild     = { default = 15, min = 1, max = 40 },
    minQuality   = { default = 3,  min = 0, max = 5 },
    rollSeconds  = { default = 30, min = 10, max = 120 }, -- REQ-LOOT-14
    armorRule    = { default = 0,  min = 0, max = 1, toggle = true }, -- REQ-PRIO-15; toggle: a checkbox (REQ-UI-24)
}

function Rules.ValidSetting(key, value)
    local s = type(key) == "string" and Rules.SETTINGS[key]
    return s and ns.U.IsInt(value) and value >= s.min and value <= s.max or false
end

function Rules.DefaultSettings()
    local out = {}
    for k, s in pairs(Rules.SETTINGS) do out[k] = s.default end
    return out
end

Rules.KINDS = {
    ROSTER_CREATE = true, ROSTER_DELETE = true,
    OFFICER_ADD = true, OFFICER_REMOVE = true, OWNER_TRANSFER = true, SETTING = true,
    BIS_ADD = true, BIS_REMOVE_REQ = true, BIS_REMOVE_OK = true, BIS_REMOVE_CANCEL = true,
    BIS_REMOVE_DECLINE = true, ATTEND_SET = true, LOOT_FIX = true, LOOT_ADD = true,
    MEMBER_ADD = true, MEMBER_REMOVE = true, RAID_DELETE = true, RAID_RESTORE = true,
    RAID_START = true, RAID_CLOSE = true, ATTEND = true, BENCH = true, UNBENCH = true,
    LOOT_RECEIVE = true, LOOT_ASSIGN = true, TRADE = true, PHASE_START = true,
    RAID_MODE = true, ROLL_RESULT = true, WRONG_NEED = true, LOOT_HOLD = true, DISENCHANT = true,
    ROLL_WINNERS = true, RAID_ATTENDANCE = true, OTHER_IGNORE = true, OTHER_REMOVE = true, OTHER_ADD = true,
}

-- REQ-BIS-16: the reason of a removal request.
Rules.REASON_LETTERS, Rules.REASON_BYTES = 100, 400

function Rules.IsReason(v)
    return type(v) == "string" and #v <= Rules.REASON_BYTES and v:find("[^ ]") ~= nil and not v:find("[%z\1-\31\127|]")
end

-- Typed text as a valid reason: links become their text, codes and outer spaces go. nil when nothing is left.
function Rules.CleanReason(text)
    local s = tostring(text or ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", "")
        :gsub("|r", ""):gsub("|", ""):gsub("[%z\1-\31\127]", " "):gsub("^ +", ""):gsub(" +$", "")
    return Rules.IsReason(s) and s or nil
end

Rules.LOOT_MODES = { gate = true, collect = true } -- REQ-LOOT-03
Rules.ML_MODES = { spot = true, later = true }    -- REQ-LOOT-22

-- REQ-TEST-01, -02: test mode keeps its own log under another key, with settings for 2-3 players.
function Rules.TestKey(guild) return guild .. " [Test]" end
function Rules.IsTestKey(key) return type(key) == "string" and key:sub(-7) == " [Test]" end
Rules.TEST_SETTINGS = { minGuild = 1, minQuality = 2, rollSeconds = 20, graceWeeks = 0, minWeeks = 0 }
Rules.MS_HIGH, Rules.OS_HIGH = 100, 99            -- REQ-LOOT-11, -12

Rules.LOOT_GRACE = 3600   -- REQ-RAID-04, REQ-ITEM-04
Rules.TRADE_PAIR = 120    -- REQ-ITEM-07
