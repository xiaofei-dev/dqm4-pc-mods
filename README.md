# Dragon Quest Monsters: The Withered World · PC mods

**Development snapshot.** The ZIPs below are available for testing. See the [development handoff](DEVELOPMENT-HANDOFF.md) for the accepted checksums, offline results and outstanding gameplay checks.

Choose any combination of these Windows Steam mods. They share [Mod Hub](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) and have independent settings, language choices and downloads.

| Mod and guide | What you can do | Download |
| --- | --- | --- |
| [Synthesis Assist](docs/synthesis-assist.md) | Plan up to four builds from [30 teams with secondary lineage](docs/secondary-lineage.md), train parents, protect completed monsters and review batches. | [3.2.46 ZIP](packages/Synthesis-Assist-3.2.46.zip) |
| [Minimap Explorer](docs/minimap-explorer.md) | Track treasure, medals and searchable pots with separate filters on each map. | [1.0.14 ZIP](packages/Minimap-Explorer-1.0.14.zip) |
| [Game Pace](docs/game-pace.md) | Adjust travel, scouting and Fast battle playback through local results. | [1.0.6 ZIP](packages/Game-Pace-1.0.6.zip) |
| [One-Button Party Swap - Utility Pack](docs/party-swap.md) | Hold F10 or A / × for a second to exchange both party rows. Optional DLC controls and shop quotes. | [1.1.13 ZIP](packages/Party-Swap-1.1.13.zip) |

The [optional Steam mode picker](packages/DQM4Launcher-Optional-1.1.13.zip) is separate. Read the [setup instructions](docs/launcher.md) before changing Steam launch options. None of the four mod ZIPs contains an EXE.

