using System;
using System.Diagnostics;
using System.IO;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;

namespace DqmLauncher
{
    internal static class Tests
    {
        static void ShowHidden(Picker f)
        {
            f.ShowInTaskbar=false;
            f.Opacity=0;
            f.StartPosition=FormStartPosition.Manual;
            f.Location=new Point(-20000,-20000);
            f.Show();
            Application.DoEvents();
        }
        static int count;
        static void Check(bool v, string msg)
        {
            if (!v) throw new Exception(msg);
            Console.WriteLine("PASS " + msg); ++count;
        }
        static void MouseEvent(Control button, string name)
        {
            typeof(Control).GetMethod("OnMouse"+name, System.Reflection.BindingFlags.NonPublic |
                System.Reflection.BindingFlags.Instance).Invoke(button, new object[]{EventArgs.Empty});
        }
        static void TestInfo(Picker f, float scale)
        {
            Mode prior=f.Selection;
            var info=f.Controls.OfType<Button>().Single(b=>b.AccessibleName==Ui.T("title"));
            var close=f.Controls.OfType<Button>().Single(b=>b.AccessibleName==Ui.T("close"));
            Check(info.Right<close.Left && info.Top==close.Top && info.AccessibleDescription.Contains(Ui.T("cheats")),
                "info left of close with accessible notice "+scale);
            MouseEvent(info,"Enter"); MouseEvent(info,"Hover");
            Check(f.InfoVisible && !f.Controls[0].Visible && !f.Controls[1].Visible,"hover previews info "+scale);
            MouseEvent(info,"Leave");
            Check(!f.InfoVisible && f.Controls[0].Visible && f.Selection==prior,"hover restores selection "+scale);
            MouseEvent(info,"Enter"); info.PerformClick(); MouseEvent(info,"Leave");
            Check(f.InfoVisible && f.Input(Keys.F1) && !f.InfoVisible && f.Selection==prior,
                "immediate click pins and F1 returns "+scale);
            MouseEvent(info,"Enter"); MouseEvent(info,"Hover");
            info.PerformClick();
            MouseEvent(info,"Leave");
            Check(f.InfoVisible,"click pins hover "+scale);
            using(var img=new Bitmap(f.Width,f.Height)) {
                f.DrawToBitmap(img,new Rectangle(0,0,img.Width,img.Height));
                img.Save(Path.Combine(Application.StartupPath,"info-"+(int)(100*scale)+".png"));
            }
            f.Input(Keys.Return); f.Input(Keys.Space); f.Input(Keys.Left); f.Input(Keys.Right);
            Check(f.InfoVisible && f.DialogResult==DialogResult.None && f.Selection==prior,
                "no accidental launch or selection under info "+scale);
            info.PerformClick();
            Check(!f.InfoVisible && f.Selection==prior,"click closes info "+scale);
            f.Input(Keys.F1);
            Check(f.InfoVisible && f.Input(Picker.PadKey(0,8192)) && !f.InfoVisible &&
                f.DialogResult==DialogResult.None && f.Selection==prior,"F1 opens and pad B returns "+scale);
            f.Input(Picker.PadKey(0,32768));
            Check(f.InfoVisible && f.Input(Keys.Escape) && !f.InfoVisible && f.Selection==prior,
                "pad Y opens and Escape returns "+scale);
            Check(f.Controls[(int)prior].Visible && f.DialogResult==DialogResult.None,
                "mode restored without starting a process "+scale);
        }
        static void TestPartySwap(string root, string exe)
        {
            string hub = Path.Combine(Path.GetDirectoryName(Launch.ChildPath(root)), "ue4ss", "Mods", "ModHub");
            Directory.CreateDirectory(Path.Combine(hub,"Scripts"));
            File.WriteAllText(Path.Combine(hub,"Scripts","main.lua"),"-- test");
            string path = Path.Combine(hub,"settings","PartySwap.lua");
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string fallback = Path.Combine(hub,"PartySwap.settings.lua");
            File.Delete(path);
            File.Delete(fallback);
            Check(Launch.ShowPicker(root),"missing settings ask");
            string before = "-- test\r\nreturn {\r\n    active = false,\r\n    custom = {\r\n        [\"Custom 1\"] = {\r\n            showLauncher = false,\r\n        },\r\n    },\r\n    values = {\r\n        field = true,\r\n";
            string after = "    },\r\n}\r\n";
            string off = "        showLauncher = false,\r\n";
            string on = "        showLauncher = true,\r\n";
            File.WriteAllText(fallback,before+off+after);
            Check(!Launch.ShowPicker(root),"Mod Hub fallback settings");
            File.WriteAllText(path,before+after);
            Check(Launch.ShowPicker(root),"old settings + unrelated custom preset ignore stale fallback");
            File.WriteAllText(path,before+off+off+after);
            Check(Launch.ShowPicker(root),"duplicate preference asks");
            File.WriteAllText(path,before+off);
            Check(Launch.ShowPicker(root),"partial save asks");
            foreach (string code in Ui.Languages)
            {
                File.WriteAllText(path,before+"        language = \"zh-Hant/"+code+"\",\r\n"+off+after);
                Check(!Launch.ShowPicker(root) && Ui.Language==code,"scoped language "+code);
                File.WriteAllText(path,before+"        language = \""+code+"\",\r\n"+on+after);
                Check(Launch.ShowPicker(root) && Ui.Language==code,"legacy language "+code);
            }
            foreach (string bad in new[] {"ja/ko/fr","xyz/fr","fr/","/ko"})
            {
                File.WriteAllText(path,before+"        language = \""+bad+"\",\r\n"+off+after);
                Check(!Launch.ShowPicker(root) && Ui.Language=="en","invalid scoped language "+bad);
            }
            File.WriteAllText(path,before+on+after);
            var req = new[]{exe,"-windowed"};
            int calls=0;
            bool shown;
            Mode mode;
            Func<Mode?> online=delegate { calls++; return Mode.Online; };
            for (int i=1;i<=2;i++) {
                var start=Launch.SelectStart(req,online,out mode,out shown);
                Check(shown && calls==i && mode==Mode.Online && start.Arguments==Launch.Disable+" -windowed",
                    "online asks every time "+i);
            }
            Check(File.ReadAllText(path)==before+on+after,"online leaves preferences unchanged");
            var mods=Launch.SelectStart(req,()=>Mode.Mods,out mode,out shown);
            Check(shown && mode==Mode.Mods && mods.Arguments=="-windowed","return to mods from online");
            File.WriteAllText(path,before+off+after);
            var direct=Launch.SelectStart(req,online,out mode,out shown);
            Check(!shown && calls==2 && mode==Mode.Mods && direct.Arguments=="-windowed",
                "hidden picker never replays online selection");
            Check(direct.EnvironmentVariables["DQM4_LAUNCHER_ACTIVE"]=="1","hidden launch keeps F4 toggle reachable");
            File.WriteAllText(path,before+on+after);
            Check(Launch.SelectStart(req,()=>null,out mode,out shown)==null && shown,"re-enabled picker can cancel");
        }
        [STAThread]
        public static int Main(string[] args)
        {
            // Run this same binary as an inert child in a space-containing mock game folder.
            if (Path.GetFileName(Application.ExecutablePath) == Launch.Game) {
                if (Environment.GetEnvironmentVariable("DQM4_LAUNCHER_ACTIVE")!="1") return 2;
                File.WriteAllLines("received.txt", args);
                return 0;
            }
            try {
                if (args.Length >= 3 && args[0] == "--expect-picker") {
                    Check(Launch.ShowPicker(args[1])==bool.Parse(args[2]),"Mod Hub registry -> picker " + args[2]);
                    if (args.Length>3) Check(Ui.Language==args[3],"registered language "+args[3]);
                    return 0;
                }
                string root=Path.Combine(Application.StartupPath,"fixtures","DRAGON QUEST MONSTERS ４");
                string exe=Path.Combine(root,Launch.Game);
                Directory.CreateDirectory(Path.GetDirectoryName(Launch.ChildPath(root)));
                File.Copy(Application.ExecutablePath,exe,true);
                File.WriteAllText(Launch.ChildPath(root),"mock");
                TestPartySwap(root,exe);
                var extra=new [] { "-windowed", "a b", "", "a\"b", @"a b\", "中文", @"one\\two", "--one=alpha" };
                var previousMarker=Environment.GetEnvironmentVariable("DQM4_LAUNCHER_ACTIVE");
                foreach (var mode in new[]{Mode.Mods,Mode.Online}) {
                    var req = new[]{exe,Launch.Disable,Launch.Disable}.Concat(extra).ToArray();
                    var ps=Launch.Build(req,mode);
                    Check(ps.FileName == exe && ps.WorkingDirectory == root && !ps.UseShellExecute,mode+" process path");
                    using(var c=Process.Start(ps)) { Check(c.WaitForExit(5000) && c.ExitCode==0,mode+" mock process"); }
                    var expected=mode==Mode.Mods ? extra : new[]{Launch.Disable}.Concat(extra).ToArray();
                    Check(expected.SequenceEqual(File.ReadAllLines(Path.Combine(root,"received.txt"))),mode+" exact arguments");
                    var unquoted=Launch.Build(exe.Split(' '),mode);
                    Check(unquoted.FileName==exe,mode+" split exe path");
                }
                Check(Environment.GetEnvironmentVariable("DQM4_LAUNCHER_ACTIVE")==previousMarker,
                    "launch marker stays in child process");
                foreach (var req in new[]{ new[]{"%command%"},new[]{"wrong.exe"},new string[0],new[]{"missing\\"+Launch.Game} }) {
                    bool rejected=false;
                    try { Launch.Build(req,Mode.Online); } catch(InvalidDataException) { rejected=true; } catch(FileNotFoundException) { rejected=true; }
                    Check(rejected,"reject invalid game command");
                }
                Check(!Launch.HasLoader(Process.GetCurrentProcess()),"query own modules");
                Check(Launch.Warning(Mode.Online,true)!=null && Launch.Warning(Mode.Online,null)!=null && Launch.Warning(Mode.Online,false)==null,"online verification");
                Check(Launch.Warning(Mode.Mods,true)==null && Launch.Warning(Mode.Mods,false)!=null,"mod verification");
                Check(Picker.PadKey(-1,4096)==Keys.None && Picker.PadKey(4096,4096)==Keys.None,"held gamepad A");
                Check(Picker.PadKey(0,4096)==Keys.Return && Picker.PadKey(0,8192)==Keys.Escape,"gamepad A/B");
                Check(Picker.PadKey(0,4)==Keys.Left && Picker.PadKey(0,8)==Keys.Right,"gamepad navigation");
                Check(Picker.PadKey(32768,32768)==Keys.None && Picker.PadKey(0,32768|4096)==Keys.F1,"Y edge takes priority over launch");
                Application.EnableVisualStyles();
                Check(Ui.Messages.All(kv=>kv.Value.Length==9 && kv.Value.All(v=>!string.IsNullOrWhiteSpace(v))),"complete picker catalog");
                foreach (string code in Ui.Languages) {
                    Ui.Set(code);
                    using(var f=new Picker(Mode.Online,1.25f)) {
                        ShowHidden(f);
                        using(var img=new Bitmap(f.Width,f.Height)) {
                            foreach (string view in new[]{"preview","info"}) {
                                if(view=="info") f.Input(Keys.F1);
                                f.DrawToBitmap(img,new Rectangle(0,0,img.Width,img.Height));
                                img.Save(Path.Combine(Application.StartupPath,view+"-"+code+".png"));
                            }
                        }
                        Check(f.InfoVisible && f.AccessibleName.Contains(Ui.T("choose")) &&
                            f.Controls.OfType<Button>().Any(b=>b.AccessibleName==Ui.T("title") &&
                                b.AccessibleDescription.Contains(Ui.T("cheats"))),"picker and notice "+code);
                    }
                }
                Ui.Set("unknown");
                Check(Ui.Language=="en","language fallback");
                foreach(float scale in new[]{1f,1.25f,1.5f,2f})
                using(var f=new Picker(Mode.Mods,scale)) {
                    ShowHidden(f);
                    Check(f.DialogResult==DialogResult.None && f.Selection==Mode.Mods,"no auto launch "+scale);
                    using(var img=new Bitmap(f.Width,f.Height)) {
                        if (scale==1.5f || scale==1.25f) f.Input(Keys.Right);
                        f.DrawToBitmap(img,new Rectangle(0,0,img.Width,img.Height));
                        img.Save(Path.Combine(Application.StartupPath,"preview-"+(int)(100*scale)+".png"));
                        Check(img.GetPixel((int)(68*scale),(int)(155*scale)).ToArgb()!=f.BackColor.ToArgb()
                            && img.GetPixel((int)(355*scale),(int)(155*scale)).ToArgb()!=f.BackColor.ToArgb(),"both buttons painted "+scale);
                    }
                    TestInfo(f,scale);
                    f.Input(Keys.Right); f.Input(Keys.Return);
                    Check(f.Selection==Mode.Online && f.DialogResult==DialogResult.OK,"confirm online "+scale);
                }
                using(var f=new Picker(Mode.Online)) {
                    ShowHidden(f);
                    Check(f.Selection == Mode.Online && f.DialogResult == DialogResult.None, "remember focus only");
                    ((Button)f.Controls[0]).PerformClick();
                    Check(f.DialogResult==DialogResult.OK && f.Selection==Mode.Mods,"click mods");
                }
                using(var f=new Picker(Mode.Mods)) {
                    ShowHidden(f);
                    ((Button)f.Controls[1]).PerformClick();
                    Check(f.DialogResult==DialogResult.OK && f.Selection==Mode.Online,"click online");
                }
                using(var f=new Picker(Mode.Online)) {
                    f.Input(Keys.Left); f.Input(Keys.Space);
                    Check(f.Selection==Mode.Mods && f.DialogResult==DialogResult.OK,"confirm mods");
                }
                using(var f=new Picker(Mode.Online)) {
                    f.Input(Keys.Escape);
                    Check(f.DialogResult==DialogResult.Cancel,"cancel");
                }
                Console.WriteLine("PASS TOTAL: "+count);
                return 0;
            } catch(Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
    }
}
