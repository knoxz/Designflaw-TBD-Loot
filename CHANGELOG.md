# Changelog

## 0.1.11-beta (2026-12-12)

- The footer no longer shows "Checksum …, N events". It now says whether you are up to date with the other addon
  users online ("Up to date with all 3 online", "Syncing: 2 of 3 online up to date"). Hover it to see each player's
  state. The Manage tab shows the same, with each player's addon version.
- Clients tell each other a few seconds after their data changes, so the sync status stays current.
- The "start a raid?" prompt only comes in a real raid group with 15 or more guild members (also in test mode,
  where it used to pop up solo) and only once per raid group: after Yes or No it stays quiet until you leave the
  group, also across `/reload`. Raids can still be started from the Manage tab at any time.
- "No roster exists" and "not on the roster" notices now cover the whole tab: the buttons behind them are hidden and
  can no longer be clicked.
- Test mode: the Raids tab shows greens and blues (from the quality setting up), not only epics.
- Raids tab: items whose quality is known are now filtered correctly (previously every item showed).

## 0.1.10-beta (2026-12-12)

First public beta for WoW Forever (1.60.x).

- BiS lists: 5 items per roster member (a setting), unordered and permanent. Removing an item needs one officer's
  approval; the player can cancel the request and an officer can decline it. No new items while a raid is running.
- Loot priority: attendance tier + BiS items received + new-raider penalty. The lowest number wins, ties roll, items on
  no list roll main spec before off spec.
- Attendance is tracked automatically when 15 or more raid members are from the guild. Bench counts as attended.
- Raid loot: a panel next to the loot window with candidates, roll requests and master loot, roll popups, and two
  group-loot modes (prio gate, officer collects).
- Loot, rolls and trades are recorded. Trading a BiS item away frees it again.
- New phase: resets received counts and BiS lists, keeps attendance.
- Raids tab with attendance and epic loot per raid; officers can correct raids afterwards or delete test raids.
- Roles: one owner, officers, and a roster member list.
- All data syncs over the guild channel as an append-only event log, with a hash chain per author that makes tampering
  visible. An audit log shows every event.
- Test mode for 2–3 players with a separate log (`/tbd test`).
- German and English.
