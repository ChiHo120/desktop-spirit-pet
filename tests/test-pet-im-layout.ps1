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

foreach ($name in @('Initialize-AiWindow', 'Get-AiAgentIconSource', 'New-AiAgentBadge', 'New-AiTaskIcon', 'Set-AiTaskElapsed', 'New-AiTaskRow', 'Rebuild-AiTaskRows', 'Get-ImAppIconSource', 'New-ImAppBadge', 'New-ImAppIcon', 'Format-ImUnreadCount', 'New-ImMessageRow', 'Rebuild-ImRows', 'Test-ElementInside', 'Test-StripInteractive', 'Get-StripVisibleImItems', 'Add-StripDragHandlers', 'New-StripHeader', 'New-StripPill', 'Update-StripPill', 'Set-StripMinimized', 'Set-StripDocked', 'Update-ImBadges', 'Update-AiTasksDisplay', 'Update-AiTasksPosition')) {
    $definition = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true) | Select-Object -First 1
    if ($null -eq $definition) { throw ('Missing strip function: ' + $name) }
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
$settings = @{ ShowAiTasks = $true; ShowImMessages = $true; StripDocked = $true; StripMinimized = $false; StripLeft = $null; StripTop = $null }
$sync = @{ AiTasks = @(); ImUnread = $null }
$script:expanded = $false

Initialize-AiWindow
$realAiWindow = $script:aiWindow
$aiBody = $script:aiWindow.Content
$aiRows = $script:aiRows
$imRows = $script:imRows
$imDivider = $script:imDivider
$stripRows = $script:stripRows
if ($null -eq $aiBody -or $null -eq $aiRows -or $null -eq $imRows -or $null -eq $imDivider -or $null -eq $stripRows) { throw 'Strip content was not initialized.' }
if ($aiBody.Width -ne 300) { throw 'Strip body must be 300px wide.' }
if ($stripRows.Children.Count -ne 4) { throw 'Strip body must hold header + AI rows + divider + IM rows.' }
if ($stripRows.Children[0] -isnot [System.Windows.Controls.Border] -or $stripRows.Children[0].Tag -ne 'hit') { throw 'Strip header must be an interactive Border.' }
if ($stripRows.Children[1] -ne $aiRows -or $stripRows.Children[2] -ne $imDivider -or $stripRows.Children[3] -ne $imRows) { throw 'Strip child order is wrong.' }
if ($imDivider.Visibility -ne 'Collapsed') { throw 'Divider must start collapsed.' }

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

function New-FakeTask {
    param([string]$Agent, [string]$Id, [string]$Title, [string]$Project, [string]$Step, $StartedUnix)
    return @{ Agent = $Agent; Id = $Id; Title = $Title; Project = $Project; Step = $Step; StartedUnix = $StartedUnix }
}
function New-FakeImItem {
    param([string]$App, [string]$Chat, [string]$Sender, [string]$Preview, [string]$Time, [int]$Unread)
    return [pscustomobject]@{ App = $App; Chat = $Chat; Sender = $Sender; Preview = $Preview; Time = $Time; Unread = $Unread }
}

# --- Display logic: 2 AI tasks + 7 unread chats -------------------------------
$script:aiWindow = [pscustomobject]@{ IsVisible = $false; Owner = $null }
$script:aiWindow | Add-Member -MemberType ScriptMethod -Name Show { $this.IsVisible = $true }
$script:aiWindow | Add-Member -MemberType ScriptMethod -Name Hide { $this.IsVisible = $false }

