// Follows Sources/Keyhop/HintSession.swift. Not here yet: switching windows and app-reported controls.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Keyhop.Core;

namespace Keyhop
{
    /// <summary>One round of labels: from the shortcut until a click or cancel. Runs on the main thread.</summary>
    internal sealed class HintSession
    {
        private enum Selection { Single, Dual, Multi, Path }

        private const int SecondEnterTime = 400; // milliseconds in which a second Enter makes a double-click
        private readonly Overlay view = new Overlay();
        private readonly SynchronizationContext ui = SynchronizationContext.Current;
        private readonly Native.HookProc keyProc, mouseProc; // kept, so they are not collected while Windows uses them
        private IntPtr keyHook, mouseHook;
        private bool active;
        /// <summary>Keys whose press we kept from the app; their release must not reach it either.</summary>
        private readonly HashSet<int> swallowed = new HashSet<int>();
        /// <summary>The shortcut's own key, still held from before we listened. Its repeats are not new presses.</summary>
        private int heldFromShortcut;

        private Target target;
        private bool grid, wholeScreen, sticky, showHelp, scrolling, awaitsSecondEnter;
        private bool everyWord; // label single words instead of chunks
        private Tool tool = Tool.Move;
        private Selection selection;
        /// <summary>What the last scan found: every word, and words joined into chunks. The same for the grid.</summary>
        private List<Rect> words = new List<Rect>(), chunks = new List<Rect>();
        /// <summary>Set after the pointer moved to a label: what it landed on. Keys then fine-tune the pointer or act there.</summary>
        private Rect? landed;
        private int scan; // bumped on every change, so late results are ignored

        /// <summary>Many labels or a path: pick first, then choose what to do with the picks.</summary>
        private bool PickingSeveral => selection == Selection.Multi || selection == Selection.Path;
        private bool UsesWords => everyWord || tool == Tool.SelectText;

        public HintSession()
        {
            keyProc = OnKey;
            mouseProc = OnMouse;
        }

        public void Toggle()
        {
            var wantsLabels = !active || awaitsSecondEnter;
            Stop();
            if (wantsLabels) Start();
        }

        private void Start()
        {
            target = Target.Current();
            if (!Listen()) { Toast.Show("Windows did not let Keyhop read keys", target.Screen, target.Scale); return; }
            grid = AppSettings.Grid;
            wholeScreen = AppSettings.WholeScreen || target.Window == null;
            tool = AppSettings.Tool;
            everyWord = AppSettings.EveryWord;
            selection = Selection.Single;
            sticky = showHelp = false;
            view.Target = target;
            view.Fraction = Overlay.Centre;
            view.Picks = new List<Rect>();
            Refresh();
        }

        private void Stop()
        {
            Hide();
            awaitsSecondEnter = active = false;
            // The hooks stay until the keys we swallowed are released, and must not be removed from inside themselves.
            ui.Post(_ => StopListeningIfIdle(), null);
        }

        /// <summary>Takes everything off the screen but keeps listening for keys.</summary>
        private void Hide()
        {
            scan++;
            view.Hide();
            view.Hints = new List<Hint>();
            view.Picks = new List<Rect>();
            view.Bar = null;
            landed = null;
        }

        // Finding targets

        private Rect Area => !wholeScreen && target.Window is Rect window ? window : target.Bounds;

        private void Refresh()
        {
            var area = Area;
            var current = ++scan;
            var hadBar = view.Bar;
            view.Hints = new List<Hint>();
            view.Typed = "";
            if (grid)
            {
                var cells = Labels.Grid(area, 70);
                view.Show();
                ShowFound(cells, cells);
                return;
            }
            view.Hide();
            var on = target;
            Task.Run(() =>
            {
                if (hadBar != null) { Native.DwmFlush(); Native.DwmFlush(); } // wait until our own bar is really off the screen
                byte[] grey;
                int width, height;
                try { grey = on.Capture(area, out width, out height); }
                catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is ExternalException || e is ArgumentException)
                {
                    ui.Post(_ =>
                    {
                        if (current != scan) return;
                        view.Bar = new Bar { Status = "Could not read the screen: " + e.Message, MustBeFull = true };
                        view.Show();
                    }, null);
                    return;
                }
                var found = Detect.Boxes(grey, width, height).Select(b => b.Offset(area.X, area.Y)).ToList();
                var foundWords = Labels.Merge(Labels.JoinPunctuation(found));
                var foundChunks = Labels.Merge(Labels.GroupWords(found));
                ui.Post(_ =>
                {
                    if (current != scan) return;
                    view.Show();
                    ShowFound(foundWords, foundChunks);
                }, null);
            });
        }

