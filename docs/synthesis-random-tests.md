# Synthesis Assist randomized checks

## Blocked graduation routes

Replay [the returning talent carrier](../tests/test_seed_branch_ownership.py) before general QA. Preserve both donor IDs when the carrier reaches the requested species before the final cross. Use [the cold workshop](../tests/test_cold_workshop.py) to check an eligible individual on the first F6 and cancellation before any write. Test each integer in a verified range with a second, more expensive copy in the ranch. A completed slot may still need training or items, but must not request a new donor.

Before the wider campaign run the [talent source checks](../tests/test_scout_random_boosters.py), [first-item observations](../tests/test_birth_adjustment.py) and [verified retry checks](../tests/test_seed_retry.py). Include the [random ranch boundary](../tests/test_seed_ranch_rescan.py) in the full suite. The boundary supplies a qualified body and tests whether it remains protected. A separate end-to-end simulation must acquire and train the body.

For private replays keep the captured settings and archived monsters. Compare the incident ranch with independently seeded replacement stock, including lower-tier talents on favorites and party members. Repeat the single-talent and three-talent versions. Check real inventory changes after a task. Require the same completed ID and no additional build pair over three shuffled rescans. Record a stalled path before trying a manual control. Never count a manual rescue as an automatic pass.


The [scenario runner](../tools/random_synthesis.py) runs production Lua with simulated game responses. Use it to check interactions between features, replay a report and compare two builds. Test runs use temporary files for settings, history and completed monsters. They do not start the game, spend real items or write saves.

## Run from the repository root

Use Python 3.10 or newer and Lupa 2.8. Point the UI tests at a trusted copy of Mod Hub 1.3.2. On Windows, run these commands in PowerShell.

~~~powershell
python -m pip install lupa==2.8
$env:DQM4_HUB_SCRIPTS = 'C:\path\to\ModHub\Scripts'
python -B tools/random_synthesis.py --seed 0 --cases 192 --require-coverage --report build/known.json
python -B tools/random_synthesis.py --cases 192 --require-coverage --report build/fresh.json
~~~

Each group processes one scenario per seed. Eleven groups and 192 seeds make 2,112 scenarios. The second command picks its own starting seed. Check for overlap before adding totals across runs. Run with a new report name each time. The runner refuses to overwrite earlier results. The standard unit suite runs seeds 1 through 8 for each group.

To check just one failure, select the group and seed from its report. Keep the same test revision and Hub. To compare builds, repeat with the appropriate extracted scripts.

~~~powershell
python -B tools/random_synthesis.py --group batches --seed 12 --cases 1
python -B tools/random_synthesis.py --group talents --seed 2 --cases 1 --scripts 'C:\extracted\SynthesisAssist\Scripts'
~~~

A run fails on an assertion, skipped fixture, incomplete seed range or changed Lua inputs. With `--require-coverage`, it also fails when a required outcome is missing. Use that switch on broad runs. A one-seed replay may exercise only one of several mutually exclusive outcomes.

The report lists the seed range, Lua source digest, Hub widget digest, observed counts, a sample seed for each outcome and any missing outcomes. A failed group records up to ten failing seeds and their traces. A replay command selects the group and seed. Reapply any custom scripts and Hub paths used for the original run. Coverage measures observed behaviors. It does not measure line coverage or the probability of a bug in normal play.

## What changes in each group

