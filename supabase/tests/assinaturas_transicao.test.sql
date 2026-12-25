-- =====================================================================
-- TESTES AUTOMATIZADOS — prévia e trava da ativação comercial (caso T31)
-- =====================================================================
-- Migração 20261225120000_assinaturas_transicao. Banco LOCAL, dados
-- fictícios, tudo numa transação desfeita no fim. Mesmas pessoas e locais
-- dos outros testes (a1 admin com código, f1 financeiro com código, e1 editor).
-- =====================================================================
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
begin;

\ir local/ferramentas_teste.sql

insert into public.permissoes_editor (perfil_id, modulo) values (teste.uid('f1'), 'financeiro');
select teste.guardar('hoje', public.data_cobranca(now())::text);
create function teste.na_ativacao(n integer) returns text language sql as $$
  select p.na_ativacao from public.fin_previa_ativacao() p where p.local_id = teste.local(n) $$;
create function teste.motivo(n integer) returns text language sql as $$
  select p.motivo from public.fin_previa_ativacao() p where p.local_id = teste.local(n) $$;
grant execute on all functions in schema teste to anon, authenticated, service_role;

-- ---------- quem pode ----------
set role anon;
select teste.erro($$select * from public.fin_previa_ativacao()$$, 'X1 visitante não vê a prévia da ativação', 'permission denied');
select teste.erro($$select public.ativacao_comercial_inicial('x', 0)$$, 'X2 visitante não ativa', 'permission denied');
reset role;
select teste.login('e1', 'aal1'); set role authenticated;
select teste.erro($$select * from public.fin_previa_ativacao()$$, 'X3 editor sem financeiro não vê a prévia', 'Sem permissão financeira');
reset role; select teste.sair();
select teste.login('f1', 'aal2'); set role authenticated;
select teste.erro($$select public.ativacao_comercial_inicial('teste', 0)$$, 'X4 financeiro que não é admin não ativa (nem confirmando)', 'Só o admin');
reset role; select teste.sair();
select teste.ok(not has_function_privilege('authenticated', 'public.ativacao_comercial_executar(text, integer)', 'execute'),
                'X5 o núcleo da ativação não pode ser chamado direto pela API');

-- ---------- cenário: um de cada caso ----------
select teste.login('a1', 'aal2'); set role authenticated;
select public.definir_isencao(teste.local(1), true, 'teste: serviço público');
select teste.guardar('a3', public.criar_assinatura(teste.local(3), null, 5000, 1, teste.hoje())::text);   -- paga SEM pagamento
select teste.guardar('a4', public.criar_assinatura(teste.local(4), null, 5000, 1, teste.hoje())::text);   -- paga e paga
select public.registrar_pagamento(teste.pegar('a4')::uuid, 5000, now(), 'pix', 'pag-transicao-l04');
select public.conceder_cortesia(teste.local(5), 10, 'teste: cortesia que vai vencer');
select teste.guardar('a6', public.criar_assinatura(teste.local(6), null, 5000, 1, teste.hoje())::text);   -- paga, vai vencer
select public.registrar_pagamento(teste.pegar('a6')::uuid, 5000, now(), 'pix', 'pag-transicao-l06');
reset role; select teste.sair();
-- "envelhece" (dono do banco, só no teste): cortesia do 5 venceu há 10 dias; o 6 venceu há 4 dias
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 10 where local_id = teste.local(5);
update public.assinaturas set inicio = teste.hoje() - 40, vence_em = teste.hoje() - 4 where id = teste.pegar('a6')::uuid;

select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.na_ativacao(1) = 'isento', 'X6 prévia: isento continua no ar');
select teste.ok(teste.na_ativacao(2) = 'ganha_cortesia', 'X7 prévia: sem assinatura ganha a cortesia de transição');
select teste.ok(teste.na_ativacao(3) = 'sumiria' and teste.motivo(3) = 'assinatura paga ainda sem o 1º pagamento',
                'X8 prévia: paga sem 1º pagamento SUMIRIA (o caso T31), com o motivo');
select teste.ok(teste.na_ativacao(4) = 'continua_coberto', 'X9 prévia: paga e em dia continua coberta');
select teste.ok(teste.na_ativacao(5) = 'sumiria' and teste.motivo(5) = 'cortesia já vencida', 'X10 prévia: cortesia vencida sumiria');
select teste.ok(teste.na_ativacao(6) = 'sumiria' and teste.motivo(6) = 'assinatura vencida há mais de 3 dias', 'X11 prévia: paga vencida sumiria');
select teste.ok((select count(*) from public.fin_previa_ativacao()) = 18, 'X12 a prévia lista os 18 publicados (rascunho e inativo ficam de fora)');
reset role; select teste.sair();

