# Release audit

The UE4SS startup log identifies build **150** for Synthesis Assist, **027** for Minimap Explorer, **014** for Game Pace and **123** for Party Swap. The launcher is a separate, optional download.

## Downloads

| Package | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.6.zip](../packages/Game-Pace-1.0.6.zip) | `798b94f7e4f302e67b29734dba0073f55fc2377228ce302945016408839fb6d8` |
| [Minimap-Explorer-1.0.14.zip](../packages/Minimap-Explorer-1.0.14.zip) | `2c8b0e311fec503315ceb2b4ec6c10213cebe7ac298eddab1d9582d895d675fa` |
| [Synthesis-Assist-3.2.46.zip](../packages/Synthesis-Assist-3.2.46.zip) | `d7edae41a2dc962b37076b5be4f89f0adbe436c8c5066feea92007cc5502c98c` |
| [Party-Swap-1.1.13.zip](../packages/Party-Swap-1.1.13.zip) | `0d85530011517ce438c61bea00a03b08d86acc8a630737e99dbf694268db2349` |
| [DQM4Launcher-Optional-1.1.13.zip](../packages/DQM4Launcher-Optional-1.1.13.zip) | `3382f67f21b02f80d828009539c77ed107cad6dc4f895fa03c351ff81f99480d` |

The extracted `DQM4Launcher.exe` has SHA-256 `96cc13a24d6b93ba36308ae4e08b53f1a1b83a32d8cca5cee9fb307187b202f1`. A fresh .NET Framework build matched after excluding the compiler timestamp, module version ID and the same ID in a compiler-generated type name. Always compare the published download against the unmodified hashes above.

