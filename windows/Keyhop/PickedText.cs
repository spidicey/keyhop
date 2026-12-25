// Follows Sources/Keyhop/PickedText.swift, without reading text from the screen.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using Keyhop.Core;

namespace Keyhop
{
    /// <summary>Copies or cuts the text of several picked items and puts it on the clipboard, one item per line.</summary>
    internal static class PickedText
    {
        private enum Place { Text, Control, Unknown }

        /// <summary>Runs on the mouse thread. Returns a short message for the user.</summary>
        public static string Take(List<Rect> boxes, bool cut, Target target)
        {
            var texts = new string[boxes.Count];
            // Last item first, so that cutting does not move the ones still to come.
            foreach (var i in Enumerable.Range(0, boxes.Count).OrderByDescending(i => boxes[i].MidY).ThenByDescending(i => boxes[i].X))
            {
                var element = At(target.ToScreen(boxes[i].Centre));
                var place = PlaceOf(element);
                // Dragging over a button would press it, so for copying it must surely be text.
                if (place == Place.Text || (cut && place == Place.Unknown))
                {
                    var ends = Geometry.TextSelection(boxes[i], boxes[i]);
                    Mouse.SelectText(target.ToScreen(ends.Start), target.ToScreen(ends.End));
                    Thread.Sleep(50);
                    var text = SelectedText();
                    if (text != null && !cut) { texts[i] = text; continue; }
                    var before = Native.GetClipboardSequenceNumber();
                    Mouse.Press(Native.VK_CONTROL, cut ? 'X' : 'C');
                    for (var wait = 0; wait < 40 && Native.GetClipboardSequenceNumber() == before; wait++) Thread.Sleep(10);
                    if (Native.GetClipboardSequenceNumber() != before) texts[i] = text ?? ReadClipboard();
                }
                if (texts[i] == null && !cut) texts[i] = ReportedText(element, boxes[i], target.Scale);
            }
            var found = texts.Where(t => !string.IsNullOrEmpty(t)).ToList();
            if (found.Count == 0) return cut ? "Nothing was cut: this text can't be edited" : "This app gave no text to copy";
            Clipboard.SetDataObject(string.Join("\r\n", found), true, 10, 50);
            var count = found.Count == boxes.Count ? found.Count.ToString() : found.Count + " of " + boxes.Count;
            return (cut ? "Cut " : "Copied ") + count + (boxes.Count == 1 ? " item" : " items");
        }

        private static string ReadClipboard()
        {
            for (var tries = 0; tries < 10; tries++)
                try { return Clipboard.GetText(); } catch (System.Runtime.InteropServices.ExternalException) { Thread.Sleep(30); } // another app has it open
            return null;
        }

        private static AutomationElement At(Point p)
        {
            try { return AutomationElement.FromPoint(new System.Windows.Point(p.X, p.Y)); }
            catch (Exception e) when (IsGone(e)) { return null; }
        }

        /// <summary>Apps can close or stop answering while we ask them.</summary>
        private static bool IsGone(Exception e) => e is ElementNotAvailableException || e is InvalidOperationException
            || e is TimeoutException || e is System.Runtime.InteropServices.COMException;

        private static string SelectedText()
        {
            try
            {
                var focused = AutomationElement.FocusedElement;
                if (focused == null || !focused.TryGetCurrentPattern(TextPattern.Pattern, out var pattern)) return null;
                var text = string.Concat(((TextPattern)pattern).GetSelection().Select(range => range.GetText(-1)));
                return text == "" ? null : text;
            }
            catch (Exception e) when (IsGone(e)) { return null; }
        }

        /// <summary>The text a button, title or link reports about itself. Null for anything much bigger than the item, such as a whole page.</summary>
        private static string ReportedText(AutomationElement element, Rect box, double scale)
        {
            if (element == null) return null;
            try
            {
                var size = element.Current.BoundingRectangle;
                if (size.Height > (box.H + 30) * scale || size.Width > (box.W + 60) * scale) return null;
                return string.IsNullOrEmpty(element.Current.Name) ? null : element.Current.Name;
            }
            catch (Exception e) when (IsGone(e)) { return null; }
        }

        private static readonly HashSet<ControlType> controls = new HashSet<ControlType>
        {
            ControlType.Button, ControlType.Hyperlink, ControlType.CheckBox, ControlType.RadioButton, ControlType.SplitButton, ControlType.MenuItem,
            ControlType.ListItem, ControlType.DataItem, ControlType.TreeItem, ControlType.TabItem, ControlType.HeaderItem, ControlType.Slider,
            ControlType.Image, ControlType.ToolBar, ControlType.TitleBar, ControlType.ScrollBar, ControlType.Thumb,
        };

        private static Place PlaceOf(AutomationElement element)
        {
            // Dragging a file's name would move the file.
            var front = Native.ClassOf(Native.GetForegroundWindow());
            if (front == "CabinetWClass" || front == "Progman" || front == "WorkerW") return Place.Control;
            try
            {
                for (var depth = 0; element != null && depth < 5; depth++)
                {
                    if (controls.Contains(element.Current.ControlType)) return Place.Control;
                    if (element.TryGetCurrentPattern(TextPattern.Pattern, out _)) return Place.Text;
                    element = TreeWalker.ControlViewWalker.GetParent(element);
                }
            }
            catch (Exception e) when (IsGone(e)) { }
            return Place.Unknown;
        }
    }
}
