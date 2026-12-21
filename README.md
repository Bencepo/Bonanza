# Bonanza

**Your leveling run, analysed, and soon your best farm spots.** Bonanza (formerly LevelTrail) records your leveling run in WoW Forever: time per level, XP sources, deaths, gold and dungeon runs. Paste the export on the website and see your run split by split, with records and a share image.

**Website and live demo:** https://bencepo.github.io/leveltrail/

## Farming

- **Loot tracker.** Coins and items looted, their value (auction price from Auctionator or VendorFloor, else vendor), gold, XP and kills per hour. Breaks do not count. `/bz`
- **Respawns and hyperspawns.** Bonanza measures how fast mobs come back at the spot you farm (enemy nameplates on). 45 seconds or less marks a hyperspawn.
- **Farm spots for your level.** Your spots, other Bonanza players' (sharing is opt-in) and a starting list of 48 known spots, sorted by respawn, gold or XP per hour. Click for a map pin.

## What it does

- **Level splits.** When each level was reached and how much online time it took.
- **XP sources.** Quests, kills and exploration, in total and per level.
- **Pace.** XP per hour and the time to the next level and to level 60, in a small tracker window.
- **Deaths, gold, repairs.** Per level and per zone; gold per day.
- **Zones and dungeons.** Online time, XP and deaths per zone; time, XP and loot per dungeon visit.
- **Library books.** Which of the 40 Forever books are handed in, read from your completed quests.
- **Session recap.** A short summary of your play session in chat when you log out (or at the next login after an instant logout); can be switched off in the settings.
- **Several characters.** Each one is kept separately; the viewer lists your alts and compares two or three of them side by side.
- **Share image.** Your run as an image for Discord, with pace and top zones.

## How to use

- `/trail` (or `/bonanza`, `/bz`) opens the export, already selected: Ctrl+C, then paste it at the website.
- `/trail hud` turns the tracker window on or off, `/trail options` sets it up.
- Minimap button: left-click settings, right-click export, shift-click tracker on/off.
- Place the tracker in the game's Edit Mode; lines, text size, alignment and opacity are set in the settings.

## Good to know

- Online time counts from the install on. A level the addon did not see from the start is marked as partial.
- Nothing is sent anywhere. The website reads the export in your browser and uploads nothing.
- With VendorFloor installed, its auction profit shows up in the export too.

## Feedback and bug reports

Found a bug or have an idea? [Open an issue](https://github.com/Bencepo/Bonanza/issues/new/choose), it takes a minute. No GitHub account? Comment on [CurseForge](https://www.curseforge.com/wow/addons/bonanza#comments). Every report gets read.

## More from Bencepo

All addons, live demos and guides: **https://bencepo.github.io**

Like the addons? Support them on Ko-fi: **https://ko-fi.com/bencepo**

## AI disclosure

The code was written with the help of an AI assistant (Claude). Bencepo designed the features, tests everything in game and maintains the addon.

## Development

- Renamed from LevelTrail: the release ships a small `LevelTrail` folder next to `Bonanza` that only loads the old saved data; Bonanza copies it once at login.

- Web viewer: `web/index.html`, published from `Bencepo/bencepo.github.io` (folder `leveltrail/`). Copy it there after changes.
- Tests: `busted` (`tests/`). Roadmap: [ROADMAP.md](ROADMAP.md).
- Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow checks the code and uploads to CurseForge and Wago.

## License

All rights reserved, see [LICENSE](LICENSE).
