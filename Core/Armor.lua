-- Armor class rule (specs/prio.md, REQ-PRIO-14..16): warns when a candidate whose own armor class matches the item
-- competes with one whose class doesn't. It never changes the prio. No WoW API: classes and item types are passed in.
local _, ns = ...

local Armor = {}
ns.Armor = Armor

-- the game's armor subclass IDs (item class 4)
Armor.CLOTH, Armor.LEATHER, Armor.MAIL, Armor.PLATE = 1, 2, 3, 4
local ITEM_CLASS_ARMOR = 4

local CLASS_ARMOR = {
    WARRIOR = Armor.PLATE, PALADIN = Armor.PLATE,
    HUNTER = Armor.MAIL, SHAMAN = Armor.MAIL,
    ROGUE = Armor.LEATHER, DRUID = Armor.LEATHER,
    PRIEST = Armor.CLOTH, MAGE = Armor.CLOTH, WARLOCK = Armor.CLOTH,
}

-- Only these slots count, so cloaks, shirts and tabards are exempt whatever subclass the game gives them.
local SLOTS = {
    INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true,
}

-- Armor class of a class file ("MAGE"), nil when unknown.
function Armor.OfClass(classFile)
    return classFile and CLASS_ARMOR[classFile] or nil
end

-- Armor class of an item from its class ID, subclass ID and equip location; nil when exempt or unknown.
function Armor.OfItem(classID, subclassID, equipLoc)
    if classID ~= ITEM_CLASS_ARMOR or not equipLoc or not SLOTS[equipLoc] then return nil end
    if subclassID == Armor.CLOTH or subclassID == Armor.LEATHER or subclassID == Armor.MAIL or subclassID == Armor.PLATE then
        return subclassID
    end
    return nil
end

-- REQ-PRIO-15: nil without a conflict, else { armor, match = { {player, prio, armor} }, other = { ... },
-- fit = { [player] = true | false } }. Players of unknown class are in none of them.
-- itemArmor: Armor.OfItem. classOf: function(name) -> class file or nil.
function Armor.ForItem(S, item, present, now, itemArmor, classOf)
    if ns.Query.Setting(S, "armorRule") ~= 1 or not itemArmor then return nil end
    local match, other, fit = {}, {}, {}
    for _, c in ipairs(ns.Prio.ForItem(S, item, present, now).candidates) do
        local armor = Armor.OfClass(classOf(c.player))
        if armor then
            local fits = armor == itemArmor
            local list = fits and match or other
            list[#list + 1] = { player = c.player, prio = c.prio, armor = armor }
            fit[c.player] = fits
        end
    end
    if #match == 0 or #other == 0 then return nil end
    return { armor = itemArmor, match = match, other = other, fit = fit }
end

-- REQ-LOOT-57: giving the item to this player needs a question first.
function Armor.IsMismatch(conflict, player)
    return conflict ~= nil and conflict.fit[player] == false
end

-- REQ-LOOT-69: enough copies for both sides: every matching candidate gets one, and a non-matching one too.
-- gets: function(player) -> bool.
function Armor.Settled(conflict, gets)
    for _, c in ipairs(conflict.match) do
        if not gets(c.player) then return false end
    end
    for _, c in ipairs(conflict.other) do
        if gets(c.player) then return true end
    end
    return false
end

-- REQ-LOOT-58: may "Distribute all" hand the item to this player without the officer?
function Armor.MayDistribute(conflict, player)
    return conflict == nil or conflict.fit[player] == true
end
