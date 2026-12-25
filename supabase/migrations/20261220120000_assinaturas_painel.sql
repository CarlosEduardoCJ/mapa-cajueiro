-- =====================================================================
-- ASSINATURAS — Etapa 2: o que o PAINEL FINANCEIRO precisa do banco
-- =====================================================================
-- Depende de 20261219120000_assinaturas_base (Etapa 1). NÃO aplicada na produção.
--
-- O que faz:
--   1. separa a regra "o local está coberto?" (assinatura, cortesia ou isenção)
--      da regra de visibilidade. Assim a SIMULAÇÃO usa exatamente a mesma regra
--      que o site, mesmo com a cobrança desligada;
--   2. funções só de LEITURA para o painel (situação de cada local, resumo,
--      cobranças com situação). A tela mostra o que o banco calcula: nenhuma
--      regra de negócio fica no navegador;
--   3. funções do painel com CHAVE DE OPERAÇÃO (idempotência): se o mesmo
--      pedido chegar duas vezes (clique duplo, reenvio depois de falha de
--      rede), ele vale uma vez só. Isso vale para criar assinatura, cortesia,
--      cobrança, responsável e plano. (registrar_pagamento já tinha isso.)
--   4. vincular um responsável financeiro a uma assinatura.
--
-- Não muda nenhuma tabela da Etapa 1 nem do site. Reverter: supabase/reverter/.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. "Coberto" separado de "visível"
-- ---------------------------------------------------------------------
-- O local está coberto numa data: isento OU tem assinatura que cobre a data.
-- (Não olha o status editorial nem o interruptor.)
create function public.local_coberto_em(p_local_id uuid, p_data date)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.isencoes_cobranca i where i.local_id = p_local_id)
      or exists (
        select 1 from public.assinaturas a
        cross join public.cobranca_config c
        where a.local_id = p_local_id
          and (
            (a.cancelada_em is null and p_data <= a.vence_em + c.tolerancia_dias)
            or (a.cancelada_em is not null and p_data <= a.vence_em)  -- cancelada: até o fim do período pago
          )
          -- assinatura paga só vale com pelo menos um pagamento confirmado e não estornado
          and (a.tipo = 'cortesia'
               or exists (select 1 from public.pagamentos p
                           where p.assinatura_id = a.id and p.estornado_em is null))
      );
$$;

-- A regra de visibilidade passa a usar a função acima (resultado idêntico ao da Etapa 1)
create or replace function public.local_visivel_em(p_local_id uuid, p_data date)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.locais l
    cross join public.cobranca_config c
    where l.id = p_local_id
      and l.status = 'publicado'                   -- o editorial manda primeiro
      and (not c.ativa                             -- interruptor desligado: igual a hoje
           or public.local_coberto_em(l.id, p_data))
  );
$$;

-- ---------------------------------------------------------------------
-- 2. Chaves de operação (idempotência das funções do painel)
-- Guarda só um resumo (hash) dos dados enviados, nunca os dados pessoais.
-- ---------------------------------------------------------------------
create table public.operacoes_financeiras (
  chave text primary key check (length(chave) between 8 and 200),
  operacao text not null,
  parametros_hash text not null,
  resultado text,
  usuario_id uuid,
  criado_em timestamptz not null default now()
);
alter table public.operacoes_financeiras enable row level security;
revoke all on public.operacoes_financeiras from anon, authenticated, service_role;

