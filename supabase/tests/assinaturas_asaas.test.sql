-- =====================================================================
-- TESTES AUTOMATIZADOS — integração com o Asaas (Etapa 3), regras do banco
-- =====================================================================
-- Migração 20261226120000_assinaturas_asaas. Banco LOCAL, dados fictícios,
-- tudo numa transação desfeita no fim. "Servidor" = papel service_role
-- (é como a Edge Function chama). O Asaas aqui é só o JSON que a API dele
-- devolveria; a conversa de verdade com a API é testada nas Edge Functions.
-- =====================================================================
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
begin;

\ir local/ferramentas_teste.sql

insert into public.permissoes_editor (perfil_id, modulo) values (teste.uid('f1'), 'financeiro');
select teste.guardar('hoje', public.data_cobranca(now())::text);
-- a cobrança como a API do Asaas devolveria (GET /payments/{id})
create function teste.asaas(p_id text, p_status text, p_valor numeric, p_cliente text, p_ref text,
                            p_dia date default null, p_tipo text default 'PIX', p_apagada boolean default false)
returns jsonb language sql as $$
  select jsonb_build_object('object', 'payment', 'id', p_id, 'status', p_status, 'value', p_valor, 'customer', p_cliente,
    'externalReference', p_ref, 'billingType', p_tipo, 'paymentDate', p_dia, 'clientPaymentDate', p_dia, 'deleted', p_apagada) $$;
create function teste.aplicar(p_tipo text, p_pag jsonb) returns text language sql as $$
  select public.integ_aplicar_pagamento(null, p_tipo, p_pag) $$;
grant execute on all functions in schema teste to anon, authenticated, service_role;

-- =====================================================================
-- A. Quem pode chamar
-- =====================================================================
select teste.ok(not exists (
  select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
     and (p.proname like 'integ\_%' or p.proname like '%\_nucleo')
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))),
  'A1 visitante e logado não executam nenhuma função da integração nem os núcleos');
select teste.ok(not has_function_privilege('service_role', 'public.registrar_pagamento_nucleo(uuid,integer,timestamptz,text,text,uuid,text,text,uuid)', 'execute')
            and not has_function_privilege('service_role', 'public.estornar_pagamento_nucleo(uuid,text)', 'execute'),
  'A2 nem o servidor chama os núcleos direto (só pelas funções que conferem a cobrança)');
select teste.ok(has_function_privilege('service_role', 'public.integ_aplicar_pagamento(bigint,text,jsonb)', 'execute'),
  'A3 o servidor (Edge Function) aplica pagamentos conferidos');
select teste.ok(not exists (select 1 from unnest(array['select','insert','update','delete']) p
                             where has_table_privilege('anon', 'public.pendencias_integracao', p)
                                or has_table_privilege('authenticated', 'public.pendencias_integracao', p) and p <> 'select'),
  'A4 pendências: visitante sem acesso; logado só lê (e só com o financeiro)');

-- =====================================================================
-- B. Avisos: o mesmo evento entra uma vez só
-- =====================================================================
set role service_role;
select teste.guardar('ev1', (select id::text from public.integ_receber_evento('evt_1', 'PAYMENT_RECEIVED', '{"payment":{"id":"pay_x"}}')));
select teste.ok((select not novo from public.integ_receber_evento('evt_1', 'PAYMENT_RECEIVED', '{"payment":{"id":"pay_x"}}')),
  'B1 o mesmo aviso reenviado pelo Asaas não entra de novo');
reset role;
select teste.ok((select count(*) = 1 and min(asaas_payment_id) = 'pay_x' and min(estado) = 'pendente'
                 from public.eventos_integracao where evento_id = 'evt_1'),
  'B2 o aviso fica guardado como pendente, com o id da cobrança do Asaas');
set role anon;
select teste.erro($$select * from public.integ_receber_evento('evt_2', 'X', '{}')$$, 'B3 visitante não grava aviso', 'permission denied');
reset role;

