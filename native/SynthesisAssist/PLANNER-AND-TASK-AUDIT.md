# Synthesis Assist | Pair selection and task display audit

**Historical reproduction · 18 December 2026 · Pre-fix working tree 3.2.46**

**Retest complete.** All six cases passed offline on the accepted build 150. See the [final outcomes and regression tests](../../DEVELOPMENT-HANDOFF.md#audit-results) and [remaining live checks](../../DEVELOPMENT-HANDOFF.md#start-here). The original observations, fingerprints and replay below describe the earlier state. Both packages used the same version string.

Start with [the offline replay](#offline-replay). Compare its output with the observations below before editing. The planner was changing during review. The base commit `9e24e35` alone does not contain the reviewed sources. See [snapshot fingerprints](#snapshot-fingerprints) for the exact files checked.

This audit used production Lua with synthetic rosters, simulated inheritance responses and a mock HUD. It covers search, batch preparation and confirmation, task construction and rendered strings. It does not establish the cause of a particular save failure, test native births or verify the on-screen layout. No game action or save write was performed.

| Case | Priority | What a player sees | Regression check |
| --- | --- | --- | --- |
| [A](#a-rejected-final-pair-blocks-a-valid-step) | P1 | F6 points to a step that the workshop cannot offer | Add a rejected direct pair to a feasible plan |
| [B](#b-roster-order-changes-which-slot-can-progress) | P1 | A usable parent disappears and another capture is requested | Permute the same roster with two active slots |
| [C](#c-the-only-visible-id-belongs-to-the-other-parent) | P2 | A training task displays the other parent's ID | Compare the task UID with both rendered views |
| [D](#d-two-training-tasks-look-identical) | P2 | Two owned monsters produce identical instructions | Give two different UIDs the same species and level |
| [E](#e-quantity-and-action-labels-conflict) | P2 | Two quantities disagree and training still looks like scouting | Follow two slots through four roster snapshots |
| [F](#f-protection-notes-hide-the-requested-traits) | P2 | A protection warning replaces size and personality advice | Compare unowned, party-protected and favorite-protected inputs |

## A. Rejected final pair blocks a valid step

**Replay A/C, level 100** · [BuildFallbackTests](../../tests/test_build_fallback.py) · [Mock native preview](../../tests/test_monster_builds.py#L33)

1. Keep the same six monsters and Golden Slime build. UID `1` carries the three required talents. Raise Mimic `3` to level 100. Offer exactly two ways to produce Golden Slime, `1 + 2` and `1 + 3`. Suppress unrelated cleanup pairs to isolate the result.
2. For the direct pair `1 + 2` only, omit required talent `a` from the simulated native result. Keep its stat projection unchanged. Run a cold scan and a cache hit. Inspect the report, selected pairs, `ui.preview`, the tracker and F6.
3. Control for the invalid offer by removing just edge `1 + 2`. Keep UID `2` in the roster. Repeat both scans.

| Input | Executable pairs | Workshop and field output |
| --- | --- | --- |
| Invalid direct offer present | 0 on both passes | Workshop requests improved lineage and reserves UID 2. F6 points to plan step 3. |
| Invalid direct offer absent | 1 on both passes | UIDs 3 and 1 prepare step 3. Mock batch confirmation reaches `ready`. |

The alternative is a material step. This test makes no claim that one birth finishes the build. At level 60 in the separate training variant, a missing ready pair is expected. The problem there is disagreement between the workshop report and the actionable training advice.

**Where to look.** [build_seed_steps.apply](../../mods/SynthesisAssist/Scripts/build_seed_steps.lua#L458) can leave the staged search when `projection.seedTotal <= reference.high`. [build_planner](../../mods/SynthesisAssist/Scripts/build_planner.lua#L1017) then reserves fallback material. The later [trial verification](../../mods/SynthesisAssist/Scripts/build_planner.lua#L1357) can reject the direct offer. [The rejection loop](../../mods/SynthesisAssist/Scripts/build_planner.lua#L1497) does not recover the staged step in this replay. Reserving a candidate alone cannot make it executable.

**Recommended fix.** Keep the staged option available until the preferred final pair passes the same verification as the selected batch. On rejection, discard only that attempt's tentative claims, exclude the rejected option in the current search context and continue with the next eligible option. Recompute the report and tasks from the accepted selection. Bound retries by distinct candidate, slot and selection state. A missing native response must never authorize a birth.

**Acceptance.** Both level-100 variants admit the same valid step on cold and warm searches. A valid direct finish can still win. If all alternatives fail, show the verified blocker and a useful next action. Never advertise a ready step on a rejected pair. Preserve independent locks and F9 checks.

## B. Roster order changes which slot can progress

**Replay B** · [SeedSiblingTests](../../tests/test_seed_sibling_150.py) · [SeedCarrier inputs](../../tests/test_seed_carrier.py)

1. Use slot 1 for Time Master `001` and slot 2 for a turtle requesting `other`, `extra` and `rare`. Use turtles `003` and `004` from the carrier fixture. Both are level 100 and cover two requested talents. They differ in personality and base stats. The replay uses `weak` and `strong`, not the fixture's additional `alt`.
2. Keep the regular reinforcement limit at +99. Compare `[001,004,003]` with `[001,003,004]`. Repeat with `003` at +100. Hold IDs, settings, stats and simulated offers constant within each comparison.
3. Check the slot 2 body, selected slot 1 donor, modeled price range, task and batch readiness.

| Reinforcement of 003 | First turtle in input | Slot 2 body | Slot 1 result |
| --- | --- | --- | --- |
| +0 | 004 | 004 | Uses 003, modeled upper estimate 1 |
| +0 | 003 | 003 | Uses 004, modeled upper estimate 0 |
| +100 | 004 | 004 | Requests another L / Proactive turtle |
| +100 | 003 | 003 | Uses 004, batch ready |

The fixture's target upper estimate is zero. A modeled value of one is neither a measured item cost nor proof of a completed birth. The strongest failure is the change from a capture request to a ready batch with only a permutation.

**Where to look.** [assignBodies](../../mods/SynthesisAssist/Scripts/build_assignment.lua#L20) scores a joint assignment by body count, talent coverage and level. Equal scores retain the first assignment encountered. [Seed progress ownership](../../mods/SynthesisAssist/Scripts/build_seed_steps.lua#L209) can give a sibling slot the only eligible donor before [route eligibility](../../mods/SynthesisAssist/Scripts/build_seed_route.lua#L94) considers the reinforcement limit.

**Recommended fix.** Preserve hard locks and higher-priority goals first. For tied body assignments, compare the feasible routes left to all affected slots, including required talents, both lineage targets, modeled six-stat cost, additional scouting and training. Apply the correct eligibility rule separately to a slot's own body and to borrowed material. Preserve a still-valid incumbent on a true tie, then use a stable UID tie-break. Sorting UIDs alone would keep a poor choice reproducible. Limit additional comparison to competing candidates and reuse verified facts from the current scan.

**Acceptance.** Both permutations should preserve the best feasible slot 1 option without sacrificing slot 2's required coverage. A +100 body exception must never leak to an unrelated donor. Repeat with a protected copy, an exclusive skill carrier and two to four competing slots. Verify a UID is never spent twice.

## C. The only visible ID belongs to the other parent

**Replay A/C, level 60** · Set Mimic `3` to L / Proactive at Lv.60. The level-60 run deliberately has no ready `1 + 3` offer. Inspect the training row even with the invalid direct candidate removed.

- The row targets UID `3` and level 100. F6 shows `宝箱怪 · 当前 Lv.60 → 目标 Lv.100 · ID 1 × 宝箱怪 L → 黄金史莱姆 S · 普通`.
- UID `1` is the other parent. The HUD shows Mimic and its levels without identifying the individual. The observed failure concerns displayed identity. The test did not find an automatic action performed on the wrong UID.

**Where to look.** [Route formatting](../../mods/SynthesisAssist/Scripts/build_seed_route.lua#L137) prints a selected node as a bare ID. [Material guidance](../../mods/SynthesisAssist/Scripts/material_guidance.lua#L43) includes the subject UID in the detailed text. [Tracker projection](../../mods/SynthesisAssist/Scripts/scout_tracker.lua#L319) retains `uid` but drops that text. [F6](../../mods/SynthesisAssist/Scripts/field_planner.lua#L46) combines the name, action, reason and location, which can contain the other parent's recipe.

**Recommended fix and acceptance.** Format the task subject from its own UID and species. Put the second parent's name and UID on a separately labeled recipe line. Use the same formatter on both surfaces. The row must identify Mimic `3`, and the recipe may identify Golden Slime `1`. A missing identity should request a refresh without substituting a same-species monster.

## D. Two training tasks look identical

**Replay D** · [BuildScouting](../../tests/test_scout_builds.py#L369) · Request two Dragon Machines with matching builds. Set UIDs `32cc9` and `32cd0` to Lv.38 and give both the same base stats. Refresh the build checklist and render both views.

**Observed.** The ledger has two distinct UIDs. Both F6 entries read `机械龙 · 当前 Lv.38 → 目标 Lv.100 · 毕业要求`. The HUD repeats the same text. These rows have no `seedSlot` in the replay. Showing that field alone will not solve the ambiguity.

**Where to look.** [Finished-body tasks](../../mods/SynthesisAssist/Scripts/scout_builds.lua#L132), [HUD grouping](../../mods/SynthesisAssist/Scripts/scout_overlay.lua#L68) and [F6 labels](../../mods/SynthesisAssist/Scripts/field_planner.lua#L58). The existing test uses levels 38 and 82 and checks that `section.text` omits IDs. Preserve the per-UID level assertions. Test the label, body and HUD together when changing the display contract.

**Recommended fix and acceptance.** Carry slot ownership from the verified build record. Always distinguish owned subjects by name and UID. For an archived individual without an active slot, identify the archive entry without inventing a slot. Advance only `32cc9` and verify that only its progress changes. Repeat after reordering the roster.

## E. Quantity and action labels conflict

**Replay E/F, double** · Use two identical Time Master requests with different bodies `001` and `005`. For each snapshot, prepare the roster, let the tracker expand the two builds and compare the unlimited F6 list with the paginated HUD. The four snapshots simulate arrivals and level changes independently of the game clock.

| Snapshot | Underlying tasks | Observed presentation |
| --- | --- | --- |
| No turtles | Two matching capture needs | One label says ×2 and the source description still says capture ×1 |
| Add `003` at Lv.35 | Slot 1 trains 003 and slot 2 still needs one capture | The species is repeated without slot ownership |
| Add `004` at Lv.15 with the requested personality | Both slots train their own turtle | The HUD still says `抓怪指引` even with zero captures |
| Both reach Lv.100 | Two separate build rows, one per body | Both say plan step #1. A step number cannot identify a slot. |

The first capture was credited in this replay. A remaining request can be legitimate when a second slot needs a copy. Case B separately demonstrates avoidable scouting.

**Where to look.** [Request formatting](../../mods/SynthesisAssist/Scripts/build_seed_steps.lua#L164) puts a source summary containing ×1 into the location field. [Grouping](../../mods/SynthesisAssist/Scripts/scout_limit.lua#L9) combines compatible requests. [Counting](../../mods/SynthesisAssist/Scripts/scout_tracker.lua#L310) increments the row quantity while retaining the first location and slot. [HUD titles](../../mods/SynthesisAssist/Scripts/scout_tracker.lua#L507) default to [scouting](../../mods/SynthesisAssist/Scripts/scout_overlay.lua#L143). [Grouping by mode](../../mods/SynthesisAssist/Scripts/scout_overlay.lua#L76) also splits finished-body training and material training into different categories.

**Recommended fix and acceptance.** Store the location as location data. Format remaining quantity once after allocating each eligible individual to at most one demand. Keep contributing slot IDs and counts through aggregation. Separate capture, train, item and workshop actions even when they share a species. Show remaining captures `2 → 1 → 0 → 0` and training counts `0 → 1 → 2 → 0` for these four snapshots. At the end, distinguish the two slots and check actual workshop verification before labeling either pair ready.

## F. Protection notes hide the requested traits

**Replay E/F, control, party and favorite** · Use one Time Master body. First leave the turtle absent. Then supply a party-protected turtle and separately a favorite-protected turtle. Keep both protection options enabled in all three cases.

| Case | Observed F6 and HUD instruction |
| --- | --- |
| No copy | Prepare L / Proactive |
| Party member | One protected by party, scout another |
| Favorite | Required, favorite |

The protected cases retain `seedSize=L` and `seedNature=積極的` in the data. Both views lose those details. The test establishes lost guidance, with no evidence of unauthorized consumption.

**Where to look.** [scout_tracker](../../mods/SynthesisAssist/Scripts/scout_tracker.lua#L479) passes the capture row to [scout_party.label](../../mods/SynthesisAssist/Scripts/scout_party.lua#L303), which replaces action and reason.

**Recommended fix and acceptance.** Keep the actionable instruction and add a separate protection note. Preserve the source, count, target size and personality. Explain whether a trait is required at capture or can be adjusted later. Keep the exact protected UID out of the material pool. Toggle each protection independently and rescan. Clear obsolete notes and recompute demand according to all remaining protections.

## Proposed HUD and F6 design

Use **Tasks** as the persistent HUD title. Group by the next player action. Always show a text label and a distinct icon. Color is optional reinforcement. Use the same localized labels in F6. The examples below illustrate independent rows and do not describe a single verified batch.

| Group | Compact HUD example | Additional F6 detail |
| --- | --- | --- |
| Scout | **Scout · Steel Turtle ×1** / Slot 2 · Time Master / Target L · Proactive | Map, area, time, allowed adjustments, other contributing slots and any protection note |
| Train | **Train · Steel Turtle · ID 003** / Lv.35 → Lv.100 / Slot 1 · Time Master | Reason for threshold, estimated vs exact level and the separately labeled partner |
| Items | **Items · Mimic · ID 3** / Proactive book ×1 · Out of stock / Slot 3 · Golden Slime | Needed and owned quantities, acquisition guidance if available, manual or automatic action |
| Synthesize | **Ready · Slot 1 · Time Master** / Step 1 · Review with F6 | Verified parent names and IDs, child, inherited talents and the existing confirmation path |

### Shared behavior

1. **One decision per scan.** Publish an immutable result for each slot with the roster/session identity, current settings, verified claims, next action and reason. Use it for the workshop report, F6 and HUD. The HUD may paginate, but visible rows must agree with the corresponding F6 rows. Keep native checks and search out of per-frame rendering.
2. **Separate action from origin.** A finished body awaiting training and a donor awaiting training belong under Train. Keep the build origin as detail. Carry slot, build target, step, subject UID and partner UID separately. Preserve existing talent, gift, family and optional tasks with specific labels. A planning-only route can say “Review in F6”. Only a verified selection may say “Ready”.
3. **Identify the right individual.** Show species and readable UID for owned subjects. Keep the full key internally. If shortening creates collisions, expand the visible ID. An unowned target gets a count and source. A locked or missing subject needs an explanation. Never infer ownership from a name or slot number.
4. **Count once.** Merge only compatible capture requirements with the same species or family, constraints and source. Keep each contributing slot and its demand. Preserve distinct rows for incompatible requirements. Training and item actions stay bound to their individual. A new capture must qualify under the current rules before credit.
5. **Show the next useful step.** If the selected plan requires a size or personality adjustment before training, show that action first. Explain missing stock or disabled automation. Re-read the individual after the change and show the next verified step. Preserve the configured item policy and stat-seed budget.
6. **Refresh on evidence.** Reconcile after a capture, level threshold, relevant inventory change, protection or slot edit, manual birth and batch completion or interruption. On F6, use the live roster and current rules, release obsolete route claims and prefer an existing route only on equal merit. Preserve completed locks, independent protections, talent reserves and unregistered X-target priority. Never silently replace a missing UID.
7. **Keep the UI usable.** Pin action, identity and progress before long recipe text. Show a concise location on the HUD and the full wrapped explanation in F6. Preserve selection by task identity across refreshes. Verify paging, controller focus, long localized names and readable contrast in both themes. Reuse the locale system and exercise automatic and manual language choices.

### Suggested repair order and release checks

- **First reproduce A and B.** Add permanent behavior assertions beside the existing fixtures. Compare cold and cached searches, reordered inputs and a real incident snapshot if available. Validate the selected UID pairs, lineage, talent inheritance, seed constraints, active locks and confirmation. Include a positive control where the direct finish is valid.
- **Then stabilize task ownership and presentation.** Add C through F to the tracker and HUD tests. Compare structured fields and rendered strings after each transition. Include same-name copies, two equal levels, a newly protected parent, a missing parent, a full inventory and no stock. Verify that removing protection cannot override another active lock.
- **Finally test the live boundary.** In a separate in-game check, compare HUD, F6, workshop preview and F9 before and after an approved batch. Check partial completion, return to the field, roster refresh, saved settings and stale reservations. Check responsiveness with a large ranch. These live checks remain pending.

## Snapshot fingerprints

Working-tree SHA-256 prefixes at review time. Line numbers may drift. Locate the named functions again if the files have changed.

| File under `mods/SynthesisAssist/Scripts` | First 12 hex digits | File | First 12 hex digits |
| --- | --- | --- | --- |
| build_planner.lua | `48DE9B340C32` | build_seed_steps.lua | `CA2822280369` |
| build_assignment.lua | `A1583CE1CE73` | build_seed_route.lua | `9F8686005858` |
| scout_tracker.lua | `4A6957EAB016` | scout_builds.lua | `E171BB6CCB5D` |
| field_planner.lua | `51147ACFC629` | scout_overlay.lua | `2ADB97A7DB12` |
| scout_party.lua | `1B83D17FC613` | material_guidance.lua | `EBA4EE817A0E` |
| scout_limit.lua | `E9B073778B3B` | | |

Related reading includes the [architecture](../../docs/synthesis-architecture.md) and [earlier refactoring audit](REFACTORING-AUDIT.md). The [packager](../../tools/package.py#L60) validates runtime files, so this audit lives beside the native sources.

## Offline replay

Run from the `dqm4-pc-mods` repository root in PowerShell. The replay uses the checked-out tests and Lua scripts. It was exercised with Python 3.14.2 and Lupa 2.8 using Lua 5.4. Use an existing environment with `lupa.lua54` or the workspace's local dependency directory shown below. This command reads the Python block in this document and runs it in one process with bytecode writes disabled.

```powershell
@'
from pathlib import Path
import sys
sys.path.insert(0, "tests")
local_deps = Path("../work/run-speed-tools")
if (local_deps / "lupa").is_dir():
    sys.path.insert(1, str(local_deps))
doc = Path("native/SynthesisAssist/PLANNER-AND-TASK-AUDIT.md")
fence = chr(96) * 3
probe = doc.read_text(encoding="utf-8").split(fence + "python\n", 1)[1].split(fence, 1)[0]
exec(compile(probe, str(doc), "exec"))
'@ | python -B -X utf8 -
```

**How to read the output.** A successful exit means the replay ran. Compare the output with each case's acceptance criteria to decide whether a defect persists. The `row` columns are seed slot, internal mode, subject UID, count, target size and target personality. `nil` means that field is absent. The mock HUD separates visible strings with `|`. The mock batch stops at confirmation. No game process is required.

```python
from unittest.mock import patch
import test_build_fallback as gold
import test_scout_builds as builds
import test_scout_overlay as overlay
import test_seed_carrier as carrier
import test_seed_sibling_150 as sibling

def fixture(cls):
    case = cls()
    case.setUp()
    vm = case.vm
    if cls is not overlay.ScoutOverlayTests:
        vm.execute(overlay.HOST)
    vm.execute(r"""
        function report(all, visible)
            for _,r in ipairs(all and all.items or {}) do
                print("row",r.seedSlot,r.mode,r.uid,r.count,r.seedSize,r.seedNature)
            end
            for _,r in ipairs(require("field_planner").status(all).sections) do
                print("F6",r.label,r.text)
            end
            if visible then assert(hud.show(pc,visible)); print("HUD",texts()) end
        end
        tracker=require("scout_tracker")
        function render(raw,dlc)
            local all=tracker.remaining(raw,dlc,true)
            report(all,tracker.remaining(raw,dlc))
        end
    """)
    return vm

# A and C. Inject a failed talent check only for edge 1+2.
for level in (100, 60):
    vm = fixture(gold.BuildFallbackTests)
    vm.globals().level = level
    vm.execute(r"""
        db.species[gold].name,db.species[young].name="黄金史莱姆","宝箱怪"
        party[3].level=level
        if level==60 then party[3].size,party[3].personality="L","積極的" end
        local base=native
        function native(x,y,c)
            local prior=omit
            if x=="2" or y=="2" then omit="a" end
            local result=base(x,y,c)
            omit=prior
            return result
        end
        for _,badEdge in ipairs({true,false}) do
            cache={}
            function offer(a,b)
                local k=a<b and a..b or b..a
                if badEdge and k=="12" or level==100 and k=="13" then return {gold} end
                return {}
            end
            for pass=1,2 do
                local rows,s=scan(party,{b},p)
                local r=s.buildReport[1]
                print("A/C",level,badEdge,pass,"reuse",hit,"pairs",#rows,r.status,r.note)
                if #rows>0 then
                    local job=assert(B.prepare(rows,s.raw,"room",s.policy))
                    assert(B.confirm(job,s.raw,"room"))
                    print("batch",job.state,rows[1].a,rows[1].b,rows[1].seedStep)
                end
                local view={search=s,rows=rows,scope=s.preparedScope,actionable=true,autoBackup=true}
                tracker.remember(view,ui.preview(view,"Tab",false),false)
                render(s.raw,false)
            end
        end
    """)

# B. Keep the two turtles' identities and stats fixed across the order swap.
fixture(sibling.SeedSiblingTests).execute(r"""
    local policy=snapshot(weak,strong).policy
    local ref,key=require("build_seed_band").reference(policy,1)
    local plan=require("build_seed_route").plan(policy,1,db,raw.monsters,nil,body)
    local x,y,z=table.unpack(plan.candidates)
    for _,mate in ipairs({y,z}) do
        local _,high=replay.range(key,ref,{["1L"]=x,["1R"]=mate},plan.cache)
        print("B","limit",ref.high,"candidate",mate.id,"high",high)
    end
    function offer(a,b) if a=="001" or b=="001" then return {target} end return {} end
    for _,plus in ipairs({0,100}) do
        weak.plus=plus
        for _,pair in ipairs({{strong,weak},{weak,strong}}) do
            local ctx=snapshot(pair[1],pair[2])
            lookup=ctx.byId
            local s=assert(Search.begin(raw,db,index,offer,native,nil,ctx))
            s.policy,s.preparePreview=ctx.policy,require("selection_scope").new
            local done,rows
            repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
            local selected=assert(Search.subset(s,rows))
            print("B",plus,pair[1].id,"slot 2",s.buildReport[2].body,"slot 1",s.buildReport[1].status)
            for _,r in ipairs(selected) do print("selected",r.buildSlot,r.a,r.b,r.seedStep) end
            if #rows>0 then
                local job=assert(B.prepare(rows,s.raw,"room",s.policy))
                assert(B.confirm(job,s.raw,"room")); print("batch",job.state)
            end
        end
    end
""")

# D. Bind the entry fixture to the in-memory HUD host for this setup only.
vm = fixture(overlay.ScoutOverlayTests)
with patch.object(builds.test_entry.EntryTest, "entry_vm", return_value=vm):
    builds.BuildScouting().setUp()
vm.execute(r"""
    raw.monsters={}
    attackBuild(1,"t"); attackBuild(2,"t"); settings.buildMaxPlus=true
    for _,id in ipairs({"32cc9","32cd0"}) do
        local m=attackBody(add(id,d,38))
        m.baseStats={100,100,100,100,100,100}
    end
    print("D")
    refresh()
    render(raw,true)
""")

# E and F. Supply an empty route notice to exercise the tracker's build expansion.
for case in ("double", "party", "favorite", "control"):
    vm = fixture(carrier.SeedCarrier)
    vm.globals().scenario = case
    vm.execute(r"""
        db.species[target].name,db.species[mate].name="时间至尊","钢铁甲龟"
        local list={body}
        if scenario=="double" then
            local b2=goal(target,"a","b","c")
            b2.focus,b2.secondary,b2.size=2,5,"S"
            p.builds[2],p.buildCaps[2],p.reworkItems[2]=b2,p.buildCaps[1],p.reworkItems[1]
            list[2]=trained("005",target,"S","普通","a","b","c")
        else
            p.protectTeam,p.protectFavorite=true,true
            body.party,body.reserve,body.favorite=false,false,false
            if scenario~="control" then
                strong.party,strong.reserve,strong.favorite=scenario=="party",false,scenario=="favorite"
                list[2]=strong
            end
        end
        raw={nativeRoster=true,pairSession="live",saveKey="replay",registered={},monsters=list}
        for stage=1,(scenario=="double" and 4 or 1) do
            if stage==2 then weak.level=35;list[3]=weak end
            if stage==3 then strong.level,strong.personality=15,"積極的";list[4]=strong end
            if stage==4 then weak.level,strong.level=100,100 end
            local ctx=assert(Search.prepare(raw,p))
            local s={wantedRoute={goals={},rows={},held={}},wanted={},db=db,raw=raw,policy=ctx.policy}
            local model={scoutClaims={},routeNotice={sections={},scouting=true}}
            print("E/F",scenario,stage)
            tracker.remember({search=s,rows={}},model,false)
            render(raw,false)
        end
    """)
```
