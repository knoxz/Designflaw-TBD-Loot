# Guild sync (REQ-SYNC)

Transport: AceComm prefix `TBDLoot`, channel `GUILD`. Payload: AceSerializer → LibDeflate deflate →
`EncodeForWoWAddonChannel`. AceComm splits messages over 255 bytes; ChatThrottleLib throttles.

## Messages

| Type | Fields | Meaning |
| --- | --- | --- |
| `S` summary | `v` protocol, `sum` = { [author] = { n = highest contiguous counter, d = digest of events 1..n } }, `c` checksum, `cnt` | "this is what I have" |
| `R` request | `to` (target), `a` author, `f` from, `u` up to | "target, send me these" |
| `E` events | `evs` = list of events | events, original or forwarded |
| `P` ping | `id` | "everyone, report your checksum" |
| `C` checksum | `id`, `c`, `cnt`, `ver` | reply to a ping |

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-SYNC-01 | A new local event is broadcast as `E` at once. | G |
| REQ-SYNC-02 | A summary is broadcast 10 s after login, every 5 minutes, and when a raid starts. | G |
| REQ-SYNC-03 | For each author where a remote summary has a higher `n`, the client requests `local n + 1 .. remote n` from the summary's sender. | T |
| REQ-SYNC-04 | For each author with equal `n` but a different digest, the client requests the whole range `1 .. n` (fork or chain difference). | T |
| REQ-SYNC-05 | Only the addressed target answers a request; it sends the events it has, in batches, on GUILD so all clients benefit. Any client may forward any author's events. | T |
| REQ-SYNC-06 | When a remote summary is behind the local one, the client answers with its own summary at most once per 30 s, so the other side can request. | T |
| REQ-SYNC-07 | Forwarded events are verified like original ones (hash, chain); a relay cannot alter them unnoticed. | T |
| REQ-SYNC-08 | Starting a raid sends a summary and a ping. The raid tab lists every reply with checksum, event count and version, and marks mismatches. | G |
| REQ-SYNC-09 | `SendAddonMessage` throttle results are retried by ChatThrottleLib; a failure shows in `TBDLootDB.dev.log`. | G |
| REQ-SYNC-10 | Messages from other guilds or with a newer protocol than known are ignored. | R |
| REQ-SYNC-12 | Roster data is for insiders only (REQ-ROLE-13; user, 2026-12-12). A client answers a request (`R`) or a ping (`P`) only if it is an insider itself and the sender is an insider in its state. Before a roster exists everyone is served. | T |
| REQ-SYNC-13 | An **outsider** client (a roster exists, I am not an insider) shows no roster data, only a "not on the roster" notice; it authors no events and answers no requests. It still sends summaries and accepts events, so it catches up once it is added. At logout it clears the guild log from SavedVariables and keeps a marker `runtime.outsider`. | T, G |
| REQ-SYNC-14 | A client with an empty log never offers "create roster" while the marker is set or another client's summary shows events. | T, G |
| REQ-SYNC-15 | The author of a `MEMBER_ADD` sends a summary right after it, so added players who are online catch up at once. | G |
| REQ-SYNC-16 | This is a soft limit: the GUILD channel is readable by every guild member, so a modified addon could read the data. The user chose this over whisper-only sync (2026-12-12). | R |
| REQ-SYNC-11 | Whether addon messages work inside raid instances on Forever is checked in game (G-07). If they do not, the summary at raid close and on leaving the instance catches up. | G |
