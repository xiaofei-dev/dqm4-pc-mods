# Release audit

The UE4SS startup log identifies build **115** for Synthesis Assist, **024** for Minimap Explorer, **013** for Game Pace and **122** for Party Swap. The launcher is a separate, optional download.

## Downloads

| Package | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.5.zip](../packages/Game-Pace-1.0.5.zip) | `ce759d75569e8a39bcdbee4c03a4c26a039fb2de5518b631d44be239f8476974` |
| [Minimap-Explorer-1.0.11.zip](../packages/Minimap-Explorer-1.0.11.zip) | `1ad2daa527eb93021a89e575406e71723924dea95725aa17de0cd0fb04d16433` |
| [Synthesis-Assist-3.2.11.zip](../packages/Synthesis-Assist-3.2.11.zip) | `0195c6b911a0bfe5665f7ea8db29b2bee417737ae46436a5038712112a4796cc` |
| [Party-Swap-1.1.12.zip](../packages/Party-Swap-1.1.12.zip) | `d39decd17e3da95418715a10274c506079c6b6b69b740bdb9e8bbf4a2ac50e2f` |
| [DQM4Launcher-Optional-1.1.12.zip](../packages/DQM4Launcher-Optional-1.1.12.zip) | `cbd8f08b6fb5af1feb3179e1660dc5189da2b6c6f94d1317814c20f8f2a337c0` |

The extracted `DQM4Launcher.exe` has SHA-256 `96cc13a24d6b93ba36308ae4e08b53f1a1b83a32d8cca5cee9fb307187b202f1`. A fresh .NET Framework build matched after excluding the compiler timestamp, module version ID and the same ID in a compiler-generated type name. Always compare the published download against the unmodified hashes above.

## Offline checks

