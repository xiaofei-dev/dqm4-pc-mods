# Minimap Explorer

**Beta · 1.0.14 build 027.** Choose which markers to show on each map. Try the [quick filter](#quick-filter-on-the-area-map) to focus on one category as you explore.

Press **F4** outside battle and open **Minimap Explorer** in Mod Hub. Use **General** for language and settings shared by both maps. The circular **Minimap** and **Area map** have independent filters. Each tab offers the same five categories, all on by default. Hover over an option or select it with the D-pad to read its help.

**General → Medal highlights** defaults to **Always on**. Both maps mark confirmed medals, pending rewards and live disguised chests alongside your other markers. You can still turn off **Mini medals** separately on either map.

- **Medals only on area map** opens the area map on the medal filter each time. Press F7 once to return to the normal categories for that visit. The minimap keeps its usual categories and medal highlights.
- **F7 only** keeps confirmed medals gold during normal play. Open the area map and press F7 for pending rewards and disguised chests.

| Category | What it shows |
| --- | --- |
| Mini medals | Confirmed, uncollected mini medals. Turning this off hides those locations even if their original category is on. |
| Treasure chests | Unopened treasure chests. |
| Wooden chests | Wooden chests that are ready to open, including those that have refilled. |
| Gathering spots | Plants, ore and other available resources. |
| Searchable objects | Bags, pots, barrels, bottles, dressers and bookshelves. |

**General → Only show pots with items** is on by default for both maps. It keeps items, accessories, gold and mini medals. An interaction cursor alone cannot confirm loot. The filter checks the fixed reward or the current random roll. If placement data is missing, it looks for the game's active item glow.

Turn the filter off to include empty pots and pots with unknown contents. In postgame areas, a searchable pot can share a location ID with a reward you already collected. Its ordinary pot icon stays on both maps even outside interaction range while the pot is visible and usable. It does not count as a new item or mini medal. The icon disappears when you open the pot. Barrels, bags and other categories keep their existing settings.

The mod checks the current room when several interiors share the town world. In postgame areas it also recognizes the original room's placement IDs. When you approach a searchable pot, the minimap checks the interaction prompt even while the area item list is still loading. Pot and barrel icons stay at their map positions as you move or turn. The player arrow may briefly overlap an icon when you pass directly over it.

If the same chest is loaded on two floors during a transition, each map checks its own floor before merging duplicate markers. When the game reports an opened chest while an older copy still appears on the field, both maps hide its marker for that scan. The next scan checks again so a refilled wooden chest or an unopened chest in another save can appear.

A gold star marks a confirmed medal, even inside a wooden chest. Regular treasure chests have a red arched lid and a gold lock. Refillable wooden chests use a square crate with crossed planks. The Mod Hub status shows how many markers are visible and how many of those are medals. Each medal counts once in the total. Check the floor shown on the area map when comparing the two views. The mod waits for the new floor's coordinates when the map reuses a previous floor's image.

**Minimap · Range** defaults to 2× and adjusts from 1× to 2× in 0.1× steps. At 2× you can see twice as far in each direction. The mod uses the same scale for the scrolling map image and its markers. The ring and player arrow keep their original size. If the image cannot fill the circle, the mod restores the native range.

The minimap follows your position and facing. The area map uses the floor you are browsing. During a floor change, markers can briefly disappear while the map image catches up.

In dungeons, overlapping walkways can share a single map. The mod checks nearby walkable surfaces and uses height to filter steep drops close to you when other floor data is missing. Marker alignment on stacked paths still needs in-game verification.

**Area map · Marker size** scales all area map markers from 1× to 4× in 0.25× steps and defaults to 3×.

## Quick filter on the area map

With the area map open, press **F7** to cycle through **My settings → Mini medals → All chests → Gathering spots → Searchable objects → My settings**. The filter skips disabled groups. **All chests** combines the chest types you enabled. A group can be empty if no matching locations are known on that floor.

**Mini medals** shows the reward check for the selected floor. Gold always means a confirmed reward.

| Marker or count | Meaning |
| --- | --- |
| Gold star | An uncollected fixed medal or a verified medal in this roll. |
| Blue question mark | A possible medal location whose current reward has yet to be confirmed. |
| Red exclamation mark | A live monster disguised as a chest. Battle drops are separate from confirmed medals. |
| Other rolls | The current reward is something else. These containers stay off the medal filter. |
| Searched | Containers already searched, including ones that gave an ordinary item. This counts locations, not medals earned. |
| Unplaced | The mod lacks a usable position for a confirmed or pending point. This is a subset of the counts above. |

A visit can teach the minimap the position of a pot even if you never open the area map. Only the coordinates are saved. The reward is checked again after travel, collection and refills.

The filter label shows the current selection. You can change floors without losing the filter. Closing the map or changing Mod Hub settings restores your chosen opening mode. F7 leaves the minimap and your saved switches unchanged.

**Coverage depends on the loaded area.** Gathering spots and searchable objects come from objects the game has loaded on your current floor. Chests and medals can also use spawn positions the game has loaded or your installation has already observed. Unvisited or unloaded floors may have few or no markers. Visit the floor to check its live objects. Markers may disappear briefly while the next floor loads.

## Gamepad controls

Hold **RB (R1)** and click **L3** outside battle. Select **Minimap Explorer** with the D-pad and press **A**. Use **LB/RB** to switch tabs and **D-pad up/down** to select a row. Press left/right to change range, size or language and **A** to toggle markers. Press **B** twice to return to the game.

Use the game's normal controls to pan, zoom and switch floors. The temporary F7 filter is a keyboard shortcut. On a controller, choose **General → Medal highlights** with D-pad left or right. Use the **Area map** tab to choose categories.

Mod Hub 1.3.2 dims marker size when every area marker is off. Medal highlights and the pot filter remain available as long as either map can use them. The default online pause applies here too. If you turn off **Pause visual mods too**, these local markers can remain visible. After entering another area, wait for the new map layer before relying on chest markers.

## Mod Hub and shortcuts

F7 changes only the open area map. If F7 also opens Mod Hub, choose another Hub key to use the filter. After travel, wait for the current map and player marker before comparing floors. If a marker seems missing, check both map filters, the current floor and the loot-only pot option.

In Mod Hub 1.3.2, open F4 and hover over a control, then press **Ctrl+F9** to send diagnostics to UE4SS.log. Include the version, build, language and input device when reporting a problem.

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once. Use 1.3.2 for the controls below. Its full download includes UE4SS. If you already have a compatible UE4SS installation, choose the ModOnly download.
2. In Steam, choose **Manage → Browse local files** for the game. Extract `Minimap-Explorer-1.0.14.zip` here, alongside the existing `DragonQuestMonsters4` folder. Check for `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/MinimapExplorer/Scripts/main.lua`.
3. Start the game and open **Minimap Explorer** in Mod Hub. Check the **Minimap** and **Area map** controls on the same page.

Minimap Explorer uses the game's text language for its menu and status messages by default. Open **General → Language** and use the arrows or press left or right on the D-pad to change just this mod. Choose **Auto (game)** to follow the game's text language once it has loaded. A manual choice stays in effect across restarts and changes to the game language until you select Auto again.

Choose English, French, Italian, German, European Spanish, Simplified Chinese, Traditional Chinese, Japanese or Korean. Each language appears under its own name.

### Update or remove

Close the game first. To update, extract the new ZIP into the same Steam directory and replace matching files. Keep your Mod Hub settings. If you disabled loading by removing `enabled.txt`, skip that file when updating and keep any existing MinimapExplorer entry in `mods.txt` set to 0.

To remove this mod, move only `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/MinimapExplorer` outside the game directory. Leave Mod Hub, its settings, UE4SS and other mods in place.

## Marker sources

The thirteen marker images were drawn for this mod. Positions come from loaded game objects and spawners. The mod includes 108 positions observed in the game on 14 map sheets. It checks the game build, map sheet and placement ID before using any recorded position. Your local observations can add more locations. Collection state and confirmed rewards always come from the running game. No external map database is bundled or downloaded.
