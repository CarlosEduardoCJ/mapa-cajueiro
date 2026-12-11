-- MAPA CAJUEIRO — banco no Neon (projeto "mapa-cajueiro-sao-paulo", região São Paulo)
-- Regras de segurança, funções e gatilhos. JÁ APLICADA em 10/12/2026 — não rodar de novo.
--
-- São as mesmas regras do Supabase (supabase/migrations), com três diferenças:
-- 1. Papéis: o visitante se chama "anonymous" (no Supabase era "anon"); a equipe logada é "authenticated".
-- 2. auth.uid() e auth.jwt() vêm da extensão pg_session_jwt do Neon. Elas leem o token de login
--    do Supabase, que a Data API do Neon confere com a chave pública do Supabase (JWKS).
-- 3. Código no celular: o Neon não enxerga quem tem código ativo (isso fica no Supabase).
--    Por isso, no Neon, TODA alteração exige login com o código (aal2).
--    Hoje só existe a conta do responsável, que já usa o código.

-- 1) Funções de permissão ---------------------------------------------------

-- Quem está logado (o "sub" do token). O Neon não deixa a equipe ler o schema "auth"
-- direto, então as regras e gatilhos usam esta função, que roda com a permissão do dono.
create or replace function public.usuario_atual() returns uuid
  language sql stable security definer set search_path = '' as $$
  select auth.uid();
$$;

create or replace function public.codigo_ok() returns boolean
  language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2';
$$;

create or replace function public.eh_admin() returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.perfis
    where id = (select auth.uid()) and papel = 'admin' and ativo
  ) and public.codigo_ok();
$$;

create or replace function public.pode(p_modulo text) returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.perfis p
    where p.id = (select auth.uid()) and p.ativo
      and (
        p.papel = 'admin'
        or exists (
          select 1 from public.permissoes_editor pe
          where pe.perfil_id = p.id and pe.modulo = p_modulo
        )
      )
  ) and public.codigo_ok();
$$;

-- 2) Autoria dos locais e histórico automático -------------------------------

create or replace function public.marcar_autor_local() returns trigger
  language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then new.criado_por := (select public.usuario_atual()); end if;
  new.atualizado_por := (select public.usuario_atual());
  return new;
end $$;

create or replace function public.registrar_historico() returns trigger
  language plpgsql security definer set search_path = '' as $$
declare
  v_antes jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_depois jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
begin
  insert into public.historico (tabela, registro_id, acao, usuario_id, antes, depois)
  values (
    tg_table_name,
    coalesce(v_depois ->> 'id', v_antes ->> 'id',
             v_depois ->> 'local_id', v_antes ->> 'local_id',
             v_depois ->> 'chave', v_antes ->> 'chave'),
    tg_op,
    (select auth.uid()),
    v_antes,
    v_depois
  );
  return coalesce(new, old);
end $$;

-- 3) Histórico apagado depois de 12 meses (LGPD) ------------------------------
-- No Supabase isso era uma tarefa diária (pg_cron). No Neon o banco "dorme" quando
-- ninguém usa e tarefas agendadas não rodam dormindo. Por isso a limpeza roda
-- sempre que entra um registro novo no histórico.

create or replace function public.limpar_historico_antigo() returns integer
  language plpgsql security definer set search_path = '' as $$
declare
  apagados integer;
begin
  delete from public.historico where criado_em < now() - interval '12 months';
  get diagnostics apagados = row_count;
  return apagados;
end $$;

create or replace function public.historico_limpeza_automatica() returns trigger
  language plpgsql security definer set search_path = '' as $$
begin
  perform public.limpar_historico_antigo();
  return null;
end $$;

create index if not exists historico_criado_em_idx on public.historico (criado_em);

-- 4) Gatilhos -----------------------------------------------------------------
-- (os de "atualizado_em" já vêm da migração de estrutura)

create trigger locais_autor before insert or update on public.locais
  for each row execute function public.marcar_autor_local();

