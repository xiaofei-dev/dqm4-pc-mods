# Release audit

The three Windows Steam mods install independently. Mod Hub displays **2.6.2** for Synthesis Assist, **1.0.5** for Minimap Explorer and **1.0.0** for Game Pace. The UE4SS log identifies build **089** for Synthesis Assist, **018** for Minimap Explorer and **008** for Game Pace.

## Downloads

| Package | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.0.zip](../packages/Game-Pace-1.0.0.zip) | `ce249c5441d4410b2333ce300705cf4d38e52941ebfbeaab79ca1bf519e04c9e` |
| [Minimap-Explorer-1.0.5.zip](../packages/Minimap-Explorer-1.0.5.zip) | `842d5720d0605b633bffabbd03d486982dc1961988eb0eb017790bc7c310020e` |
| [Synthesis-Assist-2.6.2.zip](../packages/Synthesis-Assist-2.6.2.zip) | `f47a6ef25c99c12ecee624b60894a7c38b3557ceb00db822a778b5bba3facedc` |

### Synthesis Assist in-game checks

Try a custom build and a team preset. Verify the remaining steps and the F9 warning for lost co-op talents. Check pagination on opening, mouse and gamepad selection, and returning from the guide and batch review.

Check all 16 combinations of registered and unregistered goals for four selected X entries. Verify that the last registration clears route tasks, locks and talent exceptions. Compare the resulting preview with a regular scan of the same paddock. Check that F5 skips completed goals and that another save can still use its own goals.

### Release checks

Synthesis Assist build 089 passed the 1,100-test offline suite. The installed scripts passed 19 panel tests with the installed Mod Hub. The 18 team presets produced the same planning results as build 088 in 72 comparisons. Live rendering and physical gamepad input still need in-game checks.

Build 066 passed 823 offline tests. Synthesis Assist 2.0.4 keeps the existing Mod Hub registration and adds the new public title and upgrade instructions to the guide. Minimap Explorer 1.0.5 adds the medal display modes. Verify the actual map floor and reward before counting a medal.

Build 065 passed 814 offline tests on each of Mod Hub 1.1.0, 1.2.0 and 1.3.2. The tests cover the 48 rare goal trees in nine languages, lock and release during searches and retries, and 318 talent trees with 2,890 learning milestones. The suite also covers pairing two-talent parents first, spending only surplus copies, repeat searches, field guide refreshes and talent previews in batch review. The largest scouting fixture required 627 catches and completed in seven batches. Story access to individual field locations, live layout and physical controller input still require in-game verification.

### Previous public downloads

| Package | SHA-256 |
| --- | --- |
| [Synthesis-Assist-2.0.4.zip](../packages/Synthesis-Assist-2.0.4.zip) | `e92a566d2ff60a0dab2ed084850e24b3b6a92ed9c795f7ea266a43bf2297f6b9` |
| [Minimap-Explorer-1.0.3.zip](../packages/Minimap-Explorer-1.0.3.zip) | `f455a849af98b9371402ac88393d86662839ae472b5cc8ce01768871f97fc827` |
| [Synthesis-Assist-1.2.4.zip](../packages/Synthesis-Assist-1.2.4.zip) | `f657d0096d963131c5d5fe71ff5dafae56268ffb505cdf20b6b91fc18c1a561c` |
| [Minimap-Explorer-1.0.0.zip](../packages/Minimap-Explorer-1.0.0.zip) | `d1b4fe3d8bacce3f11257759b742b0b4fd7f54f72b72e5553edb6c89428a4b00` |
| [Synthesis-Assist-1.0.0.zip](../packages/Synthesis-Assist-1.0.0.zip) | `c2b27c2265742312b24712008037836ec60055791b854d3d6bc5887b8c700bce` |

### Intermediate builds

These checksums identify local test builds. Download the current releases above.

