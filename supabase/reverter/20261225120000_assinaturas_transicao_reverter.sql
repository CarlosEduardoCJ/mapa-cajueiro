-- =====================================================================
-- REVERTER 20261225120000_assinaturas_transicao (prévia e trava da ativação)
-- =====================================================================
-- Volta exatamente à Etapa 2: apaga a prévia, a versão com confirmação e o
-- núcleo, e devolve ativacao_comercial_inicial(motivo) ao texto da Etapa 1.
-- Não apaga dados. Rode antes dos reverters das Etapas 2 e 1.
-- =====================================================================
drop function public.ativacao_comercial_inicial(text, integer);
drop function public.ativacao_comercial_executar(text, integer);
drop function public.fin_previa_ativacao();

create or replace function public.ativacao_comercial_inicial(p_motivo text)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_cfg public.cobranca_config; v_hoje date; v_qtd integer;
begin
  perform public.exigir_financeiro('ativacao_comercial_inicial', p_motivo);
  if not public.eh_admin() then raise exception 'Só o admin faz a ativação comercial.' using errcode = '42501'; end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  select * into v_cfg from public.cobranca_config for update;
  if v_cfg.ativacao_comercial_em is not null then
    raise exception 'A ativação comercial inicial já foi feita. Para religar depois de uma emergência, use religar_cobranca.';
  end if;
  v_hoje := public.data_cobranca(now());

  insert into public.assinaturas (local_id, tipo, valor_centavos, meses, dia_vencimento, inicio, vence_em, observacoes)
  select l.id, 'cortesia', 0, 1, extract(day from v_hoje + v_cfg.cortesia_transicao_dias)::smallint,
         v_hoje, v_hoje + v_cfg.cortesia_transicao_dias, 'Cortesia de transição'
    from public.locais l
   where l.status = 'publicado'
     and not exists (select 1 from public.isencoes_cobranca i where i.local_id = l.id)
     and not exists (select 1 from public.assinaturas a where a.local_id = l.id and a.cancelada_em is null);
  get diagnostics v_qtd = row_count;

  -- "where id": o Supabase de verdade recusa UPDATE sem WHERE vindo da API (pg_safeupdate)
  update public.cobranca_config set ativa = true, ativacao_comercial_em = now() where id;
  return v_qtd;
end $$;
