using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace DqmLauncher
{
    internal enum Mode { Mods, Online }

    internal static class Launch
    {
        internal const string Game = "DragonQuestMonsters4.exe";
        internal const string Shipping = "DragonQuestMonsters4-Win64-Shipping";
        internal const string Disable = "--disable-ue4ss";
        internal const string AppId = "3681610";
        internal static readonly string Data = Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), "DQM4Launcher");

        // Windows argument quoting, including trailing backslashes and embedded quotes.
        internal static string Quote(string s)
        {
            if (s.Length != 0 && s.IndexOfAny(new[] { ' ', '\t', '\n', '"' }) < 0) return s;
            var b = new StringBuilder("\"");
            int n = 0;
            foreach (char c in s)
            {
                if (c == '\\') { ++n; continue; }
                b.Append('\\', c == '"' ? n * 2 + 1 : n).Append(c);
                n = 0;
            }
            return b.Append('\\', n * 2).Append('"').ToString();
        }

        internal static string ChildPath(string root)
        {
            return Path.Combine(root, "DragonQuestMonsters4", "Binaries", "Win64", Shipping + ".exe");
        }

        // Mod Hub writes sorted, four-space indented tables. Read its top-level
        // values only. Never execute a Lua file or take an option from a preset.
        internal static bool ShowPicker(string root)
        {
            Ui.Set("en");
            string bin = Path.GetDirectoryName(ChildPath(root));
            string hub = Path.Combine(bin, "ue4ss", "Mods", "ModHub");
            if (!File.Exists(Path.Combine(hub, "Scripts", "main.lua")))
                hub = Path.Combine(bin, "Mods", "ModHub");
            if (!File.Exists(Path.Combine(hub, "Scripts", "main.lua"))) return true;
            string path = Path.Combine(hub, "settings", "PartySwap.lua");
            if (!File.Exists(path)) path = Path.Combine(hub, "PartySwap.settings.lua");
            try
            {
                var file = new FileInfo(path);
                if (!file.Exists || file.Length > 512 * 1024) return true;
                string[] lines = File.ReadAllLines(path);
                int top = Array.FindIndex(lines, s => !s.StartsWith("--") && s.Length != 0);
                int values = Array.IndexOf(lines, "    values = {");
                if (top < 0 || lines[top] != "return {" || values <= top ||
                    values != Array.LastIndexOf(lines, "    values = {") ||
                    lines[lines.Length - 1] != "}" || lines[lines.Length - 2] != "    },") return true;

                // Only an explicit false in a complete settings block skips the dialog.
                bool? show = null;
                string language = null;
                const string prefix = "        language = \"";
                for (int i = values + 1; i < lines.Length - 2; i++)
                {
                    string line = lines[i];
                    if (!line.StartsWith("        ") || !line.EndsWith(",")) return true;
                    if (line.StartsWith(prefix, StringComparison.Ordinal) && line.EndsWith("\",", StringComparison.Ordinal))
                    {
                        if (language != null || line.Length < prefix.Length + 2) return true;
                        language = line.Substring(prefix.Length, line.Length - prefix.Length - 2);
                    }
                    if (!line.TrimStart().StartsWith("showLauncher", StringComparison.Ordinal)) continue;
                    if (show.HasValue) return true;
                    if (line == "        showLauncher = false,") show = false;
                    else if (line == "        showLauncher = true,") show = true;
                    else return true;
                }
                // Scoped language choices store game/selection. The launcher
                // opens before the game can read its current text language.
                int slash = language == null ? -1 : language.IndexOf('/');
                if (slash > 0 && Array.IndexOf(Ui.Languages, language.Substring(0, slash)) >= 0)
                    language = language.Substring(slash + 1);
                Ui.Set(language);
                return show ?? true;
            }
            catch (IOException) { return true; }
            catch (UnauthorizedAccessException) { return true; }
        }

        internal static ProcessStartInfo SelectStart(string[] original, Func<Mode?> choose,
            out Mode mode, out bool shown)
        {
            mode = Mode.Mods;
            var start = Build(original, mode);
            shown = ShowPicker(start.WorkingDirectory);
            if (!shown) return start;
            Mode? selection = choose();
            if (!selection.HasValue) return null;
            mode = selection.Value;
            return Build(original, mode);
        }

        static Mode? Choose()
        {
            using (var dialog = new Picker(Previous()))
            {
                if (dialog.ShowDialog() != DialogResult.OK) return null;
                return dialog.Selection;
            }
        }

        internal static ProcessStartInfo Build(string[] original, Mode mode)
        {
            // Steam expands %command% to its own executable and arguments. Do not
            // bounce the expanded command back to Steam, or recurse into this picker.
            int end = Array.FindIndex(original, s => s.EndsWith(Game, StringComparison.OrdinalIgnoreCase));
            if (end < 0) throw new InvalidDataException(Ui.T("command"));
            string exe = Path.GetFullPath(string.Join(" ", original, 0, end + 1));
            string root = Path.GetDirectoryName(exe);
            if (!string.Equals(Path.GetFileName(exe), Game, StringComparison.OrdinalIgnoreCase)
                || !File.Exists(exe) || !File.Exists(ChildPath(root)))
                throw new FileNotFoundException(Ui.T("missing"));
            var args = new List<string>();
            // Only this invocation gets the flag. Leave other Steam arguments alone.
            if (mode == Mode.Online) args.Add(Disable);
            foreach (string arg in original.Skip(end + 1))
                if (!string.Equals(arg, Disable, StringComparison.OrdinalIgnoreCase)) args.Add(Quote(arg));
            var start = new ProcessStartInfo(exe, string.Join(" ", args)) {
                WorkingDirectory = root, UseShellExecute = false
            };
            // Session hint for Party Swap, even when the picker is hidden. No
            // Steam profile reads, permanent environment changes or marker files.
            start.EnvironmentVariables["DQM4_LAUNCHER_ACTIVE"] = "1";
            return start;
        }

        internal static Mode Previous()
        {
            try { if (File.ReadAllText(Path.Combine(Data, "last-mode.txt")).Trim() == "Online") return Mode.Online; }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            return Mode.Mods;
        }

        static void WriteSetting(string name, string value)
        {
            try { Directory.CreateDirectory(Data); File.WriteAllText(Path.Combine(Data, name), value); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        internal static bool Running()
        {
            foreach (var name in new [] { Shipping, Path.GetFileNameWithoutExtension(Game) })
            {
                var matches = Process.GetProcessesByName(name);
                foreach (var p in matches) p.Dispose();
                if (matches.Length > 0) return true;
            }
            return false;
        }

        // A read-only check on the actual game process, not the UE bootstrapper.
        // A failed read must never be presented as a successful online launch.
        internal static bool HasLoader(Process game)
        {
            game.Refresh();
            var modules = game.Modules;
            if (modules.Count == 0) throw new InvalidOperationException(Ui.T("modules"));
            foreach (ProcessModule module in modules)
                if (string.Equals(module.ModuleName, "UE4SS.dll", StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        static bool? Check(string child)
        {
            var watch = Stopwatch.StartNew();
            long firstSeen = -1;
            int pid = 0;
            while (watch.ElapsedMilliseconds < 45000)
            {
                Thread.Sleep(600);
                var games = Process.GetProcessesByName(Shipping);
                try
                {
                    foreach (var p in games)
                    {
                        try
                        {
                            if (!string.Equals(p.MainModule.FileName, child, StringComparison.OrdinalIgnoreCase)) continue;
                            if (pid != p.Id) { pid = p.Id; firstSeen = watch.ElapsedMilliseconds; }
                            if (HasLoader(p)) return true;
                            if (watch.ElapsedMilliseconds - firstSeen > 9000 && p.MainWindowHandle != IntPtr.Zero) return false;
                        }
                        catch (InvalidOperationException) { }
                        catch (System.ComponentModel.Win32Exception) { }
                    }
                    if (pid != 0 && games.Length == 0) return null;
                }
                finally { foreach (var p in games) p.Dispose(); }
            }
            return null;
        }

        internal static string Warning(Mode mode, bool? loaded)
        {
            if (!loaded.HasValue) return Ui.T("unknown");
            if (mode == Mode.Online && loaded.Value) return Ui.T("detected");
            if (mode == Mode.Mods && !loaded.Value) return Ui.T("absent");
            return null;
        }

        static void Alert(string text)
        {
            MessageBox.Show(text, "DQM4 " + Ui.T("launcher"), MessageBoxButtons.OK, MessageBoxIcon.Warning,
                MessageBoxDefaultButton.Button1, MessageBoxOptions.DefaultDesktopOnly);
        }

        [STAThread]
        internal static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try
            {
                if (Running()) { Alert(Ui.T("running")); return 1; }
                if (args.Length == 0)
                {
                    // Standalone opens the same Steam entry as the desktop shortcut.
                    Process.Start(new ProcessStartInfo("steam://rungameid/" + AppId) { UseShellExecute = true });
                    return 0;
                }
                bool created;
                using (var guard = new Mutex(true, @"Local\DQM4_ModePicker_3681610", out created))
                {
                    if (!created) return 0;
                    var original = args[0] == "--steam" ? args.Skip(1).ToArray() : args;
                    Mode mode;
                    bool shown;
                    var start = SelectStart(original, Choose, out mode, out shown);
                    if (start == null) return 0;
                    if (Running()) return 1;
                    using (var game = Process.Start(start))
                    {
                        if (game == null) throw new InvalidOperationException(Ui.T("failed"));
                        if (shown) WriteSetting("last-mode.txt", mode.ToString());
                        bool? loaded = Check(ChildPath(start.WorkingDirectory));
                        string result = Warning(mode, loaded);
                        WriteSetting("last-launch.txt", DateTime.Now.ToString("s") + " " + mode +
                            " UE4SS=" + (loaded.HasValue ? loaded.Value.ToString() : "Unknown"));
                        if (result != null && Running()) Alert(result);
                    }
                }
                return 0;
            }
            catch (Exception ex) { Alert(ex.Message); return 1; }
        }
    }
}
