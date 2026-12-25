// The Mac version's tests (Tests/KeyhopCoreTests), so both behave the same. nextWindow comes with window switching.
using System;
using System.Collections.Generic;
using System.Linq;
using Keyhop.Core;
using Xunit;

public class CoreTests
{
    static Rect R(double x, double y, double w, double h) => new Rect(x, y, w, h);
    static Rect Word(double x, double y = 0, double width = 30, double height = 10) => new Rect(x, y, width, height);
    static List<Rect> L(params Rect[] boxes) => boxes.ToList();
    static List<Size2> Sizes(int n, double w, double h) => Enumerable.Repeat(new Size2(w, h), n).ToList();

    [Fact] public void LabelsAreUniqueAndPrefixFree()
    {
        foreach (var count in new[] { 0, 1, 26, 27, 300, 676, 677, 2000 })
        {
            var labels = Labels.Make(count);
            Assert.Equal(count, labels.Count);
            var all = new HashSet<string>(labels);
            Assert.Equal(count, all.Count);
            foreach (var label in labels)
                for (var n = 1; n < label.Length; n++) Assert.DoesNotContain(label.Substring(0, n), all);
        }
        Assert.Equal(new[] { "f", "j", "d" }, Labels.Make(3));
        Assert.Equal(2, Labels.Make(676).Max(l => l.Length));
    }

    [Fact] public void CustomLettersAreUsedAndBadOnesFallBack()
    {
        Assert.Equal("asdfghjk", Labels.CleanLetters("AS d-fa ghjk1é"));
        Assert.Equal(Labels.DefaultLetters, Labels.CleanLetters("abc"));
        Assert.Equal(Labels.DefaultLetters, Labels.CleanLetters(null));
        var labels = Labels.Make(100, "asdfghjk");
        Assert.Equal(100, labels.Distinct().Count());
        Assert.True(string.Concat(labels).All("asdfghjk".Contains));
    }

    [Fact] public void MergeDropsNearDuplicatesButKeepsNeighbours()
    {
        Rect button = R(0, 0, 80, 24), text = R(20, 6, 40, 12), neighbour = R(100, 0, 80, 24);
        Assert.Equal(L(neighbour, text), Labels.Merge(L(button, text, neighbour)));
    }

    [Fact] public void MergeKeepsTinyWordsThatSitCloseTogether() => Assert.Equal(2, Labels.Merge(L(R(0, 0, 5, 10), R(8, 3, 6, 7))).Count);

    [Fact] public void MergeKeepsItemsInsideABigPanel() => Assert.Equal(2, Labels.Merge(L(R(0, 0, 400, 300), R(10, 10, 60, 14))).Count);

    [Fact] public void MergeSortsTopToBottomThenLeftToRight()
    {
        Rect a = R(50, 0, 10, 10), b = R(0, 0, 10, 10), c = R(0, 40, 10, 10);
        Assert.Equal(L(b, a, c), Labels.Merge(L(c, a, b)));
    }

    [Fact] public void GridCoversAreaWithNonZeroOrigin()
    {
        var area = R(-100, 50, 200, 100);
        var grid = Labels.Grid(area, 50);
        Assert.Equal(8, grid.Count);
        Assert.True(grid.All(area.Contains));
        Assert.Single(Labels.Grid(R(0, 0, 10, 10), 50));
    }

    // Pictures: white, with black rectangles given from the top.
    static List<Rect> Find(int w, int h, params (int x, int y, int w, int h)[] marks)
    {
        var gray = Enumerable.Repeat((byte)255, w * h).ToArray();
        foreach (var m in marks)
            for (var y = m.y; y < m.y + m.h; y++)
                for (var x = m.x; x < m.x + m.w; x++) gray[y * w + x] = 0;
        return Detect.Boxes(gray, w, h);
    }

    [Fact] public void FindsItemsAtTheirPosition()
    {
        var boxes = Find(200, 100, (20, 10, 16, 16), (100, 60, 16, 16));
        Assert.Equal(2, boxes.Count);
        Assert.InRange(boxes[0].MidX, 26.5, 29.5); Assert.InRange(boxes[0].MidY, 16.5, 19.5);
        Assert.InRange(boxes[1].MidX, 106.5, 109.5); Assert.InRange(boxes[1].MidY, 66.5, 69.5);
    }

    [Fact] public void FindsIconsMadeOfSeparateSmallPartsButNotDividersOrLoneDots()
    {
        var boxes = Find(200, 100, (20, 18, 16, 2), (20, 23, 16, 2), (20, 28, 16, 2), // menu icon
            (100, 22, 3, 3), (106, 22, 3, 3), (112, 22, 3, 3), (0, 59, 180, 1), (150, 78, 2, 2)); // "more", divider, full stop
        Assert.Equal(2, boxes.Count);
        Assert.Contains(boxes, b => Math.Abs(b.MidX - 28) < 2);
        Assert.Contains(boxes, b => Math.Abs(b.MidX - 107.5) < 2);
    }

