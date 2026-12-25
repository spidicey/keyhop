// Drives the real Keyhop.exe with key presses, and checks what a test window receives.
// Usage: Keyhop.Smoke.exe <path to Keyhop.exe> <folder for screenshots>
//        Keyhop.Smoke.exe --scale <steps above the recommended scaling>
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Keyhop;
using Keyhop.Core;

internal static class Smoke
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr FindWindow(string type, string title);

    private const string Text = "Alpha     Bravo     Charlie\r\n\r\nDelta     Echo     Foxtrot\r\n\r\nThe quick brown fox jumps over the lazy dog\r\n\r\nI am in here for testing the program so it is up to me";
    private static Form form;
    private static TextBox text;
    private static Panel from, to;
    private static ListBox list;
    private static Button button;
    private static CheckBox[] boxes;
    private static int clicks, rights, doubles;
    private static Point? pressed, released;
    private static string shots;
    private static int failed;

    [STAThread]
    private static int Main(string[] args)
    {
        if (args[0] == "--scale") return Scaling.Raise(int.Parse(args[1])) ? 0 : 1;
        args[0] = Path.GetFullPath(args[0]); // Windows will not start a program from a path with forward slashes
        shots = args[1];
        Directory.CreateDirectory(shots);
        Application.EnableVisualStyles();
        Build();
        var app = Process.Start(args[0]);
        var result = 1;
        form.Shown += (_, __) => new Thread(() =>
        {
            try { Run(args[0]); result = failed == 0 ? 0 : 1; }
            catch (Exception e) { Console.WriteLine("CRASH " + e); Shot("crash"); }
            form.BeginInvoke((Action)form.Close);
        }) { IsBackground = true }.Start();
        Application.Run(form);
        if (app.HasExited) { Console.WriteLine("FAIL  Keyhop stopped by itself, code " + app.ExitCode); result = 1; }
        else app.Kill();
        Console.WriteLine(result == 0 ? "All passed" : failed + " failed");
        return result;
    }

    private static void Build()
    {
        form = new Form { Text = "Keyhop smoke test", StartPosition = FormStartPosition.Manual, Bounds = new Rectangle(60, 40, 900, 640), BackColor = Color.White, Font = new Font("Segoe UI", 10) };
        text = new TextBox { Multiline = true, Bounds = new Rectangle(20, 20, 520, 190), Text = Text, Font = new Font("Segoe UI", 11), HideSelection = false };
        button = new Button { Text = "Press me", Bounds = new Rectangle(600, 24, 120, 34) };
        button.Click += (_, __) => clicks++;
        boxes = new[] { "Milk", "Bread", "Eggs" }.Select((name, i) => new CheckBox { Text = name, Bounds = new Rectangle(600, 80 + i * 36, 120, 28) }).ToArray();
        from = Box("Parcel", new Rectangle(20, 240, 160, 90));
        to = Box("Doorstep", new Rectangle(380, 240, 160, 90));
        list = new ListBox { Bounds = new Rectangle(600, 220, 240, 340) };
        for (var i = 1; i <= 200; i++) list.Items.Add("Row " + i);
        from.MouseDown += (_, e) => { if (e.Button == MouseButtons.Left) pressed = from.PointToScreen(e.Location); };
        from.MouseUp += (_, e) => { if (e.Button == MouseButtons.Left) released = from.PointToScreen(e.Location); if (e.Button == MouseButtons.Right) rights++; };
        from.MouseDoubleClick += (_, __) => doubles++;
        form.Controls.AddRange(new Control[] { text, button, from, to, list });
        form.Controls.AddRange(boxes);
    }

    private static Panel Box(string name, Rectangle bounds)
    {
        var panel = new Panel { Bounds = bounds, BackColor = Color.Gainsboro };
        panel.Paint += (_, e) => TextRenderer.DrawText(e.Graphics, name, form.Font, panel.ClientRectangle, Color.Black, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        return panel;
    }

    private static T Ui<T>(Func<T> get) => (T)form.Invoke(get);
    private static void Ui(Action act) => form.Invoke(act);

    private static void Check(string what, bool ok, string detail = "")
    {
        Console.WriteLine((ok ? "ok    " : "FAIL  ") + what + (ok ? "" : "   " + detail));
        if (!ok) { failed++; Shot("fail-" + failed); }
    }

    private static void Shot(string name)
    {
        var area = Screen.PrimaryScreen.Bounds;
        using (var picture = new Bitmap(area.Width, area.Height))
        {
            using (var g = Graphics.FromImage(picture)) g.CopyFromScreen(area.Location, Point.Empty, area.Size);
            picture.Save(Path.Combine(shots, name + ".png"), ImageFormat.Png);
        }
    }

    // Keys as a keyboard would send them, without Keyhop's own mark.
    private static void Send(int vk, bool down)
    {
        var input = Mouse.Key(vk, down);
        input.Data.Key.Extra = IntPtr.Zero;
        Native.SendInput(1, new[] { input }, Marshal.SizeOf<Native.INPUT>());
        Thread.Sleep(25);
    }

    private static void Press(params int[] keys)
    {
        foreach (var key in keys) Send(key, true);
        foreach (var key in keys.Reverse()) Send(key, false);
        Thread.Sleep(60);
    }

    private const int Ctrl = Native.VK_CONTROL, Shift = Native.VK_SHIFT, Enter = Native.VK_RETURN, Quote = 0xDE, Tick = 0xC0, Semicolon = 0xBA, Slash = 0xBF;

    private static void Open() { Press(Ctrl, Enter); Thread.Sleep(900); }
    private static void Type(string label) { foreach (var c in label) Press(char.ToUpperInvariant(c)); }

    /// <summary>The label Keyhop will give to what is at a point. Call before opening the labels.</summary>
    private static string LabelAt(Point p, bool words = false)
    {
        var target = Target.Current();
        var area = target.Window ?? target.Bounds;
        var grey = target.Capture(area, out var w, out var h);
        var found = Detect.Boxes(grey, w, h).Select(b => b.Offset(area.X, area.Y)).ToList();
        var items = Labels.Merge(words ? Labels.JoinPunctuation(found) : Labels.GroupWords(found));
        var at = new Pt((p.X - target.Screen.X) / target.Scale, (p.Y - target.Screen.Y) / target.Scale);
        var i = Enumerable.Range(0, items.Count).Where(n => items[n].Inset(-2, -2).Contains(at)).OrderBy(n => items[n].Area).DefaultIfEmpty(-1).First();
        if (i < 0) throw new Exception("Nothing found at " + p);
        return Labels.Make(items.Count)[i];
    }

    private static Point Middle(Control c) => Ui(() => c.PointToScreen(new Point(c.Width / 2, c.Height / 2)));

    private static Point Word(string word) => Ui(() =>
    {
        var i = text.Text.IndexOf(word, StringComparison.Ordinal);
        Point a = text.GetPositionFromCharIndex(i), b = text.GetPositionFromCharIndex(i + word.Length - 1);
        return text.PointToScreen(new Point((a.X + b.X) / 2 + 3, a.Y + text.Font.Height / 2));
    });

    private static void Reset()
    {
        Ui(() => { text.Text = Text; text.SelectionStart = text.TextLength; text.Focus(); clicks = rights = doubles = 0; pressed = released = null; });
        Thread.Sleep(700); // longer than a double-click, so tests do not run into each other
    }

    private static string Clip()
    {
        for (var i = 0; ; i++)
            try { return Ui(() => Clipboard.GetText()); } catch (ExternalException) when (i < 20) { Thread.Sleep(50); }
    }

    private static string Edited(string label, params int[] keys) => Edited(label, () => Press(keys));

    private static string Edited(string label, Action act)
    {
        Open(); Type(label); Thread.Sleep(250);
        act();
        Thread.Sleep(1600);
        return Ui(() => text.Text);
    }

    private static void Run(string exe)
    {
        Thread.Sleep(2500);
        // A click brings the window to the front even where Windows refuses to let programs do so.
        Ui(() => { form.TopMost = true; form.Activate(); });
        var blank = Ui(() => form.PointToScreen(new Point(300, 480)));
        Mouse.Use(Tool.Left, blank);
        Ui(() => form.TopMost = false);
        Reset();
        Console.WriteLine("Screen " + Screen.PrimaryScreen.Bounds + ", scale " + Target.Current().Scale + ", front window " + (Target.Current().Window?.ToString() ?? "none"));
        Check("test window is in front", Native.GetForegroundWindow() == Ui(() => form.Handle));

        Open();
        Shot("1-labels");
        Press(Native.VK_ESCAPE);
        Press('Z');
        Check("Esc closes the labels and typing goes to the app", Ui(() => text.Text.EndsWith("z", StringComparison.OrdinalIgnoreCase)), Ui(() => text.Text));

        Reset();
        var label = LabelAt(Middle(button));
        Open(); Press('1'); Type(label); Thread.Sleep(500);
        Check("1 clicks", clicks == 1, clicks + " clicks with label " + label);

        Reset();
        label = LabelAt(Middle(from));
        Open(); Press('2'); Type(label); Thread.Sleep(500);
        Check("2 right-clicks", rights == 1, rights + " right clicks");

        Reset();
        Open(); Press('3'); Type(label); Thread.Sleep(500);
        Check("3 double-clicks", doubles == 1, doubles + " double clicks");

        Reset();
        Open(); Type(label); Thread.Sleep(400);
        var off = Mouse.Position;
        Check("a label moves the pointer without clicking", Math.Abs(off.X - Middle(from).X) < 12 && Math.Abs(off.Y - Middle(from).Y) < 12 && pressed == null, off + " " + pressed);
        Shot("2-landed");
        Press(Enter); Thread.Sleep(700);
        Check("Enter clicks there once", pressed != null && doubles == 0, pressed + " " + doubles);

        Reset();
        Open(); Type(label); Thread.Sleep(300);
        Press(Enter); Press(Enter); Thread.Sleep(600);
        Check("Enter twice double-clicks", doubles == 1, doubles + " double clicks");
        Check("neither Enter reached the app", Ui(() => text.Text) == Text);

        Reset();
        string start = LabelAt(Word("Bravo"), true), end = LabelAt(Word("Foxtrot"), true);
        Open(); Press('6'); Thread.Sleep(200); Type(start); Type(end); Thread.Sleep(1500);
        var selected = Ui(() => text.SelectedText);
        Check("6 selects text", selected.StartsWith("Bravo") && selected.EndsWith("Foxtrot"), "'" + selected + "'");

        Reset();
        Ui(() => Clipboard.SetText("before"));
        label = LabelAt(Word("Charlie"));
        Edited(label, Ctrl, 'C');
        Check("Ctrl+C copies what the pointer landed on", Clip() == "Charlie", "'" + Clip() + "'");
        Shot("3-copied");

        Reset();
        label = LabelAt(Word("Echo"));
        var after = Edited(label, Ctrl, 'X');
        Check("Ctrl+X cuts it", Clip() == "Echo" && after == Text.Replace("Echo", ""), "'" + Clip() + "' " + after);

        Reset();
        label = LabelAt(Word("Delta"));
        after = Edited(label, Ctrl, Shift, 'V');
        Check("Ctrl+Shift+V replaces it", after == Text.Replace("Delta", "Echo"), after);

        Reset();
        label = LabelAt(Word("Alpha"));
        after = Edited(label, () => { Press(Native.VK_RIGHT); Thread.Sleep(200); Press(Ctrl, 'V'); });
        Check("right arrow then Ctrl+V pastes at the end of a word", after == Text.Replace("Alpha", "AlphaEcho"), after);

        Reset();
        label = LabelAt(Word("Foxtrot"));
        after = Edited(label, Native.VK_BACK);
        Check("Backspace deletes it", after == Text.Replace("Foxtrot", ""), after);

        Reset();
        label = LabelAt(Middle(button));
        after = Edited(label, Native.VK_BACK);
        Check("Backspace on a button changes nothing", after == Text && clicks == 0, after + " " + clicks);
        Shot("4-refused");

        Reset();
        label = LabelAt(Word("quick"), true);
        Open(); Press(Quote); Thread.Sleep(300);
        Shot("5-words");
        Press('3'); Type(label); Thread.Sleep(600);
        Check("' labels single words", Ui(() => text.SelectedText).Trim() == "quick", "'" + Ui(() => text.SelectedText) + "' with label " + label);

        Reset();
        var labels = boxes.Select(b => LabelAt(Ui(() => b.PointToScreen(new Point(30, b.Height / 2))))).ToArray();
        Open(); Press(Ctrl, 'M'); foreach (var l in labels) Type(l);
        Thread.Sleep(300);
        Shot("6-multi-select");
        Press(Enter); Thread.Sleep(900);
        Check("multi-select clicks every pick", Ui(() => boxes.All(b => b.Checked)), string.Join(" ", labels));

        Reset();
        labels = new[] { LabelAt(Word("Alpha")), LabelAt(Word("Echo")) };
        Open(); Press(Ctrl, 'M'); foreach (var l in labels) Type(l);
        Press(Ctrl, 'C'); Thread.Sleep(2500);
        Check("multi-select copies every pick", Clip() == "Alpha\r\nEcho", "'" + Clip() + "'");

        Reset();
        start = LabelAt(Middle(from)); end = LabelAt(Middle(to));
        Open(); Press('5'); Type(start); Type(end); Thread.Sleep(1500);
        Check("5 drags", pressed != null && released is Point drop && Math.Abs(drop.X - Middle(to).X) < 12, pressed + " to " + released);

        Reset();
        var row = Middle(list);
        Native.SetCursorPos(row.X, row.Y);
        Open(); Press(Native.VK_SPACE); Thread.Sleep(1500);
        var down = Ui(() => list.TopIndex);
        Shot("7-scrolled");
        Press(Shift, Native.VK_SPACE); Thread.Sleep(1500);
        var up = Ui(() => list.TopIndex);
        Press(Native.VK_ESCAPE);
        Check("Space scrolls down and Shift+Space up", down > 3 && up == 0, down + " then " + up);

        Reset();
        Open(); Press(Quote); Press(Tick); Thread.Sleep(300); Shot("8-reveal");
        Press(Slash); Thread.Sleep(300); Shot("9-all-keys");
        Press(Slash); Press(Semicolon); Thread.Sleep(600); Shot("10-grid");
        Press(Semicolon); Thread.Sleep(600); Press(Native.VK_TAB); Thread.Sleep(900); Shot("11-whole-screen");
        Press(Ctrl, Enter); Thread.Sleep(400);
        Shot("12-closed");
        Press('Q');
        Check("the shortcut closes the labels again, and no other key reached the app", string.Equals(Ui(() => text.Text), Text + "q", StringComparison.OrdinalIgnoreCase), Ui(() => text.Text));

        Reset();
        for (var i = 0; i < 6; i++) { Open(); Press(Quote); Press(Tick); Press(Slash); Press(Slash); Press(Native.VK_TAB); Press(Quote); Press(Native.VK_ESCAPE); }
        Check("quick key presses on a full screen of labels never reach the app", Ui(() => text.Text) == Text, Ui(() => text.Text));

        Reset();
        Open(); Mouse.Run(() => { }); // a real mouse click, without Keyhop's mark, closes the labels
        var click = new[] { 2, 4 }.Select(flag => new Native.INPUT { Data = new Native.INPUTUNION { Mouse = new Native.MOUSEINPUT { Flags = flag } } }).ToArray();
        Native.SetCursorPos(Word("Foxtrot").X, Word("Foxtrot").Y);
        Native.SendInput(2, click, Marshal.SizeOf<Native.INPUT>()); Thread.Sleep(300);
        Press('W');
        Check("a mouse click closes the labels", Ui(() => text.Text.Length) == Text.Length + 1, Ui(() => text.Text));

        Check("no key is left stuck", !new[] { Ctrl, Shift, Native.VK_MENU, Enter }.Any(Native.IsDown));

        Process.Start(exe).WaitForExit(5000);
        Thread.Sleep(1500);
        var settings = FindWindow(null, "Keyhop Settings");
        Check("opening Keyhop again shows its settings in front", settings != IntPtr.Zero && Native.GetForegroundWindow() == settings);
        Shot("13-settings");
    }
}
