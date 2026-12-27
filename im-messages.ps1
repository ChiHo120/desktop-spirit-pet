# IM unread monitor: WeChat (Weixin.exe) and Feishu (Feishu.exe) via UI Automation.
# Read-only: enumerates windows and inspects the accessibility tree; nothing is clicked,
# focused, or sent. Message text is never written to logs or files.
if (-not ('System.Windows.Automation.AutomationElement' -as [type])) {
    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName UIAutomationTypes
}
if (-not ('SpiritIm.Win' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace SpiritIm {
    public static class Win {
        public delegate bool EnumProc(IntPtr h, IntPtr l);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        public static List<IntPtr> TopLevelWindows(string processName) {
            var pids = new HashSet<uint>();
            foreach (var p in System.Diagnostics.Process.GetProcessesByName(processName)) pids.Add((uint)p.Id);
            var list = new List<IntPtr>();
            EnumWindows((h, l) => {
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (pids.Contains(pid)) list.Add(h);
                return true;
            }, IntPtr.Zero);
            return list;
        }
        public static string Win32Class(IntPtr h) {
            var sb = new System.Text.StringBuilder(256);
            GetClassName(h, sb, 256);
            return sb.ToString();
        }
        public static string Win32Text(IntPtr h) {
            var sb = new System.Text.StringBuilder(512);
            GetWindowText(h, sb, 512);
            return sb.ToString();
        }
    }
}
'@
}

function ConvertFrom-SpiritWeChatCellName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $lines = @($Name -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    if ($lines.Count -lt 2) { return $null }
    $pinnedFlag = -join @([char]0x5df2, [char]0x7f6e, [char]0x9876)
    $mutedFlag = -join @([char]0x6d88, [char]0x606f, [char]0x514d, [char]0x6253, [char]0x6270)
    $item = @{ App = 'WeChat'; Chat = [string]$lines[0]; Sender = ''; Preview = ''; Time = ''; Unread = 0; Muted = $false; Pinned = $false; DotOnly = $false }
    if (@('公众号', '服务号', '订阅号消息', '折叠的群聊', '折叠的聊天') -contains $item.Chat) { $item.DotOnly = $true }
    $rest = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        if ($line -eq $pinnedFlag) { $item.Pinned = $true; continue }
        if ($line -eq $mutedFlag) { $item.Muted = $true; continue }
        $m = [regex]::Match($line, '^\[(\d+)条\]\s*(.*)$')
        if ($m.Success) {
            $item.Unread = [int]$m.Groups[1].Value
            if ($item.Unread -gt 0 -and $m.Groups[2].Value.Trim() -ne '') { $item.Preview = $m.Groups[2].Value.Trim() }
            continue
        }
        [void]$rest.Add($line)
    }
    if ($rest.Count -lt 2) { return $null }
    $item.Time = [string]$rest[$rest.Count - 1]
    if ($rest.Count -gt 2) {
        $middle = ([string]::Join(' ', @($rest[1..($rest.Count - 2)]))).Trim()
        $item.Preview = if ($item.Preview -ne '') { ($item.Preview + ' ' + $middle).Trim() } else { $middle }
    }
    return $item
}

