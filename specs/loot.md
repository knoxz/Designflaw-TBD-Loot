# Loot inside the raid: master-loot help, roll requests, group loot (REQ-LOOT)

Settled with the user on 2026-12-12 (CLAUDE.md, "Loot inside the raid"). Everything here is active **only while a
raid is running** (`S.activeRaid`, started by an officer or the owner). Without one, the Loot tab is a prio lookup only.

## Decision per item

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-01 | The **decision** for an item is computed from the replayed state and the players in the group: `prio` when it has candidates (REQ-PRIO-01), with `allowed` = the best-prio tie group (sorted) and its prio number; else `free` (everyone may roll, MS before OS). Every client computes it itself. | T |
| REQ-LOOT-02 | The client of the raid's **loot officer** (REQ-LOOT-03) sends its decision for each group-loot roll over the RAID addon channel (roll requests carry their own `allowed` list) (prefix `TBDLootR`). A client whose own decision differs uses the loot officer's. Raid messages are accepted only from senders who are owner or officer in the local state, only for the running raid, and only by insiders. | G |
| REQ-LOOT-03 | `RAID_START` takes `mode` (`gate` default, or `collect`) and `lead` (the **loot officer**, default the author). `RAID_MODE` (`raid`, `mode`, `lead`; owner/officer, the running raid only) changes both. `lead` must be the owner or an officer at that point, else the event is denied ("lead not an officer"). | T |
| REQ-LOOT-04 | Nothing in this file acts below `minQuality` or for outsiders (REQ-SYNC-13), and nothing acts while no raid is running. | T, G |

## Roll requests

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-10 | An owner or officer starts a **roll-off** for an item: for `prio` only when the tie group has two or more players; for `free` always. It sends a roll request over the raid channel and posts one line in raid chat (who may roll, which range, how long). | G |
| REQ-LOOT-11 | Insiders who may roll get a popup with the item, their status and buttons that call `RandomRoll`: `prio` → one Roll button (1-100) for the tie group only; `free` → **MS (1-100)** and **OS (1-99)**. Others get a chat line saying who the item is reserved for. | G |
| REQ-LOOT-12 | Rolls are read only from the server's `RANDOM_ROLL_RESULT` system message, never from addon messages. Accepted: the first roll per player; range 1-100 (MS) or, for `free`, 1-99 (OS); for `prio` only players in `allowed`. Other rolls are kept as **ignored** with a reason (not allowed, wrong range, repeated). | T |
| REQ-LOOT-13 | Result order: `prio` → roll, highest first; `free` → MS rolls before OS rolls, then roll. The winners are everyone sharing the top place; more than one winner is a **tie**, and the officer can start a re-roll limited to them (kind `prio`, `allowed` = the tied players). | T |
| REQ-LOOT-14 | A roll-off ends after `rollSeconds` (setting, default **30**, 10–120), or earlier when the officer ends it, or when every allowed player of a `prio` roll-off has rolled. The result is announced in raid chat. | T, G |
| REQ-LOOT-15 | Each ended roll-off is a `ROLL_RESULT` event (`raid`, `item`, `kind`, `allowed?`, `rolls` = accepted rolls `{p, r, os?}`, at most 40, `winner?`) from an owner or officer, for a known raid that is not deleted, within the raid's time ± 1 h. Without accepted rolls there is no event. The Raids tab lists a raid's roll-offs. | T |
| REQ-LOOT-16 | Chat and addon messages are not sent while `C_ChatInfo.InChatMessagingLockdown()` is true; they wait until it ends. | G |

