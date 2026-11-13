# test-sync-windows.ps1 - validates bin/sync-agents.ps1 against a throwaway home + source copy.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-sync-windows.ps1
# Never touches the real home: USERPROFILE and AI_STANDARDS_HOME point into a temp dir.
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $Root 'bin\sync-agents.ps1'
$Tmp = Join-Path ([IO.Path]::GetTempPath()) ("ais-sync-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Src = Join-Path $Tmp 'src'
$FakeHome = Join-Path $Tmp 'home'
$script:Fail = 0

function Pass($m) { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Bad($m)  { Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:Fail = 1 }
function Assert($cond, $m) { if ($cond) { Pass $m } else { Bad $m } }

# Source copy (so pruning can be tested by deleting a skill).
New-Item -ItemType Directory -Force -Path $Src, $FakeHome | Out-Null
foreach ($d in 'skills', 'agents', 'scripts', 'statusline', 'agent-hooks') { Copy-Item -Recurse -Force (Join-Path $Root $d) (Join-Path $Src $d) }
Copy-Item (Join-Path $Root 'AGENTS.md') $Src

# Fake home: Claude (with foreign settings + a foreign hook), Codex, Gemini, .agents, Copilot, and a third-party skill.
foreach ($d in '.claude', '.codex', '.gemini', '.agents', '.copilot') { New-Item -ItemType Directory -Force -Path (Join-Path $FakeHome $d) | Out-Null }
$settings = Join-Path $FakeHome '.claude\settings.json'
[IO.File]::WriteAllText($settings, '{"theme":"dark","env":{"FOO":"b\u00e1r"},"permissions":{"allow":["Bash(ls:*)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo foreign","timeout":5}]}],"Stop":[{"hooks":[{"type":"command","command":"echo stop"}]}]}}', (New-Object Text.UTF8Encoding $false))
$third = Join-Path $FakeHome '.claude\skills\synced'
New-Item -ItemType Directory -Force -Path $third | Out-Null
Set-Content -Path (Join-Path $third 'SKILL.md') -Value 'third party'

function Invoke-Sync([string[]]$extra) {
  $cmd = "`$env:USERPROFILE='$FakeHome'; `$env:AI_STANDARDS_HOME='$Src'; & '$Script' $($extra -join ' '); exit `$LASTEXITCODE"
  $out = & powershell -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String
  @{ Out = $out; Code = $LASTEXITCODE }
}

try {
  Write-Host 'first run applies'
  $r = Invoke-Sync @()
  Assert ($r.Code -eq 0) 'exit 0'
  Assert ($r.Out -match 'skill:council -> claude') 'skills linked into claude'
  $skillCount = @(Get-ChildItem (Join-Path $Src 'skills') -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'SKILL.md') }).Count
  $linked = @(Get-ChildItem (Join-Path $FakeHome '.claude\skills') -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
  Assert ($linked.Count -eq $skillCount) "all $skillCount skills are junctions in ~/.claude/skills"
  Assert (Test-Path (Join-Path $FakeHome '.claude\skills\council\SKILL.md')) 'junction resolves to SKILL.md'
  Assert (Test-Path (Join-Path $FakeHome '.agents\skills\council\SKILL.md')) 'skills in ~/.agents/skills'
  Assert (Test-Path (Join-Path $FakeHome '.codex\skills\council\SKILL.md')) 'skills in ~/.codex/skills'
  Assert (Test-Path (Join-Path $FakeHome '.copilot\skills\council\SKILL.md')) 'skills in ~/.copilot/skills'
  Assert (Test-Path (Join-Path $third 'SKILL.md')) 'third-party skill untouched'
  Assert (-not (Test-Path (Join-Path $FakeHome '.gemini\skills'))) 'no skills dir invented for gemini'
  Assert (Test-Path (Join-Path $FakeHome '.claude\agents\git-ops.md')) 'claude agent generated'
  Assert (-not (Test-Path (Join-Path $FakeHome '.claude\agents\oracle.md'))) 'roster-skipped agent not deployed'
  Assert ((Get-Item (Join-Path $FakeHome '.claude\agents\git-ops.md')).Length -gt 50) 'claude agent not empty'
  Assert (Test-Path (Join-Path $FakeHome '.claude\statusline-command.sh')) 'statusline script deployed'

  $s = Get-Content -Raw -Encoding UTF8 $settings | ConvertFrom-Json
  Assert ($s.theme -eq 'dark' -and $s.permissions.allow[0] -eq 'Bash(ls:*)') 'unrelated settings keys preserved'
  Assert (([int][char]($s.env.FOO.Substring(1,1))) -eq 225) 'unicode value preserved'
  Assert ($s.hooks.Stop[0].hooks[0].command -eq 'echo stop') 'unrelated Stop hook preserved'
  $pre = @($s.hooks.PreToolUse)
  Assert ($pre.Count -eq 2 -and $pre[0].hooks[0].command -eq 'echo foreign') 'foreign PreToolUse hook preserved'
  Assert ($pre[1].hooks[0].command -match 'guard-hook-bypass\.py' -and $pre[1].matcher -eq 'Bash|Edit|Write|MultiEdit') 'guard hook wired in Claude'
  # Bare `bash` resolves to C:\Windows\System32\bash.exe (the WSL launcher) on PATH,
  # so the command must name Git Bash by absolute path.
  Assert ($s.statusLine.command -match '^"[A-Za-z]:/[^"]*/bash\.exe" ".*/\.claude/statusline-command\.sh"$' -and $s.statusLine.type -eq 'command') 'statusLine wired with absolute Git Bash path'
  $codex = Get-Content -Raw (Join-Path $FakeHome '.codex\hooks.json') | ConvertFrom-Json
  Assert (@($codex.hooks.PreToolUse)[0].hooks[0].command -match '--deny$') 'codex guard hook --deny'
  Assert ((Get-Content -Raw (Join-Path $FakeHome '.claude\CLAUDE.md')) -match '@') 'CLAUDE.md import block'

  Write-Host 'second run is idempotent'
  $r = Invoke-Sync @()
  Assert ($r.Code -eq 0 -and $r.Out -notmatch '\[~~\]') 'no changes on re-run'
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 0) '-Check exits 0 when in sync'

  Write-Host 'drift detection'
  Remove-Item -Force (Join-Path $FakeHome '.claude\agents\git-ops.md')
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1) '-Check exits 1 on drift (missing agent)'
  Assert (-not (Test-Path (Join-Path $FakeHome '.claude\agents\git-ops.md'))) '-Check did not modify anything'
  $r = Invoke-Sync @('-DryRun')
  Assert (-not (Test-Path (Join-Path $FakeHome '.claude\agents\git-ops.md'))) '-DryRun did not modify anything'
  $r = Invoke-Sync @()
  Assert (Test-Path (Join-Path $FakeHome '.claude\agents\git-ops.md')) 'apply regenerates the agent'

  Write-Host 'foreign statusLine is not clobbered'
  $s = Get-Content -Raw -Encoding UTF8 $settings | ConvertFrom-Json
  $s.statusLine.command = 'my-custom-line'
  [IO.File]::WriteAllText($settings, ($s | ConvertTo-Json -Depth 100), (New-Object Text.UTF8Encoding $false))
  $r = Invoke-Sync @()
  $s = Get-Content -Raw -Encoding UTF8 $settings | ConvertFrom-Json
  Assert ($s.statusLine.command -eq 'my-custom-line') 'custom statusLine kept'

  Write-Host 'pruning'
  Remove-Item -Recurse -Force (Join-Path $Src 'skills\council')
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1) '-Check reports the stale skill link'
  $r = Invoke-Sync @()
  Assert ($null -eq (Get-Item -LiteralPath (Join-Path $FakeHome '.claude\skills\council') -Force -ErrorAction SilentlyContinue)) 'stale junction pruned'
  Assert (Test-Path (Join-Path $FakeHome '.claude\skills\model-routing\SKILL.md')) 'other skills intact'
  Assert (Test-Path (Join-Path $third 'SKILL.md')) 'third-party skill still untouched'
}
finally {
  # Remove junctions first so Remove-Item never follows them into the source copy.
  Get-ChildItem -Path $FakeHome -Recurse -Force -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | ForEach-Object { try { [IO.Directory]::Delete($_.FullName, $false) } catch { } }
  Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}
if ($script:Fail -ne 0) { Write-Host 'FAILED' -ForegroundColor Red; exit 1 }
Write-Host 'all sync-windows tests passed' -ForegroundColor Green
