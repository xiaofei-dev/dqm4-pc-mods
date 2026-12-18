# Synthesis Assist UI and UX specification

**Scope**  Windows, UE4SS and Mod Hub. The current baseline is Synthesis Assist 3.2.46, build 150.

A blocked build shows the current candidate when available, a partner example, both requested lineage scores and a practical acquisition step. Distinguish the first scouting ingredient from the prepared partner. Show the relevant base stat estimates and keep the original cost comparison in scrollable details. The field task must respond to roster changes without requiring the player to dismiss a monster. Only a verified offer may enter batch review.

**Design goal**  Players should always be able to find the row they were inspecting after reading the details. Repeated actions should keep the mouse target in place and use a predictable controller path.

**Build 140 checks**

- Verify the plan tree and field guide agree on the next missing parent, training level or talent reserve. Trade a weak parent for a trained one and check the new branch at F6. Check that a protected individual cannot be offered for a talent transfer. Confirm each generation separately and compare the final measured stats to the displayed range.

- Offer **New copy** on the overview and growth tabs of every active saved slot. Exercise a slot without a body, an unfinished candidate, a locked graduate, a secondary lineage mismatch and a slot that already requested another copy. Keep the action off recommended team portraits and empty slots.
- Verify the live roster, selected ID and slot before saving. Clear earlier progress estimates and parent assignments. The next search uses the ordinary build planner. Show the concrete next task in the slot and field guide, with a level, missing ingredient or available pair when known. A stale status must never obscure that task.
- Keep completion locks in place and exclude existing locked matches from the new count. Test the second and third copy after rescanning and restarting. Confirm that eligible unlocked monsters can still supply talents. The F9 review must name both parents and retain all applicable reserve, favourite and online warnings.
- From **Completed**, test **New copy** on a linked graduate, an unlinked graduate and a manually locked monster with incomplete training. Reuse the linked slot or select the first free one. For an unlinked individual use the archived target when available, otherwise the recorded talents. With no free slot and no linked plan, explain how to proceed and preserve all four builds.
- Check mouse and controller input in every supported language. Move controller focus away from the action after activation. Confirm that **Remove from completed** still requires confirmation and works after a new request. The former rebuild and cancellation actions must remain inaccessible.
- Open older active and paused plans. Verify that any old permission to consume a completed parent is discarded. If historical recovery presents a verified birth receipt, show the child ID and block conflicting changes while the receipt is pending.

**Build 126 checks**

- Prioritize a verified pending birth over a stale plan. Show the specific offspring ID and prevent duplicate actions. Distinguish talents coming from the replacement pair from those on the protected original.

- Show primary and optional secondary ancestry scores separately. Keep the original protected while it remains in **Completed**. Test the picker with the mouse and controller across supported locales.
- A replacement preview must distinguish the original that stays locked from the two parents the player would spend.

- After replacing a button caption with a portrait or talent row, discard the displaced caption. Focus changes must leave detached controls untouched, including when returning from a member preview.
- Show task text independently of portrait loading. Discard a delayed update when the roster, world, language or settings change. Explicit F6 searches and batch confirmation always validate their own data.
- Check the identity of every approved team parent and newborn. Allow same-row replacement or compaction when the corresponding parents were approved. Stop and direct the player to the last batch if another member changes unexpectedly.
- Offer **Link verified offspring** only for a matching historical receipt. Show the exact ID, then recheck the archive, roster, approval and receipt on selection. Never rerun the pair.

