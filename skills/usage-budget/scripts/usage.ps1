# Print the current Claude usage-limit snapshot in a form Claude can plan with.
# Windows (PowerShell 5.1+) counterpart of usage.sh; same output.
#
# Usage: usage.ps1 [-Session ID] [-Brief] [-BandOnly]

param(
    [string]$Session = '',
    [switch]$Brief,
    [switch]$BandOnly
)

$ErrorActionPreference = 'SilentlyContinue'
$utf8 = New-Object System.Text.UTF8Encoding $false
[Console]::OutputEncoding = $utf8

$stateDir = Join-Path $HOME '.claude/usage-limits'
$file = Join-Path $stateDir 'latest.json'
if ($Session) {
    $sf = Join-Path $stateDir "sessions/$Session.json"
    if (Test-Path $sf) { $file = $sf }
}

if (-not (Test-Path $file)) {
    if ($BandOnly) { 'unknown' }
    elseif ($Brief) { '[usage-budget] No usage data yet (status line has not reported). Limits unknown: work normally, checkpoint at natural boundaries.' }
    else { "No usage snapshot found at $file. Is the usage-budget status line installed in ~/.claude/settings.json?" }
    exit 0
}

$s = [IO.File]::ReadAllText($file) | ConvertFrom-Json
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

function Get-Win($w, [long]$len) {
    if ($null -eq $w -or $null -eq $w.used_pct) { return $null }
    $resetsAt = $w.resets_at
    $pct = [double]$w.used_pct
    $left = $null; $pace = $null
    if ($null -ne $resetsAt) {
        if ($resetsAt -le $now) { $pct = 0 }
        else {
            $left = [long]($resetsAt - $now)
            $pace = [Math]::Round(($len - $left) / $len * 100)
        }
    }
    return @{ pct = [Math]::Round($pct); left = $left; pace = $pace }
}
function Format-Dur($sec) {
    if ($null -eq $sec) { return 'unknown' }
    $sec = [long]$sec
    if ($sec -ge 86400) { return '{0}d {1}h' -f [Math]::Floor($sec / 86400), [Math]::Floor(($sec % 86400) / 3600) }
    if ($sec -ge 3600) { return '{0}h {1}m' -f [Math]::Floor($sec / 3600), [Math]::Floor(($sec % 3600) / 60) }
    return '{0}m' -f [Math]::Floor($sec / 60)
}
function Get-Band($p) {
    if ($null -eq $p) { return 'unknown' }
    if ($p -ge 90) { return 'red' }
    if ($p -ge 75) { return 'orange' }
    if ($p -ge 50) { return 'yellow' }
    return 'green'
}
$rank = @{ unknown = 0; green = 1; yellow = 2; orange = 3; red = 4 }

$f = Get-Win $s.five_hour 18000
$w7 = Get-Win $s.seven_day 604800
$bf = 'unknown'; if ($f) { $bf = Get-Band $f.pct }
$bs = 'unknown'; if ($w7) { $bs = Get-Band $w7.pct }
$band = $bf; if ($rank[$bs] -gt $rank[$bf]) { $band = $bs }

$advice = @{
    unknown = 'Limits unknown (not a Pro/Max plan, or no response yet this session). Work normally; checkpoint at natural boundaries.'
    green   = 'Plenty of headroom. Do the full task properly; do not cut scope or stop early.'
    yellow  = 'Moderate usage. Proceed, but prefer efficient approaches (targeted reads, fewer subagents) and checkpoint after each unit of work.'
    orange  = 'High usage. Finish the current unit of work and commit/save it. Do not start large new work; avoid subagents/workflows. Write a handoff note if more remains.'
    red     = 'Near the limit. Wrap up NOW: bring files to a consistent, working state, save/commit, and write a handoff note with exact next steps. Start nothing new.'
}[$band]

$age = $now - [long]$s.captured_at
$stale = ''; if ($age -gt 600) { $stale = " Snapshot is $(Format-Dur $age) old." }
$ctx = '?'; if ($null -ne $s.context_used_pct) { $ctx = [Math]::Round([double]$s.context_used_pct) }

if ($BandOnly) { $band; exit 0 }

if ($Brief) {
    $fs = '5h n/a'; if ($f) { $fs = "5h $($f.pct)% (resets in $(Format-Dur $f.left))" }
    $ss = '7d n/a'; if ($w7) { $ss = "7d $($w7.pct)% (resets in $(Format-Dur $w7.left))" }
    "[usage-budget] $($band.ToUpper()): $fs, $ss, context $ctx% used.$stale $advice"
    exit 0
}

function Format-Line($x) {
    if (-not $x) { return 'not reported' }
    $t = "$($x.pct)% used, resets in $(Format-Dur $x.left)"
    if ($null -ne $x.pace) { $t += ", $($x.pace)% of window elapsed" }
    return $t
}
$size = '?'; if ($s.context_size) { $size = $s.context_size }
$model = '?'; if ($s.model) { $model = $s.model }
@(
    "Claude usage limits ($($band.ToUpper()))"
    "  5-hour window : $(Format-Line $f)"
    "  7-day window  : $(Format-Line $w7)"
    "  Context       : $ctx% of $size tokens"
    "  Model         : $model"
    "  Snapshot age  : $(Format-Dur $age)"
    ''
    "Guidance: $advice"
) -join "`n"
