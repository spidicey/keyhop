// Follows Sources/Keyhop/Overlay.swift.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using Keyhop.Core;

namespace Keyhop
{
    internal struct Hint { public string Label; public Rect Box; }

    /// <summary>The help shown with the labels. It takes the first layout that fits without covering anything.</summary>
    internal sealed class Bar
    {
        /// <summary>The tools, or while picking several items, what can be done with them.</summary>
        public List<(string Key, string Name, bool IsOn)> Tools = new List<(string, string, bool)>();
        public string Status = "", Tips = "";
        /// <summary>For the small layouts, when there is no room for the rest.</summary>
        public string Short = "";
        /// <summary>Show everything, even over labels: the full key list, and error messages.</summary>
        public bool MustBeFull;
    }

    /// <summary>Draws the labels and the bar on one screen. The main thread only sets what to show: working out where things go
    /// and drawing them happens on another thread. The main thread also answers Windows about every key press, and Windows
    /// passes the key on to the app underneath if that takes longer than about 0.3 seconds.</summary>
    internal sealed class Overlay
    {
        public static readonly Pt Centre = new Pt(0.5, 0.5);
        private const double Padding = 4;
        private enum Layout { Wide, Tall, Pill }

        private struct Tag { public Hint Hint; public Rect Frame, LayerFrame; public int Layer; public Color Colour; }
        private struct Run { public string Text; public Color Colour; public bool Bold, Boxed; }

        /// <summary>What to show. Never changed once made; lists in it are replaced, not edited.</summary>
        private sealed class View
        {
            public Target Target;
            public List<Hint> Hints = new List<Hint>();
            public List<Rect> Picks = new List<Rect>();
            public Bar Bar;
            public string Typed = "";
            public Pt Fraction = Centre;
            public bool MarksPath, Centred;
            public int? Part;
            public int LabelSize;
            public View With(Action<View> change) { var copy = (View)MemberwiseClone(); change(copy); return copy; }
        }

        // Main thread
        private readonly LayeredWindow window = new LayeredWindow();
        private readonly SynchronizationContext ui = SynchronizationContext.Current;
        private View view = new View();
        private bool shown;

        public Target Target { get => view.Target; set => Set(v => v.Target = value); } // set it before the labels
        public List<Hint> Hints { get => view.Hints; set => Set(v => { v.Hints = value; v.Part = null; v.LabelSize = AppSettings.LabelSize; }); }
        public List<Rect> Picks { get => view.Picks; set => Set(v => v.Picks = value); }
        public string Typed { get => view.Typed; set => Set(v => v.Typed = value); }
        public Pt Fraction { get => view.Fraction; set => Set(v => v.Fraction = value); }
        /// <summary>Path mode: also mark everything between the picks.</summary>
        public bool MarksPath { set => Set(v => v.MarksPath = value); }
        /// <summary>Puts labels in the middle of their box, for the grid.</summary>
        public bool Centred { set => Set(v => v.Centred = value); }
        /// <summary>Show only this layer of crowded labels, so nothing in it is hidden. Null shows them all.</summary>
        public int? Part { get => view.Part; set => Set(v => v.Part = value); }
        /// <summary>Null hides it.</summary>
        public Bar Bar { get => view.Bar; set => Set(v => v.Bar = value); }
        public int PartCount
        {
            get { lock (tagLock) { PlaceTags(view); return tags.Select(t => t.Layer).DefaultIfEmpty(0).Max() + 1; } }
        }

        private void Set(Action<View> change) { view = view.With(change); Redraw(); }

        public void Show() { shown = true; Redraw(); }

        /// <summary>Takes it off the screen at once.</summary>
        public void Hide() { shown = false; window.Hide(); }

        private void Redraw()
        {
            if (!shown) return;
            lock (wanted) { next = view; Monitor.Pulse(wanted); }
        }

        private void Present(View drawn, IntPtr bitmap, Size size)
        {
            // Something newer may already be on its way, but only a hidden or moved overlay makes this one wrong.
            if (shown && drawn.Target == view.Target) window.Show(bitmap, size, drawn.Target.Screen.Location);
            Native.DeleteObject(bitmap);
        }

