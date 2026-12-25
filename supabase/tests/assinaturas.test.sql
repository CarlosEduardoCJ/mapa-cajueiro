-- =====================================================================
-- TESTES AUTOMATIZADOS — assinaturas (Etapa 1, revisão de 19/12/2026)
-- =====================================================================
-- Rodam no banco LOCAL (scripts/testar-banco-local.sh), depois da
-- migração 20261219120000_assinaturas_base e dos dados fictícios.
-- Tudo acontece dentro de uma transação que é DESFEITA no fim (rollback):
-- o banco termina como começou. Os testes de concorrência (duas sessões
-- ao mesmo tempo) ficam em assinaturas_concorrencia.sh.
--
-- Pessoas fictícias (01_dados_ficticios.sql):
--   a1 = admin com código no celular      a2 = admin sem código
--   e1 = editor de locais (sem financeiro) f1 = editor financeiro com código
--   f2 = editor financeiro sem código
-- Locais fictícios: 1–14 estabelecimentos, 15–18 pontos turísticos,
-- 19 rascunho, 20 inativo (os dois estabelecimentos).
-- "aal2" = entrou com senha + código do celular; "aal1" = só senha.
-- Datas: "hoje" = data em Fortaleza; FC = fim da cortesia de transição (hoje + 30).
-- Os testes das correções da revisão têm o número do item: [R1] … [R8].
-- =====================================================================
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
begin;

-- ---------- ferramentas de teste ----------
create schema teste;
create table teste.resultados (n serial primary key, nome text not null, passou boolean not null, detalhe text);
create table teste.ctx (chave text primary key, valor text);

create function teste.ok(p_passou boolean, p_nome text, p_detalhe text default null) returns void
language sql as $$ insert into teste.resultados (nome, passou, detalhe) values (p_nome, coalesce(p_passou, false), p_detalhe) $$;

-- Espera que o comando DÊ ERRO (e, se informado, que a mensagem tenha o trecho)
create function teste.erro(p_sql text, p_nome text, p_trecho text default null) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    insert into teste.resultados (nome, passou, detalhe)
    values (p_nome, p_trecho is null or sqlerrm ilike '%' || p_trecho || '%', sqlerrm);
    return;
  end;
  insert into teste.resultados (nome, passou, detalhe) values (p_nome, false, 'deveria ter dado erro, mas funcionou');
end $$;

-- "Login" simulado, igual ao que o Supabase faz com o token
create function teste.login(p_quem text, p_aal text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p_quem, 'role', 'authenticated', 'aal', p_aal)::text, false)
$$;
create function teste.sair() returns void language sql as $$ select set_config('request.jwt.claims', '', false) $$;
create function teste.uid(p_quem text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000000000' || p_quem)::uuid $$;
create function teste.local(n integer) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid $$;
create function teste.guardar(k text, v text) returns void language sql as $$
  insert into teste.ctx values (k, v) on conflict (chave) do update set valor = excluded.valor $$;
create function teste.pegar(k text) returns text language sql stable as $$ select valor from teste.ctx where chave = k $$;
create function teste.hoje() returns date language sql stable as $$ select teste.pegar('hoje')::date $$;
create function teste.fc() returns date language sql stable as $$ select teste.hoje() + 30 $$;
-- data + 1 mês mantendo o dia da própria data
create function teste.mais1(d date) returns date language sql stable as $$ select public.somar_meses(d, 1, extract(day from d)::int) $$;
create function teste.venc(k text) returns date language sql stable as $$
  select vence_em from public.assinaturas where id = teste.pegar(k)::uuid $$;
create function teste.pag(chave text) returns public.pagamentos language sql stable as $$
  select * from public.pagamentos where chave_idempotencia = chave $$;

grant usage on schema teste to anon, authenticated, service_role;
grant all on all tables in schema teste to anon, authenticated, service_role;
grant all on all sequences in schema teste to anon, authenticated, service_role;
grant execute on all functions in schema teste to anon, authenticated, service_role;

-- ---------- preparação ----------
insert into public.permissoes_editor (perfil_id, modulo) values
  (teste.uid('f1'), 'financeiro'), (teste.uid('f2'), 'financeiro');
select teste.guardar('hoje', public.data_cobranca(now())::text);

-- =====================================================================
-- A. Interruptor desligado = site igual ao de hoje
-- =====================================================================
select teste.ok((select not ativa and ativacao_comercial_em is null from public.cobranca_config),
                'A1 o interruptor geral começa DESLIGADO e a ativação comercial nunca foi feita');
select teste.ok((select tolerancia_dias = 3 and fuso = 'America/Fortaleza' and cortesia_transicao_dias = 30 from public.cobranca_config),
                'A2 padrões aprovados: 3 dias de tolerância, fuso America/Fortaleza, cortesia de 30 dias');
set role anon;
select teste.ok((select count(*) from public.locais) = 18, 'A3 visitante vê os 18 publicados (rascunho e inativo continuam escondidos)');
select teste.ok((select count(*) from public.marcadores) = 17, 'A4 marcador desativado no mapa continua escondido');
select teste.ok((select count(*) from public.fotos) = 36 and (select count(*) from public.locais_traducoes) = 36,
                'A5 visitante vê as fotos e traduções só dos publicados');
reset role;

-- =====================================================================
-- B. Segurança: permissões e quem pode o quê
-- =====================================================================
select teste.ok(not exists (
  select 1 from unnest(array['cobranca_config','planos','contatos_financeiros','isencoes_cobranca','assinaturas','cobrancas',
                             'pagamentos','eventos_integracao','auditoria_financeira']) t
  cross join unnest(array['select','insert','update','delete','truncate','references','trigger']) p
  where has_table_privilege('anon', 'public.' || t, p)),
  'B1 visitante (anon) não tem NENHUMA permissão nas tabelas financeiras');
select teste.ok(not exists (
  select 1 from unnest(array['cobranca_config','planos','contatos_financeiros','isencoes_cobranca','assinaturas','cobrancas',
                             'pagamentos','eventos_integracao','auditoria_financeira']) t
  cross join unnest(array['insert','update','delete','truncate']) p
  where has_table_privilege('authenticated', 'public.' || t, p) or has_table_privilege('service_role', 'public.' || t, p)),
  'B2 ninguém pela API grava direto nas tabelas financeiras (só pelas funções)');
select teste.ok(not exists (
  select 1 from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('financeiro_ok','data_cobranca','somar_meses','local_visivel_em','mascarar_dados_pessoais','auditar',
                      'auditar_financeiro','bloquear_auditoria','exigir_financeiro','salvar_plano',
                      'salvar_contato_financeiro','criar_assinatura','conceder_cortesia','criar_cobranca','registrar_pagamento',
                      'estornar_pagamento','cancelar_assinatura','alterar_vencimento','alterar_valor_assinatura','definir_isencao',
                      'ativacao_comercial_inicial','desligar_cobranca','religar_cobranca','registrar_evento_integracao')
    and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('public', p.oid, 'execute'))),
  'B3 visitante não executa nenhuma função financeira');
