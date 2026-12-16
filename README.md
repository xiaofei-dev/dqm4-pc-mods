# Dragon Quest Monsters: The Withered World · PC mods

Choose any combination of these Windows Steam mods. They share [Mod Hub](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) and have independent settings, language choices and downloads.

| Mod and guide | What you can do | Download |
| --- | --- | --- |
| [Synthesis Assist](docs/synthesis-assist.md) | Plan up to four builds, adapt one of 22 teams, track catches and training, and review batches before breeding. | [3.2.9 ZIP](packages/Synthesis-Assist-3.2.9.zip) |
| [Minimap Explorer](docs/minimap-explorer.md) | Find treasure, medals and pots with loot. Filter the minimap and area map separately. | [1.0.9 ZIP](packages/Minimap-Explorer-1.0.9.zip) |
| [Game Pace](docs/game-pace.md) | Adjust dash speed, travel, scouting and local battle playback through results. | [1.0.3 ZIP](packages/Game-Pace-1.0.3.zip) |

The UE4SS startup log identifies each download. Synthesis Assist uses build **113**, Minimap Explorer uses build **022** and Game Pace uses build **011**. Check the [ZIP checksums](docs/release-audit.md#downloads) and the [in-game checklist](docs/release-audit.md#in-game-checks).

## What's new

- **All three mods** follow the game's text language by default. To keep a different language for one mod, select it in **F4**. [Language settings](#language)
- **Synthesis Assist** opens plans in the field with **F6**. Hold **L3** for one second or press **F2** to toggle the task list. Review [build requirements](docs/synthesis-assist.md#build-requirements), training levels and seed estimates. Use **Reserves** to check protected parents and talent minimums. [Completed](docs/synthesis-assist.md#completed-individuals) lets you compare a finished monster against other builds of its species.
- **Minimap Explorer** recognizes shared postgame rooms. In **General**, turn off the loot-only filter to include empty or unconfirmed pots. [Map filter controls](docs/minimap-explorer.md#quick-filter-on-the-area-map)
- **Game Pace** extends Fast through experience, results and the Online Master prize popup. The game controls the prize and network timing. [After a fast battle](docs/game-pace.md#after-a-fast-battle)

**Before using Synthesis Assist**, save manually. A refresh can spend SP on verified completed builds and use size or personality items after the story. These switches start on. Review [automatic training](docs/synthesis-assist.md#use-items-and-train-a-completed-monster) before the first scan. Start with a single pair and check the parents, reserve use and SP in [batch review](docs/synthesis-assist.md#batch-review). Confirming a rebuild that uses the original monster consumes it. **Start fresh** keeps that individual locked. [How to restore a save](docs/synthesis-assist.md#restore-a-save)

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
| [Synthesis Assist](docs/synthesis-assist.md#gamepad-controls) | At standard synthesis with both parent slots empty, press **F6** or hold **L3** alone for one second. You can use the synthesis menu during the search. The preview opens automatically once both parent slots are empty. By default, **F6** searches and **F5** opens the last batch. Change either key in Mod Hub. **View** opens the guide. **Menu** opens review. Starting a batch requires separate confirmation. |

If the Hub shortcut does nothing, press **F4** and check **Controller: R1 + L3** in Mod Hub's own settings. Controller navigation in Mod Hub requires its controller DLL. On Steam Deck, press **A** in the assistant's search box to request the on-screen keyboard. If it does not appear, press **Steam+X**. Physical input and Steam Deck behavior still need in-game verification.

Each ZIP includes an `enabled.txt` file that tells UE4SS to load that mod. If you removed this file to disable the mod, extracting an update restores it. To keep the mod disabled at the loader, skip that file during extraction or remove it before restarting, and keep any existing entry for that mod in `ue4ss/Mods/mods.txt` set to `0`. Mod Hub also remembers its own on/off switch for each mod. [UE4SS loader behavior](https://github.com/UE4SS-RE/RE-UE4SS/blob/main/UE4SS/src/UE4SSProgram.cpp#L1491-L1558)

## Language

Choose **Auto (game)** in each mod's language setting to follow the current game text after loading. A manual choice stays in place across restarts and changes to the game language. Select Auto again to resume syncing. The switch is in **Settings** for Synthesis Assist, and **General** for Game Pace and Minimap Explorer. All three support English, French, Italian, German, Spanish (Spain), Simplified Chinese, Traditional Chinese, Japanese and Korean.

## Updating and rolling back

Close the game. Keep a known working copy outside `ue4ss/Mods`, then extract the new ZIP into the game directory and allow it to replace matching files. Keep your existing `ModHub/settings` folder, map cache and `ue4ss/SynthesisAssist-*` files.

For a rollback, check your archived ZIP against the [previous release hashes](docs/release-audit.md#previous-public-downloads) or [historical hashes](docs/versioning.md#historical-zip-hashes). Restore the older mod files with the game closed. Changes already made to your save remain in effect.

## Repository

- [mods](mods) contains the runtime files, including Lua sources and native helpers.
- [native](native) contains the C++ sources for the shipped helpers.
- [Building and testing](docs/building.md) explains how to rebuild and verify the downloads.
- [Team catalog maintenance · 中文](docs/updating-synthesis-teams.md) explains how to review and update the bundled builds.
- [Synthesis Assist UI/UX specification · 中文](docs/synthesis-ui-ux.md) covers stable layouts, input, localization and regression checks.
- [Release audit](docs/release-audit.md) records offline results and the scope of in-game verification.
- [Third-party credits](THIRD_PARTY.md) identifies dependencies and data sources.

An unofficial fan project. Game names and trademarks belong to their respective owners.

## License

Tashi’s original work is licensed for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE).

Required Notice: Copyright 2026 Tashi

Find these mods on Nexus Mods at [Ultimate Synthesis Assist - Endgame Monster Builds](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/23), [Minimap and Treasure Markers](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/24), and [Faster Travel and Scouting](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/25). Third-party components retain their [own notices](THIRD_PARTY.md).
