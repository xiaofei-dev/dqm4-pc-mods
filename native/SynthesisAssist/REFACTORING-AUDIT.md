# Synthesis Assist | Debugging and refactoring audit

**2026-12-17 | Working tree 3.2.32, build 136 | Findings and proposals only**

Scope covers the entire mod, including [Lua](../../mods/SynthesisAssist/Scripts), the native adapters in this directory, the settings and save boundaries, tests and release checks. This report lives beside the native sources because the [packager](../../tools/package.py) rejects extra files in the runtime payload. It supplements the [feature audit](../../docs/synthesis-audit.md), [user guide](../../docs/synthesis-assist.md) and [mod standard](../../docs/mod-standard.md). It grants no permission to change a save, deploy a build or change product behavior.

## 1. What the next maintainer should do first

The objective is to make a failure reproducible, identify the first decision that went wrong, fix that decision once and develop the next feature without reopening old defects. A successful refactor may add lines. Measure it by **unchanged pairing quality, explainable choices, safe writes and regression isolation**.

1. Identify the actual checkout and reproduce the last reported failure on its original inputs. Compare digests with section 2. Re-run the appendix before treating any finding here as current. Several files were changing during this audit without a version bump.
2. Record one failing test for each live divergence. Start with **A** (same parents, opposite strict-budget verdict), **E** (lost reservation) and **D** (which individual gets trained). Resolve the contract in **B** before changing completion. **F** is an in-flight change and is excluded from fault scoring.
3. Fix one proven defect per review. Specify the exact expected change in candidates, tasks, protection or writes. Preserve an execution trace from the corrected version as the reference for structural work.
4. Migrate one decision at a time behind the existing entry points. Compare both implementations on identical immutable inputs offline. Keep only one writer. Remove an old path after parity and recovery checks.
5. Record pass, failure or unavailable evidence separately for the incident, portable tests, pairing comparison, timing, packaging and in-game acceptance. A passing simulation does not certify a game session.

### Player-facing contract to preserve

- A saved build can request another copy with an empty slot assignment, a partial body, a finished individual or several identical copies. Keep the recipe and start planning again. An existing protected copy cannot immediately satisfy the new request. The request alone cannot unlock a graduate, authorize its consumption or impose a permanent donor ban.
- A monster in Completed stays individually protected until explicitly removed. Removal releases only that protection. Respect game favourites, party and standby settings, explicit locks, valid claims and native safety rules. A released individual may become a donor if independently eligible. Never transfer authority by species. Keep legacy graduates safe when target definitions change. Report a secondary-lineage mismatch separately from protection.
- Search actual legal offers. Compare direct crosses, useful training, a different carrier, cross-species routes with a viable return, and starting from other stock. Any rank can qualify. Use six-stat inheritance, applicable caps, talents, both lineage goals, enhancement, future costs and the configured budget. Preserve the existing priority order, comparison keys and tie behavior during structural changes. Re-evaluate against current inputs and retain a still-valid incumbent on equivalent results where supported.
- Count each physical individual and consumable once. Distinguish a permanent protection, a slot's exclusion from matching, a temporary material claim and a skill-copy floor. Release unsupported temporary claims at the next valid scan. Retain independent owners. Preserve co-op, evolution and dex exceptions and their warnings.
- A player should see a concrete next action with a reason. An existing eligible catch fulfills its assigned demand once. A blocked duplicate needs an explanation. An over-budget forecast alone is insufficient evidence for an actionable level target. Report missing data or unresolved search honestly.
- Normal and build batches both require fresh review before execution. After verified completion, rescan and show the F6 result automatically. Keep that return passive. Never implicitly approve the next batch, repeat a birth or retry an uncertain item write.

## 2. Evidence and limits

The measurements below identify an in-progress source snapshot. Installation and release status were outside the review. Use symbols as anchors when line numbers move.

| Input | SHA-256 group digest |
| --- | --- |
| Scripts, 163 Lua files | `11176241659f5ba1d9edade92eef096aee86496905f111f2a2f4205af9d43387` |
| Scripts, 5 DLLs | `667879a48051a6231e23f306fa0f85037704a624d16568f004c546ca4068930e` |
| Native source, 23 files | `56b620b32fa6a31db356b9fd5d7dfa418b1ede65bda944d188bc9f71c0a80787` |

**Concurrent work.** During a second replay the Lua digest was `fd33a2bb841d7c6a57887964b63c86ebaaa1fb8d17abacfb8afd92a945337da1`. The two native group digests were unchanged. In A the new-copy message changed from "Prepare mate" to "Over seed budget" while the modeled costs and row counts stayed the same. The B-E probe outcomes held. The counts below refer to the first snapshot. Neither snapshot is a verdict on the finished update. Do not undo changes to material forecasts, item use, task wording or their tests based on this report. Rebase the fixtures onto the finished build and close findings already addressed there.

Use [check_incident.digest](../../tools/check_incident.py) separately for each group. Sort by filename, hash the concatenation of each UTF-8 filename, a NUL and the binary SHA-256 of the file. Native includes the local .cpp, .hpp, .h and .inl files except backup_fixture.cpp. This is a source-level review plus isolated Lua 5.4 probes with synthetic fixtures and stubbed effects. No private ranch replay, full general QA, native execution, save access, rendering check or benchmark was performed for this report. No findings establish the cause of a specific historical crash, frame hitch or stalled save.

