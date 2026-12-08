# Claude Code hook (Windows, PowerShell 5.1+) that feeds usage limits into
# Claude's context. Same behaviour as hook.sh:
#   UserPromptSubmit: always injects a one-line usage summary.
#   PostToolUse:      injects only when this session's band gets worse.

$ErrorActionPreference = 'SilentlyContinue'
$utf8 = New-Object System.Text.UTF8Encoding $false
[Console]::OutputEncoding = $utf8

$stateDir = Join-Path $HOME '.claude/usage-limits'
$bandDir = Join-Path $stateDir 'bands'
New-Item -ItemType Directory -Force -Path $bandDir | Out-Null

$in = $null
try { $in = [Console]::In.ReadToEnd() | ConvertFrom-Json } catch { }
$hookEvent = [string]$in.hook_event_name
$sid = [string]$in.session_id
$usage = Join-Path $PSScriptRoot 'usage.ps1'

$band = [string](& $usage -Session $sid -BandOnly)
$rank = @{ unknown = 0; green = 1; yellow = 2; orange = 3; red = 4 }
function Get-Rank($b) { if ($rank.ContainsKey($b)) { return $rank[$b] }; return 0 }

$key = $sid; if (-not $key) { $key = 'default' }
$bandFile = Join-Path $bandDir $key
$prev = ''
if (Test-Path $bandFile) { $prev = ([IO.File]::ReadAllText($bandFile)).Trim() }
[IO.File]::WriteAllText($bandFile, $band, $utf8)

function Send-Context($ctx) {
    $o = @{ hookSpecificOutput = @{ hookEventName = $hookEvent; additionalContext = $ctx } }
    [Console]::Out.WriteLine(($o | ConvertTo-Json -Depth 5 -Compress))
}

if ($hookEvent -eq 'UserPromptSubmit') {
    Send-Context ([string](& $usage -Session $sid -Brief))
}
elseif ($hookEvent -eq 'PostToolUse') {
    $r = Get-Rank $band
    if ($r -gt (Get-Rank $prev) -and $r -ge 3) {
        $p = $prev; if (-not $p) { $p = 'unknown' }
        Send-Context ([string](& $usage -Session $sid -Brief) + " (Usage band just rose from $p to $band mid-task.)")
    }
}
exit 0
