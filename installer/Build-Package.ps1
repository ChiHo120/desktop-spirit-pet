#Requires -Version 5.1
# Build a complete installer from pinned Rainmeter files and the optimized components.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$RainmeterDir,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$RainmeterSourceZip,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$OutputRoot
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not [Environment]::Is64BitProcess -or -not [IO.File]::Exists($csc)) {
    throw 'Use 64-bit Windows PowerShell with .NET Framework 4.x.'
}

$RainmeterDir = (Get-Item -LiteralPath $RainmeterDir).FullName
$RainmeterSourceZip = (Get-Item -LiteralPath $RainmeterSourceZip).FullName
$OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot) {
    throw "Choose a new folder with -OutputRoot. Path already exists: $OutputRoot"
}
$packageName = 'desktop-layout-0.0.3'
$package = Join-Path $OutputRoot $packageName
$payload = Join-Path $package 'payload'
$runtime = Join-Path $payload 'tasks\Rainmeter'
$notices = Join-Path $runtime 'Notices'
$utf8Bom = [Text.UTF8Encoding]::new($true)

# v4.5.28.3936, x64. Do not collect live skins, settings, shortcuts or logs.
$runtimeHashes = [ordered]@{
    'Rainmeter.exe'               = 'A85B714A58A7AE81EEA974BEE30BE8B70CE794B7C8E21F330AC7D5E92832A8E1'
    'Rainmeter.exe.config'        = 'E46068C9A86EFF44D657A2221B128558468820776BB5902CB5948525F642AD3D'
    'Rainmeter.dll'               = 'F27A74068BA557B903DEAAA3F4941960D3AF319A0238D508B863CF0697C42A9D'
    'Languages\1033.dll'          = '7026C6449BE2852A3CA10789A4F39FA0A279E14725A7581BFA03E420D5BB211D'
    'Languages\2052.dll'          = '71C1314BA0913082FDED19576BC1D290AAA8430DB2EF4382660E9F3950B13B1D'
    'Plugins\AudioLevel.dll'      = 'EDE97B85BE17490B41EF107BF57B8D9B14EDA1BA40F769EF6B71F8DED2F98EFE'
    'Plugins\Win7AudioPlugin.dll' = '5542F2E7034F28C96FB11B9546FB5AFBD2526EE0E8B66D4DD4282A0F5DAB9076'
}
$sourceHash = 'B8A2E2D7407EB4015B7FBDA828F220CF86AE56ACC4F2388A34373F0B1B9D8F9C'

function Assert-PackageHash {
    param([string]$FilePath, [string]$Expected)
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $FilePath).Hash -ne $Expected) {
        throw "SHA-256 mismatch: $FilePath"
    }
}

Assert-PackageHash $RainmeterSourceZip $sourceHash
foreach ($name in $runtimeHashes.Keys) {
    $file = Join-Path $RainmeterDir $name
    Assert-PackageHash $file $runtimeHashes[$name]
    if ($name -match '\.(dll|exe)$' -and (Get-AuthenticodeSignature -LiteralPath $file).Status -ne 'Valid') {
        throw "Invalid Authenticode signature: $file"
    }
}
foreach ($required in 'Build-Optimized.ps1','Setup.cs','Setup.ps1','安装说明.txt') {
    if (-not [IO.File]::Exists((Join-Path $PSScriptRoot $required))) {
        throw "Missing installer input: $required"
    }
}

[void][IO.Directory]::CreateDirectory($package)
& (Join-Path $PSScriptRoot 'Build-Optimized.ps1') -OutputRoot $payload | Out-Null
foreach ($name in 'Setup.ps1','安装说明.txt') {
    [IO.File]::Copy((Join-Path $PSScriptRoot $name), (Join-Path $package $name))
}
$setupExe = Join-Path $package '安装.exe'
$compileOptions = @(
    '/nologo', '/target:winexe', '/reference:System.Windows.Forms.dll',
    '/codepage:65001', '/platform:x64', '/optimize+', "/out:$setupExe",
    (Join-Path $PSScriptRoot 'Setup.cs')
)
& $csc @compileOptions
if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($setupExe)) {
    throw 'Failed to compile the installer launcher.'
}

foreach ($name in $runtimeHashes.Keys) {
    $destination = Join-Path $runtime $name
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
    [IO.File]::Copy((Join-Path $RainmeterDir $name), $destination)
    Assert-PackageHash $destination $runtimeHashes[$name]
}
# Keep the official plugin filename and a byte-identical alias for the skin.
$shortPlugin = Join-Path $runtime 'Plugins\Win7Audio.dll'
[IO.File]::Copy((Join-Path $runtime 'Plugins\Win7AudioPlugin.dll'), $shortPlugin)
Assert-PackageHash $shortPlugin $runtimeHashes['Plugins\Win7AudioPlugin.dll']