| Structural signal | Interpretation |
| --- | --- |
| 70,110 Lua lines including data, 3,725 native lines | Physical lines include comments and blanks. Data size has little bearing on the number of decisions. |
| 829 internal literal dependency edges, 22 directly reciprocal pairs, largest strongly connected group of 75 modules | Static scan of distinct literal require and protected require calls, including deferred calls, skipping comment-only lines. All 163 modules are reachable from main by this heuristic. Runtime call frequencies and branch coverage remain unknown. |
| main 2,776 lines / 57 direct dependencies, search_view 4,938 / 30 | Lifecycle and display aggregate many decisions. Extract narrow responsibilities before changing the solver. |
| species_routes 2,973 lines, build_planner 1,596, pair_search 1,451 | Route construction, allocation and final reconciliation span phases. Instrument the boundary between proposals and accepted rows. |
| parent_policy imported by 39 modules, build_rework by 24 | High-impact shared behavior. Keep existing call signatures while changing callers one at a time. |
| Exact `.rework` in 27 modules, `.fresh` in 24, `.redo` in 10, 12 `.savePreviews(` lines in 8 files | Text counts indicate where to trace intent, migration, persistence and writes. They do not prove redundant logic or twelve independent disk writes. |

## 3. Findings with independent reproduction

A through E use the runnable appendix. Each comparison varies a small input while holding the surrounding fixture constant. Findings describe the audited snapshot. F is a source and test-contract review.

### A. High | Identical parents can cross the strict seed boundary based on a request marker

**Observed.** The fixture uses a Wisdom-focused S-size build, a rank A target aliased D, two known parents and the same offer. The new-copy marker names no living individual. In both cases the planner has the same real resources. The tuple includes the projection and the row count after search.

| Input | Ordinary build | New copy |
| --- | --- | --- |
| Lv.100, both automatic adjustments off | 0 seeds, no adjustment pending, 1 final row | 67 seeds, pending, 0 rows |
| Lv.100, both on, bag empty | 0, no pending, 1 final row | 67, pending, 0 rows |
| Lv.100, matching supplies available | 0, 1 final row | 0, 1 final row |
| Lower-stat Lv.30 control, both off | 285, train parents | 309, prepare mate |

**Trace.** [synthesis_settings.policy](../../mods/SynthesisAssist/Scripts/synthesis_settings.lua) and [rework_inventory.scan](../../mods/SynthesisAssist/Scripts/rework_inventory.lua) now collect evidence for focused ordinary slots too. In [build_inheritance.estimate](../../mods/SynthesisAssist/Scripts/build_inheritance.lua) around lines 181-184, book and size start true. The unadjusted branch or a rework/fresh marker controls whether they change. [build_growth.availability](../../mods/SynthesisAssist/Scripts/build_growth.lua) distinguishes a living body from a prospective birth. [build_condition.assess](../../mods/SynthesisAssist/Scripts/build_condition.lua) and [build_seed_mode.accepts](../../mods/SynthesisAssist/Scripts/build_seed_mode.lua) turn a projection into an admission decision. The differing projection reaches the visible shortlist. The probe cannot tell which actual personality a live birth would roll.

**Fix direction.** Pass the same explicit adjustment evidence to every equivalent forecast. Separate verified automatic availability, a hypothetical manual finish and unknown evidence. Keep a route that works after restocking or manual use visible with an explicit prerequisite. Quote its costs separately from the immediately executable case. Preserve every possible profile and the current per-stat rounding, enhancement and cap logic. Compare target costs at identical checkpoints. Never silently substitute an optimistic profile when exact evidence is missing. Validate one-slot and four-slot stock contention, mixed toggles, no consent, failed reads, selection edits and withdrawal of the final item. Confirm equal projections, accepted rows and blockers when the only difference is a nonmatching token. Specify the correct absolute result independently of either old branch.

### B. High | Archive admission, slot fulfillment and statistical readiness are coupled

**Observed.** A synthetic favourite with matching species, talents, lineage, size, nature and +70 at Lv.100 has a modeled deficit of 1,363 seeds. The large number is a deliberate stress case. With strict mode, ordinary binding assigns slot 1 and calls a stubbed archive add once. New-copy binding assigns no slot and makes no add call. Omit base stats and the new-copy path assigns slot 1 and calls add once despite an unknown cost. The archive was a counter. No file or game was written.

**Trace.** [parent_policy.bindBuilds](../../mods/SynthesisAssist/Scripts/parent_policy.lua), local preference near line 162, rejects a known over-budget target under fresh and maximum enhancement. A missing [build_growth.reworkTarget](../../mods/SynthesisAssist/Scripts/build_growth.lua) falls through. [roster.cpp](roster.cpp) emits the V record conditionally and [roster.lua](../../mods/SynthesisAssist/Scripts/roster.lua) can parse a monster without it. [build_peak.check](../../mods/SynthesisAssist/Scripts/build_peak.lua) around line 487 uses met for breeding and strict for nature and size. Neither is a six-stat budget verdict. [build_favorites.refresh](../../mods/SynthesisAssist/Scripts/build_favorites.lua) can mark the bound breeding match. The guide explicitly allows archiving before training.

**Fix direction.** Make the assessment return independent facts for breeding match, primary and secondary lineage, trait match, known/unknown budget, training remaining, current six-stat completion and archive protection. Preserve valid breeding archives. Decide and test when a known over-budget existing body can satisfy a strict request. Show unknown as verification pending for budget-sensitive decisions, retain protection and request fresh evidence. Never interpret an unknown as zero, silently free an archived body or auto-start a remake. Test the matrix of existing versus new, strict/light/ignore, known/unknown, ordinary/copy and manual/automatic archive. Light mode currently permits at most two affected stats with fewer than ten seeds each.

### C. High | Starting another copy can lose intent when there is no old body

**Observed.** [build_view.optimize](../../mods/SynthesisAssist/Scripts/build_view.lua) accepts freshBuild on a saved goal with an empty roster. It returns save with both fresh and redo absent. [build_rework.restart](../../mods/SynthesisAssist/Scripts/build_rework.lua) derives fresh from a previous token, a body, a matching archived copy or a member of the exclusion set. With no such identity the action leaves no marker. This would be harmless if ordinary and copy planning were equivalent. A and B show why that assumption is unsafe.

