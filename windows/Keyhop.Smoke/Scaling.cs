using System;
using System.Runtime.InteropServices;

/// <summary>Changes the main screen's scaling the way the Settings app does. Windows has no documented call for it, so this is
/// only for tests.</summary>
internal static class Scaling
{
    [DllImport("user32.dll")] private static extern int GetDisplayConfigBufferSizes(int flags, out int paths, out int modes);
    [DllImport("user32.dll")] private static extern int QueryDisplayConfig(int flags, ref int paths, byte[] path, ref int modes, byte[] mode, IntPtr topology);
    [DllImport("user32.dll")] private static extern int DisplayConfigSetDeviceInfo(byte[] packet);

    public static bool Raise(int steps)
    {
        const int activeOnly = 2, pathSize = 72, modeSize = 64;
        GetDisplayConfigBufferSizes(activeOnly, out var paths, out var modes);
        byte[] path = new byte[paths * pathSize], mode = new byte[modes * modeSize];
        var result = QueryDisplayConfig(activeOnly, ref paths, path, ref modes, mode, IntPtr.Zero);
        if (result != 0 || paths == 0) { Console.WriteLine("Could not list the screens: " + result); return false; }
        var packet = new byte[24];
        BitConverter.GetBytes(-4).CopyTo(packet, 0); // set scaling
        BitConverter.GetBytes(packet.Length).CopyTo(packet, 4);
        Array.Copy(path, 0, packet, 8, 12); // the adapter and the screen on it
        BitConverter.GetBytes(steps).CopyTo(packet, 20);
        result = DisplayConfigSetDeviceInfo(packet);
        Console.WriteLine(result == 0 ? "Scaling raised by " + steps + " steps" : "Could not change the scaling: " + result);
        return result == 0;
    }
}
