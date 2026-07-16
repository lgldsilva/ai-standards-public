# bootstrap.ps1 — initial ai-standards setup on Windows.
# Idempotent.  Usage:  pwsh bin/bootstrap.ps1
$ErrorActionPreference = 'Stop'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }

Write-Host '== ai-standards bootstrap (Windows) =='
Write-Host "source: $AisHome"

# 1) Global git hooks. Hooks are .sh and run via Git Bash (Git for Windows).
Write-Host '-> setting global git hooks (core.hooksPath)'
git config --global core.hooksPath (Join-Path $AisHome 'git-hooks')
git config --global init.defaultBranch main
Write-Host '   (.sh hooks run via Git Bash, included in Git for Windows)'

# 2) standards.env from example.
$envFile = Join-Path $AisHome 'standards.env'
$envExample = Join-Path $AisHome 'standards.env.example'
if ((-not (Test-Path $envFile)) -and (Test-Path $envExample)) {
  Copy-Item $envExample $envFile
  Write-Host '-> created standards.env (edit with real Sonar/depcheck hosts)'
}

# 3) Propagate instructions.
Write-Host '-> propagating instructions to agents'
& (Join-Path $AisHome 'bin\sync-agents.ps1')

# 4) Schedule periodic pull (unless AIS_NO_SCHEDULE=1).
if ($env:AIS_NO_SCHEDULE -ne '1') {
  $when = if ($env:AIS_SCHEDULE) { $env:AIS_SCHEDULE } else { 'daily' }
  Write-Host "-> scheduling periodic pull ($when)"
  try { & (Join-Path $AisHome 'bin\install-schedule.ps1') $when }
  catch { Write-Host "  (could not schedule: $_)" }
}

Write-Host ''
Write-Host '[ok] bootstrap complete.' -ForegroundColor Green
Write-Host 'Next optional steps:'
Write-Host "  - Edit $envFile with real hosts."
Write-Host '  - Reschedule/stop: pwsh bin\install-schedule.ps1 <min>  |  -Off'
Write-Host '  - Token tools (optional): see ref\20-tokens.md'
