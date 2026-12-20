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
| REQ-PRIO-13 | Attendance affects the prio only once the oldest counted raid in the window (REQ-RAID-09, -19) started at least `minWeeks` × 7 days ago **and** the first `graceWeeks` of the current phase are over (REQ-RAID-18) (user, 2026-12-15: missing one of two raids must not mean 50 %). Until then, and while no raid counts, **everyone is Tier 1**; the percentage is still shown. The wait is at most `windowWeeks` − 1 weeks, because older raids leave the window. 0 turns the wait off. | T |

## Armor class rule (user, 2026-12-15)

Optional, off by default (`armorRule`, roles.md). Players may list armor of a lower armor class, but a candidate whose
own armor class matches the item goes first, even with a worse prio number. The addon **warns and the officer decides**.

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-PRIO-14 | **Matching.** A class's own armor class: plate = warrior, paladin; mail = hunter, shaman; leather = rogue, druid; cloth = priest, mage, warlock. An item has an armor class only if the game classes it as cloth, leather, mail or plate armor **and** it is worn on head, shoulders, chest (robes included), waist, legs, feet, wrists or hands. Everything else is exempt: cloaks (although the game classes them as cloth), weapons, shields, off-hands, jewelry, trinkets, relics, shirts, tabards. An unknown player class or item type is neither a match nor a mismatch; nothing is guessed. | T |
| REQ-PRIO-15 | **Conflict.** An item has a conflict if the rule is on, the item has an armor class, and among its candidates (REQ-PRIO-01: present, listed, not received yet) at least one matches and at least one doesn't. The conflict names the matching and the non-matching candidates with armor class and prio, in candidate order (REQ-PRIO-09). | T |
| REQ-PRIO-16 | The rule changes no prio number, candidate order, tie group or decision (REQ-LOOT-01), so who may roll or Need stays the same. | T |
