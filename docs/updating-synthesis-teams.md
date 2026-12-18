# Maintaining the Synthesis Assist team catalog

Run these commands from the repository root with Python 3.10 or newer. The game uses the bundled Lua catalog. Opening the menu or pressing F6 never contacts a guide site.

## 1. Review the sources

The following checks fetch guide pages. Run individual team checks for a quick review and generate a full report before updating the baseline.

```powershell
python -X utf8 -B tools/check_team_sources.py --baseline data/synthesis_sources.json
python -X utf8 -B tools/check_team_sources.py --team daily --team twincast
New-Item -ItemType Directory -Force build | Out-Null
python -X utf8 -B tools/check_team_sources.py --baseline data/synthesis_sources.json --json > build/team-review.json
```

The checker fetches each URL once, reads the site's local update date and compares SHA-256 hashes of article text and image descriptions. The exit code determines the next step.

| Code | Meaning | Next step |
| --- | --- | --- |
| 0 | No update detected | Check for relevant image-only changes before signing off. |
| 1 | A newer date or changed content | Compare the main party, substitutes, sizes and talents against the source. |
| 2 | Configuration, network or parsing problem | Fix the error and repeat the check. Keep the previous baseline. |

A date, advertisement or minor edit can change the result. Replacing an image without changing its description may go undetected. Record the date of the manual review only after checking the actual build.

## 2. Prepare complete team records

Edit a copy of the [team data](../data/synthesis_teams.json). Use `twincast` or `buon` as a template and save one or more complete records to `build/team-patch.json`. Keep the outer structure `{"version": 1, "teams": [...]}`. A matching ID replaces the entire record.

| Field | Requirements |
| --- | --- |
| `id` | Use a stable, unique ID containing only lowercase letters a–z. Favorites reference this ID. Assign a new ID to a distinct strategy. |
| `mode`, `magic` | Choose `coop`, `pve` or `pvp`. Set `magic` to `true` to include the team in the mage filter. |
| `guide`, `checked` | Use an approved GameWith, Game8 or ggene URL and the latest manual review date in `YYYY-MM-DD` format. |
| `adapted` | Set to `true` when the source gives only core talents and the assistant supplies other talents or party members. |
| `title`, `tip` | For new teams, supply `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `de`, `fr`, `es` and `it`. In a tip, `{1}` identifies the first member and `{a216}` identifies a move. When reusing existing translations, keep the referenced talents and member order consistent. |
| `members` | List two to four monsters in deployment order. S uses one slot and L uses two. The total must be four slots. |
| `species`, `size`, `skills` | Use Japanese lookup keys from the [local name table](../mods/SynthesisAssist/Scripts/local_names.lua). Set size to `S` or `L` and choose three distinct talent trees per member. |
| `focus` | Choose `hp`, `mp`, `atk`, `def`, `agi` or `wis` to set the lineage target and personality book advice. A guide may favor a different personality for automated actions. |
| `secondary` | Required for each recommendation. Choose a different stat from the same list that supports the role while preserving the primary score. Avoid the opposing pairs HP and Defence, MP and Wisdom, Attack and Agility. See the [lineup choices](secondary-lineage.md). |
| `role` | Use a function name from the [role library](../mods/SynthesisAssist/Scripts/team_roles.lua) or provide localized text in all nine languages. |
| `crown`, `traits`, `bossTrait` | Supply the accessory code and two distinct craftable trait IDs. Check for duplicates with innate traits. Use `bossTrait` when the player must choose the boss family for the encounter. The accessory is a recommendation. |

## 3. Preview, apply and verify

Preview the change first.

```powershell
python -X utf8 -B tools/synthesis_teams.py import-json build/team-patch.json
```

After reviewing the diff, apply the patch and verify the generated [offline catalog](../mods/SynthesisAssist/Scripts/team_catalog.lua). The importer preserves unlisted teams and leaves game saves untouched.

```powershell
python -X utf8 -B tools/synthesis_teams.py import-json build/team-patch.json --write
python -X utf8 -B tools/synthesis_teams.py check
python -B -m unittest discover -s tests -p "test_team*.py"
python -B -m unittest discover -s tests -p test_build_teams.py
```

If you edited the source JSON directly, run `python -B tools/synthesis_teams.py build` before verification. Check mode counts, talent sources, team name widths, controller order and the [player guide](synthesis-assist.md).

Update the [comparison baseline](../data/synthesis_sources.json) only after reviewing every page and obtaining a complete report without fetch or parsing failures. Keep partial reports separate. For a new domain or path, update both `GUIDE` in the [source checker](../tools/check_team_sources.py) and the [in-game URL validator](../mods/SynthesisAssist/Scripts/team_guide.lua). Treat the pages as reference material and keep web scripts out of the mod.

Follow the [development and acceptance standard](mod-standard.md) before packaging with `python -B tools/package.py --mod SynthesisAssist`.