        private void ShowFound(List<Rect> newWords, List<Rect> newChunks)
        {
            words = newWords;
            chunks = newChunks;
            Label();
            ShowStatus(words.Count == 0 ? "Nothing found" : null);
        }

        /// <summary>Selecting text needs a label on every word; everything else reads better with fewer.</summary>
        private void Label()
        {
            var boxes = UsesWords ? words : chunks;
            view.Typed = "";
            view.Centred = grid;
            view.Hints = Labels.Make(boxes.Count, AppSettings.Letters).Zip(boxes, (label, box) => new Hint { Label = label, Box = box }).ToList();
        }

        private void ToggleWords()
        {
            everyWord = !everyWord;
            if (view.Hints.Count > 0) Label();
            ShowStatus();
        }

        /// <summary>Steps through the layers of crowded labels, then back to all of them.</summary>
        private void RevealNext()
        {
            if (view.PartCount <= 1) { ShowStatus("Nothing is hidden"); return; }
            var next = (view.Part ?? -1) + 1;
            view.Part = next < view.PartCount ? next : (int?)null;
            ShowStatus();
        }

        private List<Rect> HintBoxes => view.Hints.Select(h => h.Box).ToList();

        private static string Line(params string[] parts) => string.Join("  ·  ", parts.Where(p => !string.IsNullOrEmpty(p)));

        private void ShowStatus(string note = null)
        {
            var count = view.Picks.Count;
            string step = "", brief = ""; // the same thing, for the full bar and for the small one
            if (tool.NeedsTwo())
            {
                step = count == 0 ? "Pick the start" : "Start picked, now pick the end";
                brief = count == 0 ? "pick the start" : "pick the end";
            }
            else switch (selection)
            {
                case Selection.Dual:
                    step = "Two labels  ·  " + count + " of 2 picked";
                    brief = count + " of 2 picked";
                    break;
                case Selection.Multi:
                    step = "Multi-select  ·  " + (count == 0 ? "type labels to pick items" : count + " picked, now choose what to do");
                    brief = count == 0 ? "pick items" : count + " picked  ·  Enter click";
                    break;
                case Selection.Path:
                    var items = Geometry.Along(view.Picks, HintBoxes).Count;
                    step = "Path  ·  " + (count < 2 ? "pick where it starts and ends" : items + " items, now choose what to do");
                    brief = count < 2 ? "pick start and end" : items + " items  ·  Enter click";
                    break;
            }
            view.MarksPath = selection == Selection.Path && !tool.NeedsTwo();
            var part = view.Part is int p ? "Part " + (p + 1) + " of " + view.PartCount : null;
            var showsTools = AppSettings.ShowKeys || showHelp;
            view.Bar = new Bar
            {
                Tools = PickingSeveral ? pickedActions : showsTools ? ToolInfo.All.Select(t => (((int)t).ToString(), t.Name(), t == tool)).ToList()
                    : new List<(string, string, bool)>(),
                Status = Line(note, part == null ? null : part + "  ·  ` for the next", step, sticky ? "Sticky" : "",
                    grid ? "Grid" : UsesWords ? "Words" : "Chunks", wholeScreen ? "Screen" : "Window"),
                Tips = showHelp ? Help : PickingSeveral ? PickingTips : showsTools ? Tips : "",
                Short = Line(note, part, brief, "/ keys"),
                MustBeFull = showHelp,
            };
        }

