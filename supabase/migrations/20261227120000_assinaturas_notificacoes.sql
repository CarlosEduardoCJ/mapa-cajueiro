-- =====================================================================
-- Assinaturas, Etapa 4: avisos aos estabelecimentos (WhatsApp), em SIMULAÇÃO
-- =====================================================================
-- NÃO APLICADA NA PRODUÇÃO. Nenhuma mensagem real é enviada nesta etapa.
--
-- Como funciona:
--   • Uma "caixa de saída" (notificacoes): cada aviso tem uma CHAVE única
--     (tipo + cobrança/assinatura/pagamento; o canal não entra, para não repetir). O mesmo aviso nunca
--     entra duas vezes, mesmo que a rotina rode várias vezes.
--   • integ_gerar_notificacoes(): a rotina diária calcula, no fuso de
--     Fortaleza, quem precisa de aviso hoje (3 dias antes, no dia, na
--     tolerância, depois da suspensão, depois do pagamento) e põe na caixa.
--   • Antes de enviar, o banco confere DE NOVO se o aviso ainda vale (ex.:
--     pagou depois de gerado → o lembrete é cancelado, não sai).
--   • Canal "simulacao" (padrão): o texto é gravado como "simulada" e nada sai.
--     O canal oficial (WhatsApp Cloud API) só funciona com credenciais e com
--     a autorização explícita WHATSAPP_PERMITIR_ENVIO=sim na Edge Function.
--   • Só recebe aviso quem AUTORIZOU (aceita_whatsapp) e não pediu para sair.
--   • Limites por dia e por mês (custo): acima do limite, o aviso fica
--     "suprimido" (registrado, não enviado).
--   • O WhatsApp NUNCA decide quem aparece no site nem se houve pagamento.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Configuração (uma linha), modelos de texto, consentimento
-- ---------------------------------------------------------------------
create table public.notificacoes_config (
  id boolean primary key default true check (id),
  ativa boolean not null default false,                       -- DESLIGADO: a rotina não gera nada
  canal text not null default 'simulacao' check (canal in ('simulacao', 'whatsapp_cloud')),
  dias_lembrete_antes smallint not null default 3 check (dias_lembrete_antes between 1 and 15),
  avisar_no_vencimento boolean not null default true,
  avisar_na_tolerancia boolean not null default true,         -- um aviso só, no 2º dia da tolerância
  avisar_suspensao boolean not null default true,
  avisar_pagamento boolean not null default true,
  limite_diario integer not null default 50 check (limite_diario between 0 and 10000),
  limite_mensal integer not null default 1000 check (limite_mensal between 0 and 100000),
  custo_mensagem_centavos integer check (custo_mensagem_centavos is null or custo_mensagem_centavos >= 0),  -- a preencher com o preço vigente
  atualizado_em timestamptz not null default now()
);
insert into public.notificacoes_config default values;

create table public.modelos_mensagem (
  tipo text primary key check (tipo in ('lembrete', 'vencimento', 'tolerancia', 'suspensao', 'pagamento')),
  texto text not null check (length(texto) between 10 and 1000),
  modelo_whatsapp text,          -- nome do modelo aprovado na Meta (quando existir)
  ativo boolean not null default true,
  atualizado_em timestamptz not null default now()
);
-- Textos de exemplo do contexto (a adaptar aos modelos aprovados na Meta)
insert into public.modelos_mensagem (tipo, texto) values
  ('lembrete',   'Olá! A assinatura de {estabelecimento} no Mapa Cajueiro vence em {vencimento} ({valor}). Você pode renovar pelo link seguro: {link}'),
  ('vencimento', 'Olá! A assinatura de {estabelecimento} no Mapa Cajueiro vence hoje ({valor}). Renove pelo link seguro: {link}'),
  ('tolerancia', 'Olá! A assinatura de {estabelecimento} venceu em {vencimento}. O estabelecimento continua no Mapa Cajueiro até {ultimo_dia}. Renove pelo link: {link}'),
  ('suspensao',  'Olá! A assinatura de {estabelecimento} está vencida e a divulgação foi temporariamente suspensa. Renove pelo link {link}. Após a confirmação, sua presença será reativada automaticamente.'),
  ('pagamento',  'Pagamento confirmado! A assinatura de {estabelecimento} foi renovada até {novo_vencimento}. Obrigado pela parceria.');