-- Começa uma operação com chave. Devolve:
--   null  → chave nova: a operação deve ser feita agora;
--   texto → a mesma operação já foi feita com esta chave: devolver este resultado.
-- A mesma chave com outra operação ou outros dados dá erro.
-- Se dois pedidos iguais chegam juntos, o segundo espera o primeiro terminar.
create function public.operacao_inicio(p_chave text, p_operacao text, p_parametros jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_hash text := md5(coalesce(p_parametros::text, ''));
  v_linha public.operacoes_financeiras;
begin
  if p_chave is null or length(p_chave) < 8 or length(p_chave) > 200 then
    raise exception 'Chave da operação inválida.';
  end if;
  insert into public.operacoes_financeiras (chave, operacao, parametros_hash, usuario_id)
  values (p_chave, p_operacao, v_hash, (select auth.uid()))
  on conflict (chave) do nothing;
  if found then
    return null;                                  -- chave nova
  end if;
  select * into v_linha from public.operacoes_financeiras where chave = p_chave;
  if v_linha.operacao <> p_operacao or v_linha.parametros_hash <> v_hash then
    raise exception 'Esta chave de operação já foi usada com outros dados.' using errcode = '23505';
  end if;
  if v_linha.resultado is null then
    raise exception 'Operação com esta chave não terminou. Atualize a página e confira.';
  end if;
  return v_linha.resultado;
end $$;

create function public.operacao_fim(p_chave text, p_resultado text)
returns void language sql security definer set search_path = '' as $$
  update public.operacoes_financeiras set resultado = p_resultado where chave = p_chave;
$$;

-- Confere a permissão ANTES de gravar a chave (quem não tem acesso não suja a tabela)
create function public.exigir_financeiro_leitura()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.financeiro_ok() then
    raise exception 'Sem permissão financeira (é preciso o módulo financeiro e o código do celular).'
      using errcode = '42501';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 3. Funções do painel com chave de operação
-- (chamam as funções da Etapa 1, que conferem a permissão e auditam)
-- ---------------------------------------------------------------------
create function public.fin_criar_assinatura(p_chave text, p_local_id uuid, p_plano_id uuid, p_valor_centavos integer,
                                            p_meses integer, p_primeiro_vencimento date,
                                            p_contato_id uuid default null, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_res text; v_id uuid;
begin
  perform public.exigir_financeiro_leitura();
  v_res := public.operacao_inicio(p_chave, 'criar_assinatura',
             jsonb_build_array(p_local_id, p_plano_id, p_valor_centavos, p_meses, p_primeiro_vencimento, p_contato_id, p_motivo));
  if v_res is not null then return v_res::uuid; end if;
  v_id := public.criar_assinatura(p_local_id, p_plano_id, p_valor_centavos, p_meses, p_primeiro_vencimento, p_contato_id, p_motivo);
  perform public.operacao_fim(p_chave, v_id::text);
  return v_id;
end $$;

create function public.fin_conceder_cortesia(p_chave text, p_local_id uuid, p_dias integer, p_motivo text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_res text; v_id uuid;
begin
  perform public.exigir_financeiro_leitura();
  v_res := public.operacao_inicio(p_chave, 'conceder_cortesia', jsonb_build_array(p_local_id, p_dias, p_motivo));
  if v_res is not null then return v_res::uuid; end if;
  v_id := public.conceder_cortesia(p_local_id, p_dias, p_motivo);
  perform public.operacao_fim(p_chave, v_id::text);
  return v_id;
end $$;

create function public.fin_criar_cobranca(p_chave text, p_assinatura_id uuid, p_vencimento date, p_valor_centavos integer default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_res text; v_id uuid;
begin
  perform public.exigir_financeiro_leitura();
  v_res := public.operacao_inicio(p_chave, 'criar_cobranca', jsonb_build_array(p_assinatura_id, p_vencimento, p_valor_centavos));
  if v_res is not null then return v_res::uuid; end if;
  v_id := public.criar_cobranca(p_assinatura_id, p_vencimento, p_valor_centavos);
  perform public.operacao_fim(p_chave, v_id::text);
  return v_id;
end $$;

create function public.fin_salvar_contato(p_chave text, p_id uuid, p_nome text, p_documento text,
                                          p_email text, p_whatsapp text, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_res text; v_id uuid;
begin
  perform public.exigir_financeiro_leitura();
  v_res := public.operacao_inicio(p_chave, 'salvar_contato',
             jsonb_build_array(p_id, p_nome, p_documento, p_email, p_whatsapp, p_motivo));
  if v_res is not null then return v_res::uuid; end if;
  v_id := public.salvar_contato_financeiro(p_id, p_nome, p_documento, p_email, p_whatsapp, p_motivo);
  perform public.operacao_fim(p_chave, v_id::text);
  return v_id;
end $$;

create function public.fin_salvar_plano(p_chave text, p_id uuid, p_nome text, p_descricao text, p_valor_centavos integer,
                                        p_meses integer, p_ativo boolean, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_res text; v_id uuid;
begin
  perform public.exigir_financeiro_leitura();
  v_res := public.operacao_inicio(p_chave, 'salvar_plano',
             jsonb_build_array(p_id, p_nome, p_descricao, p_valor_centavos, p_meses, p_ativo, p_motivo));
  if v_res is not null then return v_res::uuid; end if;
  v_id := public.salvar_plano(p_id, p_nome, p_descricao, p_valor_centavos, p_meses, p_ativo, p_motivo);
  perform public.operacao_fim(p_chave, v_id::text);
  return v_id;
end $$;

-- Liga (ou desliga, com p_contato_id nulo) um responsável financeiro a uma assinatura.
-- Um mesmo responsável pode ter vários estabelecimentos. Repetir não muda nada.
create function public.fin_vincular_contato(p_assinatura_id uuid, p_contato_id uuid, p_motivo text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('vincular_contato', p_motivo);
  if p_contato_id is not null and not exists (select 1 from public.contatos_financeiros where id = p_contato_id) then
    raise exception 'Responsável não encontrado.';
  end if;
  update public.assinaturas set contato_id = p_contato_id
   where id = p_assinatura_id and contato_id is distinct from p_contato_id;
  if not found and not exists (select 1 from public.assinaturas where id = p_assinatura_id) then
    raise exception 'Assinatura não encontrada.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 4. Leituras do painel (só com permissão financeira)
-- ---------------------------------------------------------------------

-- Situação de cada local numa data (padrão: hoje em Fortaleza).
-- situacao: isento | sem_assinatura | cortesia | aguardando_pagamento | em_dia |
--           em_tolerancia | suspensa | cancelada_no_periodo | encerrada
-- coberto:        a regra de cobrança deixaria o local no ar nessa data
-- ficaria_oculto: publicado e não coberto (é o que some se a cobrança estiver ligada)
-- visivel:        o que o site realmente faz nessa data (considera o interruptor)
create function public.fin_situacao_locais(p_data date default null)
returns table (
  local_id uuid, local_nome text, local_slug text, local_tipo text, local_status text, eh_demonstracao boolean,
  isento boolean, motivo_isencao text,
  assinatura_id uuid, assinatura_tipo text, valor_centavos integer, meses smallint, vence_em date,
  dia_vencimento smallint, cancelada_em timestamptz, revisao_pendente boolean, sincronizar_asaas boolean,
  contato_id uuid, contato_nome text, tem_pagamento boolean,
  situacao text, dias_para_vencer integer, coberto boolean, ficaria_oculto boolean, visivel boolean
)
language plpgsql stable security definer set search_path = '' as $$
declare v_data date; v_tol integer;
begin
  perform public.exigir_financeiro_leitura();
  v_data := coalesce(p_data, public.data_cobranca(now()));
  select c.tolerancia_dias into v_tol from public.cobranca_config c;
  return query
  with atual as (
    -- a assinatura em vigor; se não houver, a mais recente
    select distinct on (a.local_id) a.*
      from public.assinaturas a
     order by a.local_id, (a.cancelada_em is null) desc, a.criado_em desc
  )
  select l.id, l.nome, l.slug, l.tipo::text, l.status::text, l.eh_demonstracao,
         i.local_id is not null, i.motivo,
         a.id, a.tipo, a.valor_centavos, a.meses, a.vence_em,
         a.dia_vencimento, a.cancelada_em, coalesce(a.revisao_pendente, false), coalesce(a.sincronizar_asaas, false),
         a.contato_id, ct.nome,
         coalesce(pg.tem, false),
         case
           when i.local_id is not null then 'isento'
           when a.id is null then 'sem_assinatura'
           when a.cancelada_em is not null then
             case when v_data <= a.vence_em then 'cancelada_no_periodo' else 'encerrada' end
           when a.tipo = 'paga' and not coalesce(pg.tem, false) then 'aguardando_pagamento'
           when v_data <= a.vence_em then case when a.tipo = 'cortesia' then 'cortesia' else 'em_dia' end
           when v_data <= a.vence_em + v_tol then 'em_tolerancia'
           else 'suspensa'
         end,
         case when a.id is null then null else (a.vence_em - v_data) end,
         public.local_coberto_em(l.id, v_data),
         l.status = 'publicado' and not public.local_coberto_em(l.id, v_data),
         public.local_visivel_em(l.id, v_data)
    from public.locais l
    left join public.isencoes_cobranca i on i.local_id = l.id
    left join atual a on a.local_id = l.id
    left join public.contatos_financeiros ct on ct.id = a.contato_id
    left join lateral (select true as tem from public.pagamentos p
                        where p.assinatura_id = a.id and p.estornado_em is null limit 1) pg on true
   order by l.nome;
end $$;

-- Cobranças com a situação calculada pelo banco ("vencida" = pendente e com vencimento passado)
create function public.fin_cobrancas()
returns table (
  cobranca_id uuid, assinatura_id uuid, local_id uuid, local_nome text, valor_centavos integer,
  vencimento date, status text, situacao text, pagamento_id uuid, pago_em timestamptz, criado_em timestamptz
)
language plpgsql stable security definer set search_path = '' as $$
declare v_hoje date := public.data_cobranca(now());
begin
  perform public.exigir_financeiro_leitura();
  return query
  select c.id, c.assinatura_id, a.local_id, l.nome, c.valor_centavos, c.vencimento, c.status,
         case when c.status = 'pendente' and c.vencimento < v_hoje then 'vencida'
              when c.status = 'vencida' then 'vencida'
              else c.status end,
         p.id, p.pago_em, c.criado_em
    from public.cobrancas c
    join public.assinaturas a on a.id = c.assinatura_id
    join public.locais l on l.id = a.local_id
    left join lateral (select p.id, p.pago_em from public.pagamentos p
                        where p.cobranca_id = c.id order by p.criado_em desc limit 1) p on true
   order by c.vencimento desc, c.criado_em desc;
end $$;

-- Resumo do painel. Receita = pagamentos confirmados e não estornados no período
-- (pela data do pagamento em Fortaleza). A receber = cobranças pendentes.
create function public.fin_resumo(p_inicio date, p_fim date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_hoje date := public.data_cobranca(now()); v_res jsonb;
begin
  perform public.exigir_financeiro_leitura();
  if p_inicio is null or p_fim is null or p_fim < p_inicio then
    raise exception 'Período inválido.';
  end if;
  select jsonb_build_object(
    'inicio', p_inicio, 'fim', p_fim, 'hoje', v_hoje,
    'cobranca_ativa', (select ativa from public.cobranca_config),
    'recebido_centavos', coalesce((select sum(p.valor_centavos) from public.pagamentos p
                                    where p.estornado_em is null
                                      and public.data_cobranca(p.pago_em) between p_inicio and p_fim), 0),
    'pagamentos_no_periodo', (select count(*) from public.pagamentos p
                               where p.estornado_em is null
                                 and public.data_cobranca(p.pago_em) between p_inicio and p_fim),
    'estornado_centavos', coalesce((select sum(p.valor_centavos) from public.pagamentos p
                                     where p.estornado_em is not null
                                       and public.data_cobranca(p.estornado_em) between p_inicio and p_fim), 0),
    'a_receber_centavos', coalesce((select sum(c.valor_centavos) from public.cobrancas c
                                     where c.status in ('pendente', 'vencida') and c.vencimento >= v_hoje), 0),
    'vencido_centavos', coalesce((select sum(c.valor_centavos) from public.cobrancas c
                                   where c.status in ('pendente', 'vencida') and c.vencimento < v_hoje), 0)
  ) into v_res;
  return v_res;
end $$;

-- ---------------------------------------------------------------------
-- 5. Permissões
-- ---------------------------------------------------------------------
revoke all on function
  public.local_coberto_em(uuid, date),
  public.operacao_inicio(text, text, jsonb), public.operacao_fim(text, text),
  public.exigir_financeiro_leitura(),
  public.fin_criar_assinatura(text, uuid, uuid, integer, integer, date, uuid, text),
  public.fin_conceder_cortesia(text, uuid, integer, text),
  public.fin_criar_cobranca(text, uuid, date, integer),
  public.fin_salvar_contato(text, uuid, text, text, text, text, text),
  public.fin_salvar_plano(text, uuid, text, text, integer, integer, boolean, text),
  public.fin_vincular_contato(uuid, uuid, text),
  public.fin_situacao_locais(date), public.fin_cobrancas(), public.fin_resumo(date, date)
  from public, anon, authenticated, service_role;

grant execute on function
  public.fin_criar_assinatura(text, uuid, uuid, integer, integer, date, uuid, text),
  public.fin_conceder_cortesia(text, uuid, integer, text),
  public.fin_criar_cobranca(text, uuid, date, integer),
  public.fin_salvar_contato(text, uuid, text, text, text, text, text),
  public.fin_salvar_plano(text, uuid, text, text, integer, integer, boolean, text),
  public.fin_vincular_contato(uuid, uuid, text),
  public.fin_situacao_locais(date), public.fin_cobrancas(), public.fin_resumo(date, date)
  to authenticated;