select teste.ok(has_function_privilege('anon', 'public.local_visivel_publico(uuid)', 'execute'),
                'B4 visitante executa só a regra de visibilidade (que responde apenas sim/não)');
select teste.ok(not exists (
  select 1 from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('data_cobranca','somar_meses','local_visivel_em','mascarar_dados_pessoais','auditar','auditar_financeiro',
                      'bloquear_auditoria','exigir_financeiro','registrar_evento_integracao')
    and has_function_privilege('authenticated', p.oid, 'execute')),
  'B5 logado não executa as funções internas (auditoria, regra por data, integração)');
select teste.ok(has_function_privilege('service_role', 'public.registrar_evento_integracao(text,text,text,jsonb)', 'execute'),
                'B6 só o servidor (service_role) registra eventos de integração');
select teste.ok(not has_sequence_privilege('anon', 'public.auditoria_financeira_id_seq', 'usage')
                and not has_sequence_privilege('authenticated', 'public.auditoria_financeira_id_seq', 'usage'),
                'B7 sequências internas fechadas para a API');

-- [R3] a tabela "locais" (que o visitante lê inteira pela API) não tem nada financeiro
select teste.ok(not exists (select 1 from information_schema.columns
                             where table_schema = 'public' and table_name = 'locais'
                               and column_name ~ '(isen|financ|cobran|assinat)'),
                'R3a "locais" não tem coluna de isenção, cobrança ou assinatura (nada a expor pela API)');
set role anon;
select teste.erro($$select motivo_isencao from public.locais$$, 'R3b visitante não consegue pedir o motivo da isenção', 'does not exist');
select teste.erro($$select * from public.isencoes_cobranca$$, 'R3c visitante não lê a tabela de isenções', 'permission denied');
reset role;

-- [R2] antes da ativação inicial não dá para "religar"; e o banco impede ligar sem ativação
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.religar_cobranca('teste: religar antes da hora')$$,
                  'R2a religar antes da ativação comercial inicial é recusado', 'ainda não foi feita');
reset role; select teste.sair();
select teste.erro($$update public.cobranca_config set ativa = true$$,
                  'R2b o banco recusa interruptor ligado sem ativação comercial registrada (nem pelo dono)', 'check');

-- ---------- admin com código: isenta dois locais e faz a ativação inicial ----------
select teste.login('a1', 'aal2'); set role authenticated;
select teste.ok(public.financeiro_ok(), 'B8 admin com código (aal2) tem acesso financeiro');
select public.definir_isencao(teste.local(16), true, 'Ponto turístico natural (teste)');
select public.definir_isencao(teste.local(17), true, 'Serviço público (teste)');
select teste.guardar('cortesias', public.ativacao_comercial_inicial('Ativação comercial (teste)')::text);
reset role; select teste.sair();

-- ---------- editor sem financeiro ----------
select teste.login('e1', 'aal1'); set role authenticated;
select teste.ok(not public.financeiro_ok(), 'B9 editor sem módulo financeiro: sem acesso');
select teste.ok((select count(*) from public.assinaturas) = 0, 'B10 editor sem financeiro não lê nenhuma assinatura');
select teste.erro($$select public.conceder_cortesia(teste.local(1), 10, 'tentativa')$$,
                  'B11 editor sem financeiro não dá cortesia (chamada direta à API)', 'Sem permissão financeira');
select teste.erro($$select public.registrar_pagamento(gen_random_uuid(), 5000, now(), 'pix', 'chave-editor-0001')$$,
                  'B12 editor sem financeiro não registra pagamento', 'Sem permissão financeira');
select teste.erro($$select public.definir_isencao(teste.local(1), true, 'tentativa')$$,
                  'B13 editor sem financeiro não isenta pela função', 'Sem permissão financeira');
select teste.erro($$insert into public.isencoes_cobranca (local_id, motivo) values (teste.local(1), 'tentativa')$$,
                  'B14 editor não isenta por INSERT direto', 'permission denied');
select teste.ok((select count(*) from public.isencoes_cobranca) = 0,
                'B15 [R3] editor sem financeiro não lê isenções nem motivos (embora edite locais)');
select teste.erro($$insert into public.assinaturas (local_id, tipo, valor_centavos, meses, dia_vencimento, inicio, vence_em)
                    values (teste.local(1), 'cortesia', 0, 1, 1, current_date, current_date + 999)$$,
                  'B16 editor não cria assinatura por INSERT direto', 'permission denied');
select teste.erro($$update public.cobranca_config set ativa = false$$, 'B17 editor não mexe no interruptor', 'permission denied');
update public.locais set nome = 'Local Teste 01 (editado)' where id = teste.local(1);
reset role; select teste.sair();
select teste.ok((select nome from public.locais where id = teste.local(1)) = 'Local Teste 01 (editado)',
                'B18 editor continua editando os locais normalmente');

-- ---------- financeiro sem o código ----------
select teste.login('f1', 'aal1'); set role authenticated;
select teste.ok(not public.financeiro_ok() and (select count(*) from public.assinaturas) = 0,
                'B19 módulo financeiro sem o código do celular (aal1): bloqueado');
reset role;
select teste.login('f2', 'aal1'); set role authenticated;
select teste.erro($$select public.conceder_cortesia(teste.local(1), 10, 'tentativa')$$,
                  'B20 quem nunca ativou o código não usa o financeiro', 'Sem permissão financeira');
reset role;
select teste.login('a2', 'aal1'); set role authenticated;
select teste.ok(not public.financeiro_ok(), 'B21 admin sem código também não entra no financeiro');
reset role;

-- ---------- financeiro com o código ----------
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(public.financeiro_ok() and (select count(*) from public.assinaturas) = 16,
                'B22 editor financeiro com código lê as assinaturas');
select teste.ok((select count(*) from public.isencoes_cobranca) = 2, 'B23 editor financeiro com código lê as isenções');
select teste.erro($$update public.assinaturas set vence_em = vence_em + 365$$,
                  'B24 nem o financeiro altera assinatura direto (só pelas funções, que auditam)', 'permission denied');
select teste.erro($$delete from public.isencoes_cobranca$$,
                  'B25 nem o financeiro mexe nas isenções direto (só por definir_isencao)', 'permission denied');
