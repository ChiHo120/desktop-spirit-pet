$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'devin-quota.ps1')

$script:assertions = 0
function Assert-DevinEqual {
    param($Actual, $Expected, [string]$Message)
    $script:assertions++
    if ($Actual -ne $Expected) { throw ('Assertion failed: ' + $Message + ' (expected [' + $Expected + '], got [' + $Actual + '])') }
}
function Assert-DevinContains {
    param([string]$Actual, [string]$Expected, [string]$Message)
    $script:assertions++
    if (-not $Actual.Contains($Expected)) { throw ('Assertion failed: ' + $Message + ' (missing [' + $Expected + '] in [' + $Actual + '])') }
}

# Only the weekly quota is reported. Daily quota and extra usage balance are intentionally ignored.
$maxPlan = ConvertFrom-DevinQuota '{"userStatus":{"teamsTier":"TEAMS_TIER_DEVIN_MAX","planStatus":{"planInfo":{"planName":"Max","teamsTier":"TEAMS_TIER_DEVIN_MAX","billingStrategy":"BILLING_STRATEGY_QUOTA","isDevin":true,"hideDailyQuota":true},"dailyQuotaRemainingPercent":100,"weeklyQuotaRemainingPercent":78.5,"overageBalanceMicros":"10000000","dailyQuotaResetAtUnix":"1795593600","weeklyQuotaResetAtUnix":"1795939200"}}}'
Assert-DevinEqual $maxPlan.State 'ok' 'Max plan state'
Assert-DevinEqual $maxPlan.Text '本周余 78%' 'weekly percent rounds to whole percentage'
Assert-DevinEqual $maxPlan.RemainingPercent 78.5 'Max plan remaining percent'
Assert-DevinEqual $maxPlan.Buckets.Count 1 'only the weekly bucket is reported'
Assert-DevinEqual $maxPlan.Buckets.ContainsKey('Weekly') $true 'weekly bucket exists'
Assert-DevinEqual $maxPlan.Buckets.Weekly.State 'ok' 'Max weekly state'
Assert-DevinEqual $maxPlan.Buckets.Weekly.Text '剩余 78%' 'Max weekly text'
Assert-DevinContains $maxPlan.Detail 'Devin Max' 'Max plan label included'
Assert-DevinContains $maxPlan.Detail '本周剩余 78%' 'weekly remainder shown in detail'
Assert-DevinEqual $maxPlan.Detail.Contains('额外') $false 'extra usage balance is not shown'
Assert-DevinEqual $maxPlan.Detail.Contains('日额') $false 'daily quota is not shown'

$wholePercent = ConvertFrom-DevinQuota '{"userStatus":{"planStatus":{"planInfo":{"planName":"Max","billingStrategy":"BILLING_STRATEGY_QUOTA"},"weeklyQuotaRemainingPercent":98,"weeklyQuotaResetAtUnix":"1795939200"}}}'
Assert-DevinEqual $wholePercent.Text '本周余 98%' 'whole percentages have no decimal suffix'

# Proto3 JSON omits 0 for non-optional int32; reset timestamp confirms window exhaustion
$maxExhausted = ConvertFrom-DevinQuota '{"userStatus":{"planStatus":{"planInfo":{"planName":"Max","billingStrategy":"BILLING_STRATEGY_QUOTA","hideDailyQuota":true},"dailyQuotaRemainingPercent":100,"overageBalanceMicros":"1829587876","weeklyQuotaResetAtUnix":"1780819200"}}}'
Assert-DevinEqual $maxExhausted.State 'window-exhausted' 'omitted proto3 weekly percent with reset timestamp is exhausted'
Assert-DevinEqual $maxExhausted.RemainingPercent 0 'exhausted weekly percent is 0'
Assert-DevinEqual $maxExhausted.Text '本周余 0%' 'exhausted weekly text'
Assert-DevinEqual $maxExhausted.Buckets.Weekly.State 'window-exhausted' 'weekly bucket is window-exhausted'

