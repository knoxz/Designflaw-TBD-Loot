# Loot priority (REQ-PRIO)

`prio = tier + received + penalty`; the lowest number wins.

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-PRIO-01 | Candidates for an item: roster members present in the raid who have the item on their list and have not received it. | T |
| REQ-PRIO-02 | Tier 1 if attendance > 75 %, Tier 2 if > 50 %, else Tier 3. Exactly 75 % is Tier 2, exactly 50 % is Tier 3. Integer math: `4·att > 3·total`, `2·att > total`. Only once attendance counts (REQ-PRIO-13). | T |
| REQ-PRIO-03 | +1 per received BiS item (received count, REQ-ITEM-11). | T |
| REQ-PRIO-04 | New-raider penalty = `floor(weeks / penaltyWeeks)`, `weeks = floor((joinT − startT) / 7 days)`, never below 0. | T |
| REQ-PRIO-05 | `startT` = time of the current phase's `PHASE_START`; before any phase event, the start time of the roster's first raid. No raid yet → penalty 0. | T |
| REQ-PRIO-06 | `joinT` = start time of the player's first attended (or benched) raid in the current phase; if none yet, the running raid's start, else "now". | T |
| REQ-PRIO-07 | The penalty is fixed once the player has joined in this phase; later raids don't change it. | T |
| REQ-PRIO-08 | Candidates with the same prio form a tie group; the UI asks them to roll and the highest roll wins. | T, G |
| REQ-PRIO-09 | The result lists candidates by prio, then name (display order only), with tier, attendance %, received, penalty. | T |
| REQ-PRIO-10 | No candidates → the item is rolled, main spec before off spec. | T, G |
| REQ-PRIO-11 | Officers see the ordering when they open loot as master looter and can hand the item to a candidate from it (`GiveMasterLoot` if the client has it). | G |
| REQ-PRIO-12 | Prio is a view computed at query time with the current time; it is not stored. | R |
| REQ-PRIO-13 | Attendance affects the prio only once the oldest counted raid in the window (REQ-RAID-09, -18) started at least `minWeeks` × 7 days ago (user, 2026-12-15: missing one of two raids must not mean 50 %). Until then, and while no raid counts, **everyone is Tier 1**; the percentage is still shown. The wait is at most `windowWeeks` − 1 weeks, because older raids leave the window. 0 turns the wait off. | T |