$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$tasks2 = @(
    (New-FakeTask 'Codex' 'c1' 'AI 任务一' 'proj' '步骤一' ($now - 60)),
    (New-FakeTask 'Devin' 'd1' 'AI 任务二' 'proj' '步骤二' ($now - 30))
)
$wechatItems = @(
    (New-FakeImItem 'WeChat' '文件传输助手' '' '收到一张图片' '11:35' 3),
    (New-FakeImItem 'WeChat' '项目群' '' '最新消息预览' '10:20' 2)
)
$feishuItems = @(
    (New-FakeImItem 'Feishu' '图像时间同步群' '叮人' '@名字 数据采集' '11:50' 4),
    (New-FakeImItem 'Feishu' '工时机器人' '' '请及时提交工时' '10:17' 1),
    (New-FakeImItem 'Feishu' '大群' '某人' '一条很长的消息预览内容用于测试省略号裁剪效果是否正常工作' '昨天' 5),
    (New-FakeImItem 'Feishu' '另一群' '乙' '短消息' '星期日' 2),
    (New-FakeImItem 'Feishu' '第三群' '丙' '再一条' '12/05' 1)
)
$sync.AiTasks = $tasks2
$sync.ImUnread = [pscustomobject]@{
    WeChat = [pscustomobject]@{ Available = $true; Total = 5; Items = $wechatItems }
    Feishu = [pscustomobject]@{ Available = $true; Total = 13; Items = $feishuItems }
}
$window.Show()
Update-AiTasksDisplay
if (-not $script:aiWindow.IsVisible) { throw 'Strip must show with AI tasks and unread chats.' }
if ($aiRows.Children.Count -ne 2) { throw ('Expected 2 AI rows, got ' + $aiRows.Children.Count) }
if ($imRows.Children.Count -ne 6) { throw ('Expected 5 IM rows + overflow line, got ' + $imRows.Children.Count) }
$moreIm = $imRows.Children[5]
$moreImText = -join @([char]0x8fd8, [char]0x6709, ' 2 ', [char]0x4e2a, [char]0x4f1a, [char]0x8bdd, [char]0x6709, [char]0x672a, [char]0x8bfb)
if ($moreIm -isnot [System.Windows.Controls.TextBlock] -or $moreIm.Text -ne $moreImText) { throw 'IM overflow line text is wrong: ' + $moreIm.Text }
if ($imDivider.Visibility -ne 'Visible') { throw 'Divider must be visible with both sections.' }

# Row order: WeChat rows first, then Feishu.
$chatNames = @()
foreach ($row in $imRows.Children) {
    if ($row -isnot [System.Windows.Controls.Grid]) { continue }
    $chat = Get-Descendants $row | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 12 -and $_.FontWeight -eq [System.Windows.FontWeights]::Bold } | Select-Object -First 1
    if ($null -ne $chat) { $chatNames += $chat.Text }
}
$expectedOrder = @('文件传输助手', '项目群', '图像时间同步群', '工时机器人', '大群')
if (($chatNames -join '|') -ne ($expectedOrder -join '|')) { throw ('IM row order wrong: ' + ($chatNames -join '|')) }

# App icons must load from assets (inside the interactive icon host).
$firstImRow = $imRows.Children[0]
$firstIcon = Get-Descendants $firstImRow | Where-Object { $_ -is [System.Windows.Controls.Image] } | Select-Object -First 1
if ($null -eq $firstIcon) { throw 'WeChat icon must load from assets/wechat.png.' }
$thirdImRow = $imRows.Children[2]
$thirdIcon = Get-Descendants $thirdImRow | Where-Object { $_ -is [System.Windows.Controls.Image] } | Select-Object -First 1
if ($null -eq $thirdIcon) { throw 'Feishu icon must load from assets/feishu.png.' }

# Red count pill on each row.
$pills = @()
foreach ($row in @($imRows.Children[0], $imRows.Children[1], $imRows.Children[2])) {
    $pillTexts = Get-Descendants $row | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 9.5 } | ForEach-Object { $_.Text }
    $pills += ($pillTexts -join ',')
}
if (($pills -join ';') -ne '3;2;4') { throw ('Row unread pills wrong: ' + ($pills -join ';')) }

