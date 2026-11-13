# toml.ps1 - line-oriented TOML edits for sync-agents.ps1 (Grok, Kimi, Codex status lines).
# Dot-sourced. Edits only the managed table/key and keeps every other line (and the EOL style).
# Keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

function Get-TomlLines($text) {
  $l = @($text -split "`r?`n")
  if ($l.Count -eq 1 -and $l[0] -eq "") { $l = @() }
  elseif ($l.Count -gt 1 -and $l[-1] -eq "") { $l = @($l[0..($l.Count - 2)]) }
  , $l
}
function Get-Eol($text) { if ($text.Contains("`r`n")) { "`r`n" } else { "`n" } }
function Esc-TomlString($s) { ($s -replace '\\', '\\') -replace '"', '\"' }

# Lines of [TABLE] (header included), up to the next line starting with '['.
function Get-TomlTable($lines, $table) {
  $out = @(); $in = $false
  foreach ($l in $lines) {
    if ($l -ceq "[$table]") { $in = $true; $out += $l; continue }
    if ($in -and $l -match '^\[') { $in = $false }
    if ($in) { $out += $l }
  }
  , $out
}
function Remove-TomlTable($lines, $table) {
  $out = @(); $in = $false
  foreach ($l in $lines) {
    if ($l -ceq "[$table]") { $in = $true; continue }
    if ($in -and $l -match '^\[') { $in = $false }
    if (-not $in) { $out += $l }
  }
  , $out
}

# Managed status-line table (Grok [ui.status_line], Kimi [status_line]). A custom foreign
# command is never clobbered; rewriting replaces the whole table, which is ours once wired.
function Wire-TomlStatusline($file, $table, $label, $bodyLines) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  $text = Read-Text $file
  $lines = Get-TomlLines $text
  $cur = @((Get-TomlTable $lines $table) | Where-Object { $_ -notmatch '^\s*(#|$)' })
  $want = @("[$table]") + @($bodyLines)
  if (($cur -join "`n") -ceq ($want -join "`n")) { Ok "${label}: statusline already wired"; return }
  $curCmd = ''
  foreach ($l in $cur) { if ($l -match '^command\s*=\s*"(.*)"\s*$') { $curCmd = $Matches[1]; break } }
  if ($curCmd -and $curCmd -notlike '*statusline-command.sh*') { Skip "${label}: custom status line - not touching ($curCmd)"; return }
  if ($Check) { Chg "${label}: would wire [$table]"; return }
  if ($DryRun) { Chg "$label (dry-run): would write [$table] in $file"; return }
  $eol = Get-Eol $text
  $kept = ((Remove-TomlTable $lines $table) -join $eol).TrimEnd()
  Copy-Item -Force $file "$file.ais-bak"
  Write-Text $file ($kept + $eol + $eol + ($want -join $eol) + $eol)
  Chg "${label}: [$table] wired"
}

# ---- Codex native [tui] status_line ----------------------------------------
$CodexSlDesired = 'status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size", "five-hour-limit", "weekly-limit"]'
$CodexSlLegacy  = 'status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size"]'
$TuiHeader = '^\s*\[\s*(tui|"tui"|''tui'')\s*\]\s*(#.*)?$'
$SlKey = '^\s*(status_line|"status_line"|''status_line'')\s*='

# True when tomllib (Python 3.11+) rejects the file; no python or no tomllib counts as valid.
function Test-TomlInvalid($file) {
  if (-not $Python) { return $false }
  $code = "import sys`ntry:`n import tomllib`nexcept ImportError:`n sys.exit(0)`nimport pathlib`ntomllib.loads(pathlib.Path(sys.argv[1]).read_text(encoding='utf-8'))"
  (Run-Native $Python @('-c', $code, $file)).Code -ne 0
}

