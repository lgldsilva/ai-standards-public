# ai-memory + ZCode: `fetch failed` (GET stream trava no servidor)

> **✅ RESOLVIDO (2026-09-28):** este diagnóstico ficou obsoleto. O servidor em
> **2.4.1** responde o handshake Streamable HTTP completo e o MCP `ai-memory`
> funciona no ZCode — hooks nativos (`install-hooks --agent zcode`), MCP
> (`install-mcp --client zcode`) e injeção de handoff no SessionStart
> verificados. Mantido como registro histórico.

> Diagnóstico técnico — 2026-07-16 (rev. 2, pós-redeploy). Documenta por que o
> MCP `ai-memory` conecta no **opencode** mas falha com `fetch failed` no
> **ZCode**, com a então CA interna e o `NODE_EXTRA_CA_CERTS` já corretos.
>
> **Estado em 2026-09-01:** a CA auto-assinada saiu de uso — os hosts internos
> servem Let's Encrypt e nada mais exporta `NODE_EXTRA_CA_CERTS`. As seções
> abaixo que descrevem a instalação da CA são **registro do que foi feito em
> 2026-07**, não instrução vigente; não as siga. O conteúdo diagnóstico (o hang em
> `GET /mcp`) continua válido.
>
> **Atualização (rev. 2):** após redeploy do servidor, ele passou a enviar
> `mcp-session-id` + `text/event-stream` (antes era stateless). Mas o **endpoint
> `GET /mcp` (stream server→client) trava em hang infinito**, que é o passo
> obrigatório que o client do ZCode faz após o `initialize`. Bug do servidor.

## TL;DR

**Não é problema de rede, TLS, CA, token nem de configuração do ZCode.** O
servidor `ai-memory` v1.14.0 implementa **parcialmente** o Streamable HTTP:
faz o `POST /mcp` (initialize) corretamente (200 + `mcp-session-id` + SSE), mas
o **`GET /mcp` com session-id trava sem responder** — e esse GET é obrigatório
para o canal server→client. O client MCP do ZCode (e o SDK oficial
`@modelcontextprotocol/sdk`) faz esse GET após o `initialize`, fica bloqueado e
atinge o timeout → `fetch failed` / `-32001 Request timed out`. O opencode
funciona porque seu client MCP **não faz** o GET de stream (modo stateless).

**Estado atual:** infra de CA/TLS corrigida e persistente. O `ai-memory`
funciona no opencode; no ZCode depende de o **servidor corrigir o GET stream**
(ou de o ZCode suportar modo stateless).
**Streamable HTTP** (`2025-06-18`), que requer o header `mcp-session-id` na
resposta do `initialize` ou um endpoint `GET` para abrir o stream — nenhum dos
dois existe neste servidor. O opencode funciona porque usa um client MCP mais
antigo/permissivo, que aceita o fluxo stateless.

**Estado atual:** infraestrutura de CA/TLS corrigida e persistente (funciona
para qualquer client moderno). O `ai-memory` continua **funcionando no opencode**;
no ZCode fica pendente de (a) atualização do servidor para Streamable HTTP, ou
(b) o ZCode ganhar um modo "stateless"/protocolo antigo.

## Sintoma

```
Settings → MCP (ZCode):
  ai-memory   http · https://aimemory.example.com/mcp   fetch failed

Log (~/.zcode/cli/log/zcode-2026-07-16.jsonl):
  event=mcp.server.failed  error="fetch failed"  transport=http  durationMs≈15
```

Falha em **~15 ms** — rápido demais para handshake TLS ou timeout de rede.
Sinal clássico de o client abortar **antes/depois da rede**, no processamento
do handshake do protocolo.

## Evidência — o servidor está íntegro (tudo OK)

Comprovado por `curl` e por `node` fetch do sistema, do mesmo host:

| Camada | Resultado | Comando de prova |
|---|---|---|
| DNS | ✅ `203.0.113.100` | `dscacheutil -q host` |
| TCP 443 | ✅ conectou | `nc -zv` |
| TLS / CA interna | ✅ confia | `curl` → `ssl_verify_result=0` |
| Auth (Bearer) | ✅ válido | POST com Bearer → 200; sem Bearer → 401 |
| Servidor MCP `initialize` | ✅ JSON-RPC válido | retorna `serverInfo` + `tools` |
| `node` fetch (undici), com a então `NODE_EXTRA_CA_CERTS` | ✅ HTTP 200 | body JSON-RPC correto |

