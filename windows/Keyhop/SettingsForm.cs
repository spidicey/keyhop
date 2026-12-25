using System;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using Keyhop.Core;

namespace Keyhop
{
    internal sealed class SettingsForm : Form
    {
        /// <summary>Registers the shortcut, or releases it when null. False if another app holds it.</summary>
        private readonly Func<Hotkey?, bool> register;
        private readonly TableLayoutPanel table = new TableLayoutPanel
        {
            ColumnCount = 2, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Padding = new Padding(16), Dock = DockStyle.Fill,
        };
        private readonly Button shortcut = new Button { AutoSize = true, MinimumSize = new Size(170, 0) };
        private readonly Label shortcutNote = Note(), lettersNote = Note();
        private readonly int fieldWidth;
        private bool recording;

        public SettingsForm(Func<Hotkey?, bool> register)
        {
            this.register = register;
            Text = "Keyhop Settings";
            Font = SystemFonts.MessageBoxFont;
            fieldWidth = TextRenderer.MeasureText(Labels.DefaultLetters + "mmm", Font).Width; // grows with the scaling, unlike a fixed size
            AutoSize = true;
            AutoSizeMode = AutoSizeMode.GrowAndShrink;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            KeyPreview = true;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            Controls.Add(table);

            Heading("General");
            Check("Start Keyhop with &Windows", AppSettings.StartsWithWindows, on => AppSettings.StartsWithWindows = on);
            shortcut.Text = AppSettings.Hotkey.Name;
            shortcut.Click += (_, __) => { if (recording) EndRecording(); else Record(); };
            Row("Shortcut", shortcut);
            table.SetColumnSpan(Add(shortcutNote), 2);

            Heading("When labels appear");
            Choice("Start with", ToolInfo.All.Select(t => (int)t + "  " + t.Name()).ToArray(), (int)AppSettings.Tool - 1, i => AppSettings.Tool = (Tool)(i + 1));
            Choice("Cover", new[] { "Front window", "Whole screen" }, AppSettings.WholeScreen ? 1 : 0, i => AppSettings.WholeScreen = i == 1);
            Choice("Label text by", new[] { "Chunk of words", "Single word" }, AppSettings.EveryWord ? 1 : 0, i => AppSettings.EveryWord = i == 1);
            Choice("Find items by", new[] { "Reading the screen", "Even grid" }, AppSettings.Grid ? 1 : 0, i => AppSettings.Grid = i == 1);
            Check("Show the &numbered tools", AppSettings.ShowKeys, on => AppSettings.ShowKeys = on);

            Heading("Labels");
            var size = new NumericUpDown { Minimum = 9, Maximum = 24, Value = AppSettings.LabelSize, Width = 60 };
            size.ValueChanged += (_, __) => AppSettings.LabelSize = (int)size.Value;
            Row("Size", size);
            var letters = new TextBox { Text = AppSettings.RawLetters, Width = fieldWidth };
            letters.TextChanged += (_, __) =>
            {
                AppSettings.RawLetters = letters.Text;
                var used = Labels.CleanLetters(letters.Text);
                lettersNote.Text = used == letters.Text ? "" : "Keyhop will use: " + used + "\nIt needs at least 8 different letters from a to z.";
            };
            Row("Letters, easiest first", letters);
            table.SetColumnSpan(Add(lettersNote), 2);
            var reset = new Button { Text = "&Reset labels", AutoSize = true };
            reset.Click += (_, __) => { letters.Text = Labels.DefaultLetters; size.Value = 12; };
            Add(reset);
        }

        private static Label Note() => new Label { AutoSize = true, ForeColor = SystemColors.GrayText, MaximumSize = new Size(640, 0) };

        private Control Add(Control control) { table.Controls.Add(control); return control; }

        private void Heading(string text) =>
            table.SetColumnSpan(Add(new Label { Text = text, AutoSize = true, Font = new Font(Font, FontStyle.Bold), Margin = new Padding(3, 12, 3, 4) }), 2);

        private void Row(string name, Control control)
        {
            Add(new Label { Text = name, AutoSize = true, Anchor = AnchorStyles.Left });
            control.AccessibleName = name;
            Add(control);
        }

        private void Check(string name, bool on, Action<bool> changed)
        {
            var box = new CheckBox { Text = name, Checked = on, AutoSize = true };
            box.CheckedChanged += (_, __) => changed(box.Checked);
            table.SetColumnSpan(Add(box), 2);
        }

        private void Choice(string name, string[] options, int selected, Action<int> changed)
        {
            var list = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = fieldWidth };
            list.Items.AddRange(options);
            list.SelectedIndex = selected;
            list.SelectedIndexChanged += (_, __) => changed(list.SelectedIndex);
            Row(name, list);
        }

        // The shortcut recorder

        private void Record()
        {
            recording = true;
            register(null); // so pressing the current shortcut is recorded, not run
            shortcut.Text = "Press a shortcut…";
            shortcutNote.Text = "Hold Ctrl, Alt or Win with another key. Esc cancels.";
        }

        private void EndRecording()
        {
            if (!recording) return;
            recording = false;
            var current = AppSettings.Hotkey;
            shortcut.Text = current.Name;
            shortcutNote.Text = register(current) ? "" : current.Name + " is taken by another app.";
        }

        protected override bool ProcessCmdKey(ref Message message, Keys data)
        {
            if (!recording) return base.ProcessCmdKey(ref message, data);
            var key = data & Keys.KeyCode;
            if (key == Keys.Escape) { EndRecording(); return true; }
            if (key == Keys.ControlKey || key == Keys.ShiftKey || key == Keys.Menu || key == Keys.LWin || key == Keys.RWin) return true;
            var wanted = new Hotkey { Modifiers = Hotkey.HeldModifiers(), Vk = (int)key };
            // A bare key would be lost to typing.
            if ((wanted.Modifiers & (Hotkey.Ctrl | Hotkey.Alt | Hotkey.Win)) == 0) return true;
            if (register(wanted)) { AppSettings.Hotkey = wanted; EndRecording(); }
            else shortcutNote.Text = wanted.Name + " is taken by another app. Try a different one.";
            return true;
        }

        protected override void OnDeactivate(EventArgs e) { EndRecording(); base.OnDeactivate(e); }
    }
}