| Group | Vary across seeds | Check after each transition |
| --- | --- | --- |
| [routes](../tests/fixtures/random_routes.lua) | Nested four-ancestor recipes, order, level threshold, selected goals, party, favorites and reserve status | Follow six births through the workshop. Check field requests, reassignment, target registration and release of locks. With the DLC shortcut unavailable, returning a protected ingredient should remove the old chain of catches. |
| [builds](../tests/fixtures/random_builds.lua) | Four slots, same-species individuals, different physiques, personalities, stat deficits, talents, SP and training settings | Compare assignment with an exhaustive small-roster search. Recheck seed budgets, stale approvals, completion ownership and whether a newborn needs another generation. |
| [batches](../tests/fixtures/random_batches.lua) | Two to six pairs, identity changes, waits, interrupted allocations, submission refusal, stop requests and incorrect offspring | Inspect calls, spending and each placement. Reopen the F5 journal with fresh session tokens. An uncertain or completed submission must stay out of the ready list. |
| [talents](../tests/fixtures/random_talents.lua) | One four-tier upgrade family, separate floors, catches, training, replacements, completed flags and subsets | Count copies independently. A return can offset its own pair's cost only. Check F6 reuse, valid child slots, excluded parents, held rows and F9 approval. |
| [ui](../tests/fixtures/random_ui.lua) | Nine languages, two themes, sizes around layout breakpoints, duplicate names, keyboard, controller, click order and overlays | Check the selected individual, row highlight, page, filters and input restoration. Navigation and cancellation must never dispatch a write. |
| [drags](../tests/fixtures/random_drags.lua) | Pointer offsets, DPI, slot boundaries, drop targets, lost focus, stale callbacks and the next click | Check the exact destination, number of writes and team confirmation. Release outside and immediately click a different slot without an idle tick. Reject stale input and clicks through a covered window. |
| [fieldplay](../tests/fixtures/random_fieldplay.lua) | Shared X and S ingredients, simultaneous swaps, leveling, captures, favorites, lineage, locked individuals and changing saves | Compare the live HUD against independent stock counts and fresh plans. Verify that an equally sized pool with different ancestry can change the tasks. |
| [aftercare](../tests/fixtures/random_aftercare.lua) | Two same-species graduates, comparisons, manual use, automatic training, bag changes, rework and interrupted reads | Check native requests against a simulated inventory. A retry must respect prior spending. A replaced trainee must never receive a pending item or credit for an old receipt. |
| [resumption](../tests/fixtures/random_resumption.lua) | Partial batches, interrupted submissions, unavailable parents, new locks and changed SP | Restart in a second Lua state with the persisted journal. Account for confirmed births, held rows and resumed pairs. Reject duplicate spending and stale confirmations. |
| [parity](../tests/fixtures/random_parity.lua) | Scan budgets, canceled scans, travel, recruitment, registrations, protection, talent edits, build changes and completion of an X target | Compare a reused preview and a cold calculation for the same ordered ranch after every edit. Compare chosen parents, offspring, roles, inherited talents and SP before and after toggling rows. Recheck the submitted identities against a replacement. |
| [workflow](../tests/fixtures/random_workflow.lua) | Interleaved keyboard and mouse review, F4 coverage, backup settings, reserve screens, nested details, a save switch and a busy backup | Use the real entry point with two fixed offers. One excluded pair stays excluded across detours. An old review cannot run a job. Check backup and history requests separately. |

To rerun just the five mixed groups with a separate set of seeds, use the following command with the same Hub environment.

~~~powershell
python -B tools/random_synthesis.py --cases 164 --require-coverage --group fieldplay --group aftercare --group resumption --group parity --group workflow --report build/mixed.json
~~~

## Build 118 results

All three runs used the same Lua files extracted from Synthesis Assist 3.2.14. The two complete runs exercised each of the 167 required outcomes. The extra run covered every required outcome for the five mixed groups. The 548 seeds were distinct across runs. Each scenario is one group processing one seed.

| Hub environment | Inclusive seeds | Groups | Passed |
| --- | --- | ---: | ---: |
| Stock | 0–191 | 11 | 2,112 |
| Localized | 647593313–647593504 | 11 | 2,112 |
| Localized, mixed groups only | 1433535334–1433535497 | 5 | 820 |
| Total | | | 5,044 |

The mixed scenarios run several steps per seed. These event counts are part of the 5,044 scenarios.

| Interaction | Observed results |
| --- | --- |
| Field guide | 11,508 HUD comparisons, including 4,932 checks against a fresh plan. In 91 swaps, the species count stayed constant while the available ancestry changed. |
| Automatic and manual care | 4,932 simulated item debits and 1,096 SP writes. All 548 stale trainee probes stopped the queue and all 548 stale receipts were rejected. |
| F5 recovery | 4,377 selected pairs. Before restart 828 were complete. Recovery recognized another 123 births, held 199 uncertain pairs, protected 1,644 pairs and resumed 1,583. The tests rejected 226 duplicate spending attempts. |
| F6 parity | 26,304 comparisons between ongoing and fresh plans, including selection changes. All 8,768 post-review substitutions failed the identity check. |
| Review and navigation | 5,891 checks that the chosen subset survived detours, including 994 returns from the Hub. Covered both stale review actions and changes to backup settings. |

