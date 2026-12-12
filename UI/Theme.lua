-- "Void" look: near-black surfaces with a violet tint, violet/magenta accents, flat and thin-bordered.
-- Own code and Blizzard's built-in textures only.
local _, ns = ...

local Theme = {}
ns.Theme = Theme

local function tint(v, k)
    -- violet-tinted grey: a little blue and red mixed into a dark base
    return { v - 0.02 + 0.52 * k, v - 0.02 + 0.46 * k, v - 0.02 + 1.00 * k }
end

Theme.C = {
    frame      = tint(0.070, 0.020),
    header     = tint(0.085, 0.033),
    sidebar    = tint(0.072, 0.020),
    content    = tint(0.112, 0.020),
    panel      = tint(0.140, 0.020),
    field      = tint(0.078, 0.017),
    fieldHover = tint(0.100, 0.033),
    border     = tint(0.235, 0.067),
    borderDim  = tint(0.180, 0.042),
    button     = tint(0.165, 0.033),
    buttonHover = tint(0.205, 0.117),
    accent     = { 0.52, 0.46, 1.00 },
    accent2    = { 0.85, 0.30, 1.00 },
    title      = { 0.90, 0.94, 1.00 },
    text       = { 0.90, 0.91, 0.93 },
    dim        = { 0.64, 0.66, 0.70 },
    good       = { 0.45, 0.85, 0.55 },
    bad        = { 1.00, 0.42, 0.45 },
    warn       = { 1.00, 0.78, 0.35 },
}

Theme.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

function Theme.Hex(name)
    local c = Theme.C[name]
    local f = math.floor
    return ("ff%02x%02x%02x"):format(f(c[1] * 255 + 0.5), f(c[2] * 255 + 0.5), f(c[3] * 255 + 0.5))
end

-- Inner colour codes (class-coloured names, item links) end with |r; the outer colour is opened
-- again after each of them, so nesting is safe (REQ-UI-19).
function Theme.Color(name, text)
    local hex = Theme.Hex(name)
    return "|c" .. hex .. (tostring(text):gsub("|r", "|r|c" .. hex)) .. "|r"
end

function Theme.Paint(tex, name, alpha)
    local c = Theme.C[name] or Theme.C.frame
    tex:SetColorTexture(c[1], c[2], c[3], alpha or 1)
end

-- A soft colour fade (used for the violet glows and the active tab bar).
function Theme.Fade(tex, name, orientation, fromAlpha, toAlpha)
    local c = Theme.C[name]
    tex:SetColorTexture(1, 1, 1, 1)
    local ok = CreateColor and pcall(tex.SetGradient, tex, orientation,
        CreateColor(c[1], c[2], c[3], fromAlpha), CreateColor(c[1], c[2], c[3], toAlpha))
    if not ok and tex.SetGradientAlpha then
        tex:SetGradientAlpha(orientation, c[1], c[2], c[3], fromAlpha, c[1], c[2], c[3], toAlpha)
    elseif not ok then
        tex:SetColorTexture(c[1], c[2], c[3], (fromAlpha + toAlpha) / 2)
    end
end

function Theme.Font(fs, size, colorName, flags)
    fs:SetFont(Theme.FONT, size or 12, flags or "")
    local c = Theme.C[colorName or "text"]
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.6)
end

-- Item quality colours for text.
function Theme.QualityHex(q)
    local c = ITEM_QUALITY_COLORS and q and ITEM_QUALITY_COLORS[q]
    return c and c.hex or "|cffffffff"
end
