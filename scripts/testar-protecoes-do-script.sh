#!/usr/bin/env bash
# =====================================================================
# Confere as PROTEÇÕES de scripts/testar-banco-local.sh
# =====================================================================
# Roda o script de testes com variáveis de conexão perigosas e confere
# que ele RECUSA (código 2) antes de conectar ou apagar qualquer coisa.
# Usa só o Postgres local (mesmas variáveis do script principal).
#
# Uso:  bash scripts/testar-protecoes-do-script.sh
# =====================================================================
set -uo pipefail
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
ALVO="$RAIZ/scripts/testar-banco-local.sh"
export PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
FALHAS=0; TOTAL=0

espera_recusa() {   # $1 = nome do caso; o resto = variáveis de ambiente
  local nome="$1"; shift
  local saida codigo
  saida="$(env "$@" bash "$ALVO" 2>&1)"; codigo=$?
  TOTAL=$((TOTAL + 1))
  if [ "$codigo" = "2" ] && grep -q "^Recusado" <<< "$saida"; then
    echo "ok     $nome"
  else
    FALHAS=$((FALHAS + 1)); echo "FALHOU $nome  →  código $codigo: $(head -2 <<< "$saida" | tr '\n' ' ')"
  fi
}

espera_recusa "P1 PGHOST remoto"                    PGHOST=db.ltptfodjglcidxpsiada.supabase.co
espera_recusa "P2 PGHOST com vários hosts, um remoto" PGHOST=localhost,10.0.0.5
espera_recusa "P3 PGHOSTADDR remoto (PGHOST local)"  PGHOST=localhost PGHOSTADDR=203.0.113.10
espera_recusa "P4 PGSERVICE definido"               PGHOST=localhost PGSERVICE=producao
espera_recusa "P5 PGSERVICEFILE definido"           PGHOST=localhost PGSERVICEFILE=/tmp/servicos.conf

# P6: existe um "mapa_teste" SEM a marca do script → não pode ser apagado
PSQL=(psql -X -q -At -h localhost -d postgres)
if [ "$("${PSQL[@]}" -c "select count(*) from pg_database where datname = 'mapa_teste'")" = "1" ]; then
  MARCA_ANTIGA="$("${PSQL[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = 'mapa_teste'")"
  "${PSQL[@]}" -c "comment on database mapa_teste is null"
else
  MARCA_ANTIGA=""
  "${PSQL[@]}" -c "create database mapa_teste"
fi
psql -X -q -h localhost -d mapa_teste -c "create table if not exists public.nao_apagar (x int)"
espera_recusa "P6 banco mapa_teste sem a marca não é apagado" PGHOST=localhost
TOTAL=$((TOTAL + 1))
if psql -X -q -At -h localhost -d mapa_teste -c "select 1 from public.nao_apagar limit 0" >/dev/null 2>&1; then
  echo "ok     P7 o banco sem a marca continua intacto depois da recusa"
else
  FALHAS=$((FALHAS + 1)); echo "FALHOU P7 o banco sem a marca foi mexido"
fi
# devolve a marca (o banco é de testes deste computador)
psql -X -q -h localhost -d mapa_teste -c "drop table if exists public.nao_apagar"
if [ -n "$MARCA_ANTIGA" ]; then
  "${PSQL[@]}" -c "comment on database mapa_teste is '$MARCA_ANTIGA'"
else
  "${PSQL[@]}" -c "comment on database mapa_teste is 'MAPA_CAJUEIRO_TESTE_LOCAL: pode ser apagado pelo script de testes'"
fi

# P8: servidor com papéis internos do Supabase → recusa (imita um Supabase criando o papel por um instante)
"${PSQL[@]}" -c "create role supabase_admin nologin"
espera_recusa "P8 servidor com cara de Supabase é recusado" PGHOST=localhost
"${PSQL[@]}" -c "drop role supabase_admin"

echo
echo "$((TOTAL - FALHAS)) de $TOTAL proteções conferidas."
[ "$FALHAS" -eq 0 ]
