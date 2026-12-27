# AI task monitor: lists currently running Codex rollouts and Devin sessions.
# Reads local session metadata only; nothing is uploaded or modified.
if (-not ('SpiritAi.Sqlite' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace SpiritAi {
    public static class Sqlite {
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] filename, out IntPtr db, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_busy_timeout(IntPtr db, int ms);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_exec(IntPtr db, byte[] sql, IntPtr callback, IntPtr arg, out IntPtr errmsg);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int bytes, out IntPtr stmt, IntPtr tail);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_step(IntPtr stmt);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr sqlite3_column_blob(IntPtr stmt, int col);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_bytes(IntPtr stmt, int col);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_finalize(IntPtr stmt);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);

        private static IntPtr Open(string path, int flags) {
            IntPtr db = IntPtr.Zero;
            if (sqlite3_open_v2(Encoding.UTF8.GetBytes(path + "\0"), out db, flags, IntPtr.Zero) != 0) {
                if (db != IntPtr.Zero) sqlite3_close(db);
                return IntPtr.Zero;
            }
            sqlite3_busy_timeout(db, 600);
            return db;
        }

        // Each row is returned as the text of column 0; build multi-column rows in SQL.
        public static string[] Query(string path, string sql) {
            IntPtr db = IntPtr.Zero, stmt = IntPtr.Zero;
            var rows = new List<string>();
            try {
                db = Open(path, 1);
                if (db == IntPtr.Zero) return rows.ToArray();
                byte[] q = Encoding.UTF8.GetBytes(sql + "\0");
                if (sqlite3_prepare_v2(db, q, q.Length, out stmt, IntPtr.Zero) != 0) return rows.ToArray();
                while (sqlite3_step(stmt) == 100) {
                    IntPtr ptr = sqlite3_column_blob(stmt, 0);
                    int len = sqlite3_column_bytes(stmt, 0);
                    if (ptr != IntPtr.Zero && len > 0) {
                        byte[] buf = new byte[len];
                        Marshal.Copy(ptr, buf, 0, len);
                        rows.Add(Encoding.UTF8.GetString(buf).TrimEnd('\0'));
                    }
                }
                return rows.ToArray();
            } catch {
                return rows.ToArray();
            } finally {
                if (stmt != IntPtr.Zero) sqlite3_finalize(stmt);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }

        public static bool Exec(string path, string sql) {
            IntPtr db = IntPtr.Zero;
            try {
                db = Open(path, 6);
                if (db == IntPtr.Zero) return false;
                byte[] q = Encoding.UTF8.GetBytes(sql + "\0");
                IntPtr err = IntPtr.Zero;
                return sqlite3_exec(db, q, IntPtr.Zero, IntPtr.Zero, out err) == 0;
            } catch {
                return false;
            } finally {
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }
    }
}
'@
}

function Get-SpiritFileTail {
    param([string]$Path, [int]$Bytes = 131072)
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $length = $stream.Length
        if ($length -le 0) { return '' }
        $take = [Math]::Min($Bytes, $length)
        [void]$stream.Seek($length - $take, 'Begin')
        if (!$script:RolloutBuffer -or $script:RolloutBuffer.Length -lt $take) { $script:RolloutBuffer = [byte[]]::new([math]::Max(131072,[int]$take)) }
        $buffer = $script:RolloutBuffer
        $read = $stream.Read($buffer, 0, $take)
        return [System.Text.Encoding]::UTF8.GetString($buffer, 0, $read)
    } finally {
        $stream.Dispose()
    }
}

function Get-SpiritFileHead {
    param([string]$Path, [int]$Bytes = 16384)
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $buffer = [byte[]]::new($Bytes)
        $read = $stream.Read($buffer, 0, $Bytes)
        return [System.Text.Encoding]::UTF8.GetString($buffer, 0, $read)
    } finally {
        $stream.Dispose()
    }
}

