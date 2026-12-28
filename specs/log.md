# Event log, ordering, replay (REQ-LOG)

## Event format

```
{ a = author ("First Last"), s = stream token (hex; absent before 1.6), n = counter in the stream (1, 2, ...), l = Lamport clock, t = author's server time (unix s),
  p = hash of the stream's event n-1 ("" for n = 1), k = kind, d = data table, h = hash of all fields above }
```

Stream key = `a .. "~" .. s`, or just `a` for events without a token. Event id = stream key `.. "#" .. n`.

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-LOG-01 | The log is append-only: an event, once stored, is never edited or deleted. Corrections are new events. | T |
| REQ-LOG-02 | A new local event gets `n` = highest counter known in its stream + 1 and `l` = highest Lamport known + 1. | T |
| REQ-LOG-03 | Every received event raises the local Lamport clock to at least its `l`. | T |
| REQ-LOG-04 | Global order is (l, a, s, n, h) ascending; byte order compares strings, a missing `s` comes first. | T |
| REQ-LOG-05 | `h` is a deterministic hash of a canonical encoding of (a, s, n, l, t, p, k, d): table keys sorted, types tagged, a missing `s` left out (so older events keep their hash). Same event gives the same hash on every client. | T |
| REQ-LOG-06 | An incoming event whose `h` does not match its content is rejected and counted as tampered. | T |
| REQ-LOG-07 | `p` must equal the hash of an event n-1 of the same stream. A mismatch is a **chain break** and is shown in the audit log. The event is still kept. | T |
| REQ-LOG-08 | Two different events with the same id (a **fork**, or double number) are both kept and **both take effect** in the replay, on every client the same way (changed 2026-12-28; before, only the lower `h` counted and the other was lost). The one with the lower `h` has the plain id, the others `id~h`. The audit log says how many double numbers were merged. | T |
| REQ-LOG-09 | A known event received again is ignored (idempotent). | T |
| REQ-LOG-10 | State is a deterministic replay of the sorted log. Two clients with the same events get the same state, whatever order the events arrived in. | T |
| REQ-LOG-11 | Each event's permissions are checked during replay against the state at that point. A denied event stays in the log with a verdict and the reason; it changes nothing. | T |
| REQ-LOG-12 | Malformed events (wrong field types, unknown kind) are kept but get the verdict `invalid`. | T |
| REQ-LOG-13 | The log checksum is a hash over all event hashes in global order (every event of a double number included), plus the event count. | T |
| REQ-LOG-14 | The hash needs no bit library: two polynomial hashes mod primes below 2^31, 16 hex characters. It detects accidents and casual edits, not a determined attacker. | T, R |
| REQ-LOG-15 | The game layer may author events only after the first sync round after login: a peer has nothing new, or everything requested has arrived. Without an answer it starts after 20 s; while requested events still arrive, up to 40 s later. | G |
| REQ-LOG-16 | The log is stored per guild in `TBDLootDB.guilds[guildName]`; derived state is not stored. | R |
| REQ-LOG-17 | **Own stream per installation** (user, 2026-12-28: players use several PCs). Each installation numbers a character's events in its own stream, whose token (the server time in hex when it started) is kept in `runtime.streams[author]`. Two PCs therefore never use the same number, whatever they have synced. Events without a token are from before 1.6 and stay valid. | T |
| REQ-LOG-18 | **Continuing a stream.** After a `/reload` the stream goes on. After a login the saved data may be older than what others have (crash, copied or restored WTF folder), so it goes on only once a peer's message proves it (same checksum, or same counter and digest for this stream); otherwise the first event starts a new stream. Clearing the log at logout (REQ-SYNC-13) forgets the token too. | T, G |
| REQ-LOG-19 | **No delete events** (2026-12-28; the user asked about owner delete requests). A client that was offline would bring deleted events back, and hash chains would break. Double numbers are merged (REQ-LOG-08), repeats avoided (REQ-ITEM-23, -24) and grouped (REQ-UI-27) instead. | R |

## Event kinds

| Kind | Data | Who may | Area |
| --- | --- | --- | --- |
| `ROSTER_CREATE` | `guild`, `settings?` | anyone, if no roster exists | roles |
| `ROSTER_DELETE` | – | owner | roles |
| `OFFICER_ADD` / `OFFICER_REMOVE` | `player` | owner | roles |
| `OWNER_TRANSFER` | `to` | owner, `to` must be an officer | roles |
| `SETTING` | `key`, `value` | owner, officer | roles |
| `BIS_ADD` | `item` | self (own list) | bis |
| `BIS_REMOVE_REQ` | `item`, `why` (reason; missing in events from before REQ-BIS-16) | self (own list) | bis |
| `BIS_REMOVE_OK` | `req` (event id of the request) | owner, officer, not the requester | bis |
| `BIS_REMOVE_CANCEL` | `req` (event id of the request) | the requester | bis |
| `BIS_REMOVE_DECLINE` | `req` (event id of the request) | owner, officer, not the requester | bis |
| `RAID_START` | `mode?` (`gate`/`collect`), `lead?` (raid id = this event's id) | owner, officer | raid |
| `RAID_MODE` | `raid`, `mode`, `lead` | owner, officer; running raid | loot |
| `ROLL_RESULT` | `raid`, `item`, `kind`, `allowed?`, `rolls`, `winner?`, `count?`, `sure?`, `winners?`, `replaces?` | owner, officer | loot |
| `ROLL_WINNERS` | `raid`, `roll` (event id of the `ROLL_RESULT`), `winners`, `out?` | owner, officer | loot |
| `WRONG_NEED` | `raid`, `item`, `player`, `allowed` | owner, officer | loot |
| `RAID_CLOSE` | `raid` | owner, officer | raid |
| `ATTEND` | `raid`, `players` (non-members are skipped) | anyone | raid |
| `BENCH` / `UNBENCH` | `raid`, `player` | owner, officer; a member for themselves while the raid runs (REQ-RAID-17) | raid |
| `LOOT_RECEIVE` | `raid`, `item`, `player`, `seq`, `how` | anyone | items |
| `LOOT_ASSIGN` | `raid`, `item`, `player`, `seq` | owner, officer | items |
| `TRADE` | `p1`, `p2`, `i1`, `i2` | p1 or p2 | items |
| `PHASE_START` | `name` | owner, officer | items |
| `ATTEND_SET` | `raid`, `player`, `present` (bool) | owner, officer | raid |
| `LOOT_FIX` | `key` (copy key), `player?` | owner, officer | items |
| `LOOT_ADD` | `raid`, `item`, `player` | owner, officer | items |
| `RAID_DELETE` / `RAID_RESTORE` | `raid` | owner, officer | raid |
| `RAID_ATTENDANCE` | `raid`, `counts` (bool) | owner, officer | raid |
| `MEMBER_ADD` | `players` (1–40 names) | owner, officer | roles |
| `MEMBER_REMOVE` | `player` | owner, officer | roles |
| `OTHER_IGNORE` | `item`, `ignored` (bool) | owner, officer | items |
| `OTHER_REMOVE` | `key` (copy key or id of an `OTHER_ADD`), `player`, `removed` (bool) | owner, officer | items |
| `OTHER_ADD` | `player`, `item` | owner, officer | items |