# Sender run present only on Feishu rows with sender.
$senderTexts = @()
foreach ($row in @($imRows.Children[0], $imRows.Children[2])) {
    $line2 = Get-Descendants $row | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 10.5 -and $_.TextTrimming -eq 'CharacterEllipsis' } | Select-Object -First 1
    $senderRun = $null
    if ($null -ne $line2) {
        foreach ($inline in $line2.Inlines) {
            if ($inline -is [System.Windows.Documents.Run] -and $inline.FontWeight -eq [System.Windows.FontWeights]::SemiBold) { $senderRun = $inline.Text }
        }
    }
    $senderTexts += [string]$senderRun
}
if (($senderTexts -join '|') -ne '|叮人: ') { throw ('Sender runs wrong: ' + ($senderTexts -join '|')) }

# --- Layout: nothing may exceed the 300px body --------------------------------
$renderRoot = New-Object System.Windows.Controls.Border
$renderRoot.Background = [System.Windows.Media.Brushes]::Transparent
$realAiWindow.Content = $null
$renderRoot.Child = $aiBody
$renderRoot.Measure([System.Windows.Size]::new(4000, 4000))
$w = [math]::Ceiling($renderRoot.DesiredSize.Width)
$h = [math]::Ceiling($renderRoot.DesiredSize.Height)
if ($w -le 0 -or $h -le 0 -or $w -gt 4000 -or $h -gt 4000) { throw ('Unexpected strip size: {0}x{1}' -f $w, $h) }
$renderRoot.Arrange([System.Windows.Rect]::new(0, 0, $w, $h))
$renderRoot.UpdateLayout()
if ($aiBody.ActualWidth -gt 300.01) { throw ('Strip body overflows 300px: ' + $aiBody.ActualWidth) }
$ellipsisCount = 0
foreach ($node in (Get-Descendants $aiBody)) {
    if ($node -is [System.Windows.Controls.TextBlock]) {
        if ($node.TextTrimming -eq 'CharacterEllipsis') { $ellipsisCount++ }
        if ($node.ActualWidth -gt 300.01) {
            throw ('Text overflows the 300px body: [' + $node.Text.Substring(0, [Math]::Min(30, $node.Text.Length)) + '] width=' + $node.ActualWidth)
        }
    }
}
if ($ellipsisCount -lt 4) { throw 'Expected ellipsis trimming on chat/title/preview lines.' }

# --- Toggles ------------------------------------------------------------------
$settings.ShowImMessages = $false
Update-AiTasksDisplay
if (-not $script:aiWindow.IsVisible) { throw 'AI tasks must keep the strip visible when IM is off.' }
if ($imRows.Children.Count -ne 0) { throw 'ShowImMessages off must clear IM rows.' }
if ($imDivider.Visibility -ne 'Collapsed') { throw 'Divider must collapse when IM rows are empty.' }
$settings.ShowImMessages = $true

$settings.ShowAiTasks = $false
Update-AiTasksDisplay
if (-not $script:aiWindow.IsVisible) { throw 'IM unread must keep the strip visible when AI is off.' }
if ($aiRows.Children.Count -ne 0) { throw 'ShowAiTasks off must clear AI rows.' }
$settings.ShowAiTasks = $true
Update-AiTasksDisplay
if ($aiRows.Children.Count -ne 2) { throw 'AI rows must return when ShowAiTasks is back on.' }

$script:expanded = $true
Update-AiTasksDisplay
if ($script:aiWindow.IsVisible) { throw 'Expanded details card must hide the strip.' }
$script:expanded = $false
Update-AiTasksDisplay
if (-not $script:aiWindow.IsVisible) { throw 'Strip must reappear after collapse.' }

# --- Head badges ---------------------------------------------------------------
$script:fakeUi = @{
    WeChatHeadBadge = [pscustomobject]@{ Visibility = 'Collapsed' }
    WeChatHeadCount = [pscustomobject]@{ Text = '0' }
    FeishuHeadBadge = [pscustomobject]@{ Visibility = 'Collapsed' }
    FeishuHeadCount = [pscustomobject]@{ Text = '0' }
}
function Find($name) { return $script:fakeUi[$name] }