function ConvertFrom-SpiritFeishuCardTokens {
    param($Tokens)
    if ($null -eq $Tokens -or @($Tokens).Count -eq 0) { return $null }
    $list = @($Tokens)
    $badgeText = $null
    foreach ($t in $list) {
        if ($t.InBadge -and -not $t.IsImage -and [string]$t.Text -match '^\s*(\d+)\+?\s*$') {
            $badgeText = $Matches[1]
            break
        }
    }
    if ($null -eq $badgeText) { return $null }
    $unread = 0
    [void][int]::TryParse($badgeText, [ref]$unread)
    if ($unread -le 0) { return $null }

    $candidates = @($list | Where-Object { -not $_.InBadge -and -not $_.InTag })
    $textIdx = @()
    for ($i = 0; $i -lt $candidates.Count; $i++) {
        if (-not $candidates[$i].IsImage -and ([string]$candidates[$i].Text).Trim() -ne '') { $textIdx += $i }
    }
    if ($textIdx.Count -lt 2) { return $null }
    $chatIdx = $textIdx[0]
    $timeIdx = $textIdx[1]
    $item = @{ App = 'Feishu'; Chat = ([string]$candidates[$chatIdx].Text).Trim(); Sender = ''; Preview = ''; Time = ([string]$candidates[$timeIdx].Text).Trim(); Unread = $unread }
    $remaining = @()
    if ($timeIdx + 1 -lt $candidates.Count) { $remaining = @($candidates[($timeIdx + 1)..($candidates.Count - 1)]) }
    $contentStart = 0
    if ($remaining.Count -ge 2 -and -not $remaining[1].IsImage -and ([string]$remaining[1].Text).Trim() -eq ':') {
        if (-not $remaining[0].IsImage) { $item.Sender = ([string]$remaining[0].Text).Trim() }
        $contentStart = 2
    }
    $parts = @()
    for ($i = $contentStart; $i -lt $remaining.Count; $i++) {
        $t = $remaining[$i]
        if ($t.IsImage) {
            $nm = ([string]$t.Text).Trim()
            if ($nm -ne '') { $parts += ('[' + $nm + ']') }
        } else {
            $tx = [string]$t.Text
            if ($tx.Trim() -ne '') { $parts += $tx }
        }
    }
    $item.Preview = (([string]::Join('', $parts) -replace '\s+', ' ') -replace '@\s+', '@').Trim()
    if ($item.Chat -eq '' -or $item.Time -eq '') { return $null }
    return $item
}

function Test-SpiritFeishuMutedClasses {
    param([string[]]$ClassNames, [string[]]$BadgeScope = @())
    foreach ($c in $ClassNames) {
        if ($null -ne $c -and $c -match '(?i)mute|bell-?off|notify-?off|dnd|silent') { return $true }
    }
    foreach ($c in $BadgeScope) {
        if ($null -ne $c -and $c -match '(?i)gr[ae]y|mute') { return $true }
    }
    return $false
}

function Test-SpiritFeishuCardMuted {
    param($Card)
    if ($null -eq $Card) { return $false }
    if ($Card -isnot [System.Windows.Automation.AutomationElement]) {
        return Test-SpiritFeishuMutedClasses -ClassNames @($Card) -BadgeScope @($Card)
    }
    $all = New-Object System.Collections.Generic.List[string]
    $badgeScope = New-Object System.Collections.Generic.List[string]
    $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $stack = New-Object System.Collections.Generic.Stack[object]
    $stack.Push(@($Card, @()))
    $seen = 0
    while ($stack.Count -gt 0 -and $seen -lt 4000) {
        $frame = $stack.Pop()
        $node = $frame[0]
        $ancestors = @($frame[1])
        $cur = $node.Current
        $cn = [string]$cur.ClassName
        if ($cn -eq 'a11y_feed_item_done') { break }
        if ($node -ne $Card) { $all.Add($cn) }
        $isBadgeDigit = ($cur.ControlType.ProgrammaticName -eq 'ControlType.Text' -and ([string]$cur.Name).Trim() -match '^\d+\+?$' -and ($ancestors -join ' ') -match 'avatarWithBadge')
        if ($isBadgeDigit) {
            $scope = @($ancestors | Select-Object -Last 3) + @($cn)
            foreach ($s in $scope) { $badgeScope.Add([string]$s) }
        }
        $child = $walker.GetFirstChild($node)
        $kids = @()
        while ($null -ne $child) { $kids += ,$child; $child = $walker.GetNextSibling($child) }
        $newAncestors = $ancestors
        if ($node -ne $Card -and $cn -ne '') { $newAncestors = @($ancestors) + @($cn) }
        for ($k = $kids.Count - 1; $k -ge 0; $k--) { $stack.Push(@($kids[$k], $newAncestors)) }
        $seen++
    }
    return Test-SpiritFeishuMutedClasses -ClassNames $all.ToArray() -BadgeScope $badgeScope.ToArray()
}

