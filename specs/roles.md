# Roster, roles, settings (REQ-ROLE)

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-ROLE-01 | `ROSTER_CREATE` makes its author the owner. It is denied while a roster exists. One roster per guild log. | T |
| REQ-ROLE-02 | Only the owner may `ROSTER_DELETE`. Deleting resets all derived state (roles, lists, raids, items, phases); the log keeps everything. A new roster may then be created. | T |
| REQ-ROLE-03 | Only the owner may add or remove officers. The owner can't be added as an officer. | T |
| REQ-ROLE-04 | Only the owner may `OWNER_TRANSFER`, and only to a current officer. | T |
| REQ-ROLE-05 | **Assumption:** after a transfer the old owner becomes an officer. | T |
| REQ-ROLE-06 | There is no automatic transfer. If the owner leaves the guild, owner-only actions stay impossible; the UI marks the owner as not in the guild. | T, G |
| REQ-ROLE-07 | Roles come only from replaying the log, never from guild ranks. | R |
| REQ-ROLE-08 | Owner and officers may change settings with `SETTING`. Invalid keys or values are denied. | T |
| REQ-ROLE-09 | Everyone can see the roster and every list (no event needed). | G |
| REQ-ROLE-10 | Roster members are an explicit set (user, 2026-12-12). `MEMBER_ADD` (`players`, 1–40 names) by the owner or an officer adds every listed player who is not yet a member; it is denied if none is new. `MEMBER_REMOVE` (`player`) by the owner or an officer removes a member; it is denied for a non-member. The owner and officers are not members automatically. | T |
| REQ-ROLE-11 | Membership controls everything: only members may `BIS_ADD` and `BIS_REMOVE_REQ` ("not on roster"), get attendance from `ATTEND`, be benched, be set present with `ATTEND_SET`, and be loot candidates (REQ-PRIO-01). Cancelling one's own pending request works for anyone. Receivers of items (`LOOT_*`, `TRADE`) may be anyone. | T |
| REQ-ROLE-12 | A removed member keeps their list, attendance and received items in the state; they are not listed and not candidates. A later `MEMBER_ADD` restores everything. A new phase keeps the members; `ROSTER_DELETE` clears them. | T |
| REQ-ROLE-13 | **Insiders** = roster members, the owner and the officers. Before a roster exists, everyone is an insider. | T |

## Settings

| Key | Default | Range | Meaning |
| --- | --- | --- | --- |
| `bisSize` | 5 | 1–20 | BiS items per player |
| `penaltyWeeks` | 4 | 1–52 | X in the new-raider penalty |
| `windowWeeks` | 8 | 1–52 | N, the attendance window (**Assumption:** default 8) |
| `graceWeeks` | 2 | 0–52 | weeks at the start of a phase in which attendance doesn't affect the prio; everyone is Tier 1, the % is still shown (REQ-RAID-18; **Assumption:** default 2) |
| `minWeeks` | 4 | 0–52 | weeks of counted raids before attendance affects the prio (REQ-PRIO-13; **Assumption:** default 4) |
| `minGuild` | 15 | 1–40 | guild members needed in the raid group for attendance tracking |
| `minQuality` | 3 | 0–5 | lowest item quality tracked from raid loot (3 = rare) |
| `armorRule` | 0 | 0–1 | armor class rule (REQ-PRIO-14..16): 1 = on, 0 = off. A checkbox in the Manage tab (REQ-UI-24) |