select teste.ok((select count(*) from public.auditoria_financeira) = 0, 'B26 editor financeiro não lê a auditoria (só admin)');
select teste.erro($$select public.desligar_cobranca('tentativa')$$, 'B27 só o admin desliga a cobrança', 'Só o admin');
select teste.erro($$select public.religar_cobranca('tentativa')$$, 'B28 só o admin religa a cobrança', 'Só o admin');
select teste.erro($$select public.registrar_evento_integracao('asaas', 'evt_x', 'PAYMENT_RECEIVED', '{}')$$,
                  'B29 logado não registra evento de integração', 'permission denied');
reset role; select teste.sair();

-- ---------- visitante ----------
set role anon;
select teste.erro($$select * from public.assinaturas$$, 'B30 visitante não lê assinaturas', 'permission denied');
select teste.erro($$select * from public.cobranca_config$$, 'B31 visitante não lê o interruptor', 'permission denied');
select teste.erro($$select public.registrar_pagamento(gen_random_uuid(), 1, now(), 'pix', 'chave-anon-0001')$$,
                  'B32 visitante não chama registrar_pagamento', 'permission denied');
reset role;

-- =====================================================================
-- C. Ativação inicial, fuso e datas
-- =====================================================================
select teste.ok(teste.pegar('cortesias') = '16', 'C1 a ativação inicial dá cortesia aos 16 publicados não isentos');
select teste.ok((select count(*) from public.assinaturas where tipo = 'cortesia' and vence_em = teste.fc()) = 16,
                'C2 cortesia de transição: 30 dias a partir da ativação');
select teste.ok(not exists (select 1 from public.assinaturas where local_id in (teste.local(19), teste.local(20))),
                'C3 rascunho e inativo não ganham cortesia');
set role anon;
select teste.ok((select count(*) from public.locais) = 18, 'C4 na ativação nenhum local some');
reset role;
select teste.ok(public.data_cobranca('2027-01-14 02:59:59+00') = '2027-01-13', 'C5 23:59 em Fortaleza ainda é o dia 13');
select teste.ok(public.data_cobranca('2027-01-14 03:00:00+00') = '2027-01-14', 'C6 00:00 em Fortaleza já é o dia 14');
select teste.ok(public.somar_meses('2027-01-31', 1, 31) = '2027-02-28'
            and public.somar_meses('2027-02-28', 1, 31) = '2027-03-31'
            and public.somar_meses('2027-12-15', 1, 15) = '2028-01-15'
            and public.somar_meses('2028-01-31', 1, 31) = '2028-02-29'
            and public.somar_meses('2027-03-10', 12, 10) = '2028-03-10',
            'C7 soma de meses mantém o dia do vencimento (fevereiro, virada de ano, bissexto, anual)');
select teste.ok((select ativa and ativacao_comercial_em is not null from public.cobranca_config),
                'C8 [R2] a ativação inicial liga o interruptor e registra a data');

