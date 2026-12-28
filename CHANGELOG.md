# Changelog

## 1.8.0 (2026-12-28)

- New column "Bench" in the Roster tab: how often each player was on the bench, over all raids, also those that don't
  count for attendance. Hover the number to see the dates, the raids without bench and the raids missed. It is for
  information only and never changes the prio.
- The Roster tab can be sorted: click the header "Player", "Bench", "Other" or "Prio", and click again to reverse the
  order.
- The main window is a little wider to make room for the new column.

## 1.7.1 (2026-12-28)

- Fixed: "Show removed and ignored" in the window with a player's "Other" items listed every ignored item for every
  player. It now shows only the ignored items that player received, with the date. The full list of ignored items is
  still in the Manage tab.

## 1.7.0 (2026-12-28)

- Asking for an item to be removed from your BiS list now needs a reason. Officers see it in the Manage tab before they
  decide, and it stays in the Log.
- Once an item has dropped in a raid of the current phase, it can't be removed from any BiS list any more, no matter
  who got it. Removals approved before this update stay valid.
- New column "Other" in the Roster and Loot tabs, also shown in the loot panel: how many items a player received this
  phase outside the prio. Hover the player to see the items and when they got them. The number is for information only
  and never changes the prio.
- Click the "Other" number for the full list. Officers can remove single entries there, add missing items, and ignore an
  item for all players, for example crafting materials. Everything can be undone.
- The Manage tab has a new section "Ignored items" to add items to that list or count them again.
- Twinks can look at the roster: on a character who isn't on the roster, the addon shows the roster of your other
  character as "View only", also in another guild or without a guild. Log in once with your main on this version first.
- Logging in with a twink no longer deletes your main's saved roster data.
- **Everyone should update**, officers above all: older versions don't know the new rules for removals and the changes
  to "Other" items, so they can show different BiS lists. Restart the game after updating, `/reload` is not enough.

## 1.6.0 (2026-12-28)

- **Everyone must update.** Players on 1.5.1 or older no longer receive changes from updated players: no raid starts,
  no loot, no BiS changes. The sync list shows them as "addon outdated".
- Playing the same character on several PCs no longer causes forks in the log. Each PC now numbers its events
  separately, also after a crash or with a copied WTF folder.
- Existing forks repair themselves after the update. Until now only one of two events with the same number counted; now
  both do, so roll-off results that had gone missing show up again.
- Each drop and each trade is normally recorded once instead of by every officer's addon and the receiver's. Another
  addon steps in only if that report is missing.
- The Log tab groups repeated reports of the same drop or trade into one row ("5x"). Hover it to see who else reported
  it, or click "Show repeats" to list every event.
- After login the addon waits for missing data to arrive before you can make changes.

## 1.5.1 (2026-12-22)

- Scroll bars now work with the mouse in every tab: drag the violet bar, or click above or below it to jump there.
  Before, only the mouse wheel scrolled.
- Scroll bars are easier to hit, and they light up when you point at them.

## 1.5.0 (2026-12-20)

- Attendance shows real numbers from the first raid on, instead of 0 % during the first weeks of a phase.
- In the first weeks of a phase attendance is shown but doesn't affect the prio yet: everyone is Tier 1, and the
  percentage is dimmed. Once those weeks are over, every raid in the window counts for the tier, the first weeks
  included. The setting in Manage is now called "Tier 1 weeks at phase start".
- Officers can leave single raids out of attendance, for example raids on holidays: select the raid in the Raids tab
  and click "Doesn't count" ("Count again" undoes it). Such a raid counts neither for nor against anyone; its loot
  still counts. It is marked "not counted" in the raid list and its header.
- A player with no counted raid yet shows "–" instead of "0 % (0/0)".
- Fixed: the addon window and the load message showed an older version number than the addon list.
- Everyone should update: older versions ignore raids marked as not counting, so their attendance and prio differ.

## 1.4.0 (2026-12-18)

- Several copies of one item (tier sets, double drops) are rolled out together: one roll, and the highest rolls win
  one copy each. This works for "Roll on the spot", "Hold and roll later" and "Officer collects". The loot panel and
  the Loot tab show such an item once as "2x [Item]", and raid chat and the roll popup say how many copies there are.
- For a listed item, the best prio still goes first: whoever has a better prio gets a copy without rolling, the next
  prio group rolls for the rest. If there are enough copies for everyone with the best prio, the button reads
  "Assign without a roll".
- On a tie, only the tie for the last copy is rolled again; players above it keep their win. If fewer people roll than
  there are copies, the rest goes to the disenchanter, if one is set.
- When you hold the items, each winner's line in the Loot tab has its own "Trade" button.
- Officers can change the winner, for troll rolls or players who don't want the item after all: "×" strikes a winner
  and the next highest roll moves up, "+" makes someone else the winner. In the Raids tab, click a name in an opened
  roll-off, or use "Other player ..." for someone who didn't roll; this also works after the raid. The new winner is
  posted in raid chat and recorded. An item already handed out still has to be traded.
- Fixed: two copies of the same item given to yourself to roll out later were only partly marked as held.
- Everyone who hands out loot should update: older versions ignore winner changes and see only one winner.

## 1.3.0 (2026-12-15)

