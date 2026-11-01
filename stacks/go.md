# Stack: Go

Applies the core ([../core/](~/.config/ai-standards/core)) with idiomatic Go tools.

## Tools
| Standard | Tool |
|---|---|
| Test (unit/integration) | `testing` + table-driven tests + `testify` |
| Coverage | `go test -cover` / `-coverprofile` |
| Mutation | **go-mutesting** (or `gremlins`) |
| Property-based | **pgregory.net/rapid** (or `leanovate/gopter`) |
| Lint/static analysis | **golangci-lint** (+ `go vet`) + Sonar |
| Dep security | `govulncheck` + OWASP dependency-check |

## Commands
```bash
go test ./...                                   # all tests
go test ./... -race                             # data race detector
go test ./... -coverprofile=cover.out && go tool cover -func=cover.out   # coverage
go-mutesting ./...                              # mutation
golangci-lint run                               # aggregate lint
govulncheck ./...                               # known vulnerabilities
gremlins run                                    # (mutation alternative)
```

## Coverage gate ≥ 90%

### Default (whole module, minus cmd/deploy)
```bash
go test ./... -coverprofile=cover.out
pct=$(go tool cover -func=cover.out | awk '/^total:/ {gsub("%","",$3); print $3}')
awk -v p="$pct" -v min="${COVERAGE_MIN:-90}" 'BEGIN{ exit (p+0 < min+0) }' \
  || { echo "Coverage ${pct}% < ${COVERAGE_MIN:-90}%"; exit 1; }
```

### Per-repo gate packages (recommended for tools with heavy I/O)

Commit `.ai-standards.env` at the repo root so pre-push matches CI:

```bash
# .ai-standards.env — committed, no secrets
COVER_PKGS="./internal/model/... ./internal/config/... ./internal/sizefmt/... ./internal/cli/... ./internal/retention/..."
COVERAGE_MIN=90
```

Effect of the global pre-push hook:
1. `go test ./... -race` — correctness on the whole module
2. `go test $COVER_PKGS -coverprofile=…` — floor only on pure logic

I/O packages (scanner, TUI, updater that shell out) stay race-tested without dragging the coverage average. Start from `templates/ai-standards.env.go.example` and keep `.ai-standards.env`, CI `COVER_PKGS` and Sonar coverage inclusions aligned.

To raise coverage, extract pure functions (policy, CLI args, parsing) and unit-test them in gate packages. Do not:

| Approach | Why not |
|---|---|
| `COVERAGE_EXCLUDE=…` one-shot on push | Hides real scope; diverges from CI |
| `AI_STANDARDS_SKIP` without human ALLOW | Blocked by design |
| Skipping unit tests and hoping CI covers it | Pre-push still runs race on `./...` |
| `AI_STANDARDS_ALLOW_SKIP` in `.ai-standards.env` | Ignored: skip opt-in is global `standards.env` only |

## Property-based (rapid)
```go
func TestRoundTripJSON(t *testing.T) {
    rapid.Check(t, func(t *rapid.T) {
        in := genConta().Draw(t, "conta")
        var out Conta
        b, _ := json.Marshal(in)
        _ = json.Unmarshal(b, &out)
        if in != out { t.Fatalf("round-trip failed: %v != %v", in, out) }
    })
}
```

## Pre-completion

Before marking the work as done, run at the project root:

```bash
go build ./... && go test -race -shuffle=on ./...   # build + tests
gofmt -l .                                           # formatting (output must be clean)
golangci-lint run --new-from-rev=origin/main ./...   # lint new code only
gosec -quiet ./...                                   # security
govulncheck ./...                                    # vulnerabilities
```

To anticipate SonarQube locally:

```bash
# Cognitive complexity (S3776) — new code only
golangci-lint run --new-from-rev=origin/main --enable-only=gocognit

# Excessive parameters (S107)
golangci-lint run --new-from-rev=origin/main --enable-only=revive 2>&1 | grep "argument-limit"

# Coverage on new code
go test -coverprofile=/tmp/cov.out $(go list ./... | grep -v '/cmd/' | grep -v '/deploy/')
go tool cover -func=/tmp/cov.out

# Full Sonar (optional, with token)
sonar-scanner -Dsonar.projectKey=<PROJETO>-preview -Dsonar.qualitygate.wait=true
```

## Design
- Small interfaces, defined at the **consumer** (idiomatic Go ISP).
- Errors wrapped with context: `fmt.Errorf("...: %w", err)`; never discard `err`.
- No god packages: one package, one responsibility.

## Deepwork / pre-merge extras (Go)

Generic deepwork ops: [ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md).
Go-specific:

```bash
# Full suite before merge — do NOT use -short unless you list what was skipped
go test -race -shuffle=on ./...

# Exported constructors never referenced outside tests (dead-code smell)
grep -rn 'func New\|func (' --include='*.go' | grep -v '_test.go'

# Debt markers
grep -rn '// TODO\|// FIXME\|// deferred\|// HACK\|// placeholder\|// no-op' \
  --include='*.go' | grep -v '_test.go' | grep -v vendor/
```

New package under `internal/<new>/` must hit **≥90% coverage before merge**
(not only after landing on `main`).
