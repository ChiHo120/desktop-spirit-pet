[CmdletBinding()]
param([switch]$SkipRegenerate)

$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$rainmeter=Join-Path $root 'Rainmeter\Rainmeter.exe'
$settings=Join-Path $root 'Rainmeter\Rainmeter.ini'

if(-not $SkipRegenerate){
    & (Join-Path $root 'redesign-docks.ps1') -NoLaunch
}

# Reopen the portable instance so work-area changes are read together with the skins.
$running=Get-Process Rainmeter -ErrorAction SilentlyContinue | Where-Object {$_.Path -eq $rainmeter}
if($running){
    & $rainmeter !Quit
    foreach($process in $running){
        if(-not $process.WaitForExit(5000)){throw 'Rainmeter is still exiting; please retry.'}
    }
}
Start-Process -FilePath $rainmeter -ArgumentList ('"{0}"' -f $settings) -WorkingDirectory (Split-Path $rainmeter)
Start-Sleep -Milliseconds 1000
& $rainmeter !ActivateConfig 'TreeDock\Top' 'Top.ini'
& $rainmeter !ActivateConfig 'TreeDock\Left' 'Left.ini'
# Apply the work-area reservation to existing desktop icons as well. Rainmeter
# changes maximized-window bounds, but Explorer preserves old icon coordinates.
$layoutHelper=Join-Path $root 'DesktopLayout.exe'
if(Test-Path -LiteralPath $layoutHelper){
    Start-Sleep -Milliseconds 700
    & $layoutHelper safe
    if($LASTEXITCODE -ne 0){Write-Warning 'Some desktop icons could not be moved safely; see DesktopLayout output.'}
    & $layoutHelper windows --apply
    if($LASTEXITCODE -ne 0){Write-Warning 'Some application windows could not be repositioned; see DesktopLayout output.'}
}
Write-Output 'TreeDock started: Top.ini + Left.ini; native taskbar remains at the bottom.'