function Get-SpiritFeishuCardTokens {
    param($Card)
    $tokens = New-Object System.Collections.Generic.List[object]
    $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $stack = New-Object System.Collections.Generic.Stack[object]
    $stack.Push(@($Card, $false, $false))
    $stop = $false
    while ($stack.Count -gt 0 -and -not $stop) {
        $frame = $stack.Pop()
        $node = $frame[0]
        $inBadge = [bool]$frame[1]
        $inTag = [bool]$frame[2]
        $cur = $node.Current
        $cn = [string]$cur.ClassName
        if ($cn -eq 'a11y_feed_item_done') { $stop = $true; break }
        $ct = $cur.ControlType.ProgrammaticName
        $childBadge = $inBadge
        $childTag = $inTag
        if ($node -ne $Card -and $cn -ne '') {
            $firstCls = ($cn -split ' ')[0]
            if (-not $childBadge -and $firstCls -eq 'avatarWithBadge') { $childBadge = $true }
            if (-not $childTag -and $firstCls.StartsWith('ud__tag')) { $childTag = $true }
        }
        if ($node -ne $Card -and ($ct -eq 'ControlType.Text' -or $ct -eq 'ControlType.Image')) {
            $tokens.Add([pscustomobject]@{
                IsImage = ($ct -eq 'ControlType.Image')
                Text    = [string]$cur.Name
                InBadge = $childBadge
                InTag   = $childTag
            })
        }
        $child = $walker.GetFirstChild($node)
        $kids = @()
        while ($null -ne $child) { $kids += ,$child; $child = $walker.GetNextSibling($child) }
        for ($k = $kids.Count - 1; $k -ge 0; $k--) { $stack.Push(@($kids[$k], $childBadge, $childTag)) }
    }
    return $tokens
}

function ConvertFrom-SpiritFeishuPopupLabels {
    param([string[]]$Labels)
    $list = @($Labels | ForEach-Object { [string]$_ } | Where-Object { $null -ne $_ })
    if ($list.Count -lt 2) { return $null }
    $chat = ([string]$list[0]).Trim()
    if ($chat -eq '') { return $null }
    $sender = ([string]$list[1]).Trim()
    $parts = New-Object System.Collections.Generic.List[string]
    if ($list.Count -gt 2) {
        for ($i = 2; $i -lt $list.Count; $i++) {
            $t = ([string]$list[$i]).Trim()
            if ($t -ne '') { $parts.Add($t) }
        }
    }
    return @{ Chat = $chat; Sender = $sender; Text = ($parts -join ' ') }
}

function Get-SpiritFeishuCardBasics {
    param($Tokens)
    $unread = 0
    foreach ($t in @($Tokens)) {
        if ($t.InBadge -and -not $t.IsImage -and ([string]$t.Text) -match '^\s*(\d+)\+?\s*$') {
            [void][int]::TryParse($Matches[1], [ref]$unread)
            break
        }
    }
    $cands = @($Tokens | Where-Object {
        -not $_.InBadge -and -not $_.InTag -and -not $_.IsImage -and ([string]$_.Text).Trim() -ne ''
    })
    if ($cands.Count -lt 2) { return $null }
    return @{
        Chat   = ([string]$cands[0].Text).Trim()
        Time   = ([string]$cands[1].Text).Trim()
        Unread = $unread
    }
}

function Get-SpiritFeishuPopups {
    $popups = New-Object System.Collections.Generic.List[object]
    foreach ($h in [SpiritIm.Win]::TopLevelWindows('Feishu')) {
        try {
            if ([SpiritIm.Win]::Win32Class($h) -ne 'Chrome_WidgetWin_1') { continue }
            if ([SpiritIm.Win]::Win32Text($h) -ne '') { continue }
            if (-not [SpiritIm.Win]::IsWindowVisible($h)) { continue }
            $el = [System.Windows.Automation.AutomationElement]::FromHandle($h)
            if ($null -eq $el) { continue }
            $condWdv = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ClassNameProperty, 'WidgetDelegateView')
            $wdv = $el.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condWdv)
            if ($null -eq $wdv) { continue }
            $condIgn = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ClassNameProperty, 'IgnoreButtonView')
            if ($null -ne $el.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condIgn)) { continue }
            $condText = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::Text)
            $labels = New-Object System.Collections.Generic.List[string]
            foreach ($t in $wdv.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condText)) {
                if ($t.Current.ClassName -eq 'Label') { $labels.Add([string]$t.Current.Name) }
            }
            $condEdit = New-Object System.Windows.Automation.AndCondition(
                (New-Object System.Windows.Automation.PropertyCondition(
                    [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                    [System.Windows.Automation.ControlType]::Edit)),
                (New-Object System.Windows.Automation.PropertyCondition(
                    [System.Windows.Automation.AutomationElement]::ClassNameProperty, 'Textfield')))
            if ($null -eq $wdv.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condEdit)) { continue }
            if ($labels.Count -lt 2) { continue }
            $parsed = ConvertFrom-SpiritFeishuPopupLabels ([string[]]$labels.ToArray())
            if ($null -eq $parsed -or $parsed.Text -eq '') { continue }
            $popups.Add(@{
                Hwnd   = [string]$h.ToInt64()
                Chat   = $parsed.Chat
                Sender = $parsed.Sender
                Text   = $parsed.Text
            })
        } catch { continue }
    }
    return @($popups.ToArray())
}

