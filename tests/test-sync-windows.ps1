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

# Harness homes for the parity pieces, each with foreign content that must survive.
$U8 = New-Object Text.UTF8Encoding $false
function Put($rel, $text) { $f = Join-Path $FakeHome $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $f) | Out-Null; [IO.File]::WriteAllText($f, $text, $U8) }
foreach ($d in '.zcode', '.cursor', '.kimi-code', '.config\opencode\plugins\caveman', '.config\opencode\.git\info') { New-Item -ItemType Directory -Force -Path (Join-Path $FakeHome $d) | Out-Null }
Put '.grok\config.toml' "# user file`n[model]`nname = `"grok-4`"`n`n[ui]`ntheme = `"dark`"`n"
Put '.kimi-code\tui.toml' "[theme]`nname = `"x`"`n"
Put '.codex\config.toml' "model = `"gpt-5`"`n`n[tui]`ntheme = `"dark`"`n`n[projects]`nx = 1`n"
Put '.copilot\settings.json' '{"model":"m","footer":{"other":1}}'
Put '.gemini\settings.json' '{"statusLine":{"type":"command","command":"bash /x/statusline-command.sh"},"ui":{"theme":"y"}}'
Put '.gemini\antigravity-cli\settings.json' '{"foo":1}'
Put '.config\opencode\cli.json' '{}'
Put '.config\opencode\plugins\caveman\index.ts' 'foreign plugin'
# The guard plugin needs a real guard-bridge.ts (git checks the symlink out as text on Windows) and python3.
$FakeBin = Join-Path $Tmp 'fakebin'
New-Item -ItemType Directory -Force -Path $FakeBin | Out-Null
[IO.File]::WriteAllText((Join-Path $FakeBin 'python3.cmd'), "@echo off`r`n", $U8)

