#!/usr/bin/env bash
# =====================================================================
# Testes de CONCORRÊNCIA das assinaturas (duas sessões ao mesmo tempo)
# =====================================================================
# Chamado por scripts/testar-banco-local.sh, depois da migração aplicada,
# no banco local "mapa_teste" (que o script principal já conferiu que é
# local e de testes). Não rode sozinho em outro banco.
#
# Como funciona: a sessão A abre uma transação, faz a operação e espera
# 2 segundos antes de confirmar. A sessão B começa 0,5 s depois e tenta
# a operação concorrente. O banco precisa fazer B esperar por A (trava)
# e decidir certo depois.
#
#   K1 dois pagamentos diferentes da mesma assinatura → somam 2 períodos (nenhum se perde)
#   K2 o mesmo pagamento (mesma chave e dados) chegando 2 vezes → 1 pagamento, mesmo id
#   K3 a mesma chave em DUAS assinaturas diferentes → uma entra, a outra dá erro
#   K4 dois estornos do mesmo pagamento → o vencimento volta uma vez só
#   K5 a mesma cortesia do painel (mesma chave) chegando 2 vezes → vale uma vez
#   K6 Asaas: PAYMENT_CONFIRMED e PAYMENT_RECEIVED da mesma cobrança ao mesmo tempo → 1 pagamento
# =====================================================================
set -uo pipefail
[ "${BANCO:-}" = "mapa_teste" ] || { echo "Recusado: só roda no banco mapa_teste." >&2; exit 2; }

PSQL=(psql -X -q -At -v ON_ERROR_STOP=1 -d "$BANCO")
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FALHAS=0; TOTAL=0
ok()  { TOTAL=$((TOTAL + 1)); echo "ok     $1"; }
nao() { TOTAL=$((TOTAL + 1)); FALHAS=$((FALHAS + 1)); echo "FALHOU $1  →  $2"; }