    [Fact] public void IgnoresTheTextCursorButKeepsBracketsAndDotMenus()
    {
        var boxes = Find(200, 100, (20, 24, 2, 16), (60, 25, 3, 3), (60, 31, 3, 3), (60, 37, 3, 3), (100, 29, 30, 10), (133, 27, 3, 15));
        Assert.DoesNotContain(boxes, b => b.MidX < 40);
        Assert.Contains(boxes, b => Math.Abs(b.MidX - 61.5) < 2);
        Assert.Contains(boxes, b => b.X > 130);
    }

    [Fact] public void PathPicksEverythingBetweenThePicks()
    {
        var b = L(R(0, 0, 40, 12), R(0, 20, 40, 12), R(0, 40, 40, 12), R(100, 20, 40, 12), R(0, 60, 40, 12));
        Assert.Equal(L(b[0], b[1], b[2]), Geometry.Along(L(b[0], b[2]), b));
        Assert.Equal(L(b[0]), Geometry.Along(L(b[0]), b));
        Assert.Empty(Geometry.Along(L(), b));
        var panel = R(-5, -5, 60, 90);
        Assert.DoesNotContain(panel, Geometry.Along(L(b[0], b[2]), b.Append(panel).ToList()));
    }

    [Fact] public void TextSelectionCoversBothWordsInEitherDirection()
    {
        Rect first = R(0, 0, 40, 12), same = R(100, 1, 40, 12), next = R(-50, 20, 40, 12);
        foreach (var (from, to, start, end) in new[] { (first, same, first.X, same.MaxX), (same, first, same.MaxX, first.X),
                                                       (first, next, first.X, next.MaxX), (next, first, next.MaxX, first.X) })
        {
            var ends = Geometry.TextSelection(from, to);
            Assert.Equal((start, from.MidY, end, to.MidY), (ends.Start.X, ends.Start.Y, ends.End.X, ends.End.Y));
        }
    }

    [Fact] public void ScrollStepsAddUpAndEaseInAndOut()
    {
        foreach (var total in new[] { 263, -263, 5, 0 })
        {
            var steps = Geometry.ScrollSteps(total, 40);
            Assert.Equal(40, steps.Count);
            Assert.Equal(total, steps.Sum());
            Assert.True(steps.All(s => s * total >= 0));
        }
        var eased = Geometry.ScrollSteps(600, 40);
        Assert.True(eased[20] > eased[1] * 3 && eased[20] > eased[38] * 3);
    }

    [Fact] public void TargetPointStaysInsideTheBox()
    {
        var b = R(10, 10, 100, 20);
        Assert.Equal(new Pt(60, 20), Geometry.Target(b, new Pt(0.5, 0.5)));
        Assert.Equal(new Pt(40, 20), Geometry.Target(b, new Pt(0.3, 0.5)));
        Assert.Equal(new Pt(107, 13), Geometry.Target(b, new Pt(1, 0)));
        Assert.True(b.Contains(Geometry.Target(b, new Pt(0, 0))) && b.Contains(Geometry.Target(b, new Pt(1, 1))));
    }

    [Fact] public void FreeSpotAvoidsEverythingAndStaysNearAndOnScreen()
    {
        var bounds = R(0, 0, 800, 600);
        var near = new Pt(400, 540);
        var size = new Size2(200, 40);
        var open = Geometry.FreeSpot(size, L(), bounds, near);
        Assert.True(open.IsFree);
        Assert.InRange(open.Frame.MidX, 392, 408); Assert.InRange(open.Frame.MidY, 532, 548);

        var full = Enumerable.Range(0, 10).Select(i => R(i * 80, 300, 70, 300)).ToList();
        var above = Geometry.FreeSpot(size, full, bounds, near);
        Assert.True(above.IsFree);
        Assert.DoesNotContain(full, f => f.Intersects(above.Frame));
        Assert.True(bounds.Contains(above.Frame) && above.Frame.MaxY > 270);

        var worst = Geometry.FreeSpot(size, L(R(0, 0, 800, 290), R(0, 310, 800, 290)), bounds, near);
        Assert.False(worst.IsFree);
        Assert.True(worst.Frame.Intersects(R(0, 290, 800, 20)));
        Assert.False(Geometry.FreeSpot(new Size2(900, 40), L(), bounds, near).IsFree);
    }

    [Fact] public void SentenceBecomesOneGroup() =>
        Assert.Equal(L(R(0, 0, 132, 10)), Labels.GroupWords(L(Word(0), Word(34, 3, 30, 7), Word(68), Word(102, 3, 30, 7))));

