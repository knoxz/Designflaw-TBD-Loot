# Test mode for small groups (REQ-TEST)

Added 2026-12-12 at the user's request: test the loot features (roll requests, prio gate, officer collects, wrong
Need, loot panel) with 2–3 players, without touching the guild's real log.

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-TEST-01 | `/tbd test` turns test mode on or off for this client (saved, so it survives `/reload`). In test mode the client uses a **separate log** stored under `"<guild> [Test]"`, synced over the GUILD channel with that key; clients not in test mode ignore it (REQ-SYNC-10) and the real log is never changed. Switching waits for a sync round before authoring again (REQ-LOG-15). | T, G |
| REQ-TEST-02 | A roster created in test mode belongs to the real guild (attendance and "Fill from raid" match guild members) and starts with test settings: `minGuild` 1, `minQuality` 2 (green), `rollSeconds` 20, `graceWeeks` 0 and `minWeeks` 0 (attendance counts from the first raid). Everything else follows the normal rules: the creator is owner, adds the testers as members ("Fill from raid") and officers. | T, G |
| REQ-TEST-03 | In test mode attendance and "Fill from raid" also work in a party or solo, not only in a raid group, and a raid can be started there from the Manage tab. The automatic start prompt does not (REQ-RAID-11). | G |
| REQ-TEST-04 | Test mode is always visible: the window header shows "TEST MODE", group chat lines from the addon start with `[Test]`, and logging in prints a reminder. | G |
| REQ-TEST-05 | `/tbd test drop <item>` (owner/officer, running test raid): sends a **simulated group-loot roll** to the group. Every tester in test mode gets Designflaw <TBD> Loot's roll bar with the same gate as a real roll (REQ-LOOT-30, -31). Choices only print and are reported to the group; nothing calls `RollOnLoot`. A gated bar also has "Need anyway (test)" to play a player who ignores the gate; that Need runs the wrong-Need path (REQ-LOOT-33) on the loot officer's client. | G |
| REQ-TEST-06 | `/tbd test loot <item> [<item> ...]` (owner/officer, running test raid) opens the loot panel (REQ-LOOT-20) with these items as if a corpse were open; "Give" is not offered. `/tbd test loot` without items closes it. | G |
| REQ-TEST-07 | `/tbd test reset` empties this client's test log (test mode only). Other testers keep theirs and sync it back unless they reset too. | G |
| REQ-TEST-09 | In test mode the Raids tab (REQ-UI-12) shows loot from the `minQuality` setting up (green by default) instead of only epics, so greens and blues from a dungeon run show up; the empty text reads "No loot recorded." Tracking (receives, master loot, group-loot gate, trades) already follows `minQuality` in every mode. | T, G |
| REQ-TEST-08 | Real drops also work in test mode: in a dungeon with group loot, rolls on items of at least `minQuality` are gated and recorded in the test log. | G |
