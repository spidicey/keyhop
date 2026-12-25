using System;
using System.Collections.Generic;
using System.Windows.Forms;
using Keyhop.Core;
using Microsoft.Win32;

namespace Keyhop
{
    /// <summary>The keys that show the labels.</summary>
    internal struct Hotkey
    {
        public int Modifiers; // as RegisterHotKey wants them
        public int Vk;
        public const int Alt = 1, Ctrl = 2, Shift = 4, Win = 8;
        public static readonly Hotkey Default = new Hotkey { Modifiers = Ctrl, Vk = Native.VK_RETURN };

        public string Name
        {
            get
            {
                var parts = new List<string>();
                if ((Modifiers & Ctrl) != 0) parts.Add("Ctrl");
                if ((Modifiers & Alt) != 0) parts.Add("Alt");
                if ((Modifiers & Shift) != 0) parts.Add("Shift");
                if ((Modifiers & Win) != 0) parts.Add("Win");
                parts.Add(Vk == Native.VK_RETURN ? "Enter" : new KeysConverter().ConvertToInvariantString((Keys)Vk));
                return string.Join("+", parts);
            }
        }

        public static int HeldModifiers() => (Native.IsDown(Native.VK_MENU) ? Alt : 0) | (Native.IsDown(Native.VK_CONTROL) ? Ctrl : 0)
            | (Native.IsDown(Native.VK_SHIFT) ? Shift : 0) | (Native.IsDown(Native.VK_LWIN) || Native.IsDown(Native.VK_RWIN) ? Win : 0);
    }

    /// <summary>Choices from the Settings window, kept in the registry under the current user.</summary>
    internal static class AppSettings
    {
        private const string Path = @"Software\Keyhop", RunPath = @"Software\Microsoft\Windows\CurrentVersion\Run";

        private static T Read<T>(string name, T fallback)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(Path)) return key?.GetValue(name) is T value ? value : fallback;
        }

        private static void Write(string name, object value)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(Path)) key.SetValue(name, value);
        }

        public static int LabelSize { get => Math.Min(Math.Max(Read("LabelSize", 12), 9), 24); set => Write("LabelSize", value); }
        public static string RawLetters { get => Read("Letters", Labels.DefaultLetters); set => Write("Letters", value); }
        public static string Letters => Labels.CleanLetters(RawLetters);
        public static bool ShowKeys { get => Read("ShowKeys", 1) != 0; set => Write("ShowKeys", value ? 1 : 0); }
        public static bool WholeScreen { get => Read("WholeScreen", 0) != 0; set => Write("WholeScreen", value ? 1 : 0); }
        public static bool EveryWord { get => Read("EveryWord", 0) != 0; set => Write("EveryWord", value ? 1 : 0); }
        public static bool Grid { get => Read("Grid", 0) != 0; set => Write("Grid", value ? 1 : 0); }

        public static Tool Tool
        {
            get { var tool = (Tool)Read("Tool", (int)Tool.Move); return Enum.IsDefined(typeof(Tool), tool) ? tool : Tool.Move; }
            set => Write("Tool", (int)value);
        }

        public static Hotkey Hotkey
        {
            get => new Hotkey { Modifiers = Read("HotkeyModifiers", Hotkey.Default.Modifiers), Vk = Read("HotkeyKey", Hotkey.Default.Vk) };
            set { Write("HotkeyModifiers", value.Modifiers); Write("HotkeyKey", value.Vk); }
        }

        public static bool WelcomeShown { get => Read("WelcomeShown", 0) != 0; set => Write("WelcomeShown", value ? 1 : 0); }

        public static bool StartsWithWindows
        {
            get { using (var key = Registry.CurrentUser.OpenSubKey(RunPath)) return key?.GetValue("Keyhop") as string == Command; }
            set
            {
                using (var key = Registry.CurrentUser.CreateSubKey(RunPath))
                    if (value) key.SetValue("Keyhop", Command); else key.DeleteValue("Keyhop", false);
            }
        }

        private static string Command => "\"" + Application.ExecutablePath + "\"";
    }
}
