local _, ns = ...
local T = ns.T

T.add("REQ-UI-07", "deDE has every enUS key; fallback to key", function()
    local en, de = ns.Locales.enUS, ns.Locales.deDE
    for k in pairs(en) do T.ok(de[k], "deDE missing: " .. k) end
    for k in pairs(de) do T.ok(en[k], "enUS missing: " .. k) end
    T.eq(ns.L["__no_such_key__"], "__no_such_key__")
end)
