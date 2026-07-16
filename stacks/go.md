# Stack: Go

Aplica o núcleo ([../core/](~/.config/ai-standards/core)) com ferramentas idiomáticas de Go.

## Ferramentas
| Padrão | Ferramenta |
|---|---|
| Teste (unit/integração) | `testing` + table-driven tests + `testify` |
| Cobertura | `go test -cover` / `-coverprofile` |
| Mutação | **go-mutesting** (ou `gremlins`) |
| Property-based | **pgregory.net/rapid** (ou `leanovate/gopter`) |
| Lint/análise estática | **golangci-lint** (+ `go vet`) + Sonar |
| Segurança deps | `govulncheck` + OWASP dependency-check |

## Comandos
```bash
go test ./...                                   # todos os testes
go test ./... -race                             # detector de data race
go test ./... -coverprofile=cover.out && go tool cover -func=cover.out   # cobertura
go-mutesting ./...                              # mutação
golangci-lint run                               # lint agregado
govulncheck ./...                               # vulnerabilidades conhecidas
gremlins run                                    # (alternativa de mutação)
```

## Gate de cobertura ≥ 90% (script de CI)
```bash
go test ./... -coverprofile=cover.out
pct=$(go tool cover -func=cover.out | awk '/^total:/ {gsub("%","",$3); print $3}')
awk -v p="$pct" -v min="${COVERAGE_MIN:-90}" 'BEGIN{ exit (p+0 < min+0) }' \
  || { echo "Cobertura ${pct}% < ${COVERAGE_MIN:-90}%"; exit 1; }
```

## Property-based (rapid)
```go
func TestRoundTripJSON(t *testing.T) {
    rapid.Check(t, func(t *rapid.T) {
        in := genConta().Draw(t, "conta")
        var out Conta
        b, _ := json.Marshal(in)
        _ = json.Unmarshal(b, &out)
        if in != out { t.Fatalf("round-trip falhou: %v != %v", in, out) }
    })
}
```

## Pré-conclusão

Antes de dar o trabalho por pronto, execute na raiz do projeto:

```bash
go build ./... && go test -race -shuffle=on ./...   # build + testes
gofmt -l .                                           # formatação (deve sair limpo)
golangci-lint run --new-from-rev=origin/main ./...   # lint no código novo
gosec -quiet ./...                                   # segurança
govulncheck ./...                                    # vulnerabilidades
```

Para antecipar o SonarQube localmente:

```bash
# Complexidade cognitiva (S3776) — só no código novo
golangci-lint run --new-from-rev=origin/main --enable-only=gocognit

# Parâmetros excessivos (S107)
golangci-lint run --new-from-rev=origin/main --enable-only=revive 2>&1 | grep "argument-limit"

# Cobertura no código novo
go test -coverprofile=/tmp/cov.out $(go list ./... | grep -v '/cmd/' | grep -v '/deploy/')
go tool cover -func=/tmp/cov.out

# Sonar completo (opcional, com token)
sonar-scanner -Dsonar.projectKey=<PROJETO>-preview -Dsonar.qualitygate.wait=true
```

## Design
- Interfaces pequenas, definidas no **consumidor** (ISP idiomático de Go).
- Erros embrulhados com contexto: `fmt.Errorf("...: %w", err)`; nunca descartar `err`.
- Sem god packages: um pacote, uma responsabilidade.