function Get-SpiritCodexTaskState {
    param([string]$Tail, [datetime]$LastWriteTime)
    $started = $Tail.LastIndexOf('task_started')
    $completed = $Tail.LastIndexOf('task_complete')
    $aborted = $Tail.LastIndexOf('turn_aborted')
    $finished = [Math]::Max($completed, $aborted)
    $recentWrite = $LastWriteTime -gt (Get-Date).AddSeconds(-30)
    $finishIsAtEnd = $finished -ge ($Tail.Length - 4000)
    if ($started -ge 0 -and $started -gt $finished) { return 'running' }
    if ($recentWrite -and -not $finishIsAtEnd) { return 'running' }
    if ($completed -ge 0 -and $completed -ge $aborted) { return 'done' }
    if ($aborted -ge 0) { return 'done' }
    if ($recentWrite) { return 'running' }
    return 'unknown'
}

function ConvertFrom-SpiritUuidV7Unix {
    param([string]$Uuid)
    if ([string]::IsNullOrWhiteSpace($Uuid)) { return $null }
    if ($Uuid -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-7[0-9a-fA-F]{3}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return $null }
    $hex = $Uuid.Substring(0, 8) + $Uuid.Substring(9, 4)
    try {
        $ms = [Convert]::ToInt64($hex, 16)
    } catch { return $null }
    return [long][math]::Floor($ms / 1000.0)
}

function Format-SpiritAiElapsed {
    param([long]$Seconds)
    if ($Seconds -lt 0) { $Seconds = 0 }
    if ($Seconds -lt 60) { return ('{0}秒' -f $Seconds) }
    if ($Seconds -lt 3600) {
        $minutes = [math]::Floor($Seconds / 60)
        $secs = $Seconds % 60
        return ('{0}分{1:00}秒' -f $minutes, $secs)
    }
    $hours = [math]::Floor($Seconds / 3600)
    $minutes = [math]::Floor(($Seconds % 3600) / 60)
    return ('{0}时{1:00}分' -f $hours, $minutes)
}

function Get-SpiritAiShortText {
    param([string]$Text, [int]$Max = 48)
    if ($null -eq $Text) { return '' }
    $flat = ($Text -replace '\s+', ' ').Trim()
    if ($flat.Length -le $Max) { return $flat }
    if ($Max -le 1) { return $flat.Substring(0, $Max) }
    return $flat.Substring(0, $Max - 1) + '…'
}

function Get-SpiritCodexExecCommand {
    param([string]$Blob)
    $anchor = $Blob.IndexOf('exec_command')
    if ($anchor -lt 0) { return '' }
    $match = [regex]::Match($Blob.Substring($anchor), 'cmd\s*:\s*')
    if (-not $match.Success) { return '' }
    $start = $anchor + $match.Index + $match.Length
    if ($start -ge $Blob.Length) { return '' }
    $delim = $Blob[$start]
    if ($delim -ne '`' -and $delim -ne '"' -and $delim -ne "'") { return '' }
    $builder = New-Object System.Text.StringBuilder
    $i = $start + 1
    while ($i -lt $Blob.Length) {
        $ch = $Blob[$i]
        if ($ch -eq '\') {
            if ($i + 1 -lt $Blob.Length) { [void]$builder.Append($Blob[$i + 1]); $i += 2; continue }
            $i++
            continue
        }
        if ($ch -eq $delim) { break }
        [void]$builder.Append($ch)
        $i++
    }
    return $builder.ToString()
}

