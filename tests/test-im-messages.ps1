param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $projectRoot 'im-messages.ps1')

$script:assertCount = 0
function Assert-True {
    param([bool]$Condition, [string]$Message)
    $script:assertCount++
    if (-not $Condition) { throw ('ASSERT FAILED: ' + $Message) }
}
function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    $script:assertCount++
    if ($Expected -ne $Actual) { throw ('ASSERT FAILED: ' + $Message + ' expected=[' + $Expected + '] actual=[' + $Actual + ']') }
}

# --- WeChat cell name parser -------------------------------------------------
$wc1 = "文件传输助手`n已置顶`n[3条] `n1`n11:35`n"
$p1 = ConvertFrom-SpiritWeChatCellName $wc1
Assert-True ($null -ne $p1) 'wechat sample1 parses'
Assert-Equal '文件传输助手' $p1.Chat 'wechat sample1 chat'
Assert-Equal 3 $p1.Unread 'wechat sample1 unread'
Assert-Equal '1' $p1.Preview 'wechat sample1 preview'
Assert-Equal '11:35' $p1.Time 'wechat sample1 time'
Assert-True $p1.Pinned 'wechat sample1 pinned'
$wcMulti = "群A`n[16条] Steph: 第一行`n`n第二行…`n13:54`n"
$pMulti = ConvertFrom-SpiritWeChatCellName $wcMulti
Assert-Equal 16 $pMulti.Unread 'wechat multiline unread'
Assert-Equal 'Steph: 第一行 第二行…' $pMulti.Preview 'wechat multiline preview keeps first line'
Assert-Equal '13:54' $pMulti.Time 'wechat multiline time'
$pDot = ConvertFrom-SpiritWeChatCellName "公众号`n[43条] 太原本地宝: 寒假时间公布！`n13:55`n"
Assert-True $pDot.DotOnly 'wechat 公众号 is dot-only'
Assert-True (-not $pMulti.DotOnly) 'wechat normal group not dot-only'
Assert-True (-not $p1.Muted) 'wechat sample1 not muted'

$wc2 = "文件传输助手`n已置顶`n1`n11:35`n"
$p2 = ConvertFrom-SpiritWeChatCellName $wc2
Assert-True ($null -ne $p2) 'wechat sample2 parses'
Assert-Equal 0 $p2.Unread 'wechat sample2 read has no unread'
Assert-Equal '1' $p2.Preview 'wechat sample2 preview'

$wc3 = "直26`n已置顶`nLI: 李博豪收到`n10:20`n消息免打扰`n"
$p3 = ConvertFrom-SpiritWeChatCellName $wc3
Assert-True ($null -ne $p3) 'wechat sample3 parses'
Assert-Equal 0 $p3.Unread 'wechat sample3 unread'
Assert-True $p3.Muted 'wechat sample3 muted flag'
Assert-Equal 'LI: 李博豪收到' $p3.Preview 'wechat sample3 preview'
Assert-Equal '10:20' $p3.Time 'wechat sample3 time'

$wc4 = "大晓实习入职-李志豪`n清华（深圳）吴鑫，浙江: [动画表情] `n10/30`n"
$p4 = ConvertFrom-SpiritWeChatCellName $wc4
Assert-True ($null -ne $p4) 'wechat sample4 parses'
Assert-Equal 0 $p4.Unread 'wechat sample4 unread'
Assert-Equal '清华（深圳）吴鑫，浙江: [动画表情]' $p4.Preview 'wechat sample4 preview'
Assert-Equal '10/30' $p4.Time 'wechat sample4 time'
Assert-True (-not $p4.Pinned) 'wechat sample4 not pinned'

$wc5 = "项目群`n[120条] 最新一条消息内容`n09:41`n"
$p5 = ConvertFrom-SpiritWeChatCellName $wc5
Assert-True ($null -ne $p5) 'wechat 120条 parses'
Assert-Equal 120 $p5.Unread 'wechat 120条 unread'
Assert-Equal '最新一条消息内容' $p5.Preview 'wechat 120条 preview'

$wc6 = "群聊`n[7条] `n昨天`n"
$p6 = ConvertFrom-SpiritWeChatCellName $wc6
Assert-True ($null -ne $p6) 'wechat empty preview parses'
Assert-Equal 7 $p6.Unread 'wechat empty preview unread'
Assert-Equal '' $p6.Preview 'wechat empty preview stays empty'
Assert-Equal '昨天' $p6.Time 'wechat empty preview time'