**Trace.** Follow [build_planner.plan](../../mods/SynthesisAssist/Scripts/build_planner.lua) around lines 1069-1128 and 1242-1289, [bridge_plan.select](../../mods/SynthesisAssist/Scripts/bridge_plan.lua) around line 228, build_condition and [scout_builds.newCopy](../../mods/SynthesisAssist/Scripts/scout_builds.lua). An optional free-body bridge and progress decisions branch on these fields. This proves different branch eligibility. A particular ranch getting stuck on a bridge remains unverified.

**Fix direction.** One planning algorithm for equivalent requests. Represent the action as a new slot revision. Keep exclusions for fulfilling this slot separate from permitted donors, protected UIDs, saved recipe and prior progress. No synthetic sentinel UID. A restart invalidates just the old assignment and its unsupported claims. Verify empty, partial, completed, removed, multiple matches, repeated clicks, slot swaps and reload. After a valid restart the first scan must offer every route that would be available for the same new goal under equivalent constraints.

### D. Highest safety priority | Duplicate archives can change a simulated SP recipient

**Observed.** Two archived favourites have the same recipe, distinct completion tokens and one unspent point each. Slot 1 requests another copy without a supplied body or report. Slot 2 matches the same recipe and binds 01 in both runs. In roster order 01,02 the stub records a point operation for 02. Reversing the array records 01. Supplying 01 explicitly stabilizes the recipient at 02. This test exercises the actual Lua call path with a mock writer. The normal parser sorts IDs. A live random spend or reachability from every UI action has not been demonstrated.

**Trace.** restart records multiple exclusions but also promotes the first available identity to fresh. [completed_points.keptOriginal](../../mods/SynthesisAssist/Scripts/completed_points.lua) returns immediately on that token, ahead of its other-target check. [training_items.eligible](../../mods/SynthesisAssist/Scripts/training_items.lua) consults the same guard. The probe observes SP only. Books and size need their own tests.

**Fix direction.** Trace the real menu arguments for a missing report, stale report and explicitly selected body. Carry an optional, verified individual selected for preservation separately from the unordered exclusions. Derive training authority from the archived target, explicit intent, live identity and settings. An exclusion can prevent matching without selecting an arbitrary training recipient. Retain other graduates' legitimate independent training. Compare exact attempted operations under permutations, distinct IDs, duplicate recipes, manual entries and a second matching slot. If identity cannot be verified, defer the disputed write and explain why.

### E. High | An unprotected favourite or party member can fall out of an S-goal hold

**Observed.** An unfinished S goal needs A+C. Only A and B exist. A+B offers an unrelated Extra. Before reservation commit, the route holds A. With both protections disabled, plain A remains held and no row is produced. Set only the favourite or active-party bit on A, leaving protection off. Both parents remain eligible and the pre-commit hold still exists, but commit drops A and a cleanup row for Extra appears. Enabling protection excludes A. The X control retains A with protection off through its tree path.

**Trace.** [roster.lua](../../mods/SynthesisAssist/Scripts/roster.lua) records raw protected flags. [parent_policy.flags](../../mods/SynthesisAssist/Scripts/parent_policy.lua) applies the effective settings. [pair_search](../../mods/SynthesisAssist/Scripts/pair_search.lua) reconciles the route before cleanup. [route_reservations.commit](../../mods/SynthesisAssist/Scripts/route_reservations.lua) checks the raw union at lines 38 and 66 for stock and the paused fallback. The difference can change a proposed pairing before confirmation.

**Fix direction.** Share an effective hold-eligibility predicate for both stock counting and fallback selection, with owner and route context. Preserve valid low-level training holds even when a monster cannot breed yet. Respect Completed, manual locks, busy UIDs, ancestry, team and favourite settings, plus route-specific exceptions. Keep native mutation guards independent. Extend E with standby, each switch independently, both flags set, valid and expired explicit locks, a second competing goal, a completed goal and a replacement catch. Require agreement across final holds, cleanup, HUD and review.

**X policy needs an explicit decision.** A previous requirement limited partial unregistered X goals to one hold when short. The audited [species_route_graph](../../mods/SynthesisAssist/Scripts/species_route_graph.lua) binds an automatic tree and [test_x_goal_priority](../../tests/test_x_goal_priority.py) around line 344 protects three available inputs when the fourth is missing. Preserve that tested behavior in the refactor. Treat a different partial-tree cap as a separate product change. Always check release on registration and survival of independently owned holds.

### F. Deferred | In-flight changes to material training and inventory

A concurrent change is extending build-item logic. Exclude its transient documentation differences and changing forecast values from the defect list. The later [user guide](../../docs/synthesis-assist.md) and [workshop guide](../../mods/SynthesisAssist/Scripts/workshop_guide.lua) explicitly include intermediate build births. Inspect [batch.materialGoal](../../mods/SynthesisAssist/Scripts/batch.lua), training_items.material, rework_inventory.canMaterial, [test_material_training](../../tests/test_material_training.py) and [test_material_inventory](../../tests/test_material_inventory.py) at the final revision. Earlier retry fixtures have different restrictions.

After that work lands, capture its behavior as the new reference. Keep the distinction between a route that can use a purchased item, actual inventory on hand, and authorization to spend it on this exact birth. Test intermediate and final births, ordinary cleanup, manual use, disabled settings, empty stock, four competing slots, restock tasks, changed identity after the first item and passive return. Distinguish size items and personality books from stat seeds, fruit and SP. Never grant an idle scan a one-birth authorization. Recheck A with the new definitions of forecast and immediate readiness. A change in costs can be intended, but identical evidence and constraints should still lead to equivalent requirements and blockers.

