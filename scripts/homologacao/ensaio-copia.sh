#!/usr/bin/env bash
# Ensaio de cópia e restauração do banco de HOMOLOGAÇÃO local (dados fictícios).
# Faz uma cópia completa (pg_dump), restaura num banco novo "ensaio_copia" do mesmo
# servidor local e compara, tabela por tabela do schema public, a contagem de linhas
# e uma impressão digital (md5) do conteúdo. Também compara funções, políticas e
# gatilhos. Nunca aponta para a produção: usa só o contêiner local do Supabase.
set -euo pipefail
CONTEINER="${CONTEINER:-supabase_db_mapa-cajueiro-homologacao}"
case "$CONTEINER" in supabase_db_*) ;; *) echo "Contêiner inesperado: $CONTEINER" >&2; exit 2;; esac
D=(docker exec "$CONTEINER")
SAIDA="$(cd "$(dirname "$0")" && pwd)/resultados/ensaio-copia.txt"

"${D[@]}" pg_dump -U postgres -Fc -f /tmp/ensaio-copia.dump postgres
"${D[@]}" psql -U postgres -q -c "drop database if exists ensaio_copia" -c "create database ensaio_copia"
ERROS=$("${D[@]}" pg_restore -U postgres -d ensaio_copia --no-owner /tmp/ensaio-copia.dump 2>&1 | grep -c "error:" || true)

IMPRESSAO="select string_agg(t||'|'||n||'|'||h, E'\n' order by t) from (select c.relname t,
 (xpath('/row/n/text()', query_to_xml(format('select count(*) n from public.%I',c.relname),false,true,'')))[1]::text n,
 (xpath('/row/h/text()', query_to_xml(format('select md5(coalesce(string_agg(x::text, %L order by x::text),%L)) h from public.%I x',',','',c.relname),false,true,'')))[1]::text h
 from pg_class c join pg_namespace s on s.oid=c.relnamespace where s.nspname='public' and c.relkind='r') z"
ESTRUTURA="select 'funcoes='||(select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public')
 ||' politicas='||(select count(*) from pg_policies where schemaname='public')
 ||' gatilhos='||(select count(*) from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and not t.tgisinternal)
 ||' rls_desligado='||(select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r' and not c.relrowsecurity)"

A=$("${D[@]}" psql -U postgres -At -d postgres -c "$IMPRESSAO")
B=$("${D[@]}" psql -U postgres -At -d ensaio_copia -c "$IMPRESSAO")
EA=$("${D[@]}" psql -U postgres -At -d postgres -c "$ESTRUTURA")
EB=$("${D[@]}" psql -U postgres -At -d ensaio_copia -c "$ESTRUTURA")
"${D[@]}" psql -U postgres -q -c "drop database ensaio_copia"
"${D[@]}" rm -f /tmp/ensaio-copia.dump

{
  echo "Ensaio de cópia e restauração ($(date -u +%Y-%m-%dT%H:%MZ))"
  echo "Tabelas do public: $(echo "$A" | wc -l)"
  echo "Original:   $EA"
  echo "Restaurado: $EB"
  echo "Avisos do pg_restore (esquemas da plataforma, como cron e privilégios do supabase_admin): $ERROS"
  echo "$A" | grep -E '^(assinaturas|cobrancas|pagamentos|auditoria_financeira|operacoes_financeiras|notificacoes|eventos_integracao)\|' | sed 's/^/  /'
} > "$SAIDA"
cat "$SAIDA"
if [ "$A" = "$B" ] && [ "$EA" = "$EB" ]; then echo "OK: cópia restaurada é idêntica"; else echo "FALHOU: diferença"; diff <(echo "$A") <(echo "$B") || true; exit 1; fi
