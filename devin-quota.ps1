# Devin quota helpers. Credentials are read locally and never written or logged.

function New-DevinQuotaResult {
    param([string]$State, [string]$Text, [string]$Detail, $RemainingPercent = $null, [DateTime]$UpdatedAt = (Get-Date), $Buckets = $null)
    $result = @{ State = $State; Text = $Text; Detail = $Detail; RemainingPercent = $RemainingPercent; UpdatedAt = $UpdatedAt }
    if ($null -ne $Buckets) { $result.Buckets = $Buckets }
    return $result
}

function New-DevinQuotaBucket {
    param([string]$State, [string]$Text, $RemainingPercent = $null, [string]$Detail = '')
    return @{ State = $State; Text = $Text; Detail = $Detail; RemainingPercent = $RemainingPercent }
}

function Test-DevinQuotaFieldPresent {
    param([AllowNull()]$Object, [string]$Name)
    if ($null -eq $Object) { return $false }
    if ($null -ne $Object.PSObject.Methods['ContainsKey']) {
        return [bool]$Object.ContainsKey($Name)
    }
    if ($Object -is [System.Collections.IDictionary]) {
        return [bool]$Object.Contains($Name)
    }
    return ($null -ne $Object.PSObject.Properties[$Name])
}

function Get-DevinQuotaField {
    param([AllowNull()]$Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    if ($null -ne $Object.PSObject.Methods['ContainsKey']) {
        if ($Object.ContainsKey($Name)) { return $Object[$Name] }
        return $null
    }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -ne $property) { return $property.Value }
    return $null
}

function ConvertTo-DevinQuotaNumber {
    param([AllowNull()]$Value, [switch]$AllowNegative)
    if ($null -eq $Value -or $Value -is [bool]) { return $null }
    $number = 0.0
    if (-not [double]::TryParse([string]$Value, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$number)) { return $null }
    if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) { return $null }
    if (-not $AllowNegative -and $number -lt 0) { return $null }
    return $number
}

function Format-DevinQuotaUsd {
    param([double]$Dollars)
    return ('$' + $Dollars.ToString('N2', [System.Globalization.CultureInfo]::InvariantCulture))
}

function Format-DevinQuotaPercent {
    param([double]$Percent)
    return ([math]::Round($Percent, 0)).ToString('0', [System.Globalization.CultureInfo]::InvariantCulture) + '%'
}

