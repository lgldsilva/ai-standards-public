# install-schedule.ps1 - schedules update.ps1 (git pull + sync) periodically (Windows / Scheduled Task).
# Runs on Windows PowerShell 5.1 (powershell.exe) and pwsh.
# Usage:  powershell -File bin\install-schedule.ps1 [-IfMissing] [when]
#   when = daily (default) | weekly | hourly | <N>m | <N>h | off
#   -IfMissing  leave an existing schedule alone (mirrors install-schedule.sh --if-missing)
#   daily/weekly time: env AIS_SCHEDULE_HOUR (0-23, default 3)
param([string]$When = 'daily', [switch]$IfMissing)
$ErrorActionPreference = 'Stop'
$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
$TaskName = 'ai-standards-update'
$hour = if ($env:AIS_SCHEDULE_HOUR) { [int]$env:AIS_SCHEDULE_HOUR } else { 3 }

if ($When -eq 'off') {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "schedule '$TaskName' removed."; return
}

if ($IfMissing -and (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
  Write-Host "[ok] update already scheduled (Task '$TaskName') - left as is"; return
}

$at = (Get-Date -Hour $hour -Minute 0 -Second 0)
switch -regex ($When) {
  '^daily$'   { $trigger = New-ScheduledTaskTrigger -Daily -At $at; $desc = "daily at ${hour}h" }
  '^weekly$'  { $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At $at; $desc = "weekly (sun) at ${hour}h" }
  '^hourly$'  { $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 1); $desc = "every hour" }
  '^(\d+)m$'  { $n=[int]$Matches[1]; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes $n); $desc = "every $n min" }
  '^(\d+)h$'  { $n=[int]$Matches[1]; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours $n); $desc = "every ${n}h" }
  '^\d+$'     { $n=[int]$When; $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes $n); $desc = "every $n min" }
  default     { throw "invalid spec: '$When' (use: daily | weekly | hourly | <N>m | <N>h | off)" }
}

# Scheduled Task host: pwsh when installed, else the Windows PowerShell 5.1 that ships with Windows.
if (Get-Command pwsh -ErrorAction SilentlyContinue) {
  $psExe = 'pwsh'
} else {
  $psExe = Join-Path $PSHOME 'powershell.exe'
  if (-not (Test-Path $psExe)) { $psExe = (Get-Command powershell -ErrorAction Stop).Source }
}

$update = Join-Path $AisHome 'bin\update.ps1'
$psArgs = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$update`""
$action = New-ScheduledTaskAction -Execute $psExe -Argument $psArgs
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Force | Out-Null
Write-Host "[ok] scheduled: update.ps1 $desc (Task '$TaskName', host: $psExe)"