- New optional armor class rule, off by default: a checkbox under Settings in Manage. Players may list armor of a lower
  armor class, but a player whose own armor class matches the item goes first, even with a worse prio. Cloaks, weapons,
  shields, off-hands, jewelry, trinkets and relics are exempt.
- The addon warns and the officer decides. If an item has both a matching and a non-matching candidate, the loot panel
  and the Loot tab name both sides, and the Loot tab marks whose armor class matches.
- "Give" to a non-matching player asks first. "Distribute all" leaves such an item in the loot window, unless it would
  go to a matching player, and says why in chat.
- Prio numbers, their order and who may roll or Need don't change. With group loot in "Prio gate" mode, a matching
  player with a worse prio still can't Need.
- Everyone who hands out loot should update: older versions don't show the warnings.

## 1.2.0 (2026-12-15)

- The first weeks of a phase no longer count for attendance, neither for nor against anyone, because the raid is new
  then. New setting in Manage: "Uncounted weeks at phase start" (default 2, 0 turns it off). Before the first phase,
  the weeks start with the roster's first raid. The Raids tab marks raids that don't count.
- Attendance affects the prio only once the counted raids go back far enough, so missing one of two raids no longer
  costs a tier. Until then everyone is Tier 1. New setting in Manage: "Attendance matters after (weeks)" (default 4,
  0 turns it off). The percentage still shows, dimmed, and hovering a player shows from when it counts.
- Both settings also apply to raids you already did, so tiers can change right after the update.
- Everyone should update: older versions ignore the new settings and calculate a different prio.

## 1.1.0 (2026-12-13)

- Master loot can now be handled two ways, chosen in Manage per raid: "Roll on the spot" (as before) or "Hold and
  roll later". With "Hold and roll later", an item with exactly one best-prio player goes straight to them; everything
  else goes to the master looter, who rolls it out later. "Distribute all" in the loot panel hands out the whole loot
  window this way. Held items count as received for nobody until they reach the winner.
- Held items show up in the Loot tab's item strip, ready for "Request rolls". Items you already gave yourself can be
  marked as held afterwards with "Hold" in the Raids tab; "Keep" records an item you won yourself.
- "Trade to <name>" opens a trade with the roll-off winner, and whenever a trade opens with a player you owe items to,
  the addon puts those items into the trade window. It never clicks "Trade" for you.
- Disenchanter: officers can name one per raid in Manage. Items nobody rolls on, group-loot items everyone passed on,
  or any item sent with the new "DE" / "Disenchant" buttons go to them. Disenchanted items count for nobody.
- Loot panel: a "Me" button on every item gives it to yourself (held for a roll-off unless it is yours by prio).
- Manage tab: the loot rules (group loot, master loot, loot officer, disenchanter) now sit in labelled rows with an
  explanation each, the mode buttons take effect at once while a raid runs, and a group leader gets a
  "Make me master looter" button. Typed names in the loot officer and disenchanter fields no longer vanish.
- Raids tab: each item shows who has it now; hover it to see how it got there (drop, roll-offs, trades,
  corrections, disenchanting) and whose BiS list it was on.
- Everyone should update: older versions don't understand held and disenchanted items and will show a sync mismatch.

## 1.0.0 (2026-12-13)

First full release.

- Players can put themselves on the bench while a raid is running: "Sign onto bench" in the top right of My BiS, or
  `/tbd bench`. It works at any time during the raid, in the group or not, but only for roster members. Bench counts
  as attended. Use the same button (now "Leave bench") or `/tbd bench` again to leave the bench while the raid runs.
  Officers can still correct a player's attendance afterwards.
- Everyone should update: older versions don't accept self-bench entries and will show a sync mismatch.

## 0.1.13-beta (2026-12-12)

- Officers and the owner now see exact sync numbers when hovering the footer sync line and in Manage → Sync: your own
  event count, and for each online player their count and the gap ("118 of 146, 28 missing"), whether events are
  arriving right now ("receiving, 20 to go") or how long nothing has changed, when they were last heard from, and
  their addon version. While your own client catches up, the footer adds "(N to go)". Other players keep the plain view.
- Catching up is faster and more reliable: a client asks for missing data once instead of from every player who
  answers, asks again by itself if nothing arrives for 20 seconds, and answering a "Sync now" ping with different data
  now starts the catch-up. Waits that could last up to 5 minutes are gone.
- Sync messages sent during a boss fight wait until the fight ends instead of getting lost.
- The debug log (`/tbd debug`) records received sync messages, to track down players who don't catch up.

## 0.1.12-beta (2026-12-12)

- Loot panel next to the loot window: each item now shows its full name, a status line (best prio or free roll,
  seconds left while rolling, then the winner or tie) and one line per candidate with prio, name, roll and a
  "Give" button. Officers can hand items out with master loot without opening "Details". Giving to anyone other
  than the winner (or the only best-prio player) asks first.
- Every item name shows its tooltip on hover, wherever it appears (My BiS, Loot tab, Raids, Manage, Log, loot panel,
  roll popups, dialogs). Shift-click puts the link in the chat box.
- Roster tab: long BiS lists no longer break the row. Extra items go into a "+n" chip that opens the full list.
- Manage tab: every setting, the group-loot mode and the loot officer field explain themselves on hover (range,
  default, current value).
- Raids tab: roll-offs are compact rows; click one to see every roll in a grid with the winner highlighted. Traded
  items name their current holder, and long BiS lines wrap instead of being cut off.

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