        private static readonly List<(string, string, bool)> pickedActions = new List<(string, string, bool)>
        {
            ("Enter", "Click", false), ("2", "Right click", false), ("3", "Double-click", false), ("8", "Ctrl-click", false),
            ("Ctrl+C", "Copy text", false), ("Ctrl+X", "Cut text", false),
        };
        private static readonly List<(string, string, bool)> landedActions = new List<(string, string, bool)>
        {
            ("Enter", "Click", false), ("Enter Enter", "Double-click", false), ("2", "Right click", false), ("Ctrl+C", "Copy", false),
            ("Ctrl+X", "Cut", false), ("Ctrl+V", "Paste here", false), ("Ctrl+Shift+V", "Replace", false), ("Backspace", "Delete", false),
            ("6", "Select", false), ("5", "Drag from here", false),
        };
        private const string Tips = "Enter  click at pointer, twice to double     '  words or chunks     `  reveal hidden     Ctrl+M  pick several     Space  scroll     Tab  screen     /  all keys";
        private const string PickingTips = "'  words or chunks     `  reveal hidden     Backspace  undo last pick     Same label again  unpick     Esc  cancel";
        private const string LandedStatus = "Aim:  ← →  start or end     Shift+← →  word by word     Shift+1 to 9  part-way across";
        private const string Help = @"
Ctrl+D  click two labels     Ctrl+M  pick several     Ctrl+P  pick everything along a path
Then:  Enter or 1 to 4, 8  click them     Ctrl+C  copy their text     Ctrl+X  cut their text
Ctrl+S  keep labels up after a click
Enter  click where the pointer is     Enter Enter  double-click there
← ↑ → ↓  aim at an edge     Shift+1 to 9  aim part-way across     Shift+0  aim at the centre
After Move pointer:  Shift+← →  word by word     Enter or 1 to 4, 8  click there     5  drag from there     6  select it
Ctrl+C  copy     Ctrl+X  cut     Ctrl+V  paste there     Ctrl+Shift+V  replace with the clipboard     Backspace  delete
Space  scroll down     Shift+Space  scroll up
'  words or chunks     `  show crowded labels one part at a time
Tab  window or screen     ;  grid
Backspace  undo     Enter  finish     Esc  cancel";

        // Keys

        private bool Listen()
        {
            active = true;
            var shortcut = AppSettings.Hotkey.Vk;
            heldFromShortcut = Native.IsDown(shortcut) ? shortcut : 0;
            if (keyHook != IntPtr.Zero) return true;
            var module = Native.GetModuleHandle(null);
            keyHook = Native.SetWindowsHookEx(Native.WH_KEYBOARD_LL, keyProc, module, 0);
            mouseHook = Native.SetWindowsHookEx(Native.WH_MOUSE_LL, mouseProc, module, 0);
            if (keyHook == IntPtr.Zero) active = false;
            return active;
        }

        private void StopListeningIfIdle()
        {
            if (active || swallowed.Count > 0 || keyHook == IntPtr.Zero) return;
            Native.UnhookWindowsHookEx(keyHook);
            Native.UnhookWindowsHookEx(mouseHook);
            keyHook = mouseHook = IntPtr.Zero;
        }

        private IntPtr OnMouse(int code, IntPtr message, IntPtr data)
        {
            var kind = message.ToInt32();
            if (code >= 0 && active && (kind == Native.WM_LBUTTONDOWN || kind == Native.WM_RBUTTONDOWN || kind == Native.WM_MBUTTONDOWN)
                && Marshal.PtrToStructure<Native.MSLLHOOKSTRUCT>(data).Extra != Mouse.Tag) Stop(); // the user reached for the mouse
            return Native.CallNextHookEx(mouseHook, code, message, data);
        }

        private IntPtr OnKey(int code, IntPtr message, IntPtr data)
        {
            if (code < 0) return Native.CallNextHookEx(keyHook, code, message, data);
            var key = Marshal.PtrToStructure<Native.KBDLLHOOKSTRUCT>(data);
            var down = message.ToInt32() == Native.WM_KEYDOWN || message.ToInt32() == Native.WM_SYSKEYDOWN;
            if (key.Extra != Mouse.Tag && !IsModifier(key.Vk) && key.Vk != Native.VK_PACKET && (down ? KeepsDown(key.Vk) : KeepsUp(key.Vk)))
                return new IntPtr(1);
            return Native.CallNextHookEx(keyHook, code, message, data);
        }

        private static bool IsModifier(int vk) => vk == Native.VK_SHIFT || vk == Native.VK_CONTROL || vk == Native.VK_MENU || vk == Native.VK_CAPITAL
            || vk == Native.VK_LWIN || vk == Native.VK_RWIN || (vk >= Native.VK_LSHIFT && vk <= Native.VK_RMENU);

