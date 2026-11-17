#!/usr/bin/env bash
# test-sync-idempotency.sh — teste de regressão.
# Bug original: upsert_block passava bloco multilinha via `awk -v`, quebrando com
# "newline in string" → o segundo sync sempre reportava drift falso.
# Este teste roda sync 2x num HOME isolado e exige que o --check final fique limpo (exit 0).
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-sync.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude" "$FAKE/.agents" "$FAKE/.codex" "$FAKE/.gemini" "$FAKE/.pi/agent" \
         "$FAKE/.config/opencode" "$FAKE/.grok" "$FAKE/.cursor" \
         "$FAKE/.kimi-code" "$FAKE/.copilot" "$FAKE/.gemini/antigravity-cli" "$FAKE/.qwen" "$FAKE/.zcode"
# zcode: config com hook estranho (ai-memory) e MCP — ambos têm que sobreviver
# ao wiring do guard, que só toca a entrada gerenciada dele.
mkdir -p "$FAKE/.zcode/cli"
printf '%s\n' '{"mcp":{"servers":{"ai-memory":{"type":"http","url":"https://x.example/mcp"}}},"hooks":{"enabled":true,"events":{"PreToolUse":[{"hooks":[{"type":"process","command":"/bin/aimem","args":["hook","--event","pre-tool-use"],"enabled":true,"timeoutMs":10000}]}]}}}' > "$FAKE/.zcode/cli/config.json"
# statusline: grok tem [ui] prévio (deve ser preservado); kimi com comentários do
# próprio writer; copilot JSON; antigravity com statusLine CUSTOM (não pode ser tocado).
printf '[ui]\ntheme = "auto"\n\n[privacy]\nx = 1\n' > "$FAKE/.grok/config.toml"
printf 'theme = "dark"\n\n# [status_line]\n# command = "~/.kimi-code/statusline.sh"\n' > "$FAKE/.kimi-code/tui.toml"
printf '{"theme":"auto"}\n' > "$FAKE/.copilot/settings.json"
printf '{"theme":"dark","statusLine":{"type":"command","command":"bash %s/.gemini/statusline-command.sh"}}\n' "$FAKE" > "$FAKE/.gemini/settings.json"
printf '{"statusLine":{"type":"command","command":"my-own.sh"}}\n' > "$FAKE/.gemini/antigravity-cli/settings.json"
printf '[tui]\nshow_tooltips = false\n' > "$FAKE/.codex/config.toml"
printf '{"ui":{"theme":"dark"}}\n' > "$FAKE/.qwen/settings.json"
printf '{"plugins":[]}\n' > "$FAKE/.config/opencode/cli.json"
printf '@old-import.md\n'      > "$FAKE/.claude/CLAUDE.md"   # simula conteúdo legado
printf '# conteúdo antigo\n'   > "$FAKE/.gemini/GEMINI.md"
printf '{"instructions":"@%s/AGENTS.md"}\n' "$AIS_HOME" > "$FAKE/.pi/agent/settings.json"
printf '{"instructions":["%s/.dist/AGENTS-expanded.md"]}\n' "$AIS_HOME" > "$FAKE/.config/opencode/opencode.json"
mkdir -p "$AIS_HOME/.dist"
printf 'legacy generated content\n' > "$AIS_HOME/.dist/AGENTS-expanded.md"

SOURCE="$AIS_HOME/AGENTS.md"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >/dev/null 2>&1; }

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1) primeira aplicação
run || fail "primeiro sync retornou erro"

# 2) --check logo após apply deve estar limpo (exit 0) — o cerne da regressão
if ! HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check >/dev/null 2>&1; then
  fail "drift detectado após apply (regressão do bug awk/-v multilinha)"
fi

# 3) conteúdo legado preservado fora do bloco gerenciado
grep -q '@old-import.md' "$FAKE/.claude/CLAUDE.md" || fail "conteúdo legado do usuário foi perdido"

# 4) bloco gerenciado e symlink apontam somente para o AGENTS.md canônico.
grep -qF "$SOURCE" "$FAKE/.claude/CLAUDE.md" || fail "import do AGENTS.md ausente no CLAUDE.md"
grep -qF "$SOURCE" "$FAKE/.codex/AGENTS.md"  || fail "import do AGENTS.md ausente no AGENTS.md do codex"
[ "$(readlink "$FAKE/.grok/AGENTS.md")" = "$SOURCE" ] || fail "grok/AGENTS.md não aponta para AGENTS.md"
if [ -e "$AIS_HOME/.dist/AGENTS-expanded.md" ]; then
  fail "blob legado não foi removido"