-- =====================================================================
-- C. Preparação: responsável, assinatura e cobrança (pelo painel), ligação com o Asaas (servidor)
-- =====================================================================
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('ct', public.salvar_contato_financeiro(null, 'Responsável Fictício', '00000000191', null, '86900000000')::text);
select teste.guardar('a2', public.criar_assinatura(teste.local(2), null, 5000, 1, teste.hoje(), teste.pegar('ct')::uuid)::text);
select teste.guardar('c2', public.criar_cobranca(teste.pegar('a2')::uuid, teste.hoje())::text);
select teste.guardar('a3', public.criar_assinatura(teste.local(3), null, 7000, 1, teste.hoje(), teste.pegar('ct')::uuid)::text);
select teste.guardar('c3', public.criar_cobranca(teste.pegar('a3')::uuid, teste.hoje())::text);
select teste.erro($$select public.registrar_pagamento(teste.pegar('a3')::uuid, 7000, now(), 'pix', 'asaas:pay_falso')$$,
  'C1 o painel não usa chave "asaas:" (fica reservada para a integração)', 'reservadas');
reset role; select teste.sair();

set role service_role;
select teste.ok((public.integ_dados_cobranca(teste.pegar('c2')::uuid) ->> 'valor_centavos')::int = 5000
            and public.integ_dados_cobranca(teste.pegar('c2')::uuid) #>> '{contato,documento}' = '00000000191',
  'C2 o servidor lê os dados da cobrança para mandar ao Asaas');
select public.integ_vincular_cliente(teste.pegar('ct')::uuid, 'cus_1');
select teste.erro($$select public.integ_vincular_cliente(teste.pegar('ct')::uuid, 'cus_outro')$$,
  'C3 um responsável não troca de cliente no Asaas sozinho', 'outro cliente');
select public.integ_vincular_cobranca(teste.pegar('c2')::uuid, 'pay_2', 'https://sandbox.asaas.com/i/pay_2', null, 'pix-copia-e-cola', 'PENDING');
select public.integ_vincular_cobranca(teste.pegar('c3')::uuid, 'pay_3', 'https://sandbox.asaas.com/i/pay_3', null, null, 'PENDING');
select teste.erro($$select public.integ_vincular_cobranca(teste.pegar('c2')::uuid, 'pay_outro', null, null, null, 'PENDING')$$,
  'C4 uma cobrança não troca de cobrança no Asaas sozinha', 'outra cobrança');
select teste.erro($$select public.integ_vincular_cobranca(teste.pegar('c3')::uuid, 'pay_3', 'javascript:alert(1)', null, null, 'PENDING')$$,
  'C5 link que não é https é recusado (a equipe nunca recebe um link perigoso)', 'só https');
reset role;

-- =====================================================================
-- D. Pagamento confirmado pela API: conferências e idempotência
-- =====================================================================
set role service_role;
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_2', 'RECEIVED', 49.99, 'cus_1', teste.pegar('c2'))) = 'revisao',
  'D1 valor diferente (R$ 49,99 × R$ 50,00): NÃO libera, vai para revisão');
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_2', 'RECEIVED', 50, 'cus_outro', teste.pegar('c2'))) = 'revisao',
  'D2 cliente diferente: NÃO libera');
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_2', 'RECEIVED', 50, 'cus_1', teste.pegar('c3'))) = 'revisao',
  'D3 referência externa de outra cobrança: NÃO libera');
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_nao_existe', 'RECEIVED', 50, 'cus_1', null)) = 'revisao',
  'D4 cobrança do Asaas que não é nossa: revisão');
reset role;
select teste.ok((select count(*) from public.pagamentos) = 0, 'D5 nenhuma das tentativas erradas criou pagamento');
select teste.ok(not public.local_coberto_em(teste.local(2), teste.hoje()), 'D6 sem pagamento válido o Local 02 continua sem cobertura');

set role service_role;
select teste.ok(teste.aplicar('PAYMENT_CONFIRMED', teste.asaas('pay_2', 'CONFIRMED', 50, 'cus_1', teste.pegar('c2'), teste.hoje(), 'BOLETO')) = 'pago',
  'D7 tudo confere: o pagamento é registrado');
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_2', 'RECEIVED', 50, 'cus_1', teste.pegar('c2'), teste.hoje(), 'BOLETO')) = 'ja_registrado',
  'D8 PAYMENT_RECEIVED da mesma cobrança depois do CONFIRMED: conta uma vez só');
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_2', 'RECEIVED', 50, 'cus_1', teste.pegar('c2'), teste.hoje() - 1, 'BOLETO')) = 'ja_registrado',
  'D9 mesmo com outra data informada, não credita de novo');