function Invoke-Sync([string[]]$extra) {
  $cmd = "`$env:PATH='$FakeBin;'+`$env:PATH; `$env:USERPROFILE='$FakeHome';`$env:AI_STANDARDS_HOME='$Src'; & '$Script' $($extra -join ' '); exit `$LASTEXITCODE"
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
  Assert (-not (Test-Path (Join-Path $FakeHome '.agents\skills\council'))) '~/.agents/skills is a co-read mirror of opencode: no duplicate links'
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

  Write-Host 'instruction files'
  $canon = [IO.File]::ReadAllText((Join-Path $Src 'AGENTS.md'))
  foreach ($rel in '.grok\AGENTS.md', '.kimi-code\AGENTS.md') {
    $f = Join-Path $FakeHome $rel
    Assert ((Test-Path $f) -and ([IO.File]::ReadAllText($f) -ceq $canon)) "$rel carries the canonical AGENTS.md (hard link)"
  }
  $zc = [IO.File]::ReadAllText((Join-Path $FakeHome '.zcode\AGENTS.md'))
  Assert ($zc.Contains('BEGIN ai-standards') -and $zc.Contains('in full before starting')) 'zcode AGENTS.md block upserted'
  Assert (-not (Test-Path (Join-Path $FakeHome '.kimi\AGENTS.md'))) 'no legacy ~/.kimi invented'

  Write-Host 'opencode plugins'
  $plug = Join-Path $FakeHome '.config\opencode\plugins'
  $sl = Get-Item -LiteralPath (Join-Path $plug 'ai-standards-statusline') -Force -ErrorAction SilentlyContinue
  Assert ($sl -and ($sl.Attributes -band [IO.FileAttributes]::ReparsePoint) -and (Test-Path (Join-Path $plug 'ai-standards-statusline\index.ts'))) 'statusline plugin is a junction to statusline/opencode'
  Assert (-not (Test-Path (Join-Path $plug 'ai-standards-guard'))) 'guard plugin skipped while guard-bridge.ts is a symlink stub'
  Assert (Test-Path (Join-Path $plug 'caveman\index.ts')) 'foreign plugin untouched'
  $excl = [IO.File]::ReadAllText((Join-Path $FakeHome '.config\opencode\.git\info\exclude'))
  Assert ($excl.Contains('plugins/ai-standards-statusline')) 'junction excluded from the opencode-config repo via .git/info/exclude'

  Write-Host 'statuslines'
  $cp = Get-Content -Raw -Encoding UTF8 (Join-Path $FakeHome '.copilot\settings.json') | ConvertFrom-Json
  Assert ($cp.statusLine.command -match '^"[A-Za-z]:/[^"]*/bash\.exe" ".*/\.copilot/statusline-command\.sh"$') 'copilot statusLine via absolute Git Bash'
  Assert ($cp.footer.showQuota -eq $true -and $cp.footer.other -eq 1 -and $cp.model -eq 'm') 'copilot footer.showQuota set, foreign keys kept'
  Assert (Test-Path (Join-Path $FakeHome '.copilot\statusline-command.sh')) 'copilot statusline script deployed'
  $gk = [IO.File]::ReadAllText((Join-Path $FakeHome '.grok\config.toml'))
  Assert ($gk.Contains('[ui.status_line]') -and $gk -match 'command = ".*bash\.exe.*statusline-command\.sh') 'grok [ui.status_line] wired via Git Bash'
  Assert ($gk.Contains('# user file') -and $gk.Contains('name = "grok-4"') -and $gk.Contains('theme = "dark"')) 'grok foreign TOML preserved'
  $km = [IO.File]::ReadAllText((Join-Path $FakeHome '.kimi-code\tui.toml'))
  Assert ($km.Contains('[status_line]') -and $km -match 'command = ".*bash\.exe.*statusline-command\.sh' -and $km.Contains('[theme]')) 'kimi [status_line] wired, foreign TOML preserved'
  $cx = [IO.File]::ReadAllText((Join-Path $FakeHome '.codex\config.toml'))
  Assert ($cx.Contains('"five-hour-limit", "weekly-limit"]') -and $cx.Contains('[projects]') -and $cx.Contains('theme = "dark"') -and $cx.Contains('model = "gpt-5"')) 'codex native tui.status_line, foreign TOML preserved'
  Assert (Test-Path (Join-Path $FakeHome '.cursor\statusline.sh')) 'cursor statusline.sh deployed'
  $gm = Get-Content -Raw -Encoding UTF8 (Join-Path $FakeHome '.gemini\settings.json') | ConvertFrom-Json
  Assert ($null -eq $gm.statusLine -and $gm.ui.footer.hideContextPercentage -eq $false -and $gm.ui.theme -eq 'y') 'gemini legacy statusLine removed, native footer enabled, theme kept'
  $ag = Get-Content -Raw -Encoding UTF8 (Join-Path $FakeHome '.gemini\antigravity-cli\settings.json') | ConvertFrom-Json
  Assert ($ag.statusLine.command -match 'bash\.exe.*antigravity-cli/statusline-command\.sh' -and $ag.foo -eq 1 -and (Test-Path (Join-Path $FakeHome '.gemini\antigravity-cli\statusline-command.sh'))) 'antigravity statusline wired'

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

  Write-Host 'hard link follows the source; copy fallback detects staleness'
  [IO.File]::AppendAllText((Join-Path $Src 'AGENTS.md'), "`nextra line`n", $U8)
  Assert ([IO.File]::ReadAllText((Join-Path $FakeHome '.grok\AGENTS.md')).Contains('extra line')) 'hard link reflects a source edit'
  $kf = Join-Path $FakeHome '.kimi-code\AGENTS.md'
  Remove-Item -Force $kf
  $env:AIS_SYNC_NO_HARDLINK = '1'
  $r = Invoke-Sync @()
  Assert ((Test-Path $kf) -and ([IO.File]::ReadAllText($kf)).StartsWith('<!--') -and ([IO.File]::ReadAllText($kf)).Contains('extra line')) 'copy fallback has a header comment and the content'
  $r = Invoke-Sync @()
  Assert ($r.Code -eq 0 -and $r.Out -notmatch '\[~~\]') 'copy fallback is idempotent'
  [IO.File]::AppendAllText((Join-Path $Src 'AGENTS.md'), "later line`n", $U8)
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1 -and $r.Out -match 'kimi-code/AGENTS.md') '-Check detects a stale copy'
  Assert (-not ([IO.File]::ReadAllText($kf)).Contains('later line')) '-Check left the stale copy alone'
  $r = Invoke-Sync @()
  Assert (([IO.File]::ReadAllText($kf)).Contains('later line')) 'apply refreshes the stale copy'
  Remove-Item Env:\AIS_SYNC_NO_HARDLINK
  $r = Invoke-Sync @()
  Assert ($r.Code -eq 0 -and [IO.File]::ReadAllText($kf) -ceq [IO.File]::ReadAllText((Join-Path $Src 'AGENTS.md'))) 'copy upgrades to a hard link when allowed'

  Write-Host 'guard plugin once guard-bridge.ts is real'
  Copy-Item -Force (Join-Path $Root 'pi-extensions\guard-hook-bypass\guard-bridge.ts') (Join-Path $Src 'agent-hooks\opencode-guard\guard-bridge.ts')
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1) '-Check reports the missing guard plugin'
  Assert (-not (Test-Path (Join-Path $plug 'ai-standards-guard'))) '-Check did not create it'
  $r = Invoke-Sync @()
  Assert (Test-Path (Join-Path $plug 'ai-standards-guard\index.ts')) 'guard plugin junction created'
  $r = Invoke-Sync @()
  Assert ($r.Code -eq 0 -and $r.Out -notmatch '\[~~\]') 'idempotent with the guard plugin'
  Assert ([IO.File]::ReadAllText((Join-Path $FakeHome '.config\opencode\.git\info\exclude')).Contains('plugins/ai-standards-guard')) 'guard junction excluded too'

  Write-Host 'drift in wired statuslines'
  $gf = Join-Path $FakeHome '.codex\config.toml'
  [IO.File]::WriteAllText($gf, ([IO.File]::ReadAllText($gf) -replace ', "five-hour-limit", "weekly-limit"', ''), $U8)
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1 -and $r.Out -match 'codex/statusline') '-Check flags the previous managed codex list'
  $r = Invoke-Sync @()
  Assert ([IO.File]::ReadAllText($gf).Contains('"five-hour-limit", "weekly-limit"]')) 'previous managed codex list migrated'
  Remove-Item -Force (Join-Path $FakeHome '.cursor\statusline.sh')
  $r = Invoke-Sync @('-Check')
  Assert ($r.Code -eq 1) '-Check flags a missing cursor script'
  $r = Invoke-Sync @()

  Write-Host 'foreign statusline config is never clobbered'
  $gkf = Join-Path $FakeHome '.grok\config.toml'
  [IO.File]::WriteAllText($gkf, ([IO.File]::ReadAllText($gkf) -replace '(?s)\[ui\.status_line\].*$', "[ui.status_line]`ntype = `"command`"`ncommand = `"my-grok-line`"`n"), $U8)
  $kmf = Join-Path $FakeHome '.kimi-code\tui.toml'
  [IO.File]::WriteAllText($kmf, "[status_line]`ncommand = `"my-kimi-line`"`n", $U8)
  [IO.File]::WriteAllText($gf, "[tui]`nstatus_line = [`"model`"]`n", $U8)
  Put '.copilot\settings.json' '{"statusLine":{"type":"command","command":"my-copilot-line"},"footer":{"showQuota":false}}'
  Put '.gemini\settings.json' '{"ui":{"footer":{"hideContextPercentage":true}}}'
  $before = @($gkf, $kmf, $gf) | ForEach-Object { [IO.File]::ReadAllText($_) }
  $r = Invoke-Sync @()
  $after = @($gkf, $kmf, $gf) | ForEach-Object { [IO.File]::ReadAllText($_) }
  Assert (($before -join '|') -ceq ($after -join '|')) 'grok/kimi/codex custom entries kept'
  $cp = Get-Content -Raw -Encoding UTF8 (Join-Path $FakeHome '.copilot\settings.json') | ConvertFrom-Json
  Assert ($cp.statusLine.command -eq 'my-copilot-line' -and $cp.footer.showQuota -eq $false) 'copilot custom statusLine and explicit showQuota=false kept'
  $gm = Get-Content -Raw -Encoding UTF8 (Join-Path $FakeHome '.gemini\settings.json') | ConvertFrom-Json
  Assert ($gm.ui.footer.hideContextPercentage -eq $true) 'gemini explicit footer choice kept'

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