-- =====================================================================
-- D. Vencimento, tolerância e os 4 tipos de período [R4]
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
-- Local 1: assina e paga hoje, DURANTE a cortesia
select teste.guardar('s1', public.criar_assinatura(teste.local(1), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s1')::uuid, 5000, now(), 'pix', 'pag-l01-0001');
-- Local 3: paga duas vezes (o 2º é renovação antecipada)
select teste.guardar('s3', public.criar_assinatura(teste.local(3), null, 5000, 1, teste.hoje() + 10)::text);
select public.registrar_pagamento(teste.pegar('s3')::uuid, 5000, now(), 'pix', 'pag-l03-0001');
select teste.guardar('v3a', teste.venc('s3')::text);
select public.registrar_pagamento(teste.pegar('s3')::uuid, 5000, now(), 'pix', 'pag-l03-0002');
-- Local 19 (rascunho, sem cortesia): 1ª contratação com data-limite distante (hoje + 20)
select teste.guardar('s19', public.criar_assinatura(teste.local(19), null, 5000, 1, teste.hoje() + 20)::text);
select public.registrar_pagamento(teste.pegar('s19')::uuid, 5000, now(), 'pix', 'pag-l19-0001');
-- Local 5: assinatura paga criada, mas nunca paga
select teste.guardar('s5', public.criar_assinatura(teste.local(5), null, 5000, 1, teste.hoje())::text);
select public.alterar_vencimento(teste.pegar('s5')::uuid, teste.hoje() + 100, 'teste: data-limite longe, sem pagamento');
-- Locais 6 e 8: assinam e pagam (depois o teste "envelhece" o vencimento)
select teste.guardar('s6', public.criar_assinatura(teste.local(6), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s6')::uuid, 5000, now(), 'pix', 'pag-l06-0001');
select teste.guardar('s8', public.criar_assinatura(teste.local(8), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s8')::uuid, 5000, now(), 'pix', 'pag-l08-0001');
reset role; select teste.sair();

select teste.guardar('v1', teste.venc('s1')::text);
select teste.ok(teste.pegar('v1')::date = teste.mais1(teste.fc())
            and (teste.pag('pag-l01-0001')).tipo_periodo = 'primeira'
            and (teste.pag('pag-l01-0001')).periodo_inicio = teste.fc(),
                'D1 [R4] 1ª contratação DURANTE a cortesia: o mês pago começa quando a cortesia acaba (não se perde a cortesia)');
select teste.ok(public.local_visivel_em(teste.local(1), teste.pegar('v1')::date + 3),
                'D2 TOLERÂNCIA: ainda visível no 3º dia depois do vencimento');
select teste.ok(not public.local_visivel_em(teste.local(1), teste.pegar('v1')::date + 4),
                'D3 SUSPENSÃO: oculto a partir do 4º dia');
select teste.ok(teste.pegar('v3a')::date = teste.mais1(teste.fc())
            and teste.venc('s3') = public.somar_meses(teste.pegar('v3a')::date, 1, extract(day from teste.fc())::int)
            and (teste.pag('pag-l03-0002')).tipo_periodo = 'renovacao',
                'D4 RENOVAÇÃO antecipada mantém o vencimento e soma exatamente um período');
select teste.ok(teste.venc('s19') = teste.mais1(teste.hoje())
            and teste.venc('s19') <> public.somar_meses(teste.hoje() + 20, 1, extract(day from teste.hoje() + 20)::int)
            and (teste.pag('pag-l19-0001')).periodo_inicio = teste.hoje(),
                'D5 [R4] 1ª contratação SEM cortesia: o mês conta do pagamento, não da data-limite (sem 20 dias a mais)');
select teste.ok(teste.venc('s19') - teste.hoje() <= 31,
                'D6 [R4] o 1º pagamento nunca dá mais que o período contratado (no máximo 31 dias para 1 mês)');
select teste.ok(not public.local_visivel_em(teste.local(5), teste.hoje() + 50),
                'D7 assinatura paga sem nenhum pagamento não dá tempo grátis (a data-limite não é presença)');
select teste.ok(public.local_visivel_em(teste.local(5), teste.hoje() + 30),
                'D8 a cortesia substituída continua valendo até o fim dela');

-- "Envelhece" o local 6 (vencido há 2 dias = tolerância) e o local 8 (vencido há 10 dias = suspenso)
update public.assinaturas set inicio = teste.hoje() - 60, vence_em = teste.hoje() - 2,
       dia_vencimento = extract(day from teste.hoje() - 2) where id = teste.pegar('s6')::uuid;
update public.assinaturas set inicio = teste.hoje() - 60, vence_em = teste.hoje() - 10,
       dia_vencimento = extract(day from teste.hoje() - 10) where id = teste.pegar('s8')::uuid;
update public.pagamentos set pago_em = now() - interval '45 days'
 where chave_idempotencia in ('pag-l06-0001', 'pag-l08-0001');
select teste.login('a1', 'aal2'); set role authenticated;
select public.registrar_pagamento(teste.pegar('s6')::uuid, 5000, now(), 'pix', 'pag-l06-0002');
select public.registrar_pagamento(teste.pegar('s8')::uuid, 5000, now(), 'pix', 'pag-l08-0002');
reset role; select teste.sair();
select teste.ok(teste.venc('s6') = teste.mais1(teste.hoje() - 2)
            and (teste.pag('pag-l06-0002')).tipo_periodo = 'renovacao',
                'D9 RENOVAÇÃO na tolerância mantém o vencimento original e soma o período');
select teste.ok(teste.venc('s8') = teste.mais1(teste.hoje())
            and (teste.pag('pag-l08-0002')).tipo_periodo = 'reativacao'
            and (select dia_vencimento from public.assinaturas where id = teste.pegar('s8')::uuid) = extract(day from teste.hoje()),
                'D10 REATIVAÇÃO depois da suspensão: período novo e completo a partir do pagamento');
select teste.ok(teste.venc('s8') <> teste.mais1(teste.hoje() - 10),
                'D11 os dias suspensos não são cobrados nem acumulados');

-- =====================================================================
-- E. Suspensão e reativação vistas pelo VISITANTE (RLS de verdade)
-- =====================================================================
-- Local 4: a cortesia dele "venceu há 4 dias" → suspenso agora
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 4
 where local_id = teste.local(4) and cancelada_em is null;
set role anon;
select teste.ok(not exists (select 1 from public.locais where id = teste.local(4)), 'E1 suspenso: some da lista de locais');
select teste.ok(not exists (select 1 from public.locais where slug = 'local-teste-4'), 'E2 suspenso: a página individual (busca por endereço) não acha');
select teste.ok(not exists (select 1 from public.marcadores where local_id = teste.local(4)), 'E3 suspenso: some do mapa');
select teste.ok(not exists (select 1 from public.fotos where local_id = teste.local(4))
            and not exists (select 1 from public.locais_traducoes where local_id = teste.local(4)),
                'E4 suspenso: fotos e traduções também ficam fechadas para o visitante');
select teste.ok((select count(*) from public.locais) = 17, 'E5 os outros locais continuam no ar');
reset role;
select teste.ok((select count(*) from public.fotos where local_id = teste.local(4)) = 2
            and (select count(*) from public.locais_traducoes where local_id = teste.local(4)) = 2
            and (select count(*) from public.marcadores where local_id = teste.local(4)) = 1
            and (select status from public.locais where id = teste.local(4)) = 'publicado',
                'E6 suspenso NÃO apaga nada nem muda o status (fotos, traduções, marcador, status intactos)');
select teste.erro($$delete from public.locais where id = teste.local(4)$$,
                  'E7 local com histórico financeiro não pode ser apagado', 'foreign key');
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('s4', public.criar_assinatura(teste.local(4), null, 5000, 1, teste.hoje())::text);
reset role; set role anon;
select teste.ok(not exists (select 1 from public.locais where id = teste.local(4)), 'E8 só criar a assinatura não reativa (falta pagar)');
reset role;
select teste.login('a1', 'aal2'); set role authenticated;
select public.registrar_pagamento(teste.pegar('s4')::uuid, 5000, now(), 'pix', 'pag-l04-0001');
reset role; select teste.sair(); set role anon;
select teste.ok(exists (select 1 from public.locais where id = teste.local(4))
            and exists (select 1 from public.marcadores where local_id = teste.local(4)),
                'E9 pagamento reativa na hora: volta à lista e ao mapa');
reset role;
select teste.ok((teste.pag('pag-l04-0001')).tipo_periodo = 'primeira' and teste.venc('s4') = teste.mais1(teste.hoje()),
                'E10 [R4] 1ª contratação depois que a cortesia já acabou: conta do dia do pagamento');

-- Editorial manda: local 20 está INATIVO; pagar não republica
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('s20', public.criar_assinatura(teste.local(20), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s20')::uuid, 5000, now(), 'pix', 'pag-l20-0001');
reset role; select teste.sair();
select teste.ok(not public.local_visivel_em(teste.local(20), teste.hoje())
            and (select status from public.locais where id = teste.local(20)) = 'inativo',
                'E11 pagamento NÃO republica local desativado pela equipe (status continua inativo)');

-- Isenção
select teste.ok(public.local_visivel_em(teste.local(16), teste.hoje() + 400), 'E12 local isento fica no ar sem assinatura');
select teste.ok(not public.local_visivel_em(teste.local(18), teste.hoje() + 400),
                'E13 ponto turístico NÃO isento segue a regra (some quando a cortesia acaba)');
select teste.login('a1', 'aal2'); set role authenticated;
select public.definir_isencao(teste.local(16), false, 'teste: tirar a isenção');
reset role; select teste.sair();
select teste.ok(not public.local_visivel_em(teste.local(16), teste.hoje() + 400)
            and not exists (select 1 from public.isencoes_cobranca where local_id = teste.local(16)),
                'E14 tirar a isenção faz o local seguir a regra normal');

-- =====================================================================
-- F. Idempotência básica, cobranças, cancelamento, estorno e preço
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
-- Local 9: o MESMO pagamento chega duas vezes
select teste.guardar('s9', public.criar_assinatura(teste.local(9), null, 5000, 1, teste.hoje())::text);
select teste.guardar('p9a', public.registrar_pagamento(teste.pegar('s9')::uuid, 5000, now(), 'pix', 'pag-l09-repetido')::text);
select teste.guardar('p9b', public.registrar_pagamento(teste.pegar('s9')::uuid, 5000, now(), 'pix', 'pag-l09-repetido')::text);
-- Local 10: cobrança gerada, ainda não paga
select teste.guardar('s10', public.criar_assinatura(teste.local(10), null, 5000, 1, teste.hoje() + 5)::text);
select teste.guardar('c10', public.criar_cobranca(teste.pegar('s10')::uuid, teste.hoje() + 5)::text);
reset role; select teste.sair();
select teste.ok(teste.pegar('p9a') = teste.pegar('p9b')
            and (select count(*) from public.pagamentos where assinatura_id = teste.pegar('s9')::uuid) = 1
            and teste.venc('s9') = teste.mais1(teste.fc()),
                'F1 IDEMPOTÊNCIA: o mesmo pagamento duas vezes conta uma vez só (não dá período extra)');
select teste.ok(teste.venc('s10') = teste.hoje() + 5
            and not exists (select 1 from public.pagamentos where assinatura_id = teste.pegar('s10')::uuid)
            and not public.local_visivel_em(teste.local(10), teste.hoje() + 31),
                'F2 COBRANÇA gerada não é pagamento: não renova nem mantém no ar');
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('p10', public.registrar_pagamento(teste.pegar('s10')::uuid, 5000, now(), 'boleto', 'pag-l10-0001', teste.pegar('c10')::uuid)::text);
select teste.erro($$select public.registrar_pagamento(teste.pegar('s10')::uuid, 5000, now(), 'boleto', 'pag-l10-0002', teste.pegar('c10')::uuid)$$,
                  'F3 a mesma cobrança não pode ser paga duas vezes (com outra chave)', 'já resolvida');
reset role;
select teste.ok((select status from public.cobrancas where id = teste.pegar('c10')::uuid) = 'paga',
                'F4 pagar a cobrança marca ela como paga');

-- Local 11: cancelamento
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('s11', public.criar_assinatura(teste.local(11), null, 5000, 1, teste.hoje())::text);
select public.registrar_pagamento(teste.pegar('s11')::uuid, 5000, now(), 'pix', 'pag-l11-0001');
select public.cancelar_assinatura(teste.pegar('s11')::uuid, 'teste: cliente desistiu');
reset role; select teste.sair();
select teste.guardar('v11', teste.venc('s11')::text);
select teste.ok(teste.pegar('v11')::date = teste.mais1(teste.fc())
            and public.local_visivel_em(teste.local(11), teste.pegar('v11')::date)
            and not public.local_visivel_em(teste.local(11), teste.pegar('v11')::date + 1)
            and (select count(*) from public.pagamentos where assinatura_id = teste.pegar('s11')::uuid) = 1,
                'F5 CANCELAR não tira o período pago (fica até o vencimento, sem tolerância depois)');
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.registrar_pagamento(teste.pegar('s11')::uuid, 5000, now(), 'pix', 'pag-l11-0002')$$,
                  'F6 assinatura cancelada não recebe pagamento novo', 'cancelada');

-- Local 12: dois pagamentos e estornos
select teste.guardar('s12', public.criar_assinatura(teste.local(12), null, 5000, 1, teste.hoje())::text);
select teste.guardar('p12a', public.registrar_pagamento(teste.pegar('s12')::uuid, 5000, now(), 'pix', 'pag-l12-0001')::text);
select teste.guardar('v12a', teste.venc('s12')::text);
select teste.guardar('p12b', public.registrar_pagamento(teste.pegar('s12')::uuid, 5000, now(), 'pix', 'pag-l12-0002')::text);
select teste.guardar('v12b', teste.venc('s12')::text);
select public.estornar_pagamento(teste.pegar('p12a')::uuid, 'teste: estorno do pagamento antigo');
reset role;
select teste.ok(teste.venc('s12') = teste.pegar('v12b')::date
            and (select revisao_pendente from public.assinaturas where id = teste.pegar('s12')::uuid),
                'F7 ESTORNO de pagamento antigo não mexe no vencimento sozinho: marca para revisão humana');
set role authenticated;
select public.estornar_pagamento(teste.pegar('p12b')::uuid, 'teste: estorno da última renovação');
select public.estornar_pagamento(teste.pegar('p12b')::uuid, 'teste: estorno repetido');
reset role;
select teste.ok(teste.venc('s12') = teste.pegar('v12a')::date
            and (select count(*) from public.pagamentos where estornado_em is not null and assinatura_id = teste.pegar('s12')::uuid) = 2
            and not public.local_visivel_em(teste.local(12), teste.hoje() + 31),
                'F8 estornar os dois: a assinatura deixa de valer; estornar de novo não muda nada');

-- Local 13: único pagamento estornado → não vale mais
set role authenticated;
select teste.guardar('s13', public.criar_assinatura(teste.local(13), null, 5000, 1, teste.hoje())::text);
select teste.guardar('p13', public.registrar_pagamento(teste.pegar('s13')::uuid, 5000, now(), 'pix', 'pag-l13-0001')::text);
select public.estornar_pagamento(teste.pegar('p13')::uuid, 'teste: chargeback');
reset role;
select teste.ok(not public.local_visivel_em(teste.local(13), teste.hoje() + 31),
                'F9 com o único pagamento estornado, a assinatura deixa de valer');

-- Local 14: valor diferente do contratado
set role authenticated;
select teste.guardar('s14', public.criar_assinatura(teste.local(14), null, 5000, 1, teste.hoje())::text);
select teste.erro($$select public.registrar_pagamento(teste.pegar('s14')::uuid, 3000, now(), 'pix', 'pag-l14-0001')$$,
                  'F10 valor diferente do contratado exige motivo', 'informe o motivo');
select public.registrar_pagamento(teste.pegar('s14')::uuid, 3000, now(), 'pix', 'pag-l14-0002', null, 'teste: desconto combinado');
select teste.erro($$select public.registrar_pagamento((select id from public.assinaturas where local_id = teste.local(15) and cancelada_em is null), 5000, now(), 'pix', 'pag-l15-0001')$$,
                  'F11 cortesia não recebe pagamento', 'Cortesia');

-- Preço personalizado (local 3) e preço de plano
select teste.guardar('c3', public.criar_cobranca(teste.pegar('s3')::uuid, teste.hoje() + 70)::text);
select public.alterar_valor_assinatura(teste.pegar('s3')::uuid, 7000, 'teste: reajuste');
select teste.guardar('plano', public.salvar_plano(null, 'Plano Teste', 'fictício', 4000, 1, true)::text);
select teste.guardar('s18', public.criar_assinatura(teste.local(18), teste.pegar('plano')::uuid, null, null, teste.hoje())::text);
select public.salvar_plano(teste.pegar('plano')::uuid, 'Plano Teste', 'fictício', 6000, 1, true, 'teste: novo preço do plano');
reset role;
select teste.ok((select valor_centavos from public.assinaturas where id = teste.pegar('s3')::uuid) = 7000
            and (select bool_and(valor_centavos = 5000) from public.pagamentos where assinatura_id = teste.pegar('s3')::uuid)
            and (select valor_centavos from public.cobrancas where id = teste.pegar('c3')::uuid) = 5000
            and not (select sincronizar_asaas from public.assinaturas where id = teste.pegar('s3')::uuid),
                'F12 mudar o preço não altera pagamentos nem cobranças já feitos');
update public.assinaturas set asaas_subscription_id = 'sub_teste_ficticio' where id = teste.pegar('s3')::uuid;
set role authenticated;
select public.alterar_valor_assinatura(teste.pegar('s3')::uuid, 7500, 'teste: reajuste com Asaas');
reset role;
select teste.ok((select sincronizar_asaas from public.assinaturas where id = teste.pegar('s3')::uuid),
                'F13 preço alterado em assinatura ligada ao Asaas fica marcado para sincronizar');
select teste.ok((select valor_centavos from public.assinaturas where id = teste.pegar('s18')::uuid) = 4000,
                'F14 mudar o preço do PLANO não muda assinaturas já feitas');

-- =====================================================================
-- R1. Pagamento de cobrança vale pelo valor DA COBRANÇA (não pelo preço atual)
-- =====================================================================
-- c3 foi gerada a R$ 50,00; depois a assinatura subiu para R$ 75,00
set role authenticated;
select teste.guardar('vc3_antes', teste.venc('s3')::text);
select public.registrar_pagamento(teste.pegar('s3')::uuid, 5000, now(), 'pix', 'pag-l03-cob-antiga', teste.pegar('c3')::uuid);
reset role;
select teste.ok((select status from public.cobrancas where id = teste.pegar('c3')::uuid) = 'paga'
            and (teste.pag('pag-l03-cob-antiga')).valor_centavos = 5000
            and teste.venc('s3') > teste.pegar('vc3_antes')::date,
                'R1a cobrança antiga (R$ 50) paga pelo valor dela, sem motivo, mesmo depois do reajuste para R$ 75');
set role authenticated;
select teste.erro($$select public.registrar_pagamento(teste.pegar('s3')::uuid, 5000, now(), 'pix', 'pag-l03-sem-cob')$$,
                  'R1b sem cobrança, vale o preço atual (R$ 75): pagar R$ 50 exige motivo', '7500');
select teste.guardar('c3b', public.criar_cobranca(teste.pegar('s3')::uuid, teste.hoje() + 100)::text);
select teste.erro($$select public.registrar_pagamento(teste.pegar('s3')::uuid, 5000, now(), 'pix', 'pag-l03-cob-nova', teste.pegar('c3b')::uuid)$$,
                  'R1c cobrança gerada depois do reajuste (R$ 75): pagar R$ 50 exige motivo', '7500');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s1')::uuid, 7500, now(), 'pix', 'pag-l01-cob-alheia', teste.pegar('c3b')::uuid)$$,
                  'R1d cobrança de outra assinatura é recusada', 'outra assinatura');
reset role;
select teste.ok((select valor_centavos from public.cobrancas where id = teste.pegar('c3b')::uuid) = 7500,
                'R1e cobrança nova nasce com o preço atual e guarda esse valor');

-- =====================================================================
-- R2. Interruptor de emergência separado da ativação comercial
-- =====================================================================
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 5
 where local_id = teste.local(2) and cancelada_em is null;
set role anon;
select teste.ok(not exists (select 1 from public.locais where id = teste.local(2)), 'R2c (preparação) local 2 suspenso');
reset role;
select teste.guardar('n_ass', (select count(*) from public.assinaturas)::text);
select teste.guardar('n_cort', (select count(*) from public.assinaturas where tipo = 'cortesia')::text);
select teste.guardar('ativ_em', (select ativacao_comercial_em from public.cobranca_config)::text);
select teste.login('a1', 'aal2'); set role authenticated;
select public.desligar_cobranca('teste: emergência');
reset role; set role anon;
select teste.ok((select count(*) from public.locais) = 18 and (select count(*) from public.marcadores) = 17,
                'R2d DESLIGAR na emergência devolve todos os publicados ao site na hora');
reset role;
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.ativacao_comercial_inicial('teste: ativar de novo')$$,
                  'R2e a ativação comercial inicial não pode ser repetida', 'já foi feita');
select public.religar_cobranca('teste: fim da emergência');
reset role; select teste.sair();
select teste.ok((select count(*) from public.assinaturas)::text = teste.pegar('n_ass')
            and (select count(*) from public.assinaturas where tipo = 'cortesia')::text = teste.pegar('n_cort'),
                'R2f RELIGAR não cria nenhuma cortesia nova');
select teste.ok((select ativa from public.cobranca_config)
            and (select ativacao_comercial_em from public.cobranca_config)::text = teste.pegar('ativ_em'),
                'R2g religar não muda a data da ativação comercial');
set role anon;
select teste.ok(not exists (select 1 from public.locais where id = teste.local(2)),
                'R2h depois de religar, o suspenso continua suspenso (não ganhou 30 dias)');
reset role;
select teste.ok(exists (select 1 from public.auditoria_financeira where acao = 'desligar_cobranca')
            and exists (select 1 from public.auditoria_financeira where acao = 'religar_cobranca'),
                'R2i desligar e religar ficam na auditoria');

-- =====================================================================
-- R5. Valor zero não confirma assinatura paga (gratuidade = cortesia)
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.registrar_pagamento(teste.pegar('s14')::uuid, 0, now(), 'pix', 'pag-l14-zero')$$,
                  'R5a pagamento de R$ 0,00 é recusado', 'maior que zero');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s14')::uuid, 0, now(), 'pix', 'pag-l14-zero-m', null, 'teste: grátis')$$,
                  'R5b nem com motivo: valor zero não vira pagamento', 'maior que zero');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s14')::uuid, -100, now(), 'pix', 'pag-l14-negat', null, 'teste')$$,
                  'R5c valor negativo é recusado', 'maior que zero');
select teste.erro($$select public.criar_assinatura(teste.local(7), null, 0, 1, teste.hoje())$$,
                  'R5d assinatura paga de R$ 0,00 é recusada', 'cortesia');
select teste.erro($$select public.salvar_plano(null, 'Plano grátis', null, 0, 1, true)$$,
                  'R5e plano de R$ 0,00 é recusado', 'cortesia');
select teste.erro($$select public.alterar_valor_assinatura(teste.pegar('s14')::uuid, 0, 'teste')$$,
                  'R5f reajustar para R$ 0,00 é recusado', 'cortesia');
select teste.erro($$select public.criar_cobranca(teste.pegar('s14')::uuid, teste.hoje() + 3, 0)$$,
                  'R5g cobrança de R$ 0,00 é recusada', 'maior que zero');
reset role; select teste.sair();
select teste.erro($$insert into public.pagamentos (assinatura_id, chave_idempotencia, valor_centavos, pago_em, forma, origem, meses,
                     tipo_periodo, periodo_inicio, vence_em_antes, vence_em_depois, dia_vencimento_antes, dia_vencimento_depois)
                    values (teste.pegar('s14')::uuid, 'pag-direto-zero', 0, now(), 'pix', 'manual', 1, 'renovacao',
                            current_date, current_date, current_date + 30, 1, 1)$$,
                  'R5h nem o dono do banco grava pagamento zero (regra na própria tabela)', 'check');

-- =====================================================================
-- R6. Idempotência forte
-- =====================================================================
select teste.guardar('n_pag_s1', (select count(*) from public.pagamentos where assinatura_id = teste.pegar('s1')::uuid)::text);
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.registrar_pagamento(teste.pegar('s1')::uuid, 5000, now(), 'pix', 'pag-l09-repetido')$$,
                  'R6a chave já usada por OUTRO estabelecimento dá erro (não devolve o pagamento dele)', 'já foi usada');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s9')::uuid, 4000, now(), 'pix', 'pag-l09-repetido', null, 'teste')$$,
                  'R6b mesma chave com outro valor dá erro', 'já foi usada');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s9')::uuid, 5000, now(), 'dinheiro', 'pag-l09-repetido')$$,
                  'R6c mesma chave com outra forma de pagamento dá erro', 'já foi usada');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s9')::uuid, 5000, now() - interval '1 hour', 'pix', 'pag-l09-repetido')$$,
                  'R6d mesma chave com outra data dá erro', 'já foi usada');
