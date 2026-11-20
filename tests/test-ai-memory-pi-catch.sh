#!/usr/bin/env bash
# test-ai-memory-pi-catch.sh — regressão do `catch {` sem binding (homelab#66).
# `ai-memory install-hooks --agent pi --apply` (3.4.5) gera ai-memory-pi.ts com
# blocos `catch {` cujo corpo usa `e` sem declará-lo → "e is not defined" em
# toda chamada de tool, `pi -p` inutilizável. O reparo (scripts/fix-ai-memory-pi-catch.py,
# chamado como passo pós-install do sync-agents.sh) precisa:
#   - ligar `e` (catch (e) { ) APENAS nos catch sem binding cujo corpo usa `e`;
#   - deixar intactos os catch sem binding legítimos (corpo não usa `e`) e os já linkados;
#   - ser idempotente (2ª execução = no-op byte a byte);
#   - reportar drift no --check do sync e reparar no apply.
# Todos os testes rodam sobre cópias em HOME temporário; o ~/.pi real nunca é tocado.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXER="$AIS_HOME/scripts/fix-ai-memory-pi-catch.py"
SYNC="$AIS_HOME/bin/sync-agents.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/ais-pi-catch.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
FAILED=0
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
check_that() { local desc="$1"; shift; if "$@"; then pass "$desc"; else fail "$desc"; fi; }
not() { ! "$@"; }

command -v python3 >/dev/null 2>&1 || { echo "python3 required"; exit 1; }

# Gera a linha quebrada exatamente como o instalador do ai-memory 3.4.5 emite
# (captureServerRouted, homelab#66), dentro de um arquivo com vizinhos realistas:
# um catch sem binding legítimo (corpo sem `e`) e um catch (_e) já linkado.
make_broken() {
  cat <<'EOF'
function captureGlobStates(pattern: string): string[] | undefined {
  try {
    return compile(pattern);
  } catch {
    return { state: "invalid", patterns: [], base: "b", windowsHost: false };
  }
}
function captureServerRouted(cwd: string | undefined): boolean { let dir = resolve(cwd ?? process.cwd()); for (;;) { try { if (/^\s*server\s*=/m.test(readFileSync(join(dir, ".ai-memory.toml"), "utf8"))) return true; } catch { if (!["ENOENT", "ENOTDIR", "EISDIR"].includes((e as { code?: string })?.code ?? "")) return true; } if (dir === boundary || dir === dirname(dir)) return false; dir = dirname(dir); } }
try { token = readToken(); } catch (_e) { /* best effort: unreadable token file */ }
function drain(): void { try { open(); } catch { return; /* no spool dir = nothing queued */ } }
EOF
}

# Estado atual do workaround local (2026-11-15): o catch do ENOENT já linkado.
make_fixed() {
  make_broken | sed 's|} catch { if (!\["ENOENT"|} catch (e) { if (!\["ENOENT"|'
}

# ── fixer direto ─────────────────────────────────────────────────────────────
echo "▶ scripts/fix-ai-memory-pi-catch.py"

f="$TMP/broken.ts"; make_broken > "$f"; cp "$f" "$f.orig"
check_that "--check: arquivo quebrado reporta broken sem escrever" \
  bash -c "[ \"\$(python3 '$FIXER' --check '$f')\" = 'broken' ] && cmp -s '$f' '$f.orig'"
check_that "--check: arquivo inexistente falha (exit != 0)" not python3 "$FIXER" --check "$TMP/missing.ts"

f="$TMP/broken.ts"
out="$(python3 "$FIXER" "$f")"
check_that "apply: exit 0 e reporta fixed 1" bash -c "[ \"$out\" = 'fixed 1' ]"
check_that "  catch do ENOENT ficou linkado (catch (e) {)" \
  grep -qF '} catch (e) { if (!["ENOENT", "ENOTDIR", "EISDIR"].includes((e as { code?: string })?.code ?? "")) return true; }' "$f"
check_that "  catch sem binding legítimo (corpo sem e) intacto" \
  bash -c "[ \"\$(grep -c 'catch {' '$f')\" -eq 2 ]"
check_that "  catch (_e) já linkado intacto" grep -qF 'catch (_e) { /* best effort' "$f"

cp "$f" "$f.once"
out="$(python3 "$FIXER" "$f")"
check_that "idempotente: 2ª execução reporta clean" bash -c "[ \"$out\" = 'clean' ]"
check_that "  e o arquivo não muda byte a byte" cmp -s "$f" "$f.once"

f="$TMP/fixed.ts"; make_fixed > "$f"; cp "$f" "$f.orig"
check_that "arquivo já consertado: apply é no-op" \
  bash -c "[ \"\$(python3 '$FIXER' '$f')\" = 'clean' ] && cmp -s '$f' '$f.orig'"
check_that "arquivo já consertado: --check reporta clean" \
  bash -c "[ \"\$(python3 '$FIXER' --check '$f')\" = 'clean' ]"

printf 'const ok = 1;\n' > "$TMP/nocatch.ts"
check_that "arquivo sem catch nenhum: clean" bash -c "[ \"\$(python3 '$FIXER' '$TMP/nocatch.ts')\" = 'clean' ]"

# ── wiring no sync-agents.sh ────────────────────────────────────────────────
echo "▶ sync-agents.sh (passo pós-install)"

h="$(mktemp -d "$TMP/home-broken.XXXXXX")"
mkdir -p "$h/.pi/agent/extensions"
f="$h/.pi/agent/extensions/ai-memory-pi.ts"; make_broken > "$f"
check_that "sync --check com catch quebrado acusa o passo pi (drift)" \
  bash -c "HOME='$h' AI_STANDARDS_HOME='$AIS_HOME' bash '$SYNC' --check 2>&1 | grep -q 'ai-memory-pi.ts needs'"

env HOME="$h" AI_STANDARDS_HOME="$AIS_HOME" bash "$SYNC" >/dev/null 2>&1
check_that "sync apply repara o arquivo gerado" \
  grep -qF '} catch (e) { if (!["ENOENT"' "$f"
check_that "  --check do passo pi fica limpo após o apply" \
  bash -c "! HOME='$h' AI_STANDARDS_HOME='$AIS_HOME' bash '$SYNC' --check 2>&1 | grep -q 'ai-memory-pi.ts needs'"

h="$(mktemp -d "$TMP/home-clean.XXXXXX")"
mkdir -p "$h/.pi/agent/extensions"
f="$h/.pi/agent/extensions/ai-memory-pi.ts"; make_fixed > "$f"; cp "$f" "$f.orig"
env HOME="$h" AI_STANDARDS_HOME="$AIS_HOME" bash "$SYNC" >/dev/null 2>&1
check_that "arquivo já consertado: sync não o altera" cmp -s "$f" "$f.orig"

h="$(mktemp -d "$TMP/home-nofile.XXXXXX")"
mkdir -p "$h/.pi/agent/extensions"
check_that "sem ai-memory-pi.ts (install-hooks não rodou): passo pi não acusa drift" \
  bash -c "! HOME='$h' AI_STANDARDS_HOME='$AIS_HOME' bash '$SYNC' --check 2>&1 | grep -q 'ai-memory-pi.ts needs'"

echo
[ "$FAILED" -eq 0 ] && echo "✅ test-ai-memory-pi-catch passou" || { echo "❌ test-ai-memory-pi-catch falhou"; exit 1; }
exit "$FAILED"
