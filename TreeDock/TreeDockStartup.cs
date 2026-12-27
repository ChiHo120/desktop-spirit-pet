using System;
using System.Diagnostics;
using System.IO;

// Windows GUI entry point for the five local desktop-layout startup actions.
// No caller-supplied string is passed to the PowerShell command line.
internal static class TreeDockStartup
{
    private static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;
    private static readonly string[] Scripts =
    {
        "启动桌面布局.ps1",
        "qq-nowplaying.ps1",
        "dock-glass.ps1",
        "dock-workarea.ps1",
        "dock-place.ps1"
    };

    private static int Main(string[] args)
    {
        try
        {
            if (args.Length != 2 || args[0] != "-File") return 2;
            string requested = args[1].Replace('/', '\\');
            foreach (string name in Scripts)
            {
                string path = Path.Combine(Root, name);
                if (!String.Equals(path, requested, StringComparison.OrdinalIgnoreCase)) continue;
                if (!File.Exists(path) || (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) return 3;

                string sta = name == "dock-place.ps1" ? " -STA" : "";
                var start = new ProcessStartInfo
                {
                    FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                    WorkingDirectory = Root,
                    Arguments = "-NoProfile -NonInteractive" + sta + " -WindowStyle Hidden -ExecutionPolicy Bypass -File \"" + path + "\"",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden
                };
                using (Process child = Process.Start(start)) return child == null ? 4 : 0;
            }
            return 2;
        }
        catch (Exception) { return 5; }
    }
}