        // Drawing thread
        private readonly object wanted = new object(), tagLock = new object();
        private View next;
        private readonly Font bold = new Font("Segoe UI", 13, FontStyle.Bold, GraphicsUnit.Pixel);
        private readonly Font plain = new Font("Segoe UI", 13, FontStyle.Regular, GraphicsUnit.Pixel);
        private readonly StringFormat exact = new StringFormat(StringFormat.GenericTypographic) { FormatFlags = StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap };
        private readonly Graphics ruler;
        private List<Hint> taggedHints; // what the tags were made for
        private Target taggedTarget;
        private List<Tag> tags = new List<Tag>();
        private Bar placedFor;
        private (Layout Layout, Rect Frame)? placed;

        public Overlay()
        {
            Drawing.Canvas(1, 1, 1, out ruler);
            new Thread(DrawForever) { IsBackground = true, Name = "Keyhop drawing" }.Start();
        }

        private void DrawForever()
        {
            while (true)
            {
                View v;
                lock (wanted)
                {
                    while (next == null) Monitor.Wait(wanted);
                    v = next; // several changes in a row are drawn once
                    next = null;
                }
                if (v.Target == null) continue;
                try
                {
                    using (var picture = Draw(v))
                    {
                        var bitmap = picture.GetHbitmap(Color.FromArgb(0));
                        var size = picture.Size;
                        ui.Post(_ => Present(v, bitmap, size), null);
                    }
                }
                catch (Exception e) when (e is ExternalException || e is ArgumentException) // the screen changed while drawing
                {
                    System.Diagnostics.Trace.WriteLine("Keyhop: " + e);
                }
            }
        }

        /// <summary>Purple at the top through pink and red to orange at the bottom, each dark enough for white text.</summary>
        private static Color ColourAt(double height)
        {
            var stops = new[] { (148, 51, 204), (204, 38, 140), (209, 41, 51), (191, 82, 5) };
            var position = Math.Min(Math.Max(height, 0), 1) * (stops.Length - 1);
            var i = Math.Min((int)position, stops.Length - 2);
            var t = position - i;
            var (a, b) = (stops[i], stops[i + 1]);
            return Color.FromArgb((int)(a.Item1 + (b.Item1 - a.Item1) * t), (int)(a.Item2 + (b.Item2 - a.Item2) * t), (int)(a.Item3 + (b.Item3 - a.Item3) * t));
        }

        private static Font LabelFont(View v) => new Font("Consolas", Math.Max(v.LabelSize, 1), FontStyle.Bold, GraphicsUnit.Pixel);

        /// <summary>Works out where labels go, unless that is already done. Call with the tag lock held.</summary>
        private void PlaceTags(View v)
        {
            if (v.Target == null || (taggedHints == v.Hints && taggedTarget == v.Target)) return;
            taggedHints = v.Hints;
            taggedTarget = v.Target;
            var boxes = v.Hints.Select(h => h.Box).ToList();
            List<Size2> sizes;
            using (var font = LabelFont(v))
            using (Drawing.Canvas(1, 1, 1, out var measure))
            using (measure)
                sizes = v.Hints.Select(h => measure.MeasureString(h.Label, font, PointF.Empty, exact))
                    .Select(s => new Size2(Math.Ceiling(s.Width) + Padding * 2, Math.Ceiling(s.Height) + 2)).ToList();
            var bounds = v.Target.Bounds;
            var frames = v.Centred
                ? boxes.Zip(sizes, (b, s) => new Rect(b.MidX - s.W / 2, b.MidY - s.H / 2, s.W, s.H)).ToList()
                : Geometry.LabelFrames(boxes, sizes, bounds);
            var layers = v.Centred ? frames.Select(f => (Layer: 0, Frame: f)).ToList() : Geometry.LabelLayers(boxes, sizes, bounds);
            double top = boxes.Select(b => b.MidY).DefaultIfEmpty(0).Min(), bottom = boxes.Select(b => b.MidY).DefaultIfEmpty(0).Max();
            tags = v.Hints.Select((h, i) => new Tag
            {
                Hint = h, Frame = frames[i], Layer = layers[i].Layer, LayerFrame = layers[i].Frame,
                Colour = ColourAt((boxes[i].MidY - top) / Math.Max(bottom - top, 1)),
            }).ToList();
        }