# A tighter daily window never replaces the weekly reading
$proPlan = ConvertFrom-DevinQuota '{"userStatus":{"planStatus":{"planInfo":{"planName":"Pro","billingStrategy":"BILLING_STRATEGY_QUOTA","hideDailyQuota":false},"dailyQuotaRemainingPercent":35,"weeklyQuotaRemainingPercent":82,"dailyQuotaResetAtUnix":"1795593600","weeklyQuotaResetAtUnix":"1795939200"}}}'
Assert-DevinEqual $proPlan.State 'ok' 'Pro plan state'
Assert-DevinEqual $proPlan.Text '本周余 82%' 'Pro plan reports the weekly window, not the daily one'
Assert-DevinEqual $proPlan.RemainingPercent 82 'Pro weekly percent'
Assert-DevinEqual $proPlan.Buckets.Count 1 'Pro plan reports only the weekly bucket'

# Enterprise ACU plan
$acuPlan = ConvertFrom-DevinQuota '{"userStatus":{"planStatus":{"planInfo":{"planName":"Devin Enterprise","billingStrategy":"BILLING_STRATEGY_ACU"},"acuConsumed":120.5,"acuLimit":500}}}'
Assert-DevinEqual $acuPlan.State 'ok' 'ACU plan state'
Assert-DevinEqual $acuPlan.RemainingPercent 75.9 'ACU remaining percentage'
Assert-DevinEqual $acuPlan.Buckets.Weekly.Text '剩余 76%' 'ACU remaining text'
Assert-DevinContains $acuPlan.Detail '379.5 / 500 ACU' 'ACU detail text'

# Legacy Credits plan
$creditsPlan = ConvertFrom-DevinQuota '{"userStatus":{"planStatus":{"planInfo":{"planName":"Teams","billingStrategy":"BILLING_STRATEGY_CREDITS"},"availablePromptCredits":50000,"usedPromptCredits":12500,"availableFlexCredits":2500,"usedFlexCredits":500}}}'
Assert-DevinEqual $creditsPlan.State 'ok' 'Credits plan state'
Assert-DevinEqual $creditsPlan.RemainingPercent 75 'Credits remaining percent'
Assert-DevinEqual $creditsPlan.Buckets.Weekly.Text '剩余 75%' 'Prompt credits shown as a percentage'
Assert-DevinEqual $creditsPlan.Buckets.Count 1 'Credits plan reports only one bucket'

# Invalid / unsupported inputs never fabricate percentages
foreach ($fixture in @(
    $null, '', 'not json', '[]', '{}', 'null',
    '{"userStatus":{}}',
    '{"userStatus":{"planStatus":{"planInfo":{"billingStrategy":"BILLING_STRATEGY_QUOTA"}}}}',
    '{"userStatus":{"planStatus":{"planInfo":{"billingStrategy":"BILLING_STRATEGY_QUOTA"},"weeklyQuotaRemainingPercent":-5,"weeklyQuotaResetAtUnix":"1795939200"}}}',
    '{"userStatus":{"planStatus":{"planInfo":{"billingStrategy":"BILLING_STRATEGY_QUOTA"},"weeklyQuotaRemainingPercent":"NaN"}}}',
    '{"userStatus":{"planStatus":{"planInfo":{"billingStrategy":"BILLING_STRATEGY_QUOTA"},"weeklyQuotaRemainingPercent":true}}}'
)) {
    $unknown = ConvertFrom-DevinQuota -Response $fixture
    Assert-DevinEqual $unknown.State 'unsupported' 'unsupported input state'
    Assert-DevinEqual $unknown.RemainingPercent $null 'unsupported input never fabricates percentage'
}

# Auth status JSON & CLI credentials TOML parsing + HTTPS URL validation
$authOk = ConvertFrom-DevinAuthStatusJson '{"apiKey":"devin-session-token$synthetic","apiServerUrl":"https://server.codeium.com/"}'
Assert-DevinEqual $authOk.ApiKey 'devin-session-token$synthetic' 'auth status apiKey parsed'
Assert-DevinEqual $authOk.ApiServerUrl 'https://server.codeium.com' 'auth status server URL normalized'
$insecureUrl = ConvertFrom-DevinAuthStatusJson '{"apiKey":"devin-session-token$synthetic","apiServerUrl":"http://insecure.example.com"}'
Assert-DevinEqual $insecureUrl.ApiServerUrl 'https://server.codeium.com' 'cleartext HTTP apiServerUrl rejected in favor of default HTTPS'
Assert-DevinEqual (ConvertFrom-DevinAuthStatusJson '{"apiKey":""}') $null 'empty apiKey rejected'