fi

# 5) pi aponta para o AGENTS.md canônico.
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -r '.instructions' "$FAKE/.pi/agent/settings.json")" = "@$SOURCE" ] \
    || fail "pi settings.json não aponta para AGENTS.md"
  [ "$(jq -r '.instructions | join(",")' "$FAKE/.config/opencode/opencode.json")" = "$SOURCE" ] \
    || fail "opencode instructions[] não aponta somente para AGENTS.md"
fi

# 6) regra always-apply do Cursor gerada com o caminho DESTA máquina
#    (antes era um .mdc escrito à mão com path Linux hardcoded, rsync'd para o Mac)
grep -qF "$SOURCE" "$FAKE/.cursor/rules/ai-standards.mdc" || fail "regra do Cursor não aponta para AGENTS.md"

# 7) skills chegam à raiz PRIMÁRIA de cada harness. Com o Claude instalado,
#    ~/.claude/skills é a primária (o Claude só lê essa raiz, e o opencode também
#    a lê). As outras raízes que o opencode lê (~/.config/opencode/skills,
#    ~/.agents/skills) NÃO recebem link gerenciado, senão o opencode avisa
#    "duplicate skill name" e multiplica o scan de boot.
for root in .grok .codex .claude .zcode; do
  [ -L "$FAKE/$root/skills/gitea-pr" ] \
    || fail "skill gitea-pr não chegou a ~/$root/skills (symlink ausente)"
done
for mirror in .config/opencode .agents; do
  [ -e "$FAKE/$mirror/skills/gitea-pr" ] \
    && fail "raiz espelho ~/$mirror/skills recebeu link gerenciado (duplicata p/ opencode)"
done

# 8) agents gerados a partir do source canônico (se agents/ existir no source)
if [ -d "$AIS_HOME/agents" ]; then
  pi_agent="$FAKE/.pi/agent/agents/devops.md"
  [ -f "$pi_agent" ] || fail "agent pi devops.md não foi gerado em ~/.pi/agent/agents/"
  # frontmatter pi: tem name + description; NÃO tem model opencode (provider/model)
  grep -q '^name: devops$' "$pi_agent" || fail "agent pi sem frontmatter 'name'"
  grep -q '^description:' "$pi_agent" || fail "agent pi sem frontmatter 'description'"
  grep -q '^model:' "$pi_agent" && fail "agent pi não deveria pinar model do opencode"

  # Claude Code: subagents passaram a ser gerados (antes chegavam só a opencode/pi).
  # tools derivam de permission.edit — devops é edit:deny, git-ops é edit:allow.
  cl_devops="$FAKE/.claude/agents/devops.md"
  cl_gitops="$FAKE/.claude/agents/git-ops.md"
  [ -f "$cl_devops" ] || fail "subagent devops não foi gerado em ~/.claude/agents/"
  grep -q '^name: devops$' "$cl_devops" || fail "subagent claude sem 'name'"
  grep -q '^tools: Glob, Grep, Read, Bash$' "$cl_devops" \
    || fail "devops (edit:deny) não deveria receber Edit/Write"
  grep -q '^tools: .*Edit, Write$' "$cl_gitops" \
    || fail "git-ops (edit:allow) deveria receber Edit/Write"
  grep -q 'gpt-5.6-terra' "$cl_devops" \
    && fail "subagent claude não deveria pinar um model id do opencode"

  # opencode: symlink para o source (formato canônico = formato opencode)
  [ -L "$FAKE/.config/opencode/agents/devops.md" ] || fail "agent opencode deveria ser symlink para o source"

  # ZCode: mesmo roster do Claude (devops sim, explorer não), com frontmatter próprio.
  zc_devops="$FAKE/.zcode/agents/devops.md"
  [ -f "$zc_devops" ] || fail "subagent devops não foi gerado em ~/.zcode/agents/"
  grep -q '^name: devops$' "$zc_devops" || fail "subagent zcode sem 'name'"
  grep -q '^injectAgentsMd: true$' "$zc_devops" || fail "subagent zcode sem injectAgentsMd"
  grep -q '^model:' "$zc_devops" && fail "subagent zcode não deveria pinar model"
  [ ! -e "$FAKE/.zcode/agents/explorer.md" ] || fail "explorer não deveria ser deployado no zcode (roster skip)"
