# update.ps1 - git pull + sync-agents.ps1 (Windows). Scheduled Task target.
# Runs on Windows PowerShell 5.1 (powershell.exe) and pwsh.
$ErrorActionPreference = 'Continue'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
Set-Location $AisHome
$env:GIT_TERMINAL_PROMPT = '0'   # never block asking for credentials (headless)
$failed = $false
Write-Host "[ai-standards update] $(Get-Date)"
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Write-Host '  [!] git not found - nothing to pull'; $failed = $true
} elseif (-not (Test-Path (Join-Path $AisHome '.git'))) {
  Write-Host "  [!] $AisHome is not a git clone - nothing to pull"; $failed = $true
} else {
  # Native commands do not throw: check $LASTEXITCODE, not try/catch.
  git -c pull.rebase=false pull --ff-only --quiet
  if ($LASTEXITCODE -eq 0) {
    Write-Host '  [ok] git pull'
  } else {
    Write-Host "  [!] git pull failed (exit ${LASTEXITCODE}: offline or conflict)"; $failed = $true
  }
}
& (Join-Path $AisHome 'bin\sync-agents.ps1')
if ($failed) { exit 1 }
exit 0