Update-ImBadges
if ($script:fakeUi.WeChatHeadBadge.Visibility -ne 'Visible') { throw 'WeChat badge must show with unread.' }
if ($script:fakeUi.WeChatHeadCount.Text -ne '5') { throw 'WeChat badge must show total unread (5), got ' + $script:fakeUi.WeChatHeadCount.Text }
if ($script:fakeUi.FeishuHeadBadge.Visibility -ne 'Visible') { throw 'Feishu badge must show with unread.' }
if ($script:fakeUi.FeishuHeadCount.Text -ne '13') { throw 'Feishu badge must show total unread (13), got ' + $script:fakeUi.FeishuHeadCount.Text }

$sync.ImUnread.WeChat.Total = 0
Update-ImBadges
if ($script:fakeUi.WeChatHeadBadge.Visibility -ne 'Collapsed') { throw 'WeChat badge must collapse at Total 0.' }
if ($script:fakeUi.FeishuHeadBadge.Visibility -ne 'Visible' -or $script:fakeUi.FeishuHeadCount.Text -ne '13') { throw 'Feishu badge must stay unchanged.' }

$sync.ImUnread.WeChat.Total = 150
Update-ImBadges
if ($script:fakeUi.WeChatHeadBadge.Visibility -ne 'Visible') { throw 'WeChat badge must show at Total 150.' }
if ($script:fakeUi.WeChatHeadCount.Text -ne '99+') { throw 'WeChat badge must cap at 99+, got ' + $script:fakeUi.WeChatHeadCount.Text }

$settings.ShowImMessages = $false
Update-ImBadges
if ($script:fakeUi.WeChatHeadBadge.Visibility -ne 'Collapsed' -or $script:fakeUi.FeishuHeadBadge.Visibility -ne 'Collapsed') { throw 'ShowImMessages off must collapse head badges.' }
$settings.ShowImMessages = $true

# --- Strip header ----------------------------------------------------------------
$stripHeader = $stripRows.Children[0]
if ($stripHeader.Height -ne 16) { throw 'Strip header must be 16 DIP tall.' }
$headerTexts = @(Get-Descendants $stripHeader | Where-Object { $_ -is [System.Windows.Controls.TextBlock] } | ForEach-Object { $_.Text })
if ($headerTexts -notcontains '小灵 · 实时') { throw 'Header title missing.' }
if (-not (@($headerTexts | Where-Object { $_.Contains([char]0x22EE) })).Count) { throw 'Header grip missing.' }
$minBtn = Get-Descendants $stripHeader | Where-Object { $_ -is [System.Windows.Controls.Border] -and $_.Tag -eq 'hit' -and $_.ToolTip -eq '最小化' } | Select-Object -First 1
if ($null -eq $minBtn) { throw 'Minimize button missing.' }

# --- Message row interactivity ----------------------------------------------------
foreach ($row in @($imRows.Children[0], $imRows.Children[1], $imRows.Children[2])) {
    if ($row -isnot [System.Windows.Controls.Grid] -or $row.Children.Count -ne 3) { throw 'IM row must be a 3-column Grid.' }
    $hostEl = $row.Children[0]
    if ($hostEl -isnot [System.Windows.Controls.Border] -or $hostEl.Tag -ne 'hit' -or $hostEl.Cursor -ne [System.Windows.Input.Cursors]::Hand -or $hostEl.ToolTip -ne '预览（不会标为已读）') { throw 'Icon host must be an interactive hand cursor.' }
    $minusEl = $row.Children[2]
    if ($minusEl -isnot [System.Windows.Controls.Border] -or $minusEl.Tag -ne 'hit' -or $minusEl.ToolTip -ne '移除这条') { throw 'Minus button missing on IM row.' }
}

