# Changelog

## Unreleased

- New: Dungeons, the fourth entry at the top left of the Spots window, or /bz dungeons. Every dungeon and raid you visited with its average time, gold and XP per hour, best first. The visits Bonanza already recorded show at once.
- The Spots list no longer shows dungeons and raids; they are in the new view. Measuring, sharing and the leaderboard stay as they are.
- Dungeon loot counts at the auction price from VendorFloor or Auctionator from now on, older visits at the vendor price.
- The export for the website is gone, and with it /trail as an export, /bz export and /trail old. What is worth knowing is in the game now. /trail and /lt open the settings.
- Lighter: bags, bank, recipes, quests, talents, reputation and spells are no longer scanned. What older versions saved stays in the file for now.
- The chat line for library books is gone.
- New: point at the level or the time to the next level in the bar to see how long your last five levels took.
- Other client languages: a farm spot named after its mobs no longer gets an English "s" at the end.

## 2.1.0

- New: Gathering, the third entry at the top left of the Spots window. Zones with herbs, ore and skinning your skill can take, by the gold per hour you measured there.
- New: click a zone for a round through its nodes, with the next one marked, a map pin and skip. It moves on as you gather.
- New: while you gather, the simple small card shows the gathered nodes and the gathering gold per hour.
- Gathering nodes (kind and position, no name) are shared with other players while Share spots is on. Switch: Settings > Farming > Share gathering nodes.
- With the free addon GatherMate2_Data or QuestieDB installed, known herb and ore positions show at once, Mount Hyjal included with GatherMate2_Data.
- Rested: the Well Rested talent is read from the game on every client language.
- At max level XP per hour is gone from the bar, the small cards and the Spots window; the cards show kills per hour instead. Characters still levelling keep it.
- The small LevelTrail folder no longer comes with Bonanza. If it is still in your AddOns folder, you can delete it once your old runs show in Bonanza.
- German client: zone names come from the game; sub-zone names of the starting spot list stay English instead of guessed.
- German translation: on a German client the addon speaks German.
- Gold and XP per hour: kills and XP in a capital or rest area no longer count, like the loot and the time there already did.
- Loot window: the list no longer moves under the mouse while you point at or click a row.
- Shared spots: spots saved before 2.0.1 with colour codes, links or textures in their names are removed; they come back clean with the next message.
- Settings: the small page switch is easier to read, with larger and brighter text.
- Gathering route: the dark numbers on the coloured discs are sharp now.
- Critters, totems and pets no longer count as mobs on German and Russian clients (they showed up in a spot's levels and kills).
- Russian clients: no more boxes between the parts of a line in the Spots window, the gathering route and tooltips.

## 2.0.1

- Shared spots: names sent by other players are cleaned, so they cannot carry colour codes, links or textures into the windows.
- Loot and Spots windows: the numbers update while the window is open.
- XP per hour: XP that was not loaded yet at login no longer counts the whole bar as gained.
- LevelTrail data: runs of a character Bonanza had already recorded are joined instead of skipped.
- Top list: a result without a position no longer sets a map pin in the corner.
- Top list and spot sharing: capitals and rest areas no longer count (disenchanting in a city showed as gold per hour), and your own characters are no longer listed as other players.
- Gold per hour: what you disenchant or open in a capital or rest area no longer counts for the session, and the time there does not either.
- Loot window, Mobs: mobs killed in a dungeon show their name instead of a number.
- Settings window: Cancel in the colour picker no longer saves a colour, and imported looks keep working without a reload; the version shows only once.
- Rested: sorting by the Rested column follows the percentages shown.
- Spots: the line under a spot's name (zone and levels) is no longer cut off.
- Spots: gold and XP per hour and their column headers are centred.

## 2.0.0

Bonanza 2.0: LevelTrail is now Bonanza, a leveling and farming companion. The Bonanza bar, Spots and Loot windows, measured respawns and hyperspawns, opt-in spot sharing with a leaderboard, rested XP of all your characters, and a new look.

### New

- New name: LevelTrail is now Bonanza, with a new logo and its own addon folder. Your runs and settings come along at the first login; afterwards Bonanza tells you that the old LevelTrail folder can be deleted. /trail still opens the export.
- The Bonanza bar: farm spot and respawn, gold and XP per hour, level with a bar to the next one, time to the level, kills per hour, farming time, and buttons for Start / Stop, Loot, Spots and the settings. Switch every part on or off and move it; layout bar or list, size, background and opacity. /bz or right-click on the minimap button shows and hides it.
- Farming sessions start by themselves with the first kill, loot or XP (can be switched off). Gold and XP per hour count only while you farm; quest XP is left out.
- Loot window: the session's loot by value with each item's share, or the mobs by XP. Loot is counted with fast auto loot too. Items are valued at the auction price from VendorFloor or Auctionator, else the vendor price.
- Respawn measurement: with enemy nameplates on, Bonanza times how fast mobs come back at your spot. A median of 45 seconds or less marks a hyperspawn.
- Spots window: grinding spots for your level with respawn, gold and XP per hour, your own, other players' and a starting list of 48 known spots. Towns, camps and quest hubs are left out; right-click hides a spot. Click for a map pin.
- Spots for you: the default sort ranks spots by XP per hour while leveling and gold per hour at max level, with level fit, data, hyperspawns and travel. Each row says why.
- Spot sharing (opt-in): Bonanza players exchange their measured spots (respawn, gold and XP per hour, mob levels, position) over a hidden addon channel. Nothing about your gold, items or character.
- Leaderboard: this week's best gold and XP per hour at spots for your level. Your name shows only if you allow it.
- Rested: a window with the rested XP of all your characters: level, XP and rested bars with percentages, time until full, and the rest icon for those in an inn or city. Counts the Legacy talent Well Rested and learns the real rate from the game. Sort by any column. Open it from the bar's hourglass button or /bz rested. Replaces Rested XP / RestedAlts.
- Small card (optional): a round radar card with rings for gold per hour and level progress, or a square or simple card.
- Edit Mode: bar and card appear in the game's Edit Mode and snap to its grid and to other frames.
- Settings in tabs: Bar, Farming and Look, long tabs in pages, with Export and Import at the bottom.
- Share settings: Export gives your settings as one line of text; Import shows every change before anything is applied.
- What's new: after an update a window lists the changes once; the sparkle button in the settings header opens it any time.
- Report a bug: the bug button in the settings header gives the link for a new issue and a report to copy (version, client, the errors the addon caught). When the addon causes a Lua error, a small message says so once (never in combat).
- Window look: opacity, background colour (or none) and an accent colour of your own.
- /bz debug writes a log of loot, money and XP events for bug reports.

### Look

- New look in Bonanza green (styles Logo, Slate, Graphite), with symbols instead of text in the bar and the windows, details on hover.
- Every part of the bar keeps a fixed width, so the bar no longer grows and shrinks while values change.
- Readable without a background: texts get an outline. No text is cut off any more.
- Spots and Loot windows: text size slider at the bottom.

### Fixes

- No more taint: the game's popups and Escape menu stay untouched (no more blocked actions).
- Respawn and kill tracking no longer breaks in combat when the game hides a mob's type.
- No more short stutters after each craft.
- Rested: characters logged out in an inn or capital are counted as resting.
- XP from a quest reward that never arrived no longer swallows the XP of your next kills.

## 1.6.0

- Fixed: gear the game had not loaded yet right after login was saved without name and item level, so the viewer showed "?" for those slots until you changed gear. LevelTrail now reads such items again on the next snapshot (reload, logout or any update).
- Session recap in chat: when the logout or quit countdown starts, LevelTrail prints a short recap of the play session (time, levels, XP and XP per hour, gold, deaths, kills, quests and dungeons). After an instant logout (inn or city) it is shown once at the next login as "Last session". Switch "Session recap in chat" in the settings, on by default.
- Web viewer: compare two or three of your characters side by side: level, tracked time, played time to the current level, time on the levels all of them tracked, average and fastest level, XP per hour, deaths, gold and XP sources, plus a chart of the time per level of each character on one axis.
- Web viewer: the share image shows your pace (XP per hour) and your top three zones; "Copy as text" includes them too.

## 1.5.8

- Code cleanup, no change in behaviour.
- Settings window: "More from Bencepo" button in the footer links to all Bencepo addons (BencepoUI 6).

## 1.5.7

- Much lighter in combat and while leveling: periodic snapshots wait until combat ends and only rescan subsystems (bags, gear, spells, professions, talents, quests, reputation) when they actually changed. Reputation headers are no longer expanded or collapsed in combat or while the Reputation window is open.
- Lower idle and event overhead: the tracker HUD only updates fonts and layout when text or settings change and skips mouseover polling at full opacity; bag, bank, durability and item-info events are only registered while needed.
- Fixed: legacy reputation fallback no longer drops header flags; `/trail hud` and Shift-click on the minimap can now hide the tracker while it is hidden in combat; Classic talent points are counted in `/trail` summaries; large gold totals in the JSON export no longer overflow 32-bit integers; `/reload` in combat tracks combat state accurately.
- Shared settings window updated to BencepoUI 5 (fewer allocations when opening dropdowns and link popups).

## 1.5.6

- The shared settings window (BencepoUI 4): the hint in its title row ("drag to move …") no longer runs into the title and version; it is shortened or left out when there is no room.

## 1.5.5

- Text alignment for the tracker window: left, centre or right (settings).
- Window opacity: the whole tracker, text included, can be made transparent; with the mouse over it, it is fully visible again.
- Each tracker line can be moved up or down and has its own text size (settings, Lines). "Default lines" puts all lines back.
- The tracker window can be placed in the game's Edit Mode: it shows there (blue, with its name) even when hidden or locked, snaps to the screen centre and, with Edit Mode's "Snap" on, to its grid. It is held at one edge, so switching lines on or off or changing their size grows and shrinks it from the other side: the edge it snapped to, otherwise the edge nearer the screen border (lower half of the screen: its bottom edge).
- The minimap button opens the settings with a left-click, like the other Bencepo addons. Right-click opens the export for the web viewer, shift-click turns the tracker window on or off.
- The settings window has a "Minimap button" switch and an "Export" button; hiding the minimap button no longer needs a chat command.
- "Report a bug" uses the same link popup as the other Bencepo addons.
- English only: the German description in the addon list is removed.
- The shared settings window (BencepoUI) is now one version for all Bencepo addons.
- Code cleanup, no change in what is recorded or exported.

## 1.5.4

- Fixed: recipes are no longer saved a second time under an empty profession name when the game does not report the name (profession window closed or still loading). Such entries are removed at login.

## 1.5.3

- Fixed: when the game reports an empty realm name, LevelTrail no longer starts a second record for your character. It keeps writing to the existing one, and a record saved under the empty realm is merged into it at login, so the export has your whole history again.
- `/trail old` exports an older record of this character, if one is left.
- Web viewer: imports of the same character are merged again, even when the realm name differs between exports, and no history is lost.

## 1.5.2

- New icon in the addon list and on the minimap button, part of the new Bencepo logo family.

## 1.5.1

- Fixed a Lua error ("attempt to index local 'msg' (a secret string value)") when the game hands protected chat messages to the addon, e.g. on zone discovery. Such messages are now skipped.

## 1.5.0

- Tracker options in their own window (`/trail options`, or shift-click the minimap button): lock the position so clicks go through, hide in combat, size, background opacity and which lines to show. The window can stay open while you play, every change shows at once.
- LevelTrail leaves beta: 1.5.0 is the first stable release.

## 1.4.0-beta

- New "Report a bug" button in the export window (and `/trail bug`): shows the link to the bug report page, ready to copy with Ctrl+C.
- XP: the first XP after a break or a fresh install is no longer lost, and a jump over several levels counts the full XP of the levels in between.
- Play sessions: online time keeps a session going even without XP (crafting, auction house, travel); a session that ended is saved with its last numbers; kills, quests and loot after a break go to the new session; sessions are recorded at the level cap too. `/trail session` says when no session is running.
- Logging out after XP-only play now saves the latest XP, level and session.
- Dungeon visits: kills and deaths count even before the first session of a login; a visit ends when you come back to life outside, and time outside the instance no longer counts.
- Zone times: the minute before a loading screen goes to the zone you left.
- Loot value: items the game had not loaded yet are valued as soon as their data arrives.
- Bank: the first bank bag is read again, and a scan right after closing the bank no longer wipes the saved bank contents.
- Reputation: factions under collapsed headers and headers with their own standing are listed; your collapsed headers stay collapsed.
- Spell ranks are read on non-English clients; recipes "in range" are the ones that still give skill; recipes of linked or other players' professions are no longer saved as yours.
- Deaths are counted per level for the web viewer, so the deathless streak and its badge use every death.
- Esc closes the export window even without clicking into the text; a clear message when the character is not loaded yet; `/trail minimap` says so when there is no minimap button.
- Minimap settings moved to their own saved variable (`LevelTrailSettings`).
- Web viewer: safer import (only numbers where numbers belong), times no longer show "60 min", the level cap comes from the export, "Hide character name" stays on, a notice when the browser does not keep the import, and better screen reader support.

## 1.3.6-beta

- Brighter icon that stays readable on the round minimap button.

## 1.3.5-beta

- New icon: glowing footsteps climbing to a star, for the minimap button and the addon list.

## 1.3.4-beta

- /trail hud, /trail minimap, /trail session and /trail help no longer rebuild the whole character snapshot first.
- Bank and recipe scans wait a second after the last change instead of running on every single item move or craft.

## 1.3.3-beta

- Less work while farming: the character snapshot (bags, quests, talents, reputation, spells) is rebuilt at most once a minute instead of after every loot or money change; right away on level-up, zone change, export and logout.
- Removed fallbacks for old clients and the spare minimap button that was only used without LibDBIcon.
- Code check with LuaLS and the WoW API annotations runs with every change.

## 1.3.2-beta

- Now also on Wago Addons.
- Automated tests (busted) for chat parsing, pace and formatting run with every change.

## 1.3.1-beta

- Own minimap and addon list icon.
- Removed everything left from the former name BencepoExport: the data takeover, the `/bx` command, the optional dependency and the `legacy/` and `migration/` folders. Use `/trail` or `/lt`.
- Exports no longer carry the `bencepoExport` marker; the web viewer only reads LevelTrail exports.

## 1.3.0-beta

- Best zone per level: online time and XP per zone and level (`char.zoneLevels`).
- Session recap: kills, quests, deaths and vendor value of the loot per play session; `/trail session` shows the running session in chat.
- Dungeon runs: every visit to a dungeon or raid with time, XP, gold, kills, deaths and loot (`char.dungeons`, last 50).
- Travel time: time on flights and corpse runs, in total and per level (`char.travel`).
- Quest numbers (`char.questStats`: completed, quest log, quests per level) and talent trees with points (`char.talentTrees`).
- Web viewer: level times compared with your other characters, best zone for your level, rested XP, travel time, quests, talents (unspent points), gear (weakest slots), professions (at the cap), reputation, death analysis, last session recap, dungeons.

## 1.2.0-beta

- Minimap button (LibDBIcon, so minimap button collectors can take it): left-click opens the export for the web page, right-click turns the tracker window on or off, drag to move. `/trail minimap` hides or shows it. LevelTrail also appears in the game's addon menu next to the minimap.

## 1.1.0-beta

- Tracker window (`/trail hud`): level progress, time on the level, session and average XP per hour, time to the next level and to 60. Movable, remembers position and visibility per character.
- Pace: XP per hour from the last five full levels (or the session), time to the next level and the level cap, in the export (`char.pace`) and in `/trail chat`.
- Zones: online time, XP and deaths per zone (`char.zones`).
- `/trail help` lists the commands.
- Web viewer: XP per hour, time to 60 from the addon, zones table.
- VendorFloor: if Bencepo's auction house addon VendorFloor is installed, its profit is part of the export (account-wide totals, profit per day, and per play session). The web viewer shows it next to the gold curve. Without VendorFloor nothing changes.
- Play sessions in the web viewer show gold per hour.

## 1.0.0-beta

- First public version: level splits, XP sources, deaths, gold per day, repairs, play sessions, library books (WoW Forever) and a copyable export (`/trail`) for the LevelTrail web viewer at https://bencepo.github.io/leveltrail/
