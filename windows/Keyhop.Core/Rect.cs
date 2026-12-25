using System;

namespace Keyhop.Core
{
    public struct Pt
    {
        public double X, Y;
        public Pt(double x, double y) { X = x; Y = y; }
        public override string ToString() => $"({X}, {Y})";
    }

    public struct Size2
    {
        public double W, H;
        public Size2(double w, double h) { W = w; H = h; }
    }

    /// <summary>A rectangle with the same rules as CGRect on the Mac: touching edges do not intersect.</summary>
    public struct Rect : IEquatable<Rect>
    {
        public double X, Y, W, H;
        public Rect(double x, double y, double w, double h) { X = x; Y = y; W = w; H = h; }

        public double MaxX => X + W;
        public double MaxY => Y + H;
        public double MidX => X + W / 2;
        public double MidY => Y + H / 2;
        public double Area => W * H;
        public Pt Centre => new Pt(MidX, MidY);

        public bool Intersects(Rect o) => X < o.MaxX && o.X < MaxX && Y < o.MaxY && o.Y < MaxY;
        public bool Contains(Rect o) => X <= o.X && Y <= o.Y && MaxX >= o.MaxX && MaxY >= o.MaxY;
        public bool Contains(Pt p) => p.X >= X && p.X < MaxX && p.Y >= Y && p.Y < MaxY;
        public Rect Offset(double dx, double dy) => new Rect(X + dx, Y + dy, W, H);
        public Rect Inset(double dx, double dy) => new Rect(X + dx, Y + dy, W - 2 * dx, H - 2 * dy);

        public Rect Union(Rect o)
        {
            double x = Math.Min(X, o.X), y = Math.Min(Y, o.Y);
            return new Rect(x, y, Math.Max(MaxX, o.MaxX) - x, Math.Max(MaxY, o.MaxY) - y);
        }

        public Rect Intersection(Rect o)
        {
            double x = Math.Max(X, o.X), y = Math.Max(Y, o.Y);
            return new Rect(x, y, Math.Max(0, Math.Min(MaxX, o.MaxX) - x), Math.Max(0, Math.Min(MaxY, o.MaxY) - y));
        }

        public bool Equals(Rect o) => X == o.X && Y == o.Y && W == o.W && H == o.H;
        public override bool Equals(object o) => o is Rect r && Equals(r);
        public override int GetHashCode() => (X, Y, W, H).GetHashCode();
        public static bool operator ==(Rect a, Rect b) => a.Equals(b);
        public static bool operator !=(Rect a, Rect b) => !a.Equals(b);
        public override string ToString() => $"({X}, {Y}, {W}, {H})";
    }
}