## 4. Proposed design and code ownership

Start inside the present modules. The boundary is useful when a maintainer can locate the authority for a decision and replay it without the game. File count and naming are secondary.

| Responsibility | Start here | Output and rule |
| --- | --- | --- |
| Capture evidence | roster, native [roster.cpp](roster.cpp), synthesis_settings, completed_store | Snapshot of session, save, generation, live identity, lineage, six stats, talents, stock, flags, preferences, catalogue and registration. Preserve absent versus zero. |
| Interpret intent | build_view, build_roster, build_rework, synthesis_settings | Validated slot recipe, revision, matching exclusions, optional explicitly preserved identity and migration origin. Decoding cannot authorize a write. |
| Assess an individual or pair | build_peak, build_dual, build_growth, build_inheritance, build_seed_mode, build_condition | One structured assessment per input and scenario. Both fast scoring and detailed UI must agree on totals, bounds and reasons. |
| Propose routes | species_routes, build_planner, bridge_plan, build_donors, pair_search | Candidate alternatives with exact parents, native offer evidence, assigned skills, SP, projected checkpoints, costs, blockers and return conditions. No state mutation while comparing alternatives. |
| Allocate and reconcile | parent_policy, route_reservations, tree_lock, reserve_materials, rework_inventory | One accepted set of rows and claims. Each claim carries owner, resource, quantity, lifetime, release reason and permitted use. Existing priority and tie rules remain explicit. |
| Publish decisions | scout_builds, scout_tracker, search_view, build_guidance, bridge_view | Per-slot action, reason, evidence, task identity, ownership and display values from the committed plan. The field can revise the plan on fresh evidence through the same rules. |
| Review and execute | batch, batch_driver, main, training_items, completed_points, [native confirmation](final_confirmation.hpp) | User selection, sealed rows, live revalidation, one attempted operation, verified receipt or explicit uncertainty. A view or cached forecast grants no authority. |
| Persist and recover | resume_journal, completed_store, synthesis_settings, [backup store](backup_store.hpp) | Versioned records with validated identities and an idempotent recovery path. Do not replay a completed or uncertain mutation after restart. |

### Make the hard decisions independently testable

**Pairing and search.** Preserve the current candidate universe, rank-independent feasibility, skill inheritance, SP cost and evolution, six-stat scoring, exact tie comparator and native query semantics. Extract pure assessment before changing traversal. Keep shortlisting, global allocation and ordering distinguishable. Log why a candidate vanished between these phases. A better-looking single pairing may harm the global four-slot plan. Test interactions with normal cleanup and dex goals. Compare rejected candidates as well as the winner. Change pruning only after an exhaustive small-case oracle and larger differential runs show no lost viable solution.

**Progress and training.** For a route, compare like-for-like checkpoints under the same size, nature and item assumptions. Save current observed stats, predicted child at birth, projected Lv.100, best attainable after training and actual Lv.100 separately. A lower bound is not proof of a reachable plan. Compare the return leg of a detour with the incumbent final target. Require a useful level threshold, feasible crossing, unlocked ingredient or measurable route improvement before scheduling the same work again. Retain useful multigeneration steps even if the intermediate species has a worse local forecast. Label an unproved search as unresolved. Never generalize a synthetic example to a claim that every species can reach six caps without seeds.

**Holds.** Rebuild derived claims from the current valid owners on F6. Stage and validate replacements, then publish the complete set. On an incomplete scan mark the plan stale and block execution. Preserve permanent records and independently supported claims. Track exact UIDs separately from fungible species quantities and talent families. Deselecting a pair, a new recruit, registration, a slot edit or release from Completed can all change which counts are free. Revalidate the reviewed subset and invalidate a review whose assumptions changed.

**Task and UI consistency.** Give each actionable need a stable key tied to goal, slot revision, role, required quantity and exact individual when required. Deduplicate according to demand. Two slots requiring two copies must survive deduplication. Show target monster, family and stat requirement, location or alternative, required level or unavailable evidence. Explain why an owned copy cannot count. Distinguish a protected legacy mismatch from a current full match in both text and color. Verify disabled actions reject mouse, controller and hotkey input alike. A first click after focus recovery must do at most one thing and a missed action must give visible feedback.

## 5. Debugging and recovery plan

### Triage by symptom

| Report | First comparison | Guard against a misleading fix |
| --- | --- | --- |
| Another copy never progresses | Slot intent and exclusions before and after reload, then A/B, held owner, offers and first rejecting comparator | Relaxing a budget or consuming a protected graduate to force a row |
| More seeds after another generation | Identical target and checkpoint, recorded base stats, caps, bonuses, exact living profile and realized child | Comparing a best-case final with the raw stats of a new intermediate |
| Asked to catch the same monster again | Outstanding quantity, fresh live matches, identity already assigned, reservation owner, branch replacement and stale HUD revision | Clearing a valid second demand merely because its species appeared |
| Protection is off but the batch stopped | Compare raw flags and effective policy at capture, hold, sealed review, live recheck and native verdict | Removing a hard safety check without identifying which gate fired |
| No automatic preview after the first batch | Trace done state, verified index, return flag, child receipt, Hub ownership, stable page and current session | Treating a partial stop as success or replaying the last birth |
| World traversal hitches | Align frame spikes with snapshot counts, planner slices, cache misses, garbage collection and Hub focus | Assigning blame from a periodic symptom alone |
| Fatal error or ambiguous item result | Preserve the last successful receipt and native operation, correlate crash evidence and isolate with mocks | Blind retry on a live save or inferring a crash cause solely from the open tab |

### Trace the first incorrect decision