function Merge-SpiritFeishuUnread {
    param(
        [object[]]$FeedItems,
        [hashtable]$State,
        [object[]]$NewPopups,
        [long]$NowUnix
    )
    if ($null -eq $State) { $State = @{} }
    if (-not $State.ContainsKey('PopupExtra')) { $State['PopupExtra'] = @{} }
    $extra = $State['PopupExtra']
    if (-not ($extra -is [hashtable])) { $extra = @{}; $State['PopupExtra'] = $extra }
    $feedOk = $false
    if ($State.ContainsKey('FeedOk')) { $feedOk = [bool]$State['FeedOk'] }
    $feedSigNew = ''
    if ($State.ContainsKey('FeedSigNew')) { $feedSigNew = [string]$State['FeedSigNew'] }
    $feedSigOld = ''
    if ($State.ContainsKey('FeedSig')) { $feedSigOld = [string]$State['FeedSig'] }
    if ($feedOk -and $feedSigNew -ne $feedSigOld) {
        $extra.Clear()
        $State['FeedSig'] = $feedSigNew
    }
    $muted = @{}
    foreach ($m in @($State['MutedChats'])) { if ($null -ne $m) { $muted[[string]$m] = $true } }
    if ($muted.Count -gt 0) {
        foreach ($k in @($extra.Keys)) {
            if ($muted.ContainsKey([string]$k)) { $extra.Remove($k) }
        }
    }
    foreach ($p in @($NewPopups)) {
        if ($null -eq $p) { continue }
        $chat = [string]$p.Chat
        if ($chat -eq '' -or $muted.ContainsKey($chat)) { continue }
        if (-not $extra.ContainsKey($chat)) {
            $extra[$chat] = @{ Count = 0; Sender = ''; Text = ''; Time = ''; LastUnix = [long]0 }
        }
        $e = $extra[$chat]
        $e['Count'] = [int]$e['Count'] + 1
        $e['Sender'] = [string]$p.Sender
        $e['Text'] = [string]$p.Text
        $e['Time'] = ([DateTimeOffset]::FromUnixTimeSeconds($NowUnix).LocalDateTime.ToString('HH:mm'))
        $e['LastUnix'] = [long]$NowUnix
    }
    $feedByChat = @{}
    $merged = New-Object System.Collections.Generic.List[object]
    $popupChats = @{}
    foreach ($item in @($FeedItems)) {
        if ($null -eq $item) { continue }
        $chat = [string]$item.Chat
        $feedByChat[$chat] = $item
        if ($extra.ContainsKey($chat)) {
            $e = $extra[$chat]
            $merged.Add([pscustomobject]@{
                App     = 'Feishu'
                Chat    = $chat
                Sender  = [string]$e['Sender']
                Preview = [string]$e['Text']
                Time    = [string]$e['Time']
                Unread  = ([int]$item.Unread + [int]$e['Count'])
            })
            $popupChats[$chat] = $true
        } else {
            $merged.Add($item)
        }
    }
    foreach ($k in @($extra.Keys)) {
        $ks = [string]$k
        if ($feedByChat.ContainsKey($ks)) { continue }
        $e = $extra[$ks]
        $merged.Add([pscustomobject]@{
            App     = 'Feishu'
            Chat    = $ks
            Sender  = [string]$e['Sender']
            Preview = [string]$e['Text']
            Time    = [string]$e['Time']
            Unread  = [int]$e['Count']
        })
        $popupChats[$ks] = $true
    }
    $withPop = @($merged | Where-Object { $popupChats.ContainsKey([string]$_.Chat) } |
        Sort-Object { -[long]$extra[[string]$_.Chat]['LastUnix'] })
    $withoutPop = @($merged | Where-Object { -not $popupChats.ContainsKey([string]$_.Chat) })
    return (@($withPop) + @($withoutPop))
}

