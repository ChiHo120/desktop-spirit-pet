[CmdletBinding()]
param(
    [switch]$Unattended,
    [string]$PetDir,
    [string]$TasksDir,
    [string]$Qq = '',
    [switch]$RegisterStartup,
    [switch]$Launch
)

$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitProcess) { throw '请使用 64 位 Windows PowerShell 5.1。' }
$payload = Join-Path $PSScriptRoot 'payload'
$startupFile = Join-Path ([Environment]::GetFolderPath('Startup')) '桌面布局.lnk'
$defaultBase = Join-Path $env:LOCALAPPDATA 'DesktopSpirit'
$version = '0.0.3'
function Get-TargetFolder([string]$Path, [string]$Marker) {
    if ($Path -notmatch '^[A-Za-z]:[\\/]' -or $Path -match '[#\[\]";\r\n]') {
        throw '请选择本机磁盘上的文件夹，路径请避开 #、[、]、双引号和分号。'
    }
    $p = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($p.Length -lt 4 -or $p.Substring(2).Contains(':')) { throw '请选择独立的安装目录。' }
    $srcPath = [IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')
    if (($p+'\').StartsWith($srcPath+'\',[StringComparison]::OrdinalIgnoreCase) -or
        ($srcPath+'\').StartsWith($p+'\',[StringComparison]::OrdinalIgnoreCase)) {
        throw '请选择解压目录以外的独立安装位置。'
    }
    if (Test-Path -LiteralPath $p) {
        $folder = Get-Item -LiteralPath $p -Force
        if (-not $folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "请选择普通文件夹。$p"
        }
        if ((Get-ChildItem -LiteralPath $p -Force | Select-Object -First 1) -and
            -not (Test-Path -LiteralPath (Join-Path $p $Marker) -PathType Leaf)) {
            throw "文件夹包含其他文件，请另选空目录。$p"
        }
    }
    return $p
}

function Copy-Components([string]$Source, [string]$Destination) {
    $files = Get-ChildItem -LiteralPath $Source -Recurse -File
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($Source.Length+1)
        $out = Join-Path $Destination $relative
        $parent = Split-Path $out -Parent
        if (-not [IO.Directory]::Exists($parent)) { [void][IO.Directory]::CreateDirectory($parent) }
        [IO.File]::Copy($file.FullName, $out, $true)
    }
}
function New-LayoutShortcut([string]$Path, [string]$Target) {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($Path)
    $shortcut.TargetPath = Join-Path $Target 'TreeDockStartup.exe'
    $shortcut.Arguments = '-File "{0}"' -f (Join-Path $Target '启动桌面布局.ps1')
    $shortcut.WorkingDirectory = $Target
    $shortcut.Description = '启动桌面小灵宠、顶栏、侧栏和文件夹窗口'
    $shortcut.Save()
}

function Install-Layout([string]$Pet, [string]$Tasks, [string]$Music, [bool]$Startup, [bool]$Open) {
    $Pet = Get-TargetFolder $Pet.Trim() 'pet.ps1'
    $Tasks = Get-TargetFolder $Tasks.Trim() 'redesign-docks.ps1'
    if (($Pet+'\').StartsWith($Tasks+'\',[StringComparison]::OrdinalIgnoreCase) -or
        ($Tasks+'\').StartsWith($Pet+'\',[StringComparison]::OrdinalIgnoreCase)) {
        throw '小灵和任务栏需要两个互不包含的目录。'
    }
    $Music = $Music.Trim()
    if ($Music -and ((Split-Path $Music -Leaf) -ne 'QQMusic.exe' -or !(Test-Path -LiteralPath $Music -PathType Leaf))) {
        throw '请选择 QQMusic.exe，或将 QQ 音乐路径留空。'
    }
    foreach ($name in 'pet\pet.ps1','pet\SpiritGpu.dll','tasks\TreeDockMusic.exe','tasks\TreeDockServices.exe',
        'tasks\TreeDockStartup.exe','tasks\StartMenuButton.exe','tasks\启动桌面布局.ps1','tasks\redesign-docks.ps1',
        'tasks\Rainmeter\Rainmeter.exe','tasks\Rainmeter\Rainmeter.dll','tasks\Rainmeter\Plugins\AudioLevel.dll',
        'tasks\Rainmeter\Plugins\Win7Audio.dll','tasks\Rainmeter\Skins\TreeDock\@Resources\VolumeBar.lua') {
        if (-not (Test-Path -LiteralPath (Join-Path $payload $name) -PathType Leaf)) {
            throw "安装包缺少 $name，请完整解压。"
        }
    }
    foreach ($name in 'TreeDockMusic', 'TreeDockServices', 'Rainmeter') {
        foreach ($process in (Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            if ($process.Path -and $process.Path.StartsWith($Tasks+'\',[StringComparison]::OrdinalIgnoreCase)) {
                throw "原目录中的 $name 正在运行。请先退出原版桌面组件再更新，或选择新的空目录。"
            }
        }
    }
    $prefs = Join-Path $Tasks 'dock-preferences.json'
    $config = Join-Path $Tasks 'install.json'
    if (Test-Path -LiteralPath $prefs) {
        $null = Get-Content -LiteralPath $prefs -Encoding UTF8 -Raw | ConvertFrom-Json
    }
    if (!$Music -and (Test-Path -LiteralPath $config)) {
        $old = (Get-Content -LiteralPath $config -Encoding UTF8 -Raw | ConvertFrom-Json).Qq
        if ($old -and (Split-Path $old -Leaf) -eq 'QQMusic.exe' -and (Test-Path -LiteralPath $old -PathType Leaf)) { $Music = $old }
    }
    Copy-Components (Join-Path $payload 'pet') $Pet
    Copy-Components (Join-Path $payload 'tasks') $Tasks
    if (-not (Test-Path -LiteralPath $prefs)) {
        [ordered]@{
            VisibleApplications = @('Google Chrome','Microsoft Edge','微信','飞书','Codex','Cursor','Visual Studio Code','Excel','Word','PowerPoint','Snipaste','7-Zip File Manager')
            HiddenApplications = @()
        } | ConvertTo-Json | Set-Content -LiteralPath $prefs -Encoding UTF8
    }
    $codex = Join-Path $Tasks 'Codex.lnk'
    if (-not (Test-Path -LiteralPath $codex)) {
        try {
            $app = Get-StartApps -ErrorAction Stop | Where-Object { $_.AppID -like 'OpenAI.Codex_*!*' } | Select-Object -First 1
            if ($app) {
                $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($codex)
                $shortcut.TargetPath = Join-Path $env:WINDIR 'explorer.exe'
                $shortcut.Arguments = 'shell:AppsFolder\' + $app.AppID
                $shortcut.Save()
            }
        } catch { Write-Verbose '未发现 Codex 开始菜单快捷方式。' }
    }
    [ordered]@{ Pet=$Pet; Tasks=$Tasks; Qq=$Music; Version=$version } | ConvertTo-Json |
        Set-Content -LiteralPath $config -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Pet 'VERSION') -Value $version -Encoding ASCII
    # WPF sees physical pixels. Generate the skin in a separate host using Rainmeter's logical pixels.
    $arguments = '-NoProfile -STA -NonInteractive -ExecutionPolicy Bypass -File "{0}" -NoLaunch' -f (Join-Path $Tasks 'redesign-docks.ps1')
    $generator = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WorkingDirectory $Tasks -WindowStyle Hidden -Wait -PassThru
    if ($generator.ExitCode -ne 0) { throw '布局生成失败，请检查应用栏配置和安装目录。' }
    foreach ($file in 'Rainmeter\Rainmeter.ini','Rainmeter\Skins\TreeDock\Top\Top.ini','Rainmeter\Skins\TreeDock\Left\Left.ini') {
        if ((Get-Item -LiteralPath (Join-Path $Tasks $file)).Length -eq 0) { throw "无法生成 $file" }
    }
    $linkPath = Join-Path $Tasks '启动桌面布局.lnk'
    New-LayoutShortcut $linkPath $Tasks
    if ($Startup) { New-LayoutShortcut $startupFile $Tasks }
    if ($Open) {
        $arg = '-File "{0}"' -f (Join-Path $Tasks '启动桌面布局.ps1')
        Start-Process -FilePath (Join-Path $Tasks 'TreeDockStartup.exe') -ArgumentList $arg -WorkingDirectory $Tasks -WindowStyle Hidden
    }
    return $linkPath
}

if ($Unattended) {
    if (!$PetDir -or !$TasksDir) { throw '需要指定 -PetDir 和 -TasksDir。' }
    Install-Layout $PetDir $TasksDir $Qq $RegisterStartup.IsPresent $Launch.IsPresent
    return
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName System.Windows.Forms
$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
 Title="桌面布局安装 · 0.0.3" SizeToContent="Height" Width="594" ResizeMode="NoResize"
 WindowStartupLocation="CenterScreen" FontFamily="Microsoft YaHei UI" FontSize="13" Background="#F5F7FA">
 <Window.Resources>
  <Style TargetType="TextBox"><Setter Property="Padding" Value="8,6"/><Setter Property="BorderBrush" Value="#CCD6E1"/><Setter Property="VerticalContentAlignment" Value="Center"/></Style>
  <Style TargetType="Button"><Setter Property="Padding" Value="14,5"/><Setter Property="Margin" Value="8,0,0,0"/><Setter Property="Background" Value="White"/><Setter Property="BorderBrush" Value="#CCD6E1"/></Style>
 </Window.Resources>
 <StackPanel Margin="28,24,28,26">
  <TextBlock FontSize="22" FontWeight="SemiBold" Foreground="#17283D" Text="桌面小灵宠和任务栏"/>
  <TextBlock Text="安装到两个独立文件夹。升级前请退出旧版并备份原目录。" Margin="0,6,0,19" Foreground="#56667D"/>
  <TextBlock Text="小灵宠目录"/>
  <DockPanel Margin="0,5,0,13"><Button Name="PetBrowse" DockPanel.Dock="Right" Content="浏览"/><TextBox Name="Pet"/></DockPanel>
  <TextBlock Text="任务栏目录"/>
  <DockPanel Margin="0,5,0,13"><Button Name="TasksBrowse" DockPanel.Dock="Right" Content="浏览"/><TextBox Name="Tasks"/></DockPanel>
  <TextBlock Text="QQ 音乐（可选，留空时自动查找）"/>
  <DockPanel Margin="0,5,0,19"><Button Name="MusicBrowse" DockPanel.Dock="Right" Content="浏览"/><TextBox Name="Music"/></DockPanel>
  <CheckBox Name="Startup" Content="为当前用户添加登录自启" Margin="0,0,0,9"/>
  <CheckBox Name="Launch" Content="安装完成后启动桌面布局" IsChecked="True"/>
  <TextBlock Name="Status" Foreground="#56667D" Margin="0,15,0,15" TextWrapping="Wrap" Text="应用图标将在这台电脑上生成。"/>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
   <Button Name="Cancel" Content="取消" Width="82" Height="34" IsCancel="True"/>
   <Button Name="Install" Content="安装" Width="106" Height="34" Background="#1E5FBF" BorderBrush="#1E5FBF" Foreground="White" IsDefault="True"/>
  </StackPanel>
 </StackPanel>
</Window>
'@
$window = [Windows.Markup.XamlReader]::Parse($markup)
$boxPet = $window.FindName('Pet')
$boxTasks = $window.FindName('Tasks')
$boxMusic = $window.FindName('Music')
$boxPet.Text = Join-Path $defaultBase 'Pet'
$boxTasks.Text = Join-Path $defaultBase 'Tree_tasks'
$installButton = $window.FindName('Install')
$status = $window.FindName('Status')
function Select-Folder($box) {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    try {
        if (Test-Path -LiteralPath $box.Text) { $dialog.SelectedPath = $box.Text }
        if ($dialog.ShowDialog() -eq 'OK') { $box.Text = $dialog.SelectedPath }
    } finally { $dialog.Dispose() }
}
$window.FindName('PetBrowse').Add_Click({ Select-Folder $boxPet })
$window.FindName('TasksBrowse').Add_Click({ Select-Folder $boxTasks })
$window.FindName('MusicBrowse').Add_Click({
    $dialog = [Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Filter = 'QQ 音乐|QQMusic.exe'
    if ($dialog.ShowDialog($window)) { $boxMusic.Text = $dialog.FileName }
})
$installButton.Add_Click({
    $window.IsEnabled = $false
    $status.Text = '正在安装组件并生成布局，请稍候…'
    $window.Dispatcher.Invoke([Action]{}, 'Background')
    try {
        $register = [bool]$window.FindName('Startup').IsChecked
        $run = [bool]$window.FindName('Launch').IsChecked
        if ($register -and (Test-Path -LiteralPath $startupFile)) {
            $choice = [Windows.MessageBox]::Show($window,'已经存在桌面布局登录快捷方式。是否让它指向新安装的位置？','更新登录快捷方式','YesNoCancel','Question')
            if ($choice -eq 'Cancel') { $status.Text = '已取消安装。'; return }
            $register = $choice -eq 'Yes'
        }
        $link = Install-Layout $boxPet.Text $boxTasks.Text $boxMusic.Text $register $run
        [void][Windows.MessageBox]::Show($window,("安装完成。以后可以双击以下快捷方式启动布局。"+[Environment]::NewLine+$link),'桌面布局','OK','Information')
        $window.Close()
    } catch {
        $status.Text = '安装未完成。请检查路径和文件是否被占用。'
        [void][Windows.MessageBox]::Show($window,$_.Exception.Message,'安装未完成','OK','Error')
    } finally { $window.IsEnabled = $true }
})
[void]$window.ShowDialog()
