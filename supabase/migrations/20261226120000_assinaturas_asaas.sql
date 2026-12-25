-- =====================================================================
-- Assinaturas, Etapa 3: integração com o Asaas (SANDBOX primeiro)
-- =====================================================================
-- NÃO APLICADA NA PRODUÇÃO. Só no banco de homologação, com dados fictícios.
--
-- Como funciona (o Asaas é a fonte do DINHEIRO; o banco é a fonte da COBERTURA):
--   1. O painel cria a cobrança no banco (como já fazia) e pede à Edge
--      Function "asaas-acoes" para enviá-la ao Asaas. A função confere o
--      login (financeiro + código do celular), cria o cliente e a cobrança
--      no Asaas e guarda aqui o id e o link oficial de pagamento.
--   2. O Asaas avisa pelo webhook ("asaas-webhook"). O aviso é guardado
--      (sem repetir: o mesmo id de evento entra uma vez só) e respondido
--      com 200 na hora. Depois a função CONSULTA a cobrança na API do Asaas
--      e só então chama integ_aplicar_pagamento com o que a API disse.
--   3. integ_aplicar_pagamento confere cobrança, cliente, valor e situação.
--      Tudo certo: registra o pagamento pelo MESMO núcleo do painel (mesmas
--      regras de período), com origem "asaas" e chave "asaas:<id do Asaas>",
--      então PAYMENT_CONFIRMED e PAYMENT_RECEIVED da mesma cobrança contam
--      uma vez só. Algo diferente: NÃO ativa nada e abre uma pendência.
--   4. A rotina diária ("asaas-rotina") gera as cobranças do próximo ciclo,
--      reprocessa avisos que falharam e confere (concilia) com o Asaas.
-- A regra de visibilidade não muda: o local aparece ou some porque a
-- assinatura passou a cobrir (ou não) a data, nunca por robô.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Colunas novas
-- ---------------------------------------------------------------------
alter table public.cobrancas
  add column link_pagamento text,        -- link oficial do Asaas (fatura: Pix, boleto)
  add column boleto_url text,
  add column pix_copia_cola text,
  add column asaas_status text,          -- última situação informada pela API do Asaas
  add column enviada_asaas_em timestamptz,
  add column erro_integracao text,       -- última falha ao falar com o Asaas (nunca "sucesso" falso)
  add column enviando_desde timestamptz; -- trava contra dois envios ao mesmo tempo (clique duplo)

alter table public.eventos_integracao
  add column estado text not null default 'pendente'
    check (estado in ('pendente', 'processado', 'ignorado', 'revisao', 'erro')),
  add column tentativas smallint not null default 0,
  add column proxima_tentativa timestamptz,
  add column asaas_payment_id text;
create index eventos_integracao_fila_idx on public.eventos_integracao (estado, proxima_tentativa)
  where estado in ('pendente', 'erro');
create index eventos_integracao_payment_idx on public.eventos_integracao (asaas_payment_id);

-- Pendências: tudo o que a integração não resolve sozinha vai para uma pessoa
create table public.pendencias_integracao (
  id bigint generated always as identity primary key,
  criada_em timestamptz not null default now(),
  tipo text not null check (tipo in ('cobranca_desconhecida', 'referencia_diferente', 'cliente_diferente',
    'valor_diferente', 'pagamento_recusado', 'estorno_parcial', 'chargeback', 'divergencia_conciliacao',
    'evento_sem_solucao', 'cobranca_apagada_paga')),
  cobranca_id uuid references public.cobrancas (id) on delete restrict,
  asaas_payment_id text,
  evento_id bigint references public.eventos_integracao (id) on delete restrict,
  detalhe text not null,
  resolvida_em timestamptz,
  resolvida_por uuid,
  resolucao text
);
-- a mesma pendência aberta não se repete (o Asaas reenvia avisos)
create unique index pendencias_integracao_aberta_unica on public.pendencias_integracao (tipo, asaas_payment_id)
  where resolvida_em is null and asaas_payment_id is not null;

create trigger pendencias_integracao_auditoria after insert or update or delete on public.pendencias_integracao
  for each row execute function public.auditar_financeiro();