Add diagnostics behind a switch. Retain a bounded in-memory history of state changes and aggregate counters. Export only on request or incident. No per-frame disk logging. Use session-local aliases for people, saves, slots and UIDs in shared reports. Exclude nicknames, paths, memory addresses, raw save keys and personal files. Keep any private replay mapping outside the repository.

| Event | Minimum useful evidence |
| --- | --- |
| Capture or reuse | Scan ID, trigger, settings and roster revision, session alias, stock and archive revisions, old and new cache keys, hit or first invalidating field, elapsed time |
| Gate or compare | Slot and intent revision, exact parent aliases, route kind, offer source, first rejection, first unequal comparator component, projected six-stat vector, item assumptions, required level and missing evidence |
| Reserve or release | Claim ID, type, owner, resource, quantity, competing claims, before and after counts, reason and release trigger |
| Publish or discard | Plan revision, task ID, missing count, satisfying UID, next action, stale check, previous reason and first changed dependency |
| Review or execute | Selection digest, sealed row, before identity, operation type, verification result, after identity, stock delta, receipt ID and retry eligibility |
| Return or recover | Last verified row, requested child, world/session match, waiting reason, retry count, final outcome and log correlation ID |

Keep the rejected alternatives for the affected slot bounded. Store the first deciding difference and aggregate counts for the rest. Format text in the view from stable reason codes. For example, a zero-seed failure should name the blocking stat, attainable deficit, assumptions, rejected route and next feasible action. Preserve the distinction between a proven impossibility and exhausting the current search budget.

**Detect stalls.** Compare goal revision, stage, occupied identities, relevant lineage, effective stock, skill gaps, next threshold and projected final deficit across rescans. Exclude scan IDs and wall time from this progress signature. For a repeated signature after an expected change, trace the first stale input or unchanged decision and re-evaluate alternatives once on fresh evidence. A genuine level wait remains a wait. An unchanged plan cannot trigger repeated spending, repeated full scans every frame, unbounded retries or silent release of a lock. Detect cycles longer than one step as well.

### Keep writes separate from refreshes

Trace [main.lua](../../mods/SynthesisAssist/Scripts/main.lua) near lines 383, 749, 1263 and 1753. An ordinary consenting search may refresh archives and train completed individuals. The afterBatch branch skips those effects. On a verified birth the code can remember a cost, transfer historical state, register a newborn, train it, notify the tracker and record pedigree. Capture explicit receipts at each irreversible boundary before splitting the coordinator.

- Keep manual F6, planning-only, passive post-batch refresh, background HUD, one-pair search and recovery as explicit modes with an allowlist of effects. Avoid adding another boolean argument to search. Verify every caller before replacing the existing signature.
- Keep batch.prepare, confirm, recheck and the native checks. Validate selection, protection, exact identities, current offers, SP, talents, item assumptions, save and page immediately before the corresponding mutation. Recheck after an authorized write changes identity. A missing receipt means reconcile from live evidence, with no automatic reissue.
- The automatic return already waits for a stable page, Hub release, focus and a live matching world/save/session. It then looks for the last child ID. Add a synthetic same-ID replacement test and evaluate a stronger post-training child witness. An ID match alone is weaker than verified generation evidence. This is a hardening proposal, not a demonstrated duplicate birth.
- Verify the return for a single-row first batch, multi-row cleanup, build-only, mixed selection, last row using a book, transient roster failure, long fade, held controller button, Hub open, manual F6, cancel, partial stop and changed save. Exactly one passive result per successful eligible batch. No new F9 approval or write. A superseding request cancels the old return.
- Preserve [training_items.hpp](training_items.hpp) size and party guards and [completed_points.hpp](completed_points.hpp) checks even after Lua eligibility is centralized. A party member eligible for pairing can still be ineligible for a size edit. Keep backup and interrupted-journal verification independent of display state.

### Field refresh, correctness and timing

[scout_tracker](../../mods/SynthesisAssist/Scripts/scout_tracker.lua) checks settings generation and roster.taskCurrent before publishing a suspended job. roster.taskSnapshot brackets a full read with two lightweight reads. [idle_planner](../../mods/SynthesisAssist/Scripts/idle_planner.lua) uses a 48-unit, 0.0015-second search step. This is a cooperative target, not a bound on a native call. Preserve the shared frame reads in main.updateFrame and verify that freshness-critical reads still happen.

- Measure p50, p95, p99 and worst frame time, synchronous roster and offer calls per frame, allocation and collection spikes, canceled work, time to stable HUD and time to F6. Compare cold, warm, travel, unchanged field, level tick, capture, full inventory refresh and 239/240/241-parent boundaries. Separate wall time from process CPU. Collect identical baseline and candidate scenes before setting a performance budget.
- Compare [scan_reuse.signature](../../mods/SynthesisAssist/Scripts/scan_reuse.lua) with every field actually read by the cached decision. For example, build_roster checks completionRemoved while signature does not name it. main already clears caches for lock edits around line 1898. Test alternate invalidation paths before calling this a defect. Cover archive changes, party, inventory counts above the first item, guide language, DLC, new goals and stale async results.
- Keep preview reuse, field evidence and execution authority separate. Test cached versus forced-cold equality. Yield only at safe points in read-only work, cancel expired jobs, and publish a complete revision atomically. Never lower pairing accuracy by dropping candidates or skipping live revalidation to hit a timing number.

## 6. Legacy paths and removal criteria