select teste.erro($$select public.registrar_pagamento(teste.pegar('s10')::uuid, 5000, now(), 'boleto', 'pag-l10-0001')$$,
                  'R6e mesma chave sem a cobrança original dá erro', 'já foi usada');
select teste.guardar('p10b', public.registrar_pagamento(teste.pegar('s10')::uuid, 5000, now(), 'boleto', 'pag-l10-0001', teste.pegar('c10')::uuid)::text);
reset role; select teste.sair();
select teste.ok(teste.pegar('p10b') = teste.pegar('p10'),
                'R6f o MESMO aviso de pagamento de cobrança, repetido, devolve o mesmo pagamento (sem erro e sem período extra)');
select teste.ok((select count(*) from public.pagamentos where assinatura_id = teste.pegar('s1')::uuid)::text = teste.pegar('n_pag_s1')
            and (select count(*) from public.pagamentos where assinatura_id = teste.pegar('s9')::uuid) = 1
            and teste.venc('s9') = teste.mais1(teste.fc()),
                'R6g as tentativas recusadas não criaram pagamento nem mudaram vencimento');

-- =====================================================================
-- R7. Estornos sucessivos e pagamentos fora de ordem
-- =====================================================================
-- Local 7: três pagamentos (A → B → C) e estornos fora da ordem
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('s7', public.criar_assinatura(teste.local(7), null, 5000, 1, teste.hoje())::text);
select teste.guardar('p7a', public.registrar_pagamento(teste.pegar('s7')::uuid, 5000, now(), 'pix', 'pag-l07-0001')::text);
select teste.guardar('v7a', teste.venc('s7')::text);
select teste.guardar('p7b', public.registrar_pagamento(teste.pegar('s7')::uuid, 5000, now(), 'pix', 'pag-l07-0002')::text);
select teste.guardar('v7b', teste.venc('s7')::text);
select teste.guardar('p7c', public.registrar_pagamento(teste.pegar('s7')::uuid, 5000, now(), 'pix', 'pag-l07-0003')::text);
select teste.guardar('v7c', teste.venc('s7')::text);
select public.estornar_pagamento(teste.pegar('p7b')::uuid, 'teste: estorno do meio');
reset role;
select teste.ok(teste.venc('s7') = teste.pegar('v7c')::date
            and (select revisao_pendente from public.assinaturas where id = teste.pegar('s7')::uuid),
                'R7a estorno do pagamento do MEIO: vencimento fica, assinatura marcada para revisão');
