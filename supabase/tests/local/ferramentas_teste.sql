-- =====================================================================
-- Ferramentas dos testes do banco (incluídas pelos arquivos *.test.sql com \ir)
-- Criadas dentro da transação de cada arquivo de teste, que é desfeita no fim.
-- =====================================================================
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