1. **Preserve historical reading.** Inspect [synthesis_settings](../../mods/SynthesisAssist/Scripts/synthesis_settings.lua) decode, readLegacy and setBuilds, [build_roster.migrateRequest](../../mods/SynthesisAssist/Scripts/build_roster.lua), build_rework.restart and [resume_journal.rebuildProof](../../mods/SynthesisAssist/Scripts/resume_journal.lua). Migrate old requests once into current intent. Test repeated load/save, paused slots, interrupted bridges, stale and corrupt records, lost identity and historical receipts. Preserve record formats needed for rollback or provide a tested downgrade path.
2. **Prove runtime reachability separately.** Old fields still occur in freshAlternative, parent_policy.flags, batch parent checks, build_rework.transfer and recovery. Trace normal persisted settings, UI entry, recovered journal and injected test fixtures separately. Thirteen test files mention readLegacy. Directly constructing an old object can exercise code the production decoder retires. Keep recovery tests and add assertions that a new request cannot acquire historical exceptions.
3. **Isolate compatibility first.** Restrict historical tokens to conversion and receipt verification once all supported live paths are tested. Retire specialized execution permissions only when no supported action or interrupted transaction needs them. Never delete protection checks merely because a branch is rare.
4. **Review helpers and strings last.** Static reachability found no whole Lua file safe to discard. The rough literal scan found 123 of 1,162 translation entries and 131 of 1,170 traditional entries without an exact literal elsewhere in runtime Lua or native source. Dynamic formatting, fallback, lookup tables and legacy keys can explain misses. Require locale coverage, dynamic call checks, test references and a separate removal review. Do not sum these counts as deletable keys.
5. **Break dependency cycles deliberately.** Move pure evidence and comparison functions below planners. Pass immutable inputs rather than importing a view or main callback. Keep the facade until all consumers have moved. Record changes in dependency direction and independent testability. A mechanical split of a large function with the same shared mutable state provides little protection against regressions.

## 7. Delivery order and acceptance

| Stage | Small reviewable change | Exit condition and rollback boundary |
| --- | --- | --- |
| 0 | Pin the incident, fixture and reference outputs. Add traces without changing decisions. | Reproduce the reported failure or explicitly record missing evidence. Tracing on and off gives identical outputs. |
| 1 | Resolve surviving A-E findings independently. Recheck F on the finished build. | Before/after fixtures explain every changed result. No unrelated pair, archive or write changes. Freeze this corrected reference. |
| 2 | Separate intent, identity, assessment and claims behind present interfaces. | Ordinary and new-copy invariants, owner accounting and migration round trips pass. Revert each adapter independently. |
| 3 | Extract route comparison and task publication. | Reference and candidate match on full plans and selected subsets. Every waiting state has a reason and recheck trigger. |
| 4 | Isolate batch effects, passive return, recovery and cache boundaries. | Fault injection at each write and restart yields no duplicate effects. In-game checks still required. |
| 5 | Retire proven unreachable paths and tune measured hotspots individually. | Archive compatibility, native guards, all languages, pairing comparison and measured timing remain acceptable. |

Keep changes to data formats, comparator behavior, search optimizations and UI layout in separate reviews. Stop a rollout on unexplained result drift, accidental permission expansion, duplicate operations, a blocked recovery or a material timing regression. Revert the smallest independent change, preserve evidence and reconcile the live journal before any further execution. Reverting binaries cannot undo in-game writes.

### Incident-first QA

1. Preserve the latest failing roster, settings, archive, journal, item counts, registered targets, game and Hub versions, catalogue, native offers and chronological events privately. Hash them with the scripts, DLLs, harness and fixture version. Redact any public derivative. Capture a pre-change baseline and the first point of divergence.
2. Replay the exact incident before broad QA. For a four-slot report, use the four actual saved goals with their exact primary and secondary targets. Keep other slots and cleanup active. Record each slot's intended action, chosen pair, available alternative, hold owners, required level, inventory, post-birth observation and final verdict. Repeat with each slot isolated to expose contention. Never substitute an invented catch or native offer in the original replay.
3. Fork a separate simulation for recruiting, level gains, item restock, stock exhaustion, unexpected newborn traits, movement between party and paddock, cancellation, migration, interrupted writes and relaunch. Label every injected event. Simulate only verified available transitions or mark a branch hypothetical. Stop on confirmed success, explicit unmet external requirement, repeated state or budget exhaustion. Report these outcomes separately per slot.
4. Run the portable suite and focused tests. [check_incident.py](../../tools/check_incident.py) validates an existing local report and runs six portable modules. Its candidate hash covers Lua only. It can run portable-only when the private evidence directory is absent and no override was supplied. It does not generate the private replay. Require current private evidence for a claim about that incident. Extend the receipt for native and data changes in a separate tooling change.
5. Compare corrected reference and candidate. Capture parent UIDs, offspring, per-stat projections, skill order, points, primary and secondary scores, priority vector, tie result, stock deltas, holds, blockers, tasks, F9 selection and attempted mutations. Supplement the existing comparison tool where its observations omit these. Require zero unexplained differences. Keep bug-fix exceptions narrow, scenario-specific and reviewed.
6. Run mixed and randomized tests with published seed ranges, then cold/warm benchmarks and a clean package check. Repeat a failing seed deterministically and reduce it to a permanent regression. Perform manual gameplay verification separately with consent. Never describe an unavailable or skipped check as passed.

### Minimum regression matrix