Assert-True ($null -eq (ConvertFrom-SpiritWeChatCellName $null)) 'wechat null -> null'
Assert-True ($null -eq (ConvertFrom-SpiritWeChatCellName '')) 'wechat empty -> null'
Assert-True ($null -eq (ConvertFrom-SpiritWeChatCellName '   ')) 'wechat whitespace -> null'
Assert-True ($null -eq (ConvertFrom-SpiritWeChatCellName '只有一行')) 'wechat single line -> null'
Assert-True ($null -eq (ConvertFrom-SpiritWeChatCellName "`n`n")) 'wechat blank lines -> null'

# --- Feishu card token parser -------------------------------------------------
function New-ImToken {
    param([string]$Text, [bool]$InBadge = $false, [bool]$InTag = $false, [bool]$IsImage = $false)
    return [pscustomobject]@{ Text = $Text; InBadge = $InBadge; InTag = $InTag; IsImage = $IsImage }
}

# With sender, tag, emoji image.
$fs1 = @(
    (New-ImToken '' $true $false $false),
    (New-ImToken '4' $true $false $false),
    (New-ImToken '图像时间同步群'),
    (New-ImToken '外部' $false $true $false),
    (New-ImToken '机器人' $false $true $false),
    (New-ImToken '11:50'),
    (New-ImToken '叮人'),
    (New-ImToken ': '),
    (New-ImToken '@名字 数据采集要用到新的机器人'),
    (New-ImToken '[笑脸]' $false $false $true),
    (New-ImToken '请查收')
)
$f1 = ConvertFrom-SpiritFeishuCardTokens $fs1
Assert-True ($null -ne $f1) 'feishu sender sample parses'
Assert-Equal '图像时间同步群' $f1.Chat 'feishu chat'
Assert-Equal '11:50' $f1.Time 'feishu time'
Assert-Equal '叮人' $f1.Sender 'feishu sender'
Assert-Equal 4 $f1.Unread 'feishu unread'
Assert-True ($f1.Preview -like '*@名字*') 'feishu preview keeps content'
Assert-True ($f1.Preview -like '*[笑脸]*') 'feishu preview wraps emoji image'

# Without sender.
$fs2 = @(
    (New-ImToken '1' $true),
    (New-ImToken '工时提醒机器人'),
    (New-ImToken '10:17'),
    (New-ImToken '请及时提交工时')
)
$f2 = ConvertFrom-SpiritFeishuCardTokens $fs2
Assert-True ($null -ne $f2) 'feishu no-sender parses'
Assert-Equal '' $f2.Sender 'feishu no sender empty'
Assert-Equal '请及时提交工时' $f2.Preview 'feishu no sender preview'
Assert-Equal 1 $f2.Unread 'feishu no sender unread'

# 99+ badge caps at 99.
$fs3 = @(
    (New-ImToken '99+' $true),
    (New-ImToken '大群'),
    (New-ImToken '昨天'),
    (New-ImToken '某人'),
    (New-ImToken ':'),
    (New-ImToken '消息')
)
$f3 = ConvertFrom-SpiritFeishuCardTokens $fs3
Assert-True ($null -ne $f3) 'feishu 99+ parses'
Assert-Equal 99 $f3.Unread 'feishu 99+ unread is 99'
Assert-Equal '某人' $f3.Sender 'feishu colon-only separator sender'

# No badge -> null.
$fs4 = @(
    (New-ImToken '已读群'),
    (New-ImToken '10:00'),
    (New-ImToken '内容')
)
Assert-True ($null -eq (ConvertFrom-SpiritFeishuCardTokens $fs4)) 'feishu no badge -> null'
Assert-True ($null -eq (ConvertFrom-SpiritFeishuCardTokens @())) 'feishu empty tokens -> null'
Assert-True ($null -eq (ConvertFrom-SpiritFeishuCardTokens $null)) 'feishu null tokens -> null'

# Badge present but not enough text candidates -> null.
$fs5 = @(
    (New-ImToken '2' $true),
    (New-ImToken '只有名字')
)
Assert-True ($null -eq (ConvertFrom-SpiritFeishuCardTokens $fs5)) 'feishu too few texts -> null'

