# Guild sync (REQ-SYNC)

Transport: AceComm prefix `TBDLoot`, channel `GUILD`. Payload: AceSerializer → LibDeflate deflate →
`EncodeForWoWAddonChannel`. AceComm splits messages over 255 bytes; ChatThrottleLib throttles.

## Messages

| Type | Fields | Meaning |
| --- | --- | --- |
| `S` summary | `v` protocol, `sum` = { [stream key] = { n = highest contiguous counter, d = digest of events 1..n } }, `c` checksum, `cnt`, `ver`, `w` | "this is what I have" |
| `R` request | `to` (target), `a` stream key, `f` from, `u` up to | "target, send me these" |
| `E` events | `evs` = list of events | events, original or forwarded |
| `P` ping | `id` | "everyone, report your checksum" |
| `C` checksum | `id`, `c`, `cnt`, `ver`, `w` | reply to a ping |
| `H` state | `c`, `cnt`, `ver`, `w` | "my log changed, this is my state now" (REQ-SYNC-18) |

`w` (in `S`, `C`, `H`): how many requested events the sender is still waiting for (REQ-SYNC-20).

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-SYNC-01 | A new local event is broadcast as `E` at once. | G |
| REQ-SYNC-02 | A summary is broadcast 10 s after login (with a ping, so peers can confirm the stream, REQ-LOG-18), every 5 minutes, and when a raid starts. | G |
| REQ-SYNC-03 | For each author where a remote summary has a higher `n`, the client requests `local n + 1 .. remote n` from the summary's sender. | T |
| REQ-SYNC-04 | For each stream with equal `n` but a different digest, the client requests the whole range `1 .. n` (double number or chain difference). The digest covers every event of a double number. | T |
| REQ-SYNC-05 | Only the addressed target answers a request; it sends the events it has, in batches, on GUILD so all clients benefit. Any client may forward any author's events. | T |
| REQ-SYNC-06 | When a remote summary is behind the local one, the client answers with its own summary 1–4 s later, at most once per 10 s, so the other side can request. The answer is dropped if another client's summary with the same checksum as this client's arrives first (one answer is enough). | T, G |
| REQ-SYNC-07 | Forwarded events are verified like original ones (hash, chain); a relay cannot alter them unnoticed. | T |
| REQ-SYNC-08 | Starting a raid sends a summary and a ping. The Manage tab shows the sync line (REQ-SYNC-17) and lists every online player with their state and addon version. | G |
| REQ-SYNC-09 | `SendAddonMessage` throttle results are retried by ChatThrottleLib; a failure shows in `TBDLootDB.dev.log`. | G |
| REQ-SYNC-10 | Messages from other guilds or with a newer protocol than known are ignored. | R |
| REQ-SYNC-12 | Roster data is for insiders only (REQ-ROLE-13; user, 2026-12-12). A client answers a request (`R`) or a ping (`P`) only if it is an insider itself and the sender is an insider in its state. Before a roster exists everyone is served. | T |
| REQ-SYNC-13 | An **outsider** client (a roster exists, I am not an insider) shows no roster data, only a "not on the roster" notice; it authors no events and answers no requests. It still sends summaries and accepts events, so it catches up once it is added. At logout it clears the guild log from SavedVariables and keeps a marker `runtime.outsider`. Exception: REQ-SYNC-23. | T, G |
| REQ-SYNC-23 | **Twinks of an insider may view** (user, 2026-12-28). The addon remembers the account's characters (`TBDLootDB.chars`, not synced; a character counts once it has logged in with this version or has written events on this installation). An outsider whose account has another character who is an insider is a **viewer**: it sees the roster view only (REQ-UI-31), and logout keeps the guild log, so a twink no longer deletes the main's saved data. A viewer still authors nothing. It takes events that are broadcast and answers requests from insiders, but others don't know it belongs to an insider and don't serve it, so its data is as of the main's last session plus what it happens to receive; it doesn't repeat unanswered requests. If the last insider character is removed from the roster, REQ-SYNC-13 applies again. | T, G |
| REQ-SYNC-14 | A client with an empty log never offers "create roster" while the marker is set or another client's summary shows events. | T, G |
| REQ-SYNC-15 | The author of a `MEMBER_ADD` sends a summary right after it, so added players who are online catch up at once. | G |
| REQ-SYNC-16 | This is a soft limit: the GUILD channel is readable by every guild member, so a modified addon could read the data. The user chose this over whisper-only sync (2026-12-12). | R |
| REQ-SYNC-17 | The footer shows one sync line instead of a checksum (user, 2026-12-12: "Checksum xxxx, 0 events" confuses people): "Syncing with the guild..." until the first sync round is done (REQ-LOG-15), then "No other addon users online", "Up to date with the other player online" / "Up to date with all N online", or "Syncing: K of N online up to date". Hovering it lists each online player with their state: up to date, catching up (they lack events), has newer data (this client lacks events), different data (same count, other events). Online players are insiders (REQ-SYNC-12) heard from (summary, ping reply or `H`) in the last 11 minutes whom the guild roster doesn't show as offline. No checksum is shown anywhere in the UI. Event counts are shown only to the owner and officers (REQ-SYNC-19; user, 2026-12-12: "for officers, show how far someone is not synced up"); the Log tab keeps the details. | T, G |
| REQ-SYNC-18 | A few seconds after its log changed (coalesced, 3–7 s), a client sends `H` with its new state, so the others' sync lines stay right. A peer whose `H` or ping reply (`C`) differs gets this client's summary 8 s later (at most every 10 s), so the side that lacks events requests them; not if the peer's event count moved in the meantime and it still waits for requested events (it is catching up), and not if another client's summary with this client's checksum arrived in the meantime. Ping replies count for the sync status whoever sent the ping. | T, G |
| REQ-SYNC-19 | **Officer view** (user, 2026-12-12). For the owner and officers, the sync tooltip and the Manage tab show exact numbers: this client's event count and how many requested events it still waits for; for each online player their event count, the difference to this client ("118 of 140, 22 missing" / "12 more" / "same count, other events"), whether they are receiving right now (they wait for requested events and their count moved in the last 20 s) or how long their count has not moved, how long ago they were last heard, and their addon version. The footer adds "(22 to go)" while this client receives. Other players keep the plain view of REQ-SYNC-17. | T, G |
| REQ-SYNC-20 | **No double transfers.** A client remembers each request in flight (author, up to which counter, last progress). A later summary does not request the same range again while that request still makes progress (its author's counter moved in the last 20 s); a request without progress for 20 s is dropped and may be sent again, to whoever sends the next summary; the client then sends its own summary (at most every 10 s) so the others answer. A request is done once the counter reaches its end. | T, G |
| REQ-SYNC-21 | While the client blocks addon messages (`C_ChatInfo.InChatMessagingLockdown`, during boss encounters), sync messages wait and go out in order once it ends. | G |
| REQ-SYNC-22 | **Protocol 2** (streams, 2026-12-28). Clients on protocol 1 (addon 1.5.1 and older) ignore protocol 2 messages, so they get no new events until they update. A protocol 2 client takes their events, requests from them only what it lacks (with `v` = 1), never heals them, and shows them as "addon outdated" in the sync tooltip and the Manage tab. | T, G |
| REQ-SYNC-11 | Whether addon messages work inside raid instances on Forever is checked in game (G-07). If they do not, the summary at raid close and on leaving the instance catches up. | G |
