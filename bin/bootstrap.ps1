# bootstrap.ps1 — instalacao inicial do ai-standards no Windows.
# Idempotente.  Uso:  pwsh bin/bootstrap.ps1
$ErrorActionPreference = 'Stop'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }

Write-Host '== ai-standards bootstrap (Windows) =='
Write-Host "fonte: $AisHome"

# 1) Hooks git globais. Os hooks sao .sh e rodam via Git Bash (Git for Windows).
Write-Host '-> configurando git hooks globais (core.hooksPath)'
git config --global core.hooksPath (Join-Path $AisHome 'git-hooks')
git config --global init.defaultBranch main
Write-Host '   (hooks .sh executam via Git Bash, incluso no Git for Windows)'

# 2) standards.env a partir do exemplo.
$envFile = Join-Path $AisHome 'standards.env'
$envExample = Join-Path $AisHome 'standards.env.example'
if ((-not (Test-Path $envFile)) -and (Test-Path $envExample)) {
  Copy-Item $envExample $envFile
  Write-Host '-> criado standards.env (edite com os hosts reais de Sonar/depcheck)'
}

# 3) Propaga instrucoes.
Write-Host '-> propagando instrucoes para os agentes'
& (Join-Path $AisHome 'bin\sync-agents.ps1')

# 4) Agendamento do pull periodico (a menos que AIS_NO_SCHEDULE=1).
if ($env:AIS_NO_SCHEDULE -ne '1') {
  $min = if ($env:AIS_SCHEDULE_MIN) { [int]$env:AIS_SCHEDULE_MIN } else { 30 }
  Write-Host "-> agendando pull periodico (update.ps1 a cada $min min)"
  try { & (Join-Path $AisHome 'bin\install-schedule.ps1') $min }
  catch { Write-Host "  (nao foi possivel agendar: $_)" }
}

Write-Host ''
Write-Host '[ok] bootstrap concluido.' -ForegroundColor Green
Write-Host 'Proximos passos opcionais:'
Write-Host "  - Edite $envFile com os hosts reais."
Write-Host '  - Reagendar/parar: pwsh bin\install-schedule.ps1 <min>  |  -Off'
Write-Host '  - Ferramentas de tokens (opcionais): veja core\20-tokens.md'
