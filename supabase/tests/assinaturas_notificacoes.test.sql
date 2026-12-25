-- =====================================================================
-- TESTES AUTOMATIZADOS — avisos por WhatsApp (Etapa 4), em SIMULAÇÃO
-- =====================================================================
-- Migração 20261227120000_assinaturas_notificacoes. Banco LOCAL, dados
-- fictícios, transação desfeita no fim. Nenhuma mensagem sai daqui.
-- =====================================================================
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
begin;

\ir local/ferramentas_teste.sql

insert into public.permissoes_editor (perfil_id, modulo) values (teste.uid('f1'), 'financeiro');
select teste.guardar('hoje', public.data_cobranca(now())::text);
create function teste.sim(p_tipo text, n integer) returns integer language sql as $$
  select count(*)::int from public.fin_simular_notificacoes(teste.hoje()) s
   where s.tipo = p_tipo and s.local_nome = 'Local Teste ' || lpad(n::text, 2, '0') $$;
create function teste.caixa(p_tipo text, n integer) returns text language sql as $$
  select string_agg(x.estado, ',' order by x.id) from public.notificacoes x join public.assinaturas a on a.id = x.assinatura_id
   where x.tipo = p_tipo and a.local_id = teste.local(n) $$;
grant execute on all functions in schema teste to anon, authenticated, service_role;

-- =====================================================================
-- Preparação: responsável A autorizou o WhatsApp; B não autorizou
-- =====================================================================
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('ctA', public.salvar_contato_financeiro(null, 'Responsável A', '00000000191', null, '86900001234')::text);
select teste.guardar('ctB', public.salvar_contato_financeiro(null, 'Responsável B', '00000000272', null, '86900005678')::text);
select teste.erro($$select public.fin_consentimento_whatsapp(teste.pegar('ctA')::uuid, true, '')$$,
  'N1 autorizar o WhatsApp exige dizer como o responsável autorizou', 'Diga como');
select public.fin_consentimento_whatsapp(teste.pegar('ctA')::uuid, true, 'teste: autorizou por escrito no contrato');
-- assinaturas pagas (1º pagamento hoje) dos locais 2 a 6 e 8 com A; 7 com B
select teste.guardar('a' || n, public.criar_assinatura(teste.local(n), null, 5000, 1, teste.hoje(),
         case when n = 7 then teste.pegar('ctB') else teste.pegar('ctA') end::uuid)::text)
  from generate_series(2, 8) n;
select public.registrar_pagamento(teste.pegar('a' || n)::uuid, 5000, now(), 'pix', 'pag-notif-' || n) from generate_series(2, 8) n;
reset role; select teste.sair();
-- "envelhece" (só no teste): 2 e 7 e 8 vencem em 3 dias; 3 vence hoje; 4 venceu há 2 dias; 5 venceu há 4 dias
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() + 3 where id in (teste.pegar('a2')::uuid, teste.pegar('a7')::uuid, teste.pegar('a8')::uuid);
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje()     where id = teste.pegar('a3')::uuid;
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 2 where id = teste.pegar('a4')::uuid;
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 4 where id = teste.pegar('a5')::uuid;
update public.pagamentos set criado_em = now() - interval '10 days' where assinatura_id in
  (select teste.pegar('a' || n)::uuid from generate_series(2, 8) n) and assinatura_id <> teste.pegar('a6')::uuid;
-- cobranças do ciclo com link (como se tivessem ido ao Asaas); o 8 fica SEM link
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('c' || n, public.criar_cobranca(teste.pegar('a' || n)::uuid, (select vence_em from public.assinaturas where id = teste.pegar('a' || n)::uuid))::text)
  from unnest(array[2, 3, 4, 5, 7, 8]) n;
reset role; select teste.sair();
set role service_role;
select public.integ_vincular_cobranca(teste.pegar('c' || n)::uuid, 'pay_n' || n, 'https://sandbox.asaas.com/i/n' || n, null, null, 'PENDING')
  from unnest(array[2, 3, 4, 5, 7]) n;
reset role;

-- =====================================================================
-- A. Quem pode
-- =====================================================================
select teste.ok(not has_table_privilege('authenticated', 'public.notificacoes', 'select')
            and not has_table_privilege('anon', 'public.notificacoes', 'select')
            and not has_table_privilege('service_role', 'public.notificacoes', 'select'),
  'N2 a caixa de saída não é lida direto por ninguém (só pelas funções)');
