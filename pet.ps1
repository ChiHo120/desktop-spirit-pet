# 桌面小灵宠：浮在 Windows 桌面上，显示这台电脑的实时传感器。
param(
    [switch]$SelfTest,
    [switch]$Shot,
    [switch]$QuotaSelfTest,
    [switch]$AiTasksSelfTest,
    [switch]$ImSelfTest
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -Global -ErrorAction Stop
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$lib = Join-Path $root 'sensors.ps1'
. $lib

$quotaSettingsLib = Join-Path $root 'quota-settings.ps1'
$quotaWorkerLib = Join-Path $root 'quota-worker.ps1'
$aiTasksLib = Join-Path $root 'ai-tasks.ps1'
. $aiTasksLib
$imLib = Join-Path $root 'im-messages.ps1'
if ($ImSelfTest) { . $imLib }

if ($QuotaSelfTest) {
    . $quotaWorkerLib
    $quotaSettings = Get-SpiritQuotaSettings (Join-Path $env:LOCALAPPDATA '桌面小灵宠')
    $codexResult = Read-SpiritQuota -Provider Codex -Settings $quotaSettings
    $tokenResult = Read-SpiritQuota -Provider Token -Settings $quotaSettings
    Write-Output ('CODEX {0} {1}' -f $codexResult.State, $codexResult.Text)
    Write-Output ('  {0}' -f $codexResult.Detail)
    Write-Output ('TOKEN_API {0} {1}' -f $tokenResult.State, $tokenResult.Text)
    Write-Output ('  {0}' -f $tokenResult.Detail)
    return
}

if ($AiTasksSelfTest) {
    $aiNowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $aiTasks = @(Get-SpiritAiTasks)
    if ($aiTasks.Count -eq 0) { Write-Output 'AI none' }
    foreach ($aiTask in $aiTasks) {
        $aiElapsed = '--'
        if ($null -ne $aiTask.StartedUnix) {
            $aiElapsed = Format-SpiritAiElapsed ([long]($aiNowUnix - [long]$aiTask.StartedUnix))
        }
        Write-Output ('AI {0} | {1} | {2} | {3} | {4}' -f $aiTask.Agent, $aiTask.Title, $aiTask.Project, $aiTask.Step, $aiElapsed)
    }
    return
}

if ($ImSelfTest) {
    $imUnread = Get-SpiritImUnread
    Write-Output ('IM WeChat available={0} total={1}' -f $imUnread.WeChat.Available, $imUnread.WeChat.Total)
    Write-Output ('IM Feishu available={0} total={1}' -f $imUnread.Feishu.Available, $imUnread.Feishu.Total)
    try {
        $imPopups = @(Get-SpiritFeishuPopups)
        Write-Output ('IM FeishuPopups visible={0}' -f $imPopups.Count)
    } catch {
        Write-Output 'IM FeishuPopups visible=?'
    }
    foreach ($imApp in @('WeChat', 'Feishu')) {
        foreach ($imItem in $imUnread.$imApp.Items) {
            Write-Output ('IM {0} | {1} | {2} | {3} | {4} | {5}' -f $imItem.App, $imItem.Chat, $imItem.Sender, $imItem.Preview, $imItem.Time, $imItem.Unread)
        }
    }
    return
}

if ($SelfTest) {
    $snap = Get-SpiritSnapshot
    $gpu = $null
    try { $gpu = Get-GpuBusyPercent } catch { $gpu = $_.Exception.Message }
    Write-Output ('CPU={0}% {1}MHz' -f $snap.Cpu, $snap.CpuMhz)
    Write-Output ('RAM={0}/{1}GB {2}%' -f $snap.RamUsedGB, $snap.RamTotalGB, $snap.RamPct)
    Write-Output ('TEMP={0}C ZONE={1} PASSIVE={2}' -f $snap.TempC, $snap.TempZone, $snap.Passive)
    Write-Output ('DISK_BUSY={0} READ={1} WRITE={2}' -f $snap.DiskBusy, $snap.DiskRead, $snap.DiskWrite)
    foreach ($disk in $snap.Disks) {
        Write-Output ('DRIVE {0} {1}% free {2}GB' -f $disk.Name, $disk.UsedPct, $disk.FreeGB)
    }
    Write-Output ('DISK_TOTAL={0}% {1}/{2}GB' -f $snap.DiskUsedPct, $snap.DiskUsedGB, $snap.DiskTotalGB)
    Write-Output ('NET {0} wifi={1} vpn={2}' -f $snap.NetName, $snap.IpAddress, $snap.VpnOn)
    foreach ($vpnRow in @($snap.VpnRows)) {
        Write-Output ('VPNROW {0} {1} {2} {3}' -f $vpnRow.Label, $vpnRow.Kind, $vpnRow.Place, $vpnRow.Ip)
    }
    Write-Output ('BATTERY has={0} pct={1} ac={2} charging={3}' -f $snap.HasBattery, $snap.BatteryPct, $snap.OnAc, $snap.Charging)
    Write-Output ('GPU={0}' -f $gpu)
    Write-Output ('MACHINE={0} | {1} | {2}' -f $snap.MachineLine, $snap.CpuName, $snap.GpuName)
    return
}

if (-not ('SpiritNative.Dpi' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace SpiritNative {
    public static class Dpi {
        [DllImport("user32.dll")]
        public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
        [DllImport("user32.dll")]
        public static extern uint GetDpiForWindow(IntPtr hwnd);
        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SetWindowPos(IntPtr hwnd, IntPtr insertAfter, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")]
        public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")]
        public static extern IntPtr GetWindowLongPtr(IntPtr hwnd, int index);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")]
        public static extern IntPtr SetWindowLongPtr(IntPtr hwnd, int index, IntPtr newLong);
        [DllImport("user32.dll")]
        public static extern bool GetCursorPos(out POINT pt);
        public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
        public struct POINT { public int X; public int Y; }
    }
}
'@
}
try { [void][SpiritNative.Dpi]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch {}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

$createdNew = $false
$created = New-Object System.Threading.Mutex($false, 'Local\DesktopSpiritPet.Ultra9', [ref]$createdNew)
$gotMutex = $false
try {
    $gotMutex = $created.WaitOne(0, $false)
} catch [System.Threading.AbandonedMutexException] {
    $gotMutex = $true
} catch {
    $gotMutex = $false
}
if (-not $gotMutex) { return }

$stateDir = Join-Path $env:LOCALAPPDATA '桌面小灵宠'
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir | Out-Null }
$statePath = Join-Path $stateDir 'window.json'
$logPath = Join-Path $stateDir 'log.txt'
$startupLink = Join-Path ([Environment]::GetFolderPath('Startup')) '桌面小灵宠.lnk'
function Test-SpiritLayoutStartup {
    $linkPath = Join-Path ([Environment]::GetFolderPath('Startup')) '桌面布局.lnk'
    if (-not (Test-Path -LiteralPath $linkPath)) { return $false }
    try {
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($linkPath)
        if ($shortcut.Arguments -notmatch '-File\s+"([^"]+\\启动桌面布局\.ps1)"') { return $false }
        $launcher = $Matches[1]
        if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { return $false }
        $config = Join-Path (Split-Path -Parent $launcher) 'install.json'
        $layout = Get-Content -LiteralPath $config -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        return ($layout.Pet -eq $root)
    } catch { return $false }
}
$usesLayoutStartup = Test-SpiritLayoutStartup

function Write-PetLog {
    param([string]$Message)
    $line = '{0:HH:mm:ss} {1}' -f (Get-Date), $Message
    Add-Content -Path $logPath -Value $line -Encoding UTF8
}

$sync = [hashtable]::Synchronized(@{
    Stop = $false
    Ready = $false
    Gpu = $null
    GpuKnown = $false
    CodexQuota = @{ State = 'loading'; Text = '读取中'; Detail = '正在读取 Codex 会员额度'; UpdatedAt = $null }
    TokenQuota = @{ State = 'disabled'; Text = '未连接'; Detail = '右键 → 设置额度连接'; RemainingPercent = $null; UpdatedAt = $null }
    QuotaRefreshRequested = $false
    QuotaReady = $false
    AiTasks = @()
    AiTasksReady = $false
    AiTasksError = ''
    ImUnread = $null
    ImEnabled = $false
    ImReady = $false
    ImError = ''
    ImHistory = $null
})

$fast = [powershell]::Create()
$fastRs = [runspacefactory]::CreateRunspace()
$fastRs.Open()
$fast.Runspace = $fastRs
[void]$fast.AddScript({
    param($sync, $lib)
    . $lib
    while (-not $sync.Stop) {
        try {
            $snap = Get-SpiritSnapshot
            foreach ($key in @($snap.Keys)) { $sync[$key] = $snap[$key] }
            $sync.Ready = $true
            $sync.FastError = ''
        } catch {
            $sync.FastError = $_.Exception.Message
        }
    }
}).AddArgument($sync).AddArgument($lib)
$fastHandle = $fast.BeginInvoke()

$gpuPs = [powershell]::Create()
$gpuRs = [runspacefactory]::CreateRunspace()
$gpuRs.Open()
$gpuPs.Runspace = $gpuRs
[void]$gpuPs.AddScript({
    param($sync, $lib)
    . $lib
    try {
    while (-not $sync.Stop) {
        try {
            $sync.Gpu = Get-GpuBusyPercent
            $sync.GpuKnown = $true
            $sync.GpuError = ''
        } catch {
            $sync.GpuError = $_.Exception.Message
        }
        $waited = 0
        while (-not $sync.Stop -and $waited -lt 30) {
            Start-Sleep -Milliseconds 100
            $waited++
        }
    }
    } finally { Close-SpiritGpuSampler }

}).AddArgument($sync).AddArgument($lib)
$gpuHandle = $gpuPs.BeginInvoke()

$quotaPs = [powershell]::Create()
$quotaRs = [runspacefactory]::CreateRunspace()
$quotaRs.Open()
$quotaPs.Runspace = $quotaRs
[void]$quotaPs.AddScript({
    param($sync, $stateDir, $workerLib)
    $ErrorActionPreference = 'Stop'
    try {
        . $workerLib
        Invoke-SpiritQuotaPolling -Sync $sync -StateDir $stateDir
    } catch {
        $failure = @{ State = 'error'; Text = '暂不可用'; Detail = '额度模块启动失败，请重启小灵宠'; RemainingPercent = $null; UpdatedAt = $null }
        $sync.CodexQuota = $failure
        $sync.TokenQuota = $failure
        $sync.QuotaReady = $true
    }
}).AddArgument($sync).AddArgument($stateDir).AddArgument($quotaWorkerLib)
$quotaHandle = $quotaPs.BeginInvoke()

$aiPs = [powershell]::Create()
$aiRs = [runspacefactory]::CreateRunspace()
$aiRs.Open()
$aiPs.Runspace = $aiRs
[void]$aiPs.AddScript({
    param($sync, $lib)
    $ErrorActionPreference = 'Stop'
    try {
        . $lib
        Invoke-SpiritAiTaskPolling -Sync $sync
    } catch {
        $sync.AiTasksError = 'AI 任务模块启动失败，请重启小灵宠'
        $sync.AiTasksReady = $true
    }
}).AddArgument($sync).AddArgument($aiTasksLib)
$aiHandle = $aiPs.BeginInvoke()

function Start-SpiritImIfNeeded {
    if (!$sync.ImEnabled -or $null -ne $script:imPs) { return }
$script:imPs = [powershell]::Create()
$script:imRs = [runspacefactory]::CreateRunspace()
$imRs.Open()
$imPs.Runspace = $imRs
[void]$imPs.AddScript({
    param($sync, $lib)
    $ErrorActionPreference = 'Stop'
    try {
        . $lib
        Invoke-SpiritImPolling -Sync $sync
    } catch {
        $sync.ImError = 'IM 消息模块启动失败，请重启小灵宠'
        $sync.ImReady = $true
    }
}).AddArgument($sync).AddArgument($imLib)
$script:imHandle = $imPs.BeginInvoke()
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="桌面小灵宠"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="False"
        SizeToContent="Width" Height="32"
        ResizeMode="NoResize"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True"
        FontFamily="Microsoft YaHei UI">
    <Window.Resources>
        <LinearGradientBrush x:Key="QuotaHeadChromaBrush" StartPoint="0,0" EndPoint="1.8,0.3" SpreadMethod="Reflect">
            <LinearGradientBrush.RelativeTransform>
                <TranslateTransform X="0" Y="0"/>
            </LinearGradientBrush.RelativeTransform>
            <GradientStop Color="#E11D48" Offset="0"/>
            <GradientStop Color="#8B5CF6" Offset="0.33"/>
            <GradientStop Color="#0284C7" Offset="0.66"/>
            <GradientStop Color="#D97706" Offset="1"/>
        </LinearGradientBrush>
        <LinearGradientBrush x:Key="QuotaCardChromaBrush" StartPoint="0,0" EndPoint="1.8,0.3" SpreadMethod="Reflect">
            <LinearGradientBrush.RelativeTransform>
                <TranslateTransform X="0" Y="0"/>
            </LinearGradientBrush.RelativeTransform>
            <GradientStop Color="#FB7185" Offset="0"/>
            <GradientStop Color="#C084FC" Offset="0.33"/>
            <GradientStop Color="#38BDF8" Offset="0.66"/>
            <GradientStop Color="#FBBF24" Offset="1"/>
        </LinearGradientBrush>
    </Window.Resources>
    <Window.ContextMenu>
        <ContextMenu>
            <MenuItem x:Name="MenuPanel" Header="展开数据"/>
            <MenuItem x:Name="MenuSmaller" Header="缩小"/>
            <MenuItem x:Name="MenuLarger" Header="放大"/>
            <MenuItem x:Name="MenuTopmost" Header="始终在最前" IsCheckable="True" IsChecked="True"/>
            <MenuItem x:Name="MenuStartup" Header="开机自动出现" IsCheckable="True"/>
            <Separator/>
            <MenuItem x:Name="MenuQuotaRefresh" Header="立即刷新额度"/>
            <MenuItem x:Name="MenuQuotaSettings" Header="设置额度连接…"/>
            <MenuItem x:Name="MenuAiTasks" Header="显示 AI 工作" IsCheckable="True"/>
            <MenuItem x:Name="MenuImMessages" Header="显示微信/飞书消息" IsCheckable="True"/>
            <MenuItem x:Name="MenuStripDock" Header="信息条回到右上角"/>
            <Separator/>
            <MenuItem x:Name="MenuExit" Header="让小灵离开"/>
        </ContextMenu>
    </Window.ContextMenu>
    <Border Background="Transparent" Padding="0">
        <Border.LayoutTransform>
            <ScaleTransform x:Name="RootScale" ScaleX="0.72" ScaleY="0.72"/>
        </Border.LayoutTransform>
    <Grid>
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="Card" Grid.Column="1" Visibility="Collapsed" CornerRadius="22" Padding="18,14,14,14" MinWidth="292">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                    <GradientStop Color="#F0161C2B" Offset="0"/>
                    <GradientStop Color="#F01C2638" Offset="1"/>
                </LinearGradientBrush>
            </Border.Background>
            <Border.BorderBrush>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                    <GradientStop Color="#66FFFFFF" Offset="0"/>
                    <GradientStop Color="#2290F0FF" Offset="1"/>
                </LinearGradientBrush>
            </Border.BorderBrush>
            <Border.BorderThickness>1</Border.BorderThickness>
            <Border.Effect>
                <DropShadowEffect BlurRadius="28" ShadowDepth="0" Opacity="0.55" Color="#000000"/>
            </Border.Effect>
            <StackPanel>
                <Grid>
                    <StackPanel>
                        <TextBlock Text="小灵" Foreground="White" FontSize="20" FontWeight="Bold"/>
                        <TextBlock x:Name="MachineText" Text="正在认识这台电脑…" Foreground="#9FB0C8" FontSize="11" Margin="0,2,28,0" TextWrapping="Wrap"/>
                    </StackPanel>
                    <Button x:Name="CloseBtn" Content="×" Width="26" Height="26" HorizontalAlignment="Right" VerticalAlignment="Top"
                            Foreground="#D5DEEA" FontSize="16" Cursor="Hand" Background="Transparent" BorderThickness="0">
                        <Button.Template>
                            <ControlTemplate TargetType="Button">
                                <Border x:Name="bd" Background="Transparent" CornerRadius="13">
                                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <ControlTemplate.Triggers>
                                    <Trigger Property="IsMouseOver" Value="True">
                                        <Setter TargetName="bd" Property="Background" Value="#33FFFFFF"/>
                                    </Trigger>
                                </ControlTemplate.Triggers>
                            </ControlTemplate>
                        </Button.Template>
                    </Button>
                </Grid>
                <TextBlock x:Name="MoodText" Text="刚醒过来" Foreground="#B7F3FF" FontSize="13" Margin="0,8,0,2"/>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="CPU" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="CpuBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#67E8F9"/>
                    </Border>
                    <TextBlock x:Name="CpuVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="内存" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="RamBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#A78BFA"/>
                    </Border>
                    <TextBlock x:Name="RamVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <Grid x:Name="DiskRow" Margin="0,8,0,0" Background="Transparent" Cursor="Hand">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="磁盘" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="DiskBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#FBBF24"/>
                    </Border>
                    <TextBlock x:Name="DiskVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <StackPanel x:Name="DiskHost" Margin="46,4,0,0" Visibility="Collapsed"/>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="温度" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="TempBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#FB7185"/>
                    </Border>
                    <TextBlock x:Name="TempVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <TextBlock x:Name="TempHint" Text="热区读取中" Foreground="#8EA0B8" FontSize="11" Margin="46,3,0,0"/>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="显卡" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="GpuBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#34D399"/>
                    </Border>
                    <TextBlock x:Name="GpuVal" Grid.Column="2" Text="读取中" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <TextBlock x:Name="GpuHint" Text="" Foreground="#8EA0B8" FontSize="11" Margin="46,3,0,0" TextWrapping="Wrap"/>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="网速" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="NetBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#38BDF8"/>
                    </Border>
                    <TextBlock x:Name="NetVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <TextBlock x:Name="NetHint" Text="↓ --    ↑ --" Foreground="#8EA0B8" FontSize="11" Margin="46,3,0,0" HorizontalAlignment="Right"/>
                <Grid Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="Wi-Fi" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <TextBlock x:Name="IpVal" Grid.Column="1" Grid.ColumnSpan="2" Text="读取中" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <StackPanel x:Name="VpnHost" Margin="0,8,0,0" Visibility="Collapsed"/>
                <Grid x:Name="BatteryRow" Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="108"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="电池" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Border Grid.Column="1" Height="8" CornerRadius="4" Background="#22FFFFFF" Margin="0,0,8,0">
                        <Border x:Name="BatBar" Width="0" Height="8" HorizontalAlignment="Left" CornerRadius="4" Background="#4ADE80"/>
                    </Border>
                    <TextBlock x:Name="BatVal" Grid.Column="2" Text="--" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <Border Margin="0,12,0,0" Padding="0,9,0,0" BorderThickness="0,1,0,0" BorderBrush="#22FFFFFF" Width="300" HorizontalAlignment="Left">
                    <StackPanel>
                        <Grid>
                            <TextBlock Text="云端额度" Foreground="#D5DEEA" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <TextBlock Text="Codex 约每 2 分钟更新" Foreground="#7E90A8" FontSize="10" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                        </Grid>
                        <Grid Margin="0,7,0,0">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="92"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="108"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <TextBlock Text="Codex" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12" FontWeight="ExtraBold" VerticalAlignment="Center">
                                    <TextBlock.Foreground>
                                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                            <GradientStop Color="#C4B5FD" Offset="0"/>
                                            <GradientStop Color="#67E8F9" Offset="1"/>
                                        </LinearGradientBrush>
                                    </TextBlock.Foreground>
                                </TextBlock>
                                <Border x:Name="CodexCardWindowBadge" CornerRadius="4" BorderThickness="1" Padding="4,0,4,0" Height="14" Margin="4,0,0,0" VerticalAlignment="Center">
                                    <Border.Background>
                                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                            <LinearGradientBrush.RelativeTransform>
                                                <RotateTransform x:Name="CardWindowFillSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                            </LinearGradientBrush.RelativeTransform>
                                            <GradientStop Color="#F43F5E" Offset="0"/>
                                            <GradientStop Color="#A855F7" Offset="0.34"/>
                                            <GradientStop Color="#06B6D4" Offset="0.68"/>
                                            <GradientStop Color="#F59E0B" Offset="1"/>
                                        </LinearGradientBrush>
                                    </Border.Background>
                                    <Border.BorderBrush>
                                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                            <GradientStop Color="#FEF08A" Offset="0"/>
                                            <GradientStop Color="#FBCFE8" Offset="0.5"/>
                                            <GradientStop Color="#A5F3FC" Offset="1"/>
                                        </LinearGradientBrush>
                                    </Border.BorderBrush>
                                    <TextBlock x:Name="CodexCardWindowText" Text="额度" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="8.2" FontWeight="Black" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                            </StackPanel>
                            <Border Grid.Column="1" Height="6" CornerRadius="3" Background="#22FFFFFF" Margin="0,0,8,0" VerticalAlignment="Center">
                                <Border x:Name="CodexQuotaBar" Width="0" Height="6" HorizontalAlignment="Left" CornerRadius="3" Background="#67E8F9"/>
                            </Border>
                            <TextBlock x:Name="CodexQuotaVal" Grid.Column="2" Text="读取中" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="11" TextTrimming="CharacterEllipsis"/>
                        </Grid>
                        <TextBlock x:Name="CodexQuotaHint" Text="正在读取 Codex 会员额度" Foreground="#8EA0B8" FontSize="10" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                        <StackPanel x:Name="TokenQuotaSection" Visibility="Collapsed" Margin="0,7,0,0">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="92"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="108"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <TextBlock Text="Token" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12" FontWeight="ExtraBold" VerticalAlignment="Center">
                                        <TextBlock.Foreground>
                                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                                <GradientStop Color="#DDD6FE" Offset="0"/>
                                                <GradientStop Color="#5EEAD4" Offset="1"/>
                                            </LinearGradientBrush>
                                        </TextBlock.Foreground>
                                    </TextBlock>
                                    <Border x:Name="TokenCardApiBadge" CornerRadius="4" BorderThickness="1" Padding="4,0,4,0" Height="14" Margin="4,0,0,0" VerticalAlignment="Center">
                                        <Border.Background>
                                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                                <LinearGradientBrush.RelativeTransform>
                                                    <RotateTransform x:Name="CardApiFillSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                                </LinearGradientBrush.RelativeTransform>
                                                <GradientStop Color="#8B5CF6" Offset="0"/>
                                                <GradientStop Color="#06B6D4" Offset="0.34"/>
                                                <GradientStop Color="#10B981" Offset="0.68"/>
                                                <GradientStop Color="#F59E0B" Offset="1"/>
                                            </LinearGradientBrush>
                                        </Border.Background>
                                        <Border.BorderBrush>
                                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                                <GradientStop Color="#DDD6FE" Offset="0"/>
                                                <GradientStop Color="#A5F3FC" Offset="0.5"/>
                                                <GradientStop Color="#FEF08A" Offset="1"/>
                                            </LinearGradientBrush>
                                        </Border.BorderBrush>
                                        <TextBlock Text="API" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="8.2" FontWeight="Black" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Border>
                                </StackPanel>
                                <Border Grid.Column="1" Height="6" CornerRadius="3" Background="#22FFFFFF" Margin="0,0,8,0" VerticalAlignment="Center">
                                    <Border x:Name="TokenQuotaBar" Width="0" Height="6" HorizontalAlignment="Left" CornerRadius="3" Background="#A78BFA"/>
                                </Border>
                                <TextBlock x:Name="TokenQuotaVal" Grid.Column="2" Text="未连接" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="11" TextTrimming="CharacterEllipsis"/>
                            </Grid>
                            <TextBlock x:Name="TokenQuotaHint" Text="右键 → 设置额度连接" Foreground="#8EA0B8" FontSize="10" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                    </StackPanel>
                </Border>
                <Grid Margin="0,12,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="46"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="48"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Text="大小" Foreground="#D5DEEA" VerticalAlignment="Center"/>
                    <Slider x:Name="SizeSlider" Grid.Column="1" Minimum="10" Maximum="140" Value="72" SmallChange="2" LargeChange="10" VerticalAlignment="Center" Margin="0,0,8,0" Cursor="SizeWE">
                        <Slider.Template>
                            <ControlTemplate TargetType="Slider">
                                <Grid Height="18" VerticalAlignment="Center">
                                    <Border Height="4" CornerRadius="2" Background="#22FFFFFF" VerticalAlignment="Center"/>
                                    <Track x:Name="PART_Track">
                                        <Track.DecreaseRepeatButton>
                                            <RepeatButton Command="Slider.DecreaseLarge" Opacity="0"/>
                                        </Track.DecreaseRepeatButton>
                                        <Track.IncreaseRepeatButton>
                                            <RepeatButton Command="Slider.IncreaseLarge" Opacity="0"/>
                                        </Track.IncreaseRepeatButton>
                                        <Track.Thumb>
                                            <Thumb Width="14" Height="14">
                                                <Thumb.Template>
                                                    <ControlTemplate TargetType="Thumb">
                                                        <Ellipse Fill="#67E8F9"/>
                                                    </ControlTemplate>
                                                </Thumb.Template>
                                            </Thumb>
                                        </Track.Thumb>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Slider.Template>
                    </Slider>
                    <TextBlock x:Name="SizeVal" Grid.Column="2" Text="72%" Foreground="White" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                </Grid>
                <TextBlock x:Name="FootText" Text="点击小灵收起，滚轮或滑条可缩放" Foreground="#7E90A8" FontSize="11" Margin="0,8,0,0"/>
            </StackPanel>
        </Border>

        <Border x:Name="Pet" Grid.Column="0" Height="32" CornerRadius="8" Padding="4,0,10,0" Cursor="Hand"
                Background="#D6F4F1EE" BorderBrush="#5528303C" BorderThickness="1" Panel.ZIndex="2">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="28"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <Viewbox Width="26" Height="26" HorizontalAlignment="Center" VerticalAlignment="Center">
                    <Canvas Width="164" Height="210">
                        <Canvas.RenderTransform>
                            <TranslateTransform x:Name="PetBob" Y="0"/>
                        </Canvas.RenderTransform>
                        <Canvas x:Name="PetArt" Width="164" Height="210">
            <Ellipse Canvas.Left="36" Canvas.Top="168" Width="96" Height="16" Fill="#33000000"/>
            <Ellipse x:Name="Aura" Canvas.Left="16" Canvas.Top="42" Width="132" Height="132" Opacity="0.55">
                <Ellipse.Fill>
                    <RadialGradientBrush>
                        <GradientStop x:Name="AuraC1" Color="#8867E8F9" Offset="0"/>
                        <GradientStop x:Name="AuraC2" Color="#0067E8F9" Offset="1"/>
                    </RadialGradientBrush>
                </Ellipse.Fill>
            </Ellipse>
            <Ellipse x:Name="Tail" Canvas.Left="112" Canvas.Top="118" Width="40" Height="24" RenderTransformOrigin="0,0.5">
                <Ellipse.RenderTransform>
                    <RotateTransform x:Name="TailRotate" Angle="18"/>
                </Ellipse.RenderTransform>
                <Ellipse.Fill>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                        <GradientStop x:Name="TailC1" Color="#8B7CFF" Offset="0"/>
                        <GradientStop x:Name="TailC2" Color="#5CE1FF" Offset="1"/>
                    </LinearGradientBrush>
                </Ellipse.Fill>
            </Ellipse>
            <Polygon x:Name="EarL" Points="46,78 28,34 74,64" Fill="#7C6CFF"/>
            <Polygon x:Name="EarR" Points="122,78 140,34 94,64" Fill="#5AD4FF"/>
            <Polygon Points="48,74 36,44 68,66" Fill="#F7C6E4"/>
            <Polygon Points="120,74 132,44 100,66" Fill="#F7C6E4"/>
            <Ellipse Canvas.Left="28" Canvas.Top="62" Width="112" Height="112">
                <Ellipse.Fill>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                        <GradientStop x:Name="BodyC1" Color="#6D5EF5" Offset="0"/>
                        <GradientStop x:Name="BodyC2" Color="#49D6FF" Offset="1"/>
                    </LinearGradientBrush>
                </Ellipse.Fill>
                <Ellipse.Effect>
                    <DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.35" Color="#1B2437"/>
                </Ellipse.Effect>
            </Ellipse>
            <Ellipse Canvas.Left="48" Canvas.Top="98" Width="72" Height="54" Fill="#33FFFFFF"/>
            <Ellipse x:Name="EyeL" Canvas.Left="52" Canvas.Top="96" Width="24" Height="28" Fill="White"/>
            <Ellipse x:Name="EyeR" Canvas.Left="92" Canvas.Top="96" Width="24" Height="28" Fill="White"/>
            <Ellipse x:Name="PupilL" Canvas.Left="60" Canvas.Top="106" Width="11" Height="13" Fill="#1B2433"/>
            <Ellipse x:Name="PupilR" Canvas.Left="100" Canvas.Top="106" Width="11" Height="13" Fill="#1B2433"/>
            <Ellipse Canvas.Left="62" Canvas.Top="108" Width="4" Height="4" Fill="White"/>
            <Ellipse Canvas.Left="102" Canvas.Top="108" Width="4" Height="4" Fill="White"/>
            <Ellipse x:Name="LidL" Canvas.Left="52" Canvas.Top="96" Width="24" Height="28" Fill="#6D5EF5" Opacity="0"/>
            <Ellipse x:Name="LidR" Canvas.Left="92" Canvas.Top="96" Width="24" Height="28" Fill="#6D5EF5" Opacity="0"/>
            <Path x:Name="Mouth" Stroke="#3A2E6A" StrokeThickness="2.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Fill="Transparent"
                  Data="M 72,132 Q 84,144 96,132"/>
            <Ellipse Canvas.Left="40" Canvas.Top="126" Width="16" Height="10" Fill="#66FF8FB8"/>
            <Ellipse Canvas.Left="112" Canvas.Top="126" Width="16" Height="10" Fill="#66FF8FB8"/>
            <Ellipse x:Name="Crystal" Canvas.Left="74" Canvas.Top="22" Width="20" Height="20">
                <Ellipse.Fill>
                    <RadialGradientBrush>
                        <GradientStop Color="#FFFFFFFF" Offset="0"/>
                        <GradientStop x:Name="CrystalC" Color="#7AF0FF" Offset="1"/>
                    </RadialGradientBrush>
                </Ellipse.Fill>
            </Ellipse>
            <TextBlock x:Name="Zzz" Canvas.Left="118" Canvas.Top="36" Text="" Foreground="#E0F2FE" FontSize="16" FontWeight="Bold" Opacity="0"/>
                        </Canvas>
                    </Canvas>
                </Viewbox>
                <StackPanel x:Name="CodexHeadBadge" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="5,0,0,0"
                            ToolTip="Codex 会员额度使用情况；点击小灵展开其他数据">
                    <TextBlock Text="Codex" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12.5" FontWeight="ExtraBold" VerticalAlignment="Center">
                        <TextBlock.Foreground>
                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                <GradientStop Color="#312E81" Offset="0"/>
                                <GradientStop Color="#4F46E5" Offset="0.52"/>
                                <GradientStop Color="#0284C7" Offset="1"/>
                            </LinearGradientBrush>
                        </TextBlock.Foreground>
                    </TextBlock>
                    <Grid x:Name="CodexHeadWindowBadge" Margin="4,0,0,0" Height="15" VerticalAlignment="Center">
                        <Border CornerRadius="4.5" Opacity="0.85" IsHitTestVisible="False">
                            <Border.Background>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="WindowGlowSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#EC4899" Offset="0"/>
                                    <GradientStop Color="#8B5CF6" Offset="0.5"/>
                                    <GradientStop Color="#06B6D4" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.Background>
                            <Border.Effect>
                                <DropShadowEffect BlurRadius="6" ShadowDepth="0" Opacity="0.45" Color="#9333EA"/>
                            </Border.Effect>
                        </Border>
                        <Border CornerRadius="4.5" BorderThickness="1" Padding="4.5,0,4.5,0">
                            <Border.Background>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="WindowFillSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#F43F5E" Offset="0"/>
                                    <GradientStop Color="#A855F7" Offset="0.34"/>
                                    <GradientStop Color="#06B6D4" Offset="0.68"/>
                                    <GradientStop Color="#F59E0B" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.Background>
                            <Border.BorderBrush>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="WindowRimSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#FEF08A" Offset="0"/>
                                    <GradientStop Color="#FBCFE8" Offset="0.5"/>
                                    <GradientStop Color="#A5F3FC" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.BorderBrush>
                            <Grid>
                                <Border CornerRadius="3.5" Margin="-3.5,-1,-3.5,6" IsHitTestVisible="False">
                                    <Border.Background>
                                        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                                            <GradientStop Color="#48FFFFFF" Offset="0"/>
                                            <GradientStop Color="#00FFFFFF" Offset="1"/>
                                        </LinearGradientBrush>
                                    </Border.Background>
                                </Border>
                                <TextBlock x:Name="CodexHeadWindowText" Text="额度" FontFamily="Segoe UI, Microsoft YaHei UI"
                                           FontSize="8.8" FontWeight="Black" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                    </Grid>
                    <TextBlock x:Name="CodexHeadVal" Text="读取中" FontSize="12.5" FontWeight="Black" Margin="6,0,0,0"
                               Foreground="#085A78" VerticalAlignment="Center"/>
                </StackPanel>
                <StackPanel x:Name="TokenQuotaBadge" Grid.Column="2" Visibility="Collapsed" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0"
                            ToolTip="Token API 今日剩余额度；点击小灵展开其他数据">
                    <TextBlock Text="Token" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12.5" FontWeight="ExtraBold" VerticalAlignment="Center">
                        <TextBlock.Foreground>
                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                <GradientStop Color="#4C1D95" Offset="0"/>
                                <GradientStop Color="#6D28D9" Offset="0.52"/>
                                <GradientStop Color="#0D9488" Offset="1"/>
                            </LinearGradientBrush>
                        </TextBlock.Foreground>
                    </TextBlock>
                    <Grid x:Name="TokenHeadApiBadge" Margin="4,0,0,0" Height="15" VerticalAlignment="Center">
                        <Border CornerRadius="4.5" Opacity="0.85" IsHitTestVisible="False">
                            <Border.Background>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="ApiGlowSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#8B5CF6" Offset="0"/>
                                    <GradientStop Color="#06B6D4" Offset="0.5"/>
                                    <GradientStop Color="#F59E0B" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.Background>
                            <Border.Effect>
                                <DropShadowEffect BlurRadius="6" ShadowDepth="0" Opacity="0.42" Color="#7C3AED"/>
                            </Border.Effect>
                        </Border>
                        <Border CornerRadius="4.5" BorderThickness="1" Padding="4.5,0,4.5,0">
                            <Border.Background>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="ApiFillSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#8B5CF6" Offset="0"/>
                                    <GradientStop Color="#06B6D4" Offset="0.34"/>
                                    <GradientStop Color="#10B981" Offset="0.68"/>
                                    <GradientStop Color="#F59E0B" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.Background>
                            <Border.BorderBrush>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                    <LinearGradientBrush.RelativeTransform>
                                        <RotateTransform x:Name="ApiRimSpin" Angle="0" CenterX="0.5" CenterY="0.5"/>
                                    </LinearGradientBrush.RelativeTransform>
                                    <GradientStop Color="#DDD6FE" Offset="0"/>
                                    <GradientStop Color="#A5F3FC" Offset="0.5"/>
                                    <GradientStop Color="#FEF08A" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.BorderBrush>
                            <Grid>
                                <Border CornerRadius="3.5" Margin="-3.5,-1,-3.5,6" IsHitTestVisible="False">
                                    <Border.Background>
                                        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                                            <GradientStop Color="#48FFFFFF" Offset="0"/>
                                            <GradientStop Color="#00FFFFFF" Offset="1"/>
                                        </LinearGradientBrush>
                                    </Border.Background>
                                </Border>
                                <TextBlock x:Name="TokenHeadApiText" Text="API" FontFamily="Segoe UI, Microsoft YaHei UI"
                                           FontSize="8.8" FontWeight="Black" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                    </Grid>
                    <TextBlock x:Name="TokenQuotaHeadVal" Text="未连接" FontSize="12.5" FontWeight="Black" Margin="6,0,0,0"
                               Foreground="#5B21B6" VerticalAlignment="Center"/>
                    <Border Width="0" Height="0" Visibility="Collapsed">
                        <Border x:Name="TokenQuotaHeadBar" Width="0" Height="2"/>
                    </Border>
                </StackPanel>
                <StackPanel x:Name="WeChatHeadBadge" Grid.Column="3" Visibility="Collapsed" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0" Cursor="Hand"
                            ToolTip="点击预览未读（不会标为已读）">
                    <TextBlock Text="微信" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12.5" FontWeight="ExtraBold" Foreground="#07C160" VerticalAlignment="Center"/>
                    <Border x:Name="WeChatHeadPill" CornerRadius="7" MinWidth="15" Height="15" Background="#FA5151" Padding="4,0" Margin="5,0,0,0" VerticalAlignment="Center">
                        <TextBlock x:Name="WeChatHeadCount" Text="0" FontSize="9.5" FontWeight="Bold" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                </StackPanel>
                <StackPanel x:Name="FeishuHeadBadge" Grid.Column="4" Visibility="Collapsed" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0" Cursor="Hand"
                            ToolTip="点击预览未读（不会标为已读）">
                    <TextBlock Text="飞书" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="12.5" FontWeight="ExtraBold" Foreground="#3370FF" VerticalAlignment="Center"/>
                    <Border x:Name="FeishuHeadPill" CornerRadius="7" MinWidth="15" Height="15" Background="#FA5151" Padding="4,0" Margin="5,0,0,0" VerticalAlignment="Center">
                        <TextBlock x:Name="FeishuHeadCount" Text="0" FontSize="9.5" FontWeight="Bold" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                </StackPanel>
            </Grid>
        </Border>
    </Grid>
    </Border>
</Window>
'@

$reader = [System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $xaml))
$window = [System.Windows.Markup.XamlReader]::Load($reader)

function Find($name) { return $window.FindName($name) }

$card = Find 'Card'
$pet = Find 'Pet'
$petBob = Find 'PetBob'
$tailRotate = Find 'TailRotate'
$aura = Find 'Aura'
$crystal = Find 'Crystal'
$lidL = Find 'LidL'
$lidR = Find 'LidR'
$pupilL = Find 'PupilL'
$pupilR = Find 'PupilR'
$mouth = Find 'Mouth'
$zzz = Find 'Zzz'
$windowFillSpin = Find 'WindowFillSpin'
$windowRimSpin = Find 'WindowRimSpin'
$windowGlowSpin = Find 'WindowGlowSpin'
$cardWindowFillSpin = Find 'CardWindowFillSpin'
$apiFillSpin = Find 'ApiFillSpin'
$apiRimSpin = Find 'ApiRimSpin'
$apiGlowSpin = Find 'ApiGlowSpin'
$cardApiFillSpin = Find 'CardApiFillSpin'
$headChromaShift = if ($window.Resources['QuotaHeadChromaBrush']) { $window.Resources['QuotaHeadChromaBrush'].RelativeTransform } else { $null }
$cardChromaShift = if ($window.Resources['QuotaCardChromaBrush']) { $window.Resources['QuotaCardChromaBrush'].RelativeTransform } else { $null }
$expanded = $false

function Initialize-DetailsWindow {
    # Keep the existing namescope so Find and the live data updates keep working.
    [void]$card.Parent.Children.Remove($card)
    $script:detailsWindow = New-Object System.Windows.Window
    $detailsWindow.Title = '小灵 · 详情'
    $detailsWindow.WindowStyle = 'None'
    $detailsWindow.ResizeMode = 'NoResize'
    $detailsWindow.AllowsTransparency = $true
    $detailsWindow.Background = [System.Windows.Media.Brushes]::Transparent
    $detailsWindow.SizeToContent = 'WidthAndHeight'
    $detailsWindow.ShowInTaskbar = $false
    $detailsWindow.ShowActivated = $false
    $detailsWindow.WindowStartupLocation = 'Manual'
    $detailsWindow.FontFamily = $window.FontFamily
    $detailsWindow.UseLayoutRounding = $true
    $detailsWindow.SnapsToDevicePixels = $true
    $detailsWindow.Topmost = $window.Topmost
    $detailsWindow.ContextMenu = $window.ContextMenu

    $script:detailsScale = [System.Windows.Media.ScaleTransform]::new(0.72, 0.72)
    $detailsBody = New-Object System.Windows.Controls.Border
    $detailsBody.LayoutTransform = $detailsScale
    $detailsBody.Child = $card
    $script:detailsViewport = New-Object System.Windows.Controls.ScrollViewer
    $detailsViewport.VerticalScrollBarVisibility = 'Auto'
    $detailsViewport.HorizontalScrollBarVisibility = 'Disabled'
    $detailsViewport.Content = $detailsBody
    $script:detailsFrame = New-Object System.Windows.Controls.Border
    $detailsFrame.Background = [System.Windows.Media.Brushes]::Transparent
    $detailsFrame.Padding = [System.Windows.Thickness]::new(12)
    $detailsFrame.Child = $detailsViewport
    $detailsWindow.Content = $detailsFrame
    $script:detailsPositioning = $false
    $script:closing = $false
}

Initialize-DetailsWindow

function Set-ColorStop {
    param($name, $hex)
    $stop = Find $name
    if ($stop) { $stop.Color = [System.Windows.Media.ColorConverter]::ConvertFromString($hex) }
}

function Set-Bar {
    param($name, [double]$percent)
    $bar = Find $name
    $clamped = [math]::Max(0, [math]::Min(100, $percent))
    $bar.Width = 118 * ($clamped / 100.0)
}

$script:spiritBrushes = @{}
function Get-SpiritSolidBrush([string]$colorCode) {
    if (!$script:spiritBrushes.ContainsKey($colorCode)) {
        $solid = [System.Windows.Media.BrushConverter]::new().ConvertFromString($colorCode)
        if ($solid.CanFreeze) { $solid.Freeze() }
        $script:spiritBrushes[$colorCode] = $solid
    }
    return $script:spiritBrushes[$colorCode]
}
function Set-QuotaDisplay {
    param([string]$Prefix, $Reading, [string]$Accent)
    if ($Prefix -eq 'Token') {
        $available = ($null -ne $Reading -and $Reading.State -in @('ok', 'quota-exhausted', 'window-exhausted'))
        $headBadge = Find 'TokenQuotaBadge'
        $cardSection = Find 'TokenQuotaSection'
        if (-not $available) {
            if ($headBadge.Visibility -ne 'Collapsed') {
                $headBadge.Visibility = 'Collapsed'
                if ($window.IsLoaded) { $window.UpdateLayout(); Move-ToCorner }
            }
            if ($null -ne $cardSection -and $cardSection.Visibility -ne 'Collapsed') {
                $cardSection.Visibility = 'Collapsed'
                if ($script:detailsWindow -and $script:detailsWindow.IsLoaded) { $script:detailsWindow.UpdateLayout() }
                if ($script:expanded) { Update-DetailsPosition }
            }
            return
        }
        if ($headBadge.Visibility -ne 'Visible') {
            $headBadge.Visibility = 'Visible'
            if ($window.IsLoaded) { $window.UpdateLayout(); Move-ToCorner }
        }
        if ($null -ne $cardSection -and $cardSection.Visibility -ne 'Visible') {
            $cardSection.Visibility = 'Visible'
            if ($script:detailsWindow -and $script:detailsWindow.IsLoaded) { $script:detailsWindow.UpdateLayout() }
            if ($script:expanded) { Update-DetailsPosition }
        }
    }

    $value = Find ($Prefix + 'QuotaVal')
    $hint = Find ($Prefix + 'QuotaHint')
    $bar = Find ($Prefix + 'QuotaBar')
    $value.Text = [string]$Reading.Text
    $detail = [string]$Reading.Detail
    if ($null -ne $Reading.UpdatedAt) {
        $stamp = ([datetime]$Reading.UpdatedAt).ToString('HH:mm:ss')
        if ($Reading.State -eq 'stale') { $detail = '上次成功 ' + $stamp + ' · ' + $detail }
        else { $detail = $stamp + ' 更新 · ' + $detail }
    }
    $hint.Text = $detail.TrimEnd(' ', '·')
    $hint.ToolTip = $hint.Text
    $value.ToolTip = $hint.Text
    $color = ''
    $percent = 0.0
    if ($null -ne $Reading.RemainingPercent) {
        $percent = [math]::Max([double]0, [math]::Min([double]100, [double]$Reading.RemainingPercent))
        if ($percent -le 10) { $color = '#FB7185' }
        elseif ($percent -le 25) { $color = '#FBBF24' }
    }
    if ($Reading.State -eq 'stale') { $color = '#FBBF24' }
    elseif ($Reading.State -in @('quota-exhausted', 'window-exhausted')) { $color = '#FB7185' }
    elseif ($Reading.State -ne 'ok') { $color = '#8EA0B8' }

    if ($color) {
        $cardBrush = Get-SpiritSolidBrush $color
        $headBrush = $cardBrush
    } else {
        $cardBrush = $window.Resources['QuotaCardChromaBrush']
        $headBrush = $window.Resources['QuotaHeadChromaBrush']
        if ($null -eq $cardBrush) { $cardBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Accent) }
        if ($null -eq $headBrush) { $headBrush = $cardBrush }
    }
    $bar.Background = $cardBrush
    $value.Foreground = $cardBrush
    $bar.Width = [math]::Max(0, $bar.Parent.ActualWidth) * ($percent / 100.0)

    if ($Prefix -eq 'Token') {
        # The same daily reading feeds both views; never use the wallet balance.
        $headValue = Find 'TokenQuotaHeadVal'
        $headBar = Find 'TokenQuotaHeadBar'
        $headText = [string]$Reading.Text
        if ($Reading.State -in @('quota-exhausted', 'window-exhausted')) {
            $headText = '$0.00'
        } elseif ($Reading.State -in @('ok', 'stale')) {
            $headText = $headText -replace '^今日剩余\s*', ''
        }
        $headValue.Text = $headText
        $headValue.Foreground = $headBrush
        $headBar.Background = $headBrush
        $dollarRatio = Get-TokenDollarRatio $headText
        if ($null -ne $dollarRatio) { $percent = $dollarRatio * 100.0 }
        $headBar.Width = [math]::Max(0, $headBar.Parent.ActualWidth) * ($percent / 100.0)
        (Find 'TokenQuotaBadge').ToolTip = 'Token API 今日剩余额度 · ' + $hint.Text + ' · 点击小灵展开其他数据'
    }
}

function Get-TokenDollarRatio {
    param([string]$Text)
    if ($Text -notmatch '(\d+(?:\.\d+)?)') { return $null }
    $amount = [double]$Matches[1]
    $ratio = $amount / 400.0
    if ($ratio -lt 0) { $ratio = 0 }
    if ($ratio -gt 1) { $ratio = 1 }
    return $ratio
}

function Set-CodexQuotaDisplay {
    param($Reading)
    $fill = 0.0
    $label = '额度'
    $text = [string]$Reading.Text
    $color = '#8EA0B8'
    if ($null -ne $Reading.UsedPercent -and $Reading.State -in @('ok', 'stale', 'quota-exhausted')) {
        $fill = [math]::Max(0.0, [math]::Min(100.0, [double]$Reading.UsedPercent))
        $label = $Reading.WindowLabel + '已用'
        $color = ''
        if ($fill -ge 90) { $color = '#FB7185' }
        elseif ($fill -ge 75) { $color = '#FBBF24' }
    }
    if ($Reading.State -eq 'stale') {
        $text = '缓存 ' + $text
        $color = '#FBBF24'
    }
    $detail = [string]$Reading.Detail
    if ($null -ne $Reading.UpdatedAt) {
        $stamp = ([datetime]$Reading.UpdatedAt).ToString('HH:mm:ss')
        if ($Reading.State -eq 'stale') { $detail += ' · 上次成功 ' + $stamp }
        else { $detail += ' · ' + $stamp + ' 更新' }
    }
    $cardBrush = $window.Resources['QuotaCardChromaBrush']
    $headBrush = $window.Resources['QuotaHeadChromaBrush']
    if ($color) {
        $cardBrush = Get-SpiritSolidBrush $color
        $headBrush = $cardBrush
    }
    (Find 'CodexHeadWindowText').Text = $label
    (Find 'CodexCardWindowText').Text = $label
    $head = Find 'CodexHeadVal'
    $head.Text = $text
    $head.Foreground = $headBrush
    (Find 'CodexHeadBadge').ToolTip = 'Codex · ' + $detail + ' · 点击小灵展开详情'
    $value = Find 'CodexQuotaVal'
    $value.Text = $text
    $value.Foreground = $cardBrush
    $value.ToolTip = $detail
    $bar = Find 'CodexQuotaBar'
    $bar.Background = $cardBrush
    $bar.Width = [math]::Max(0.0, $bar.Parent.ActualWidth) * ($fill / 100.0)
    $hint = Find 'CodexQuotaHint'
    $hint.Text = $detail
    $hint.ToolTip = $detail
}

function Format-Rate {
    param([double]$Bytes)
    if ($Bytes -ge 1MB) { return ('{0:N1} MB/s' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} KB/s' -f ($Bytes / 1KB)) }
    return ('{0:N0} B/s' -f $Bytes)
}

function Set-Mood {
    param([string]$Kind)
    switch ($Kind) {
        'hot' {
            Set-ColorStop 'BodyC1' '#FF7A59'
            Set-ColorStop 'BodyC2' '#FFD166'
            Set-ColorStop 'TailC1' '#FF8A5B'
            Set-ColorStop 'TailC2' '#FFE08A'
            Set-ColorStop 'AuraC1' '#88FB7185'
            Set-ColorStop 'CrystalC' '#FF8B7A'
            $lidL.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FF7A59')
            $lidR.Fill = $lidL.Fill
            $mouth.Data = [System.Windows.Media.Geometry]::Parse('M 74,136 Q 84,128 94,136')
            $zzz.Opacity = 0
        }
        'busy' {
            Set-ColorStop 'BodyC1' '#6C5CE7'
            Set-ColorStop 'BodyC2' '#74B9FF'
            Set-ColorStop 'TailC1' '#6C5CE7'
            Set-ColorStop 'TailC2' '#81ECEC'
            Set-ColorStop 'AuraC1' '#887C6CFF'
            Set-ColorStop 'CrystalC' '#A29BFE'
            $lidL.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6C5CE7')
            $lidR.Fill = $lidL.Fill
            $mouth.Data = [System.Windows.Media.Geometry]::Parse('M 76,134 Q 84,140 92,134')
            $zzz.Opacity = 0
        }
        'sleep' {
            Set-ColorStop 'BodyC1' '#5B6B8A'
            Set-ColorStop 'BodyC2' '#8EC5FF'
            Set-ColorStop 'TailC1' '#6C7A99'
            Set-ColorStop 'TailC2' '#B7D7FF'
            Set-ColorStop 'AuraC1' '#448EC5FF'
            Set-ColorStop 'CrystalC' '#D6E6FF'
            $lidL.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6B8A')
            $lidR.Fill = $lidL.Fill
            $mouth.Data = [System.Windows.Media.Geometry]::Parse('M 76,136 L 92,136')
            $zzz.Text = 'z'
            $zzz.Opacity = 0.9
        }
        default {
            Set-ColorStop 'BodyC1' '#6D5EF5'
            Set-ColorStop 'BodyC2' '#49D6FF'
            Set-ColorStop 'TailC1' '#8B7CFF'
            Set-ColorStop 'TailC2' '#5CE1FF'
            Set-ColorStop 'AuraC1' '#8867E8F9'
            Set-ColorStop 'CrystalC' '#7AF0FF'
            $lidL.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6D5EF5')
            $lidR.Fill = $lidL.Fill
            $mouth.Data = [System.Windows.Media.Geometry]::Parse('M 72,132 Q 84,144 96,132')
            $zzz.Opacity = 0
        }
    }
}

function Update-DetailsPosition {
    if (-not $script:expanded -or $script:detailsPositioning) { return }
    $script:detailsPositioning = $true
    try {
        $petHandle = [System.Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
        $screen = [System.Windows.Forms.Screen]::FromHandle($petHandle)
        $area = $screen.WorkingArea
        $detailsHandle = [System.Windows.Interop.WindowInteropHelper]::new($detailsWindow).EnsureHandle()
        # Move to the target monitor before measuring, so its DPI is applied.
        if ([System.Windows.Forms.Screen]::FromHandle($detailsHandle).DeviceName -ne $screen.DeviceName) {
            [void][SpiritNative.Dpi]::SetWindowPos($detailsHandle, [IntPtr]::Zero, ($area.Right - 1), ($area.Top + 1), 0, 0, 0x15)
        }
        $dpi = [SpiritNative.Dpi]::GetDpiForWindow($detailsHandle)
        if ($dpi -lt 96) { $dpi = 96 }
        $deviceScale = $dpi / 96.0
        $margin = [int][math]::Ceiling(12 * $deviceScale)
        $availableWidth = [math]::Max(1.0, ($area.Width - 2 * $margin) / $deviceScale)
        $availableHeight = [math]::Max(1.0, ($area.Height - 2 * $margin) / $deviceScale)
        $detailsViewport.MaxWidth = [math]::Max(1.0, $availableWidth - 24)
        $detailsViewport.MaxHeight = [math]::Max(1.0, $availableHeight - 24)
        $card.Measure([System.Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
        $panelScale = [math]::Min([double]$script:scale, $detailsViewport.MaxWidth / [math]::Max(1.0, $card.DesiredSize.Width))
        $detailsScale.ScaleX = $panelScale
        $detailsScale.ScaleY = $panelScale
        $detailsFrame.Measure([System.Windows.Size]::new($availableWidth, $availableHeight))
        $detailsWindow.UpdateLayout()
        $pixelWidth = [int][math]::Ceiling($detailsFrame.DesiredSize.Width * $deviceScale)
        $pixelHeight = [int][math]::Ceiling($detailsFrame.DesiredSize.Height * $deviceScale)
        $left = [math]::Max($area.Left + $margin, $area.Right - $margin - $pixelWidth)
        $top = $area.Top + $margin
        # Physical coordinates also handle monitors with a different DPI or origin.
        [void][SpiritNative.Dpi]::SetWindowPos($detailsHandle, [IntPtr]::Zero, $left, $top, $pixelWidth, $pixelHeight, 0x14)
    } finally {
        $script:detailsPositioning = $false
    }
}

function Update-SpiritDetailFields {
    param([string]$mood, [double]$cpu, [double]$ramPct, $temp)
    $moodLabel = '在桌面上发呆'
    if ($mood -eq 'hot') { $moodLabel = '有点热，我想吹吹风' }
    elseif ($mood -eq 'busy') { $moodLabel = '这台电脑正在忙' }
    elseif ($mood -eq 'sleep') { $moodLabel = '好安静，我打个盹' }
    (Find 'MoodText').Text = $moodLabel
    (Find 'MachineText').Text = '{0} · {1}' -f $sync.CpuName, $sync.UptimeText

    $cpuText = '{0:N0}%' -f $cpu
    if ($sync.CpuMhz) { $cpuText = '{0:N0}% · {1:N1} GHz' -f $cpu, ([double]$sync.CpuMhz / 1000) }
    (Find 'CpuVal').Text = $cpuText
    Set-Bar 'CpuBar' $cpu

    (Find 'RamVal').Text = '{0:N1}/{1:N1} GB' -f [double]$sync.RamUsedGB, [double]$sync.RamTotalGB
    Set-Bar 'RamBar' $ramPct

    $diskPct = 0.0
    if ($null -ne $sync.DiskUsedPct) { $diskPct = [double]$sync.DiskUsedPct }
    $diskMark = '›'
    if ($script:diskOpen) { $diskMark = '⌄' }
    (Find 'DiskVal').Text = ('{0:N0}% {1}' -f $diskPct, $diskMark)
    Set-Bar 'DiskBar' $diskPct
    if ($script:diskOpen) {
        $rows = @($sync.Disks)
        $stamp = (($rows | ForEach-Object { '{0}{1}' -f $_.Name, $_.UsedPct }) -join '|')
        if ($stamp -ne $diskStamp) {
            $script:diskStamp = $stamp
            $hostPanel = Find 'DiskHost'
            $hostPanel.Children.Clear()
            foreach ($disk in $rows) {
                $line = New-Object System.Windows.Controls.TextBlock
                $line.Text = '{0}  已用 {1}% · 剩余 {2} GB / {3} GB' -f $disk.Name, $disk.UsedPct, $disk.FreeGB, $disk.SizeGB
                $line.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8EA0B8')
                $line.FontSize = 11
                $line.Margin = '0,1,0,0'
                [void]$hostPanel.Children.Add($line)
            }
        }
    }

    if ($null -eq $temp) {
        (Find 'TempVal').Text = '无读数'
        Set-Bar 'TempBar' 0
        (Find 'TempHint').Text = '这台机器没有返回热区温度'
    } else {
        (Find 'TempVal').Text = '{0:N1} °C' -f [double]$temp
        $tempPct = (([double]$temp - 35) / 60) * 100
        Set-Bar 'TempBar' $tempPct
        $zone = [string]$sync.TempZone
        if (-not $zone) { $zone = 'THM0' }
        $hint = '固件热区 {0}' -f $zone
        if ($null -ne $sync.Passive -and [double]$sync.Passive -lt 99) {
            $hint = '{0} · 正在温控降频' -f $hint
        }
        (Find 'TempHint').Text = $hint
    }


    if ($sync.GpuKnown -and $null -ne $sync.Gpu) {
        (Find 'GpuVal').Text = '{0:N0}%' -f [double]$sync.Gpu
        Set-Bar 'GpuBar' ([double]$sync.Gpu)
    }
    (Find 'GpuHint').Text = [string]$sync.GpuName

    $downText = Format-Rate ([double]$sync.NetDown)
    $upText = Format-Rate ([double]$sync.NetUp)
    $netBytes = [double]$sync.NetDown + [double]$sync.NetUp
    $netPct = 0.0
    if ($netBytes -ge 1KB) { $netPct = [math]::Min(100, ($netBytes / 8MB) * 100) }
    (Find 'NetVal').Text = ('↓ {0}' -f $downText)
    $netHint = '↑ {0}' -f $upText
    if ($sync.NetName) { $netHint = '{0}   {1}' -f $sync.NetName, $netHint }
    (Find 'NetHint').Text = $netHint
    Set-Bar 'NetBar' $netPct
    if ($sync.IpAddress) { (Find 'IpVal').Text = [string]$sync.IpAddress }
    else { (Find 'IpVal').Text = '未连接' }
    $vpnRows = @($sync.VpnRows)
    $vpnStamp = (($vpnRows | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Label, $_.Ip, $_.Place, $_.Code }) -join ';')
    if ($vpnStamp -ne $script:vpnStamp) {
        $script:vpnStamp = $vpnStamp
        $vpnHost = Find 'VpnHost'
        $vpnHost.Children.Clear()
        if (-not $sync.VpnOn -or $vpnRows.Count -eq 0) {
            $vpnHost.Visibility = 'Collapsed'
        } else {
            $vpnHost.Visibility = 'Visible'
            $rowIndex = 0
            foreach ($vpnRow in $vpnRows) {
                $line = New-Object System.Windows.Controls.Grid
                if ($rowIndex -gt 0) { $line.Margin = '0,6,0,0' }
                $rowIndex++
                $c0 = New-Object System.Windows.Controls.ColumnDefinition
                $c0.Width = [System.Windows.GridLength]::new(46)
                $c1 = New-Object System.Windows.Controls.ColumnDefinition
                $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
                [void]$line.ColumnDefinitions.Add($c0)
                [void]$line.ColumnDefinitions.Add($c1)
                $label = New-Object System.Windows.Controls.TextBlock
                $label.Text = [string]$vpnRow.Label
                $label.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#D5DEEA')
                $label.VerticalAlignment = 'Center'
                [void]$line.Children.Add($label)
                $pack = New-Object System.Windows.Controls.StackPanel
                $pack.Orientation = 'Horizontal'
                $pack.HorizontalAlignment = 'Right'
                [System.Windows.Controls.Grid]::SetColumn($pack, 1)
                $iconBorder = New-Object System.Windows.Controls.Border
                $iconBorder.Width = 22
                $iconBorder.Height = 15
                $iconBorder.Margin = '0,0,6,0'
                $iconBorder.CornerRadius = '1'
                $iconBorder.ClipToBounds = $true
                $iconBorder.VerticalAlignment = 'Center'
                $icon = New-Object System.Windows.Controls.Canvas
                $iconBorder.Child = $icon
                Draw-PlaceIcon $icon ([string]$vpnRow.Code) ([string]$vpnRow.Kind)
                $place = New-Object System.Windows.Controls.TextBlock
                $place.Text = [string]$vpnRow.Place
                $place.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#D6E4F5')
                $place.FontSize = 12
                $place.Margin = '0,0,8,0'
                $place.VerticalAlignment = 'Center'
                $ipText = New-Object System.Windows.Controls.TextBlock
                $ipText.Text = [string]$vpnRow.Ip
                $ipText.Foreground = [System.Windows.Media.Brushes]::White
                $ipText.VerticalAlignment = 'Center'
                [void]$pack.Children.Add($iconBorder)
                [void]$pack.Children.Add($place)
                [void]$pack.Children.Add($ipText)
                [void]$line.Children.Add($pack)
                [void]$vpnHost.Children.Add($line)
            }
        }
    }

    if ($sync.HasBattery) {
        (Find 'BatteryRow').Visibility = 'Visible'
        $pct = [double]$sync.BatteryPct
        Set-Bar 'BatBar' $pct
        if ($sync.Charging) { $batText = '充电 {0:N0}%' -f $pct }
        elseif (-not $sync.OnAc) { $batText = '放电 {0:N0}%' -f $pct }
        else { $batText = '电源 {0:N0}%' -f $pct }
        (Find 'BatVal').Text = $batText
    } else {
        (Find 'BatteryRow').Visibility = 'Collapsed'
    }
}

function Set-Expanded {
    param([bool]$Show)
    $script:expanded = $Show
    if ($Show) {
        $card.Visibility = 'Visible'
        if ($sync.Ready) { Update-SpiritDetailFields $anim.Mood $sync.Cpu $sync.RamPct $sync.TempC }
        (Find 'MenuPanel').Header = '收起数据'
        $detailsWindow.Topmost = $window.Topmost
        if ($null -eq $detailsWindow.Owner) { $detailsWindow.Owner = $window }
        Update-DetailsPosition
        if (-not $detailsWindow.IsVisible) { $detailsWindow.Show() }
        Update-DetailsPosition
    } else {
        if ($detailsWindow.IsVisible) { $detailsWindow.Hide() }
        $card.Visibility = 'Collapsed'
        (Find 'MenuPanel').Header = '展开数据'
    }
    Update-AiTasksDisplay
}

function Initialize-AiWindow {
    $script:aiWindow = New-Object System.Windows.Window
    $script:aiWindow.Title = '小灵 · AI 工作'
    $script:aiWindow.WindowStyle = 'None'
    $script:aiWindow.ResizeMode = 'NoResize'
    $script:aiWindow.AllowsTransparency = $true
    $script:aiWindow.Background = [System.Windows.Media.Brushes]::Transparent
    $script:aiWindow.SizeToContent = 'WidthAndHeight'
    $script:aiWindow.ShowInTaskbar = $false
    $script:aiWindow.ShowActivated = $false
    $script:aiWindow.WindowStartupLocation = 'Manual'
    $script:aiWindow.FontFamily = $window.FontFamily
    $script:aiWindow.UseLayoutRounding = $true
    $script:aiWindow.SnapsToDevicePixels = $true
    $script:aiWindow.Topmost = $window.Topmost

    $script:aiScale = [System.Windows.Media.ScaleTransform]::new(0.72, 0.72)
    $script:stripPointer = @{ Down = $false; Dragged = $false; X = 0.0; Y = 0.0 }
    $script:stripDragging = $false
    $script:stripMinimized = $false
    $script:stripDragBlocker = $null
    $script:imDismissed = @{}
    $script:aiRows = New-Object System.Windows.Controls.StackPanel
    $script:imRows = New-Object System.Windows.Controls.StackPanel
    $script:imDivider = New-Object System.Windows.Controls.Border
    $script:imDivider.Height = 1
    $script:imDivider.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22000000')
    $script:imDivider.Margin = [System.Windows.Thickness]::new(0, 5, 0, 5)
    $script:imDivider.Visibility = 'Collapsed'
    $script:stripHeader = New-StripHeader
    $script:stripPill = New-StripPill
    $script:stripRows = New-Object System.Windows.Controls.StackPanel
    [void]$script:stripRows.Children.Add($script:stripHeader)
    [void]$script:stripRows.Children.Add($script:aiRows)
    [void]$script:stripRows.Children.Add($script:imDivider)
    [void]$script:stripRows.Children.Add($script:imRows)
    $script:aiBody = New-Object System.Windows.Controls.Border
    $script:aiBody.CornerRadius = '8'
    $script:aiBody.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#D6F4F1EE')
    $script:aiBody.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5528303C')
    $script:aiBody.BorderThickness = [System.Windows.Thickness]::new(1)
    $script:aiBody.Padding = [System.Windows.Thickness]::new(8, 6, 8, 6)
    $script:aiBody.Width = 300
    $script:aiBody.LayoutTransform = $script:aiScale
    $script:aiBody.Child = $script:stripRows
    $script:aiWindow.Content = $script:aiBody
    $script:aiTaskSignature = ''
    $script:aiElapsedControls = @()
    $script:aiIconImages = @{}
    $script:imIconImages = @{}
    $script:aiWindow.Add_SourceInitialized({
        $hwnd = [System.Windows.Interop.WindowInteropHelper]::new($script:aiWindow).Handle
        $exStyle = [SpiritNative.Dpi]::GetWindowLongPtr($hwnd, -20)
        $flags = [IntPtr]::Zero
        $flags = [IntPtr]($flags.ToInt64() -bor 0x00000020)   # WS_EX_TRANSPARENT
        $flags = [IntPtr]($flags.ToInt64() -bor 0x00080000)   # WS_EX_LAYERED
        $flags = [IntPtr]($flags.ToInt64() -bor 0x00000080)   # WS_EX_TOOLWINDOW
        $flags = [IntPtr]($flags.ToInt64() -bor 0x08000000)   # WS_EX_NOACTIVATE
        [void][SpiritNative.Dpi]::SetWindowLongPtr($hwnd, -20, [IntPtr]($exStyle.ToInt64() -bor $flags.ToInt64()))
    })
    $script:aiWindow.Add_SizeChanged({ Update-AiTasksPosition })
}

function Get-AiAgentIconSource {
    param([string]$Agent)
    if ($script:aiIconImages.ContainsKey($Agent)) { return $script:aiIconImages[$Agent] }
    $image = $null
    $iconPath = Join-Path $root ('assets\' + $Agent.ToLower() + '.png')
    if (Test-Path -LiteralPath $iconPath) {
        try {
            $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
            $bitmap.BeginInit()
            $bitmap.UriSource = [uri]$iconPath
            $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bitmap.EndInit()
            if ($bitmap.CanFreeze) { $bitmap.Freeze() }
            $image = $bitmap
        } catch { $image = $null }
    }
    $script:aiIconImages[$Agent] = $image
    return $image
}

function New-AiAgentBadge {
    param([string]$Agent)
    $brush = New-Object System.Windows.Media.LinearGradientBrush
    $brush.StartPoint = '0,0'
    $brush.EndPoint = '1,1'
    $letter = 'C'
    if ($Agent -eq 'Devin') {
        $letter = 'D'
        foreach ($stop in @(@('#E11D48', 0), @('#8B5CF6', 0.5), @('#0284C7', 1))) {
            [void]$brush.GradientStops.Add([System.Windows.Media.GradientStop]::new([System.Windows.Media.ColorConverter]::new().ConvertFromString($stop[0]), [double]$stop[1]))
        }
    } else {
        foreach ($stop in @(@('#10B981', 0), @('#0EA5E9', 1))) {
            [void]$brush.GradientStops.Add([System.Windows.Media.GradientStop]::new([System.Windows.Media.ColorConverter]::new().ConvertFromString($stop[0]), [double]$stop[1]))
        }
    }
    $badge = New-Object System.Windows.Controls.Border
    $badge.Width = 14
    $badge.Height = 14
    $badge.CornerRadius = '7'
    $badge.Background = $brush
    $text = New-Object System.Windows.Controls.TextBlock
    $text.Text = $letter
    $text.FontSize = 9
    $text.FontWeight = 'Bold'
    $text.Foreground = [System.Windows.Media.Brushes]::White
    $text.HorizontalAlignment = 'Center'
    $text.VerticalAlignment = 'Center'
    $badge.Child = $text
    return $badge
}

function New-AiTaskIcon {
    param([string]$Agent)
    $source = Get-AiAgentIconSource $Agent
    if ($null -ne $source) {
        $icon = New-Object System.Windows.Controls.Image
        $icon.Source = $source
        $icon.Width = 14
        $icon.Height = 14
        $icon.Stretch = 'Uniform'
        return $icon
    }
    return New-AiAgentBadge $Agent
}

function Set-AiTaskElapsed {
    param($Control, $Task)
    if ($null -eq $Task.StartedUnix) { $Control.Text = '--'; return }
    $elapsed = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$Task.StartedUnix
    $Control.Text = Format-SpiritAiElapsed ([long]$elapsed)
}

function New-AiTaskRow {
    param($Task)
    $row = New-Object System.Windows.Controls.Grid
    $iconColumn = New-Object System.Windows.Controls.ColumnDefinition
    $iconColumn.Width = [System.Windows.GridLength]::new(16)
    $textColumn = New-Object System.Windows.Controls.ColumnDefinition
    $textColumn.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    [void]$row.ColumnDefinitions.Add($iconColumn)
    [void]$row.ColumnDefinitions.Add($textColumn)

    $icon = New-AiTaskIcon ([string]$Task.Agent)
    $icon.HorizontalAlignment = 'Center'
    $icon.VerticalAlignment = 'Center'
    [void]$row.Children.Add($icon)

    $textPanel = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($textPanel, 1)
    $textPanel.Margin = '6,0,0,0'

    $line1 = New-Object System.Windows.Controls.Grid
    $titleColumn = New-Object System.Windows.Controls.ColumnDefinition
    $titleColumn.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $elapsedColumn = New-Object System.Windows.Controls.ColumnDefinition
    $elapsedColumn.Width = [System.Windows.GridLength]::Auto
    [void]$line1.ColumnDefinitions.Add($titleColumn)
    [void]$line1.ColumnDefinitions.Add($elapsedColumn)

    $titleBlock = New-Object System.Windows.Controls.TextBlock
    $titleBlock.Text = [string]$Task.Title
    $titleBlock.FontSize = 12
    $titleBlock.FontWeight = 'Bold'
    $titleBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1F2937')
    $titleBlock.TextTrimming = 'CharacterEllipsis'
    $titleBlock.VerticalAlignment = 'Center'
    [void]$line1.Children.Add($titleBlock)

    $elapsedBlock = New-Object System.Windows.Controls.TextBlock
    $elapsedBlock.FontSize = 11.5
    $elapsedBlock.FontWeight = 'Black'
    if ([string]$Task.Agent -eq 'Devin') {
        $elapsedBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6D28D9')
    } else {
        $elapsedBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0D9488')
    }
    $elapsedBlock.Margin = '6,0,0,0'
    $elapsedBlock.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($elapsedBlock, 1)
    [void]$line1.Children.Add($elapsedBlock)

    $line2 = New-Object System.Windows.Controls.TextBlock
    $line2.FontSize = 10.5
    $line2.TextTrimming = 'CharacterEllipsis'
    $line2.VerticalAlignment = 'Center'
    $project = [string]$Task.Project
    $step = [string]$Task.Step
    if ($project -ne '') {
        $projectRun = New-Object System.Windows.Documents.Run
        $projectRun.Text = $project
        $projectRun.FontWeight = 'SemiBold'
        $projectRun.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#4F46E5')
        [void]$line2.Inlines.Add($projectRun)
        $sepRun = New-Object System.Windows.Documents.Run
        $sepRun.Text = ' · '
        $sepRun.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6475')
        [void]$line2.Inlines.Add($sepRun)
    }
    $stepRun = New-Object System.Windows.Documents.Run
    $stepRun.Text = $step
    $stepRun.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6475')
    [void]$line2.Inlines.Add($stepRun)

    [void]$textPanel.Children.Add($line1)
    [void]$textPanel.Children.Add($line2)
    [void]$row.Children.Add($textPanel)
    return @{ Row = $row; Elapsed = $elapsedBlock }
}

function Rebuild-AiTaskRows {
    param($Tasks)
    $script:aiRows.Children.Clear()
    $script:aiElapsedControls = @()
    $shown = @($Tasks | Select-Object -First 6)
    $index = 0
    foreach ($task in $shown) {
        $built = New-AiTaskRow $task
        if ($index -gt 0) { $built.Row.Margin = '0,4,0,0' }
        [void]$script:aiRows.Children.Add($built.Row)
        Set-AiTaskElapsed $built.Elapsed $task
        $script:aiElapsedControls += $built.Elapsed
        $index++
    }
    if (@($Tasks).Count -gt 6) {
        $more = New-Object System.Windows.Controls.TextBlock
        $more.Text = ('还有 {0} 个任务运行中' -f (@($Tasks).Count - 6))
        $more.FontSize = 10.5
        $more.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6475')
        $more.Margin = '0,4,0,0'
        [void]$script:aiRows.Children.Add($more)
    }
}

function Get-ImAppIconSource {
    param([string]$App)
    if ($script:imIconImages.ContainsKey($App)) { return $script:imIconImages[$App] }
    $image = $null
    $iconFile = 'wechat.png'
    if ($App -eq 'Feishu') { $iconFile = 'feishu.png' }
    $iconPath = Join-Path $root ('assets\' + $iconFile)
    if (Test-Path -LiteralPath $iconPath) {
        try {
            $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
            $bitmap.BeginInit()
            $bitmap.UriSource = [uri]$iconPath
            $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bitmap.EndInit()
            if ($bitmap.CanFreeze) { $bitmap.Freeze() }
            $image = $bitmap
        } catch { $image = $null }
    }
    $script:imIconImages[$App] = $image
    return $image
}

function New-ImAppBadge {
    param([string]$App)
    $letter = '微'
    $color = '#07C160'
    if ($App -eq 'Feishu') { $letter = '飞'; $color = '#3370FF' }
    $badge = New-Object System.Windows.Controls.Border
    $badge.Width = 14
    $badge.Height = 14
    $badge.CornerRadius = '7'
    $badge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString($color)
    $text = New-Object System.Windows.Controls.TextBlock
    $text.Text = $letter
    $text.FontSize = 9
    $text.FontWeight = 'Bold'
    $text.Foreground = [System.Windows.Media.Brushes]::White
    $text.HorizontalAlignment = 'Center'
    $text.VerticalAlignment = 'Center'
    $badge.Child = $text
    return $badge
}

function New-ImAppIcon {
    param([string]$App)
    $source = Get-ImAppIconSource $App
    if ($null -ne $source) {
        $icon = New-Object System.Windows.Controls.Image
        $icon.Source = $source
        $icon.Width = 14
        $icon.Height = 14
        $icon.Stretch = 'Uniform'
        return $icon
    }
    return New-ImAppBadge $App
}

function Format-ImUnreadCount {
    param([int]$Count)
    if ($Count -gt 99) { return '99+' }
    return [string]$Count
}

function New-ImMessageRow {
    param($Item)
    $row = New-Object System.Windows.Controls.Grid
    $iconColumn = New-Object System.Windows.Controls.ColumnDefinition
    $iconColumn.Width = [System.Windows.GridLength]::new(16)
    $textColumn = New-Object System.Windows.Controls.ColumnDefinition
    $textColumn.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $minusColumn = New-Object System.Windows.Controls.ColumnDefinition
    $minusColumn.Width = [System.Windows.GridLength]::Auto
    [void]$row.ColumnDefinitions.Add($iconColumn)
    [void]$row.ColumnDefinitions.Add($textColumn)
    [void]$row.ColumnDefinitions.Add($minusColumn)

    $appName = [string]$Item.App
    $chatName = [string]$Item.Chat

    $iconHost = New-Object System.Windows.Controls.Border
    $iconHost.Width = 16
    $iconHost.Height = 16
    $iconHost.Background = [System.Windows.Media.Brushes]::Transparent
    $iconHost.VerticalAlignment = 'Center'
    $iconHost.Tag = 'hit'
    $iconHost.Cursor = [System.Windows.Input.Cursors]::Hand
    $iconHost.ToolTip = '预览（不会标为已读）'
    $icon = New-ImAppIcon $appName
    $icon.HorizontalAlignment = 'Center'
    $icon.VerticalAlignment = 'Center'
    $iconHost.Child = $icon
    $iconClick = { Show-ImPreview -App $appName -Chat $chatName -Anchor 'strip' }.GetNewClosure()
    $iconHost.Add_MouseLeftButtonUp($iconClick)
    [void]$row.Children.Add($iconHost)

    $textPanel = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($textPanel, 1)
    $textPanel.Margin = '6,0,0,0'

    $line1 = New-Object System.Windows.Controls.Grid
    $chatColumn = New-Object System.Windows.Controls.ColumnDefinition
    $chatColumn.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $metaColumn = New-Object System.Windows.Controls.ColumnDefinition
    $metaColumn.Width = [System.Windows.GridLength]::Auto
    [void]$line1.ColumnDefinitions.Add($chatColumn)
    [void]$line1.ColumnDefinitions.Add($metaColumn)

    $chatBlock = New-Object System.Windows.Controls.TextBlock
    $chatBlock.Text = [string]$Item.Chat
    $chatBlock.FontSize = 12
    $chatBlock.FontWeight = 'Bold'
    $chatBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1F2937')
    $chatBlock.TextTrimming = 'CharacterEllipsis'
    $chatBlock.VerticalAlignment = 'Center'
    [void]$line1.Children.Add($chatBlock)

    $metaPanel = New-Object System.Windows.Controls.StackPanel
    $metaPanel.Orientation = 'Horizontal'
    $metaPanel.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($metaPanel, 1)

    $timeBlock = New-Object System.Windows.Controls.TextBlock
    $timeBlock.Text = [string]$Item.Time
    $timeBlock.FontSize = 10.5
    $timeBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $timeBlock.VerticalAlignment = 'Center'
    [void]$metaPanel.Children.Add($timeBlock)

    $pill = New-Object System.Windows.Controls.Border
    $pill.CornerRadius = '7'
    $pill.MinWidth = 15
    $pill.Height = 15
    $pill.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FA5151')
    $pill.Padding = [System.Windows.Thickness]::new(4, 0, 4, 0)
    $pill.Margin = [System.Windows.Thickness]::new(4, 0, 0, 0)
    $pill.VerticalAlignment = 'Center'
    $pillText = New-Object System.Windows.Controls.TextBlock
    $pillText.Text = Format-ImUnreadCount ([int]$Item.Unread)
    $pillText.FontSize = 9.5
    $pillText.FontWeight = 'Bold'
    $pillText.Foreground = [System.Windows.Media.Brushes]::White
    $pillText.HorizontalAlignment = 'Center'
    $pillText.VerticalAlignment = 'Center'
    $pill.Child = $pillText
    [void]$metaPanel.Children.Add($pill)
    [void]$line1.Children.Add($metaPanel)

    $line2 = New-Object System.Windows.Controls.TextBlock
    $line2.FontSize = 10.5
    $line2.TextTrimming = 'CharacterEllipsis'
    $line2.VerticalAlignment = 'Center'
    $sender = ([string]$Item.Sender).Trim()
    if ($sender -ne '') {
        $senderRun = New-Object System.Windows.Documents.Run
        $senderRun.Text = $sender + ': '
        $senderRun.FontWeight = 'SemiBold'
        $senderRun.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#4F46E5')
        [void]$line2.Inlines.Add($senderRun)
    }
    $previewRun = New-Object System.Windows.Documents.Run
    $previewRun.Text = [string]$Item.Preview
    $previewRun.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6475')
    [void]$line2.Inlines.Add($previewRun)

    [void]$textPanel.Children.Add($line1)
    [void]$textPanel.Children.Add($line2)
    [void]$row.Children.Add($textPanel)

    $minus = New-Object System.Windows.Controls.Border
    $minus.Width = 16
    $minus.Height = 16
    $minus.CornerRadius = '8'
    $minus.Background = [System.Windows.Media.Brushes]::Transparent
    $minus.VerticalAlignment = 'Center'
    $minus.Margin = [System.Windows.Thickness]::new(2, 0, 0, 0)
    $minus.Tag = 'hit'
    $minus.ToolTip = '移除这条'
    [System.Windows.Controls.Grid]::SetColumn($minus, 2)
    $minusText = New-Object System.Windows.Controls.TextBlock
    $minusText.Text = [char]0x2212
    $minusText.FontSize = 11
    $minusText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
    $minusText.HorizontalAlignment = 'Center'
    $minusText.VerticalAlignment = 'Center'
    $minus.Child = $minusText
    $minus.Add_MouseEnter({ param($s, $e) $s.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1A000000') })
    $minus.Add_MouseLeave({ param($s, $e) $s.Background = [System.Windows.Media.Brushes]::Transparent })
    $dismissKey = $appName + '|' + $chatName
    $dismissSig = ([string]$Item.Sender) + '|' + ([string]$Item.Preview) + '|' + ([string]$Item.Time)
    $minusClick = {
        Dismiss-ImStripRow -Key $dismissKey -Sig $dismissSig
    }.GetNewClosure()
    $minus.Add_MouseLeftButtonUp($minusClick)
    [void]$row.Children.Add($minus)
    return $row
}

function Rebuild-ImRows {
    param($Items)
    $script:imRows.Children.Clear()
    $list = @($Items)
    $shown = @($list | Select-Object -First 5)
    $index = 0
    foreach ($item in $shown) {
        $row = New-ImMessageRow $item
        if ($index -gt 0) { $row.Margin = '0,4,0,0' }
        [void]$script:imRows.Children.Add($row)
        $index++
    }
    if ($list.Count -gt 5) {
        $more = New-Object System.Windows.Controls.TextBlock
        $more.Text = ('还有 {0} 个会话有未读' -f ($list.Count - 5))
        $more.FontSize = 10.5
        $more.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5B6475')
        $more.Margin = '0,4,0,0'
        [void]$script:imRows.Children.Add($more)
    }
}

function Test-ElementInside {
    param($Node, $Ancestor)
    $cur = $Node -as [System.Windows.DependencyObject]
    while ($null -ne $cur) {
        if ($cur -eq $Ancestor) { return $true }
        $cur = [System.Windows.Media.VisualTreeHelper]::GetParent($cur)
    }
    return $false
}

function Test-StripInteractive {
    param($Element)
    $node = $Element -as [System.Windows.DependencyObject]
    while ($null -ne $node) {
        if ($node -is [System.Windows.FrameworkElement] -and $node.Tag -eq 'hit') { return $true }
        $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
    }
    return $false
}

function Get-StripVisibleImItems {
    param([object[]]$Items, [hashtable]$Dismissed)
    $kept = @{}
    if ($null -ne $Dismissed) {
        foreach ($k in @($Dismissed.Keys)) { $kept[$k] = $Dismissed[$k] }
    }
    $visible = @()
    $itemKeys = @{}
    foreach ($item in @($Items)) {
        if ($null -eq $item) { continue }
        $key = ([string]$item.App) + '|' + ([string]$item.Chat)
        $itemKeys[$key] = $true
        $sig = ([string]$item.Sender) + '|' + ([string]$item.Preview) + '|' + ([string]$item.Time)
        if ($kept.ContainsKey($key) -and [string]$kept[$key] -eq $sig) { continue }
        if ($kept.ContainsKey($key)) { $kept.Remove($key) }
        $visible += $item
    }
    foreach ($k in @($kept.Keys)) {
        if (-not $itemKeys.ContainsKey($k)) { $kept.Remove($k) }
    }
    return [pscustomobject]@{ Items = $visible; Dismissed = $kept }
}

function Dismiss-ImStripRow {
    param([string]$Key, [string]$Sig)
    $script:imDismissed[$Key] = $Sig
    Update-AiTasksDisplay
}

function Add-StripDragHandlers {
    param($Element, $OnSimpleClick)
    $Element.Add_PreviewMouseLeftButtonDown({
        if ($null -ne $script:stripDragBlocker -and (Test-ElementInside $_.OriginalSource $script:stripDragBlocker)) { return }
        $script:stripPointer.Down = $true
        $script:stripPointer.Dragged = $false
        $pos = $_.GetPosition($script:aiWindow)
        $script:stripPointer.X = $pos.X
        $script:stripPointer.Y = $pos.Y
    })
    $Element.Add_PreviewMouseMove({
        if (-not $script:stripPointer.Down) { return }
        if ($_.LeftButton -ne [System.Windows.Input.MouseButtonState]::Pressed) { return }
        $pos = $_.GetPosition($script:aiWindow)
        if ([math]::Abs($pos.X - $script:stripPointer.X) -gt 6 -or [math]::Abs($pos.Y - $script:stripPointer.Y) -gt 6) {
            $script:stripPointer.Dragged = $true
            $script:stripPointer.Down = $false
            $script:stripDragging = $true
            try { $script:aiWindow.DragMove() } catch {}
            $script:stripDragging = $false
            $settings.StripDocked = $false
            $settings.StripLeft = [math]::Round($script:aiWindow.Left, 1)
            $settings.StripTop = [math]::Round($script:aiWindow.Top, 1)
            Save-State
        }
    })
    $sp = $script:stripPointer
    $upHandler = {
        if ($sp.Down -and -not $sp.Dragged -and $null -ne $OnSimpleClick) { & $OnSimpleClick }
        $sp.Down = $false
        $sp.Dragged = $false
    }.GetNewClosure()
    $Element.Add_PreviewMouseLeftButtonUp($upHandler)
}

function New-StripHeader {
    $header = New-Object System.Windows.Controls.Border
    $header.Height = 16
    $header.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#01FFFFFF')
    $header.Tag = 'hit'
    $grid = New-Object System.Windows.Controls.Grid
    $leftCol = New-Object System.Windows.Controls.ColumnDefinition
    $leftCol.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $rightCol = New-Object System.Windows.Controls.ColumnDefinition
    $rightCol.Width = [System.Windows.GridLength]::Auto
    [void]$grid.ColumnDefinitions.Add($leftCol)
    [void]$grid.ColumnDefinitions.Add($rightCol)

    $left = New-Object System.Windows.Controls.StackPanel
    $left.Orientation = 'Horizontal'
    $left.VerticalAlignment = 'Center'
    $grip = New-Object System.Windows.Controls.TextBlock
    $grip.Text = ([string]([char]0x22EE) + [string]([char]0x22EE))
    $grip.FontSize = 10
    $grip.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#9AA3B2')
    $grip.VerticalAlignment = 'Center'
    [void]$left.Children.Add($grip)
    $title = New-Object System.Windows.Controls.TextBlock
    $title.Text = '小灵 · 实时'
    $title.FontSize = 10
    $title.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $title.VerticalAlignment = 'Center'
    $title.Margin = [System.Windows.Thickness]::new(4, 0, 0, 0)
    [void]$left.Children.Add($title)
    [void]$grid.Children.Add($left)

    $minBtn = New-Object System.Windows.Controls.Border
    $minBtn.Width = 16
    $minBtn.Height = 16
    $minBtn.CornerRadius = '8'
    $minBtn.Background = [System.Windows.Media.Brushes]::Transparent
    $minBtn.Tag = 'hit'
    $minBtn.ToolTip = '最小化'
    $minBtn.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($minBtn, 1)
    $minText = New-Object System.Windows.Controls.TextBlock
    $minText.Text = [char]0x2014
    $minText.FontSize = 11
    $minText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
    $minText.HorizontalAlignment = 'Center'
    $minText.VerticalAlignment = 'Center'
    $minBtn.Child = $minText
    $minBtn.Add_MouseEnter({ param($s, $e) $s.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1A000000') })
    $minBtn.Add_MouseLeave({ param($s, $e) $s.Background = [System.Windows.Media.Brushes]::Transparent })
    $minBtn.Add_MouseLeftButtonUp({ Set-StripMinimized $true; Save-State })
    $script:stripDragBlocker = $minBtn
    [void]$grid.Children.Add($minBtn)
    $header.Child = $grid
    Add-StripDragHandlers $header $null
    $script:stripLastClick = @{ T = [DateTime]::MinValue; X = 0.0; Y = 0.0 }
    $header.Add_PreviewMouseLeftButtonUp({
        $nowT = [DateTime]::UtcNow
        $pos = $_.GetPosition($script:aiWindow)
        $last = $script:stripLastClick
        $isDouble = (($nowT - $last.T).TotalMilliseconds -lt 450 -and [math]::Abs($pos.X - $last.X) -lt 8 -and [math]::Abs($pos.Y - $last.Y) -lt 8)
        $last.T = $nowT
        $last.X = $pos.X
        $last.Y = $pos.Y
        if ($isDouble) { Set-StripDocked $true; Save-State }
    })
    return $header
}

function New-StripPill {
    $pill = New-Object System.Windows.Controls.Border
    $pill.CornerRadius = '12'
    $pill.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E4EFE9')
    $pill.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#3328303C')
    $pill.BorderThickness = [System.Windows.Thickness]::new(1)
    $pill.Padding = [System.Windows.Thickness]::new(6, 3, 6, 3)
    $pill.Tag = 'hit'
    $pill.Cursor = [System.Windows.Input.Cursors]::Hand
    $pill.ToolTip = '还原信息条'
    $script:stripPillPanel = New-Object System.Windows.Controls.StackPanel
    $script:stripPillPanel.Orientation = 'Horizontal'
    $pill.Child = $script:stripPillPanel
    Add-StripDragHandlers $pill { Set-StripMinimized $false; Save-State }
    return $pill
}

function Update-StripPill {
    if ($null -eq $script:stripPillPanel) { return }
    $script:stripPillPanel.Children.Clear()
    $aiCount = 0
    if ([bool]$settings.ShowAiTasks -and $null -ne $sync) { $aiCount = @($sync.AiTasks).Count }
    $wcTotal = 0
    $fsTotal = 0
    $im = $null
    if ($null -ne $sync) { $im = $sync.ImUnread }
    if ($null -ne $im -and [bool]$settings.ShowImMessages) {
        $wcTotal = [int]$im.WeChat.Total
        $fsTotal = [int]$im.Feishu.Total
    }
    if ($aiCount -gt 0) {
        $aiText = New-Object System.Windows.Controls.TextBlock
        $aiText.Text = ('AI {0}' -f $aiCount)
        $aiText.FontSize = 10
        $aiText.FontWeight = 'SemiBold'
        $aiText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0D9488')
        $aiText.VerticalAlignment = 'Center'
        $aiText.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
        [void]$script:stripPillPanel.Children.Add($aiText)
    }
    foreach ($seg in @(@('WeChat', $wcTotal), @('Feishu', $fsTotal))) {
        $total = [int]$seg[1]
        if ($total -le 0) { continue }
        $box = New-Object System.Windows.Controls.StackPanel
        $box.Orientation = 'Horizontal'
        $box.VerticalAlignment = 'Center'
        $box.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
        $icon = New-ImAppIcon ([string]$seg[0])
        $icon.Width = 12
        $icon.Height = 12
        [void]$box.Children.Add($icon)
        $countText = New-Object System.Windows.Controls.TextBlock
        $countText.Text = Format-ImUnreadCount $total
        $countText.FontSize = 10
        $countText.FontWeight = 'Bold'
        $countText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#374151')
        $countText.VerticalAlignment = 'Center'
        $countText.Margin = [System.Windows.Thickness]::new(2, 0, 0, 0)
        [void]$box.Children.Add($countText)
        [void]$script:stripPillPanel.Children.Add($box)
    }
    $glyph = New-Object System.Windows.Controls.TextBlock
    $glyph.Text = [char]0x2922
    $glyph.FontSize = 11
    $glyph.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $glyph.VerticalAlignment = 'Center'
    [void]$script:stripPillPanel.Children.Add($glyph)
}

function Set-StripMinimized {
    param([bool]$Min)
    $script:stripMinimized = $Min
    if ($Min) {
        Update-StripPill
        $script:aiBody.Width = [double]::NaN
        $script:aiBody.Padding = [System.Windows.Thickness]::new(0)
        $script:aiBody.BorderThickness = [System.Windows.Thickness]::new(0)
        $script:aiBody.Background = [System.Windows.Media.Brushes]::Transparent
        $script:aiBody.Child = $script:stripPill
    } else {
        $script:aiBody.Width = 300
        $script:aiBody.Padding = [System.Windows.Thickness]::new(8, 6, 8, 6)
        $script:aiBody.BorderThickness = [System.Windows.Thickness]::new(1)
        $script:aiBody.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#D6F4F1EE')
        $script:aiBody.Child = $script:stripRows
    }
    if ($script:aiWindow -is [System.Windows.Window]) { $script:aiWindow.UpdateLayout() }
    Update-AiTasksPosition
}

function Set-StripDocked {
    param([bool]$Docked)
    $settings.StripDocked = $Docked
    if ($Docked) { $settings.StripLeft = $null; $settings.StripTop = $null }
    Update-AiTasksPosition
}

function Update-StripHitTest {
    if ($script:stripDragging) { return }
    if ($null -eq $script:aiWindow -or -not $script:aiWindow.IsVisible -or -not $script:aiWindow.IsLoaded -or $null -eq $script:aiBody) { return }
    $hwnd = [System.Windows.Interop.WindowInteropHelper]::new($script:aiWindow).EnsureHandle()
    $pt = [SpiritNative.Dpi+POINT]::new()
    if (-not [SpiritNative.Dpi]::GetCursorPos([ref]$pt)) { return }
    $rect = [SpiritNative.Dpi+RECT]::new()
    if (-not [SpiritNative.Dpi]::GetWindowRect($hwnd, [ref]$rect)) { return }
    $inside = ($pt.X -ge $rect.Left -and $pt.X -lt $rect.Right -and $pt.Y -ge $rect.Top -and $pt.Y -lt $rect.Bottom)
    $interactive = $false
    if ($inside) {
        $screenPt = [System.Windows.Point]::new([double]$pt.X, [double]$pt.Y)
        $elPt = $script:aiBody.PointFromScreen($screenPt)
        $hit = [System.Windows.Media.VisualTreeHelper]::HitTest($script:aiBody, $elPt)
        if ($null -ne $hit -and $null -ne $hit.VisualHit) {
            $interactive = Test-StripInteractive $hit.VisualHit
        }
    }
    $exStyle = [SpiritNative.Dpi]::GetWindowLongPtr($hwnd, -20).ToInt64()
    $hasTransparent = (($exStyle -band 0x20) -ne 0)
    if ($interactive -eq $hasTransparent) {
        if ($interactive) {
            [void][SpiritNative.Dpi]::SetWindowLongPtr($hwnd, -20, [IntPtr]($exStyle -band (-bnot 0x20)))
        } else {
            [void][SpiritNative.Dpi]::SetWindowLongPtr($hwnd, -20, [IntPtr]($exStyle -bor 0x20))
        }
    }
}

function Update-ImBadges {
    $im = $sync.ImUnread
    $wechatTotal = 0
    $feishuTotal = 0
    $wechatOk = $false
    $feishuOk = $false
    if ($null -ne $im) {
        $wechatOk = [bool]$im.WeChat.Available
        $wechatTotal = [int]$im.WeChat.Total
        $feishuOk = [bool]$im.Feishu.Available
        $feishuTotal = [int]$im.Feishu.Total
    }
    $showIm = [bool]$settings.ShowImMessages
    $wcBadge = Find 'WeChatHeadBadge'
    if ($null -ne $wcBadge) {
        if ($showIm -and $wechatOk -and $wechatTotal -gt 0) {
            $wcBadge.Visibility = 'Visible'
            (Find 'WeChatHeadCount').Text = Format-ImUnreadCount $wechatTotal
        } else {
            $wcBadge.Visibility = 'Collapsed'
        }
    }
    $fsBadge = Find 'FeishuHeadBadge'
    if ($null -ne $fsBadge) {
        if ($showIm -and $feishuOk -and $feishuTotal -gt 0) {
            $fsBadge.Visibility = 'Visible'
            (Find 'FeishuHeadCount').Text = Format-ImUnreadCount $feishuTotal
        } else {
            $fsBadge.Visibility = 'Collapsed'
        }
    }
}

function Initialize-ImPreviewWindow {
    $script:imPreviewOpen = $false
    $script:imPreviewApp = ''
    $script:imPreviewChat = ''
    $script:imPreviewAnchor = 'pet'
    $script:imPreviewSignature = ''
    $script:imPreviewPendingClose = $null
    $script:imPreviewWindow = New-Object System.Windows.Window
    $script:imPreviewWindow.Title = '小灵 · 未读预览'
    $script:imPreviewWindow.WindowStyle = 'None'
    $script:imPreviewWindow.ResizeMode = 'NoResize'
    $script:imPreviewWindow.AllowsTransparency = $true
    $script:imPreviewWindow.Background = [System.Windows.Media.Brushes]::Transparent
    $script:imPreviewWindow.SizeToContent = 'WidthAndHeight'
    $script:imPreviewWindow.ShowInTaskbar = $false
    $script:imPreviewWindow.ShowActivated = $true
    $script:imPreviewWindow.WindowStartupLocation = 'Manual'
    $script:imPreviewWindow.FontFamily = $window.FontFamily
    $script:imPreviewWindow.UseLayoutRounding = $true
    $script:imPreviewWindow.SnapsToDevicePixels = $true
    $script:imPreviewWindow.Topmost = $window.Topmost

    $script:imPreviewScale = [System.Windows.Media.ScaleTransform]::new(0.72, 0.72)
    $pvScale = 0.72
    if ($null -ne $script:scale) { $pvScale = [double]$script:scale }
    $body = New-Object System.Windows.Controls.Border
    $body.CornerRadius = '10'
    $body.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2F4F1EE')
    $body.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#5528303C')
    $body.BorderThickness = [System.Windows.Thickness]::new(1)
    $body.Padding = [System.Windows.Thickness]::new(10, 8, 10, 8)
    $body.Width = 400
    $body.LayoutTransform = $script:imPreviewScale

    $panel = New-Object System.Windows.Controls.StackPanel
    $header = New-Object System.Windows.Controls.Grid
    $titleCol = New-Object System.Windows.Controls.ColumnDefinition
    $titleCol.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $hintCol = New-Object System.Windows.Controls.ColumnDefinition
    $hintCol.Width = [System.Windows.GridLength]::Auto
    [void]$header.ColumnDefinitions.Add($titleCol)
    [void]$header.ColumnDefinitions.Add($hintCol)
    $titleBlock = New-Object System.Windows.Controls.TextBlock
    $titleBlock.Text = '未读预览'
    $titleBlock.FontSize = 13
    $titleBlock.FontWeight = 'Bold'
    $titleBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1F2937')
    $titleBlock.VerticalAlignment = 'Center'
    [void]$header.Children.Add($titleBlock)
    $hintBlock = New-Object System.Windows.Controls.TextBlock
    $hintBlock.Text = '不打开会话 · 对方不会看到已读'
    $hintBlock.FontSize = 10
    $hintBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $hintBlock.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($hintBlock, 1)
    [void]$header.Children.Add($hintBlock)
    $header.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8)
    [void]$panel.Children.Add($header)

    $script:imPreviewScroll = New-Object System.Windows.Controls.ScrollViewer
    $script:imPreviewScroll.VerticalScrollBarVisibility = 'Auto'
    $script:imPreviewScroll.HorizontalScrollBarVisibility = 'Disabled'
    $script:imPreviewScroll.MaxHeight = [math]::Round([System.Windows.SystemParameters]::WorkArea.Height * 0.7 / $pvScale)
    $script:imPreviewBody = New-Object System.Windows.Controls.StackPanel
    $script:imPreviewScroll.Content = $script:imPreviewBody
    [void]$panel.Children.Add($script:imPreviewScroll)
    $body.Child = $panel
    $script:imPreviewWindow.Content = $body

    $script:imPreviewWindow.Add_SizeChanged({ Update-ImPreviewPosition })
    $script:imPreviewWindow.Add_PreviewKeyDown({
        if ($_.Key -eq 'Escape') { Close-ImPreview }
    })
    $script:imPreviewWindow.Add_Deactivated({ Schedule-ImPreviewCloseCheck })
}

function New-ImPreviewChatHeader {
    param($Rec)
    $grid = New-Object System.Windows.Controls.Grid
    $iconCol = New-Object System.Windows.Controls.ColumnDefinition
    $iconCol.Width = [System.Windows.GridLength]::new(16)
    $nameCol = New-Object System.Windows.Controls.ColumnDefinition
    $nameCol.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $metaCol = New-Object System.Windows.Controls.ColumnDefinition
    $metaCol.Width = [System.Windows.GridLength]::Auto
    [void]$grid.ColumnDefinitions.Add($iconCol)
    [void]$grid.ColumnDefinitions.Add($nameCol)
    [void]$grid.ColumnDefinitions.Add($metaCol)

    $icon = New-ImAppIcon ([string]$Rec['App'])
    $icon.HorizontalAlignment = 'Center'
    $icon.VerticalAlignment = 'Center'
    [void]$grid.Children.Add($icon)

    $nameBlock = New-Object System.Windows.Controls.TextBlock
    $nameBlock.Text = [string]$Rec['Chat']
    $nameBlock.FontSize = 12.5
    $nameBlock.FontWeight = 'Bold'
    $nameBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1F2937')
    $nameBlock.TextTrimming = 'CharacterEllipsis'
    $nameBlock.VerticalAlignment = 'Center'
    $nameBlock.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0)
    [System.Windows.Controls.Grid]::SetColumn($nameBlock, 1)
    [void]$grid.Children.Add($nameBlock)

    $meta = New-Object System.Windows.Controls.StackPanel
    $meta.Orientation = 'Horizontal'
    $meta.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($meta, 2)
    $pill = New-Object System.Windows.Controls.Border
    $pill.CornerRadius = '7'
    $pill.MinWidth = 15
    $pill.Height = 15
    $pill.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FA5151')
    $pill.Padding = [System.Windows.Thickness]::new(4, 0, 4, 0)
    $pillText = New-Object System.Windows.Controls.TextBlock
    $pillText.Text = Format-ImUnreadCount ([int]$Rec['Unread'])
    $pillText.FontSize = 9.5
    $pillText.FontWeight = 'Bold'
    $pillText.Foreground = [System.Windows.Media.Brushes]::White
    $pillText.HorizontalAlignment = 'Center'
    $pillText.VerticalAlignment = 'Center'
    $pill.Child = $pillText
    [void]$meta.Children.Add($pill)
    $countBlock = New-Object System.Windows.Controls.TextBlock
    $entryCount = @($Rec['Entries']).Count
    $countBlock.Text = ('已记录 {0}/{1} 条' -f $entryCount, [int]$Rec['Unread'])
    $countBlock.FontSize = 10
    $countBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $countBlock.VerticalAlignment = 'Center'
    $countBlock.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0)
    [void]$meta.Children.Add($countBlock)
    [void]$grid.Children.Add($meta)
    return $grid
}

function New-ImPreviewEntryRow {
    param($Entry)
    $panel = New-Object System.Windows.Controls.StackPanel
    $panel.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
    $line1 = New-Object System.Windows.Controls.StackPanel
    $line1.Orientation = 'Horizontal'
    $timeText = '--:--:--'
    try {
        $seen = [long]$Entry['SeenUnix']
        $timeText = [DateTimeOffset]::FromUnixTimeSeconds($seen).LocalDateTime.ToString('HH:mm:ss')
    } catch {}
    $timeBlock = New-Object System.Windows.Controls.TextBlock
    $timeBlock.Text = $timeText
    $timeBlock.FontSize = 10
    $timeBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
    $timeBlock.VerticalAlignment = 'Center'
    [void]$line1.Children.Add($timeBlock)
    $sender = ([string]$Entry['Sender']).Trim()
    if ($sender -ne '') {
        $senderBlock = New-Object System.Windows.Controls.TextBlock
        $senderBlock.Text = $sender
        $senderBlock.FontSize = 11
        $senderBlock.FontWeight = 'SemiBold'
        $senderBlock.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#4F46E5')
        $senderBlock.VerticalAlignment = 'Center'
        $senderBlock.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0)
        [void]$line1.Children.Add($senderBlock)
    }
    [void]$panel.Children.Add($line1)
    $box = New-Object System.Windows.Controls.TextBox
    $box.Text = [string]$Entry['Text']
    $box.IsReadOnly = $true
    $box.BorderThickness = [System.Windows.Thickness]::new(0)
    $box.Background = [System.Windows.Media.Brushes]::Transparent
    $box.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#374151')
    $box.FontSize = 11.5
    $box.TextWrapping = 'Wrap'
    $box.Padding = [System.Windows.Thickness]::new(0)
    $box.Margin = [System.Windows.Thickness]::new(0, 1, 0, 0)
    $box.VerticalScrollBarVisibility = 'Disabled'
    $box.HorizontalScrollBarVisibility = 'Disabled'
    $box.IsTabStop = $false
    [void]$panel.Children.Add($box)
    return $panel
}

function New-ImPreviewChatSection {
    param($Rec)
    $section = New-Object System.Windows.Controls.StackPanel
    [void]$section.Children.Add((New-ImPreviewChatHeader $Rec))
    $entries = @($Rec['Entries'])
    $unread = [int]$Rec['Unread']
    if ($unread -gt $entries.Count) {
        $note = New-Object System.Windows.Controls.TextBlock
        $note.Text = ('更早的 {0} 条未能逐条记录（启动前或连发合并）' -f ($unread - $entries.Count))
        $note.FontSize = 10
        $note.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#B45309')
        $note.TextWrapping = 'Wrap'
        $note.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
        [void]$section.Children.Add($note)
    }
    foreach ($entry in $entries) {
        [void]$section.Children.Add((New-ImPreviewEntryRow $entry))
    }
    return $section
}

function Get-ImPreviewSignature {
    $history = $sync.ImHistory
    if ($null -eq $history) { return '' }
    $parts = @()
    foreach ($key in @($history.Keys | Sort-Object)) {
        $rec = $history[$key]
        if ($null -eq $rec) { continue }
        $ents = @($rec['Entries'])
        $seenList = (($ents | ForEach-Object { [long]$_.SeenUnix }) -join ',')
        $parts += ($key + '|U' + [int]$rec['Unread'] + '|C' + $ents.Count + '|' + $seenList)
    }
    if ($parts.Count -eq 0) { return '' }
    return ($script:imPreviewApp + '|' + $script:imPreviewChat + '::' + ($parts -join ';'))
}

function Update-ImPreviewContent {
    $body = $script:imPreviewBody
    $body.Children.Clear()
    $history = $sync.ImHistory
    $rows = @()
    if ($null -ne $history) {
        foreach ($key in @($history.Keys)) {
            $rec = $history[$key]
            if ($null -eq $rec) { continue }
            $ents = @($rec['Entries'])
            $newest = 0
            if ($ents.Count -gt 0) { try { $newest = [long]$ents[$ents.Count - 1]['SeenUnix'] } catch { $newest = 0 } }
            $app = [string]$rec['App']
            if ($app -eq '') { $app = ([string]$key -split '\|', 2)[0] }
            $chatFilter = [string]$script:imPreviewChat
            if ($chatFilter -ne '' -and -not ($app -eq [string]$script:imPreviewApp -and [string]$rec['Chat'] -eq $chatFilter)) { continue }
            $rows += ,([pscustomobject]@{ Rec = $rec; App = $app; Newest = $newest })
        }
    }
    if ($script:imPreviewApp -eq 'WeChat') {
        $order = @{ WeChat = 0; Feishu = 1 }
    } else {
        $order = @{ WeChat = 1; Feishu = 0 }
    }
    $sorted = @($rows | Sort-Object @{ Expression = { $order[$_.App] }; Ascending = $true }, @{ Expression = { $_.Newest }; Descending = $true })
    if ($sorted.Count -eq 0) {
        $empty = New-Object System.Windows.Controls.TextBlock
        $empty.Text = '暂无未读消息'
        $empty.FontSize = 12
        $empty.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A94A6')
        $empty.HorizontalAlignment = 'Center'
        $empty.Margin = [System.Windows.Thickness]::new(0, 24, 0, 24)
        [void]$body.Children.Add($empty)
        return
    }
    $first = $true
    foreach ($r in $sorted) {
        if (-not $first) {
            $divider = New-Object System.Windows.Controls.Border
            $divider.Height = 1
            $divider.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#18000000')
            $divider.Margin = [System.Windows.Thickness]::new(0, 8, 0, 4)
            [void]$body.Children.Add($divider)
        }
        [void]$body.Children.Add((New-ImPreviewChatSection $r.Rec))
        $first = $false
    }
}

function Update-ImPreview {
    if (-not $script:imPreviewOpen -or $null -eq $script:imPreviewWindow) { return }
    $sig = Get-ImPreviewSignature
    if ($sig -eq $script:imPreviewSignature) { return }
    $script:imPreviewSignature = $sig
    $offset = 0.0
    if ($null -ne $script:imPreviewScroll) { $offset = [double]$script:imPreviewScroll.VerticalOffset }
    Update-ImPreviewContent
    if ($null -ne $script:imPreviewScroll) {
        $cb = [System.Windows.Threading.DispatcherOperationCallback]{
            param($o)
            if ($null -ne $script:imPreviewScroll) { $script:imPreviewScroll.ScrollToVerticalOffset([double]$o) }
            return $null
        }
        [void]$script:imPreviewWindow.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, $cb, $offset)
    }
}

function Update-ImPreviewPosition {
    if ($null -eq $script:imPreviewWindow -or -not $script:imPreviewWindow.IsLoaded -or -not $script:imPreviewWindow.IsVisible) { return }
    $useStrip = ($script:imPreviewAnchor -eq 'strip' -and $null -ne $script:aiWindow -and $script:aiWindow.IsLoaded -and $script:aiWindow.IsVisible)
    if ($useStrip) {
        $anchorHandle = [System.Windows.Interop.WindowInteropHelper]::new($script:aiWindow).EnsureHandle()
    } else {
        $anchorHandle = [System.Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
    }
    $pvHandle = [System.Windows.Interop.WindowInteropHelper]::new($script:imPreviewWindow).EnsureHandle()
    $anchorRect = [SpiritNative.Dpi+RECT]::new()
    $pvRect = [SpiritNative.Dpi+RECT]::new()
    if (-not [SpiritNative.Dpi]::GetWindowRect($anchorHandle, [ref]$anchorRect)) { return }
    if (-not [SpiritNative.Dpi]::GetWindowRect($pvHandle, [ref]$pvRect)) { return }
    $dpi = [SpiritNative.Dpi]::GetDpiForWindow($pvHandle)
    if ($dpi -lt 96) { $dpi = 96 }
    $gap = [int][math]::Ceiling(4 * $dpi / 96.0)
    $pvWidth = $pvRect.Right - $pvRect.Left
    $pvHeight = $pvRect.Bottom - $pvRect.Top
    $x = $anchorRect.Right - $pvWidth
    $y = $anchorRect.Bottom + $gap
    if ($useStrip) {
        $wa = [System.Windows.Forms.Screen]::FromHandle($anchorHandle).WorkingArea
        if (($y + $pvHeight) -gt $wa.Bottom) {
            $y = $anchorRect.Top - $pvHeight - $gap
        }
        if ($x -lt $wa.Left) { $x = $wa.Left }
        if (($x + $pvWidth) -gt $wa.Right) { $x = $wa.Right - $pvWidth }
        if ($x -lt $wa.Left) { $x = $wa.Left }
        if ($y -lt $wa.Top) { $y = $wa.Top }
    }
    [void][SpiritNative.Dpi]::SetWindowPos($pvHandle, [IntPtr]::Zero, $x, $y, 0, 0, 0x15)
}

function Close-ImPreview {
    $script:imPreviewOpen = $false
    $script:imPreviewApp = ''
    $script:imPreviewChat = ''
    $script:imPreviewAnchor = 'pet'
    if ($null -ne $script:imPreviewPendingClose) { try { $script:imPreviewPendingClose.Stop() } catch {} }
    if ($null -ne $script:imPreviewWindow -and $script:imPreviewWindow.IsVisible) { $script:imPreviewWindow.Hide() }
    Update-AiTasksDisplay
}

function Show-ImPreview {
    param([string]$App, [string]$Chat = '', [string]$Anchor = 'pet')
    if ($script:imPreviewOpen -and $script:imPreviewApp -eq $App -and $script:imPreviewChat -eq $Chat) { Close-ImPreview; return }
    $script:imPreviewApp = $App
    $script:imPreviewChat = $Chat
    $script:imPreviewAnchor = $Anchor
    $script:imPreviewOpen = $true
    Set-Expanded $false
    Update-ImPreviewContent
    $script:imPreviewSignature = Get-ImPreviewSignature
    if ($null -eq $script:imPreviewWindow.Owner -and $window.IsVisible) { $script:imPreviewWindow.Owner = $window }
    if (-not $script:imPreviewWindow.IsVisible) {
        $script:imPreviewWindow.Show()
    } else {
        try { $script:imPreviewWindow.Activate() } catch {}
    }
    Update-ImPreviewPosition
}

function Toggle-ImPreview {
    param([string]$App)
    Show-ImPreview -App $App
}

function Schedule-ImPreviewCloseCheck {
    if ($null -eq $script:imPreviewWindow) { return }
    if ($null -ne $script:imPreviewPendingClose) { try { $script:imPreviewPendingClose.Stop() } catch {} }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:imPreviewPendingClose = $timer
    $timer.Add_Tick({
        $t = $script:imPreviewPendingClose
        if ($null -ne $t) { try { $t.Stop() } catch {} }
        if ($script:imPreviewOpen -and $null -ne $script:imPreviewWindow -and $script:imPreviewWindow.IsLoaded -and -not $script:imPreviewWindow.IsActive) { Close-ImPreview }
    })
    $timer.Start()
}

function Invoke-PetBarClick {
    param($Source)
    if (Test-Inside $Source 'WeChatHeadBadge') { Toggle-ImPreview 'WeChat'; return }
    if (Test-Inside $Source 'FeishuHeadBadge') { Toggle-ImPreview 'Feishu'; return }
    Close-ImPreview
    Set-Expanded (-not $script:expanded)
}

function Update-AiTasksPosition {
    if ($script:stripDragging) { return }
    if ($null -eq $script:aiWindow -or -not $script:aiWindow.IsLoaded -or -not $script:aiWindow.IsVisible) { return }
    $petHandle = [System.Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
    $aiHandle = [System.Windows.Interop.WindowInteropHelper]::new($script:aiWindow).EnsureHandle()
    $petRect = [SpiritNative.Dpi+RECT]::new()
    $aiRect = [SpiritNative.Dpi+RECT]::new()
    if (-not [SpiritNative.Dpi]::GetWindowRect($petHandle, [ref]$petRect)) { return }
    if (-not [SpiritNative.Dpi]::GetWindowRect($aiHandle, [ref]$aiRect)) { return }
    $dpi = [SpiritNative.Dpi]::GetDpiForWindow($aiHandle)
    if ($dpi -lt 96) { $dpi = 96 }
    $gap = [int][math]::Ceiling(4 * $dpi / 96.0)
    $aiWidth = $aiRect.Right - $aiRect.Left
    $aiHeight = $aiRect.Bottom - $aiRect.Top
    if ([bool]$settings.StripDocked) {
        $x = $petRect.Right - $aiWidth
        $y = $petRect.Bottom + $gap
    } else {
        $x = $aiRect.Left
        $y = $aiRect.Top
        $wa = [System.Windows.Forms.Screen]::FromHandle($aiHandle).WorkingArea
        $outside = ($x -lt $wa.Left) -or ($y -lt $wa.Top) -or ($x + $aiWidth -gt $wa.Right) -or ($y + $aiHeight -gt $wa.Bottom)
        if ($outside) {
            $maxX = $wa.Right - $aiWidth
            if ($maxX -lt $wa.Left) { $maxX = $wa.Left }
            $maxY = $wa.Bottom - $aiHeight
            if ($maxY -lt $wa.Top) { $maxY = $wa.Top }
            $x = [math]::Max($wa.Left, [math]::Min($x, $maxX))
            $y = [math]::Max($wa.Top, [math]::Min($y, $maxY))
        }
    }
    if ($aiRect.Left -eq $x -and $aiRect.Top -eq $y) { return }
    [void][SpiritNative.Dpi]::SetWindowPos($aiHandle, [IntPtr]::Zero, $x, $y, 0, 0, 0x15)
}

function Update-AiTasksDisplay {
    if ($null -eq $script:aiWindow) { return }
    $tasks = @($sync.AiTasks)
    $aiItems = @()
    if ([bool]$settings.ShowAiTasks) { $aiItems = @($tasks) }
    $imAll = @()
    $im = $sync.ImUnread
    if ($null -ne $im) {
        $imAll = @((@($im.WeChat.Items) + @($im.Feishu.Items)) | Where-Object { [int]$_.Unread -gt 0 })
    }
    $vis = Get-StripVisibleImItems -Items $imAll -Dismissed $script:imDismissed
    $script:imDismissed = $vis.Dismissed
    $imItems = @()
    if ([bool]$settings.ShowImMessages) { $imItems = @($vis.Items) }
    $aiShown = @($aiItems | Select-Object -First 6)
    $imShown = @($imItems | Select-Object -First 5)
    $hideForPreview = ($script:imPreviewOpen -and $script:imPreviewAnchor -eq 'pet')
    $wantVisible = (($aiShown.Count -gt 0) -or ($imShown.Count -gt 0)) -and (-not $script:expanded) -and (-not $hideForPreview)
    if (-not $wantVisible) {
        if ($script:aiWindow.IsVisible) { $script:aiWindow.Hide() }
        return
    }
    $aiSig = ($aiShown | ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f $_.Agent, $_.Id, $_.Title, $_.Project, $_.Step }) -join ';'
    $imSig = ($imShown | ForEach-Object { '{0}|{1}|{2}|{3}|{4}|{5}' -f $_.App, $_.Chat, $_.Sender, $_.Preview, $_.Time, $_.Unread }) -join ';'
    $signature = '{0}|{1}|{2}#{3}|{4}|{5}' -f $tasks.Count, $aiSig, ([bool]$settings.ShowAiTasks), $imItems.Count, $imSig, ([bool]$settings.ShowImMessages)
    if ($signature -ne $script:aiTaskSignature) {
        $script:aiTaskSignature = $signature
        Rebuild-AiTaskRows $aiItems
        Rebuild-ImRows $imItems
        Update-StripPill
    } else {
        for ($i = 0; $i -lt $script:aiElapsedControls.Count -and $i -lt $aiShown.Count; $i++) {
            Set-AiTaskElapsed $script:aiElapsedControls[$i] $aiShown[$i]
        }
    }
    if ($aiShown.Count -gt 0 -and $imShown.Count -gt 0) {
        $script:imDivider.Visibility = 'Visible'
    } else {
        $script:imDivider.Visibility = 'Collapsed'
    }
    if (-not $script:aiWindow.IsVisible) {
        if (-not $window.IsVisible) { return }
        if ($null -eq $script:aiWindow.Owner) { $script:aiWindow.Owner = $window }
        $script:aiWindow.Show()
        Update-AiTasksPosition
    }
}

Initialize-AiWindow
Initialize-ImPreviewWindow

$settings = @{ Left = $null; Top = $null; Topmost = $true; Expanded = $false; Scale = 0.72; ShowAiTasks = $true; ShowImMessages = $false; StripDocked = $true; StripMinimized = $false; StripLeft = $null; StripTop = $null }
$settings.StartWithLayout = $true
if (Test-Path $statePath) {
    try {
        $saved = Get-Content -Path $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $settings.Left = $saved.Left
        $settings.Top = $saved.Top
        if ($saved.StartWithLayout -is [bool]) { $settings.StartWithLayout = $saved.StartWithLayout }
        if ($null -ne $saved.Topmost) { $settings.Topmost = [bool]$saved.Topmost }
        # Start compact on every launch; the remaining data is click-to-open.
        if ($null -ne $saved.Scale) { $settings.Scale = [double]$saved.Scale }
        if ($null -ne $saved.ShowAiTasks) { $settings.ShowAiTasks = [bool]$saved.ShowAiTasks }
        if ($null -ne $saved.ShowImMessages) { $settings.ShowImMessages = [bool]$saved.ShowImMessages }
        if ($null -ne $saved.StripDocked) { $settings.StripDocked = [bool]$saved.StripDocked }
        if ($null -ne $saved.StripMinimized) { $settings.StripMinimized = [bool]$saved.StripMinimized }
        if ($null -ne $saved.StripLeft) { $settings.StripLeft = [double]$saved.StripLeft }
        if ($null -ne $saved.StripTop) { $settings.StripTop = [double]$saved.StripTop }
    } catch {}
}

$window.Topmost = [bool]$settings.Topmost
(Find 'MenuTopmost').IsChecked = $window.Topmost
Set-Expanded ([bool]$settings.Expanded)
if (-not [bool]$settings.StripDocked -and $null -ne $settings.StripLeft -and $null -ne $settings.StripTop) {
    try {
        $script:aiWindow.Left = [double]$settings.StripLeft
        $script:aiWindow.Top = [double]$settings.StripTop
    } catch {}
}
if ([bool]$settings.StripMinimized) { Set-StripMinimized $true }

$script:scale = 0.72
$script:scaleLock = $false
function Set-PetScale {
    param([double]$Value)
    $Value = [math]::Round($Value, 2)
    if ($Value -lt 0.1) { $Value = 0.1 }
    if ($Value -gt 1.4) { $Value = 1.4 }
    $script:scale = $Value
    $rootScale = Find 'RootScale'
    $rootScale.ScaleX = [Math]::Min(1.0, $Value)
    $rootScale.ScaleY = [Math]::Min(1.0, $Value)
    $detailsScale.ScaleX = $Value
    $detailsScale.ScaleY = $Value
    if ($null -ne $script:aiScale) {
        $script:aiScale.ScaleX = $Value
        $script:aiScale.ScaleY = $Value
    }
    if ($null -ne $script:imPreviewScale) {
        $script:imPreviewScale.ScaleX = $Value
        $script:imPreviewScale.ScaleY = $Value
    }
    if ($null -ne $script:imPreviewScroll) {
        $script:imPreviewScroll.MaxHeight = [math]::Round([System.Windows.SystemParameters]::WorkArea.Height * 0.7 / $Value)
    }
    $pct = [int][math]::Round($Value * 100, 0)
    (Find 'SizeVal').Text = ('{0}%' -f $pct)
    $slider = Find 'SizeSlider'
    if ([math]::Abs($slider.Value - $pct) -ge 1) {
        $script:scaleLock = $true
        $slider.Value = $pct
        $script:scaleLock = $false
    }
    if ($script:expanded) { Update-DetailsPosition }
}

function Save-State {
    $stripLeft = $settings.StripLeft
    $stripTop = $settings.StripTop
    if (-not [bool]$settings.StripDocked -and $null -ne $script:aiWindow -and $script:aiWindow.IsLoaded) {
        $sl = $script:aiWindow.Left
        $st = $script:aiWindow.Top
        if (-not [double]::IsNaN($sl)) { $stripLeft = [math]::Round($sl, 1) }
        if (-not [double]::IsNaN($st)) { $stripTop = [math]::Round($st, 1) }
    }
    $payload = @{
        Left     = [math]::Round($window.Left, 1)
        Top      = [math]::Round($window.Top, 1)
        Topmost  = [bool]$window.Topmost
        StartWithLayout = [bool]$settings.StartWithLayout
        Expanded = [bool]$script:expanded
        Scale    = $script:scale
        ShowAiTasks = [bool]$settings.ShowAiTasks
        ShowImMessages = [bool]$settings.ShowImMessages
        StripDocked = [bool]$settings.StripDocked
        StripMinimized = [bool]$script:stripMinimized
        StripLeft = $stripLeft
        StripTop = $stripTop
    }
    ($payload | ConvertTo-Json) | Set-Content -Path $statePath -Encoding UTF8
}

function Move-ToCorner {
    if ($pointer.Down) { return }
    $helper = [System.Windows.Interop.WindowInteropHelper]::new($window)
    $hwnd = $helper.EnsureHandle()
    $screen = [System.Windows.Forms.Screen]::FromHandle($hwnd)
    $bounds = $screen.Bounds
    $rect = [SpiritNative.Dpi+RECT]::new()
    if (-not [SpiritNative.Dpi]::GetWindowRect($hwnd, [ref]$rect)) { return }
    $width = $rect.Right - $rect.Left
    $height = $rect.Bottom - $rect.Top
    if ($width -lt 20 -or $height -lt 20) { return }
    $dpi = [SpiritNative.Dpi]::GetDpiForWindow($hwnd)
    if ($dpi -lt 96) { $dpi = 96 }
    $barHeight = [int](32 * $dpi / 96.0)
    $x = [math]::Max($bounds.Left, $bounds.Right - $width - [int](8 * $dpi / 96.0))
    $y = $bounds.Top + [int](($barHeight - $height) / 2)
    if ($y -lt $bounds.Top) { $y = $bounds.Top }
    if ([math]::Abs($rect.Left - $x) -le 2 -and [math]::Abs($rect.Top - $y) -le 2) { return }
    [void][SpiritNative.Dpi]::SetWindowPos($hwnd, [IntPtr](-1), $x, $y, 0, 0, 0x0011)
    $window.Topmost = $true
}

function Test-OnScreen {
    $helper = [System.Windows.Interop.WindowInteropHelper]::new($window)
    $hwnd = $helper.Handle
    if ($hwnd -eq [IntPtr]::Zero) { return $true }
    $dpi = [SpiritNative.Dpi]::GetDpiForWindow($hwnd)
    if ($dpi -lt 96) { $dpi = 96 }
    $scale = $dpi / 96.0
    $x = [int]($window.Left * $scale + 40)
    $y = [int]($window.Top * $scale + 40)
    foreach ($screen in [System.Windows.Forms.Screen]::AllScreens) {
        if ($screen.WorkingArea.Contains($x, $y)) { return $true }
    }
    return $false
}

$pointer = @{ Down = $false; Dragged = $false; X = 0; Y = 0 }
$anim = @{ Tick = 0; Blink = 0; NextBlink = 90; Mood = '' }
$diskStamp = ''
$script:vpnStamp = ''

function New-StarPoints {
    param([double]$CenterX, [double]$CenterY, [double]$Outer, [double]$Inner)
    $points = New-Object System.Windows.Media.PointCollection
    for ($i = 0; $i -lt 10; $i++) {
        $angle = (-90 + ($i * 36)) * [math]::PI / 180
        $radius = $Outer
        if ($i % 2 -eq 1) { $radius = $Inner }
        $x = $CenterX + ($radius * [math]::Cos($angle))
        $y = $CenterY + ($radius * [math]::Sin($angle))
        $points.Add((New-Object System.Windows.Point $x, $y))
    }
    return ,$points
}

function Add-FlagStar {
    param($Canvas, [double]$CenterX, [double]$CenterY, [double]$Outer, [double]$Inner, [string]$Color = '#FFDE00')
    $star = New-Object System.Windows.Shapes.Polygon
    $star.Points = New-StarPoints $CenterX $CenterY $Outer $Inner
    $star.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
    [void]$Canvas.Children.Add($star)
}

function Add-FlagRect {
    param($Canvas, [double]$X, [double]$Y, [double]$Width, [double]$Height, [string]$Color)
    $rect = New-Object System.Windows.Shapes.Rectangle
    $rect.Width = $Width
    $rect.Height = $Height
    $rect.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
    [System.Windows.Controls.Canvas]::SetLeft($rect, $X)
    [System.Windows.Controls.Canvas]::SetTop($rect, $Y)
    [void]$Canvas.Children.Add($rect)
}

function Add-FlagEllipse {
    param($Canvas, [double]$CenterX, [double]$CenterY, [double]$Width, [double]$Height, [string]$Color, [double]$Angle)
    $dot = New-Object System.Windows.Shapes.Ellipse
    $dot.Width = $Width
    $dot.Height = $Height
    $dot.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
    $dot.RenderTransformOrigin = '0.5,0.5'
    $turn = New-Object System.Windows.Media.RotateTransform
    $turn.Angle = $Angle
    $dot.RenderTransform = $turn
    [System.Windows.Controls.Canvas]::SetLeft($dot, ($CenterX - ($Width / 2)))
    [System.Windows.Controls.Canvas]::SetTop($dot, ($CenterY - ($Height / 2)))
    [void]$Canvas.Children.Add($dot)
}

function Set-FlagSize {
    param($HostBox, $Canvas)
    $HostBox.Width = 22
    $HostBox.Height = 15
    $HostBox.Background = [System.Windows.Media.Brushes]::Transparent
    $Canvas.Width = 22
    $Canvas.Height = 15
}

function Draw-OfficeIcon {
    param($Canvas)
    $Canvas.Children.Clear()
    $Canvas.Width = 22
    $Canvas.Height = 15
    $body = New-Object System.Windows.Shapes.Rectangle
    $body.Width = 16
    $body.Height = 12
    $body.RadiusX = 1
    $body.RadiusY = 1
    $body.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#7DD3FC')
    [System.Windows.Controls.Canvas]::SetLeft($body, 3)
    [System.Windows.Controls.Canvas]::SetTop($body, 2)
    [void]$Canvas.Children.Add($body)
    $spots = @(
        @(5, 4), @(10, 4), @(5, 8), @(10, 8)
    )
    foreach ($spot in $spots) {
        $win = New-Object System.Windows.Shapes.Rectangle
        $win.Width = 3
        $win.Height = 2
        $win.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0F172A')
        [System.Windows.Controls.Canvas]::SetLeft($win, $spot[0])
        [System.Windows.Controls.Canvas]::SetTop($win, $spot[1])
        [void]$Canvas.Children.Add($win)
    }
}

function Draw-PlaceIcon {
    param($Canvas, [string]$Code, [string]$Kind)
    $Canvas.Children.Clear()
    $Canvas.Width = 22
    $Canvas.Height = 15
    if ($Kind -eq 'office') {
        Draw-OfficeIcon $Canvas
        return
    }
    if ($Code -eq 'HK') {
        Add-FlagRect $Canvas 0 0 22 15 '#DE2910'
        for ($i = 0; $i -lt 5; $i++) {
            $angle = -90 + ($i * 72)
            $rad = $angle * [math]::PI / 180
            $px = 11 + (2.3 * [math]::Cos($rad))
            $py = 7.5 + (2.3 * [math]::Sin($rad))
            Add-FlagEllipse $Canvas $px $py 4.2 1.7 '#FFFFFF' $angle
        }
        Add-FlagEllipse $Canvas 11 7.5 1.6 1.6 '#DE2910' 0
    } elseif ($Code -eq 'MO') {
        Add-FlagRect $Canvas 0 0 22 15 '#067662'
        for ($i = 0; $i -lt 5; $i++) {
            $angle = -90 + ($i * 72)
            $rad = $angle * [math]::PI / 180
            $px = 11 + (1.8 * [math]::Cos($rad))
            $py = 6.2 + (1.6 * [math]::Sin($rad))
            Add-FlagEllipse $Canvas $px $py 3.4 1.5 '#FFFFFF' $angle
        }
        Add-FlagRect $Canvas 4 11.2 14 1.3 '#F7D117'
    } elseif ($Code -eq 'TW') {
        Add-FlagRect $Canvas 0 0 22 15 '#FE0000'
        Add-FlagRect $Canvas 0 0 12 8 '#000095'
        Add-FlagEllipse $Canvas 6 4 5.2 5.2 '#FFFFFF' 0
        Add-FlagStar $Canvas 6 4 2.5 0.9 '#FFFFFF'
    } elseif ($Code -eq 'CN') {
        Add-FlagRect $Canvas 0 0 22 15 '#DE2910'
        Add-FlagStar $Canvas 4.6 3.8 2.2 0.85
        Add-FlagStar $Canvas 9.2 1.7 0.85 0.34
        Add-FlagStar $Canvas 11.0 3.4 0.85 0.34
        Add-FlagStar $Canvas 11.0 5.8 0.85 0.34
        Add-FlagStar $Canvas 9.2 7.5 0.85 0.34
    }
}

$window.Add_PreviewMouseLeftButtonDown({
    $src = $_.OriginalSource -as [System.Windows.DependencyObject]
    $node = $src
    while ($node) {
        if ($node -is [System.Windows.Controls.Button] -or $node -is [System.Windows.Controls.Slider] -or $node -is [System.Windows.Controls.Primitives.Thumb] -or $node -is [System.Windows.Controls.Primitives.Track]) { return }
        $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
    }
    $pointer.Down = $true
    $pointer.Dragged = $false
    $pos = $_.GetPosition($window)
    $pointer.X = $pos.X
    $pointer.Y = $pos.Y
})

$window.Add_PreviewMouseMove({
    if (-not $pointer.Down) { return }
    if ($_.LeftButton -ne [System.Windows.Input.MouseButtonState]::Pressed) { return }
    $pos = $_.GetPosition($window)
    if ([math]::Abs($pos.X - $pointer.X) -gt 6 -or [math]::Abs($pos.Y - $pointer.Y) -gt 6) {
        $pointer.Dragged = $true
        $pointer.Down = $false
        try { $window.DragMove() } catch {}
        Save-State
    }
})

function Test-Inside {
    param($Source, $name)
    $node = $Source -as [System.Windows.DependencyObject]
    $target = Find $name
    while ($node) {
        if ($node -eq $target) { return $true }
        $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
    }
    return $false
}

$script:diskOpen = $false
function Toggle-DiskDetails {
    $script:diskOpen = -not $script:diskOpen
    if ($script:diskOpen) { (Find 'DiskHost').Visibility = 'Visible' }
    else { (Find 'DiskHost').Visibility = 'Collapsed' }
    $script:diskStamp = ''
}

$window.Add_PreviewMouseLeftButtonUp({
    if ($pointer.Down -and -not $pointer.Dragged) {
        Invoke-PetBarClick $_.OriginalSource
        Save-State
    }
    $pointer.Down = $false
})
$detailsWindow.Add_MouseLeftButtonUp({
    if (Test-Inside $_.OriginalSource 'DiskRow') { Toggle-DiskDetails }
})
$detailsWindow.Add_SizeChanged({ Update-DetailsPosition })
$window.Add_LocationChanged({ Update-DetailsPosition })
$window.Add_LocationChanged({ Update-AiTasksPosition })
$window.Add_LocationChanged({ Update-ImPreviewPosition })
$detailsWindow.Add_Closing({
    if (-not $script:closing) {
        $_.Cancel = $true
        Set-Expanded $false
        Save-State
    }
})

(Find 'CloseBtn').ToolTip = '收起详情'
(Find 'CloseBtn').Add_Click({ Set-Expanded $false; Save-State })
(Find 'MenuExit').Add_Click({ $window.Close() })
(Find 'MenuPanel').Add_Click({ Set-Expanded (-not $script:expanded); Save-State })
(Find 'MenuSmaller').Add_Click({ Set-PetScale ($script:scale - 0.08); Save-State })
(Find 'MenuLarger').Add_Click({ Set-PetScale ($script:scale + 0.08); Save-State })
(Find 'SizeSlider').Add_ValueChanged({
    if ($script:scaleLock) { return }
    Set-PetScale ((Find 'SizeSlider').Value / 100.0)
    Save-State
})
$scaleWheelHandler = {
    param($sender, $eventArgs)
    # A tall details card scrolls normally; the pet wheel still controls size.
    if ($sender -eq $detailsWindow -and $detailsViewport.ScrollableHeight -gt 0) { return }
    $step = 0.06
    if ($eventArgs.Delta -lt 0) { $step = -0.06 }
    Set-PetScale ($script:scale + $step)
    Save-State
    $eventArgs.Handled = $true
}
$window.Add_PreviewMouseWheel($scaleWheelHandler)
$detailsWindow.Add_PreviewMouseWheel($scaleWheelHandler)
Set-PetScale 1
(Find 'MenuQuotaRefresh').Add_Click({ $sync.QuotaRefreshRequested = $true })
(Find 'MenuQuotaSettings').Add_Click({
    try {
        . $quotaSettingsLib
        $changed = Show-SpiritQuotaSettings -Owner $window -StateDir $stateDir
        if ($changed) { $sync.QuotaRefreshRequested = $true }
    } catch {
        [void][System.Windows.MessageBox]::Show($window, '额度设置无法打开，请检查模块文件后重启。', '小灵 · 额度设置')
    }
})
(Find 'MenuTopmost').Add_Click({
    $window.Topmost = [bool](Find 'MenuTopmost').IsChecked
    $detailsWindow.Topmost = $window.Topmost
    if ($null -ne $script:aiWindow) { $script:aiWindow.Topmost = $window.Topmost }
    if ($null -ne $script:imPreviewWindow) { $script:imPreviewWindow.Topmost = $window.Topmost }
    Save-State
})
(Find 'MenuAiTasks').Add_Click({
    $settings.ShowAiTasks = [bool](Find 'MenuAiTasks').IsChecked
    Update-AiTasksDisplay
    Save-State
})
(Find 'MenuAiTasks').IsChecked = [bool]$settings.ShowAiTasks
(Find 'MenuImMessages').Add_Click({
    $settings.ShowImMessages = [bool](Find 'MenuImMessages').IsChecked
    $sync.ImEnabled = $settings.ShowImMessages
    Start-SpiritImIfNeeded
    Update-ImBadges
    Update-AiTasksDisplay
    Save-State
})
$sync.ImEnabled = [bool]$settings.ShowImMessages
    Start-SpiritImIfNeeded
(Find 'MenuImMessages').IsChecked = [bool]$settings.ShowImMessages
(Find 'MenuStripDock').Add_Click({
    Set-StripDocked $true
    Save-State
})
(Find 'MenuStartup').Add_Click({
    $want = [bool](Find 'MenuStartup').IsChecked
    if ($usesLayoutStartup) {
        $settings.StartWithLayout = $want
        Save-State
        return
    }
    if ($want) {
        $shell = New-Object -ComObject WScript.Shell
        $link = $shell.CreateShortcut($startupLink)
        $link.TargetPath = (Get-Command powershell.exe).Source
        $link.Arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $root 'pet.ps1')
        $link.WorkingDirectory = $root
        $link.WindowStyle = 7
        $link.Description = '桌面小灵宠'
        $link.Save()
    } elseif (Test-Path $startupLink) {
        Remove-Item $startupLink -Force
    }
})
if ($usesLayoutStartup) {
    (Find 'MenuStartup').IsChecked = $settings.StartWithLayout
} else {
    (Find 'MenuStartup').IsChecked = Test-Path $startupLink
}

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(33)
$timer.Add_Tick({
    $anim.Tick++
    if ($null -ne $script:aiWindow -and $script:aiWindow.IsVisible) { Update-StripHitTest }
    if (($anim.Tick % 20) -eq 0) { Move-ToCorner; Update-AiTasksPosition; Update-ImPreviewPosition }
    $chromaAngle = ($anim.Tick * 2.4) % 360
    $apiAngle = ($chromaAngle + 120) % 360
    $chromaShift = ($anim.Tick * 0.022) % 3.6
    if ($windowFillSpin) { $windowFillSpin.Angle = $chromaAngle }
    if ($windowRimSpin) { $windowRimSpin.Angle = 360 - $chromaAngle }
    if ($windowGlowSpin) { $windowGlowSpin.Angle = $chromaAngle }
    if ($cardWindowFillSpin) { $cardWindowFillSpin.Angle = $chromaAngle }
    if ($apiFillSpin) { $apiFillSpin.Angle = $apiAngle }
    if ($apiRimSpin) { $apiRimSpin.Angle = 360 - $apiAngle }
    if ($apiGlowSpin) { $apiGlowSpin.Angle = $apiAngle }
    if ($cardApiFillSpin) { $cardApiFillSpin.Angle = $apiAngle }
    if ($headChromaShift) { $headChromaShift.X = $chromaShift }
    if ($cardChromaShift) { $cardChromaShift.X = $chromaShift }
    $petBob.Y = [math]::Sin($anim.Tick / 14.0) * 4
    $tailRotate.Angle = 16 + ([math]::Sin($anim.Tick / 9.0) * 14)
    $crystal.Opacity = 0.75 + ([math]::Sin($anim.Tick / 8.0) * 0.25)
    $aura.Opacity = 0.38 + ([math]::Sin($anim.Tick / 18.0) * 0.12)
    $look = [math]::Sin($anim.Tick / 40.0) * 2
    [System.Windows.Controls.Canvas]::SetLeft($pupilL, 60 + $look)
    [System.Windows.Controls.Canvas]::SetLeft($pupilR, 100 + $look)

    if ($anim.Blink -gt 0) {
        $anim.Blink--
        if ($lidL.Opacity -ne 1) { $lidL.Opacity = 1; $lidR.Opacity = 1 }

    } else {
        if ($lidL.Opacity -ne 0) { $lidL.Opacity = 0; $lidR.Opacity = 0 }

        $anim.NextBlink--
        if ($anim.NextBlink -le 0) {
            $anim.Blink = 5
            $anim.NextBlink = Get-Random -Minimum 70 -Maximum 160
        }
    }

    if (($anim.Tick % 15) -ne 0) { return }
    Set-CodexQuotaDisplay $sync.CodexQuota
    Set-QuotaDisplay 'Token' $sync.TokenQuota '#A78BFA'
    Update-ImBadges
    Update-AiTasksDisplay
    Update-ImPreview
    if (-not $sync.Ready) { return }

    $cpu = [double]$sync.Cpu
    $ramPct = [double]$sync.RamPct
    $temp = $sync.TempC
    $mood = 'calm'
    if ($null -ne $temp -and [double]$temp -ge 80) { $mood = 'hot' }
    elseif ($cpu -ge 55 -or $ramPct -ge 85) { $mood = 'busy' }
    elseif ($cpu -lt 8 -and ($null -eq $temp -or [double]$temp -lt 70)) { $mood = 'sleep' }
    if ($anim.Mood -ne $mood) {
        $anim.Mood = $mood
        Set-Mood $mood
    }

    if ($script:expanded -or $Shot) { Update-SpiritDetailFields $mood $cpu $ramPct $temp }

    if ($Shot -and -not $script:ShotDone -and $null -ne $temp -and $sync.QuotaReady) {
        $script:ShotDone = $true
        $wasExpanded = $script:expanded
        $stream = $null
        try {
            # Compose both windows in the preview without changing the pet's position.
            Set-Expanded $true
            $window.UpdateLayout()
            Set-CodexQuotaDisplay $sync.CodexQuota
            Set-QuotaDisplay 'Token' $sync.TokenQuota '#A78BFA'
            $window.UpdateLayout()
            $detailsWindow.UpdateLayout()
            $previewWidth = $window.ActualWidth + $detailsWindow.ActualWidth
            $previewHeight = [math]::Max($window.ActualHeight, $detailsWindow.ActualHeight)
            $width = [int][math]::Ceiling($previewWidth * 2)
            $height = [int][math]::Ceiling($previewHeight * 2)
            $visual = New-Object System.Windows.Media.DrawingVisual
            $drawing = $visual.RenderOpen()
            try {
                $petRect = [System.Windows.Rect]::new(0, ($previewHeight - $window.ActualHeight) / 2, $window.ActualWidth, $window.ActualHeight)
                $detailsRect = [System.Windows.Rect]::new($window.ActualWidth, 0, $detailsWindow.ActualWidth, $detailsWindow.ActualHeight)
                $drawing.DrawRectangle([System.Windows.Media.VisualBrush]::new($window), $null, $petRect)
                $drawing.DrawRectangle([System.Windows.Media.VisualBrush]::new($detailsWindow), $null, $detailsRect)
            } finally { $drawing.Close() }
            $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $width, $height, 192, 192, ([System.Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($visual)
            $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
            $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $shotPath = Join-Path $root 'preview.png'
            $stream = [System.IO.File]::Open($shotPath, 'Create')
            $encoder.Save($stream)
        } finally {
            if ($null -ne $stream) { $stream.Close() }
            Set-Expanded $wasExpanded
        }
    }
})
$timer.Start()

$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = [System.Drawing.SystemIcons]::Application
$notify.Text = '桌面小灵宠'
$notify.Visible = $true
$notify.Add_DoubleClick({
    Move-ToCorner
    Set-Expanded $true
    $window.Activate()
    Save-State
})

$window.Add_ContentRendered({
    Move-ToCorner
    Save-State
})

$window.Add_Closing({ $script:closing = $true })
$window.Add_Closed({
    $timer.Stop()
    try { $detailsWindow.Close() } catch {}
    try { $script:aiWindow.Close() } catch {}
    try { $script:imPreviewWindow.Close() } catch {}
    try { $script:imPreviewPendingClose.Stop() } catch {}
    Save-State
    $sync.Stop = $true
    try { $notify.Visible = $false; $notify.Dispose() } catch {}
    try { $fast.Stop() } catch {}
    try { $gpuPs.Stop() } catch {}
    try { $aiPs.Stop() } catch {}
    if ($null -ne $script:imPs) { try { $imPs.Stop() } catch {} }
    try { $fastRs.Close() } catch {}
    try { $gpuRs.Close() } catch {}
    try { $aiRs.Close() } catch {}
    if ($null -ne $script:imPs) { try { $imRs.Close() } catch {} }
    try { $quotaPs.Stop() } catch {}
    try { $quotaRs.Close() } catch {}
    try { $aiPs.Dispose(); $aiRs.Dispose() } catch {}
    if ($null -ne $script:imPs) { try { $imPs.Dispose(); $imRs.Dispose() } catch {} }
    try { $quotaPs.Dispose(); $quotaRs.Dispose() } catch {}
    try { $created.ReleaseMutex() } catch {}
    try { $created.Dispose() } catch {}
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
})

try {
    $null = $window.ShowDialog()
} catch {
    Write-PetLog $_.Exception.ToString()
    throw
}
