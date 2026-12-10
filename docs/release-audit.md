# Release audit · 1.0.0

The three Windows Steam mods install independently. Mod Hub displays **1.0.0**. The UE4SS log identifies build **029** for Synthesis Assist, **013** for Minimap Explorer and **008** for Game Pace.

## Downloads

| Package | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.0.zip](../packages/Game-Pace-1.0.0.zip) | `ce249c5441d4410b2333ce300705cf4d38e52941ebfbeaab79ca1bf519e04c9e` |
| [Minimap-Explorer-1.0.0.zip](../packages/Minimap-Explorer-1.0.0.zip) | `d1b4fe3d8bacce3f11257759b742b0b4fd7f54f72b72e5553edb6c89428a4b00` |
| [Synthesis-Assist-1.0.0.zip](../packages/Synthesis-Assist-1.0.0.zip) | `c2b27c2265742312b24712008037836ec60055791b854d3d6bc5887b8c700bce` |

Build **000** is the sole stable rollback baseline. It shares the current ZIP filenames. Verify archived copies against the [historical hashes](versioning.md#historical-zip-hashes) and close the game before restoring them. Rolling back mod files leaves completed syntheses in your save.

## Offline checks

All **451 tests** passed with no skips on each of three runs against fresh ZIP contents, using the installed Mod Hub 1.1.0 Lua scripts and the public v1.2.0 and v1.3.2 source tags. The checks use simulated game state, isolated settings and interface fixtures. Full in-game acceptance is still pending.

The newer registries also paused and resumed the Synthesis Assist client without changing its saved enable setting. This check calls the registry directly. It does not verify detection of live online screens. The other tests cover offline play.

All six extraction orders produced the same 117 distinct file paths and hashes. Each ZIP contains its own mod and an English guide with a public link to Mod Hub. The archives leave the shared loader, Mod Hub and `mods.txt` untouched. Build 029 sets first-use filters to level 30, +50 enhancement and a 100 SP gap and preserves existing settings. Minimap Explorer build 013 uses in-game observations and live objects instead of guide maps. All three beta guides have been revised. All native helpers are unchanged from build 027.

The [UE4SS regression notes](ue4ss-regressions.md) cover interrupted controller input, widget replacement and recovery from expired objects. The tests replay the two menu update orders and inject one-frame interruptions at 240 points across different button sequences, sample intervals and menu states.

### Monster goal simulation

Build 025 was checked against seven locally extracted game tables. The existing catalogue matched all 580 playable species and all 850 recipe entries. These include 527 fixed pairs, 49 species and family combinations, 252 family and rank results and 22 four-grandparent recipes. The previous simulation omitted some ways to carry a pedigree, use a high-rank parent in a family recipe and qualify for a promotion. The updated checks cover 528 valid grandparent permutations, 5,104 invalid repetitions, five recipe thresholds and all 14 level corrections.

The simulated offers included all 108 distinct offspring in a sample of local birth records. Calculated plus values matched the 77 records with both parents' input values. The sample had no four-grandparent births. It cannot establish every possible in-game choice.

With the same 25 F-rank parents in either order, the planner produced Bones of Baramos in 22 syntheses across nine batches. In a different 19-parent case it reached Überkilling Machine after 18 syntheses but still needed Sagittar for Chiron.

Four seeds each selected eight random X-rank goals. Each seed used three roster sizes. The paired runs for builds 025 and 026 used identical starting monsters, targets and game table data. Both runs included ordinary cleanup with New species first, two neutral talents, +100 protection on and a minimum parent level of 40. Offspring trained to level 50 after each batch. No new recruits entered the paddock.

| Starting roster | Build 025, goals reached out of 32 | Build 026, goals reached out of 32 | Build 026 out of 8 per seed, in order 2409, 8165, 3671, 9203 |
| --- | --- | --- | --- |
| 200 | 4 | 6 | 1, 2, 1, 2 |
| 500 | 19 | 20 | 3, 6, 4, 7 |
| 1,000 | 29 | 31 | 8, 8, 7, 8 |

The 12 full simulations for build 026 covered 208 searches and 6,634 births. Individual ID checks found no double spending, no use of a held parent and no use of a protected +100 parent. Target unlocks rose from 52 to 57 out of 96 across the paired cases. Two cases finished with the same count but a different set of goals. Protecting additional ingredients took more searches in total, up from 162. The total of all new entries across runs, including incidental discoveries, fell from 1,538 to 1,491.

A separate run executing only goal pairs for seeds 2409 and 8165 respectively reached 1 and 1 targets at 200 parents, 3 and 6 at 500, and 8 and 8 at 1,000. Some searches reached the backtracking limit. The five-level check for additional ingredients does not guarantee a complete route. A protected newborn can require another copy in a later batch.

The first full search at 1,000 parents took 8.7–10.0 seconds of active offline work. With simulated costs of 0.15 ms per pairing and 0.40 ms per inheritance preview, seed 2409 took an estimated 215 seconds at 60 updates per second and 238 seconds at 30. Both checked all 499,500 pairs and reproduced the same 438 selections as the undelayed run. Actual game latency, training and batch execution are unmeasured.

### Build 027 follow-up

With the same 12 starting rosters, build 027 completed 57 of 96 targets, matching build 026 in each case. One 500-parent case finished a different set of targets. Counting completed goals and those ending with fewer missing ingredients or the same shortage and fewer remaining steps, the total rose from 69 to 73. Individual cases can still lose ground. The 209 searches produced 6,672 births and 1,497 new entries across runs. Replaying the individual IDs found no repeated use, use of a held parent or use of a protected +100 parent.

The slowest single offline search with 1,000 starting parents took 10.44 seconds. These timings exclude native game calls. Separate regressions check that a stalled plan can use a newly available ingredient and that a pair ready to finish a goal takes precedence over waiting for an older pair to train.

### Individual protection and planning

The Monsters tab opens planning directly. The retired list cannot restrict a route, an ordinary pair or a resumed batch. A legacy configuration containing 40 species was checked for read compatibility. A simulated 16-member roster included four active members, four reserves, four favourites and three +100 monsters, with one overlap. Only the two remaining individuals passed. The checks also changed each flag after preview and tested the switches separately.

### Mod Hub gamepad navigation

The installed Hub's Lua menu, input reader and settings model ran against a simulated controller and viewport. The tests changed and restored every Game Pace and Minimap Explorer setting in nine languages. They covered shortcut detection, held-button behavior, LB/RB navigation in both directions, language changes on General, persistence of custom values across tabs and restarts, backing out and restoration of movement input. Both mods use the Hub's existing controller bindings.

On a fresh launch, a translated menu can reopen on **General**. Mod Hub matches the last tab by its displayed name, and the first registration uses English. The saved language, switches and multipliers survive this change of focus.

### Synthesis Assist

- Tests simulate leaving synthesis while a shortcut is queued, changing worlds with the same controller and pressing shortcuts in a dungeon. The assistant ignores stale screens without opening a previous batch, reading the paddock or scanning all user widgets. F8 still cancels a search during a transition.

- The native reader checks five instruction signatures and reads the two synthesis flags on the game thread. Tests exercise all 256 combinations of the eight native options. Scouting and hatching choices do not affect the result.
- Keyboard and controller tests cover incompatible settings, unavailable reads, reopening results, changed settings before confirmation, allocation and submission. A birth already submitted is checked before the next pair can be blocked.

- Tests cover locked ingredients when the game supplies no save identifier and only a few known monsters survive a batch. Conflicting roster evidence prevents the fallback. Two saves with indistinguishable evidence still need a manual check.
- Enhancement tests cover all nine rank caps, every level threshold, +99 eligibility and protection at +100. A 100-parent cycle checks that the X-rank result goes to the high-enhancement pair. Independent enumeration checks the weighted solver for all 120 priority orders. The preview and final parent checks run against simulated roster data.

- The search strip has no hit targets. Tests exercise native navigation during search, automatic preview on return to empty parent slots, interrupted pages, changed rosters, cancellation and leaving synthesis. A separate 157-parent simulation compared 12,246 combinations across three scheduling budgets and produced the same 78 disjoint pairs each time.
- Monster details remain visible without a current plan. A four-grandparent regression uses the full recipe catalogue and a simulated roster missing one ingredient. Other checks cover level and protection restrictions and switching a final pair off.
- Discovery tests exercise two simultaneous species goals and connected pools of 9, 10 and 73 parents. They check unchanged pair counts, distinct new entries, unique parents, valid offers, failed previews and protected route ingredients. Preview counts follow manual exclusions.
- Reserve tests check 306 suggested minimums across the 318 catalog entries, shared talents at one copy, two losses in one batch, joint inheritance and resuming with a reduced stock. Team checks cover 68 named talents across all nine languages, including 15 rare egg talents and fusions, shared lineup variants, scouting and separate MP tiers. They cover unique playable owners, intermediate evolutions, zero overrides, pausing and restoring a third-tier reserve. Multi-pair checks count protected +100 holders and required skills before filling shortages, with a separate case for an empty final tier with ingredients in stock.
- A synthetic roster of 37 parents with different protected talents produces 18 disjoint pairs from 666 combinations. All 17 remaining pairs retain their mandatory talents after one is excluded. Separate checks reject an unavailable copy, duplicate losses and four mandatory returns competing for three slots.
- After final inheritance checks, a synthetic 73-parent test goes from 17 to 19 pairs. The number waiting for occupied partners falls from 20 to 16. Separate tests preserve Monsterpedia entries, pinned recipes, enhancement, talent floors and rank preferences. Invalid or partial previews leave the previous plan intact.
- Rematch fixtures cover two pairs competing for the same spare copy, both possible replacement partners, and a pinned Monsterpedia goal with a floor of one or two. A separate test fills the last talent point and verifies that an optional upgrade can wait while an explicit upgrade goal cannot be substituted.
- The parent report counts levels at or above the configured minimum. A fixture with 235 monsters checks the threshold and totals in nine languages. A second case gives four combinations a shared parent and checks the reasons for the unpaired monsters. A legacy rank X setting no longer excludes parents. Favourite protection still applies to individual monsters, regardless of rank.
- With glass textures loaded, tests toggle each of the four parent protections with the mouse and controller, reopen the panel and move focus away. They verify the actual rule, text and all four brush states, including leftover texture references.
- The +100 switch is checked across fresh and existing settings, mouse and controller input, native filtering, batch confirmation and resuming a batch. Turning it off keeps the player's own enhancement cap.

- A recovery preview keeps its original pair list across repeated searches, rule changes and visits to the monster catalogue. Mismatches show the reasons and counts. Opening a fresh preview leaves history intact.
- Three internal talent names with numbered suffixes are checked against their associated species and the available localized names. Tests cover two distinct 200-point talents in the same catalogue, conflicting display labels, encounter-only owners and incomplete tables in all nine languages.
- Route tests use the shipped recipe catalogue and simulated native offers. They cover two branches competing for an individual several generations down, 70 competing pairs, a rejected talent inheritance, and a Chiron plan recalculated after births and training. Detail views distinguish current pairs from later steps in nine languages.
- The planning list and goal pool require a supported first-acquisition recipe. Coverage includes incomplete ingredient sets, four-grandparent recipes, duplicate forms and invalid entries in an older full pool.
- The paging tests replay a short viewport at 4K, delayed measurements and clicks during layout. They check previous and next page navigation in all nine languages. Mouse tests also cover the first click after closing Mod Hub and reject inferred confirmations.

- Native and Lua fixtures cover all eight party positions, including a verified newborn filling an empty slot, replacement of an existing member, an unexpected ID and a second synthesis after automatic placement.
- Mouse tests replay quick clicks between samples, late hover, held controls and menu replacement. Catalog tests exercise goal removal, rank and talent filters, page changes and returning to the original search. Settings tests verify valid edits, interrupted typing and stale writes.

- Gamepad tests cover the XInput binding, opening only with empty parent slots, device and focus changes, editing fields, guide navigation, the separate confirmation step and stopping after submission. The controller guide and context labels cover all nine languages.
- A two-VM test sends the same button samples to the installed Mod Hub 1.1.0 Lua menu and Synthesis Assist. With the Hub open, the assistant receives no actions and starts no searches or backups. After the Hub closes, a new stick gesture opens exactly one preview. Separate tests check keyboard entry, held confirmation input, safe focus restoration and result notice expiry.

- The four main tabs are **Pairs**, **Pairing rules**, **Talents** and **Monsters**. **F5 Last batch** has a separate review screen. It distinguishes completed, resumable, skipped and unverified pairs. Recalculating unfinished pairs requires a fresh preview and confirmation before execution.
- **Talents → Breeding steps** separates planned results, existing copies, missing ingredients and follow-up work. **Locked parents** lists individual monsters saved for a goal. The planner skips them during cleanup and for other goals.
- Planning checks cover parent eligibility, priority order, discovery and variety, talent inheritance, copy reserves, protected individuals and multigeneration goals. Batch review covers net talent changes, contributing pairs, exclusions and revised confirmations.
- Batch safety checks cover input restoration, cancellation, interrupted records and verified save rotation. Automatic backup defaults to on. A requested backup must succeed before spending or synthesis. With backup off, history and recovery stay active, and tests check that no archive is created or replaced. Changing the option invalidates an open review. Every batch still requires review.
- Hover tests cover dwell time, scrolling, dismissal, viewport boundaries, read-only talent data and saved preferences. Guide tests cover topic selection, isolation from synthesis commands and returning to unfinished edits in nine languages.

### Minimap Explorer

- A simulated circular HUD keeps the same widget while switching between floor IDs 38 and 39. The tests change world dimensions and crop, delay the next floor, inject an invalid pose and replay movement and rotation at 1×, 1.8× and 2×. The dimensions in this test are synthetic.
- An area map fixture reuses the first-floor widget for the second floor with and without an optional native ID. Other cases cover a stale rendered position during a floor change, switched image sizes and crops, disabled minimap categories, and a static marker contradicted by live floor data.
- All 32 category masks are tested against complementary settings on the other map. The area shortcut skips disabled groups and drops stale input after closing or changing floors. A shared world with a different active sheet tests filtering live objects by floor.
- Reward fixtures cover fixed and random mini medals, unconfirmed rolls, independent marker switches, pooled icon reuse and pickup during a scan.

- A temple bridge replay uses a 2,042-pixel image spanning 17,500 world units. It checks movement, rotation, 1×, 1.8× and 2× range, reused floor widgets and recovery when scaling fails. Separate fixtures check stacked paths, slopes, missing navigation data and a floor change within a shared world.
- Map checks cover simultaneous pan and zoom, circular clipping, floor transitions, hidden pages, overlapping sheets, delayed layout, reused map identifiers, streamed areas, gathering spots and marker cleanup after defeating or recruiting a mimic.
- Shared object discovery keeps separate filters for the area map and minimap. Three bridge captures supply wall and marker offsets for a replay. The composed map scales once, leaving the image brush and child icon panels untouched. Tests include non-unit transforms, native resets, partial writes and fallback to the original range.

### Game Pace

- Field and battle checks cover movement speed after travel, reused battle interfaces, online state changes, solo Zoom and restoration of speed settings.
- Scouting checks cover diagonal stick drift, walk/run thresholds, dash multipliers, neutral input after menus, keyboard overrides, invalid readings and clearing stale field references after travel. A native fixture checks that blocking repeated throws leaves recruitment and naming input available.

### Language and packaging

- Each mod defaults to English and stores its own language preference. Offline checks cover all nine choices, persistence across restarts and gameplay resets, UTF-8 text, format arguments and localized catalog identifiers.
- Windows reference fonts covered the scanned characters in all nine languages. The game's font selection, line wrapping and controller focus require in-game checks.
- The rebuilt `synthesis_roster.dll` preserves the four roster exports and adds `synthesis_mating_options`. Its five instruction signatures matched the local game executable on disk. The six other binaries retain their earlier builds. Earlier rebuilds of `synthesis_controller.dll` and `synthesis_pad.dll` matched byte for byte. The remaining four were originally linked with MSVC 14.51. Their historical and current sources produced matching results under 14.52, but those builds differed from the shipped binaries. Gameplay verification remains pending.
- Run `python tools/check_release.py` to compare the ZIPs with the runtime files, offline guides and checksums above. See the [build and test instructions](building.md) and [build history](versioning.md).

## In-game checks

1. Save in the game. With manual naming or placement, check that F6 and the controller shortcut identify the option to change before starting a search. Set naming after synthesis to Skip and placement to Auto. At standard parent selection, leave both slots empty and press **F6**. Browse the native menu during search. Check that the preview waits for empty parent slots, then opens automatically. Review **Eligible parents → Details**, reassign both shortcuts and try the 200 SP filter. Try the four tabs, open **Guide** from a rule draft, press **F8** to return, resize the window and check that the full panel blocks clicks behind it. Check hover tips near the edges. Inspect a monster recipe, missing ingredients, and separate MP Booster III and IV minimums.
2. Exclude a pair and cycle the filters with **End**. Verify the exclusion persists. Use **F9** to review a single expendable pair. Confirm only if you want to consume those parents. Check the backup, birth, history and return to the menu. Toggle **Auto backup before synthesis** in F4. Verify that the review reflects the change and that the saved choice survives a restart. With backup off, check that history still updates and any previous archive stays unchanged.
3. In a small second batch, press **F8** during the first birth. Check the paddock and **F5 Last batch**. Verify that the next pair remains untouched and that reviewing it opens a preview. Watch for a black screen during the transition back to parent selection.
4. At the temple bridge, check a pickup from both ends of the walkway at 1×, 1.8× and 2×. Descend and check for markers from the upper path. On both floors of the fruit dungeon, walk past a stationary marker at 1× and 1.8×, turn and return downstairs. Check that the same point stays attached to the terrain. Check an uncollected mini medal before and after pickup, cycle F7 through the enabled groups and check area map zoom and mimic cleanup separately.
5. In solo play, cast Zoom, dash after arrival and try moving while scouting. Check that repeated throws are blocked during judgment and that the next throw works afterward.
6. Check that **General** contains only **Language** below the native activation switch. Switch between **Minimap** and **Area map** or between **Running**, **Tempo** and **Scouting**. Reopen the menu and verify your saved language and settings. Check controller focus and actual game fonts across languages, including the Italian and Japanese map settings. Inspect wrapping and clipping at different window sizes.
7. Test **L3+R3** with empty and occupied slots. Use **X** to exclude a pair, **Menu** to review and **B** to return. Check that reconnecting a controller resets the selection to the safe button. On Steam Deck, check both Steam Input navigation and the floating search keyboard. Physical input, Proton and the Steam overlay still need live testing.
8. Outside battle, open Mod Hub with **RB+L3** and use only the D-pad, **A**, **B** and **LB/RB** to adjust each mod. Check that the underlying game does not act on menu input. During field scouting, try a slight diagonal tilt, open and close the menu, center the stick and resume movement. Repeat after disconnecting and reconnecting the controller.
9. At empty parent selection, open Mod Hub and try **F6** and **L3+R3**. Only the Hub should respond. Close it, open the assistant and bring Mod Hub up again over batch review. After closing the Hub, verify that holding **A** never starts synthesis and that the safe option is selected. Repeat this check if upgrading the Hub, since detection depends on the visible menu layout.
10. Start the stick shortcut on another page, return to parent selection and release. The assistant should stay closed. A fresh shortcut should open it once. During a batch you already intend to run, closing Mod Hub with **B** should leave the batch running. A separate **B** press stops remaining pairs.
11. Travel between maps more than once. Check that markers reappear once per location on both maps. Start a new encounter and check the opening speed, then disable the speed setting and check the next encounter at normal speed.
12. Try quick clicks on several tabs, enter a level and immediately switch tabs. Reopen the rules and verify the saved number. Check the rank filters and remove a goal from the pool. Return to the same list and inspect the page controls at both window sizes.
13. During a batch you already plan to run with an empty team slot, check that automatic placement counts the correct child once and leaves every other member unchanged. Review **F5 Last batch** before retrying an older interrupted run.
14. Leave parent selection and travel to a dungeon. Try each assigned synthesis shortcut. Verify that the assistant stays closed. Return to standard parent selection and check that both shortcuts respond there.
15. Check a shared talent with no manual minimum, then compare the new entries on **Pairs**, **Eligible parents → Details** and batch review. Exclude a pair and check that the selected count updates. Verify protected talents before starting a batch.