        private static RectangleF F(Rect r) => new RectangleF((float)r.X, (float)r.Y, (float)r.W, (float)r.H);

        private Bitmap Draw(View v)
        {
            List<Tag> tags;
            lock (tagLock) { PlaceTags(v); tags = this.tags; }
            PlaceBar(v, tags);
            var picture = Drawing.Canvas(v.Target.Screen.Width, v.Target.Screen.Height, v.Target.Scale, out var g);
            using (g)
            using (var font = LabelFont(v))
            {
                var chosen = v.MarksPath ? Geometry.Along(v.Picks, v.Hints.Select(h => h.Box).ToList()) : v.Picks;
                foreach (var box in chosen)
                {
                    Drawing.Fill(g, F(box.Inset(-2, -2)), 4, Color.FromArgb(56, Drawing.Accent));
                    Drawing.Outline(g, F(box.Inset(-2, -2)), 4, Drawing.Accent, 1.5f);
                }
                foreach (var tag in tags) DrawTag(g, font, v, tag, chosen.Contains(tag.Hint.Box));
                if (v.Bar != null && placed is (Layout, Rect) p)
                {
                    Drawing.Fill(g, F(p.Item2), 6, Color.FromArgb(226, 0, 0, 0));
                    DrawLines(g, Lines(v.Bar, p.Item1), p.Item2.X + 10, p.Item2.Y + 6);
                }
            }
            return picture;
        }

        private void DrawTag(Graphics g, Font font, View v, Tag tag, bool isChosen)
        {
            var isInLayer = tag.Layer == v.Part;
            // A v.Typed letter brings back matches from every layer.
            if (!isChosen && !(tag.Hint.Label.StartsWith(v.Typed, StringComparison.Ordinal) && (v.Part == null || isInLayer || v.Typed != ""))) return;
            var frame = isInLayer ? tag.LayerFrame : tag.Frame;
            var box = tag.Hint.Box;
            if ((v.Typed != "" || isInLayer) && !isChosen) Drawing.Outline(g, F(box.Inset(-1.5, -1.5)), 3, tag.Colour, 2);
            if (!v.Fraction.Equals(Centre))
            {
                var point = Geometry.Target(box, v.Fraction);
                using (var red = new SolidBrush(Color.FromArgb(255, 59, 48))) g.FillEllipse(red, (float)point.X - 2.5f, (float)point.Y - 2.5f, 5, 5);
            }
            Drawing.Fill(g, F(frame.Inset(0.5, 0.5)), 3.5f, isChosen ? Color.White : tag.Colour);
            Drawing.Outline(g, F(frame.Inset(0.5, 0.5)), 3.5f, isChosen ? tag.Colour : Color.FromArgb(190, Color.White), 1);

            var x = (float)(frame.X + Padding);
            var y = (float)frame.Y + 1;
            var done = isChosen ? "" : tag.Hint.Label.Substring(0, v.Typed.Length);
            using (var faint = new SolidBrush(Color.FromArgb(128, Color.White)))
            using (var brush = new SolidBrush(isChosen ? tag.Colour : Color.White))
            {
                if (done != "") { g.DrawString(done, font, faint, x, y, exact); x += g.MeasureString(done, font, PointF.Empty, exact).Width; }
                g.DrawString(tag.Hint.Label.Substring(done.Length), font, brush, x, y, exact);
            }
        }

        // The bar