The optional picker executable is unchanged from 1.1.12. The earlier `-docs.1` archives contain revised English instructions. All other entries match the original Party Swap 1.1.12 and launcher downloads byte for byte. Their original hashes remain in [Previous public downloads](#previous-public-downloads).

## Offline checks

### Game Pace 1.0.6, Minimap Explorer 1.0.14 and Party Swap 1.1.13

- Simulate failure at each travel and encounter registration. Check a 60-frame delay, continued operation of other controls, no duplicate listeners and recovery after disabling the feature.
- Move and rotate the minimap over a fixed pot and browse a different floor on the area map. Check the selected sheet and change each of the six filter counters in place. A replacement map panel must receive its own filter label.
- Recreate the shop button, label and panel while reviewing an order. Confirm that an expired widget cannot authorize a purchase. A new panel requires a fresh quote. Verify controller holds, pause recovery, language changes and DLC preferences with and without the optional picker.

Live timing after travel, marker alignment on stacked floors, follower animation and shop interaction still require in-game checks.

### Minimap Explorer 1.0.13

Replay the postgame farm and item shop with two idle pots sharing original reward IDs. Move in and out of interaction range with the loot filter off. Both maps should show two ordinary pots until the objects are opened or disappear. With the filter on, neither old reward should return. Check a pair of pots along the same bearing, pass through the centre, rotate the camera and switch floors on a shared map image. Check each marker against the projected terrain at every step. Gameplay verification is pending.

### Minimap Explorer 1.0.12

The postgame farm replay uses two interactive pots with previously searched placement IDs. With the loot filter off, both maps showed two ordinary pots in build 025 and none in build 024. With the filter on, neither map showed a reward for those IDs. Separate checks covered duplicate actors in either order, opening and searched states, floor changes, inactive prompts, container switches and F7 medal mode. The replay uses simulated flags. In-game confirmation is pending.

### Synthesis Assist 3.2.46

The [build 150 checkpoint](../DEVELOPMENT-HANDOFF.md#offline-results) records the accepted package, the two 2,185-test runs and [cases A–F](../DEVELOPMENT-HANDOFF.md#audit-results). The ZIPs in this snapshot are test builds. Live gameplay checks remain open.

Load seed preference codes 0, 1 and 2. Check for Ignore, Best range and Best range, respectively. Confirm that a later save writes 0 or 2 and that both choices work with the mouse and controller in all nine languages.

Use a partial build with two requested talents as the only possible ingredient for another slot. Verify the first slot keeps its parent, the other requests a spare and both parent orders of an obsolete pair fail review. Repeat after recruiting a spare and after removing the goal.

Verify the same approved material in the paddock, active party and reserves. With team protection off, check the book count and actual personality after use. A size change waits for the paddock. Check the shopping reminder, item order, team protection, favorites, completion locks and the next pair. Confirm that a successful batch reopens a fresh preview. Check the parent counts with an ordinary reserve exclusion that a build or discovery route can still use.

### Synthesis Assist 3.2.45

Run a reviewed intermediate pair with a bound parent through allocation, selection and birth. Verify both parent orders, same-species and cross-species limits, the next pair in the batch and the final rescan. A local rejection keeps the pair pending. An unverified game call still holds both parents until reconciliation.

### Synthesis Assist 3.2.44

Replay a training partner with an active talent recipe claim below and above the parent level filter. Verify that a build still sees the same individual at level 100, that ordinary pairs cannot use it during training, and that F9 rejects stale selections. Check task updates, cancellation and conditional release after a verified finish.

### Synthesis Assist 3.2.43

Compare published pairs, training, item results and completed slots with build 146. Replay the two recruits with stock, missing items and refused actions. Check route changes, task removal reasons, plan versus birth IDs, duplicate suppression, log rotation and failure isolation.

### Synthesis Assist 3.2.42

Use both the field watcher and the workshop entry point with newly parsed roster records. Do not inject a training assignment into the planner for this check. Deny one item in the game adapter, then refresh the roster. Verify the same reason appears until the item can be used or the individual or goal changes. Compare the task list, build card and plan tree after a restock. Save a batch before its first birth and reopen it with F5. Deselect the finishing pair or make its parent ineligible. The remaining cleanup must spare its required trainee through final confirmation.

### Synthesis Assist 3.2.41

With an active build, recruit two young ingredients without performing a synthesis. Check the first field update and F6 with and without a verified final shortcut. The current parent needs a size seed and a book before its training target appears. Check missing stock, disabled automation, team protection, duplicate individuals and changes of save or selection. Deselect the shortcut and verify that ordinary cleanup cannot spend the fallback parent. Confirm that no parent was consumed before batch approval.

### Synthesis Assist 3.2.40

Check the first explicit search with an existing adult in a newly computed band. Verify every value in the range, including nonzero results in a range starting at zero. Keep both parents of a later donor branch available after the talent carrier returns to the target species. A spare copy outside the range must never reopen a finished slot or add a scouting task. Retest the read-only post-batch scan and the separate zero-only setting.

### Synthesis Assist 3.2.39

Recheck the six stalled booster paths on independent rosters. Require actionable acquisition or training tasks without automatic SP use on favorites, party members or reserves. Compare newborn projections with the measured pre-cap stats, the transient cap after the first item and the next readback. Exercise all 13 birth personalities, the upper endpoint, an over-budget child and repeated missed estimates on the same carrier. Verify each new goal and save independently.

### Synthesis Assist 3.2.38

Replay the [refactoring audit](../native/SynthesisAssist/REFACTORING-AUDIT.md) probes against 3.2.37 and the new package. Check missing stat evidence, anonymous and explicit copy requests, duplicate archives in both roster orders, effective parent protection, a stale child with the same ID and delayed passive refresh. Compare the same roster and settings across versions. [Extension and verification notes](synthesis-architecture.md) describe the decision boundaries and test coverage.

### Synthesis Assist 3.2.37

Run all 45 previously unresolved profiles with one inherited talent and three specified talents against the incident ranch. Require completed builds, distinct individuals, correct primary and secondary lineage, exact size and personality, capped enhancement and skills, and verified final stats within each route's estimate. A displayed estimate alone fails this check. Replay the custom teams, alternate rolls and 30 recommended teams separately. Verify the Zero option, protected parents, repeat scans and role changes when two branches need the same species. Keep private rosters and settings outside the repository. In-game verification remains separate.

### Synthesis Assist 3.2.36

Replay the affected custom teams before running the broader suite. Check the exact requested talents, both lineage targets, size, personality, enhancement, six naked stats and the final item range for every slot. Run the 30 recommended teams separately. Verify reserve and stat changes between review, resume and confirmation. Keep a record of the simulated resources and random seeds. External talent sources depend on actual availability. Gameplay acceptance remains separate.

### Synthesis Assist 3.2.35

Regenerate the route catalog and replay every training profile. Check all 87 positions in 30 teams from independent ranch snapshots. Include weak carriers, multiple identical donors, both lineage scores, actual trained substitutes, reserve conflicts, an empty bag and disabled automation. Recheck explicit Zero mode and missing talent sources. Verify the field task after scouting, training and spending a parent. Confirm that the game still supplies the exact offspring before each reviewed batch. Simulated outcomes depend on the growth model, recruitment and training assumptions. In-game verification is pending.

### Synthesis Assist 3.2.34

- Check legacy seed preferences, display and search under all supported locales. Retain explicit Zero and Ignore choices.
- Reprice every birth personality, compare the reference with an independent replay and reject worse routes. Test both endpoints, a one-item excess, training checkpoints and a zero-item sibling.
- Recheck each intermediate against native offers, skill inheritance, the reviewed batch, previous-batch replay and the actual birth identity. Preserve completed individuals and other slots.
- Check the scouting guide after a material arrives. Verify training and item tasks against the living roster. Leave game-specific outcomes for an in-game run.

### Synthesis Assist 3.2.33

- Recompute all zero-seed bounds from the current species, recipe, trait and recommended build tables. A blocked pair alone cannot justify a terminal message.
- Replay incomplete primary and secondary lineages through measured improvement, a return crossing, depleted inventory and a plateau. A material is never a completed build.
- Test the specific training or scouting task, replacement from stock and F9 invalidation after a return partner becomes protected. Confirm that unrelated and completed individuals stay protected.

### Synthesis Assist 3.2.32

- Verify that a material receives only the configured size and personality items, a completed build receives its requested traits and an ordinary pair receives neither. Check disabled automation, stock depletion, a mismatched readback and an item needed by a later birth.
- Verify the parent cap correction, six independent deficits and the actual level-one and level-100 measurements.

- Replay the latest incident before general QA. Check four simultaneous builds, separate identities for duplicate targets, locked graduates, missing talent sources and a strict seed budget.
- Load an unfinished legacy rebuild and save it as New copy. Reload twice and confirm the original archive and independent protection rules stay intact.
- Recheck parent availability on F6 after each birth and after a roster change. Release discarded comparisons. Check a real recipe, a live transaction and a manual lock.
- Require an actual workshop offer, exact inheritance and a verified budget before preparing a mate. A failed comparison must not create another scouting request for an owned monster.

### Synthesis Assist 3.2.31

- Start a new copy from an empty, partly trained, completed and previously stalled slot. Keep the recipe. Verify that archived bodies and other protected monsters never appear as parents.
- Remove a completed body before and after requesting a copy. Check ordinary material eligibility, persistent removal across restarts, the favorites setting and the absence of old slot-specific permissions.
- Finish a tracked level, item or capture task. Check that the next actionable step agrees with the fresh workshop preview and that the next batch requires fresh confirmation.

### Synthesis Assist 3.2.30

- Confirm two build pairs in a twelve-pair preview. After both births, check that the full preview opens with the remaining ten ordinary pairs. Confirm the second batch separately and check the empty result.
- At normal and fast speed, let the report expire while the game lacks focus or Mod Hub is open. Restore focus and an empty parent page. Check for exactly one fresh scan and no extra spending.
- Verify F8, map travel, a changed save and mod deactivation cancel the pending return. A stale roster must never start another batch.

### Synthesis Assist 3.2.29

- Check eligible carriers from G through X, including a lower-ranked option beyond the first 256 candidates. Verify that the returning offspring still meets lineage, talent and enhancement requirements.
- Choose **Rebuild** to allow the matching original as a parent. Confirm the planned pair once at batch review. Check other locks and the next scan.
- Choose **Raise another** on a finished or manually locked monster. Confirm that earlier copies remain protected after saving, editing the same species, reopening the menu and requesting a third copy.

### Synthesis Assist 3.2.28

- Check each new team in all nine languages. Open both Dragonlord variants, inspect the main and secondary lineage targets and preview an individual member.
- Compare older favorites and completed individuals before and after the update. No preset refresh should request a rebuild or change a saved slot.
- Check the two identical large monsters in each gold farming team. Each position requires a separate monster.

### Synthesis Assist 3.2.27

- Keep the exact number of eligible ingredients for a pending partner recipe out of ordinary cleanup. Confirm that an acquired ingredient advances the checklist and that canceling the slot releases the reservation.
- Check the next action on ordinary builds and rebuilds. Confirm that only the approved original may carry talents and that independent replacement leaves the original protected.
- Complete a batch in the synthesis room. Verify one fresh scan and a new preview without an automatic second batch. Check stopping, leaving the room and loading a different save.

### Synthesis Assist 3.2.26

- Check that only a user-approved rebuild can propose an S or X intermediate. Require an eligible second parent of the original species, the target talents, both lineages and a lower estimated seed cost.
- Inspect the warning before departure. Cancel before confirmation and verify that no parents change. In a separate run confirm, reload and verify that only the recorded child is locked to this slot. Check that intermediate forms receive no automatic items.
- Train the intermediate, change the return parent's protection and search again. Verify the replacement or pause, the second live review and the final lock transfer. Check interrupted birth recovery at each step, including an optional extra generation to change the grandparents.

### Synthesis Assist 3.2.25

- Verify a rebuild with an over-budget partner. A better legal partner or pair in the paddock takes precedence. Check that another build can use the rejected partner when eligible.
- With no suitable partner, compare the first scout, location, partner recipe, family combination and base stat estimates with the plan. Check the next step again after a catch, level change and F6.
- Confirm that no replacement suggestion releases a monster, authorizes an item or changes the saved build. A missing stat row or unverified identity must never authorize a cross.

### Synthesis Assist 3.2.24

Inspect both lineage targets for each recommended position. Rebuild a protected individual across several generations. Check both parent level tasks and unchanged item counts on intermediate births and rescans. Compare the next plan after a missed estimate. Confirm a final replacement with one shared book and a later selected rebuild. Check the handoff, the retained original and the exact bag debit.

### Synthesis Assist 3.2.23

Inspect a protected graduate below its secondary target. Verify its warning, open the assigned slot and cancel a manual rebuild. Recheck the ID after inspecting a twin. Repeat a verified birth with and without a book. Check that a missing item before confirmation, SP allocation or submission invalidates the previous assumption. Compare the birth record with the Lv.100 observation.

### Synthesis Assist 3.2.22

Check that a fresh pair shows two new parents and the original stays locked. Test interruption after a verified birth in a disposable save. Verify both IDs before linking the offspring, then rescan twice. Reopening the page must not repeat the birth. Inspect a special recipe with one missing ingredient and check that a viable lower-level donor wins over an unusable maximum-level donor.

### Synthesis Assist 3.2.21

Check two presets with different secondary targets. Verify the lineage scores, portrait badge, saved custom choice and archive after a restart. An older completion must remain protected when a secondary target is added. Request a rebuild, review the exact two parents and cancel. Check training levels against the enhancement cap. Test an approved replacement only on a disposable save and verify that the original remains locked. Check task refresh while walking and after an F6 scan.

### Synthesis Assist 3.2.20

Walk with the guide visible, recruit a monster, change maps and check the updated goals against F6. Compare field frame times with the same route, save and display settings. In a disposable save, confirm one explicitly approved standby parent with team protection off. Check the newborn and all remaining party members. With protection on, the parent must be excluded. If verification fails, inspect F5 before any further synthesis.

### Synthesis Assist 3.2.19

Open **Talent reserves** with Home. Change a shared minimum, page through all four filters, and verify the edited row after returning from the number editor. Check that F6 refreshes the normal plan and that a custom monster build still lists its missing talents. A legacy talent batch must offer review without replaying its pairs. Verify live mouse and controller focus in game.

### Synthesis Assist 3.2.18

Check the first click after focus changes, the talent controls at the 900-unit breakpoint and the protection list with overlapping locks. In-game acceptance still needs a single item use with a verified inventory change. Do not retry an uncertain result.

### Synthesis Assist 3.2.17

Local candidate only. Check inline minimums and target copies independently, including lower tiers, paused limits and the return from manual edits. Check all protection reasons on a shared individual, toggle the two-tree filter with saved goals, and test the first click after returning from Mod Hub. Live input and item use still need in-game verification.

### Synthesis Assist 3.2.16

The [field interruption and endurance checks](synthesis-validation-3.2.16.md) cover save changes, interrupted background scans, recovery from unavailable data and large rosters. Only the field worker, version label and bundled guide changed from build 119. Local test candidate. Gameplay verification and publication remain pending.

### Synthesis Assist 3.2.15

The [performance and parity checks](synthesis-validation-3.2.15.md) compare full plans with build 118, including parent conflicts, roster edits and the 240-parent search boundary. The archive has 218 files. The two additional Lua modules handle recipe costs and speculative field planning. In-game acceptance remains pending.

### Synthesis Assist 3.2.14

The [mixed scenario review](synthesis-random-tests.md#build-118-results) passed 5,044 scenarios with 548 distinct seeds on the extracted scripts. It covered field training, matching ancestry, automatic item use, batch continuation after a newborn changes size or personality, and F5 recovery. Seven fault injections each produced the intended failure in a temporary copy. In-game checks remain pending.

The final Windows runs used two clean exports with the four player packages extracted. Stock Mod Hub 1.3.2 and the locally translated Hub each passed all 1,563 regression checks in one run with no skips. Both ran the same cases. The short random runs in discovery overlap the larger campaigns.

The [stress tests and roster replay](synthesis-validation-3.2.14.md) cover repeated clicks and searches, 52 batch records and the performance boundary at 240 eligible parents. All 216 files in the installed copy matched the release ZIP.

Both Hub variants passed the Synthesis Assist language, settings and online pause checks. Separate checks covered independent language choices in Game Pace and Minimap Explorer and Party Swap's 16 setting combinations, cancellation and resume. The source audit covered 80,273 lines across 234 files. All 216 archive entries matched their expected contents. Five Lua scripts and the bundled guide changed from 3.2.13. All five native libraries and all images stayed identical.

### Earlier Synthesis Assist checks

| Earlier test archive | SHA-256 |
| --- | --- |
| [Synthesis-Assist-3.2.15.zip](../packages/Synthesis-Assist-3.2.15.zip) | `36f1f20cfef6dead6032fae89fd05d7b6f013957f027887ebf4e32c6cd88c5de` |
| [Synthesis-Assist-3.2.14.zip](../packages/Synthesis-Assist-3.2.14.zip) | `f58d7856e1d7cb805abb89bc6e0dbc718f10d26a8625b1da5804d685885added` |
| [Synthesis-Assist-3.2.13.zip](../packages/Synthesis-Assist-3.2.13.zip) | `40a4f2a84c91ac9a26ead20154ef65cf10c02b6f6f42125aa24740fcc1d63ac1` |

The [Synthesis Assist 3.2.13 randomized review](synthesis-random-tests.md) exercised 3,072 scenarios across three independent seed ranges. The ten targeted reproductions failed on 3.2.12 and passed on the extracted 3.2.13 scripts. The archive contains 216 entries. Six Lua files and the guide changed from 3.2.12. The native libraries stayed identical. In-game acceptance remains pending.

The stock Hub run passed 1,556 regression tests. The localized Hub run used the extracted archive and passed 1,555, with one native controller test skipped because the isolated copy lacked build headers. After copying the same headers, both tests in that module passed. Comparing test IDs confirmed the same 1,556 passing tests for both environments. Separate Hub integration checks covered online pause, language selection and settings after a cold start. Regression discovery includes the short random runs, so the totals overlap.

The [Synthesis Assist 3.2.12 audit](synthesis-audit.md) covers the build, controller, task and UI changes since build 115. The full 1,543-test suite passed with zero skips on both stock and localized Mod Hub 1.3.2, with the latter run using files extracted from the new archive. The isolated installation test verified all 216 entries, simulated a failed update and checked rollback. The checks below describe the earlier four-mod baseline with Synthesis Assist 3.2.11.

### Four-mod baseline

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
5. Compare a known pot with loot and an empty pot on both maps. At the postgame farm stall, switch **Only show pots with items** off and check both pots before approaching. Walk past them and rotate the camera. Check that the pins stay fixed to the terrain. Open one and check that only its marker disappears. Cycle categories with **F7**, change floors, then revisit the area.
6. Test Game Pace in solo play with Normal and Fast. Check the result screen, experience animations, the Online Master prize wheel and its final popup. Confirm the next menu returns to normal speed. Check scouting movement after throwing meat and after closing the menu.
7. In the field, briefly tap F10 or A / ×, then hold for one second and release. Verify the active and reserve rows, large monsters, empty slots and a blocked swap. At the shop, cancel a quote, leave and reopen the screen. Verify the next order requires a fresh review. Check the [online settings](party-swap.md#buying-limited-items) before testing.
8. Test the [optional picker](launcher.md) separately. Check both startup choices, cancellation and restoring the previous Steam option. For Hub issues, hover the affected control in F4 and press Ctrl+F9. Check pause and resume, including a manually disabled client, a held input and a pending confirmation.

### Mixed scenarios for Synthesis Assist 3.2.14

- Track two goals with a shared ingredient. Swap a protected adult back into the paddock and check the training task. For a four-parent route, swap two adults of the same species with different ancestry. Only the eligible one may replace the trainee. Check the result again after reopening F6.
- Exclude a pair in F9, cancel, visit Reserves and return. Open F4 while reviewing the remaining pair and change automatic backup. Verify the revised warning and the selected pair before proceeding. Cancel to leave the batch untouched.
- For a batch you intend to run, verify the second pair can proceed after the first graduate receives a size item or book. Check the recipient, inventory and F5 record. If an action was interrupted, verify the actual monster and stock before trying again.

## Previous local builds

These files were retained when the field mods were updated. Their presence here does not indicate publication.

| Archive | SHA-256 |
| --- | --- |
| [Minimap-Explorer-1.0.13.zip](../packages/Minimap-Explorer-1.0.13.zip) | `2dcd233c0c0bc4afa787346bf8d8761957671e8ed17294fc8a9d5efff1ca45b2` |

## Previous public downloads

Use these hashes to identify older copies. Older ZIPs may share a filename with a different build. The [historical hashes](versioning.md#historical-zip-hashes) cover early builds. Earlier benchmarks and test procedures remain in the [2.6.2 release audit](https://github.com/xiaofei-dev/dqm4-pc-mods/blob/c2a613ef76a462648f264db0e6305611a363957d/docs/release-audit.md).

| Archive | SHA-256 |
| --- | --- |
| [Game-Pace-1.0.5.zip](../packages/Game-Pace-1.0.5.zip) | `ce759d75569e8a39bcdbee4c03a4c26a039fb2de5518b631d44be239f8476974` |
| [Party-Swap-1.1.12-docs.1.zip](../packages/Party-Swap-1.1.12-docs.1.zip) | `bfe0bd2ddae3dcd5d23c26557c0491079a3f4b80865845c9766787bc2df5ff38` |
| [DQM4Launcher-Optional-1.1.12-docs.1.zip](../packages/DQM4Launcher-Optional-1.1.12-docs.1.zip) | `1b7ca02298b4623b8b088e995147656279e348eab899513d5e491f9ee6514897` |
| `Minimap-Explorer-1.0.11.zip` | `1ad2daa527eb93021a89e575406e71723924dea95725aa17de0cd0fb04d16433` |
| [Synthesis-Assist-3.2.12.zip](../packages/Synthesis-Assist-3.2.12.zip) | `849a077187e20bbf558ef35499011d2b1e1a9c2e99a44e354e309e404be9904e` |
| [Party-Swap-1.1.12.zip](../packages/Party-Swap-1.1.12.zip) | `d39decd17e3da95418715a10274c506079c6b6b69b740bdb9e8bbf4a2ac50e2f` |
| [DQM4Launcher-Optional-1.1.12.zip](../packages/DQM4Launcher-Optional-1.1.12.zip) | `cbd8f08b6fb5af1feb3179e1660dc5189da2b6c6f94d1317814c20f8f2a337c0` |
| [Synthesis-Assist-3.2.11.zip](../packages/Synthesis-Assist-3.2.11.zip) | `0195c6b911a0bfe5665f7ea8db29b2bee417737ae46436a5038712112a4796cc` |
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
