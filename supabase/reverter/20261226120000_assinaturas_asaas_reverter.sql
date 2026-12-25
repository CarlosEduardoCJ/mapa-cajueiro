-- =====================================================================
-- REVERTER 20261226120000_assinaturas_asaas (integração com o Asaas)
-- =====================================================================
-- Volta exatamente à estrutura de antes: apaga as funções da integração,
-- a tabela de pendências e as colunas novas, e devolve registrar_pagamento
-- e estornar_pagamento ao texto da Etapa 1.
-- ATENÇÃO: apaga as colunas de link/Pix/situação do Asaas e as pendências.
-- Exporte antes se houver dados reais. Os pagamentos ficam (com origem "asaas").
-- =====================================================================
drop function public.fin_resolver_pendencia(bigint, text);
drop function public.fin_pendencias_integracao();
drop function public.fin_cobrancas_integracao();
drop function public.integ_cobrancas_para_conciliar(integer);
drop function public.integ_gerar_cobrancas_ciclo(integer);
drop function public.integ_eventos_para_reprocessar(integer);
drop function public.integ_falha_evento(bigint, text);
drop function public.integ_aplicar_pagamento(bigint, text, jsonb);
drop function public.integ_momento_pagamento(jsonb);
drop function public.integ_erro_cobranca(uuid, text);
drop function public.integ_reservar_envio(uuid);
drop function public.integ_ignorar_evento(bigint, text);
drop function public.integ_vincular_cobranca(uuid, text, text, text, text, text);
drop function public.integ_vincular_cliente(uuid, text);
drop function public.integ_dados_cobranca(uuid);
drop function public.integ_receber_evento(text, text, jsonb);
drop function public.integ_pendencia(text, uuid, text, bigint, text);

