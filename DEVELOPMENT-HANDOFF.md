# DQM4 PC mods | Development handoff

**18 December 2026 · Synthesis Assist 3.2.46, build 150.** Installed and read back on the validation PC. Offline acceptance passed. Live acceptance is pending. The repository carries development packages. This checkpoint creates no GitHub Release or tag and makes no changes on Nexus Mods.

## Start here

1. Check `git status --short` and `git log -1 --oneline` before editing. The prior public source baseline was `9e24e35`. Use the current branch and check the package hashes below before reusing evidence. On the validation PC the parent folder contains the private `START-HERE.md`. Keep local logs, profiles, save files and incident receipts outside Git.
2. Read [the original investigation and runnable replay](native/SynthesisAssist/PLANNER-AND-TASK-AUDIT.md#offline-replay), [module ownership](docs/synthesis-architecture.md), [building and incident checks](docs/building.md) and [the development standard](docs/mod-standard.md). The [earlier refactoring audit](native/SynthesisAssist/REFACTORING-AUDIT.md) describes build 136.
3. **Next step for the player.** Start with mods enabled and check the version in F6. Refresh the roster. Inspect each slot and confirm the training IDs in F2 and F6 agree. Check the required talents, item stock and any protected parent before approving a batch. After a batch, verify the automatic rescan returns to a fresh preview without starting another synthesis. A new scan can legitimately choose different parents if the roster changed.
4. **Next step for the maintainer.** Compare the new decisions with the approved parent IDs, inherited talents and recorded births. Check party book use, the paddock prompt for size changes, native item debits, leveling, HUD wrapping and frame times during movement. If anything disagrees, capture a private copy and replay that event before general QA. The player owns live tests and save recovery.

## Version and evidence ledger

| Component | Source | Local installation | Pending live checks |
| --- | --- | --- | --- |
| [Synthesis Assist](docs/synthesis-assist.md) | **3.2.46 / 150** | Installed after exit. All 269 files matched the accepted ZIP. A separate readback verified the old backup and 14 unchanged state files. | Actual births and base stats, inventory, post-batch F6, rendering, controls and performance. |
| [Game Pace](docs/game-pace.md) | 1.0.6 / 014 | All 18 expected runtime files matched | Verify travel, delayed listener recovery, battle playback and scouting on a live map. |
| [Minimap Explorer](docs/minimap-explorer.md) | 1.0.14 / 027 | All 37 expected runtime files matched. Six additional files were present. | Check pot alignment while moving and rotating, empty-pot filters, stacked floors and map switching in game. |
| [One-Button Party Swap – Utility Pack](docs/party-swap.md) | 1.1.13 / 123 | All 12 expected runtime files matched. Eight additional files were present. | Test F10 and controller hold, one swap per hold, follower animation, pauses and expired shop quotes. |
| [Optional launcher](docs/launcher.md) | Separate 1.1.13 ZIP | Installation and Steam launch options were not checked in this handoff | Preserve separate packaging. Inspect the actual picker and launch options before making any launcher claim. |
| Mod Hub | 1.3.2 | Tested local and stock scripts separately. | Recheck startup and language overrides on the target installation. |

The field mod counts cover runtime files including `enabled.txt`. The additional installed files were left in place. The launcher is independent. [Package checksums](docs/release-audit.md#downloads) and [version history](docs/versioning.md) identify the checked builds.

## Accepted build 150

- [Candidate ZIP](packages/Synthesis-Assist-3.2.46.zip) SHA-256 `d7edae41a2dc962b37076b5be4f89f0adbe436c8c5066feea92007cc5502c98c`. The 203 Lua files have the combined [incident digest](tools/check_incident.py) `af2bbc43bc542d050936890753a5aad4893faca5745d4cf39fef4798d5e09d36`. The private incident receipt matched both. A withdrawn candidate had the same filename and a different hash.
- [Comparison build 149](packages/Synthesis-Assist-3.2.45.zip) SHA-256 `bbc0d4f464a227f975d5b10e49e90b958e550341920e200b140be924cf277e0f`. Retain its intermediate-step dispatch checks and its distinction between rejected, submitted and confirmed requests. Never apply an old recovery record to a later roster.
- **Best range** prefers zero ordinary stat items. When the verified best range is positive, reaching its upper endpoint suffices. **Ignore** is still available. Old codes 0, 1 and 2 load as Ignore, Best range and Best range. The next normal save uses 0 or 2. Personality books and size items have separate permissions.
- The planner preserves a partial build or unique talent carrier when allocating competing slots. A missing copy gets a separate route. Ordinary synthesis and stale review rows cannot take that material. A party member eligible under the protection rules can receive a personality book. Size changes require the paddock.

## Audit results

The original [audit](native/SynthesisAssist/PLANNER-AND-TASK-AUDIT.md) retains the failing inputs and before-state fingerprints. This table records the corrected result using production Lua, modeled inheritance and a mock HUD. IDs below belong to the portable examples.

| Case | Final offline replay on build 150 | Regression coverage |
| --- | --- | --- |
| A · rejected direct pair | **Pass.** The invalid 1 + 2 talent offer no longer blocks 3 + 1 at step 3. Cold and cached scans match the control without the bad offer. A legal direct finish still wins. | [Fallback and preview](tests/test_build_fallback.py) |
| B · competing parents | **Pass.** Both turtle orders and both reinforcement variants produce 004 + 001 for slot 1 and leave 003 for slot 2. The comparison considers feasibility and six-stat cost while retaining existing locks. | [Assignment and claims](tests/test_seed_sibling_150.py) |
| C · wrong subject | **Pass.** The level 60 Mimic task identifies trainee 3 on both surfaces. The other parent, 1, appears in the recipe. | [Task display](tests/test_task_presentation.py) |
| D · duplicate name and level | **Pass.** Two level 38 Dracomechs show their own IDs and slots. Changing one level updates the correct row. | [Task display](tests/test_task_presentation.py) |
| E · counts and actions | **Pass.** Across four scans, outstanding captures were 2, 1, 0, 0 and training tasks were 0, 1, 2, 0. F2 and F6 distinguish scouting, training, items and synthesis. A suggested check requires verification before it can be called ready. | [Task display](tests/test_task_presentation.py) |
| F · protection and traits | **Pass.** Separate party and favorite notes keep size, personality and scouting location visible. Protected copies remain unavailable. | [Protection and identity](tests/test_task_ownership.py) |

## Offline results

- Local and stock Mod Hub 1.3.2 each passed the 308 incident tests and the full 2,185-test suite with zero skips. The incident set overlaps the full suite. The two environments used the same ZIP. Both passed package verification, generated route checks, native compatibility checks and the nine-language Hub tests.
- All 24 permutations of four simultaneous goals preserved HP Booster IV for the first goal. Ninety-six stale pair reviews were rejected and 24 restricted resumptions excluded the obsolete pair. Separate runs covered 900 material conflicts, 1,600 arrival and protection scenarios, 27,000 generated allocation plans and 512 randomized settings and training scenarios.
- All 87 positions across 30 recommended teams and 525 positions across 240 random teams reached their targets in simulation. Both configurations passed for all 45 historical exceptions. The random run covered 363 species and 285 talents. All 525 seed ranges and costs matched build 149. Nine positions changed step counts. Recommended builds used 651 births and 305 recruits versus 660 and 300 before. Two Metal Slime runs changed from 13 and 17 to 16 stat items.
- Two reconstructions of the last four simultaneous goals each finished in 27 scans with 19 births, 14 recruits and 33 training actions. Four completed individuals stayed protected. The final ordinary stat item deficits in slot order were 0, 0, 16 and 0. Metal Slime finished inside the modeled 13–16 range. The range applies to this build and the tested inputs. Global optimality remains unproven.
- The simulations supplied missing recruits and items and modeled birth rolls. An early simulator incorrectly capped inherited values at level one before item use. Both corrected runs preserved those values. The recorded births lack the raw level-one stats needed to confirm this assumption in game.

## Product decisions to preserve

- **New copy** can be requested at any stage. Keep the requested build and replan against the live roster. Previously completed monsters remain locked until removed from Completed. Other protections still apply after removal. Starting another copy alone never grants permission to spend a protected UID. Migrate older unfinished rebuilds and drop automatic holds that no longer have a valid owner on a fresh scan.
- Use primary and secondary lineage, size, required talents and the actual six-stat projection to compare candidates. Distinguish a growth forecast, current naked stats, caps and observed deficits. Search across eligible species and ranks. Compare the real cost of training, extra scouting and competing uses. An old route wins only on equal merit. Preserve the existing selection rules and independent locks.
- Unregistered selected X targets have first discovery priority. Hold at most one per target while short of materials, reserve the actual demand when available and retire that discovery claim after registration. Maintain permanent talent minimums separately. Specific talent builds belong under Monsters. A goal change must invalidate stale claims and approvals.
- A planned size or personality item may apply to an approved intermediate or final build step. Verify target, permission, stock, valid location and actual post-use state. A shop listing alone cannot satisfy inventory. Keep automatic stat-seed use outside this consent. The old story-clear gate is obsolete.
- F2 tasks and the F6 checklist should use the same verified decision. Group by Scout, Train, Items and Synthesize. Show owned subject IDs and slot ownership. Separate a possible route from a verified ready pair. After an approved batch, rescan and reopen the preview without reusing consent. Keep F5 recovery and explicit F9 confirmation. A passive preview must not trigger another batch.
- Keep background tracking responsive. Avoid a full solver pass or native reads on each paint. Invalidate on actual roster, settings, identity, inventory or session changes. Keep manual language selections stable until Auto is selected again. Developer and user documentation is in English. Localize game-facing text in all supported languages.

## Acceptance and delivery

1. **Incident first.** Replay the latest real failure with private copies and record the actual candidate and evidence digests. Then rerun the six portable examples and preserve the outcomes as automated assertions. Use [check_incident.py](tools/check_incident.py) before general QA. An old receipt, successful script exit or portable-only replay does not certify the new build.
2. **Cross-feature checks.** Exercise all 24 orders of the four real slots, duplicate and protected individuals, a sole talent carrier, a missing copy, minimum-level transitions, item refusals, selection edits, partial execution and resume. Verify the native request encoding in addition to search. Match planned UIDs, required talents, points and items through confirmation, simulated birth and subsequent scan.
3. **Quality comparison.** Replay recommended teams and the previous randomized workload. Add fresh seeds using [the random guide](docs/synthesis-random-tests.md). Compare before and after on identical inputs. Check selected parents, expected cost, extra captures and training, time and progress at each generation. Investigate regressions even when both runs finish.
4. **Package validation.** Follow [building.md](docs/building.md) for isolated stock and local Hub checks. Verify expected runtime files, nine languages, input and package hashes. Keep the reviewed ZIP immutable during its test run. Report skipped and unfinished checks explicitly. Rebuild and repeat any invalidated evidence after changing a packaged file.
5. **Deployment and publication.** Coordinate a single local installer after successful checks and game exit. Back up the current installation, preserve personal state and verify installed files against the exact accepted package. Keep real gameplay acceptance separate. Get the user's explicit go-ahead for external publication or irreversible action. No release was published by this handoff.

## Other modules and reference material

The three field-mod changes are already integrated in this tree. The active modules include [pace controls](mods/GamePace/Scripts/pace_controls.lua), [listener recovery](mods/GamePace/Scripts/pace_listeners.lua), [map projection](mods/MinimapExplorer/Scripts/map_projection.lua), [party field](mods/PartySwap/Scripts/party_field.lua), [DLC controls](mods/PartySwap/Scripts/party_dlc.lua) and [shop checks](mods/PartySwap/Scripts/party_shop.lua). The earlier patch has been superseded. Reapplying it could undo subsequent edits. See [field regressions](tests/test_field_modules.py).

Use [the versioned team data](data/synthesis_teams.json), [source records](data/synthesis_sources.json), [lineage guide](docs/secondary-lineage.md) and [team update procedure](docs/updating-synthesis-teams.md) together. Keep recipe changes separate from a refactor. Confirm settings, gameplay and input expectations using [the mod standard](docs/mod-standard.md), [UI guide](docs/synthesis-ui-ux.md) and [release checklist](docs/release-audit.md#in-game-checks).

At the next handoff record the date, repository state, current script digest, accepted package hash, actual installed build, outstanding reproductions, verified checks and the next uncompleted action. Keep private identifiers and raw telemetry outside the repository.