        private bool KeepsUp(int vk)
        {
            if (vk == heldFromShortcut) heldFromShortcut = 0;
            if (!swallowed.Remove(vk)) return false;
            if (!active) ui.Post(_ => StopListeningIfIdle(), null);
            return true;
        }

        /// <summary>True if the key was for us and must not reach the app underneath.</summary>
        private bool KeepsDown(int vk)
        {
            var repeats = swallowed.Contains(vk) || vk == heldFromShortcut;
            // Holding Space keeps scrolling, one glide after another.
            if (repeats && (!active || vk != Native.VK_SPACE || scrolling)) return true;
            if (!active) return false;
            bool keeps;
            try { keeps = Handle(vk); }
            catch (Exception e) // a hook that throws would leave the keyboard stuck
            {
                System.Diagnostics.Trace.WriteLine("Keyhop: " + e);
                Stop();
                return false;
            }
            if (keeps) swallowed.Add(vk);
            return keeps;
        }

        private static char CharOf(int vk)
        {
            if (vk >= 'A' && vk <= 'Z') return char.ToLowerInvariant((char)vk);
            if (vk >= '0' && vk <= '9') return (char)vk;
            if (vk >= Native.VK_NUMPAD0 && vk <= Native.VK_NUMPAD0 + 9) return (char)('0' + vk - Native.VK_NUMPAD0);
            var layout = Native.GetKeyboardLayout(Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out _));
            return (char)(Native.MapVirtualKeyEx(vk, 2, layout) & 0xFFFF);
        }

        private bool Handle(int vk)
        {
            var held = Hotkey.HeldModifiers();
            bool shift = (held & Hotkey.Shift) != 0, ctrl = (held & Hotkey.Ctrl) != 0;
            var letter = CharOf(vk);
            if (awaitsSecondEnter)
            {
                Stop();
                if (vk != Native.VK_RETURN || held != 0) return false;
                Mouse.Run(Mouse.Click);
                return true;
            }
            var shortcut = AppSettings.Hotkey;
            if (vk == shortcut.Vk && held == shortcut.Modifiers)
            {
                var wantsLabels = landed != null;
                Stop();
                if (wantsLabels) Start();
                return true;
            }
            if ((held & (Hotkey.Alt | Hotkey.Win)) != 0) { Stop(); return false; }
            if (ctrl && (letter == 'c' || letter == 'x') && view.Picks.Count > 0 && (PickingSeveral || landed != null)) { TakeText(letter == 'x'); return true; }
            if (ctrl && letter == 'v' && landed != null)
            {
                if (shift) Change(PickedText.Edit.Replace); else PasteAtPointer();
                return true;
            }
            if (landed is Rect phrase) return FineTune(vk, letter, shift, ctrl, phrase);

            switch (vk)
            {
                case Native.VK_ESCAPE: Stop(); return true;
                case Native.VK_RETURN:
                    if (view.Picks.Count == 0) ClickAtPointer(tool == Tool.Move || tool.NeedsTwo() ? Tool.Left : tool);
                    else if (selection == Selection.Single) Stop();
                    else Act();
                    return true;
                case Native.VK_TAB: if (target.Window != null) { wholeScreen = !wholeScreen; Refresh(); } return true;
                case Native.VK_SPACE: Scroll(shift); return true;
                case Native.VK_LEFT: view.Fraction = new Pt(0, 0.5); return true;
                case Native.VK_RIGHT: view.Fraction = new Pt(1, 0.5); return true;
                case Native.VK_UP: view.Fraction = new Pt(0.5, 0); return true;
                case Native.VK_DOWN: view.Fraction = new Pt(0.5, 1); return true;
                case Native.VK_BACK:
                    if (view.Typed != "") view.Typed = view.Typed.Substring(0, view.Typed.Length - 1);
                    else view.Picks = view.Picks.Take(view.Picks.Count - 1).ToList();
                    ShowStatus();
                    return true;
            }
            switch (letter)
            {
                case ';': grid = !grid; Refresh(); return true;
                case '\'': ToggleWords(); return true;
                case '`': RevealNext(); return true;
                case '/': showHelp = !showHelp; ShowStatus(); return true;
            }
            if (letter >= '0' && letter <= '9') Digit(letter - '0', shift);
            else if (ctrl) switch (letter)
            {
                case 'd': Choose(Selection.Dual); break;
                case 'm': Choose(Selection.Multi); break;
                case 'p': Choose(Selection.Path); break;
                case 's': sticky = !sticky; ShowStatus(); break;
            }
            else if (!shift && letter >= 'a' && letter <= 'z') Type(letter);
            return true;
        }

        private static Pt Across(int digit) => new Pt(digit == 0 ? 0.5 : digit / 10.0, 0.5);

        private void Digit(int digit, bool shift)
        {
            if (shift) { view.Fraction = Across(digit); return; }
            if (!Enum.IsDefined(typeof(Tool), digit)) return;
            var picked = (Tool)digit;
            if (PickingSeveral)
            {
                if (picked == Tool.SelectText) ToggleWords();
                else if (!picked.NeedsTwo() && picked != Tool.Move && view.Picks.Count > 0) { tool = picked; Act(); }
                return;
            }
            var usedWords = UsesWords;
            tool = picked;
            view.Picks = new List<Rect>();
            if (UsesWords != usedWords && view.Hints.Count > 0) Label();
            ShowStatus();
        }

        /// <summary>Keys after the pointer landed on a label. Anything else closes Keyhop and goes to the app.</summary>
        private bool FineTune(int vk, char letter, bool shift, bool ctrl, Rect phrase)
        {
            switch (vk)
            {
                case Native.VK_ESCAPE: Stop(); return true;
                case Native.VK_RETURN: ClickAtPointer(Tool.Left); return true;
                case Native.VK_BACK: Change(PickedText.Edit.Delete); return true;
                case Native.VK_LEFT:
                case Native.VK_RIGHT:
                    var forward = vk == Native.VK_RIGHT;
                    if (shift)
                    {
                        view.Picks = new List<Rect> { Geometry.NextWord(view.Picks[0], forward, phrase, words) };
                        view.Fraction = Overlay.Centre;
                    }
                    else view.Fraction = new Pt(forward ? 1 : 0, 0.5);
                    MovePointer();
                    return true;
                case Native.VK_UP:
                case Native.VK_DOWN:
                    view.Fraction = new Pt(0.5, vk == Native.VK_DOWN ? 1 : 0);
                    MovePointer();
                    return true;
            }
            if (letter >= '0' && letter <= '9')
            {
                var digit = letter - '0';
                if (shift) { view.Fraction = Across(digit); MovePointer(); return true; }
                if (!ctrl && Enum.IsDefined(typeof(Tool), digit))
                {
                    var picked = (Tool)digit;
                    if (picked == Tool.SelectText) Change(PickedText.Edit.Select);
                    else if (picked == Tool.Drag || picked == Tool.Move)
                    {
                        tool = picked;
                        landed = null;
                        if (picked == Tool.Move) view.Picks = new List<Rect>(); // a drag starts from here
                        view.Fraction = Overlay.Centre;
                        Label();
                        ShowStatus();
                    }
                    else ClickAtPointer(picked);
                    return true;
                }
            }
            Stop();
            return false;
        }

        // Acting

        private void RingAt(Point p) { var scale = target.Scale; ui.Post(_ => Ring.Show(p, scale), null); }

        private void Say(string message)
        {
            if (message == null) return;
            var on = target;
            ui.Post(_ => Toast.Show(message, on.Screen, on.Scale), null);
        }

        private void MovePointer()
        {
            var point = target.ToScreen(Geometry.Target(view.Picks[0], view.Fraction));
            Mouse.Run(() => Mouse.Use(Tool.Move, point));
            RingAt(point);
        }

        private void ClickAtPointer(Tool with)
        {
            if (with == Tool.Left && !sticky)
            {
                Hide();
                awaitsSecondEnter = true;
                var current = scan;
                Drawing.Later(SecondEnterTime, () => { if (current == scan) Stop(); });
            }
            else if (!sticky) Stop();
            Mouse.Run(() => { var point = Mouse.Position; Mouse.Use(with, point); RingAt(point); });
        }

        private void Change(PickedText.Edit edit)
        {
            var box = view.Picks[0];
            var on = target;
            Stop();
            Mouse.Run(() => Say(PickedText.Change(box, edit, on)));
        }

        private void PasteAtPointer()
        {
            Stop();
            Mouse.Run(() => Say(PickedText.Paste(Mouse.Position)));
        }

        private void TakeText(bool cut)
        {
            var boxes = PickedBoxes;
            var on = target;
            Stop();
            Mouse.Run(() => Say(PickedText.Take(boxes, cut, on)));
        }

        private void Choose(Selection wanted)
        {
            selection = selection == wanted ? Selection.Single : wanted;
            // Moving the pointer or dragging makes no sense for several items, so they start with a click.
            tool = selection == Selection.Single ? AppSettings.Tool : Tool.Left;
            view.Picks = new List<Rect>();
            if (view.Hints.Count > 0) Label();
            ShowStatus();
        }

        private void Type(char letter)
        {
            var typed = view.Typed + letter;
            var match = view.Hints.FindIndex(h => h.Label == typed);
            if (match < 0)
            {
                if (view.Hints.Any(h => h.Label.StartsWith(typed, StringComparison.Ordinal))) view.Typed = typed;
                return;
            }
            var box = view.Hints[match].Box;
            view.Typed = "";
            if (selection == Selection.Multi && !tool.NeedsTwo() && view.Picks.Contains(box))
            {
                view.Picks = view.Picks.Where(p => p != box).ToList(); // picking it again takes it back
                ShowStatus();
                return;
            }
            view.Picks = view.Picks.Concat(new[] { box }).ToList();
            var wanted = tool.NeedsTwo() || selection == Selection.Dual ? 2 : selection == Selection.Single ? 1 : int.MaxValue;
            if (view.Picks.Count >= wanted) { Act(); return; }
            RingAt(target.ToScreen(Geometry.Target(box, view.Fraction)));
            ShowStatus();
        }

        /// <summary>The picks, and in path mode everything between them.</summary>
        private List<Rect> PickedBoxes => selection == Selection.Path && !tool.NeedsTwo() ? Geometry.Along(view.Picks, HintBoxes) : view.Picks;

        /// <summary>Uses the tool on the picked labels.</summary>
        private void Act()
        {
            if (tool == Tool.Move && selection == Selection.Single && !sticky)
            {
                landed = view.Picks[0];
                view.Hints = new List<Hint>();
                view.Bar = new Bar { Tools = landedActions, Status = LandedStatus, Tips = "Any other key closes Keyhop", Short = "Enter click  ·  Ctrl+C copy  ·  Ctrl+V paste" };
                MovePointer();
                return;
            }
            var (with, fraction, inGrid, on, boxes) = (tool, view.Fraction, grid, target, PickedBoxes);
            if (with.NeedsTwo() && boxes.Count != 2) return;
            if (sticky) { view.Picks = new List<Rect>(); ShowStatus(); } else Stop();
            Point At(Rect box) => on.ToScreen(Geometry.Target(box, fraction));
            Mouse.Run(() =>
            {
                switch (with)
                {
                    case Tool.Drag:
                        Mouse.Drag(At(boxes[0]), At(boxes[1]));
                        RingAt(At(boxes[1]));
                        break;
                    case Tool.SelectText:
                        // Grid cells do not outline words, and their edges can be the window's own border.
                        var ends = Geometry.TextSelection(boxes[0], boxes[1]);
                        var (start, end) = inGrid ? (At(boxes[0]), At(boxes[1])) : (on.ToScreen(ends.Start), on.ToScreen(ends.End));
                        Mouse.SelectText(start, end);
                        RingAt(end);
                        break;
                    default:
                        foreach (var box in boxes)
                        {
                            Mouse.Use(with, At(box));
                            RingAt(At(box));
                            Thread.Sleep(60);
                        }
                        break;
                }
            });
        }

        private void Scroll(bool up)
        {
            var area = Area;
            view.Picks = new List<Rect>();
            view.Hints = new List<Hint>(); // they are about to be in the wrong place
            var current = ++scan;
            scrolling = true;
            Point from = target.ToScreen(new Pt(area.X, area.Y)), to = target.ToScreen(new Pt(area.MaxX, area.MaxY));
            var notches = Math.Max(1, (int)Math.Round(area.H * 0.6 / 100)); // a notch is about 100 units in most apps
            Mouse.Run(() =>
            {
                Mouse.Scroll(up ? notches : -notches, Rectangle.FromLTRB(from.X, from.Y, to.X, to.Y));
                ui.Post(_ =>
                {
                    scrolling = false;
                    Drawing.Later(200, () => { if (current == scan) Refresh(); });
                }, null);
            });
        }
    }
}