reset role;
select teste.ok((select count(*) = 1 and min(origem) = 'asaas' and min(chave_idempotencia) = 'asaas:pay_2'
                        and min(tipo_periodo) = 'primeira' and min(forma) = 'boleto' and min(registrado_por::text) is null
                   from public.pagamentos where assinatura_id = teste.pegar('a2')::uuid),
  'D10 um pagamento só, origem Asaas, 1º período, forma boleto');
select teste.ok((select status = 'paga' and asaas_status = 'RECEIVED' from public.cobrancas where id = teste.pegar('c2')::uuid),
  'D11 a cobrança fica paga e guarda a situação do Asaas');
select teste.ok(teste.venc('a2') = teste.mais1(teste.hoje()), 'D12 o vencimento anda um período (mesma regra do painel)');
select teste.ok(exists (select 1 from public.auditoria_financeira where entidade = 'pagamentos' and acao = 'integracao_pagamento_asaas'
                          and papel = 'service_role' and motivo like 'Confirmado pela API do Asaas%'),
  'D13 a auditoria registra que foi a integração (servidor), com o motivo');
select teste.ok((select count(*) from public.pendencias_integracao where resolvida_em is null) = 4
            and (select count(*) from public.pendencias_integracao where tipo = 'valor_diferente') = 1,
  'D14 as tentativas erradas viraram 4 pendências para uma pessoa');
set role service_role;
select teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_nao_existe', 'RECEIVED', 50, 'cus_1', null));
reset role;
select teste.ok((select count(*) from public.pendencias_integracao where tipo = 'cobranca_desconhecida') = 1,
  'D15 o mesmo aviso repetido não abre a mesma pendência duas vezes');

-- a data do pagamento: dia anterior = meio-dia em Fortaleza; hoje = agora (nunca no futuro)
select teste.ok(public.integ_momento_pagamento(jsonb_build_object('paymentDate', teste.hoje() - 1))
                = ((teste.hoje() - 1)::text || ' 12:00')::timestamp at time zone 'America/Fortaleza'
            and public.integ_momento_pagamento(jsonb_build_object('paymentDate', teste.hoje())) <= now(),
  'D16 data do pagamento: ontem = meio-dia de Fortaleza; hoje nunca fica no futuro');

-- =====================================================================
-- E. Estornos, contestação, cobrança apagada e vencida
-- =====================================================================
set role service_role;
select teste.ok(teste.aplicar('PAYMENT_PARTIALLY_REFUNDED', teste.asaas('pay_2', 'RECEIVED', 50, 'cus_1', teste.pegar('c2'))) = 'revisao',
  'E1 estorno parcial: não mexe no período sozinho, vai para revisão');
reset role;
select teste.ok((select revisao_pendente from public.assinaturas where id = teste.pegar('a2')::uuid)
            and teste.venc('a2') = teste.mais1(teste.hoje()), 'E2 estorno parcial marca a assinatura para conferir e mantém o vencimento');
set role service_role;
select teste.ok(teste.aplicar('PAYMENT_CHARGEBACK_REQUESTED', teste.asaas('pay_2', 'CHARGEBACK_REQUESTED', 50, 'cus_1', teste.pegar('c2'))) = 'revisao',
  'E3 contestação (chargeback): revisão, sem tirar o período ainda');
select teste.ok(teste.aplicar('PAYMENT_REFUNDED', teste.asaas('pay_2', 'REFUNDED', 50, 'cus_1', teste.pegar('c2'))) = 'estornado',
  'E4 estorno total confirmado pela API: estorna o pagamento');
select teste.ok(teste.aplicar('PAYMENT_REFUNDED', teste.asaas('pay_2', 'REFUNDED', 50, 'cus_1', teste.pegar('c2'))) = 'atualizada',
  'E5 o mesmo estorno de novo não faz nada a mais');
