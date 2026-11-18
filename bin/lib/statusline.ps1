# statusline.ps1 - statusline wiring for every harness sync-agents.sh wires, for sync-agents.ps1.
# Dot-sourced. Every command that runs a .sh names Git Bash by ABSOLUTE path: a bare `bash` on
# Windows is C:\Windows\System32\bash.exe (the WSL launcher). The quoted form `"bash.exe" "script"`
# runs under cmd.exe and sh; the harness docs do not say which shell each CLI uses on Windows.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

function New-ShellCmd($bash, $script) { '"' + (Fwd $bash) + '" "' + (Fwd $script) + '"' }

# Applies a jq filter, or $psMutate on the parsed object when jq is missing.
function Edit-Json($file, $filter, $psMutate) {
  if ($Jq) { Apply-JqFilter $file $filter @{}; return }
  $j = Read-JsonFile $file
  & $psMutate $j
  Write-Text $file (($j | ConvertTo-Json -Depth 100) + "`n")
}

function Get-JsonOrNull($file, $label) {
  try { Read-JsonFile $file } catch { Chg "${label}: settings.json invalid - left unchanged"; $null }
}
function Test-Obj($v) { $v -is [pscustomobject] }

# Gemini has a native footer, not an external command: drop only our legacy command wiring.
function Remove-LegacyJsonStatusline($file, $label) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  $j = Get-JsonOrNull $file $label; if ($null -eq $j) { return }
  $c = ''; if ((Test-Obj $j.statusLine) -and $j.statusLine.PSObject.Properties['command']) { $c = [string]$j.statusLine.command }
  if ($c -notlike '*statusline-command.sh*') { return }
  if ($Check) { Chg "${label}: would remove legacy custom statusLine"; return }
  if ($DryRun) { Chg "$label (dry-run): would remove legacy custom statusLine"; return }
  Edit-Json $file 'del(.statusLine)' { param($o) $o.PSObject.Properties.Remove('statusLine') }
  Chg "${label}: removed legacy custom statusLine"
}

# ui.footer.hideContextPercentage=false unless the user already chose a value.
function Wire-GeminiNativeFooter($file, $label) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  $j = Get-JsonOrNull $file $label; if ($null -eq $j) { return }
  if ($j.ui.footer.hideContextPercentage -is [bool]) { Ok "${label}: native context percentage preference already set"; return }
  if ($Check) { Chg "${label}: would enable native context percentage"; return }
  if ($DryRun) { Chg "$label (dry-run): would set .ui.footer.hideContextPercentage=false"; return }
  Edit-Json $file '.ui.footer.hideContextPercentage = false' {
    param($o)
    Ensure-Prop $o 'ui' ([pscustomobject]@{}); Ensure-Prop $o.ui 'footer' ([pscustomobject]@{})
    Ensure-Prop $o.ui.footer 'hideContextPercentage' $false; $o.ui.footer.hideContextPercentage = $false
  }
  Chg "${label}: native context percentage enabled"
}

# Copilot footer.showQuota=true only when the key is absent/null; an explicit value is the user's.
function Wire-CopilotFooterQuota($file, $label) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  $j = Get-JsonOrNull $file $label; if ($null -eq $j) { return }
  $f = if ($j.PSObject.Properties['footer']) { $j.footer } else { $null }
  if ($null -ne $f -and -not (Test-Obj $f)) { Skip "${label}: footer is not an object - not touching"; return }
  if ($null -ne $f -and $null -ne $f.showQuota) { Ok "${label}: footer.showQuota set by user - preserved"; return }
  if ($Check) { Chg "${label}: would enable footer.showQuota"; return }
  if ($DryRun) { Chg "$label (dry-run): would set .footer.showQuota=true"; return }
  Edit-Json $file '.footer = ((.footer // {}) | .showQuota = true)' {
    param($o)
    Ensure-Prop $o 'footer' ([pscustomobject]@{}); Ensure-Prop $o.footer 'showQuota' $true; $o.footer.showQuota = $true
  }
  Chg "${label}: footer.showQuota enabled"
}

# Deploys the shared renderer into a harness dir and wires its command in JSON or TOML.
function Wire-CommandHarness($kind, $name, $dir, $cfg, $gitBash) {
  $sh = Join-Path $dir 'statusline-command.sh'
  Deploy-Script $script:SlPremium $sh "$name/statusline"
  $cmd = New-ShellCmd $gitBash $sh
  if ($kind -eq 'json') { Wire-JsonStatusline $cfg $cmd "$name/statusline"; return }
  $body = if ($kind -eq 'grok') { @('type = "command"', ('command = "' + (Esc-TomlString $cmd) + '"')) } else { @('command = "' + (Esc-TomlString $cmd) + '"') }
  $table = if ($kind -eq 'grok') { 'ui.status_line' } else { 'status_line' }
  Wire-TomlStatusline $cfg $table "$name/statusline" $body
}

function Sync-CommandStatuslines($gitBash) {
  $h = $Home_
  $claude = Join-Path $h '.claude'
  Wire-CommandHarness 'json' 'claude' $claude (Join-Path $claude 'settings.json') $gitBash
  Wire-CacheRefresh (Join-Path $claude 'settings.json') 'claude/statusline'
  $ag = Join-Path $h '.gemini\antigravity-cli'
  Wire-CommandHarness 'json' 'antigravity' $ag (Join-Path $ag 'settings.json') $gitBash
  $cp = Join-Path $h '.copilot'
  Wire-CommandHarness 'json' 'copilot' $cp (Join-Path $cp 'settings.json') $gitBash
  $gk = Join-Path $h '.grok'
  Wire-CommandHarness 'grok' 'grok' $gk (Join-Path $gk 'config.toml') $gitBash
  $km = Join-Path $h '.kimi-code'
  Wire-CommandHarness 'kimi' 'kimi' $km (Join-Path $km 'tui.toml') $gitBash
}

function Sync-Statuslines {
  $script:SlPremium = Join-Path $AisHome 'statusline\statusline-command.sh'
  $slCursor = Join-Path $AisHome 'statusline\statusline-cursor.sh'
  $gitBash = Find-GitBash
  $gem = Join-Path $Home_ '.gemini\settings.json'
  if (-not (Test-Path $script:SlPremium)) { Skip 'statusline/statusline-command.sh missing from source' }
  elseif (-not $gitBash) { Skip 'statusline: Git Bash not found - claude/antigravity/copilot/grok/kimi not wired' }
  else { Sync-CommandStatuslines $gitBash }
  Remove-LegacyJsonStatusline $gem 'gemini/statusline'
  Wire-GeminiNativeFooter $gem 'gemini/statusline'
  Wire-CodexNativeStatusline (Join-Path $Home_ '.codex\config.toml') 'codex/statusline'
  Wire-CopilotFooterQuota (Join-Path $Home_ '.copilot\settings.json') 'copilot/quota'
  # Cursor: its status line is configured in the CLI's own UI; only the script is deployed.
  if (Test-Path $slCursor) { Deploy-Script $slCursor (Join-Path $Home_ '.cursor\statusline.sh') 'cursor/statusline' }
}
