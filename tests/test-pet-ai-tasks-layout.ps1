param([string]$OutputDirectory = '')

$ErrorActionPreference = 'Stop'
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Run this check with powershell.exe -STA.'
}
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$projectRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $projectRoot 'pet.ps1'
$parseErrors = $null
$tokens = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Pet script has syntax errors.' }

# ai-tasks.ps1 provides Format-SpiritAiElapsed; it only defines types/functions.
. (Join-Path $projectRoot 'ai-tasks.ps1')

foreach ($name in @('Initialize-AiWindow', 'Get-AiAgentIconSource', 'New-AiAgentBadge', 'New-AiTaskIcon', 'Set-AiTaskElapsed', 'New-AiTaskRow', 'Rebuild-AiTaskRows', 'Get-ImAppIconSource', 'New-ImAppBadge', 'New-ImAppIcon', 'Format-ImUnreadCount', 'New-ImMessageRow', 'Rebuild-ImRows', 'Test-ElementInside', 'Test-StripInteractive', 'Get-StripVisibleImItems', 'Add-StripDragHandlers', 'New-StripHeader', 'New-StripPill', 'Update-StripPill', 'Set-StripMinimized', 'Set-StripDocked', 'Update-ImBadges', 'Update-AiTasksDisplay', 'Update-AiTasksPosition')) {
    $definition = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true) | Select-Object -First 1
    if ($null -eq $definition) { throw ('Missing AI window function: ' + $name) }
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Update-AiTasksPosition {}

$script:root = $projectRoot
$window = New-Object System.Windows.Window
$window.Topmost = $true
$window.WindowStyle = 'None'
$window.ShowInTaskbar = $false
$window.Left = -32000
$window.Top = -32000
$window.Width = 1
$window.Height = 1
$window.Show()
$window.Hide()
$settings = @{ ShowAiTasks = $true; ShowImMessages = $true }
$sync = @{ AiTasks = @(); ImUnread = $null }
$script:expanded = $false

Initialize-AiWindow
$aiBody = $script:aiWindow.Content
$aiRows = $script:aiRows
if ($null -eq $aiBody -or $null -eq $aiRows) { throw 'AI window content was not initialized.' }
if ($aiBody.Width -ne 300) { throw 'AI window body must be 300px wide.' }

function New-FakeTask {
    param([string]$Agent, [string]$Id, [string]$Title, [string]$Project, [string]$Step, $StartedUnix)
    return @{ Agent = $Agent; Id = $Id; Title = $Title; Project = $Project; Step = $Step; StartedUnix = $StartedUnix }
}

$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$tasks3 = @(
    (New-FakeTask 'Codex' 'c1' ('x' * 400) '桌面小灵宠' '编辑 pet.ps1' ($now - 3700)),
    (New-FakeTask 'Devin' 'd1' '实现 AI 工作列表功能' 'cursor项目记忆' '运行 powershell.exe -File test.ps1' ($now - 95)),
    (New-FakeTask 'Codex' 'c2' '短标题' '' '思考中' $null)
)

# --- Row building ------------------------------------------------------------
Rebuild-AiTaskRows $tasks3
if ($aiRows.Children.Count -ne 3) { throw ('Expected 3 rows, got ' + $aiRows.Children.Count) }
$firstRow = $aiRows.Children[0]
if ($firstRow -isnot [System.Windows.Controls.Grid]) { throw 'Task row must be a Grid.' }
$icons = @($firstRow.Children | Where-Object { $_ -is [System.Windows.Controls.Image] -or $_ -is [System.Windows.Controls.Border] })
if ($icons.Count -ne 1) { throw 'Task row must contain exactly one agent icon.' }
function Get-Descendants {
    param([System.Windows.DependencyObject]$Node)
    $all = @()
    $count = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($Node)
    for ($i = 0; $i -lt $count; $i++) {
        $child = [System.Windows.Media.VisualTreeHelper]::GetChild($Node, $i)
        $all += $child
        $all += Get-Descendants $child
    }
    return $all
}

$elapsedTexts = @()
foreach ($row in $aiRows.Children) {
    $elapsed = Get-Descendants $row | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 11.5 } | Select-Object -First 1
    if ($null -eq $elapsed) { throw 'Row is missing the elapsed TextBlock.' }
    $elapsedTexts += $elapsed.Text
}
if ($elapsedTexts[2] -ne '--') { throw 'Null StartedUnix must render --.' }
if ($elapsedTexts[0] -eq '--' -or $elapsedTexts[1] -eq '--') { throw 'Set StartedUnix must render an elapsed value.' }

# --- Overflow cap -------------------------------------------------------------
$tasks7 = @($tasks3) + @(
    (New-FakeTask 'Devin' 'd2' '任务四' 'proj' '步骤' ($now - 10)),
    (New-FakeTask 'Codex' 'c3' '任务五' 'proj' '步骤' ($now - 20)),
    (New-FakeTask 'Devin' 'd3' '任务六' 'proj' '步骤' ($now - 30)),
    (New-FakeTask 'Codex' 'c4' '任务七' 'proj' '步骤' ($now - 40))
)
Rebuild-AiTaskRows $tasks7
if ($aiRows.Children.Count -ne 7) { throw ('Expected 6 rows + overflow line, got ' + $aiRows.Children.Count) }
$more = $aiRows.Children[6]
$moreText = -join @([char]0x8fd8, [char]0x6709, ' 1 ', [char]0x4e2a, [char]0x4efb, [char]0x52a1, [char]0x8fd0, [char]0x884c, [char]0x4e2d)
if ($more -isnot [System.Windows.Controls.TextBlock] -or $more.Text -ne $moreText) { throw 'Overflow line text is wrong.' }