# "Login" do admin fictício com código (a1)
LOGIN="\\o /dev/null
select set_config('request.jwt.claims', '{\"sub\":\"00000000-0000-0000-0000-0000000000a1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false);
\\o
set role authenticated;"

sql() { "${PSQL[@]}" -c "$1"; }

# ---------- preparação (fica gravada; a reversão apaga depois) ----------
HOJE="$(sql "select public.data_cobranca(now())")"   # como dono do banco (a função é interna)
"${PSQL[@]}" >/dev/null <<SQL
$LOGIN
select public.criar_assinatura(('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, null, 5000, 1, date '$HOJE')
  from generate_series(1, 4) n;
SQL
ass() { sql "select id from public.assinaturas where local_id = '00000000-0000-0000-0001-$(printf %012d "$1")' and cancelada_em is null"; }
S1="$(ass 1)"; S2="$(ass 2)"; S3="$(ass 3)"; S4="$(ass 4)"
[ -n "$S1" ] && [ -n "$S4" ] || { echo "FALHOU a preparação dos testes de concorrência" >&2; exit 1; }
T="$(sql "select date_trunc('second', now())")"   # data fixa para os dois avisos "iguais"

# Sessão A: faz $1 dentro de uma transação e segura 2 s antes de confirmar
sessao_a() { "${PSQL[@]}" > "$TMP/$2.a" 2>&1 <<SQL
$LOGIN
begin;
$1;
select pg_sleep(2);
commit;
SQL
}
# Sessão B: começa 0,5 s depois e mede quanto tempo esperou
sessao_b() { sleep 0.5; local ini fim
  ini=$(date +%s%N)
  "${PSQL[@]}" > "$TMP/$2.b" 2>&1 <<SQL
$LOGIN
$1;
SQL
  echo $? > "$TMP/$2.b.saida"
  fim=$(date +%s%N); echo $(( (fim - ini) / 1000000 )) > "$TMP/$2.b.ms"
}
esperou() { [ "$(cat "$TMP/$1.b.ms")" -ge 1200 ]; }

# ---------- K1: dois pagamentos diferentes ao mesmo tempo ----------
sessao_a "select public.registrar_pagamento('$S1', 5000, now(), 'pix', 'conc-k1-a')" k1 &
sessao_b "select public.registrar_pagamento('$S1', 5000, now(), 'pix', 'conc-k1-b')" k1
wait
r="$(sql "select count(*) || '|' || (select vence_em = public.somar_meses('$HOJE', 2, extract(day from date '$HOJE')::int)
                                       from public.assinaturas where id = '$S1')
            from public.pagamentos where assinatura_id = '$S1'")"
if [ "$r" = "2|true" ] && esperou k1; then
  ok "K1 dois pagamentos ao mesmo tempo: os dois contam (2 períodos, nenhum se perde) e o 2º esperou o 1º"
else nao "K1 dois pagamentos ao mesmo tempo" "resultado=$r espera=$(cat "$TMP/k1.b.ms")ms"; fi

# ---------- K2: o mesmo pagamento chegando duas vezes ao mesmo tempo ----------
sessao_a "select public.registrar_pagamento('$S2', 5000, '$T', 'pix', 'conc-k2-mesmo')" k2 &
sessao_b "select public.registrar_pagamento('$S2', 5000, '$T', 'pix', 'conc-k2-mesmo')" k2
wait
r="$(sql "select count(*) || '|' || (select vence_em = public.somar_meses('$HOJE', 1, extract(day from date '$HOJE')::int)
                                       from public.assinaturas where id = '$S2')
            from public.pagamentos where assinatura_id = '$S2'")"
ida="$(grep -Eo '[0-9a-f-]{36}' "$TMP/k2.a" | head -1)"; idb="$(grep -Eo '[0-9a-f-]{36}' "$TMP/k2.b" | head -1)"
if [ "$r" = "1|true" ] && [ -n "$ida" ] && [ "$ida" = "$idb" ] && esperou k2; then
  ok "K2 o mesmo pagamento duas vezes ao mesmo tempo: entra uma vez e as duas sessões recebem o mesmo id"
else nao "K2 o mesmo pagamento duas vezes ao mesmo tempo" "resultado=$r idA=$ida idB=$idb"; fi

# ---------- K3: a mesma chave em duas assinaturas diferentes ----------
sessao_a "select public.registrar_pagamento('$S3', 5000, now(), 'pix', 'conc-k3-chave')" k3 &
sessao_b "select public.registrar_pagamento('$S4', 5000, now(), 'pix', 'conc-k3-chave')" k3
wait
r="$(sql "select (select count(*) from public.pagamentos where assinatura_id = '$S3') || '|' ||
                 (select count(*) from public.pagamentos where assinatura_id = '$S4')")"
if [ "$r" = "1|0" ] && [ "$(cat "$TMP/k3.b.saida")" != "0" ] && grep -q "já foi usada" "$TMP/k3.b" && esperou k3; then
  ok "K3 a mesma chave em dois estabelecimentos ao mesmo tempo: o 2º dá erro e nunca recebe o pagamento do outro"
else nao "K3 a mesma chave em dois estabelecimentos" "resultado=$r saidaB=$(cat "$TMP/k3.b.saida") $(tr '\n' ' ' < "$TMP/k3.b")"; fi

# ---------- K4: dois estornos do mesmo pagamento ao mesmo tempo ----------
P="$(sql "select id from public.pagamentos where chave_idempotencia = (select chave_idempotencia from public.pagamentos
           where assinatura_id = '$S1' order by vence_em_depois desc limit 1)")"
sessao_a "select public.estornar_pagamento('$P', 'teste: estorno concorrente A')" k4 &
sessao_b "select public.estornar_pagamento('$P', 'teste: estorno concorrente B')" k4
wait
r="$(sql "select (select vence_em = public.somar_meses('$HOJE', 1, extract(day from date '$HOJE')::int)
                    from public.assinaturas where id = '$S1') || '|' ||
                 (select count(*) from public.pagamentos where assinatura_id = '$S1' and estornado_em is not null)")"
if [ "$r" = "true|1" ] && [ "$(cat "$TMP/k4.b.saida")" = "0" ] && esperou k4; then
  ok "K4 dois estornos do mesmo pagamento ao mesmo tempo: o vencimento volta um período só"
else nao "K4 dois estornos ao mesmo tempo" "resultado=$r"; fi

# ---------- K5: o mesmo pedido do painel (chave de operação) duas vezes ao mesmo tempo ----------
if [ "$(sql "select count(*) from pg_proc where proname = 'fin_conceder_cortesia'")" = "1" ]; then
  L5="00000000-0000-0000-0001-000000000005"
  sessao_a "select public.fin_conceder_cortesia('conc-k5-chave', '$L5', 10, 'teste: clique duplo')" k5 &
  sessao_b "select public.fin_conceder_cortesia('conc-k5-chave', '$L5', 10, 'teste: clique duplo')" k5
  wait
  r="$(sql "select count(*) || '|' || coalesce(bool_and(vence_em = date '$HOJE' + 10)::text, 'nada')
              from public.assinaturas where local_id = '$L5'")"
  if [ "$r" = "1|true" ] && [ "$(cat "$TMP/k5.b.saida")" = "0" ] && esperou k5; then
    ok "K5 a mesma cortesia pedida duas vezes ao mesmo tempo: uma assinatura, 10 dias (não 20)"
  else nao "K5 a mesma cortesia duas vezes ao mesmo tempo" "resultado=$r saidaB=$(cat "$TMP/k5.b.saida") $(tr '\n' ' ' < "$TMP/k5.b")"; fi
fi

# ---------- K6: dois avisos do Asaas da MESMA cobrança ao mesmo tempo (servidor) ----------
if [ "$(sql "select count(*) from pg_proc where proname = 'integ_aplicar_pagamento'")" = "1" ]; then
  L6="00000000-0000-0000-0001-000000000006"
  # (psql não mistura comandos com barra e SQL no -c: por isso a entrada vai por <<SQL)
  CT6="$("${PSQL[@]}" <<SQL | tail -1
$LOGIN
select public.salvar_contato_financeiro(null, 'Responsável K6', '00000000191', null, null);
SQL
)"
  "${PSQL[@]}" >/dev/null <<SQL
$LOGIN
select public.criar_assinatura('$L6', null, 5000, 1, date '$HOJE', '$CT6');
SQL
  A6="$(ass 6)"
  C6="$("${PSQL[@]}" <<SQL | tail -1
$LOGIN
select public.criar_cobranca('$A6', date '$HOJE');
SQL
)"
  "${PSQL[@]}" >/dev/null -c "set role service_role; select public.integ_vincular_cliente('$CT6', 'cus_k6');
    select public.integ_vincular_cobranca('$C6', 'pay_k6', null, null, null, 'PENDING');"
  PAG() { echo "{\"id\":\"pay_k6\",\"status\":\"$1\",\"value\":50,\"customer\":\"cus_k6\",\"externalReference\":\"$C6\",\"billingType\":\"BOLETO\"}"; }
  SERV="\\o /dev/null
set role service_role;
\\o"
  "${PSQL[@]}" > "$TMP/k6.a" 2>&1 <<SQL &
$SERV
begin;
select public.integ_aplicar_pagamento(null, 'PAYMENT_CONFIRMED', '$(PAG CONFIRMED)');
select pg_sleep(2);
commit;
SQL
  sleep 0.5
  "${PSQL[@]}" > "$TMP/k6.b" 2>&1 <<SQL
$SERV
select public.integ_aplicar_pagamento(null, 'PAYMENT_RECEIVED', '$(PAG RECEIVED)');
SQL
  wait
  r="$(sql "select count(*) || '|' || coalesce(min(vence_em_depois)::text, '') from public.pagamentos where assinatura_id = '$A6'")"
  if [ "$r" = "1|$(sql "select public.somar_meses('$HOJE', 1, extract(day from date '$HOJE')::int)")" ] && grep -q "ja_registrado" "$TMP/k6.b"; then
    ok "K6 Asaas: CONFIRMED e RECEIVED da mesma cobrança ao mesmo tempo contam UMA vez (o 2º espera e vê que já entrou)"
  else nao "K6 Asaas: dois avisos ao mesmo tempo" "resultado=$r $(tr '\n' ' ' < "$TMP/k6.a") $(tr '\n' ' ' < "$TMP/k6.b")"; fi
fi

echo
echo "$((TOTAL - FALHAS)) de $TOTAL testes de concorrência passaram."
[ "$FALHAS" -eq 0 ] || exit 1
