# One-Button Party Swap - Utility Pack

**Beta · 1.1.13 build 123.** Hold **F10** or **A / ×** for one second in the field to swap your active party and reserves. Release before holding again. In the online shop the same shortcut shows a quote when Party Swap is active. Review it before confirming.

Open **F4 → Party Swap**. Use **General** for language, **Features** for field swaps, shopping and the optional launcher, **DLC** for cooldowns and expedition rewards, and **Controls** for shortcuts and notifications.

| Control | Default | What changes |
| --- | --- | --- |
| Language | Auto | Follow the game's text language or choose a language just for Party Swap. |
| Swap party rows | On | Exchanges the active and reserve rows while exploring. Keeps empty slots and large monsters together. |
| Metallic Ring cooldown | Default | Choose the original cooldown or 10, 5 or 1 minute of playtime. The effect duration stays the same. |
| Scout Run VIP cooldown | Default | Choose the original wait or 10, 5 or 1 minute of playtime. Bait and spawns keep their original values. |
| Marathon item multiplier | ×3 (Default) | Use the arrows to choose ×3, ×5, ×10 or ×20 for items at the highest distance tier. Earlier tiers, EXP and gold stay unchanged. |
| Buy limited stock | On | Adds a button to the online shop’s buy list. Review all remaining limited items and confirm within 15 seconds. |
| Mode picker at startup | On when connected | Asks which mode to use on each launch. Turn off to start directly in MOD mode. |
| Keyboard · F10 | On | Hold F10 to swap or review an order. |
| Controller · A / × | On | Hold the bottom face button to swap or review. A short press keeps the usual action. |
| Swap notifications | On | Shows swap results and explains blocked swaps. |

### DLC availability

Each row under **F4 → Party Swap → DLC** requires its own active add-on. **DLC not verified** means Party Swap could not yet check the current profile. **DLC required** means the game has not reported that add-on as active. The row stays grey until the check succeeds. A returning add-on uses your saved setting. These options do not grant DLC or skip story requirements.

Under **DLC**, the selected multiplier replaces the original ×3. For example, ×5 gives five times the base item quantity. When upgrading, the old enabled switch becomes ×10 and the disabled switch becomes ×3. New installations, gameplay resets and standalone use without Mod Hub keep ×3.

Use the arrows to set each cooldown independently. An old enabled cooldown switch becomes **5 min**. An old disabled switch, a missing preference or a reset selects **Default**, which leaves the game's timer alone. Without Mod Hub the original timers apply.

A shorter setting can shorten an active wait. A longer setting, including Default, applies to the next use. The game can save a shortened timer. On new profiles, the ring may display the original countdown until the selected interval ends if total playtime at use is too short to adjust its timestamp. The active ring effect still runs for its usual duration.

### Field swaps

Both rows need members and at least one reserve must be able to fight. Wait until you can move freely. Swaps pause in battle, menus and the party editor. The game plays its field character transition. If a refresh cannot be confirmed, check the party before holding again. Another swap can put the original party back.

### Buying limited items

Mod Hub 1.3.2 pauses gameplay mods on online screens by default. For the shopping shortcut, use a session with UE4SS loaded (**MOD** in the optional picker), switch **F4 → Mod Hub settings → Pause mods online** off, and enable **Party Swap → Features → Buy limited stock**. The Hub switch affects all managed mods. Changing **Pause visual mods too** alone leaves Party Swap paused. Follow the game’s online rules.

Pausing cancels the current quote and any held shortcut. After resuming, release the shortcut before starting a new hold and check the new quote before buying. The saved settings stay intact. An already shortened cooldown can persist.

Click **Buy all limited items** or hold the shortcut to see the item count, total and balance. Wait at least half a second, then confirm before the 15-second quote expires. A rapid double-click cannot confirm an order. Leave the buy list or let the quote expire to cancel. The button works with both shortcuts turned off.

If the shop panel, button or price label disappears while you are reviewing an order, the mod cancels the quote. Wait for the button to return and request a new quote before confirming.

The quote covers limited stock across categories. It excludes sold-out and unlimited items, ordinary shops and selling. Check the new quote if stock, price or balance changes. Insufficient funds, insufficient space or an unverified quote stop checkout. The game settles purchases one line at a time. If interrupted, check your inventory and balance before retrying. Earlier purchases may already have completed.

## Gamepad controls