# Badge digit inside tag area must not count; badge text outside avatarWithBadge must not count.
$fs6 = @(
    (New-ImToken '外部' $false $true $false),
    (New-ImToken '5' $false $true $false),
    (New-ImToken '标签群'),
    (New-ImToken '10:00'),
    (New-ImToken '内容')
)
Assert-True ($null -eq (ConvertFrom-SpiritFeishuCardTokens $fs6)) 'feishu badge-in-tag ignored -> null'

# --- Muted heuristic ----------------------------------------------------------
Assert-True (Test-SpiritFeishuMutedClasses -ClassNames @('feed_card', 'muteIcon_off')) 'muted class positive'
Assert-True (Test-SpiritFeishuMutedClasses -ClassNames @('a', 'bell-off')) 'bell-off positive'
Assert-True (Test-SpiritFeishuMutedClasses -ClassNames @('notify-off_x')) 'notify-off positive'
Assert-True (Test-SpiritFeishuMutedClasses -ClassNames @('ud__dnd_mode')) 'dnd positive'
Assert-True (-not (Test-SpiritFeishuMutedClasses -ClassNames @('plain'))) 'plain classes negative'
Assert-True (-not (Test-SpiritFeishuMutedClasses -ClassNames @('feed_card', 'avatarWithBadge', 'ud__badge__badge'))) 'normal badge classes negative'
Assert-True (Test-SpiritFeishuMutedClasses -ClassNames @('x') -BadgeScope @('ud__badge__badge grey_2')) 'grey badge scope positive'
Assert-True (-not (Test-SpiritFeishuMutedClasses -ClassNames @('x') -BadgeScope @('ud__badge__badge red-filled'))) 'red badge scope negative'
Assert-True (-not (Test-SpiritFeishuCardMuted -Card @('feed_card', 'normalClass'))) 'card muted negative'
Assert-True (Test-SpiritFeishuCardMuted -Card @('feed_card', 'muteToggle')) 'card muted positive'
Assert-True (-not (Test-SpiritFeishuCardMuted -Card $null)) 'card muted null -> false'

# --- History recorder ---------------------------------------------------------
function New-HistItem {
    param([string]$App, [string]$Chat, [string]$Sender, [string]$Preview, [string]$Time, [int]$Unread)
    return [pscustomobject]@{ App = $App; Chat = $Chat; Sender = $Sender; Preview = $Preview; Time = $Time; Unread = $Unread }
}

$hist = @{}
$h1 = Update-SpiritImHistory -History $hist -NowUnix 1000 -Items @(
    (New-HistItem 'Feishu' '群A' '甲' '第一条' '10:00' 1)
)
Assert-True ($h1.Count -eq 1) 'history first seen adds chat'
$recA = $h1['Feishu|群A']
Assert-True ($null -ne $recA) 'history key Feishu|群A'
Assert-Equal 1 @($recA['Entries']).Count 'history first entry count'
Assert-Equal '第一条' $recA['Entries'][0]['Text'] 'history first entry text'
Assert-Equal 1000 $recA['Entries'][0]['SeenUnix'] 'history first entry seen'
Assert-Equal 1 $recA['Unread'] 'history unread stored'

# Same sig -> no append; unread updated.
$h2 = Update-SpiritImHistory -History $h1 -NowUnix 1004 -Items @(
    (New-HistItem 'Feishu' '群A' '甲' '第一条' '10:00' 2)
)
Assert-Equal 1 @($h2['Feishu|群A']['Entries']).Count 'history same sig no append'
Assert-Equal 2 $h2['Feishu|群A']['Unread'] 'history unread refreshed'

# Changed sig -> append.
$h3 = Update-SpiritImHistory -History $h2 -NowUnix 1008 -Items @(
    (New-HistItem 'Feishu' '群A' '乙' '第二条' '10:01' 3)
)
Assert-Equal 2 @($h3['Feishu|群A']['Entries']).Count 'history changed sig appends'
Assert-Equal '第二条' $h3['Feishu|群A']['Entries'][1]['Text'] 'history appended text'
Assert-Equal 1008 $h3['Feishu|群A']['Entries'][1]['SeenUnix'] 'history appended seen'

# Unread cap keeps last min(Unread,50): unread drops to 2 -> last 2 entries.
$h4 = Update-SpiritImHistory -History $h3 -NowUnix 1012 -Items @(
    (New-HistItem 'Feishu' '群A' '丙' '第三条' '10:02' 2)
)
$ents4 = @($h4['Feishu|群A']['Entries'])
Assert-Equal 2 $ents4.Count 'history unread cap trims entries'
Assert-Equal '第二条' $ents4[0]['Text'] 'history cap keeps newest-1'
Assert-Equal '第三条' $ents4[1]['Text'] 'history cap keeps newest'