### Confirmed regressions

The field and training groups reproduced failures on 3.2.13 for seeds 1–3. For a second check, seven temporary copies of the 3.2.14 Lua files each had one protection removed or broadened. All seven produced the expected failing assertion. The untouched files passed the same probes.

| Probe | Expected behavior |
| --- | --- |
| Fieldplay, seed 1 | Recheck an available adult, a newly eligible spare and an equal-count swap with different ancestry. An unchanged roster must settle without repeated full scans. |
| Aftercare, seed 1 | Stop before applying a queued item to a replacement. Reject a same-ID replacement when verifying a seed receipt. |
| [Two successive births](../tests/test_graduation_training.py) | Accept the verified newborn after its size or personality changes. Keep detecting replacements of unrelated parents. |
| [Large paddock](../tests/test_ranch_size_transition.py) | Cross the 240-parent threshold in both directions by catching a monster and changing party membership. Verify the reviewed pairs match a fresh calculation on every scan. |

## Build 117 results

Each run used the original six groups and the Lua files extracted from Synthesis Assist 3.2.13. The seed ranges do not overlap. Every group exercised all of its required outcomes in each run. The first range includes known regressions. The other two ranges were chosen at runtime.

| Mod Hub 1.3.2 | Inclusive range | Seeds | Scenarios passed |
| --- | --- | ---: | ---: |
| Stock | 0–191 | 192 | 1,152 |
| Localized | 780507818–780508009 | 192 | 1,152 |
| Stock, different group order | 1069531452–1069531579 | 128 | 768 |
| Total | Three ranges | 512 | 3,072 |

The counts below describe checks inside the scenarios. They do not add to the number of scenarios.

| Group | Observations |
| --- | --- |
| Routes | 512 chains across six X-rank targets, 3,072 simulated births, 512 live task replans and 209 deferred lists. |
| Builds | 1,536 assignment checks against 21,667 candidate assignments. Of 512 rebuilds, 256 continued and 256 finished. The scenarios rejected 2,048 stale approvals. |
| Batches | 1,008 simulated submissions and 397 resumes, including 100 with SP already paid. All twelve terminal paths occurred. |
| Talents | 12,535 reviewed pairs and 2,860 subset reviews. Of those reviews, 34 held at least one pair. |
| UI | 2,206 single-click selections, 1,363 confirmation cancellations and 1,439 Hub round trips. Both themes and all nine languages appeared. |
| Drags | 8,192 follow-up clicks, including 512 immediate selections without an idle tick. Each seed also tested stale latches, unrelated controls, lost focus and a covered window. |

## Build 117 regression cases

The following ten checks reproduced failures using the Lua scripts in 3.2.12 and passed on 3.2.13. Multiple checks cover the same defect at different stages.

| Reproduction | Original behavior | Required outcome |
| --- | --- | --- |
| routes 1 | The field guide chose a young carrier by ID despite a ready adult of equivalent pedigree. | Respect assignment locks, then prefer the eligible adult. |
| batches 2, 5, 12, 25 | A same-ID replacement could pass before spending, before submission, after allocating SP or while another pair finished. | Stop the affected batch and preserve the recovery record. |
| [Two native identity cases](../tests/test_batch_review_limits.py) | Missing parent identity could pass. A newborn could change between appearance and placement. | Require identity for selected parents and newborns on a session-aware native roster. Preserve legacy input compatibility. |
| talents 2 and [the point-profile regression](../tests/test_random_talents.py) | Reusing a member table after a talent change could leave a missing projection. | Validate slot IDs, points and available SP before reusing a cached calculation. |
| drags 1 | A cancelled drag consumed the following single click. | Accept a distinct member press and release while discarding the old latch. |

## Limits

The simulated catalogue and native offers constrain the routes that can be explored. The widget harness uses real Lua handlers with synthetic geometry, pointer samples and timing. It cannot verify native animation timing, visual clipping, physical input latency or a real save after a restart. See [in-game checks](release-audit.md#in-game-checks) for runtime acceptance.
