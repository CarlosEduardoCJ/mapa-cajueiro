-- Código no celular (verificação em duas etapas / MFA).
-- Quem ATIVOU o código só tem poder no painel depois de digitá-lo (login "aal2").
-- Quem ainda não ativou continua entrando só com a senha (ninguém fica trancado fora).
-- Como todas as regras de escrita do banco e do Storage passam por eh_admin() e pode(),
-- basta colocar a conferência nessas duas funções.

-- Devolve true se a conta não tem código ativo, ou se já digitou o código neste login
create or replace function public.codigo_ok()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select auth.jwt() ->> 'aal'), 'aal1') = 'aal2'
      or not exists (
        select 1 from auth.mfa_factors f
        where f.user_id = (select auth.uid()) and f.status = 'verified'
      );
$$;

-- Só as funções do próprio banco usam esta; ninguém chama de fora
revoke execute on function public.codigo_ok() from public, anon, authenticated;

create or replace function public.eh_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.perfis
    where id = (select auth.uid()) and papel = 'admin' and ativo
  ) and public.codigo_ok();
$$;

create or replace function public.pode(p_modulo text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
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

-- COMO DESFAZER: recriar eh_admin() e pode() sem "and public.codigo_ok()" e apagar codigo_ok().