| Area | Cases to add or retain | Useful starting points in tests/ |
| --- | --- | --- |
| Identity and protection | Anonymous and explicit restart, duplicate targets, removal, manual and legacy locks, same-ID replacement, every combination of favourite and team protection | test_copy_migration, test_new_copy, test_completed_points |
| Forecast | Toggle and inventory cross product, absent stats, mixed profiles, low and full levels, strict/light boundary, second lineage mismatch, useful non-S/X partner, return leg | test_build_inheritance, test_build_mate_followup, test_material_inventory |
| Reservation | Partial S and X, explicit and automatic trees, one animal needed twice, paused goals, registration, held talent family versus exact tree, unrelated cleanup | test_species_routes, test_x_goal_priority, test_reserve_live_refresh |
| Task lifecycle | Caught monster already available, real second copy needed, expired hold, threshold reached, party change, stale coroutine, map transfer | test_hud_progress_135, test_scout_random_boosters, test_workshop_task_refresh, test_scan_reuse |
| Effects | First and later batches, deselection, two births needing the last item, protected/ordinary material, lost readback, partial success, restart | test_post_batch_refresh, test_batch_item_holds, test_material_training, test_training_items |
| UI and integration | Mouse focus, single activation, controller, scrolling, short and long translations, automatic and manual language, stock and translated Hub, planning-only versus live mode | test_mouse_panel, tools/check_synthesis_hub.py, docs/synthesis-ui-ux.md |

### Example commands for a future QA run

Use the repository root, a configured x64 MSVC shell and the dependencies in [building.md](../../docs/building.md). Supply the local paths and a new report stem each run. The broader suite builds artifacts and exercises other mods. These commands were not executed for this document. The comparison tool's default baseline is 3.2.14, so always name the intended frozen reference.

```powershell
# Set $Baseline, $CandidateZip, $Win64, $Hub and $Report before running.
# $Baseline is the frozen pre-refactor archive. $Report is a fresh path stem.
python -B tools/check_incident.py
python -B tools/compare_synthesis.py --baseline $Baseline --candidate mods/SynthesisAssist/Scripts --cases 32 --sizes 130 239 240 241 400 --scan-seeds 41 73 --report "$Report-diff.jsonl"
python -B tools/random_synthesis.py --seed 136 --cases 64 --require-coverage --hub-scripts $Hub --report "$Report-random.json"
python -B tools/bench_synthesis_scan.py --archive $CandidateZip --sizes 130 239 240 241 400 --seed 41 --repeats 10 --report "$Report-bench.jsonl"
python -B tools/check_all.py --win64 $Win64 --hub-scripts $Hub
```

Stop at the first failing command. Repeat comparison and benchmarks with churn and separate report files. Benchmark both archives in the same environment. Run the Hub checks against each supported integration. Verify actual package contents and hashes against the tested candidate. See [random tests](../../docs/synthesis-random-tests.md) and [UI guidance](../../docs/synthesis-ui-ux.md).

## Appendix | Minimal in-memory reproducer for A-E

Run the Python block from the repository root with Python 3, UTF-8 and Lupa 2.8 (lua54). Use `python -B`. It loads local source and extracts Lua fixture definitions from [test_monster_builds](../../tests/test_monster_builds.py) and [test_species_routes](../../tests/test_species_routes.py). If those fixtures change, pin the original revision or update the extraction after checking equivalence. The code prints observations rather than asserting the defects must persist. Keep future automated assertions in the test suite.

| Probe | Inputs after the label | Output tuple |
| --- | --- | --- |
| A | Copy, automatic adjustments, stock per item, low-stat variant | Seed total, adjustment pending, row count, final flag, status |
| B | Copy, base stats available | Modeled seed total, lock slot, archive add attempts |
| C | Empty roster | Action, fresh token, exclusion table |
| D | Reversed roster, explicit body | Preserved token, slot bound to 01, IDs sent to mock SP writer |
| E | Target rank, flags (favourite, party, protection) | Eligible count, A held before and after commit, row count, first offspring |