set role authenticated;
select public.estornar_pagamento(teste.pegar('p7c')::uuid, 'teste: estorno do último');
reset role;
select teste.ok(teste.venc('s7') = teste.pegar('v7a')::date and teste.venc('s7') <> teste.pegar('v7b')::date,
                'R7b depois estornar o ÚLTIMO volta ao último pagamento VÁLIDO (A), não ao período do estornado (B)');
set role authenticated;
select public.estornar_pagamento(teste.pegar('p7a')::uuid, 'teste: estorno do primeiro');
select public.estornar_pagamento(teste.pegar('p7a')::uuid, 'teste: estorno do primeiro, repetido');
reset role;
select teste.ok(not public.local_visivel_em(teste.local(7), teste.hoje() + 31)
            and (select count(*) from public.pagamentos where assinatura_id = teste.pegar('s7')::uuid and estornado_em is not null) = 3,
                'R7c todos estornados: a assinatura deixa de valer; estorno repetido não muda nada');
set role authenticated;
select public.registrar_pagamento(teste.pegar('s7')::uuid, 5000, now(), 'pix', 'pag-l07-0004');
reset role;
select teste.ok((teste.pag('pag-l07-0004')).tipo_periodo = 'primeira' and teste.venc('s7') = teste.mais1(teste.fc()),
                'R7d pagamento novo depois de tudo estornado volta a ser tratado como 1º pagamento (sem período fantasma)');