select teste.login('e1', 'aal1'); set role authenticated;
select teste.erro($$select * from public.fin_simular_notificacoes()$$, 'N3 editor sem financeiro não simula avisos', 'Sem permissão financeira');
reset role; select teste.sair();
select teste.login('f1', 'aal2'); set role authenticated;
select teste.erro($$select public.fin_configurar_notificacoes(true, 'simulacao', 50, 1000, 'teste')$$, 'N4 só o admin liga os avisos', 'Só o admin');
reset role; select teste.sair();
set role anon;
select teste.erro($$select * from public.fin_simular_notificacoes()$$, 'N5 visitante não vê nada dos avisos', 'permission denied');
reset role;

-- =====================================================================
-- B. Simulação (não grava nada) com a cobrança DESLIGADA
-- =====================================================================
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.sim('lembrete', 2) = 1, 'N6 lembrete 3 dias antes do vencimento, com cobrança aberta e link');
select teste.ok(teste.sim('vencimento', 3) = 1, 'N7 aviso no dia do vencimento');
select teste.ok(teste.sim('pagamento', 6) = 1 and teste.sim('pagamento', 2) = 0, 'N8 aviso de pagamento só para o pagamento recente (dos últimos 2 dias)');
select teste.ok(teste.sim('lembrete', 7) = 0, 'N9 responsável que NÃO autorizou o WhatsApp não recebe nada');
select teste.ok(teste.sim('lembrete', 8) = 0, 'N10 sem link oficial de pagamento não manda lembrete');
select teste.ok(teste.sim('tolerancia', 4) = 0 and teste.sim('suspensao', 5) = 0,
  'N11 com a cobrança desligada não há aviso de tolerância nem de suspensão (o local não some; o texto mentiria)');
select teste.ok((select texto from public.fin_simular_notificacoes(teste.hoje()) where tipo = 'lembrete' and local_nome = 'Local Teste 02')
                = 'Olá! A assinatura de Local Teste 02 no Mapa Cajueiro vence em ' || to_char(teste.hoje() + 3, 'DD/MM/YYYY')
                  || ' (R$ 50,00). Você pode renovar pelo link seguro: https://sandbox.asaas.com/i/n2',
  'N12 o texto diz o estabelecimento, a data, o valor em reais e o link oficial');
select teste.ok((select bool_and(destino_final = '1234') from public.fin_simular_notificacoes(teste.hoje())),
  'N13 a tela só mostra os 4 últimos dígitos do número');
reset role; select teste.sair();
select teste.ok((select count(*) from public.notificacoes) = 0, 'N14 simular não grava nada');
set role service_role;
select teste.ok(public.integ_gerar_notificacoes() = 0, 'N15 com os avisos desligados (padrão), a rotina não gera nada');
reset role;

-- =====================================================================
-- C. Ligar a cobrança (no teste) e os avisos em SIMULAÇÃO
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select public.ativacao_comercial_inicial('teste', (select count(*)::int from public.fin_previa_ativacao() where na_ativacao = 'sumiria'));
select public.fin_configurar_notificacoes(true, 'simulacao', 100, 1000, 'teste: simulação');
reset role; select teste.sair();
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.sim('tolerancia', 4) = 1 and teste.sim('suspensao', 5) = 1,
  'N16 com a cobrança ligada: aviso na tolerância (2º dia) e no 1º dia de suspensão');
select teste.ok((select texto like '%continua no Mapa Cajueiro até ' || to_char(teste.hoje() + 1, 'DD/MM/YYYY') || '%'
                   from public.fin_simular_notificacoes(teste.hoje()) where tipo = 'tolerancia'),
  'N17 o aviso de tolerância diz até quando o local fica no ar');
reset role; select teste.sair();

set role service_role;
select teste.guardar('geradas', public.integ_gerar_notificacoes()::text);
select teste.ok(public.integ_gerar_notificacoes() = 0, 'N18 rodar a rotina de novo não repete nenhum aviso (chave única)');
reset role;
select teste.ok(teste.pegar('geradas')::int = 5, 'N19 a rotina gerou os 5 avisos de hoje (lembrete, vencimento, tolerância, suspensão, pagamento)', teste.pegar('geradas'));
select teste.ok((select bool_and(destino_final = '1234' and canal = 'simulacao') from public.notificacoes),
  'N20 a caixa guarda só o final do número e o canal "simulação"');

-- pagou o Local 02 depois do lembrete gerado: o lembrete não deve sair
select teste.login('f1', 'aal2'); set role authenticated;
select public.registrar_pagamento(teste.pegar('a2')::uuid, 5000, now(), 'pix', 'pag-notif-2b', teste.pegar('c2')::uuid);
reset role; select teste.sair();

