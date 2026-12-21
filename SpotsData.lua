-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Starting list of farm spots and hyperspawns for WoW Forever, collected Dec 2026 from
-- player reports, Blizzard's hotfix notes and guides. The spot list shows these next to the
-- spots measured in game (your own and, with sharing on, other Bonanza players').
--
-- Fields: zone (English name), map (uiMapID, nil when unknown), sub (spot), mobs,
-- min/max (mob levels), kind ("cave" or "camp"), status, x/y (map position in percent,
-- nil when unknown), note.
-- status: "confirmed" (Blizzard note and player reports), "reported" (player reports),
-- "quest" (fast while a quest there is active), "unconfirmed" (guides only),
-- "slowed" (Blizzard slowed it since launch).

local _, ns = ...

ns.SPOTS = {
  { zone = "Dun Morogh", map = 1426, sub = "Wendigo cave", mobs = "Wendigos", min = 5, max = 7, kind = "cave", status = "reported", note = "Still reported as a hyperspawn in mid December." },
  { zone = "Elwynn Forest", map = 1429, sub = "Crystal Lake", mobs = "Murloc Streamrunners", min = 6, max = 7, kind = "camp", status = "confirmed", note = "Blizzard sped up the murloc camps here before launch." },
  { zone = "Elwynn Forest", map = 1429, sub = "Mines near Goldshire", mobs = "Kobolds", min = 7, max = 10, kind = "cave", status = "reported", note = "Levels estimated." },
  { zone = "Elwynn Forest", map = 1429, sub = "Defias camps, south", mobs = "Defias", min = 6, max = 10, kind = "camp", status = "unconfirmed" },
  { zone = "Elwynn Forest", map = 1429, sub = "Around Northshire", mobs = "Wolves, kobolds", min = 1, max = 6, kind = "camp", status = "unconfirmed" },
  { zone = "Tirisfal Glades", map = 1420, sub = "Solliden Farmstead", mobs = "Humanoids", min = 6, max = 12, kind = "camp", status = "unconfirmed" },
  { zone = "Tirisfal Glades", map = 1420, sub = "North coast, north of Brill", mobs = "Rotting Grave Robbers", min = 6, max = 9, kind = "camp", status = "unconfirmed" },
  { zone = "Tirisfal Glades", map = 1420, sub = "Solliden tunnels", mobs = "Scarlet Warriors", min = 20, max = 25, kind = "cave", status = "quest" },
  { zone = "Durotar", map = 1411, sub = "Skull Rock", mobs = "Burning Blade", min = 9, max = 11, kind = "cave", status = "reported", note = "Respawns almost at once, even for groups." },
  { zone = "Mulgore", map = 1412, sub = "Starting area", mobs = "Quilboar, Venture Co.", min = 1, max = 6, kind = "camp", status = "slowed", note = "Spawn rate lowered on 13 Nov." },
  { zone = "Dun Morogh", map = 1426, sub = "Gol'Bolar Quarry", mobs = "Troggs", kind = "camp", status = "slowed", note = "Slowed on 6 Nov." },
  { zone = "Loch Modan", map = 1432, sub = "Stonesplinter caves", mobs = "Stonesplinter troggs", min = 11, max = 19, kind = "cave", status = "reported" },
  { zone = "Loch Modan", map = 1432, sub = "Ogre cave with boss", mobs = "Ogres", min = 18, max = 21, kind = "cave", status = "reported", note = "Five players killed nonstop for 8 minutes. Levels estimated." },
  { zone = "Westfall", map = 1436, sub = "Riverpaw camps", mobs = "Riverpaw gnolls", min = 11, max = 20, kind = "camp", status = "reported" },
  { zone = "Westfall", map = 1436, sub = "Farms, western fields", mobs = "Fleshrippers, Harvest Watchers, Defias", min = 10, max = 15, kind = "camp", status = "unconfirmed" },
  { zone = "Westfall", map = 1436, sub = "Coast docks", mobs = "Defias Dockmaster and guards", min = 18, max = 22, kind = "camp", status = "unconfirmed" },
  { zone = "The Barrens", map = 1413, sub = "Northern ridges", mobs = "Venture Co.", min = 12, max = 15, kind = "camp", status = "unconfirmed" },
  { zone = "The Barrens", map = 1413, sub = "Hill west of the oasis", mobs = "Razormane", min = 10, max = 14, kind = "camp", status = "unconfirmed" },
  { zone = "The Barrens", map = 1413, sub = "Bael Modan", mobs = "Bael'dun Excavators, Foremen", min = 21, max = 24, kind = "camp", status = "quest", x = 49, y = 84 },
  { zone = "Silverpine Forest", map = 1421, sub = "Pyrewood Village", mobs = "Pyrewood villagers (elite)", min = 13, max = 15, kind = "camp", status = "confirmed", note = "The villagers only show at times around dawn and dusk." },
  { zone = "Silverpine Forest", map = 1421, sub = "Beren's Peril", mobs = "Ghouls, skeletons", min = 18, max = 21, kind = "cave", status = "slowed", note = "About 5 s respawn before 15 Dec. Levels estimated." },
  { zone = "Stonetalon Mountains", map = 1442, sub = "Grimtotem camp", mobs = "Grimtotem", min = 14, max = 16, kind = "camp", status = "reported" },
  { zone = "Stonetalon Mountains", map = 1442, sub = "Windshear Crag", mobs = "Venture Co.", min = 25, max = 30, kind = "camp", status = "unconfirmed" },
  { zone = "Ashenvale", map = 1440, sub = "Satyr camps, northwest", mobs = "Satyrs", min = 25, max = 30, kind = "camp", status = "unconfirmed" },
  { zone = "Wetlands", map = 1437, sub = "Mosshide gnolls", mobs = "Mosshide Gnolls", min = 20, max = 26, kind = "camp", status = "confirmed", x = 53.9, y = 72.7 },
  { zone = "Wetlands", map = 1437, sub = "Dragonmaw camps", mobs = "Dragonmaw", min = 26, max = 29, kind = "camp", status = "confirmed" },
  { zone = "Wetlands", map = 1437, sub = "Whelps near Grim Batol", mobs = "Crimson Whelps, Flamesnorting Whelps", min = 22, max = 27, kind = "camp", status = "quest", x = 66, y = 58 },
  { zone = "Duskwood", map = 1431, sub = "Raven Hill Cemetery", mobs = "Rotted Ones, Plague Spreaders", min = 25, max = 28, kind = "camp", status = "confirmed" },
  { zone = "Duskwood", map = 1431, sub = "Dawning Wood Catacombs", mobs = "Plague Spreaders, Bone Chewers, Skeletal Fiends", min = 26, max = 29, kind = "cave", status = "reported", x = 20, y = 40 },
  { zone = "Duskwood", map = 1431, sub = "Vul'Gol Ogre Mound", mobs = "Splinter Fist ogres", min = 24, max = 27, kind = "camp", status = "quest", x = 34, y = 77 },
  { zone = "Duskwood", map = 1431, sub = "Southern Duskwood", mobs = "Black Ravagers, Mastiffs", min = 24, max = 25, kind = "camp", status = "reported", x = 45, y = 77, note = "Respawns almost at once." },
  { zone = "Hillsbrad Foothills", map = 1424, sub = "Nethander Stead", mobs = "Mudsnout Gnolls, Shamans", min = 25, max = 28, kind = "camp", status = "quest", x = 64, y = 60, note = "The mushroom quest there triggers the fast respawn." },
  { zone = "Thousand Needles", map = 1441, sub = "Harpy camps", mobs = "Screeching Harpies", min = 28, max = 31, kind = "camp", status = "confirmed", note = "Crowded." },
  { zone = "Arathi Highlands", map = 1417, sub = "Witherbark Village", mobs = "Witherbark trolls", min = 30, max = 35, kind = "camp", status = "quest", x = 68, y = 70, note = "Respawns faster the faster you clear. Cave behind it." },
  { zone = "Stranglethorn Vale", map = 1434, sub = "South of Grom'gol", mobs = "Tigers, panthers, raptors", min = 30, max = 37, kind = "camp", status = "confirmed", x = 31, y = 33, note = "Sped up on 13 Nov." },
  { zone = "Stranglethorn Vale", map = 1434, sub = "Western ridge", mobs = "Crystal Spine Basilisks", min = 34, max = 36, kind = "camp", status = "quest", x = 22, y = 40 },
  { zone = "Swamp of Sorrows", map = 1435, sub = "Western swamp", mobs = "Swamp Jaguars", min = 36, max = 37, kind = "camp", status = "quest", x = 25, y = 45 },
  { zone = "Dustwallow Marsh", map = 1445, sub = "Mirefin murlocs", mobs = "Mirefin", min = 35, max = 38, kind = "camp", status = "slowed", note = "Some murlocs here were slowed on 5 Nov." },
  { zone = "Desolace", map = 1443, sub = "Magram Village", mobs = "Magram centaurs", min = 33, max = 37, kind = "camp", status = "confirmed", note = "Sped up on 25 Nov. Levels estimated." },
  { zone = "Riverglades", sub = "Below Wheeler's Grange", mobs = "Plains Coyotes", min = 36, max = 38, kind = "camp", status = "quest", x = 53.6, y = 82.7 },
  { zone = "Riverglades", sub = "South of Rog'mar", mobs = "Wild Plains Huntresses", min = 38, max = 40, kind = "camp", status = "quest", x = 53, y = 57, note = "Very fast respawn." },
  { zone = "Badlands", map = 1418, sub = "Rock elementals", mobs = "Lesser Rock Elementals", min = 37, max = 39, kind = "camp", status = "confirmed", x = 43, y = 83, note = "Sped up on 13 Nov. Very crowded." },
  { zone = "Badlands", map = 1418, sub = "Dustbelch Grotto", mobs = "Dustbelcher ogres", min = 39, max = 45, kind = "cave", status = "confirmed", x = 7, y = 86, note = "Only the large Dustbelcher camps are faster." },
  { zone = "Stranglethorn Vale", map = 1434, sub = "Jaguero Isle", mobs = "Naga Explorers", min = 42, max = 44, kind = "camp", status = "quest", x = 39, y = 81 },
  { zone = "Tanaris", map = 1446, sub = "Lost Rigger Cove", mobs = "Southsea Pirates", min = 40, max = 45, kind = "camp", status = "unconfirmed", x = 72, y = 46 },
  { zone = "Feralas", map = 1444, sub = "Southern Feralas", mobs = "Frayfeather Stagwings, Skystormers", min = 44, max = 48, kind = "camp", status = "quest", x = 58, y = 68 },
  { zone = "Azshara", map = 1447, sub = "Legashi satyr camps", mobs = "Legashi Satyrs, Rogues, Hellcallers", min = 51, max = 55, kind = "camp", status = "reported", x = 58, y = 19, note = "Hyperspawn from level 52, the best Felcloth farm." },
  { zone = "Felwood", map = 1448, sub = "Irontree Cavern", mobs = "Warpwood Shredders, Moss Flayers", min = 53, max = 60, kind = "cave", status = "reported", x = 50, y = 16 },
}
