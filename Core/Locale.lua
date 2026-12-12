-- Picks deDE or enUS (REQ-UI-07). Missing keys fall back to enUS, then to the key itself.
local _, ns = ...

local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
local chosen = ns.Locales[locale] or {}
local fallback = ns.Locales.enUS

ns.L = setmetatable({}, {
    __index = function(_, key)
        return chosen[key] or fallback[key] or key
    end,
})
