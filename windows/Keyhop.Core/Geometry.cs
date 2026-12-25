// Translated from Sources/KeyhopCore/Geometry.swift. Keep the two in step.
using System;
using System.Collections.Generic;
using System.Linq;

namespace Keyhop.Core
{
    public static class Geometry
    {
        /// <summary>Where to click in a box; the fraction runs from 0 (left, top) to 1 (right, bottom).
        /// Edges are pulled in by 3, because detected boxes are slightly larger than the item.</summary>
        public static Pt Target(Rect box, Pt fraction) => new Pt(
            Math.Min(Math.Max(box.X + box.W * fraction.X, box.X + 3), box.MaxX - 3),
            Math.Min(Math.Max(box.Y + box.H * fraction.Y, box.Y + 3), box.MaxY - 3));

        /// <summary>Splits a scroll into small moves that start and end gently and add up to exactly the total.</summary>
        public static List<int> ScrollSteps(int total, int count)
        {
            int Position(int step)
            {
                var t = (double)step / count;
                return (int)Math.Round(total * t * t * (3 - 2 * t), MidpointRounding.AwayFromZero);
            }
            return Enumerable.Range(0, count).Select(step => Position(step + 1) - Position(step)).ToList();
        }

        private static List<Rect> WithoutPanels(List<Rect> boxes) =>
            boxes.Where(box => !boxes.Any(o => o != box && box.Contains(o))).ToList();

        /// <summary>The picked boxes plus every box crossed by the lines that join them, in path order.</summary>
        public static List<Rect> Along(List<Rect> picks, List<Rect> boxes)
        {
            var items = WithoutPanels(boxes);
            var found = picks.Take(1).ToList();
            for (var p = 1; p < picks.Count; p++)
            {
                Rect from = picks[p - 1], to = picks[p];
                double dx = to.MidX - from.MidX, dy = to.MidY - from.MidY;
                var steps = Math.Max(1, (int)(Math.Max(Math.Abs(dx), Math.Abs(dy)) / 2));
                for (var step = 0; step <= steps; step++)
                {
                    var t = (double)step / steps;
                    var point = new Pt(from.MidX + dx * t, from.MidY + dy * t);
                    found.AddRange(items.Where(i => i.Contains(point) && !found.Contains(i)).ToList());
                }
                if (!found.Contains(to)) found.Add(to);
            }
            return found;
        }

        /// <summary>Drag ends that select all the text from one box to the other, whichever comes first.</summary>
        public static (Pt Start, Pt End) TextSelection(Rect from, Rect to)
        {
            var sameLine = Math.Abs(to.MidY - from.MidY) < Math.Min(from.H, to.H) / 2;
            var forward = sameLine ? to.X >= from.X : to.MidY > from.MidY;
            return (new Pt(forward ? from.X : from.MaxX, from.MidY), new Pt(forward ? to.MaxX : to.X, to.MidY));
        }

        private static Rect Clamp(Pt origin, Size2 size, Rect bounds) => new Rect(
            Math.Max(bounds.X, Math.Min(origin.X, bounds.MaxX - size.W)),
            Math.Max(bounds.Y, Math.Min(origin.Y, bounds.MaxY - size.H)), size.W, size.H);

        /// <summary>Where to draw each label: left of its item, else above, else below, avoiding items and other labels.
        /// When everything is taken, the spot that covers the least.</summary>
        public static List<Rect> LabelFrames(List<Rect> boxes, List<Size2> sizes, Rect bounds)
        {
            var items = WithoutPanels(boxes);
            var placed = new List<Rect>();
            for (var i = 0; i < boxes.Count; i++)
            {
                Rect box = boxes[i], best = default;
                var size = sizes[i];
                var least = double.PositiveInfinity;
                foreach (var origin in new[]
                {
                    new Pt(box.X - size.W - 2, box.MidY - size.H / 2),
                    new Pt(box.X, box.Y - size.H - 1),
                    new Pt(box.X, box.MaxY + 1),
                    new Pt(box.X - size.W / 2, box.MidY - size.H / 2),
                })
                {
                    var frame = Clamp(origin, size, bounds);
                    double covered = 0;
                    foreach (var other in items) if (other.Intersects(frame)) covered += other.Intersection(frame).Area;
                    // Two labels on top of each other are worse than a label on an item.
                    foreach (var other in placed) if (other.Intersects(frame)) covered += 3 * other.Intersection(frame).Area;
                    if (covered < least) { best = frame; least = covered; }
                    // Touching the text a little is clearer than sitting between two rows.
                    if (covered <= size.W * size.H * 0.15) break;
                }
                placed.Add(best);
            }
            return placed;
        }