# --- Test-StripInteractive ---------------------------------------------------------
$sampleRow = $imRows.Children[0]
if (-not (Test-StripInteractive $stripHeader)) { throw 'Header must test interactive.' }
if (-not (Test-StripInteractive $minBtn)) { throw 'Minimize button must test interactive.' }
if (-not (Test-StripInteractive $sampleRow.Children[0])) { throw 'Icon host must test interactive.' }
if (-not (Test-StripInteractive $sampleRow.Children[2])) { throw 'Minus button must test interactive.' }
if (-not (Test-StripInteractive $script:stripPill)) { throw 'Minimized pill must test interactive.' }
$headerTitle = Get-Descendants $stripHeader | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.Text -eq '小灵 · 实时' } | Select-Object -First 1
if ($null -eq $headerTitle -or -not (Test-StripInteractive $headerTitle)) { throw 'Header children must inherit the hit area for dragging.' }
$chatTitle = Get-Descendants $sampleRow | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 12 -and $_.FontWeight -eq [System.Windows.FontWeights]::Bold } | Select-Object -First 1
if ($null -eq $chatTitle -or (Test-StripInteractive $chatTitle)) { throw 'Chat title must not be interactive.' }
$previewLine = Get-Descendants $sampleRow | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and $_.FontSize -eq 10.5 -and $_.TextTrimming -eq 'CharacterEllipsis' } | Select-Object -First 1
if ($null -eq $previewLine -or (Test-StripInteractive $previewLine)) { throw 'Preview text must not be interactive.' }
if (Test-StripInteractive $aiRows.Children[0]) { throw 'AI rows must not be interactive.' }

# --- Get-StripVisibleImItems ---------------------------------------------------------
$items7 = @($wechatItems + $feishuItems)
$r1 = Get-StripVisibleImItems -Items $items7 -Dismissed @{}
if ($r1.Items.Count -ne 7) { throw 'No dismiss must keep all items.' }
$d1 = @{ 'WeChat|项目群' = '|最新消息预览|10:20' }
$r2 = Get-StripVisibleImItems -Items $items7 -Dismissed $d1
if ($r2.Items.Count -ne 6 -or $r2.Dismissed.Count -ne 1) { throw 'Dismiss must hide the matching-sig row only.' }
$changedItems = @()
foreach ($it in $items7) {
    if ($it.App -eq 'WeChat' -and $it.Chat -eq '项目群') {
        $changedItems += [pscustomobject]@{ App = $it.App; Chat = $it.Chat; Sender = $it.Sender; Preview = '新消息来了'; Time = $it.Time; Unread = $it.Unread }
    } else { $changedItems += $it }
}
$r3 = Get-StripVisibleImItems -Items $changedItems -Dismissed $d1
if ($r3.Items.Count -ne 7 -or $r3.Dismissed.Count -ne 0) { throw 'Sig change must re-show the row and drop the dismissed key.' }
$withoutPJ = @($items7 | Where-Object { -not ($_.App -eq 'WeChat' -and $_.Chat -eq '项目群') })
$r4 = Get-StripVisibleImItems -Items $withoutPJ -Dismissed $d1
if ($r4.Dismissed.Count -ne 0) { throw 'Dismissed key for a chat that is gone must be pruned.' }
$sameName = @((New-FakeImItem 'WeChat' '项目群' '' 'p' 't' 1), (New-FakeImItem 'Feishu' '项目群' '' 'p' 't' 1))
$d5 = @{ 'Feishu|项目群' = '|p|t' }
$r5 = Get-StripVisibleImItems -Items $sameName -Dismissed $d5
if ($r5.Items.Count -ne 1 -or $r5.Items[0].App -ne 'WeChat') { throw 'Same chat name across apps must filter independently.' }