Outside battle, press **F4** or hold **RB (R1)** and click **L3**. Select **Party Swap** with the D-pad and press **A**. Switch tabs with **LB/RB**. Use **D-pad up/down** to select a row and **left/right** to change language, cooldowns or the reward multiplier. Press **A** to toggle a switch or open setup help. Hover over a row or focus it to read its description. Press **B** to go back and **B** again to close.

The shortcut uses XInput. With the controller shortcut off, you can map F10 through Steam Input. Leave the keyboard shortcut on for that mapping.

## Mod Hub and shortcuts

F10 is reserved for the Hub if you assign it there. The controller shortcut still works. A shop button that is replaced between press and release cancels the previous quote. Read the new price before confirming. A short press of A / × keeps its normal game action.

In Mod Hub 1.3.2, open F4 and hover over a control, then press **Ctrl+F9** to send diagnostics to UE4SS.log. Include the version, build, language and input device when reporting a problem.

## Installation

1. Close the game. Party Swap requires UE4SS and UEHelpers. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) for the F4 settings. If you already have compatible UE4SS, use the ModOnly package.
2. In Steam, choose **Manage → Browse local files**. Extract `Party-Swap-1.1.13.zip` alongside the existing `DragonQuestMonsters4` folder. Check for `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/PartySwap/Scripts/main.lua`.
3. Start the game and open **F4 → Party Swap → General → Language**. Use the arrows or D-pad. Mod Hub saves this choice separately for Party Swap. The shared Mod Hub controls keep their own language.

**Auto** follows the game's text language after it loads. For a fixed language, choose **English**, **French**, **Italian**, **German**, **Spanish**, **Simplified Chinese**, **Traditional Chinese**, **Japanese** or **Korean**. A fixed choice survives restarts and changes to the game's language. Select **Auto** again to resume following the game. Resetting gameplay options preserves the language and picker preference.

When upgrading from 1.1.9, a selection that matched the game becomes **Auto**. A different language stays fixed. Earlier settings that already contain a single language keep that language. The optional picker opens before the game loads, so it uses English in Auto mode and the selected language in fixed mode.

### Optional mode picker

Download the separate **DQM4Launcher-Optional-1.1.13.zip** only if you want the picker. The main ZIP contains no EXE. Place `DQM4Launcher.exe` beside `DragonQuestMonsters4.exe`. Back up your existing Steam launch options. Under **Properties → General → Launch Options**, enter the quoted full path followed by a space and `--steam %command%`. Replace the example path with your own.

```text
"D:\Games\DQM4\DQM4Launcher.exe" --steam %command%
```

Start from Steam and choose **MOD mode**. Open **Features → Mode picker at startup**. **Install guide** explains where to place the file. **Steam setup help** explains how to connect it. Both show instructions only. The package leaves your Steam settings untouched. If a previous switch is already saved, its label indicates any missing setup.

Use the mouse, arrow keys or D-pad to choose a mode. **Enter / A** starts the game, **Esc / B** cancels, and **F1 / Y** or the information icon opens the disclaimer. The picker remembers the last confirmed mode and waits for confirmation.

- **MOD mode** loads your current UE4SS configuration. Turning off the picker here takes effect on the next launch. Use F4 in MOD mode to turn it back on.
- **Online mode** disables UE4SS and its mods for one session. This includes Mod Hub and Party Swap. The picker returns next time. If UE4SS is still loaded or the launcher cannot verify its status, check your installation before connecting.

### Online mode disclaimer

Independent tools are outside the launcher's control. It cannot inspect or restore saves, undo previous data changes or remove the effects of cheats. Follow the game and platform rules. Past violations can still lead to penalties. The author makes no guarantee of data integrity, compliance or account safety. Use this feature at your own risk. The author accepts no responsibility for data loss, account restrictions or other consequences.

### Update or remove

Exit the game. Extract the new ZIP into the same folder, replacing matching files. Keep Mod Hub settings. If you have disabled Party Swap, skip `enabled.txt` and keep any disabled entry in `mods.txt`. If Steam points to a different copy of the launcher, update that copy.

Restore your original Steam launch options before removing the launcher. Clear the field if it was previously empty. To remove Party Swap, move only its folder out of `ue4ss/Mods`. Leave Mod Hub, its settings, UE4SS and other mods in place.

## Native component

This version loads `party_swap_117.dll`. It checks the supported game build (`6aec8094 / 25b6b000`) before enabling shortcuts. An unexpected Hub client error stops the shortcuts until the mod reloads. Normal online pauses end automatically. Search for `[PartySwap]` in `ue4ss/UE4SS.log` to check the loaded version or diagnose a startup problem.
