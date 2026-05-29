# update.ps1 — git pull + sync-agents.ps1 (Windows). Alvo de Tarefa Agendada.
$ErrorActionPreference = 'Continue'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
Set-Location $AisHome
$env:GIT_TERMINAL_PROMPT = '0'   # nunca bloquear pedindo credencial (sem terminal)
Write-Host "[ai-standards update] $(Get-Date)"
try { git pull --ff-only --quiet; Write-Host '  [ok] git pull' }
catch { Write-Host '  [!] git pull falhou (offline ou conflito)' }
& (Join-Path $AisHome 'bin\sync-agents.ps1')