## Master loot

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-20 | When an owner or officer opens loot during a running raid, a panel opens next to the loot window (Blizzard's, ElvUI's or SpeedyAutoLoot's when one of them is shown; otherwise on its own, movable, position saved): one block per item at or above `minQuality`: the full item name, a status line (best prio or "free roll"; while a roll-off runs the seconds left; then the winner or "tie"; "tie: request rolls" when the best-prio group needs a roll-off), buttons "Rolls" (REQ-LOOT-10) and "Details" (opens the Loot tab on that item), and under it one line per candidate as in the Loot tab (prio candidates by prio, then roll; for a free roll the rolls so far), each with its prio, class-coloured name, roll (winner marked) and a "Give" button that hands the item out like REQ-LOOT-21. Up to 5 lines per item (3 with 4–5 items, 2 with more), then "+n more". Giving to anyone but the roll-off winner, or the single best-prio candidate when no roll is needed, asks for confirmation first. Without master loot the Give buttons are disabled and a note says so; in a pretend loot window (REQ-TEST-06) they are disabled too (user, 2026-12-12: giving needed the Details page and the panel cut its text off). | G |
| REQ-LOOT-22 | **Master-loot handling** `ml` per raid (user, 2026-12-13): `spot` (default: roll on the spot, REQ-LOOT-20) or `later` (hold and roll later). `RAID_START` and `RAID_MODE` take `ml`; a value other than these makes the event invalid; `RAID_MODE` without `ml` keeps the raid's value (older clients). Chosen in the Manage tab next to the group-loot mode. | T |
| REQ-LOOT-23 | **Target** of an item under `later`: a `prio` decision with exactly one player in `allowed` ("solo prio") → that player; every other item (prio tie, `free`) → the master looter, **held**. Under `spot` the panel behaves as in REQ-LOOT-20. | T |
| REQ-LOOT-24 | Under `later` the panel's status line names each item's target ("→ name", or "→ you, roll later"), the target's "Give" is highlighted, giving elsewhere asks first, and a **"Distribute all"** button hands every item of the loot window to its target, one slot after another (0.3 s apart, each slot checked again before it is given). Disabled without master loot and in a pretend loot window. | G |
| REQ-LOOT-25 | An item the master looter gives to **themselves as held** is recorded as `LOOT_ASSIGN` with `hold = true` (REQ-ITEM-19). `hold` with `player` ≠ author is denied ("hold for self only"). | T |
| REQ-LOOT-26 | **Rolling out later:** the Loot tab's item strip lists the copies I hold as held (REQ-ITEM-19), from raids that are not deleted, label "Held: roll out, then trade". Selecting one shows its prio table with "Request rolls" as usual (needs the running raid). The winner gets it by trade (REQ-ITEM-08 ends the hold). "Keep" (staff, a held copy selected, no roll-off running) records `LOOT_FIX` to myself (REQ-ITEM-17 ends the hold). | G |
| REQ-LOOT-28 | Items the master looter already holds without the mark (given before the mode was chosen, or by plain "Give") join the roll-off list through `LOOT_HOLD` (REQ-ITEM-20). | T |
| REQ-LOOT-27 | Closing a raid while copies from it are still held asks first ("n items are still held for a roll-off"), because roll requests need a running raid. | G |
| REQ-LOOT-29 | **"Me"** on every item in the loot panel (user, 2026-12-13), with master loot, in both handlings: gives the item to me. It is **held** for a later roll-off (REQ-LOOT-25), unless I am its only best-prio candidate or the winner of its finished roll-off (then a normal assignment). Disabled without master loot and in a pretend loot window. | G |
| REQ-LOOT-56 | **"Make me master looter"** in the Manage tab (user, 2026-12-13): shown to the group leader while the game's loot method is not Master Loot with them as looter; sets it with `SetLootMethod("master", me)` or `C_PartyInfo.SetLootMethod(2, me)`, whichever the client has (guarded; failure gives a chat line that names the group menu instead). Not in combat. | G |
| REQ-LOOT-21 | The Loot tab shows one table for the item: candidates by prio, then roll; the winner highlighted; ignored rolls dimmed with the reason; "Give" hands the item out with `GiveMasterLoot` when the client has master loot (REQ-PRIO-11). | G |

## Group loot

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-30 | **Prio gate** (`mode = gate`): when a group-loot roll starts for an item at or above `minQuality`, Designflaw <TBD> Loot shows **its own roll bar** (works with any UI): the item, who may Need, and Need / Greed / Pass buttons that call `RollOnLoot`. For a `prio` item Need is disabled for everyone outside `allowed`; Greed and Pass stay. The tie group all Need and the game's roll settles the tie. For a `free` item Need = main spec, Greed = off spec, nothing is disabled. The bar closes when the player has rolled (from any window) or the roll ends. | T, G |
| REQ-LOOT-35 | Best effort on top of REQ-LOOT-30: the Need button is also disabled in the roll windows Designflaw <TBD> Loot knows: Blizzard's (`GroupLootFrame1..n`) and EllesmereUI's roll list (rows under `EllesmereUILootRolls`, re-applied while the roll is open because EllesmereUI redraws its buttons). Every access is guarded; unknown or changed frames are left alone. | G |
| REQ-LOOT-31 | **Officer collects** (`mode = collect`): the loot officer's client Needs (Greed if the game does not allow Need) and every other insider's client passes for its player and hides the roll window. A BoP confirmation is answered only for rolls the addon made. The loot officer then starts roll-offs for the items they hold from this raid and hands them out by trade (tracked by REQ-ITEM-05). | T, G |
| REQ-LOOT-32 | Collect mode falls back to the prio gate when the loot officer is not in the group or is offline, so no item is passed by everyone. | T |
| REQ-LOOT-33 | **Wrong Need:** a Need from a player outside `allowed` (gate, `prio` item), or from anyone but the loot officer (collect), seen in the loot chat (`LOOT_ROLL_NEED`), is flagged red for officers, posted once in raid chat and recorded as `WRONG_NEED` (`raid`, `item`, `player`, `allowed`) by the loot officer's client only. Owner/officer, known raid not deleted, raid time ± 1 h. It changes no count. The Raids tab lists them. | T, G |
| REQ-LOOT-34 | The addon never replaces `RollOnLoot` or other Blizzard functions; it only disables or hides roll window buttons. Roll windows of other addons than those in REQ-LOOT-35 keep a working Need button; the player still sees Designflaw <TBD> Loot's bar. A player can always bypass the gate (no addon, addon off, `/script`), which REQ-LOOT-33 makes visible. | R |

## Trade to the winner (user, 2026-12-13)

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-40 | **Owed items**: the copies I hold to hand out (held, REQ-ITEM-19; or from a `collect` raid whose loot officer I am, received by me and not yet traded or corrected), each paired with a roll-off winner or a disenchanter: per raid and item, the winners of that raid's `ROLL_RESULT`s and the players of its open `DISENCHANT`s (REQ-LOOT-51) for the item, newest first, without me, without repeats, and without players who already hold a copy of that item from that raid; at most as many winners as I hold copies. Copies of deleted raids don't count. | T |
| REQ-LOOT-41 | **"Trade to <name>"** in the Loot tab for the selected item I owe someone (REQ-LOOT-40): opens a trade with the winner's group unit (`InitiateTrade`). Out of the group, or in combat: a chat line instead. | G |
| REQ-LOOT-42 | **Auto-fill**: when a trade window opens with a player I owe items to (whoever opened it), the addon puts those items into empty trade slots 1–6, one every 0.3 s: it picks the item up from the bags (an unlocked slot with that item ID) and drops it into the trade slot. Items already in the trade window count as placed. It stops when the trade window closes, the partner changes, the slots are full, or the cursor holds something it did not pick up; anything it picked up that did not go into the trade is dropped back (`ClearCursor`). A chat line names what was added. | G |
| REQ-LOOT-43 | The addon never accepts a trade (`AcceptTrade`) and never uses an item from the bags (`UseContainerItem`): both players still click "Trade" themselves. | R |

## Disenchanter (user, 2026-12-13)

Works with every loot mode: master loot (`spot`, `later`) and group loot (`gate`, `collect`).

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOOT-50 | `RAID_START` and `RAID_MODE` take `de`, the raid's **disenchanter** (any player name). In `RAID_MODE`, `de = false` removes the disenchanter and a missing `de` keeps the raid's value (older clients). Chosen in the Manage tab: the "Disenchanter" field (suggestions from the group) has its own "Set" button, Enter applies too; while a raid runs that records `RAID_MODE` with the raid's mode, handling and loot officer unchanged and only `de` new; an empty field removes the disenchanter. Text being typed into the loot officer or disenchanter field is never overwritten by a refresh; the field only follows the raid when the raid's value changes (user, 2026-12-13: the name vanished). | T, G |
| REQ-LOOT-51 | `DISENCHANT` (`raid`, `item`, `player`): an owner or officer decides that one copy of the item from this raid goes to `player` to be disenchanted; known raid, not deleted, any time. The decision is **settled** by the first copy of that item from that raid that reaches `player` afterwards (receive, assignment, trade, correction), or at once by a copy `player` already holds (lowest key, not yet disenchanted). The copy becomes **disenchanted** (REQ-ITEM-21). | T |
| REQ-LOOT-52 | **Nobody wants it:** a roll-off for a `free` item that ends without an accepted roll, while the raid has a disenchanter, records `DISENCHANT` for the disenchanter (by the client that ran the roll-off) and says in raid chat that the item goes to them. | G |
| REQ-LOOT-53 | **Master loot:** with a disenchanter set, each item in the loot panel has a "DE" button: after a confirmation it records `DISENCHANT` (unless an open one for that item exists) and gives the item to the disenchanter. It is highlighted, and the disenchanter is the item's target for "Distribute all", once a roll-off for the item ended without rolls. | G |
| REQ-LOOT-54 | **Held or collected items** (`later`, `collect`): an open `DISENCHANT` for an item I hold makes it owed to the disenchanter (REQ-LOOT-40), so "Trade to <name>" and the auto-fill work as for a winner. The Loot tab has a "Disenchant" button (staff, raid with a disenchanter, the selected item held or collected by me, no roll-off running, nothing owed for it yet) that records `DISENCHANT`. If I am the disenchanter it settles at once. | T, G |
| REQ-LOOT-55 | **Group loot:** when everyone passed on an item at or above `minQuality` (`LOOT_ROLL_ALL_PASSED`), the loot officer's client records `DISENCHANT` and asks the disenchanter in raid chat to loot it from the corpse (the game lets anyone loot it then); the disenchanter's own client prints a reminder. Their receive settles it (REQ-LOOT-51). | G |
