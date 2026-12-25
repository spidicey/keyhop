using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Keyhop.Core;

namespace Keyhop
{
    /// <summary>The screen labels go on, and the front window if there is one. Everything else in Keyhop works in units
    /// where 1 is one pixel at 100% scaling, measured from this screen's corner; only this class knows real pixels.</summary>
    internal sealed class Target
    {
        public readonly Rectangle Screen; // real pixels
        public readonly double Scale;
        public readonly Rect? Window;
        public Rect Bounds => new Rect(0, 0, Screen.Width / Scale, Screen.Height / Scale);

        private Target(Rectangle screen, double scale, Rectangle? window)
        {
            Screen = screen;
            Scale = scale;
            if (window is Rectangle w)
            {
                var visible = Rectangle.Intersect(w, screen);
                if (visible.Width > 50 && visible.Height > 50)
                    Window = Whole(new Rect((visible.X - screen.X) / scale, (visible.Y - screen.Y) / scale, visible.Width / scale, visible.Height / scale));
            }
        }

        private static Rect Whole(Rect r)
        {
            double x = Math.Floor(r.X), y = Math.Floor(r.Y);
            return new Rect(x, y, Math.Floor(r.MaxX) - x, Math.Floor(r.MaxY) - y);
        }

        /// <summary>The front window's screen, or the one with the pointer when the desktop is in front.</summary>
        public static Target Current()
        {
            var window = Native.GetForegroundWindow();
            Rectangle? frame = null;
            if (window != IntPtr.Zero)
            {
                var name = Native.ClassOf(window);
                if (name != "Progman" && name != "WorkerW" && name != "Shell_TrayWnd")
                {
                    // The visible frame, without the invisible resize borders that GetWindowRect includes.
                    if (Native.DwmGetWindowAttribute(window, 9, out var rect, Marshal.SizeOf<Native.RECT>()) != 0) Native.GetWindowRect(window, out rect);
                    var r = rect.ToRectangle();
                    if (r.Width > 50 && r.Height > 50) frame = r;
                }
            }
            var point = frame is Rectangle f ? new Point(f.X + f.Width / 2, f.Y + f.Height / 2) : Cursor.Position;
            var scale = 1.0;
            var monitor = Native.MonitorFromPoint(new Native.POINT { X = point.X, Y = point.Y }, 2);
            if (Native.GetDpiForMonitor(monitor, 0, out var dpi, out _) == 0) scale = dpi / 96.0;
            return new Target(System.Windows.Forms.Screen.FromPoint(point).Bounds, scale, frame);
        }

        public Point ToScreen(Pt p) => new Point(Screen.X + (int)Math.Round(p.X * Scale), Screen.Y + (int)Math.Round(p.Y * Scale));

        /// <summary>A grey picture of the area, one byte per unit.</summary>
        public byte[] Capture(Rect area, out int width, out int height)
        {
            var from = ToScreen(new Pt(area.X, area.Y));
            var real = new Size((int)Math.Round(area.W * Scale), (int)Math.Round(area.H * Scale));
            width = (int)area.W;
            height = (int)area.H;
            using (var picture = new Bitmap(real.Width, real.Height, PixelFormat.Format32bppRgb))
            {
                using (var g = Graphics.FromImage(picture)) g.CopyFromScreen(from, Point.Empty, real);
                if (real.Width == width && real.Height == height) return Grey(picture);
                using (var small = new Bitmap(width, height, PixelFormat.Format32bppRgb))
                {
                    using (var g = Graphics.FromImage(small))
                    using (var edges = new ImageAttributes())
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        edges.SetWrapMode(WrapMode.TileFlipXY);
                        g.DrawImage(picture, new Rectangle(0, 0, width, height), 0, 0, real.Width, real.Height, GraphicsUnit.Pixel, edges);
                    }
                    return Grey(small);
                }
            }
        }

        private static byte[] Grey(Bitmap picture)
        {
            int w = picture.Width, h = picture.Height;
            var data = picture.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            var pixels = new byte[data.Stride * h];
            Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            picture.UnlockBits(data);
            var grey = new byte[w * h];
            for (var y = 0; y < h; y++)
                for (var x = 0; x < w; x++)
                {
                    var i = y * data.Stride + x * 4; // blue, green, red
                    grey[y * w + x] = (byte)((pixels[i] * 29 + pixels[i + 1] * 150 + pixels[i + 2] * 77) >> 8);
                }
            return grey;
        }
    }
}
