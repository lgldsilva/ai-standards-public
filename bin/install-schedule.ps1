# install-schedule.ps1 — agenda update.ps1 (git pull + sync) periodicamente (Windows / Scheduled Task).
# Uso:  pwsh bin/install-schedule.ps1 [quando]
#   quando = daily (default) | weekly | hourly | <N>m | <N>h | off
#   Hora de daily/weekly: env AIS_SCHEDULE_HOUR (0-23, default 3)
param([string]$When = 'daily')
$ErrorActionPreference = 'Stop'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
$TaskName = 'ai-standards-update'
$hour = if ($env:AIS_SCHEDULE_HOUR) { [int]$env:AIS_SCHEDULE_HOUR } else { 3 }

if ($When -eq 'off') {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "agendamento '$TaskName' removido."; return
}

$at = (Get-Date -Hour $hour -Minute 0 -Second 0)
switch -regex ($When) {
  '^daily$'   { $trigger = New-ScheduledTaskTrigger -Daily -At $at; $desc = "diariamente as ${hour}h" }
  '^weekly$'  { $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At $at; $desc = "semanalmente (dom) as ${hour}h" }
  '^hourly$'  { $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 1); $desc = "a cada hora" }
  '^(\d+)m$'  { $n=[int]$Matches[1]; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes $n); $desc = "a cada $n min" }
  '^(\d+)h$'  { $n=[int]$Matches[1]; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours $n); $desc = "a cada ${n}h" }
  '^\d+$'     { $n=[int]$When; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes $n); $desc = "a cada $n min" }
  default     { throw "spec invalida: '$When' (use: daily | weekly | hourly | <N>m | <N>h | off)" }
}

$update = Join-Path $AisHome 'bin\update.ps1'
$action = New-ScheduledTaskAction -Execute 'pwsh' -Argument "-NoProfile -File `"$update`""
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Force | Out-Null
Write-Host "[ok] agendado: update.ps1 $desc (Tarefa '$TaskName')"
