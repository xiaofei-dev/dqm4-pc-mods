# Game Pace

**Beta · 1.0.6 build 014.** Disable overlapping speed mods, then try the default speeds and adjust one setting at a time.

Game Pace adjusts field movement, solo travel, battle intros, and field scouting. Use **General** for language and **Running**, **Tempo** or **Scouting** for speed settings. **Adjust running speed**, **Adjust tempo** and **Adjust scouting speed** are on by default. Each switch controls the speed options on its tab. **Move after throwing meat** works independently.

| Control | Default | What changes |
| --- | --- | --- |
| Running speed | 1.5× | Changes dash speed in the field from 1× to 3×. Walking and ordinary running keep their original speeds. |
| Speed up Zoom | On | The takeoff and landing animations of solo Zoom use the running multiplier. The game still handles loading. |
| Battle intro | 2× | The transition from a field encounter into battle. Adjustable up to 3×. |
| Door transitions | 2× | The door animation and supported fades when entering or leaving ordinary buildings. Adjustable up to 3×. |
| Fast battle speed | 2× | In solo play, when the game's own fast mode is active, the multiplier is relative to normal battle speed. Adjustable up to 4×. Fast continues through local results and the Online Master prize wheel when the Hub is not pausing the mod. |
| Scouting animation speed | 2× | The meat throw and the flashes before the result. Adjustable from 1× to 4×. |
| Move after throwing meat | On | Walk or dash after the meat hits. A second throw can start once the previous result is decided. |

Turn off **Adjust running speed** to restore the original dash and Zoom speeds. **Adjust tempo** controls battle intros, doors and fast battles. At **1×**, Fast runs at the game's normal battle speed. Turn off **Adjust tempo** to use the game's own Fast speed. You can turn off **Adjust scouting speed** and still move after a hit.

If a transition or encounter fails to register on startup, Game Pace retries after 60 frames. Other speed controls continue to work while it waits.

### After a fast battle

While the mod is active, the multiplier follows the result screen, experience and level animations, and the Online Master prize wheel through the prize popup. Between screens the game runs at its own speed. The next battle can reuse the same interface. Closing the results, turning off Tempo or changing maps releases the speed adjustment.

Game Pace only changes local playback. It leaves matching, network waits, the wheel outcome and reward collection to the game. Live multiplayer worlds with a network driver keep their original speed.

## Gamepad controls

Press **F4** or hold **RB (R1)** and click **L3** outside battle. Select **Game Pace** with the D-pad and press **A**. Press **LB/RB** to switch tabs and **D-pad up/down** to select a row. Press **A** to toggle a switch or **D-pad left/right** to change a value. Hover over a row or select it with the D-pad to read its help. Press **B** to return to the list and **B** again to close.

With **Move after throwing meat** on, tilt the left stick after the meat lands. A light tilt walks and a stronger tilt runs. Use your usual dash setting. The movement assist ignores small stick drift and pauses when movement input is blocked. After leaving a menu or recovering from an interrupted input reading, center the stick before moving again. Wait for the result before throwing more meat. Recruitment and naming still use the game's normal buttons.

Mod Hub 1.3.2 pauses Game Pace on online screens by default. While paused, all speed and movement adjustments stop, including the Online Master wheel. Your settings return after the Hub resumes. Zoom acceleration needs running speed above 1×. If an adjustment fails, check the Hub status and UE4SS.log.

## Mod Hub and shortcuts

Game Pace uses the game’s Fast control. Keep independent speed plugins disabled. If the battle rate is unavailable during loading, check again once the battle UI appears. The optional Party Swap launcher must be in MOD mode for any speed changes. To allow prize playback on an online screen, **Pause mods online** must be off in Mod Hub settings. This affects every managed mod. For a stuck speed, switch off Game Pace in F4 and check the status before changing another setting.

In Mod Hub 1.3.2, open F4 and hover over a control, then press **Ctrl+F9** to send diagnostics to UE4SS.log. Include the version, build, language and input device when reporting a problem.

## Installation

1. Close the game. Install [Mod Hub by LittleNick0](https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3) once. Use 1.3.2 for the controls below. Its full download includes UE4SS. If you already have a compatible UE4SS installation, choose the ModOnly download.
2. In Steam, choose **Manage → Browse local files** for the game. Extract `Game-Pace-1.0.6.zip` here, alongside the existing `DragonQuestMonsters4` folder. Check for `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/GamePace/Scripts/main.lua`.
3. When upgrading from Player Run Speed, Adventure Tempo, or Field Scout Speed, disable those individual mods. Keep their Mod Hub settings if you want Game Pace to read them on its first registration.
4. Start the game and open **Game Pace** in Mod Hub.

Game Pace follows the game's text language by default. To change just this mod, open **General → Language** and use the arrows or press left or right on the D-pad. Choose **Auto (game)** to follow the game's text language once it has loaded. A manual choice stays in effect across restarts and changes to the game language until you select Auto again.

Choose English, French, Italian, German, European Spanish, Simplified Chinese, Traditional Chinese, Japanese or Korean. Each language appears under its own name.

### Update or remove

Close the game first. To update, extract the new ZIP into the same Steam directory and replace matching files. Keep your Mod Hub settings. If you disabled loading by removing `enabled.txt`, skip that file when updating and keep any existing GamePace entry in `mods.txt` set to 0.

To remove this mod, move only `DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/GamePace` outside the game directory. Leave Mod Hub, its settings, UE4SS and other mods in place.

## Native component

The optional field-throw guard uses MinHook and checks the game build before activating. Its copyright and license notices are embedded in the DLL and included with its native source. [MinHook 1.3.4](https://github.com/TsudaKageyu/minhook/tree/v1.3.4)
