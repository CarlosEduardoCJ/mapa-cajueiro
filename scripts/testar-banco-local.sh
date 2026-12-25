#!/usr/bin/env bash
# =====================================================================
# Testes do banco num Postgres 17 LOCAL (nunca na produção)
# =====================================================================
# Monta um banco vazio, aplica a imitação do Supabase, todas as migrações
# de supabase/migrations/ em ordem, dados fictícios e roda os testes.
# Também roda os testes de concorrência e testa a reversão (supabase/reverter/).
#
# Precisa de um Postgres 17 rodando NESTE computador e do psql. Variáveis:
#   PGHOST=localhost  PGPORT=54329  PGUSER=postgres
#   PGSHARE  = pasta "share/postgresql" do Postgres (para instalar o pg_cron falso)
#
# Uso:  bash scripts/testar-banco-local.sh
# Sai com código 1 se algum teste falhar e 2 se a conexão não for segura.
#
# PROTEÇÕES (este script APAGA e recria o banco "mapa_teste"):
#   1. recusa PGSERVICE / PGSERVICEFILE (podem apontar para outro servidor);
#   2. recusa PGHOST e PGHOSTADDR que não sejam deste computador
#      (localhost, 127.0.0.1, ::1 ou pasta de socket);
#   3. conectado, confere que o servidor responde por um endereço local e
#      que NÃO é um Supabase (não tem os papéis internos do Supabase);
#   4. só apaga "mapa_teste" se ele tiver a marca que o próprio script põe
#      ao criá-lo. Um "mapa_teste" sem a marca nunca é apagado.
#   O nome do banco é fixo e não pode ser trocado por variável.
# =====================================================================
set -euo pipefail

readonly BANCO="mapa_teste"
export BANCO
readonly MARCA="MAPA_CAJUEIRO_TESTE_LOCAL: pode ser apagado pelo script de testes"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"

recusar() { echo "Recusado: $1" >&2; exit 2; }

# ---------- 1 e 2: variáveis de conexão ----------
[ -n "${PGSERVICE:-}" ]     && recusar "PGSERVICE está definido ($PGSERVICE). Remova para rodar os testes."
[ -n "${PGSERVICEFILE:-}" ] && recusar "PGSERVICEFILE está definido. Remova para rodar os testes."
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
unset PGDATABASE   # o script sempre diz qual banco usa