-- =====================================================================
-- D. Envio (simulado), limites e falhas
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select public.fin_configurar_notificacoes(true, 'simulacao', 2, 1000, 'teste: limite de 2 por dia');
reset role; select teste.sair();
set role service_role;
create temp table envio as select * from public.integ_notificacoes_para_enviar(50);
reset role;
select teste.ok(teste.caixa('lembrete', 2) = 'cancelada'
            and (select motivo from public.notificacoes where tipo = 'lembrete') = 'a cobrança já foi paga ou resolvida',
  'N21 quem pagou depois do lembrete gerado: o lembrete é cancelado antes de sair');
select teste.ok((select count(*) from envio) = 2 and (select count(*) from public.notificacoes where estado = 'suprimida') = 2,
  'N22 limite de 2 por dia: 2 liberados, os outros ficam "suprimidos" (registrados, não enviados)');
select teste.ok((select bool_and(destino = '86900001234') from envio), 'N23 o número inteiro só aparece na hora do envio (para o servidor)');
set role service_role;
select public.integ_resultado_notificacao(id, 'simulada', null, null) from envio limit 1;
select public.integ_resultado_notificacao(id, 'falhou', null, 'erro de teste') from envio offset 1;
reset role;
select teste.ok((select count(*) from public.notificacoes where estado = 'simulada') = 1, 'N24 o envio simulado fica registrado como "simulada"');
select teste.ok((select estado = 'pendente' and tentativas = 1 and proxima_tentativa > now() from public.notificacoes
                  where id = (select id from envio offset 1 limit 1)),
  'N25 falha no envio: volta para a fila, com espera');
set role service_role;
select public.integ_resultado_notificacao((select id from envio offset 1 limit 1), 'falhou', null, 'erro de teste') from generate_series(1, 4);
reset role;
select teste.ok((select estado = 'falhou' and tentativas = 5 from public.notificacoes where id = (select id from envio offset 1 limit 1)),
  'N26 depois de 5 falhas desiste (não fica mandando para sempre)');

-- =====================================================================
-- E. Pedido para sair, modelo desligado
-- =====================================================================
update public.notificacoes set estado = 'pendente', concluida_em = null, motivo = null where estado = 'suprimida';
select teste.login('f1', 'aal2'); set role authenticated;
select public.fin_consentimento_whatsapp(teste.pegar('ctA')::uuid, false, 'teste: respondeu SAIR');
select teste.ok(teste.sim('vencimento', 3) = 0, 'N27 quem pediu para sair não aparece mais na simulação');
reset role; select teste.sair();
select teste.ok((select count(*) from public.notificacoes where estado = 'pendente') = 0
            and (select count(*) from public.notificacoes where motivo = 'o responsável pediu para não receber') >= 2,
  'N28 pedir para sair cancela os avisos que ainda não saíram');
select teste.ok(exists (select 1 from public.auditoria_financeira where acao = 'whatsapp_saiu' and entidade = 'contatos_financeiros'),
  'N29 autorizar e sair ficam na auditoria (com os dados pessoais mascarados)');
select teste.login('f1', 'aal2'); set role authenticated;
select public.fin_consentimento_whatsapp(teste.pegar('ctA')::uuid, true, 'teste: autorizou de novo');
reset role; select teste.sair();
update public.modelos_mensagem set ativo = false where tipo = 'vencimento';
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.sim('vencimento', 3) = 0, 'N30 modelo de texto desligado: o aviso daquele tipo não é gerado');
reset role; select teste.sair();
select teste.ok(not exists (
  select 1 from pg_proc p
  cross join lateral regexp_matches(p.prosrc, '((?:update|delete\s+from)\s+public\.[a-z_]+[^;]*;)', 'gi') m
  where p.pronamespace = 'public'::regnamespace and m[1] !~* '\mwhere\M'),
  'N31 nenhuma função faz UPDATE ou DELETE sem WHERE (pg_safeupdate do Supabase)');

-- =====================================================================
-- Relatório
-- =====================================================================
select case when passou then 'ok     ' else 'FALHOU ' end || nome
       || case when not passou then '  →  ' || coalesce(detalhe, '') else '' end
  from teste.resultados order by n;
select '';
select count(*) filter (where passou) || ' de ' || count(*) || ' testes dos avisos passaram.' from teste.resultados;
do $$ begin
  if exists (select 1 from teste.resultados where not passou) then
    raise exception 'Há testes falhando (veja a lista acima).';
  end if;
end $$;
rollback;