create or replace function public.registrar_pagamento(p_assinatura_id uuid, p_valor_centavos integer,
                                           p_pago_em timestamptz, p_forma text, p_chave_idempotencia text,
                                           p_cobranca_id uuid default null, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_ass public.assinaturas;
  v_cob public.cobrancas;
  v_cfg public.cobranca_config;
  v_existente public.pagamentos;
  v_esperado integer;
  v_data date;
  v_tem_pagamento boolean;
  v_ultimo_pago timestamptz;
  v_fim_cortesia date;
  v_tipo text;
  v_fora_de_ordem boolean := false;
  v_inicio date;
  v_novo date;
  v_dia smallint;
  v_id uuid;
begin
  perform public.exigir_financeiro('registrar_pagamento', p_motivo);

  if p_valor_centavos is null or p_valor_centavos <= 0 then
    raise exception 'Pagamento precisa de valor maior que zero (gratuidade é cortesia).';
  end if;
  if p_chave_idempotencia is null or length(p_chave_idempotencia) < 8 then
    raise exception 'Chave de idempotência inválida.';
  end if;

  -- trava a assinatura: dois pagamentos dela ao mesmo tempo esperam um pelo outro
  select * into v_ass from public.assinaturas where id = p_assinatura_id for update;
  if not found then raise exception 'Assinatura não encontrada.'; end if;

  -- idempotência forte (conferida depois da trava)
  select * into v_existente from public.pagamentos where chave_idempotencia = p_chave_idempotencia;
  if found then
    if v_existente.assinatura_id = p_assinatura_id
       and v_existente.cobranca_id is not distinct from p_cobranca_id
       and v_existente.valor_centavos = p_valor_centavos
       and v_existente.pago_em = p_pago_em
       and v_existente.forma = p_forma then
      return v_existente.id;     -- o mesmo pagamento chegou de novo: não faz nada
    end if;
    raise exception 'Esta chave de pagamento já foi usada com outros dados (outra assinatura, cobrança, valor, data ou forma).'
      using errcode = '23505';
  end if;

  if v_ass.tipo <> 'paga' then raise exception 'Cortesia não recebe pagamento: crie uma assinatura paga.'; end if;
  if v_ass.cancelada_em is not null then raise exception 'Assinatura cancelada: crie uma nova.'; end if;
  if p_pago_em is null or p_pago_em > now() + interval '5 minutes' then
    raise exception 'Data do pagamento inválida.';
  end if;
  v_data := public.data_cobranca(p_pago_em);
  if v_data < v_ass.inicio then
    raise exception 'O pagamento não pode ser anterior ao início da assinatura.';
  end if;

  -- valor esperado: o da COBRANÇA, se houver (um reajuste não invalida cobrança antiga);
  -- senão, o preço atual da assinatura
  if p_cobranca_id is not null then
    select * into v_cob from public.cobrancas
     where id = p_cobranca_id and assinatura_id = p_assinatura_id for update;
    if not found then raise exception 'Cobrança não encontrada ou de outra assinatura.'; end if;
    if v_cob.status not in ('pendente', 'vencida') then raise exception 'Cobrança já resolvida.'; end if;
    v_esperado := v_cob.valor_centavos;
  else
    v_esperado := v_ass.valor_centavos;
  end if;
  if p_valor_centavos <> v_esperado and coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Valor diferente do esperado (%): informe o motivo.', v_esperado;
  end if;

  select * into v_cfg from public.cobranca_config;
  select count(*) > 0, max(p.pago_em) into v_tem_pagamento, v_ultimo_pago
    from public.pagamentos p where p.assinatura_id = p_assinatura_id and p.estornado_em is null;

  if not v_tem_pagamento then
    -- PRIMEIRA: começa no dia do pagamento ou, se uma cortesia do local ainda
    -- vale nessa data, no fim dela. Nunca na data-limite do 1º vencimento.
    select max(c.vence_em) into v_fim_cortesia from public.assinaturas c
     where c.local_id = v_ass.local_id and c.tipo = 'cortesia'
       and c.inicio <= v_data and c.vence_em >= v_data;      -- cortesia valendo NA DATA do pagamento
    v_tipo := 'primeira';
    v_inicio := greatest(v_data, coalesce(v_fim_cortesia, v_data));
    v_dia := extract(day from v_inicio)::smallint;
    v_novo := public.somar_meses(v_inicio, v_ass.meses, v_dia);
  elsif p_pago_em < v_ultimo_pago then
    -- FORA DE ORDEM (data anterior a um pagamento já registrado): conta como
    -- renovação a partir do vencimento atual; nunca recalcula o passado.
    v_tipo := 'renovacao';
    v_fora_de_ordem := true;
    v_inicio := v_ass.vence_em;
    v_dia := v_ass.dia_vencimento;
    v_novo := public.somar_meses(v_ass.vence_em, v_ass.meses, v_dia);
  elsif v_data > v_ass.vence_em + v_cfg.tolerancia_dias then
    -- REATIVAÇÃO: período novo e completo a partir do pagamento
    v_tipo := 'reativacao';
    v_inicio := v_data;
    v_dia := extract(day from v_data)::smallint;
    v_novo := public.somar_meses(v_data, v_ass.meses, v_dia);
  else
    -- RENOVAÇÃO (antecipada ou na tolerância): mantém o vencimento e soma o período
    v_tipo := 'renovacao';
    v_inicio := v_ass.vence_em;
    v_dia := v_ass.dia_vencimento;
    v_novo := public.somar_meses(v_ass.vence_em, v_ass.meses, v_dia);
  end if;

  begin
    insert into public.pagamentos (assinatura_id, cobranca_id, chave_idempotencia, valor_centavos, pago_em,
                                   forma, origem, meses, tipo_periodo, fora_de_ordem, periodo_inicio,
                                   vence_em_antes, vence_em_depois, dia_vencimento_antes, dia_vencimento_depois,
                                   registrado_por)
    values (p_assinatura_id, p_cobranca_id, p_chave_idempotencia, p_valor_centavos, p_pago_em,
            p_forma, 'manual', v_ass.meses, v_tipo, v_fora_de_ordem, v_inicio,
            v_ass.vence_em, v_novo, v_ass.dia_vencimento, v_dia,
            (select auth.uid()))
    returning id into v_id;
  exception when unique_violation then
    -- a mesma chave entrou AGORA por outra sessão (outra assinatura): nunca devolve pagamento alheio
    raise exception 'Esta chave de pagamento já foi usada com outros dados (outra assinatura, cobrança, valor, data ou forma).'
      using errcode = '23505';
  end;

  if p_cobranca_id is not null then
    update public.cobrancas set status = 'paga' where id = p_cobranca_id;
  end if;
  update public.assinaturas set vence_em = v_novo, dia_vencimento = v_dia where id = p_assinatura_id;
  return v_id;
end $$;
create or replace function public.estornar_pagamento(p_pagamento_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_pag public.pagamentos;
  v_ass public.assinaturas;
  v_resta public.pagamentos;
begin
  perform public.exigir_financeiro('estornar_pagamento', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo do estorno.'; end if;
  select * into v_pag from public.pagamentos where id = p_pagamento_id;
  if not found then raise exception 'Pagamento não encontrado.'; end if;
  select * into v_ass from public.assinaturas where id = v_pag.assinatura_id for update;
  select * into v_pag from public.pagamentos where id = p_pagamento_id for update;
  if v_pag.estornado_em is not null then return; end if;

  update public.pagamentos set estornado_em = now(), motivo_estorno = p_motivo where id = p_pagamento_id;
  if v_pag.cobranca_id is not null then
    update public.cobrancas set status = 'estornada' where id = v_pag.cobranca_id;
  end if;

  if v_ass.vence_em = v_pag.vence_em_depois then
    select * into v_resta from public.pagamentos p
     where p.assinatura_id = v_ass.id and p.estornado_em is null
     order by p.vence_em_depois desc, p.criado_em desc limit 1;
    if found then
      update public.assinaturas
         set vence_em = v_resta.vence_em_depois, dia_vencimento = v_resta.dia_vencimento_depois
       where id = v_ass.id;
    else
      update public.assinaturas
         set vence_em = greatest(v_pag.vence_em_antes, inicio), dia_vencimento = v_pag.dia_vencimento_antes
       where id = v_ass.id;
    end if;
  else
    update public.assinaturas set revisao_pendente = true where id = v_ass.id;
  end if;
end $$;
drop function public.registrar_pagamento_nucleo(uuid, integer, timestamptz, text, text, uuid, text, text, uuid);
drop function public.estornar_pagamento_nucleo(uuid, text);

drop table public.pendencias_integracao;

drop index public.eventos_integracao_payment_idx;
drop index public.eventos_integracao_fila_idx;
alter table public.eventos_integracao
  drop column asaas_payment_id, drop column proxima_tentativa, drop column tentativas, drop column estado;
alter table public.cobrancas
  drop column enviando_desde, drop column erro_integracao, drop column enviada_asaas_em, drop column asaas_status,
  drop column pix_copia_cola, drop column boleto_url, drop column link_pagamento;
