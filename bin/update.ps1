# update.ps1 — git pull + sync-agents.ps1 (Windows). Scheduled Task target.
$ErrorActionPreference = 'Continue'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
Set-Location $AisHome
$env:GIT_TERMINAL_PROMPT = '0'   # never block asking for credentials (headless)
Write-Host "[ai-standards update] $(Get-Date)"
try { git pull --ff-only --quiet; Write-Host '  [ok] git pull' }
catch { Write-Host '  [!] git pull failed (offline or conflict)' }
& (Join-Path $AisHome 'bin\sync-agents.ps1')
