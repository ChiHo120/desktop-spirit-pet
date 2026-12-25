$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $projectRoot 'ai-tasks.ps1')

$script:Assertions = 0
function Assert-Equal {
    param($Expected, $Actual, [string]$Name)
    $script:Assertions++
    if ($Expected -ne $Actual) {
        throw ('{0}: expected [{1}], got [{2}]' -f $Name, $Expected, $Actual)
    }
}
function Assert-True {
    param([bool]$Condition, [string]$Name)
    $script:Assertions++
    if (-not $Condition) { throw ('Assertion failed: ' + $Name) }
}

# --- Pure helpers -----------------------------------------------------------
Assert-Equal 1797298635 (ConvertFrom-SpiritUuidV7Unix '01a27758-c41b-77e0-b68f-ab0244ec4b48') 'uuidv7 decode'
Assert-Equal $null (ConvertFrom-SpiritUuidV7Unix 'not-a-uuid') 'uuidv7 rejects garbage'
Assert-Equal $null (ConvertFrom-SpiritUuidV7Unix '550e8400-e29b-41d4-a716-446655440000') 'uuidv7 rejects v4'
Assert-Equal '45秒' (Format-SpiritAiElapsed 45) 'elapsed seconds'
Assert-Equal '3分12秒' (Format-SpiritAiElapsed 192) 'elapsed minutes'
Assert-Equal '1时05分' (Format-SpiritAiElapsed 3900) 'elapsed hours'
Assert-Equal '0秒' (Format-SpiritAiElapsed -5) 'elapsed clamps negative'
Assert-Equal 'a b c' (Get-SpiritAiShortText "a`n  b`t c" 48) 'short text collapses whitespace'
$longStep = Get-SpiritCodexStep ('{"type":"response_item","payload":{"type":"reasoning","summary":[{"text":"' + ('x' * 120) + '"}]}}')
Assert-True ($longStep.Length -le 48 -and $longStep.EndsWith('…')) 'step truncates at 48 chars'

# --- Codex step rules ---------------------------------------------------------
$rule1 = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"reasoning","summary":[{"type":"summary_text","text":"**检查 代码**"}]}}'
Assert-Equal ([char]0x601d + [char]0x8003 + ' · ' + [char]0x68c0 + [char]0x67e5 + ' ' + [char]0x4ee3 + [char]0x7801) $rule1 'step rule 1 reasoning'

$rule2 = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"custom_tool_call","name":"apply_patch","input":"*** Begin Patch\n*** Update File: src/deep/pet.ps1\n@@\n*** End Patch"}}'
Assert-True ($rule2.StartsWith([char]0x7f16 + [char]0x8f91 + ' ')) 'step rule 2 apply_patch prefix'
Assert-True ($rule2.EndsWith('pet.ps1')) 'step rule 2 apply_patch leaf'

$rule2b = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"function_call","name":"apply_patch","arguments":"{\"patch\":\"*** Delete File: old/file.txt\"}"}}'
Assert-True ($rule2b.EndsWith('file.txt')) 'step rule 2 function_call apply_patch leaf'

$rule3 = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"custom_tool_call","name":"exec","input":"tools.exec_command({cmd:\"Get-ChildItem C:\\\\foo\"})"}}'
Assert-Equal ([char]0x8fd0 + [char]0x884c + ' Get-ChildItem C:\foo') $rule3 'step rule 3 exec_command double quote'

$rule3b = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"custom_tool_call","name":"exec","input":"tools.exec_command({cmd:`ls -la /tmp`})"}}'
Assert-Equal ([char]0x8fd0 + [char]0x884c + ' ls -la /tmp') $rule3b 'step rule 3 exec_command backtick'

$rule4 = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"function_call","name":"list_agents","arguments":"{}"}}'
Assert-Equal ([char]0x8c03 + [char]0x7528 + ' list_agents') $rule4 'step rule 4 named call'

$rule5 = Get-SpiritCodexStep '{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"hi"}]}}'
Assert-Equal ([char]0x56de + [char]0x590d + [char]0x4e2d) $rule5 'step rule 5 assistant message'

$rule6 = Get-SpiritCodexStep '{"type":"event_msg","payload":{"type":"task_started","turn_id":"x"}}'
Assert-Equal ([char]0x601d + [char]0x8003 + [char]0x4e2d) $rule6 'step rule 6 task_started'

