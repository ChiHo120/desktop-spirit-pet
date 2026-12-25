param([string]$OutputDirectory = '')

$ErrorActionPreference = 'Stop'
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Run this check with powershell.exe -STA.'
}
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'pet.ps1'
$parseErrors = $null
$tokens = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Pet script has syntax errors.' }
$markup = $ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $node.Value -like '<Window*'
}, $true) | Select-Object -First 1
if ($null -eq $markup) { throw 'Pet window markup was not found.' }
$window = [System.Windows.Markup.XamlReader]::Parse($markup.Value)

# Exercise the real UI functions without starting workers or reading credentials.
foreach ($name in @('Find', 'Set-QuotaDisplay', 'Set-CodexQuotaDisplay', 'Get-TokenDollarRatio')) {
    $definition = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true) | Select-Object -First 1
    if ($null -eq $definition) { throw ('Missing display function: ' + $name) }
    . ([scriptblock]::Create($definition.Extent.Text))
}
$card = Find 'Card'
if ($card.Visibility -ne 'Collapsed') { throw 'Details must be collapsed on launch.' }

$quotaControls = @(
    'CodexCardWindowBadge', 'CodexQuotaBar', 'CodexQuotaVal',
    'CodexQuotaHint',
    'TokenCardApiBadge', 'TokenQuotaBar', 'TokenQuotaVal', 'TokenQuotaHint'
)
$headControls = @('Pet', 'CodexHeadBadge', 'CodexHeadWindowBadge', 'CodexHeadVal', 'CodexHeadWindowText', 'TokenQuotaBadge', 'TokenHeadApiBadge', 'TokenQuotaHeadVal', 'PetArt')
$controlMap = @{}
foreach ($name in ($quotaControls + $headControls + @('TokenQuotaSection'))) {
    $controlMap[$name] = $window.FindName($name)
    if ($null -eq $controlMap[$name]) { throw ('Missing quota control: ' + $name) }
}
$content = $window.Content
$window.Content = $null
$renderRoot = New-Object System.Windows.Controls.Border
$renderRoot.Background = [System.Windows.Media.Brushes]::Transparent
$renderRoot.Child = $content

function Update-TestLayout {
    # First settle any invalidated descendants (badge text and card visibility).
    $renderRoot.UpdateLayout()
    $renderRoot.InvalidateMeasure()
    $renderRoot.Measure([System.Windows.Size]::new(1600, 1600))
    $script:width = [math]::Ceiling($renderRoot.DesiredSize.Width)
    $script:height = [math]::Ceiling($renderRoot.DesiredSize.Height)
    if ($width -le 0 -or $height -le 0 -or $width -gt 1600 -or $height -gt 1600) {
        throw ('Unexpected pet window size: {0}x{1}' -f $width, $height)
    }
    $renderRoot.Arrange([System.Windows.Rect]::new(0, 0, $width, $height))
    $renderRoot.UpdateLayout()
}

function Get-ControlBounds {
    param([string]$Name)
    $control = $controlMap[$Name]
    return $control.TransformToAncestor($renderRoot).TransformBounds([System.Windows.Rect]::new($control.RenderSize))
}

function Test-ControlShown {
    param([string]$Name)
    $node = $controlMap[$Name]
    while ($null -ne $node) {
        if ($node -is [System.Windows.UIElement] -and $node.Visibility -ne 'Visible') { return $false }
        $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
    }
    return $true
}

function Assert-ControlsFit {
    param([string[]]$Names)
    foreach ($name in $Names) {
        $bounds = Get-ControlBounds $name
        if (-not (Test-ControlShown $name) -or $bounds.Width -le 0 -or $bounds.Height -le 0 -or $bounds.Left -lt -0.5 -or $bounds.Top -lt -0.5 -or $bounds.Right -gt ($width + 0.5) -or $bounds.Bottom -gt ($height + 0.5)) {
            throw ('Quota control is outside the pet window: {0}, window={1}x{2}, bounds={3},{4},{5},{6}' -f $name, $width, $height, $bounds.Left, $bounds.Top, $bounds.Right, $bounds.Bottom)
        }
    }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Label)
    if ($Actual -ne $Expected) { throw ('{0}: expected {1}, got {2}' -f $Label, $Expected, $Actual) }
}

