# Mod development and acceptance standard

Apply this standard to Synthesis Assist, Minimap Explorer, Game Pace and Party Swap. Use it as the starting point for new mods. Each mod must work independently and coexist with the others.

The current test environment uses the Windows Steam game 1.0.1.0, UE4SS 4.0.0 and [stock Mod Hub 1.3.2](https://github.com/OneCritNick/DQM4-ModHub/releases/tag/v1.3.2). Test stock Hub first, then repeat with the local translation. Public downloads must work with stock Hub. Repeat both checks when adopting another Hub release.

## Latest incident first

Before general QA for each update, replay the latest failing data on the candidate. Preserve the relevant settings, inventory, journal and roster in an offline copy. Record missing fields and assumptions. Exercise the original failure and its next action, including another search, restart and migration where applicable. A dead end must give a truthful reason and release speculative holds. Keep real data outside version control and add a portable, anonymized regression. Replace local replay evidence on every relevant source change. Never waive a failing incident because a larger suite passed.

## Adding a mod

1. Choose a stable mod ID. Keep runtime files in `mods/<ID>/`, native sources in `native/<ID>/` and the player guide in `docs/<archive-stem>.md` using a lowercase filename. Give each mod its own settings and state.
2. Document which game screens the mod owns, when it must release input and what changes it can make to the game. Record conflicts with existing shortcuts and resources.
3. Register the mod, settings entry point and allowed native helpers in the [packager](../tools/package.py). Include the mod in [source inspection](../tools/review_source.py) and the [offline checks](../tools/check_all.py). Update any checks that list clients explicitly.
4. Add an independent startup test, a coexistence test and a regression test for each operation that can spend items, modify a save or take control of input. Give each operation a cancellation or recovery test.
5. Link the guide and current archive from the [README](../README.md). Add a row to the acceptance matrix below and update the [release audit](release-audit.md) and [version history](versioning.md).

## Documentation

Write the README, player guides, launcher instructions, engineering standards, acceptance records and change history in English. Maintain one source for each document. Keep language choices, localized names, translations and catalog keys in their runtime or data files. Use the English UI labels in player instructions.

Each player guide should explain the following in order of use.

- State the version, three-digit build number, purpose, requirements and important risks.
- Include an **Installation** section, the expected path to `Scripts/main.lua`, the public Hub link and any optional components.
- Explain first use, default inputs, settings, language behavior, pause conditions and known conflicts.
- Describe how to check results, recover from interruptions, update, roll back and remove the mod. Identify any changes that survive removal.

Use relative links for repository files. Check the rendered headings and links after renaming a section. Keep examples and filenames in sync with the actual download. Record the tested version and distinguish automated checks from in-game observations.

## Packaging and identity

- Build from repository sources. The packager copies the English player guide to `GUIDE.md` inside the ZIP. Keep the game installation out of the build process.
- Give each mod its own version and three-digit build number. Update Hub metadata, the startup log, the guide, the download name, the README table, the version history and the checksum table together.
- Preserve released archives. A documentation-only revision can use a distinct `-docs.N` suffix while retaining the runtime version and build. Compare all non-document entries with the original ZIP before accepting it.
- Package one mod per main archive. Verify the manifest, DLLs, Lua files, icons, guide and empty `enabled.txt`. Exclude saves, caches, player settings, logs and obsolete DLLs. Install Hub, UE4SS and third-party mods separately.
- Distribute the optional launcher in a separate archive containing only `DQM4Launcher.exe` and its instructions. The user controls Steam launch options. Installers and updates must leave Steam settings alone.

## Mod Hub integration

1. Keep IDs and setting keys stable across translations. Localize names, tabs, help, status messages and explanations for disabled options. When migrating keys, read previous values before saving the new configuration. Preserve explicit off states, language overrides, presets and shortcuts.
2. On the game thread, process Hub responses before reading input or performing actions. A connected client must wait for a valid initial enable state. Party Swap can offer basic swapping when Hub is absent. If an existing installation cannot be read, suspend the affected features.
3. Drain pending responses before re-registering a translated schema so that a pause in the same frame is honored. Test combined settings in the UI and at execution time. Explain why an option is disabled and retain its value when its prerequisites return.
4. Keep an online pause separate from a manual disable. Resuming must respect the saved enable state. Among the current clients, only the display-only Minimap Explorer may declare `onlineSafe`. Test Hub overlays, online screens, lost focus, map transitions and save loading.
5. Include the version, build, trigger and recovery steps in diagnostics. To collect evidence, open F4, hover over a control and press Ctrl+F9. Rate-limit recurring errors and omit player identifiers and complete saves.

## Input and localization

| Area | Acceptance criteria |
| --- | --- |
| Keyboard | Test the defaults. F4 opens Hub, F2 toggles tasks, F5 opens history, F6 opens planning, F7 filters the map, F8 opens help or stops work, F9 reviews pairs and holding F10 swaps parties. Rebind a conflicting key and restore it. Unrelated changes must leave the F8 emergency stop available during scans and batches. |
| Controller | RB + L3 opens Hub. Holding L3 alone for one second acts according to the current screen. Holding A / × for one second swaps parties. Test short presses, the threshold, continued holds, chords, disconnects and reconnects. Require a release before accepting a new gesture. |
| Mouse | A single click acts once. Release, lost focus, leaving a panel, rebuilding a control and pausing must clear stale drag and purchase states. Highlight, border, focus and detail view must refer to the same object. |
| Language | Auto waits for the game's text language. A manual choice persists until the user selects Auto. Save the preference independently for each mod. Verify English, French, Italian, German, Spanish, Simplified Chinese, Traditional Chinese, Japanese and Korean. Check placeholders, button widths, wrapping, glyphs and restarts. |
| Tab restoration | Stock Hub remembers the visible tab label and may return to the first tab after translation. Check all option values. On a local Hub with tab aliases, also check that the same logical tab reopens. |

## Acceptance matrix

| Mod | Required checks |
| --- | --- |
| [Synthesis Assist](synthesis-assist.md) | Back up first. Exercise Monsterpedia, build and talent reserve conflicts, completed individuals and rebuilds, current and projected stats, training and seed budgets, actual items and SP. Recheck parents and talents around F9. Stopping affects only unsubmitted steps. Inspect history after a pause and require explicit resumption. Follow the [UI specification](synthesis-ui-ux.md). |
| [Minimap Explorer](minimap-explorer.md) | Test categories on both maps, medals, mimics, empty pots and unknown loot separately. Include rooms with matching names, floors sharing a map layer, rebuilt game widgets, collection and travel. A pause must clear markers and pending F7 actions. |
| [Game Pace](game-pace.md) | Test Normal and Fast, doors, travel, throwing bait and results. If Hub disconnects, a battle clock becomes invalid or the scene changes, restore the speeds this mod changed. Keep older standalone speed components disabled. |
| [Party Swap](party-swap.md) | Test both lineups, empty positions, large monsters, incapacitated members and party editing. Recheck stock, balance, capacity and time limits before confirming a quote. Invalidate a quote on a price change, expiry, widget rebuild, pause or exit. Test DLC options with and without the required content. Verify both launcher modes separately. |

## Review and release

1. For a fix, preserve the reproduction, observed behavior, expected result and regression test. Follow [Building and testing](building.md) for source inspection, the main suite, standalone Party Swap and launcher checks. Report missing prerequisites, skipped tests and untested scenarios separately.
2. Test extracted clients with stock Hub in a clean directory. Repeat with the local Hub and copied settings. Check archive contents, SHA-256, independent switches, combined conditions, simultaneous events and manual disable states. For installation changes, back up first, simulate a failed update and rollback, then verify each file.
3. Use the [in-game checklist](release-audit.md#in-game-checks) with mouse and controller. Mark unobserved behavior **Pending**. Automated checks establish only the simulated behavior they exercise. Never spend items, buy goods or consume a player's parents automatically for testing.
4. Compare the change with the remote baseline. Include only the intended projects and approved attachments. After a GitHub push, read back the commit, links and hashes. Handle publication on Nexus separately.

## Acceptance record template

| Field | Evidence to record |
| --- | --- |
| Scope | Mod ID, version, build, change and affected interactions |
| Environment | Game, UE4SS, Hub variant, input device, language and display size |
| Behavior | Starting state, steps, expected result, actual result and recovery |
| Verification | Commands, passed, failed and skipped counts, plus any outstanding in-game checks |
| Delivery | Archive name, SHA-256, rollback result and separately verified publication status |