alter table public.pendencias_integracao enable row level security;
revoke all on public.pendencias_integracao from anon, authenticated, service_role;
grant select on public.pendencias_integracao to authenticated;
revoke all on sequence public.pendencias_integracao_id_seq from anon, authenticated, service_role;
create policy "financeiro lê pendências de integração" on public.pendencias_integracao
  for select to authenticated using (public.financeiro_ok());

-- ---------------------------------------------------------------------
-- 2. Núcleos: as MESMAS regras de pagamento e estorno da Etapa 1, sem a
--    conferência de login (quem chama confere: o painel exige o financeiro
--    com código; a integração só roda como servidor).
-- ---------------------------------------------------------------------
create function public.registrar_pagamento_nucleo(p_assinatura_id uuid, p_valor_centavos integer,
                                           p_pago_em timestamptz, p_forma text, p_chave_idempotencia text,
                                           p_cobranca_id uuid, p_motivo text, p_origem text, p_registrado_por uuid)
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
  -- (a permissão é conferida por quem chama: o painel ou a integração)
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
            p_forma, p_origem, v_ass.meses, v_tipo, v_fora_de_ordem, v_inicio,
            v_ass.vence_em, v_novo, v_ass.dia_vencimento, v_dia,
            p_registrado_por)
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
create function public.estornar_pagamento_nucleo(p_pagamento_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_pag public.pagamentos;
  v_ass public.assinaturas;
  v_resta public.pagamentos;
begin
  -- (a permissão é conferida por quem chama: o painel ou a integração)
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

-- O painel continua chamando as mesmas funções, com o mesmo resultado de antes
create or replace function public.registrar_pagamento(p_assinatura_id uuid, p_valor_centavos integer,
                                           p_pago_em timestamptz, p_forma text, p_chave_idempotencia text,
                                           p_cobranca_id uuid default null, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('registrar_pagamento', p_motivo);
  if p_chave_idempotencia like 'asaas:%' then
    raise exception 'Chaves "asaas:" são reservadas para a integração.';
  end if;
  return public.registrar_pagamento_nucleo(p_assinatura_id, p_valor_centavos, p_pago_em, p_forma,
           p_chave_idempotencia, p_cobranca_id, p_motivo, 'manual', (select auth.uid()));
end $$;

create or replace function public.estornar_pagamento(p_pagamento_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('estornar_pagamento', p_motivo);
  perform public.estornar_pagamento_nucleo(p_pagamento_id, p_motivo);
end $$;

-- ---------------------------------------------------------------------
-- 3. Funções da integração (SÓ o servidor: Edge Functions com service_role)
-- ---------------------------------------------------------------------

-- Abre uma pendência (não repete a mesma pendência aberta)
create function public.integ_pendencia(p_tipo text, p_cobranca_id uuid, p_payment_id text, p_evento_id bigint, p_detalhe text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('financeiro.acao', 'integracao_pendencia', true);
  insert into public.pendencias_integracao (tipo, cobranca_id, asaas_payment_id, evento_id, detalhe)
  values (p_tipo, p_cobranca_id, p_payment_id, p_evento_id, left(p_detalhe, 500))
  on conflict (tipo, asaas_payment_id) where resolvida_em is null and asaas_payment_id is not null do nothing;
end $$;

-- Guarda um aviso do Asaas. Devolve o id e se é novo (o mesmo evento entra uma vez só).
create function public.integ_receber_evento(p_evento_id text, p_tipo text, p_payload jsonb)
returns table (id bigint, novo boolean, estado text)
language plpgsql security definer set search_path = '' as $$
declare v_id bigint;
begin
  if coalesce(btrim(p_evento_id), '') = '' or coalesce(btrim(p_tipo), '') = '' then
    raise exception 'Aviso sem id ou sem tipo.';
  end if;
  perform set_config('financeiro.acao', 'integracao_receber_evento', true);
  insert into public.eventos_integracao (provedor, evento_id, tipo, payload, asaas_payment_id)
  values ('asaas', left(p_evento_id, 200), left(p_tipo, 100), p_payload, left(p_payload #>> '{payment,id}', 100))
  on conflict (provedor, evento_id) do nothing
  returning eventos_integracao.id into v_id;
  if v_id is not null then
    return query select v_id, true, 'pendente'::text;
  else
    return query select e.id, false, e.estado from public.eventos_integracao e
                  where e.provedor = 'asaas' and e.evento_id = left(p_evento_id, 200);
  end if;
end $$;

-- Dados para enviar uma cobrança ao Asaas (com as conferências antes de enviar)
create function public.integ_dados_cobranca(p_cobranca_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_cob public.cobrancas; v_ass public.assinaturas; v_ct public.contatos_financeiros; v_nome text;
begin
  select * into v_cob from public.cobrancas where id = p_cobranca_id;
  if not found then raise exception 'Cobrança não encontrada.'; end if;
  if v_cob.status not in ('pendente', 'vencida') then raise exception 'Só cobranças pendentes vão ao Asaas (esta está %).', v_cob.status; end if;
  select * into v_ass from public.assinaturas where id = v_cob.assinatura_id;
  if v_ass.cancelada_em is not null then raise exception 'Assinatura cancelada.'; end if;
  if v_ass.contato_id is null then raise exception 'Esta assinatura não tem responsável financeiro (quem paga).'; end if;
  select * into v_ct from public.contatos_financeiros where id = v_ass.contato_id;
  if v_ct.documento is null then raise exception 'O responsável precisa de CPF ou CNPJ para o Asaas.'; end if;
  select nome into v_nome from public.locais where id = v_ass.local_id;
  return jsonb_build_object(
    'cobranca_id', v_cob.id, 'valor_centavos', v_cob.valor_centavos, 'vencimento', v_cob.vencimento,
    'asaas_payment_id', v_cob.asaas_payment_id, 'link_pagamento', v_cob.link_pagamento,
    'local_nome', v_nome, 'meses', v_ass.meses,
    'contato', jsonb_build_object('id', v_ct.id, 'nome', v_ct.nome, 'documento', v_ct.documento,
                                  'email', v_ct.email, 'whatsapp', v_ct.whatsapp, 'asaas_customer_id', v_ct.asaas_customer_id));
end $$;

create function public.integ_vincular_cliente(p_contato_id uuid, p_customer_id text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_atual text;
begin
  perform set_config('financeiro.acao', 'integracao_vincular_cliente', true);
  select asaas_customer_id into v_atual from public.contatos_financeiros where id = p_contato_id for update;
  if not found then raise exception 'Responsável não encontrado.'; end if;
  if v_atual is not null and v_atual <> p_customer_id then
    raise exception 'Este responsável já está ligado a outro cliente no Asaas.';
  end if;
  update public.contatos_financeiros set asaas_customer_id = p_customer_id
   where id = p_contato_id and asaas_customer_id is null;
end $$;

create function public.integ_vincular_cobranca(p_cobranca_id uuid, p_payment_id text, p_link text,
                                               p_boleto text, p_pix text, p_status text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_atual text;
begin
  perform set_config('financeiro.acao', 'integracao_vincular_cobranca', true);
  select asaas_payment_id into v_atual from public.cobrancas where id = p_cobranca_id for update;
  if not found then raise exception 'Cobrança não encontrada.'; end if;
  if v_atual is not null and v_atual <> p_payment_id then
    raise exception 'Esta cobrança já está ligada a outra cobrança no Asaas.';
  end if;
  -- o link vai para a tela da equipe: só endereço https (nunca "javascript:" ou outro esquema)
  if (p_link is not null and p_link !~ '^https://[^\s"<>]+$') or (p_boleto is not null and p_boleto !~ '^https://[^\s"<>]+$') then
    raise exception 'Link de pagamento inválido (só https).';
  end if;
  update public.cobrancas
     set asaas_payment_id = p_payment_id, link_pagamento = p_link, boleto_url = p_boleto,
         pix_copia_cola = coalesce(p_pix, pix_copia_cola), asaas_status = p_status,
         enviada_asaas_em = coalesce(enviada_asaas_em, now()), erro_integracao = null, enviando_desde = null
   where id = p_cobranca_id;
end $$;

create function public.integ_erro_cobranca(p_cobranca_id uuid, p_erro text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('financeiro.acao', 'integracao_erro_cobranca', true);
  update public.cobrancas set erro_integracao = left(p_erro, 300), enviando_desde = null where id = p_cobranca_id;
end $$;

-- Reserva o envio de uma cobrança ao Asaas: só um envio por vez (clique duplo, rotina e
-- painel juntos). Devolve false se outra pessoa/rotina já está enviando há menos de 2 minutos.
create function public.integ_reservar_envio(p_cobranca_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('financeiro.acao', 'integracao_reservar_envio', true);
  update public.cobrancas set enviando_desde = now()
   where id = p_cobranca_id and asaas_payment_id is null
     and (enviando_desde is null or enviando_desde < now() - interval '2 minutes');
  return found;
end $$;

-- Aviso que não é de cobrança (ex.: outros produtos do Asaas): fica guardado e marcado como ignorado
create function public.integ_ignorar_evento(p_evento_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('financeiro.acao', 'integracao_ignorar_evento', true);
  update public.eventos_integracao set estado = 'ignorado', processado_em = now(), resultado = left(p_motivo, 200)
   where id = p_evento_id and estado in ('pendente', 'erro');
end $$;

-- Data em que o dinheiro entrou (o que o Asaas informa), como momento no fuso da cobrança.
-- Dia anterior: meio-dia em Fortaleza. Hoje: agora (o núcleo recusa data no futuro).
create function public.integ_momento_pagamento(p_pagamento jsonb)
returns timestamptz language plpgsql stable security definer set search_path = '' as $$
declare v_dia date; v_momento timestamptz;
begin
  v_dia := coalesce(nullif(p_pagamento ->> 'clientPaymentDate', ''), nullif(p_pagamento ->> 'paymentDate', ''),
                    nullif(p_pagamento ->> 'confirmedDate', ''))::date;
  if v_dia is null then return now(); end if;
  v_momento := (v_dia::text || ' 12:00')::timestamp at time zone (select c.fuso from public.cobranca_config c);
  return least(v_momento, now());
end $$;

-- O CORAÇÃO DA INTEGRAÇÃO. Recebe a cobrança como a API do Asaas devolveu
-- (GET /payments/{id}), NUNCA o conteúdo do aviso, e aplica com conferência.
-- Devolve: pago | ja_registrado | estornado | vencida | cancelada | reaberta | atualizada | revisao
create function public.integ_aplicar_pagamento(p_evento_id bigint, p_tipo_evento text, p_pagamento jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_pid text := p_pagamento ->> 'id';
  v_status text := p_pagamento ->> 'status';
  v_cob public.cobrancas;
  v_ass public.assinaturas;
  v_cliente text;
  v_valor integer;
  v_chave text;
  v_pag public.pagamentos;
  v_res text;
  v_forma text;
begin
  if v_pid is null or v_status is null then raise exception 'Resposta do Asaas sem id ou sem situação.'; end if;
  v_chave := 'asaas:' || v_pid;

  -- trava a cobrança: avisos repetidos ou fora de ordem da mesma cobrança esperam um pelo outro
  select * into v_cob from public.cobrancas where asaas_payment_id = v_pid for update;
  if not found then
    perform public.integ_pendencia('cobranca_desconhecida', null, v_pid, p_evento_id,
      'O Asaas informou uma cobrança que não está ligada a nenhuma cobrança do Mapa Cajueiro.');
    v_res := 'revisao';
  elsif coalesce(p_pagamento ->> 'externalReference', v_cob.id::text) <> v_cob.id::text then
    perform public.integ_pendencia('referencia_diferente', v_cob.id, v_pid, p_evento_id,
      'A referência externa no Asaas não é o id desta cobrança.');
    v_res := 'revisao';
  else
    select * into v_ass from public.assinaturas where id = v_cob.assinatura_id;
    select c.asaas_customer_id into v_cliente from public.contatos_financeiros c where c.id = v_ass.contato_id;
    update public.cobrancas set asaas_status = v_status where id = v_cob.id;

    if v_cliente is distinct from (p_pagamento ->> 'customer') then
      perform public.integ_pendencia('cliente_diferente', v_cob.id, v_pid, p_evento_id,
        'O cliente da cobrança no Asaas não é o responsável financeiro desta assinatura.');
      v_res := 'revisao';

    elsif p_tipo_evento = 'PAYMENT_PARTIALLY_REFUNDED' then
      update public.assinaturas set revisao_pendente = true where id = v_ass.id;
      perform public.integ_pendencia('estorno_parcial', v_cob.id, v_pid, p_evento_id,
        'Estorno parcial no Asaas: o período não muda sozinho. Confira e ajuste o vencimento se precisar.');
      v_res := 'revisao';

    elsif v_status in ('CHARGEBACK_REQUESTED', 'CHARGEBACK_DISPUTE', 'AWAITING_CHARGEBACK_REVERSAL') then
      update public.assinaturas set revisao_pendente = true where id = v_ass.id;
      perform public.integ_pendencia('chargeback', v_cob.id, v_pid, p_evento_id,
        'Contestação (chargeback) no Asaas. Se o cliente ganhar, chega um estorno e o período volta sozinho.');
      v_res := 'revisao';

    elsif v_status in ('CONFIRMED', 'RECEIVED', 'RECEIVED_IN_CASH') and coalesce((p_pagamento ->> 'deleted')::boolean, false) then
      perform public.integ_pendencia('cobranca_apagada_paga', v_cob.id, v_pid, p_evento_id,
        'O Asaas diz que a cobrança foi apagada mas consta como paga.');
      v_res := 'revisao';

    elsif v_status in ('CONFIRMED', 'RECEIVED', 'RECEIVED_IN_CASH') then
      select * into v_pag from public.pagamentos where chave_idempotencia = v_chave;
      if found then
        v_res := 'ja_registrado';     -- CONFIRMED e RECEIVED da mesma cobrança: conta uma vez só
      else
        v_valor := round((p_pagamento ->> 'value')::numeric * 100)::integer;
        if v_valor is distinct from v_cob.valor_centavos then
          perform public.integ_pendencia('valor_diferente', v_cob.id, v_pid, p_evento_id,
            format('Valor no Asaas (%s centavos) diferente do valor da cobrança (%s centavos). Nada foi liberado.', v_valor, v_cob.valor_centavos));
          v_res := 'revisao';
        else
          v_forma := case p_pagamento ->> 'billingType' when 'PIX' then 'pix' when 'BOLETO' then 'boleto'
                       when 'CREDIT_CARD' then 'cartao' when 'DEBIT_CARD' then 'cartao' else 'outro' end;
          perform set_config('financeiro.acao', 'integracao_pagamento_asaas', true);
          perform set_config('financeiro.motivo', 'Confirmado pela API do Asaas (' || v_status || ')', true);
          begin
            perform public.registrar_pagamento_nucleo(v_ass.id, v_valor, public.integ_momento_pagamento(p_pagamento),
              v_forma, v_chave, v_cob.id, null, 'asaas', null);
            v_res := 'pago';
          exception when others then
            perform public.integ_pendencia('pagamento_recusado', v_cob.id, v_pid, p_evento_id,
              'O pagamento confirmado no Asaas não pôde ser registrado: ' || sqlerrm);
            v_res := 'revisao';
          end;
        end if;
      end if;

    elsif v_status = 'REFUNDED' then
      select * into v_pag from public.pagamentos where chave_idempotencia = v_chave;
      if found and v_pag.estornado_em is null then
        perform set_config('financeiro.acao', 'integracao_estorno_asaas', true);
        perform public.estornar_pagamento_nucleo(v_pag.id, 'Estorno informado pela API do Asaas');
        v_res := 'estornado';
      else
        v_res := 'atualizada';      -- nada a desfazer (já estornado ou nunca registrado)
      end if;

    elsif coalesce((p_pagamento ->> 'deleted')::boolean, false) or p_tipo_evento = 'PAYMENT_DELETED' then
      -- cobrança apagada NÃO é estorno: só deixa de esperar pagamento
      update public.cobrancas set status = 'cancelada' where id = v_cob.id and status in ('pendente', 'vencida');
      v_res := 'cancelada';

    elsif v_status = 'OVERDUE' then
      update public.cobrancas set status = 'vencida' where id = v_cob.id and status = 'pendente';
      v_res := 'vencida';

    elsif v_status = 'PENDING' and p_tipo_evento = 'PAYMENT_RESTORED' then
      update public.cobrancas set status = 'pendente' where id = v_cob.id and status = 'cancelada';
      v_res := 'reaberta';

    else
      v_res := 'atualizada';
    end if;
  end if;

  if p_evento_id is not null then
    update public.eventos_integracao
       set estado = case when v_res = 'revisao' then 'revisao' else 'processado' end,
           processado_em = now(), resultado = v_res, erro = null, proxima_tentativa = null
     where id = p_evento_id;
  end if;
  return v_res;
end $$;

-- Falha ao processar um aviso (API fora do ar, tempo esgotado...): tenta de novo com espera crescente.
-- Depois de 10 tentativas vai para uma pessoa. O aviso NUNCA é descartado como se estivesse resolvido.
create function public.integ_falha_evento(p_evento_id bigint, p_erro text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_ev public.eventos_integracao;
begin
  perform set_config('financeiro.acao', 'integracao_falha_evento', true);
  update public.eventos_integracao
     set tentativas = tentativas + 1, erro = left(p_erro, 300),
         estado = case when tentativas + 1 >= 10 then 'revisao' else 'erro' end,
         proxima_tentativa = now() + least(interval '1 minute' * power(2, tentativas), interval '6 hours')
   where id = p_evento_id
  returning * into v_ev;
  if v_ev.estado = 'revisao' then
    perform public.integ_pendencia('evento_sem_solucao', null, coalesce(v_ev.asaas_payment_id, 'evento:' || v_ev.id),
      v_ev.id, 'Aviso do Asaas falhou 10 vezes: ' || coalesce(v_ev.erro, ''));
  end if;
end $$;

-- Avisos a (re)processar: pendentes esquecidos há mais de 2 minutos e falhas cuja espera acabou
create function public.integ_eventos_para_reprocessar(p_limite integer default 50)
returns table (id bigint, tipo text, asaas_payment_id text, tentativas smallint)
language sql stable security definer set search_path = '' as $$
  select e.id, e.tipo, e.asaas_payment_id, e.tentativas from public.eventos_integracao e
   where e.provedor = 'asaas'
     and ((e.estado = 'pendente' and e.recebido_em < now() - interval '2 minutes')
          or (e.estado = 'erro' and e.proxima_tentativa <= now()))
   order by e.recebido_em limit greatest(1, least(p_limite, 500));
$$;

-- Gera (no banco) as cobranças do PRÓXIMO ciclo que ainda não existem.
-- Só para assinatura paga em vigor, com responsável, que vence nos próximos p_dias dias
-- e NÃO está suspensa (suspensa não acumula mensalidade: renova pelo painel).
create function public.integ_gerar_cobrancas_ciclo(p_dias integer default 10)
returns table (cobranca_id uuid)
language plpgsql security definer set search_path = '' as $$
declare v_hoje date := public.data_cobranca(now()); v_tol integer;
begin
  select c.tolerancia_dias into v_tol from public.cobranca_config c;
  perform set_config('financeiro.acao', 'integracao_gerar_cobranca_ciclo', true);
  return query
  insert into public.cobrancas (assinatura_id, valor_centavos, vencimento)
  select a.id, a.valor_centavos, a.vence_em
    from public.assinaturas a
   where a.tipo = 'paga' and a.cancelada_em is null and a.contato_id is not null
     and a.vence_em between v_hoje - v_tol and v_hoje + greatest(1, least(p_dias, 60))
     and not exists (select 1 from public.cobrancas c
                      where c.assinatura_id = a.id and c.vencimento = a.vence_em
                        and c.status in ('pendente', 'vencida', 'paga'))
     -- o 1º pagamento ainda não feito também gera cobrança (data-limite do 1º pagamento)
  for update of a skip locked
  returning cobrancas.id;
end $$;

-- Cobranças a conferir com o Asaas (conciliação) e a mandar/apagar lá
create function public.integ_cobrancas_para_conciliar(p_dias integer default 45)
returns table (cobranca_id uuid, asaas_payment_id text, status text, asaas_status text, enviada boolean)
language sql stable security definer set search_path = '' as $$
  select c.id, c.asaas_payment_id, c.status, c.asaas_status, c.asaas_payment_id is not null
    from public.cobrancas c
    join public.assinaturas a on a.id = c.assinatura_id
   where (c.status in ('pendente', 'vencida') and a.cancelada_em is null and a.contato_id is not null)
      or (c.asaas_payment_id is not null and c.atualizado_em > now() - make_interval(days => greatest(1, least(p_dias, 365))))
   order by c.vencimento;
$$;

-- ---------------------------------------------------------------------
-- 4. Leituras e ações do painel (financeiro + código do celular)
-- ---------------------------------------------------------------------
create function public.fin_cobrancas_integracao()
returns table (cobranca_id uuid, asaas_payment_id text, asaas_status text, link_pagamento text,
               boleto_url text, pix_copia_cola text, enviada_asaas_em timestamptz, erro_integracao text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro_leitura();
  return query select c.id, c.asaas_payment_id, c.asaas_status, c.link_pagamento, c.boleto_url, c.pix_copia_cola,
                      c.enviada_asaas_em, c.erro_integracao
                 from public.cobrancas c
                where c.asaas_payment_id is not null or c.erro_integracao is not null;
end $$;

create function public.fin_pendencias_integracao()
returns table (id bigint, criada_em timestamptz, tipo text, cobranca_id uuid, local_nome text, detalhe text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro_leitura();
  return query
  select p.id, p.criada_em, p.tipo, p.cobranca_id, l.nome, p.detalhe
    from public.pendencias_integracao p
    left join public.cobrancas c on c.id = p.cobranca_id
    left join public.assinaturas a on a.id = c.assinatura_id
    left join public.locais l on l.id = a.local_id
   where p.resolvida_em is null
   order by p.criada_em;
end $$;

create function public.fin_resolver_pendencia(p_id bigint, p_resolucao text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('resolver_pendencia_integracao', p_resolucao);
  if coalesce(btrim(p_resolucao), '') = '' then raise exception 'Diga o que foi feito.'; end if;
  update public.pendencias_integracao
     set resolvida_em = now(), resolvida_por = (select auth.uid()), resolucao = p_resolucao
   where id = p_id and resolvida_em is null;
  if not found then raise exception 'Pendência não encontrada ou já resolvida.'; end if;
end $$;

-- ---------------------------------------------------------------------
-- 5. Permissões (o Supabase libera toda função nova para anon e authenticated)
-- ---------------------------------------------------------------------
revoke all on function
  public.registrar_pagamento_nucleo(uuid, integer, timestamptz, text, text, uuid, text, text, uuid),
  public.estornar_pagamento_nucleo(uuid, text),
  public.integ_pendencia(text, uuid, text, bigint, text),
  public.integ_receber_evento(text, text, jsonb),
  public.integ_dados_cobranca(uuid),
  public.integ_vincular_cliente(uuid, text),
  public.integ_vincular_cobranca(uuid, text, text, text, text, text),
  public.integ_erro_cobranca(uuid, text),
  public.integ_reservar_envio(uuid),
  public.integ_ignorar_evento(bigint, text),
  public.integ_momento_pagamento(jsonb),
  public.integ_aplicar_pagamento(bigint, text, jsonb),
  public.integ_falha_evento(bigint, text),
  public.integ_eventos_para_reprocessar(integer),
  public.integ_gerar_cobrancas_ciclo(integer),
  public.integ_cobrancas_para_conciliar(integer),
  public.fin_cobrancas_integracao(), public.fin_pendencias_integracao(), public.fin_resolver_pendencia(bigint, text)
  from public, anon, authenticated, service_role;

-- só o servidor (as Edge Functions, com a chave service_role que fica no Supabase)
grant execute on function
  public.integ_receber_evento(text, text, jsonb),
  public.integ_dados_cobranca(uuid),
  public.integ_vincular_cliente(uuid, text),
  public.integ_vincular_cobranca(uuid, text, text, text, text, text),
  public.integ_erro_cobranca(uuid, text),
  public.integ_reservar_envio(uuid),
  public.integ_ignorar_evento(bigint, text),
  public.integ_aplicar_pagamento(bigint, text, jsonb),
  public.integ_falha_evento(bigint, text),
  public.integ_eventos_para_reprocessar(integer),
  public.integ_gerar_cobrancas_ciclo(integer),
  public.integ_cobrancas_para_conciliar(integer)
  to service_role;

-- o painel (cada uma confere o financeiro com código por dentro)
grant execute on function public.fin_cobrancas_integracao(), public.fin_pendencias_integracao(),
                          public.fin_resolver_pendencia(bigint, text) to authenticated;
