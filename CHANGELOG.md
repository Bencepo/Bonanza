# Changelog

## Unreleased

Bonanza 2.0: the Bonanza bar replaces the tracker and the big farm window, new Spots and Loot windows, measured respawns and hyperspawns, opt-in spot sharing, a new look in the Bencepo logo colours, and fixes for taint, nameplates in combat and quest XP.

### New

- Settings reorganised: a Rested tile next to Export, Spots and Loot; the Bar tab's pages are Layout and Parts, Session recap sits on Layout; Farming has a Card page for the small card; the Minimap button moved to Look > General, the General tab is gone.
- Farming: auction prices come from VendorFloor first; Auctionator is used when VendorFloor has no price for an item.
- Farming: with a new VendorFloor, loot is valued through its price interface (the usual price from its scans), so a new full scan or new shared prices in VendorFloor update the values right away. Older VendorFloor versions are read as before, then Auctionator, then the vendor price.
- **Rested** (#75, replaces Rested XP / RestedAlts): a small window with the rested XP of all your characters, from a new hourglass button on the Bonanza bar or `/bz rested`. One row per character: level, name in its class colour, two bars with their percentages written inside (the XP gathered in the level in the purple of the game's XP bar, "XP 42%", and the rested XP now in the game's rested blue, "Rested 87%" of a level, the bar full at the cap of one and a half levels), "full in 3d 4h" or "Full", and the rest icon when it logged out in an inn or a city. The estimate counts 5% of a level per 8 hours in an inn or a city and a quarter of that elsewhere. Most rested first; max-level characters only with the switch at the bottom. Tooltip: exact XP, rested at logout and now, logout time. Right-click forgets a character. Each character is written down at logout and whenever its XP or rest changes (account-wide, new saved table `BonanzaRested`); a character shows up after logging in with it once. The window is movable and remembers its place.
- Rested: counts WoW Forever's Legacy talent Well Rested (Adventure tree, 5 ranks): per rank, rested XP builds up 4% faster and its cap is 4% higher (5/5: +20%, up to 1.8 levels). The rank is read from the game where it tells (per character); otherwise set it with the small "Well Rested 0/5" button at the bottom right of the Rested window (a click sets the next rank). Each character's tooltip shows the rank used, whether it was read from the game or set by you, and the rate and cap that follow from it.
- Rested: the window sorts by level, name, rested XP or the time until it is full. Click a column header (Lvl, Name, Rested, Full in) to sort by it, click it again to reverse; the active column shows the sort arrow. The sort is kept for your account.
- Rested: learns from the game. At the next login of a character, the rested XP the game reports is compared with the time logged out: the tooltip says whether the game gave the inn rate or the rate out in the world, and after three such logins the estimate follows the rate actually measured.
- Settings in tabs (BencepoUI 33): Bar, Farming and Look. A centred header with the logo next to the name, What's new, Report a bug and Website as round buttons, and Export and Import at the bottom. Sections inside a tab are always open; the window opens on the tab you used last; a tab taller than the screen scrolls.
- Report a bug (round bug button in the settings header): a window with the link for a new issue and a report to copy: version, game client, language, the errors this addon caught (with how often) and its last steps. "Clear errors" empties the list.
- When this addon causes a Lua error, a small message says so once per error and session (never in combat); a click opens the report.
- What's new: after an update, once per version, a window lists the changes of that version. Switch "Show after an update" in it; the round sparkle button in the settings header opens it any time.
- Share settings: Export gives your settings as one line of text, Import takes such a line and shows each change ("setting: now -> new") before anything is applied. Window positions, histories and records are not part of it.
- Shared toolkit updated to BencepoUI 35: the round buttons in the settings header (What's new, Report a bug, Website) keep at least 14 px from the logo; with a long name they move closer to the edge and get a little smaller instead of touching it, the close button takes the same size.
- Settings > Bar in two pages, picked with a small switch under the tabs: Bar (the tiles and the bar's options) and Parts (the parts of the bar). Each page fits without scrolling, and the window opens on the page you used last.
- **Spots for you** (#70): a fourth sort button in the Spots window (target icon), now the default. It ranks the spots by XP per hour while levelling and gold per hour at max level, mixed with level fit (mobs 1 below to 2 above you best, 3 or more below low), how much data there is (yours > other players' > the starting list), hyperspawns and travel (same zone > same continent). Each row's second line says why ("Your level · hyperspawn (22 s) · same zone"), the top three get a green mark, and the tooltip lists every part of the score with its weight. With players of your class sharing a spot, their results count first.
- **Leaderboard** (#70): Spots | Top in the Spots window's header. Top lists this week's (last 7 days) best gold or XP per hour that Bonanza players measured at spots for your level (or all): rank, player ("You" in green, a name only when that player allowed it, else "Player 1, 2 ..."), spot, gold and XP per hour. Only results with 30 minutes farmed count; at spots with 3 or more players, results above three times the spot's median are left out; at most 10 rows. Click: map pin. A spot's tooltip in the Spots view shows its top 3. Needs Share spots; no new messages are sent.
- Settings > Farming > "Show my name on the leaderboard" (off by default): other players see your character name and class in their Top list. Off, you stay "Player n" and no class is sent.
- The Bonanza bar replaces the tracker and the big farm window: spot with respawn, gold and XP per hour, level with a bar to the next one, time to the level, kills per hour, farming time and buttons (Start / Stop, Loot, Spots, menu) side by side. Every part can be switched on or off, moved and sized like the tracker's lines; layout "Bar" or "List" (stacked like the old tracker), size, background, opacity, lock and hide in combat as before. /bz or right-click on the minimap button turns it on and off.
- Spots window: a table of the spots for your level with respawn, gold and XP per hour, your spot lit, hyperspawns marked; your level or all, sort by respawn, gold or XP. Click: map pin.
- Loot window: the session's loot as a list by value in the normal text size, each value with its share in percent behind it, or the mobs by XP; total at the top. Items the game had not loaded yet show their name as soon as it arrives (no more "item 12345").
- Spots and Loot windows: text size adjustable (a small "Aa" slider at the bottom of both windows, or Settings > Farming > Text in Spots and Loot, 10 to 20; values and zone lines no longer run into each other at large sizes); the Spots window only lists grinding spots: 15 of your own kills or more with a measured respawn or at 40 or more an hour, never a capital, battleground, rest area or camp (a place where you used a vendor, flight master, quest giver, trainer or bank), so Orgrimmar, the Crossroads and quest hubs no longer show; right-click hides any spot (Settings > Farming > Show hidden spots brings them back).
- **Spot sharing (opt-in):** Bonanza players exchange their measured spots over a hidden addon channel: respawn, gold and XP per hour, mob levels, position. Nothing about your gold, items or character. The Spots window asks once, in a strip at its top: "Share your spots with other Bonanza players?" Yes / No. Change it any time in Settings > Farming > Share spots or with `/bz share`.
- **Respawn measurement:** Bonanza watches enemy nameplates. When a mob of a kind that died at the spot shows up again, the time between is one respawn sample, timed by the spawn time the game puts in the mob's ID (without it there is no sample). A median of 45 s or less from 3 samples marks a hyperspawn. Turn enemy nameplates on for this.
- New: the session starts by itself with the first kill, loot, coins or XP from a kill (Options > "Start on kill or loot", on by default).
- The small card is off by default now (the bar shows instead); switch it on in Settings > Small card, with /bz card or Shift-click on the minimap button. Click on the card: the bar on and off, right-click: start or stop.
- Small card shapes: Radar, round; Radar, square (the same radar with rounded corners); Simple (the small panel).
- New section Options > Small card: shape, and every part of the round card on or off (glow, radar beam, gold ring, XP ring, respawn symbol); the gold ring in coin colours or your own colour, the XP ring in your own colour.
- The farm window's settings moved into the Bonanza menu (new section Farming): the farm window keeps Session and Spots, and a gear in its header opens the menu. The small card shows a gear while the mouse is over it.
- Appearance > window look: opacity and background colour of the addon's windows (apply at once; the settings window keeps its own colours and stays solid), the background can be switched off entirely, and an accent colour of your own (applies after a reload), with Reset look.
- /trail menu or /bz menu (also: settings) opens the options.
- Spots without a place name are named after their mobs ("Murloc Streamrunners", "Defias", "Timber Wolves") instead of "near 57, 37".
- Loot is also counted with fast auto loot: slots are read at LOOT_READY, coins count until a moment after the loot window closes, and items taken before their slot was seen come from the loot chat line.
- `/bz debug`: a diagnosis log of loot, money and XP events, saved with the addon data (for bug reports). Errors of the farm event handlers are always logged there.
- XP per mob also when the XP arrives a moment before the kill is seen.
- Tracker window: two new lines, "Farming: gold and XP per hour" and "Farming: respawn at this spot".
- `/bonanza` and `/bz` now open the farm window (`/bz start`, `/bz stop`, `/bz reset`, `/bz help`, `/bz export` for the export). `/trail` stays the leveling export.
- LevelTrail is now **Bonanza**: new name, new logo, its own addon folder. Your runs and settings come along: at the first login Bonanza copies them over and tells you in chat. From the next login on it reminds you that the old LevelTrail folder can be deleted. `/trail` still works. Why the new name: Bonanza is growing into a farming companion. Farm spots and hyperspawns by level, live respawn rates and gold and XP per hour per spot are next.
- **Farm window:** a small card (236 px), open by default and dragged anywhere; closed with x it stays closed until `/bz` or a right-click on the minimap button. Resize it with the grip at the bottom right: the lists show as many rows as fit, the rest follows the width. In the game's Edit Mode it shows (also when closed) and snaps to the game's frames, the screen edges and the tracker when Snap is on, like the tracker.
  - **Gold and XP mode:** both are counted all the time. The mode sets the headline (gold per hour or XP per hour), the list and the colours (gold or violet). Switch with the Gold / XP buttons on top.
  - Under the headline the spot you are at (subzone, zone, mob levels) and its measured respawn (green HYPER badge).
  - **Session:** started and stopped by hand (Start / Stop, Reset). Three values (gold mode: XP per hour, kills per hour, total; XP mode: gold per hour, kills per hour, time to the next level), then a long list, Loot (by value) or Mobs (by XP, with kills), switchable in both modes: gold and XP are always counted together. Farming time only counts while you kill, loot or fight. XP from quest rewards is left out. Items are valued at the auction price from Auctionator or VendorFloor when it is higher than the vendor price; gear and bound items at the vendor price.
  - **Spots:** farm spots for your level (plus and minus 3): spots you farmed with their measured respawn, gold and XP per hour, spots other Bonanza players measured, and a starting list of 48 known hyperspawns and farm spots. Sort by respawn, gold or XP per hour. Click for a map pin, details in the tooltip. Spots measure all the time, session running or not.
  - **Options:** spot sharing, a chat line when a spot turns out to be a hyperspawn, spots of all levels, the hyperspawn limit (45 s by default), how items are valued.

### Look

- The logo in the game (header of the windows) is round now, without the dark square corners, so it fits every background colour.
- Bonanza bar: every part keeps a fixed width, so the bar no longer grows or shrinks while gold, XP or kills per hour change (handy when other UI elements sit next to it). A value wider than its part is drawn a little smaller; a long spot name is cut with "...". The logo at its left is round now, without the dark square corners, so it fits a bright background colour.
- Windows (BencepoUI 24): the round buttons (close, the settings gear) have no discs any more. With a background colour of your own the headers of the Spots, Loot and export windows get a dark bar, so the name and the buttons stay readable on a bright colour. A new background colour applies at once, the bar's buttons, the text size slider and the switches of the Spots and Loot windows included, no reload needed.
- Windows (BencepoUI 25): with a background colour of your own the headers of the Spots, Loot and export windows are near black behind the name and the buttons and fade into your colour below, without a hard edge. The bar's buttons (Start, Loot, Spots, menu) have no discs any more: a thin ring and the icon, in the accent colour under the mouse and while Start is ready.
- Shared toolkit updated to BencepoUI 26 (the auction house close button of VendorFloor and TransmogSweep without its ring); no visible change here.
- Edit Mode (BencepoUI 27): the Bonanza bar's mover is now the shared one of the Bencepo addons; with Snap on it also snaps to Edit Mode's grid, and a click opens a panel with its Size.
- Farm card in the game's Edit Mode: the card of the chosen shape shows there (also when switched off), with a mover named Bonanza card; drag it to place it. Switched off, it hides again afterwards.
- Bonanza bar and farm card: with Edit Mode's Snap on (Esc > Edit Mode), they now also snap when you drag them outside Edit Mode: to the grid when it is switched on, the screen's edges and centre lines, and other frames.
- Shared toolkit updated to BencepoUI 28 (auction house helpers for VendorFloor and TransmogSweep: centred tab text, the auction house window movable by its header); no visible change here.
- Shared toolkit updated to BencepoUI 29 (choices as dropdown rows in the Edit Mode panel, for SwingCast's strip presets later); no visible change here.
- Shared toolkit updated to BencepoUI 30 (a confirm dialog in the popup look, for ProfCD's questions later; Edit Mode panels can be redrawn by the addon); no visible change here.
- The bar is centred on its place (it grows to both sides), starts at the top centre, and shows the Bonanza logo (click: settings, drag: move); each part has its value over a symbol and a caption, both centred, with fading lines between the parts and a gradient XP bar under the level.
- Bar parts as symbol and number: every part shows its symbol in front of the value (coin, star, level arrow, hourglass, skull, clock, map; the green flame on a hyperspawn), the full name on hover. Captions under the values are optional (Settings > Bonanza bar > Captions).
- Readable without a background: with the bar's or the window's background faint or off, the texts get an outline and the symbols a dark backing.
- Shared settings window (BencepoUI 23): with a bright background colour of your own (white, silver grey, yellow) the panels, lists and round buttons stay dark enough for their texts and icons to stand out. The settings window keeps the style's own colours completely, frame lines included.
- Shared settings window (BencepoUI 21): the colour boxes of the window look (background and accent colour) open a small colour picker in the addon's look, with 16 presets and a hex field, instead of the game's. The prompt to reload after a style or accent change is a small window in the same look.
- Gold and XP ring colours (options, farm card): the toolkit's own colour picker in the look of the options window instead of the game's, opening below the button; Cancel puts the old colour back (also the coin colours). Shared settings window (BencepoUI 22): a background colour of your own under Appearance > window look now also colours the panels, darker than the frame so the texts stay readable, and the picker offers a light silver grey instead of a second blue.
- Simple card: a long spot name widens the card instead of being cut off.
- The round card has a pre-drawn face (bevelled gold rim, grooves for the rings, tick marks) and smooth rings with round ends and a soft glow.
- The small card is round by default, like the Bonanza radar: a dark disc in a gold rim, the outer ring shows your gold per hour in coin colours (copper under 5 gold, silver from 5 to 25, gold above) and fills within its step, the inner ring fills with the way to the next level like the XP bar, gold and XP per hour in the middle; a radar beam turns while the session runs. Options > "Small card" switches to the square card.
- The compact card is smaller (220 × 62): logo, spot and level centred on top, gold and XP per hour each centred in its half; the zone is in the tooltip.
- More symbols, less text: gold per hour with the gold coin and the amount in gold and silver coins, XP per hour with a star; Kills/h, Next level and Total as symbols with the name on hover; Start/Stop, Reset, Loot and Mobs with symbols. Logo and name centred at the top of the farm window and the export window.
- Compact by default: a small card with the spot, gold per hour and XP per hour. Hover shows kills per hour, time to the next level, total and session time; a click opens the full window, right-click starts or stops the session, drag moves it. The chevron in the full window goes back to the card.
- The respawn is an icon instead of "HYPER 22s": a green flame on a hyperspawn, a clock once the respawn is measured, an hourglass while measuring; the details on hover.
- The farm window in the look of the menu: logo and name at the top, gold per hour and XP per hour side by side (no more Gold/XP switch, both are always shown), Kills/h, Next level and Total as cards, the tabs as tiles with icons. It is a bit wider (280 instead of 236).
- The tracker and the export window in the new look: the menu's dark colour with a thin line and a green line at the top, line labels muted and values bright. Appearance > Style "Blizzard (game look)" keeps the old tracker.
- Options > Tracker lines: the order and size buttons sit at the right edge, so the line names are no longer covered.
- No text in the windows is cut off any more: buttons, tiles and dropdowns grow or wrap to fit their text.
- New look of the settings window: the logo large at the top with the name in Cinzel, Report a bug, Ko-fi and the website as round buttons, the main actions as tiles with icons, sections with icons and switches instead of tick boxes.
- The options window keeps Export, Farm window and Reset tracker position on top; the settings below are in sections that open and close with a click on their heading (Tracker window, Tracker lines, General, Appearance), all closed at first. The window is only as tall as the open sections.
- Colours of the Bencepo logo family (warm black, Bonanza green). Options > Appearance > Style: Logo, Slate or Graphite, for the options and the farm window; applies after a reload.
- Section titles are centred; dropdowns stay inside the window (a long choice uses a smaller font) and show a chevron.
- Settings: the options of a section are centred from top to bottom; with one column also from left to right.
- Settings: switch labels and slider bars always stay inside their section (smaller font or a second line where needed).

### Fixes

- Fix: short stutters while crafting (SpikeSpotter, 6-21 ms a second after each craft): Bonanza read every recipe of the profession again after each craft. It now reads them when the profession window opens, when you switch professions, when the number of recipes changes or when you learn a recipe. The Loot window no longer redraws for item data other addons ask for, only for the items it waits for.
- Rested: characters that logged out in an inn or a capital city were counted as out in the world (a quarter of the rate). At logout the game has already taken the character out of the world, so the resting state is now the last one seen while playing (kept up to date on every rest and zone change), and a capital city counts as resting too. The last good XP values keep their time, so a zero read at login or logout no longer shortens the estimate.
- Fix: the settings toolkit no longer taints the game's popups and Escape menu (blocked actions such as stopping a cast or opening the spellbook).
- Fix: respawns and kills from nameplates stopped in combat with a Lua error (Forever hides the creature type there); hidden values are no longer compared.
- Nameplates in combat: a creature type the game hides (secret value) no longer breaks the respawn and kill tracking.
- Improvement pass: the XP of a quest reward that never arrived as XP (XP locked, level cap) no longer swallows the XP of your next kills; "Spots of all levels" in the settings updates an open Spots window at once; a session started on a client that reported no realm name stays with your character; gold per hour with VendorFloor installed is worked out without reading its whole price list every minute; spot sharing answers no request it cannot send at once and keeps at most 2000 of other players' spots; a hidden (secret) addon message is no longer read; the bar repaints its lines only when their colour changes.
- Simplify pass: the text size slider (Settings > Farming and the "Aa" slider) redraws the Spots and Loot windows once instead of twice, and so does switching spot sharing; leftovers of the old farm window's Edit Mode snapping are gone. No other visible change.
- Shared settings window (BencepoUI 20): simpler and faster code, no visible change.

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