alter table public.contatos_financeiros
  add column aceita_whatsapp boolean not null default false,  -- autorização do responsável (LGPD)
  add column whatsapp_autorizado_em timestamptz,
  add column whatsapp_saiu_em timestamptz;                    -- pediu para não receber mais

-- ---------------------------------------------------------------------
-- 2. Caixa de saída
-- ---------------------------------------------------------------------
create table public.notificacoes (
  id bigint generated always as identity primary key,
  chave text not null unique,                     -- tipo|referência: o mesmo aviso nunca entra duas vezes
  tipo text not null check (tipo in ('lembrete', 'vencimento', 'tolerancia', 'suspensao', 'pagamento')),
  canal text not null check (canal in ('simulacao', 'whatsapp_cloud')),
  assinatura_id uuid not null references public.assinaturas (id) on delete restrict,
  cobranca_id uuid references public.cobrancas (id) on delete restrict,
  pagamento_id uuid references public.pagamentos (id) on delete restrict,
  contato_id uuid not null references public.contatos_financeiros (id) on delete restrict,
  destino_final text not null,                    -- só os 4 últimos dígitos (o número inteiro fica no cadastro)
  texto text not null,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'simulada', 'enviada', 'falhou', 'cancelada', 'suprimida')),
  motivo text,                                    -- por que foi cancelada, suprimida ou falhou
  tentativas smallint not null default 0,
  proxima_tentativa timestamptz not null default now(),
  id_externo text,
  criada_em timestamptz not null default now(),
  concluida_em timestamptz
);
create index notificacoes_fila_idx on public.notificacoes (estado, proxima_tentativa) where estado = 'pendente';
create index notificacoes_contagem_idx on public.notificacoes (concluida_em) where estado in ('simulada', 'enviada');

create trigger notificacoes_config_auditoria after insert or update or delete on public.notificacoes_config
  for each row execute function public.auditar_financeiro();
create trigger modelos_mensagem_auditoria after insert or update or delete on public.modelos_mensagem
  for each row execute function public.auditar_financeiro();
create trigger notificacoes_config_atualizado before update on public.notificacoes_config
  for each row execute function public.tocar_atualizado_em();
create trigger modelos_mensagem_atualizado before update on public.modelos_mensagem
  for each row execute function public.tocar_atualizado_em();

