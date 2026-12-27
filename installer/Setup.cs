using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Setup
{
    [STAThread]
    static int Main()
    {
        try
        {
            string root = AppDomain.CurrentDomain.BaseDirectory;
            string script = Path.Combine(root, "Setup.ps1");
            if (!File.Exists(script) || !Directory.Exists(Path.Combine(root, "payload")))
                throw new InvalidOperationException("请先完整解压 ZIP 文件，再运行安装程序。");
            var info = new ProcessStartInfo {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"",
                WorkingDirectory = root,
                CreateNoWindow = true,
                UseShellExecute = false,
                RedirectStandardError = true
            };
            using (var child = Process.Start(info))
            {
                string error = child.StandardError.ReadToEnd();
                child.WaitForExit();
                if (child.ExitCode != 0)
                    throw new InvalidOperationException(String.IsNullOrWhiteSpace(error)
                        ? "无法运行安装脚本。请检查 Windows PowerShell 5.1 和系统策略。" : error);
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "桌面布局安装", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
