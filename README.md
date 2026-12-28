# Designflaw <TBD> Loot

A guild loot addon for **WoW Forever** (client 1.60.x, `## Interface: 16001`). Members keep BiS lists, loot
priority follows raid attendance and items already received, and all data syncs over the guild addon channel.

- Each roster member lists 5 BiS items (the number is a setting). The lists are unordered and permanent;
  removing an item needs a reason and an officer's approval, and is impossible once the item has dropped.
- Priority = attendance tier + BiS items received + new-raider penalty. The lowest number wins and ties roll.
- Attendance is tracked automatically when 15 or more raid members are from the roster's guild. Bench counts.
- Master-loot assistance, roll requests, and two group-loot modes (prio gate, officer collects).
- Every change is an event in an append-only log that every client replays the same way. Permission checks run
  during replay, and a per-stream hash chain makes tampering visible.
- Raid history with officer corrections, an in-game audit log, and a test mode for 2–3 players.
- View-only rosters on twinks: a character off the roster sees the roster of another character on the same account.
- German and English.

Type `/tbd` in game for the commands. The addon folder is `Designflaw TBD Loot`.

## Development

- `Core/` holds all the rules and uses no WoW API. `Game/`, `Comm/` and `UI/` are the WoW layer.
- `specs/` lists the requirements (`REQ-<AREA>-<NN>`). Code and tests refer to these IDs.
- Offline tests: `python tests/run.py` (needs `pip install lupa`). In game: `/tbd selftest`.
- `media/` holds the project logo and the script that draws it (`python media/logo.py media/logo.png`, needs Pillow).

## Releases

Push a tag such as `v0.2.0` and GitHub Actions packages the addon with the
[BigWigs packager](https://github.com/BigWigsMods/packager) and uploads it to CurseForge as a WoW Forever file.
Tags with `alpha` or `beta` in them are released as alpha or beta. The release notes come from
[CHANGELOG.md](CHANGELOG.md); add the new version's section there before tagging.

## License

MIT, see [LICENSE](LICENSE). The bundled libraries in `Libs/` keep their own licenses (Ace3: BSD, LibDeflate: zlib).
