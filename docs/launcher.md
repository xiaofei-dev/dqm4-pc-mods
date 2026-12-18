DQM4Launcher · Optional Steam mode picker for Party Swap 1.1.13
===============================================================

Windows x64 · .NET Framework 4.x · Manual installation

This separate tool is optional. The main Party Swap mod runs without it. If you already use the 1.1.12 picker, keep your existing executable and Steam options. The executable is unchanged.
The picker can work without Party Swap. Its F4 controls need Party Swap
and Mod Hub. This tool installs neither UE4SS nor any mods.

Setup
-----

1. Close the game. Steam → Manage → Browse local files. Extract here so
   DQM4Launcher.exe sits next to DragonQuestMonsters4.exe.
2. Back up the game's current Steam launch options. In Properties →
   General → Launch Options, use the quoted full path followed by a
   space and --steam %command%. Replace this example with your own path.

   "D:\Games\DQM4\DQM4Launcher.exe" --steam %command%

3. Start the game from Steam. Select with the mouse, arrow keys or D-pad.
   Enter / A confirms. Esc / B cancels. F1 / Y opens the disclaimer.
   Running the EXE alone opens the Steam game entry. The picker depends
   on the launch options above.
4. To remove it, restore your original Steam launch options first.
   Clear the field if it was empty. Then remove DQM4Launcher.exe.

What the modes do
-----------------

MOD mode launches the game with your existing UE4SS setup. Online mode
requests --disable-ue4ss for one session. The launcher removes any existing
copy of that flag from the forwarded arguments and adds it only in Online
mode. It checks the game process for UE4SS.dll and warns if the result
is unexpected or unknown. It does not block connections. If a check fails,
exit the game and check your installation before connecting.

Online mode cannot disable unrelated tools, undo previous changes or
verify saves. Follow game and platform rules. Account safety and data
integrity are not guaranteed. Use at your own risk.

Preferences
-----------

The last confirmed mode is highlighted next time. To skip the picker
and launch in MOD mode, open F4 → Party Swap → Features → Mode picker
at startup in MOD mode and turn it off. Turn it on there to restore it.
With the picker shown, the game waits for a selection on each launch.
The tool starts before the game, so Auto uses English. It reads a fixed
Party Swap language from Mod Hub when available.

The launcher reads but does not edit Party Swap settings. It saves the
last mode and its most recent launch check in %LOCALAPPDATA%\DQM4Launcher.
It does not edit Steam settings, game files or saves.
