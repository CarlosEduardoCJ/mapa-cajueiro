-- =====================================================================
-- AMBIENTE LOCAL DE TESTES — imitação mínima do Supabase
-- =====================================================================
-- NÃO É UMA MIGRAÇÃO. Nunca rode este arquivo no Supabase de verdade.
-- Ele só existe para testar as migrações num Postgres 17 comum
-- (scripts/testar-banco-local.sh), sem Docker.
--
-- O que ele imita do Supabase:
--   • os papéis anon, authenticated e service_role;
--   • auth.users, auth.mfa_factors, auth.uid(), auth.jwt() e auth.role(),
--     lendo o "login" da configuração request.jwt.claims (como o Supabase faz);
--   • storage.buckets e storage.objects (só o necessário para as migrações);
--   • as permissões automáticas que o Supabase dá a anon/authenticated em
--     toda tabela e função nova do schema public (conferido na produção em
--     19/12/2026). É isso que torna os testes de segurança realistas.
--
-- O que ele NÃO imita: a API (PostgREST), o login real, o Storage real,
-- o pg_cron real (há uma versão falsa, instalada pelo script) e o Vault.
-- =====================================================================

-- Papéis do Supabase
-- (papéis valem para o servidor inteiro: só cria se ainda não existirem)
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin noinherit bypassrls; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login noinherit; end if;
end $$;
grant anon, authenticated, service_role to authenticator;

-- O dono dos objetos no Supabase é "postgres", que ignora o RLS (bypassrls).
alter role postgres bypassrls;

grant usage on schema public to anon, authenticated, service_role;

-- ---------------------------------------------------------------------
-- auth
-- ---------------------------------------------------------------------
create schema auth;
grant usage on schema auth to anon, authenticated, service_role;

create table auth.users (
  id uuid primary key default gen_random_uuid(),
  email text unique,
  created_at timestamptz not null default now()
);

create table auth.mfa_factors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  factor_type text not null default 'totp',
  status text not null default 'verified'
);

-- Igual ao Supabase: o "login" vem de request.jwt.claims (JSON).
create function auth.jwt() returns jsonb
language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$$;

create function auth.uid() returns uuid
language sql stable as $$
  select nullif(auth.jwt() ->> 'sub', '')::uuid
$$;

create function auth.role() returns text
language sql stable as $$
  select nullif(auth.jwt() ->> 'role', '')
$$;

grant execute on function auth.jwt(), auth.uid(), auth.role() to anon, authenticated, service_role;

-- ---------------------------------------------------------------------
-- storage (só o que as migrações usam)
-- ---------------------------------------------------------------------
create schema storage;
grant usage on schema storage to anon, authenticated, service_role;

create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz default now()
);

create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets (id),
  name text,
  owner uuid,
  metadata jsonb,
  created_at timestamptz default now()
);
alter table storage.objects enable row level security;
grant select, insert, update, delete on storage.objects to anon, authenticated, service_role;
grant select on storage.buckets to anon, authenticated, service_role;

create schema extensions;

-- ---------------------------------------------------------------------
-- Permissões automáticas iguais às da produção (pg_default_acl, 19/12/2026):
-- toda tabela, sequência e função nova do schema public é liberada para
-- anon, authenticated e service_role — e NÃO para PUBLIC.
-- ---------------------------------------------------------------------
alter default privileges for role postgres in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on sequences to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant execute on functions to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  revoke execute on functions from public;
