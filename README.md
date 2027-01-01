# Bonanza

**Your leveling and farming companion for WoW Forever.** Bonanza (formerly LevelTrail) shows gold, XP, level and kills per hour in one slim bar, tracks your loot, finds the best grinding spots for your level and shows which dungeons pay off.

**Website:** https://bencepo.github.io/bonanza/

![Bonanza 2.0: the bar with the Loot and Spots windows](https://bencepo.github.io/media/leveltrail/v2-action.jpg)

## The Bonanza bar

- **One bar, your parts.** Farm spot and respawn, gold and XP per hour, level progress, time to the next level, kills per hour, farm time, time on the level, play session, pace and time to the cap. Each part has its own symbol; switch it on or off and move it.
- **Bar or list.** A centred bar, or a list with left, centre or right text. Captions under the values can be turned off.
- **Buttons in the bar.** Start or pause farming, open Loot, open Spots, open the settings.
- **Your look.** Size, opacity, background colour or no background at all (the text keeps an outline so it stays readable), accent colour. Move it in Edit Mode or by dragging the logo.

## Farming

- **Loot window.** Coins and items looted, sorted by value, with each item's share of the total in per cent. Value: auction price from Auctionator or VendorFloor, else vendor. Breaks do not count.
- **Respawns and hyperspawns.** Bonanza measures how fast mobs come back at the spot you farm (enemy nameplates on). 45 seconds or less marks a hyperspawn.
- **Spots window.** Grinding spots for your level: your own, other Bonanza players' (sharing is opt-in) and a starting list of 48 known spots, with gold, XP and kills per hour and the respawn. Towns, capitals, rest areas and battlegrounds are left out. Click for a map pin, right-click to hide a spot.
- **Gathering.** Zones with herbs, ore and skinning for your skill, by your own gold per hour, and a zone as a route from node to node. Nodes can be shared between players (with spot sharing), and the addons GatherMate2_Data and QuestieDB add known ones.
- **Dungeons.** Every dungeon and raid you visited, with average time, gold and XP per hour, best first.
- **Leaderboard.** This week's best gold and XP per hour at spots for your level. Your name shows only if you allow it.
- **Rested XP.** All your characters with level, XP, rested XP and the time until full.
- **Text size** of both windows with the small slider in the window itself.

## Your leveling run

- **Last levels.** Point at the level or the time to the next level in the bar: how long your last five levels took, and their average.
- **Session recap.** A short summary of your play session in chat when you log out; can be switched off.

## How to use

- `/bz` (or `/bonanza`) shows or hides the bar. `/bz loot`, `/bz spots`, `/bz dungeons` and `/bz rested` open the windows.
- `/bz menu` opens the settings (also `/trail` and `/lt` from the LevelTrail days).
- Minimap button: left-click settings, right-click bar on/off.
- Everything else is in the settings window: parts of the bar, layout, farming and look.

## Good to know

- English and German (Deutsch), following your game client's language.
- Online time counts from the install on. A level the addon did not see from the start is marked as partial.
- The only things Bonanza sends in game are your farm spots and gathering nodes, and only with "Share spots" on.

## Feedback and bug reports

Found a bug or have an idea? [Open an issue](https://github.com/Bencepo/Bonanza/issues/new/choose), it takes a minute. No GitHub account? Comment on [CurseForge](https://www.curseforge.com/wow/addons/bonanza#comments). Every report gets read.

## More from Bencepo

All addons, live demos and guides: **https://bencepo.github.io**

Like the addons? Support them on Ko-fi: **https://ko-fi.com/bencepo**

## AI disclosure

The code was written with the help of an AI assistant (Claude). Bencepo designed the features, tests everything in game and maintains the addon.

## Development

- Tests: `busted` (`tests/`). Roadmap: [ROADMAP.md](ROADMAP.md).
- Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow checks the code and uploads to CurseForge and Wago.

## License

All rights reserved, see [LICENSE](LICENSE).