# Brackets of one line outside quotes/comments, added to $depth.
function Get-TomlDepth($line, $depth) {
  $quote = ''; $esc = $false
  foreach ($ch in $line.ToCharArray()) {
    if ($esc) { $esc = $false; continue }
    if ($quote -eq '"') { if ($ch -eq '\') { $esc = $true } elseif ($ch -eq '"') { $quote = '' }; continue }
    if ($quote -eq "'") { if ($ch -eq "'") { $quote = '' }; continue }
    if ($ch -eq '#') { break }
    if ($ch -eq '"' -or $ch -eq "'") { $quote = $ch; continue }
    if ($ch -eq '[') { $depth++ } elseif ($ch -eq ']') { $depth-- }
  }
  $depth
}

# Forms the line editor cannot handle safely; returns the reason or $null.
function Get-TomlManualReason($lines) {
  $depth = 0
  foreach ($l in $lines) {
    if ($l.Contains('"""') -or $l.Contains("'''")) { return 'multiline string' }
    if ($l -match '^\s*\[\[') { return 'array of tables' }
    if ($l -match '^\s*\[') {
      $h = ($l -replace '^\s*\[', '') -replace '\].*$', ''
      if ($h.Contains('\')) { return 'escaped table key' }
    }
    if ($l -match '^\s*["'']' -and $l.Contains('\') -and $l.Contains('=')) { return 'escaped quoted key' }
    $depth = Get-TomlDepth $l $depth
    if ($depth -ne 0) { return 'multiline array or invalid bracket structure' }
  }
  $null
}

# A root-level inline/dotted `tui` cannot be reopened as [tui].
function Test-TomlRootTui($lines) {
  foreach ($l in $lines) {
    if ($l -match '^\s*#') { continue }
    if ($l -match '^\s*\[') { return $false }
    if ($l -match '^\s*(tui|"tui"|''tui'')\s*(\.|=)') { return $true }
  }
  $false
}

function Get-CodexStatusLine($lines) {
  $in = $false
  foreach ($l in $lines) {
    if ($l -match $TuiHeader) { $in = $true; continue }
    if ($l -match '^\s*\[') { $in = $false }
    if ($in -and $l -match $SlKey) { return ($l -replace '^\s*', '') }
  }
  ''
}

function Edit-CodexStatusLines($lines, $mode) {
  $out = @(); $seen = $false; $in = $false
  foreach ($l in $lines) {
    if ($l -match $TuiHeader) { $seen = $true; $in = $true; $out += $l; continue }
    if ($l -match '^\s*\[' -and $in) { if ($mode -eq 'insert') { $out += $CodexSlDesired }; $in = $false }
    if ($in -and $mode -eq 'migrate' -and $l -match $SlKey) { $out += $CodexSlDesired; continue }
    $out += $l
  }
  if ($in -and $mode -eq 'insert') { $out += $CodexSlDesired }
  elseif (-not $seen) { $out += ''; $out += '[tui]'; $out += $CodexSlDesired }
  , $out
}

function Test-CodexTomlTouchable($file, $lines, $label) {
  if (Test-TomlInvalid $file) { Skip "${label}: invalid TOML - not touching"; return $false }
  if (Get-TomlManualReason $lines) { Skip "${label}: complex TOML form requires manual status_line wiring"; return $false }
  if (Test-TomlRootTui $lines) { Skip "${label}: root-level tui setting uses inline/dotted TOML - not touching"; return $false }
  $true
}

# Writes the managed list when absent, migrates exactly the previous managed default, and never
# touches any other user list.
function Wire-CodexNativeStatusline($file, $label) {
  if (-not (Test-Path -LiteralPath (Split-Path -Parent $file))) { return }
  if (-not (Test-Path -LiteralPath $file)) {
    if ($Check) { Chg "${label}: would create native statusline config"; return }
    if ($DryRun) { Chg "$label (dry-run): would create $file with native tui.status_line"; return }
    Write-Text $file "[tui]`n$CodexSlDesired`n"
    Chg "${label}: native tui.status_line created"; return
  }
  $text = Read-Text $file
  $lines = Get-TomlLines $text
  if (-not (Test-CodexTomlTouchable $file $lines $label)) { return }
  $cur = Get-CodexStatusLine $lines
  $action = switch -CaseSensitive ($cur) { $CodexSlDesired { 'ok' } '' { 'insert' } $CodexSlLegacy { 'migrate' } default { 'custom' } }
  if ($action -eq 'ok') { Ok "${label}: native status_line already wired"; return }
  if ($action -eq 'custom') { Skip "${label}: custom tui.status_line - not touching"; return }
  if ($Check) { Chg "${label}: would $action native tui.status_line"; return }
  if ($DryRun) { Chg "$label (dry-run): would $action native tui.status_line"; return }
  $eol = Get-Eol $text
  $new = ((Edit-CodexStatusLines $lines $action) -join $eol) + $eol
  $tmp = "$file.ais-tmp"
  Write-Text $tmp $new
  $bad = Test-TomlInvalid $tmp
  Remove-Item -Force $tmp
  if ($bad) { Skip "${label}: generated TOML failed validation - not touching"; return }
  Write-Text $file $new
  $msg = if ($action -eq 'migrate') { 'migrated to the usage-limit list' } else { 'wired' }
  Chg "${label}: native tui.status_line $msg"
}
