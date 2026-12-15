-- Loot priority for a dropped item (specs/prio.md). A view, never stored (REQ-PRIO-12).
local _, ns = ...
local Q = ns.Query

local Prio = {}
ns.Prio = Prio

local function asSet(present)
    if not present then return {} end
    if #present > 0 then
        local set = {}
        for _, p in ipairs(present) do set[p] = true end
        return set
    end
    return present
end

-- present: array or set of canonical names. Returns
-- { item, candidates = { {player, prio, tier, pct, received, penalty, tie} }, groups = { {prio, players} }, roll = bool }
function Prio.ForItem(S, item, present, now)
    present = asSet(present)
    local candidates = {}
    for player in pairs(present) do
        if Q.IsMember(S, player) and Q.OnList(S, player, item) and not Q.Received(S, player, item) then -- REQ-PRIO-01
            local info = Q.PlayerInfo(S, player, now)
            candidates[#candidates + 1] = {
                player = player, prio = info.base, tier = info.tier, pct = info.pct, att = info.att, total = info.total,
                counts = info.counts, countsFrom = info.countsFrom, received = info.received, penalty = info.penalty, weeks = info.weeks,
            }
        end
    end
    table.sort(candidates, function(a, b) -- REQ-PRIO-09
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.player < b.player
    end)
    local groups = {}
    for _, c in ipairs(candidates) do
        local g = groups[#groups]
        if not g or g.prio ~= c.prio then
            g = { prio = c.prio, players = {} }
            groups[#groups + 1] = g
        end
        g.players[#g.players + 1] = c.player
    end
    for _, c in ipairs(candidates) do -- REQ-PRIO-08
        for _, g in ipairs(groups) do
            if g.prio == c.prio then c.tie = #g.players > 1 end
        end
    end
    return { item = item, candidates = candidates, groups = groups, roll = #candidates == 0 } -- REQ-PRIO-10
end

-- Who wins a tie group, given rolls { [player] = roll }. Highest roll wins; a tie of rolls returns all of them.
function Prio.RollWinner(players, rolls)
    local best, winners = -1, {}
    for _, p in ipairs(players) do
        local r = rolls[p]
        if r then
            if r > best then best, winners = r, { p }
            elseif r == best then winners[#winners + 1] = p end
        end
    end
    table.sort(winners)
    return winners, best
end