reset role;
select teste.ok((select estornado_em is not null from public.pagamentos where chave_idempotencia = 'asaas:pay_2')
            and teste.venc('a2') = teste.hoje()
            and (select status from public.cobrancas where id = teste.pegar('c2')::uuid) = 'estornada',
  'E6 depois do estorno o vencimento volta ao de antes e a cobrança fica "estornada"');

set role service_role;
select teste.ok(teste.aplicar('PAYMENT_OVERDUE', teste.asaas('pay_3', 'OVERDUE', 70, 'cus_1', teste.pegar('c3'))) = 'vencida',
  'E7 cobrança vencida no Asaas fica "vencida" aqui (sem tirar nem dar nada)');
select teste.ok(teste.aplicar('PAYMENT_DELETED', teste.asaas('pay_3', 'OVERDUE', 70, 'cus_1', teste.pegar('c3'), null, 'PIX', true)) = 'cancelada',
  'E8 cobrança apagada no Asaas: aqui vira "cancelada" (não é estorno de dinheiro)');
select teste.ok(teste.aplicar('PAYMENT_RESTORED', teste.asaas('pay_3', 'PENDING', 70, 'cus_1', teste.pegar('c3'))) = 'reaberta',
  'E9 cobrança restaurada no Asaas volta a pendente');
reset role;

-- pagamento de uma assinatura que foi cancelada no meio do caminho
select teste.login('f1', 'aal2'); set role authenticated;
select public.cancelar_assinatura(teste.pegar('a3')::uuid, 'teste: desistiu');
reset role; select teste.sair();
set role service_role;
select teste.ok(teste.aplicar('PAYMENT_RECEIVED', teste.asaas('pay_3', 'RECEIVED', 70, 'cus_1', teste.pegar('c3'), teste.hoje())) = 'revisao',
  'E10 dinheiro de uma cobrança já cancelada: não reativa, vai para revisão com o motivo');
reset role;
select teste.ok((select detalhe like '%não pôde ser registrado%' from public.pendencias_integracao where tipo = 'pagamento_recusado'),
  'E11 a pendência explica por que o pagamento não entrou');

-- =====================================================================
-- F. Falhas, nova tentativa e fila
-- =====================================================================
set role service_role;
select public.integ_falha_evento(teste.pegar('ev1')::bigint, 'tempo esgotado ao consultar o Asaas');
reset role;
select teste.ok((select estado = 'erro' and tentativas = 1 and proxima_tentativa > now() from public.eventos_integracao where id = teste.pegar('ev1')::bigint),
  'F1 falha: o aviso fica "erro", com nova tentativa marcada (não é descartado)');
update public.eventos_integracao set proxima_tentativa = now() - interval '1 second' where id = teste.pegar('ev1')::bigint;
set role service_role;
select teste.ok(exists (select 1 from public.integ_eventos_para_reprocessar() where id = teste.pegar('ev1')::bigint),
  'F2 quando a espera acaba, o aviso volta para a fila');
select public.integ_falha_evento(teste.pegar('ev1')::bigint, 'falhou de novo') from generate_series(1, 9);
reset role;
select teste.ok((select estado = 'revisao' and tentativas = 10 from public.eventos_integracao where id = teste.pegar('ev1')::bigint)
            and exists (select 1 from public.pendencias_integracao where tipo = 'evento_sem_solucao'),
  'F3 depois de 10 falhas o aviso vai para uma pessoa (pendência), sem loop infinito');
select teste.ok((select max(extract(epoch from proxima_tentativa - now())) <= 6 * 3600 + 5 from public.eventos_integracao where id = teste.pegar('ev1')::bigint),
  'F4 a espera entre tentativas cresce mas tem limite (6 horas)');

