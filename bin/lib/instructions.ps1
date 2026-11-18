# instructions.ps1 - instruction files and opencode plugin links for sync-agents.ps1.
# Dot-sourced: uses the caller's Ok/Skip/Chg, $Check, $DryRun, $AgentsFile, $Home_ helpers.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

# ---- AGENTS.md as a file the harness reads verbatim ------------------------
# grok and kimi do not expand `@` imports, so the .sh symlinks them to AGENTS.md. File symlinks
# need admin/Developer Mode here: use a hard link (same volume, no admin), else a generated copy.
$CopyMarker = '<!-- ai-standards: generated copy of '

function Get-InstructionCopy($src) {
  $body = ((Read-Text $src) -replace "`r`n", "`n")
  "$CopyMarker$src (sync-agents.ps1) - DO NOT EDIT; edit the source -->`n$body"
}

function Can-HardLink($src, $dest) {
  if ($env:AIS_SYNC_NO_HARDLINK) { return $false }
  [IO.Path]::GetPathRoot((Norm $src)) -eq [IO.Path]::GetPathRoot((Norm $dest))
}

# Backs a foreign file up to .ais-bak/<name>.<ts>, keeping only the newest backup per name.
function Backup-Foreign($dest, $label) {
  $bakDir = Join-Path (Split-Path -Parent $dest) '.ais-bak'
  $leaf = Split-Path -Leaf $dest
  New-Item -ItemType Directory -Force -Path $bakDir | Out-Null
  Get-ChildItem -LiteralPath $bakDir -Force -Filter "$leaf.*" -ErrorAction SilentlyContinue | Remove-Item -Force
  $bak = Join-Path $bakDir ("{0}.{1}" -f $leaf, (Get-Date -Format 'yyyyMMddHHmmss'))
  Move-Item -LiteralPath $dest -Destination $bak
  Chg "${label}: backed up previous -> $bak"
}

function Install-InstructionFile($src, $dest, $label) {
  if (Test-Path -LiteralPath $dest) { [IO.File]::Delete($dest) }
  if (Can-HardLink $src $dest) {
    try {
      New-Item -ItemType HardLink -Path $dest -Target $src | Out-Null
      if (Same-Bytes $src $dest) { Chg "$label -> hard link to $src"; return }
    } catch { }
    if (Test-Path -LiteralPath $dest) { [IO.File]::Delete($dest) }
  }
  Write-Text $dest (Get-InstructionCopy $src)
  Chg "$label -> generated copy of $src (no hard link possible)"
}

function Ensure-InstructionFile($src, $dest, $label) {
  if (-not (Test-Path -LiteralPath $src)) { Chg "${label}: source not present ($src)"; return }
  $e = Get-Entry $dest
  $isFile = ($null -ne $e) -and (-not (Is-Link $e))
  if ($isFile -and (Same-Bytes $src $dest)) { Ok "$label up to date (hard link)"; return }
  $copy = Get-InstructionCopy $src
  if ($isFile -and -not (Can-HardLink $src $dest) -and ((Read-Text $dest) -ceq $copy)) { Ok "$label up to date (copy)"; return }
  if ($Check) { Chg "$label needs hard link/copy -> $src"; return }
  if ($DryRun) { Chg "$label (dry-run): would link/copy $src -> $dest"; return }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
  $ours = $isFile -and (Read-Text $dest).StartsWith($CopyMarker)
  if ($isFile -and -not $ours) { Backup-Foreign $dest $label }
  Install-InstructionFile $src $dest $label
}

function Remove-LegacyLink($file, $label) {
  if (-not (Is-Link (Get-Entry $file))) { return }
  if ($Check) { Chg "$label is a legacy symlink (needs real file)"; return }
  if ($DryRun) { Chg "$label (dry-run): would replace symlink"; return }
  [IO.File]::Delete($file)
  Chg "removed legacy $label symlink -> real file next"
}