    [Fact] public void PunctuationJoinsItsWordButWordsStayApart()
    {
        Assert.Equal(L(R(0, 0, 47, 14)), Labels.JoinPunctuation(L(Word(0, 1, 33, 12), Word(34, 0, 5, 14), Word(41, 0, 6, 14))));
        Assert.Single(Labels.JoinPunctuation(L(Word(0, 1, 40, 14), Word(41, 0, 5, 14))));
        Assert.Single(Labels.JoinPunctuation(L(Word(0, 0, 30, 12), Word(29, 0, 9, 12))));
        Assert.Single(Labels.JoinPunctuation(L(Word(0, 0, 6, 5), Word(7, 0, 30, 12))));
        Assert.Single(Labels.JoinPunctuation(L(Word(0, 0, 30, 12), Word(31, 9, 5, 5))));
        Assert.Equal(2, Labels.JoinPunctuation(L(Word(0, 0, 30, 12), Word(30, 9, 5, 5), Word(37, 0, 30, 12))).Count);
        var sentence = L(Word(0, 0, 5, 11), Word(7, 3, 18, 8), Word(27, 3, 7, 8), Word(36, 0, 20, 14));
        Assert.Equal(sentence, Labels.JoinPunctuation(sentence));
        Assert.Equal(2, Labels.JoinPunctuation(L(Word(0, 1, 30, 12), Word(40, 0, 5, 14))).Count);
        Assert.Equal(2, Labels.JoinPunctuation(L(Word(0, 1, 30, 12), Word(31, 20, 5, 14))).Count);
    }

    [Fact] public void SeparateThingsStaySeparate()
    {
        Assert.Equal(2, Labels.GroupWords(L(Word(0), Word(0, 14))).Count);
        Assert.Equal(2, Labels.GroupWords(L(Word(0), Word(42))).Count);
        Assert.Equal(2, Labels.GroupWords(L(Word(0, 0, 16, 16), Word(24, 0, 16, 16))).Count);
        Assert.Equal(2, Labels.GroupWords(L(Word(0, 0, 30, 40), Word(33, 0, 30, 40))).Count);
        Assert.Equal(new double[] { 64, 90 }, Labels.GroupWords(L(R(-10, -8, 90, 26), Word(0), Word(34))).Select(b => b.W).OrderBy(w => w));
    }

    [Fact] public void LabelsAvoidItemsAndEachOther()
    {
        var bounds = R(0, 0, 400, 300);
        var boxes = L(Word(50, 50), Word(90, 50), Word(130, 50), Word(0, 0), Word(370, 290), Word(50, 100));
        var frames = Geometry.LabelFrames(boxes, Sizes(6, 18, 14), bounds);
        for (var i = 0; i < 6; i++)
        {
            Assert.True(bounds.Contains(frames[i]));
            Assert.DoesNotContain(boxes, b => b.Intersects(frames[i]));
            for (var j = 0; j < i; j++) Assert.False(frames[i].Intersects(frames[j]));
        }
    }

    [Fact] public void LabelStaysBesideItsRowEvenIfItTouchesTheTextSlightly()
    {
        var rows = L(Word(18, 20), Word(18, 48));
        Assert.Equal(rows.Select(r => r.MidY), Geometry.LabelFrames(rows, Sizes(2, 18, 14), R(0, 0, 200, 100)).Select(f => f.MidY));
        Assert.Equal(25, Geometry.LabelFrames(L(Word(16, 20)), Sizes(1, 18, 14), R(0, 0, 200, 100))[0].MidY);
    }

    [Fact] public void SteppingThroughWordsOfAPhrase()
    {
        Rect a = Word(0), b = Word(34), c = Word(68), phrase = R(0, 0, 98, 10);
        var all = L(phrase, Word(34, 40), a, b, c);
        Assert.Equal(a, Geometry.NextWord(phrase, true, phrase, all));
        Assert.Equal(c, Geometry.NextWord(phrase, false, phrase, all));
        Assert.Equal(b, Geometry.NextWord(a, true, phrase, all));
        Assert.Equal(c, Geometry.NextWord(c, true, phrase, all));
        Assert.Equal(a, Geometry.NextWord(a, false, phrase, all));
        Assert.Equal(phrase, Geometry.NextWord(phrase, true, phrase, L(phrase)));
    }

    [Fact] public void LayersNeverHideTheirOwnItemsOrLabels()
    {
        var boxes = Enumerable.Range(0, 36).Select(i => Word(40 + i % 12 * 17, 40 + i / 12 * 16, 14, 11)).ToList();
        var bounds = R(0, 0, 400, 200);
        var layers = Geometry.LabelLayers(boxes, Sizes(36, 22, 15), bounds);
        Assert.InRange(layers.Max(l => l.Layer) + 1, 2, 8);
        for (var i = 0; i < 36; i++)
        {
            Assert.True(bounds.Contains(layers[i].Frame));
            for (var j = 0; j < 36; j++)
            {
                if (layers[i].Layer != layers[j].Layer) continue;
                Assert.False(layers[i].Frame.Intersects(boxes[j]));
                if (i != j) Assert.False(layers[i].Frame.Intersects(layers[j].Frame));
            }
        }
        Assert.True(Geometry.LabelLayers(L(Word(50, 20), Word(200, 20), Word(50, 80)), Sizes(3, 22, 15), bounds).All(l => l.Layer == 0));
    }

    [Fact] public void CrowdedLabelsStillGetASpotOnScreen()
    {
        var bounds = R(0, 0, 30, 10);
        Assert.True(bounds.Contains(Geometry.LabelFrames(L(Word(0)), Sizes(1, 18, 10), bounds)[0]));
    }
}
