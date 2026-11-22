# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html):
MAJOR = breaking changes to rule files, hook contracts or sync targets that
require action on adopter machines; MINOR = new rules, new harness support,
new automation; PATCH = fixes and docs.

## [0.2.0] — 2026-11-23

First public release.

### Changed
- **Public/private split**: personal-deployment content moved to the private
  overlay (per-machine `setup/manifest`, `pi-config/`, profile and memory
  pages, homelab/notification/dispatch skills, ai-memory helper scripts, the
  ai-memory deployment runbook). The public repo keeps the universal rules,
  hooks, sync and generic skills; every overlay reader degrades gracefully
  when the overlay is absent (`AIS_SYNC_PLUGINS` step no-ops without
  `setup/manifest`, `GITEA_HOST`/`SONAR_URL`/`REMOTE_HOST` are required env
  instead of private defaults).
- **Removed**: `scripts/aimem-llm` and `scripts/distribute-keys.py`
  (maintainer deployment tools → private overlay).
- **Fixed**: reviewable-commits skill provenance (SOURCE.md + NOTICE + MIT
  LICENSE text for all vendored MIT skills); codex rosters no longer pin
  maintainer-plan model ids; web-design-guidelines gained the Codex
  manual-only switch; sync-agents.sh maintainer-issue references reworded;
  public docs cover the full `bin/` and `scripts/` trees; launchd label
  generalized; Sonar var names unified (`SONAR_URL` or `SONAR_HOST_URL`).
- **CI**: ShellCheck gate (severity=warning, every bash/sh in the repo) and
  an advisory macOS job (`.gitea/workflows/`).
- **History**: full-history scrub (authors, hostnames, LAN IPs, deployment
  names) verified against a fresh clone before publishing.

### Changed
- **Public/private split**: personal-deployment content moved to the private
  overlay (per-machine `setup/manifest`, `pi-config/`, profile and memory
  pages, homelab/notification/dispatch skills, ai-memory helper scripts, the
  ai-memory deployment runbook). The public repo keeps the universal rules,
  hooks, sync and generic skills; every overlay reader degrades gracefully
  when the overlay is absent (`AIS_SYNC_PLUGINS` step no-ops without
  `setup/manifest`, `GITEA_HOST`/`SONAR_URL`/`REMOTE_HOST` are required env
  instead of private defaults).
- **Removed**: `scripts/aimem-llm` and `scripts/distribute-keys.py`
  (maintainer deployment tools → private overlay).
- **Fixed**: reviewable-commits skill provenance (SOURCE.md + NOTICE + MIT
  LICENSE text for all vendored MIT skills); codex rosters no longer pin
  maintainer-plan model ids; web-design-guidelines gained the Codex
  manual-only switch; sync-agents.sh maintainer-issue references reworded;
  public docs cover the full `bin/` and `scripts/` trees; launchd label
  generalized; Sonar var names unified (`SONAR_URL` or `SONAR_HOST_URL`).
- **CI**: ShellCheck gate (severity=warning, every bash/sh in the repo) and
  an advisory macOS job (`.gitea/workflows/`).

## [0.1.0] — 2026-11-20

First versioned release: the standards repository, hardened by three
cross-model security reviews (65 findings fixed, converged at zero critiques
over 13 rounds of fresh blind review) and made adopter-ready (neutral docs,
Apache-2.0, vendor attribution).

### Added
- Engineering-standards pages (`core/`, `ref/`, `stacks/`) feeding every
  supported AI coding harness from one source: Claude Code, Codex, Gemini CLI,
  OpenCode, pi, Cursor, Grok, Copilot, ZCode, Antigravity, Kimi, Qwen, Kilo,
  Crush and cagent.
- **Pedido protocol** (`ref/pedido.md`): every artifact-changing request
  becomes a plan with priorities, verification and done-when; a fresh blind
  review loop ends only at a zero-critique round (cap 5; subagent → human →
  declared self-review fallback; unresolved gate caps the honest status at
  "implemented").
- **Global git hooks** (`git-hooks/`): Conventional Commits, base-branch
  protection, pull-before-commit, per-stack fast lints, coverage floors
  (default 90), secret scanning — with **config-as-data** parsing (key
  allowlist, never sourced), env-inherited bypass zeroing, credential-class
  keys restricted to the human-owned global file, and a per-repo
  `ais.trusted` gate for chained local hooks. Security regressions covered by
  `tests/test-hook-config-trust.sh` (hostile config PoCs included).
- **Harness-side bypass guard** (`agent-hooks/`, `pi-extensions/`): an agent
  cannot set `AI_STANDARDS_SKIP*` env vars; wired per harness by
  `bin/sync-agents.sh`.
- **Automation** (`bin/`): sync (idempotent, `--check`/`--dry-run`), bootstrap
  (Linux/macOS/Windows), scheduled self-update (systemd user timer, launchd,
  cron fallback, Windows Scheduled Task) with per-backend path escaping,
  remote provisioning via relay or read-only deploy token, spec-kit wiring,
  network-profile probing, worktree helper and the `ai-standards` entry point.
- **Statuslines** (`statusline/`): per-harness implementations with a shared
  render library.
- **Skills** (`skills/`): gitea-pr, spec-kit-gates, project-docs, council,
  model-routing, frontend vendored skills (attribution in `NOTICE`) and more;
  single source, symlinked into every harness's skill root.
- **Test suite** (`tests/run.sh`): ~27 regression suites, self-contained,
  covering the hooks security model, sync idempotency, schedule installers,
  validate gates and statusline rendering.

### Security
- Hook configuration files are parsed as data with an explicit key allowlist;
  a hostile committed config cannot execute code or grant hook bypasses.
- Bypass env vars (`AI_STANDARDS_SKIP`, `AI_STANDARDS_ALLOW_SKIP`,
  `AI_STANDARDS_SKIP_REASON`, `AIS_ALLOW_MAIN_PUSH`) are honored only from the
  human-owned global `standards.env`, never from the process environment or a
  repo file; `SONAR_TOKEN` is credential-class and has the same restriction.
- No tool in the repo passes credentials on argv: curl uses stdin config
  (`-K -`), sonar-scanner uses the environment, provisioned remotes get a
  scoped per-host credential helper.
- Credential and bypass handling verified by dedicated regression suites
  (`tests/test-hook-config-trust.sh`, `tests/test-hooks.sh`).

[0.1.0]: https://gitea.internal.lgldsilva.com.br/lgldsilva/ai-standards-public/releases/tag/v0.1.0
[0.2.0]: https://gitea.internal.lgldsilva.com.br/lgldsilva/ai-standards-public/releases/tag/v0.2.0