# Chat read -> key removed.
$h5 = Update-SpiritImHistory -History $h4 -NowUnix 1016 -Items @()
Assert-True (-not $h5.ContainsKey('Feishu|群A')) 'history removes read chat'

# Two apps, same chat name -> separate keys.
$h6 = Update-SpiritImHistory -History @{} -NowUnix 2000 -Items @(
    (New-HistItem 'WeChat' '同名群' '' '微信消息' '10:00' 1),
    (New-HistItem 'Feishu' '同名群' '某人' '飞书消息' '10:00' 2)
)
Assert-Equal 2 $h6.Count 'history same chat name both apps'
Assert-True ($h6.ContainsKey('WeChat|同名群') -and $h6.ContainsKey('Feishu|同名群')) 'history app-scoped keys'
Assert-Equal '微信消息' $h6['WeChat|同名群']['Entries'][0]['Text'] 'history wechat text'
Assert-Equal '飞书消息' $h6['Feishu|同名群']['Entries'][0]['Text'] 'history feishu text'

# 50-entry cap.
$h7 = @{}
$batch = @()
1..55 | ForEach-Object {
    $batch += ,(New-HistItem 'Feishu' '大群' 's' ('消息' + $_) ('10:' + $_) $_)
}
$null = Update-SpiritImHistory -History $h7 -NowUnix 3000 -Items $batch
$ents7 = @($h7['Feishu|大群']['Entries'])
Assert-Equal 50 $ents7.Count 'history 50 cap'
Assert-Equal ('消息' + 6) $ents7[0]['Text'] 'history 50 cap drops oldest'
Assert-Equal ('消息' + 55) $ents7[49]['Text'] 'history 50 cap keeps newest'
Assert-Equal 55 $h7['Feishu|大群']['Unread'] 'history unread can exceed entry cap'

# Feishu @-join: no space after @ token.
$atTokens = @(
    (New-ImToken '3' $true),
    (New-ImToken '群'),
    (New-ImToken '10:00'),
    (New-ImToken '@ '),
    (New-ImToken '名字 后续内容')
)
$atItem = ConvertFrom-SpiritFeishuCardTokens $atTokens
Assert-True ($null -ne $atItem) 'feishu @ tokens parse'
Assert-True ($atItem.Preview.StartsWith('@名字')) 'feishu no space after @'

# --- Feishu popup label parser -----------------------------------------------
$pp1 = ConvertFrom-SpiritFeishuPopupLabels @('豆包工作', '', '你好，在吗')
Assert-True ($null -ne $pp1) 'popup 1:1 parses'
Assert-Equal '豆包工作' $pp1.Chat 'popup 1:1 chat'
Assert-Equal '' $pp1.Sender 'popup 1:1 sender empty'
Assert-Equal '你好，在吗' $pp1.Text 'popup 1:1 text'

$pp2 = ConvertFrom-SpiritFeishuPopupLabels @('项目群', '张三', '收到请回复')
Assert-True ($null -ne $pp2) 'popup group parses'
Assert-Equal '项目群' $pp2.Chat 'popup group chat'
Assert-Equal '张三' $pp2.Sender 'popup group sender'
Assert-Equal '收到请回复' $pp2.Text 'popup group text'

$pp3 = ConvertFrom-SpiritFeishuPopupLabels @('群', '李四', '第一段', '', '第二段')
Assert-True ($null -ne $pp3) 'popup extra labels parses'
Assert-Equal '第一段 第二段' $pp3.Text 'popup extra labels joined'

Assert-True ($null -eq (ConvertFrom-SpiritFeishuPopupLabels @('只有一个'))) 'popup single label -> null'
Assert-True ($null -eq (ConvertFrom-SpiritFeishuPopupLabels @())) 'popup empty -> null'
Assert-True ($null -eq (ConvertFrom-SpiritFeishuPopupLabels @('', 'x', 'y'))) 'popup empty chat -> null'

