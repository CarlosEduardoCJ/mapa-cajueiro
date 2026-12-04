-- JÁ APLICADA no projeto em 04/12/2026 (fica aqui como registro).
-- LGPD (prazo de guarda): o histórico de alterações é apagado depois de 12 meses.
create extension if not exists pg_cron with schema pg_catalog;

create or replace function public.limpar_historico_antigo()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  apagados integer;
begin
  delete from public.historico where criado_em < now() - interval '12 months';
  get diagnostics apagados = row_count;
  return apagados;
end;
$$;

-- só o banco (tarefa agendada) chama esta função; ninguém do site pode chamar
revoke all on function public.limpar_historico_antigo() from public, anon, authenticated;

-- roda todo dia às 06:17 UTC (03:17 em Brasília)
select cron.schedule('limpar-historico-antigo', '17 6 * * *', $$select public.limpar_historico_antigo();$$);
