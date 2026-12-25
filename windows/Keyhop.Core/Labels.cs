// Translated from Sources/KeyhopCore/Core.swift. Keep the two in step.
using System;
using System.Collections.Generic;
using System.Linq;

namespace Keyhop.Core
{
    public static class Labels
    {
        /// <summary>Home row first, then the keys that are easiest to reach.</summary>
        public const string DefaultLetters = "fjdkslaghrueiwoqptyvbncmxz";

        /// <summary>Keeps each a-z letter once, in order. Falls back to the default if too few are left for short labels.</summary>
        public static string CleanLetters(string text)
        {
            var letters = "";
            foreach (var letter in (text ?? "").ToLowerInvariant())
                if (DefaultLetters.IndexOf(letter) >= 0 && letters.IndexOf(letter) < 0) letters += letter;
            return letters.Length < 8 ? DefaultLetters : letters;
        }

        /// <summary>Unique labels, as short as possible, where no label is a prefix of another.</summary>
        public static List<string> Make(int count, string letters = DefaultLetters)
        {
            var labels = new List<string> { "" };
            var next = 0;
            // Replace the oldest label with one longer label per letter until there are enough.
            while (labels.Count - next < count || labels.Count == 1)
            {
                var prefix = labels[next++];
                foreach (var letter in letters) labels.Add(prefix + letter);
            }
            return labels.Skip(next).Take(count).ToList();
        }

        /// <summary>Drops boxes that would click the same thing, keeping the smallest, in reading order.</summary>
        public static List<Rect> Merge(IEnumerable<Rect> boxes)
        {
            var kept = new List<Rect>();
            foreach (var box in boxes.OrderBy(b => b.Area))
                if (!kept.Any(k => k.Intersects(box) && Math.Abs(k.MidX - box.MidX) < 10 && Math.Abs(k.MidY - box.MidY) < 8))
                    kept.Add(box);
            return kept.OrderBy(b => b.Y).ThenBy(b => b.X).ToList();
        }

        /// <summary>Evenly spaced cells that fill <paramref name="area"/>.</summary>
        public static List<Rect> Grid(Rect area, double spacing)
        {
            int columns = Math.Max(1, (int)(area.W / spacing)), rows = Math.Max(1, (int)(area.H / spacing));
            double width = area.W / columns, height = area.H / rows;
            return Enumerable.Range(0, rows).SelectMany(row => Enumerable.Range(0, columns)
                .Select(column => new Rect(area.X + column * width, area.Y + row * height, width, height))).ToList();
        }

        private static bool IsAround(Rect box, List<Rect> boxes) => boxes.Any(o => o != box && box.Contains(o));

        /// <summary>Joins words that sit close together on a line, so a sentence gets one label instead of many.</summary>
        public static List<Rect> GroupWords(List<Rect> boxes)
        {
            List<Rect> groups = new List<Rect>(), others = new List<Rect>();
            foreach (var box in boxes.OrderBy(b => b.X))
            {
                // Tall boxes are pictures; boxes around other boxes are buttons and panels.
                if (box.H > 32 || IsAround(box, boxes)) { others.Add(box); continue; }
                var i = groups.FindIndex(group =>
                {
                    var shared = Math.Min(group.MaxY, box.MaxY) - Math.Max(group.Y, box.Y);
                    var gap = box.X - group.MaxX;
                    return shared >= Math.Min(group.H, box.H) / 2 && gap <= Math.Min(6, Math.Max(group.H, box.H) / 2);
                });
                if (i >= 0) groups[i] = groups[i].Union(box); else groups.Add(box);
            }
            groups.AddRange(others);
            return groups;
        }

        private static bool IsMark(Rect mark, Rect text)
        {
            // Rises above the text and reaches its bottom. The height check keeps out a capital "I" beside small letters.
            var bracket = mark.W <= mark.H * 0.7 && mark.Y < text.Y && mark.MaxY > text.MaxY - 2 && text.H >= mark.H * 0.8;
            return bracket || mark.MaxY < text.MidY || mark.Y > text.MidY;
        }

        private struct Item { public Rect Whole, Text, Last; }

        /// <summary>Joins brackets, quotes and commas to the word they touch, so <c>main()</c> is one item.
        /// Goes by shape, because the gap inside <c>main()</c> can be as wide as the gap between two words.</summary>
        public static List<Rect> JoinPunctuation(List<Rect> boxes)
        {
            // Text is the item's latest piece that is not a mark; Last is its latest piece of any kind.
            var items = new List<Item>();
            var others = new List<Rect>();
            foreach (var box in boxes.OrderBy(b => b.X))
            {
                if (box.H > 32 || IsAround(box, boxes)) { others.Add(box); continue; }
                var joined = false;
                for (var i = 0; i < items.Count && !joined; i++)
                {
                    var item = items[i];
                    var gap = box.X - item.Last.MaxX;
                    if (gap < -3 || gap > 2 || item.Whole.Y - 2 > box.MaxY || box.Y > item.Whole.MaxY + 2) continue;
                    if (gap < 0 || IsMark(box, item.Text)) // overlapping pieces are always one word
                    {
                        items[i] = new Item { Whole = item.Whole.Union(box), Text = item.Text, Last = box };
                        joined = true;
                    }
                    else if (gap <= 1 && IsMark(item.Last, box)) // stricter: a space often follows a comma
                    {
                        items[i] = new Item { Whole = item.Whole.Union(box), Text = box, Last = box };
                        joined = true;
                    }
                }
                if (!joined) items.Add(new Item { Whole = box, Text = box, Last = box });
            }
            return items.Select(i => i.Whole).Concat(others).ToList();
        }
    }
}
