using System;
using System.Drawing;
using System.Threading;
using System.Windows.Forms;

namespace Keyhop
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            using (var opened = new EventWaitHandle(false, EventResetMode.AutoReset, "Keyhop.OpenSettings", out var isFirst))
            {
                // Opening Keyhop again while it runs is the natural way to look for its settings.
                if (!isFirst)
                {
                    Native.AllowSetForegroundWindow(-1); // or the settings would open behind the window in front
                    opened.Set();
                    return;
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
                using (var app = new TrayApp())
                {
                    var ui = SynchronizationContext.Current;
                    ThreadPool.RegisterWaitForSingleObject(opened, (_, __) => ui.Post(___ => app.ShowSettings(), null), null, -1, false);
                    Application.Run();
                }
            }
        }
    }

    internal sealed class TrayApp : NativeWindow, IDisposable
    {
        private readonly HintSession session = new HintSession();
        private readonly NotifyIcon icon;
        private readonly ToolStripMenuItem show;
        private SettingsForm settings;

        public TrayApp()
        {
            CreateHandle(new CreateParams { Caption = "Keyhop shortcut" });
            show = new ToolStripMenuItem("Show Labels", null, (_, __) => session.Toggle());
            var menu = new ContextMenuStrip();
            menu.Items.Add(show);
            menu.Items.Add("Settings…", null, (_, __) => ShowSettings());
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Quit Keyhop", null, (_, __) => Application.Exit());
            icon = new NotifyIcon
            {
                Icon = new Icon(Icon.ExtractAssociatedIcon(Application.ExecutablePath), SystemInformation.SmallIconSize),
                Text = "Keyhop", ContextMenuStrip = menu, Visible = true,
            };
            icon.DoubleClick += (_, __) => ShowSettings();

            var works = Register(AppSettings.Hotkey);
            if (!works)
                icon.ShowBalloonTip(8000, "Keyhop", AppSettings.Hotkey.Name + " is taken by another app. Choose a different shortcut in Settings.", ToolTipIcon.Warning);
            else if (!AppSettings.WelcomeShown)
                icon.ShowBalloonTip(8000, "Keyhop is ready", "Press " + AppSettings.Hotkey.Name + " to label everything you can click.", ToolTipIcon.None);
            AppSettings.WelcomeShown = true;
        }

        private bool Register(Hotkey? wanted)
        {
            Native.UnregisterHotKey(Handle, 1);
            if (!(wanted is Hotkey hotkey)) return true;
            var works = Native.RegisterHotKey(Handle, 1, hotkey.Modifiers | 0x4000, hotkey.Vk); // 0x4000: holding it is one press
            show.Text = works ? "Show Labels (" + hotkey.Name + ")" : "Show Labels (" + hotkey.Name + " is taken by another app)";
            return works;
        }

        public void ShowSettings()
        {
            if (settings == null || settings.IsDisposed) settings = new SettingsForm(Register);
            settings.Show();
            settings.Activate();
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == Native.WM_HOTKEY) session.Toggle();
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            icon.Visible = false;
            icon.Dispose();
            Native.UnregisterHotKey(Handle, 1);
            DestroyHandle();
        }
    }
}
