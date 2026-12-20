#!/usr/bin/env bash
# =====================================================================
# Testes das telas do Financeiro (banco LOCAL, nunca a produção)
# =====================================================================
# 1. monta o banco local "mapa_teste" com todas as migrações e dados fictícios
#    (usa scripts/testar-banco-local.sh --so-montar, com as mesmas proteções);
# 2. liga o simulador da API (simulador-api.mjs) e o site em modo de desenvolvimento,
#    apontando para o simulador (nunca para o Supabase de produção);
# 3. roda telas-financeiro.mjs num Chrome automático e salva as capturas.
#
# Uso (uma vez):  cd scripts/teste-telas && npm install
# Depois:         PGSHARE=<pasta share do Postgres> bash scripts/teste-telas/testar-telas.sh
# =====================================================================
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$AQUI/../.." && pwd)"

bash "$RAIZ/scripts/testar-banco-local.sh" --so-montar

LOG="$(mktemp -d)"
limpar() { kill "${SIM_PID:-}" "${VITE_PID:-}" 2>/dev/null || true; }
trap limpar EXIT

node "$AQUI/simulador-api.mjs" > "$LOG/simulador.txt" 2>&1 &
SIM_PID=$!

# O site de desenvolvimento aponta para o simulador. Estas variáveis valem só para este processo.
( cd "$RAIZ" && VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_PUBLISHABLE_KEY=chave-do-simulador \
  npx vite --port 5199 --strictPort > "$LOG/site.txt" 2>&1 ) &
VITE_PID=$!

for _ in $(seq 1 40); do
  curl -s -o /dev/null http://localhost:5199/ && curl -s -o /dev/null -X OPTIONS http://localhost:54321/rest/v1/ && break
  sleep 0.5
done

node "$AQUI/telas-financeiro.mjs" || { echo "--- simulador ---"; tail -40 "$LOG/simulador.txt"; exit 1; }
