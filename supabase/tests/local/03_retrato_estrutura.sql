-- Retrato da ESTRUTURA do schema public (tabelas, colunas, regras, índices,
-- políticas, funções, gatilhos e permissões). Serve para:
--   1) conferir que o banco local é igual ao da produção (mesma consulta lá);
--   2) provar que a reversão devolve a estrutura exatamente como era.
with linhas as (
  select 'coluna|' || table_name || '.' || column_name || '|' || data_type || '|' || is_nullable || '|' || coalesce(column_default, '') as l
    from information_schema.columns where table_schema = 'public'
  union all
  select 'regra|' || conrelid::regclass || '|' || conname || '|' || pg_get_constraintdef(oid)
    from pg_constraint where connamespace = 'public'::regnamespace
  union all
  select 'indice|' || indexname || '|' || regexp_replace(indexdef, '\s+', ' ', 'g') from pg_indexes where schemaname = 'public'
  union all
  select 'politica|' || tablename || '|' || policyname || '|' || cmd || '|' || roles::text || '|' || regexp_replace(coalesce(qual, ''), '\s+', ' ', 'g') || '|' || regexp_replace(coalesce(with_check, ''), '\s+', ' ', 'g')
    from pg_policies where schemaname = 'public'
  union all
  select 'funcao|' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')|' || md5(p.prosrc) || '|' || p.prosecdef || '|' || coalesce(p.proacl::text, 'padrao')
    from pg_proc p where p.pronamespace = 'public'::regnamespace
  union all
  select 'gatilho|' || event_object_table || '|' || trigger_name || '|' || action_timing || '|' || event_manipulation
    from information_schema.triggers where trigger_schema = 'public'
  union all
  select 'permissao|' || table_name || '|' || grantee || '|' || privilege_type
    from information_schema.role_table_grants
   where table_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role')
  union all
  select 'rls|' || relname || '|' || relrowsecurity from pg_class
   where relnamespace = 'public'::regnamespace and relkind = 'r'
  union all
  select 'enum|' || t.typname || '|' || string_agg(e.enumlabel, ',' order by e.enumsortorder)
    from pg_type t join pg_enum e on e.enumtypid = t.oid
   where t.typnamespace = 'public'::regnamespace group by t.typname
)
select l from linhas order by l;