```bash
# POST que FUNCIONA (HTTP 200) — curl e Node fetch idênticos:
curl -X POST "https://aimemory.example.com/mcp" \
  -H "Authorization: Bearer $TG_TOKEN" \
  -H "Accept: application/json, text/event-stream" \
  -H "Content-Type: application/json" \
  -H "MCP-Protocol-Version: 2025-06-18" \
  --data '{"jsonrpc":"2.0","id":1,"method":"initialize",...}'
# → HTTP 200, content-type: application/json, protocolVersion: 2024-11-05
```

### Headers da resposta 200 do `initialize` (pós-redeploy — Streamable HTTP parcial)

```
HTTP/2 200
content-type: text/event-stream          ← SSE (antes: application/json)
cache-control: no-cache
mcp-session-id: <uuid>                   ← presente (antes: ausente)
strict-transport-security: ...
x-served-by: aimemory.example.com
```

O corpo vem como SSE (`data: {"jsonrpc":...}`) e o `protocolVersion` negociado
ainda é `2024-11-05`. Ou seja, após o redeploy o servidor passou a **emitir**
`mcp-session-id` + `text/event-stream`, mas...

### Endpoints do servidor (pós-redeploy) — o bug do GET stream

| Método/Path | Resposta | Interpretação |
|---|---|---|
| `POST /mcp` (initialize, com JSON-RPC) | **200** + `mcp-session-id` + SSE | ✅ funciona |
| `POST /mcp` (com `mcp-session-id`) | responde no mesmo stream | ✅ funciona |
| `GET  /mcp` **com** `mcp-session-id` | **HANG** (trava, nunca responde) | ❌ **bug do servidor** |
| `GET  /mcp` **sem** `mcp-session-id` | **400** | rejeita por falta de session |
| `GET  /sse` | **404** | não é SSE clássico |

→ O servidor implementa **parcialmente** Streamable HTTP: o `POST` está correto,
mas o **`GET` de stream (canal server→client) trava em hang infinito**. Esse GET
é obrigatório no handshake do `StreamableHTTPClientTransport` (SDK oficial e
client do ZCode), que abre o GET logo após o `initialize`. Como o servidor
nunca responde, o client bloqueia até o timeout.

### Reprodução do hang do GET stream

```bash
# 1. initialize → captura session-id
SID=$(curl -sD - -o /dev/null -X POST "https://aimemory.example.com/mcp" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json, text/event-stream" \
  -H "Content-Type: application/json" -H "MCP-Protocol-Version: 2025-06-18" \
  --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"d","version":"0"}}}' \
  | grep -i mcp-session-id | awk '{print $2}' | tr -d '\r')

# 2. GET com session-id → HANG (atinge timeout, imprime 0 bytes)
timeout 8 curl -s --max-time 8 -w "[%{http_code}]" \
  -X GET "https://aimemory.example.com/mcp" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json, text/event-stream" \
  -H "MCP-Protocol-Version: 2025-06-18" -H "mcp-session-id: $SID"
# → sem saída nenhuma (curl morto pelo timeout)
```

### Reprodução com o SDK oficial (erro exato)

```
$ node repro.mjs   # @modelcontextprotocol/sdk, StreamableHTTPClientTransport
❌ FALHOU: MCP error -32001: Request timed out
```

O ZCode loga apenas `fetch failed` (o undici aninha a causa em `.cause`, que o
ZCode não serializa); a reprodução com o SDK expõe `-32001 Request timed out`.

## Por que o ZCode falha

O client MCP do ZCode (SDK `@modelcontextprotocol/sdk`, protocolo-alvo
`2025-06-18` — Streamable HTTP) faz o handshake assim:

1. `POST /mcp` com `initialize` → espera **ou** `mcp-session-id` header **ou**
   `text/event-stream` (para abrir o stream).
O client MCP do ZCode (SDK `@modelcontextprotocol/sdk`, protocolo-alvo
`2025-06-18` — Streamable HTTP) faz o handshake assim:

1. `POST /mcp` com `initialize` → recebe `200` + `mcp-session-id` + SSE. ✅
2. Em seguida abre **`GET /mcp` (com `mcp-session-id`)** para o canal
   server→client (notificações/logs do servidor). → **o servidor trava em
   hang, nunca responde.**
3. O client fica bloqueado nesse GET até o timeout → lança `fetch failed`
   (o undici aninha a causa em `.cause`, que o ZCode não serializa no log).
   A reprodução com o SDK oficial mostra o erro real: `-32001 Request timed out`.

Pós-redeploy as durações no log do ZCode subiram de ~15 ms para ~45–175 ms
(sinal de tráfego de rede real no `POST` antes de travar no `GET`).

## Por que o opencode funciona

