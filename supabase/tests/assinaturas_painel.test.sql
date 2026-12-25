-- =====================================================================
-- TESTES AUTOMATIZADOS — painel financeiro (Etapa 2)
-- =====================================================================
-- Rodam no banco LOCAL (scripts/testar-banco-local.sh), depois das migrações
-- 20261219120000_assinaturas_base e 20261220120000_assinaturas_painel.
-- Tudo numa transação desfeita no fim. Mesmas pessoas e locais fictícios
-- de assinaturas.test.sql (a1 admin com código, e1 editor sem financeiro,
-- f1/f2 financeiro com/sem código; locais 1–18 publicados, 19 rascunho, 20 inativo).
-- =====================================================================
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
begin;

\ir local/ferramentas_teste.sql

insert into public.permissoes_editor (perfil_id, modulo) values (teste.uid('f1'), 'financeiro');
select teste.guardar('hoje', public.data_cobranca(now())::text);
create function teste.situacao(n integer, d date default null) returns text language sql as $$
  select s.situacao from public.fin_situacao_locais(d) s where s.local_id = teste.local(n) $$;
create function teste.oculto(n integer, d date default null) returns boolean language sql as $$
  select s.ficaria_oculto from public.fin_situacao_locais(d) s where s.local_id = teste.local(n) $$;
grant execute on all functions in schema teste to anon, authenticated, service_role;

-- =====================================================================
-- P. Permissões das funções do painel
-- =====================================================================
select teste.ok(not exists (
  select 1 from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and (p.proname like 'fin\_%' or p.proname in ('local_coberto_em','operacao_inicio','operacao_fim','exigir_financeiro_leitura'))
    and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('public', p.oid, 'execute'))),
  'P1 visitante não executa nenhuma função do painel');
select teste.ok(not exists (
  select 1 from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('local_coberto_em','operacao_inicio','operacao_fim','exigir_financeiro_leitura')
    and has_function_privilege('authenticated', p.oid, 'execute')),
  'P2 logado não executa as funções internas (regra de cobertura, chaves de operação)');
select teste.ok(not exists (
  select 1 from unnest(array['select','insert','update','delete','truncate']) p
  where has_table_privilege('anon', 'public.operacoes_financeiras', p)
     or has_table_privilege('authenticated', 'public.operacoes_financeiras', p)),
  'P3 ninguém pela API lê ou grava a tabela de chaves de operação');
set role anon;
select teste.erro($$select * from public.fin_situacao_locais()$$, 'P4 visitante não lê a situação dos locais', 'permission denied');
select teste.erro($$select public.fin_resumo(current_date, current_date)$$, 'P5 visitante não lê o resumo', 'permission denied');
reset role;
select teste.login('e1', 'aal1'); set role authenticated;
select teste.erro($$select * from public.fin_situacao_locais()$$, 'P6 editor sem financeiro não lê a situação', 'Sem permissão financeira');
select teste.erro($$select * from public.fin_cobrancas()$$, 'P7 editor sem financeiro não lê as cobranças', 'Sem permissão financeira');
select teste.erro($$select public.fin_conceder_cortesia('chave-e1-00001', teste.local(1), 10, 'tentativa')$$,
                  'P8 editor sem financeiro não usa as funções com chave', 'Sem permissão financeira');
reset role; select teste.sair();
select teste.ok((select count(*) from public.operacoes_financeiras) = 0,
                'P9 tentativa sem permissão não grava chave de operação');
select teste.login('f1', 'aal1'); set role authenticated;
select teste.erro($$select public.fin_resumo(current_date, current_date)$$, 'P10 financeiro sem o código do celular não lê o resumo', 'Sem permissão financeira');
reset role; select teste.sair();

