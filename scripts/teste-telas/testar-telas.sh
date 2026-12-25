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

for porta in 54321 5198 5199; do
  if curl -s -o /dev/null "http://localhost:$porta/"; then
    echo "Recusado: a porta $porta já está em uso (um teste antigo ainda rodando?). Encerre esse processo e rode de novo." >&2
    exit 2
  fi
done

bash "$RAIZ/scripts/testar-banco-local.sh" --so-montar

LOG="$(mktemp -d)"
# Encerra cada processo que este script ligou E os filhos dele (grupo de processos inteiro)
limpar() {
  for p in "${SIM_PID:-}" "${VITE_PID:-}" "${VITE2_PID:-}"; do
    [ -n "$p" ] && kill -- "-$p" 2>/dev/null || true
  done
}
trap limpar EXIT

setsid node "$AQUI/simulador-api.mjs" > "$LOG/simulador.txt" 2>&1 &
SIM_PID=$!

# O site de desenvolvimento aponta para o simulador. Estas variáveis valem só para este processo.
setsid bash -c 'cd "$0" && VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_PUBLISHABLE_KEY=chave-do-simulador VITE_FINANCEIRO_HABILITADO=sim \
  npx vite --port 5199 --strictPort' "$RAIZ" > "$LOG/site.txt" 2>&1 &
VITE_PID=$!
# Um segundo site SEM a variável VITE_FINANCEIRO_HABILITADO: a versão de produção (build),
# igual à prévia da Vercel e à produção. Gerado numa pasta temporária, fora do projeto.
setsid bash -c 'cd "$0" && VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_PUBLISHABLE_KEY=chave-do-simulador \
  npx vite build --outDir "$1/dist-sem-financeiro" --emptyOutDir > "$1/build-sem-financeiro.txt" 2>&1 \
  && npx vite preview --outDir "$1/dist-sem-financeiro" --port 5198 --strictPort > "$1/site-sem-financeiro.txt" 2>&1' "$RAIZ" "$LOG" &
VITE2_PID=$!

for _ in $(seq 1 90); do
  curl -s -o /dev/null http://localhost:5199/ && curl -s -o /dev/null http://localhost:5198/ && curl -s -o /dev/null -X OPTIONS http://localhost:54321/rest/v1/ && break
  sleep 0.5
done

node "$AQUI/telas-financeiro.mjs" || { echo "--- simulador ---"; tail -40 "$LOG/simulador.txt"; exit 1; }
