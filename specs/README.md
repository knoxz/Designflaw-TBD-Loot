# Designflaw <TBD> Loot specs

`CLAUDE.md` holds the rules in prose. These files turn them into numbered requirements that code and tests point to.

- ID format: `REQ-<AREA>-<NN>`. IDs are never reused; a dropped requirement is marked `(dropped)`.
- **Verified by:** `T` = offline acceptance test in `tests/` (also runs in game with `/tbd selftest`),
  `G` = manual in-game check in `ingame-checks.md`, `R` = code review only.
- `Assumption` marks a decision the spec had to make where CLAUDE.md is silent. Each one was reported to the user;
  if the user decides otherwise, change the spec first, then tests, then code.

| File | Area | Prefix |
| --- | --- | --- |
| [names.md](names.md) | Player identity | `REQ-NAME` |
| [log.md](log.md) | Event log, ordering, hash chain, replay | `REQ-LOG` |
| [sync.md](sync.md) | Guild sync protocol | `REQ-SYNC` |
| [roles.md](roles.md) | Roster, owner, officers, settings | `REQ-ROLE` |
| [bis.md](bis.md) | BiS lists | `REQ-BIS` |
| [raid.md](raid.md) | Raids and attendance | `REQ-RAID` |
| [items.md](items.md) | Loot, trades, received counts, phases | `REQ-ITEM` |
| [prio.md](prio.md) | Loot priority | `REQ-PRIO` |
| [loot.md](loot.md) | Loot inside the raid: master-loot help, roll requests, group loot | `REQ-LOOT` |
| [test.md](test.md) | Test mode for 2–3 players, separate test log | `REQ-TEST` |
| [ui.md](ui.md) | UI, slash commands, locales | `REQ-UI` |
| [ingame-checks.md](ingame-checks.md) | Steps only the client can verify | `G-<NN>` |

## Code map

| Layer | Files | Uses WoW API |
| --- | --- | --- |
| Core (rules) | `Core/*.lua` | No. Time, names and game facts are passed in |
| Game adapters | `Game/*.lua` | Yes: events, units, loot, trade |
| Sync | `Comm/Sync.lua` | Yes: AceComm on GUILD |
| UI | `UI/*.lua` (one file per tab) | Yes: own frames via `UI/Theme.lua`, `UI/Widgets.lua` |
| Tests | `tests/*.lua` | No |
