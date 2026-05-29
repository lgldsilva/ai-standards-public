#!/usr/bin/env bash
# bootstrap.sh — instalação inicial do ai-standards numa máquina (macOS/Linux/WSL/Git Bash).
# Idempotente: pode rodar várias vezes.
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "== ai-standards bootstrap =="
echo "fonte: $AIS_HOME   ($(uname -s))"

# 1) Hooks git globais.
echo "→ configurando git hooks globais (core.hooksPath)"
git config --global core.hooksPath "$AIS_HOME/git-hooks"
git config --global init.defaultBranch main
chmod +x "$AIS_HOME"/git-hooks/* "$AIS_HOME"/bin/*.sh 2>/dev/null || true

# 2) standards.env a partir do exemplo.
if [ ! -f "$AIS_HOME/standards.env" ] && [ -f "$AIS_HOME/standards.env.example" ]; then
  cp "$AIS_HOME/standards.env.example" "$AIS_HOME/standards.env"
  echo "→ criado standards.env (edite com os hosts reais de Sonar/depcheck)"
fi

# 3) Propaga instruções para os agentes presentes.
echo "→ propagando instruções para os agentes"
"$AIS_HOME/bin/sync-agents.sh"

# 4) Agendamento do pull periódico (a menos que AIS_NO_SCHEDULE=1).
if [ "${AIS_NO_SCHEDULE:-0}" != "1" ]; then
  echo "→ agendando pull periódico (update.sh a cada ${AIS_SCHEDULE_MIN:-30} min)"
  "$AIS_HOME/bin/install-schedule.sh" "${AIS_SCHEDULE_MIN:-30}" || \
    echo "  (não foi possível agendar automaticamente; agende update.sh manualmente)"
else
  echo "→ AIS_NO_SCHEDULE=1: pulando agendamento automático"
fi

# 5) Diagnóstico.
echo
"$AIS_HOME/bin/doctor.sh"

cat <<EOF

✅ bootstrap concluído.
Próximos passos opcionais:
  • Edite $AIS_HOME/standards.env com os hosts reais.
  • Ferramentas opcionais de tokens: veja core/20-tokens.md (RTK, caveman).
  • Reagendar/parar o pull:  bin/install-schedule.sh <min>   |   bin/install-schedule.sh off
EOF
