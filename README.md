# Dragon Quest Monsters: The Withered World · PC mods

**Windows Steam mods.** Pick any of the three mods below. Each has its own guide, settings and language selector. Synthesis Assist follows the game language unless you choose an override.

For Synthesis Assist, save manually before each batch and try one pair first. Check the preview to see which parents and SP the batch will use. [How to restore a save](docs/synthesis-assist.md#restore-a-save)

| Mod | What it does | Download |
| --- | --- | --- |
| [Ultimate Synthesis Assist - Endgame Monster Builds](docs/synthesis-assist.md) | Choose a monster and its talents, adapt one of 18 teams, then scout and breed up to four builds. | [2.6.2 ZIP](packages/Synthesis-Assist-2.6.2.zip) |
| [Minimap Explorer](docs/minimap-explorer.md) | Highlight confirmed mini medals, uncertain rolls and disguised chests. Filter objects separately on each map. | [1.0.5 ZIP](packages/Minimap-Explorer-1.0.5.zip) |
| [Game Pace](docs/game-pace.md) | Adjust dash speed, Zoom animations, battle pacing and field scouting, including movement while a scouting result is pending. | [1.0.0 ZIP](packages/Game-Pace-1.0.0.zip) |

Mod Hub shows **2.6.2** for Synthesis Assist, **1.0.5** for Minimap Explorer and **1.0.0** for Game Pace. Check the [ZIP checksums](docs/release-audit.md#downloads) before installation and check the UE4SS startup log. Synthesis Assist uses build **089**, Minimap Explorer uses build **018** and Game Pace uses build **008**. The [in-game checklist](docs/release-audit.md#in-game-checks) covers batch and controller checks.

**New in 2.6.2** · Open **Monsters → [Monster builds](docs/synthesis-assist.md#monster-builds)** to choose a species and up to three talent trees per slot. Start from scratch or edit one of 18 teams for co-op, PvE and PvP. Drag a portrait into a slot, swap two builds, or keep several of the same species. The team details explain each role and suggest accessories. Choose **Preview builds** to focus on those slots.

Track missing recruits and training in the [scouting guide](docs/synthesis-assist.md#scouting-guide). Set up to four [Monsterpedia goals](docs/synthesis-assist.md#monsterpedia-goals) from all nine ranks. **Monsters → Monster settings** controls whether to keep breeding to the rank cap (+100 for X). Completed builds become in-game favorites.

**F6** prioritizes Monsterpedia goals, then builds, then ordinary pairing. If a batch unlocks your target species, rescan to check its actual talents. **Builds can consume the last copy of a reserved co-op talent.** Read the [F9 review](docs/synthesis-assist.md#batch-review) before confirming.

**Planning rules.** Linear upgrades share one minimum across all tiers. The field guide checks the paddock for a replacement parent before requesting another catch. After a successful batch, the assistant returns to the F6 menu with a summary and shortcuts to pairing rules and search. F6 keeps an existing monster with the required lineage and shows the minimum parent level you set. Selected X routes take priority over ordinary talent reserves. The 15 rare egg talents and their fusions keep their active minimums in ordinary pairing and X routes. The default for each is 50 copies. Finished entries leave the scouting list and release their ingredients. Once all selected entries are registered, the assistant uses your ordinary pairing rules.

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once. All three mods require it. The full download includes UE4SS. If you already have a compatible loader, choose the ModOnly download.
2. Download the desired mod ZIP from [packages](packages). On GitHub, open the ZIP and click **Download raw file**.
3. In Steam, open **Manage → Browse local files**. Extract each chosen ZIP there, alongside the existing `DragonQuestMonsters4` folder. The Lua entry point should end up at `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/<mod>/Scripts/main.lua`.
4. Start the game. Outside battle, open Mod Hub with **F4** or hold **RB (R1)** and click the left stick **(L3)**. Select the mod you want to configure.

Each installed mod includes its English guide at `ue4ss/Mods/<mod>/GUIDE.md`. Open it with a text editor to review the controls offline.

Before using Synthesis Assist, set **Naming after synthesis → Skip** and **Send to the paddock after synthesis → Auto** in the game's settings. Both **F6** and **L3** check these options. If the assistant cannot verify them, it displays a message and waits for you to try again. [Synthesis settings](docs/synthesis-assist.md#required-game-settings)

On first use, Synthesis Assist accepts parents at level **30** or higher with enhancement up to **+50** and a difference of at most **100 SP** per pair. **Exactly two talent trees** starts off. Protection for favourites, party members, reserves and +100 monsters starts on. Updates keep your saved settings. [Parent filters](docs/synthesis-assist.md#choose-a-plan)

Automatic backup is on by default. Open **F4 → Synthesis Assist** and look for **Auto backup before synthesis** under **Batch synthesis**. Each successful backup replaces the previous archive and includes only progress already saved to disk.

## Gamepad quick start

| Where | Controls |
| --- | --- |
| Mod Hub settings for all three mods | **LB/RB** switches tabs where available. **D-pad up/down** selects a row. **A** opens a page or toggles a switch. **D-pad left/right** changes a value or language. **B** goes back or closes the menu. |
| [Game Pace](docs/game-pace.md#gamepad-controls) | Move with the left stick after the meat lands. Use the game's usual dash control. |
| [Minimap Explorer](docs/minimap-explorer.md#gamepad-controls) | Use the game's normal map, zoom and floor controls. Use **F7** on the area map to cycle through enabled categories. Adjust each map in Mod Hub. |
| [Synthesis Assist](docs/synthesis-assist.md#gamepad-controls) | At standard synthesis with both parent slots empty, press **F6** or click and release **L3**. You can use the synthesis menu during the search. The preview opens automatically once both parent slots are empty. By default, **F6** searches and **F5** opens the last batch. Change either key in Mod Hub. **View** opens the guide. **Menu** opens review. Starting a batch requires separate confirmation. |

If the Hub shortcut does nothing, press **F4** and check **Controller: R1 + L3** in Mod Hub's own settings. Controller navigation in Mod Hub requires its controller DLL. On Steam Deck, press **A** in the assistant's search box to request the on-screen keyboard. If it does not appear, press **Steam+X**. Physical input and Steam Deck behavior still need in-game verification.

Each ZIP includes an `enabled.txt` file that tells UE4SS to load that mod. If you removed this file to disable the mod, extracting an update restores it. To keep the mod disabled at the loader, skip that file during extraction or remove it before restarting, and keep any existing entry for that mod in `ue4ss/Mods/mods.txt` set to `0`. Mod Hub also remembers its own on/off switch for each mod. [UE4SS loader behavior](https://github.com/UE4SS-RE/RE-UE4SS/blob/main/UE4SS/src/UE4SSProgram.cpp#L1491-L1558)

## Language

Synthesis Assist follows the game's text language. Choose **Language** in its Mod Hub settings to override it until you next change the game language. Game Pace and Minimap Explorer start in English and keep their own **General → Language** settings. All three support English, French, Italian, German, Spanish (Spain), Simplified Chinese, Traditional Chinese, Japanese and Korean.

## Updating and rolling back

Close the game. Keep a known working copy outside `ue4ss/Mods`, then extract the new ZIP into the game directory and allow it to replace matching files. Keep your existing `ModHub/settings` folder, map cache and `ue4ss/SynthesisAssist-*` files.

Build **000** is the only stable rollback baseline. Its ZIP filenames match the current downloads. Check an archived copy against the [historical hashes](docs/versioning.md#historical-zip-hashes) before restoring it with the game closed. Restoring mod files leaves completed syntheses in your save.

## Repository

- [mods](mods) contains the runtime files, including Lua sources and native helpers.
- [native](native) contains the C++ sources for the shipped helpers.
- [Building and testing](docs/building.md) explains how to rebuild and verify the downloads.
- [Release audit](docs/release-audit.md) records offline results and the scope of in-game verification.
- [Third-party credits](THIRD_PARTY.md) identifies dependencies and data sources.

An unofficial fan project. Game names and trademarks belong to their respective owners.

## License

Tashi’s original work is licensed for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE).

Required Notice: Copyright 2026 Tashi

Find these mods on Nexus Mods at [Ultimate Synthesis Assist - Endgame Monster Builds](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/23), [Minimap and Treasure Markers](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/24), and [Faster Travel and Scouting](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/25). Third-party components retain their [own notices](THIRD_PARTY.md).
