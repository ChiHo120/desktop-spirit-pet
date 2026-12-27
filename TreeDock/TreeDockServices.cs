// TreeDock work-area reservation and initial window placement for this desktop.
// Build with the .NET Framework 4.x C# compiler, /target:winexe /platform:x64.
// With no arguments this process hosts both functions. --self-test is read-only.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

internal static class TreeDockServices
{
    private const string WorkName = @"Local\TreeDockWorkArea";
    private const string PlaceName = @"Local\TreeDockPlace";
    private const string StartupGate = @"Local\TreeDockServicesStartup";
    private const uint Foreground = 0x0003, ObjectShow = 0x8002;
    private const uint SetWorkArea = 0x2f, GetWorkArea = 0x30;
    private const uint TimerMessage = 0x0113, AreaInterval = 8000, PlaceInterval = 40;
    private const uint KeepSizeOrderFocus = 0x0015;
    private const int Style = -16, Child = 0x40000000;
    private const int DockLeft = 34, DockTop = 32, MinTaskbar = 20, FallbackTaskbar = 32;

    [StructLayout(LayoutKind.Sequential)]
    private struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left, Top, Right, Bottom;
        public Rect(int left, int top, int right, int bottom)
        {
            Left = left; Top = top; Right = right; Bottom = bottom;
        }
        public int Width { get { return Right - Left; } }
        public int Height { get { return Bottom - Top; } }
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo
    {
        public int Size;
        public Rect Bounds, Work;
        public uint Flags;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct Message
    {
        public IntPtr Window;
        public uint Id;
        public UIntPtr WParam;
        public IntPtr LParam;
        public uint Time;
        public Point Position;
        public uint Private;
    }
    private delegate void WinEventCallback(IntPtr hook, uint eventType, IntPtr window,
        int objectId, int childId, uint thread, uint time);

    [DllImport("user32.dll")] private static extern IntPtr GetThreadDpiAwarenessContext();
    [DllImport("user32.dll")] private static extern int GetAwarenessFromDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] private static extern IntPtr MonitorFromPoint(Point point, uint fallback);
    [DllImport("user32.dll")] private static extern IntPtr MonitorFromWindow(IntPtr window, uint fallback);
    [DllImport("user32.dll", ExactSpelling=true)] private static extern bool GetMonitorInfoW(IntPtr monitor, ref MonitorInfo info);
    [DllImport("user32.dll", ExactSpelling=true)] private static extern bool SystemParametersInfoW(uint action, uint param, ref Rect rect, uint flags);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll", ExactSpelling=true)] private static extern int GetWindowLongW(IntPtr window, int index);
    [DllImport("user32.dll")] private static extern bool IsWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsZoomed(IntPtr window);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)] private static extern int GetClassNameW(IntPtr window, StringBuilder name, int capacity);
    [DllImport("user32.dll")] private static extern IntPtr SetWinEventHook(uint first, uint last, IntPtr module, WinEventCallback callback, uint process, uint thread, uint flags);
    [DllImport("user32.dll")] private static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("user32.dll")] private static extern UIntPtr SetTimer(IntPtr window, UIntPtr id, uint interval, IntPtr callback);
    [DllImport("user32.dll")] private static extern bool KillTimer(IntPtr window, UIntPtr id);
    [DllImport("user32.dll", ExactSpelling=true)] private static extern int GetMessageW(out Message msg, IntPtr window, uint first, uint last);
    [DllImport("user32.dll")] private static extern bool TranslateMessage(ref Message msg);
    [DllImport("user32.dll", ExactSpelling=true)] private static extern IntPtr DispatchMessageW(ref Message msg);

    private static readonly HashSet<string> Excluded = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd",
        "RainmeterMeterWindow", "NotifyIconOverflowWindow", "TopLevelWindowForOverflowXamlIsland"
    };
    // All callbacks run on the installing thread (WINEVENT_OUTOFCONTEXT).
    private static readonly WinEventCallback Callback = OnWindowEvent;
    private static readonly HashSet<IntPtr> Seen = new HashSet<IntPtr>();
    private static readonly HashSet<IntPtr> Pending = new HashSet<IntPtr>();
    private static readonly List<IntPtr> Queue = new List<IntPtr>();
    private static int acceptedSinceCleanup;
    private static UIntPtr areaTimer, placeTimer;
    private static IntPtr foregroundHook, showHook;

    private static bool ReadScreen(IntPtr monitor, out MonitorInfo info)
    {
        info = new MonitorInfo();
        info.Size = Marshal.SizeOf(typeof(MonitorInfo));
        return monitor != IntPtr.Zero && GetMonitorInfoW(monitor, ref info)
            && info.Bounds.Width > 0 && info.Bounds.Height > 0;
    }

    private static bool ReadPrimary(out MonitorInfo info)
    {
        return ReadScreen(MonitorFromPoint(new Point(), 1), out info);
    }

    private static Rect SafeArea(Rect bounds, Rect work)
    {
        int taskbar = bounds.Bottom - work.Bottom;
        if (taskbar < MinTaskbar) taskbar = FallbackTaskbar;
        return new Rect(bounds.Left + DockLeft, bounds.Top + DockTop,
            bounds.Right, bounds.Bottom - taskbar);
    }

    private static bool NeedsInset(Rect current, Rect desired)
    {
        return current.Left < desired.Left - 4 || current.Top < desired.Top - 4;
    }

    private static void EnsureWorkArea()
    {
        MonitorInfo primary;
        Rect current = new Rect();
        if (!ReadPrimary(out primary) || !SystemParametersInfoW(GetWorkArea, 0, ref current, 0)) return;
        Rect desired = SafeArea(primary.Bounds, primary.Work);
        // Retain the existing tolerance and avoid persistent settings and WM_SETTINGCHANGE.
        if (NeedsInset(current, desired)) SystemParametersInfoW(SetWorkArea, 0, ref desired, 0);
    }

    private static bool EligibleSize(Rect window, Rect monitor)
    {
        return window.Width >= 120 && window.Height >= 80 &&
            window.Width < monitor.Width * 0.80 && window.Height < monitor.Height * 0.80;
    }

    private static bool TryPosition(Rect window, Rect safe, out int x, out int y)
    {
        x = window.Left; y = window.Top;
        if (y >= safe.Top && x >= safe.Left && y <= safe.Bottom - 28) return false;
        x = Math.Max(safe.Left, x);
        y = Math.Max(safe.Top, y);
        if (y + window.Height > safe.Bottom) y = Math.Max(safe.Top, safe.Bottom - window.Height);
        if (x + window.Width > safe.Right) x = Math.Max(safe.Left, safe.Right - window.Width);
        return x != window.Left || y != window.Top;
    }

    private static void PlaceFirstTime(IntPtr window)
    {
        if (Seen.Contains(window) || !IsWindowVisible(window) || IsIconic(window) || IsZoomed(window)) return;
        if ((GetWindowLongW(window, Style) & Child) != 0) return;
        var name = new StringBuilder(256);
        if (GetClassNameW(window, name, name.Capacity) == 0 || Excluded.Contains(name.ToString())) return;
        Rect rect;
        MonitorInfo primary, monitor;
        if (!GetWindowRect(window, out rect) || !ReadPrimary(out primary)) return;
        if (!ReadScreen(MonitorFromWindow(window, 2), out monitor)) monitor = primary;
        if (!EligibleSize(rect, monitor.Bounds)) return;
        Seen.Add(window);
        // Forget stale HWNDs without introducing an extra system-wide event hook.
        if (++acceptedSinceCleanup >= 128)
        {
            acceptedSinceCleanup = 0;
            Seen.RemoveWhere(IsGone);
        }
        int x, y;
        if (TryPosition(rect, SafeArea(primary.Bounds, primary.Work), out x, out y))
            SetWindowPos(window, IntPtr.Zero, x, y, rect.Width, rect.Height, KeepSizeOrderFocus);
    }

    private static bool IsGone(IntPtr window) { return !IsWindow(window); }

    private static void OnWindowEvent(IntPtr hook, uint type, IntPtr window, int objectId,
        int childId, uint thread, uint time)
    {
        if (window == IntPtr.Zero || (type == ObjectShow && (objectId != 0 || childId != 0))) return;
        if (Seen.Contains(window) || !Pending.Add(window)) return;
        Queue.Add(window);
        // Preserve the 40 ms batching window without waking 25 times/sec on an idle desktop.
        if (placeTimer == UIntPtr.Zero)
        {
            placeTimer = SetTimer(IntPtr.Zero, UIntPtr.Zero, PlaceInterval, IntPtr.Zero);
            if (placeTimer == UIntPtr.Zero) FlushQueue();
        }
    }

    private static void FlushQueue()
    {
        if (placeTimer != UIntPtr.Zero) KillTimer(IntPtr.Zero, placeTimer);
        placeTimer = UIntPtr.Zero;
        IntPtr[] batch = Queue.ToArray();
        Queue.Clear();
        Pending.Clear();
        foreach (IntPtr window in batch) PlaceFirstTime(window);
    }

    private static bool Acquire(Mutex mutex, int timeout)
    {
        try { return mutex.WaitOne(timeout); }
        catch (AbandonedMutexException) { return true; }
    }

    private static int Run()
    {
        // As with the old work-area helper, use logical pixels. The placement helper's
        // original DPI-unaware branch also uses scale 1. No DPI-virtualized and physical
        // coordinates are mixed, and this process never alters another thread's context.
        if (GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext()) != 0)
        {
            if (SetThreadDpiAwarenessContext(new IntPtr(-1)) == IntPtr.Zero ||
                GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext()) != 0) return 3;
        }
        using (var work = new Mutex(false, WorkName))
        using (var place = new Mutex(false, PlaceName))
        {
            bool ownsWork = false, ownsPlace = false;
            try
            {
                // Top and Left can refresh simultaneously. Acquire the original independent
                // mutexes together so that two refreshes cannot split the two jobs.
                using (var gate = new Mutex(false, StartupGate))
                {
                    if (!Acquire(gate, 3000)) return 4;
                    try
                    {
                        ownsWork = Acquire(work, 0);
                        ownsPlace = Acquire(place, 0);
                    }
                    finally { gate.ReleaseMutex(); }
                }
                if (!ownsWork && !ownsPlace) return 0;
                if (ownsWork)
                {
                    areaTimer = SetTimer(IntPtr.Zero, UIntPtr.Zero, AreaInterval, IntPtr.Zero);
                    if (areaTimer == UIntPtr.Zero) return 5;
                    EnsureWorkArea();
                }
                if (ownsPlace)
                {
                    // No sweep of existing windows, only new foreground/show notifications.
                    foregroundHook = SetWinEventHook(Foreground, Foreground, IntPtr.Zero, Callback, 0, 0, 0);
                    showHook = SetWinEventHook(ObjectShow, ObjectShow, IntPtr.Zero, Callback, 0, 0, 0);
                    if (foregroundHook == IntPtr.Zero || showHook == IntPtr.Zero) return 6;
                }
                Message msg;
                int result;
                while ((result = GetMessageW(out msg, IntPtr.Zero, 0, 0)) > 0)
                {
                    if (msg.Id == TimerMessage && msg.Window == IntPtr.Zero)
                    {
                        if (areaTimer != UIntPtr.Zero && msg.WParam == areaTimer) { EnsureWorkArea(); continue; }
                        if (placeTimer != UIntPtr.Zero && msg.WParam == placeTimer) { FlushQueue(); continue; }
                    }
                    TranslateMessage(ref msg);
                    DispatchMessageW(ref msg);
                }
                return result == 0 ? 0 : 7;
            }
            finally
            {
                if (showHook != IntPtr.Zero) UnhookWinEvent(showHook);
                if (foregroundHook != IntPtr.Zero) UnhookWinEvent(foregroundHook);
                if (placeTimer != UIntPtr.Zero) KillTimer(IntPtr.Zero, placeTimer);
                if (areaTimer != UIntPtr.Zero) KillTimer(IntPtr.Zero, areaTimer);
                if (ownsPlace) place.ReleaseMutex();
                if (ownsWork) work.ReleaseMutex();
            }
        }
    }

    private static int SelfTest()
    {
        // Pure geometry and class filtering only. No hooks, timers, mutexes or desktop access.
        var screen = new Rect(0, 0, 1920, 1080);
        var safe = SafeArea(screen, new Rect(0, 0, 1920, 1040));
        if (safe.Left != 34 || safe.Top != 32 || safe.Right != 1920 || safe.Bottom != 1040) return 11;
        if (SafeArea(screen, screen).Bottom != 1048) return 12;
        if (NeedsInset(new Rect(30, 28, 1920, 1040), safe)) return 13;
        if (!NeedsInset(new Rect(29, 32, 1920, 1040), safe) ||
            !NeedsInset(new Rect(34, 27, 1920, 1040), safe)) return 14;
        if (!EligibleSize(new Rect(0, 0, 120, 80), screen) ||
            EligibleSize(new Rect(0, 0, 119, 80), screen) ||
            EligibleSize(new Rect(0, 0, 120, 79), screen)) return 15;
        if (EligibleSize(screen, screen) || EligibleSize(new Rect(0, 0, 1536, 200), screen) ||
            EligibleSize(new Rect(0, 0, 300, 864), screen)) return 16;
        int x, y;
        if (!TryPosition(new Rect(-8, 10, 492, 310), safe, out x, out y) || x != 34 || y != 32) return 17;
        if (!TryPosition(new Rect(1650, 1013, 2150, 1313), safe, out x, out y) || x != 1420 || y != 740) return 18;
        if (TryPosition(new Rect(34, 32, 534, 332), safe, out x, out y) ||
            TryPosition(new Rect(1750, 1012, 2250, 1312), safe, out x, out y)) return 19;
        if (Excluded.Count != 7 || !Excluded.Contains("RainmeterMeterWindow") ||
            !Excluded.Contains("shell_traywnd") || Excluded.Contains("Notepad")) return 20;
        return 0;
    }

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            if (args.Length == 1 && args[0] == "--self-test") return SelfTest();
            if (args.Length != 0) return 2;
            return Run();
        }
        catch (Exception) { return 1; }
    }
}
