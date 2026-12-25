$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'codex-quota.ps1')

function Assert-Usage($limits, $label, $percent, $state) {
    $view = ConvertFrom-SpiritCodexLimits $limits 'pro'
    if ($view.State -ne $state -or $view.WindowLabel -ne $label -or $view.UsedPercent -ne $percent) {
        throw "Unexpected quota reading for $label $percent ($state)"
    }
    if ($null -ne $percent -and $view.Text -ne "$percent%") { throw 'Wrong percentage text' }
}

$week = @{ windowDurationMins = 10080; usedPercent = 2; resetsAt = 1798709220 }
$short = @{ windowDurationMins = 300; usedPercent = 79 }
$result = @{
    rateLimitsByLimitId = @{ codex = @{ primary = $short; secondary = $week } }
    rateLimits = @{ limitId = 'other'; primary = $short }
}
Assert-Usage $result '周' 2 'ok'
$view = ConvertFrom-SpiritCodexLimits $result 'pro'
$stamp = [DateTimeOffset]::FromUnixTimeSeconds($week.resetsAt).LocalDateTime.ToString('MM-dd HH:mm')
if ($view.Detail -notlike "*周已用 2%*$stamp*5h已用 79%*PRO*") { throw 'Missing quota details' }
Assert-Usage @{ rateLimits = @{ primary = $week } } '周' 2 'ok'
Assert-Usage @{ rateLimits = @{ secondary = $week } } '周' 2 'ok'
Assert-Usage @{ rateLimits = @{ primary = $short } } '5h' 79 'ok'
Assert-Usage @{ rateLimits = $result.rateLimits } $null $null 'unsupported'
Assert-Usage @{} $null $null 'unsupported'
$week.usedPercent = 0
Assert-Usage $result '周' 0 'ok'
$week.usedPercent = 100
Assert-Usage $result '周' 100 'quota-exhausted'
foreach ($bad in @($null, $false, -1, 101, 'oops')) {
    $week.usedPercent = $bad
    Assert-Usage @{ rateLimits = @{ primary = $week } } $null $null 'unsupported'
}
Write-Output 'CODEX_QUOTA_OK'
