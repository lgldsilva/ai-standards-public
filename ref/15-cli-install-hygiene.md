# 15 — CLI Install Hygiene (agent coding CLIs)

Vendor coding CLIs are installed with `curl … | bash` scripts that write to
`~/.local/bin`. Saving the *installer itself* to that path instead of piping it
breaks the command silently. This page is the operational rule, the audit, and
the remediation recipe.

## The failure mode

```bash
# WRONG — writes the installer to the binary path
curl -fsSL https://example.com/install.sh -o ~/.local/bin/agy && chmod +x ~/.local/bin/agy
```

The bootstrapper computes its own install target (`BINARY_PATH="$TARGET_DIR/agy"`
with `TARGET_DIR="$HOME/.local/bin"`), finds the file already present — itself —
and exits successfully:

```bash
if [ -f "$BINARY_PATH" ]; then
    echo "Notice: 'agy' is already installed at $BINARY_PATH."
    echo "  rm \"$BINARY_PATH\""   # deletes the installer, not a stale binary
    exit 0                         # exit 0 => no caller notices anything is wrong
fi
```

Three properties make this dangerous rather than merely annoying:

1. **It exits 0.** Scripts, CI and agents that check `$?` conclude the install
   worked. Nothing is installed.
2. **The suggested fix is destructive.** `rm` removes the only copy of the
   installer, so the recovery path shown by the tool destroys the means of
   recovery.
3. **A `--version` probe proves it.** A working CLI prints a version; an
   installer prints usage text. `agy --version` → `Usage: install.sh [options]`
   is not a "version not supported" quirk, it is the diagnosis.

Shadowing makes it worse: `~/.local/bin` usually precedes the vendor's own bin
dir in `PATH` (`~/.grok/bin`, `~/.opencode/bin`, …), so the installer hides a
perfectly good binary that is already installed elsewhere. The command looks
broken even though the product is fine.

## Rule

- **Never** place a vendor installer inside a directory on `PATH`. Download to
  a scratch dir, or pipe straight to the shell.
- Pipe it: `curl -fsSL <url> | bash` (or `| sh`). Keep a copy outside `PATH`
  only if you want it re-runnable — `~/.local/share/cli-installers/` is the
  agreed location on these machines.
- After *any* vendor install, verify **by behaviour**, not by exit code:
  `<cmd> --version` must print a version.
- Then run the audit (§Audit) — vendor installers also rewrite shell profiles,
  which is a second, unrelated source of damage (§Dotfiles).

## Audit

```bash
~/.config/ai-standards/bin/audit-cli-binaries.sh          # structural
~/.config/ai-standards/bin/audit-cli-binaries.sh --probe  # + runs <cmd> --version
```

Read-only, exit 1 on findings, wired into `bin/doctor.sh`. Categories:

| Tag | Meaning | Action |
| --- | --- | --- |
| `INSTALLER-A` | installer with a self-"already installed" check — deadlocked | remediate now |
| `INSTALLER-B` | installer markers, no self-check — may be a legitimate launcher | inspect by hand |
| `PROBE` | `--version` answered with usage/installer text | remediate |
| `BROKEN` | symlink whose target is gone | repoint or delete (root-owned dirs need `sudo`) |
| `SHADOW` | same command resolvable from two dirs, different files | confirm the intended winner |

`/bin`, `/usr/bin`, `/sbin`, `/usr/sbin` are excluded from `SHADOW`: macOS and
Linux ship duplicates of the same coreutils there, which is by design. Homebrew
and `/usr/local/bin` are **kept** in scope — that is where real drift surfaces:
a Codex Cask pinned at 0.150.1 sitting next to the self-updated 0.151.0 the
vendor launcher actually runs, and three Node prefixes each exporting `node`,
`npm`, `npx`.

Noise control is what keeps this runnable in `doctor`: shadow findings are
**grouped by dir-set** (eight node-tooling names sharing three prefixes read as
one condition, not eight), capped at eight names per group, and the raw first
version of this check reported 71 soft findings where the grouped one reports
about ten.

