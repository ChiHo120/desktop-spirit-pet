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

. (Join-Path $projectRoot 'ai-tasks.ps1')
. (Join-Path $projectRoot 'im-messages.ps1')

$wanted = @(
    'Initialize-ImPreviewWindow', 'New-ImPreviewChatHeader', 'New-ImPreviewEntryRow',
    'New-ImPreviewChatSection', 'Get-ImPreviewSignature', 'Update-ImPreviewContent',
    'Update-ImPreview', 'Update-ImPreviewPosition', 'Close-ImPreview', 'Toggle-ImPreview',
    'Schedule-ImPreviewCloseCheck', 'Invoke-PetBarClick',
    'Get-ImAppIconSource', 'New-ImAppBadge', 'New-ImAppIcon', 'Format-ImUnreadCount'
)
foreach ($name in $wanted) {
    $definition = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true) | Select-Object -First 1
    if ($null -eq $definition) { throw ('Missing preview function: ' + $name) }
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Update-AiTasksPosition {}
function Update-AiTasksDisplay {}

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
$script:scale = 0.72
$script:expanded = $false
$script:imIconImages = @{}
$sync = @{ ImHistory = $null }

Initialize-ImPreviewWindow
$realPvWindow = $script:imPreviewWindow
$pvFrame = $script:imPreviewWindow.Content
$pvBody = $script:imPreviewBody
$pvScroll = $script:imPreviewScroll
if ($null -eq $pvBody -or $null -eq $pvScroll) { throw 'Preview content was not initialized.' }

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
function New-HistRec {
    param([string]$App, [string]$Chat, [int]$Unread, $Entries)
    return @{ App = $App; Chat = $Chat; Unread = $Unread; Sig = 'sig'; Entries = @($Entries) }
}
function New-HistEntry {
    param([string]$Sender, [string]$Text, [long]$Seen)
    return @{ Sender = $Sender; Text = $Text; Time = '10:00'; SeenUnix = $Seen }
}
# PS5.1 cannot parse multi-line parenthesized values inside a hashtable literal;
# build the fake history with indexer assignments instead.
function New-FakeImHistory {
    $h = @{}
    $h['Feishu|群A'] = (New-HistRec 'Feishu' '群A' 5 @(
        (New-HistEntry '甲' '第一条消息' ($script:now - 300)),
        (New-HistEntry '乙' ('长文' * 200) ($script:now - 200)),
        (New-HistEntry '' '第三条' ($script:now - 100))
    ))
    $h['Feishu|群B'] = (New-HistRec 'Feishu' '群B' 9 @(
        (New-HistEntry '丙' '只有一条' ($script:now - 400))
    ))
    $h['WeChat|文件传输助手'] = (New-HistRec 'WeChat' '文件传输助手' 2 @(
        (New-HistEntry '' '微信预览一' ($script:now - 500)),
        (New-HistEntry '' '微信预览二' ($script:now - 50))
    ))
    return $h
}

$script:now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$script:imPreviewApp = 'Feishu'
$script:imPreviewOpen = $true
$sync.ImHistory = New-FakeImHistory

Update-ImPreviewContent
$sections = @($pvBody.Children | Where-Object { $_ -is [System.Windows.Controls.StackPanel] })
if ($sections.Count -ne 3) { throw ('Expected 3 chat sections, got ' + $sections.Count) }

function Get-SectionChatName {
    param($Section)
    $name = Get-Descendants $Section | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 12.5 } | Select-Object -First 1
    if ($null -eq $name) { return '' }
    return $name.Text
}
$names = @($sections | ForEach-Object { Get-SectionChatName $_ })
if (($names -join '|') -ne '群A|群B|文件传输助手') { throw ('Feishu-first order wrong: ' + ($names -join '|')) }

# Dividers between groups.
$dividerCount = @($pvBody.Children | Where-Object { $_ -is [System.Windows.Controls.Border] -and $_.Height -eq 1 }).Count
if ($dividerCount -ne 2) { throw ('Expected 2 dividers, got ' + $dividerCount) }

# Entry order oldest -> newest inside 群A (3 entries).
$boxesA = @(Get-Descendants $sections[0] | Where-Object { $_ -is [System.Windows.Controls.TextBox] } | ForEach-Object { $_.Text })
if ($boxesA.Count -ne 3) { throw ('群A expected 3 entries, got ' + $boxesA.Count) }
if ($boxesA[0] -ne '第一条消息' -or $boxesA[2] -ne '第三条') { throw 'Entry order must be oldest to newest.' }
if (-not $boxesA[1].StartsWith('长文长文')) { throw 'Long entry text missing.' }

# Sender only on entries that have one.
$sendersA = @(Get-Descendants $sections[0] | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 11 -and $_.FontWeight -eq [System.Windows.FontWeights]::SemiBold } | ForEach-Object { $_.Text })
if (($sendersA -join '|') -ne '甲|乙') { throw ('Sender lines wrong: ' + ($sendersA -join '|')) }

# N>M note on 群B (Unread 9 > 1 entry).
$note = Get-Descendants $sections[1] | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.Text -like '*未能逐条记录*' } | Select-Object -First 1
if ($null -eq $note) { throw 'N>M note missing for 群B.' }
if ($note.Text -notlike '*8*') { throw 'N>M note count wrong: ' + $note.Text }

# 已记录 M/N text.
$counts = @(Get-Descendants $pvBody | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.Text -like '已记录*' } | ForEach-Object { $_.Text })
if (($counts -join '|') -ne '已记录 3/5 条|已记录 1/9 条|已记录 2/2 条') { throw ('Recorded counts wrong: ' + ($counts -join '|')) }

