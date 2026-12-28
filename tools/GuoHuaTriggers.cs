// Windows-only pressure reader for one GUO HUA PS3 GamePad.
// Read-only shared HID handle. Only L2 and R2 leave this process, via stdout.
// See SDL_hidapi_ps3.c for the DualShock 3 USB input report layout.
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32.SafeHandles;

internal static class GuoHuaTriggers
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Device { public IntPtr Handle; public uint Type; }

    [DllImport("user32.dll")]
    private static extern uint GetRawInputDeviceList([Out] Device[] list, ref uint count, uint size);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern uint GetRawInputDeviceInfo(IntPtr device, uint command, StringBuilder name, ref uint size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    private static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security,
                                                    uint mode, uint flags, IntPtr template);
    [DllImport("hid.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern bool HidD_GetManufacturerString(SafeFileHandle handle, StringBuilder name, int bytes);
    [DllImport("hid.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern bool HidD_GetProductString(SafeFileHandle handle, StringBuilder name, int bytes);
    [DllImport("kernel32.dll")]
    private static extern bool ReadFile(SafeFileHandle handle, [Out] byte[] buffer, int length, out int read, IntPtr overlap);

    private static SafeFileHandle FindPad()
    {
        uint count = 0;
        uint size = (uint)Marshal.SizeOf(typeof(Device));
        if (GetRawInputDeviceList(null, ref count, size) != 0) return null;
        var list = new Device[count];
        if (GetRawInputDeviceList(list, ref count, size) == uint.MaxValue) return null;
        foreach (var device in list)
        {
            if (device.Type != 2) continue; // HID
            var name = new StringBuilder(512);
            uint capacity = (uint)name.Capacity;
            if (GetRawInputDeviceInfo(device.Handle, 0x20000007, name, ref capacity) == uint.MaxValue) continue;
            string path = name.ToString();
            if (path.IndexOf("vid_054c&pid_0268", StringComparison.OrdinalIgnoreCase) < 0) continue;
            var pad = CreateFile(path, 0x80000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
            if (!pad.IsInvalid && HidD_GetManufacturerString(pad, name, 512) && name.ToString() == "GUO HUA"
                && HidD_GetProductString(pad, name, 512) && name.ToString() == "PS3 GamePad") return pad;
            pad.Dispose();
        }
        return null;
    }

    public static int Main(string[] args)
    {
        try
        {
            // Ensure even a stalled USB read ends when the game closes.
            var game = Process.GetProcessById(int.Parse(args[0]));
            var watch = new Thread(() => { game.WaitForExit(); Environment.Exit(0); });
            watch.IsBackground = true;
            watch.Start();
            using (var pad = FindPad())
            using (var output = Console.OpenStandardOutput())
            {
                if (pad == null) return 1;
                byte[] report = new byte[49], pedals = new byte[2];
                int n;
                var elapsed = Stopwatch.StartNew();
                while (ReadFile(pad, report, report.Length, out n, IntPtr.Zero))
                {
                    if (n != 49 || report[0] != 1) return 2;
                    if (pedals[0] == report[18] && pedals[1] == report[19] && elapsed.ElapsedMilliseconds < 25) continue;
                    pedals[0] = report[18];
                    pedals[1] = report[19];
                    output.Write(pedals, 0, 2);
                    elapsed.Restart();
                }
            }
        }
        catch (Exception) { return 3; } // Fall back to the normal SDL bindings.
        return 0;
    }
}
