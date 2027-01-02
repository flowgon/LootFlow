<p align="center"><img src="brand/Brilliant.svg" alt="" width="76"></p>
<h1 align="center">LootFlow</h1>
<p align="center"><strong>Gold Farming &amp; Profit Tracker for WoW Forever</strong><br>by flowgon</p>

Track **gold per hour** as you loot, skin or gather in WoW Forever. Plan a dungeon route, time each boss and see what each run earned after supplies. Compare farms at today’s prices or use vendor prices straight away. Auctionator and TradeSkillMaster are optional.

[Install](#install) · [Your first farm](#your-first-farm) · [Dungeon routes](#dungeon-routes) · [Statistics](#dungeon-statistics) · [Commands](#tracker-controls) · [Full gallery](https://www.curseforge.com/wow/addons/lootflow/gallery)

![Panel, Compact and Bar showing the same four Sunken Temple runs, 104g 81s total and 116g 14s per hour.](https://media.forgecdn.net/attachments/2581/458/01-layouts-png.png)

*Four Sunken Temple runs, one session. The cover recreates a player’s result. Dashboard images below use sample data from the v0.2.0 preview.*

## Install

Get [LootFlow on CurseForge](https://www.curseforge.com/wow/addons/lootflow) or install from GitHub with WoWUp.

1. Select **World of Warcraft Forever** in WoWUp.
2. Open **Get Addons → Install from URL** and paste `https://github.com/flowgon/LootFlow`.
3. Install LootFlow from GitHub. Launch the game and type `/lootflow` if the panel is hidden.

Prefer a manual install? Download the asset ending in **`-forever.zip`** from [GitHub Releases](https://github.com/flowgon/LootFlow/releases/latest). Extract it into the Forever client's `Interface/AddOns` folder. The resulting path should end in `Interface/AddOns/LootFlow/LootFlow.toc`. Use the repository URL in WoWUp for automatic update checks.

### Update notices

LootFlow can show a private chat line when someone in your guild, party or raid reports a newer stable version. It waits until you're out of combat and between runs, paused or stopped. Each newer version is announced once across your characters. Type `/lf version` to see your installed version and any newer version observed without sending a request.

**Dashboard → Settings → Tracking → Update notices and version sharing** is on by default for the account. Turn it off to stop sharing and listening for versions and cancel pending notices. This leaves dungeon reset confirmations alone. The addon message contains only the installed version number. Other addons can see the sender. LootFlow saves no names for this feature.

Updates can go unseen when farming solo. A version reported by another player doesn't confirm download availability. Check [CurseForge](https://www.curseforge.com/wow/addons/lootflow) or [GitHub Releases](https://github.com/flowgon/LootFlow/releases/latest) before updating.

## Your first farm

Click **Start** to begin. Click the mint and gold diamond on any tracker to open the dashboard overview. Kill, loot, skin or gather as usual. Hover **GOLD / H** in Panel mode for a breakdown. Click **Pause** for breaks. Hiding the tracker leaves the session running.

| Control | What happens |
| --- | --- |
| **Next Run** · mint skip icon | Starts a new run while keeping the session going. With no kills, coins or items, it restarts only the current run timer. An outdoor run started manually continues into the next instance. |
| **Reset** · circular arrow | Immediately requests an instance reset when outside. Re-enter after a confirmed reset to begin the next run automatically. |
| **Stop** | Ends the session and leaves the result visible. Starting another session replaces the tracker display. Recorded sessions remain in the dashboard. |

**Stop** and **Next Run** ask for confirmation beside the tracker. Tracking continues while you decide. Click **Cancel**, press **Esc**, click away or wait eight seconds to dismiss the question. Automatic run changes continue as usual.

In **Dashboard → Settings → Tracking**, you can turn off either confirmation for your character. Both are on by default. The optional entry reminder and automatic dungeon start both start off. Auto-start takes priority over the reminder.

## What’s new in v0.2.1

- **Dungeon routes** let you save a boss order and see your time at each kill. Choose **Split list** for the whole route or **Next boss** for a smaller companion.
- **Trinket plans** let you assign slots 13 and 14 per boss. Equip a pair once or opt into automatic switching for that character and route.
- **Statistics** includes your current session. Mint **+** counts show what this session adds to your saved runs and boss kills.
- **Loot Feed** adds new coins to the visible coin row and restarts its timer. The tracker and companion now sit behind your bags.
- **Update notices** can tell you privately when someone in your guild or group reports a newer stable version. Manage sharing in **Settings → Tracking**.

## Dungeon routes

**Try it anywhere.** Type `/lf unlock`, choose **Route** and step through the sample with the arrows. Switch between **Split list** and **Next boss** or preview the gear buttons. The sample leaves your gear alone. **Cancel** discards your layout changes.

### Set up a four-boss Maraudon run

1. Open `/lf farms` → **Manage farms**. Select **Maraudon**. If it’s missing, enter the dungeon first. Choose **+ New farm**, name it **Four boss run** and click **Create farm**, or use an existing custom farm.
2. Click **Routes** beside the farm, choose **+ New route** and name it **Landslide First**. Use **+ Add boss** to add **Landslide**, **Princess Theradras**, **Rotgrip** and **Tinkerer Gizlock** in that order. You can also start with **Add all bosses**, remove the ones you skip and drag the rest into place.
3. Leave both slots on **Keep equipped** to track times alone. To plan gear, select a boss and click **Change** beside a slot. **Save route** saves the plan without equipping anything.
4. In Maraudon, click the farm name on the tracker and choose **Start** beside your route. The star makes it the default for this location across characters.

When Landslide falls, his row keeps the elapsed run time at the kill. The companion highlights Princess Theradras and shows her planned trinkets. The run clock keeps ticking. Type `/lf route` to show or hide the companion.

**Auto-equip starts off.** Use **Equip once** for a single step. For automatic swaps, review the [trinket checks and reload behavior](#trinket-switching) before you enable it.

## Dungeon statistics

**How many Maraudon runs did I do in the last three days?** Open `/lf statistics`, select **Last 3 days** and type **Maraudon**. Choose a character or leave **All characters** selected. For a longer stretch, choose **Last 30 days**, **All history** or a **Custom range**.

![Statistics ranks dungeons by run count. Sunken Temple has 277 runs across 79 sessions and 139 recorded kills of Shade of Eranikus.](https://media.forgecdn.net/attachments/2581/487/03-statistics-png.png)

*Of 277 Sunken Temple runs in this sample, 182 have at least one recorded boss kill. The list on the right counts each boss separately.*

**Live totals** include the current session. Open `/lf statistics` while farming. The first tracked kill, successful boss encounter, item or coin inside a dungeon or raid counts that run once. Entering, waiting and paying expenses alone leave it pending. Empty splits stay in the session ledger. Previously saved run counts are unchanged.

Mint **+** numbers show how many runs and boss kills the current session contributed to the totals. **Pause** keeps those gains visible. After **Stop** saves the session, the totals stay in place and the **+** numbers disappear.

Runs belong to the dungeon you visited, independent of farm labels. Skip any boss or kill them in any order. Each successful encounter reported by the game counts once per run while tracking, whoever lands the killing blow. Older runs may lack boss data, and the game may omit encounters. Searching for a boss keeps each matching dungeon’s full run count.

Statistics has independent character and time filters. Dates use the session’s local end time, with the current time standing in for a live session. A custom range includes both entered minutes. Time sums the counted run timers. Scroll the dungeon and boss lists independently.

## Check earlier runs while farming

In **Panel**, click **Runs** above the loot list to compare times, kills and earnings for this session, newest first. Scroll to older runs. The average and fastest times exclude the active or paused run and zero-length runs.

Click a row to see its loot and coins. Use the arrows to browse adjacent runs, **Runs** to return to the list or the current run number to jump back to live loot. **Session** shows everything collected, including drops between runs. The timers and totals above the tabs keep following your live session while you browse.

## How gold per hour works

LootFlow adds looted coins and the value of acquired items, subtracts expenses if deductions are on, then divides by active session time in hours. Time between runs counts. Paused and offline time do not. Selling tracked loot to a vendor adds no extra income.

- **Pricing** — Item overrides take priority over category rules, then quality defaults. The highest available quote within the winning rule applies. Vendor is the fallback. Auction estimates can differ from actual sale proceeds.
- **Item overrides** — Click a loot row to compare unit prices and the recorded price. For example, select TSM Min Buyout for Rugged Leather while leaving other Common items at vendor value. Pricing edits apply to the active session immediately.
- **Disenchanting** — Select TSM Disenchant alongside Vendor to compare estimates on eligible gear, including rings, necklaces and trinkets.
- **Personal value** — Assign a per-item amount to personal drops. It replaces that item's financial price. Toggle inclusion in **Setup → Session**.
- **Expenses** — Enter costs while running. Adding a cost enables deductions. Turning deductions off keeps the entries.

## When an alt resets the dungeon

Keep your session open when you log out inside a dungeon such as Maraudon. Have your party leader reset while you are offline. Log back into the same character inside the dungeon.

With LootFlow on both characters, a same-account leader can leave a reset confirmation in shared saves. On separate accounts, keep the leader online and in the party while the main logs in. LootFlow asks the leader for confirmation by an automatic, targeted addon whisper. The leader replies only for an offline party member after a successful reset. Messages contain a request number and, on success, the reset time and dungeon name. No loot or earnings are sent.

Automatic matching requires a recent reset within the past hour. If the leader logged off, reloaded, or lacks LootFlow, you can still confirm the reset yourself.

If LootFlow asks **Did your party reset the dungeon?** choose **New run** for a fresh copy or **Same run** if you reconnected without a reset. New run records one entry and starts the run clock at login. Session totals and pause state carry over. A UI reload alone never confirms a reset.

Keep using **Reset** outside the dungeon for normal exit and re-entry. **Next Run** splits the timer without using an entry.

## Dungeon entries

The tracker uses this character's visits across all dungeons. Both timers include time offline.

- **Hourly** estimates how many of your five hourly slots remain. A fresh entry uses one slot immediately. LootFlow counts 60 minutes from leaving that copy before it frees the slot.
- **Last 24h** counts fresh entries LootFlow recorded in the past 24 hours. Each entry drops out exactly 24 hours after you entered. The count can exceed 30 and does not reset at midnight.
- **Next entry** shows the next hourly slot due to free up. On your first visit the countdown starts at entry and adjusts to 60 minutes when you leave. If you stay inside for an hour, the estimate reads **Pending** until you leave. Earlier exit timers take priority. A dash means all five slots are free.

For a party reset while offline, LootFlow uses your logout time for the previous copy. Logging back into the same copy or reloading does not add another entry. Older visits without a recorded exit fall back to their entry time.

Hover the entry counters, **Next entry** or the minimap button to see each active hourly slot and when it frees up. The earliest countdown appears first. Hover your gold per hour or total for a breakdown of earnings and costs. Item links still use WoW's own tooltips.

When an hourly lockout expires, LootFlow shows a private chat message with the updated number of available entries. Lockouts that expire together share one message. Alerts work with the tracker hidden or no session running. Login and reload skip past expirations. Alerts are on by default for each character. Turn them off under **Settings → Tracking → Instance entry**.

Declining the session prompt, starting, stopping or clearing a session leaves both counters alone. Returning to the same dungeon within an hour of leaving uses another slot only after a confirmed reset. After that hour, the next entry counts again.

## Dashboard settings

Use **Show tracker** or **Hide tracker** in the sidebar to toggle the tracker while keeping the dashboard open. Your session keeps running.

Open **Settings** from the dashboard or type `/lf settings`. Changes apply immediately. The live preview on **Appearance** renders a separate Sunken Temple example with sample prices, loot and expenses.

- **Tracking** controls dungeon entry, lockout alerts, personal value, tracker confirmations and account-wide update notices.
- **Appearance** controls tracker visibility, layout, scale and opacity. Change the Panel loot list height or choose Bar blocks and labels. Switch between a sample backdrop and the game behind the preview.
- **Appearance → Highlights** adds a silent glow to the visible tracker during a running session. Epic drops glow purple and Legendary drops glow orange by default. Choose a soft glow or just the top edge, adjust intensity and duration (80% and 2.5 seconds by default), or turn off every highlight. **Test** plays an example on the sample tracker without changing your session. These choices apply to this character across Panel, Compact and Bar.
- Optional highlights cover Rare drops, valuable stacks (50g by default, hold Shift to adjust by 10g), gold milestones and a new fastest completed run this session. Choose a milestone every 25g, 50g, 100g (default), 250g, 500g or 1,000g earned before expenses. Personal prices don't count toward gold thresholds. Empty runs and ties don't beat a previous time. When effects overlap, Legendary takes priority, followed by Epic, valuable stacks, Rare, gold milestones and run times.
- Gold and fastest-run captions appear below a tracker in the upper half of the screen and above one in the lower half or at the midpoint. Captions follow the tracker as you move it. The settings preview always shows them above the sample.
- **Font** in Appearance changes LootFlow text for this character. Open the list and type to search WoW fonts and fonts registered by loaded addons through LibSharedMedia. Press Enter to select the first visible match or Escape to cancel. Use **Default** to restore Barlow Semi Condensed. If a provider is missing, LootFlow uses Barlow until the font is available again on login or reload.
- **Pricing → Quality** sets default sources by rarity. To edit an item before farming, enter its ID, drag it from a bag or focus the field and Shift-click an item where supported. Choose **Edit item**.
- **Pricing → Categories** lets you price Herbs, Ore, Skinning, Cloth, Enchanting and Gear across qualities. Choose the sources you want, for example Vendor and TSM Min Buyout for Herbs. **Reset** returns that row to quality pricing.
- **Click a category name** to search its items, exclude a default or restore an exclusion. Gear lists known items. **Add item** accepts a known item, ID or bag link. If another category owns the item, confirm the move so only one category sets its price. **Remove** undoes a custom assignment. **Restore defaults** resets membership for the selected category, including moves, and keeps price sources and individual overrides. These changes apply across characters and leave recorded sessions intact.
- **Expenses** has a preset library, a session ledger and an **Options** tab with a sample calculation.

### Consumables and expenses

1. In **Settings → Expenses → Preset library**, choose **New preset** and name your supplies. Presets are shared across your account.
2. Enter an item ID or Shift-click a bag item, then choose **Add item**. Set the quantity and **Frequency** for each supply. Open **Unit cost** to compare TSM Min Buyout, Auctionator, TSM Market and Vendor prices or enter a fixed cost. **No quote** blocks the charge until a price is available or you choose another source.
3. Optionally assign the preset to a farm and turn on **Charge automatically**. One preset can run automatically per farm. Enabling it mid-session leaves earlier charges alone.
4. In **Session ledger**, select a preset and run to preview missing charges under **To add**. **After Apply** shows projected expenses and net profit. Click **Apply** while running to recheck prices and add eligible supplies for the selected run and current time interval. **Session only** skips run items.

| Frequency | When automatic charges apply |
|---|---|
| **Once per session** | At session start. |
| **Each run** | When a new run begins, including Run 1. |
| **Every X runs** | Starting at Run 1. For example, every 3 runs charges on runs 1, 4, 7 and so on. Restarting an empty timer doesn't advance the count. |
| **Every X minutes** | At session start and every X active minutes afterward. A 30-minute supply appears in the session ledger at 0, 30, 60 minutes and so on. Paused and offline time are excluded. |

Use whole numbers from 1 to 999. Check the first four charges as you type. For interval presets, **Initial cost** combines session start and Run 1. Hover over **Recurring costs** for the split and the schedule for each item. Timed supplies follow the session clock across runs. Each charge keeps its original price. Older builds cannot edit presets containing custom intervals, so back up saved variables before downgrading.

Search farms by name or location. Long farm, preset and run lists support search, the mouse wheel and a draggable scrollbar. **Unassigned** and **Session only** stay at the top of their lists.

Right-click **GOLD / H** on the Panel or open **Setup → Session → Expense ledger** from the tracker. Correct quantities, remove entries or add a manual cost to a run or the session. Recorded unit costs stay fixed when prices or presets change. These are planned costs. LootFlow does not detect consumption.

Enabling automatic charges or adding costs manually turns on deductions. Switching deductions off keeps the ledger and shows gross earnings. Stop freezes the session.

After **Stop**, choose **Clear** to return to an empty tracker. In Bar, use the cross that replaces Stop. In Compact, the cross replaces Next Run after a session ends. Clearing keeps recorded history and instance entry counts.

## Tracker controls

Left-click the mint and gold diamond on the minimap to show or hide the tracker. Right-click to open the dashboard. Drag the button around the minimap to move it. Each character remembers the position and visibility.

Use `/lf` as a shortcut for any command below. If another addon already uses `/lf` at login, use `/lootflow`.

Click the mint window icon on any tracker to choose **Panel**, **Compact**, **Bar** or **Unlock mode**. A check mark shows the current layout. Find the installed version below **Unlock** in the dashboard sidebar when reporting a bug.

Layout commands always show the selected layout. For example, typing `/lf compact` twice leaves Compact visible. Use `/lf toggle` to hide it and bring it back.

| Command | Use it to |
| --- | --- |
| `/lootflow help` or `/lf help` | List commands in your chat window. |
| `/lootflow` or `/lootflow hide` | Show or hide the tracker. |
| `/lootflow toggle` | Toggle the tracker without pausing the session. |
| `/lf settings` | Open dashboard settings. |
| `/lf version` | Show your installed version and any newer version seen locally. |
| `/lootflow setup` | Open pricing and session settings next to the visible tracker when space allows. |
| `/lootflow dashboard` or `/lf overview` | Open the Overview and browse completed sessions. |
| `/lf sessions` | Inspect completed sessions or compare two results head-to-head. |
| `/lf farms` | Rank farms, compare two results and manage profiles by location. |
| `/lf loot` | Search and inspect items collected across completed sessions. |
| `/lf statistics` | See live and saved run counts and boss kills. |
| `/lf route` | Show or hide the Route companion for this character. |
| `/lf gear` | Check the current step and automatic switching status. |
| `/lf gear off` | Turn off automatic switching for the selected route on this character. |
| `/lootflow minimap` | Hide or restore the minimap button. |
| `/lootflow panel` | Browse scrollable loot sorted by combined value, with item tooltips and pricing controls. |
| `/lootflow compact` | Keep both timers, income and entry counts in a small window. |
| `/lootflow bar` | Choose two-level or inline labels. Open the sliders menu and choose **Edit Order** to drag blocks into place. |
| `/lootflow unlock` | Arrange all three trackers, the Loot Feed and the Route companion. Preview a sample route anywhere. |
| `/lootflow home` | Restore the active layout's starting position without touching the session. |

Drag anywhere in the Panel, Compact or route companion header, including the farm name and buttons. The dotted grip marks a safe place to grab. Dragging closes open tracker menus and leaves button actions untouched. A normal click still activates the button. On Bar, drag the left grip to move or the right grip to resize.

**Unlock Mode** shows samples of Panel, Compact, Bar, Loot Feed and the route companion together. Drag a sample to move it or use its lower-right grip to change width. Click a sample to edit it, or select it on the toolbar if two overlap. The other samples dim while you edit and stay clickable. Snap uses 10-unit steps and Nudge moves one unit. Undo works across all five elements. Save keeps your current tracker and visibility preferences. Cancel or Escape discards the layout edits.

The toolbar starts near the top centre of the screen. Drag its **Unlock Mode** title to move it. Each character remembers the toolbar position as soon as you release it, even if you cancel the layout edits.

**Settings → Appearance → Loot feed** lets you choose **Ledger** with icons or **Slim** with smaller text rows. Choose which drops to show, how many rows to keep and when they fade. Each coin pickup adds to the visible coin total and refreshes its timer, even if you looted an item between pickups. Once the row expires, the next pickup starts a new total. Lower **Background opacity** to see more of the game while keeping text and icons clear. **Font outline** defaults to **Thin**. Choose **Thick** for more contrast or **Off** for plain text. You can also move the feed in HUD Edit Mode.

## Saved settings and upgrades

Designed for solo farming. Normal logout and reload save one recovery slot per character. Each character has its own tracker layout and font. Pricing preferences, category membership, expense presets and history are shared across the account.

Upgrading from v0.2.0 keeps your session, saved history, farms and tracker layout. Your routes are shared across your account. Companion placement and automatic trinket switching are specific to each character. Statistics can count identifiable runs from earlier versions. Named boss tracking began in v0.2.0.

Before downgrading, close all clients and back up your LootFlow saved variables. Versions before v0.1.8 cannot edit presets with custom intervals. Versions before v0.1.5 do not save expense presets. Versions before v0.1.2 do not save category rules or membership changes.

## Dashboard and history

Stop a session with loot, coins, kills or expenses to record it. History starts with v0.1.1. Earlier results are not imported. The first dungeon determines the farm, falling back to the starting zone for outdoor sessions. A session counts on the local day it ended. Recorded profit uses the expense setting at stop and excludes personal value. Unpriced drops contribute zero and are flagged. Combined GOLD / H divides recorded profit by total active hours.

The calendar covers this month and the preceding five months. Switch to 7 or 14 days for daily bars. LootFlow remembers the period. Comparisons use the preceding equal number of days. Select a day to see its sessions, scroll the list and click a session for its earnings. Highlights link to records, individual drops by unit value and farms by GOLD / H.

Sessions shares the Overview filters. Sort the recorded list by date, gold per hour, profit or duration. Scroll either side independently. Click a dungeon run to expand its earnings. Time outside runs still counts toward session GOLD / H.

### Compare two sessions

Select a session and click **Compare** to pin it as A. Hover over another session to see the lavender B badge, then click to compare. If Compare is dimmed, widen the filters to include at least two results. **Head-to-head** shows A in mint above B in lavender. **Swap A / B** reverses the gaps. **Change B** keeps A selected. Changing the dashboard filters returns you to the session list.

![Three paired bars compare Sunken Temple with Zul’Farrak. The time gaps are 1m 32s, 1m 31s and 1m 32s.](https://media.forgecdn.net/attachments/2581/491/06-head-to-head-png.png)

*In the Runs tab, Sunken Temple averaged 1m 32s faster per matched run than Zul’Farrak in this sample.*

Switch between **Per hour** and **Total**. Each pair of bars shares a scale within its row. **Loot** compares quantities and sorts by the largest gold differences, excluding personal items. A dash means the item was absent from that session. **Breakdown** shows where earnings came from and what each session deducted.

**Runs** compares times by run number. Scroll through the runs with the mouse wheel. The summary stays visible below the list and shows each session’s average, fastest and slowest times across all its timed runs. The pace gap averages only matched, timed runs. Both results use the same pricing mode. Comparing sessions stays local and leaves your tracker and history unchanged.

**Today's prices** estimates the selected result using the original winning source for each batch. Missing quotes keep their recorded value. Check Loot for changes and partial estimates. History and expenses stay unchanged.

Hover a row in **Loot** for the game tooltip. New drops keep their item reference through reloads. Older records use the base item when the original variant is unknown.

**Share** prepares a chat draft with recorded financial results. Check the destination and press Enter to send it. **Delete** permanently removes the selected session after confirmation, including its runs and loot. It leaves the active tracker and instance limits alone.

### Farms and routes

**Farms** ranks results by recorded net profit divided by total hours. Filter by dungeon or outdoor farming. Select a row to see the largest item price changes, then use Compare to see two farms side by side. A star marks an estimate with missing quotes. Percentage change is shown for positive recorded rates.

**Manage farms** lists the current location and locations in history or saved profiles. Each location has an automatic farm. Add custom profiles to separate activities at the same location. Renaming a custom farm updates its label across history. Only farms with completed results appear in rankings.

For example, while in Felwood, open `/lf farms` and choose **Manage farms → Felwood → + New farm**. Enter **Herbalism** and click **Create farm**. You can delete an unused custom profile after confirmation. Deleting a default restores the automatic farm.

**Farm & route** appears when you have a custom farm here. Click the location on Panel, Compact or Bar, or choose **Change** on the dungeon entry reminder. Click a row to select it once, **Start** to begin immediately, or the star to set the account default for this location. Automatic dungeon start uses the default without asking.

You can switch farms or routes while running or paused until the session records its first kill, boss credit, item or coin. A new run keeps that choice. Existing expenses stay on the ledger and prevent another starting charge. If the ledger is empty, the new farm’s automatic starting preset applies when running. Stop the session before changing a plan after activity.

In **Manage farms**, click **Routes** beside a custom dungeon farm, then **New route** or **Edit**. Name the route. Use **Add boss** to pick individual bosses, or **Add all bosses** on an empty list and remove the ones you skip. Drag rows or select a boss and use the arrows. The trinkets move with the boss.

Choose **Change** on slot 13 or 14 to pick a trinket. Your equipped trinkets stay at the top, labeled by their current slot. Pick either one or a trinket from your bags to fill only the slot you opened. **Use equipped** copies both current slots. **Clear** means leave that slot alone. **Preview** shows the order and opening pair. **Save route** shares the plan across your account. Existing sessions keep their original plan. Statistics counts kills independently of the route.

### Trinket switching

**Automatic trinket switching** starts off for each character and route. Check the assignments, click **Auto-equip off** to turn it on, then **Save route**. Saving leaves your gear alone. Start a fresh dungeon run with that route selected to equip the opening pair. Swapping may start a cooldown on use effects. LootFlow never activates them.

After a confirmed route boss kill, LootFlow waits for combat and lockdown to end before preparing the following boss. Skipping ahead advances the plan. Extra bosses and earlier kills leave it alone. The final set stays equipped until a new run. Resuming, reloading or switching routes mid-run won't trigger an opening swap.

Keep both slots filled. Each replacement must be a single bound, unlocked trinket in your bags. Moving a trinket from the other equipped slot is unsupported. LootFlow checks the pair first, skips matching slots and verifies each change. A manual trinket change, interrupted swap or failed check stops automatic switching. Check both slots if interrupted. There are no automatic retries or rollbacks.

Use `/lf gear` to check the current step and switching status or `/lf gear off` to turn off automatic switching for that route on this character. Split tracking continues.

### Route companion

The companion appears alongside Panel, Compact or Bar when you run a saved route in its dungeon. Use the layout icon in its header to choose a view for this character.

- **Split list** is the default. It highlights the next boss and shows cumulative times beside completed bosses.
- **Next boss** shows the next encounter, run clock, progress and previous split in a smaller panel. Mint segments mark credited bosses and gold marks the next one. Hover the trinket icons to see names or click them to expand the plan.

Drag the route header to position it independently. **Follow tracker** toggles movement with the tracker from the current position. For example, drag the companion below the tracker, then turn on **Follow tracker** to keep that gap as the tracker moves. **Reset route position** restores default tracking and placement while keeping your view, width, scale and background.

Both views show the planned trinkets. **Trinkets verified** confirms equipment, even while use effects are on cooldown. Hover a failure status for details.

When automatic switching is inactive, use the companion outside combat in a running session.

- **Equip once** equips the highlighted boss’s assigned slots and leaves automatic switching inactive. You can use it with auto-equip off.
- **Resume auto-equip** checks the highlighted step, equips any changes now and continues after future boss kills. It requires auto-equip already enabled for this character and route. After a reload, progress returns and switching stays inactive until you resume or start a fresh run.

Both buttons use the same equipment checks as automatic swaps. They hide when the route ends. If LootFlow cannot verify an equipment request, check both slots manually. Further requests are blocked for that run until a reload or new run.

Each split is the active run time at the first confirmed kill. Pauses stop the clock. Extra bosses leave the list alone. Skipped bosses keep their place and can still earn a time later. The finish clock holds the split for the last planned boss while the tracker continues. Scroll longer lists with the mouse wheel. A check with a dash means a kill was recorded without a time.

Use the tracker layout menu or `/lf route` to toggle the companion for this character. Hiding it leaves timing and automatic switching running.

**Try a route anywhere.** Type `/lf unlock` and choose **Route** or click the layout icon on the sample companion. You can switch views, drag the header, adjust size and background, and set **Follow tracker** relative to the tracker marked **ACTIVE**. **Reset route position** keeps your appearance settings. **Reset layout** also restores the default size and appearance.

Use the sample arrows to step through a simulated Maraudon run. **Preview gear buttons** shows the space needed after a reload. Equipment switching is disabled in Unlock Mode. **Save** keeps your layout choices for this character. The sample progress and button preview are temporary. **Cancel** or Escape discards the edits.

The Forever dungeon catalogue uses in-game portraits. Group encounters show one member. Additional encounters from saved history may have a generic icon. Display IDs and encounter references adapted from [EG Link](https://github.com/JIVESCORP/eg-link-output-wowf). Data from [Efficient Games](https://efficient.games), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Click a numeric column heading to sort Rankings and click again to reverse the order. In Compare, click a farm name to choose from the list. Mint highlights the higher result on each comparable earnings row.

### Loot

**Loot** groups identical drops across the selected period, character and farm. The four totals reflect those dashboard filters. Narrow the list by item name, ID or price source and click Quantity, Unit or Value to sort. Unit value is the quantity-weighted average. Personal amounts stay separate from financial totals.

Select an item to see how its value has changed. **Today’s prices** uses the original sources and keeps recorded amounts for missing quotes. Click a recent session to inspect it. **Edit pricing** opens the same editor as the tracker. Changes apply to the active session and future drops, leaving completed history intact.

### History limits

History pauses with a warning at 2,000 sessions or 50,000 combined loot batches, runs, boss records and expense entries. Existing results stay intact. Back up saved variables before returning to an older build without history support.

Entry counts are based on what LootFlow observes. Missed entries or resets can affect them. LootFlow skips protected system, loot and money messages that WoW prevents addons from reading. Nearby deaths can contribute to kills. Some group or localized loot messages may be missed, and disenchant output detection is approximate.

[Release notes](https://github.com/flowgon/LootFlow/releases/latest) · [Report an issue](https://github.com/flowgon/LootFlow/issues)

## Build and test

Run these commands from the repository root in a Python virtual environment.

    python -m pip install --require-hashes -r requirements-dev.txt
    python tests/run.py
    python scripts/package.py
    python tests/package.py

The installable ZIP is written to dist/.

### Release checks

Run `python tests/release_pipeline.py` to simulate publication offline. For a stable build,
run `python scripts/release.py N.N.N` with the manifest version after packaging. This
prints the ZIP checksum and CurseForge changelog without connecting to either service.

The maintainer runs **LootFlow release** from **Actions** on `main`. Choose **preview**
to run the tests and inspect the release notes. A separate **publish** run repeats the
checks, rebuilds the ZIP on a fresh runner and verifies that the checksums match.
The release environment supplies the CurseForge upload credential, `CF_API_TOKEN`.

Publication creates a new stable GitHub tag and release, checks the published notes
and downloads the ZIP again. Only the verified download goes to CurseForge for
moderation. The CurseForge changelog omits the final GitHub link block.

If publication stops after creating the tag, inspect both services before recovery.
Keep the existing tag. If GitHub succeeded and the file is absent from CurseForge,
verify the GitHub download against the preview checksum and submit it manually.
Check for pending files first to avoid duplicate uploads.

## Licensing

LootFlow code is available under the [MIT license](LICENSE). The Original Brilliant logo has [separate branding terms](BRANDING.txt). Barlow Semi Condensed is bundled under the [SIL Open Font License](src/Media/OFL.txt).
