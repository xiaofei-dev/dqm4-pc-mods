# Synthesis Assist extension guide

These boundaries apply to 3.2.46, build 150. The [original audit](../native/SynthesisAssist/REFACTORING-AUDIT.md) records the earlier observations. Use the [development standard](mod-standard.md) for deployment and the [player guide](synthesis-assist.md) for terminology. All module names below refer to [Scripts](../mods/SynthesisAssist/Scripts).

## Where to make a change

| Decision | Owner | Invariant and first test |
| --- | --- | --- |
| Another copy | [build_intent](../mods/SynthesisAssist/Scripts/build_intent.lua) and synthesis_settings | A settings generation invalidates a stale plan. An empty restart uses an ordinary target. Excluding a prior match from a slot conveys no permission to spend. [Copy authority](../tests/test_copy_authority.py) |
| Recipe identity | [build_recipe](../mods/SynthesisAssist/Scripts/build_recipe.lua) | Compare species, size, both stat choices and ordered talents. Recheck request, slot, session and individual separately. Display matching may compare talent sets. [Boundary tests](../tests/test_synthesis_boundaries.py) |
| Qualification | [build_assessment](../mods/SynthesisAssist/Scripts/build_assessment.lua) | Calculate facts from a single growth projection. Admission keeps breeding match, current six stats, remaining training, estimated price and archive protection distinct. [Assessment tests](../tests/test_assessment_facts.py) |
| Shared bodies | [build_assignment](../mods/SynthesisAssist/Scripts/build_assignment.lua) | The field checklist and workshop planner call the same joint assignment. A physical body can serve one slot at a time. The optimizer has no UI dependency. |
| Species route rank | [species_order](../mods/SynthesisAssist/Scripts/species_order.lua) | Compare candidates for one species, a repriced incumbent and the order of goals separately. Apply the portfolio comparison across goals in species_portfolio. Keep stable ties and X priority. [Route review](../tests/test_route_review.py) |
| Ingredient reservation | [route_reservations](../mods/SynthesisAssist/Scripts/route_reservations.lua) and [route_claim_policy](../mods/SynthesisAssist/Scripts/route_claim_policy.lua) | Use effective protections and live ownership. Stage one allocation and publish its exact UIDs together. Recheck independent locks before cleanup. [Claim tests](../tests/test_route_claim_policy.py) |
| Field tasks | [build_receipts](../mods/SynthesisAssist/Scripts/build_receipts.lua) and scout_tracker | Merge checked advice only after validating the recipe and material identities. The live tracker checks the session, roster and settings generation. The checklist cannot submit a pair. [HUD tests](../tests/test_hud_progress_135.py) |
| Recruited parents | [material_training](../mods/SynthesisAssist/Scripts/material_training.lua) | A fresh checked route must assign one individual to one slot. A new arrival or interactive scan can prepare that parent after a separate live read. [material_guidance](../mods/SynthesisAssist/Scripts/material_guidance.lua) presents the next task without changing the route. [Regression](../tests/test_recruited_parent_training.py) |
| Training | [training_authority](../mods/SynthesisAssist/Scripts/training_authority.lua) | Resolve the live archive entry for each spend. Order candidates using roster_order. Check eligibility again after each readback. Preserve the native size, party, SP and item guards. [Item tests](../tests/test_training_items.py) |
| Search effects | [workshop_search](../mods/SynthesisAssist/Scripts/workshop_search.lua) | Choose a named mode before scheduling work. The controller still owns all effects, review and cancellation. |
| Automatic return | [workshop_return](../mods/SynthesisAssist/Scripts/workshop_return.lua) | Keep only the verified last child's receipt after the approved batch ends. Never hold native handles or a previous approval. [Return tests](../tests/test_post_batch_refresh.py) |

## Extending a build rule

1. Decode existing settings first. Keep an absent field distinct from an explicit off state. Older records containing only a fresh token conservatively preserve that individual. A new anonymous exclusion set uses a stable representative with a separate marker tied to the request. A user choosing an individual still binds that specific token.
2. Put a new stat input in the growth projection. Add a fact and decide which admission states use it. Preserve manual and existing archives. Missing evidence in a budgeted live scan leaves the matching body pending verification. Only a known qualifying projection can support early completion. Keep provisional estimates distinct from proven lower bounds.
3. Check the current slot before assigning stock. Keep a temporary claim separate from independent locks. Give each physical material one owner. A low-level parent can remain reserved while training. Recompute claims on a valid scan and retire the owners of registered goals.
4. Add both ordinary and copy cases. Change roster order, one UID, a secondary stat, a talent position, a held parent and the last consumable independently. Compare both the proposed rows and the reviewed subset.
5. Publish a reason and an actionable recheck through the task receipt. Keep UI strings in all supported locales. A visible task, an available item at a shop and a verified write are three separate observations.

## Search and return lifecycle

| Workshop mode | Refresh the archive | Allow training subject to consent and live checks | Input |
| --- | --- | --- | --- |
| manual | Yes | Yes | Current roster |
| build | Yes | Yes | Current roster, builds only |
| plan | Yes | No | Current roster, builds only |
| lineage | Yes | No | Reviewed lineage and matching generation |
| resume | Yes | No | Current roster and validated journal |
| passive | No | No | Verified post-batch readback and report |

Keep background HUD pricing outside the workshop modes. The field planner rechecks its own session and inventory. Explicit field planning can update an archive. Its planning-only path skips training.

The batch driver verifies placement before registering the birth. A verified change of size or personality may replace the generation token. Capture the final expected fingerprint **after** any approved changes. Wait for the same workshop page twice, release of Hub and controller input, and a matching world, save, session, ID, generation and fingerprint. Retry a read through a transient stale roster. A missing page or stale roster times out. A changed session, explicit cancellation or a newer request retires the receipt. Clear it before one passive scan. Every subsequent batch needs fresh review.

## Reproducing an issue

Start with the latest failing data as described in [Building](building.md). Keep player records outside the repository. The [incident check](../tools/check_incident.py) includes the contract tests above. The independent [random campaigns](synthesis-random-tests.md) and [source comparison](../tools/compare_synthesis.py) supplement those cases.

Use the same private inputs and immutable packages for comparisons. Record full differences first, including empty maps. In 3.2.38 a route publishes its effective exclusion map even when no manual lock was supplied. Check every added UID against its live protection or ownership. Compare allocation, HUD, row order, points and review separately. When isolating a policy change, use a second baseline with only that fix and retain both comparison results.

Keep settings migration, historical journal verification and native guards until recovery and rollback fixtures cover their replacements. The offline harness simulates native responses. In the game, separately check a delayed fade, a real item readback, an interrupted batch, an already completed copy and controller focus after return.

## Local decision history

`plan_diagnostics` and `task_diagnostics` observe published decisions. The planner contributes only already computed comparisons. `decision_log` batches changed events for the frame, rotates two local files and disables recording on write failure. Keep this path independent of save keys, scoring, native reads and UI rendering. Verify real replay differences and idle write counts when extending it.