fi

# 8b) ZCode guard hook: entrada gerenciada única com o matcher esperado, hook
#     estranho e MCP do usuário preservados, runner habilitado.
if command -v jq >/dev/null 2>&1; then
  zc_cfg="$FAKE/.zcode/cli/config.json"
  [ "$(jq -r '.hooks.enabled' "$zc_cfg")" = "true" ] || fail "zcode: hooks.enabled não está true"
  managed="$(jq -r '[.hooks.events.PreToolUse[]
              | select(any(.hooks[]?; ([(.command // "")] + (.args // [])) | join(" ") | contains("guard-hook-bypass.py")))]
              | length' "$zc_cfg")"
  [ "$managed" = "1" ] || fail "zcode: esperava 1 entrada gerenciada do guard, achei $managed"
  jq -e '.hooks.events.PreToolUse[]
      | select(any(.hooks[]?; ([(.command // "")] + (.args // [])) | join(" ") | contains("guard-hook-bypass.py")))
      | .matcher == "Bash|Edit|Write|MultiEdit"' "$zc_cfg" >/dev/null \
    || fail "zcode: guard sem o matcher Bash|Edit|Write|MultiEdit"
  jq -e '.hooks.events.PreToolUse[]
      | select(any(.hooks[]?; ([(.command // "")] + (.args // [])) | join(" ") | contains("guard-hook-bypass.py")))
      | .hooks[0] | .type == "process" and .command == "python3"' "$zc_cfg" >/dev/null \
    || fail "zcode: guard deveria ser hook process via python3"
  [ "$(jq -r '[.hooks.events.PreToolUse[].hooks[] | select(.command == "/bin/aimem")] | length' "$zc_cfg")" = "1" ] \
    || fail "zcode: hook estranho do usuário foi perdido no wiring do guard"
  [ "$(jq -r '.mcp.servers["ai-memory"].url' "$zc_cfg")" = "https://x.example/mcp" ] \
    || fail "zcode: MCP do usuário foi perdido no wiring do guard"
fi

# 9) statusline distribuída e ligada em todos os harnesses com suporte documentado.
for f in .claude .grok .kimi-code .copilot .pi/agent .qwen .gemini/antigravity-cli; do
  [ -x "$FAKE/$f/statusline-command.sh" ] || fail "statusline não distribuída para ~/$f"
done
[ ! -e "$FAKE/.gemini/statusline-command.sh" ] || fail "Gemini CLI recebeu script externo apesar de usar footer nativo"
grep -qF "command = \"$FAKE/.grok/statusline-command.sh\"" "$FAKE/.grok/config.toml" \
  || fail "grok [ui.status_line] não ligado"
grep -q '^type = "command"$' "$FAKE/.grok/config.toml" || fail "grok status_line sem type=command"
grep -q '^theme = "auto"$' "$FAKE/.grok/config.toml" || fail "grok: chaves do usuário perdidas"
grep -qF "command = \"bash $FAKE/.kimi-code/statusline-command.sh\"" "$FAKE/.kimi-code/tui.toml" \
  || fail "kimi [status_line] não ligado"
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -r '.statusLine.command' "$FAKE/.copilot/settings.json")" = "bash $FAKE/.copilot/statusline-command.sh" ] \
    || fail "copilot statusLine não ligado"
  [ "$(jq -r '.theme' "$FAKE/.copilot/settings.json")" = "auto" ] || fail "copilot: chaves do usuário perdidas"
  [ "$(jq -r '.statusLine // "absent"' "$FAKE/.gemini/settings.json")" = "absent" ] \
    || fail "Gemini legacy managed command was not removed"
  [ "$(jq -r '.ui.footer.hideContextPercentage' "$FAKE/.gemini/settings.json")" = "false" ] \
    || fail "Gemini native context percentage was not enabled"
  [ "$(jq -r '.theme' "$FAKE/.gemini/settings.json")" = "dark" ] || fail "Gemini: user settings lost"
  [ "$(jq -r '.statusLine.command' "$FAKE/.gemini/antigravity-cli/settings.json")" = "my-own.sh" ] \
    || fail "statusLine custom do usuário foi sobrescrito"
  [ "$(jq -r '.ui.statusLine.command' "$FAKE/.qwen/settings.json")" = "bash $FAKE/.qwen/statusline-command.sh" ] \
    || fail "Qwen ui.statusLine não ligado"
  [ "$(jq -r '.ui.theme' "$FAKE/.qwen/settings.json")" = "dark" ] || fail "Qwen: chaves do usuário perdidas"
fi
grep -qF 'status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size", "five-hour-limit", "weekly-limit"]' "$FAKE/.codex/config.toml" \
  || fail "Codex native status line item list not wired"
[ -L "$FAKE/.pi/agent/extensions/statusline" ] || fail "extensão pi statusline não linkada"
[ -L "$FAKE/.config/opencode/plugins/ai-standards-statusline" ] || fail "OpenCode v2 TUI plugin não linkado"

# Qwen preset mode is an explicit user status line and must survive sync.
printf '{"ui":{"theme":"dark","statusLine":{"type":"preset","items":["git-branch","current-dir"]}}}\n' > "$FAKE/.qwen/settings.json"
run || fail "sync failed while preserving Qwen preset statusLine"
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -c '.ui.statusLine' "$FAKE/.qwen/settings.json")" = '{"type":"preset","items":["git-branch","current-dir"]}' ] \
    || fail "Qwen preset statusLine was overwritten"
fi
printf '{"ui":{"statusLine":{"type":"command","command":"my-own-status.sh"}}}\n' > "$FAKE/.qwen/settings.json"
run || fail "sync failed while preserving custom Qwen statusLine command"
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -r '.ui.statusLine.command' "$FAKE/.qwen/settings.json")" = "my-own-status.sh" ] \
    || fail "Qwen custom command statusLine was overwritten"
fi

# Codex's native list is opt-in-safe: retain an explicit user list, and create
# the file when the harness exists but config.toml does not yet.
printf '[tui] # user comment\nshow_tooltips = false\n' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a commented Codex [tui] table header"
codex_tui_headers="$(grep -Ec '^[[:space:]]*\[tui\]([[:space:]]*(#.*)?)?$' "$FAKE/.codex/config.toml" || true)"
[ "$codex_tui_headers" = 1 ] || fail "Codex [tui] comment caused a duplicate table"
grep -qF 'status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size", "five-hour-limit", "weekly-limit"]' "$FAKE/.codex/config.toml" \
  || fail "Codex status_line was not added to a commented [tui] table"
if python3 -c 'import tomllib' >/dev/null 2>&1; then
  python3 -c 'import pathlib,sys,tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())' "$FAKE/.codex/config.toml" \
    || fail "Codex config with a commented [tui] header is not valid TOML"
fi
printf '[ "tui" ] # quoted user table\n"status_line" = ["model-with-reasoning"]\n' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a quoted Codex [tui] table"
grep -q '^\[tui\]' "$FAKE/.codex/config.toml" \
  && fail "Codex quoted [tui] table caused a duplicate table"
grep -qF '"status_line" = ["model-with-reasoning"]' "$FAKE/.codex/config.toml" \
  || fail "Codex quoted custom status_line was overwritten"
if python3 -c 'import tomllib' >/dev/null 2>&1; then
  python3 -c 'import pathlib,sys,tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())' "$FAKE/.codex/config.toml" \
    || fail "Codex config with quoted tui keys is not valid TOML"
fi

# Complex TOML forms outside the editor's safe subset are preserved unchanged.
printf '%s\n' 'developer_instructions = """' '[tui]' '"""' 'tui = { show_tooltips = false }' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a Codex multiline string"
grep -qF 'tui = { show_tooltips = false }' "$FAKE/.codex/config.toml" \
  || fail "Codex multiline string hid an inline tui table from the safety guard"
grep -qF 'status_line = [' "$FAKE/.codex/config.toml" \
  && fail "Codex multiline string caused an unsafe status_line insertion"

printf '%s\n' 'items = [' '  ["tui"]' ']' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a Codex multiline array"
grep -qF 'status_line = [' "$FAKE/.codex/config.toml" \
  && fail "Codex multiline array caused an unsafe status_line insertion"

printf '%s\n' '["t\u0075i"]' 'show_tooltips = false' > "$FAKE/.codex/config.toml"
run || fail "sync failed with an escaped Codex table key"
grep -q '^\[tui\]' "$FAKE/.codex/config.toml" \
  && fail "Codex escaped table key caused a duplicate [tui] table"

printf '%s\n' '[tui]' '"status\u005fline" = ["model-with-reasoning"]' > "$FAKE/.codex/config.toml"
run || fail "sync failed with an escaped Codex status_line key"
grep -qF 'status_line = [' "$FAKE/.codex/config.toml" \
  && fail "Codex escaped status_line key caused a duplicate setting"

# Inline/dotted root tables cannot be reopened as [tui]; sync must leave these
# valid user configurations untouched instead of appending a duplicate table.
printf 'tui = { show_tooltips = false }\n' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a Codex inline tui table"
grep -qE '^[[:space:]]*\[tui\]' "$FAKE/.codex/config.toml" \
  && fail "Codex inline tui table was reopened as a duplicate [tui] table"
grep -qF 'tui = { show_tooltips = false }' "$FAKE/.codex/config.toml" \
  || fail "Codex inline tui table contents were changed"
printf 'tui.status_line = ["model-with-reasoning"]\n' > "$FAKE/.codex/config.toml"
run || fail "sync failed with a dotted Codex tui table"
grep -qE '^[[:space:]]*\[tui\]' "$FAKE/.codex/config.toml" \
  && fail "Codex dotted tui table was reopened as a duplicate [tui] table"
grep -qF 'tui.status_line = ["model-with-reasoning"]' "$FAKE/.codex/config.toml" \
  || fail "Codex dotted tui setting was changed"

[ -f "$FAKE/.config/opencode/plugins/ai-standards-statusline/tui.tsx" ] \
  || fail "OpenCode TUI plugin deve usar uma entrada TSX para JSX"
[ ! -e "$FAKE/.config/opencode/plugins/ai-standards-statusline/tui.ts" ] \
  || fail "OpenCode TUI plugin não deve deixar a entrada JSX com extensão .ts"
grep -qF '"./tui": "./tui.tsx"' "$FAKE/.config/opencode/plugins/ai-standards-statusline/package.json" \
  || fail "OpenCode TUI entrypoint TSX ausente no package exports"

printf '[tui]\nstatus_line = ["model-with-reasoning"]\n' > "$FAKE/.codex/config.toml"
run || fail "sync failed while preserving explicit Codex status_line"
grep -qF 'status_line = ["model-with-reasoning"]' "$FAKE/.codex/config.toml" \
  || fail "Codex explicit native status_line was overwritten"
rm "$FAKE/.codex/config.toml"
run || fail "sync failed creating missing Codex config"
grep -qF 'status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size", "five-hour-limit", "weekly-limit"]' "$FAKE/.codex/config.toml" \
  || fail "Codex native status_line not created in a new config"

printf '{"statusLine":{"type":"command","command":"my-own.sh"}}\n' > "$FAKE/.claude/settings.json"
run || fail "sync failed on a custom Claude statusLine"
[ "$(jq -r '.statusLine.refreshInterval // "absent"' "$FAKE/.claude/settings.json")" = "absent" ] \
  || fail "custom Claude statusLine received refreshInterval"
printf '{"statusLine":{"type":"command","command":"bash %s/.claude/statusline-command.sh"}}\n' "$FAKE" > "$FAKE/.claude/settings.json"
run || fail "sync failed setting Claude refreshInterval"
[ "$(jq -r '.statusLine.refreshInterval' "$FAKE/.claude/settings.json")" = "15" ] \
  || fail "Claude refreshInterval was not set to 15"
tmp="$(jq '.statusLine.refreshInterval = 60' "$FAKE/.claude/settings.json")" \
  && printf '%s\n' "$tmp" > "$FAKE/.claude/settings.json"
run || fail "sync failed preserving Claude refreshInterval"
[ "$(jq -r '.statusLine.refreshInterval' "$FAKE/.claude/settings.json")" = "60" ] \
  || fail "explicit Claude refreshInterval was overwritten"
if ! HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check >/dev/null 2>&1; then
  fail "drift after Claude refreshInterval"
fi

echo "✓ OK: sync idempotente apontando para AGENTS.md, skills em todos os roots (incluindo ZCode), subagents pi/claude/opencode/zcode, guard hook no ZCode, statusline em todos os harnesses"
