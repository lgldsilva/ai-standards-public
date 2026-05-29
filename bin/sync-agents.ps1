# sync-agents.ps1 — propaga a fonte única (ai-standards) para os agentes no Windows.
# Idempotente. Só toca no que existe.  Uso:  pwsh bin/sync-agents.ps1 [-Check] [-DryRun]
param([switch]$Check, [switch]$DryRun)
$ErrorActionPreference = 'Stop'

$AisHome = if ($env:AI_STANDARDS_HOME) { $env:AI_STANDARDS_HOME } else { Split-Path -Parent $PSScriptRoot }
$AgentsFile = Join-Path $AisHome 'AGENTS.md'
$Begin = "<!-- BEGIN ai-standards (gerado por sync-agents.ps1 — NAO EDITE; fonte: $AisHome) -->"
$End   = "<!-- END ai-standards -->"
$ImportLine = "@$AgentsFile"
$Home_ = $env:USERPROFILE
$script:Drift = $false

function Ok($m)   { Write-Host "  [ok]  $m" -ForegroundColor Green }
function Skip($m) { Write-Host "  [..]  $m" -ForegroundColor DarkGray }
function Chg($m)  { Write-Host "  [~~]  $m" -ForegroundColor Yellow; $script:Drift = $true }

function Build-Blob {
  $sb = [System.Text.StringBuilder]::new()
  [void]$sb.AppendLine((Get-Content -Raw $AgentsFile))
  foreach ($f in (Get-ChildItem (Join-Path $AisHome 'core') -Filter *.md) + (Get-ChildItem (Join-Path $AisHome 'stacks') -Filter *.md)) {
    [void]$sb.AppendLine("`n`n---`n"); [void]$sb.AppendLine((Get-Content -Raw $f.FullName))
  }
  $sb.ToString()
}

function Upsert-Block($file, $content) {
  $block = "$Begin`n$content`n$End"
  if (Test-Path $file) {
    $cur = Get-Content -Raw $file
    if ($cur -match [regex]::Escape($Begin)) {
      # MatchEvaluator (scriptblock) evita interpretação de '$' no texto de substituição.
      $pattern = "(?s)" + [regex]::Escape($Begin) + ".*?" + [regex]::Escape($End)
      $new = [regex]::Replace($cur, $pattern, { param($m) $block })
    } else { $new = $cur.TrimEnd() + "`n`n" + $block + "`n" }
  } else { $new = $block + "`n" }

  if ((Test-Path $file) -and ((Get-Content -Raw $file) -eq $new)) { Ok "$(Split-Path -Leaf $file) ja em dia"; return }
  if ($Check) { Chg "$file precisa de sync"; return }
  if ($DryRun) { Chg "$file (dry-run): atualizaria bloco"; return }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file) | Out-Null
  Set-Content -Path $file -Value $new -NoNewline
  Chg "$file atualizado"
}

function Set-JsonArrayPath($file, $jsonPathSegments, $value) {
  # adiciona $value a um array aninhado (ex.: instructions ou options.context_paths)
  $json = Get-Content -Raw $file | ConvertFrom-Json
  $node = $json
  for ($i=0; $i -lt $jsonPathSegments.Count - 1; $i++) {
    $seg = $jsonPathSegments[$i]
    if (-not $node.PSObject.Properties[$seg]) { $node | Add-Member -NotePropertyName $seg -NotePropertyValue ([pscustomobject]@{}) }
    $node = $node.$seg
  }
  $leaf = $jsonPathSegments[-1]
  $arr = @(); if ($node.PSObject.Properties[$leaf]) { $arr = @($node.$leaf) }
  if ($arr -contains $value) { return $false }
  if (-not $node.PSObject.Properties[$leaf]) { $node | Add-Member -NotePropertyName $leaf -NotePropertyValue @() }
  $node.$leaf = @($arr + $value | Select-Object -Unique)
  if (-not $Check -and -not $DryRun) { ($json | ConvertTo-Json -Depth 50) | Set-Content -Path $file }
  return $true
}

Write-Host "ai-standards sync [Windows]  fonte: $AisHome"

# Claude
if (Test-Path (Join-Path $Home_ '.claude')) { Upsert-Block (Join-Path $Home_ '.claude\CLAUDE.md') $ImportLine } else { Skip 'Claude ausente' }
# Codex
if (Test-Path (Join-Path $Home_ '.codex'))  { Upsert-Block (Join-Path $Home_ '.codex\AGENTS.md') $ImportLine } else { Skip 'Codex ausente' }
# Gemini
if (Test-Path (Join-Path $Home_ '.gemini')) { Upsert-Block (Join-Path $Home_ '.gemini\GEMINI.md') (Build-Blob) } else { Skip 'Gemini ausente' }
# opencode
$oc = Join-Path $Home_ '.config\opencode\opencode.json'
if (Test-Path $oc) {
  try { if (Set-JsonArrayPath $oc @('instructions') $AgentsFile) { Chg 'opencode instructions[] atualizado' } else { Ok 'opencode ja contem a fonte' } }
  catch { Chg "opencode: edite manualmente instructions[] ($_)" }
} else { Skip 'opencode ausente' }
# Crush
$cr = Join-Path $Home_ '.config\crush\crush.json'
if (Test-Path $cr) {
  try { if (Set-JsonArrayPath $cr @('options','context_paths') $AgentsFile) { Chg 'Crush context_paths atualizado' } else { Ok 'Crush ja contem a fonte' } }
  catch { Skip "Crush best-effort ($_)" }
} else { Skip 'Crush ausente' }
# Copilot (best-effort)
if (Test-Path (Join-Path $Home_ '.copilot')) { Upsert-Block (Join-Path $Home_ '.copilot\copilot-instructions.md') (Build-Blob); Skip 'Copilot: arquivo gerado (confirme se o CLI o le)' } else { Skip 'Copilot ausente' }
# Cursor / cagent
if (Test-Path (Join-Path $Home_ '.cursor')) { Skip 'Cursor: manual (.cursor/rules ou User Rules)' }

Write-Host ''
if ($Check -and $script:Drift) { Write-Host 'drift detectado — rode sync-agents.ps1' -ForegroundColor Yellow; exit 1 }
Write-Host 'sync concluido.' -ForegroundColor Green
