# Release audit

The three Windows Steam mods install independently. Mod Hub shows version **3.2.9** for Synthesis Assist, **1.0.9** for Minimap Explorer and **1.0.3** for Game Pace. The UE4SS startup log identifies build **113** for Synthesis Assist, **022** for Minimap Explorer and **011** for Game Pace.

## Downloads

| Package | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.3.zip](../packages/Game-Pace-1.0.3.zip) | `2e8693e24eb0de1d5037536c0d4825f279cc8aeadf5f67877198403d399e424c` |
| [Minimap-Explorer-1.0.9.zip](../packages/Minimap-Explorer-1.0.9.zip) | `e6a22607d5411df80164484d52c8b257c15bcadd7ab6bd1d7d2428ed7d57a7bd` |
| [Synthesis-Assist-3.2.9.zip](../packages/Synthesis-Assist-3.2.9.zip) | `db6cb9350a2bbaea73b5c2e35f25264270eb8ecd6baba5bc2fd1474732788b24` |

Each ZIP contains a single mod, its native helpers, its English guide and an empty loader marker. Install UE4SS and Mod Hub separately. The [installation steps](../README.md#installation) explain where to extract the files.

## Offline checks

- The three ZIPs contain 270 files in total. `python tools/check_release.py` compares every entry with the runtime tree and guide, checks links and version numbers, and verifies the SHA-256 values above. See [building and testing](building.md) and [build history](versioning.md).
- The Windows offline suite passed all 1,492 tests against the source files with Mod Hub 1.3.2. The unpacked releases passed the same 1,492 tests with a locally extended Mod Hub 1.1.0. This local extension is separate from all three downloads.
- Registry tests used Mod Hub 1.1.0, 1.2.0 and 1.3.2. Checks covered nine languages, independent settings, old preferences, startup before the game applies its language, switching back to Auto, and restarts. Map tests also checked the F7 filter across language changes.
- The tests use simulated game state, input and widgets. The [UE4SS regression notes](ue4ss-regressions.md) cover controller and widget transitions. Rendering, physical controls, actual reward timing and saved-game behavior still need in-game verification.

## In-game checks

1. Outside battle, press **F4**. Verify the versions above. Select **Auto (game)** for one mod and a different language for another. Change the game's text language and restart. Verify that the automatic choice follows the game and the manual choice stays fixed. Return the second mod to Auto. Check that existing map filters, speed controls and shortcuts remain unchanged.
2. Save manually and check the [required game settings](synthesis-assist.md#required-game-settings). Review the [automatic training switches](synthesis-assist.md#use-items-and-train-a-completed-monster) before scanning. Try **F6** in the field, toggle tasks with **F2** or a one-second **L3** hold and confirm the preference survives reopening the menu.
3. At empty parent selection, use **F6** or hold **L3** for one second. Check all five main tabs, priority switches, protected parents and selected goals. Verify the highlighted row matches the detail card. Test one drag, a cancelled drag, controller navigation and returning from **F8** help.
4. Compare the [build requirements](synthesis-assist.md#build-requirements), estimated levels and seed use with the current individual. Inspect one pair in **F9** review. Check parents, lost talents and SP. Cancel once and confirm nothing was submitted. Only proceed with a pair you intend to breed. Review the result in **F5** and verify the backup.
5. Compare a known pot with loot and an empty pot on both maps. Toggle the setting under **General** and check the marker after pickup. Cycle categories with **F7**, change floors, then revisit the area.
6. Test Game Pace in solo play with Normal and Fast. Check the result screen, experience animations, the Online Master prize wheel and its final popup. Confirm the next menu returns to normal speed. Check scouting movement after throwing meat and after closing the menu.

## Previous public downloads

Use these hashes to identify older copies. Older ZIPs may share a filename with a different build. The [historical hashes](versioning.md#historical-zip-hashes) cover early builds. Earlier benchmarks and test procedures remain in the [2.6.2 release audit](https://github.com/xiaofei-dev/dqm4-pc-mods/blob/c2a613ef76a462648f264db0e6305611a363957d/docs/release-audit.md).

| Archive | SHA-256 |
| --- | --- |
| `Game-Pace-1.0.0.zip` | `ce249c5441d4410b2333ce300705cf4d38e52941ebfbeaab79ca1bf519e04c9e` |
| `Minimap-Explorer-1.0.5.zip` | `842d5720d0605b633bffabbd03d486982dc1961988eb0eb017790bc7c310020e` |
| `Synthesis-Assist-2.6.2.zip` | `f47a6ef25c99c12ecee624b60894a7c38b3557ceb00db822a778b5bba3facedc` |
| `Synthesis-Assist-2.0.4.zip` | `e92a566d2ff60a0dab2ed084850e24b3b6a92ed9c795f7ea266a43bf2297f6b9` |
| `Minimap-Explorer-1.0.3.zip` | `f455a849af98b9371402ac88393d86662839ae472b5cc8ce01768871f97fc827` |
| `Synthesis-Assist-1.2.4.zip` | `f657d0096d963131c5d5fe71ff5dafae56268ffb505cdf20b6b91fc18c1a561c` |
| `Minimap-Explorer-1.0.0.zip` | `d1b4fe3d8bacce3f11257759b742b0b4fd7f54f72b72e5553edb6c89428a4b00` |
| `Synthesis-Assist-1.0.0.zip` | `c2b27c2265742312b24712008037836ec60055791b854d3d6bc5887b8c700bce` |