endereco_local() {
  case "$1" in localhost|127.0.0.1|::1|/*) return 0 ;; *) return 1 ;; esac
}
IFS=',' read -r -a hosts <<< "$PGHOST"
for h in "${hosts[@]}"; do
  endereco_local "$h" || recusar "PGHOST=$PGHOST não é deste computador."
done
if [ -n "${PGHOSTADDR:-}" ]; then
  IFS=',' read -r -a enderecos <<< "$PGHOSTADDR"
  for a in "${enderecos[@]}"; do
    case "$a" in 127.0.0.1|::1) ;; *) recusar "PGHOSTADDR=$PGHOSTADDR não é deste computador." ;; esac
  done
fi

PSQL_MANUT=(psql -X -q -At -v ON_ERROR_STOP=1 -d postgres)
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -d "$BANCO")

# ---------- 3: o servidor é local e não é um Supabase? ----------
conferir_servidor() {
  local r
  r="$("${PSQL_MANUT[@]}" -c "
    select coalesce(host(inet_server_addr()), 'socket') || '|' ||
           (select count(*) from pg_roles
             where rolname in ('supabase_admin','supabase_auth_admin','supabase_storage_admin','pgbouncer'))")" \
    || recusar "não consegui conectar ao Postgres local (PGHOST=$PGHOST PGPORT=$PGPORT)."
  case "${r%%|*}" in socket|127.0.0.1|::1) ;; *) recusar "o servidor respondeu pelo endereço ${r%%|*}, que não é local." ;; esac
  [ "${r##*|}" = "0" ] || recusar "este servidor tem papéis internos do Supabase. Os testes nunca rodam num Supabase."
}

# ---------- 4: só apaga o banco de testes com a marca ----------
apagar_banco_de_teste() {
  conferir_servidor
  local existe marca
  existe="$("${PSQL_MANUT[@]}" -c "select count(*) from pg_database where datname = '$BANCO'")"
  if [ "$existe" = "1" ]; then
    marca="$("${PSQL_MANUT[@]}" -c "select coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$BANCO'")"
    [ "$marca" = "$MARCA" ] || recusar "já existe um banco \"$BANCO\" sem a marca do script de testes. Não vou apagá-lo."
    "${PSQL_MANUT[@]}" -c "drop database \"$BANCO\" with (force)"
  fi
}
criar_banco_de_teste() {
  "${PSQL_MANUT[@]}" -c "create database \"$BANCO\""
  "${PSQL_MANUT[@]}" -c "comment on database \"$BANCO\" is '$MARCA'"
}

conferir_servidor

SAIDA="$(mktemp -d)"
trap 'rm -rf "$SAIDA"' EXIT

# pg_cron falso (a migração de 04/12 pede a extensão; aqui ela só guarda o agendamento)
if [ -n "${PGSHARE:-}" ] && [ ! -f "$PGSHARE/extension/pg_cron.control" ]; then
  cat > "$PGSHARE/extension/pg_cron.control" <<'EOF'
comment = 'pg_cron FALSO, so para testes locais'
default_version = '1.0'
relocatable = false
EOF
  cat > "$PGSHARE/extension/pg_cron--1.0.sql" <<'EOF'
create schema if not exists cron;
create table cron.job (jobid bigserial primary key, jobname text unique, schedule text, command text);
create function cron.schedule(p_jobname text, p_schedule text, p_command text) returns bigint
language sql as $$
  insert into cron.job (jobname, schedule, command) values (p_jobname, p_schedule, p_command)
  on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command
  returning jobid
$$;
EOF
fi

montar_base() {
  apagar_banco_de_teste
  criar_banco_de_teste
  "${PSQL[@]}" -f "$RAIZ/supabase/tests/local/00_imitacao_supabase.sql"
  for m in "$RAIZ"/supabase/migrations/*.sql; do
    case "$(basename "$m")" in
      *assinaturas*) continue ;;   # a migração nova entra depois, de propósito
    esac
    "${PSQL[@]}" -f "$m"
  done
  "${PSQL[@]}" -f "$RAIZ/supabase/tests/local/01_dados_ficticios.sql"
}

aplicar_nova() {
  # tira um retrato da estrutura ANTES de cada migração nova (para conferir que
  # cada reversão volta exatamente ao passo anterior)
  local i=0
  for m in "$RAIZ"/supabase/migrations/*assinaturas*.sql; do
    "${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > "$SAIDA/estrutura_antes_$i.txt"
    "${PSQL[@]}" -1 -f "$m"
    i=$((i + 1))
  done
}

# --so-montar: monta o banco com todas as migrações e dados fictícios e para
# (usado pelos testes de tela em scripts/teste-telas/). O banco fica pronto.
if [ "${1:-}" = "--so-montar" ]; then
  montar_base
  aplicar_nova
  echo "Banco local \"$BANCO\" montado com todas as migrações e dados fictícios."
  exit 0
fi

echo "1) Banco igual à produção de hoje + dados fictícios"
montar_base
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > "$SAIDA/retrato_antes.txt"

echo "2) Aplicando a migração das assinaturas (interruptor desligado)"
aplicar_nova
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > "$SAIDA/retrato_depois.txt"

echo "3) O visitante vê exatamente o mesmo de antes?"
if diff -u "$SAIDA/retrato_antes.txt" "$SAIDA/retrato_depois.txt"; then
  echo "   OK: o retrato público é idêntico ($(wc -l < "$SAIDA/retrato_antes.txt") linhas)."
else
  echo "   FALHOU: o que o visitante vê mudou com o interruptor desligado." >&2; exit 1
fi

echo "4) Testes de regras e de segurança"
for t in "$RAIZ"/supabase/tests/*.test.sql; do "${PSQL[@]}" -f "$t"; done

echo "5) Testes de concorrência (duas sessões ao mesmo tempo)"
bash "$RAIZ/supabase/tests/assinaturas_concorrencia.sh"

echo "6) Reversão: desfaz uma migração por vez, da mais nova à mais antiga"
# cada reverter tem que voltar EXATAMENTE à estrutura de antes da sua migração
i=$(ls "$RAIZ"/supabase/reverter/*assinaturas*.sql | wc -l)
for r in $(ls "$RAIZ"/supabase/reverter/*assinaturas*.sql | sort -r); do
  i=$((i - 1))
  "${PSQL[@]}" -1 -f "$r"
  "${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > "$SAIDA/estrutura_revertida_$i.txt"
  diff -u "$SAIDA/estrutura_antes_$i.txt" "$SAIDA/estrutura_revertida_$i.txt" > /dev/null \
    && echo "   OK: $(basename "$r") volta exatamente ao passo anterior." \
    || { diff -u "$SAIDA/estrutura_antes_$i.txt" "$SAIDA/estrutura_revertida_$i.txt" | head -20; echo "   FALHOU: $(basename "$r") não voltou ao passo anterior." >&2; exit 1; }
done
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > "$SAIDA/retrato_revertido.txt"
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > "$SAIDA/estrutura_revertida.txt"
montar_base
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > "$SAIDA/estrutura_original.txt"
diff -u "$SAIDA/retrato_antes.txt" "$SAIDA/retrato_revertido.txt" >/dev/null \
  && diff -u "$SAIDA/estrutura_original.txt" "$SAIDA/estrutura_revertida.txt" \
  && echo "   OK: depois de reverter, estrutura e dados públicos voltam a ser os de antes." \
  || { echo "   FALHOU: a reversão não voltou ao estado original." >&2; exit 1; }

echo "Tudo certo."
