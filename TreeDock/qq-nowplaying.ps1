# Writes the current QQ Music track for the top dock, and sends play controls.
# Local only; nothing is uploaded.
param(
    [ValidateSet('Toggle', 'Next', 'Previous', 'Seek', 'Status')]
    [string]$Command,
    [double]$Ratio = -1,
    [int]$MouseX = -1,
    [int]$Origin = 0,
    [int]$Width = 1
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await-WinRt {
    param($WinRtTask, $ResultType)
    $method = $asTask.MakeGenericMethod($ResultType)
    $task = $method.Invoke($null, @($WinRtTask))
    if (-not $task.Wait(1500)) { return $null }
    return $task.Result
}

function Convert-ToTicks {
    param($Value)
    if ($null -eq $Value) { return [int64]0 }
    if ($Value -is [timespan]) { return [int64]$Value.Ticks }
    return [int64]$Value
}

function Get-QQSession {
    $manager = Await-WinRt ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
    if (-not $manager) { return $null }
    return @($manager.GetSessions()) | Where-Object { $_.SourceAppUserModelId -match 'QQMusic' } | Select-Object -First 1
}

if ($Command -eq 'Status') {
    $playing = 0
    $ratioText = '0.000'
    try {
        $session = Get-QQSession
        if ($session) {
            if ($session.GetPlaybackInfo().PlaybackStatus.ToString() -eq 'Playing') { $playing = 1 }
            $timeline = $session.GetTimelineProperties()
            $start = Convert-ToTicks $timeline.StartTime
            $end = Convert-ToTicks $timeline.EndTime
            $pos = Convert-ToTicks $timeline.Position
            if ($end -gt $start) {
                $ratio = ($pos - $start) / [double]($end - $start)
                if ($ratio -lt 0) { $ratio = 0 }
                if ($ratio -gt 1) { $ratio = 1 }
                $ratioText = $ratio.ToString('0.000', [cultureinfo]::InvariantCulture)
            }
        }
    } catch {}
    Write-Output ("{0}|{1}" -f $playing, $ratioText)
    return
}

if ($Command) {
    $session = Get-QQSession
    if ($session) {
        if ($Command -eq 'Seek') {
            if ($Width -gt 0 -and $MouseX -ge 0) { $Ratio = ($MouseX - $Origin) / [double]$Width }
            if ($Ratio -lt 0) { $Ratio = 0 }
            if ($Ratio -gt 0.99) { $Ratio = 0.99 }
            $timeline = $session.GetTimelineProperties()
            $start = Convert-ToTicks $timeline.StartTime
            $end = Convert-ToTicks $timeline.EndTime
            if ($end -gt $start) {
                $ticks = [int64]($start + (($end - $start) * $Ratio))
                [void](Await-WinRt ($session.TryChangePlaybackPositionAsync($ticks)) ([bool]))
            }
        } else {
            $operation = switch ($Command) {
                'Toggle' { $session.TryTogglePlayPauseAsync() }
                'Next' { $session.TrySkipNextAsync() }
                'Previous' { $session.TrySkipPreviousAsync() }
            }
            [void](Await-WinRt $operation ([bool]))
        }
    }
    return
}

$created = $false
$mutex = New-Object System.Threading.Mutex($false, 'Local\TreeTasksQQNowPlaying', [ref]$created)
$owned = $false
try {
    $owned = $mutex.WaitOne(0)
} catch [System.Threading.AbandonedMutexException] {
    $owned = $true
}
if (-not $owned) { return }

$outFile = Join-Path $PSScriptRoot 'Rainmeter\Skins\TreeDock\@Resources\nowplaying.txt'
$utf8 = New-Object System.Text.UTF8Encoding $false

function Convert-TrackField {
    param($Value, $Fallback)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $Fallback }
    $clean = ($Value -replace '[\r\n|#]', ' ').Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { return $Fallback }
    return $clean
}

function Get-WindowTrack {
    $proc = Get-Process QQMusic -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
    if (-not $proc) { return $null }
    $windowTitle = Convert-TrackField $proc.MainWindowTitle ''
    if (-not $windowTitle -or $windowTitle -match '^(QQ音乐|桌面歌词)') { return $null }
    $parts = $windowTitle -split '\s+-\s+', 2
    if ($parts.Count -eq 2) {
        return @{ Title = (Convert-TrackField $parts[0] 'QQ音乐'); Artist = (Convert-TrackField $parts[1] 'QQ音乐') }
    }
    return @{ Title = $windowTitle; Artist = 'QQ音乐' }
}

function Get-QQNowPlaying {
    $title = 'QQ音乐'
    $artist = '未在播放'
    $playing = 0
    $ratioText = '0.000'
    try {
        $session = Get-QQSession
        if ($session) {
            $props = Await-WinRt ($session.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
            if ($props) {
                $title = Convert-TrackField $props.Title 'QQ音乐'
                $artist = Convert-TrackField $props.Artist 'QQ音乐'
            }
            if ($session.GetPlaybackInfo().PlaybackStatus.ToString() -eq 'Playing') { $playing = 1 }
            try {
                $timeline = $session.GetTimelineProperties()
                $start = Convert-ToTicks $timeline.StartTime
                $end = Convert-ToTicks $timeline.EndTime
                $pos = Convert-ToTicks $timeline.Position
                if ($end -gt $start) {
                    $ratio = ($pos - $start) / [double]($end - $start)
                    if ($ratio -lt 0) { $ratio = 0 }
                    if ($ratio -gt 1) { $ratio = 1 }
                    $ratioText = $ratio.ToString('0.000', [cultureinfo]::InvariantCulture)
                }
            } catch {}
        }
    } catch {}
    $windowTrack = $null
    if ($title -eq 'QQ音乐') { $windowTrack = Get-WindowTrack }
    if ($windowTrack) {
        $title = $windowTrack.Title
        $artist = $windowTrack.Artist
    }
    if ($title -eq 'QQ音乐' -and $playing -eq 1) { $artist = '正在播放' }
    elseif ($session -and $playing -eq 0) { $artist = '已暂停 · ' + $artist }
    return @($title, $artist, "$playing", $ratioText)
}

function Write-NowPlaying {
    param($Text)
    $folder = Split-Path $outFile -Parent
    if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Force -Path $folder | Out-Null }
    $bytes = $utf8.GetBytes($Text)
    $stream = New-Object System.IO.FileStream($outFile, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
    try {
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Dispose()
    }
}

$previous = ''
try {
    while ($true) {
        try {
            # Read title, artist, playback state and progress from the same QQ session.
            # Avoid spawning a PowerShell child every second or sharing stale temp files.
            $track = @(Get-QQNowPlaying)
            $text = ($track -join "`n") + "`n"
            if ($text -ne $previous) {
                Write-NowPlaying $text
                $previous = $text
            }
        } catch {
            # Do not let a transient media-session error terminate the local watcher.
            Write-NowPlaying "QQ音乐`n状态读取中`n0`n0.000`n"
            $previous = ''
        }
        Start-Sleep -Milliseconds 700
    }
} finally {
    if ($owned) { try { $mutex.ReleaseMutex() } catch {} }
    $mutex.Dispose()
}