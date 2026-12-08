# Status line for Claude Code on Windows (PowerShell 5.1+). Records a usage
# snapshot to disk so hooks and the usage-budget skill can feed it back to
# Claude. Same snapshot format as statusline.sh.
#
# Input: Claude Code's status JSON on stdin. Output: one status line.

$ErrorActionPreference = 'SilentlyContinue'
$utf8 = New-Object System.Text.UTF8Encoding $false
[Console]::OutputEncoding = $utf8

$stateDir = Join-Path $HOME '.claude/usage-limits'
New-Item -ItemType Directory -Force -Path (Join-Path $stateDir 'sessions') | Out-Null

$raw = [Console]::In.ReadToEnd()
[IO.File]::WriteAllText((Join-Path $stateDir 'last-statusline-input.json'), $raw, $utf8)
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$in = $null
try { $in = $raw | ConvertFrom-Json } catch { }

# Reset times may arrive as epoch seconds, epoch ms, or ISO-8601 text
# (which PowerShell 7 may already have turned into a DateTime).
function ConvertTo-Epoch($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [DateTime]) { return ([DateTimeOffset]$v).ToUnixTimeSeconds() }
    if ($v -is [ValueType]) {
        $n = [double]$v
        if ($n -gt 100000000000) { $n = $n / 1000 }
        return [long][Math]::Floor($n)
    }
    try {
        return [DateTimeOffset]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture).ToUnixTimeSeconds()
    } catch { return $null }
}

function Get-Window($w) {
    if ($null -eq $w -or $null -eq $w.used_percentage) { return $null }
    return [ordered]@{ used_pct = $w.used_percentage; resets_at = (ConvertTo-Epoch $w.resets_at) }
}

$snap = $null
if ($in) {
    $model = $in.model.display_name
    if (-not $model) { $model = $in.model.id }
    $cwd = $in.workspace.current_dir
    if (-not $cwd) { $cwd = $in.cwd }
    $snap = [ordered]@{
        captured_at      = $now
        session_id       = $in.session_id
        model            = $model
        cwd              = $cwd
        context_used_pct = $in.context_window.used_percentage
        context_size     = $in.context_window.context_window_size
        session_cost_usd = $in.cost.total_cost_usd
        five_hour        = (Get-Window $in.rate_limits.five_hour)
        seven_day        = (Get-Window $in.rate_limits.seven_day)
    }
    $json = $snap | ConvertTo-Json -Depth 5 -Compress
    $tmp = Join-Path $stateDir ".latest.$PID"
    [IO.File]::WriteAllText($tmp, $json, $utf8)
    Move-Item -Force $tmp (Join-Path $stateDir 'latest.json')
    if ($snap.session_id) {
        [IO.File]::WriteAllText((Join-Path $stateDir "sessions/$($snap.session_id).json"), $json, $utf8)
    }
}

# ---- Render ----
$esc = [char]27
$reset = "$esc[0m"
$sep = [string][char]0x2502      # box-drawing vertical bar
$cycle = [string][char]0x21BB    # clockwise arrow

function Get-Color($pct) {
    if ($null -eq $pct) { return "$esc[2m" }
    if ($pct -ge 90) { return "$esc[31m" }
    if ($pct -ge 75) { return "$esc[33m" }
    return "$esc[2m"
}
function Format-Until($t) {
    if ($null -eq $t) { return '' }
    $d = $t - $now
    if ($d -le 0) { return 'now' }
    $days = [Math]::Floor($d / 86400); $h = [Math]::Floor(($d % 86400) / 3600); $m = [Math]::Floor(($d % 3600) / 60)
    if ($days -gt 0) { return "${days}d${h}h" }
    if ($h -gt 0) { return ('{0}h{1:00}m' -f $h, $m) }
    return "${m}m"
}

$model = '?'
if ($snap -and $snap.model) { $model = $snap.model }
$out = "[$model]"
if ($snap -and $snap.cwd) { $out = (Split-Path -Leaf $snap.cwd) + " $out" }

if ($snap -and $null -ne $snap.context_used_pct) {
    $c = [Math]::Round([double]$snap.context_used_pct)
    $out += " $(Get-Color $c)ctx $c%$reset"
}
foreach ($pair in @(@('5h', 'five_hour'), @('7d', 'seven_day'))) {
    if (-not $snap) { break }
    $w = $snap[$pair[1]]
    if ($w) {
        $p = [Math]::Round([double]$w.used_pct)
        $r = Format-Until $w.resets_at
        if ($r) { $r = " $cycle$r" }
        $out += " $sep $(Get-Color $p)$($pair[0]) $p%$r$reset"
    }
}
[Console]::Out.WriteLine($out)
