# Notes for Claude

Bonanza (formerly LevelTrail, renamed Dec 2026): records a character's leveling run in WoW Forever (Lua 5.1) for the web viewer at bencepo.github.io/leveltrail. Author and rights holder: Bencepo. All rights reserved, no open-source license.

## Layout

- Renamed from LevelTrail (Dec 2026). Addon folder, `Bonanza.toc`/`Bonanza.lua`, SavedVariables `BonanzaDB`/`BonanzaSettings`. `/trail` and `/lt` open the export; `/bonanza` and `/bz` the Bonanza bar.
- `LevelTrail/` is a transition folder shipped next to Bonanza (`.pkgmeta` move-folders): it only declares the old SavedVariables (`LevelTrailDB`, `LevelTrailSettings`). Bonanza lists it as an optional dependency and copies the data once at login (`moveFromLevelTrail`, flag `BonanzaSettings.movedFromLevelTrail`), then tells the player the folder can be deleted. Remove it from the repo and `.pkgmeta` a few months after the rename.
- Farming (Dec 2026): `Farm.lua` (loot/coins/XP session, spots keyed map|subzone or map|~grid cell, respawn samples from nameplate deaths + creature GUID spawn time, prices Auctionator > VendorFloorDB > vendor), `Share.lua` (opt-in hidden channel "BonanzaShare", prefix "Bonanza", messages 1P/1Q/1A), `FarmUI.lua` (farm card, Spots window, Loot window; the big farm window was replaced by the bar in 2.0), `SpotsData.lua` (48 seed spots from the hyperspawn sheet). Saved in the account-wide `BonanzaFarm`. `/bonanza` and `/bz` toggle the Bonanza bar, `/bz card|spots|loot` the rest, `/trail` the export.

- `Bonanza.lua`: the leveling run (snapshot, level splits, XP sources, sessions, deaths, gold, zones, dungeon runs, library books, the Bonanza bar (the former tracker: parts in `HUD_LINES`, layout bar or list, farm parts and buttons in `Bar`), export window, minimap button).
- `web/index.html`: the viewer; copy it to the site repo (`bencepo.github.io/leveltrail/`) on changes.
- `tests/`: busted specs with a WoW mock. `ROADMAP.md`: what is done and what is next.
- `Icons/minimap.tga`: in-game icon from the Bencepo logo family. `media/logo.png`: logo for CurseForge, Wago and the website (not packaged).
- `Libs/`: LibStub, CallbackHandler, LibDataBroker, LibDBIcon, BencepoUI.
- `Libs/BencepoUI` is shared by all Bencepo addons and must be the same file in each (canonical: minor 28, Dec 2026: sections (centred titles), banner, styles, sound picks, crest header, tiles, switches, compact header, texts never cut, dropdowns kept inside the window, skin helpers for own frames, UI:RoundButton, UI:ArtTex, UI:Coins, buttons with icons, centred compact header, UI:SkinAHTabs, UI:SkinCloseButton, labels and slider bars fit their section, sections centred (top to bottom, one-column ones also left to right), window look per addon (UI:Look, sec:WindowLook, UI:Paint: opacity and background live, accent after reload), opts.addon required, own reload prompt and colour picker in the look of UI:ShowLink (StaticPopupDialogs and ColorPickerFrame untouched), UI:PickColor for an addon's own colours (optional opacity slider), UI:AskReload(T, text), a background colour of the window look also colours panels and wells (minor 23: kept dark by luminance for contrast on a bright colour; settings windows keep the style colours completely; no background colour with WindowLook noOpacity; minor 24: no discs behind the round buttons, header bars in theme.head (dark on a bright colour), the background colour applies fully live, UI:OnLook(owner, fn) for colours an addon sets itself; minor 25: with a background colour the header is a gradient from near black into it, UI:HeaderShade; minor 26: UI:SkinCloseButton shows only the X, no ring; minor 27: the header shade lies above the window's backdrop, UI:EditMode(frame, o) places an addon's own screen frames in the game's Edit Mode: mover with the addon's name, drag, Snap to the grid and other frames, a panel with the frame's size; UI:Snap(frame) the same snapping after a drag of the addon's own move mode; minor 28: skinned auction house tabs keep their text centred, also on the selected tab, UI:AHMovable(db, key) makes the whole auction house movable by its header (a handle on the game's title bar, UI:AHHandle(frame) for an addon's own header, right-click back to the game's place), one position shared by every addon that registers, the newest save wins); art in Libs/BencepoUI/art: icons, shapes, Cinzel font under OFL; the radar card art (radar_face*, arc*, glow_sq, sweep, donut*) only in Bonanza, the one addon using it). LibStub loads only the highest minor, so two different copies with the same minor make the result depend on load order. Change it in one repo, bump the minor, copy it to the others.

## How it works

- Data goes to `BonanzaDB` (data version `VERSION`); the game writes it on /reload and logout. `/trail` shows the export as JSON to paste into the web viewer. Nothing sends input to the game.
- Chat payloads can be secret values in restricted contexts: never touch them (`isSecret`).
- Library book quest IDs come from Questie's Forever data.
- Ben's own character page on the viewer shows his current gear.

## Rules

- English only: UI texts, commands, descriptions. No translations (Ben does not want them), no `Notes-xxXX` in the .toc.
- Minimap button like every Bencepo addon: left-click opens the settings window.
- Tests (`busted`), luacheck and LuaLS run in CI; LuaLS must report zero diagnostics.
- Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow uploads to CurseForge and Wago. Test in game first.
- Release rhythm (Ben, Nov 2026): at most one release per addon per week. Tested changes are collected under `## Unreleased` at the top of `CHANGELOG.md` (the workflow only releases a numbered heading, so pushes to `main` with `## Unreleased` release nothing); the weekly release renames it to the version. Exception: hotfixes for Lua errors or a broken core feature go out at once.
- Comments (Ben, Dec 2026): before each release read the comments on CurseForge (and Wago, if any) and take open requests and bug reports into the release. After the release, reply to everyone whose topic it covers (what changed, which version). Every reply is drafted first and posted only after Ben's go.
