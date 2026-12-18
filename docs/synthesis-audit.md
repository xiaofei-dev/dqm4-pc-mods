# Synthesis Assist feature and UI audit

**December 16, 2026 · Version 3.2.12 · Build 116 · Windows x64**

The review followed player actions across the field planner, workshop, reserves and batch history. Each feature was checked in isolation, with related settings enabled or disabled, and across interrupted transitions. Key risks included browsing a report changing live tasks, a previously reviewed pair changing before submission and a return action selecting the wrong individual.

## Findings and fixes

| Scenario | Observed behavior | Fix and regression evidence |
| --- | --- | --- |
| Returning from the item shop with a direct finish and an unrelated training parent | Changing book or size seed counts could erase an eligible pair and ask for a spare. | Recheck both parents, their availability, and the cost with the new inventory. Show F6 for the enabled adjustment after restocking. Check the [pair](../tests/test_workshop_material_receipts.py) and [display](../tests/test_material_display.py) together. |
| Rebuilding with a zero-seed budget and both mature and young partners | A fully trained partner with no benefit could hide a useful training task. | Compare species ranks and prefer a direct finish, then a useful intermediate generation. One case selects a partner that can finish at Lv.59. Another retains a useful Lv.100 task. [Training candidates](../tests/test_build_review_isolation.py) |
| Catching an intermediate or returning it from the party | The guide subtracted one material but continued requesting the replaced branch. | Replan when the intermediate becomes available. The fixture removes ten obsolete catches and changes a Lv.8 candidate to a Lv.10 training task. Keep the previous route on ties and avoid full rescans after unrelated catches. [Route tests](../tests/test_route_review.py) |
| Switching comparisons in Completed, rebuilding and automatic training | Browsing could change tasks. A rebuild could retain shopping advice from the previous plan. | Isolate display data. Check the paddock before use and verify the save and session after use. Stop the queue on a mismatch. All eight combinations of size, personality and point allocation were tested. [Isolation tests](../tests/test_build_review_isolation.py) |
| A reviewed +70 build parent with a +50 ordinary limit | The preview allowed the pair but the native controller rejected it. | Apply the exception only to the approved individual in that slot's final pair. Keep the partner subject to normal limits. Test reversed positions, +100, wrong IDs, identical species in different slots and older protocols. [Execution tests](../tests/test_batch_review_limits.py) |
| Changing an ordinary offspring or SP after F9, or a non-X Monsterpedia goal during F5 recovery | Previous approval could be reused. | Verify both parents, the target, offspring, inherited talents and points. Stop on missing or changed data. [Review and recovery](../tests/test_batch_review_limits.py) |
| Leaving the build editor for tasks, rules or talents in field planning | A stale draft blocked refreshes and some paging or ordering keys had no effect. | Clear the draft on exit. Route only actions supported on the active page. Respect text input, confirmation dialogs and workshop-only actions. [Field planning](../tests/test_field_planner.py) |
| Rebinding F6 in Hub and returning to tasks, Monsterpedia or the plan tree | Cached prompts still showed F6. | Refresh only the instructions. Preserve nicknames, task text and the existing plan. Include swapped shortcuts and returns from help. [Shortcut tests](../tests/test_route_review_hud.py) |
| Moving between Completed, Use item, Reserves and help | F8 opened the wrong topic. Returning from items lost the filter or detail position. Reserve text pointed to an obsolete tab. | Restore the view by origin and target ID. Keep the individual visible when the previous filter no longer matches. Use actual tab labels for the reserve path. [Navigation tests](../tests/test_synthesis_surfaces.py) |

## Coverage by player action

These are offline checks. The regression column lists representative modules under [tests](../tests). A single test may exercise more than one workflow.