$tomlOk = ConvertFrom-DevinCredentialsToml @"
# synthetic CLI credentials
windsurf_api_key = "devin-session-token`$cli"
api_server_url = "https://server.codeium.com"
"@
Assert-DevinEqual $tomlOk.ApiKey 'devin-session-token$cli' 'TOML windsurf_api_key parsed'
Assert-DevinEqual $tomlOk.ApiServerUrl 'https://server.codeium.com' 'TOML api_server_url parsed'

# Native SQLite read-only verification on synthetic fixture database
Initialize-DevinQuotaSqlite
Assert-DevinEqual ([bool]('SpiritQuota.DevinSqlite' -as [type])) $true 'native Devin SQLite reader compiles'

$fixtureType = @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
namespace SpiritDevinQuotaTest {
    public static class FixtureDatabase {
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] filename, out IntPtr db, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Ansi)]
        private static extern int sqlite3_exec(IntPtr db, string sql, IntPtr callback, IntPtr state, out IntPtr error);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern void sqlite3_free(IntPtr pointer);
        public static void Create(string path, int mode) {
            IntPtr db = IntPtr.Zero;
            IntPtr error = IntPtr.Zero;
            try {
                int code = sqlite3_open_v2(Encoding.UTF8.GetBytes(path + "\0"), out db, 2 | 4, IntPtr.Zero);
                if (code != 0) throw new InvalidOperationException("Fixture SQLite open failed.");
                string json = "{\"apiKey\":\"synthetic-devin-key\"}";
                string value = "'" + json + "'";
                if (mode == 1 || mode == 2) {
                    byte[] bytes = (mode == 1 ? Encoding.UTF8 : Encoding.Unicode).GetBytes(json);
                    value = "X'" + BitConverter.ToString(bytes).Replace("-", "") + "'";
                }
                if (mode == 3) value = "NULL";
                string sql = "CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value BLOB);" +
                    "INSERT INTO ItemTable VALUES ('otherSecretKey', 'must-not-read');";
                if (mode != 4) sql += "INSERT INTO ItemTable VALUES ('windsurfAuthStatus', " + value + ");";
                code = sqlite3_exec(db, sql, IntPtr.Zero, IntPtr.Zero, out error);
                if (code != 0) throw new InvalidOperationException("Fixture SQLite setup failed.");
            } finally {
                if (error != IntPtr.Zero) sqlite3_free(error);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }
    }
}
'@
Add-Type -TypeDefinition $fixtureType -Language CSharp -ErrorAction Stop
$fixtureDirectory = Join-Path ([IO.Path]::GetTempPath()) ('spirit-devin-quota-测试-' + [Guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory($fixtureDirectory)
    foreach ($mode in 0..4) {
        $fixturePath = Join-Path $fixtureDirectory ('fixture-' + $mode + '.vscdb')
        try {
            [SpiritDevinQuotaTest.FixtureDatabase]::Create($fixturePath, $mode)
            $hashBefore = (Get-FileHash -LiteralPath $fixturePath -Algorithm SHA256).Hash
            [IO.File]::SetAttributes($fixturePath, [IO.FileAttributes]::ReadOnly)
            $storedRaw = [SpiritQuota.DevinSqlite]::ReadAuthStatus($fixturePath)
            $expectedRaw = $null
            if ($mode -lt 3) { $expectedRaw = '{"apiKey":"synthetic-devin-key"}' }
            Assert-DevinEqual $storedRaw $expectedRaw 'native SQLite handles text, UTF-8/UTF-16 blobs, NULL and missing key'
            Assert-DevinEqual ((Get-FileHash -LiteralPath $fixturePath -Algorithm SHA256).Hash) $hashBefore 'credential reads leave database bytes unchanged'
        } finally {
            if ([IO.File]::Exists($fixturePath)) {
                [IO.File]::SetAttributes($fixturePath, [IO.FileAttributes]::Normal)
                [IO.File]::Delete($fixturePath)
            }
        }
    }
} finally {
    if ([IO.Directory]::Exists($fixtureDirectory)) { [IO.Directory]::Delete($fixtureDirectory) }
}

Write-Output ('Devin quota tests passed: {0} assertions' -f $script:assertions)
