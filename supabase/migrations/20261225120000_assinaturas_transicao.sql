-- =====================================================================
-- Assinaturas: prévia e trava da ativação comercial (caso "T31")
-- =====================================================================
-- NÃO APLICADA NA PRODUÇÃO. Entra junto com as Etapas 1 e 2, com aprovação.
--
-- O problema (visto no teste T31 e na homologação H28): a ativação comercial
-- inicial só dá a cortesia de transição a quem NÃO tem assinatura em vigor.
-- Um local com assinatura paga ainda sem o 1º pagamento (ou com assinatura
-- vencida) sumiria do site no mesmo minuto da ativação, sem ninguém perceber.
--
-- A decisão (padrão escolhido pelo Claude em 25/12/2026, a confirmar com o
-- Eduardo): a ativação NÃO esconde ninguém por acidente.
--   • fin_previa_ativacao() mostra, local por local, o que acontece na ativação:
--     ganha a cortesia, continua coberto, é isento ou SUMIRIA (e por quê).
--   • ativacao_comercial_inicial(motivo) continua existindo, mas só funciona
--     quando ninguém sumiria. Se alguém sumiria, ela recusa e diz quantos.
--   • ativacao_comercial_inicial(motivo, quantos_somem) é a forma de ativar
--     mesmo assim: o admin digita o número de locais que vão sumir, igual ao
--     da prévia. Se o número não bater (a situação mudou), recusa.
-- Regularizar um caso antes da ativação: registrar o 1º pagamento, ou
-- cancelar a assinatura paga (aí o local recebe a cortesia de transição),
-- ou isentar, ou tirar o local do ar pelo status editorial.
-- Nada aqui muda a regra de visibilidade nem dá cortesia nova.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Prévia: o que acontece com cada local publicado na ativação (hoje)
-- ---------------------------------------------------------------------
create function public.fin_previa_ativacao()
returns table (local_id uuid, local_nome text, local_tipo text, na_ativacao text, motivo text, assinatura_id uuid, vence_em date)
language plpgsql stable security definer set search_path = '' as $$
declare v_hoje date := public.data_cobranca(now());
begin
  perform public.exigir_financeiro_leitura();
  return query
  select l.id, l.nome, l.tipo::text,
         case
           when i.local_id is not null then 'isento'
           when a.id is null then 'ganha_cortesia'
           when public.local_coberto_em(l.id, v_hoje) then 'continua_coberto'
           else 'sumiria'
         end,
         case
           when i.local_id is not null or a.id is null then null
           when public.local_coberto_em(l.id, v_hoje) then null
           when a.tipo = 'paga' and not exists (select 1 from public.pagamentos p
                                                  where p.assinatura_id = a.id and p.estornado_em is null)
             then 'assinatura paga ainda sem o 1º pagamento'
           when a.tipo = 'cortesia' then 'cortesia já vencida'
           else 'assinatura vencida há mais de 3 dias'
         end,
         a.id, a.vence_em
    from public.locais l
    left join public.isencoes_cobranca i on i.local_id = l.id
    left join public.assinaturas a on a.local_id = l.id and a.cancelada_em is null
   where l.status = 'publicado'
   order by 4 desc, l.nome;
end $$;

-- ---------------------------------------------------------------------
-- 2. Ativação com a trava
-- ---------------------------------------------------------------------
-- Núcleo (interno): confere a trava e faz a ativação. p_quantos_somem nulo =
-- "não aceito que ninguém suma".
create function public.ativacao_comercial_executar(p_motivo text, p_quantos_somem integer)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_cfg public.cobranca_config; v_hoje date; v_qtd integer; v_somem integer; v_nomes text;
begin
  perform public.exigir_financeiro('ativacao_comercial_inicial', p_motivo);
  if not public.eh_admin() then raise exception 'Só o admin faz a ativação comercial.' using errcode = '42501'; end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  select * into v_cfg from public.cobranca_config for update;
  if v_cfg.ativacao_comercial_em is not null then
    raise exception 'A ativação comercial inicial já foi feita. Para religar depois de uma emergência, use religar_cobranca.';
  end if;
  v_hoje := public.data_cobranca(now());

  -- quem sumiria: publicado, não isento, com assinatura em vigor que não cobre hoje
  select count(*), string_agg(l.nome, ', ' order by l.nome)
    into v_somem, v_nomes
    from public.locais l
    join public.assinaturas a on a.local_id = l.id and a.cancelada_em is null
   where l.status = 'publicado'
     and not exists (select 1 from public.isencoes_cobranca i where i.local_id = l.id)
     and not public.local_coberto_em(l.id, v_hoje);

  if v_somem > 0 and p_quantos_somem is null then
    raise exception 'A ativação esconderia % local(is) do site: %. Regularize antes (veja fin_previa_ativacao) ou confirme o número.',
      v_somem, left(v_nomes, 300) using errcode = 'P0001';
  end if;
  if p_quantos_somem is not null and p_quantos_somem <> v_somem then
    raise exception 'O número confirmado (%) não bate com a prévia de agora (%). Confira a prévia de novo.',
      p_quantos_somem, v_somem using errcode = 'P0001';
  end if;
  perform set_config('financeiro.motivo',
    p_motivo || case when v_somem > 0 then ' [confirmado: ' || v_somem || ' local(is) somem na ativação]' else '' end, true);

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

-- A de sempre (mesmo nome e parâmetro): só ativa se ninguém sumiria
create or replace function public.ativacao_comercial_inicial(p_motivo text)
returns integer language plpgsql security definer set search_path = '' as $$
begin
  return public.ativacao_comercial_executar(p_motivo, null);
end $$;

-- Ativar mesmo com locais que somem: o admin confirma o número da prévia
create function public.ativacao_comercial_inicial(p_motivo text, p_quantos_somem integer)
returns integer language plpgsql security definer set search_path = '' as $$
begin
  if p_quantos_somem is null or p_quantos_somem < 0 then
    raise exception 'Informe quantos locais somem (o número da prévia).';
  end if;
  return public.ativacao_comercial_executar(p_motivo, p_quantos_somem);
end $$;

-- ---------------------------------------------------------------------
-- 3. Permissões (o Supabase libera toda função nova para anon e authenticated)
-- ---------------------------------------------------------------------
revoke all on function public.fin_previa_ativacao(), public.ativacao_comercial_executar(text, integer),
                       public.ativacao_comercial_inicial(text, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.fin_previa_ativacao(), public.ativacao_comercial_inicial(text, integer) to authenticated;
