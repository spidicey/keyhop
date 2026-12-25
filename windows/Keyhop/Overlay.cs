// Follows Sources/Keyhop/Overlay.swift.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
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

    /// <summary>Draws the labels and the bar on one screen.</summary>
    internal sealed class Overlay
    {
        public static readonly Pt Centre = new Pt(0.5, 0.5);
        private const double Padding = 4;
        private enum Layout { Wide, Tall, Pill }

        private struct Tag { public Hint Hint; public Rect Frame, LayerFrame; public int Layer; public Color Colour; }
        private struct Run { public string Text; public Color Colour; public bool Bold, Boxed; }

        private readonly LayeredWindow window = new LayeredWindow();
        private readonly SynchronizationContext ui = SynchronizationContext.Current;
        private readonly Font bold = new Font("Segoe UI", 13, FontStyle.Bold, GraphicsUnit.Pixel);
        private readonly Font plain = new Font("Segoe UI", 13, FontStyle.Regular, GraphicsUnit.Pixel);
        private readonly StringFormat exact = new StringFormat(StringFormat.GenericTypographic) { FormatFlags = StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap };
        private readonly Graphics ruler;
        private Target target;
        private bool shown, drawing;
        private List<Hint> hints = new List<Hint>();
        private List<Tag> tags = new List<Tag>();
        private List<Rect> picks = new List<Rect>();
        private Bar bar;
        private (Layout Layout, Rect Frame)? placed;
        private int? part;
        private string typed = "";
        private Pt fraction = Centre;
        private bool marksPath;

        public Overlay()
        {
            Drawing.Canvas(1, 1, 1, out ruler);
        }

        public List<Hint> Hints { get => hints; set { hints = value; PlaceTags(); PlaceBar(); } }
        public List<Rect> Picks { get => picks; set { picks = value; PlaceBar(); } }
        public string Typed { get => typed; set { typed = value; Redraw(); } }
        public Pt Fraction { get => fraction; set { fraction = value; Redraw(); } }
        /// <summary>Path mode: also mark everything between the picks.</summary>
        public bool MarksPath { get => marksPath; set { marksPath = value; Redraw(); } }
        /// <summary>Puts labels in the middle of their box, for the grid.</summary>
        public bool Centred;
        /// <summary>Show only this layer of crowded labels, so nothing in it is hidden. Null shows them all.</summary>
        public int? Part { get => part; set { part = value; Redraw(); } }
        public int PartCount { get; private set; } = 1;

        /// <summary>Null hides it.</summary>
        public Bar Bar
        {
            get => bar;
            set
            {
                if (bar != null && bar.MustBeFull) placed = null; // go back to the usual place, not where the big list was
                bar = value;
                PlaceBar();
            }
        }

        /// <summary>The screen to draw on. Set it before the labels.</summary>
        public Target Target { get => target; set => target = value; }

        public void Show() { shown = true; Redraw(); }

        /// <summary>Takes it off the screen at once, and waits until Windows has drawn that.</summary>
        public void Hide(bool wait = false)
        {
            shown = false;
            window.Hide();
            if (wait) { Native.DwmFlush(); Native.DwmFlush(); }
        }

        /// <summary>Several changes in a row are drawn once.</summary>
        private void Redraw()
        {
            if (drawing || !shown) return;
            drawing = true;
            ui.Post(_ => { drawing = false; if (shown) Draw(); }, null);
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

        private static Font LabelFont() => new Font("Consolas", AppSettings.LabelSize, FontStyle.Bold, GraphicsUnit.Pixel);

        private void PlaceTags()
        {
            part = null;
            var boxes = hints.Select(h => h.Box).ToList();
            List<Size2> sizes;
            using (var font = LabelFont())
                sizes = hints.Select(h => ruler.MeasureString(h.Label, font, PointF.Empty, exact))
                    .Select(s => new Size2(Math.Ceiling(s.Width) + Padding * 2, Math.Ceiling(s.Height) + 2)).ToList();
            var bounds = target?.Bounds ?? default;
            var frames = Centred
                ? boxes.Zip(sizes, (b, s) => new Rect(b.MidX - s.W / 2, b.MidY - s.H / 2, s.W, s.H)).ToList()
                : Geometry.LabelFrames(boxes, sizes, bounds);
            var layers = Centred ? frames.Select(f => (Layer: 0, Frame: f)).ToList() : Geometry.LabelLayers(boxes, sizes, bounds);
            PartCount = layers.Select(l => l.Layer).DefaultIfEmpty(0).Max() + 1;
            double top = boxes.Select(b => b.MidY).DefaultIfEmpty(0).Min(), bottom = boxes.Select(b => b.MidY).DefaultIfEmpty(0).Max();
            tags = hints.Select((h, i) => new Tag
            {
                Hint = h, Frame = frames[i], Layer = layers[i].Layer, LayerFrame = layers[i].Frame,
                Colour = ColourAt((boxes[i].MidY - top) / Math.Max(bottom - top, 1)),
            }).ToList();
            Redraw();
        }

        private static RectangleF F(Rect r) => new RectangleF((float)r.X, (float)r.Y, (float)r.W, (float)r.H);

        private void Draw()
        {
            using (var picture = Drawing.Canvas(target.Screen.Width, target.Screen.Height, target.Scale, out var g))
            {
                using (g)
                using (var font = LabelFont())
                {
                    var chosen = marksPath ? Geometry.Along(picks, hints.Select(h => h.Box).ToList()) : picks;
                    foreach (var box in chosen)
                    {
                        Drawing.Fill(g, F(box.Inset(-2, -2)), 4, Color.FromArgb(56, Drawing.Accent));
                        Drawing.Outline(g, F(box.Inset(-2, -2)), 4, Drawing.Accent, 1.5f);
                    }
                    foreach (var tag in tags) DrawTag(g, font, tag, chosen.Contains(tag.Hint.Box));
                    if (bar != null && placed is (Layout, Rect) p)
                    {
                        Drawing.Fill(g, F(p.Item2), 6, Color.FromArgb(226, 0, 0, 0));
                        DrawLines(g, Lines(bar, p.Item1), p.Item2.X + 10, p.Item2.Y + 6);
                    }
                }
                window.Show(picture, target.Screen.Location);
            }
        }

        private void DrawTag(Graphics g, Font font, Tag tag, bool isChosen)
        {
            var isInLayer = tag.Layer == part;
            // A typed letter brings back matches from every layer.
            if (!isChosen && !(tag.Hint.Label.StartsWith(typed, StringComparison.Ordinal) && (part == null || isInLayer || typed != ""))) return;
            var frame = isInLayer ? tag.LayerFrame : tag.Frame;
            var box = tag.Hint.Box;
            if ((typed != "" || isInLayer) && !isChosen) Drawing.Outline(g, F(box.Inset(-1.5, -1.5)), 3, tag.Colour, 2);
            if (!fraction.Equals(Centre))
            {
                var point = Geometry.Target(box, fraction);
                using (var red = new SolidBrush(Color.FromArgb(255, 59, 48))) g.FillEllipse(red, (float)point.X - 2.5f, (float)point.Y - 2.5f, 5, 5);
            }
            Drawing.Fill(g, F(frame.Inset(0.5, 0.5)), 3.5f, isChosen ? Color.White : tag.Colour);
            Drawing.Outline(g, F(frame.Inset(0.5, 0.5)), 3.5f, isChosen ? tag.Colour : Color.FromArgb(190, Color.White), 1);

            var x = (float)(frame.X + Padding);
            var y = (float)frame.Y + 1;
            var done = isChosen ? "" : tag.Hint.Label.Substring(0, typed.Length);
            using (var faint = new SolidBrush(Color.FromArgb(128, Color.White)))
            using (var brush = new SolidBrush(isChosen ? tag.Colour : Color.White))
            {
                if (done != "") { g.DrawString(done, font, faint, x, y, exact); x += g.MeasureString(done, font, PointF.Empty, exact).Width; }
                g.DrawString(tag.Hint.Label.Substring(done.Length), font, brush, x, y, exact);
            }
        }

        // The bar

        private void PlaceBar()
        {
            Redraw();
            if (bar == null || target == null) { placed = null; return; }
            var bounds = target.Bounds;
            // Panels and pictures are too big to stay clear of; their label is enough.
            var obstacles = tags.SelectMany(t => new[] { t.Frame, t.LayerFrame }).ToList();
            if (!Centred) obstacles.AddRange(tags.Select(t => t.Hint.Box).Where(b => b.H <= 60));
            if (tags.Count == 0) obstacles.AddRange(picks);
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