-- Local 15: pagamentos registrados fora da ordem das datas
select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('s15', public.criar_assinatura(teste.local(15), null, 5000, 1, teste.hoje())::text);
reset role;
update public.assinaturas set inicio = teste.hoje() - 60 where id = teste.pegar('s15')::uuid;
set role authenticated;
-- 1º: pago há 40 dias (a cortesia ainda nem existia nessa data)
select public.registrar_pagamento(teste.pegar('s15')::uuid, 5000, now() - interval '40 days', 'pix', 'pag-l15-a');
reset role;
select teste.ok((teste.pag('pag-l15-a')).tipo_periodo = 'primeira'
            and (teste.pag('pag-l15-a')).periodo_inicio = public.data_cobranca(now() - interval '40 days'),
                'R7e pagamento antigo lançado com atraso não "cai" numa cortesia que começou depois dele');
set role authenticated;
-- 2º: hoje, já suspenso → reativação
select public.registrar_pagamento(teste.pegar('s15')::uuid, 5000, now(), 'pix', 'pag-l15-b');
select teste.guardar('v15b', teste.venc('s15')::text);
-- 3º: lançado agora, mas com data de 8 dias atrás (antes do 2º)
select public.registrar_pagamento(teste.pegar('s15')::uuid, 5000, now() - interval '8 days', 'pix', 'pag-l15-c');
reset role;
select teste.ok((teste.pag('pag-l15-b')).tipo_periodo = 'reativacao' and teste.pegar('v15b')::date = teste.mais1(teste.hoje()),
                'R7f (preparação) o 2º foi uma reativação a partir de hoje');