function Add-SpiritImHistoryEntry {
    param(
        [hashtable]$History,
        [string]$App,
        [string]$Chat,
        [string]$Sender,
        [string]$Text,
        [string]$Time,
        [int]$Unread,
        [long]$NowUnix
    )
    if ($null -eq $History) { return $null }
    if ($App -eq '' -or $Chat -eq '') { return $History }
    $key = $App + '|' + $Chat
    $sig = $Sender + '|' + $Text + '|' + $Time
    $entry = @{ Sender = $Sender; Text = $Text; Time = $Time; SeenUnix = $NowUnix }
    $keep = [math]::Min([math]::Max($Unread, 1), 50)
    if ($History.ContainsKey($key)) {
        $rec = $History[$key]
        $entries = @($rec['Entries']) + ,$entry
        if ($entries.Count -gt $keep) {
            $entries = @($entries[($entries.Count - $keep)..($entries.Count - 1)])
        }
        $rec['Entries'] = $entries
        $rec['Sig'] = $sig
        $rec['Unread'] = $Unread
        $rec['App'] = $App
        $rec['Chat'] = $Chat
    } else {
        $History[$key] = @{ App = $App; Chat = $Chat; Unread = $Unread; Sig = $sig; Entries = @($entry) }
    }
    return $History
}

function Get-SpiritWeChatUnread {
    $result = [pscustomobject]@{ Available = $false; Items = @() }
    $items = New-Object System.Collections.Generic.List[object]
    $condCell = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ClassNameProperty, 'mmui::ChatSessionCell')
    foreach ($h in [SpiritIm.Win]::TopLevelWindows('Weixin')) {
        $el = $null
        try { $el = [System.Windows.Automation.AutomationElement]::FromHandle($h) } catch { continue }
        if ($null -eq $el -or $el.Current.ClassName -ne 'mmui::MainWindow') { continue }
        $result.Available = $true
        try {
            $cells = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condCell)
            foreach ($cell in $cells) {
                try {
                    $parsed = ConvertFrom-SpiritWeChatCellName ([string]$cell.Current.Name)
                    if ($null -eq $parsed -or $parsed.Unread -le 0 -or $parsed.Muted -or $parsed.DotOnly) { continue }
                    $items.Add([pscustomobject]@{
                        App = 'WeChat'; Chat = $parsed.Chat; Sender = ''; Preview = $parsed.Preview
                        Time = $parsed.Time; Unread = [int]$parsed.Unread
                    })
                } catch {}
            }
        } catch {}
        break
    }
    $result.Items = $items.ToArray()
    return $result
}

function Get-SpiritFeishuUnread {
    param([string[]]$WatchChats = @())
    $result = [pscustomobject]@{ Available = $false; Items = @(); Sig = ''; Muted = @() }
    $items = New-Object System.Collections.Generic.List[object]
    $sigParts = New-Object System.Collections.Generic.List[string]
    $mutedChats = New-Object System.Collections.Generic.List[string]
    $watch = @{}
    foreach ($w in @($WatchChats)) { if ($null -ne $w -and [string]$w -ne '') { $watch[[string]$w] = $true } }
    $condGroup = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Group)
    $feishuTitle = -join @([char]0x98de, [char]0x4e66)
    foreach ($h in [SpiritIm.Win]::TopLevelWindows('Feishu')) {
        if ([SpiritIm.Win]::Win32Class($h) -ne 'Chrome_WidgetWin_1') { continue }
        $title = [SpiritIm.Win]::Win32Text($h)
        if ($title -ne $feishuTitle -and -not $title.StartsWith($feishuTitle)) { continue }
        $el = $null
        try { $el = [System.Windows.Automation.AutomationElement]::FromHandle($h) } catch { continue }
        if ($null -eq $el) { continue }
        $result.Available = $true
        try {
            $groups = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condGroup)
            foreach ($g in $groups) {
                $gcls = [string]$g.Current.ClassName
                if ($null -eq $gcls -or -not $gcls.StartsWith('a11y_feed_card_item')) { continue }
                try {
                    $tokens = Get-SpiritFeishuCardTokens $g
                    $basic = Get-SpiritFeishuCardBasics $tokens
                    if ($null -eq $basic) { continue }
                    $sigParts.Add([string]$basic.Chat + '|' + [string]$basic.Time + '|' + [int]$basic.Unread)
                    $isMuted = $false
                    if ([int]$basic.Unread -gt 0 -or $watch.ContainsKey([string]$basic.Chat)) {
                        $isMuted = Test-SpiritFeishuCardMuted $g
                        if ($isMuted) { $mutedChats.Add([string]$basic.Chat) }
                    }
                    if ([int]$basic.Unread -le 0 -or $isMuted) { continue }
                    $parsed = ConvertFrom-SpiritFeishuCardTokens $tokens
                    if ($null -eq $parsed) { continue }
                    $items.Add([pscustomobject]@{
                        App = 'Feishu'; Chat = $parsed.Chat; Sender = $parsed.Sender
                        Preview = $parsed.Preview; Time = $parsed.Time; Unread = [int]$parsed.Unread
                    })
                } catch {}
            }
        } catch {}
        break
    }
    $result.Items = $items.ToArray()
    $result.Sig = ($sigParts -join ';')
    $result.Muted = $mutedChats.ToArray()
    return $result
}