function Get-SpiritCodexStep {
    param([string]$Tail)
    if ([string]::IsNullOrEmpty($Tail)) { return '运行中' }
    $lines = $Tail -split "`n"
    $probe = '"type":"reasoning"', '"type":"custom_tool_call"', '"type":"function_call"', '"type":"message"', '"type":"task_started"', '"type":"user_message"'
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $line = $lines[$i]
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $hit = $false
        foreach ($needle in $probe) {
            if ($line.Contains($needle)) { $hit = $true; break }
        }
        if (-not $hit) { continue }
        try { $item = $line | ConvertFrom-Json } catch { continue }
        if ($null -eq $item -or $null -eq $item.type -or $null -eq $item.payload) { continue }
        $payloadType = [string]$item.payload.type
        $step = $null
        if ($item.type -eq 'response_item' -and $payloadType -eq 'reasoning') {
            $text = ''
            $summary = $item.payload.summary
            if ($null -ne $summary -and $summary.Count -gt 0 -and $null -ne $summary[0].text) {
                $text = [string]$summary[0].text
            }
            $text = ($text -replace '\*\*', '').Trim()
            if ($text -eq '') { $step = '思考中' } else { $step = '思考 · ' + $text }
        } elseif ($item.type -eq 'response_item' -and ($payloadType -eq 'custom_tool_call' -or $payloadType -eq 'function_call')) {
            $toolName = [string]$item.payload.name
            $blob = $toolName
            if ($null -ne $item.payload.input) { $blob += "`n" + [string]$item.payload.input }
            if ($null -ne $item.payload.arguments) { $blob += "`n" + [string]$item.payload.arguments }
            if ($blob.Contains('apply_patch')) {
                $marker = [regex]::Match($blob, '\*\*\* (?:Update|Add|Delete) File:\s*([^\r\n"]+)')
                if ($marker.Success) {
                    $leaf = Split-Path -Leaf ($marker.Groups[1].Value.Trim() -replace '/', '\')
                    $step = '编辑 ' + $leaf
                } else {
                    $step = '编辑文件'
                }
            } elseif ($blob.Contains('exec_command')) {
                $cmd = Get-SpiritCodexExecCommand $blob
                if ($cmd) { $step = '运行 ' + $cmd } else { $step = '运行命令' }
            } else {
                if ($toolName) { $step = '调用 ' + $toolName } else { $step = '调用工具' }
            }
        } elseif ($item.type -eq 'response_item' -and $payloadType -eq 'message' -and $item.payload.role -eq 'assistant') {
            $step = '回复中'
        } elseif ($item.type -eq 'event_msg' -and ($payloadType -eq 'task_started' -or $payloadType -eq 'user_message')) {
            $step = '思考中'
        }
        if ($null -ne $step) { return Get-SpiritAiShortText $step 48 }
    }
    return '运行中'
}

$script:aiIndexCache = $null
function Get-SpiritCodexIndexTitles {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{} }
    try { $writeTime = (Get-Item -LiteralPath $Path -ErrorAction Stop).LastWriteTime } catch { return @{} }
    if ($null -ne $script:aiIndexCache -and $script:aiIndexCache.Path -eq $Path -and $script:aiIndexCache.WriteTime -eq $writeTime) {
        return $script:aiIndexCache.Map
    }
    $map = @{}
    try {
        foreach ($line in [System.IO.File]::ReadLines($Path, [System.Text.Encoding]::UTF8)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            try { $entry = $line | ConvertFrom-Json } catch { continue }
            if ($null -eq $entry.id) { continue }
            $map[[string]$entry.id] = [string]$entry.thread_name
        }
    } catch {}
    $script:aiIndexCache = @{ Path = $Path; WriteTime = $writeTime; Map = $map }
    return $map
}

function ConvertFrom-SpiritJsonPath {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    return ($Text -replace '\\(.)', '$1')
}