Known-good Tier B: `~/.local/bin/pi` is Pi's *managed launcher-and-reinstaller*,
a script by design. `~/.local/bin/agent` and `~/.local/bin/cursor-agent` are
symlinks into a vendor version dir whose `cursor-agent` is itself a Node
launcher. Tier B means "a human confirmed this", not "broken".

## Remediation

The victim list is usually larger than the one command that surfaced the
problem — audit the whole `PATH` before fixing a single name.

```bash
# 1. Get the installers out of PATH (keep them, do not delete).
mkdir -p ~/.local/share/cli-installers
cd ~/.local/bin
for c in <victims>; do mv -f "$c" ~/.local/share/cli-installers/"$c"-install.sh; done

# 2. Find the real binary the product already put on disk (see table below).
#    If it exists, do not re-download — repoint.
ln -sfn ~/.grok/bin/grok ~/.local/bin/grok

# 3. If no binary exists anywhere, install for real with the preserved script.
bash ~/.local/share/cli-installers/agy-install.sh
```

Do **not** blind-run an installer whose download lands in a directory that is
not on `PATH` — `omp` installed via bun landed in `~/.cache/.bun/bin` (not on
`PATH`); the fix was to re-run it as `omp-install.sh --binary`, which writes a
self-updating native binary into `~/.local/bin`.

### Where each vendor CLI actually lives (macbookpro)

| Command | Canonical file | `~/.local/bin` entry |
| --- | --- | --- |
| `agy` | native build written by its bootstrapper | the binary itself (179 MB) |
| `claude` | `~/.local/share/claude/versions/<ver>` (native updater) | symlink to current version |
| `codex` | `~/.codex/packages/standalone/releases/<ver>/bin/codex` | symlink |
| `cursor-agent` / `agent` | `~/.local/share/cursor-agent/versions/<ver>/cursor-agent` | symlink (both names) |
| `devin` | `~/.local/share/devin/cli/_versions/…`, link created by installer | symlink |
| `grok` | `~/.grok/downloads/<ver>` ← `~/.grok/bin/grok` | symlink to `~/.grok/bin/grok` |
| `omp` | prebuilt binary (`install.sh --binary`) | the binary itself |
| `opencode` | `~/.opencode/bin/opencode` | symlink |
| `pi` | npm global (`~/.nvm/…/bin/pi`) | managed launcher (script, by design) |
| `semidx` | `~/.local/bin/semidx` | the binary itself |

Point `~/.local/bin` entries at the vendor's own update location rather than
copying, so the product's self-updater keeps working. `claude` is the exception
that must stay a symlink to a *version* file: its updater replaces the launcher
itself (`installMethod: native` in `~/.claude.json`, history in
`~/.claude/.last-update-result.json`).

## Dotfiles: the second damage channel

Vendor installers append `PATH` exports without asking. On these machines that
is redundant at best and contradicts an explicit instruction at worst —
`~/.zprofile` carries the note `do not append ~/.local/bin (env.zsh handles it)`,
`~/.profile` has its own anti-duplicate guard, and `~/.bashrc` sources
`_bt_add_path`. An appended unconditional `export PATH="$HOME/.local/bin:$PATH"`
defeats the guard and duplicates the entry.

After any vendor install, diff the profiles and drop the appended block:

```bash
grep -n 'Added by\|installer' ~/.zshrc ~/.bashrc ~/.zprofile ~/.profile ~/.bash_profile
```

Back up first, then remove only the installer's own block (comment + export),
never the curated lines. Confirm afterwards that each dir appears once:

```bash
zsh -lc 'echo $PATH' | tr ':' '\n' | grep -c '\.local/bin$'   # expect 1
```

## Verification checklist

```bash
for c in agy claude codex cursor-agent devin grok kimi omp opencode pi semidx; do
  printf '%-14s ' "$c"; command -v "$c"; done          # resolves
<cmd> --version                                        # prints a version, not usage
~/.config/ai-standards/bin/audit-cli-binaries.sh       # no A/PROBE findings
```