O `opencode` usa um client MCP mais antigo que **aceita o modo stateless**:
faz só `POST /mcp` por chamada, sem exigir `mcp-session-id` nem `GET` de
stream. Por isso o mesmo servidor conecta normalmente lá.

```jsonc
// ~/.config/opencode/opencode.json — declaração que FUNCIONA:
"ai-memory": {
  "type": "remote",
  "url": "https://aimemory.example.com/mcp",
  "enabled": true,
  "headers": { "Authorization": "Bearer ..." }
}
```

## O que JÁ FOI corrigido (e está correto)

Toda a camada de infraestrutura foi corrigida e **persiste entre reboots**.
Estas correções são necessárias e suficientes para qualquer client MCP moderno
que venha a suportar o servidor:

**Estas quatro peças não existem mais** (CA auto-assinada fora de uso desde
2026-09; mantidas aqui como histórico do diagnóstico, não como procedimento):

1. CA interna instalada em `/usr/local/share/ca-certificates/development-ca.crt`
   (raiz auto-assinada `_Development CA`, 644, owner root).
2. CA importada no Keychain do macOS como trust root
   (`security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain`).
3. `NODE_EXTRA_CA_CERTS` exportado em `~/.zshrc` (shells/CLI).
4. LaunchAgent `~/Library/LaunchAgents/com.tester.node-extra-ca-certs.plist` rodando
   `launchctl setenv NODE_EXTRA_CA_CERTS ...` no login da GUI, para apps
   Dock/Finder-launched herdarem.

O que ocupa o lugar disso hoje: Let's Encrypt nos hosts `*.internal` (verificação
de TLS ON em `curl`, `node`, `python urllib` — medido 2026-09-01) e nenhuma
variável exportada. Para o dia de uma CA privada voltar, o flow está documentado
em `ref/86-ai-memory-ops.md` §1 e em `dotfiles-scripts/shell/ca-trust.sh`.

5. **Config MCP do ZCode** em `~/.zcode/cli/config.json` com `ai-memory`
   (`type: http`, `url`, `headers.Authorization`).

**Comprovação:** `env -u NODE_EXTRA_CA_CERTS node -e 'fetch(...)'` → HTTP 200;
o processo ZCode em execução tem a var correta no ambiente e o arquivo é legível.
O TLS está 100% funcional.

## Reproduzir o diagnóstico

```bash
# 1. TLS/CA OK? (deve dar ssl_verify_result=0)
curl -sI --max-time 8 -o /dev/null -w "HTTP %{http_code} | ssl=%{ssl_verify_result}\n" \
  "https://aimemory.example.com/mcp"

# 2. Auth OK? (401 sem bearer, 200 com)
curl -s -o /dev/null -w "%{http_code}\n" "https://aimemory.example.com/mcp"                 # 401
curl -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer $TOKEN" -X POST ... /mcp      # 200

# 3. Há mcp-session-id na resposta do initialize? (pós-redeploy: SIM)
curl -sD - -o /dev/null -X POST "https://aimemory.example.com/mcp" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json, text/event-stream" \
  -H "Content-Type: application/json" -H "MCP-Protocol-Version: 2025-06-18" \
  --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"d","version":"0"}}}'
# grep mcp-session-id → presente (rev.2)

# 4. CHAVE: GET de stream trava? (o bug do servidor)
SID=<pego no passo 3>
timeout 8 curl -s --max-time 8 -w "[%{http_code}]" \
  -X GET "https://aimemory.example.com/mcp" \
  -H "Authorization: Bearer $TOKEN" -H "mcp-session-id: $SID"
# → sem saída (hang) = bug confirmado. Se respondesse 200+event-stream = ok.
```

## Caminhos para resolver

| Opção | Onde | Esforço | Notas |
|---|---|---|---|
| **Corrigir o `GET /mcp` no servidor ai-memory** (o stream server→client trava em hang) | homelab (origem) | médio | **resolve na raiz**; é o bug real identificado nesta rev.2 |
| ZCode ganhar modo "stateless" / não abrir o GET de stream | upstream ZCode | alto | fora do nosso controle; o opencode já faz assim (por isso funciona) |
| Bridge/proxy local que responde o GET stream vazio e repassa só POST | homelab | médio | over-engineering; só se as duas acima demorarem |

## Decisão (2026-07-16)

Aceitar o estado atual: `ai-memory` funciona via **opencode**; no ZCode fica
documentado como pendente de atualização do servidor. A infraestrutura de
CA/TLS está pronta para o dia em que o servidor ou o client evoluírem — não
há débito técnico de configuração em aberto.
