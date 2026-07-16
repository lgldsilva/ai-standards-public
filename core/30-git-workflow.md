# 30 — Git Workflow

Regras **obrigatórias**. Os hooks em [../git-hooks/](~/.config/ai-standards/git-hooks) fazem cumprir o que for verificável.

## 1. Worktrees nascem sempre da `main` atualizada
Nunca crie uma worktree/branch a partir de um estado local desatualizado ou de uma branch arbitrária.

```bash
ai-standards new-worktree minha-feature      # faz fetch + cria a worktree de origin/main
```

O script (`bin/new-worktree.sh`):
1. `git fetch origin`
2. cria a worktree em `../<repo>-<nome>` a partir de **`origin/main`**
3. cria a branch `feature/<nome>` (ou o prefixo apropriado)

**Por quê:** worktrees partindo de bases velhas acumulam divergência e geram conflitos tardios e caros.

## 2. Pull-antes-do-commit (e antes do push)
Antes de qualquer commit, verifique se a base avançou no remoto e **integre antes de prosseguir**.

```bash
git fetch origin
git rebase origin/main        # ou a branch base; resolva conflitos cedo
```

O `pre-commit` **bloqueia** se a branch base remota estiver à frente da sua base local
(há novos commits para puxar). Mensagem orienta o `fetch`/`rebase`.

**Por quê:** integrar cedo e em pequenos passos evita o "big bang merge".

## 3. Nunca commit direto na `main`
Trabalhe sempre em branch. `main` só recebe via merge/PR com gates verdes (testes, Sonar, depcheck).
`init.defaultBranch = main` em todas as máquinas.

## 4. Conventional Commits (obrigatório)
Formato validado pelo hook `commit-msg`:

```
<tipo>(<escopo opcional>): <descrição no imperativo>

[corpo opcional]
[rodapé opcional: BREAKING CHANGE / refs]
```

Tipos aceitos: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.

Exemplos:
```
feat(auth): adicionar refresh token rotativo
fix(api): tratar timeout do upstream em /orders
test(domain): cobrir borda de saldo negativo
```

## 5. Branch naming
`feature/<slug>`, `fix/<slug>`, `chore/<slug>`, `hotfix/<slug>`. Slug em kebab-case, descritivo.

## 6. Encadeamento de hooks
Como `core.hooksPath` é global, ele substitui o `.git/hooks` do repositório. Por isso os hooks
deste repositório **encadeiam** hooks locais do projeto, se existirem
(`.git/hooks/<nome>.local`, `.husky/<nome>`, ou `~/.config/ai-standards/scripts/hooks/<nome>`). Veja [_lib.sh](~/.config/ai-standards/git-hooks/_lib.sh).

## 7. Bypass de hooks (`AI_STANDARDS_SKIP`) — só com autorização humana

`AI_STANDARDS_SKIP=1` **sozinho não pula nada**. O skip só ocorre se **todos** forem verdadeiros:

1. **Opt-in humano** em `~/.config/ai-standards/standards.env` (gitignored):
   ```bash
   AI_STANDARDS_ALLOW_SKIP=1
   ```
2. No comando: `AI_STANDARDS_SKIP=1`
3. Motivo auditável: `AI_STANDARDS_SKIP_REASON='…'` com **≥ 15 caracteres**

```bash
# Exemplo (só depois do opt-in no standards.env):
AI_STANDARDS_SKIP=1 \
AI_STANDARDS_SKIP_REASON="emergência: runner sem rede; CI validará o PR #42" \
git push
```

**Agentes de IA:** proibido setar `AI_STANDARDS_ALLOW_SKIP`, `AI_STANDARDS_SKIP` ou
`AI_STANDARDS_SKIP_REASON` sem **ordem explícita do usuário no prompt da sessão atual**.
Se o gate falhar: corrigir a causa, ou parar e perguntar — nunca bypass silencioso.
Veja [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md).