-- ---------------------------------------------------------------------
-- 3. Texto do aviso
-- ---------------------------------------------------------------------
create function public.notif_texto(p_tipo text, p_dados jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v text; k text;
begin
  select texto into v from public.modelos_mensagem where tipo = p_tipo and ativo;
  if v is null then return null; end if;
  for k in select jsonb_object_keys(p_dados) loop
    v := replace(v, '{' || k || '}', coalesce(p_dados ->> k, ''));
  end loop;
  return v;
end $$;

create function public.notif_reais(p_centavos integer)
returns text language sql immutable set search_path = '' as $$
  select 'R$ ' || replace(replace(replace(to_char(p_centavos / 100.0, 'FM999,999,990.00'), '.', '#'), ',', '.'), '#', ',');
$$;

-- ---------------------------------------------------------------------
-- 4. Quem precisa de aviso numa data (usado pela rotina e pela simulação)
-- ---------------------------------------------------------------------
create function public.notif_calcular(p_data date)
returns table (chave text, tipo text, assinatura_id uuid, cobranca_id uuid, pagamento_id uuid, contato_id uuid,
               destino_final text, texto text)
language plpgsql stable security definer set search_path = '' as $$
declare v_cfg public.notificacoes_config; v_cob public.cobranca_config; v_dfmt text := 'DD/MM/YYYY';
begin
  select * into v_cfg from public.notificacoes_config;
  select * into v_cob from public.cobranca_config;
  return query
  with base as (
    -- assinaturas pagas em vigor, de responsável que AUTORIZOU o WhatsApp e não saiu
    select a.id as ass, a.vence_em, a.valor_centavos, l.nome as local_nome, ct.id as ct, right(ct.whatsapp, 4) as fim,
           (select c.id from public.cobrancas c where c.assinatura_id = a.id and c.vencimento = a.vence_em
                    and c.status in ('pendente', 'vencida') order by c.criado_em desc limit 1) as cob_aberta
      from public.assinaturas a
      join public.locais l on l.id = a.local_id
      join public.contatos_financeiros ct on ct.id = a.contato_id
     where a.tipo = 'paga' and a.cancelada_em is null
       and ct.aceita_whatsapp and ct.whatsapp_saiu_em is null and ct.whatsapp is not null
  ),
  com_link as (
    select b.*, c.link_pagamento, c.valor_centavos as valor_cob from base b left join public.cobrancas c on c.id = b.cob_aberta
  ),
  avisos as (
    -- lembrete: N dias antes, com cobrança aberta e link
    select 'lembrete' as t, b.ass, b.cob_aberta as cob, null::uuid as pag, b.ct, b.fim, b.local_nome,
           b.vence_em, coalesce(b.valor_cob, b.valor_centavos) as valor, b.link_pagamento, null::date as novo
      from com_link b where b.cob_aberta is not null and b.link_pagamento is not null
       and b.vence_em - p_data = v_cfg.dias_lembrete_antes
    union all
    select 'vencimento', b.ass, b.cob_aberta, null, b.ct, b.fim, b.local_nome, b.vence_em, coalesce(b.valor_cob, b.valor_centavos), b.link_pagamento, null
      from com_link b where v_cfg.avisar_no_vencimento and b.cob_aberta is not null and b.link_pagamento is not null
       and b.vence_em = p_data
    union all
    -- tolerância: um aviso só, no 2º dia depois do vencimento
    select 'tolerancia', b.ass, b.cob_aberta, null, b.ct, b.fim, b.local_nome, b.vence_em, coalesce(b.valor_cob, b.valor_centavos), b.link_pagamento, null
      -- só com a cobrança ligada: desligada, o local não some e o texto enganaria
      from com_link b where v_cfg.avisar_na_tolerancia and v_cob.ativa and b.cob_aberta is not null and b.link_pagamento is not null
       and p_data - b.vence_em = least(2, v_cob.tolerancia_dias)
       and not public.local_coberto_em((select a.local_id from public.assinaturas a where a.id = b.ass), b.vence_em + v_cob.tolerancia_dias + 1)
    union all
    -- suspensão: no 1º dia oculto, SÓ se a cobrança estiver ligada (senão o local não some e o texto mentiria)
    select 'suspensao', b.ass, b.cob_aberta, null, b.ct, b.fim, b.local_nome, b.vence_em, coalesce(b.valor_cob, b.valor_centavos), b.link_pagamento, null
      from com_link b where v_cfg.avisar_suspensao and v_cob.ativa and b.link_pagamento is not null
       and p_data = b.vence_em + v_cob.tolerancia_dias + 1
       and not public.local_coberto_em((select a.local_id from public.assinaturas a where a.id = b.ass), p_data)
    union all
    -- pagamento confirmado (manual ou Asaas) nos últimos 2 dias, não estornado
    select 'pagamento', b.ass, p.cobranca_id, p.id, b.ct, b.fim, b.local_nome, b.vence_em, p.valor_centavos, null, p.vence_em_depois
      from base b join public.pagamentos p on p.assinatura_id = b.ass
     where v_cfg.avisar_pagamento and p.estornado_em is null
       and public.data_cobranca(p.criado_em) between p_data - 2 and p_data
  )
  -- a chave NÃO inclui o canal: trocar de simulação para o canal oficial no mesmo dia não repete o aviso
  select av.t || '|' || coalesce(av.pag::text, av.cob::text, av.ass::text || ':' || av.vence_em::text),
         av.t, av.ass, av.cob, av.pag, av.ct, av.fim,
         public.notif_texto(av.t, jsonb_build_object(
           'estabelecimento', av.local_nome, 'valor', public.notif_reais(av.valor),
           'vencimento', to_char(av.vence_em, v_dfmt), 'ultimo_dia', to_char(av.vence_em + v_cob.tolerancia_dias, v_dfmt),
           'link', coalesce(av.link_pagamento, ''), 'novo_vencimento', to_char(av.novo, v_dfmt)))
    from avisos av
   where public.notif_texto(av.t, '{}'::jsonb) is not null;        -- modelo desativado: não gera
end $$;

-- ---------------------------------------------------------------------
-- 5. Rotina (servidor)
-- ---------------------------------------------------------------------
-- Põe na caixa de saída os avisos de hoje. Devolve quantos entraram.
create function public.integ_gerar_notificacoes()
returns integer language plpgsql security definer set search_path = '' as $$
declare v_cfg public.notificacoes_config; v_qtd integer;
begin
  select * into v_cfg from public.notificacoes_config;
  if not v_cfg.ativa then return 0; end if;
  insert into public.notificacoes (chave, tipo, canal, assinatura_id, cobranca_id, pagamento_id, contato_id, destino_final, texto)
  select n.chave, n.tipo, v_cfg.canal, n.assinatura_id, n.cobranca_id, n.pagamento_id, n.contato_id, n.destino_final, n.texto
    from public.notif_calcular(public.data_cobranca(now())) n
  on conflict (chave) do nothing;
  get diagnostics v_qtd = row_count;
  return v_qtd;
end $$;

-- O aviso ainda vale AGORA? (pagou depois do lembrete, saiu da lista, cancelou...)
create function public.notif_ainda_vale(p_id bigint)
returns text language plpgsql stable security definer set search_path = '' as $$
declare n public.notificacoes; ct public.contatos_financeiros; v_ass public.assinaturas; v_cob text;
begin
  select * into n from public.notificacoes where id = p_id;
  select * into ct from public.contatos_financeiros where id = n.contato_id;
  select * into v_ass from public.assinaturas where id = n.assinatura_id;
  if not ct.aceita_whatsapp or ct.whatsapp_saiu_em is not null or ct.whatsapp is null then return 'o responsável não autoriza mais avisos'; end if;
  if right(ct.whatsapp, 4) <> n.destino_final then return 'o número do responsável mudou'; end if;
  if n.tipo = 'pagamento' then
    if exists (select 1 from public.pagamentos p where p.id = n.pagamento_id and p.estornado_em is not null) then return 'o pagamento foi estornado'; end if;
    return null;
  end if;
  if v_ass.cancelada_em is not null then return 'a assinatura foi cancelada'; end if;
  select status into v_cob from public.cobrancas where id = n.cobranca_id;
  if v_cob is not null and v_cob not in ('pendente', 'vencida') then return 'a cobrança já foi paga ou resolvida'; end if;
  if n.tipo = 'suspensao' and public.local_coberto_em(v_ass.local_id, public.data_cobranca(now())) then return 'o local já voltou a ficar coberto'; end if;
  return null;
end $$;

-- Próximos avisos para enviar. Confere de novo se valem e os limites de custo.
-- Devolve o número inteiro SÓ aqui (para o envio); a caixa guarda só o final.
create function public.integ_notificacoes_para_enviar(p_limite integer default 50)
returns table (id bigint, canal text, tipo text, destino text, texto text, modelo_whatsapp text)
language plpgsql security definer set search_path = '' as $$
declare v_cfg public.notificacoes_config; n public.notificacoes; v_motivo text; v_dia integer; v_mes integer; v_hoje date;
        v_nesta integer := 0;   -- avisos já liberados nesta chamada (contam no limite)
begin
  select * into v_cfg from public.notificacoes_config;
  v_hoje := public.data_cobranca(now());
  perform set_config('financeiro.acao', 'notificacao_conferir', true);
  for n in select * from public.notificacoes x where x.estado = 'pendente' and x.proxima_tentativa <= now()
            order by x.id limit greatest(1, least(p_limite, 500)) for update skip locked loop
    v_motivo := public.notif_ainda_vale(n.id);
    if v_motivo is not null then
      update public.notificacoes set estado = 'cancelada', motivo = v_motivo, concluida_em = now() where notificacoes.id = n.id;
      continue;
    end if;
    select count(*) filter (where public.data_cobranca(x.concluida_em) = v_hoje),
           count(*) filter (where date_trunc('month', public.data_cobranca(x.concluida_em)) = date_trunc('month', v_hoje))
      into v_dia, v_mes from public.notificacoes x where x.estado in ('simulada', 'enviada');
    if not v_cfg.ativa then
      update public.notificacoes set estado = 'suprimida', motivo = 'avisos desligados', concluida_em = now() where notificacoes.id = n.id;
      continue;
    end if;
    if v_dia + v_nesta >= v_cfg.limite_diario or v_mes + v_nesta >= v_cfg.limite_mensal then
      update public.notificacoes set estado = 'suprimida', motivo = 'limite de avisos do dia ou do mês atingido', concluida_em = now() where notificacoes.id = n.id;
      continue;
    end if;
    -- reserva: se o envio travar, volta à fila em 10 minutos (não manda duas vezes ao mesmo tempo)
    update public.notificacoes set proxima_tentativa = now() + interval '10 minutes' where notificacoes.id = n.id;
    v_nesta := v_nesta + 1;
    return query select n.id, n.canal, n.tipo, (select c.whatsapp from public.contatos_financeiros c where c.id = n.contato_id),
                        n.texto, (select m.modelo_whatsapp from public.modelos_mensagem m where m.tipo = n.tipo);
  end loop;
end $$;

-- Resultado do envio: simulada | enviada | falhou (tenta até 5 vezes, com espera crescente)
create function public.integ_resultado_notificacao(p_id bigint, p_resultado text, p_id_externo text, p_erro text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_resultado not in ('simulada', 'enviada', 'falhou') then raise exception 'Resultado inválido.'; end if;
  perform set_config('financeiro.acao', 'notificacao_resultado', true);
  if p_resultado = 'falhou' then
    update public.notificacoes
       set tentativas = tentativas + 1, motivo = left(p_erro, 300),
           estado = case when tentativas + 1 >= 5 then 'falhou' else 'pendente' end,
           concluida_em = case when tentativas + 1 >= 5 then now() end,
           proxima_tentativa = now() + least(interval '5 minutes' * power(2, tentativas), interval '6 hours')
     where id = p_id and estado = 'pendente';
  else
    update public.notificacoes set estado = p_resultado, id_externo = p_id_externo, concluida_em = now(), motivo = null
     where id = p_id and estado = 'pendente';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 6. Painel
-- ---------------------------------------------------------------------
-- O que SERIA enviado numa data (simulação; não grava nada)
create function public.fin_simular_notificacoes(p_data date default null)
returns table (tipo text, local_nome text, destino_final text, texto text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro_leitura();
  return query select n.tipo, l.nome, n.destino_final, n.texto
                 from public.notif_calcular(coalesce(p_data, public.data_cobranca(now()))) n
                 join public.assinaturas a on a.id = n.assinatura_id
                 join public.locais l on l.id = a.local_id
                order by l.nome, n.tipo;
end $$;

create function public.fin_notificacoes(p_dias integer default 30)
returns table (id bigint, criada_em timestamptz, tipo text, canal text, local_nome text, destino_final text,
               texto text, estado text, motivo text, concluida_em timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro_leitura();
  return query select n.id, n.criada_em, n.tipo, n.canal, l.nome, n.destino_final, n.texto, n.estado, n.motivo, n.concluida_em
                 from public.notificacoes n
                 join public.assinaturas a on a.id = n.assinatura_id
                 join public.locais l on l.id = a.local_id
                where n.criada_em > now() - make_interval(days => greatest(1, least(p_dias, 365)))
                order by n.id desc;
end $$;

-- Autorização do responsável para receber avisos no WhatsApp (ou pedido para sair)
create function public.fin_consentimento_whatsapp(p_contato_id uuid, p_aceita boolean, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro(case when p_aceita then 'whatsapp_autorizado' else 'whatsapp_saiu' end, p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Diga como o responsável autorizou (ou pediu para sair).'; end if;
  if p_aceita then
    update public.contatos_financeiros
       set aceita_whatsapp = true, whatsapp_autorizado_em = now(), whatsapp_saiu_em = null
     where id = p_contato_id and whatsapp is not null;
    if not found then raise exception 'Responsável não encontrado ou sem WhatsApp cadastrado.'; end if;
  else
    update public.contatos_financeiros set aceita_whatsapp = false, whatsapp_saiu_em = now() where id = p_contato_id;
    if not found then raise exception 'Responsável não encontrado.'; end if;
    -- avisos que ainda não saíram são cancelados
    update public.notificacoes set estado = 'cancelada', motivo = 'o responsável pediu para não receber', concluida_em = now()
     where contato_id = p_contato_id and estado = 'pendente';
  end if;
end $$;

-- Liga/desliga os avisos e ajusta limites (só admin). O canal oficial também
-- depende das credenciais e da autorização na Edge Function.
create function public.fin_configurar_notificacoes(p_ativa boolean, p_canal text, p_limite_diario integer,
                                                   p_limite_mensal integer, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('configurar_notificacoes', p_motivo);
  if not public.eh_admin() then raise exception 'Só o admin muda os avisos.' using errcode = '42501'; end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  update public.notificacoes_config
     set ativa = p_ativa, canal = p_canal, limite_diario = p_limite_diario, limite_mensal = p_limite_mensal
   where id;
end $$;

-- ---------------------------------------------------------------------
-- 7. RLS e permissões
-- ---------------------------------------------------------------------
alter table public.notificacoes_config enable row level security;
alter table public.modelos_mensagem enable row level security;
alter table public.notificacoes enable row level security;
revoke all on public.notificacoes_config, public.modelos_mensagem, public.notificacoes from anon, authenticated, service_role;
grant select on public.notificacoes_config, public.modelos_mensagem to authenticated;
revoke all on sequence public.notificacoes_id_seq from anon, authenticated, service_role;
create policy "financeiro lê config de avisos" on public.notificacoes_config for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê modelos de aviso" on public.modelos_mensagem for select to authenticated using (public.financeiro_ok());
-- a caixa de saída não é lida direto (tem texto com valores): só por fin_notificacoes

revoke all on function
  public.notif_texto(text, jsonb), public.notif_reais(integer), public.notif_calcular(date), public.notif_ainda_vale(bigint),
  public.integ_gerar_notificacoes(), public.integ_notificacoes_para_enviar(integer),
  public.integ_resultado_notificacao(bigint, text, text, text),
  public.fin_simular_notificacoes(date), public.fin_notificacoes(integer),
  public.fin_consentimento_whatsapp(uuid, boolean, text),
  public.fin_configurar_notificacoes(boolean, text, integer, integer, text)
  from public, anon, authenticated, service_role;
grant execute on function public.integ_gerar_notificacoes(), public.integ_notificacoes_para_enviar(integer),
  public.integ_resultado_notificacao(bigint, text, text, text) to service_role;
grant execute on function public.fin_simular_notificacoes(date), public.fin_notificacoes(integer),
  public.fin_consentimento_whatsapp(uuid, boolean, text),
  public.fin_configurar_notificacoes(boolean, text, integer, integer, text) to authenticated;
