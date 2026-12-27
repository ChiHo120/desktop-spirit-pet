# Use the desktop client's read-only app-server protocol. No login files or chat logs.
function Get-SpiritCodexExecutable {
    if ($script:spiritCodexExe -and (Test-Path -LiteralPath $script:spiritCodexExe -PathType Leaf)) {
        return $script:spiritCodexExe
    }
    # Explorer shortcuts do not inherit the Codex app's PATH.
    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        $package = Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($package.InstallLocation) {
            $exe = Join-Path $package.InstallLocation 'app\resources\codex.exe'
            if (Test-Path -LiteralPath $exe -PathType Leaf) {
                $script:spiritCodexExe = $exe
                return $exe
            }
        }
    }
    return (Get-Command codex.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}

function Read-SpiritCodexReply {
    param($Process, $Clock, [int]$Id)
    while ($Clock.ElapsedMilliseconds -lt 15000) {
        $line = $Process.StandardOutput.ReadLineAsync()
        if (-not $line.Wait([int][math]::Max(1L, 15000L - $Clock.ElapsedMilliseconds))) { break }
        if ($null -eq $line.Result) { break }
        $reply = $line.Result | ConvertFrom-Json -ErrorAction Stop
        if ($reply.method -or $reply.id -ne $Id) { continue }
        if ($reply.error) { throw 'Codex request failed' }
        return $reply.result
    }
    throw 'Codex did not respond'
}

function ConvertFrom-SpiritCodexLimits {
    param($Result, [string]$Plan)
    $limits = $Result.rateLimitsByLimitId.codex
    if ($null -eq $limits) { $limits = $Result.rateLimits }
    $windows = @()
    if (-not $limits.limitId -or $limits.limitId -eq 'codex') {
        foreach ($entry in @($limits.primary, $limits.secondary)) {
            if ($null -eq $entry.usedPercent -or $entry.usedPercent -is [bool] -or
                [string]$entry.usedPercent -notmatch '^\d+(\.\d+)?$' -or [double]$entry.usedPercent -gt 100) { continue }
            $minutes = $entry.windowDurationMins
            $label = switch ($minutes) {
                10080 { '周' }
                300   { '5h' }
                1440  { '24h' }
                default { if ($minutes -gt 0) { "$minutes 分钟" } else { '当前' } }
            }
            $used = [double]$entry.usedPercent
            $description = $label + '已用 ' + $used.ToString('0.#') + '%'
            if ($entry.resetsAt -gt 0) {
                $reset = [DateTimeOffset]::FromUnixTimeSeconds([long]$entry.resetsAt).LocalDateTime
                $description += ' · ' + $reset.ToString('MM-dd HH:mm') + ' 重置'
            }
            $windows += @{ Label = $label; Used = $used; Description = $description }
        }
    }
    if (-not $windows.Count) {
        return @{ State = 'unsupported'; Text = '暂无额度'; Detail = 'Codex 未返回会员使用百分比' }
    }
    # The weekly window can be primary or secondary depending on the plan.
    $main = $windows[0]
    if ($windows.Count -gt 1 -and $windows[1].Label -eq '周') { $main = $windows[1] }
    $details = @($main.Description)
    foreach ($item in $windows) {
        if ($item -ne $main) { $details += $item.Description }
    }
    if ($Plan -match '^[a-zA-Z0-9_-]{1,32}$') { $details += $Plan.ToUpperInvariant() }
    $state = if ($main.Used -ge 100) { 'quota-exhausted' } else { 'ok' }
    return @{
        State = $state; UsedPercent = $main.Used; WindowLabel = $main.Label
        Text = $main.Used.ToString('0.#') + '%'; Detail = $details -join ' · '
    }
}

function Get-CodexQuota {
    $exe = Get-SpiritCodexExecutable
    if (-not $exe) { return @{ State = 'missing'; Text = '未安装'; Detail = '未找到 Codex 客户端或 codex.exe' } }
    $proc = New-Object System.Diagnostics.Process
    $info = $proc.StartInfo
    $info.FileName = $exe
    $info.Arguments = 'app-server --stdio'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.WorkingDirectory = $env:USERPROFILE
    # Select the confirmed desktop profile only in this child, even on shortcut launches.
    $profileDir = Join-Path $env:LOCALAPPDATA 'Codex2\codex-home'
    if (Test-Path -LiteralPath $profileDir -PathType Container) {
        $info.EnvironmentVariables['CODEX_HOME'] = $profileDir
    }
    try {
        [void]$proc.Start()
        $drain = $proc.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $proc.StandardInput.WriteLine('{"method":"initialize","id":1,"params":{"clientInfo":{"name":"spirit_pet","title":"Desktop Spirit","version":"1.0"}}}')
        $null = Read-SpiritCodexReply $proc $clock 1
        $proc.StandardInput.WriteLine('{"method":"initialized"}')
        $proc.StandardInput.WriteLine('{"method":"account/read","id":2,"params":{"refreshToken":false}}')
        $account = (Read-SpiritCodexReply $proc $clock 2).account
        if ($account.type -ne 'chatgpt') {
            return @{ State = 'auth'; Text = '未登录'; Detail = '请在 Codex 中用 ChatGPT 会员账号登录' }
        }
        $proc.StandardInput.WriteLine('{"method":"account/rateLimits/read","id":3}')
        $limits = Read-SpiritCodexReply $proc $clock 3
        return ConvertFrom-SpiritCodexLimits $limits $account.planType
    } finally {
        try {
            $proc.StandardInput.Close()
            if (-not $proc.WaitForExit(1200)) { $proc.Kill() }
        } catch {}
        $proc.Dispose()
    }
}