select teste.ok((teste.pag('pag-l15-c')).fora_de_ordem
            and (teste.pag('pag-l15-c')).tipo_periodo = 'renovacao'
            and teste.venc('s15') = public.somar_meses(teste.pegar('v15b')::date, 1, extract(day from teste.hoje())::int),
                'R7g pagamento FORA DE ORDEM soma um período ao vencimento atual e não recalcula o passado');
set role authenticated;
select public.estornar_pagamento((teste.pag('pag-l15-b')).id, 'teste: estorno da reativação');
select public.estornar_pagamento((teste.pag('pag-l15-c')).id, 'teste: estorno do fora de ordem');
reset role;
select teste.ok(teste.venc('s15') = (teste.pag('pag-l15-a')).vence_em_depois
            and (select dia_vencimento from public.assinaturas where id = teste.pegar('s15')::uuid)
                = (teste.pag('pag-l15-a')).dia_vencimento_depois,
                'R7h estornar reativação e fora de ordem volta ao vencimento e ao dia do único pagamento válido');
select teste.sair();

-- =====================================================================
-- G. Auditoria e integração
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select public.salvar_contato_financeiro(null, 'Fulano Fictício', '12345678901', 'fulano@teste.invalid', '86900000000', 'teste: novo contato');
select teste.ok((select count(*) from public.auditoria_financeira) > 0, 'G1 admin com código lê a auditoria');
reset role; select teste.sair();
select teste.ok(exists (select 1 from public.auditoria_financeira
                         where acao = 'registrar_pagamento' and usuario_id = teste.uid('a1') and papel = 'authenticated'),
                'G2 auditoria registra quem pagou o quê (usuário e papel reais)');
select teste.ok(exists (select 1 from public.auditoria_financeira
                         where acao = 'definir_isencao' and entidade = 'isencoes_cobranca' and motivo = 'Serviço público (teste)'),
                'G3 isenção fica na auditoria com o motivo');
select teste.ok(exists (select 1 from public.auditoria_financeira where acao = 'estornar_pagamento' and motivo = 'teste: chargeback'),
                'G4 estorno fica na auditoria com o motivo');
select teste.ok((select depois ->> 'documento' from public.auditoria_financeira
                  where entidade = 'contatos_financeiros' order by id desc limit 1) = '[protegido, final 01]'
            and (select depois ->> 'email' from public.auditoria_financeira
                  where entidade = 'contatos_financeiros' order by id desc limit 1) = '[protegido]'
            and not exists (select 1 from public.auditoria_financeira
                             where coalesce(antes::text, '') || coalesce(depois::text, '') like '%123456789%'
                                or coalesce(antes::text, '') || coalesce(depois::text, '') like '%fulano@%'),
                'G5 auditoria não guarda CPF, e-mail nem WhatsApp (dados pessoais mascarados)');
select teste.erro($$update public.auditoria_financeira set motivo = 'alterado'$$, 'G6 auditoria não pode ser alterada (nem pelo dono do banco)', 'não pode ser alterada');
select teste.erro($$delete from public.auditoria_financeira$$, 'G7 auditoria não pode ser apagada', 'não pode ser alterada');
select teste.erro($$truncate public.auditoria_financeira$$, 'G8 auditoria não pode ser esvaziada (truncate)', 'não pode ser alterada');
set role service_role;
select teste.guardar('ev1', public.registrar_evento_integracao('asaas', 'evt_ficticio_1', 'PAYMENT_RECEIVED', '{"cliente":"dado pessoal fictício"}')::text);
select teste.guardar('ev2', public.registrar_evento_integracao('asaas', 'evt_ficticio_1', 'PAYMENT_RECEIVED', '{"cliente":"dado pessoal fictício"}')::text);
reset role;
select teste.ok(teste.pegar('ev1') = 'true' and teste.pegar('ev2') = 'false'
            and (select count(*) from public.eventos_integracao) = 1,
                'G9 evento de integração repetido é reconhecido e não entra duas vezes');
select teste.ok(not exists (select 1 from public.auditoria_financeira where entidade = 'eventos_integracao' and depois ? 'payload'),
                'G10 auditoria do evento não copia o conteúdo (que pode ter dados pessoais)');

-- =====================================================================
-- H. Desligar a cobrança não apaga nada
-- =====================================================================
select teste.login('a1', 'aal2'); set role authenticated;
select public.desligar_cobranca('teste: desligar no fim');
reset role; select teste.sair();
set role anon;
select teste.ok((select count(*) from public.locais) = 18, 'H1 desligado: todos os publicados no ar');
reset role;
select teste.ok((select count(*) from public.assinaturas) > 16 and (select count(*) from public.pagamentos) > 10
            and (select count(*) from public.isencoes_cobranca) = 1,
                'H2 desligar não apaga nenhum dado financeiro');

-- =====================================================================
-- S. Achado da homologação num Supabase completo (25/12/2026)
-- =====================================================================
-- O Supabase de verdade carrega o pg_safeupdate para as chamadas da API: um
-- UPDATE ou DELETE sem WHERE é recusado ("UPDATE requires a WHERE clause").
-- O Postgres local não tem esse módulo, então este teste confere o código.
select teste.ok(not exists (
  select 1 from pg_proc p
  cross join lateral regexp_matches(p.prosrc, '((?:update|delete\s+from)\s+public\.[a-z_]+[^;]*;)', 'gi') m
  where p.pronamespace = 'public'::regnamespace and m[1] !~* '\mwhere\M'),
  'S1 nenhuma função faz UPDATE ou DELETE sem WHERE (o Supabase de verdade recusaria a ativação e o desligar)');

-- =====================================================================
-- Relatório
-- =====================================================================
select case when passou then 'ok     ' else 'FALHOU ' end || nome
       || case when not passou then '  →  ' || coalesce(detalhe, '') else '' end
  from teste.resultados order by n;
select '';
select count(*) filter (where passou) || ' de ' || count(*) || ' testes passaram.' from teste.resultados;
do $$ begin
  if exists (select 1 from teste.resultados where not passou) then
    raise exception 'Há testes falhando (veja a lista acima).';
  end if;
end $$;
rollback;
