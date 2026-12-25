using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Keyhop.Core;

namespace Keyhop
{
    /// <summary>The number is the key that selects the tool.</summary>
    internal enum Tool { Left = 1, Right, Double, Middle, Drag, SelectText, Move, CtrlClick }

    internal static class ToolInfo
    {
        public static readonly Tool[] All = (Tool[])Enum.GetValues(typeof(Tool));

        public static string Name(this Tool tool)
        {
            switch (tool)
            {
                case Tool.Left: return "Left click";
                case Tool.Right: return "Right click";
                case Tool.Double: return "Double-click";
                case Tool.Middle: return "Middle click";
                case Tool.Drag: return "Drag";
                case Tool.SelectText: return "Select text";
                case Tool.Move: return "Move pointer";
                default: return "Ctrl-click";
            }
        }

        /// <summary>Drag and text selection go from one label to another.</summary>
        public static bool NeedsTwo(this Tool tool) => tool == Tool.Drag || tool == Tool.SelectText;
    }

    /// <summary>Moves the mouse and presses buttons, in real screen pixels. Use from <see cref="Run"/>: drags need pauses
    /// that must not block the thread that reads keys.</summary>
    internal static class Mouse
    {
        /// <summary>Marks our own events, so the hooks can tell them from the user's.</summary>
        public static readonly IntPtr Tag = new IntPtr(0x4B484F50);
        private const int LeftDown = 0x2, LeftUp = 0x4, RightDown = 0x8, RightUp = 0x10, MiddleDown = 0x20, MiddleUp = 0x40, Wheel = 0x800;
        private static readonly BlockingCollection<Action> work = new BlockingCollection<Action>();

        static Mouse()
        {
            var thread = new Thread(() =>
            {
                foreach (var action in work.GetConsumingEnumerable())
                    try { action(); } catch (Exception e) { System.Diagnostics.Trace.WriteLine("Keyhop: " + e); }
            }) { IsBackground = true, Name = "Keyhop mouse" };
            thread.SetApartmentState(ApartmentState.STA); // the clipboard needs it
            thread.Start();
        }

        public static void Run(Action action) => work.Add(action);

        private static void Button(int flags, int data = 0) => Send(new Native.INPUT
        {
            Type = 0, Data = new Native.INPUTUNION { Mouse = new Native.MOUSEINPUT { Flags = flags, Data = data, Extra = Tag } },
        });

        public static Native.INPUT Key(int vk, bool down) => new Native.INPUT
        {
            Type = 1, Data = new Native.INPUTUNION { Key = new Native.KEYBDINPUT { Vk = (short)vk, Flags = down ? 0 : 2, Extra = Tag } },
        };

        private static void Send(params Native.INPUT[] inputs) => Native.SendInput(inputs.Length, inputs, Marshal.SizeOf<Native.INPUT>());

        /// <summary>A Ctrl or Shift key still held from the shortcut would change what a click does.</summary>
        private static void ReleaseModifiers()
        {
            foreach (var vk in new[] { 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5 }) if (Native.IsDown(vk)) Send(Key(vk, false));
        }

        public static Point Position { get { Native.GetCursorPos(out var p); return new Point(p.X, p.Y); } }

        private static void MoveTo(Point p) => Native.SetCursorPos(p.X, p.Y);

        public static void Use(Tool tool, Point at)
        {
            ReleaseModifiers();
            MoveTo(at);
            if (tool == Tool.Move) return;
            Thread.Sleep(15); // lets the app notice where the pointer is
            switch (tool)
            {
                case Tool.Right: Button(RightDown); Button(RightUp); break;
                case Tool.Middle: Button(MiddleDown); Button(MiddleUp); break;
                case Tool.Double: Click(); Click(); break;
                case Tool.CtrlClick:
                    Send(Key(Native.VK_CONTROL, true));
                    Click();
                    Send(Key(Native.VK_CONTROL, false));
                    break;
                default: Click(); break;
            }
        }

        /// <summary>Windows itself turns two quick clicks in one place into a double-click.</summary>
        public static void Click() { Button(LeftDown); Button(LeftUp); }

        public static void SelectText(Point start, Point end)
        {
            // Clear any selection first, because pressing on selected text would move it. Click at the end rather than the
            // start: a click and then a press in one place would count as a double-click and select whole words.
            Use(Tool.Left, end);
            Thread.Sleep(100);
            Drag(start, end, 40);
        }

        /// <summary>Settle is how long to hold still before letting go, so a drop target can react.</summary>
        public static void Drag(Point start, Point end, int settle = 200)
        {
            ReleaseModifiers();
            MoveTo(start);
            Thread.Sleep(50);
            Button(LeftDown);
            Thread.Sleep(150); // apps ignore drags that start too fast
            for (var step = 1; step <= 20; step++)
            {
                MoveTo(new Point(start.X + (end.X - start.X) * step / 20, start.Y + (end.Y - start.Y) * step / 20));
                Thread.Sleep(12);
            }
            Thread.Sleep(settle);
            Button(LeftUp);
        }

        public static void Press(int vk) => Send(Key(vk, true), Key(vk, false));

        public static void Press(int modifier, int vk) => Send(Key(modifier, true), Key(vk, true), Key(vk, false), Key(modifier, false));

        /// <summary>Glides for about a third of a second. Whole wheel notches, because older apps ignore smaller ones.</summary>
        public static void Scroll(int notches, Rectangle area)
        {
            ReleaseModifiers();
            if (!area.Contains(Position))
            {
                MoveTo(new Point(area.X + area.Width / 2, area.Y + area.Height / 2));
                Thread.Sleep(20);
            }
            foreach (var step in Geometry.ScrollSteps(notches, 20))
            {
                if (step != 0) Button(Wheel, step * 120);
                Thread.Sleep(16);
            }
        }
    }
}