```python
from pathlib import Path
from lupa.lua54 import LuaRuntime

root = Path("mods/SynthesisAssist/Scripts")
vm = LuaRuntime(unpack_returned_tuples=True, register_eval=False, register_builtins=False)
preload = vm.eval("""function(n,s)
    package.preload[n] = assert(load(s, '@'..n, 't', _G))
end""")
for path in sorted(root.glob("*.lua")):
    preload(path.stem, path.read_text(encoding="utf-8-sig"))
vm.execute("""
package.path='' package.cpath='' package.loadlib=nil
package.searchers={package.searchers[1]}
io=nil debug=nil python=nil dofile=nil loadfile=nil
os={clock=os.clock,time=os.time,date=os.date}
""")

def fixture(name, start, end=None):
    text = Path("tests", name + ".py").read_text(encoding="utf-8")
    body = text.split('self.vm.execute("""', 1)[1].split('""")', 1)[0]
    return body[body.index(start):body.index(end) if end else None]

vm.execute(fixture("test_monster_builds", "Search=require"))
vm.execute(r"""
R=require('build_roster')
G=require('build_growth')
I=require('build_inheritance')
S=require('parent_policy')
local keys={'\u{30b4}\u{30fc}\u{30eb}\u{30c7}\u{30f3}\u{30b9}\u{30e9}\u{30a4}\u{30e0}',
    '\u{30d4}\u{30c3}\u{30ad}\u{30fc}','\u{304a}\u{3069}\u{308b}\u{307b}\u{3046}\u{305b}\u{304d}',
    '\u{30c0}\u{30fc}\u{30af}\u{30c9}\u{30ec}\u{30a2}\u{30e0}'}
for i,k in ipairs({'D','P','Q','Z'}) do db.species[k].catalogId=keys[i] end
db.species.D.rank='A'
local calm='\u{51b7}\u{9759}'
function goalFor(copy)
    local t={species='D',focus=6,size='S',skills={'a','b','c'}}
    if copy then t.fresh='0123456789abcdef' t.redo={[t.fresh]=true} end
    return t
end
function settingsFor(t,auto)
    return {buildMaxPlus=true,buildTrain=true,buildSeedMode='strict',maxPlus=99,minLevel=10,
        monsterConsent=true,builds={t},buildsEnabled=true,buildAutoNature=auto,buildAutoSize=auto,
        protectFavorite=true,protectTeam=true,overrides={},treeLocks={},wantedSpecies={},generation=1}
end
function makePolicy(s)
    return require('synthesis_settings').policy(s,db,index,{P=true,Q=true,D=true,Z=true})
end
function body(id)
    local m=mon(id,'D','a','b','c')
    m.level,m.plus,m.size,m.personality=100,70,'S',calm
    m.parents,m.grandparents={'D','Q'},{'D','P','Q','Z'}
    m.baseStats={100,100,100,100,100,500}
    return m
end
function quote(copy,auto,stock,low)
    local a,b=mon('01','D','a','b'),mon('02','Q','a','b')
    a.level,b.level,a.plus,a.size,b.size=100,100,70,'S','S'
    a.personality,b.personality='\u{666e}\u{901a}',calm
    a.parents,b.parents,a.grandparents,b.grandparents={'D','P'},{'Q','Z'},{},{}
    a.baseStats,b.baseStats={260,660,490,1233,1108,1077},{1150,490,450,620,570,850}
    if low then
        a.level,b.level=30,30
        a.baseStats,b.baseStats={100,100,100,100,100,700},{100,100,100,100,100,501}
    end
    a.pairIdentity,b.pairIdentity='a1','b2'
    local s=settingsFor(goalFor(copy),auto)
    local p=makePolicy(s)
    require('roster').items=function() return {[calm]=stock,S=stock} end
    require('rework_inventory').scan(p,s,{nativeRoster=true,pairSession='live',monsters={a,b}})
    local r=I.project(p.builds[1],a,b,p,1)
    local rows,t=scan({a,b},p.builds,p)
    return r.seedTotal,r.adjustmentPending,#rows,(rows[1] or {}).buildFinal,t.buildReport[1].status
end
function archive(copy,known)
    local m=body('03')
    m.favorite=true
    if not known then m.baseStats=nil end
    local p=makePolicy(settingsFor(goalFor(copy),false))
    local t=G.reworkTarget(m,p,1)
    local count=0
    local store={bind=function()return {} end,add=function() count=count+1 return true end}
    assert(require('build_favorites').refresh({monsters={m}},p,db,nil,store))
    S.bindBuilds(p,{m})
    return t and t.seedTotal,p.buildLocks[m.id],count
end
function duplicates(reverse,explicit)
    local l,r=body('01'),body('02')
    local store={verified=function()return true end,records={}}
    for _,m in ipairs({l,r}) do
        m.favorite,m.completed,m.unspent,m.pairIdentity=true,true,1,m.id
        m.completionToken=m==l and 'aaaaaaaaaaaaaaaa' or 'bbbbbbbbbbbbbbbb'
        m.archivedBuild=goalFor(false)
        store.records[m.id]={build=m.archivedBuild}
    end
    local raw={monsters=reverse and {r,l} or {l,r},nativeRoster=true,pairSession='mock'}
    local action,goals=require('build_view').optimize({},'freshBuild',1,{goalFor(false)},raw,
        nil,explicit and {bodyId=l.id} or nil,db)
    assert(action=='save')
    goals[2]=goalFor(false)
    local p={builds=goals,buildMaxPlus=true,buildSeedMode='strict',minLevel=10,maxPlus=99}
    R.setCaps(p,db)
    S.bindBuilds(p,raw.monsters)
    local roster=require('roster')
    local calls={}
    roster.allocationRow=function(id)return id end
    roster.completedPointProof=function()return '' end
    roster.invoke=function(op,id)
        assert(op=='roster_completed_points')
        calls[#calls+1]=id
        return true
    end
    assert(require('completed_points').apply(raw,store,db,nil,nil,p.builds))
    return goals[1].fresh,p.buildLocks[l.id],table.concat(calls,',')
end
""")
for copy in (False, True):
    for auto, stock, low in [(False,0,False),(True,0,False),(True,1,False),(False,0,True)]:
        print("A",copy,auto,stock,low,vm.globals().quote(copy,auto,stock,low))
    for known in (True, False):
        print("B",copy,known,vm.globals().archive(copy,known))
print("C",vm.execute("""
local act,t=require('build_view').optimize({},'freshBuild',1,{goalFor(false)},{monsters={}},nil,nil,db)
return act,t[1].fresh,t[1].redo
"""))
for explicit in (False,True):
    for reverse in (False,True):
        print("D",reverse,explicit,vm.globals().duplicates(reverse,explicit))

setup = fixture("test_species_routes","R=require","function run")
assert "maxPlus=3,wantedSpecies=wanted" in setup
vm.execute(setup.replace("maxPlus=3,wantedSpecies=wanted",
                         "maxPlus=3,protectFavorite=guard,protectTeam=guard,wantedSpecies=wanted"))
vm.execute("""
local rc=require('route_reservations')
local commit=rc.commit
local pre,post
function rc.commit(s)
    pre=s.wantedRoute.held.a
    commit(s)
    post=s.wantedRoute.held.a
end
function partial(favorite,party,protect,rank)
    guard=protect
    pre,post=nil,nil
    local x=mon('a','A')
    x.protected,x.favorite,x.party,x.reserve=favorite or party,favorite,party,false
    local s,g=source({x,mon('b','B')},{ZX={{'A','C'}}},{ab={'Extra'}},{'ZX'},{ZX=rank})
    g.rank.ZX=G.grade(rank)
    for i=1,100 do
        local done,rows=P.step(s,100,0.1)
        assert(done~=nil,rows)
        if done then return #s.eligible,pre,post,#rows,rows[1] and rows[1].species end
    end
    error('scan did not terminate')
end
""")
for rank in ("S","X"):
    for flags in [(False,False,False),(True,False,False),(False,True,False),(True,True,True)]:
        print("E",rank,flags,vm.globals().partial(*flags,rank))
```