        private void PlaceBar(View v, List<Tag> tags)
        {
            if (placedFor != v.Bar && placedFor != null && placedFor.MustBeFull) placed = null; // go back to the usual place, not where the big list was
            var bar = placedFor = v.Bar;
            if (bar == null) { placed = null; return; }
            var bounds = v.Target.Bounds;
            // Panels and pictures are too big to stay clear of; their label is enough.
            var obstacles = tags.SelectMany(t => new[] { t.Frame, t.LayerFrame }).ToList();
            if (!v.Centred) obstacles.AddRange(tags.Select(t => t.Hint.Box).Where(b => b.H <= 60));
            if (tags.Count == 0) obstacles.AddRange(v.Picks);
            var near = new Pt(bounds.MidX, bounds.MaxY - 90);

            var layouts = bar.MustBeFull ? new[] { Layout.Wide } : new[] { Layout.Wide, Layout.Tall, Layout.Pill };
            // Between scans there is nothing to avoid yet, so stay put instead of jumping back and forth.
            if (obstacles.Count == 0 && placed is (Layout, Rect) before && layouts.Contains(before.Item1)) layouts = new[] { before.Item1 };
            foreach (var layout in layouts)
            {
                var text = Measure(Lines(bar, layout));
                var size = new Size2(Math.Ceiling(text.Width) + 20, Math.Ceiling(text.Height) + 12);
                if (placed is (Layout, Rect) now && now.Item1 == layout)
                {
                    var same = new Rect(now.Item2.X, now.Item2.Y, size.W, size.H);
                    if (bounds.Contains(same) && !obstacles.Any(o => o.Intersects(same))) { placed = (layout, same); return; }
                }
                var spot = Geometry.FreeSpot(size, obstacles, bounds.Inset(8, 8), near);
                if (spot.IsFree || layout == layouts[layouts.Length - 1]) { placed = (layout, spot.Frame); return; }
            }
        }

        private static List<List<Run>> Lines(Bar bar, Layout layout)
        {
            var pink = Color.FromArgb(255, 140, 209);
            var lines = new List<List<Run>>();
            var line = new List<Run>();
            void End() { if (line.Count > 0) lines.Add(line); line = new List<Run>(); }
            foreach (var tool in bar.Tools.Where(t => layout != Layout.Pill || t.IsOn))
            {
                if (tool.IsOn) line.Add(new Run { Text = " " + tool.Key + " " + tool.Name + " ", Colour = Color.White, Bold = true, Boxed = true });
                else
                {
                    line.Add(new Run { Text = " " + tool.Key, Colour = pink, Bold = true });
                    line.Add(new Run { Text = " " + tool.Name + " ", Colour = Color.White });
                }
                line.Add(new Run { Text = "  ", Colour = Color.White });
                if (layout == Layout.Tall) End();
            }
            if (layout == Layout.Pill) line.Add(new Run { Text = bar.Short, Colour = Color.White, Bold = true });
            End();
            var rest = layout == Layout.Wide ? bar.Status + (bar.Tips == "" ? "" : "\n" + bar.Tips) : layout == Layout.Tall ? bar.Short : "";
            if (rest != "") foreach (var text in rest.Split('\n')) lines.Add(new List<Run> { new Run { Text = text, Colour = Color.White } });
            return lines;
        }

        private const float LineHeight = 21;
        private float Width(Run run) => ruler.MeasureString(run.Text, run.Bold ? bold : plain, PointF.Empty, exact).Width;
        private SizeF Measure(List<List<Run>> lines) => new SizeF(lines.Select(l => l.Sum(Width)).DefaultIfEmpty(0).Max(), lines.Count * LineHeight);

        private void DrawLines(Graphics g, List<List<Run>> lines, double left, double top)
        {
            var y = (float)top;
            foreach (var line in lines)
            {
                var x = (float)left;
                foreach (var run in line)
                {
                    var width = Width(run);
                    if (run.Boxed) Drawing.Fill(g, new RectangleF(x, y, width, LineHeight - 2), 3, Drawing.Accent);
                    using (var brush = new SolidBrush(run.Colour)) g.DrawString(run.Text, run.Bold ? bold : plain, brush, x, y, exact);
                    x += width;
                }
                y += LineHeight;
            }
        }
    }
}