-- =====================================================================
-- G. Geração automática das cobranças do ciclo
-- =====================================================================
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('a4', public.criar_assinatura(teste.local(4), null, 6000, 1, teste.hoje() + 5, teste.pegar('ct')::uuid)::text);
select teste.guardar('a5', public.criar_assinatura(teste.local(5), null, 6000, 1, teste.hoje() + 30, teste.pegar('ct')::uuid)::text);
select teste.guardar('a6', public.criar_assinatura(teste.local(6), null, 6000, 1, teste.hoje(), teste.pegar('ct')::uuid)::text);
select public.registrar_pagamento(teste.pegar('a6')::uuid, 6000, now(), 'pix', 'pag-teste-a6');
select teste.guardar('a7', public.criar_assinatura(teste.local(7), null, 6000, 1, teste.hoje() + 2)::text);   -- sem responsável
reset role; select teste.sair();
-- a6 "venceu há 20 dias" (suspensa)
update public.assinaturas set inicio = teste.hoje() - 60, vence_em = teste.hoje() - 20 where id = teste.pegar('a6')::uuid;
set role service_role;
select teste.guardar('geradas', (select count(*)::text from public.integ_gerar_cobrancas_ciclo(10)));
select teste.guardar('geradas2', (select count(*)::text from public.integ_gerar_cobrancas_ciclo(10)));
reset role;
select teste.ok(exists (select 1 from public.cobrancas where assinatura_id = teste.pegar('a4')::uuid and vencimento = teste.hoje() + 5 and valor_centavos = 6000),
  'G1 assinatura que vence em 5 dias ganha a cobrança do ciclo, com o preço atual');
select teste.ok(not exists (select 1 from public.cobrancas where assinatura_id = teste.pegar('a5')::uuid),
  'G2 quem vence só daqui a 30 dias ainda não ganha cobrança');
select teste.ok(not exists (select 1 from public.cobrancas where assinatura_id = teste.pegar('a6')::uuid),
  'G3 assinatura suspensa NÃO acumula mensalidade (renova pelo painel)');
select teste.ok(not exists (select 1 from public.cobrancas where assinatura_id = teste.pegar('a7')::uuid),
  'G4 sem responsável financeiro não gera cobrança');
select teste.ok(teste.pegar('geradas2') = '0', 'G5 rodar de novo não gera o mesmo ciclo duas vezes', teste.pegar('geradas'));

-- =====================================================================
-- H. Painel: pendências
-- =====================================================================
select teste.login('e1', 'aal1'); set role authenticated;
select teste.erro($$select * from public.fin_pendencias_integracao()$$, 'H1 editor sem financeiro não vê as pendências', 'Sem permissão financeira');
reset role; select teste.sair();
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok((select count(*) from public.fin_pendencias_integracao()) >= 6, 'H2 o financeiro vê as pendências abertas');
select teste.guardar('pend', (select min(id)::text from public.fin_pendencias_integracao()));
select teste.erro($$select public.fin_resolver_pendencia(teste.pegar('pend')::bigint, '')$$, 'H3 resolver exige dizer o que foi feito', 'Diga o que foi feito');
select public.fin_resolver_pendencia(teste.pegar('pend')::bigint, 'teste: conferido no Asaas');
select teste.ok(not exists (select 1 from public.fin_pendencias_integracao() where id = teste.pegar('pend')::bigint),
  'H4 pendência resolvida sai da lista');
select teste.ok((select count(*) from public.fin_cobrancas_integracao() where link_pagamento like 'https://sandbox.asaas.com/%') = 2,
  'H5 o painel lê os links de pagamento do Asaas');
reset role; select teste.sair();
select teste.ok(exists (select 1 from public.auditoria_financeira where acao = 'resolver_pendencia_integracao' and motivo = 'teste: conferido no Asaas'),
  'H6 resolver a pendência fica na auditoria');
select teste.ok(not exists (
  select 1 from pg_proc p
  cross join lateral regexp_matches(p.prosrc, '((?:update|delete\s+from)\s+public\.[a-z_]+[^;]*;)', 'gi') m
  where p.pronamespace = 'public'::regnamespace and m[1] !~* '\mwhere\M'),
  'H7 nenhuma função faz UPDATE ou DELETE sem WHERE (pg_safeupdate do Supabase)');

-- =====================================================================
-- Relatório
-- =====================================================================
select case when passou then 'ok     ' else 'FALHOU ' end || nome
       || case when not passou then '  →  ' || coalesce(detalhe, '') else '' end
  from teste.resultados order by n;
select '';
select count(*) filter (where passou) || ' de ' || count(*) || ' testes da integração passaram.' from teste.resultados;
do $$ begin
  if exists (select 1 from teste.resultados where not passou) then
    raise exception 'Há testes falhando (veja a lista acima).';
  end if;
end $$;
rollback;