function Get-SpiritImUnread {
    param([string[]]$WatchChats = @())
    $result = [pscustomobject]@{
        WeChat = [pscustomobject]@{ Available = $false; Total = 0; Items = @() }
        Feishu = [pscustomobject]@{ Available = $false; Total = 0; Items = @(); Sig = ''; Muted = @() }
    }
    try {
        $wc = Get-SpiritWeChatUnread
        $result.WeChat.Available = [bool]$wc.Available
        $result.WeChat.Items = @($wc.Items)
        $result.WeChat.Total = @($wc.Items | ForEach-Object { [int]$_.Unread } | Measure-Object -Sum).Sum
        if ($null -eq $result.WeChat.Total) { $result.WeChat.Total = 0 }
    } catch {}
    try {
        $fs = Get-SpiritFeishuUnread -WatchChats $WatchChats
        $result.Feishu.Available = [bool]$fs.Available
        $result.Feishu.Items = @($fs.Items)
        $result.Feishu.Sig = [string]$fs.Sig
        $result.Feishu.Muted = @($fs.Muted)
        $result.Feishu.Total = @($fs.Items | ForEach-Object { [int]$_.Unread } | Measure-Object -Sum).Sum
        if ($null -eq $result.Feishu.Total) { $result.Feishu.Total = 0 }
    } catch {}
    return $result
}

function Update-SpiritImHistory {
    param(
        [hashtable]$History,
        [object[]]$Items,
        [long]$NowUnix
    )
    $seen = @{}
    foreach ($item in @($Items)) {
        if ($null -eq $item) { continue }
        $app = [string]$item.App
        $chat = [string]$item.Chat
        if ($app -eq '' -or $chat -eq '') { continue }
        $unread = 0
        [void][int]::TryParse([string]$item.Unread, [ref]$unread)
        if ($unread -le 0) { continue }
        $key = $app + '|' + $chat
        $seen[$key] = $true
        $sig = ([string]$item.Sender) + '|' + ([string]$item.Preview) + '|' + ([string]$item.Time)
        $entry = @{ Sender = [string]$item.Sender; Text = [string]$item.Preview; Time = [string]$item.Time; SeenUnix = [long]$NowUnix }
        if ($History.ContainsKey($key)) {
            $rec = $History[$key]
            $rec['Unread'] = $unread
            if ([string]$rec['Sig'] -ne $sig) {
                $entries = @($rec['Entries'])
                $entries += ,$entry
                $keep = [math]::Min($unread, 50)
                if ($entries.Count -gt $keep) { $entries = @($entries[($entries.Count - $keep)..($entries.Count - 1)]) }
                $rec['Entries'] = $entries
                $rec['Sig'] = $sig
            }
        } else {
            $History[$key] = @{
                App = $app; Chat = $chat; Unread = $unread; Sig = $sig
                Entries = @($entry)
            }
        }
    }
    foreach ($key in @($History.Keys)) {
        if (-not $seen.ContainsKey($key)) { $History.Remove($key) }
    }
    return $History
}