function Format-DevinQuotaAmount {
    param([double]$Amount)
    return $Amount.ToString('0.##', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Format-DevinQuotaResetUnix {
    param([AllowNull()]$UnixSeconds)
    $sec = ConvertTo-DevinQuotaNumber $UnixSeconds
    if ($null -eq $sec -or $sec -le 0 -or $sec -gt 4102444800) { return '' }
    try {
        $epoch = [DateTimeOffset]::new(1970, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
        $local = $epoch.AddSeconds([math]::Floor($sec)).ToLocalTime()
        return $local.ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
    } catch {
        return ''
    }
}

function Resolve-DevinApiServerUrl {
    param([AllowNull()][AllowEmptyString()][string]$Candidate)
    $defaultUrl = 'https://server.codeium.com'
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $defaultUrl }
    $trimmed = $Candidate.Trim().TrimEnd('/')
    if ($trimmed -match 'staging') { return $defaultUrl }
    $uri = $null
    if (-not [System.Uri]::TryCreate($trimmed, [System.UriKind]::Absolute, [ref]$uri)) { return $defaultUrl }
    if ($uri.Scheme -ne 'https' -or [string]::IsNullOrWhiteSpace($uri.Host)) { return $defaultUrl }
    if (-not [string]::IsNullOrEmpty($uri.UserInfo) -or -not [string]::IsNullOrEmpty($uri.Query) -or -not [string]::IsNullOrEmpty($uri.Fragment)) {
        return $defaultUrl
    }
    $path = $uri.AbsolutePath.TrimEnd('/')
    return ($uri.GetLeftPart([System.UriPartial]::Authority) + $path)
}

function ConvertFrom-DevinAuthStatusJson {
    param([AllowNull()][AllowEmptyString()][string]$RawJson)
    if ([string]::IsNullOrWhiteSpace($RawJson) -or $RawJson.Length -gt 33554432) { return $null }
    try {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $serializer.MaxJsonLength = 33554432
        $parsed = $serializer.DeserializeObject($RawJson)
        $apiKey = Get-DevinQuotaField $parsed 'apiKey'
        if ($apiKey -isnot [string] -or [string]::IsNullOrWhiteSpace($apiKey) -or $apiKey.Length -gt 16384) { return $null }
        $cleanKey = $apiKey.Trim()
        if ($cleanKey -match '[\r\n\x00]') { return $null }
        $serverUrl = Resolve-DevinApiServerUrl ([string](Get-DevinQuotaField $parsed 'apiServerUrl'))
        return @{ ApiKey = $cleanKey; ApiServerUrl = $serverUrl }
    } catch {
        return $null
    }
}

function ConvertFrom-DevinCredentialsToml {
    param([AllowNull()][AllowEmptyString()][string]$TomlText)
    if ([string]::IsNullOrWhiteSpace($TomlText) -or $TomlText.Length -gt 262144) { return $null }
    $apiKey = ''
    $serverRaw = ''
    foreach ($line in ($TomlText -split "`r?`n")) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
        if ($trimmed -match '^windsurf_api_key\s*=\s*"([^"\r\n]+)"\s*$') {
            $apiKey = $Matches[1].Trim()
        } elseif ($trimmed -match "^windsurf_api_key\s*=\s*'([^'\r\n]+)'\s*$") {
            $apiKey = $Matches[1].Trim()
        } elseif ($trimmed -match '^api_server_url\s*=\s*"([^"\r\n]+)"\s*$') {
            $serverRaw = $Matches[1].Trim()
        } elseif ($trimmed -match "^api_server_url\s*=\s*'([^'\r\n]+)'\s*$") {
            $serverRaw = $Matches[1].Trim()
        }
    }
    if ([string]::IsNullOrWhiteSpace($apiKey) -or $apiKey.Length -gt 16384 -or $apiKey -match '[\r\n\x00]') { return $null }
    return @{ ApiKey = $apiKey; ApiServerUrl = (Resolve-DevinApiServerUrl $serverRaw) }
}

function ConvertFrom-DevinQuota {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()]$Response, [DateTime]$UpdatedAt = (Get-Date))

    $unknownText = '套餐剩余未知'
    $unknownDetail = 'Devin 未提供可识别的剩余额度'
    $defaultBuckets = @{
        Weekly = (New-DevinQuotaBucket 'unsupported' '暂无额度数据')
    }

    if ($Response -is [string]) {
        if ([string]::IsNullOrWhiteSpace($Response) -or $Response.Length -gt 33554432) {
            return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
        }
        try {
            Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
            $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
            $serializer.MaxJsonLength = 33554432
            $Response = $serializer.DeserializeObject($Response)
        } catch {
            return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
        }
    }
    if ($null -eq $Response -or $Response -is [System.Array]) {
        return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
    }

    $userStatus = Get-DevinQuotaField $Response 'userStatus'
    $planStatus = Get-DevinQuotaField $userStatus 'planStatus'
    if ($null -eq $planStatus) { $planStatus = Get-DevinQuotaField $Response 'planStatus' }
    if ($null -eq $planStatus) {
        return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
    }

    $planInfo = Get-DevinQuotaField $planStatus 'planInfo'
    if ($null -eq $planInfo) { $planInfo = Get-DevinQuotaField $Response 'planInfo' }

    $rawPlanName = [string](Get-DevinQuotaField $planInfo 'planName')
    if ([string]::IsNullOrWhiteSpace($rawPlanName)) { $planLabel = 'Devin' }
    elseif ($rawPlanName.Trim() -match '^Devin\b') { $planLabel = $rawPlanName.Trim() }
    else { $planLabel = 'Devin ' + $rawPlanName.Trim() }

    $strategyRaw = Get-DevinQuotaField $planInfo 'billingStrategy'
    $strategy = ''
    if ($strategyRaw -is [int] -or $strategyRaw -is [long] -or $strategyRaw -is [double]) {
        switch ([int]$strategyRaw) {
            1 { $strategy = 'credits' }
            2 { $strategy = 'quota' }
            3 { $strategy = 'acu' }
        }
    } elseif ($null -ne $strategyRaw) {
        $sText = ([string]$strategyRaw).ToUpperInvariant()
        if ($sText -match 'QUOTA') { $strategy = 'quota' }
        elseif ($sText -match 'ACU') { $strategy = 'acu' }
        elseif ($sText -match 'CREDIT') { $strategy = 'credits' }
    }

    if (-not $strategy) {
        if ((Test-DevinQuotaFieldPresent $planStatus 'weeklyQuotaRemainingPercent') -or
            (Test-DevinQuotaFieldPresent $planStatus 'dailyQuotaRemainingPercent') -or
            (Test-DevinQuotaFieldPresent $planStatus 'weeklyQuotaResetAtUnix') -or
            (Test-DevinQuotaFieldPresent $planStatus 'dailyQuotaResetAtUnix')) {
            $strategy = 'quota'
        } elseif ((Test-DevinQuotaFieldPresent $planStatus 'acuConsumed') -or (Test-DevinQuotaFieldPresent $planStatus 'acuLimit') -or
                  (Test-DevinQuotaFieldPresent $planStatus 'dollarsConsumed') -or (Test-DevinQuotaFieldPresent $planStatus 'dollarsLimit')) {
            $strategy = 'acu'
        } elseif ((Test-DevinQuotaFieldPresent $planStatus 'availablePromptCredits')) {
            $strategy = 'credits'
        }
    }

    if ($strategy -eq 'quota') {
        $hideWeekly = (Get-DevinQuotaField $planInfo 'hideWeeklyQuota') -eq $true
        if ($hideWeekly) {
            $weeklyBucket = New-DevinQuotaBucket 'unlimited' '不限周额' $null ($planLabel + ' 无每周上限')
            return (New-DevinQuotaResult 'unlimited' '不限周额' ($planLabel + ' · 无每周上限') -RemainingPercent $null -UpdatedAt $UpdatedAt -Buckets @{ Weekly = $weeklyBucket })
        }

        $weeklyResetUnix = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'weeklyQuotaResetAtUnix')
        $weeklyPct = $null
        if (Test-DevinQuotaFieldPresent $planStatus 'weeklyQuotaRemainingPercent') {
            $weeklyPct = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'weeklyQuotaRemainingPercent')
        } elseif ($null -ne $weeklyResetUnix -and $weeklyResetUnix -gt 0) {
            # Proto3 JSON omits scalar int32 fields equal to 0; reset timestamp confirms active window exhaustion.
            $weeklyPct = 0.0
        }
        if ($null -eq $weeklyPct) {
            return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
        }

        $weeklyPct = [math]::Round([math]::Min(100.0, [math]::Max(0.0, $weeklyPct)), 2)
        $weeklyState = if ($weeklyPct -le 0) { 'window-exhausted' } else { 'ok' }
        $weeklyResetText = Format-DevinQuotaResetUnix $weeklyResetUnix
        $bucketDetailParts = New-Object System.Collections.Generic.List[string]
        $bucketDetailParts.Add(($planLabel + ' 每周额度'))
        if ($weeklyResetText) { $bucketDetailParts.Add(('重置 ' + $weeklyResetText + '（本地时间）')) }
        if ($weeklyPct -le 0) { $bucketDetailParts.Add('本周包含额度已用完') }
        $weeklyBucket = New-DevinQuotaBucket $weeklyState ('剩余 ' + (Format-DevinQuotaPercent $weeklyPct)) $weeklyPct ($bucketDetailParts -join ' · ')

        $details = New-Object System.Collections.Generic.List[string]
        $details.Add($planLabel)
        $details.Add(('本周剩余 ' + (Format-DevinQuotaPercent $weeklyPct)))
        if ($weeklyResetText) { $details.Add(('重置 ' + $weeklyResetText)) }

        $summaryText = '本周余 ' + (Format-DevinQuotaPercent $weeklyPct)
        return (New-DevinQuotaResult $weeklyState $summaryText ($details -join ' · ') -RemainingPercent $weeklyPct -UpdatedAt $UpdatedAt -Buckets @{ Weekly = $weeklyBucket })
    }

    if ($strategy -eq 'acu') {
        $acuConsumed = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'acuConsumed')
        $acuLimit = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'acuLimit')
        $dollarsConsumed = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'dollarsConsumed')
        $dollarsLimit = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'dollarsLimit')

        if ($null -eq $acuConsumed -and $null -eq $dollarsConsumed) {
            return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
        }

        $details = New-Object System.Collections.Generic.List[string]
        $details.Add($planLabel)
        $weeklyBucket = $null

        if ($null -ne $acuConsumed) {
            if ($null -ne $acuLimit -and $acuLimit -gt 0) {
                $remAcu = [math]::Round([math]::Max(0.0, $acuLimit - $acuConsumed), 2)
                $acuPct = [math]::Round([math]::Min(100.0, ($remAcu / $acuLimit) * 100.0), 2)
                $state = if ($remAcu -le 0) { 'quota-exhausted' } else { 'ok' }
                $acuDetail = ('{0} · 已用 {1} / {2} ACU' -f $planLabel, (Format-DevinQuotaAmount $acuConsumed), (Format-DevinQuotaAmount $acuLimit))
                $weeklyBucket = New-DevinQuotaBucket $state ('剩余 ' + (Format-DevinQuotaPercent $acuPct)) $acuPct $acuDetail
                $details.Add(('剩余 {0}（{1} / {2} ACU）' -f (Format-DevinQuotaPercent $acuPct), (Format-DevinQuotaAmount $remAcu), (Format-DevinQuotaAmount $acuLimit)))
            } else {
                $acuDetail = ('{0} · 本周期已用 {1} ACU（无固定上限）' -f $planLabel, (Format-DevinQuotaAmount $acuConsumed))
                $weeklyBucket = New-DevinQuotaBucket 'ok' ('已用 ' + (Format-DevinQuotaAmount $acuConsumed) + ' ACU') $null $acuDetail
                $details.Add(('已用 {0} ACU' -f (Format-DevinQuotaAmount $acuConsumed)))
            }
        } elseif ($null -ne $dollarsConsumed) {
            if ($null -ne $dollarsLimit -and $dollarsLimit -gt 0) {
                $remUsd = [math]::Round([math]::Max(0.0, $dollarsLimit - $dollarsConsumed), 2)
                $usdPct = [math]::Round([math]::Min(100.0, ($remUsd / $dollarsLimit) * 100.0), 2)
                $usdState = if ($remUsd -le 0) { 'quota-exhausted' } else { 'ok' }
                $weeklyBucket = New-DevinQuotaBucket $usdState ('剩余 ' + (Format-DevinQuotaPercent $usdPct)) $usdPct ('{0} · 已用 {1} / {2}' -f $planLabel, (Format-DevinQuotaUsd $dollarsConsumed), (Format-DevinQuotaUsd $dollarsLimit))
                $details.Add(('剩余 {0}（{1} / {2}）' -f (Format-DevinQuotaPercent $usdPct), (Format-DevinQuotaUsd $remUsd), (Format-DevinQuotaUsd $dollarsLimit)))
            } else {
                $weeklyBucket = New-DevinQuotaBucket 'ok' ('已用 ' + (Format-DevinQuotaUsd $dollarsConsumed)) $null ('{0} · 本周期已用 {1}' -f $planLabel, (Format-DevinQuotaUsd $dollarsConsumed))
                $details.Add(('已用 {0}' -f (Format-DevinQuotaUsd $dollarsConsumed)))
            }
        }

        return (New-DevinQuotaResult $weeklyBucket.State $weeklyBucket.Text ($details -join ' · ') -RemainingPercent $weeklyBucket.RemainingPercent -UpdatedAt $UpdatedAt -Buckets @{ Weekly = $weeklyBucket })
    }

    if ($strategy -eq 'credits') {
        $availPrompt = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'availablePromptCredits') -AllowNegative
        $usedPrompt = ConvertTo-DevinQuotaNumber (Get-DevinQuotaField $planStatus 'usedPromptCredits')
        if ($null -eq $usedPrompt) { $usedPrompt = 0.0 }

        if ($null -eq $availPrompt -or $availPrompt -eq 0) {
            return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
        }

        $details = New-Object System.Collections.Generic.List[string]
        $details.Add($planLabel)
        if ($availPrompt -lt 0) {
            $weeklyBucket = New-DevinQuotaBucket 'ok' '不限点数' $null ($planLabel + ' 对话点数无上限')
            $details.Add('对话点数无上限')
        } else {
            $totalCredits = $availPrompt / 100.0
            $consumedCredits = [math]::Min($totalCredits, $usedPrompt / 100.0)
            $remCredits = [math]::Round([math]::Max(0.0, $totalCredits - $consumedCredits), 2)
            $creditPct = [math]::Round([math]::Min(100.0, ($remCredits / $totalCredits) * 100.0), 2)
            $creditState = if ($remCredits -le 0) { 'quota-exhausted' } else { 'ok' }
            $weeklyBucket = New-DevinQuotaBucket $creditState ('剩余 ' + (Format-DevinQuotaPercent $creditPct)) $creditPct ('{0} · 对话点数剩余 {1} / {2}' -f $planLabel, (Format-DevinQuotaAmount $remCredits), (Format-DevinQuotaAmount $totalCredits))
            $details.Add(('剩余 {0}（{1} / {2} 点）' -f (Format-DevinQuotaPercent $creditPct), (Format-DevinQuotaAmount $remCredits), (Format-DevinQuotaAmount $totalCredits)))
        }

        return (New-DevinQuotaResult $weeklyBucket.State $weeklyBucket.Text ($details -join ' · ') -RemainingPercent $weeklyBucket.RemainingPercent -UpdatedAt $UpdatedAt -Buckets @{ Weekly = $weeklyBucket })
    }

    return (New-DevinQuotaResult 'unsupported' $unknownText $unknownDetail -UpdatedAt $UpdatedAt -Buckets $defaultBuckets)
}