# --- Dismiss integration through Update-AiTasksDisplay --------------------------------
$sync.ImUnread.WeChat.Total = 5
$script:imDismissed = @{ 'WeChat|项目群' = '|最新消息预览|10:20' }
Update-AiTasksDisplay
if ($imRows.Children.Count -ne 6) { throw ('6 visible items must give 5 rows + overflow, got ' + $imRows.Children.Count) }
$moreDismissed = $imRows.Children[5]
$moreDismissedText = -join @([char]0x8fd8, [char]0x6709, ' 1 ', [char]0x4e2a, [char]0x4f1a, [char]0x8bdd, [char]0x6709, [char]0x672a, [char]0x8bfb)
if ($moreDismissed -isnot [System.Windows.Controls.TextBlock] -or $moreDismissed.Text -ne $moreDismissedText) { throw 'Overflow must count only non-dismissed items: ' + $moreDismissed.Text }
$script:imDismissed = @{
    'WeChat|文件传输助手' = '|收到一张图片|11:35'
    'WeChat|项目群' = '|最新消息预览|10:20'
    'Feishu|工时机器人' = '|请及时提交工时|10:17'
}
Update-AiTasksDisplay
if ($imRows.Children.Count -ne 4) { throw ('3 dismissed items must leave 4 rows, got ' + $imRows.Children.Count) }
$script:imDismissed = @{}
Update-AiTasksDisplay
if ($imRows.Children.Count -ne 6) { throw 'Cleared dismissals must restore all rows.' }

# --- Minimized pill --------------------------------------------------------------------
Set-StripMinimized $true
if (-not $script:stripMinimized) { throw 'Minimized flag not set.' }
if (-not [double]::IsNaN($script:aiBody.Width)) { throw 'Minimized body must auto-size.' }
if ($script:aiBody.Child -ne $script:stripPill) { throw 'Minimized must swap in the pill content.' }
$pillTexts = @(Get-Descendants $script:stripPill | Where-Object { $_ -is [System.Windows.Controls.TextBlock] } | ForEach-Object { $_.Text })
if ($pillTexts -notcontains 'AI 2') { throw 'Pill missing AI segment: ' + ($pillTexts -join '|') }
if ($pillTexts -notcontains '5') { throw 'Pill missing WeChat count.' }
if ($pillTexts -notcontains '13') { throw 'Pill missing Feishu count.' }
if (-not (@($pillTexts | Where-Object { $_.Contains([char]0x2922) })).Count) { throw 'Pill restore glyph missing.' }
$sync.ImUnread.WeChat.Total = 0
$sync.ImUnread.Feishu.Total = 0
Update-StripPill
$pillTexts2 = @(Get-Descendants $script:stripPill | Where-Object { $_ -is [System.Windows.Controls.TextBlock] } | ForEach-Object { $_.Text })
if ($pillTexts2.Count -ne 2 -or $pillTexts2 -notcontains 'AI 2') { throw 'Zero-count segments must hide: ' + ($pillTexts2 -join '|') }
$sync.ImUnread.WeChat.Total = 5
$sync.ImUnread.Feishu.Total = 13
Set-StripMinimized $false
if ($script:aiBody.Width -ne 300 -or $script:aiBody.Child -ne $stripRows) { throw 'Restore from minimized failed.' }
Update-AiTasksDisplay
if ($imRows.Children.Count -ne 6) { throw 'Rows must rebuild after restore.' }

$sync.ImUnread = $null
Update-ImBadges
if ($script:fakeUi.WeChatHeadBadge.Visibility -ne 'Collapsed' -or $script:fakeUi.FeishuHeadBadge.Visibility -ne 'Collapsed') { throw 'Null IM data must collapse head badges.' }

# Format-ImUnreadCount unit checks.
if ((Format-ImUnreadCount 0) -ne '0') { throw 'Format 0 wrong.' }
if ((Format-ImUnreadCount 99) -ne '99') { throw 'Format 99 wrong.' }
if ((Format-ImUnreadCount 100) -ne '99+') { throw 'Format 100 wrong.' }
if ((Format-ImUnreadCount 150) -ne '99+') { throw 'Format 150 wrong.' }

$window.Hide()
Write-Output ('PET_IM_LAYOUT_OK imRows=' + $imRows.Children.Count + ' body=' + [math]::Round($aiBody.ActualWidth, 1) + 'x' + [math]::Round($aiBody.ActualHeight, 1))