do $$
declare
  t text;
begin
  foreach t in array array[
    'banners', 'banners_traducoes', 'categorias', 'categorias_traducoes', 'configuracoes',
    'eventos', 'eventos_traducoes', 'fotos', 'locais', 'locais_traducoes', 'mapas',
    'marcadores', 'noticias', 'noticias_traducoes', 'perfis', 'permissoes_editor', 'secoes_inicio'
  ] loop
    execute format(
      'create trigger %I after insert or update or delete on public.%I for each row execute function public.registrar_historico()',
      t || '_historico', t);
  end loop;
end $$;

create trigger historico_limpeza after insert on public.historico
  for each statement execute function public.historico_limpeza_automatica();

-- 5) Quem pode usar cada tabela (as regras de linha abaixo decidem QUAIS linhas) --

grant usage on schema public to anonymous, authenticated;

-- Visitante: só leitura, e só das tabelas de conteúdo (nunca perfis, permissões e histórico)
grant select on
  public.banners, public.banners_traducoes, public.categorias, public.categorias_traducoes,
  public.configuracoes, public.eventos, public.eventos_traducoes, public.fotos, public.locais,
  public.locais_traducoes, public.mapas, public.marcadores, public.noticias,
  public.noticias_traducoes, public.secoes_inicio
to anonymous;

-- Equipe logada: pode tentar ler e alterar; o RLS confere o módulo e o código no celular
grant select, insert, update, delete on
  public.banners, public.banners_traducoes, public.categorias, public.categorias_traducoes,
  public.configuracoes, public.eventos, public.eventos_traducoes, public.fotos, public.locais,
  public.locais_traducoes, public.mapas, public.marcadores, public.noticias,
  public.noticias_traducoes, public.perfis, public.permissoes_editor, public.secoes_inicio
to authenticated;
grant select on public.historico to authenticated; -- ninguém grava direto no histórico

-- Funções: ninguém executa, exceto as três usadas nas regras da equipe
revoke all on all functions in schema public from public;
grant execute on function public.eh_admin(), public.pode(text), public.usuario_atual() to authenticated;

-- 6) Regras de linha (RLS) — mesmas do Supabase -------------------------------

create policy "público lê banners ativos" on public.banners
  for select to anonymous, authenticated using (ativo);
create policy "equipe gerencia banners" on public.banners
  for all to authenticated using (public.pode('inicio')) with check (public.pode('inicio'));

create policy "público lê traduções de banners ativos" on public.banners_traducoes
  for select to anonymous, authenticated
  using (exists (select 1 from public.banners b where b.id = banners_traducoes.banner_id and b.ativo));
create policy "equipe gerencia traduções de banners" on public.banners_traducoes
  for all to authenticated
  using (public.pode('inicio') or public.pode('traducoes'))
  with check (public.pode('inicio') or public.pode('traducoes'));

create policy "público lê categorias ativas" on public.categorias
  for select to anonymous, authenticated using (ativo);
create policy "equipe gerencia categorias" on public.categorias
  for all to authenticated using (public.pode('categorias')) with check (public.pode('categorias'));

create policy "público lê traduções de categorias ativas" on public.categorias_traducoes
  for select to anonymous, authenticated
  using (exists (select 1 from public.categorias c where c.id = categorias_traducoes.categoria_id and c.ativo));
create policy "equipe gerencia traduções de categorias" on public.categorias_traducoes
  for all to authenticated
  using (public.pode('categorias') or public.pode('traducoes'))
  with check (public.pode('categorias') or public.pode('traducoes'));

create policy "público lê configurações públicas" on public.configuracoes
  for select to anonymous, authenticated using (publico);
create policy "equipe gerencia configurações" on public.configuracoes
  for all to authenticated using (public.pode('configuracoes')) with check (public.pode('configuracoes'));

create policy "público lê eventos publicados" on public.eventos
  for select to anonymous, authenticated using (status = 'publicado');
