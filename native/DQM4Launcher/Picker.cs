using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace DqmLauncher
{
    internal sealed class Picker : Form
    {
        internal Mode Selection { get; private set; }
        readonly Button[] cards = new Button[2];
        readonly Timer poll = new Timer { Interval = 35 };
        readonly int[] oldPad = { -1, -1, -1, -1 };
        readonly float scale;
        readonly Button dismiss, info;
        bool closeHot, infoHot, pinned, hoverDismissed;
        internal bool InfoVisible { get; private set; }
        readonly string InfoTitle = Ui.T("title");
        readonly string[] Disclaimer = {
            Ui.T("scope"), Ui.T("data"), Ui.T("cheats"), Ui.T("rules"), Ui.T("risk")
        };
        static readonly Color Gold = Color.FromArgb(255, 210, 130);
        static readonly Color Mint = Color.FromArgb(113, 237, 213);
        static readonly Color White = Color.FromArgb(241, 247, 255);
        static readonly Color Muted = Color.FromArgb(170, 191, 215);
        const int W = 610, H = 337;
        [StructLayout(LayoutKind.Sequential)]
        struct PadState
        {
            public uint Packet;
            public ushort Buttons;
            public byte LT, RT;
            public short LX, LY, RX, RY;
        }
        [DllImport("xinput1_4.dll")] static extern int XInputGetState(int index, out PadState pad);
        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int v, int cb);

        public Picker(Mode last, float uiScale = 0)
        {
            Text = "DQM4 " + Ui.T("launcher");
            AccessibleName = "DQM4 " + Ui.T("choose");
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.None;
            AutoScaleMode = AutoScaleMode.None;
            DoubleBuffered = true;
            BackColor = Color.FromArgb(12, 23, 40);
            using (var g = Graphics.FromHwnd(IntPtr.Zero))
                scale = uiScale > 0 ? uiScale : Math.Min(g.DpiX / 96f,
                    Math.Min((Screen.PrimaryScreen.WorkingArea.Width - 16f) / W, (Screen.PrimaryScreen.WorkingArea.Height - 16f) / H));
            ClientSize = new Size(S(W), S(H));
            for (int i = 0; i < 2; ++i)
            {
                Mode m = (Mode)i;
                var name = Ui.T(i == 0 ? "mods" : "online");
                var b = NewButton(i, name, 28 + i * 284, 113, 270, 155);
                cards[i] = b;
                b.Paint += (s,e) => DrawCard(e.Graphics, m);
                b.MouseMove += (s,e) => { if (ContainsFocus && !b.Focused) Choose(m); };
                b.Enter += (s,e) => Choose(m);
                b.Click += (s,e) => Confirm(m);
            }
            dismiss = NewButton(2, Ui.T("close"), 556, 14, 36, 36);
            dismiss.TabStop = false;
            dismiss.MouseEnter += (s,e) => { closeHot = true; dismiss.Invalidate(); };
            dismiss.MouseLeave += (s,e) => { closeHot = false; dismiss.Invalidate(); };
            dismiss.Paint += (s,e) => {
                DrawHeaderBackground(e.Graphics);
                if (closeHot) Fill(e.Graphics, Color.FromArgb(54, 74, 96), 1, 1, 34, 34, 17);
                using (var pen = new Pen(closeHot ? White : Muted, 1.7f)) {
                    e.Graphics.DrawLine(pen, 12, 12, 24, 24); e.Graphics.DrawLine(pen, 12, 24, 24, 12);
                }
            };
            dismiss.Click += (s,e) => Close();
            info = NewButton(3, InfoTitle, 514, 14, 36, 36);
            info.TabStop = false;
            info.AccessibleDescription = string.Join(" ", Disclaimer);
            info.MouseEnter += (s,e) => { infoHot = true; info.Invalidate(); };
            info.MouseHover += (s,e) => { if (!hoverDismissed && !InfoVisible) ShowInfo(true, false); };
            info.MouseLeave += (s,e) => {
                infoHot = hoverDismissed = false;
                if (InfoVisible && !pinned) ShowInfo(false, false);
                info.Invalidate();
            };
            info.Paint += (s,e) => DrawInfoIcon(e.Graphics);
            info.Click += (s,e) => ShowInfo(!pinned, true);
            Selection = last;
            ActiveControl = cards[(int)last];
            Shown += (s,e) => { Choose(last); poll.Start(); };
            poll.Tick += ReadPad;
            Deactivate += (s,e) => { for (int i=0; i<4; i++) oldPad[i] = -1; };
        }

        int S(int n) { return (int)Math.Round(n * scale); }
        Button NewButton(int index, string name, int x, int y, int w, int h)
        {
            var b = new Button { FlatStyle=FlatStyle.Flat, TabIndex=index, AccessibleName=name,
                Bounds=new Rectangle(S(x), S(y), S(w), S(h)), Cursor=Cursors.Hand,
                BackColor=BackColor, UseVisualStyleBackColor=false };
            b.FlatAppearance.BorderSize = 0;
            b.FlatAppearance.MouseDownBackColor = b.FlatAppearance.MouseOverBackColor = BackColor;
            Controls.Add(b);
            return b;
        }
        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            if (Environment.OSVersion.Version.Build >= 22000)
            {
                int round = 2;
                DwmSetWindowAttribute(Handle,33,ref round,4);
            }
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (InfoVisible && e.Button == MouseButtons.Left) {
                ShowInfo(false, false);
                return;
            }
            if (e.Button==MouseButtons.Left && e.Y < S(105)) {
                ReleaseCapture(); SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero);
            }
            base.OnMouseDown(e);
        }
        void ShowInfo(bool show, bool pin)
        {
            pinned = show && pin;
            hoverDismissed = !show && infoHot;
            InfoVisible = show;
            if (show && ContainsFocus) info.Focus();
            foreach (var card in cards) card.Visible = !show;
            if (!show && ContainsFocus) cards[(int)Selection].Focus();
            Invalidate(true);
        }
        internal void Choose(Mode mode)
        {
            if (InfoVisible) return;
            Selection = mode;
            if (!cards[(int)mode].Focused && Visible) cards[(int)mode].Focus();
            foreach (var b in cards) b.Invalidate();
        }
        internal void Confirm(Mode mode)
        {
            if (InfoVisible) return;
            Selection = mode;
            DialogResult = DialogResult.OK;
            Close();
        }
        internal bool Input(Keys key)
        {
            if (key == Keys.F1) { ShowInfo(!pinned, true); return true; }
            if (InfoVisible) {
                if (key == Keys.Escape) ShowInfo(false, false);
                return key == Keys.Escape || key == Keys.Return || key == Keys.Space ||
                    key == Keys.Left || key == Keys.Right || key == Keys.Up || key == Keys.Down;
            }
            switch (key)
            {
                case Keys.Left: case Keys.Up: Choose(Mode.Mods); return true;
                case Keys.Right: case Keys.Down: Choose(Mode.Online); return true;
                case Keys.Return: case Keys.Space: Confirm(Selection); return true;
                case Keys.Escape: DialogResult = DialogResult.Cancel; Close(); return true;
                default: return false;
            }
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys key)
        {
            return Input(key) || base.ProcessCmdKey(ref msg,key);
        }
        internal static Keys PadKey(int before, int now)
        {
            // Never use a held A button from Steam's Play action to accept the default.
            if (before < 0) return Keys.None;
            int edge = now & ~before;
            if ((edge & 8192) != 0) return Keys.Escape;
            if ((edge & 32768) != 0) return Keys.F1; // Y
            if ((edge & 4) != 0) return Keys.Left;
            if ((edge & 8) != 0) return Keys.Right;
            if ((edge & 4096) != 0) return Keys.Return;
            return Keys.None;
        }
        void ReadPad(object sender, EventArgs e)
        {
            if (!ContainsFocus || ActiveForm != this) return;
            try {
                for (int i=0; i<4; i++) {
                    PadState pad;
                    if (XInputGetState(i,out pad)!=0) { oldPad[i]=-1; continue; }
                    var now = pad.Buttons | (pad.LX < -16000 ? 4 : pad.LX > 16000 ? 8 : 0);
                    Keys k = PadKey(oldPad[i],now);
                    oldPad[i]=now;
                    if (Input(k)) return;
                }
            } catch (DllNotFoundException) { poll.Stop(); }
              catch (EntryPointNotFoundException) { poll.Stop(); }
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) poll.Dispose();
            base.Dispose(disposing);
        }

        void Prepare(Graphics g)
        {
            g.SmoothingMode=SmoothingMode.AntiAlias;
            g.TextRenderingHint=TextRenderingHint.AntiAliasGridFit;
            g.ScaleTransform(scale,scale);
        }
        static GraphicsPath Round(float x,float y,float w,float h,float r)
        {
            var path = new GraphicsPath(); float d=r*2;
            path.AddArc(x,y,d,d,180,90); path.AddArc(x+w-d,y,d,d,270,90);
            path.AddArc(x+w-d,y+h-d,d,d,0,90); path.AddArc(x,y+h-d,d,d,90,90);
            path.CloseFigure(); return path;
        }
        static void Fill(Graphics g,Color color,int x,int y,int w,int h,int r)
        {
            using(var path=Round(x,y,w,h,r)) using(var b=new SolidBrush(color)) g.FillPath(b,path);
        }
        static void Label(Graphics g,string text,float x,float y,float size, Color color,bool bold=false,float maxWidth=0)
        {
            string family=Ui.Language=="ja" ? "Yu Gothic UI" : Ui.Language=="ko" ? "Malgun Gothic" :
                Ui.Language=="zh-Hant" ? "Microsoft JhengHei UI" : Ui.Language=="zh-Hans" ? "Microsoft YaHei UI" : "Segoe UI";
            var style=bold?FontStyle.Bold:FontStyle.Regular;
            var format=StringFormat.GenericTypographic;
            using (format)
            using (var brush=new SolidBrush(color)) {
                if (maxWidth>0) {
                    using(var baseFont=new Font(family,size,style,GraphicsUnit.Pixel)) {
                        float width=g.MeasureString(text,baseFont,PointF.Empty,format).Width;
                        if (width>maxWidth) size*=maxWidth/width;
                    }
                }
                using (var font=new Font(family,size,style,GraphicsUnit.Pixel))
                    g.DrawString(text,font,brush,x,y,format);
            }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            var g=e.Graphics;
            Prepare(g);
            using (var header = new LinearGradientBrush(new Rectangle(0,0,W,103), Color.FromArgb(26,46,72), BackColor,90f))
                g.FillRectangle(header,0,0,W,103);
            using (var p=new Pen(Color.FromArgb(53,73,96),1))
            {
                g.DrawRectangle(p,0,0,W-1,H-1);
                g.DrawLine(p,28,287,W-28,287);
            }
            using(var p=new Pen(Gold,1.6f)) using(var b=new SolidBrush(Gold))
            {
                g.DrawEllipse(p,31,24,17,17);
                g.FillPolygon(b,new[]{new Point(39,19),new Point(42,30),new Point(53,32),new Point(42,35),
                    new Point(39,46),new Point(37,35),new Point(26,32),new Point(37,30)});
            }
            Label(g,"DQM4",61,21,16,Gold,true);
            Label(g,Ui.T("launcher"),120,22,14,Muted);
            if (InfoVisible) { DrawInfo(g); return; }
            Label(g,Ui.T("choose"),28,56,29,White,true,552);
            Label(g,"←  →   "+Ui.T("move"),30,302,13,Muted,false,100);
            Label(g,"Enter / A   "+Ui.T("start"),140,302,13,Muted,false,123);
            Label(g,"Esc / B   "+Ui.T("cancel"),274,302,13,Muted,false,108);
            Label(g,"F1 / Y   "+Ui.T("info"),395,302,13,Muted,false,84);
            Label(g,Ui.T("once"),494,302,13,Muted,false,90);
        }
        void DrawHeaderBackground(Graphics g)
        {
            Prepare(g);
            using (var header = new LinearGradientBrush(new Rectangle(0,-14,W,103), Color.FromArgb(26,46,72), BackColor,90f))
                g.FillRectangle(header,-1,-1,38,38);
        }
        void DrawInfoIcon(Graphics g)
        {
            DrawHeaderBackground(g);
            Color ink = InfoVisible ? Mint : infoHot ? White : Muted;
            if (infoHot || InfoVisible) Fill(g, Color.FromArgb(41,66,88),1,1,34,34,17);
            using (var pen = new Pen(ink,1.6f))
            using (var dot = new SolidBrush(ink)) {
                g.DrawEllipse(pen,8,8,20,20);
                g.FillEllipse(dot,16.6f,11.9f,2.8f,2.8f);
                pen.Width = 2f;
                pen.StartCap = pen.EndCap = LineCap.Round;
                g.DrawLine(pen,18,17.5f,18,23);
            }
        }
        void DrawInfo(Graphics g)
        {
            var bg = Color.FromArgb(24,43,64);
            using (var shape = Round(28,61,554,208,14))
            using (var brush = new SolidBrush(bg))
            using (var edge = new Pen(Color.FromArgb(78,119,143),1.2f)) {
                g.FillPath(brush,shape);
                g.DrawPath(edge,shape);
                var arrow = new [] { new Point(524,62), new Point(532,54), new Point(540,62) };
                g.FillPolygon(brush,arrow);
                g.DrawLines(edge,arrow);
                g.DrawLine(edge,50,194,560,194);
            }
            Label(g,InfoTitle,50,75,21,Mint,true,510);
            for (int i=0; i<3; i++) Label(g,Disclaimer[i],50,108+i*28,15,i==2 ? Gold : White,false,510);
            Label(g,Disclaimer[3],50,206,15,White,false,510);
            Label(g,Disclaimer[4],50,232,15,White,false,510);
            Label(g,"Esc / B   "+Ui.T("back"),30,302,13,Muted,false,185);
            Label(g,Ui.T(pinned ? "hide" : "pin"),333,302,13,Muted,false,248);
        }
        void DrawCard(Graphics g, Mode mode)
        {
            Prepare(g);
            bool active=mode==Selection, mods=mode==Mode.Mods;
            var accent=mods?Gold:Mint;
            var start=mods?Color.FromArgb(60,52,43):Color.FromArgb(16,65,72);
            using(var shape=Round(1,1,267,152,15))
            using(var bg=new LinearGradientBrush(new Rectangle(0,0,270,155),active?start:Color.FromArgb(28,46,69),
                    Color.FromArgb(19,33,52),40f))
            using(var line=new Pen(active?accent:Color.FromArgb(66,91,118),active?2f:1.2f))
            { g.FillPath(bg,shape); g.DrawPath(line,shape); }
            using(var pen=new Pen(accent,2))
            {
                pen.StartCap=pen.EndCap=LineCap.Round;
                pen.LineJoin=LineJoin.Round;
                if (mods) {
                    g.DrawPolygon(pen,new[]{new Point(23,32),new Point(39,24),new Point(55,32),new Point(39,40)});
                    for(int y=39;y<=46;y+=7) g.DrawLines(pen,new[]{new Point(23,y),new Point(39,y+8),new Point(55,y)});
                } else {
                    g.DrawEllipse(pen,23,23,31,31); g.DrawEllipse(pen,32,23,13,31);
                    g.DrawLine(pen,24,38,53,38);
                }
                pen.Color=active?accent:Muted;
                g.DrawLine(pen,224,33,241,33);
                g.DrawLines(pen,new[]{new Point(234,26),new Point(241,33),new Point(234,40)});
            }
            Label(g,Ui.T(mods?"mods":"online"),22,68,24,active?accent:White,true,226);
            Label(g,Ui.T(mods?"load":"disable"),23,111,15,Color.FromArgb(198,215,232),false,226);
        }
    }
}
