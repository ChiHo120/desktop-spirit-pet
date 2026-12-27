# Build an update for an existing desktop layout. Never read installed data or start a dock.
[CmdletBinding()]
param(
    [string]$OutputRoot
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
if (-not $OutputRoot) { $OutputRoot = Join-Path $repo 'build' }
$dock = Join-Path $repo 'TreeDock'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$csc = Join-Path $framework 'csc.exe'
$metadata = Join-Path $env:WINDIR 'System32\WinMetadata'
if (-not [Environment]::Is64BitProcess -or -not (Test-Path -LiteralPath $csc)) {
    throw 'Use 64-bit Windows PowerShell with .NET Framework 4.x.'
}
$OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot) {
    throw "Choose a new folder with -OutputRoot. Path already exists: $OutputRoot"
}
$pet = Join-Path $OutputRoot 'pet'
$tasks = Join-Path $OutputRoot 'tasks'
$resources = 'Rainmeter\Skins\TreeDock\@Resources'
New-Item -ItemType Directory -Path (Join-Path $pet 'assets'), (Join-Path $tasks $resources) -Force | Out-Null

function Build-Component {
    param([string]$Source, [string]$Destination, [string]$Target, [string[]]$References = @())
    $options = @('/nologo','/optimize+','/codepage:65001','/platform:x64',"/target:$Target","/out:$Destination")
    foreach ($reference in $References) { $options += "/reference:$reference" }
    & $csc @options $Source
    if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $Source" }
}

Build-Component "$repo\SpiritGpu.cs" "$pet\SpiritGpu.dll" library
foreach ($name in 'TreeDockServices', 'TreeDockStartup', 'StartMenuButton') {
    Build-Component "$dock\$name.cs" "$tasks\$name.exe" winexe
}
Build-Component "$dock\TreeDockMusic.cs" "$tasks\TreeDockMusic.exe" winexe @(
    "$framework\System.Runtime.dll",
    "$framework\System.Runtime.WindowsRuntime.dll",
    "$metadata\Windows.Foundation.winmd",
    "$metadata\Windows.Media.winmd"
)
foreach ($file in 'pet.ps1','sensors.ps1','ai-tasks.ps1','folder-hub.ps1','check-place.ps1',
    'im-messages.ps1','quota-settings.ps1','quota-worker.ps1','codex-quota.ps1','token-quota.ps1',
    'cursor-quota.ps1','devin-quota.ps1','start.bat','README.md',
    'assets\codex.png','assets\devin.png','assets\feishu.png','assets\wechat.png') {
    Copy-Item -LiteralPath (Join-Path $repo $file) -Destination (Join-Path $pet $file)
}
foreach ($file in 'redesign-docks.ps1','qq-nowplaying.ps1','dock-glass.ps1','start-layout.ps1',
    '启动桌面布局.ps1','StartMenuButton.cs',"$resources\VolumeBar.lua") {
    Copy-Item -LiteralPath (Join-Path $dock $file) -Destination (Join-Path $tasks $file)
}
Write-Output $OutputRoot