create policy "equipe gerencia eventos" on public.eventos
  for all to authenticated using (public.pode('eventos')) with check (public.pode('eventos'));

create policy "público lê traduções de eventos publicados" on public.eventos_traducoes
  for select to anonymous, authenticated
  using (exists (select 1 from public.eventos e where e.id = eventos_traducoes.evento_id and e.status = 'publicado'));
create policy "equipe gerencia traduções de eventos" on public.eventos_traducoes
  for all to authenticated
  using (public.pode('eventos') or public.pode('traducoes'))
  with check (public.pode('eventos') or public.pode('traducoes'));

create policy "público lê fotos de locais publicados" on public.fotos
  for select to anonymous, authenticated
  using (exists (select 1 from public.locais l where l.id = fotos.local_id and l.status = 'publicado'));
create policy "equipe gerencia fotos" on public.fotos
  for all to authenticated using (public.pode('locais')) with check (public.pode('locais'));

create policy "admin lê histórico" on public.historico
  for select to authenticated using (public.eh_admin());

create policy "público lê locais publicados" on public.locais
  for select to anonymous, authenticated using (status = 'publicado');
create policy "equipe gerencia locais" on public.locais
  for all to authenticated using (public.pode('locais')) with check (public.pode('locais'));

create policy "público lê traduções de locais publicados" on public.locais_traducoes
  for select to anonymous, authenticated
  using (exists (select 1 from public.locais l where l.id = locais_traducoes.local_id and l.status = 'publicado'));
create policy "equipe gerencia traduções de locais" on public.locais_traducoes
  for all to authenticated
  using (public.pode('locais') or public.pode('traducoes'))
  with check (public.pode('locais') or public.pode('traducoes'));

create policy "público lê o mapa ativo" on public.mapas
  for select to anonymous, authenticated using (ativo);
create policy "equipe gerencia mapas" on public.mapas
  for all to authenticated using (public.pode('mapa')) with check (public.pode('mapa'));

create policy "público lê marcadores visíveis" on public.marcadores
  for select to anonymous, authenticated
  using (ativo
    and exists (select 1 from public.mapas m where m.id = marcadores.mapa_id and m.ativo)
    and exists (select 1 from public.locais l where l.id = marcadores.local_id and l.status = 'publicado'));
create policy "equipe gerencia marcadores" on public.marcadores
  for all to authenticated using (public.pode('mapa')) with check (public.pode('mapa'));

create policy "público lê notícias publicadas" on public.noticias
  for select to anonymous, authenticated using (status = 'publicado');
create policy "equipe gerencia notícias" on public.noticias
  for all to authenticated using (public.pode('noticias')) with check (public.pode('noticias'));

create policy "público lê traduções de notícias publicadas" on public.noticias_traducoes
  for select to anonymous, authenticated
  using (exists (select 1 from public.noticias n where n.id = noticias_traducoes.noticia_id and n.status = 'publicado'));
create policy "equipe gerencia traduções de notícias" on public.noticias_traducoes
  for all to authenticated
  using (public.pode('noticias') or public.pode('traducoes'))
  with check (public.pode('noticias') or public.pode('traducoes'));

create policy "ver o próprio perfil ou admin vê todos" on public.perfis
  for select to authenticated using (id = (select public.usuario_atual()) or public.eh_admin());
create policy "admin gerencia perfis" on public.perfis
  for all to authenticated using (public.eh_admin()) with check (public.eh_admin());

create policy "ver as próprias permissões ou admin" on public.permissoes_editor
  for select to authenticated using (perfil_id = (select public.usuario_atual()) or public.eh_admin());
create policy "admin gerencia permissões" on public.permissoes_editor
  for all to authenticated using (public.eh_admin()) with check (public.eh_admin());

create policy "público lê seções da página inicial" on public.secoes_inicio
  for select to anonymous, authenticated using (true);
create policy "equipe gerencia seções" on public.secoes_inicio
  for all to authenticated using (public.pode('inicio')) with check (public.pode('inicio'));