| Package | SHA-256 |
| --- | --- |
| Minimap-Explorer-1.0.2.zip | `ee600301250e46addb7442e3e9a805a147bd9d1033e0ff8ddc4ed4d7be808d19` |
| Minimap-Explorer-1.0.1.zip | `29de2c8fc2bb64ff2602346107e3dcf1fe04f58f9b5a627a50803e73b1cbd2fc` |
| Synthesis-Assist-1.2.3.zip | `8fb6e65d3a27645d6fa61c51ed53f3b902c91702e56ad4fb35f4dfbba0f47e44` |
| Synthesis-Assist-1.2.2.zip | `fb50a7f808d28338ed5e45383ced8f147022e24e390a1297442f5cb49afb7cf7` |
| Synthesis-Assist-1.2.1.zip | `cbb9d1d2a7d59b5a7dcab7b080bf787635fcc30fdd4e9dc750374432300581bb` |
| Synthesis-Assist-1.2.0.zip | `66e3cd0d2652d990b78c16f201c35197608e3a0ee1ecababb76a597ad809e54a` |
| Synthesis-Assist-1.1.5.zip | `49eeda29773c4db578554b8c0bd5caef007af9158d77e469c091b1f5f03832a7` |
| Synthesis-Assist-1.1.4.zip | `e8aff9d8160bd40d1a0071a12dd145fa1213718bea02b231469c92f529c4efb1` |
| Synthesis-Assist-1.1.3.zip | `8a7691055c8d1423a482fa68de3494f31e0bbbb9f067c77a0708bd79c99f67c5` |
| Synthesis-Assist-1.1.2.zip | `79cc3e2b38537534c09d2530d314b4ba8bdff596a0da500194822d1cdf77e81a` |
| Synthesis-Assist-1.1.1.zip | `8e8334c673d6848ebc59b39d9f5ba1413a60eaec00346591fba2b3be953927ee` |
| Synthesis-Assist-1.1.0.zip | `51f64fced019a1e0e0ede03959789437dadc5c588a528010040b7ecfd1d2cdad` |

