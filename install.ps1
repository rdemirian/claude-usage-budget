# Windows installer for usage-budget (PowerShell 5.1+). No jq, Git Bash or
# Node needed.
#
#   .\install.ps1                   Full install: skill, hooks, and status line
#   .\install.ps1 -StatuslineOnly   Status line only
#   .\install.ps1 -Uninstall        Remove everything this script added
#
# Add -Force to replace a status line you already have.
# If scripts are blocked, run:  powershell -ExecutionPolicy Bypass -File .\install.ps1

param(
    [switch]$StatuslineOnly,
    [switch]$Uninstall,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding $false

# Windows PowerShell 5.1 can serialise arrays as {"value":[...],"Count":n},
# which would corrupt settings.json. Dropping this type data prevents it.
Remove-TypeData System.Array -ErrorAction SilentlyContinue

$src = $PSScriptRoot
$claude = Join-Path $HOME '.claude'
$settingsPath = Join-Path $claude 'settings.json'
$skillDir = Join-Path $claude 'skills/usage-budget'
$binDir = Join-Path $claude 'usage-limits/bin'
$statusline = Join-Path $binDir 'statusline.ps1'
$hook = Join-Path $skillDir 'scripts/hook.ps1'

# Forward slashes and quotes: this command works whether Claude Code runs it
# through Git Bash or through PowerShell.
function Get-PsCommand($path) {
    $p = $path -replace '\\', '/'
    return "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$p`""
}
$statuslineCmd = Get-PsCommand $statusline
$hookCmd = Get-PsCommand $hook

function Test-OurHook($entry) {
    foreach ($h in @($entry.hooks)) {
        if ($h.command -and $h.command -like '*usage-budget/scripts/hook.ps1*') { return $true }
    }
    return $false
}

New-Item -ItemType Directory -Force -Path $claude | Out-Null
if (-not (Test-Path $settingsPath)) { [IO.File]::WriteAllText($settingsPath, '{}', $utf8) }
$stamp = Get-Date -Format 'yyyyMMddHHmmss'
Copy-Item $settingsPath "$settingsPath.bak.usage-budget.$stamp"

$text = [IO.File]::ReadAllText($settingsPath)
if (-not $text.Trim()) { $text = '{}' }
$settings = $text | ConvertFrom-Json

function Set-Prop($obj, $name, $value) {
    $obj | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
}
function Remove-OurHooks() {
    if (-not $settings.hooks) { return }
    foreach ($ev in @('UserPromptSubmit', 'PostToolUse')) {
        if ($null -ne $settings.hooks.$ev) {
            $kept = @(@($settings.hooks.$ev) | Where-Object { -not (Test-OurHook $_) })
            if ($kept.Count -gt 0) { Set-Prop $settings.hooks $ev $kept }
            else { $settings.hooks.PSObject.Properties.Remove($ev) }
        }
    }
    if (@($settings.hooks.PSObject.Properties).Count -eq 0) { $settings.PSObject.Properties.Remove('hooks') }
}
function Save-Settings() {
    [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 20), $utf8)
}

if ($Uninstall) {
    if ($settings.statusLine -and $settings.statusLine.command -like '*usage-limits/bin/statusline.ps1*') {
        $settings.PSObject.Properties.Remove('statusLine')
    }
    Remove-OurHooks
    Save-Settings
    Remove-Item -Recurse -Force $skillDir, $binDir -ErrorAction SilentlyContinue
    Write-Host "Removed usage-budget. Snapshots in $claude\usage-limits were kept; delete that folder if you want them gone."
    exit 0
}

# Status line (both modes)
New-Item -ItemType Directory -Force -Path $binDir | Out-Null
Copy-Item -Force (Join-Path $src 'skills/usage-budget/scripts/statusline.ps1') $statusline
$existing = $null
if ($settings.statusLine) { $existing = $settings.statusLine.command }
if ($existing -and $existing -ne $statuslineCmd -and -not $Force) {
    Write-Host "You already have a status line: $existing"
    Write-Host 'Left it alone. Usage data is only collected by the usage-budget status line,'
    Write-Host 'so re-run with -Force to replace yours (your settings were backed up).'
}
else {
    Set-Prop $settings 'statusLine' ([pscustomobject]@{ type = 'command'; command = $statuslineCmd; padding = 0 })
    Write-Host 'Status line installed.'
}

if (-not $StatuslineOnly) {
    if (Test-Path $skillDir) { Remove-Item -Recurse -Force $skillDir }
    New-Item -ItemType Directory -Force -Path $skillDir | Out-Null
    Copy-Item -Recurse -Force (Join-Path $src 'skills/usage-budget/*') $skillDir

    Remove-OurHooks
    if (-not $settings.hooks) { Set-Prop $settings 'hooks' ([pscustomobject]@{}) }
    $entries = @{
        UserPromptSubmit = [pscustomobject]@{ hooks = @([pscustomobject]@{ type = 'command'; command = $hookCmd; timeout = 10 }) }
        PostToolUse      = [pscustomobject]@{ matcher = '*'; hooks = @([pscustomobject]@{ type = 'command'; command = $hookCmd; timeout = 10 }) }
    }
    foreach ($ev in @('UserPromptSubmit', 'PostToolUse')) {
        $list = @()
        if ($null -ne $settings.hooks.$ev) { $list = @($settings.hooks.$ev) }
        Set-Prop $settings.hooks $ev (@($list) + $entries[$ev])
    }
    Write-Host 'Skill and hooks installed.'
}

Save-Settings
Write-Host "Done. Start a new Claude Code session and send a message: the status line fills in after Claude's first reply."
