# Ultimate Synthesis Assist - Endgame Monster Builds

**3.2.14 build 118.** Once you're familiar with standard synthesis, check the [required game settings](#required-game-settings) and try one pair first.

To plan up to four individuals, including several of the same species, open **Monsters → [Monster builds](#monster-builds)**. Start with one of 22 co-op, PvE and PvP teams or choose each monster's talents, primary stat and size. Check the [build requirements](#build-requirements) for the matching personality, lineage and enhancement. **Before confirming, check F9 for any reserved co-op talents the batch would use up.**

To work toward a specific entry, choose a goal under **Monsters**, scan with **F6** and inspect the [plan tree](#plan-tree). X goals lock their assigned ingredients automatically. For other ranks you can choose **Lock tree**. In the field, press **F6** to see the next [scouting tasks](#scouting-guide). For large recipes, the guide shows up to 100 catches at a time.

Save manually before each batch. Confirming synthesis consumes the selected parents and spends the listed SP, so check the preview and [batch totals](#batch-review) first. [How to restore a save](#restore-a-save)

Open standard synthesis and leave both parent slots empty. Press **F6** or hold the left stick (**L3**) alone for one full second to search. The preview opens automatically when results are ready and both slots are empty. A search consumes no parents. A verified completed monster may receive SP and postgame items during the refresh. Review [automatic training](#use-items-and-train-a-completed-monster) before searching.

For other goals outside an active X route, if a pair cannot pass on a protected talent, check the goal details for the minimum copy count or the three-slot limit. The scouting checklist can suggest catching an intermediate monster to skip the blocked step, including in a four-grandparent recipe. Scan again after recruiting it. Your updated roster, parent filters and the game's offspring offers determine which steps can run.

During route planning the display shows the pass and the total number of checks across passes. The number of possible alternatives is unknown. Press **F8** to cancel the search. On a controller, release **L3** and tap it again to cancel.

Use the arrow beside **Select all** for the evolution and endgame selection actions. The category tabs change only the visible list. **Parents & SP** shows both parents, spending and inheritance sources.

Click once to select a row or open a tab. Drop a build outside the slots to cancel, then click another member to inspect it. If you switch out of the game or open F4 while holding the mouse button, release it before clicking again.

The glass preview shows the two parents under each offspring. Click the check mark to include or exclude a pair. Select the row to inspect its inherited talents and SP. Open the parent breakdown to see how the planned spending splits between the parents. **Dark** and **Light** switch the cards for this game session.

In the route diagram, solid lines show this batch and dashed lines show later steps. A lock identifies a parent reserved for a goal. Scroll down for the full recipe. If a portrait or blur effect is unavailable, the labels and controls still work.

Mod Hub 1.3.2 pauses the assistant on online screens by default. A pause cancels queued input and stops an active batch. Check the last batch with your history key (F5 by default) before starting another. The assistant never automatically continues an interrupted batch. The 5× option requires faster batch synthesis, and guide position requires a visible guide.

**Updating to 3.2.14**  Extract the complete archive with the game closed. Keep the controller and roster DLLs together with the scripts. The field guide now checks whether a spare monster has reached the required level or an adult has become available again. A substitute must still meet the lineage and reservation rules for the remaining goals.

During automatic training, the assistant checks the next individual again after using an item on a different monster. If a stat or skill seed cannot be verified against the original individual, check that monster and your inventory before trying again. The game may have already consumed the item.

During a confirmed batch the assistant checks the identity of each parent before spending SP and submitting the pair. It also checks the newborn before accepting placement. If automatic training changes the newborn's size or personality, the next pair can proceed once the assistant verifies the change. An unexpected roster change stops the batch. Inspect the current roster and the last batch with F5 before using F6 to plan again. Actions already completed in the game remain in effect.

## Mod Hub and shortcuts

Use a different key for the Hub menu and each assistant shortcut. Hub menu bindings take priority. **F8 remains an emergency stop during a search or an active batch**, even if another shortcut changes. After changing the language or a shortcut, release any held buttons and press again. A pause stops the remaining batch. Check F5 for recorded results. Check your paddock before choosing another pair.

In Mod Hub 1.3.2, open F4 and hover over a control, then press **Ctrl+F9** to send diagnostics to UE4SS.log. Include the version, build, language and input device when reporting a problem.

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once. Use 1.3.2 for the controls below. Its full download includes UE4SS. If you already have a compatible UE4SS installation, choose the ModOnly download.
2. In Steam, choose **Manage → Browse local files** for the game. Extract `Synthesis-Assist-3.2.14.zip` here, alongside the existing `DragonQuestMonsters4` folder.
3. Check that `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/SynthesisAssist/Scripts/main.lua` exists. Start the game and press **F4** outside battle to check that **Synthesis Assist** appears in Mod Hub.

### Update or remove

**Upgrading a team from before 3.0?** Check **Edit build → Build requirements** for each saved slot. Older builds inherit the primary stat and size of the first preset member with the same species and talents in any order. Otherwise the assistant selects size S and uses the first stat booster, falling back to the species' best-ranked base stat. A previously completed build may need more work. Existing in-game favorites stay marked.

**Upgrading from 2.0.4 or Smart Batch Auto Synthesis?** Close the game, extract the new ZIP over the game folder and replace matching files. Keep your existing settings. Mod Hub still lists **Synthesis Assist**. Open **Monsters → Monster builds** to start a team.

Close the game first. To update, extract the new ZIP into the same Steam directory and replace matching files. Keep your Mod Hub settings. If you disabled loading by removing `enabled.txt`, skip that file when updating and keep any existing SynthesisAssist entry in `mods.txt` set to 0.

To remove this mod, move only `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/SynthesisAssist` outside the game directory. Leave Mod Hub, its settings, UE4SS and other mods in place. Keep the backup and batch history under `%LOCALAPPDATA%\DQM4-SynthesisAssist`. Removing the mod leaves completed syntheses in your save.

## Required game settings

Open the game's own settings and find the two options for synthesis. These control the prompts that appear after each birth.

| Game setting | Required value |
| --- | --- |
| Naming after synthesis | **Skip** |
| Send to the paddock after synthesis | **Auto** |

The assistant checks both options when you search with **F6** or **L3**, when the results open and when you confirm the batch. It also checks before spending points on each pair and before submitting that pair to the game. The scouting and egg settings can stay as you prefer.

If an option needs changing, the assistant lists it. Change it in the game, return to empty parent selection and try again. If the assistant cannot read the settings, check the installed mod version and try again from the parent screen. A failed check stops further steps. If a batch was already running, check **Last batch** before retrying.

## Shortcuts and navigation

Open **F4 → Mod Hub → Synthesis Assist**. **Mod active** enables the assistant. The options are grouped into three tabs.

| Mod Hub tab | Options |
| --- | --- |
| **Settings** | Language, keyboard shortcuts, hover tips and gamepad controls. |
| **Batch synthesis** | Automatic backup, faster menu handling and optional 5× offline game speed during confirmed batches. |
| **Scouting guide** | Mega Mole Hole DLC, whether to keep the list visible and which side of the screen to use. |

| Setting | Default | Action |
| --- | --- | --- |
| **Find pairs / Refresh tasks** | **F6** | Open plans and refresh tasks outside empty parent selection. At empty parent selection, start a background search for pairs. Review and confirm the result before synthesis starts. |
| **Last batch key** | **F5** | Check completed, skipped and unverified pairs. Viewing the record never resumes a batch. |

With a loaded paddock, **F6** opens the planning window and refreshes scouting and training tasks. After spoiler consent, it opens your saved builds. Select **Tasks** for the list. Only empty parent selection can start a batch. On other screens the assistant can prepare a search index in the background. It checks the save, roster and rules again at parent selection before reusing results. Remapping this shortcut changes it in both places. In the field, use the keyboard shortcut to open plans. Hold **L3** alone for one full second or press **F2** to show or hide the task list. Both save your choice in **F4 → Synthesis Assist → Scouting guide → Keep scouting guide visible**. **F8** still cancels an active search or stops the remaining pairs during a batch.

**F6** and **F5** are the defaults throughout this guide. The in-game labels follow your current shortcuts. Choose from **F1**, **F5**, **F6**, **Pause** and **Num 0–9** where available. Each list leaves out the key assigned to the other action. To swap the shortcuts, assign one action a spare key first. Avoid keys used by other mods.

| Main tab | What to do here |
| --- | --- |
| **Pairs** | Review parents, offspring and inheritance. Exclude individual pairs and inspect batch totals. |
| **Pairing rules** | Set parent filters, switch reserves on or off and reorder ordinary pair criteria. |
| **Talents** | Choose a talent goal and inspect breeding steps. |
| **Monsters** | Choose entries from all nine ranks, inspect plan trees, manage completed monsters and plan [monster builds](#monster-builds). |
| **Reserves** | See which route holds each monster, set talent minimums and review locked parents. |

Choose **Guide** or press **View** to open the guide for the current tab. Select a topic with the D-pad or **PgUp/PgDn**. **Gamepad** covers controls and text entry. Press **B** or **F8** to return with your selection and unsaved edits intact.

Progress appears at the top center. You can browse monsters and inspect parents while the search runs. **B** still belongs to the game. If you have a parent selected or Mod Hub open when the search finishes, return to empty parent selection and close Mod Hub to see the preview. Press **F8** to cancel a search, or use **L3** at empty parent selection while searching. Leaving synthesis discards the search. A changed roster, Monsterpedia or pairing configuration requires a fresh search.

Use **Previous** and **Next** below a paged list. Drag a window edge to fit more rows. The details pane scrolls separately. Selecting another row on the same page keeps the list in place. Closing the guide restores your selection and scroll position.

The three Monsterpedia lists share one compact row layout. The second line shows progress or family information. A larger portrait stays in the detail header. The footer keeps the pair preview, plan tree, goal action and scan in the same order even when an action is unavailable. In Monster builds, switch between a slot, a team and a member without losing the detail tabs. In Talents, the copy editor sits below the main actions.

If a scan finds no pairs, the **Pairs** tab shows why. **Eligible parents** counts monsters that passed the filters. **Build & dex reserves** covers the entire roster, including monsters still in training. The report shows the overlap, reasons for unpaired parents and any blocked goals. Adjust your filters or add missing ingredients, then choose **Search again**.

**Previous scan reused** means that the current roster, goals and rules match one of up to three recent previews for this ranch. Switching back to an earlier setting can reopen its plan with a fresh selection. A change to a tree lock can reuse the route while recalculating the reservations and remaining pairs. Changes to parents, talent stock or Monsterpedia entries trigger fresh checks. Review and confirm the pairs as usual.

The **Last batch** button (default **F5**) opens the [recovery review](#last-batch-f5). Opening it never starts synthesis.

## Gamepad controls

Close Mod Hub before opening Synthesis Assist. If you open Mod Hub over an existing preview, the assistant yields control. Close the Hub and release the buttons and sticks before continuing. If the parent screen changed, open a fresh preview. Error notices close after about 12 seconds. Press **F8** to dismiss them sooner.

After a successful batch, the assistant waits for empty parent selection and returns to the **F6** menu with your results. Choose **Pairing rules** to adjust your settings or **Search again** for a new preview. The previous selection is cleared. Press **F8** during the transition to stay in the game. If the parent screen stays unavailable for 12 seconds, reopen the menu with **F6**.

Gamepad controls are on by default. To change the setting, open **F4 → Mod Hub → Synthesis Assist → Settings → Gamepad controls**. The assistant uses XInput button names. Physical controller input and Steam Deck keyboard behavior have not yet been verified in game.

| Control | Action |
| --- | --- |
| **L3** | Center both sticks, then hold L3 alone for one full second. In the field, this shows or hides the task list and saves the setting. Use the keyboard shortcut (default **F6**) to open plans. With both parent slots empty, the hold starts a search. Release and tap L3 again to cancel a running search. A hold triggers only once. |
| **LB / RB** | Switch main tabs. |
| **LT / RT** | Switch subtabs within the current tab. |
| **D-pad / left stick** | Move the selection. Press **A** on a number to edit it, then left or right to change it by 1. Press **A** or **B** to finish editing. Where available, select **-10** or **+10** for larger changes. |
| **Right stick** | Scroll the details pane. |
| **A** | Activate the highlighted control or enter text in the search box. |
| **B** | Go back. During synthesis, request a stop for the remaining pairs. The assistant still checks a pair already submitted. |
| **X** | Include or exclude the highlighted pair. In **Monster builds**, use the action beside the highlighted slot, species, talent or build requirement. |
| **Y** | Show or hide a tip for the highlighted control or talent. |
| **Menu** | Open the [batch review](#batch-review) for selected pairs without spending points or consuming parents. |
| **View** | Open the guide. |

**To start synthesis**, check the totals, move the selection to **Confirm and start synthesis**, then press **A** separately. Holding **A** does not repeat the confirmation. Completed syntheses and points already spent remain in effect if you stop the batch.

**On Steam Deck**, highlight the search box and press **A**. If the on-screen keyboard does not appear, press **Steam+X**. After typing, return to the assistant with **B** and choose **Search**. When switching back from the mouse or reconnecting the controller, the first **A** or **X** press reveals the highlighted control.

## Hover tips

Pause the pointer over a control or talent for about half a second. Move away or click to dismiss the tip. The translucent panel ignores clicks. To switch it off, open **F4 → Mod Hub → Synthesis Assist → Settings → Hover tips**. This switch controls mouse hover tips. You can still request a tip with **Y**. The setting starts on and survives language changes and restarts.

Talent tips use the current search or roster snapshot. They can show mastery SP, owned copies, reserves, direct upgrades and a fusion example when available. A recipe describes a possible route. Check the pair details to see which talents the offspring will actually inherit.

## Choose a plan

Open **Pairing rules → Parent filters** to check which monsters can breed. These defaults apply on first use. Updating preserves your saved filters and protection settings.

| Setting | First use | How it affects the search |
| --- | --- | --- |
| Minimum parent level | **30** | Choose a level from 10 to 100. Both parents must reach it, including parents on X routes. |
| Max plus value | **+50** | Set the highest enhancement allowed for either parent, from +0 to +99. At +99 you can also check **Allow +100 synthesis**. |
| Max SP difference | **100** | The two parents' SP totals can differ by at most 100. Each total includes spent and unspent SP. |
| Exactly two talent trees | **Off** | Parents with one, two or three trees can participate. |
| Protect favourites, Protect party and reserves | **On** | Each switch independently excludes the corresponding monsters. |

**Auto backup before synthesis** also starts on. Check it in Mod Hub before confirming a batch.

Under **F4 → Synthesis Assist → Batch synthesis**, both speed options start on. Choose the speed before confirming the batch.

| Faster batch synthesis | 5× game speed during batches | Behavior |
| --- | --- | --- |
| On | On | Checks menus more often and requests 5× offline game speed during execution. |
| On | Off | Checks menus more often and briefly speeds up supported fades after a scene skip. |
| Off | Either | Uses the original timing. |

The **5×** indicator appears when the mod has applied the speed change. Reviewing pairs, making a backup and exploring the field keep their usual speed. The mod leaves existing custom speeds alone. It releases the game clock on completion, **F8**, a manual prompt, a map change, an error or a pair taking eight seconds. A slow pair still has to pass the normal verification. Turning off either speed option during a batch also releases the clock. It can be armed again on the next confirmation.

Keep the game running. **F8** stops future pairs and lets an already submitted pair finish verification. Loading, menu checks and offspring verification can take real time even at 5×.

- Green means protection is on and grey means it is off. When a controller highlights a switch, read its **On** or **Off** label.
- Lowering **Max plus value** below +99 clears and disables **Allow +100 synthesis**. Returning to +99 makes it available to check again. To use +100 parents only for selected [Monsterpedia goals](#monsterpedia-goals), enable the exception in **Monster settings**.
- Open **Pairs → Eligible parents → Details**. If the minimum is 40, the first count includes everyone at level 40 or higher, including protected monsters. Each excluded parent appears under the first rule it failed. The SP gap applies to a pair, so it never lowers the eligible parent count.
- In paddock cleanup, the report shows how many parents the plan uses and why the others were left out. Each unused parent counts once. Possible reasons include a future recipe, the SP gap, no suitable result, a partner already committed, a loss of endgame talents or a batch constraint. These counts describe the original plan before manual exclusions.
- Many combinations can involve the same parent. Four offers that all need one monster can produce only one pair. The planner also checks the whole batch against reserves. The pair counter shows selected pairs out of planned pairs. It does not claim a maximum.
- After inheritance checks, cleanup tries to free occupied partners by rearranging up to three existing pairs at a time. Each successful attempt at this stage adds one pair. The assistant checks the whole batch again and keeps planned monster routes and held ingredients in place. Search limits can leave other combinations unexplored. Resuming a batch and targeting a specific talent keep their original scope.
- The top row in **Pairing rules → Synthesis priorities** has three fixed switches. **1. Monsterpedia** allocates parents first, starting with selected, unregistered X entries. **2. Builds** uses the remaining parents in Cleanup. **3. Talents** checks minimum copy counts across the batch. Review exceptions before confirming, especially when a selected X route uses ordinary reserves.
- The first two switches also appear in **Monsters → Monster settings**. Pausing a route saves its goals and releases its materials. Completed monsters and explicit parent locks stay protected. The third switch mirrors **Reserves → Talents** and remembers individual minimums. Run a new search after changing switches.
- Open **Reserves → Build & dex reserves** to see all route materials. A shared parent appears once in the total. Filter by source to open the corresponding Monsterpedia goal or build slot.
- Under the switches, select an ordinary criterion and move it up or down. Restoring the order affects these five criteria only. The default order is **New species → Enhancement → Offspring variety → Talent matching → Offspring rank**. Each new Monsterpedia entry counts once for the batch, even if several pairs produce it. Older custom orders keep their relative order. Enhancement starts just ahead of whichever came first, variety or talent matching.
- **Pairs** shows the number of distinct new entries in the current selection. The first selected pair for each new species carries a **New entry** label. A species you previously recruited still counts as registered if you no longer own it. **Eligible parents → Details** compares the original plan with the distinct candidates found during the scan. Candidates can compete for the same parents or inheritance slots.
- With **New species** first, cleanup also tries exchanges of up to five pairs to find additional entries at the same pair count. It can use different parents for the same monster goal. Each exchange must keep every planned discovery and route result, preserve required ancestry and held ingredients, and pass the full inheritance and reserve checks. The search has a work limit and can miss some combinations.
- **Enhancement** compares how much existing enhancement the batch would lose, then how much of the level bonus would exceed the offspring's rank cap. When there is a risk of overflow, this step compares plans at equal pair count so that simply dropping pairs cannot bypass the cost. If both options fit, the next criterion decides. Move Enhancement above New species to protect enhancement ahead of new entries. Explicit monster goals and parent protections still apply.
- The preview heading shows the predicted plus value. A warning in the details shows any drop from the higher parent's value or any unused bonus. For example, two level 10 parents at +99 and +0 can produce an X at +100. A D would be capped at +20 and lose 79 existing points. A higher priority can still favor that D, so review the warning before confirming.
- In the general paddock plan, **Offspring variety** first compares distinct species, then the number of pairs, then how evenly the offspring are spread. **Talent matching** compares endgame trees, coverage, fusions and evolutions before pair count, then progress toward future upgrades. **Offspring rank** compares the best ranks first, followed by pair count. The first criterion in your order that compares pair count settles that tie. With a specific talent goal, the planner first tries to fill the requested number of copies, then applies your ordering to competing plans.
- Valid filters and priorities save automatically. Look for **Autosaved**. Choose **Search again** or press **F6** to recalculate. A changed rule invalidates the old preview. **Back**, **F8** and **B** return to the preview and keep the original scope when reviewing an interrupted batch. A new calculation never starts synthesis.
- Press **F3** for pairing rules, **PgUp/PgDn** to select a priority, **Insert/End** to move it and **Home** to restore the default. You can enter an exact number or change a filter in steps of ten. If a value fails validation, correct it or choose **Close** and confirm discarding the unsaved change.

- A reserved talent can move to the offspring. Two parents with different reserved talents may pass on both. If both carry the same talent, a single offspring can return only one copy. The assistant checks how many copies would remain across the whole batch. It can defer an optional upgrade to make room for protected talents and try other partners if inheritance would break a reserve. An explicit talent target still has to be met.
- Small candidate groups can be searched exhaustively. Larger rosters use weighted matching and local improvements, so the results are not guaranteed to be globally optimal.

### How the plus value is estimated

Use the higher parent plus value and add a bonus from the sum of the two displayed levels. For totals of 20–99 the bonus is one less than the number of complete tens. At 100–200 it is twice the number of complete twenties. The [rank and level tables](https://game8.jp/dqm4/832999) give the following caps.

| Offspring rank | G | F | E | D | C | B | A | S | X |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Maximum enhancement | +3 | +5 | +10 | +20 | +35 | +50 | +70 | +85 | +100 |

## Talents

Click a talent row in the offspring preview to see the SP thresholds for abilities, traits and stat gains. The report includes effect descriptions and running stat totals where available. You can also select a talent under **Talents** and choose **View talent details**. Press **F8** to return to your previous selection. Opening the report spends no SP.

Use **Talent goal** to choose what to produce, **Reserves** to protect a minimum number of copies, and **Locked parents** to keep specific individuals for a talent goal. The separate [plan tree](#plan-tree) protects ingredients for a monster goal.

After pairing the main batch, smart cleanup checks unused parents for extra enhancement pairs. A parent carrying reserved talents can pair with a free partner if all protected copies fit in the offspring's three slots. This extra pass requires an enhancement gain and leaves existing route and talent protections in place. Only X rank can reach +100.

Level 100 parents can still take part. Smart cleanup also checks unused parents at level 100 or their rank's enhancement limit for a stronger offspring. The normal protection settings, valid offspring offers and talent limits still apply.

1. Open **Talents → Talent goal**. Choose **Cleanup + reserves** for general breeding. This plan assigns parents to selected Monsterpedia routes first, then to monster builds. It pairs the remaining parents under your filters and talent minimums. A minimum protects copies already in stock. To produce more copies of a particular talent, select it as the goal and set the total number of copies you want. This dedicated talent search pauses work on new builds.
2. After a targeted search, open **Breeding steps** or press **F2** from the preview. **This batch** lists planned results. **Already owned** shows existing copies. **Ingredients and gaps** and **Next step** explain what you still need. Sections appear when there is information to show.
3. If the route identifies parents to save for later, choose **Reserve these materials**. Cleanup and other goals will skip those individuals. Open **Reserves → Locked parents** to inspect the names and individual IDs for each goal. Choose **Release materials**, check the goal and confirm to remove its locks. Other protections still apply.

**After changing saves**, check **Reserves → Locked parents** before starting another batch. Verify each name and individual ID against the current paddock. If the game does not supply a save identifier, the assistant uses surviving monsters to match a lock to the roster. Reserve the materials again if a lock is missing.

Use **Reserves → Talents** to set minimums across the roster. The count includes party members and protected +100 monsters. The 48 talents in 18 linear upgrade lines share a count and a minimum within each line. Select the highest tier to see how many copies you have at each stage. Two different tiers on one monster count as two copies. Talents that need two ingredients keep their own minimums.

A line uses the largest suggested minimum among its tiers. For ordinary team talents, the suggestion is twice the combined team count, with a floor of four. For example, four co-op slots use MP Booster III, so the whole MP Booster line has a suggested minimum of eight copies.

| Talent | PvE | PvP | Co-op | Suggested minimum |
| --- | ---: | ---: | ---: | ---: |
| MP Booster I–IV combined | 0 | 0 | 4 | 8 |
| Attack Booster I–IV combined | 5 | 1 | 4 | 20 |
| Wisdom Booster I–IV combined | 6 | 1 | 0 | 14 |
| Supreme Healer | 3 | 1 | 1 | 10 |
| Agility Booster I–IV combined | 2 | 3 | 0 | 10 |
| Mega Mage (rare co-op fusion) | 1 | 0 | 1 | 50 |
| Smarty-Pants | 4 | 0 | 2 | 12 |
| Berserker | 4 | 1 | 0 | 10 |
| Strong Speller | 0 | 0 | 2 | 4 |
| Fluffy | 0 | 0 | 3 | 6 |
| Mortamor | 0 | 2 | 0 | 4 |

Tiers I and II of all six stat boosters count toward their line as soon as you acquire them. The goal page still tracks the exact tier you select. A minimum protects copies you have and cannot restore a lost talent.

The team recommendations cover 68 named talents. Separate teams add their requirements together. When variants share a team, each talent uses its highest count across those variants. The table shows selected examples. Adjust these training targets to suit your party.

- **PvE** includes postgame fighters, casters and healers, a separate [four-monster scouting party](https://game8.jp/dqm4/850724) and [metal hunters](https://gamewith.jp/monsters4/563457).
- **PvP** covers [ranked lineups](https://gamewith.jp/monsters4/563309) for physical damage, speed, double cover, counterattacks and endurance, plus an alternate caster.
- **Co-op** includes [daily MP builds](https://gamewith.jp/monsters4/594675), [longer fights](https://game8.jp/dqm4/851704), [event specialists](https://game8.jp/dqm4/852340), [light-resistant bosses](https://game8.jp/dqm4/852742) and [S-class co-op](https://gamewith.jp/monsters4/592170). Changing the two support talents does not add four more MP users.

The defaults also keep fallback options such as Heretic. Talents innate to a single playable species and evolution or fusion results, including intermediates, have a minimum of at least two.

All 15 [rare egg talents and related fusions](https://game8.jp/dqm4/851730) default to **50 copies each**. Their active minimums apply to ordinary pairing and Monsterpedia routes, including the first X registration. [Monster builds](#monster-builds) can use the last reserved copy. Check F9 for losses. If you own fewer than the minimum, the assistant protects the copies you have. It gives them inheritance slots first. If four different protected talents need three slots, or both parents would have to pass on the same talent twice, the assistant looks for another pair or skips that step.

| Source | Talents |
| --- | --- |
| Rare guards | Sparkling Warder, Hard Warder, Holy Warder |
| Co-op egg ingredients | Minor Mage, Dark Soldier, Wise Dragon, Wind Dancer |
| Intermediate fusions | Muddlemage, Shadow Knight, Rising Dragon, Shiny Dancer |
| Final fusions | Mega Mage, Swordmaster, Dominator, Heavenly Hoofer |

Ordinary pairing protects the combined count across a line. For example, with eight MP Boosters and a minimum of eight, a child can inherit IV in place of III. If the parents supply two copies and there is no surplus, the child needs two distinct tiers to keep both copies. The batch review shows the actual tiers gained and lost. A selected X route can spend ordinary reserves until the entry is registered.

Once monster goals are allocated, cleanup prefers offspring with three talents. It pairs two parents with two talents first, then one with two and one with three, then two with three. An enhancement can use spare endgame talent copies above an active minimum. For example, when each of two parents has one unique talent and one spare endgame talent, three slots can preserve both unique talents and one of the spares. The preview shows which talent loses a copy. A talent reserved for a later evolution also shows the intended result in the parent report.

Each pair can return at most one copy of a given talent. If both parents have it and their offspring inherits it, the pair still costs one copy. A gain from a different pair cannot cover that loss during the same batch. The assistant rechecks these limits when you resume. Larger minimums can leave fewer pairs available.

Manual values, including zero, take precedence. If you edited several tiers in an older version, the highest manual setting applies to the line. Saving a new minimum or restoring the suggestion clears the individual overrides for that line. You can restore a suggested minimum from the same details panel. **Pause reserves** suspends these minimums while keeping your values. **Locked parents** protects specific monsters for a goal.

## Monsters

To keep a particular individual, mark it as a favourite and leave **Protect favourites** on. **Protect party and reserves** covers all four active and four reserve slots. These protections also apply to Monsterpedia routes.

Use **Previous** and **Next** to browse pairs, monsters and talents. Page controls appear only when needed. The details pane scrolls independently. In **Monsterpedia goals**, choose a rank to isolate it, then select additional ranks. **All ranks** restores every rank. Counts follow your name filter and the current list. **Reset filters** clears both filters. Battle-only forms are excluded.

In **Talents**, combine a name and a minimum mastery cost of **100**, **150** or **200 SP** with **Owned**, **Missing** or **Fusion**. The goal page checks the exact talent. On the reserves page, **In stock** includes its earlier upgrade stages. **Fusion** looks for two distinct ingredients. These filters change what you see, leaving your plan intact.

### Monster builds

The **Monsters** strip runs from **Monsterpedia goals** to **Monster builds**, **Completed** and **Monster settings**. Each takes one quarter of the strip. Narrow windows use shorter labels where needed. Hover or press Y on a shortened tab for its full name. The item list highlights the tab you opened it from.

Open **Monsters → Monster builds**. **All** shows your four build slots followed by 22 editable presets. Choose **Co-op** (7), **PvE** (8) or **PvP** (7) to compare teams for one mode. Search by team, monster, talent, accessory, accessory trait or tactic. **Clear** restores all slots and teams.

**New teams in 3.0.8** · [Twin Sorcerers](https://gamewith.jp/monsters4/563309) swaps the two slimes' Intellect trees for Sorcerer. The original [Magic Burst team](https://gamewith.jp/monsters4/594675) remains available. Try [Bjørn](https://gamewith.jp/monsters4/592170) for S-rank co-op, target [Estark's weakness to explosions](https://gamewith.jp/monsters4/591902) in PvE, or use [Mind's Eye](https://ggene.site/dqm4/dqm4-rankma-bannou/) against PvP cover. The recommended personality maximizes the selected stat. It can differ from a guide's auto-battle preference. Updating the presets leaves saved slots and favorites intact.

**Mages** includes three Magic Burst teams for co-op, the Estark lineup, [arena ice and dark](https://gamewith.jp/monsters4/592142), [earth spell barrage](https://gamewith.jp/monsters4/591473) and [ice and retaliation](https://ggene.site/dqm4/dqm4-online-renshou/). Choose Magic Burst for a short co-op fight. For sustained spell damage, start with the arena team or try the earth team in longer fights. Size L unlocks the earth caster's extra actions.

- Select a team for **How to play**, each member's role, recommended talents and **Build requirements**. **Adapted** marks a lineup where the mod fills in members or talents around the guide's recommendations. Rotating bosses are listed even when their event is inactive.
- Select a recommended talent to check its unlocks before replacing your slots. Going back restores your place.
- Select a filled slot to see remaining syntheses, lineage, enhancement and training progress. Choose any talent to see its unlocks by SP. **Plan tree**, **Edit target** and **Stats & traits** stay at the bottom while you scroll. **Duplicate** and **Remove build** are at the end of the scrollable content. **Why this monster** appears when the build and size identify one recommended role.
- You can save a build for an uncollected monster at any rank. Preview checks synthesis routes without changing your four Monsterpedia goals. A missing copy of a previously collected species may be recruited again. When an event gift has no copy or direct offer, the slot waits for the gift. Other builds can proceed.
- **Star team** adds a preset to **Favorites**. **Unstar** removes it. Favorites persist separately in `SynthesisAssist-settings.favorites` beside the preferences files. They do not reserve ingredients or change the current plan.
- Choose **JP guide** or click the address below the members to open the article in your default browser. On a controller, press right on a team to reach its actions. Browsing the list works offline. Some links lead to the main monster's build or a section of a longer guide.
- With a gamepad, press right from the team list to focus **Apply team**, then right again to reach the star and guide buttons. Move left to return to the list.
- Hold a recommended portrait and drag it to a numbered tile above the list or onto a build row. Release over the highlighted slot to replace its plan. Drag a saved slot from the tile or the monster name to swap two plans or move a plan to a free slot. Release outside the slots to cancel. Dragging never starts synthesis.
- To rearrange saved builds with a controller or without dragging, select a saved slot and scroll to the end of **Overview**. Choose **Move to** for an empty slot or **Swap** for an occupied one. The current slot is disabled. This changes your plans immediately and leaves your monsters untouched.
- Select a team name for tactics. Click a portrait or a member name to inspect that monster. With a gamepad, press left on a team to focus portraits and accept to inspect. **Back to team** returns to tactics without changing your slots.
- **Overview** shows the remaining syntheses, next task, primary stat, six base caps and innate traits. After a scan, you can also check a recommendation’s **Plan tree** before replacing a slot. **Lineage & growth** shows the target ancestry and the available individual comparison. **Talents & gear** explains the role, moves and recommended accessory. Saved builds and recommended members share these tabs.
- Drag a portrait onto a numbered slot or build row. A floating portrait follows the pointer. **#3** means release to place it in slot 3, **1–4** means the whole team, and **×** cancels. To swap two builds, drag one onto the other. The gold marker shows the drop target. The teal selection returns when you cancel.
- Use **Add to** or **Replace** with a slot number to save that single member immediately. To apply the full team, drag its name to the slot bar or use **Apply team**. Review any existing slots before replacing the team.
- **Apply team** replaces all four slots after a confirmation if any are in use. Both applying a team and dragging a member copy the recommended primary stat and size. You can edit each slot afterward. An S takes one party space and an L takes two. Make actual size changes and set tactics, allowed moves and accessories in the game.

#### Team portrait badges

Each slot in a recommended team needs a separate monster. The same monster can be compared with other teams. Select a portrait to see its status in words. The **Fully trained** count follows green checks. Reading this list never locks a monster or changes a build.

| Upper left | What the last scan found |
| --- | --- |
| Plain portrait | No separate copy for this slot, or the paddock still needs a scan. |
| Blue plus | The species is available. Open the portrait to check which talents are missing. |
| Orange check | All requested talents match. Training is incomplete or some stats still need verification. |
| Green check | Talents, primary lineage, rank enhancement, personality and size all match. The six measured stats at Lv.100 have reached their caps before equipment and talent bonuses. |

The **lower right** checks the accessory on that same monster. A **gold gem** means the recommended crown, both upgrades and both traits match. Trait order does not matter. A **×** means the equipped item differs, **?** means the accessory could not be verified, and a blank corner on a matched monster means it has no accessory. A green check with a gold gem meets both targets. Change gear in the game and press **F6** to refresh.

**Talents & gear** lists the suggested accessory, its stats at ++ and two traits. Magic Burst teams can show an example family bonus. The badge checks the listed example even when a different bonus suits the boss. Gear can break a tie between candidates in the browser. It never controls synthesis, reserves or completed locks.

#### Reducing seed costs

Before confirming a final pair, check the **Lv.100** estimate in the F6 preview. Open **Plan tree** for the offspring's estimated starting stats and the remaining gaps after training. If a parent can improve the result, the preview suggests which individual to train. Train that parent and scan again to compare. An over-budget final pair stays out of the batch until it passes the current setting.

In a narrow window, **Lineage & growth** splits the six stats into two tables. Match the stat names across the tables to compare current and projected values with the caps, gaps and seed counts.

The planner compares eligible pairs with equivalent talent, lineage and enhancement progress. It prefers fewer regular seeds or fruits across all six stats and checks alternative allocations when multiple builds need the same parent. An existing protected build stays out of the breeding pool.

The estimate starts at [one quarter of the parents’ combined unbuffed values](https://game-cap.com/dqm4/plus-value.html) for each stat. The actual birth can be higher. It assumes the target size and personality before training. Changing them later can leave additional gaps. Scan the newborn for its actual values. Missing data never counts as a free upgrade.

#### Stats & traits

The right pane shows six base caps, innate traits, the recommended personality and the lineage target for each team member and saved slot. The highlighted stat is the build's priority. Check the four families before applying a team. Some targets need a different pair of parents. Check the example families and verify the actual offspring offer.

Choose **Stats & traits** to see the detailed comparison. You can also open it from the monster picker, talent editor, Monsterpedia goals and plan trees. Compare up to eight entries from a team, visible rows or a recipe. Repeated species keep their own slot number and training results. **Back** returns to your selection.

The panel shows the base caps for HP, MP, Attack, Defence, Agility and Wisdom, their total and ranks among 580 species. Ties share a rank. Check the trait effects and unlock levels for both sizes, including the extra traits gained at L. Use **Build requirements** for a specific individual's target cap, which depends on size, traits, enhancement, lineage and personality.

**Bred** means the assistant has finished synthesis and protected the build. **Fully trained** also requires the recommended personality and size, level 100 and six capped unbuffed stats. Follow the book and size tasks first. After adjusting them, scan again to check each stat. Even at level 100 a [personality book](https://game8.jp/dqm4/839498) can change the caps. Use [seeds and fruits](https://gamewith.jp/monsters4/575826) for shortfalls. These items cannot repair lineage.

**Level 100 comparison** uses the identified individual in that slot. Read the six lineage scores, current unbuffed values, level 100 estimates, personal caps, gaps and regular seed or fruit counts. Unknown values require another scan. A zero means no items are needed for that stat.

- At level 1, estimates assume unchanged personality and size. Rounding may differ by a point. An A-rank Gem Slime at 400 Wisdom with a cap of 1,362 projects to 1,326 and needs about 12 ordinary seeds.
- At levels 2–99 the current gap can still shrink. The table distinguishes estimates (≈) from measured values. A verified level-one snapshot from this game session takes priority. Otherwise the estimate uses average growth for that rank. Actual curves vary by species and stat. Check again at level 100.
- At level 100 the table uses measured values. **6/6** means the six personal caps are full. After a book or size change, scan again before using seeds. Training never changes a build's completion flag.

See [growth by rank](https://game-cap.com/dqm4/plus-value.html) and [regular seed and fruit values](https://gamewith.jp/monsters4/575826).

#### Create or edit a build

To plan your own team, follow these steps.

1. Open **Monsters → Monster builds**. Choose **New build** beside a free slot or **Edit build** for a saved one. Select a species and one to three different talent trees. The four build slots are separate from your four Monsterpedia goals.
2. In the talent editor, click the **Lineage** button beside the monster's name or use **Build requirements · Lineage** below. Pick one of six primary stats for size S or L. Review its target score, personality, unbuffed cap and four families. Choose **Select** to return to the talent editor, then **Save build**. **Edit lineage** also opens this picker directly from a saved build.
3. To breed a second individual, choose **Duplicate**. The first free slot receives a copy including the primary stat and size. Edit it independently or keep both plans identical. Each monster can fill only one slot.
4. Press **F6** from the slot list for a regular search. Selected Monsterpedia routes get first choice of parents. Builds can run in the same batch with other available parents, followed by ordinary cleanup. To start with only build pairs checked, choose **Preview builds** instead. The assistant schedules at most one pair per build slot per batch, using offspring the game actually offers.
5. In **Pairs**, the **Monster builds** filter changes which rows are visible and keeps the current checkmarks. Press **F9** to review the selection before confirming. Builds respect the minimum parent level and individual protections. Train intermediate offspring to the minimum parent level before using them in the next batch.

**Check online talents before confirming.** A build can spend reserved talents and evolution materials at any step, including the last copy of a co-op reward or its evolution. The planner gives the requested talents first choice of inheritance slots and tries to keep other online talents when space permits. F9 lists online talents that will disappear separately from those with copies left. It counts the entire selection, including replacement copies born in the same batch. Deselect a pair and review again to avoid a loss. Your reserve settings and the protections for X routes and ordinary cleanup stay unchanged.

**Monsterpedia first** means this batch already plans to unlock the same species you requested. The build waits so you can use that offspring. Leave both goals active, press **F6** to include the Monsterpedia pair and review it with **F9**. After synthesis, press **F6** again. The planner checks the offspring’s actual talents and counts it toward a matching slot or plans the next step.

#### Training parents

**Seed budget** in Monster settings applies to the last cross for a build. Choose **Small** (default, one to nine ordinary seeds or fruit in each of at most two stats), **Zero** (all six stats projected to reach their caps) or **Ignore** (no seed limit). Round each stat up separately at three points per item. Earlier settings that explicitly disabled parent training migrate to Ignore. This setting never spends items.

With **Train parents first** enabled, the assistant can also pause intermediate crosses for worthwhile training. Ignore disables these pauses. Low starting stats can prevent a final cross from meeting the budget. The field guide shows the current level and an estimated target for each parent that can help. Training both together can shorten the wait. If the best replacement requires two different parents, the guide lists the ones that need training. After scanning in the field, the open task list updates as soon as the plan is ready and the controls are idle. Press F6 to recalculate from the current stats. A level estimate does not authorize a birth. When comparing training partners, the planner prefers reaching the budget in one generation, then a cross that can reduce the gap over several generations. A fully levelled partner with no improvement should leave a useful training task visible. If neither path helps, choose a stronger partner or change the budget. Lineage and plus progress stay in the build panel. The field guide lists actions such as training and finding missing skills.

For example, a projected cost of 152 seeds with up to 71 saved by training still leaves about 81 for this cross. It does not predict a further saving of 71 for the next one. Check the new offspring after each generation. A plan with no useful training step will not create a level target.

**Optimize stats** plans a new cross using the exact individual shown in the slot. **Confirming the batch consumes that monster**, even if it is a favourite. An approved final build can use its assigned parent above the normal enhancement limit. The partner must pass the normal filters. Only that slot can use the protected parent. Other completed monsters remain locked. Choose **Cancel rebuild** before confirming to keep the original. A retry started in 3.2.5 or earlier reverts to the protected match on upgrade. Select **Optimize stats** again to approve the new plan.

The **Completed** page shows **Rebuilding** and the slot number. Automatic training pauses for that parent. After the game confirms placement, the verified offspring inherits its lock and comparison choice. The offspring stays in the same slot if it needs another generation. Check actual stats again after training.

**Improve in stages** applies only to a rebuild you requested. A cross that meets the seed budget takes priority. When it is out of reach in one generation, the assistant can propose a step with a strictly smaller estimated shortfall while retaining the required lineage and enhancement. It checks the current individual and child at the same target size and personality. Each generation needs a new review. A smaller estimate does not guarantee that further crosses can reach zero.

For example, a projected 152 seeds for the child and a maximum training saving of 71 leave at least 81 for that pair. The assistant recommends training if this could improve on the original, then checks the live values. If the pair cannot help, the guide shows the shortfall and suggests changing parents. Missing stats prompt verification.

**Start fresh** keeps the original locked, excludes it from this slot and rescans for another copy. When an independent pair can meet the target this batch, the slot shows both names. The new scan still respects other reservations and requires confirmation. Cancel before confirming to return to the existing copy.

#### Build requirements

**Completed and protected** means the assistant verified these breeding requirements on the same living individual.

- The species and every requested talent tier match. Earlier tiers can count toward reserves but cannot satisfy a build. Unspecified slots can hold any talents.
- The monster has **the highest planned lineage score** for its species and primary stat. The denominator shows the goal for that combination.
- Enhancement has reached the species' rank cap of G +3, F +5, E +10, D +20, C +35, B +50, A +70, S +85 or X +100.

The recommended size and the personality granting +200 to the primary stat are training goals after breeding. The assistant locks a matched monster immediately and never breeds it again for size, personality, level, stat color or equipment. A yellow stat can be at the current limit even when a better lineage would raise it. Spent SP, talent bonuses and accessories have no bearing on the unbuffed cap.

| Primary stat | Personality | Families that contribute points |
| --- | --- | --- |
| HP | Hardworking | Slime, Dragon, Undead, ??? |
| MP | Passionate | Dragon, Beast, Demon, Undead |
| Attack | Brave | Dragon, Material, Demon, ??? |
| Defence | Competitive | Nature, Beast, Material, Demon |
| Agility | Headstrong | Slime, Nature, Beast, Undead |
| Wisdom | Calm | Slime, Nature, Material, ??? |

Only the last two generations count. Each parent from a listed family contributes two points and each grandparent from one contributes one. Four distinct grandparent families add two bonus points. To reach 10, both parents must belong to eligible families and the grandparents must cover all four, once each. The parents can share a family. **???** is a family name. See [hyperWiki's stat formulas](https://hyperwiki.jp/dqm4/status/) and [GameWith's personality guide](https://gamewith.jp/monsters4/563443) in Japanese.

The target ranges from 7 to 10. A [Magic Burst Roc](https://gamewith.jp/monsters4/594675) can reach 7/7 for MP. Keep the Roc in one branch with a dragon. Pair a beast with an undead monster in the other and keep the beast. The last cross can then earn 2 points from the beast parent, 3 from the eligible grandparents and 2 for four different families. Other species have special recipes for 8, 9 or 10. A recipe is a planning example. Scan for actual offers and check inherited talents before breeding.

For example, the **Field scouting** preset uses size S [Gem Slime](https://gamewith.jp/monsters4/590923) for Wisdom. At +70 and 10/10, its base Wisdom of 1,020 gains 14% from lineage. The game rounds down to 1,162, then adds 200 for Calm, giving an **unbuffed cap of 1,362**. The same monster with 0/10 lineage caps at 1,220. Neither figure includes Wisdom boosters or a crown.

#### Check progress after each batch

**Need talent** means a required talent or one of its ingredients has no available source in the current plan. Check the plan tree or scouting guide for the missing recruit or egg. That slot holds its monster and pauses breeding for species and lineage. Other slots and independent talent upgrades can continue. For example, if an egg talent is missing, you can still prepare Wisdom Boost III and IV from an available lower tier. As usual, review the actual inheritance and the reserved parents before confirming. After obtaining a missing talent, scan again with **F6**. At empty parent selection, you can also hold **L3** for one second. The assistant checks the new roster and resumes the slot once the required sources are available.

Return to **Monster builds** after scanning. **Preparing materials** identifies an intermediate pair. **Waiting for materials** can mean a parent needs training, a species or talent is missing, or another rule blocks the pair. **Talents ready this batch. Verify after birth** means the pair offers the requested talents. Scan again with **F6** to check the actual offspring. If any required data is unavailable, the slot stays at **Verify** and waits for confirmation before marking a favorite.

**Monsters → Monster settings → Check lineage and enhancement** is on by default. Once the species and talents match, the assistant looks for pairs that improve lineage or enhancement while keeping the requested talents. Turning it off pauses this follow-up breeding. The matching monster stays reserved and all completion requirements still apply. A capped monster with incomplete lineage can participate in its own slot's improvement. Normal protection for favorites and party members still applies.

- **Improve lineage** shows the current score and recorded parent and grandparent families. A new birth replaces the oldest generation. Check the predicted score before confirming.
- **Breed again with two eligible parents** means the target's own family cannot contribute to that stat as a parent. Look for two eligible parents with complementary ancestry whose actual offspring list includes the target. A displayed target cap alone does not guarantee a compatible pairing.
- **Personality book** and **Change size** apply to the final individual. See [Use items](#use-items-and-train-a-completed-monster) for automatic and manual options.

The scouting guide includes saved builds even when **Targeted entries** is off. When enabled, it refreshes on return to the field. Press **F6** in the field to refresh it manually. **Scout by family** lists alternatives on one line when any one family will do. Separate lines call for separate recruits. Return to synthesis and scan again to confirm which offspring the game offers. The guide also identifies parents below your minimum level. Registered species can still be needed for duplicate slots. Check **Build & dex reserves** to see which slot or goal holds an individual.

Each saved slot reserves a separate matching monster. Once its talents match, only its own build can use it to improve lineage or enhancement. If that same individual carries a special lineage required by a selected X goal, both uses wait for a substitute. Other available parents still go to X routes first. When several incomplete copies have the same talents, a usable copy with a complementary partner takes priority over a blocked copy or one that cannot complete its lineage this batch.

**Remove one plan.** Choose **Remove** next to **Edit build** on the slot and confirm its number and name. Cancel to keep the plan. Removal releases the plan's ingredients and leaves the monster and its favorite flag intact.

#### Use items and train a completed monster

In **Monsters → Monster builds**, select a saved slot with a confirmed individual and choose **Use items** at the top right. For another monster, open **Completed** or **Add from paddock**, select the individual and use the same button. Manual use does not require adding a lock. Check the ID if you own several copies.

Choose a size seed, personality book, regular or super stat seed, fruit or talent seed. Press **Use one** to consume one from your bag. On a controller, move right from the row and press A. Move left to return to the row. A depleted item stays disabled until you close the list. Return party and standby monsters to the paddock before changing size. If growing to L would overflow a saved formation, adjust the formation first. Review your pairs again after an item changes your roster.

If the menu regains focus during a click, you can still open or leave the item list. If the game misses the activation of **Use one**, the assistant can ask you to confirm the monster and item. The missed click spends nothing. If the stock changed, it refreshes the quantity and waits for a new action.

The item list is read-only until the assistant can verify the field player or the empty parent-selection page. A successful use shows the observed change and checks that the bag lost exactly one item. If verification fails, the page stays open with the reason. Check the monster and bag before reopening it. The assistant never repeats an uncertain use.

**Monster settings** has three independent training switches. All default to on. The assistant checks a verified, favourited build after birth and on an ordinary refresh at empty parent selection or in the field. It uses the target archived with the individual. Switching comparison cards and adding a manual lock never authorize spending. To keep a different personality or size, turn off that adjustment before using an item.

- **Auto-allocate SP on completion** fills requested trees from top to bottom in the saved build. If points run out, a later refresh uses newly earned SP.
- **Auto-adjust size** and **Auto-adjust personality** use a matching item only after a post-story map appears in the current save or its visited maps. Until then you can still use items manually. If a book or size seed is missing, advance the story until the Witherwood item shop offers it. Restock and press F6.
- The assistant never buys items. Stat seeds, fruit and talent seeds are manual. If an operation cannot be verified, check inventory and the monster before trying again.

#### Completed individuals

In **Completed** and **Use item**, F8 opens the build instructions. Returning from the item list restores the selected individual and its search when the result still matches. From a build slot, it also restores the detail tab. The assistant checks the live roster before automatic item use and stops if the save or session changes.

**Monsters → Completed** sits beside **Monster builds**. A verified match for a saved slot goes here as soon as it meets the [breeding requirements](#build-requirements), even before using a personality book. The lock stays on the individual through scans, plan changes and restarts. Training, a book, a size adjustment or seeds can still be needed. A locked monster can only become a parent through its own explicit **Optimize stats** request. Turning off **Protect favourites** alone never authorizes this.

- **Add from paddock** lists unlocked individuals. Search by name, nickname, ID or talent. Check the ID when you own duplicates. **Add and lock** protects that individual, including one raised before this version. Manual protection alone never earns a green build check.
- The assistant also sets the in-game favourite when it can verify the individual on the parent selection screen. An outside-room F6 scan can record the lock immediately. If the favourite is pending, scan again at parent selection. Save your game normally to retain the favourite.
- **Auto match** compares the monster with same-species presets, its recorded build and current plans. The assistant ranks matching talents first, then lineage, personality, size and the primary stat. Use **Prev. build** and **Next build** to switch between roles such as co-op and scouting. The choice stays with this individual until you choose **Auto match**. If you are looking at a different build, a supply reminder for the original build appears separately below the comparison. This never changes your team. The portrait badge updates as you change plans, using the same [colours and gear symbols](#team-portrait-badges) as the team list. **Custom** is the last choice. It keeps the portrait neutral and shows the individual’s own stats and talents. Auto match falls back to Custom if no same-species plan shares a talent. The selected comparison is saved per individual and can be changed again at any time.
- **Remove from completed** requires confirmation. It clears this individual’s completion lock and prevents automatic re-entry. The in-game favourite and any other reservations remain. To restore the lock, add the same ID again. Changing protection invalidates the old preview.
- Keep both local files `SynthesisAssist-settings.completed.0` and `SynthesisAssist-settings.completed.1` with your preferences when moving installations. The game exposes no permanent save identifier here. An identical copy of the individual in a cloned save can share its lock.

**Using favorites as parents consumes them.** With **Protect favorites** off, the F9 review lists affected parents by pair number and side. Starting the batch also accepts the favorite prompt for those specific parents. The assistant verifies their identities and favorite flags again. A change, a different prompt or an unsupported confirmation stops the batch. Slot locks and other protections still apply.

#### How many syntheses remain?

Select a recommended team for a per-member forecast before replacing any saved builds. The four fixed slot shortcuts also show counts while browsing. A saved build uses the latest available paddock snapshot, then **Preview builds** recalculates it with the actual offers. Check the count in the slot or selected Monsterpedia row, just under the name in the details pane, or above the plan tree. The selected pair in the F6 preview also shows its target's estimate. **Excluded** pairs do not advance the checked plan.

- **≈** estimates the number of births, including the current batch. A shared ingredient can serve more than one target. Do not add the four counts together.
- **≥** means a minimum. For example, a new entry might already have all the requested talents. Check after birth to see if another cross is needed.
- **Scan needed** means the current request still needs an F6 search. **To verify** means a reliable count is unavailable. An unknown value never counts as zero.
- **0** means no synthesis remains. You may still need a catch, an event gift, training, a personality book or a size change.

Select **Plan tree** to inspect the species route, talent sources and enhancement. Each partner counts once. The forecast assumes intermediate offspring reach the configured parent level and any additional partners start at +0. Rescan after each batch or after changing DLC availability. The tree separates the current monster's six lineage scores from this batch's prediction and later steps. Check each parent's contribution and the missing grandparent families. A same-family final pair may need extra training to reach the enhancement cap on that birth.

**Track a co-op talent** by saving a build that needs it or choosing **Preview this goal** in Talents. The guide tracks the separate talent goal for this session until a new preview replaces it. Choose **Preview cleanup** to clear that goal. The guide lists missing ingredients from difficulty 3 or event co-op eggs and skips branches you already have. Eggs give random talents. Max out both ingredient trees before each fusion. See the [Japanese co-op guide](https://game8.jp/dqm4/851704) for the Mega Mage recipe.

### Monsterpedia goals

The first time you open **Monsters** or use the **Monsterpedia goals** shortcut under **Talents → Cleanup + reserves**, confirm the spoiler warning to see undiscovered monsters, recipes and teams. Cancel to keep ordinary pairing. An earlier opt-in or an existing team carries over on update.

Under **Monsters → Monster settings**, turn off **Targeted entries** to pause routes and keep selections. Turn off **Show monster details** to pause both targets and builds and restore the warning. With no active targets ordinary pairs can unlock new entries according to your priorities.

**Unselected** lists all missing entries across X, S, A, B, C, D, E, F and G. The catalog includes 580 monsters. You can target the 571 with a first synthesis recipe. Two require scouting and seven are event gifts. Their details show how to obtain them. Choose up to four targets in any combination of ranks. Highlight a monster, then choose **Add goal** or press **X** on a controller. **Selected** shows active targets. Use **Remove goal** to drop one. The three lists remember their own filters and page while you browse. **Filter names** narrows the list. **Scan paddock** (F6) updates the plan without spending any parents. Turn off **Exactly two talent trees** to enable targeting.

**Check talent losses before confirming an X route.** F6 plans the entire route to each selected, unregistered X entry ahead of ordinary talent reserves. This includes intermediate recipes and both branches of a four-grandparent synthesis. A ready pair can proceed while another branch needs training or more ingredients. Ordinary talent reserves alone will no longer prompt you to recruit a spare for these steps.

The 15 rare egg talents and fusions keep their active minimums. For other talents, any step on the route can spend a custom reserve or the last copy. Check the pair and the F9 summary. Uncheck a pair to keep its parents. The exception ends when the X entry is registered or removed from your goals. Your settings stay unchanged. Ordinary cleanup and goals below X still follow talent minimums.

In **Monster settings**, **Ignore enhancement and SP gap for Monsterpedia routes** starts off. Turn it on to waive the parent enhancement cap, +100 protection and the maximum difference in total SP for a selected target and its intermediate ingredients. Cleanup and independent talent pairs keep the normal limits. Minimum level, enabled team and favourite protections and individual locks still apply.

With the option off, the planner checks the enhancement of future parents where it can predict the result. It checks total SP once both parents are in your paddock, so a later scan can reveal a gap after training.

Some recipes need an offspring enhancement that the parents can only reach after training. The scan preview flags these routes before you spend parents on the first intermediate. Check the required level beside the affected step. If a parent is already in your paddock, **Build & dex reserves** shows its individual ID and its current and required levels. Train it and scan again. A pair becomes executable when the game offers that offspring.

**Collected** lists species you have already recruited, including those you later used as parents. These entries are read-only and free their goal slots. Once every eligible species is registered, you can still browse your collection and ordinary synthesis continues.

Each search uses the current roster and the game's offspring offers. The assistant considers alternate recipes and reserves individual ingredients. Select **Monster routes** in the pair preview to see both intermediate and final pairs for selected monster goals. **Ingredient** marks an intermediate offspring and **Goal** marks the target itself. Excluded pairs stay excluded when you confirm.

**Spare held** means the assistant found an equivalent parent to fill the slot before offering the original for cleanup. Check the individual IDs under **Build & dex reserves**.

If an optional talent evolution would crowd out an endgame talent, the planner also tries keeping the original ingredient. Check the inherited trees in the preview before starting the batch.

In the preview, select the reserve count or press **Tab** to see which individuals are kept out of cleanup. You can also open **Reserves → Build & dex reserves**. A monster counts once even when more than one goal needs its species. The parent report shows how many reserved monsters passed your filters. Each row identifies a monster and its build slot or Monsterpedia goal. Search by monster, individual ID or target. Registering or removing a target releases its claim. After training, recruiting or breeding manually, scan again to calculate the current route.

Wanted monsters take precedence even when a specific talent goal is active. The remaining pairs pursue that talent. Highlight a monster to see its recipe and current stock. After searching, the details show missing species and quantities, level requirements, unavailable ingredients and the estimated syntheses left on the chosen route. The unlock notice reflects the pairs you have included. For four-grandparent recipes the assistant remembers the parent species of births it verifies while goals are enabled. The game confirms which offspring the current parents can actually produce.

**Lineage met** identifies a living monster with both required parents in its recorded ancestry. This Monsterpedia recipe check is separate from a build's [stat lineage](#build-requirements). Its portrait and name appear in the goal details and the plan tree. The two grandparents shown behind it are history. You can move on to the other branch. A planned birth gets this label only after the monster joins your roster. If that monster is too young, the planner holds one matching individual for that branch and displays the **Minimum parent level** you set under **Pairing rules**. This setting also applies to X goals. Some recipes require a higher level for the necessary enhancement. Scan again after training. If the carrier leaves your roster, the next scan checks for another match before rebuilding the branch.

For a goal below X, if talent reserves block the final two offspring, check the skill list under **Current progress**. When the default minimums can be reduced safely, **Preview pair** checks just those two parents against the game. For this preview only, default reserves on their talents can drop to one copy. Custom minimums and rare egg talent minimums still apply. Review the losses before confirming. Cancel or press **F6** to search again with your usual settings.

**Breed this batch** lists pairs the game can currently offer. **Planned later steps** shows the route from ingredients to target. When a step needs a parent or more levels, follow the scouting or training tasks and scan again. Check **Route details** for talent conflicts and other restrictions. Independent goals and ordinary pairs can still run.

### Plan tree

1. In **Monsters → Monsterpedia goals**, highlight a goal and choose **Plan tree**. Before the first scan, the tree shows a reference recipe. Add the goal and scan with **F6** at parent selection to see the current plan.
2. Follow each branch from its ingredients through the planned offspring to the goal. Check which parents you already have, which need training and which ingredients you still need to scout. A four-grandparent recipe can include intermediate offspring whose exact species the game will determine later.
3. Selecting an unregistered X goal automatically locks its whole plan tree. Scan with **F6** to assign the available individuals needed at each step. Only their planned crosses can use them. Extra copies remain available under your usual rules. Check **Reserves → Build & dex reserves** for the individuals held back.
4. For a goal below X, choose **Lock tree** or **Unlock tree** and scan again. Removing any goal or unlocking its Monsterpedia entry releases its claim on the next scan. Other protections continue to apply.

Registration clears the goal's scouting and training tasks. After the last selected X entry is registered, the next scan uses your normal talent reserves and parent filters. Other unfinished goals keep their own settings. You can leave targeting enabled. If you load an earlier save, the next scan uses that save's Monsterpedia.

**F5** skips obsolete route pairs. If none of the remaining pairs can be resumed, use **Preview current paddock** to start a fresh search. An older record for a shared goal can also require a fresh scan when the recorded offspring has since been registered.

The lock follows the goal. Each scan assigns ingredients again using the current roster, recipes and rules. A better route or a newly caught monster can change which individuals are held. To protect a particular individual regardless of the route, mark it as a favourite and keep **Protect favourites** enabled.

Without a tree lock, a goal below X holds at most **one individual** if it lacks materials. Other ingredients may still take part in ordinary pairs when the offspring can fill their slot. A route with all its materials keeps the quantities it needs, including parents waiting for training or a rule change.

A proven shortage shows how many starting monsters or copies are missing when the count is known. A search limit means other routes may still exist. Enhancement forecasts assume you train offspring to the level shown. Follow any specific promotion requirement shown for a pair.

A family slot accepts any matching species. **Parent reserves by family** shows how many the recipe needs, how many qualify and how many are actually held. The planner checks the current roster and can share a registration when one goal is an ingredient for another.

The planner uses projected enhancement to check recipe requirements. The Monsterpedia exception changes which parents you may spend. The game's own recipe and pedigree requirements still apply.

When several goals compete for parents, the planner compares alternative routes together. A monster bred on the way to another selected goal can unlock its own entry along the way.

### Scouting guide

After a scan, open **Scouting guide** above the pair list to see what to catch for missing ingredients. Press **F8** to return to the same list and selection. **Route details** explains other obstacles such as training or protected talents. **View goal** on a reserved parent opens its target.

Once you have saved goals on the Monsters tab, you can refresh the list directly after loading a save. In the field, use the keyboard shortcut (**F6** by default) to open plans and refresh tasks.

While you can move, hold **L3** alone for one full second or press **F2** to show or hide the task list. Both change the **Keep scouting guide visible** setting in **F4**. Hiding the list keeps your progress. Opening a menu, refreshing tasks, changing areas or restarting the game keeps the list hidden until you turn it back on.

After a synthesis search, refreshing in the field keeps the checked recipe while the roster still supports it. New recruits, party changes and training update the quantities. New offspring, changed talents or different goals can require a new plan.

The field guide estimates ingredients and training from today's roster, known ancestry and recipes. Goals share the same supply. If a recipe unlocks another selected goal along the way, that registration counts once. The game checks actual pair offers and talent inheritance at synthesis. After a batch the guide reads the new roster when you return to the field. A newborn in a protected standby slot can become usable when you move it to the paddock.

Large searches score a sample of the game's offers in detail, then revisit unused parents for additional safe pairs. A later search can still find matches among remaining adults, especially after registrations or talent counts change. One batch uses each parent at most once.

**F4 → Synthesis Assist → Scouting guide → I have the Mega Mole Hole DLC** is on by default. For a species you have recruited before, the guide shows just its rank and family in the [Mega Mole Hole](https://store.steampowered.com/app/4445100/). A sighting alone does not unlock this option. Turn the setting off to use field locations at every step.

When you cannot scout an ingredient directly, the guide lists lower-tier monsters across the selected recipe, including repeated copies. Each named entry gives one location and any known encounter conditions. **On a new save**, a listed area may still be locked. The assistant checks Monsterpedia registration and your DLC setting but cannot verify access to every map or story event.

The guide shows **up to 100 catches across all selected goals** in one batch. Each copy counts. Required catches come first, suggestions use the remaining space, and training stays visible separately. For example, a plan for 125 catches starts with 100 and shows 25 more in the footer. Finish the listed catches and press **F6** in the field to refresh the next batch. During ordinary play, catching a monster decreases the current count. If you move an assigned parent to the party, the guide checks for a replacement in the paddock. A matching young replacement gets a training task at your minimum level. The guide keeps the complete recipe for future batches.

When a recipe accepts any monster from a family, the list gives the family and any required rank. A named entry needs that species. One recruit can fill one slot. The guide counts exact requirements first, then ranked family slots, then open family slots.

Choose **Scouting guide position** in the same F4 menu to place the list on the upper right or upper left. Named monsters have small portraits when available. The transparent list groups Mega Mole Hole tasks from X to G, then field locations in their original order, followed by training. Completed rows disappear without reordering the remaining groups. Use **PgUp** and **PgDn** to change pages. A new recruit counts once, starting with required catches. A training task clears when that individual reaches the listed level. The list follows you across area changes.

- **Required** means you need another usable parent. Existing team members, favorites and locked parents stay protected under your rules.
- **Party keeps 1 · Scout more × 2** means one copy is protected in the active or standby party and the plan still needs two usable copies. Returning that individual to the paddock reduces the shortage by one if other protections allow it.
- **Suggested** means a spare can help you keep talent copies or other reserved parents. Check the current route again with F6 if your roster changes.
- **Training** gives the level for an existing parent. You can keep that individual.

After closing the party menu, allow about a second in the field for the pinned list to refresh. With team protection enabled, moving a required parent into either party brings back its task if no spare can fill the slot. Swapping active and standby members leaves the count unchanged. This works even after the list has cleared. The guide follows the last scanned recipe. Use **F6** at synthesis to check actual pairs again.

Selected X entries take priority over goals at other ranks until registration. If several X entries need the same parent, the planner favors goals you can unlock this batch. Each available pair can advance a four-grandparent recipe while the other side waits. An offspring with the required ancestry keeps its place while it trains. Check **Monster routes** in the preview and review any reserved talents that a step will spend before confirming with **F9**.

If two goals share a monster, the guide counts its planned birth once. For example, a monster waiting for training can unlock its entry and then serve as a parent in another recipe. You still need a second copy if two separate recipes both consume it. If the goal shows **Talent reserves · 5 / 3**, the parents need five inheritance slots and the offspring has three. Check the listed talents before training or scouting a spare. A replacement with the same talent conflict will also pause the pair.

When one goal is an ingredient for another, a checked pair can advance both. A route waiting for training contributes no pairs to the current batch. The guide counts a planned offspring only once, and the game must confirm its birth before another pair can use it.

The scan checks later generations for shortages and talent conflicts it can already predict. Return to standard synthesis and scan with **F6** after recruiting and between generations. New offspring, inherited talents and the game's available pairs can change what you still need.

Rescan after recruiting, breeding, training or favouriting a monster yourself. The assistant checks the old route against your current paddock and compares it with newly available routes. A better plan takes over. An equally good route keeps its previous pairing when those parents are still available. Review the new preview before starting the batch.

When two targets need the same scarce parent, the assistant checks what each choice leaves for the next batch. It favours plans that can finish more targets. With the same coverage, it switches only if it can account for every target within two batches, bring one forward and keep all the others on schedule. The game confirms the next generation when you rescan.

For a missing four-grandparent ingredient, the supply list accounts for eligible ancestors you already have, including known pedigrees. The list is a recipe estimate. Check **Build & dex reserves** for individuals kept out of ordinary pairs. The game checks each proposed offspring when its parents become available.

The first search after starting the game builds an in-memory index. Reopening synthesis checks the live roster again. After map travel, a completed plan can be reused only if the game instance, save session, individual identities, planning data and settings still match. The log shows `index=hit` on an ordinary repeat and `index=travel-hit` after a verified map transition. Selection edits and confirmation never carry over. Switching saves, changing language or losing identity information requires fresh checks. Within the same room, changes to individual parents can still reuse offspring options for unaffected pairs. If the detailed offspring card cannot load, a text view keeps the parents, talents and SP available.

Open **Eligible parents** to see why each unpaired two-talent parent was left out of the original plan. Each talent shows copies owned / reserved. The report also appears when a search finds no pairs. Two talents alone never disqualify a parent.

The search limits recipe alternatives and inheritance retries. On an unfinished goal, its route details identify the ingredient branch or the scan that stopped early. A route may still exist. In smart cleanup with more than 240 eligible parents, the assistant checks all eligible pair results for monster goals before it selects a smaller set of partners for detailed cleanup scoring. The parent details show how many pairs made that shortlist. All proposed pairs still have to pass inheritance and reserve checks.

Train the offspring to the required level, then search again to plan the next batch. After recruiting an ingredient, spending one elsewhere or unlocking a target manually, search again to use the current roster and Monsterpedia.

## Batch review

1. Review the pairs. The list fits the available height and shows parent names when space allows. The preview shows parents, offspring, planned point investment, and selected talents. A pair you exclude stays out when you use **Select evolutions** or **Select endgame gains** or cycle them with **End**. Use **Include** on that pair or **Select all** to restore exclusions. A new search starts a fresh selection.
2. Press **F9** or **Menu**, or choose **Review selected pairs**. This step only opens the review. Check offspring quantities by species and talent changes in **+** and **−** columns. Both columns stay visible even when one side is empty. Each talent row shows the net change and the projected total across your roster, including protected and unpaired monsters. For example, if you start with seven copies, gain four and lose five, the row shows **−1** and **6 left**. **0 left** means the batch would use your last copy.
3. Select a talent to see each contributing pair, the reason for its change, and the offspring's other talents. Below the pairs, **Talent preview** lists every SP threshold and its effect. Use the **Talent preview** button to jump there. **Back to totals** keeps your selection, SP filter and scroll position. Excluding a pair updates the totals for the pairs still selected. Choose a minimum of **100**, **150** or **200 SP** to show only trees that cost at least that much to master. The filter leaves the batch unchanged. Warnings about spending reserved talents stay visible with every SP filter.
4. Choose **Confirm and start synthesis** when ready. Synthesis consumes the listed parents. The assistant rechecks the roster and records progress between pairs.

Drag an edge or corner to resize the assistant. Its pages and confirmation dialogs share one window size and position, which are remembered when you reopen it. During a run, **F8** or **B** requests a stop for the remaining pairs. The completion notice can also be dismissed with **F8**.

To run one pair, leave only that pair selected. Check the count, inheritance and SP in the recalculated review before you confirm.

If the game automatically adds the newborn to an empty party or reserve slot, the assistant checks its identity and all eight slots before continuing. An unexpected replacement, a mismatched newborn or an unverified placement stops the batch. Keep party protection enabled to exclude team members from the parent pool.

## Last batch (F5)

Return to standard parent selection and press **F5** or choose **Last batch**. Check the counts before continuing.

If the original monsters or save no longer match, the assistant explains which checks failed. Press **F6** or choose **Preview current paddock** to see a new plan. Previewing keeps the old list. Confirming a new batch replaces it. You can also close the assistant and load the original save.

While reviewing remaining pairs, **F6** keeps the search within the original list, even after you visit the monster catalogue or change a rule. Close the assistant and reopen it with **F6** to search the entire paddock again.

| Status | Meaning |
| --- | --- |
| **Completed** | The assistant verified these births. |
| **Can resume** | These unfinished pairs are available for review. |
| **Skipped** | Current filters or protections exclude these parents. |
| **Needs verification** | The previous point allocation or birth could not be verified. Check the paddock before proceeding. These pairs stay out of the retry. |

Choose **Review remaining pairs** or press **F6** on this screen to recalculate eligible original pairs using the current paddock. If the list contains multiple goals, the assistant uses **Cleanup + reserves** for those pairs. Check the new preview and confirm the batch again to start. **Discard previous list** clears the recovery list after confirmation. Completed syntheses remain in your save.

## Save backup and batch history

Open **F4 → Mod Hub → Synthesis Assist → Batch synthesis → Auto backup before synthesis**. The switch defaults to **On** if you have no saved choice. Updates keep your previous choice. Changing it during review returns you to the preview so you can check the new setting before confirming again. A batch already running keeps its original setting.

With backup on, confirming a batch, including a one-pair batch or a resumed batch, creates `%LOCALAPPDATA%\DQM4-SynthesisAssist\Backup\latest.zip`. The archive contains the current Steam profile's save slots and system save as last written to disk. Save in the game first if you want the backup to include your latest play. After the new backup passes verification it replaces the previous one. A backup failure stops the batch before points or parents are spent. When a revised plan appears, confirm it while it is visible. Leaving that review clears its confirmation.

With backup off, the assistant skips the save files entirely and leaves any existing archive in place. The previous archive may belong to an earlier batch. Review, parent protections, **F5** history and recovery checks remain active.

In both modes, each confirmed batch creates a separate file under `Backup\History`. It records planned parents, talents and points, then appends progress as the game confirms each birth. The archive's `batch.tsv` identifies the corresponding history file.

### Restore a save

Keep a separate copy of `latest.zip` if you want to keep that backup beyond the next batch. Restoring it returns the profile's save slots and system data to the time of the backup.

1. Exit the game. If you use Steam Cloud, let it finish syncing, then temporarily disable it for this game.
2. Paste `%LOCALAPPDATA%\DQM4-SynthesisAssist\Backup` into File Explorer. Extract `latest.zip` to a temporary folder and open `Steam` inside it. Note the numbered profile folder.
3. Paste `%LOCALAPPDATA%\SquareEnix\DRAGON QUEST MONSTERS ４\Steam` into File Explorer. The `４` is full-width. Copy the matching numbered folder somewhere safe outside this directory to preserve your current saves.
4. Copy all `.sav` files from the extracted profile into the matching live profile, including `system.sav` and all save slots. Keep the subfolder structure and replace matching files. Leave `batch.tsv` in the temporary folder.
5. Start the game and check your progress. Once it looks right, quit and re-enable Steam Cloud if you use it. If Steam asks which copy to keep, choose the restored local files.

## Language

Open **F4 → Mod Hub → Synthesis Assist → Settings → Language**. The default, **Auto (game)**, follows the game's text language once the game has loaded. Selecting any of the nine languages fixes the assistant to that language across restarts and changes to the game language. Select **Auto (game)** again to resume following the game. Other mods keep their own preferences.

When upgrading, an old setting with matching game and assistant languages becomes **Auto (game)**. A different assistant language or a saved single language code stays selected.

The assistant uses bundled translations for its menus, talents, species names, help topics, team strategies and acquisition notes. Source links open the original sites. A language change during synthesis waits until the batch finishes. If a preview closes after a language change, reopen it with the search key (F6 by default) and review the pairs again.