-- =====================================================================
-- S. Situação de cada local (cobrança DESLIGADA, como na produção)
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select public.definir_isencao(teste.local(1), true, 'teste: serviço público');
select public.fin_conceder_cortesia('chave-cort-l03', teste.local(3), 10, 'teste: cortesia');
select teste.guardar('s4', public.fin_criar_assinatura('chave-ass-l04', teste.local(4), null, 5000, 1, teste.hoje())::text);
select teste.guardar('s5', public.fin_criar_assinatura('chave-ass-l05', teste.local(5), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s5')::uuid, 5000, now(), 'pix', 'pag-painel-l05');
select teste.guardar('s6', public.fin_criar_assinatura('chave-ass-l06', teste.local(6), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s6')::uuid, 5000, now(), 'pix', 'pag-painel-l06');
select teste.guardar('s7', public.fin_criar_assinatura('chave-ass-l07', teste.local(7), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s7')::uuid, 5000, now(), 'pix', 'pag-painel-l07');
select teste.guardar('s8', public.fin_criar_assinatura('chave-ass-l08', teste.local(8), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s8')::uuid, 5000, now(), 'pix', 'pag-painel-l08');
select public.cancelar_assinatura(teste.pegar('s8')::uuid, 'teste: desistiu');
reset role; select teste.sair();
-- "envelhece" os vencimentos (dono do banco, só no teste)
update public.assinaturas set inicio = teste.hoje() - 60, vence_em = teste.hoje() - 2 where id = teste.pegar('s6')::uuid;
update public.assinaturas set inicio = teste.hoje() - 60, vence_em = teste.hoje() - 10 where id = teste.pegar('s7')::uuid;

select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.situacao(1) = 'isento' and not teste.oculto(1), 'S1 isento: situação "isento", não ficaria oculto');
select teste.ok(teste.situacao(2) = 'sem_assinatura' and teste.oculto(2), 'S2 publicado sem assinatura ficaria oculto se a cobrança fosse ligada');
select teste.ok(teste.situacao(3) = 'cortesia' and not teste.oculto(3), 'S3 cortesia em vigor: coberto');
select teste.ok(teste.situacao(4) = 'aguardando_pagamento' and teste.oculto(4), 'S4 assinatura paga sem pagamento: "aguardando pagamento" e ficaria oculto');
select teste.ok(teste.situacao(5) = 'em_dia' and not teste.oculto(5), 'S5 paga e em dia');
select teste.ok(teste.situacao(6) = 'em_tolerancia' and not teste.oculto(6), 'S6 venceu há 2 dias: em tolerância, ainda coberto');
select teste.ok(teste.situacao(7) = 'suspensa' and teste.oculto(7), 'S7 venceu há 10 dias: suspensa, ficaria oculto');
select teste.ok(teste.situacao(8) = 'cancelada_no_periodo' and not teste.oculto(8), 'S8 cancelada: continua coberta até o fim do período pago');
select teste.ok(teste.situacao(19) = 'sem_assinatura' and not teste.oculto(19), 'S9 rascunho não conta como oculto pela cobrança (já não aparece)');
select teste.ok((select bool_and(visivel) from public.fin_situacao_locais() where local_status = 'publicado'),
                'S10 com a cobrança DESLIGADA, todos os publicados aparecem (o painel diz a verdade sobre o site)');
select teste.ok(teste.situacao(8, teste.hoje() + 60) = 'encerrada' and teste.oculto(8, teste.hoje() + 60),
                'S11 simulação numa data futura: a cancelada vira "encerrada" e ficaria oculta');
select teste.ok(teste.oculto(3, teste.hoje() + 20) and not teste.oculto(3, teste.hoje() + 10),
                'S12 simulação respeita a tolerância (cortesia de 10 dias: coberta até o dia 13, oculta no dia 20)');
select teste.ok((select count(*) from public.fin_situacao_locais()) = 20, 'S13 a lista traz todos os locais (publicados, rascunhos e inativos)');
reset role; select teste.sair();

-- A regra da simulação é a MESMA do site: liga a cobrança e compara
select teste.login('a1', 'aal2'); set role authenticated;
-- locais 4 (paga sem pagamento) e 7 (suspensa) somem na ativação: desde 25/12 é
-- preciso confirmar o número da prévia (migração 20261225120000_assinaturas_transicao)
select public.ativacao_comercial_inicial('teste: ativar para comparar',
  (select count(*)::int from public.fin_previa_ativacao() where na_ativacao = 'sumiria'));
reset role; select teste.sair();
set role anon;
select teste.guardar('visiveis_site', (select string_agg(id::text, ',' order by id) from public.locais));
reset role;
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.pegar('visiveis_site') =
                (select string_agg(local_id::text, ',' order by local_id) from public.fin_situacao_locais() where visivel),
                'S14 com a cobrança ligada, o que o painel diz que aparece = o que o visitante vê pela API');
reset role; select teste.sair();
select teste.login('a1', 'aal2'); set role authenticated;
select public.desligar_cobranca('teste: desligar de novo');
reset role; select teste.sair();

-- =====================================================================
-- I. Chaves de operação (clique duplo e reenvio)
-- =====================================================================
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('k1a', public.fin_conceder_cortesia('chave-cort-l19', teste.local(19), 15, 'teste: clique duplo')::text);
select teste.guardar('k1b', public.fin_conceder_cortesia('chave-cort-l19', teste.local(19), 15, 'teste: clique duplo')::text);
reset role;
select teste.ok(teste.pegar('k1a') = teste.pegar('k1b')
            and (select vence_em from public.assinaturas where id = teste.pegar('k1a')::uuid) = teste.hoje() + 15,
                'I1 cortesia com clique duplo: vale uma vez (15 dias, não 30)');
set role authenticated;
select teste.erro($$select public.fin_conceder_cortesia('chave-cort-l19', teste.local(19), 30, 'teste: outros dados')$$,
                  'I2 a mesma chave com outros dados dá erro', 'outros dados');
select teste.guardar('c1', public.fin_criar_cobranca('chave-cob-s5-1', teste.pegar('s5')::uuid, teste.hoje() + 30)::text);
select teste.guardar('c2', public.fin_criar_cobranca('chave-cob-s5-1', teste.pegar('s5')::uuid, teste.hoje() + 30)::text);
select teste.guardar('ct1', public.fin_salvar_contato('chave-contato-1', null, 'Responsável Fictício', '12345678901', null, null)::text);
select teste.guardar('ct2', public.fin_salvar_contato('chave-contato-1', null, 'Responsável Fictício', '12345678901', null, null)::text);
select teste.guardar('s4b', public.fin_criar_assinatura('chave-ass-l04', teste.local(4), null, 5000, 1, teste.hoje())::text);
select teste.guardar('pl1', public.fin_salvar_plano('chave-plano-1', null, 'Mensal fictício', null, 4000, 1, true)::text);
select teste.guardar('pl2', public.fin_salvar_plano('chave-plano-1', null, 'Mensal fictício', null, 4000, 1, true)::text);
select teste.erro($$select public.fin_conceder_cortesia('chave-cort-l10', teste.local(10), 10, '')$$,
                  'I3 (preparação) operação que falha no meio', 'motivo');
reset role;
select teste.ok(teste.pegar('c1') = teste.pegar('c2')
            and (select count(*) from public.cobrancas where assinatura_id = teste.pegar('s5')::uuid) = 1,
                'I4 cobrança com clique duplo: uma cobrança só');
select teste.ok(teste.pegar('ct1') = teste.pegar('ct2') and (select count(*) from public.contatos_financeiros) = 1,
                'I5 responsável com clique duplo: um cadastro só');
select teste.ok(teste.pegar('s4b') = teste.pegar('s4'),
                'I6 assinatura reenviada com a mesma chave devolve a mesma (sem erro de "já tem assinatura")');
select teste.ok(teste.pegar('pl1') = teste.pegar('pl2') and (select count(*) from public.planos) = 1,
                'I7 plano com clique duplo: um plano só');
select teste.ok(not exists (select 1 from public.operacoes_financeiras where chave = 'chave-cort-l10'),
                'I8 operação que falhou não deixa a chave presa (dá para tentar de novo)');
select teste.ok(not exists (select 1 from public.operacoes_financeiras
                             where resultado like '%12345678901%' or parametros_hash like '%Fictício%'),
                'I9 a tabela de chaves guarda só um resumo (hash), sem CPF nem nome');

-- =====================================================================
-- V. Vincular responsável a vários estabelecimentos
-- =====================================================================
set role authenticated;
select public.fin_vincular_contato(teste.pegar('s5')::uuid, teste.pegar('ct1')::uuid, 'teste: mesmo dono');
select public.fin_vincular_contato(teste.pegar('s6')::uuid, teste.pegar('ct1')::uuid, 'teste: mesmo dono');
select public.fin_vincular_contato(teste.pegar('s6')::uuid, teste.pegar('ct1')::uuid, 'teste: repetido');
select teste.ok((select count(*) from public.fin_situacao_locais() where contato_id = teste.pegar('ct1')::uuid) = 2
            and (select contato_nome from public.fin_situacao_locais() where local_id = teste.local(5)) = 'Responsável Fictício',
                'V1 um responsável com dois estabelecimentos; o painel mostra o nome dele');
select teste.erro($$select public.fin_vincular_contato(teste.pegar('s5')::uuid, gen_random_uuid(), 'x')$$,
                  'V2 responsável inexistente é recusado', 'não encontrado');
reset role; select teste.sair();
select teste.ok((select count(*) from public.auditoria_financeira where acao = 'vincular_contato') = 2,
                'V3 vincular fica na auditoria (o repetido não grava nada)');
select teste.login('e1', 'aal1'); set role authenticated;
select teste.erro($$select public.fin_vincular_contato(teste.pegar('s7')::uuid, teste.pegar('ct1')::uuid, 'x')$$,
                  'V4 editor sem financeiro não vincula responsável', 'Sem permissão financeira');
reset role; select teste.sair();

-- =====================================================================
-- R. Resumo e cobranças (valores calculados pelo banco)
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('c_venc', public.fin_criar_cobranca('chave-cob-s6-1', teste.pegar('s6')::uuid, teste.hoje() + 5)::text);
select public.estornar_pagamento((select id from public.pagamentos where chave_idempotencia = 'pag-painel-l07'), 'teste: estorno');
reset role; select teste.sair();
update public.cobrancas set vencimento = teste.hoje() - 3 where id = teste.pegar('c_venc')::uuid;
select teste.login('f1', 'aal2'); set role authenticated;
select teste.guardar('resumo', public.fin_resumo(teste.hoje(), teste.hoje())::text);
reset role;
select teste.ok((teste.pegar('resumo')::jsonb ->> 'recebido_centavos')::int = 15000
            and (teste.pegar('resumo')::jsonb ->> 'pagamentos_no_periodo')::int = 3,
                'R1 recebido = só pagamentos confirmados e não estornados do período (3 × R$ 50)');
select teste.ok((teste.pegar('resumo')::jsonb ->> 'estornado_centavos')::int = 5000, 'R2 estornado no período aparece separado');
select teste.ok((teste.pegar('resumo')::jsonb ->> 'a_receber_centavos')::int = 5000
            and (teste.pegar('resumo')::jsonb ->> 'vencido_centavos')::int = 5000,
                'R3 a receber (no prazo) e vencido separados');
select teste.ok((teste.pegar('resumo')::jsonb ->> 'cobranca_ativa')::boolean = false, 'R4 o resumo informa o interruptor (desligado)');
set role authenticated;
select teste.ok((select situacao from public.fin_cobrancas() where cobranca_id = teste.pegar('c_venc')::uuid) = 'vencida'
            and (select status from public.fin_cobrancas() where cobranca_id = teste.pegar('c_venc')::uuid) = 'pendente',
                'R5 cobrança pendente com vencimento passado aparece como "vencida" (calculado pelo banco)');
select teste.erro($$select public.fin_resumo(current_date, current_date - 1)$$, 'R6 período invertido é recusado', 'Período inválido');
reset role; select teste.sair();

-- =====================================================================
-- Relatório
-- =====================================================================
select case when passou then 'ok     ' else 'FALHOU ' end || nome
       || case when not passou then '  →  ' || coalesce(detalhe, '') else '' end
  from teste.resultados order by n;
select '';
select count(*) filter (where passou) || ' de ' || count(*) || ' testes do painel passaram.' from teste.resultados;
do $$ begin
  if exists (select 1 from teste.resultados where not passou) then
    raise exception 'Há testes falhando (veja a lista acima).';
  end if;
end $$;
rollback;
