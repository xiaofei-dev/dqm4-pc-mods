DQM4Launcher · Optional Steam mode picker for Party Swap 1.1.12
Windows x64 · .NET Framework 4.x · Manual installation / 手动安装

This separate tool is optional. The main Party Swap mod runs without it.
The picker can work without Party Swap. Its F4 controls need Party Swap
and Mod Hub. This tool installs neither UE4SS nor any mods.

Setup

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

The last confirmed mode is highlighted next time. To skip the picker
and launch in MOD mode, open F4 → Party Swap → Features → Mode picker
at startup in MOD mode and turn it off. Turn it on there to restore it.
With the picker shown, the game waits for a selection on each launch.
The tool starts before the game, so Auto uses English. It reads a fixed
Party Swap language from Mod Hub when available.

The launcher reads but does not edit Party Swap settings. It saves the
last mode and its most recent launch check in %LOCALAPPDATA%\DQM4Launcher.
It does not edit Steam settings, game files or saves.

简体中文

此工具单独安装。只用 Party Swap 无需安装它。选择器可独立使用，
但游戏内 F4 开关需要 Party Swap 和 Mod Hub。

退出游戏。Steam → 管理 → 浏览本地文件。将 DQM4Launcher.exe 解压到
DragonQuestMonsters4.exe 旁边。备份 Steam 原有启动选项，按上面的示例
换成实际路径，保留双引号、空格和 --steam %command%。从 Steam 启动。
单独双击 EXE 只会打开 Steam 游戏入口。卸载前请先恢复原有启动选项。

MOD 模式沿用当前 UE4SS 设置。联网模式仅请求本次启动停用 UE4SS。
如提示仍在加载或无法核实，请退出检查。程序不阻止联网，无法关闭其他工具，
也不能检查、还原存档或消除既有修改。请遵守游戏和平台规则，风险自负。

按 F1 / Y 查看说明。选择器记住上次确认的模式。MOD 模式下在
F4 → Party Swap → 功能 → 启动时选择模式关闭后，下次直接进入 MOD 模式。
选择器启动早于游戏，自动语言时使用英语，手动指定后读取 Party Swap 的语言。