# WeChat app first when opened for WeChat.
$script:imPreviewApp = 'WeChat'
Update-ImPreviewContent
$sections = @($pvBody.Children | Where-Object { $_ -is [System.Windows.Controls.StackPanel] })
$names2 = @($sections | ForEach-Object { Get-SectionChatName $_ })
if (($names2 -join '|') -ne '文件传输助手|群A|群B') { throw ('WeChat-first order wrong: ' + ($names2 -join '|')) }
$script:imPreviewApp = 'Feishu'
Update-ImPreviewContent

# --- Measure: long text wraps inside 400px body -------------------------------
$renderRoot = New-Object System.Windows.Controls.Border
$renderRoot.Background = [System.Windows.Media.Brushes]::Transparent
$realPvWindow.Content = $null
$renderRoot.Child = $pvFrame
$renderRoot.Measure([System.Windows.Size]::new(4000, 4000))
$w = [math]::Ceiling($renderRoot.DesiredSize.Width)
$h = [math]::Ceiling($renderRoot.DesiredSize.Height)
if ($w -le 0 -or $h -le 0 -or $w -gt 4000 -or $h -gt 4000) { throw ('Unexpected preview size: {0}x{1}' -f $w, $h) }
$renderRoot.Arrange([System.Windows.Rect]::new(0, 0, $w, $h))
$renderRoot.UpdateLayout()
$longBox = $null
foreach ($node in (Get-Descendants $renderRoot)) {
    if ($node -is [System.Windows.Controls.TextBox] -and $node.Text.StartsWith('长文长文')) { $longBox = $node; break }
}
if ($null -eq $longBox) { throw 'Long text TextBox not found after layout.' }
if ($longBox.ActualWidth -gt 385) { throw ('Long text overflows body width: ' + $longBox.ActualWidth) }
if ($longBox.ActualHeight -lt 30) { throw ('Long text did not wrap to multiple lines: height=' + $longBox.ActualHeight) }
foreach ($node in (Get-Descendants $renderRoot)) {
    if ($node -is [System.Windows.Controls.TextBlock] -and $node.ActualWidth -gt 410) {
        throw ('Header/text overflows preview width: ' + $node.Text.Substring(0, [Math]::Min(20, $node.Text.Length)) + ' w=' + $node.ActualWidth)
    }
}

# --- Empty state ---------------------------------------------------------------
$sync.ImHistory = @{}
Update-ImPreviewContent
$emptyText = Get-Descendants $pvBody | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.Text -eq '暂无未读消息' } | Select-Object -First 1
if ($null -eq $emptyText) { throw 'Empty state text missing.' }
$sync.ImHistory = New-FakeImHistory
Update-ImPreviewContent

# --- Header --------------------------------------------------------------------
$allText = @(Get-Descendants $renderRoot | Where-Object { $_ -is [System.Windows.Controls.TextBlock] } | ForEach-Object { $_.Text })
if ($allText -notcontains '未读预览') { throw 'Header title missing.' }
if ($allText -notcontains '不打开会话 · 对方不会看到已读') { throw 'Header hint missing.' }

# --- Signature stability ---------------------------------------------------------
$sig1 = Get-ImPreviewSignature
$sig2 = Get-ImPreviewSignature
if ($sig1 -ne $sig2) { throw 'Signature must be deterministic.' }
if ($sig1 -eq '') { throw 'Signature must be non-empty with history.' }
$sync.ImHistory = @{}
if ((Get-ImPreviewSignature) -ne '') { throw 'Empty history must give empty signature.' }
$sync.ImHistory = New-FakeImHistory

# --- Click routing ---------------------------------------------------------------
$script:fakeInside = @{ WeChatHeadBadge = $false; FeishuHeadBadge = $false }
function Test-Inside($Source, $name) { return [bool]$script:fakeInside[$name] }
$script:toggleCalls = @()
function Toggle-ImPreview($App) { $script:toggleCalls += ,$App }
$script:closeCalls = 0
function Close-ImPreview { $script:closeCalls++ }
$script:expandCalls = 0
function Set-Expanded($Show) { $script:expandCalls++ }

$script:fakeInside.WeChatHeadBadge = $true
Invoke-PetBarClick ([pscustomobject]@{ Fake = 'src' })
if (($script:toggleCalls -join ',') -ne 'WeChat') { throw 'WeChat badge must open WeChat preview.' }
if ($script:expandCalls -ne 0) { throw 'Badge click must not toggle details.' }
if ($script:closeCalls -ne 0) { throw 'Badge click must not close-then-open.' }

$script:toggleCalls = @()
$script:fakeInside.WeChatHeadBadge = $false
$script:fakeInside.FeishuHeadBadge = $true
Invoke-PetBarClick ([pscustomobject]@{ Fake = 'src2' })
if (($script:toggleCalls -join ',') -ne 'Feishu') { throw 'Feishu badge must open Feishu preview.' }
if ($script:expandCalls -ne 0) { throw 'Feishu badge click must not toggle details.' }

$script:toggleCalls = @()
$script:fakeInside.FeishuHeadBadge = $false
Invoke-PetBarClick ([pscustomobject]@{ Fake = 'body' })
if ($script:toggleCalls.Count -ne 0) { throw 'Body click must not open preview.' }
if ($script:closeCalls -ne 1) { throw 'Body click must close preview first.' }
if ($script:expandCalls -ne 1) { throw 'Body click must toggle details.' }

$window.Hide()
Write-Output 'PET_IM_PREVIEW_LAYOUT_OK'
