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
| REQ-ITEM-08 | A trade moves a tracked copy only if the giver holds one of that item (held copies first (REQ-ITEM-19), then current-phase copies, then the lowest key). The receiver gets it with the current phase, no longer held. Untracked items do nothing. | T |
| REQ-ITEM-09 | Tracking follows a copy outside raids too: every later trade moves it. | T |
| REQ-ITEM-10 | A player has **received** an item if they hold a copy of it obtained in the current phase that is not held for a roll-off (REQ-ITEM-19). | T |
| REQ-ITEM-11 | Received count = number of items on the player's list they have received. Trading away lowers it; receiving an item on one's list raises it. **Assumption:** an item held before it was added to the list counts once it is added. | T |
| REQ-ITEM-12 | A player who traded a received item away counts as not having received it and is a candidate again. | T |
| REQ-ITEM-13 | `PHASE_START` (owner/officer, no raid running): received counts restart at zero (old copies no longer count), all lists empty, pending removals lapse, the new-raider penalty restarts from this phase. Attendance history stays. | T |
| REQ-ITEM-14 | Two copies of the same item with one holder count once for the received count. | T |
| REQ-ITEM-16 | Each copy remembers the time of its first report, its receiver, and `wanted`: the players whose BiS list held the item at that point in the log (sorted). | T |
| REQ-ITEM-17 | Owner or officer corrects a copy with `LOOT_FIX` (`key`, `player?`) at any time: receiver and current holder become `player`. Without `player` the copy has no holder and counts for nobody. The copy's phase stays. Later trades start from the new holder. | T |
| REQ-ITEM-18 | Owner or officer records a missed drop with `LOOT_ADD` (`raid`, `item`, `player`) for a known raid, at any time (no time window). The key uses the lowest free `seq` for `raid|item|player`, so a late automatic report of the same drop merges with it. The copy gets the raid's phase. | T |
| REQ-ITEM-19 | A copy created or reported by `LOOT_ASSIGN` with `hold = true` is **held** by its holder (the master looter) for a later roll-off (REQ-LOOT-25): it counts as received for nobody and its holder stays a candidate. A `hold` that arrives after the copy was already traded or corrected changes nothing. A trade (REQ-ITEM-08) or `LOOT_FIX` (REQ-ITEM-17) ends the hold. The Raids tab marks held copies. | T |
| REQ-ITEM-20 | Owner or officer marks a copy **they hold themselves** as held afterwards with `LOOT_HOLD` (`key`), at any time (user, 2026-12-13: items already given to oneself before "hold, roll later" existed). Denied: unknown copy ("unknown item copy"), a copy of a deleted raid ("raid deleted"), someone else's ("own items only"), already held ("already held"). Then REQ-ITEM-19 applies. The Raids tab offers "Hold" on such loot rows. | T |
| REQ-ITEM-21 | A **disenchanted** copy (REQ-LOOT-51) counts as received for nobody and is no longer held. The Raids tab marks it "disenchanted by <name>". | T |
| REQ-ITEM-22 | Each copy keeps its **history** in log order (user, 2026-12-13): how it dropped (`loot`, `roll` = group-loot roll, `master` = master loot with the officer, `manual` = added by an officer), held for a roll-off (`hold`), each trade (`trade`, from, to), each correction (`fix`, to whom or nobody, by whom) and disenchanting (`de`). A receive and an assignment of the same drop are one `drop` step (the assignment adds the officer). | T |
| REQ-ITEM-23 | **One report per drop** (user, 2026-12-28: the same event up to six times). The master looter's `LOOT_ASSIGN` is written at once; the receiver's client waits 1 s, then each owner/officer in name order one second more (2 s, 3 s, ...). A client whose turn comes writes `LOOT_RECEIVE` only if the copy is not in its log yet. A `LOOT_RECEIVE` for a known copy still counts once; its verdict names the event it repeats. | T, G |
| REQ-ITEM-24 | **One report per trade.** p1 records a completed trade at once; p2 waits 3 s and records it only if p1's event did not arrive. | T, G |
| REQ-ITEM-15 | Loot chat messages that are secret values (unreadable) are skipped and counted in `TBDLootDB.dev`. | G |
