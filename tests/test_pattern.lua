local _, ns = ...
local T, P = ns.T, ns.Pattern

local LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

T.add("REQ-ITEM-02", "loot messages parse in enUS and deDE, positional too", function()
    local other = P.FromFormat("%s receives loot: %s.")
    local multi = P.FromFormat("%s receives loot: %sx%d.")
    local c = other("Cline Gloomhaunt receives loot: " .. LINK .. ".")
    T.eq(c[1], "Cline Gloomhaunt"); T.eq(c[2], LINK)
    c = multi("Cline-Gloomhaunt receives loot: " .. LINK .. "x2.")
    T.eq(c[1], "Cline-Gloomhaunt"); T.eq(c[3], "2")
    local de = P.FromFormat("%s bekommt Beute: %s.")
    T.eq(de("Anna Alpha bekommt Beute: " .. LINK .. ".")[2], LINK)
    local pos = P.FromFormat("Beute für %2$s: %1$s (100%)")
    c = pos("Beute für Anna Alpha: " .. LINK .. " (100%)")
    T.eq(c[1], LINK); T.eq(c[2], "Anna Alpha")
    T.eq(other("something else"), nil)
    T.eq(P.FromFormat(nil)("x"), nil)
end)
