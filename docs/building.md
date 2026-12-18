# Building and testing

For Synthesis Assist, start with the [module ownership and extension guide](synthesis-architecture.md). It covers build decisions, effects allowed by each search mode and the passive return after a batch.

## Before the full review

Replay the latest report using the candidate and private offline inputs first. Keep the snapshot and detailed logs outside the repository. Run python -B tools/check_incident.py to validate the replay and its portable regressions. The full suite also runs this check first. On a development machine the replay writes work/synthesis-qa/latest.json beside the checkout. For an isolated checkout set DQM4_INCIDENT_REPORT to the same absolute file. The receipt records the candidate digest, input digest and checked log digests. Any changed script or changed evidence requires a new replay. A public checkout without private data runs the portable cases and explicitly reports the difference.

For material ownership, include repeated scans across the minimum parent level with and without competing talent recipes. Record the three runs as `claims/liveWarm`, `claims/contestedWarm` and `claims/currentWarm`. Replay all 24 orders of the four captured build slots under `permutations/`, using the slot order as each log name. Check active trainees and selected parents against ordinary rows before and after changing the selection. Drop a proposed finisher, switch filters and confirm that F9 rejects stale offers. Include a recovery run with one invalid offer and one independent valid offer.

## Full offline review on Windows

Start an x64 MSVC developer shell with the Windows SDK and .NET Framework installed. Use Python 3.10 or newer. Run from the repository root. The checks compile local fixtures and the optional launcher, read your game binaries for compatibility checks and leave the installation and settings alone.

~~~bat
python -m pip install lupa==2.8 pefile
python tools/fetch_native_deps.py
python -B tools/check_all.py --win64 "C:\path\to\DragonQuestMonsters4\Binaries\Win64"
~~~

