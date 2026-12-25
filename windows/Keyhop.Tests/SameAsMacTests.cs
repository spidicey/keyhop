// Fixtures/sample.txt was written by the Mac version from the same picture (sample.gray.gz, one grey byte per point).
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using Keyhop.Core;
using Xunit;

public class SameAsMacTests
{
    [Fact] public void FindsAndPlacesEverythingLikeTheMacVersion()
    {
        var lines = File.ReadAllLines(Path.Combine("Fixtures", "sample.txt")).Select(l => l.Split(' ')).ToList();
        int w = int.Parse(lines[0][0]), h = int.Parse(lines[0][1]);
        List<Rect> Mac(string name) => lines.Skip(1).Where(l => l[0] == name)
            .Select(l => l.Skip(1).Select(n => double.Parse(n, CultureInfo.InvariantCulture)).ToArray())
            .Select(n => new Rect(n[0], n[1], n[2], n[3])).ToList();
        var gray = new MemoryStream();
        using (var zip = new GZipStream(File.OpenRead(Path.Combine("Fixtures", "sample.gray.gz")), CompressionMode.Decompress)) zip.CopyTo(gray);

        var bounds = new Rect(0, 0, w, h);
        var found = Detect.Boxes(gray.ToArray(), w, h);
        Assert.Equal(Mac("found"), found);
        var words = Labels.Merge(Labels.JoinPunctuation(found));
        Assert.Equal(Mac("word"), words);
        Assert.Equal(Mac("chunk"), Labels.Merge(Labels.GroupWords(found)));
        var sizes = words.Select(_ => new Size2(22, 15)).ToList();
        Assert.Equal(Mac("frame"), Geometry.LabelFrames(words, sizes, bounds));
        var layers = Geometry.LabelLayers(words, sizes, bounds);
        Assert.Equal(Mac("layer"), layers.Select(l => l.Frame));
        Assert.Equal(Mac("part").Select(p => (int)p.X), layers.Select(l => l.Layer));
        Assert.Equal(Mac("path"), Geometry.Along(new List<Rect> { words[10], words[40], words[60] }, words));
        Assert.Equal(Mac("spot")[0], Geometry.FreeSpot(new Size2(757, 68), words, bounds, new Pt(bounds.MidX, bounds.MaxY - 90)).Frame);
    }
}