# --- Feishu merge --------------------------------------------------------------
function New-MergePopup {
    param([string]$Hwnd, [string]$Chat, [string]$Sender, [string]$Text)
    return @{ Hwnd = $Hwnd; Chat = $Chat; Sender = $Sender; Text = $Text }
}
function New-MergeState {
    param([string]$FeedSigNew = 'sig1', [string[]]$MutedChats = @(), [bool]$FeedOk = $true)
    return @{ FeedSig = ''; PopupExtra = @{}; FeedSigNew = $FeedSigNew; MutedChats = $MutedChats; FeedOk = $FeedOk }
}

$feed1 = @(
    (New-HistItem 'Feishu' '群A' '甲' '旧预览' '10:00' 2),
    (New-HistItem 'Feishu' '群B' '' '另一条' '09:59' 1)
)

# Feed-only passthrough.
$st1 = New-MergeState 'sigA'
$m1 = @(Merge-SpiritFeishuUnread -FeedItems $feed1 -State $st1 -NewPopups @() -NowUnix 100)
Assert-Equal 2 $m1.Count 'merge feed-only count'
Assert-Equal '群A' $m1[0].Chat 'merge feed order kept'
Assert-Equal 2 $m1[0].Unread 'merge feed unread kept'
Assert-Equal 'sigA' $st1['FeedSig'] 'merge stores feed sig'

# Popup for chat already unread in feed -> +1, preview replaced.
$st2 = New-MergeState 'sigA'
$m2 = @(Merge-SpiritFeishuUnread -FeedItems $feed1 -State $st2 -NewPopups @(
    (New-MergePopup 'h1' '群A' '' '弹窗内容')
) -NowUnix 200)
Assert-Equal 2 $m2.Count 'merge popup+feed count'
$ma = $m2 | Where-Object { $_.Chat -eq '群A' }
Assert-Equal 3 $ma.Unread 'merge popup adds unread'
Assert-Equal '弹窗内容' $ma.Preview 'merge popup preview replaces'
Assert-Equal '群A' $m2[0].Chat 'merge popup chat first'

# Popup for chat not in feed -> new item.
$st3 = New-MergeState 'sigA'
$m3 = @(Merge-SpiritFeishuUnread -FeedItems $feed1 -State $st3 -NewPopups @(
    (New-MergePopup 'h2' '新群' '乙' '新消息')
) -NowUnix 300)
Assert-Equal 3 $m3.Count 'merge popup-only adds item'
$mn = $m3 | Where-Object { $_.Chat -eq '新群' }
Assert-True ($null -ne $mn) 'merge popup-only item exists'
Assert-Equal 1 $mn.Unread 'merge popup-only unread'
Assert-Equal '新消息' $mn.Preview 'merge popup-only preview'
Assert-Equal '新群' $m3[0].Chat 'merge popup-only ordered first'

# Two popups same chat same text -> Count 2.
$st4 = New-MergeState 'sigA'
$m4 = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st4 -NewPopups @(
    (New-MergePopup 'h3' '群C' '' '一样的文本'),
    (New-MergePopup 'h4' '群C' '' '一样的文本')
) -NowUnix 400)
Assert-Equal 1 $m4.Count 'merge burst one item'
Assert-Equal 2 $m4[0].Unread 'merge burst count 2'
Assert-Equal '群C' $m4[0].Chat 'merge burst chat'

# Feed signature change clears PopupExtra.
$st5 = New-MergeState 'sigA'
$null = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st5 -NewPopups @(
    (New-MergePopup 'h5' '群D' '' '弹窗')
) -NowUnix 500)
Assert-Equal 1 @($st5['PopupExtra'].Keys).Count 'merge extra stored'
$st5['FeedSigNew'] = 'sigB'
$m5 = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st5 -NewPopups @() -NowUnix 600)
Assert-Equal 0 @($st5['PopupExtra'].Keys).Count 'merge feed sig change clears extra'
Assert-Equal 0 $m5.Count 'merge cleared extra no items'
Assert-Equal 'sigB' $st5['FeedSig'] 'merge new sig stored'

# Feed not ok -> sig change ignored, extra kept.
$st5b = New-MergeState -FeedSigNew 'sigA' -FeedOk $false
$null = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st5b -NewPopups @(
    (New-MergePopup 'h5c' '群D' '' '弹窗')
) -NowUnix 610)
$st5b['FeedSigNew'] = 'sigC'
$m5b = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st5b -NewPopups @() -NowUnix 620)
Assert-Equal 1 @($st5b['PopupExtra'].Keys).Count 'merge feed-not-ok keeps extra'
Assert-Equal 1 $m5b.Count 'merge feed-not-ok keeps item'