[void][IO.Directory]::CreateDirectory($notices)
$bundledSource = Join-Path $notices 'rainmeter-4.5.28.3936-source.zip'
[IO.File]::Copy($RainmeterSourceZip, $bundledSource)
Assert-PackageHash $bundledSource $sourceHash
$licenses = [ordered]@{
    'LICENSE'                                      = 'LICENSE-Rainmeter.txt'
    'Library/pcre/LICENCE'                         = 'LICENSE-PCRE.txt'
    'Library/taglib/COPYING.LGPL'                  = 'TagLib-COPYING.LGPL.txt'
    'Library/taglib/COPYING.MPL'                   = 'TagLib-COPYING.MPL.txt'
    'Plugins/PluginAudioLevel/kiss_fft130/COPYING' = 'LICENSE-KISS-FFT.txt'
}
$headers = [ordered]@{
    'Library/json/json.hpp' = 'LICENSE-JSON.txt'
    'Library/lua/lua/lua.h' = 'LICENSE-Lua.txt'
    'Library/zlib/zlib.h'   = 'LICENSE-zlib.txt'
}
$prefix = 'rainmeter-4.5.28.3936/'
$archive = [IO.Compression.ZipFile]::OpenRead($bundledSource)
try {
    foreach ($name in $licenses.Keys) {
        $entry = $archive.GetEntry($prefix + $name)
        if (-not $entry) { throw "Missing license: $name" }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $notices $licenses[$name]))
    }
    foreach ($name in $headers.Keys) {
        $entry = $archive.GetEntry($prefix + $name)
        if (-not $entry) { throw "Missing header: $name" }
        $reader = [IO.StreamReader]::new($entry.Open())
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
        # Lua's copyright block is at the end. JSON and zlib use file headers.
        $start = if ($name -eq 'Library/lua/lua/lua.h') { $text.LastIndexOf('/*') } else { $text.IndexOf('/*') }
        if ($start -lt 0) { throw "Missing license block: $name" }
        $end = $text.IndexOf('*/', $start + 2)
        if ($end -lt 0) { throw "Truncated license block: $name" }
        $notice = $text.Substring($start, $end + 2 - $start)
        if ($notice -notmatch 'Copyright' -or $notice -notmatch 'Permission') {
            throw "Invalid copyright notice: $name"
        }
        [IO.File]::WriteAllText((Join-Path $notices $headers[$name]), $notice, $utf8Bom)
    }
} finally { $archive.Dispose() }

$credits = @'
Rainmeter 4.5.28.3936 (x64)
Copyright © 2026 Rainmeter Team and contributors.
AudioLevel © 2014 David Grace. Win7Audio © 2010 Reiswaffle.

Rainmeter is free software under the GNU General Public License, version 2
or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY,
including the implied warranties of MERCHANTABILITY or FITNESS FOR A PARTICULAR
PURPOSE. See LICENSE-Rainmeter.txt for the full terms.

These are unmodified runtime files from the portable Windows distribution.
Win7Audio.dll is an identical copy of Win7AudioPlugin.dll.
Release https://github.com/rainmeter/rainmeter/releases/tag/v4.5.28.3936
Commit cbd528813fa72fd48fb946c0e994367ed1aca415
Source https://github.com/rainmeter/rainmeter/archive/refs/tags/v4.5.28.3936.zip
The corresponding source, build files, and third-party notices are included in
rainmeter-4.5.28.3936-source.zip. This directory also contains the notices for
PCRE, TagLib, KISS FFT, JSON for Modern C++, Lua, and zlib.
'@
[IO.File]::WriteAllText((Join-Path $notices 'README.txt'), $credits, $utf8Bom)

# Explicit UTF-8 filenames and forward slashes for Windows PowerShell 5.1.
$zipName = "$packageName-windows-x64.zip"
$zipPath = Join-Path $OutputRoot $zipName
$zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create, [Text.Encoding]::UTF8)
try {
    $files = [IO.Directory]::GetFiles($package, '*', [IO.SearchOption]::AllDirectories)
    [Array]::Sort($files, [StringComparer]::Ordinal)
    foreach ($file in $files) {
        $relative = $file.Substring($package.Length + 1).Replace('\','/')
        $entry = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $file, "$packageName/$relative", [IO.Compression.CompressionLevel]::Optimal
        )
    }
} finally { $zip.Dispose() }

$digest = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$zipPath.sha256", "$digest  $zipName" + [Environment]::NewLine, [Text.Encoding]::ASCII)
Write-Output $zipPath
Write-Output "$zipPath.sha256"
