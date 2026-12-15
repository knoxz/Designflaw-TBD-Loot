local _, ns = ...
local T, Rules = ns.T, ns.Rules

T.add("REQ-TEST-01", "test mode uses its own log key, never the guild's", function()
    T.eq(Rules.TestKey("TBD"), "TBD [Test]")
    T.ok(Rules.IsTestKey("TBD [Test]"))
    T.ok(not Rules.IsTestKey("TBD"))
end)

T.add("REQ-TEST-02", "a test roster starts with settings for 2-3 players", function()
    for k, v in pairs(Rules.TEST_SETTINGS) do T.ok(Rules.ValidSetting(k, v), "valid " .. k) end
    local w = T.World()
    w:ev(T.OWNER, "ROSTER_CREATE", { guild = "TBD", settings = Rules.TEST_SETTINGS })
    local S = w:state()
    T.eq(S.roster.guild, "TBD")
    T.eq(ns.Query.Setting(S, "minGuild"), 1)
    T.eq(ns.Query.Setting(S, "minQuality"), 2)
    T.eq(ns.Query.Setting(S, "rollSeconds"), 20)
    T.eq(ns.Query.Setting(S, "graceWeeks"), 0)
    T.eq(ns.Query.Setting(S, "minWeeks"), 0)
    T.eq(ns.Query.Setting(S, "bisSize"), 5)
end)