function Get-SpiritCodexProject {
    param([string]$StateDb, [string]$RolloutPath, [string]$SessionId)
    $cwd = ''
    if ($StateDb -and (Test-Path -LiteralPath $StateDb)) {
        $safeId = $SessionId -replace "'", "''"
        $rows = [SpiritAi.Sqlite]::Query($StateDb, "SELECT IFNULL(cwd,'') FROM threads WHERE id='" + $safeId + "'")
        if ($rows.Count -gt 0) { $cwd = [string]$rows[0] }
    }
    if ([string]::IsNullOrWhiteSpace($cwd) -and $RolloutPath -and (Test-Path -LiteralPath $RolloutPath)) {
        try {
            $head = Get-SpiritFileHead $RolloutPath 16384
            $match = [regex]::Match($head, '"cwd"\s*:\s*"((?:[^"\\]|\\.)*)"')
            if ($match.Success) { $cwd = ConvertFrom-SpiritJsonPath $match.Groups[1].Value }
        } catch {}
    }
    if ([string]::IsNullOrWhiteSpace($cwd)) { return '' }
    $cwd = $cwd.Trim()
    if ($cwd.StartsWith('\\?\')) { $cwd = $cwd.Substring(4) }
    $cwd = $cwd.TrimEnd('\', '/')
    if ($cwd -eq '') { return '' }
    return (Split-Path -Leaf $cwd)
}

function Get-SpiritCodexTitle {
    param([string]$StateDb, [string]$SessionId, $Titles)
    $title = ''
    if ($null -ne $Titles -and $Titles.Contains($SessionId)) {
        $title = ([string]$Titles[$SessionId] -replace '\s+', ' ').Trim()
    }
    if ($title -eq '' -and $StateDb -and (Test-Path -LiteralPath $StateDb)) {
        $safeId = $SessionId -replace "'", "''"
        $rows = [SpiritAi.Sqlite]::Query($StateDb, "SELECT IFNULL(title,'') FROM threads WHERE id='" + $safeId + "'")
        if ($rows.Count -gt 0) { $title = Get-SpiritAiShortText ([string]$rows[0]) 40 }
    }
    if ($title -eq '') { $title = 'Codex 任务' }
    return $title
}

function Get-SpiritCodexStartedUnix {
    param([string]$Tail)
    if ([string]::IsNullOrEmpty($Tail)) { return $null }
    $marker = '"turn_id":"'
    $index = $Tail.LastIndexOf($marker)
    if ($index -ge 0 -and ($Tail.Length - ($index + $marker.Length)) -ge 36) {
        $uuid = $Tail.Substring($index + $marker.Length, 36)
        $unix = ConvertFrom-SpiritUuidV7Unix $uuid
        if ($null -ne $unix) { return $unix }
    }
    $lines = $Tail -split "`n"
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if (-not $lines[$i].Contains('"type":"task_started"')) { continue }
        $match = [regex]::Match($lines[$i], '"timestamp"\s*:\s*"([^"]+)"')
        if (-not $match.Success) { continue }
        try { return [DateTimeOffset]::Parse($match.Groups[1].Value).ToUnixTimeSeconds() } catch { continue }
    }
    return $null
}

# Keep derived fields only. Re-evaluate files that cross the recent-write boundary
# even when no more bytes arrive, and drop entries outside the original time window.
$script:RolloutCache = @{}
function Get-SpiritCodexTasks {
    param([string]$CodexRoot, [string]$CodexIndexPath, [string]$CodexStateDb)
    if (-not [IO.Directory]::Exists($CodexRoot)) { $script:RolloutCache = @{}; return }
    $now = [DateTime]::Now
    $since = $now.AddHours(-12)
    $recentLimit = $now.AddSeconds(-30)
    $next = @{}
    $running = @{}
    $files = Get-ChildItem -LiteralPath $CodexRoot -Recurse -Filter 'rollout-*.jsonl' -File -ErrorAction SilentlyContinue
    foreach ($file in $files) {
        if ($file.LastWriteTime -le $since) { continue }
        $key = $file.FullName
        $recent = $file.LastWriteTime -gt $recentLimit
        $entry = $script:RolloutCache[$key]
        if ($null -eq $entry -or $entry.Length -ne $file.Length -or $entry.Stamp -ne $file.LastWriteTimeUtc.Ticks -or $entry.Recent -ne $recent) {
            try {
                $tail = Get-SpiritFileTail $key
                $runningNow = (Get-SpiritCodexTaskState -Tail $tail -LastWriteTime $file.LastWriteTime) -eq 'running'
                $entry = @{ Length = $file.Length; Stamp = $file.LastWriteTimeUtc.Ticks; Recent = $recent; Active = $runningNow }
                if ($runningNow) {
                    $id = $file.Name
                    if ($id -match '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})') { $id = $Matches[1] }
                    $entry.Id = $id
                    $entry.Path = $key
                    $entry.Step = Get-SpiritCodexStep $tail
                    $entry.StartedUnix = Get-SpiritCodexStartedUnix $tail
                }
            } catch { continue }
            finally { $tail = $null }
        }
        $next[$key] = $entry
        if ($entry.Active) {
            $prev = $running[$entry.Id]
            if ($null -eq $prev -or $prev.Stamp -lt $entry.Stamp) { $running[$entry.Id] = $entry }
        }
    }
    $script:RolloutCache = $next
    if ($running.Count -eq 0) { return }
    $titles = Get-SpiritCodexIndexTitles $CodexIndexPath
    foreach ($entry in $running.Values) {
        try {
            # Titles and project names may change without a rollout write.
            @{
                Agent       = 'Codex'
                Id          = [string]$entry.Id
                Title       = Get-SpiritCodexTitle -StateDb $CodexStateDb -SessionId $entry.Id -Titles $titles
                Project     = Get-SpiritCodexProject -StateDb $CodexStateDb -RolloutPath $entry.Path -SessionId $entry.Id
                Step        = $entry.Step
                StartedUnix = $entry.StartedUnix
            }
        } catch {}
    }
}

function Test-SpiritSessionLocked {
    param([string]$SessionId, [string]$LocksDir)
    $lockFile = Join-Path $LocksDir ($SessionId + '.lock')
    if (-not [System.IO.File]::Exists($lockFile)) { return $false }
    $stream = $null
    try {
        $stream = [System.IO.File]::Open($lockFile, 'Open', 'ReadWrite', 'None')
        return $false
    } catch {
        return $true
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
    }
}

function Get-SpiritSqlText {
    param($Rows)
    if ($null -eq $Rows -or $Rows.Count -eq 0) { return '' }
    return [string]$Rows[0]
}

function Get-SpiritDevinToolTitle {
    param([string]$DevinDb, [string]$SessionId, [string]$ToolCallId)
    $safeSession = $SessionId -replace "'", "''"
    $safeId = $ToolCallId -replace "'", "''"
    $rows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT json_extract(tool_call_json,'$.title') FROM tool_call_state WHERE session_id='" + $safeSession + "' AND tool_call_id='" + $safeId + "'")
    if (($rows.Count -eq 0 -or [string]::IsNullOrWhiteSpace($rows[0])) -and $ToolCallId.Contains('::')) {
        $altId = $ToolCallId.Substring($ToolCallId.IndexOf('::') + 2) -replace "'", "''"
        $rows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT json_extract(tool_call_json,'$.title') FROM tool_call_state WHERE session_id='" + $safeSession + "' AND tool_call_id='" + $altId + "'")
    }
    if ($rows.Count -eq 0 -or [string]::IsNullOrWhiteSpace($rows[0])) {
        $rows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT json_extract(tool_call_json,'$.title') FROM tool_call_state WHERE session_id='" + $safeSession + "' ORDER BY rowid DESC LIMIT 1")
    }
    $title = Get-SpiritSqlText $rows
    if ([string]::IsNullOrWhiteSpace($title)) { return '运行中' }
    return $title
}

function Get-SpiritDevinStep {
    param([string]$DevinDb, [string]$SessionId)
    $safeSession = $SessionId -replace "'", "''"
    $rows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT row_key FROM live_row_times WHERE session_id='" + $safeSession + "' ORDER BY started_at DESC, rowid DESC LIMIT 1")
    $key = Get-SpiritSqlText $rows
    if ($key -eq '') { return '运行中' }
    if ($key.StartsWith('thought:')) { return '思考中' }
    if ($key.StartsWith('tool:')) {
        return Get-SpiritDevinToolTitle -DevinDb $DevinDb -SessionId $SessionId -ToolCallId $key.Substring(5)
    }
    return '运行中'
}

function Get-SpiritDevinTasks {
    param([string]$DevinDb, [string]$DevinLocksDir, [long]$NowUnix)
    $tasks = @()
    if (-not (Test-Path -LiteralPath $DevinDb)) { return $tasks }
    $cutoff = $NowUnix - 28800
    $rows = [SpiritAi.Sqlite]::Query($DevinDb,
        "SELECT s.id || '|' || IFNULL(mn.created_at, s.last_activity_at) || '|' || " +
        "IFNULL(json_extract(mn.chat_message,'$.role'),'') || '|' || " +
        "IFNULL(json_array_length(mn.chat_message,'$.tool_calls'),0) || '|' || " +
        "IFNULL((SELECT CAST(strftime('%s', MAX(l.started_at)) AS INTEGER) FROM live_row_times l WHERE l.session_id = s.id), 0) " +
        "FROM sessions s " +
        "LEFT JOIN message_nodes mn ON mn.session_id = s.id AND mn.node_id = (SELECT MAX(m2.node_id) FROM message_nodes m2 WHERE m2.session_id = s.id) " +
        "WHERE s.hidden = 0 AND (IFNULL(mn.created_at, s.last_activity_at) >= " + $cutoff + " OR s.last_activity_at >= " + $cutoff + ") " +
        "ORDER BY IFNULL(mn.created_at, s.last_activity_at) DESC LIMIT 24")
    foreach ($row in $rows) {
        $parts = $row -split '\|', 5
        if ($parts.Length -lt 5) { continue }
        $sid = $parts[0]
        $nodeTs = 0L
        [void][long]::TryParse($parts[1], [ref]$nodeTs)
        $role = $parts[2]
        $tc = 0
        [void][int]::TryParse($parts[3], [ref]$tc)
        $liveTs = 0L
        [void][long]::TryParse($parts[4], [ref]$liveTs)

        $latestTs = [Math]::Max($nodeTs, $liveTs)
        $age = $NowUnix - $latestTs
        $inFlight = ($role -ne '' -and ($role -ne 'assistant' -or $tc -gt 0)) -or ($liveTs -gt $nodeTs)
        if (-not ($inFlight -and $age -le 900 -and (Test-SpiritSessionLocked -SessionId $sid -LocksDir $DevinLocksDir))) { continue }
        try {
            $title = '新会话'
            $project = ''
            $startedUnix = $null
            $safeSession = $sid -replace "'", "''"
            $detailRows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT IFNULL(title,'') || char(31) || IFNULL(working_directory,'') FROM sessions WHERE id='" + $safeSession + "'")
            if ($detailRows.Count -gt 0) {
                $detail = $detailRows[0].Split([char]31)
                if (-not [string]::IsNullOrWhiteSpace($detail[0])) { $title = [string]$detail[0] }
                if ($detail.Count -gt 1 -and -not [string]::IsNullOrWhiteSpace($detail[1])) {
                    $dir = [string]$detail[1]
                    $dir = $dir.Trim().TrimEnd('\', '/')
                    if ($dir -ne '') { $project = Split-Path -Leaf $dir }
                }
            }
            $startRows = [SpiritAi.Sqlite]::Query($DevinDb, "SELECT MAX(created_at) FROM message_nodes WHERE session_id='" + $safeSession + "' AND json_extract(chat_message,'$.role')='user'")
            if ($startRows.Count -gt 0) {
                $parsed = 0L
                if ([long]::TryParse($startRows[0], [ref]$parsed)) { $startedUnix = $parsed }
            }
            $tasks += @{
                Agent       = 'Devin'
                Id          = $sid
                Title       = $title
                Project     = $project
                Step        = Get-SpiritAiShortText (Get-SpiritDevinStep -DevinDb $DevinDb -SessionId $sid) 48
                StartedUnix = $startedUnix
            }
        } catch {}
    }
    return $tasks
}

function Get-SpiritAiTasks {
    param(
        [string]$CodexRoot = (Join-Path $env:LOCALAPPDATA 'Codex2\codex-home\sessions'),
        [string]$CodexIndexPath = (Join-Path $env:LOCALAPPDATA 'Codex2\codex-home\session_index.jsonl'),
        [string]$CodexStateDb = (Join-Path $env:LOCALAPPDATA 'Codex2\codex-home\state_5.sqlite'),
        [string]$DevinDb = (Join-Path $env:APPDATA 'devin\cli\sessions.db'),
        [string]$DevinLocksDir = (Join-Path $env:APPDATA 'devin\cli\session_locks'),
        [long]$NowUnix = 0
    )
    if ($NowUnix -le 0) { $NowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
    $codex = @(Get-SpiritCodexTasks -CodexRoot $CodexRoot -CodexIndexPath $CodexIndexPath -CodexStateDb $CodexStateDb)
    $devin = @(Get-SpiritDevinTasks -DevinDb $DevinDb -DevinLocksDir $DevinLocksDir -NowUnix $NowUnix)
    $sorter = {
        param($task)
        if ($null -eq $task.StartedUnix) { return [long]::MaxValue }
        return [long]$task.StartedUnix
    }
    $codex = @($codex | Sort-Object $sorter)
    $devin = @($devin | Sort-Object $sorter)
    return @($codex + $devin)
}

function Invoke-SpiritAiTaskPolling {
    param([Parameter(Mandatory = $true)]$Sync)
    while (-not $Sync.Stop) {
        try {
            $Sync.AiTasks = @(Get-SpiritAiTasks)
            $Sync.AiTasksReady = $true
            $Sync.AiTasksError = ''
        } catch {
            $Sync.AiTasksError = $_.Exception.Message
        }
        $waited = 0
        while (-not $Sync.Stop -and $waited -lt 20) {
            Start-Sleep -Milliseconds 100
            $waited++
        }
    }
}