To test another copy of Mod Hub, append `--hub-scripts "C:\path\to\ModHub\Scripts"`. Run the stock Hub first. Repeat with any local extension and the four extracted downloads in a clean copy of the source tree. The command fails on missing prerequisites, test failures or skipped main-suite tests. Keep [in-game checks](release-audit.md#in-game-checks) separate. See the [shared standard](mod-standard.md).

Run `python tools/review_source.py --report build/source-audit.json` to record file hashes, line counts, Lua imports and the line numbers of selected input, file and Hub calls. Create the build folder first. Use the report to locate code for manual review.

## Randomized Synthesis Assist checks

Run the [eleven scenario groups](synthesis-random-tests.md) after the fixed regressions. Use a known seed first, then a fresh range and a new report file. The runner works on source files or on scripts from an extracted archive. It does not need a running game.

Run the [build 119 old and new plan comparison](synthesis-validation-3.2.15.md#reproduce) to check search and reuse changes. Run the [large roster and menu tests](synthesis-validation-3.2.14.md#repeat-the-public-tests) separately to check repeated F6 searches, cache invalidation and widget cleanup. Compare both sides of the 240-parent boundary.

## Packages

Run from the repository root with Python 3.10 or newer:

```sh
python tools/check_release.py
python tools/package.py --verify
```

The first command verifies archive paths and bytes, guide versions, README links, build history and SHA-256 values. To also compare the installed files, run `python tools/check_release.py --ue4ss "<path to ue4ss>"`. This read-only check allows a missing `enabled.txt` for a disabled mod. The second checks only the packaged files. To rebuild mod ZIPs, run `python tools/package.py`. Each archive contains a single mod in the game's directory structure. The packager copies the corresponding English guide from `docs/` into each mod as `GUIDE.md`. Edit that source before rebuilding. Update the audit hashes after packaging, then rerun the check. The included DLLs allow installation without a compiler.

For a single mod, add `--mod GamePace`, `--mod MinimapExplorer`, `--mod SynthesisAssist` or `--mod PartySwap`. The packager rejects missing or unexpected native helpers, invalid UTF-8 and common encoding artifacts. It verifies a staged ZIP against the source tree before replacing the previous download.

### Documentation-only revisions

For a published version, preserve the original ZIP. Register the archive stem, runtime version and next documentation revision in `DOC_REVISIONS` in [the packager](../tools/package.py). The suffix `-docs.1` identifies the first revision of the bundled instructions. A new runtime version starts with the normal filename again. Register a separate entry for an optional launcher if its instructions also changed.

Edit the English source in `docs/`. Update the download names, README links, version history and audit checksums. Rebuild only the affected archives and verify that all files other than the guide or launcher README match the original archive byte for byte. Keep the existing launcher executable for a documentation-only revision. Run `python tools/check_release.py` to verify both the package identities and the documentation links.

## Regression tests

For Synthesis Assist UI changes, use the [UI/UX specification](synthesis-ui-ux.md) and its [acceptance checklist](synthesis-ui-ux.md#13-regression-and-acceptance-checks). With Mod Hub scripts configured, `test_mouse_panel.py` runs the catalog layout checks against the same mock widgets as the interaction tests. To generate a browsable copy of the specification in `build/`, run `./tools/render_synthesis_ui.ps1` in PowerShell 7.

The workshop icons are included as PNG files. To rebuild the original vector paths, run `node tools/workshop_glyphs.cjs` with Node 22 and sharp 0.35.5. Use `--check` to compare decoded pixels.

Run `python tools/glass_brushes.py` to regenerate the scalable Slate textures and crest before packaging if you edit their design. The mod can use native widget styling when a texture is unavailable.

For controller, travel or widget changes, see the [cross-project UE4SS regression cases](ue4ss-regressions.md). They use the same test runner as the rest of the suite.

The offline tests use Lua 5.4 through Lupa:

```sh
python -m pip install lupa==2.8 pefile
python -m unittest discover -s tests -p "test_*.py"
python tools/check_hub_languages.py mods/GamePace mods/MinimapExplorer
```

Run the Party Swap and native checks below separately. These tests exercise the planning and interface logic with simulated game state. Language checks cover all nine manual choices, Auto after the game has loaded, independent settings and restarts. The synthesis suite also checks priority permutations, localized catalog IDs and confirmation invalidation. In-game acceptance requires the Steam game, UE4SS, and Mod Hub.

To include the widget and settings integration checks on Windows, point PowerShell to your installed Mod Hub scripts and run:

```powershell
$env:DQM4_HUB_SCRIPTS = 'C:\path\to\ue4ss\Mods\ModHub\Scripts'
python -m unittest discover -s tests -p "test_*.py"
python tools/check_synthesis_hub.py --hub-scripts $env:DQM4_HUB_SCRIPTS
```

The registry check copies the required modules to a temporary directory and creates its own settings store. The gamepad tests load the installed Hub's Lua menu, input reader, UI, formatting and settings model. They supply simulated button samples, widgets and storage. These checks leave the game and live settings untouched.

For a full Windows run, use an **x64 Visual Studio Developer Command Prompt** with the Windows SDK. Run `python tools/fetch_native_deps.py` first to provide the headers for the XInput fixture. Set `DQM4_HUB_SCRIPTS` in that shell and run the discovery command above. Check the summary for skipped tests. The native fixtures cover save-backup rotation with mock saves, the field throw guard and simulated controller state. Physical controllers, the Steam overlay and the game's own rendering require separate [in-game checks](release-audit.md#in-game-checks).

## Optional native rebuild

On Windows, open an **x64 Native Tools Command Prompt for Visual Studio** with the MSVC C++ toolchain and Windows SDK installed. The build derives an import library from the UE4SS DLL in your own game installation. Provide the loader version used by the game and these mods.

```bat
python tools/fetch_native_deps.py
REM For Synthesis Assist alone, replace --minhook and its path with --synthesis-only.
python tools/build_native.py --ue4ss "C:\path\to\ue4ss\UE4SS.dll" --headers build/deps/include --minhook build/deps/minhook-1.3.4
python tools/build_pad.py --ue4ss "C:\path\to\ue4ss\UE4SS.dll" --headers build/deps/include
```

Party Swap and the standalone mode picker have separate builds. The final command below refreshes both their ZIPs. The .NET Framework compiler creates a fresh module ID and timestamp on each build. Review the executable and record its hash and the archive hash in the [release audit](release-audit.md#downloads) when publishing a new build.

~~~powershell
python tools/build_party.py --host "C:\path\to\ue4ss\UE4SS.dll" --headers build/deps/include
./native/DQM4Launcher/build.ps1 -Test
python tools/package.py --mod PartySwap --launcher native/DQM4Launcher/out/DQM4Launcher.exe
~~~

The shared native build script writes six DLLs under `build/native/<mod>/`. The pad script builds the separate XInput helper in `build/native/SynthesisAssist/`. To package a rebuilt helper, copy it into the matching `mods/<mod>/Scripts/` and rerun the package command. Runtime helpers depend on game structures specific to the supported PC build. Changes to game offsets require separate validation.