$rule6b = Get-SpiritCodexStep '{"type":"event_msg","payload":{"type":"user_message","message":"go"}}'
Assert-Equal ([char]0x601d + [char]0x8003 + [char]0x4e2d) $rule6b 'step rule 6 user_message'

$ruleDefault = Get-SpiritCodexStep '{"type":"event_msg","payload":{"type":"token_count","info":{}}}'
Assert-Equal ([char]0x8fd0 + [char]0x884c + [char]0x4e2d) $ruleDefault 'step default running'

$skipOutput = Get-SpiritCodexStep (@(
    '{"type":"response_item","payload":{"type":"custom_tool_call","name":"exec","input":"tools.exec_command({cmd:\"echo hi\"})"}}',
    '{"type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"x","output":"done"}}'
) -join "`n")
Assert-True ($skipOutput.EndsWith('echo hi')) 'step skips tool output lines'

# --- End-to-end fixture -------------------------------------------------------
$tmp = Join-Path $env:TEMP ('ai-tasks-test-' + [guid]::NewGuid().ToString('N'))
$lockStream = $null
try {
    $codexRoot = Join-Path $tmp 'codex-sessions'
    $rollDir = Join-Path $codexRoot '2026\12\15'
    New-Item -ItemType Directory -Force -Path $rollDir | Out-Null
    $runningId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
    $doneId = 'ffffffff-1111-2222-3333-444444444444'
    $runningRollout = Join-Path $rollDir ('rollout-2026-12-15T01-00-00-' + $runningId + '.jsonl')
    $doneRollout = Join-Path $rollDir ('rollout-2026-12-15T02-00-00-' + $doneId + '.jsonl')
    $runningLines = @()
    $runningLines += '{"timestamp":"2026-12-15T01:00:00.000Z","type":"session_meta","payload":{"cwd":"D:\\Projects\\DemoApp","session_id":"' + $runningId + '"}}'
    $runningLines += '{"timestamp":"2026-12-15T01:00:01.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"01a27758-c41b-77e0-b68f-ab0244ec4b48"}}'
    $runningLines += '{"timestamp":"2026-12-15T01:00:02.000Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"01a27758-c41b-77e0-b68f-ab0244ec4b48"}}'
    $runningLines += '{"timestamp":"2026-12-15T01:37:15.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"01a27758-c41b-77e0-b68f-ab0244ec4b48"}}'
    $runningLines += '{"timestamp":"2026-12-15T01:37:20.000Z","type":"response_item","payload":{"type":"reasoning","summary":[{"type":"summary_text","text":"**检查代码**"}]}}'
    [System.IO.File]::WriteAllLines($runningRollout, $runningLines, (New-Object System.Text.UTF8Encoding $false))
    $doneLines = @()
    $doneLines += '{"timestamp":"2026-12-15T02:00:00.000Z","type":"session_meta","payload":{"cwd":"D:\\Projects\\DoneApp","session_id":"' + $doneId + '"}}'
    $doneLines += '{"timestamp":"2026-12-15T02:00:01.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"01a27759-0000-7000-8000-000000000000"}}'
    $doneLines += '{"timestamp":"2026-12-15T02:00:05.000Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"01a27759-0000-7000-8000-000000000000"}}'
    [System.IO.File]::WriteAllLines($doneRollout, $doneLines, (New-Object System.Text.UTF8Encoding $false))
    $indexPath = Join-Path $tmp 'session_index.jsonl'
    $indexLines = @()
    $indexLines += '{"id":"' + $runningId + '","thread_name":"fixture-title","updated_at":"2026-12-15T01:00:00Z"}'
    $indexLines += '{"id":"' + $doneId + '","thread_name":"done-title","updated_at":"2026-12-15T02:00:00Z"}'
    [System.IO.File]::WriteAllLines($indexPath, $indexLines, (New-Object System.Text.UTF8Encoding $false))

    $devinDir = Join-Path $tmp 'devin'
    $locksDir = Join-Path $devinDir 'locks'
    New-Item -ItemType Directory -Force -Path $locksDir | Out-Null
    $devinDb = Join-Path $devinDir 'sessions.db'
    $nowUnix = 1797300000L
    $liveAt = [DateTimeOffset]::FromUnixTimeSeconds($nowUnix - 60).UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ss+00:00")
    $sql = @"
CREATE TABLE sessions (id TEXT PRIMARY KEY, working_directory TEXT NOT NULL, hidden INTEGER NOT NULL DEFAULT 0, title TEXT, last_activity_at INTEGER NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE message_nodes (row_id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT NOT NULL, node_id INTEGER NOT NULL, parent_node_id INTEGER, chat_message TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE live_row_times (session_id TEXT NOT NULL, row_key TEXT NOT NULL, started_at TEXT NOT NULL, PRIMARY KEY (session_id, row_key));
CREATE TABLE tool_call_state (session_id TEXT NOT NULL, tool_call_id TEXT NOT NULL, tool_call_json TEXT, tool_call_update_json TEXT, source_node_ids TEXT, PRIMARY KEY (session_id, tool_call_id));
INSERT INTO sessions VALUES ('run-sess','D:\Work\PetProj',0,'run-title',$($nowUnix - 100),$($nowUnix - 1000));
INSERT INTO sessions VALUES ('idle-sess','D:\Work\IdleProj',0,'idle-title',$($nowUnix - 100),$($nowUnix - 2000));
INSERT INTO message_nodes (session_id,node_id,chat_message,created_at) VALUES ('run-sess',1,'{"role":"user","content":"hi"}',$($nowUnix - 600));
INSERT INTO message_nodes (session_id,node_id,chat_message,created_at) VALUES ('run-sess',2,'{"role":"assistant","tool_calls":[{"id":"call-1"}]}',$($nowUnix - 300));
INSERT INTO message_nodes (session_id,node_id,chat_message,created_at) VALUES ('idle-sess',1,'{"role":"user","content":"hi"}',$($nowUnix - 500));
INSERT INTO message_nodes (session_id,node_id,chat_message,created_at) VALUES ('idle-sess',2,'{"role":"assistant"}',$($nowUnix - 400));
INSERT INTO live_row_times VALUES ('run-sess','tool:call-1','$liveAt');
INSERT INTO tool_call_state (session_id,tool_call_id,tool_call_json) VALUES ('run-sess','call-1','{"title":"Ran fixture tests","kind":"execute"}');
"@
    Assert-True ([SpiritAi.Sqlite]::Exec($devinDb, $sql)) 'fixture devin db created'
    $lockPath = Join-Path $locksDir 'run-sess.lock'
    [System.IO.File]::WriteAllText($lockPath, '')
    $lockStream = [System.IO.File]::Open($lockPath, 'Open', 'ReadWrite', 'None')

    $tasks = @(Get-SpiritAiTasks -CodexRoot $codexRoot -CodexIndexPath $indexPath -CodexStateDb (Join-Path $tmp 'missing-state.sqlite') -DevinDb $devinDb -DevinLocksDir $locksDir -NowUnix $nowUnix)
    Assert-Equal 2 $tasks.Count 'fixture returns exactly two tasks'

    $codexTask = $tasks | Where-Object { $_.Agent -eq 'Codex' } | Select-Object -First 1
    Assert-True ($null -ne $codexTask) 'codex task present'
    Assert-Equal $runningId $codexTask.Id 'codex id'
    Assert-Equal 'fixture-title' $codexTask.Title 'codex title from session index'
    Assert-Equal 'DemoApp' $codexTask.Project 'codex project leaf from rollout cwd'
    Assert-Equal ([char]0x601d + [char]0x8003 + ' · ' + [char]0x68c0 + [char]0x67e5 + [char]0x4ee3 + [char]0x7801) $codexTask.Step 'codex step reasoning'
    Assert-Equal 1797298635 ([long]$codexTask.StartedUnix) 'codex started unix from uuidv7 turn'

    $devinTask = $tasks | Where-Object { $_.Agent -eq 'Devin' } | Select-Object -First 1
    Assert-True ($null -ne $devinTask) 'devin task present'
    Assert-Equal 'run-sess' $devinTask.Id 'devin id'
    Assert-Equal 'run-title' $devinTask.Title 'devin title'
    Assert-Equal 'PetProj' $devinTask.Project 'devin project leaf'
    Assert-Equal 'Ran fixture tests' $devinTask.Step 'devin step from tool_call_state'
    Assert-Equal ($nowUnix - 600) ([long]$devinTask.StartedUnix) 'devin started unix from first user message'

    Assert-Equal 'Codex' $tasks[0].Agent 'codex sorts before devin'
    Assert-Equal 'Devin' $tasks[1].Agent 'devin sorts after codex'
} finally {
    if ($null -ne $lockStream) { $lockStream.Dispose() }
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output ('AI tasks tests passed: ' + $script:Assertions + ' assertions')