In the UE4SS startup log, Synthesis Assist uses build **150**, Minimap Explorer uses build **027**, Game Pace uses build **014** and Party Swap uses build **123**. Check [ZIP checksums](docs/release-audit.md#downloads) and [in-game checks](docs/release-audit.md#in-game-checks).

In [Synthesis Assist 3.2.46](docs/synthesis-assist.md), set minimums next to owned counts in **Talent reserves**. Choose specific talents for a monster in **Monsters → Monster builds**. Choose [New copy](docs/synthesis-assist.md#new-copy) at any stage to keep the goal and search the current roster again. Existing completion locks stay in place. The plan tree compares six stats across generations. The field guide tracks missing parents, reserve shortages and training. The preview refreshes automatically after a successful batch. The [3.2.16 verification notes](docs/synthesis-validation-3.2.16.md) cover interrupted scans and save changes.

## Mod Hub 1.3.2

Use the [stock Hub](https://github.com/OneCritNick/DQM4-ModHub/releases/tag/v1.3.2). The four mods include their own translations. Stock Hub can return to the first settings tab when its translated label changes. This does not reset the saved language or gameplay settings. **Auto** follows the loaded game language. A manual selection stays fixed until you choose Auto for that mod. [Language settings](#language)

- **Online screens** pause managed mods by default. Interrupted batches never resume automatically. Recheck the last batch in F5. A held swap or purchase quote must be started again. To leave map markers active, disable **Pause visual mods too** in Hub settings.
- **Online shopping and prize playback** require the loader to be active and **Pause mods online** off. This setting affects every managed mod. The optional picker's Online mode starts a session without UE4SS. Read the [shop instructions](docs/party-swap.md#buying-limited-items) before attempting a purchase.
- **Input** uses F4 for the Hub, F2 for tasks, F5 for history, F6 for plans, F7 for area filtering, F8 for help or cancellation, F9 for batch review and F10 for a held swap. Avoid assigning the Hub menu to another mod's shortcut. For diagnostics, open F4, hover over the relevant control and press Ctrl+F9.

**Before using Synthesis Assist**, save manually. A refresh can spend SP on verified completed builds and use size or personality items from your bag at any point in the story. These switches start on. Review [automatic training](docs/synthesis-assist.md#use-items-and-train-a-completed-monster) before the first scan. Start with a single pair and check the parents, reserve use and SP in [batch review](docs/synthesis-assist.md#batch-review). Confirming a batch consumes the listed parents. Use **Monsters → Completed** to protect a monster you want to keep. [How to restore a save](docs/synthesis-assist.md#restore-a-save)

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once. Use version 1.3.2 for all four settings pages. Party Swap also supports basic swaps with UE4SS and UEHelpers alone. The full download includes UE4SS. If you already have a compatible loader, choose the ModOnly download.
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
| Mod Hub settings for all four mods | **LB/RB** switches tabs where available. **D-pad up/down** selects a row. **A** opens a page or toggles a switch. **D-pad left/right** changes a value or language. **B** goes back or closes the menu. |
| [Party Swap](docs/party-swap.md#gamepad-controls) | Hold A / × for one second while free to move. Release before another swap. A short press keeps the usual action. |
| [Game Pace](docs/game-pace.md#gamepad-controls) | Move with the left stick after the meat lands. Use the game's usual dash control. |
| [Minimap Explorer](docs/minimap-explorer.md#gamepad-controls) | Use the game's normal map, zoom and floor controls. Use **F7** on the area map to cycle through enabled categories. Adjust each map in Mod Hub. |
| [Synthesis Assist](docs/synthesis-assist.md#gamepad-controls) | At standard synthesis with both parent slots empty, press **F6** or hold **L3** alone for one second. You can use the synthesis menu during the search. The preview opens automatically once both parent slots are empty. By default, **F6** searches and **F5** opens the last batch. Change either key in Mod Hub. **View** opens the guide. **Menu** opens review. Starting a batch requires separate confirmation. |

If the Hub shortcut does nothing, press **F4** and check **Controller: R1 + L3** in Mod Hub's own settings. Controller navigation in Mod Hub requires its controller DLL. On Steam Deck, press **A** in the assistant's search box to request the on-screen keyboard. If it does not appear, press **Steam+X**. Physical input and Steam Deck behavior still need in-game verification.

Each mod ZIP includes an `enabled.txt` file that tells UE4SS to load that mod. If you removed this file to disable the mod, extracting an update restores it. To keep the mod disabled at the loader, skip that file during extraction or remove it before restarting, and keep any existing entry for that mod in `ue4ss/Mods/mods.txt` set to `0`. Mod Hub also remembers its own on/off switch for each mod. [UE4SS loader behavior](https://github.com/UE4SS-RE/RE-UE4SS/blob/main/UE4SS/src/UE4SSProgram.cpp#L1491-L1558)

## Language

Choose **Auto (game)** in each mod's language setting to follow the current game text after loading. A manual choice stays in place across restarts and changes to the game language. Select Auto again to resume syncing. The switch is in **Settings** for Synthesis Assist, and **General** for Game Pace, Minimap Explorer and Party Swap. All four support English, French, Italian, German, Spanish (Spain), Simplified Chinese, Traditional Chinese, Japanese and Korean.

## Updating and rolling back

Close the game. Keep a known working copy outside `ue4ss/Mods`, then extract the new ZIP into the game directory and allow it to replace matching files. Keep your existing `ModHub/settings` folder, map cache and `ue4ss/SynthesisAssist-*` files.

For a rollback, check your archived ZIP against the [previous release hashes](docs/release-audit.md#previous-public-downloads) or [historical hashes](docs/versioning.md#historical-zip-hashes). Restore the older mod files with the game closed. Changes already made to your save remain in effect.

## Repository

Start with the [mod development and acceptance standard](docs/mod-standard.md) when adding a mod or reviewing a change. Use English for repository documentation and packaged instructions. Keep in-game text in the localization files.

- [mods](mods) contains the runtime files, including Lua sources and native helpers.
- [native](native) contains the C++ helper sources and the optional C# launcher.
- [Building and testing](docs/building.md) explains how to rebuild and verify the downloads.
- [Team catalog maintenance](docs/updating-synthesis-teams.md) explains how to review and update the bundled builds.
- [Synthesis Assist UI/UX specification](docs/synthesis-ui-ux.md) covers stable layouts, input, localization and regression checks.
- [Synthesis Assist feature and UI audit](docs/synthesis-audit.md) maps player actions to regression tests and lists pending in-game checks.
- [Release audit](docs/release-audit.md) records offline results and the scope of in-game verification.
- [Third-party credits](THIRD_PARTY.md) identifies dependencies and data sources.

An unofficial fan project. Game names and trademarks belong to their respective owners.

## License

Tashi’s original work is licensed for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE).

Required Notice: Copyright 2026 Tashi

Find these mods on Nexus Mods at [Ultimate Synthesis Assist - Endgame Monster Builds](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/23), [Minimap and Treasure Markers](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/24), and [Faster Travel and Scouting](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/25). Third-party components retain their [own notices](THIRD_PARTY.md).
