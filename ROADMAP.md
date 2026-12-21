# Bonanza Roadmap (formerly LevelTrail)

Status as of 2026-12-02. Goal: the leveling tracker people install alongside Questie, used well beyond one character.

## Released

- 1.0.0-beta to 1.3.6-beta: level splits, XP sources, sessions, deaths, gold, library books, tracker window, pace, zones, minimap button, dungeon runs, travel time, session recap, web viewer insights, own icon, Wago, automated tests and code checks

## Done: 1.4.0-beta

- [x] Fixes from the code review of 2026-11-14 (GitHub issues #10 to #52): XP and sessions, dungeon visits, bank and reputation scans, web viewer safety and accuracy, release workflow
- [x] "Report a bug" button in the export window, `/trail bug`
- [x] Test in game: sessions across a break, multi-level XP, dungeon corpse run, bank bags, reputation with collapsed headers, Report a bug window
- [x] Copy `web/index.html` to the site repo

## Next

- [x] Tracker options: lock position, scale, choose the lines, hide in combat (1.5.0)
- [x] Leveling app dropped: the web viewer at bencepo.github.io/leveltrail is the app (decided Nov 2026)
- UI stays English only, no translations (decided Nov 2026)
- No further Classic clients (Classic Era, Hardcore, SoD): decided 2026-12-02.
- [x] Session recap in chat on logout (and at the next login after an instant logout), with a switch in the settings; implemented, waiting for the in-game test (Unreleased)
- [x] Web viewer: compare characters side by side, share card with pace and zones; implemented, copy `web/index.html` to the site repo after the release (Unreleased)

## Later

- [x] Stable 1.x release on CurseForge and Wago (1.5.0)

## Maintenance (ongoing)

- Weekly code polishing as a scheduled task: luacheck, dead code, naming, small refactors, CI upkeep. Changes come as a pull request, never straight to `main`.
- luacheck stays at 0 warnings.

## Next: Bonanza farm spots

- [x] Renamed LevelTrail to Bonanza on CurseForge, Wago and GitHub (Dec 2026); folder and saved data unchanged
- [x] Measure respawn intervals per spot via nameplates (combat log is closed to addons in Forever); layer kept per sample
- [x] Gold and XP per hour per spot and per session (MoneyLooter-like loot window); AH values from Auctionator or VendorFloor, else vendor price
- [x] Spot window: best spots for the current level, seeded with the collected hyperspawn list (SpotsData.lua)
- [x] Share spot data over a hidden addon channel (opt-in, channel BonanzaShare)
- [ ] In-game test of the respawn measurement (GUID spawn time vs. first seen), then release
- [ ] Web viewer: farm spots and sessions in the export
- [ ] Respawn per layer in the spot list (samples already carry the layer)
