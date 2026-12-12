# Raids and attendance (REQ-RAID)

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-RAID-01 | Owner or officer starts a raid with `RAID_START`; the raid id is the event id. Denied while another raid runs. | T |
| REQ-RAID-02 | Owner or officer closes the running raid with `RAID_CLOSE`. Closing a raid that is not running is denied. | T |
| REQ-RAID-03 | `ATTEND` adds players to a known raid. Duplicates from several clients count once (set). Players who are not roster members at that point are skipped; if none is left, the event is denied ("not on roster"). | T |
| REQ-RAID-04 | `ATTEND` counts only if its time `t` lies between the raid's start time − 1 h and its close time + 1 h (no close yet: no upper bound). | T |
| REQ-RAID-05 | The game layer records attendance only while a raid runs and at least `minGuild` raid members are in the roster's guild. Only roster members in the guild are recorded. | G |
| REQ-RAID-06 | **Assumption (log size):** officer and owner clients report all guild members in the raid; other clients report only themselves. | G |
| REQ-RAID-07 | Being in the raid group at any point counts as one full raid. No minimum time. | T |
| REQ-RAID-08 | Owner or officer may `BENCH` / `UNBENCH` a player for a raid; bench counts as attended. Only roster members can be benched. | T |
| REQ-RAID-09 | Attendance % = attended raids / roster raids whose start time is within the last `windowWeeks` × 7 days before "now". No raids in the window → 0 %. | T |
| REQ-RAID-10 | Starting a raid triggers a full sync and a checksum ping (see REQ-SYNC-08). | G |
| REQ-RAID-11 | Officers in a real raid group (never a party or solo, also in test mode) with at least `minGuild` guild members and no running raid get a prompt to start one; in test mode the prompt keeps the default threshold (15), because the test `minGuild` of 1 is for attendance only (user, 2026-12-12). The prompt comes **once per raid group** (user, 2026-12-12: "often we go to Onyxia and don't want to start a raid"): after Yes, No, or a raid that ran in this group, it does not come again until the character has left the raid group. The mark is kept per character in `TBDLootDB.ui.raidPrompted`, so `/reload` or a relog inside the group doesn't ask again. Officers can always start a raid from the Manage tab. | G |
| REQ-RAID-13 | Owner or officer sets a player's attendance for a known raid with `ATTEND_SET` (`present` true/false), at any time. It overrides `ATTEND` and bench for that player and raid; the latest `ATTEND_SET` in log order wins. `present = true` needs a roster member ("not on roster"); `present = false` works for anyone. | T |
| REQ-RAID-14 | "Fill from raid" (owner/officer, in a group): one `MEMBER_ADD` with every group member in the roster's guild who is not yet a member. Nothing new: a chat note, no event. After a membership change the attendance scan runs again. | G |
| REQ-RAID-15 | Owner or officer deletes a known raid with `RAID_DELETE` (`raid`); a raid already deleted is denied ("already deleted"). From then on the raid counts as if it never happened: no attendance (REQ-RAID-09), its copies are not received (REQ-ITEM-10) and not in holdings, it is not a join raid (REQ-PRIO-06), and the "first raid" for the penalty start (REQ-PRIO-05) is the first raid not deleted. Deleting the running raid also ends it (the BiS lock lifts). `ATTEND`, `BENCH`, `UNBENCH`, `ATTEND_SET`, `LOOT_ADD` and loot reports for a deleted raid are denied ("raid deleted"). Trades still move its copies, so a restore is exact. | T |
| REQ-RAID-16 | Owner or officer restores a deleted raid with `RAID_RESTORE` (`raid`); everything counts again. A raid that is not deleted is denied ("not deleted"). A restored raid that was running when deleted stays ended. | T |
| REQ-RAID-12 | Group units are scanned out of combat only; roster changes in combat wait for `PLAYER_REGEN_ENABLED`. | G |