        /// <summary>Splits crowded labels into layers to show one at a time. In a layer every label sits left of its item
        /// (or above it at the screen's edge) and hides no other label or item of that layer.</summary>
        public static List<(int Layer, Rect Frame)> LabelLayers(List<Rect> boxes, List<Size2> sizes, Rect bounds)
        {
            var isPanel = boxes.Select(box => boxes.Any(o => o != box && box.Contains(o))).ToList();
            var members = new List<List<int>>();
            var result = new List<(int Layer, Rect Frame)>();
            for (var i = 0; i < boxes.Count; i++)
            {
                var box = boxes[i];
                var size = sizes[i];
                var origin = new Pt(box.X - size.W - 2, box.MidY - size.H / 2);
                if (origin.X < bounds.X) origin = new Pt(box.X, box.Y - size.H - 1);
                if (origin.Y < bounds.Y) origin.Y = Math.Min(box.MaxY + 1, bounds.MaxY - size.H);
                var frame = Clamp(origin, size, bounds);
                var layer = members.FindIndex(l => !l.Any(j => frame.Intersects(result[j].Frame)
                    || (!isPanel[j] && frame.Intersects(boxes[j])) || (!isPanel[i] && result[j].Frame.Intersects(box))));
                if (layer < 0) { layer = members.Count; members.Add(new List<int>()); }
                members[layer].Add(i);
                result.Add((layer, frame));
            }
            return result;
        }

        /// <summary>The place for a box that covers none of the obstacles, as close to <paramref name="near"/> as possible.
        /// If there is none, the place that covers the least, with IsFree false.</summary>
        public static (Rect Frame, bool IsFree) FreeSpot(Size2 size, IEnumerable<Rect> obstacles, Rect bounds, Pt near)
        {
            // Count taken cells in a coarse grid with running totals, so each place is checked in one step.
            const double cell = 8;
            int columns = (int)(bounds.W / cell), rows = (int)(bounds.H / cell);
            int wide = (int)Math.Ceiling(size.W / cell), high = (int)Math.Ceiling(size.H / cell);
            if (wide > columns || high > rows)
                return (new Rect(Math.Max(bounds.X, bounds.MidX - size.W / 2), Math.Max(bounds.Y, bounds.MaxY - size.H), size.W, size.H), false);

            var taken = new bool[columns * rows];
            foreach (var box in obstacles)
            {
                int left = Math.Max(0, (int)((box.X - bounds.X) / cell)), right = Math.Min(columns - 1, (int)((box.MaxX - bounds.X) / cell));
                int top = Math.Max(0, (int)((box.Y - bounds.Y) / cell)), bottom = Math.Min(rows - 1, (int)((box.MaxY - bounds.Y) / cell));
                for (var row = top; row <= bottom; row++)
                    for (var column = left; column <= right; column++) taken[row * columns + column] = true;
            }
            var stride = columns + 1;
            var total = new int[stride * (rows + 1)]; // taken cells above and left of each corner
            for (var row = 0; row < rows; row++)
                for (var column = 0; column < columns; column++)
                    total[(row + 1) * stride + column + 1] = (taken[row * columns + column] ? 1 : 0)
                        + total[row * stride + column + 1] + total[(row + 1) * stride + column] - total[row * stride + column];

            Rect best = default;
            var least = int.MaxValue;
            var shortest = double.PositiveInfinity;
            for (var row = 0; row <= rows - high; row++)
                for (var column = 0; column <= columns - wide; column++)
                {
                    var covered = total[(row + high) * stride + column + wide] - total[row * stride + column + wide]
                        - total[(row + high) * stride + column] + total[row * stride + column];
                    if (covered > least) continue;
                    var frame = new Rect(bounds.X + column * cell, bounds.Y + row * cell, size.W, size.H);
                    var distance = Math.Sqrt(Math.Pow(frame.MidX - near.X, 2) + Math.Pow(frame.MidY - near.Y, 2));
                    if (covered < least || distance < shortest) { best = frame; least = covered; shortest = distance; }
                }
            return (best, least == 0);
        }

        /// <summary>The word after or before <paramref name="current"/> in a phrase, stopping at its ends.
        /// Starting from the whole phrase gives its first or last word.</summary>
        public static Rect NextWord(Rect current, bool forward, Rect phrase, List<Rect> words)
        {
            var inside = words.Where(w => w != phrase && phrase.Contains(w)).OrderBy(w => w.X).ToList();
            if (inside.Count == 0) return phrase;
            var i = inside.IndexOf(current);
            if (i < 0) return forward ? inside[0] : inside[inside.Count - 1];
            return inside[Math.Min(Math.Max(i + (forward ? 1 : -1), 0), inside.Count - 1)];
        }
    }
}
