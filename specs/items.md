# Loot, trades, received counts, phases (REQ-ITEM)

WoW has no id per item copy. The replay keeps **copies**: one per item that dropped in a roster raid, with its
current holder and the phase in which that holder got it.

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-ITEM-01 | A copy is identified by `raid|item|player|seq`, where `seq` counts how often this player has received this item in this raid (1, 2, ...). Every client counts the same, so several clients reporting the same drop create one copy. | T |
| REQ-ITEM-02 | `LOOT_RECEIVE` comes from `CHAT_MSG_LOOT` during a running raid, for items of at least `minQuality`. Any client may report (replay accepts it); **assumption (log size):** the game layer reports only from officer/owner clients and the receiver's own client. Loot messages are parsed from the client's `LOOT_ITEM*` format strings. | T, G |
| REQ-ITEM-03 | `LOOT_ASSIGN` comes from the master looter's client (owner/officer) after `GiveMasterLoot`; it has the same copy key as the matching receive and adds who assigned it. | T, G |
| REQ-ITEM-04 | Loot events for unknown raids, or with `t` outside the raid's time ± 1 h, are denied. | T |
| REQ-ITEM-05 | `TRADE` records each item that changed hands in a completed trade: `p1 < p2` (byte order), `i1` = items p1 gave, `i2` = items p2 gave. Slots are read during the trade (`TRADE_ACCEPT_UPDATE`) and the event is created only when the trade completes. | T, G |
| REQ-ITEM-06 | Only p1 or p2 may author a `TRADE`. | T |
| REQ-ITEM-07 | Both sides may record the same trade: a `TRADE` with the same signature (p1, p2, sorted i1, sorted i2) from the other party within 120 s of an earlier unpaired one is a duplicate and has no effect. | T |
| REQ-ITEM-08 | A trade moves a tracked copy only if the giver holds one of that item (current-phase copies first, then the lowest key). The receiver gets it with the current phase. Untracked items do nothing. | T |
| REQ-ITEM-09 | Tracking follows a copy outside raids too: every later trade moves it. | T |
| REQ-ITEM-10 | A player has **received** an item if they hold a copy of it obtained in the current phase. | T |
| REQ-ITEM-11 | Received count = number of items on the player's list they have received. Trading away lowers it; receiving an item on one's list raises it. **Assumption:** an item held before it was added to the list counts once it is added. | T |
| REQ-ITEM-12 | A player who traded a received item away counts as not having received it and is a candidate again. | T |
| REQ-ITEM-13 | `PHASE_START` (owner/officer, no raid running): received counts restart at zero (old copies no longer count), all lists empty, pending removals lapse, the new-raider penalty restarts from this phase. Attendance history stays. | T |
| REQ-ITEM-14 | Two copies of the same item with one holder count once for the received count. | T |
| REQ-ITEM-16 | Each copy remembers the time of its first report, its receiver, and `wanted`: the players whose BiS list held the item at that point in the log (sorted). | T |
| REQ-ITEM-17 | Owner or officer corrects a copy with `LOOT_FIX` (`key`, `player?`) at any time: receiver and current holder become `player`. Without `player` the copy has no holder and counts for nobody. The copy's phase stays. Later trades start from the new holder. | T |
| REQ-ITEM-18 | Owner or officer records a missed drop with `LOOT_ADD` (`raid`, `item`, `player`) for a known raid, at any time (no time window). The key uses the lowest free `seq` for `raid|item|player`, so a late automatic report of the same drop merges with it. The copy gets the raid's phase. | T |
| REQ-ITEM-15 | Loot chat messages that are secret values (unreadable) are skipped and counted in `TBDLootDB.dev`. | G |