[01 Using this specification](#01-using-this-specification) · [02 Page structure](#02-page-structure) · [03 Windows and columns](#03-windows-and-columns) · [04 Visual design](#04-visual-design) · [05 Shared components](#05-shared-components) · [06 Monsterpedia and reserves](#06-monsterpedia-and-reserves) · [07 Monster builds](#07-monster-builds) · [08 Pairs and talents](#08-pairs-and-talents) · [09 Input and focus](#09-input-and-focus) · [10 State and safety](#10-state-and-safety) · [11 Copy and localization](#11-copy-and-localization) · [12 Implementation guide](#12-implementation-guide) · [13 Regression and acceptance checks](#13-regression-and-acceptance-checks) · [14 Change template](#14-change-template)

## 01 Using this specification

After the last verified birth, keep the pending return independent of the passive report. Require two matching probes of empty parent selection, foreground input and a current roster containing the last newborn. Reopen the full preview once. A build-only selection or a resumed batch must never constrain that preview. F8 cancels the return even after the report fades.

Apply the [development and acceptance standards for all four mods](mod-standard.md) alongside this specification. The stock version of Mod Hub 1.3.2 may return to the first settings page when the language changes. It must preserve the option values. Test rebinding **F4**, running **Ctrl+F9** diagnostics, switching windows, pausing and resuming. During a scan or batch synthesis, an **F8** emergency stop must still take effect if another shortcut changes in the same frame. Discard pending input and previous confirmations when resuming or starting a new batch.

This specification is for designers, developers and testers. For player actions and game mechanics, follow the [player guide](synthesis-assist.md) and the current application logic. **Must** marks a requirement for accepting a redesign. **Recommended** marks the default approach for new pages. A **baseline** is an adjustable value in the current code. Update the corresponding examples and tests whenever a baseline changes. Dimensions use UMG design units unless otherwise specified. Font sizes are the values in the font settings.

| Task | Read first | Start with |
|---|---|---|
| Add a menu or change the column layout | 02, 03, 12 | [workshop_ui.lua](../mods/SynthesisAssist/Scripts/workshop_ui.lua) and [search_view.lua](../mods/SynthesisAssist/Scripts/search_view.lua) |
| Add a list field or change portraits | 05, 06 | `goalPitch` in [mouse_panel.lua](../mods/SynthesisAssist/Scripts/mouse_panel.lua) and `search_view.goalDeck` |
| Change build cards or drag and drop | 07, 09 | [build_browser.lua](../mods/SynthesisAssist/Scripts/build_browser.lua), [team_members.lua](../mods/SynthesisAssist/Scripts/team_members.lua) and [drag_preview.lua](../mods/SynthesisAssist/Scripts/drag_preview.lua) |
| Add a switch, state or button | 04, 05, 10, 11 | [glass_workshop.lua](../mods/SynthesisAssist/Scripts/glass_workshop.lua) and [pad_focus.lua](../mods/SynthesisAssist/Scripts/pad_focus.lua) |
| Investigate flicker, accidental activation or unexpected jumps | 09, 10, 12 | [detail_region.lua](../mods/SynthesisAssist/Scripts/detail_region.lua) and `search_view.selectRow` |
| Check a change before submission | 13, 14 | [Build and test instructions](building.md) and the [in-game checklist](release-audit.md) |

### Five mandatory rules

1. **Let the container determine the layout for each page and window size.** Keep column widths, font sizes, row spacing and frequent actions in place when the category, selected row, number owned, search results, input device or texture loading state changes.
2. **Keep all information available and present it in the order players need it.** Use the list to find an item. Show what is missing and what to do next at the top of the details, before the player scrolls. Explain why in the plan tree, talent view or reference page. Give players a clear way to reopen any collapsed content.
3. **Keep browsing separate from making changes.** Moving focus, selecting a row, clicking a recommended monster's portrait, filtering or going back must never replace a build plan or start synthesis. Every action that changes data must make its target and outcome clear.
4. **Support both mouse and controller for every action.** Provide a button alternative for drag and drop. Make hover hints accessible from the controller or the details. A single press and release may trigger at most one action.
5. **Distinguish empty, unknown, unscanned, unavailable and completed states.** Keep the space allocated to each item. Explain the state and give the next step. Missing data must never imply completion, a zero count or permission to consume a resource.

## 02 Page structure

### Fixed and scrolling regions

```text
Window
├─ Title bar       Name and version    Controller hints    Theme / Last batch / Guide / Close
├─ Main tabs       Pairs    Pairing rules    Talent reserves    Monsters    Reserves
├─ Secondary tabs  Fixed destinations for the current module, shown as needed
├─ Toolbar         Search / filters / batch actions, with space for the rows this page needs
├─ Content
│  ├─ Left         List heading or categories → list → page controls and notes
│  └─ Right        Item heading → progress or tabs → scrollable body → frequent actions
└─ Footer          Rule summary or Back                    Actions for the current task
```

The order of the main tabs and the purpose of each button **must** stay consistent within a page. Switching modules can change the content layout. The pair preview, Monsterpedia plan tree and build cards each use columns suited to their tasks. Never change column widths to fit a monster's name, the current number of rows or the amount of detail available.

| Destination | Fixed order or content | Requirements |
|---|---|---|
| Pairs | Batch totals, filters, pair list, offspring details, review | Keep checking a pair separate from inspecting it. If there are no pairs, explain why and identify the rules the player can adjust. |
| Pairing rules | Parent filters, switches under Fixed reserve order, Ordinary pair order | Align labels, descriptions and controls in shared columns for related options. Keep the current item visible while reordering. |
| Talent reserves | Exact tier counts, shared minimums, SP and effects | Make minimums editable in every filter. Keep specific talent choices in **Monsters → Monster builds**. |
| Monsters | Monsterpedia goals, Monster builds, Completed, Monster settings | Spoiler consent applies to the entire module. Hide Monsterpedia entries and presets until the player opts in. |
| Reserves | Build & dex reserves, Locked parents | Filter ingredients by source. Count a shared individual once and show every protection reason. Open Locked parents first before spoiler consent and under the two-tree filter. |
| Last batch, Guide, reference pages, Plan tree | Open from the current view and return to it | Viewing history must never resume a batch. Going back restores the selected item, scroll position and uncommitted edits. |

**Scrolling** follows the region that owns the content. Use page controls for paginated lists and avoid nested vertical scrolling within the same list. In Monster builds, the slots and team list share the left scroll area. Players must always be able to reach the slots at the top. The body on the right scrolls independently. Each overlay handles only input directed to that layer.

## 03 Windows and columns

### Logical dimensions

Use `slotSize`, `window` and `dragWindow` in [mouse_panel.lua](../mods/SynthesisAssist/Scripts/mouse_panel.lua) and `placeWindow` in [search_view.lua](../mods/SynthesisAssist/Scripts/search_view.lua) as the reference. **W** and **H** denote the window's design width and height. Viewport width and height refer to the game's output dimensions.

| Property | Baseline | Acceptance criteria |
|---|---|---|
| Initial size | 920 × 560 | Preserve the player's window adjustments when visiting the main menu, returning from a dialog or selecting another row on the same page. |
| Normal minimum size | 760 × 440 | If less space is available, fit the window to the viewport. Leave a total of 24 viewport pixels free along each axis. |
| Wide window example | 1140 × 670 | Use extra space for wider columns or more rows. Never scale portraits based on the item count. |
| Resize handles | 7 on edges, 16 at corners | Keep the opposite edge fixed while dragging an edge. It must never jump. |
| Scale | `max(1, min(viewportWidth/1664, viewportHeight/936))`, then limit the result to the available width and height | Divide by the DPI scale at the window level. Use logical units for components and the same coordinate system for pointer hit testing and drawing. |

### Right column width

Let `Δ = W - 920`. Round the right column width down to a whole unit and give the remaining space to the left column. The values below measure the **outer width of the right card**, including its padding.

| Page | Formula | W 760 | W 920 | W 1140 |
|---|---|---:|---:|---:|
| Two-column Monsterpedia and reserve views | `min(floor(578 + Δ × 0.5), W - 368)` | 392 | 552 | 688 |
| Monster builds | `floor(439 + Δ × 0.5)` | 359 | 439 | 549 |
| Two-column pair preview | `floor(383 + Δ × 0.5)` | 303 | 383 | 493 |
| Talent reserves, Locked parents and the monster, talent and lineage pages in the build editor | `floor(353 + Δ × 0.5)` | 273 | 353 | 463 |
| Plan tree | `min(W - 288, floor(578 + Δ × 0.65))` | 472 | 578 | 721 |

The Monsterpedia calculation starts at 578. At the default window size, the space required for the left column limits the right column to 552. For the pair filters, subtract the frame (32), column gap (14), list padding (12) and right column width from the window width. Dividing the full window width into six cells would push the last filter, **Evolution**, past the border.

### What can change when the window is resized

| Condition | Allowed changes | What must stay the same |
|---|---|---|
| W ≥ 840 / W ≥ 920 | The first threshold allows icons on the five main tabs. The second also allows icons on secondary tabs and the rules bar. | Keep the destinations in order, preserve action IDs and keep each hit area assigned to the same control. |
| W < 1000 | Place the workspace title and controller hints on separate lines. | Switching to a controller must never add a line that pushes the content down. |
| H ≥ 480 | Show a hint below the Monsterpedia list. | Filtering must leave the page controls in place. A taller window must never reduce the number of visible rows. |
| H < 510 | Use compact headings for Monster builds and Talent reserves. | Keep tabs, details and actions accessible. |
| W ≥ 900 | Include the SP column in the Talent reserves list. | The SP badge in the selected talent's details stays visible at every size. Align numeric minimums and mark shared ones with a branch. |
| W ≥ 900 and H ≥ 550 | Show the expanded pair preview toolbar when the model allows it. | Keep the control for showing more options or collapsing them in the same position. |
| H ≥ 600 | Increase the height of the main tabs. The action area can use more spacing. | Preserve the order of the controls. |
| W ≥ 980 and H ≥ 650 | Increase the row pitch in the spacious pair list from 52 to 60. | At a given window size, use the same row pitch for every pair filter. |

Test each new breakpoint one unit below and one unit above the threshold. Never use data conditions such as “exactly 4 records” or “the current character is locked” as breakpoints.

## 04 Visual design

Keep the dark blue glass frame, gold primary action, teal selection and light or dark reading cards. Theme changes mainly affect the details area. Label the theme button with the theme it will switch to and size it for the wider of the two labels.

### Color roles

Get colors from `ui.art.details(light)`. The table lists the sRGB byte values from the source for design reference. When drawing, use `srgb` to convert each color to a linear Slate color exactly once. Check new colors against the light theme, dark theme and native fallback.

| Role | Dark background | Light background | Use |
|---|---|---|---|
| `title` | #F9FBFC | #112742 | Names and main headings |
| `text` | #E6EEF2 | #1D3148 | Body text and explanations |
| `hint` | #B5C9D3 | #5F4C33 | Supporting notes and data sources |
| `value` | #A9D7E8 | #1E517A | Estimated counts and key values |
| `accent` | #70E4E1 | #0D7472 | Current item and position markers |
| `ok` | #9FD7BB | #0B6553 | Met requirements, paired with a check mark or text |
| `warn` | #F3BC8E | #92411A | Shortages, uncertainty and cases that need manual action |

Use `primary` for the gold primary button, `selected` for a mint-colored option and `rowSelected` for the current list row. Use `danger` or `remove` for actions that delete, overwrite or consume something. Selection, focus, a checked item, protection and completion have five distinct meanings. Always pair color with an outline, selection bar, icon or explicit text. Disabled controls must retain a legible label and explain why they are unavailable.

### Type, spacing and assets

| Element | Baseline |
|---|---|
| Monsterpedia heading, standard buttons and inputs, lists, notes | Use 17 for the heading, 14 for buttons and inputs, 12 for lists and 10–11 for notes. Reserve small text for supporting information. Repeat key information in the details. |
| Monsterpedia list row on the left and heading on the right | Use outer portrait cells of 26 and 42 respectively. `medallion` subtracts padding on both sides to size the image. Keep an equal-sized placeholder if the image is missing. |
| Button decoration | Use 15 for the leading icon, 14 for the trailing icon and 10 for keycap text. The usual gap between a keycap and label is 6. |
| Corner radii | Use 19 for the frame, 12 for cards, 9 for strips, 8 for standard buttons and 5 for list rows. |
| Recommended spacing | Allow 4–6 within a row, 8 between adjacent actions, 12 inside cards and 14 between columns. Follow the container's spacing consistently across rows. |

Preserve the game's composite fonts and localized glyphs. Apply Regular and Bold only to compatible Roboto fonts. Icons, badges, backgrounds and decorative highlights must let clicks pass through. Fall back to native controls and text if textures or blur are unavailable. Use native styling in both states of protection switches to prevent old textures from lingering. Keep padding identical in the normal and pressed states, with 2 on each side and 1 above and below.

See [glass_workshop.lua](../mods/SynthesisAssist/Scripts/glass_workshop.lua), [panel_skin.lua](../mods/SynthesisAssist/Scripts/panel_skin.lua) and the [icon generator](../tools/workshop_glyphs.cjs). Check that new glyphs are 64 × 64 RGBA images with transparent corners and white strokes, and verify that theme tinting works. Limit the texture cache to the lifetime of the current window.

## 05 Shared components

### Component conventions

| Component | Dimensions and behavior | States to test |
|---|---|---|
| Main tabs | When H < 600, set the height to 30. Otherwise, use 36. Make the entire tab clickable. Put the text and icon in the same control. | Current, available, inaccessible |
| Secondary tabs and categories | Use a height of 26. In all nine languages, give the main tabs, secondary tabs and rule tabs one row each. If unusually long labels have an estimated combined width over 135% of the available width, split the group across two rows. Wrap categories according to their actual widths. | Unselected, selected, disabled, no results |
| Search bar | Use an input height of 34, with search and clear buttons on the right. Reserve space for both buttons at the same scale in the Monsters module. | Placeholder, editing, submitted, no matches, reset |
| Standard button | Default to a height of 32 and font size 14. Put decorations in the same scaling container and preserve the full hit area. | Normal, hover, focus, pressed, disabled |
| Switch | Show the name and effect on the left and the state on the right. Use consistent heights, color roles and switch labels within each group. | On, off, restricted by a condition. Indicate focus with an outline. |
| Selectable row | Use the row body only to select or inspect the item. Give checking, editing and deleting separate controls. | Normal, current, checked, protected, unavailable for selection |
| Pagination | Keep Previous, the page number and Next in their respective columns. Monsterpedia page buttons are 25 high. | Reserve space on the first page, last page, a single page and when filtering returns no results. |
| Floating hint | Exclude hints from the main layout calculations. Let clicks pass through and keep the control under the pointer visible. | Mouse hover, controller Y, dismissal, pointer exit, loss of focus |
| Dialog | State the action, target, quantity and consequences. Keep Cancel and Confirm in fixed positions. | Default to the safe option on open, inspect details, restore the previous state on cancel, require separate confirmation |
| Progress and notifications | Show the stage, progress or elapsed time, and how to cancel. Let players open details for longer messages. | Scanning, results ready, rescan required, aborted, error |

### Sizing the action area

1. List every label that can appear in each position, including **Add goal**, **Remove goal**, **Goal limit reached** and **Collected**. For each language, use the widest label and add space for icons, keycaps, padding and gaps between buttons.
2. Start with the actual parent container's width. Subtract the frame, gaps, other fixed controls and reserved text area. Estimate text width with `mouse_panel.buttonWidth`. It distinguishes narrow characters, wide characters and combining marks by code point. Verify the measurements with the in-game font.
3. If space is tight, simplify secondary decorations first, then scale down the entire contents of the button proportionally. If necessary, split the filter group across two rows. Recalculate the layout only when the viewport or language changes.
4. Names may be truncated if players can read the full name in the details. Button explanations can move to a hint or the body text. Keep harmful consequences, targets, quantities, plus and minus signs, and qualifiers such as “at least” visible. Wrap body text according to the conventions of each language.

### Interaction example

**Before the change**, selecting a row that supported **Preview pair** could temporarily insert that button. Moving to a row without a preview could then put **Remove goal** under the pointer.

**To test the fix**, keep the pointer still while checking four states in order. Start with a row that has a preview, then select one without a preview, a collected monster and finally a filter with no results. The first slot always holds **Preview pair**, grayed out when unavailable. The third slot shows the current goal action. The fourth always holds **Scan paddock**. Controller navigation skips disabled slots while the remaining buttons stay in their original positions.

## 06 Monsterpedia and reserves

### Use small portraits for recognition and large portraits for confirmation

| Area | Selected | Unselected | Collected |
|---|---|---|---|
| Left pane, first line | Name, lock icon, rank | Name, rank | Name, rank |
| Left pane, second line | Syntheses left, next step or obstacle | Family, note on special sources | Family, number currently owned |
| Right pane header | Monster, rank, syntheses left | Monster, rank, source or estimate | Monster, rank, registration or ownership details |
| Right pane body | Tasks, route, reserves, plan | Requirements, sources, available routes | Copies owned, reference information, relevant notes |
| Third action | Remove goal | Add goal or Goal limit reached | Collected, disabled |

Keep portrait frames, font sizes, baselines, row heights and rows per page consistent across all three lists. **Short lists may leave blank space below the last entry.** Use the same compact rows for both a long **Unselected** list and a handful of **Selected** entries. Keep each portrait frame in place if the image loads late, fails to load or has no monster to show. Track Monsterpedia registration separately from current ownership. **Collected · Owned 0** is valid.

### Layout calculations

[goalPitch](../mods/SynthesisAssist/Scripts/mouse_panel.lua) uses the following calculations in design units. The container determines page capacity. The data determines which rows to fill.

```text
For H ≥ 600, availableHeight = H − 364
For H < 600, availableHeight = min(H − 356, 236)
On the Monsterpedia page only, availableHeight = max(80, availableHeight − 32)
rowsPerPage = clamp(floor(availableHeight / 34), 2, 64)
rowPitch = clamp(floor(availableHeight / rowsPerPage), 34, 40)
rowButtonHeight = rowPitch − 2
```

| Window | Monsterpedia rows per page | Row pitch | Button height | Left / right portrait |
|---|---:|---:|---:|---|
| 760 × 440 | 2 | 40 | 38 | 26 / 42 |
| 920 × 560 | 5 | 34 | 32 | 26 / 42 |
| 1140 × 670 | 8 | 34 | 32 | 26 / 42 |

- In the left pane, use font size 12 for the name in a first line 16 units high. Use size 10 for supporting text in a second line 14 units high. At a row pitch of 38 or more, allow an optional 2-unit gap between lines. The right header is 46 units high. Fit long names within the title cell alone.
- After replacing a button's content, explicitly clear the new slot's top and bottom padding. At a pitch of 34, the button is 32 units high. The button style uses 1 unit each at the top and bottom, leaving exactly 16 + 14 for the two lines. Scale each line down proportionally within its own cell so every glyph remains visible. In a 26-unit portrait frame, center a 22 × 22 image with 2 units on each side.
- Keep the Monsterpedia footer buttons in the order **Preview pair → Plan tree → Goal action → Scan paddock**. Use a height of 34 and gaps of 8. The four widths together must fit within `W − 246`. Allow 32 for the frame, 12 after the summary and 24 for the three button gaps, leaving at least 178 for the summary. Keep the full rules available in tips and details.
- Offer **All ranks**, **X**, **S**, **A**, **B**, **C**, **D**, **E**, **F** and **G**. Allow any combination of ranks. Clearing the selection or choosing all nine restores **All ranks**. Store each category's query, ranks, page and selected entry separately. If a refresh invalidates the selection, fall back to a valid entry.
- Reuse the card and header dimensions in **Build & dex reserves**. On the second line, show the source of the reserve, goal, level and individual ID. **View goal** opens the corresponding Monsterpedia entry or build slot according to the source. With no plan or before a scan, keep the search bar, split panes, paging controls and action positions. Explain each state separately.
- Explain how to obtain monsters available only in the wild, as gifts or through events. Never offer an executable action when no synthesis route is available. Track targeting, spoiler consent and monster builds independently. A single switch cannot determine the other two states.

## 07 Monster builds

### One layout for four detail views

[build_browser.frame](../mods/SynthesisAssist/Scripts/build_browser.lua) lays out the frame and fixed controls. [build_overview.mount](../mods/SynthesisAssist/Scripts/build_overview.lua) supplies the content for one monster. Use the same frame for empty slots, saved builds, recommended teams and individual members of those teams.

| Top to bottom | H < 510 | H ≥ 510 | Rules |
|---|---:|---:|---|
| Header / portrait frame | 41 / 35 | 43 / 43 | Show the name and a secondary line. Include **Back to team** for members. Keep the icon slot when empty. |
| Three tabs | 23 | 26 | Give **Overview**, **Lineage & growth** and **Talents & gear** equal widths with gaps of 4. |
| Detail body | Flexible | Flexible | Only this area scrolls vertically. Give the three talent cells equal widths and wrap long translations inside each cell. |
| Footer tools / reference | 28 | 28 | Allocate width in a ratio of 2 to 1 with a gap of 4. Keep the reference button on the right and disable it when empty. |

**Overview**

Show the monster, estimated syntheses left, current status, next step and unmet requirements first. Include the target talents and the reason for the monster's place on the team. For saved builds, keep **Plan tree**, **Edit target** and **Stats & traits** in the footer. Place **Duplicate** and **Remove build** at the end of the scrollable overview, separate from the controls that start synthesis.

**Lineage & growth**

Show the primary stat, current and target lineage scores, enhancement progress, recommended size and personality. List the six stats in the order HP, MP, Attack, Defense, Agility and Wisdom. Distinguish the species' base caps, the individual's current unbuffed values, estimates, personal caps and shortfalls. In the plan tree, distinguish current lineage, the forecast for this batch and any parents or grandparents needed later. Keep tasks for leveling, seeds and personality books visible.

Use the same individual ID in **Current monster** and the plan tree. If the only data available is this batch's recipe, check the two actual parents. Use the parent of the target species if exactly one matches. If the individual cannot be identified, show **No individual confirmed yet**. For a known individual, mark any missing measurements **Verify**. Give **Batch forecast** and **Build requirements** separate sections. Reserve the success color for scores already achieved. For example, display **Batch forecast · Lineage 5/10** and **Target · Lineage 10/10** together with both labels visible.

**Talents & gear**

Let players open the unlock details for each talent. Label recommended gear, gear traits, innate traits and talent effects separately. Distinguish base traits at size S from additional traits at size L. Include unlock levels, uses and sources. Explain how to obtain missing co-op talents and make clear when rewards are random.

### Clicking and dragging

- Cancel a drag outside the slots and immediately click another member. Even if the input loop sees no idle frame, that click should select only the new member. A delayed release from the source, a held control after focus loss or a click through Mod Hub must never apply a build.
- Give reusable rows a shared background texture without a selection stripe. When details change, update the background color, existing stripe and focus together on the same row object. Hover changes only the background color. Gamepad navigation must leave only one selection outline. Never swap in a texture with a bright stripe when selection changes.
- During a drag, keep the portrait overlay 12 design units from the pointer and let input pass through it. Use a portrait size of 40 for one monster or 30 per member for a team. Show the destination slot number in green, **1–4** for a team and **×** for an invalid drop. Keep this feedback visible even with hover tips off.
- Mark valid drop targets in gold and temporarily suppress the source row's selection highlight. Restore it on cancellation or focus loss. On release, repeat the hit test in the same coordinate system. Remove the overlay when changing pages, opening Mod Hub or closing the window. Ignore delayed clicks.
- Reuse the overlay while the pointer is captured. Each frame, move it and update only targets that changed. Never scan all buttons on the page or force a layout pass. At high DPI, map desktop displacement to viewport coordinates. Replay the case where viewport coordinates stop updating at a nonzero position. Drag from #1 to #4 and verify that the portrait, highlighted target and saved slot agree.

| Starting point | Click or inspect with the gamepad | Drop on a valid slot | Without dragging |
|---|---|---|---|
| Recommended team name | Show tactics and members. | Apply the full team in its original order regardless of the slot number. | Choose **Apply team**. |
| Recommended member portrait | Show full member details. | Fill or replace one slot. | Choose #1 through #4 at the bottom of the member details. |
| Saved slot | Show progress for that slot. | Swap the two builds or move the build if the destination is empty. | At the end of **Overview**, choose **Move to** or **Swap** with the destination number. Disable the current slot and let the gamepad skip it. |
| Empty slot | Explain how to add a build. | Accept a drop here. | Select the slot and create a build. |

- [team_members.lua](../mods/SynthesisAssist/Scripts/team_members.lua) records the source on the initial press. Start dragging once the squared displacement reaches 36. Use the same coordinate system for press and release. Highlight only valid targets during a drag. Leave plans unchanged if the player drops on the original slot or outside the drop area, the pointer is lost or the window loses focus. On release, clear the press state and suppress delayed clicks.
- Use `buildApplyMember` for a single member, `buildSwap` for swaps and `buildApplyTeam` for a full team. Applying a team replaces all four slots. Require review if any slot already holds a build. Canceling must leave all four slots unchanged. Dragging must never start synthesis.
- The four tiles above the list mirror the slots as convenient drop targets. Avoid duplicate gamepad stops for the same slot. **Back to team** must restore the previous team and the member that had focus.
- Bind focus for slot actions to the current build ID. Swapping slots changes only the order of the builds. Use separate callbacks for empty slots, saved builds, recommended members and full teams. If a recommended portrait is missing, keep its 23 × 23 space and the gap of 6.
- Split the growth table into two stacked groups when the available width is below 380 for seven columns or below 440 for eight columns. The upper group lists lineage, current value and Lv.100 by stat. Repeat the stat names below with caps, gaps and seed counts. During leveling, give the current gap and the projected gap at maximum level separate columns. Prefix estimated quantities with **≈**, show **0** for a verified zero gap and use **Verify** when no estimate is available.
- **Star team** saves a preset as a favorite. Marking an individual as a favorite affects paddock protection. Use separate icons, labels and data for the two actions. Each check mark must reflect the planner's result for one individual. Never combine matches from several monsters of the same species. Assign a distinct individual to each repeated member of the same team.

## 08 Pairs and talents

| View | Layout and behavior | Regression checks |
|---|---|---|
| Pair preview | Keep **Select all** and its expand button. Size the categories to the measured width of the left pane. Wrap to two rows if necessary, preserving the order. | All six categories remain visible through the last item. Expanding the explanation leaves the toggle in place. Switching categories preserves checked pairs. |
| Offspring details | Show the offspring, goal and estimated syntheses left first, followed by inheritance, omitted talents, parents, SP and risks. | Selecting a different row on the same page updates only the card. If a complex offspring card fails to render, fall back to text and keep the window and selected row in place. |
| Pairing rules | Align the title, description and action columns. Wrap each description within its row. Use consistent feedback for saves and errors. | Test new long translations, reordered priorities, rapid key presses and leaving and reopening the page. |
| Talent reserves | Start with actual talents. Align exact tier counts, minimums and step buttons. Keep search and SP filters in place. | Switch among **All**, **Owned**, **Missing** and **Fusion**. Verify each filter supports the same edits and clearing an empty search restores the list. |
| Reserves, Locked parents | Give the reason for each protection. Offer release for locks from earlier versions. | Releasing a lock requires confirmation. A parent protected for another reason stays in the list. The gamepad cannot activate disabled controls. |
| Monster settings | Use the same controls, label styles and enabled appearance for switches in a group. Keep descriptions separate. | Make on, off and focus visually distinct. Each switch stays in its column after a change. |
| Plan tree, Stats & traits, Scouting guide | Identify the current monster and how to return. Reserve space in diagrams for the title, legend and readable step labels. | Check deep trees, missing ingredients, unavailable routes, completed tasks, missing portraits, long names and returning to the original position. |
| Search progress, Last batch | Show background search status without taking control away from the game when displaying details. Distinguish **Completed**, **Skipped** and **Needs verification** in the history. | Viewing history must never resume synthesis. Rescan after the paddock or rules change. |
| Guide, links, overlays | Provide the full text and a way back. Make both the button and URL open the external guide. Identify its language. | Bundled material remains available offline. Closing the guide restores the previous selection and draft. |

**Pair explanations**

Give the explanation its own scroll area when expanded or when a tip needs to stay visible. Where `pairSummaryHeight` applies, use 42 units. At H ≥ 600, increase the height to 58. A longer explanation must leave the button that opened it in place. If filters wrap to two rows, recalculate the space available by subtracting their measured height.

**Pair preview and batch review**

- At W < 920, stack each label above its count, allowing 16 units for the label and 18 for the count. In wider windows, use a single row 27 units high. Keep the preview height fixed when digit counts change or the player opens **Eligible parents**.
- Reserve enough space for the longer of the initial and reset labels for **Select all**. With no pairs checked, keep F9 visible but disabled and F6 in its usual position. Create placeholders only in the view, without generating execution commands. Even if the current category is empty, enable review according to the checked pairs across the entire batch.
- Keep the confirmation header and summary at fixed heights. Constrain both review tabs to the available row width. At W < 960, start a new row of detail statistics at item 4. Let the warning text scroll independently. Reserve the portrait width when images are missing to keep numbers and member names aligned.

**Talent reserves, individual protections and the build editor**

- Opening a talent shows its tier, costs, effects and related talents. Keep the list steady as edits invalidate the preview. Choosing specific talents belongs to **Monster builds**. Reserve edits must leave saved builds and any selected Monsterpedia goals intact.

- Keep search, SP thresholds, paging and the right pane in place as the results go from some to none. If nothing matches, disable and gray out actions that require a selection. Clear the previous selection and its details so edits cannot affect hidden rows. Keep the link to **Parent filters** available even when **Locked parents** is empty.
- Place the minus, minimum and plus controls next to the exact tier count. Label shared minimums explicitly. A change to a minimum invalidates the old preview while retaining the selected tier. Verify all tiers update together and that a separate fusion talent keeps its own value.
- When the two-tree filter is enabled, disable dependent route switches, tabs and edits for all input devices. Keep completed monsters, manual locks and talent minimums protected. Restore saved route settings when the filter is cleared.
- Leave room for the input field and **Search** when sizing the SP label and buttons. If space runs short, move the entire SP group to the next row. Subtract the space for the description, gaps and frame first. Divide the remaining width in proportion to the label widths and keep the last item within bounds.
- Give **Pause talent reserves** and **Enable reserves** the same width. Put the talent name on its own line in the minimum editor so the main heading and input hint stay in place. Above search in the build editor, show only the first line of the lineage summary. Keep the full information in tips and details.
- Reuse the current page capacity when searching or clearing a query at the same window size. On resize, recalculate pagination from the measured dimensions. Test all nine languages with multiple matches, one match, no matches and cleared filters in that order.

**Synthesis counts**

Use `short` and `label` from [synthesis_count.lua](../mods/SynthesisAssist/Scripts/synthesis_count.lua). For a given goal, the build slot, recommended member, Monsterpedia row, details, plan tree and pair preview must all read the same estimate.

| Available data | List text | Meaning in details |
|---|---|---|
| Estimate | ≈ 3 synth. | About 3 syntheses remain, including those planned for this batch. |
| Lower bound only | ≥ 2 synth. | At least 2 syntheses remain. |
| No scan / no reliable count after scanning | Scan needed / To verify | Keep the count unknown and explain the next step. |
| Verified zero | 0 synth. | Synthesis is complete. Scouting, personality books, leveling or seeds may still be required. |

Goals can share ingredients. Never add individual estimates to get a batch total or credit excluded pairs as progress. Each rescan uses the current paddock and rules. Restoring the UI selection must leave route priorities unchanged.

## 09 Input and focus

### Controls by task

Interpret each shortcut in the context of the current page. The table lists the defaults. Players can remap F5 and F6. See [main.lua](../mods/SynthesisAssist/Scripts/main.lua), [pad_input.lua](../mods/SynthesisAssist/Scripts/pad_input.lua) and [search_view.lua](../mods/SynthesisAssist/Scripts/search_view.lua) for the exact input handling.

| Task | Mouse / keyboard | Gamepad | Constraints |
|---|---|---|---|
| Switch tabs and subtabs | Click a tab. | LB / RB for tabs, LT / RT for subtabs. | The current view determines whether to switch subtabs or filters. Disabled controls cannot activate. |
| Select and inspect | Click a row, portrait or team name. | Move with the D-pad or left stick. Press A to activate. | Moving through the list updates only the details. B returns one level. |
| Read long content | Use the wheel or **Previous** / **Next**. | Scroll with the right stick or focus a paging button and press A. | Scroll details first. With the preview explanation expanded, scroll the area that has focus. |
| Change a minimum | Use the number field or step buttons. | Press A to edit, left or right for ±1 and A or B to finish. | Allow repeat input for number steps. Never repeat confirmations or destructive actions. |
| Toggle a selection or use a secondary action | Use the checkbox or Insert. | X | Toggle inclusion in the preview. In **Monster builds**, follow the action hint beside the focused control. |
| Show tips or help | Hover or open **Guide**. | Y for a tip, View for the guide. | Keep gamepad tips available when mouse tips are off. |
| Search or toggle the guide | With both parent slots empty, F6 searches. Elsewhere, if the paddock is readable, F6 opens plans and refreshes tasks. In the field, F2 toggles the guide and saves the setting. | Center the sticks and hold L3 alone for 1 second. Toggle the guide in the field or search at empty parent selection. | Prevent accidental activation while busy, during text entry or on unrelated screens. |
| Inspect the last batch | Choose **Last batch** or press F5. | Use the corresponding title bar control. | Reading history consumes no resources. |
| Review and run | Press F9 to open review, then click the confirmation separately. | Open review with Menu, move to the confirmation and press A separately. | Keep review, contribution details and execution as distinct states. |
| Go back or stop | Use **Back**, **Close** or F8. | B | During a search, B still belongs to the game. During synthesis, request a stop for the remaining pairs and verify any pair already submitted. |

**Planning only**

Outside parent selection, replace the pair preview with **Tasks** and keep **Pairing rules**, **Talent reserves**, **Monsters** and **Reserves** available. Open **Monster builds** first if the player has accepted spoilers. Refresh tasks when the player selects **Tasks** or presses F6 again. Disable **Last batch**, pair execution and automatic marking of favorites. On return to empty parent selection, recheck the save, individuals and rules. Show progress only when reliable data is available.

**Keyboard**

In ordinary lists, PgUp / PgDn move the selected row and F7 selects the first entry on the next page. Reports, the guide and the field scouting guide each use their own paging behavior. From the pair preview, Home opens **Talent reserves**, F2 opens **Locked parents** and Tab opens reserved materials when present. On the rules page, Home restores the default priority order. F6 follows the current task. Label only the action available in the current context.

**Gamepad**

With both sticks centered, holding L3 alone triggers one action at the 1-second mark. It starts a search at empty parent selection. When the player can move freely in the field, it only toggles the task list. Use F6 on the keyboard to open plans. Releasing early has no effect and holding longer never repeats the action. During a search, the player can release L3 and tap it again to cancel.

In the field, F2 and L3 share the persistent **Keep scouting guide visible** setting in F4. Preserve the choice across menus, task refreshes and game restarts. After switching input devices or reconnecting a controller, the first A or X press only reveals focus. With a tip open, the first A, B, X or Y press dismisses the tip without activating the control underneath.

### Focus rules

1. Call `pad_focus.row` and `add` in visual reading order. Give rows stable keys such as `row:<id>`, `buildSections`, `details` and `footer`. Record the object, row and column. Never identify rows by translated text or stale widget pointers.
2. Move left and right between actions in a row and up and down between available rows. Restore the same object and column when possible, then fall back to the nearest valid entry. With no results, keep search or filters reachable. Scroll the list only when gamepad focus moves beyond the visible page.
3. Allow focus to enter member details and return to the original portrait or member on exit. When switching detail tabs, keep focus on the active tab. Restore the parent view's draft and position after viewing a talent, plan tree or help.
4. Default dialogs to **Cancel**. Redrawing, moving vertically or changing the source must never shift focus onto a destructive confirmation. Require a deliberate horizontal move to the confirmation followed by a separate press.
5. Discard old presses after menu changes. Wait for input to return to neutral after Mod Hub covers the window, focus is lost, a controller disconnects, the map changes or input sampling stops. Background searches must leave game menu focus alone.
6. When the player presses up or down on a button within a row, first align the right pane, current row and focus with the same new object. Never run the previous row's action. Keyboard paging and F7 skip disabled entries. Keep the original page number if no valid target exists.

### Mouse rules

- Record the source on press and validate the target on release. Moving outside cancels the click. Dispatch at most one action per frame. A long press, double-click, redraw on release or stationary pointer over a newly created control must never trigger an extra action.
- By default, show a tip after the pointer rests for about 0.52 seconds. Restart the timer if scrolling changes the item under the pointer. Dismiss the tip on focus loss, dragging, closing or a change of modal dialog.
- Switching between mouse and gamepad changes only the current input hints and focus styling. Rebuilding a widget must never reclaim input automatically.
- Recover a missed click only on the same navigation control and only where explicitly allowed. Never infer clicks for confirmation, protection or execution. The hit area and label must agree on whether the control is disabled.

## 10 State and safety

### States and available actions

| State | What the player sees | Available actions | Prohibited behavior |
|---|---|---|---|
| No scan yet | **Scan needed** and an explanation that paddock data is required. | Scan or go back. | Show **0 synth.** or claim there are no goals. |
| Scan in progress | Current phase, elapsed time and how to cancel. | Keep browsing or cancel the search. | Let progress updates take focus or start another search. |
| No plan | A message that there are no goals yet and where to add one. | Open **Unselected** or **Monster builds**. | Delete existing settings or collapse the entire frame. |
| No filter matches | A no-match message with the original filters intact. | Clear, reset or switch categories. | Apply the current action to a selection from another category. |
| Currently unavailable | A disabled control in its usual position and a tip explaining the requirement, count or conflict. | Inspect the reason and address the requirement. | Substitute an unrelated action in that position. |
| Missing information | **To verify**, a text fallback or a placeholder for a missing image. | Continue browsing or go back. | Hide the entire mod or invent values. |
| Manual tasks only | The specific item, stat, training task or source. | Check tasks, level up, use a book or supply seeds. | Consume a completed monster again to change its personality or raise its six stats. |
| Paddock changed | A notice that the data is stale and a new scan is required. | Keep the player's goals and recalculate. | Run synthesis using outdated individuals or a previous confirmation. |
| Execution error | Separate lists for **Completed**, **Skipped** and **Needs verification**. | Inspect history and resume according to verified status. | Treat an unknown outcome as success or resubmit a completed pair. |

### Reporting build completion accurately

- **Build match** uses the planner's result for a single individual. Check species, required talent tiers, both requested lineage targets and any applicable enhancement requirements. Show the actual target denominator for that monster and primary stat. Never assume a lineage target of 10 for every stat or an enhancement target of +100 for every rank.
- **Growth progress** lists level, current values and caps for all six stats, Lv.100 estimates and seed shortfalls separately. Give a book task for the recommended personality and guidance on adjusting size. Exclude gear recommendations from the build match. A monster can be **Bred** while some of its six stats remain below their caps.
- **Protection status** distinguishes reserves, protection for completed monsters, in-game favorites and starred teams. Show success only after verifying the corresponding data. Each match indicator must identify the monster and explain the match. A single lock icon in one color cannot convey every state.
- **Route priority** belongs exclusively to the planner. Selected, unregistered X goals take priority. If ingredients are missing, reserve at most one individual per goal. With all ingredients available, reserve the quantities the recipe requires. Release the corresponding reserve on registration. Each scan uses the current paddock and rules. Switch to a better feasible route and keep the previous route on a tie. Restoring UI focus must never reinstate stale results.

### Actions and their consequences

| Level | Examples | Requirements |
|---|---|---|
| Read only | Browse teams, consult reference material, open review. | Leave plans, the paddock and the batch unchanged. |
| Plan change | Switch filters, check a pair, edit one slot, drag in one member. | Identify the target and outcome. Route changes through a single commit path. Allow the player to go back with an uncommitted draft. |
| Overwrite or consume | Apply a full team over saved builds, delete a build, consume parents. | State the scope and follow the applicable review or confirmation process. Canceling must have no side effects. |
| Already submitted | Request a stop after synthesis starts. | Show what has changed and what happens next. Never promise to undo the action. |

In batch review, keep losses on the left and gains on the right in equal-width columns. Calculate net changes across the entire batch. Distinguish zero net change from no matches after filtering. Count each reserved copy used separately and keep that count visible across tabs and SP filters. Let players expand a talent to see the pairs involved. Show reserve use even if another pair restores a copy of the same talent. Make the tabs 27 units high and center their labels vertically. Size the confirmation button for the longer of the standard label and the label for using reserves. Always default focus to **Back**.

Batch confirmation must use the individuals, counts, goals and SP just reviewed, along with the risks of consuming favorites or the last copy of a talent. Opening contribution details must never start synthesis. A favorite can proceed through the existing confirmation flow only with explicit approval and an identity match against this review. Never approve an identity change, protection conflict, stale acknowledgment or unrecognized dialog automatically. See the [favorite consent tests](../tests/test_favorite_consent.py).

## 11 Copy and localization

### Language selection and switching

- Put **Auto (game)** first under **F4 → Mod Hub → Synthesis Assist → Settings → Language** and select it by default. Read the game's text language once the game loads. If a valid value is temporarily unavailable, keep the current display language. A manual selection survives restarts and changes to the game's language. Only **Auto (game)** restores synchronization. Each mod saves its own setting.
- Mod Hub stores `auto` or one of the nine language codes. For a legacy `game language/assistant language` setting, migrate matching codes to automatic mode. If the codes differ, keep the one on the right. Treat a single saved code as a manual selection. Use tab aliases to keep the current settings page open across language changes. Preserve shortcuts, task visibility and other preferences.
- When the display language changes, save the draft rules, close the old preview, clear the old language indexes and refresh task text. Invalidate all previous confirmations. During a batch, keep the original language until the batch ends, then apply the last selection. Use the same language for the completion notice and the report shown on return to the workspace.
- Test first load, a temporarily unavailable game language, manually selecting the current language, switching back to automatic mode, migration across restarts, reactivation after disabling the mod and changing the selection during a batch. See the [Mod Hub integration checks](../tools/check_synthesis_hub.py), [switching tests](../tests/test_synthesis_shortcuts.py) and [batch entry tests](../tests/test_entry.py).

### Writing guidelines

- Use a verb and an object for short labels such as **Add goal**, **Remove build** and **Scan paddock**. State a result or the next step in status text, as in **Registered**, **Improve lineage** or **Train to Lv.10**. **Cancel edit** discards a draft, **Remove build** deletes a plan and **Cancel search** stops a search. Keep these actions distinct instead of labeling all three **Cancel**.
- Lead with what the player can do, then explain why. Give the object and quantity priority inside a panel. Put longer explanations in the details pane or scrollable help. Keep full instructions off narrow buttons.
- Use **Monsterpedia**, **Monster builds**, **Plan tree**, **Lineage**, **Personality**, **Size**, **Enhancement**, **Reserves**, **Favorite** and **Star team** consistently. Label rank A, size S, enhancement +70, level Lv.100 and skill points (SP) separately.
- Give numbers a unit and a range where relevant. Examples include **At least 2 syntheses left**, **Wisdom lineage 7/10** and **Lv.100 · 4/6 stats currently at cap**. Use **To verify** for missing data. Show 0 only for a known zero.
- Keep the meaning consistent across tooltips, buttons, gamepad prompts, help and text fallbacks. A link button and its displayed address must lead to the same destination. Make instructions available outside tooltips.

### Translation workflow

The nine language codes are `en / fr / it / de / es / zh-Hans / zh-Hant / ja / ko`. The UI resolves them through [synth_locale.lua](../mods/SynthesisAssist/Scripts/synth_locale.lua). Reuse existing keys where possible. At each call site, supply stable, double-quoted Simplified Chinese and English literals. The example uses Lua Unicode escapes for the Simplified Chinese key for **Add goal**.

```lua
local locale = require("synth_locale")
local tr = locale.t
local action = tr("\u{52a0}\u{5165}\u{76ee}\u{6807}", "Add goal")
local estimate = require("synthesis_count").label(n, lowerBound, scanned)
local key = locale.keys("F6")
```

1. [synth_traditional.lua](../mods/SynthesisAssist/Scripts/synth_traditional.lua) uses Simplified Chinese keys. [synth_translations.lua](../mods/SynthesisAssist/Scripts/synth_translations.lua) uses English keys with values in the exact column order **fr, it, de, es, ja, ko**. Update all nine languages together in any existing feature-specific translation tables.
2. Preserve the number, type and order of placeholders. Translate the whole sentence before formatting it. Avoid assembling other languages from Chinese or English fragments. Show the current mappings for F5 and F6 on keycaps.
3. Reuse `mouse_panel.searchText` to handle common Latin accents, combining marks and full-width characters in searches. Use localized game data for display names. Keep a safe fallback for unreadable names and use raw IDs to verify identity.
4. Test long translations in narrow windows first in French, Italian, German and Spanish. Then check Chinese, Japanese and Korean fonts, full-width characters and mixtures of numbers and English text. Include long monster names, key combinations, all three talent slots filled and multi-digit values. Never estimate slot width from a string's byte count.
5. **Run the language change logic only when the display language changes.** Follow the existing sequence for handling edits, deferring changes during a batch, closing windows in the old language and invalidating the relevant catalog and search caches. Row selection, scrolling and focus changes must never trigger this sequence.

## 12 Implementation guide

### Where to make a change

| Change | Start here | Side effects to avoid |
|---|---|---|
| Navigation and page models | `workshop_ui.workspace`, [wanted_view.lua](../mods/SynthesisAssist/Scripts/wanted_view.lua), [build_view.lua](../mods/SynthesisAssist/Scripts/build_view.lua) | Changing application state while rearranging buttons or forcing missing data into an empty array. |
| Columns, row heights and pagination | `mouse_panel.window / fitRows / goalPitch / measurePairs / pairFilterLayout`, `search_view.placeWindow` | Recalculating the layout for each record or overwriting current measurements with those of a previous window. |
| Headers, rows and buttons | `search_view.header / segments / buildSearch / goalDeck / button`, `glass_workshop.decorate` | Creating a second set of controls that bypass focus, tooltip or disabled-state registration. |
| Row selection and partial updates | `search_view.selectRow`, `detail_region.mark / swap / attempt` | Rebuilding the entire window for an ordinary selection on the same page or keeping stale button references. |
| Arrow keys, gamepad and overlays | `pad_focus.row / add / bind / move`, `search_view.handlePad`, [hover_panel.lua](../mods/SynthesisAssist/Scripts/hover_panel.lua) | Passing the same confirmation to the game or treating pointer position as a selection request. |
| Builds, portraits and dragging | `build_browser.frame / tabs / talents`, `team_members.tick / drop` | Replacing a build on a single click, changing row spacing for missing art or writing a whole team into one slot. |
| Confirmation and execution | `mouse_panel.action / confirm`, dispatch in [main.lua](../mods/SynthesisAssist/Scripts/main.lua) | Letting controls execute actions directly, rewrite receipts or bypass protections. |
| Translations, icons and themes | `synth_locale`, `panel_skin`, `glass_workshop` | Hard-coding colors, font size overrides or translation column order on individual pages. |

The module-qualified names in this table include functions local to each file. Callers outside the module may use only its exported interfaces.

### Prevent flicker when selecting another row on the same page

```text
Receive a selection request
  → Check the current window, object ID, disabled state and confirmation state
  → Save the draft and scroll position, then generate the selected details as needed
  → For the same row and tab, restore row focus and stop
  → If both rows are visible, build the new right-hand card and replace the details region
  → Update row highlighting, the selection bar, focus, tooltips and available actions
  → Redraw the page only if a page change is necessary or the partial update fails
```

- Reuse the window, left list, search field and input interception layer on the same page. Unregister the old card's buttons, fields, tooltips and focus rows together. If registration fails, roll back first to prevent duplicate actions and focus on removed controls.
- If the new card's advanced controls are unavailable, try a safe text fallback first. Log the affected object and error location. Keep **Close** or **Back** accessible and prevent the click from reaching the game.
- During a drag or a sustained press, handle the release before applying size and pagination changes. Once the page has been measured, avoid rebuilding it on every frame's layout report. After a manual page change, late measurements must never pull the player back to the previous selection.
- Bind data by stable ID. Use row numbers only for display. Keep separate caches across frames for layout measurements, search text indexes and actual search results. Row selection, detail views, tooltips and scrolling must never trigger a full paddock scan. Use the existing invalidation and recalculation logic when the paddock, rules, Monsterpedia or language changes.
- Carry only completed search data across map changes. When the player reopens synthesis, verify the game instance, save, paddock individuals and rules before creating a fresh preview. Discard the old page, checkbox edits, focus and execution confirmation.
- When a talent must come from an unavailable external source, prioritize **Need talent** and explain how to obtain it in the build slot, plan tree and scouting guide. Keep this status visible while preparing other talents separately or deselecting ingredients. If the player already owns the source but its level is too low, keep showing the training task.

### Example of adding a task hint to the Monsterpedia

1. Add a short status and an expandable full task to the row model in `wanted_view`. Handle missing data for special sources explicitly.
2. Reuse the second line of the left row and the task area on the right. Keep the 26-unit portrait cell, the 16 + 14 text area, the right header and the four footer cells. Put the full explanation in the body.
3. Use the shared translation, tooltip and gamepad detail handlers. If an action is unavailable for a goal, disable its existing cell and explain why.
4. Test ordinary, special, obtained, empty-filter and missing-portrait cases together. If a third line is essential, first update the density rules for the whole list, the available height, the tests shared by all three categories and this specification. Keep row heights consistent across categories.

## 13 Regression and acceptance checks

See the [Synthesis Assist audit](synthesis-audit.md) for checks across pages. Pass only the view position and target ID between **Completed**, build slots and the item page. Verify the individual again on return. If the previous filters hide that individual, give the target priority. Switching builds or opening a comparison must never generate tasks. After a shortcut change, show the new binding the next time an action prompt appears. Leave nicknames and original guide text intact.

### Repeatable checks

Run these commands from the repository root. Offline tests use Python, Lupa and Lua 5.4. Integration tests with controls require Mod Hub's `mh/ui.lua`. The full native suite requires MSVC x64, the Windows SDK and the dependencies prepared as described in the [build instructions](building.md).

```powershell
# Replace this path with your local Mod Hub Scripts directory
$env:DQM4_HUB_SCRIPTS = 'C:\path\to\ue4ss\Mods\ModHub\Scripts'
if (-not (Test-Path -LiteralPath (Join-Path $env:DQM4_HUB_SCRIPTS 'mh/ui.lua'))) {
    throw 'Missing Mod Hub UI fixture'
}

# Monsterpedia, pagination and build details
python -B -m unittest discover -s tests -p 'test_mouse_panel.py'
python -B -m unittest discover -s tests -p 'test_paged_layout.py'
python -B -m unittest discover -s tests -p 'test_build_card_layout.py'

# Full suite and documentation link checks
python -B -m unittest discover -s tests
python -B tools/check_release.py
```

`check_release.py` verifies both release archives and source files. After a runtime change, follow the build instructions to prepare matching versions and packages. Changes confined to this specification or the tests require no repackaging. Record actual results, elapsed time, skipped checks and reasons. A check skipped for a missing dependency never counts as a pass.

| Area | What to verify | Tests |
|---|---|---|
| Workspace | All nine languages at minimum, default and wide window sizes. Clear search, edit minimums, lock a monster route, switch rules, deselect the last pair and restore it. | [Layout and input simulation](../tests/fixtures/workspace_layout.lua), [input switching](../tests/test_ui98_input.py) |
| Builds and review | Swap slots with the mouse, move into an empty slot with a gamepad, check growth table columns, review tabs and warning placement, and verify that canceling executes nothing. | [Slots and growth](../tests/test_ui98_build.py), [two-line layout and individual verification](../tests/test_ui100_cards.py), [batch review](../tests/test_review_layout.py) |
| Monsterpedia | Row spacing, portraits, main heading, button width and order, pagination and gamepad prompts for each language, size and state. | `test_catalog_layout_contract` in [test_mouse_panel.py](../tests/test_mouse_panel.py) and [synthesis_layout.lua](../tests/fixtures/synthesis_layout.lua) |
| Height changes | At every integer height from 440 through 1080, Monsterpedia and Reserves must fit whole rows. Capacity must never decrease as height increases. | `test_catalog_layout_depends_on_viewport_not_filter_or_count` |
| Monster builds | Shared frame, read-only browsing, member drag and drop, team actions and gamepad back navigation. | [Cards](../tests/test_build_card_layout.py), [drag and drop](../tests/test_member_drag.py), [navigation](../tests/test_build_nav30.py) |
| Lists and details | Preview categories, talent row spacing, empty states and offspring card rendering failures. | [Pagination](../tests/test_paged_layout.py), [offspring fallback](../tests/test_offspring_recovery.py) |
| Focus and input | Disabled controls, first press, device changes, hover and back navigation. | [Focus](../tests/test_pad_focus.py), [input](../tests/test_pad_input.py), [tooltips](../tests/test_hover_panel.py) |
| Localization and art | Keys in all nine languages, placeholders, following the game language and asset integrity. | [Strings](../tests/test_manual_languages.py), [language](../tests/test_game_language.py), [icons](../tests/test_glass_art.py) |
| Protections | Review, cancellation, the identity of favorite parents, rescans and stale caches. | [Batch review](../tests/test_batch_review_entry.py), [favorites](../tests/test_favorite_consent.py), [cache](../tests/test_room_scan_cache.py) |

The **Monsterpedia comparison matrix** covers 9 languages × 15 sizes × 9 states, for a baseline of 1,215 cases. Compare layout constraints only within each language and size combination. Goal text, button labels and availability may change. Cover normal and missing portraits, a single-pair preview, other categories, no matches, returning to the page, relaxed rules, no selected goals and all entries registered. Add corresponding samples whenever a breakpoint changes.

### In-game acceptance checklist

Simulated controls can verify size constraints and event dispatch. Record actual Slate text clipping, textures, mouse capture, physical gamepad input and input reaching the game behind the UI separately. For a UI-only check, stop at the review page so no parents are consumed.

- [ ] Check narrow, default and wide windows at 720p, 1080p and high DPI or 4K. Drag all four edges and the corners, then close and reopen the window. Verify that its position stays fixed.
- [ ] Cycle through the three Monsterpedia categories. Test with and without a single-pair preview and with filters that yield no results. Keep the pointer over the same button and check its bounds, label, enabled state and tooltip.
- [ ] From **Reserves**, open a Monsterpedia goal or build, then return. Check the search, rank, page number and selected individual. Verify that the messages distinguish a pending scan from a completed scan with no results.
- [ ] Switch among all four talent filters, edit minimums, inspect SP details and return to the selected row. Move through 20 consecutive rows with the mouse and another 20 with the arrow keys. The left list, header and background must stay steady. Long text on the right must scroll.
- [ ] In **Monster builds**, inspect an empty slot, a saved build, a whole team, a member and the stats card in sequence. Use test builds to drag in a single member, swap slots, cancel by dragging outside, cancel a whole-team replacement and distinguish two individuals of the same species. Clicking a portrait must leave the slots unchanged.
- [ ] In one batch, select both ordinary offspring and offspring with lineage or seed hints. Open review with **F9**, inspect talent details and cancel. Verify that the selection remains, no parents are consumed and the window stays open.
- [ ] Finish a search, close and reopen the window, then change maps and reopen it again. Check for `hit` and `travel-hit` in the log. Switching saves must discard old results. While preparing other talents, check prompts for missing egg and scouting sources. Obtain the missing sources and verify that a rescan updates the prompts.
- [ ] Test the first gamepad press, holding a button, repeated back presses, **Y** hints, disconnecting and reconnecting, switching to the mouse and returning from the Mod Hub overlay. Check for trapped focus, duplicate actions and input reaching the game.
- [ ] Check both themes, long translated names, missing portraits, disabled controls and offline use. Objects and actions must stay clear without artwork. Fix any hidden risk notices, clipped keywords, displaced buttons or incorrect confirmations.

### Recording results

For each issue, record the version, actual window width and height, game resolution and DPI, language, theme, input device, initial selection, shortest reproduction steps and expected result. For layout issues, capture the same window before and after the change. State the scope covered and mark the result **Automated checks passed**, **Passed in game**, **Pending in-game verification** or **Failed**.

### 3.2.8 Planning across generations and scouting tasks

- First check pairs that can meet the goal this generation, either immediately or after training. Compare all six projected seed gaps under the target configuration. Recheck each generation. Never subtract the same training savings again in later generations.
- When training can reduce the gap, name the parent and target level in the task. If the original individual beats the pair's best possible result, recommend changing parents and explain the seed cost. Show a verification prompt when data is missing.
- Show both proposed parents before confirmation. Verify that the replacement matches the correct slot and the locked original stays excluded.
- Load bundled translations for in-game help, strategy guides and acquisition notes in the chosen language. Check new guides for entire source passages left in another language. External sites remain unchanged.

### 3.2.7 Reserves and items

- Place **Reserves** to the right of **Monsters**. From the preview, **Tab** opens reserved materials directly. For a shared parent filtered by Monsterpedia goal or build, the details action must open the corresponding source.
- Pin **1. Monsterpedia**, **2. Builds** and **3. Talents** at the top of **Pairing rules → Synthesis priorities**. Give unregistered X-rank Monsterpedia goals priority. Allocate the remaining parents to builds and check talent minimums. Moving entries up or down and restoring defaults affect only the five ordinary criteria below.
- Keep the first two switches in sync with **Monster settings** and the third with talent reserves. Pausing builds preserves plans. Pausing talent reserves preserves custom minimums. Completed individuals and manual locks stay protected. Clear the old preview and recheck the paddock after any switch changes.
- After focus returns, a single click must open or leave the item list from both **Completed** and **Monster builds**. Require an explicit action to consume an item. If the same button receives both press and release but misses activation, show only a confirmation dialog naming the individual and item. If stock changes, refresh the quantity, explain the change and wait for another manual action.

### 3.2.6 Completed and Monster builds

- Save the comparison build per individual. After paging, changing monsters, returning to **Auto match** or restarting, the list and detail portraits must refer to the same build and update colors, check marks and gear badges together. If no talents match, fall back to **Custom**, keep the original portrait and all six stats, and hide comparison badges.
- Display both lineage targets in team and member guides. A protected slot below its secondary target shows a warning and **New copy**. Opening a comparison never changes the archive. Check the new request after removal of a slot and after a restart.
- Keep training tasks for eligible parents and show the actual book or size item for each verified build birth. When stock runs out, the task names the missing item. When automation is disabled, the task names the manual step. A common synthesis row cannot consume an item. Protect stock promised to later selected final births. Check available stock before allocating SP and before submitting the next pair.
- Cover these behaviors with `test_completed_badges.py`, `test_raise_another.py` and `test_click_recovery.py`. The item page must verify the actual individual and inventory. Never replay item use after losing focus.

### 3.2.5 Single clicks and focus in the F6 window

- Pressing an unfocused control inside the window can briefly move keyboard focus away from the assistant. Handle the current gesture first and preserve any complete click the button has received. Losing keyboard focus alone must never clear clicks across the page, force a wait for another release or simulate confirmation.
- Test ordinary presses and releases, quick clicks completed between frames, clicks delayed by one frame and switching between mouse and gamepad. A leftover release after an **F4** overlay, the pointer leaving the window or an interrupted drag must never trigger a new action. Hovering cannot complete an unfinished synthesis confirmation.

### 3.2.4 Recommended team portraits and selection feedback

- Keep portrait space fixed. Show training progress in the upper left and gear independently in the lower right. A blank upper corner means no individual is available for that slot or a scan is pending. A blue plus means the species matches but talents are missing. An orange check means all talents match but training or verification remains. A green check requires all target talents, primary and any requested secondary lineage, rank enhancement, personality and size to match, with all six measured unbuffed stats at their caps at Lv.100. Count green checks for the team's **Fully trained** total.
- For a matching individual, a blank lower corner means the assistant verified that no accessory is equipped. A gold gem requires that same individual to wear the recommended crown at ++ with both traits in either order. A cross indicates a mismatch and a question mark indicates insufficient data. Refresh with **F6** after changing gear. Use a distinct individual for each slot within a team. Other teams may compare the same individual again. Team comparisons are read-only. Badges must leave reserves, completion locks, pairings and items unchanged.
- Limit badges to the two portrait corners. Give them no extra click area, focus stop or drop target. Use 10 units for small badges and 11 for large ones. Fall back to text symbols when textures are missing. Hover tips, team details and member cards must give the same explanation. Never replace the member's own stats or gear with those of another individual in a projected build.
- Apply the chosen theme to the guide background, position indicator, focus and body text together. Reuse a fixed list background texture and change only its tint when switching. The priority explanation under **Pairing rules** follows the current row. Give checked draft values and the current browsing focus different markers. The header and Mod Hub must show the same version.
- Run `test_team_badges.py`, `test_build_teams.py`, `test_roster_build_traits.py` and `test_list_selection.py`. Cover duplicate individuals, reordered accessory traits, empty gear slots, read failures, all nine languages, wide and narrow layouts, gamepad and mouse switching, and texture fallbacks.

### 3.2.3 Monster navigation and lists

- Keep the **Monsters** tabs on one row in the order specified in section 02. Give each tab a weight of 1 and 2 units of padding on each side. Use shorter labels for long translations when space is limited and retain full tooltips. **LT / RT** cycle in visible order. The item page highlights its source tab.
- Give **Completed** and **Add from paddock** half the width each. Use separate columns for portrait, name, level and ID. Let the name column resize with the window and keep full details available when space is tight. Give the current level priority in the scouting guide.
- Restore the old row's unselected background immediately when the selection changes. Hovering, leaving the row, switching to the gamepad, paging, changing categories or rescanning the same page must never repaint the previous focus as selected. See `test_list_selection.py` for textured and fallback styles.
- Changing a comparison manually changes only the build on display. Identify the original archived build separately in any shortage notice. Bind **New copy** to the verified individual and its linked slot. A comparison choice never changes the target used by this action.

### 3.2.1–3.2.2 Tasks and review

- In the field, **F6** only plans. If new training results arrive while the task list is open, update it in place when input is idle. Preserve focus and scroll position. Continue refreshing the hidden guide and respect the **F4** visibility setting.
- Keep progress that concerns only lineage, enhancement or pending verification in the details pane. For training tasks, show the current level and estimated target. Identify the actual parents for each alternative pair. Recalculate from measured values when the target level is reached.
- **Seed budget** offers **Best range** by default and **Ignore** for no limit. Saved Zero preferences migrate to Best range. Keep display positions separate from storage codes. Separate current values from level-cap projections. Automatic use of personality and size items remains subject to each item's own switch.
- Show reserve risks, losses and gains on the same review page. Keep warnings for actual use of reserved copies visible even when the net change is zero.

### 3.2.0 Item use and build training

- Pin **Use items** to the upper right of the build slot. Enable it only for a verified individual ID. Recommended teams are read-only. **Completed** and **Add from paddock** share an action at the bottom. Manual item use requires no prior lock.
- On the left, filter current stock by size items, personality books, seeds and fruit. On the right, show the individual's ID, size, personality and selected item. Use one item per press. Keep a depleted row in place and disable it so repeated input cannot consume an adjacent item.
- On a gamepad, move right from the current row to **Use one**. Press **A** to use the item or move left to return to the same row. Recheck identity and inventory when switching individuals. Stop and request verification if the result is uncertain.
- In **Monster settings**, provide separate controls for lineage and enhancement, training parents, automatic SP allocation, automatic size adjustment and automatic personality adjustment. Allow matching items in the bag at any story stage. Switching comparisons on **Completed** must preserve the automatic training target. For missing items, show the item, shop availability after story completion and how to check again. Never buy items automatically.
- Cover individuals of the same species, empty inventory, using the last copy, restocking, insufficient points, incomplete story progress, formation overflow, interrupted input and narrow and wide layouts in all nine languages.

### 3.1.0 Completed and comparisons

- Place **Completed** between **Monster builds** and **Monster settings**. Use the same left pane for locked individuals and paddock individuals available to add. Make copies of the same species distinguishable by name, level and individual ID. Preserve search, pagination and single selection.
- Pin the individual header, lock and favorite status, same-species build selector and footer actions in the right pane. Only the middle comparison of talents, lineage, personality, size, six stats and accessories scrolls. Show automatic or manual mode, team name and build number. On a gamepad, move up or down between regions and left or right between buttons. Execute only on confirmation.
- Distinguish meeting the breeding requirements, adding a completion lock, marking an in-game favorite and reaching **Fully trained** status. Using a book, changing teams, switching comparisons or disabling favorite protection must leave the completion lock intact. Manual removal requires confirmation. Canceling keeps the individual protected. Removal preserves the favorite flag and prevents automatic reentry.
- Run `test_completed_view.py`, `test_completed_compare.py`, `test_completed_protection.py` and `test_completed_store.py`. Cover duplicate species, pending favorite updates outside synthesis, switching saves, cancellation, reloading after restart, a confirmation targeting the wrong individual, stale preview invalidation and no available build for the same species.

### 3.0.8 Column alignment checks

- Share column widths across lists in the same group. Left-align team names at the same starting position and reserve a separate cell for the star. Keep four cells each for sizes and portraits. Only real members receive focus, clicks and drag-and-drop actions. Column positions must stay fixed when alternating between two L members, one L with two S members and four S members.
- Give labels, values and units separate columns. Align values by column and scale long names only within their own column. Never use spaces for alignment. Align the scaling box and its text in the same direction. Center buttons and fixed grids. Left-align list text.
- Keep headings, SP, levels, counts, all six stat values and footer actions anchored when changing language, filtering, scrolling or losing a portrait. Mouse hit areas must match the highlights. Gamepad navigation skips placeholder cells.
- After updating team data, run `test_team_catalog`, `test_build_teams`, `test_team_alignment`, `test_text_alignment` and `test_member_drag`. Check system scaling, focus and long text boundaries in game as well.

## 14 Change template

Copy this template when submitting a UI change. Fill in only the applicable fields. For changes to the specification, document the old baseline, new baseline and reason for the change. Add a regression test that reproduces the original issue.

```text
Version and scope
Player action to support
Original issue and shortest steps to reproduce it
Updated entry point and return path
Fixed positions and areas that can change
Dimensions and breakpoints, old values → new values
Empty states, missing art, long text and error fallbacks
Mouse, keyboard, gamepad and input switching
Read-only actions, write targets, confirmation and cancellation
Translation keys, verification in all nine languages and themes
New or updated tests
Automated results and skipped checks
In-game results and pending checks
Installation scope, backup location and rollback procedure
```

### Maintenance

- When code changes an entry point, control size, shortcut, confirmation behavior or the meaning of a displayed value, update this file, its tests and affected player guides together. Documentation-only clarifications require no runtime version change.
- Keep interaction requirements in this file, usage instructions in the [player guide](synthesis-assist.md), tool dependencies in the [build instructions](building.md) and verification results for each version in the [release audit](release-audit.md).
- Run `./tools/render_synthesis_ui.ps1` in PowerShell 7 to generate an offline copy. Edit this Markdown source when changing the specification. Exclude the generated file from game packages.

## Parent selection and past build records

Test partners of every rank from G through X. Include a lower-ranked partner that improves more of the target stats than an eligible S or X partner. Check the six stat gaps, both lineage targets, talent inheritance and enhancement against the live roster. Show training levels only for parents that a plan can use. Reject any parent locked for another goal.

When an eligible unlocked parent can take a species detour, show the intermediate, proposed return partner and projected seed gap. Require a verified offer before each birth. After the first birth, rescan the current roster. The recorded cost can inform a later comparison only if the actual offspring matches. An intermediate never gains a completion lock merely for taking part in the route.

Load a plan saved during a species change in an earlier version. Verify that it retains the target species and talents, clears stale return-parent requirements and excludes the old protected individual from the new request. A historical receipt can explain a past birth. It cannot grant a new permission to use that parent.
