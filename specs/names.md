# Player identity (REQ-NAME)

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-NAME-01 | The canonical player id is `"First Last"` (one space). All events and stored data use it. | T |
| REQ-NAME-02 | `"First-Last"` normalizes to `"First Last"`. | T |
| REQ-NAME-03 | `"First-Last-ServerLabel"` and `"First Last-ServerLabel"` normalize to `"First Last"` when the label matches the server label (spaces, hyphens and case ignored). | T |
| REQ-NAME-04 | Leading/trailing spaces are trimmed and repeated spaces collapse to one. | T |
| REQ-NAME-05 | A bare first name stays as it is in Core. The game layer resolves it to `"First Last"` if exactly one group member has that first name. | T, G |
| REQ-NAME-06 | Whisper/invite/mail targets use `"First-Last"`; `Unit*` and group functions use `"First Last"`. | T |
| REQ-NAME-07 | GUIDs and `GetRealmName()` are never part of identity. | R |
| REQ-NAME-08 | Non-string or empty input gives `nil`. | T |