function Sync-InstructionFiles {
  $h = $Home_
  if (Test-Path (Join-Path $h '.grok')) { Ensure-InstructionFile $AgentsFile (Join-Path $h '.grok\AGENTS.md') 'grok/AGENTS.md' } else { Skip 'Grok not present' }
  $zc = Join-Path $h '.zcode'
  if (Test-Path $zc) {
    $zf = Join-Path $zc 'AGENTS.md'
    Remove-LegacyLink $zf 'zcode/AGENTS.md'
    Upsert-Block $zf ("Read ``$AgentsFile`` in full before starting any work.`n`nIt is the canonical ai-standards entry point and links to the applicable`ncore rules, stack appendices, references, and agent skills.")
  } else { Skip 'ZCode not present' }
  if (Test-Path (Join-Path $h '.kimi-code')) { Ensure-InstructionFile $AgentsFile (Join-Path $h '.kimi-code\AGENTS.md') 'kimi-code/AGENTS.md' } else { Skip 'Kimi CLI (~/.kimi-code) not present' }
  if (Test-Path (Join-Path $h '.kimi')) { Ensure-InstructionFile $AgentsFile (Join-Path $h '.kimi\AGENTS.md') 'kimi-legacy/AGENTS.md' } else { Skip 'Kimi legacy (~/.kimi) not present' }
}

# ---- opencode plugins ------------------------------------------------------
# The opencode-config repo lives in ~/.config/opencode and does not ignore these links; git
# follows a junction as a directory, so exclude them locally (.git/info/exclude, never versioned).
function Ensure-GitExclude($repoDir, $patterns, $label) {
  $gitDir = Join-Path $repoDir '.git'
  if (-not [IO.Directory]::Exists($gitDir)) { return }
  $ex = Join-Path $gitDir 'info\exclude'
  $have = @(); if (Test-Path -LiteralPath $ex) { $have = @((Read-Text $ex) -split "`r?`n") }
  $missing = @($patterns | Where-Object { $have -notcontains $_ })
  if ($missing.Count -eq 0) { Ok "$label git exclude up to date"; return }
  if ($Check) { Chg "$label git exclude needs: $($missing -join ', ')"; return }
  if ($DryRun) { Chg "$label (dry-run): would add to .git/info/exclude: $($missing -join ', ')"; return }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ex) | Out-Null
  $cur = ''; if (Test-Path -LiteralPath $ex) { $cur = Read-Text $ex }
  if ($cur -and -not $cur.EndsWith("`n")) { $cur += "`n" }
  Write-Text $ex ($cur + (($missing -join "`n") + "`n"))
  Chg "$label git exclude: $($missing -join ', ')"
}

# Why the guard plugin cannot work here, or $null. git checks the repo's one symlink
# (guard-bridge.ts) out as a text stub when core.symlinks=false, and the bridge spawns `python3`.
function Get-GuardPluginProblem($dir) {
  $bridge = Join-Path $dir 'guard-bridge.ts'
  if (-not (Test-Path -LiteralPath $bridge)) { return 'guard-bridge.ts missing' }
  if (((Get-Item -LiteralPath $bridge).Length -lt 256) -and ((Read-Text $bridge) -match '^\s*\.\.?[/\\]')) {
    return 'guard-bridge.ts is a git symlink stub (core.symlinks=false); enable Developer Mode + core.symlinks=true and re-checkout'
  }
  $py = Get-Command python3 -ErrorAction SilentlyContinue
  if (-not $py -or $py.Source -match 'WindowsApps') { return 'no real python3 on PATH (the bridge spawns python3)' }
  $null
}

function Sync-OpencodePlugins {
  $oc = Join-Path $Home_ '.config\opencode'
  if (-not (Test-Path $oc)) { return }
  $plugins = Join-Path $oc 'plugins'
  $managed = @()
  $guardSrc = Join-Path $AisHome 'agent-hooks\opencode-guard'
  if (Test-Path $guardSrc) {
    $why = Get-GuardPluginProblem $guardSrc
    if ($why) { Skip "opencode/guard-hook: not linked - $why" }
    else { Ensure-Junction $guardSrc (Join-Path $plugins 'ai-standards-guard') 'opencode/guard-hook'; $managed += 'plugins/ai-standards-guard' }
  }
  # cli.json marks an OpenCode v2 install; V1 (tui.json only) must not get the v2 plugin.
  $slSrc = Join-Path $AisHome 'statusline\opencode'
  if ((Test-Path (Join-Path $oc 'cli.json')) -and (Test-Path $slSrc)) {
    Ensure-Junction $slSrc (Join-Path $plugins 'ai-standards-statusline') 'opencode/statusline v2'
    $managed += 'plugins/ai-standards-statusline'
  }
  if ($managed.Count -gt 0) { Ensure-GitExclude $oc $managed 'opencode' }
}
