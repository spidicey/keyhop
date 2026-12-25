using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Windows.Forms;

namespace Keyhop
{
    /// <summary>A see-through window above everything that never takes focus or clicks.</summary>
    internal sealed class LayeredWindow : NativeWindow, IDisposable
    {
        public LayeredWindow() => CreateHandle(new CreateParams
        {
            Caption = "Keyhop",
            Style = unchecked((int)0x80000000), // popup
            ExStyle = 0x80000 | 0x20 | 0x8 | 0x80 | 0x8000000, // layered, click-through, topmost, not in Alt+Tab, never active
        });

        public void Show(Bitmap picture, Point at)
        {
            var bitmap = picture.GetHbitmap(Color.FromArgb(0));
            try { Show(bitmap, picture.Size, at); } finally { Native.DeleteObject(bitmap); }
        }

        /// <summary>Shows a picture already turned into a Windows bitmap. The caller deletes it.</summary>
        public void Show(IntPtr bitmap, Size picture, Point at)
        {
            IntPtr screen = Native.GetDC(IntPtr.Zero), memory = Native.CreateCompatibleDC(screen), old = Native.SelectObject(memory, bitmap);
            try
            {
                var position = new Native.POINT { X = at.X, Y = at.Y };
                var size = new Native.SIZE { W = picture.Width, H = picture.Height };
                var source = new Native.POINT();
                var blend = new Native.BLENDFUNCTION { Alpha = 255, Format = 1 };
                Native.UpdateLayeredWindow(Handle, screen, ref position, ref size, memory, ref source, 0, ref blend, 2);
                Native.SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, 0x1 | 0x2 | 0x10 | 0x40); // topmost, shown, not activated
            }
            finally
            {
                Native.SelectObject(memory, old);
                Native.DeleteDC(memory);
                Native.ReleaseDC(IntPtr.Zero, screen);
            }
        }

        public void Hide() => Native.ShowWindow(Handle, 0);
        public void Dispose() => DestroyHandle();
    }

    internal static class Drawing
    {
        public static readonly Color Accent = Color.FromArgb(204, 38, 140);

        /// <summary>An empty picture to draw on in unscaled units.</summary>
        public static Bitmap Canvas(int width, int height, double scale, out Graphics g)
        {
            var picture = new Bitmap(Math.Max(1, width), Math.Max(1, height), PixelFormat.Format32bppArgb);
            picture.SetResolution(96, 96);
            g = Graphics.FromImage(picture);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            g.ScaleTransform((float)scale, (float)scale);
            return picture;
        }

        public static GraphicsPath Rounded(RectangleF r, float radius)
        {
            var d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            var path = new GraphicsPath();
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        public static void Fill(Graphics g, RectangleF r, float radius, Color colour)
        {
            using (var path = Rounded(r, radius))
            using (var brush = new SolidBrush(colour)) g.FillPath(brush, path);
        }

        public static void Outline(Graphics g, RectangleF r, float radius, Color colour, float width)
        {
            using (var path = Rounded(r, radius))
            using (var pen = new Pen(colour, width)) g.DrawPath(pen, path);
        }

        public static void Later(int milliseconds, Action action)
        {
            var timer = new Timer { Interval = Math.Max(1, milliseconds) };
            timer.Tick += (_, __) => { timer.Dispose(); action(); };
            timer.Start();
        }
    }

    /// <summary>A ring that grows and fades at a point, to show where a pick or click landed.</summary>
    internal static class Ring
    {
        public static void Show(Point at, double scale)
        {
            var window = new LayeredWindow();
            var side = (int)(90 * scale);
            var moves = !Native.SystemParametersInfo(0x1042, 0, out var animated, 0) || animated; // Windows' "animation effects" setting
            const int frames = 12;
            var frame = 0;
            void Draw()
            {
                var t = (float)frame / frames;
                using (var picture = Drawing.Canvas(side, side, scale, out var g))
                using (g)
                using (var pen = new Pen(Color.FromArgb((int)(255 * (1 - t)), Drawing.Accent), 3))
                {
                    var eased = moves ? 1 - (1 - t) * (1 - t) : 1;
                    var radius = 8 + 33 * eased;
                    g.DrawEllipse(pen, 45 - radius, 45 - radius, radius * 2, radius * 2);
                    window.Show(picture, new Point(at.X - side / 2, at.Y - side / 2));
                }
            }
            Draw();
            var timer = new Timer { Interval = 30 };
            timer.Tick += (_, __) =>
            {
                if (++frame < frames) { Draw(); return; }
                timer.Dispose();
                window.Dispose();
            };
            timer.Start();
        }
    }

    /// <summary>A short message near the bottom of the screen that goes away by itself.</summary>
    internal static class Toast
    {
        public static void Show(string message, Rectangle screen, double scale)
        {
            using (var font = new Font("Segoe UI", 14, FontStyle.Bold, GraphicsUnit.Pixel))
            {
                SizeF size;
                using (Drawing.Canvas(1, 1, 1, out var ruler)) using (ruler) size = ruler.MeasureString(message, font);
                float width = size.Width + 32, height = size.Height + 20;
                using (var picture = Drawing.Canvas((int)(width * scale), (int)(height * scale), scale, out var g))
                using (g)
                {
                    Drawing.Fill(g, new RectangleF(0, 0, width, height), 8, Color.FromArgb(224, 0, 0, 0));
                    g.DrawString(message, font, Brushes.White, 16, 10);
                    var window = new LayeredWindow();
                    window.Show(picture, new Point(screen.X + (screen.Width - picture.Width) / 2, screen.Bottom - (int)(130 * scale)));
                    Drawing.Later(2500, window.Dispose);
                }
            }
        }
    }
}
