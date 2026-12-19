#!/usr/bin/env bash
# =====================================================================
# Testes do banco num Postgres 17 LOCAL (nunca na produção)
# =====================================================================
# Monta um banco vazio, aplica a imitação do Supabase, todas as migrações
# de supabase/migrations/ em ordem, dados fictícios e roda os testes.
# Também testa a reversão (supabase/reverter/).
#
# Precisa de um Postgres 17 rodando e do psql. Variáveis (com padrão):
#   PGHOST=localhost  PGPORT=54329  PGUSER=postgres
#   PGSHARE  = pasta "share/postgresql" do Postgres (para instalar o pg_cron falso)
#
# Uso:  bash scripts/testar-banco-local.sh
# Sai com erro (código 1) se qualquer teste falhar.
# =====================================================================
set -euo pipefail

export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
BANCO="mapa_teste"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -d "$BANCO")

# Segurança: este script só roda contra localhost.
case "$PGHOST" in localhost|127.0.0.1|/*) ;; *) echo "Recusado: PGHOST=$PGHOST não é local." >&2; exit 2;; esac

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
  dropdb --if-exists "$BANCO" >/dev/null
  createdb "$BANCO"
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
  for m in "$RAIZ"/supabase/migrations/*assinaturas*.sql; do "${PSQL[@]}" -1 -f "$m"; done
}

echo "1) Banco igual à produção de hoje + dados fictícios"
montar_base
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > /tmp/retrato_antes.txt

echo "2) Aplicando a migração das assinaturas (interruptor desligado)"
aplicar_nova
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > /tmp/retrato_depois.txt

echo "3) O visitante vê exatamente o mesmo de antes?"
if diff -u /tmp/retrato_antes.txt /tmp/retrato_depois.txt; then
  echo "   OK: o retrato público é idêntico ($(wc -l < /tmp/retrato_antes.txt) linhas)."
else
  echo "   FALHOU: o que o visitante vê mudou com o interruptor desligado." >&2; exit 1
fi

echo "4) Testes de regras e de segurança"
"${PSQL[@]}" -f "$RAIZ/supabase/tests/assinaturas.test.sql"

echo "5) Reversão: desfaz a migração e confere que volta ao estado de antes"
"${PSQL[@]}" -1 -f "$RAIZ"/supabase/reverter/*assinaturas*.sql
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/02_retrato_publico.sql" > /tmp/retrato_revertido.txt
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > /tmp/estrutura_revertida.txt
montar_base
"${PSQL[@]}" -At -f "$RAIZ/supabase/tests/local/03_retrato_estrutura.sql" > /tmp/estrutura_original.txt
diff -u /tmp/retrato_antes.txt /tmp/retrato_revertido.txt >/dev/null \
  && diff -u /tmp/estrutura_original.txt /tmp/estrutura_revertida.txt \
  && echo "   OK: depois de reverter, estrutura e dados públicos voltam a ser os de antes." \
  || { echo "   FALHOU: a reversão não voltou ao estado original." >&2; exit 1; }

echo "Tudo certo."