# Muted feed chat + popup stays excluded.
$st6 = New-MergeState 'sigA' -MutedChats @('禁言群')
$m6 = @(Merge-SpiritFeishuUnread -FeedItems $feed1 -State $st6 -NewPopups @(
    (New-MergePopup 'h6' '禁言群' '' '不应出现')
) -NowUnix 700)
Assert-Equal 2 $m6.Count 'merge muted popup excluded'
Assert-Equal 0 @($st6['PopupExtra'].Keys).Count 'merge muted no extra'

# Ordering: popup chats first by LastUnix desc, then feed order.
$st7 = New-MergeState 'sigA'
$null = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st7 -NewPopups @(
    (New-MergePopup 'h7a' '群X' '' 'x')
) -NowUnix 800)
$null = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st7 -NewPopups @(
    (New-MergePopup 'h7b' '群Y' '' 'y')
) -NowUnix 900)
$m7 = @(Merge-SpiritFeishuUnread -FeedItems $feed1 -State $st7 -NewPopups @() -NowUnix 950)
Assert-Equal '群Y' $m7[0].Chat 'merge order newest popup first'
Assert-Equal '群X' $m7[1].Chat 'merge order older popup second'
Assert-Equal '群A' $m7[2].Chat 'merge order feed after popups'
Assert-Equal '群B' $m7[3].Chat 'merge order feed second'

# Muted extra purged when chat becomes muted.
$st8 = New-MergeState 'sigA'
$null = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st8 -NewPopups @(
    (New-MergePopup 'h8' '群Z' '' 'z')
) -NowUnix 1000)
$st8['MutedChats'] = @('群Z')
$m8 = @(Merge-SpiritFeishuUnread -FeedItems @() -State $st8 -NewPopups @() -NowUnix 1010)
Assert-Equal 0 $m8.Count 'merge muted purge removes item'

# --- Popup history entries -----------------------------------------------------
$histP = @{}
$pu1 = New-MergePopup 'hp1' '弹窗群' '发信人' '相同文本'
$stP = New-MergeState 'sigP'
$mP = @(Merge-SpiritFeishuUnread -FeedItems @() -State $stP -NewPopups @($pu1) -NowUnix 1100)
$null = Add-SpiritImHistoryEntry -History $histP -App 'Feishu' -Chat '弹窗群' -Sender '发信人' -Text '相同文本' -Time '18:00' -Unread ([int]$mP[0].Unread) -NowUnix 1100
$pu2 = New-MergePopup 'hp2' '弹窗群' '发信人' '相同文本'
$mP2 = @(Merge-SpiritFeishuUnread -FeedItems @() -State $stP -NewPopups @($pu2) -NowUnix 1101)
$null = Add-SpiritImHistoryEntry -History $histP -App 'Feishu' -Chat '弹窗群' -Sender '发信人' -Text '相同文本' -Time '18:00' -Unread ([int]$mP2[0].Unread) -NowUnix 1101
$recP = $histP['Feishu|弹窗群']
Assert-Equal 2 @($recP['Entries']).Count 'popup history two identical entries'
Assert-Equal 2 $recP['Unread'] 'popup history unread 2'

# Following Update-SpiritImHistory must not append a third.
$miP = New-HistItem 'Feishu' '弹窗群' '发信人' '相同文本' '18:00' 2
$histP2 = Update-SpiritImHistory -History $histP -Items @($miP) -NowUnix 1102
Assert-Equal 2 @($histP2['Feishu|弹窗群']['Entries']).Count 'popup history no third entry'
Assert-Equal 2 $histP2['Feishu|弹窗群']['Unread'] 'popup history unread refreshed'

# --- Live smoke (optional, non-fatal) ------------------------------------------
try {
    $live = Get-SpiritImUnread
    Write-Output ('IM live: WeChat available={0} total={1} items={2}; Feishu available={3} total={4} items={5}' -f `
        $live.WeChat.Available, $live.WeChat.Total, @($live.WeChat.Items).Count, `
        $live.Feishu.Available, $live.Feishu.Total, @($live.Feishu.Items).Count)
} catch {
    Write-Output ('IM live check skipped: ' + $_.Exception.Message)
}

Write-Output ('IM messages tests passed: ' + $script:assertCount + ' assertions')
