// Translated from Sources/KeyhopCore/Detect.swift. Keep the two in step.
using System;
using System.Collections.Generic;
using System.Linq;

namespace Keyhop.Core
{
    public static class Detect
    {
        /// <summary>Finds text and icons in a grey picture: marks sharp brightness changes, then groups touching marks.</summary>
        public static List<Rect> Boxes(byte[] gray, int w, int h)
        {
            if (w <= 2 || h <= 2) return new List<Rect>();
            const int contrast = 24;
            var marked = new bool[w * h];
            for (var y = 0; y < h - 1; y++)
                for (var x = 0; x < w - 1; x++)
                {
                    int i = y * w + x, value = gray[i];
                    if (Math.Abs(value - gray[i + 1]) > contrast || Math.Abs(value - gray[i + w]) > contrast)
                        marked[i] = marked[i + 1] = true; // widened a little so the letters of a word join up
                }

            List<Rect> boxes = new List<Rect>(), specks = new List<Rect>();
            var stack = new Stack<int>();
            for (var start = 0; start < w * h; start++)
            {
                if (!marked[start]) continue;
                marked[start] = false;
                stack.Push(start);
                int minX = w, maxX = 0, minY = h, maxY = 0;
                while (stack.Count > 0)
                {
                    int i = stack.Pop(), x = i % w, y = i / w;
                    minX = Math.Min(minX, x); maxX = Math.Max(maxX, x);
                    minY = Math.Min(minY, y); maxY = Math.Max(maxY, y);
                    for (var ny = Math.Max(0, y - 1); ny <= Math.Min(h - 1, y + 1); ny++)
                        for (var nx = Math.Max(0, x - 1); nx <= Math.Min(w - 1, x + 1); nx++)
                            if (marked[ny * w + nx])
                            {
                                marked[ny * w + nx] = false;
                                stack.Push(ny * w + nx);
                            }
                }
                var box = new Rect(minX, minY, maxX - minX + 1, maxY - minY + 1);
                if (box.W < 5 || box.H < 5)
                {
                    if (box.W <= 40 && box.H <= 40) specks.Add(box); // longer ones are divider lines
                }
                else if (box.Area < (double)w * h / 4) boxes.Add(box); // larger ones are whole panels
            }
            return WithoutTextCursor(boxes).Concat(IconsFromSpecks(specks)).ToList();
        }

        /// <summary>Taller than a capital "I" in ordinary text.</summary>
        private static bool IsUprightBar(Rect box) => box.W <= 6 && box.H >= 13 && box.H >= box.W * 2.6;

        /// <summary>A thin upright bar standing alone is the blinking text cursor. One touching text is a bracket.</summary>
        private static IEnumerable<Rect> WithoutTextCursor(List<Rect> boxes) => boxes.Where(bar =>
        {
            if (!IsUprightBar(bar)) return true;
            var nearby = bar.Inset(-3, 0);
            return boxes.Any(o => o != bar && o.Intersects(nearby) && !o.Contains(bar));
        });

        /// <summary>Joins nearby small parts, such as the bars of a menu icon or the dots of a "more" icon.</summary>
        private static IEnumerable<Rect> IconsFromSpecks(List<Rect> specks)
        {
            var groups = new List<Rect>();
            foreach (var speck in specks)
            {
                var reach = speck.Inset(-5, -5);
                var i = groups.FindIndex(g => g.Intersects(reach));
                if (i >= 0) groups[i] = groups[i].Union(speck); else groups.Add(speck);
            }
            // A bar that stayed on its own is the text cursor, not an icon.
            return groups.Where(g => !(IsUprightBar(g) && specks.Contains(g)) && Math.Max(g.W, g.H) >= 10 && g.W <= 40 && g.H <= 40);
        }
    }
}
