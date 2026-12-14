# Synthesis Assist

**1.2.4 build 047.** Once you're familiar with standard synthesis, check the [required game settings](#required-game-settings) and try one pair first.

Save manually before each batch. Confirming synthesis consumes the selected parents and spends the listed SP, so check the preview and [batch totals](#batch-review) first. [How to restore a save](#restore-a-save)

Open standard synthesis and leave both parent slots empty. Press **F6** or click and release both sticks together (**L3+R3**) to search. The preview opens automatically when results are ready and both slots are empty. Searching and previewing spend no points or parents.

If a pair cannot pass on a protected talent, the assistant can try another route. During route planning the display shows the pass and the total number of checks across passes. The number of possible alternatives is unknown. Press **F8** or **L3+R3** to cancel the search.

Use the arrow beside **Select all** for the evolution and endgame selection actions. The category tabs change only the visible list. **Parents & SP** shows both parents, spending and inheritance sources. In the selected goal view, use the magnifier to open the full catalogue. Compact windows keep the expanded controls.

The glass preview shows the two parents under each offspring. Click the check mark to include or exclude a pair. Select the row to inspect its inherited talents and SP. Open the parent breakdown to see how the planned spending splits between the parents. **Dark** and **Light** switch the cards for this game session.

In the route diagram, solid lines show this batch and dashed lines show later steps. A lock identifies a parent reserved for a goal. Scroll down for the full recipe. If a portrait or blur effect is unavailable, the labels and controls still work.

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once for all three mods. Its full download includes UE4SS. If you already have a compatible UE4SS installation, choose the ModOnly download.
2. In Steam, choose **Manage → Browse local files** for the game. Extract `Synthesis-Assist-1.2.4.zip` here, alongside the existing `DragonQuestMonsters4` folder.
3. Check that `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/SynthesisAssist/Scripts/main.lua` exists. Start the game and press **F4** outside battle to check that **Synthesis Assist** appears in Mod Hub.

### Update or remove

Close the game first. To update, extract the new ZIP into the same Steam directory and replace matching files. Keep your Mod Hub settings. If you disabled loading by removing `enabled.txt`, skip that file when updating and keep any existing SynthesisAssist entry in `mods.txt` set to 0.

To remove this mod, move only `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/SynthesisAssist` outside the game directory. Leave Mod Hub, its settings, UE4SS and other mods in place. Keep the backup and batch history under `%LOCALAPPDATA%\DQM4-SynthesisAssist`. Removing the mod leaves completed syntheses in your save.

## Required game settings

Open the game's own settings and find the two options for synthesis. These control the prompts that appear after each birth.

| Game setting | Required value |
| --- | --- |
| Naming after synthesis | **Skip** |
| Send to the paddock after synthesis | **Auto** |

The assistant checks both options when you search with **F6** or **L3+R3**, when the results open and when you confirm the batch. It also checks before spending points on each pair and before submitting that pair to the game. The scouting and egg settings can stay as you prefer.

If an option needs changing, the assistant lists it. Change it in the game, return to empty parent selection and try again. If the assistant cannot read the settings, check the installed mod version and try again from the parent screen. A failed check stops further steps. If a batch was already running, check **Last batch** before retrying.

## Shortcuts and navigation

Open **F4 → Mod Hub → Synthesis Assist** to change the shortcuts. **Mod active** enables the assistant. Turn off **Gamepad controls** to disable only controller input.

| Setting | Default | Action |
| --- | --- | --- |
| **Find pairs key** | **F6** | Start a background search from empty parent selection. Review and confirm the result before synthesis starts. |
| **Last batch key** | **F5** | Check completed, skipped and unverified pairs. Viewing the record never resumes a batch. |

The two shortcuts work only on the standard parent selection screen. In the field or a dungeon, pressing them leaves the assistant closed. **F8** still cancels an active search or stops the remaining pairs during a batch.

**F6** and **F5** are the defaults throughout this guide. The in-game labels follow your current shortcuts. Choose from **F1**, **F5**, **F6**, **Pause** and **Num 0–9** where available. Each list leaves out the key assigned to the other action. To swap the shortcuts, assign one action a spare key first. Avoid keys used by other mods.

| Main tab | What to do here |
| --- | --- |
| **Pairs** | Review parents, offspring and inheritance. Exclude individual pairs and inspect batch totals. |
| **Pairing rules** | Set parent filters and reorder synthesis priorities. |
| **Talents** | Choose a talent goal, inspect breeding steps, set copy reserves and manage locked parents. |
| **Monsters** | Choose rare entries to unlock and see the individual parents held for their routes. |

Choose **Guide** or press **View** to open the guide. Select a topic with the D-pad or **PgUp/PgDn**. The eighth topic, **Gamepad**, covers controls and text entry. Press **B** or **F8** to return with your selection and unsaved edits intact.

Progress appears at the top center. You can browse monsters and inspect parents while the search runs. **B** still belongs to the game. If you have a parent selected or Mod Hub open when the search finishes, return to empty parent selection and close Mod Hub to see the preview. Press **F8** to cancel a search, or use **L3+R3** at empty parent selection while searching. Leaving synthesis discards the search. A changed roster, Monsterpedia or pairing configuration requires a fresh search.

Use **Previous** and **Next** below a paged list. Drag a window edge to fit more rows. The details pane scrolls separately.

If a scan finds no pairs, the **Pairs** tab shows why. **Eligible parents** counts monsters that passed the filters. **Route reserves** covers the entire roster, including monsters still in training. The report shows the overlap, reasons for unpaired parents and any blocked goals. Adjust your filters or add missing ingredients, then choose **Search again**.

**Previous scan reused** appears when the current roster, goals and other planning inputs still match the last completed search in this session. You can review the pairs again immediately. Changes to parents, talent stock, Monsterpedia entries, protection rules or priorities can trigger a new search. Confirm the selected pairs as usual.

The **Last batch** button (default **F5**) opens the [recovery review](#last-batch-f5). Opening it never starts synthesis.

## Gamepad controls

Close Mod Hub before opening Synthesis Assist. If you open Mod Hub over an existing preview, the assistant yields control. Close the Hub and release the buttons and sticks before continuing. If the parent screen changed, open a fresh preview. Completion and error notices close after about 12 seconds. Press **F8** to dismiss them sooner.

Gamepad controls are on by default. To change the setting, open **F4 → Mod Hub → Synthesis Assist → Gamepad controls**. The assistant uses XInput button names. Physical controller input and Steam Deck keyboard behavior have not yet been verified in game.

| Control | Action |
| --- | --- |
| **L3+R3** | Open the assistant only at standard parent selection with both slots empty. Center both sticks, click them together and release within 1.2 seconds. If a menu changes during the press, release both sticks and try again. |
| **LB / RB** | Switch main tabs. |
| **LT / RT** | Switch subtabs within the current tab. |
| **D-pad / left stick** | Move the selection. Press **A** on a number to edit it, then left or right to change it by 1. Press **A** or **B** to finish editing. Where available, select **-10** or **+10** for larger changes. |
| **Right stick** | Scroll the details pane. |
| **A** | Activate the highlighted control or enter text in the search box. |
| **B** | Go back. During synthesis, request a stop for the remaining pairs. The assistant still checks a pair already submitted. |
| **X** | Include or exclude the highlighted pair. |
| **Y** | Show or hide a tip for the highlighted control or talent. |
| **Menu** | Open the [batch review](#batch-review) for selected pairs without spending points or consuming parents. |
| **View** | Open the guide. |

**To start synthesis**, check the totals, move the selection to **Confirm and start synthesis**, then press **A** separately. Holding **A** does not repeat the confirmation. Completed syntheses and points already spent remain in effect if you stop the batch.

**On Steam Deck**, highlight the search box and press **A**. If the on-screen keyboard does not appear, press **Steam+X**. After typing, return to the assistant with **B** and choose **Search**. When switching back from the mouse or reconnecting the controller, the first **A** or **X** press reveals the highlighted control.

## Hover tips

Pause the pointer over a control or talent for about half a second. Move away or click to dismiss the tip. The translucent panel ignores clicks. To switch it off, open **F4 → Mod Hub → Synthesis Assist → Hover tips**. This switch controls mouse hover tips. You can still request a tip with **Y**. The setting starts on and survives language changes and restarts.

Talent tips use the current search or roster snapshot. They can show mastery SP, owned copies, reserves, direct upgrades and a fusion example when available. A recipe describes a possible route. Check the pair details to see which talents the offspring will actually inherit.

## Choose a plan

Open **Pairing rules → Parent filters** to check which monsters can breed. These defaults apply on first use. Updating preserves your saved filters and protection settings.

| Setting | First use | How it affects the search |
| --- | --- | --- |
| Minimum parent level | **30** | Both parents must be level 30 or higher. |
| Max plus value | **+50** | Set the highest enhancement allowed for either parent, from +0 to +99. At +99 you can also check **Allow +100 synthesis**. |
| Max SP difference | **100** | The two parents' SP totals can differ by at most 100. Each total includes spent and unspent SP. |
| Exactly two talent trees | **Off** | Parents with one, two or three trees can participate. |
| Protect favourites, Protect party and reserves | **On** | Each switch independently excludes the corresponding monsters. |

**Auto backup before synthesis** also starts on. Check it in Mod Hub before confirming a batch.

- Green means protection is on and grey means it is off. When a controller highlights a switch, read its **On** or **Off** label.
- Lowering **Max plus value** below +99 clears and disables **Allow +100 synthesis**. Returning to +99 makes it available to check again. To use +100 parents only for selected [rare entries](#unlock-rare-entries), enable the exception on the rare-entry page.
- Open **Pairs → Eligible parents → Details**. If the minimum is 40, the first count includes everyone at level 40 or higher, including protected monsters. Each excluded parent appears under the first rule it failed. The SP gap applies to a pair, so it never lowers the eligible parent count.
- In paddock cleanup, the report shows how many parents the plan uses and why the others were left out. Each unused parent counts once. Possible reasons include a future recipe, the SP gap, no suitable result, a partner already committed, a loss of endgame talents or a batch constraint. These counts describe the original plan before manual exclusions.
- Many combinations can involve the same parent. Four offers that all need one monster can produce only one pair. The planner also checks the whole batch against reserves. The pair counter shows selected pairs out of planned pairs. It does not claim a maximum.
- After inheritance checks, cleanup tries to free occupied partners by rearranging up to three existing pairs at a time. Each successful attempt at this stage adds one pair. The assistant checks the whole batch again and keeps planned monster routes and held ingredients in place. Search limits can leave other combinations unexplored. Resuming a batch and targeting a specific talent keep their original scope.
- In **Pairing rules → Synthesis priorities**, select a criterion and move it up or down. The default order is **New species → Enhancement → Offspring variety → Talent matching → Offspring rank**. Each new Monsterpedia entry counts once for the batch, even if several pairs produce it. Older custom orders keep their relative order. Enhancement starts just ahead of whichever came first, variety or talent matching.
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

1. Open **Talents → Talent goal**. Choose **Paddock cleanup** for general breeding or select a specific tree and search. The ingredient list shows how many copies you own, including those on protected monsters. The preview checks which parents and points are actually available.
2. After a targeted search, open **Breeding steps** or press **F2** from the preview. **This batch** lists planned results. **Already owned** shows existing copies. **Ingredients and gaps** and **Next step** explain what you still need. Sections appear when there is information to show.
3. If the route identifies parents to save for later, choose **Reserve these materials**. Paddock cleanup and other goals will skip those individuals. Open **Talents → Locked parents** to inspect the names and individual IDs for each goal. Choose **Release materials**, check the goal and confirm to remove its locks. Other protections still apply.

**After changing saves**, check **Talents → Locked parents** before starting another batch. Verify each name and individual ID against the current paddock. If the game does not supply a save identifier, the assistant uses surviving monsters to match a lock to the roster. Reserve the materials again if a lock is missing.

Use **Talents → Reserves** to set minimums across the roster. The count includes party members and protected +100 monsters. Select the final tree to check each tier, team requirements and training spares. The suggested minimum for each team talent is twice the combined team count, with a floor of four. For example, four co-op slots use MP Booster III, so the suggested minimum is eight copies.

| Talent | PvE | PvP | Co-op | Suggested minimum |
| --- | ---: | ---: | ---: | ---: |
| MP Booster III and IV, each | 0 | 0 | 4 | 8 |
| Attack Booster III and IV, each | 5 | 1 | 4 | 20 |
| Wisdom Booster III | 4 | 0 | 0 | 8 |
| Wisdom Booster IV | 6 | 1 | 0 | 14 |
| Supreme Healer | 3 | 1 | 1 | 10 |
| Agility Booster IV | 2 | 3 | 0 | 10 |
| Mega Mage | 1 | 0 | 1 | 4 |
| Smarty-Pants | 4 | 0 | 2 | 12 |
| Berserker | 4 | 1 | 0 | 10 |
| Strong Speller | 0 | 0 | 2 | 4 |
| Fluffy | 0 | 0 | 3 | 6 |
| Mortamor | 0 | 2 | 0 | 4 |

The assistant suggests at least one copy for 306 of the 318 talents in the catalog. This includes shared talents such as Despot and Multidisciplinarian. The exceptions are tiers I and II of the six stat boosters. The planner reserves these as ingredients when needed. A minimum protects copies you have and cannot restore a lost talent.

The team recommendations cover 68 named talents. Separate teams add their requirements together. When variants share a team, each talent uses its highest count across those variants. The table shows selected examples. Adjust these training targets to suit your party.

- **PvE** includes postgame fighters, casters and healers, a separate [four-monster scouting party](https://game8.jp/dqm4/850724) and [metal hunters](https://gamewith.jp/monsters4/563457).
- **PvP** covers [ranked lineups](https://gamewith.jp/monsters4/563309) for physical damage, speed, double cover, counterattacks and endurance, plus an alternate caster.
- **Co-op** includes [daily MP builds](https://gamewith.jp/monsters4/594675), [longer fights](https://game8.jp/dqm4/851704), [event specialists](https://game8.jp/dqm4/852340), [light-resistant bosses](https://game8.jp/dqm4/852742) and [S-class co-op](https://gamewith.jp/monsters4/592170). Changing the two support talents does not add four more MP users.

The defaults also keep fallback options such as Heretic. Talents innate to a single playable species and evolution or fusion results, including intermediates, have a minimum of at least two. Stat boosters I and II have no default minimum. Useful lower tiers can still be set aside for upgrades.

All 15 [rare egg talents and related fusions](https://game8.jp/dqm4/851730) have a minimum of four each.

| Source | Talents |
| --- | --- |
| Rare guards | Sparkling Warder, Hard Warder, Holy Warder |
| Co-op egg ingredients | Minor Mage, Dark Soldier, Wise Dragon, Wind Dancer |
| Intermediate fusions | Muddlemage, Shadow Knight, Rising Dragon, Shiny Dancer |
| Final fusions | Mega Mage, Swordmaster, Dominator, Heavenly Hoofer |

The minimum protects the number of copies of each exact talent. At or below the minimum, a parent can still participate if its offspring inherits that same talent. For example, with eight copies of MP Booster III and a minimum of eight, the offspring can inherit III and also gain IV if both fit. Taking IV alone would lose a copy of III. With nine copies, one can evolve into IV without retaining III.

Each pair can return at most one copy of a given talent. If both parents have it and their offspring inherits it, the pair still costs one copy. A gain from a different pair cannot cover that loss during the same batch. The assistant rechecks these limits when you resume. Larger minimums can leave fewer pairs available.

Manual values, including zero, take precedence. You can restore a suggested minimum from the same details panel. **Pause reserves** suspends these minimums while keeping your values. **Locked parents** protects specific monsters for a goal.

## Monsters

To keep a particular individual, mark it as a favourite and leave **Protect favourites** on. **Protect party and reserves** covers all four active and four reserve slots. These protections also apply to rare-entry routes.

Use **Previous** and **Next** to browse pairs, monsters and talents. Page controls appear only when needed. The details pane scrolls independently. Filter monsters by **S** or **X** and search by name. **Clear** resets both the search and filters. Battle-only copies of a species are excluded.

In **Talents**, combine a name and a minimum mastery cost of **100**, **150** or **200 SP** with **Owned**, **Missing** or **Fusion**. The goal page checks the exact talent. On the reserves page, **In stock** includes its earlier upgrade stages. **Fusion** looks for two distinct ingredients. These filters change what you see, leaving your plan intact.

### Unlock Rare Entries

Open **Monsters → Unlock Rare Entries**. Each time you turn the feature on, confirm the spoiler warning to see monster names. Turning it off hides the names and clears all selected targets. Closing the window keeps your selection.

Choose up to four targets under **Unselected**. **Selected** lists your active targets. Turn off **Exactly two talent trees** to enable rare entries. Each target needs a known synthesis recipe.

**Ignore enhancement and SP gap for rare routes** starts off. Turn it on to waive the parent enhancement cap, +100 protection and the maximum difference in total SP for a selected target and its intermediate ingredients. Cleanup and independent talent pairs keep the normal limits. Minimum level, enabled team and favourite protections, locked parents and talent reserves still apply.

With the option off, the planner checks the enhancement of future parents where it can predict the result. It checks total SP once both parents are in your paddock, so a later scan can reveal a gap after training.

Some recipes need an offspring enhancement that the parents can only reach after training. The scan preview flags these routes before you spend parents on the first intermediate. Check the required level beside the affected step. If a parent is already in your paddock, **Route reserves** shows its individual ID and its current and required levels. Train it and scan again. A pair becomes executable when the game offers that offspring.

**Collected** lists rare species you have already recruited, including those you later used as parents. These entries are read-only and free their goal slots. Once every eligible species is registered, you can still browse your collection and ordinary synthesis continues.

Each search uses the current roster and the game's offspring offers. The assistant considers alternate recipes and reserves individual ingredients. **Ingredient** marks an intermediate offspring and **Goal** marks the target itself. Excluded pairs stay excluded when you confirm.

In the preview, select the reserve count or press **Tab** to see which individuals are kept out of cleanup. You can also open **Monsters → Route reserves**. A monster counts once even when more than one goal needs its species. The parent report shows how many reserved monsters passed your filters. Each row identifies a monster and the selected entry it serves. Search by monster, individual ID or target. Registering or removing a target releases its claim. After training, recruiting or breeding manually, scan again to calculate the current route.

Wanted monsters take precedence even when a specific talent goal is active. The remaining pairs pursue that talent. Highlight a monster to see its recipe and current stock. After searching, the details show missing species and quantities, level requirements, unavailable ingredients and the estimated syntheses left on the chosen route. The unlock notice reflects the pairs you have included. For four-grandparent recipes the assistant remembers the parent species of births it verifies while goals are enabled. The game confirms which offspring the current parents can actually produce.

**Breed this batch** lists pairs the game can currently offer. **Planned later steps** shows the route from ingredients to target. If the search finds a blocker and no usable alternative, the preview explains why the goal is paused. Check **Route reserves** before approving cleanup. Other independent goals and ordinary pairs can still run. Complete the blocked step manually, supply a missing parent or adjust the indicated rule, then scan again.

On a stalled route, the planner also checks which ingredients every known route still requires. It credits existing holds before reserving additional copies. A registration can count toward two goals. For example, if one target is an ingredient for another, the planner can register it on the way and keep going. It assigns named ingredients before choosing flexible family members and can breed an extra copy when two paths need the same species.

A proven shortage shows how many starting monsters or copies are missing when the count is known. In that case the planner keeps named ingredients on clear branches and releases speculative family slots for ordinary pairing. A search limit means the planner still has combinations left to check. Enhancement forecasts assume you train offspring to the level shown. If a long route risks exceeding the enhancement cap, breed new offspring near your minimum parent level when possible. The suggested ceiling is an optimistic estimate. Keep training low even if it rises on a later scan. Follow any specific promotion requirement shown for a pair. The assistant never changes your settings.

Some recipes accept a family in place of a named parent. **Parent reserves by family** shows the number needed, eligible and reserved for the route. Candidates can include monsters still training to the minimum level. If one dragon is needed and three qualify, the planner sets aside one. Another goal can claim a specific dragon first. Cleanup can use the remaining dragons under your pairing rules. The planner checks these reservations again when the roster or your goals change.

The planner uses projected enhancement to check recipe requirements. The rare-entry exception changes which parents you may spend. The game's own recipe and pedigree requirements still apply.

When several goals compete for parents, the planner compares alternative routes together. A monster bred on the way to another selected goal can unlock its own entry along the way.

If a paused route needs a species outside your known breeding options, open the goal details. Each line under **Supply** is one way to provide the indicated ingredient. For example, one Metal King Slime can be supplied directly or bred from four Metal Slimes. Rescan after adding parents to see which steps your roster can now perform.

Rescan after recruiting, breeding, training or favouriting a monster yourself. The assistant checks the old route against your current paddock and compares it with newly available routes. A better plan takes over. An equally good route keeps its previous pairing when those parents are still available. Review the new preview before starting the batch.

When two targets need the same scarce parent, the assistant checks what each choice leaves for the next batch. It favours plans that can finish more targets. With the same coverage, it switches only if it can account for every target within two batches, bring one forward and keep all the others on schedule. The game confirms the next generation when you rescan.

For a missing four-grandparent ingredient, the supply list accounts for eligible ancestors you already have, including known pedigrees. It shows how many more you need and reserves the available material for that route. Favouriting a carrier or spending it elsewhere changes the list on your next scan. The game checks each proposed offspring when its parents become available.

In the same synthesis room and save session, a rescan can reuse offspring options for unchanged pairs. After a roster change the assistant recalculates routes, inheritance and reservations. A new session starts with a fresh search.

The search limits recipe alternatives and inheritance retries. On an unfinished goal, its route details identify the ingredient branch or the scan that stopped early. A route may still exist. In smart cleanup with more than 240 eligible parents, the assistant checks all eligible pair results for monster goals before it selects a smaller set of partners for detailed cleanup scoring. The parent details show how many pairs made that shortlist. All proposed pairs still have to pass inheritance and reserve checks.

Train the offspring to the required level, then search again to plan the next batch. After recruiting an ingredient, spending one elsewhere or unlocking a target manually, search again to use the current roster and Monsterpedia.

## Batch review

1. Review the pairs. The list fits the available height and shows parent names when space allows. The preview shows parents, offspring, planned point investment, and selected talents. A pair you exclude stays out when you use **Select evolutions** or **Select endgame gains** or cycle them with **End**. Use **Include** on that pair or **Select all** to restore exclusions. A new search starts a fresh selection.
2. Press **F9** or **Menu**, or choose **Review selected pairs**. This step only opens the review. Check the offspring quantities by species and the projected change in talent copies held across your roster. For example, four gains and five losses of the same tree appear as one net loss.
3. Select a talent to see each contributing pair, the reason for its change, and the offspring's other talents. Excluding a pair updates the totals for the pairs still selected. Choose a minimum of **100**, **150** or **200 SP** to show only trees that cost at least that much to master. This filter leaves the batch unchanged.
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

Choose **Review remaining pairs** or press **F6** on this screen to recalculate eligible original pairs using the current paddock. If the list contains multiple goals, the assistant uses **Paddock cleanup** for those pairs. Check the new preview and confirm the batch again to start. **Discard previous list** clears the recovery list after confirmation. Completed syntheses remain in your save.

## Save backup and batch history

Open **F4 → Mod Hub → Synthesis Assist → Auto backup before synthesis**. The switch defaults to **On** if you have no saved choice. Updates keep your previous choice. Changing it during review returns you to the preview so you can check the new setting before confirming again. A batch already running keeps its original setting.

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

Synthesis Assist follows the game's text language. To choose another language for the assistant, open **F4 → Mod Hub → Synthesis Assist → Language**. Your choice survives restarts until you change the game's text language again. For example, if you play in Japanese and choose English for the assistant, it stays in English until you switch the game to another language. The assistant's menus, talents and species names switch together. A running batch finishes in its original language.
