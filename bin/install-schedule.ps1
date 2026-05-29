# install-schedule.ps1 — agenda update.ps1 (git pull + sync) periodicamente (Windows).
# Idempotente.  Uso:  pwsh bin/install-schedule.ps1 [intervaloMin]   |   ... -Off
param([int]$IntervalMin = 30, [switch]$Off)
$ErrorActionPreference = 'Stop'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
$TaskName = 'ai-standards-update'

if ($Off) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "agendamento '$TaskName' removido."
  return
}

$update = Join-Path $AisHome 'bin\update.ps1'
$action  = New-ScheduledTaskAction -Execute 'pwsh' -Argument "-NoProfile -File `"$update`""
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) `
            -RepetitionInterval (New-TimeSpan -Minutes $IntervalMin)
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Force | Out-Null
Write-Host "[ok] agendado: update.ps1 a cada $IntervalMin min (Tarefa '$TaskName')"