Test environment on 2026-12-16 covers the Steam Windows build 1.0.1.0, UE4SS 4.0.0, [stock Mod Hub 1.3.2](https://github.com/OneCritNick/DQM4-ModHub/releases/tag/v1.3.2) and a separate local translation of the Hub. Neither Hub is included. Reproduction steps are in [Building and testing](building.md) and the [shared development standard](mod-standard.md).

- [Source inspection](../tools/review_source.py) traversed 79,925 lines in 234 runtime, native and configuration files. All 194 Lua files compiled under Lua 5.4. The scan checks text, imports and shared language files. Targeted manual review covered changes and critical interactions. Generated catalogs count toward the scan. Their individual game facts and every translated sentence have not been independently verified.
- The main regression suite passed all 1,517 cases on each Hub variant, with zero skips on both runs. Stock checks use a clean source export. Localized checks use the four extracted downloads. The suite includes separate client VMs sharing a registry, handoff from Auto to a manual language, persisted settings and toggles for pausing on online screens.
- A separate coexistence test loaded copies of settings with all four clients and Graphics Settings Suite, including 19 cold starts. The stock Hub may select its first tab after a translated tab changes names. Verify values separately from tab position.
- Synthesis Assist covers shortcut changes during scans and batches, stop requests from the active batch, controller recovery, task visibility and selection. Game Pace covers unavailable clocks and transient speed failures. Minimap Explorer covers stale maps, floors, container visibility, F7 and retries after a Hub error. Party Swap covers F10 conflicts, hold cancellation, quotes invalidated by a widget rebuild, DLC settings and the separate mode picker.
- Standalone Party Swap checks passed for nine languages, 30 field cases, 24 controller gestures and 1,152 DLC setting combinations. Startup tests include configurations with and without Hub. All 122 launcher checks passed. Download checks compare the actual bytes of the four archives against source and verify the separate launcher and guides.
- All gameplay input and widget tests used simulated state. The [UE4SS regression notes](ue4ss-regressions.md) cover controller and widget transitions. In-game acceptance below remains pending. No purchase, live save edit or Steam option change was used to obtain these results.

## In-game checks

1. Outside battle, press **F4**. Verify the versions above. Select **Auto (game)** for one mod and a different language for another. Change the game's text language and restart. Verify that the automatic choice follows the game and the manual choice stays fixed. Return the second mod to Auto. Check that existing map filters, speed controls and shortcuts remain unchanged.
2. Save manually and check the [required game settings](synthesis-assist.md#required-game-settings). Review the [automatic training switches](synthesis-assist.md#use-items-and-train-a-completed-monster) before scanning. Try **F6** in the field, toggle tasks with **F2** or a one-second **L3** hold and confirm the preference survives reopening the menu.
3. At empty parent selection, use **F6** or hold **L3** for one second. Check all five main tabs, priority switches, protected parents and selected goals. Verify the highlighted row matches the detail card. Test one drag, a cancelled drag, controller navigation and returning from **F8** help.
4. Compare the [build requirements](synthesis-assist.md#build-requirements), estimated levels and seed use with the current individual. Inspect one pair in **F9** review. Check parents, lost talents and SP. Cancel once and confirm nothing was submitted. Only proceed with a pair you intend to breed. Review the result in **F5** and verify the backup.
5. Compare a known pot with loot and an empty pot on both maps. Toggle the setting under **General** and check the marker after pickup. Cycle categories with **F7**, change floors, then revisit the area.
6. Test Game Pace in solo play with Normal and Fast. Check the result screen, experience animations, the Online Master prize wheel and its final popup. Confirm the next menu returns to normal speed. Check scouting movement after throwing meat and after closing the menu.
7. In the field, briefly tap F10 or A / ×, then hold for one second and release. Verify the active and reserve rows, large monsters, empty slots and a blocked swap. At the shop, cancel a quote, leave and reopen the screen. Verify the next order requires a fresh review. Check the [online settings](party-swap.md#buying-limited-items) before testing.
8. Test the [optional picker](launcher.md) separately. Check both startup choices, cancellation and restoring the previous Steam option. For Hub issues, hover the affected control in F4 and press Ctrl+F9. Check pause and resume, including a manually disabled client, a held input and a pending confirmation.

## Previous public downloads

Use these hashes to identify older copies. Older ZIPs may share a filename with a different build. The [historical hashes](versioning.md#historical-zip-hashes) cover early builds. Earlier benchmarks and test procedures remain in the [2.6.2 release audit](https://github.com/xiaofei-dev/dqm4-pc-mods/blob/c2a613ef76a462648f264db0e6305611a363957d/docs/release-audit.md).

| Archive | SHA-256 |
| --- | --- |
| `Game-Pace-1.0.3.zip` | `2e8693e24eb0de1d5037536c0d4825f279cc8aeadf5f67877198403d399e424c` |
| `Minimap-Explorer-1.0.9.zip` | `e6a22607d5411df80164484d52c8b257c15bcadd7ab6bd1d7d2428ed7d57a7bd` |
| `Synthesis-Assist-3.2.9.zip` | `db6cb9350a2bbaea73b5c2e35f25264270eb8ecd6baba5bc2fd1474732788b24` |
| `Game-Pace-1.0.0.zip` | `ce249c5441d4410b2333ce300705cf4d38e52941ebfbeaab79ca1bf519e04c9e` |
| `Minimap-Explorer-1.0.5.zip` | `842d5720d0605b633bffabbd03d486982dc1961988eb0eb017790bc7c310020e` |
| `Synthesis-Assist-2.6.2.zip` | `f47a6ef25c99c12ecee624b60894a7c38b3557ceb00db822a778b5bba3facedc` |
| `Synthesis-Assist-2.0.4.zip` | `e92a566d2ff60a0dab2ed084850e24b3b6a92ed9c795f7ea266a43bf2297f6b9` |
| `Minimap-Explorer-1.0.3.zip` | `f455a849af98b9371402ac88393d86662839ae472b5cc8ce01768871f97fc827` |
| `Synthesis-Assist-1.2.4.zip` | `f657d0096d963131c5d5fe71ff5dafae56268ffb505cdf20b6b91fc18c1a561c` |
| `Minimap-Explorer-1.0.0.zip` | `d1b4fe3d8bacce3f11257759b742b0b4fd7f54f72b72e5553edb6c89428a4b00` |
| `Synthesis-Assist-1.0.0.zip` | `c2b27c2265742312b24712008037836ec60055791b854d3d6bc5887b8c700bce` |