Build **000** is the sole stable rollback baseline. Its filenames use version 1.0.0. Verify archived copies against the [historical hashes](versioning.md#historical-zip-hashes) and close the game before restoring them. Rolling back mod files leaves completed syntheses in your save.

## Offline checks

Minimap Explorer build 016 passed all 594 packaged tests with each of Mod Hub 1.1.0, 1.2.0 and 1.3.2. In 96 checks across overlapping floors, build 015 dropped the current chest marker in 12 cases and build 016 passed all 96. The 480 chest state checks and 1,024 combinations of map filters also passed. This covers a missing marker during floor changes. The original report of a wooden chest reappearing still needs in-game confirmation.

Minimap Explorer build 015 passed 594 packaged tests and 53 compatibility checks each with Mod Hub 1.2.0 and 1.3.2. The wooden chest has its own square silhouette and crossed planks in both the PNG and the fallback renderer. Offline comparisons covered 18, 32 and 54 pixels on light and dark backgrounds. The other 12 marker textures are unchanged from build 014. The new icon still needs a live play test.

Synthesis Assist build 047 passed 594 tests from the ZIP snapshot, 65 compatibility checks each on Mod Hub 1.2.0 and 1.3.2, and the recipe verifier. A 248-parent retry test checked that route planning takes over from inheritance before the next search step. The search strip clears the obsolete count and F8 cancels without starting a batch. Six four-goal layouts kept long explanations in the detail pane. Live rendering and controller feel still need a play test.

Minimap Explorer build 014 passed 593 tests from the packaged snapshot and 53 compatibility checks each on Mod Hub 1.2.0 and 1.3.2. Tests covered conflicting chest states in both scan orders, stale HUD rows, saved flags, map changes and refills. The recipe checks also passed. The reported temple pins still need an in-game check after installation.

Build 046 passed 590 packaged tests, 59 compatibility checks each with Mod Hub 1.2.0 and 1.3.2, and all 850 recipe checks. An offline replay with 59 eligible parents and 87 route reserves verified the overlap and the separate talent-reserve explanation. The simulated four-goal panel no longer rebuilt every 40 updates. The in-game checklist still applies to native glass rendering and portrait stability.

Build 045 passed 583 packaged tests, plus 58 compatibility checks each with Mod Hub 1.2.0 and 1.3.2. The offline checks covered both themes, nine interface languages, four window sizes, parent spending, reserve cards, priority changes and confirmation controls. All 850 recipe records matched. The local installation matched all 142 ZIP entries. The save, backup, history and settings checksums were unchanged. Native portrait loading and glass rendering still need an in-game check.

Build 044 passed 580 packaged tests, with 56 compatibility checks each on Mod Hub 1.2.0 and 1.3.2. All 142 installed files matched the ZIP. Checks covered the tab icons, bulk selection, parents and SP, filtering, selected goal removal, both themes and the 850 recipes. Offline rendering uses simulated widgets and reference portraits. The actual in-game appearance still needs a visual check.

Build 043 passed 580 packaged tests plus 49 compatibility tests each with Mod Hub 1.2.0 and 1.3.2. The installed files matched all 95 archive entries. It uses the native monster model tables and one background blur for the window. Offline tests simulate the engine objects and check the generated glass textures, exact portrait keys, fallback controls, theme switching and route diagrams. Live portrait mapping, blur quality and viewport layout still need an in-game check.

Build 042 passed 568 packaged tests and 49 checks each on Mod Hub 1.2.0 and 1.3.2. All 850 exported recipes matched. At the same training level as build 041, the 24 ranches reproduced the same 12,505 births, held parents and 57 of 96 target entries. On the 12 ranches with a +50 parent limit, training new offspring to level 30 instead of 50 from the first preview warning onward raised the total from 20 to 28 of 48. All 20 previous entries remained. This measures the training choice on those fixtures. A 1,000-parent scan took 229–231 seconds in the 30 FPS simulation. In-game verification is pending.

Build 041 passed 561 tests using the packaged scripts, plus 48 checks each on Mod Hub 1.2.0 and 1.3.2. The game data export matched all 850 recipes, including 22 four-grandparent recipes. Replaying 24 simulated ranches with four X targets each unlocked 57 of 96 entries, up from 49 in build 040. Each build used the same settings per ranch. Under the normal enhancement limit the result went from 19 to 20 of 48. With relaxed limits for target routes it went from 30 to 37 of 48. Some fixtures informed development. These results measure those cases only. A 1,000-parent cold scan took 233–241 seconds in a 30 FPS simulation. Live gameplay verification is pending.

Build 040 passed 534 tests from the shipped ZIP. All 81 installed files matched the archive. In 20 difficult 25-parent F-rank pools, the main route search exhausted its budget in 3 pools, down from 16 in build 039. Both known reachable F-rank pools still unlocked Bones of Baramos in nine batches. Six campaigns with four X targets each unlocked 16 of 24 entries in both builds. In the 30 FPS model, the cold scan of 1,000 F-rank parents took 268 seconds, down from 346. Physical input and batch execution on a player save still need in-game verification.

Build 039 passed all 523 tests using scripts extracted from the ZIP, including the installed Mod Hub and the x64 native fixtures. The mouse, keyboard, gamepad and language checks also passed against Mod Hub 1.2.0 and 1.3.2. A 25-parent F-rank fixture reached Bones of Baramos in nine batches. The final four-goal replays unlocked 2 of 4 entries with 200 parents, 4 of 4 with 500, and 4 of 4 with 1,000. The real recipe export matched all 850 rules. All 80 installed files matched the archive. Physical controller input, IME composition and execution on a player save still need in-game verification.

Build 038 passed all 519 tests from the packaged scripts. Mod Hub 1.1.0, 1.2.0 and 1.3.2 kept manual language choices across restarts and followed the next game language change. Startup tests covered a temporary English value before the title screen was ready. A batch already in progress finished in its original language. All 80 installed files matched the tested ZIP. The title-screen language switch still needs a player session.

Build 037 passed 515 regression tests. The installed Steam mod matched all 79 archive entries. UE4SS loaded 1.1.0 build 037 and Mod Hub registered it on a fresh launch. The game reached its title screen and exited normally. The two player save files, batch history and save backups matched their pre-install checksums. Mod Hub added the default automatic backup preference to its existing Synthesis Assist settings. In-game batch execution on a player save remains unverified for this revision.

Build 036 passed 508 regression tests. Its ZIP contains 79 verified files. The tests compare incremental scans with fresh ordered pairs after identity, order, SP and reserve changes. They also check that F5 recovery bypasses preview caches. Gameplay verification is pending.

Build 035 passed 497 tests against the installed Mod Hub scripts and offline game fixtures. The ZIP contains 77 verified files. Tests cover switching routes, the identity of parents at confirmation, four-grandparent supplies and fresh verification of saved F5 pairs. In-game verification is pending.

Build 034 passed 487 regression tests against the installed Mod Hub 1.1.0 scripts and native fixtures. The ZIP contains 74 verified files. Gameplay testing is pending.

Build 033 passed 478 regression tests. The enhancement control covers mouse, keyboard entry and controller navigation. Lowering the cap clears the +100 checkbox immediately. Reopening the rules or restarting preserves the effective cap, including when a player updates from the two separate controls. In-game verification is pending.

Build 032 passed 476 regression tests. They cover four-target migration, mutually exclusive modes, paused-goal material reservations and F5 recovery of the same parents, offspring and goal. A 242-parent fixture checked 29,161 combinations with the rare-route exception on and off. The exception admitted the target pair while other pairings retained their normal limits. A four-grandparent fixture checks a usable +85 alternative to a projected +100 intermediate. In-game verification is pending.

One 1,000-parent simulation (seed 2409, the first four X goals, release defaults) ran until all four goals were registered or no pair remained. With the exception off it registered three of the four goals. With the exception on it registered all four. Both runs used the same starting roster, real recipe tables, neutral talents and training to level 50 between batches. A separate first-scan timing with a mix of +0, +70 and +100 parents checked 499,500 combinations in about seven to eight seconds per setting using offline game callbacks.

Build 031 passed 462 regression tests using the installed Mod Hub 1.1.0 scripts and native fixtures. The interface tests cover cancelling and confirming the spoiler prompt, clearing the selection on disable, selecting again after re-enabling, and browsing already registered entries after their last individual is gone. A completed collection frees the goal slots and ordinary synthesis remains available. The nine-language registry check also passed with Mod Hub 1.2.0 and 1.3.2. Gameplay verification for build 031 is pending.

Build 030 passed 461 regression tests with the installed Mod Hub 1.1.0 scripts and the native test fixtures. The registry and language checks also passed with Mod Hub 1.2.0 and 1.3.2. The packaged files matched the source checkout. Gameplay verification for build 030 is pending.

For build 029, all **451 tests** passed with no skips on each of three runs against fresh ZIP contents, using the installed Mod Hub 1.1.0 Lua scripts and the public v1.2.0 and v1.3.2 source tags. The checks use simulated game state, isolated settings and interface fixtures. Full in-game acceptance is still pending.

The newer registries also paused and resumed the Synthesis Assist client without changing its saved enable setting. This check calls the registry directly. It does not verify detection of live online screens. The other tests cover offline play.

For build 029, all six extraction orders produced the same 117 distinct file paths and hashes. Each ZIP contains its own mod and an English guide with a public link to Mod Hub. The archives leave the shared loader, Mod Hub and `mods.txt` untouched. Build 029 sets first-use filters to level 30, +50 enhancement and a 100 SP gap and preserves existing settings. Minimap Explorer build 013 uses in-game observations and live objects instead of guide maps. All three beta guides have been revised. All native helpers are unchanged from build 027.

The [UE4SS regression notes](ue4ss-regressions.md) cover interrupted controller input, widget replacement and recovery from expired objects. The tests replay the two menu update orders and inject one-frame interruptions at 240 points across different button sequences, sample intervals and menu states.

### Monster goal simulation

#### Build 037

In 820 small recipe graphs with an exhaustive reference, build 037 registered all 2,204 reachable targets. Build 036 missed one. In that case a different first pair preserved the only parent needed two generations later and all four targets registered by the third batch. In a separate set of 240 new graphs, both builds registered 638 of 639 reachable targets. The bounded search can still miss a feasible route.

In 960 small paddocks using real recipes, registrations increased from 2,549 to 2,551 of 2,878. In 480 more paddocks chosen to exercise alternative recipes, registrations rose from 1,090 to 1,108 of 1,114. Both sets retained all previously registered targets without delaying any. In 15 cases with independently verified breeding steps, setting the minimum level to 30 and training each generation to 50 increased registrations from 15 to all 33 targets. Leaving the newborns at level 1 registered none and spent none of those newborns. Confirming all proposed intermediate pairs still produced 52 first-generation births in this control, up from 23. The scan preview and batch review now explain the training needed before those lines can finish.

Both 25-parent F-rank fixtures registered Bones of Baramos after 23 births in nine batches. Recruiting, favouriting and manually breeding a parent each changed the Chiron route on the next scan. Registering Chiron retired the goal.

Across 48 runs with 200, 500 or 1,000 parents and four X-rank targets, builds 036 and 037 each registered 91 of 192 targets. The species and first registration batch matched in every run. All four goals finished in 10 runs.

The frame-paced 1,000-parent fixture checked 499,500 pairs. Across four first scans at 30 and 60 FPS, the model estimated 208–264 seconds. An identical scan reused the result in one callback. In interleaved runs, replacing one parent at 60 FPS took 29 seconds and training one at 30 FPS took 70 seconds. Each edit made 999 new pair queries and reused 498,501. All 494 planned rows matched a full rescan. These timings include simulated native-call latency. Gameplay scan time has not been measured on this build.

#### Build 036

The final ZIP replayed 24 real-recipe rosters with four random X targets per roster, once under ordinary limits and once with the rare-route exception. The starting rosters had 200, 500 or 1,000 parents, with eight rosters of each size. The two builds registered the same species in the same batches across all 48 runs. Under ordinary limits they registered 1, 8 and 18 of 32 entries per size. With the exception enabled they registered 9, 24 and 31. Ten additional runs started at previously saved dead ends. Their final registered entries also matched 035.

In the Chiron fixture, recruiting the missing direct parent changed the route from two syntheses to one. Favouriting it restored the two-step plan. Manually breeding a second copy reopened the direct route and registering Chiron manually retired the goal. Two orderings of the same 25 F-rank parents each registered Bones of Baramos in the ninth batch after 23 births.

We also compared 960 small paddocks with competing real recipes, 8–18 individuals and two to four S/X targets. Both builds registered 2,549 of 2,878 targets. Every species registered in the same batch. An earlier candidate delayed 18 entries in the first 720 paddocks. Build 036 applies a stricter condition before switching between plans of equal coverage. On 820 separate small recipe graphs with an exhaustive reference, it registered 2,203 of 2,204 reachable entries, up from 2,201 in build 035.

In a 1,000-parent fixture with 494 planned pairs, reusing raw talent previews reduced the first scan from 1,971 inheritance queries to 566. Removing one pair and adding it back required 493 and 494 more queries in build 035 and zero in build 036. The selected individuals, offspring, skills and planned SP matched a fresh calculation. A dense exchange test with 960 parents and 64 offspring choices per pair exhausted the bounded cache. All 7,680 offspring assigned across 16 trials still matched the uncached solver.

The paced 1,000-parent simulation estimated 215 seconds for the first scan at 60 FPS and 242 seconds at 30 FPS. At 60 FPS, replacing one individual reduced the next scan from 45 seconds in 035 to 30 seconds in 036. At 30 FPS, training one reduced the next scan from 90 to 56 seconds. Both edits required 999 fresh pair queries. All 498,501 surviving pairs reused verified results, and the edited preview matched a forced fresh scan. An unchanged scan reused the preview in one callback. The estimates include simulated native-call latency and frame pacing.

#### Build 035

Each build ran the same 24 rosters with four random X targets, under ordinary limits and with the rare-route exception enabled. With ordinary limits, both builds unlocked 27 of 96 entries. With the exception, build 034 unlocked 61 and build 035 unlocked 64. The table counts entries registered over the eight rosters of each size.

| Starting parents | Ordinary limits, 034 → 035 | Rare-route exception, 034 → 035 |
| ---: | ---: | ---: |
| 200 | 1 → 1 | 9 → 9 |
| 500 | 8 → 8 | 21 → 24 |
| 1,000 | 18 → 18 | 31 → 31 |

On the 500-parent rosters, seed 42516 gained 拉米亚 and 神龙, and seed 515674 gained 黑暗朵雷姆. On the 200-parent roster with seed 27049, each build unlocked three targets. Build 035 gained 邪神尼兹杰尔法 and missed 神龙, which build 034 had obtained. With the exception enabled, both builds reached all four targets on ten of the 24 rosters.

Three additional rosters included mixed SP, enhancements, favourites and eight team members. With ordinary limits both builds unlocked zero of twelve entries. With the rare-route exception both unlocked the same eleven. Every simulated pairing preserved favourites and team members.

In the Chiron fixture, the current stock initially needed two steps. Recruiting an Überkilling Machine reduced the route to one. Favouriting that individual restored the two-step alternative. Manually breeding a second copy made the one-step route available again without spending the favourite. Registering Chiron elsewhere removed the goal on the next scan.

Ten simulations resumed from the exact rosters where build 034 had stopped. On the 500-parent roster with seed 42516, build 035 obtained two more entries with the remaining stock. The other nine still stopped. On seed 81190 the supply panel identified the four grandparents needed for the remaining Nokturnus route. Manually adding one, protecting it and releasing it changed the outstanding quantity from four to three to four to three. Supplying the indicated quantities unlocked Nokturnus nine batches later.

Both UID orderings of the same 25 F-rank parents reached the target in batch nine. Each run made 23 offspring, including 21 in the final target's ancestry. Across 420 small controlled rosters, builds 034 and 035 obtained the same 1,139 of 1,141 reachable entries and matched the exhaustive optimum on 418 rosters. The bounded search can miss a feasible plan.

On the 1,000-parent timing fixture, replacing or training one parent reduced new offspring queries from 499,500 to 999. The remaining 498,501 results could be reused. The selected parents, offspring, inherited skills and planned SP matched the corresponding full rescan. The first scan took an estimated 220–259 seconds. Replacing one parent took 45 seconds at 60 simulated frames per second. Training one took 90 seconds at 30. These estimates include modeled frame timing and native-call latency.

#### Build 034

The same 24 rosters (18 earlier seeds and six new seeds) each ran four randomly selected X targets until all four registered or the next preview had no pairs. Both builds used the extracted game recipes, two neutral talents, a +50 enhancement cap, a 100 SP gap and training to level 50 between batches. No new parents were supplied. The table counts goals registered from 32 selected entries per size and setting.

| Starting parents | Normal limits, 033 → 034 | Rare-route exception, 033 → 034 |
| ---: | ---: | ---: |
| 200 | 1 → 1 | 8 → 9 |
| 500 | 8 → 8 | 21 → 21 |
| 1,000 | 18 → 18 | 31 → 31 |

With the exception on, both builds registered all four goals on 10 of 24 rosters. Six entries that both builds obtained arrived earlier in 034. The sole difference in final count was the 200-parent roster with seed 27049. Build 033 registered 天神 and 邪神尼兹杰尔法. Build 034 registered 天神, 龙神王 and 神龙. For the six new rosters alone, both builds registered 16 of 24 goals with the exception and 11 of 24 with normal limits.

An independent exhaustive solver calculated the maximum number of entries obtainable from each of 140 small rosters with competing recipes and four goals. Build 033 obtained 337 of 390 possible entries. Build 034 obtained 389 and matched the optimum on 139 rosters. After freezing the code, we tested 280 new rosters of the same kind. Build 033 obtained 659 of 751 possible entries and build 034 obtained 750. The number obtained increased in 81 of the new rosters and stayed the same in 199. These deliberately small recipes exercise shared parents and allow an exact comparison.

Three further rosters with mixed enhancement, SP, favourites and team members were replayed under both settings. Both builds obtained zero of 12 targets with ordinary limits and 11 of 12 with the rare-route exception. Every simulated birth respected the favourite and team protections.

On the 200-parent real-recipe roster with seed 71684, the first search offered three ways to supply the Metal King Slime needed for 龙神王. Adding one Metal King Slime, two Liquid Metal Slimes or four Metal Slimes to separate copies of the original roster produced the target in batch eight. The original roster and a control given only three Metal Slimes stopped short. Each run selected this target alone.

On seed 81190, the four-goal run from 1,000 parents stopped with three targets registered and 43 monsters left. The remaining route to Nokturnus showed one missing material (多马迪). Starting from that roster, adding one copy allowed the fourth target to register nine batches later. Supplying its four distinct grandparents, one each, also worked in nine batches. The menu identified the missing parent. The four-grandparent alternative was checked independently.

The 25-parent all-F roster still obtained its rare target (僵尸巴拉莫斯) in batch nine with either ordering of the parents. On the 1,000-parent timing fixture, the packaged build checked 499,500 pairs. Four measurements combining 30 or 60 simulated frames per second with the rare-route exception on or off projected 221 to 250 seconds for the first scan. Repeating the scan with the same roster and settings restored the same plan in 28 to 32 milliseconds with zero new game queries. The first-scan figures include modeled native-call latency. They are offline estimates.

#### Build 033

A 200-parent control roster contained 20 fully enhanced monsters. With the ordinary slider at +99, the first preview used none of the 20. Checking **Allow +100 synthesis** let it use all 20. Lowering the cap to +98 and returning to +99 left all 20 outside ordinary synthesis until the checkbox was selected again.

Each of 18 seeded rosters had four random X goals, a +50 parent cap and a 100 SP gap. Each roster ran to completion or until no pair remained, first with the rare-route exception off, then with it on. Parents carried two neutral talents, and offspring trained to level 50 between batches. These 36 campaigns replayed the same 343 scans and 18,011 births in builds 032 and 033.

| Starting parents | Goals registered with exception off | Goals registered with exception on |
| ---: | ---: | ---: |
| 200 | 0 / 24 | 5 / 24 |
| 500 | 4 / 24 | 16 / 24 |
| 1,000 | 12 / 24 | 23 / 24 |

At 1,000 parents, each roster unlocked its first goal in the same batch under either setting. Seven of the 18 rosters ultimately completed all four goals with the exception on. Six additional rosters varied initial enhancement, free SP, favourites and team membership, and included already registered +100 individuals. Those trials finished 1 of 24 goal slots with the exception off and 19 of 24 with it on. Every birth was checked against the extracted recipes and held individuals. Ordinary rows kept the +50 cap and 100 SP limit under both settings.

For one 1,000-parent fixture (seed 8165), all four runs checked 499,500 pairs. Modeling 0.15 ms per offspring query and 0.4 ms per inheritance preview yielded a first scan of about 212 seconds at 60 Hz and 230–231 seconds at 30 Hz. Repeating the same search took 24–31 ms offline and made no further offspring or inheritance queries. Actual game frame rate and query costs can differ.

In a 200-parent roster (seed 71684), the starting pool lacked the entire metal slime line needed for three of its four goals. Even an unlimited supply of its existing species could not supply those goals through the game's recipes. In single-goal replays for one of the three (龙神王), adding one metal king slime or adding four metal slimes allowed the target to be registered in batch eight. The same starting pool without additions never produced the target.

One 1,000-parent roster (seed 81190) registered three goals and missed Nokturnus. Selecting Nokturnus alone for the first batch and restoring all four goals from the same continuing roster also registered three, this time including Nokturnus and missing Xenlon. Keeping Nokturnus as the only target until it registered yielded two goals overall. These schedules expose competing uses of shared ingredients. None of the tested schedules completed all four.

#### Four targets or eight

Twelve simulations used the release defaults (level 30, enhancement cap +50 and a 100 SP gap). Each roster of 200, 500 or 1,000 monsters was tested with eight randomly selected X-rank goals and again with the first four of those goals. Parents started at level 50 and +0 with two neutral talents. Newborns trained to level 50 between batches. No monsters were recruited during a run.

| Build 030 with release defaults | Four targets | Eight targets |
| --- | ---: | ---: |
| Completed among the same first four, across all rosters | 13/48 | 12/48 |
| Rosters that completed at least one selected goal | 6/12 | 8/12 |
| All selected goals completed across rosters | 13/48 | 26/96 |

In six rosters, both settings unlocked their first shared target in the same batch. Neither setting unlocked a shared target in the other six. Builds 030 and 031 supported eight slots. Build 032 caps selection at four.

Build 031 replayed seed 2409 at all three roster sizes with both target counts. The number of offspring, new entries, registered targets and remaining route requirements matched build 030 in each of the 107 batches.

Under these same default filters and eight targets, build 029 completed 25/96 and build 030 completed 26/96. Completed or closer goals increased from 37 to 44. At 1,000 parents, completions dropped from 18/32 to 17/32. In seed 2409, build 030 produced Xenlon at +60 in batch six. The +50 parent cap kept it out of later pairings and the run ended one eligible Xenlon short of Ramia. The comparison measures simulated births and batches, without real-time training or in-game validation.

#### Build 030

Each run started with eight random X-rank goals and used the same starting roster as build 029. Four seeds were tested at each size. Offspring were trained to level 50 between batches. The comparison used the existing fixture's level 40 minimum, protected +100 monsters, two neutral talents, and no new recruits. The totals count completed Monsterpedia goals across seeds.

| Starting parents | Build 029 | Build 030 | Build 030 per seed (2409, 8165, 3671, 9203) |
| --- | --- | --- | --- |
| 200 | 6 / 32 | 6 / 32 | 1, 1, 2, 2 |
| 500 | 20 / 32 | 22 / 32 | 5, 6, 4, 7 |
| 1,000 | 31 / 32 | 30 / 32 | 7, 8, 7, 8 |

Across the 12 runs, 58 of 96 goals completed. Counting goals that finished or ended closer by missing ingredients and remaining steps, build 030 advanced 77 of 96, up from 73. The 1,000-parent runs completed one fewer target than build 029.

The 25 F-rank fixture produced Bones of Baramos in 22 syntheses across nine batches in either input order. An independent 500-parent sample (seed 17713) completed seven of eight goals in both builds and advanced the eighth.

A separate run used the release defaults (minimum parent level 30, maximum enhancement +50, maximum SP difference 100) and seed 2409. At 200 and 500 parents neither build finished an X goal. At 1,000 parents build 030 finished four and advanced six including those four, while build 029 finished five and advanced five. Replaying the individual IDs confirmed that every consumed parent respected the +50 cap.

The first search with 1,000 eligible parents checked all 499,500 combinations and selected 442 pairs in the timing fixture (seed 2409). The offline planner took about 12 seconds. Adding 0.15 ms per offspring query and 0.4 ms per inheritance preview and simulating frame scheduling gave 221 seconds at 60 Hz and 249 seconds at 30 Hz. Repeat scans restored the same pairs with zero offspring or inheritance queries. The offline timings for a repeat were 5.5 ms at 200 parents, 7.9 ms at 500 and 16–28 ms at 1,000. These figures exclude loading the in-game interface.

#### Earlier builds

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
- The +100 option is checked across fresh and existing settings, input controls, native filtering, batch confirmation and resuming a batch.

- A recovery preview keeps its original pair list across repeated searches, rule changes and visits to the monster catalogue. Mismatches show the reasons and counts. Opening a fresh preview leaves history intact.
- Three internal talent names with numbered suffixes are checked against their associated species and the available localized names. Tests cover two distinct 200-point talents in the same catalogue, conflicting display labels, encounter-only owners and incomplete tables in all nine languages.
- Route tests use the shipped recipe catalogue and simulated native offers. They cover two branches competing for an individual several generations down, 70 competing pairs, a rejected talent inheritance, and a Chiron plan recalculated after births and training. Detail views distinguish current pairs from later steps in nine languages.
- Selectable targets require a supported first-acquisition recipe. The read-only Collected category also includes previously recruited rare species without a recipe. Tests cover incomplete ingredient sets, four-grandparent recipes, duplicate forms and migration of older selections.
- The paging tests replay a short viewport at 4K, delayed measurements and clicks during layout. They check previous and next page navigation in all nine languages. Mouse tests also cover the first click after closing Mod Hub and reject inferred confirmations.

- Native and Lua fixtures cover all eight party positions, including a verified newborn filling an empty slot, replacement of an existing member, an unexpected ID and a second synthesis after automatic placement.
- Mouse tests replay quick clicks between samples, late hover, held controls and menu replacement. Catalog tests exercise goal removal, rank and talent filters, page changes and returning to the original search. Settings tests verify valid edits, interrupted typing and stale writes.

- Gamepad tests cover the XInput binding, opening only with empty parent slots, device and focus changes, editing fields, guide navigation, the separate confirmation step and stopping after submission. The controller guide and context labels cover all nine languages.
- A two-VM test sends the same button samples to the installed Mod Hub 1.1.0 Lua menu and Synthesis Assist. With the Hub open, the assistant receives no actions and starts no searches or backups. After the Hub closes, a new stick gesture opens exactly one preview. Separate tests check keyboard entry, held confirmation input, safe focus restoration and result notice expiry.

- The four main tabs are **Pairs**, **Pairing rules**, **Talents** and **Unlock Rare Entries**. **F5 Last batch** has a separate review screen. It distinguishes completed, resumable, skipped and unverified pairs. Recalculating unfinished pairs requires a fresh preview and confirmation before execution.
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