-- ---------- a trava ----------
select teste.guardar('qtd_assinaturas', (select count(*) from public.assinaturas)::text);
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.ativacao_comercial_inicial('teste: ativar sem olhar')$$,
                  'X13 ativação sem confirmar é RECUSADA quando alguém sumiria (e diz quantos)', 'esconderia 3 local');
select teste.erro($$select public.ativacao_comercial_inicial('teste: número errado', 2)$$,
                  'X14 número confirmado diferente da prévia é recusado', 'não bate');
reset role; select teste.sair();
select teste.ok((select not ativa and ativacao_comercial_em is null from public.cobranca_config)
            and (select count(*) from public.assinaturas)::text = teste.pegar('qtd_assinaturas'),
                'X15 a recusa não liga nada nem cria cortesia');

-- ---------- regularizar: cancelar a paga sem pagamento, pagar a vencida, renovar a cortesia ----------
select teste.login('a1', 'aal2'); set role authenticated;
select public.cancelar_assinatura(teste.pegar('a3')::uuid, 'teste: comerciante ainda não pagou; vai com a cortesia de transição');
select public.registrar_pagamento(teste.pegar('a6')::uuid, 5000, now(), 'pix', 'pag-transicao-l06-reativa');
select public.conceder_cortesia(teste.local(5), 30, 'teste: renova a cortesia');
reset role; select teste.sair();
select teste.login('f1', 'aal2'); set role authenticated;
select teste.ok(teste.na_ativacao(3) = 'ganha_cortesia', 'X16 cancelar a paga sem pagamento faz o local ganhar a cortesia de transição');
select teste.ok(not exists (select 1 from public.fin_previa_ativacao() where na_ativacao = 'sumiria'), 'X17 depois de regularizar, ninguém sumiria');
reset role; select teste.sair();

select teste.login('a1', 'aal2'); set role authenticated;
select teste.guardar('cortesias', public.ativacao_comercial_inicial('teste: ativação sem ninguém sumir')::text);
reset role; select teste.sair();
set role anon;
select teste.ok((select count(*) from public.locais) = 18, 'X18 ativação feita sem esconder nenhum publicado');
reset role;
select teste.ok(teste.pegar('cortesias')::int = 14 and exists (select 1 from public.assinaturas where local_id = teste.local(3)
                  and tipo = 'cortesia' and observacoes = 'Cortesia de transição'),
                'X19 cortesia de transição para os 14 sem assinatura, inclusive o que teve a paga cancelada', teste.pegar('cortesias'));
select teste.login('a1', 'aal2'); set role authenticated;
select teste.erro($$select public.ativacao_comercial_inicial('de novo', 0)$$, 'X20 a ativação continua sendo uma vez só (também com confirmação)', 'já foi feita');
reset role; select teste.sair();
select teste.ok(exists (select 1 from public.auditoria_financeira where acao = 'ativacao_comercial_inicial'
                          and entidade = 'cobranca_config' and motivo = 'teste: ativação sem ninguém sumir'),
                'X21 a ativação fica na auditoria com o motivo');
select teste.ok(not exists (
  select 1 from pg_proc p
  cross join lateral regexp_matches(p.prosrc, '((?:update|delete\s+from)\s+public\.[a-z_]+[^;]*;)', 'gi') m
  where p.pronamespace = 'public'::regnamespace and m[1] !~* '\mwhere\M'),
  'X22 nenhuma função nova faz UPDATE ou DELETE sem WHERE (pg_safeupdate do Supabase)');

-- =====================================================================
-- Relatório
-- =====================================================================
select case when passou then 'ok     ' else 'FALHOU ' end || nome
       || case when not passou then '  →  ' || coalesce(detalhe, '') else '' end
  from teste.resultados order by n;
select '';
select count(*) filter (where passou) || ' de ' || count(*) || ' testes da transição passaram.' from teste.resultados;
do $$ begin
  if exists (select 1 from teste.resultados where not passou) then
    raise exception 'Há testes falhando (veja a lista acima).';
  end if;
end $$;
rollback;