function Assert-HeadReading {
    param([string]$Prefix, [string]$Text, [double]$Percent, [string]$Color)
    $headValue = $controlMap[$Prefix + 'HeadVal']
    $bar = $controlMap[$Prefix + 'QuotaBar']
    Assert-Equal $headValue.Text $Text ($Prefix + ' text')
    if ($Color -eq 'CHROMA') {
        if ($headValue.Foreground -isnot [System.Windows.Media.LinearGradientBrush]) {
            throw ($Prefix + ' expected chroma LinearGradientBrush foreground.')
        }
    } else {
        Assert-Equal $headValue.Foreground.Color.ToString() $Color ($Prefix + ' color')
    }
    if ($bar -and $card.Visibility -eq 'Visible') {
        $expectedWidth = $bar.Parent.ActualWidth * ($Percent / 100.0)
        if ([math]::Abs($bar.Width - $expectedWidth) -gt 0.01) { throw ($Prefix + ' progress is incorrect.') }
    }
}

function Save-Preview {
    param([string]$Name)
    if (-not $OutputDirectory) { return }
    $imagePath = Join-Path $OutputDirectory ($Name + '.png')
    $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new([int]$width * 2, [int]$height * 2, 192, 192, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($renderRoot)
    $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [System.IO.File]::Open($imagePath, [System.IO.FileMode]::CreateNew)
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
    Write-Output $imagePath
}

$stamp = [datetime]'2026-10-27T12:00:00'
$codex = @{
    State = 'ok'; Text = '2%'; Detail = '周已用 2% · 12-31 17:27 重置 · PRO'
    UsedPercent = 2; WindowLabel = '周'; UpdatedAt = $stamp
}
$dailyPrefix = -join @([char]0x4eca, [char]0x65e5, [char]0x5269, [char]0x4f59, ' ')
$cachedPrefix = -join @([char]0x7f13, [char]0x5b58, ' ')
$token = @{ State = 'ok'; Text = ($dailyPrefix + '$324.56'); Detail = 'DAILY-ONLY'; RemainingPercent = 81.1; UpdatedAt = $stamp }

Update-TestLayout
Set-CodexQuotaDisplay $codex
Set-QuotaDisplay 'Token' $token '#A78BFA'
Update-TestLayout
Set-QuotaDisplay 'Token' $token '#A78BFA'
Assert-HeadReading 'Codex' '2%' 2 'CHROMA'
Assert-HeadReading 'TokenQuota' '$324.56' 81.1 'CHROMA'
Assert-Equal $controlMap.CodexHeadWindowText.Text '周已用' 'head window'
if ($controlMap.CodexHeadBadge.ToolTip -notlike '*12-31 17:27*12:00:00*') { throw 'Missing reset or update time.' }
if ($controlMap.TokenQuotaBadge.ToolTip -notmatch 'DAILY-ONLY|12:00:00') { throw 'Daily badge must include detail and update time.' }

foreach ($percent in @(0, 2, 20, 75, 89, 90, 100)) {
    $reading = $codex.Clone()
    $reading.UsedPercent = $percent
    $reading.Text = "$percent%"
    if ($percent -eq 100) { $reading.State = 'quota-exhausted' }
    $token.RemainingPercent = $percent
    Set-CodexQuotaDisplay $reading
    Set-QuotaDisplay 'Token' $token '#A78BFA'
    $codexColor = $apiColor = 'CHROMA'
    if ($percent -ge 90) { $codexColor = '#FFFB7185' }
    elseif ($percent -ge 75) { $codexColor = '#FFFBBF24' }
    if ($percent -le 10) { $apiColor = '#FFFB7185' }
    elseif ($percent -le 25) { $apiColor = '#FFFBBF24' }
    Assert-HeadReading 'Codex' "$percent%" $percent $codexColor
    Assert-HeadReading 'TokenQuota' '$324.56' $percent $apiColor
}

$cached = $codex.Clone()
$cached.State = 'stale'
Set-CodexQuotaDisplay $cached
Assert-HeadReading 'Codex' ($cachedPrefix + '2%') 2 '#FFFBBF24'
foreach ($state in @('auth', 'disabled', 'loading', 'unsupported', 'insecure', 'error', 'rate-limited')) {
    Set-CodexQuotaDisplay @{ State = $state; Text = 'STATE-ONLY' }
    Assert-HeadReading 'Codex' 'STATE-ONLY' 0 '#FF8EA0B8'
}
foreach ($state in @('stale', 'auth', 'disabled', 'loading', 'unsupported', 'insecure', 'error', 'rate-limited')) {
    Set-QuotaDisplay 'Token' @{ State = $state } '#A78BFA'
    if (Test-ControlShown 'TokenQuotaBadge') { throw ('Unavailable API badge should hide for ' + $state) }
    if ($controlMap.TokenQuotaSection.Visibility -ne 'Collapsed') { throw ('API section should collapse for ' + $state) }
}
foreach ($state in @('quota-exhausted', 'window-exhausted')) {
    Set-QuotaDisplay 'Token' @{ State = $state; RemainingPercent = 0 } '#A78BFA'
    if (-not (Test-ControlShown 'TokenQuotaBadge')) { throw 'Exhausted API badge should remain visible.' }
    Assert-HeadReading 'TokenQuota' '$0.00' 0 '#FFFB7185'
}
$token.RemainingPercent = 81.1

foreach ($scale in @(0.1, 0.72, 1.4)) {
    (Find 'RootScale').ScaleX = $scale
    (Find 'RootScale').ScaleY = $scale
    foreach ($show in @($false, $true, $false)) {
        # The detached details window is covered separately by test-pet-details-window.ps1.
        $card.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }
        Update-TestLayout
        Set-CodexQuotaDisplay $codex
        Set-QuotaDisplay 'Token' $token '#A78BFA'
        Update-TestLayout
        Assert-ControlsFit $headControls
        $art = Get-ControlBounds 'PetArt'
        $badge = Get-ControlBounds 'CodexHeadBadge'
        if ($art.Right -gt $badge.Left -or $badge.Right -gt (Get-ControlBounds 'TokenQuotaBadge').Left) {
            throw 'Head badges overlap.'
        }
        if ($show) {
            Assert-ControlsFit $quotaControls
            Assert-HeadReading 'Codex' '2%' 2 'CHROMA'
            Assert-Equal $controlMap.CodexQuotaVal.Text '2%' 'card usage'
            $lastBottom = 0.0
            foreach ($name in @('CodexQuotaVal', 'CodexQuotaHint', 'TokenQuotaVal', 'TokenQuotaHint')) {
                $bounds = Get-ControlBounds $name
                if ($bounds.Top -lt $lastBottom) { throw ('Quota rows overlap at: ' + $name) }
                $lastBottom = $bounds.Bottom
            }
        } else {
            foreach ($name in $quotaControls) {
                if (Test-ControlShown $name) { throw ('Other quotas must be click-to-open: ' + $name) }
            }
            if ($width -gt [math]::Ceiling((Find 'Pet').ActualWidth * $scale) + 1) { throw 'Collapsed card still occupies window space.' }
        }
        Write-Output ('PET_QUOTA_LAYOUT_OK scale={0} expanded={1} {2}x{3}' -f $scale, $show, $width, $height)
        if ($scale -eq 0.72) {
            $previewName = 'pet-compact'
            if ($show) { $previewName = 'pet-expanded' }
            if (-not $script:previewSaved) { $script:previewSaved = @{} }
            if (-not $script:previewSaved[$previewName]) { Save-Preview $previewName; $script:previewSaved[$previewName] = $true }
        }
    }
}
Write-Output 'PET_QUOTA_HEAD_READINGS_OK'