# --- Layout: nothing may exceed the 300px body --------------------------------
$renderRoot = New-Object System.Windows.Controls.Border
$renderRoot.Background = [System.Windows.Media.Brushes]::Transparent
$script:aiWindow.Content = $null
$renderRoot.Child = $aiBody

function Measure-AiBody {
    $renderRoot.Measure([System.Windows.Size]::new(4000, 4000))
    $w = [math]::Ceiling($renderRoot.DesiredSize.Width)
    $h = [math]::Ceiling($renderRoot.DesiredSize.Height)
    if ($w -le 0 -or $h -le 0 -or $w -gt 4000 -or $h -gt 4000) { throw ('Unexpected AI window size: {0}x{1}' -f $w, $h) }
    $renderRoot.Arrange([System.Windows.Rect]::new(0, 0, $w, $h))
    $renderRoot.UpdateLayout()
    return @{ Width = $w; Height = $h }
}

$size = Measure-AiBody
if ($aiBody.ActualWidth -gt 300.01) { throw ('AI body overflows 300px: ' + $aiBody.ActualWidth) }
$titleBlock = $null
foreach ($node in (Get-Descendants $aiBody)) {
    if ($node -is [System.Windows.Controls.TextBlock] -and $node.FontSize -eq 12 -and $node.TextTrimming -eq 'CharacterEllipsis') { $titleBlock = $node; break }
}
if ($null -eq $titleBlock) { throw 'Long title TextBlock with CharacterEllipsis not found.' }
if ($titleBlock.ActualWidth -gt 284) { throw ('Title is not constrained inside the 300px body: ' + $titleBlock.ActualWidth) }
foreach ($node in (Get-Descendants $aiBody)) {
    if ($node -is [System.Windows.Controls.TextBlock] -and $node.ActualWidth -gt 300.01) {
        throw ('Text overflows the 300px body: [' + $node.Text.Substring(0, [Math]::Min(30, $node.Text.Length)) + '] width=' + $node.ActualWidth)
    }
}

# --- Display logic ------------------------------------------------------------
$script:aiWindow = [pscustomobject]@{ IsVisible = $false; Owner = $null }
$script:aiWindow | Add-Member -MemberType ScriptMethod -Name Show { $this.IsVisible = $true }
$script:aiWindow | Add-Member -MemberType ScriptMethod -Name Hide { $this.IsVisible = $false }

$sync.AiTasks = @()
Update-AiTasksDisplay
if ($script:aiWindow.IsVisible) { throw 'Empty task list must keep the strip hidden.' }

$sync.AiTasks = $tasks3
$script:aiWindow.IsVisible = $true
$script:expanded = $true
Update-AiTasksDisplay
if ($script:aiWindow.IsVisible) { throw 'Expanded details card must hide the AI strip.' }
$script:expanded = $false

$settings.ShowAiTasks = $false
$script:aiWindow.IsVisible = $true
Update-AiTasksDisplay
if ($script:aiWindow.IsVisible) { throw 'ShowAiTasks off must hide the AI strip.' }
$settings.ShowAiTasks = $true

$window.Hide()
$sync.AiTasks = $tasks3
$script:aiWindow.IsVisible = $false
Update-AiTasksDisplay
if ($script:aiWindow.IsVisible) { throw "Strip must wait until the pet window is visible." }
$window.Show()
Update-AiTasksDisplay
if (-not $script:aiWindow.IsVisible) { throw "Tasks must show the AI strip." }
$childrenBefore = @($aiRows.Children)
$firstBefore = $aiRows.Children[0]
Update-AiTasksDisplay
if ($aiRows.Children.Count -ne $childrenBefore.Count -or $aiRows.Children[0] -ne $firstBefore) { throw 'Unchanged signature must not rebuild rows.' }

$sync.AiTasks = $tasks7
Update-AiTasksDisplay
if ($aiRows.Children.Count -ne 7) { throw 'Seven tasks must produce 6 rows + overflow line.' }
if (-not $script:aiWindow.IsVisible) { throw 'Seven tasks must keep the AI strip visible.' }

# Badge fallback when icon files are missing.
$savedRoot = $script:root
$script:root = Join-Path $env:TEMP ('ai-icon-missing-' + [guid]::NewGuid().ToString('N'))
$script:aiIconImages = @{}
$badgeRow = New-AiTaskRow (New-FakeTask 'Devin' 'd9' 't' 'p' 's' $now)
$badgeIcon = $badgeRow.Row.Children[0]
if ($badgeIcon -isnot [System.Windows.Controls.Border]) { throw 'Missing icon file must fall back to letter badge.' }
$script:root = $savedRoot
$script:aiIconImages = @{}
$codexImageRow = New-AiTaskRow (New-FakeTask 'Codex' 'c9' 't' 'p' 's' $now)
if ($codexImageRow.Row.Children[0] -isnot [System.Windows.Controls.Image]) { throw 'Codex icon must load from assets.' }
$devinImageRow = New-AiTaskRow (New-FakeTask 'Devin' 'd9' 't' 'p' 's' $now)
if ($devinImageRow.Row.Children[0] -isnot [System.Windows.Controls.Image]) { throw 'Devin icon must load from assets.' }

Write-Output ('PET_AI_TASKS_LAYOUT_OK rows=' + $aiRows.Children.Count + ' body=' + [math]::Round($aiBody.ActualWidth, 1) + 'x' + [math]::Round($aiBody.ActualHeight, 1))
