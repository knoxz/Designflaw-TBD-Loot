# BiS lists (REQ-BIS)

| ID | Requirement | Verified |
| --- | --- | --- |
| REQ-BIS-01 | A player adds items to their own list with `BIS_ADD`, at most `bisSize` items. | T |
| REQ-BIS-02 | Items have no order; all count the same. | T |
| REQ-BIS-03 | Adding is allowed at any time except while a raid runs; adding late has no prio effect. | T |
| REQ-BIS-04 | Adding an item already on the list is denied. | T |
| REQ-BIS-05 | Entries are permanent: no swap. Received items stay on the list. | T |
| REQ-BIS-06 | Removal needs `BIS_REMOVE_REQ` by the player, then `BIS_REMOVE_OK` by one officer or the owner. One approval is enough. | T |
| REQ-BIS-13 | The requester cancels their own pending request with `BIS_REMOVE_CANCEL`. Nobody else may cancel it, and a request that is approved, lapsed or already cancelled can't be cancelled. After a cancel, the item stays on the list, approval is no longer possible, and a new request is allowed. | T |
| REQ-BIS-14 | One officer or the owner declines another player's pending request with `BIS_REMOVE_DECLINE`. Raiders can't decline, and nobody declines their own request (they cancel it, REQ-BIS-13). Only pending requests can be declined. After a decline, the item stays on the list, approval is no longer possible, and a new request is allowed. | T |
| REQ-BIS-07 | **Assumption:** nobody approves their own removal request. | T |
| REQ-BIS-08 | A request for an item not on the list, or a second pending request for the same item, is denied. | T |
| REQ-BIS-09 | `BIS_ADD` while a raid runs (in log order) is denied. The lock ends with `RAID_CLOSE`. | T |
| REQ-BIS-10 | A new phase empties all lists; pending requests lapse. | T |
| REQ-BIS-11 | The UI loads item data asynchronously (`Item:CreateFromItemID(id):ContinueOnItemLoad`), so uncached items work. | G |
| REQ-BIS-16 | A removal request carries a **reason** (`why`, user, 2026-12-28): 1-400 bytes, not only spaces, no control characters and no pipe character (so it can't hold links or colour codes). A malformed one is invalid. A request without `why` (older addon) counts only until the log holds a member's first request with a reason; after that it is denied ("reason missing"). The UI asks for the reason, at most 100 letters, and "Yes" stays disabled while it is empty. | T |
| REQ-BIS-17 | An item that has **dropped** can't be removed (user, 2026-12-28): `BIS_REMOVE_REQ` is denied ("item dropped"), and so is `BIS_REMOVE_OK` for a request made before the drop, which stays pending until it is declined or cancelled. Dropped = a copy of the item exists from a raid of the current phase, whoever got it and whether or not anyone listed it. Not counted: copies of a deleted raid, and copies corrected to "nobody" (REQ-ITEM-17). **Assumption:** drops of earlier phases don't count, because a new phase empties all lists. | T |
| REQ-BIS-18 | REQ-BIS-17 is not applied to requests without a reason (older addon) in the replay, so removals approved before the rule stay valid. The UI still offers no "Approve" for them once the item has dropped. | T |
| REQ-BIS-12 | A list can't be changed without a roster. | T |
| REQ-BIS-15 | Only roster members may `BIS_ADD` or `BIS_REMOVE_REQ` (REQ-ROLE-11); others are denied with "not on roster". | T |
