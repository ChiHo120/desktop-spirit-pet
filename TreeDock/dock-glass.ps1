# Gives the top and left docks the same light frosted look as the Windows taskbar.
$ErrorActionPreference = 'Stop'
if (-not ('DockGlass' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class DockGlass {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WINCOMPATTRDATA data);
    public struct WINCOMPATTRDATA {
        public int Attribute;
        public IntPtr Data;
        public int SizeOfData;
    }
    public struct ACCENTPOLICY {
        public int AccentState;
        public int AccentFlags;
        public int GradientColor;
        public int AnimationId;
    }
    public static int Apply(string expectedPath) {
        int count = 0;
        EnumWindows((h, l) => {
            var name = new StringBuilder(256);
            GetClassName(h, name, name.Capacity);
            if (name.ToString() != "RainmeterMeterWindow") return true;
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            try {
                var process = System.Diagnostics.Process.GetProcessById((int)pid);
                if (!process.ProcessName.Equals("Rainmeter", StringComparison.OrdinalIgnoreCase)) return true;
                string path = "";
                try { path = process.MainModule.FileName ?? ""; } catch { }
                if (!String.Equals(path, expectedPath, StringComparison.OrdinalIgnoreCase)) return true;
            } catch { return true; }
            var accent = new ACCENTPOLICY();
            accent.AccentState = 4;
            accent.AccentFlags = 2;
            accent.GradientColor = unchecked((int)0x99F4F1EE);
            int size = Marshal.SizeOf(typeof(ACCENTPOLICY));
            IntPtr ptr = Marshal.AllocHGlobal(size);
            try {
                Marshal.StructureToPtr(accent, ptr, false);
                var data = new WINCOMPATTRDATA();
                data.Attribute = 19;
                data.Data = ptr;
                data.SizeOfData = size;
                SetWindowCompositionAttribute(h, ref data);
                count++;
            } finally {
                Marshal.FreeHGlobal(ptr);
            }
            return true;
        }, IntPtr.Zero);
        return count;
    }
}
"@
}
$applied = [DockGlass]::Apply((Join-Path $PSScriptRoot 'Rainmeter\Rainmeter.exe'))
Write-Output "glass=$applied"