| Area | Interactions checked | Regression modules |
| --- | --- | --- |
| F4, language, controllers and pauses | Auto and manual language, restarts, conflicts, online pause, manual disable and stale input | [Hub checks](../tools/check_synthesis_hub.py), `test_synth_hub_review`, `test_synthesis_shortcuts` |
| Field tasks, overlay and workshop | Short and long L3 presses, F2 visibility across sessions, catches, levels, scene changes and late results | `test_pad_entry`, `test_field_planner`, `test_workshop_task_refresh`, `test_scout_builds` |
| Pair preview, candidates and filters | Eligible counts, exclusion reasons, filtering independently of selection and recalculation after a goal change | `test_mouse_panel`, `test_exchange_safety`, `test_scan_reuse` |
| Parent rules, priorities and reserves | Fixed Monsterpedia, build and talent order, independent ordinary sorting, switches and protection lists | `test_priority_settings`, `test_reserve_switches`, `test_x_goal_priority`, `test_coop_x_floor` |
| Talent reserves and locked parents | Shared minimums, releasing old locks and preserving filters across edits | `test_inline_minimums`, `test_goal_lock_survival`, `test_reserve_navigation`, `test_shared_forecast` |
| Monsterpedia goals, plan tree and build reserves | Different lineages of the same species, unregistered X goals, shortages, low-level intermediates and release after registration | `test_wanted_entry`, `test_species_routes`, `test_pedigree_retries`, `test_route_review` |
| Recommended teams, four build slots and editing | Single clicks, portrait drags, team replacement, release to cancel, duplicate species and highlights | `test_member_drag`, `test_click_recovery`, `test_build_view`, `test_build_peak_editor` |
| Lineage, seeds and rebuilds | Separate current stats, projections and caps, three seed policies, gradual improvements, cancellation and original parent protection | `test_seed_guidance`, `test_progressive_rework`, `test_build_seed_pairs`, `test_build_rework` |
| Completed, equipment and items | Manual locks, custom and recommended comparisons, equipment badges, validation before consumption and navigation back | `test_completed_protection`, `test_completed_badges`, `test_completed_view`, `test_training_ui` |
| F9, backups, execution and recovery | Eligibility, inheritance, SP allocation, reserve changes, cancellation, birth receipts, interrupted runs and history | `test_batch_review`, `test_batch_review_limits`, `test_batch_backup`, `test_last_batch`, `test_x_unlock_execution` |
| F8, details, overlays and navigation | Mouse, keyboard and controller transitions, matching highlights and details, and restoring the original selection | `test_workshop_guide`, `test_pad_focus`, `test_hover_panel`, `test_paged_layout`, `test_synthesis_surfaces` |

## Verification scope

| Test input | Passed | Skipped | Failed |
| --- | ---: | ---: | ---: |
| Final source with stock Mod Hub 1.3.2 | 1,543 | 0 | 0 |
| Extracted ZIP with the locally translated Mod Hub 1.3.2 | 1,543 | 0 | 0 |

Both runs used the same test names. The repository suite includes other mods and added 26 cases since 3.2.11. The first extracted run lacked the native headers. The table reports the complete rerun after restoring those headers.

A separate load trace observed 1,425 cases requesting at least one Synthesis Assist script. All 151 Lua modules were loaded. Two language subprocesses in the trace initially lacked the dependency path. After restoring it, all five tests in that group passed. A module load alone cannot establish line or branch coverage.

- **Source.** The [source checker](../tools/review_source.py) inspected 175 files and 67,296 lines, including generated catalogs. It checked Lua syntax for 151 files and inventoried 24 native implementation and header files. Individual game facts and translations still require separate review.
- **UI.** The [widget fixture](../tests/fixtures/synthesis_surfaces.lua) covered 19 page states in nine languages, light and dark themes and three logical window sizes of 760×440, 920×560 and 1140×670. This produced 1,026 help and return cycles. Multirow lists also exercised single clicks and highlight changes. Separate tests covered the pair toolbar, rules, confirmations and dragging. Mock widgets cannot measure actual glyph clipping or controller latency.
- **Native components.** Both versions were rebuilt with the same MSVC x64 toolchain. Only the controller and roster code changed among the four rebuilt helpers. Those DLLs were updated. Selection, backup and controller input helpers were retained.
- **Packaging.** All 216 archive entries were compared. A copy of the installation was used to simulate failure after all writes, rollback and retry.
- **Reproduction.** Follow [Building and testing](building.md) and run the [Hub integration checks](../tools/check_synthesis_hub.py) for language changes and cold starts.

## Pending in-game acceptance

1. Open F6 in the workshop and in the field. Click a row, drag to empty space and release, switch to a controller and return to the mouse. Confirm one action per press and agreement between the selected row, highlight and details. Check long text, the footer and scrolling at the smallest supported size.
2. Open Use item from a filtered list. Open F8 and return. Compare duplicate species and different team presets. Verify target, quantity, tab and cancellation without consuming an item.
3. Catch an intermediate from a nested route. Inspect the refreshed list, rebind the key in F4 and return. Check the prompt and nickname. Hide the guide and reopen F6 to verify that it stays hidden.
4. Use a separate test save for explicitly authorized checks of actual growth, item consumption, F9 submission, offspring and F5 history. The offline audit did not perform those operations on the player's save.