function Invoke-SpiritImPolling {
    param([Parameter(Mandatory = $true)]$Sync)
    $history = @{}
    $mergeState = @{
        FeedSig = ''; PopupExtra = @{}; FeedSigNew = ''; MutedChats = @(); FeedOk = $false
    }
    $feedItems = @()
    $wechatItems = @()
    $wechatAvail = $false
    $wechatTotal = 0
    $feishuAvail = $false
    $seenPopups = @{}
    $iter = 0
    while (-not $Sync.Stop) {
        if ($Sync.ImEnabled -eq $false) {
            $Sync.ImHistory = $null
            $Sync.ImUnread = $null
            $history.Clear()
            $seenPopups.Clear()
            $mergeState = @{ FeedSig = ''; PopupExtra = @{}; FeedSigNew = ''; MutedChats = @(); FeedOk = $false }
            $iter = 0
            Start-Sleep -Milliseconds 500
            continue
        }
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $nowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            if (($iter % 4) -eq 0) {
                $watchChats = @($mergeState['PopupExtra'].Keys | ForEach-Object { [string]$_ })
                $unread = Get-SpiritImUnread -WatchChats $watchChats
                $wechatItems = @($unread.WeChat.Items)
                $wechatAvail = [bool]$unread.WeChat.Available
                $wechatTotal = [int]$unread.WeChat.Total
                $feishuAvail = [bool]$unread.Feishu.Available
                $feedItems = @($unread.Feishu.Items)
                $mergeState['FeedSigNew'] = [string]$unread.Feishu.Sig
                $mergeState['MutedChats'] = @($unread.Feishu.Muted)
                $mergeState['FeedOk'] = $feishuAvail
            }
            $popups = @(Get-SpiritFeishuPopups)
            $newPopups = New-Object System.Collections.Generic.List[object]
            foreach ($p in $popups) {
                $key = [string]$p.Hwnd + '|' + [string]$p.Text
                if ($seenPopups.ContainsKey($key)) {
                    $seenPopups[$key] = $nowUnix
                } else {
                    $seenPopups[$key] = $nowUnix
                    $newPopups.Add($p)
                }
            }
            foreach ($k in @($seenPopups.Keys)) {
                if (($nowUnix - [long]$seenPopups[$k]) -gt 60) { $seenPopups.Remove($k) }
            }
            $mergedFeishu = @(Merge-SpiritFeishuUnread -FeedItems $feedItems -State $mergeState -NewPopups @($newPopups.ToArray()) -NowUnix $nowUnix)
            foreach ($p in $newPopups) {
                $mi = $null
                foreach ($m in $mergedFeishu) {
                    if ([string]$m.Chat -eq [string]$p.Chat) { $mi = $m; break }
                }
                $uu = 1
                if ($null -ne $mi) { $uu = [int]$mi.Unread }
                $pt = ([DateTimeOffset]::FromUnixTimeSeconds($nowUnix).LocalDateTime.ToString('HH:mm'))
                [void](Add-SpiritImHistoryEntry -History $history -App 'Feishu' -Chat ([string]$p.Chat) -Sender ([string]$p.Sender) -Text ([string]$p.Text) -Time $pt -Unread $uu -NowUnix $nowUnix)
            }
            $feishuTotal = 0
            foreach ($m in $mergedFeishu) { $feishuTotal += [int]$m.Unread }
            $allItems = @(@($wechatItems) + @($mergedFeishu))
            [void](Update-SpiritImHistory -History $history -Items $allItems -NowUnix $nowUnix)
            $snapshot = @{}
            foreach ($k in $history.Keys) {
                $rec = $history[$k]
                $ents = @()
                foreach ($e in @($rec['Entries'])) {
                    $ents += @{ Sender = [string]$e['Sender']; Text = [string]$e['Text']; Time = [string]$e['Time']; SeenUnix = [long]$e['SeenUnix'] }
                }
                $snapshot[$k] = @{
                    App = [string]$rec['App']; Chat = [string]$rec['Chat']; Unread = [int]$rec['Unread']
                    Sig = [string]$rec['Sig']; Entries = $ents
                }
            }
            $Sync.ImHistory = $snapshot
            $Sync.ImUnread = @{
                WeChat = @{ Available = $wechatAvail; Total = $wechatTotal; Items = $wechatItems }
                Feishu = @{ Available = $feishuAvail; Total = $feishuTotal; Items = $mergedFeishu }
            }
            $Sync.ImReady = $true
            $Sync.ImError = ''
        } catch {
            $Sync.ImError = $_.Exception.Message
        }
        $sw.Stop()
        $remaining = 500 - $sw.ElapsedMilliseconds
        if ($remaining -lt 200) { $remaining = 200 }
        $waited = 0
        while (-not $Sync.Stop -and $waited -lt $remaining) {
            Start-Sleep -Milliseconds 50
            $waited += 50
        }
        $iter++
    }
}