function Initialize-DevinQuotaSqlite {
    if ('SpiritQuota.DevinSqlite' -as [type]) { return }
    $source = @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace SpiritQuota {
    public static class DevinSqlite {
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] filename, out IntPtr db, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_busy_timeout(IntPtr db, int milliseconds);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int bytes, out IntPtr statement, IntPtr tail);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_step(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_type(IntPtr statement, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr sqlite3_column_blob(IntPtr statement, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_bytes(IntPtr statement, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_finalize(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);

        public static string ReadAuthStatus(string path) {
            IntPtr db = IntPtr.Zero;
            IntPtr statement = IntPtr.Zero;
            try {
                // SQLITE_OPEN_READONLY. Query only the explicitly authorized key.
                int code = sqlite3_open_v2(Encoding.UTF8.GetBytes(path + "\0"), out db, 1, IntPtr.Zero);
                if (code != 0) throw new InvalidOperationException("Devin credential store unavailable.");
                sqlite3_busy_timeout(db, 1200);
                byte[] sql = Encoding.UTF8.GetBytes("SELECT value FROM ItemTable WHERE key = 'windsurfAuthStatus' LIMIT 1;\0");
                code = sqlite3_prepare_v2(db, sql, sql.Length, out statement, IntPtr.Zero);
                if (code != 0) throw new InvalidOperationException("Devin credential query unavailable.");
                code = sqlite3_step(statement);
                if (code == 101) return null;
                if (code != 100) throw new InvalidOperationException("Devin credential read unavailable.");
                int type = sqlite3_column_type(statement, 0);
                if (type == 5) return null;
                if (type != 3 && type != 4) return null;
                IntPtr value = sqlite3_column_blob(statement, 0);
                int length = sqlite3_column_bytes(statement, 0);
                if (value == IntPtr.Zero || length <= 0 || length > 33554432) return null;
                byte[] data = new byte[length];
                Marshal.Copy(value, data, 0, length);
                try {
                    bool utf16 = length % 2 == 0;
                    for (int i = 0; utf16 && i < length; i += 2) {
                        if (data[i] == 0 || data[i] > 127 || data[i + 1] != 0) utf16 = false;
                    }
                    return (utf16 ? Encoding.Unicode : Encoding.UTF8).GetString(data).TrimEnd('\0');
                } finally {
                    Array.Clear(data, 0, data.Length);
                }
            } finally {
                if (statement != IntPtr.Zero) sqlite3_finalize(statement);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }
    }
}
'@
    try { Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop }
    catch { if (-not ('SpiritQuota.DevinSqlite' -as [type])) { throw 'Devin SQLite reader unavailable.' } }
}

function Get-DevinLocalCredential {
    $appData = [Environment]::GetFolderPath('ApplicationData')
    $localAppData = [Environment]::GetFolderPath('LocalApplicationData')

    $dbPath = Join-Path $appData 'Devin\User\globalStorage\state.vscdb'
    $dbExists = [IO.File]::Exists($dbPath)
    $dbReadFailed = $false
    if ($dbExists) {
        $rawAuth = $null
        try {
            Initialize-DevinQuotaSqlite
            $rawAuth = [SpiritQuota.DevinSqlite]::ReadAuthStatus($dbPath)
            $cred = ConvertFrom-DevinAuthStatusJson $rawAuth
            if ($null -ne $cred) { return @{ Status = 'ok'; Credential = $cred } }
        } catch {
            $dbReadFailed = $true
        } finally {
            $rawAuth = $null
        }
    }

    foreach ($tomlPath in @(
        (Join-Path $appData 'devin\credentials.toml'),
        (Join-Path $localAppData 'devin\credentials.toml')
    )) {
        if (-not [IO.File]::Exists($tomlPath)) { continue }
        $tomlText = $null
        try {
            $tomlText = [IO.File]::ReadAllText($tomlPath, [Text.Encoding]::UTF8)
            $cred = ConvertFrom-DevinCredentialsToml $tomlText
            if ($null -ne $cred) { return @{ Status = 'ok'; Credential = $cred } }
        } catch {}
        finally { $tomlText = $null }
    }

    if ($dbReadFailed) { return @{ Status = 'error'; Credential = $null } }
    return @{ Status = 'missing'; Credential = $null }
}

function Get-DevinQuota {
    [CmdletBinding()]
    param()

    $localAuth = $null
    $apiKey = $null
    $bodyBytes = $null
    $response = $null
    $reader = $null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $localAuth = Get-DevinLocalCredential
        if ($localAuth.Status -eq 'error') {
            return (New-DevinQuotaResult 'error' 'Devin 暂不可用' '无法读取本机 Devin 登录信息，稍后自动重试')
        }
        if ($localAuth.Status -ne 'ok' -or $null -eq $localAuth.Credential) {
            return (New-DevinQuotaResult 'auth' '请登录 Devin' '未找到本机 Devin 登录信息；请登录 Devin Desktop 或运行 devin auth login')
        }

        $apiKey = [string]$localAuth.Credential.ApiKey
        $baseUrl = [string]$localAuth.Credential.ApiServerUrl
        $localAuth = $null

        $endpoint = $baseUrl.TrimEnd('/') + '/exa.seat_management_pb.SeatManagementService/GetUserStatus'
        $request = [System.Net.HttpWebRequest]::Create($endpoint)
        $request.Method = 'POST'
        $request.Accept = 'application/json'
        $request.ContentType = 'application/json'
        $request.UserAgent = 'DesktopSpiritQuota/1.0'
        $request.Headers['Connect-Protocol-Version'] = '1'
        $request.Headers['X-Api-Key'] = $apiKey
        $request.AllowAutoRedirect = $false
        $request.Timeout = 8000
        $request.ReadWriteTimeout = 8000
        $request.MaximumResponseHeadersLength = 64
        $request.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate

        $payloadJson = (@{
            metadata = @{
                apiKey           = $apiKey
                ideName          = 'windsurf'
                ideVersion       = '1.108.2'
                extensionName    = 'windsurf'
                extensionVersion = '0.2.0'
                locale           = 'zh-cn'
            }
        } | ConvertTo-Json -Compress)
        $apiKey = $null
        $bodyBytes = [Text.Encoding]::UTF8.GetBytes($payloadJson)
        $payloadJson = $null

        $request.ContentLength = $bodyBytes.Length
        $requestStream = $request.GetRequestStream()
        try {
            $requestStream.Write($bodyBytes, 0, $bodyBytes.Length)
        } finally {
            $requestStream.Dispose()
            [Array]::Clear($bodyBytes, 0, $bodyBytes.Length)
            $bodyBytes = $null
        }

        $response = $request.GetResponse()
        if ([int]$response.StatusCode -ne 200) {
            return (New-DevinQuotaResult 'error' 'Devin 暂不可用' '额度接口暂不可用，稍后自动重试')
        }
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream(), [Text.Encoding]::UTF8)
        $builder = New-Object System.Text.StringBuilder
        $chunk = New-Object char[] 65536
        $totalRead = 0
        while (($readCount = $reader.Read($chunk, 0, $chunk.Length)) -gt 0) {
            $totalRead += $readCount
            if ($totalRead -gt 33554432) {
                return (New-DevinQuotaResult 'unsupported' '套餐剩余未知' 'Devin 额度接口返回了未知格式')
            }
            [void]$builder.Append($chunk, 0, $readCount)
        }
        return (ConvertFrom-DevinQuota ($builder.ToString()))
    } catch {
        $status = 0
        try {
            $failure = $_.Exception
            for ($depth = 0; $depth -lt 5 -and $null -ne $failure; $depth++) {
                if ($failure -is [System.Net.WebException] -and $null -ne $failure.Response) {
                    $response = $failure.Response
                    $status = [int]$response.StatusCode
                    break
                }
                $failure = $failure.InnerException
            }
        } catch {}
        if ($status -eq 401 -or $status -eq 403) {
            return (New-DevinQuotaResult 'auth' '请重新登录 Devin' 'Devin 登录已失效，请在客户端重新登录')
        }
        if ($status -eq 429) {
            return (New-DevinQuotaResult 'rate-limited' 'Devin 请求过于频繁' '稍后自动重试')
        }
        return (New-DevinQuotaResult 'error' 'Devin 暂不可用' '请检查网络或 Devin 服务状态')
    } finally {
        if ($null -ne $bodyBytes) { [Array]::Clear($bodyBytes, 0, $bodyBytes.Length) }
        if ($null -ne $reader) { $reader.Dispose() }
        if ($null -ne $response) { $response.Close() }
        $apiKey = $null
        $localAuth = $null
    }
}
