-- =====================================================================
-- ASSINATURAS DOS ESTABELECIMENTOS — Etapa 1 (base no banco, DESLIGADA)
-- =====================================================================
-- O que esta migração faz:
--   • cria o módulo de permissão "financeiro";
--   • cria as tabelas de planos, contatos financeiros, assinaturas,
--     cobranças, pagamentos, eventos de integração e auditoria;
--   • cria o interruptor geral (cobranca_config.ativa), DESLIGADO;
--   • troca a regra "local publicado" das 4 políticas públicas pela
--     função local_visivel_publico(), que, com o interruptor desligado,
--     dá exatamente o mesmo resultado de hoje;
--   • cria as funções que são as ÚNICAS portas de escrita do financeiro.
--
-- O que ela NÃO faz: não muda nenhum local, não cria assinatura, não liga
-- a cobrança, não fala com o Asaas. Reverter: supabase/reverter/.
--
-- Regras de negócio (aprovadas em 19/12/2026):
--   • tolerância de 3 dias corridos depois do vencimento, no fuso
--     America/Fortaleza;
--   • pagamento antecipado ou dentro da tolerância: mantém a data de
--     vencimento original e soma o período contratado;
--   • pagamento depois da suspensão: começa um período novo e completo a
--     partir da data do pagamento (não cobra os meses suspensos);
--   • cancelar não tira o período já pago;
--   • a cobrança nunca muda o "status" editorial do local;
--   • nada de local, foto, tradução ou marcador é apagado.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Módulo de permissão "financeiro"
-- ---------------------------------------------------------------------
alter table public.permissoes_editor drop constraint permissoes_editor_modulo_check;
alter table public.permissoes_editor add constraint permissoes_editor_modulo_check
  check (modulo in ('locais', 'mapa', 'categorias', 'eventos', 'noticias', 'inicio',
                    'midia', 'traducoes', 'configuracoes', 'financeiro'));

-- Financeiro exige o módulo E login com o código do celular (aal2),
-- mesmo para quem ainda não ativou o código (aí ele simplesmente não entra).
create function public.financeiro_ok()
returns boolean language sql stable security definer set search_path = '' as $$
  select public.pode('financeiro')
     and coalesce((select auth.jwt() ->> 'aal'), 'aal1') = 'aal2';
$$;

-- ---------------------------------------------------------------------
-- 2. Interruptor geral e parâmetros (uma linha só)
-- ---------------------------------------------------------------------
create table public.cobranca_config (
  id boolean primary key default true check (id),
  ativa boolean not null default false,                -- DESLIGADO
  tolerancia_dias smallint not null default 3 check (tolerancia_dias between 0 and 30),
  fuso text not null default 'America/Fortaleza' check (fuso <> ''),
  cortesia_transicao_dias smallint not null default 30 check (cortesia_transicao_dias between 0 and 365),
  ativada_em timestamptz,
  atualizado_em timestamptz not null default now()
);
insert into public.cobranca_config default values;

-- ---------------------------------------------------------------------
-- 3. Isenção no próprio local (pontos turísticos não comerciais e
--    serviços públicos). Só muda pela função definir_isencao().
-- ---------------------------------------------------------------------
alter table public.locais
  add column isento_cobranca boolean not null default false,
  add column motivo_isencao text;

-- ---------------------------------------------------------------------
-- 4. Tabelas financeiras (valores sempre em centavos)
-- ---------------------------------------------------------------------
create table public.planos (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (length(btrim(nome)) > 0),
  descricao text,
  valor_centavos integer not null check (valor_centavos >= 0),
  meses smallint not null check (meses in (1, 3, 6, 12)),
  ativo boolean not null default true,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

-- Quem paga. Dados pessoais: só a equipe financeira lê; a auditoria guarda mascarado.
create table public.contatos_financeiros (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (length(btrim(nome)) > 0),
  documento text check (documento is null or documento ~ '^([0-9]{11}|[0-9]{14})$'),
  email text,
  whatsapp text check (whatsapp is null or whatsapp ~ '^[0-9]{10,15}$'),
  asaas_customer_id text unique,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

create table public.assinaturas (
  id uuid primary key default gen_random_uuid(),
  -- restrict: um local com histórico financeiro não pode ser apagado
  local_id uuid not null references public.locais (id) on delete restrict,
  plano_id uuid references public.planos (id) on delete restrict,
  contato_id uuid references public.contatos_financeiros (id) on delete restrict,
  tipo text not null check (tipo in ('paga', 'cortesia')),
  valor_centavos integer not null check (valor_centavos >= 0),   -- preço personalizado
  meses smallint not null check (meses in (1, 3, 6, 12)),
  dia_vencimento smallint not null check (dia_vencimento between 1 and 31),
  inicio date not null,
  vence_em date not null,                    -- data do próximo vencimento
  cancelada_em timestamptz,
  motivo_cancelamento text,
  revisao_pendente boolean not null default false,   -- estorno que pede conferência humana
  sincronizar_asaas boolean not null default false,  -- preço mudou e o Asaas precisa saber
  asaas_subscription_id text unique,
  observacoes text,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  check (vence_em >= inicio)
);
-- Só uma assinatura em vigor (não cancelada) por local
create unique index assinaturas_uma_vigente on public.assinaturas (local_id) where cancelada_em is null;
create index assinaturas_local_vence_idx on public.assinaturas (local_id, vence_em);
create index assinaturas_plano_idx on public.assinaturas (plano_id);
create index assinaturas_contato_idx on public.assinaturas (contato_id);

-- Cobrança = pedido de pagamento. Gerar uma cobrança NÃO renova nada.
create table public.cobrancas (
  id uuid primary key default gen_random_uuid(),
  assinatura_id uuid not null references public.assinaturas (id) on delete restrict,
  valor_centavos integer not null check (valor_centavos >= 0),
  vencimento date not null,
  status text not null default 'pendente'
    check (status in ('pendente', 'paga', 'vencida', 'cancelada', 'estornada')),
  asaas_payment_id text unique,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index cobrancas_assinatura_idx on public.cobrancas (assinatura_id, vencimento);

-- Pagamento = dinheiro confirmado. É o único que renova.
create table public.pagamentos (
  id uuid primary key default gen_random_uuid(),
  assinatura_id uuid not null references public.assinaturas (id) on delete restrict,
  cobranca_id uuid references public.cobrancas (id) on delete restrict,
  chave_idempotencia text not null unique check (length(chave_idempotencia) between 8 and 200),
  valor_centavos integer not null check (valor_centavos >= 0),
  pago_em timestamptz not null,
  forma text not null check (forma in ('pix', 'dinheiro', 'boleto', 'cartao', 'transferencia', 'outro')),
  origem text not null check (origem in ('manual', 'asaas')),
  meses smallint not null check (meses in (1, 3, 6, 12)),
  vence_em_antes date not null,
  vence_em_depois date not null,
  renovou_apos_suspensao boolean not null,
  estornado_em timestamptz,
  motivo_estorno text,
  registrado_por uuid,
  criado_em timestamptz not null default now()
);
create index pagamentos_assinatura_idx on public.pagamentos (assinatura_id, criado_em);
create index pagamentos_cobranca_idx on public.pagamentos (cobranca_id);

-- Avisos recebidos de integrações (Asaas). O mesmo evento nunca entra duas vezes.
create table public.eventos_integracao (
  id bigint generated always as identity primary key,
  provedor text not null check (provedor in ('asaas')),
  evento_id text not null,
  tipo text not null,
  payload jsonb not null,
  recebido_em timestamptz not null default now(),
  processado_em timestamptz,
  resultado text,
  erro text,
  unique (provedor, evento_id)
);

-- Auditoria financeira: só acréscimo. Fica FORA da limpeza de 12 meses do
-- "historico" (prazo de guarda a definir com orientação contábil).
create table public.auditoria_financeira (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  usuario_id uuid,            -- sem FK: a auditoria sobrevive à conta apagada
  papel text not null,
  acao text not null,
  entidade text not null,
  entidade_id text,
  antes jsonb,
  depois jsonb,
  motivo text
);
create index auditoria_financeira_entidade_idx on public.auditoria_financeira (entidade, entidade_id, criado_em);

-- ---------------------------------------------------------------------
-- 5. Funções auxiliares (internas)
-- ---------------------------------------------------------------------

-- Data "de hoje" no fuso da cobrança (America/Fortaleza)
create function public.data_cobranca(p_momento timestamptz)
returns date language sql stable security definer set search_path = '' as $$
  select (p_momento at time zone (select c.fuso from public.cobranca_config c))::date;
$$;

-- Soma meses mantendo o dia do vencimento (31/jan + 1 mês = 28/fev; depois volta a 31/mar)
create function public.somar_meses(p_data date, p_meses integer, p_dia integer)
returns date language sql immutable set search_path = '' as $$
  select (date_trunc('month', p_data) + make_interval(months => p_meses))::date
       + (least(
            p_dia,
            extract(day from (date_trunc('month', p_data) + make_interval(months => p_meses + 1) - interval '1 day'))::integer
          ) - 1);
$$;

-- A REGRA DE VISIBILIDADE, numa data qualquer (usada pelos testes)
create function public.local_visivel_em(p_local_id uuid, p_data date)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.locais l
    cross join public.cobranca_config c
    where l.id = p_local_id
      and l.status = 'publicado'                   -- o editorial manda primeiro
      and (
        not c.ativa                                -- interruptor desligado: igual a hoje
        or l.isento_cobranca
        or exists (
          select 1 from public.assinaturas a
          where a.local_id = l.id
            and (
              (a.cancelada_em is null and p_data <= a.vence_em + c.tolerancia_dias)
              or (a.cancelada_em is not null and p_data <= a.vence_em)  -- cancelada: até o fim do período pago
            )
            -- assinatura paga só vale com pelo menos um pagamento confirmado e não estornado
            -- (criar a assinatura não dá tempo grátis; tempo grátis é só por cortesia)
            and (a.tipo = 'cortesia'
                 or exists (select 1 from public.pagamentos p
                             where p.assinatura_id = a.id and p.estornado_em is null))
        )
      )
  );
$$;

-- A regra de visibilidade HOJE: é ela que as políticas públicas usam.
-- Só devolve sim/não: não expõe valor, data nem quem paga.
create function public.local_visivel_publico(p_local_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.local_visivel_em(p_local_id, public.data_cobranca(now()));
$$;

-- Esconde dados pessoais antes de gravar na auditoria
create function public.mascarar_dados_pessoais(p_tabela text, p_dados jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select case
    when p_dados is null then null
    when p_tabela = 'contatos_financeiros' then
      p_dados
      || jsonb_build_object(
           'nome', case when p_dados ->> 'nome' is null then null else '[protegido]' end,
           'documento', case when p_dados ->> 'documento' is null then null
                             else '[protegido, final ' || right(p_dados ->> 'documento', 2) || ']' end,
           'email', case when p_dados ->> 'email' is null then null else '[protegido]' end,
           'whatsapp', case when p_dados ->> 'whatsapp' is null then null else '[protegido]' end)
    when p_tabela = 'eventos_integracao' then
      p_dados - 'payload'          -- o conteúdo do aviso pode ter dados pessoais
    else p_dados
  end;
$$;

-- Grava uma linha de auditoria (chamada pelos gatilhos e pelas funções)
create function public.auditar(p_acao text, p_entidade text, p_entidade_id text,
                               p_antes jsonb, p_depois jsonb, p_motivo text)
returns void language sql security definer set search_path = '' as $$
  insert into public.auditoria_financeira (usuario_id, papel, acao, entidade, entidade_id, antes, depois, motivo)
  values ((select auth.uid()),
          coalesce(nullif(current_setting('role', true), 'none'), session_user::text),  -- papel de quem chamou
          p_acao, p_entidade, p_entidade_id,
          public.mascarar_dados_pessoais(p_entidade, p_antes),
          public.mascarar_dados_pessoais(p_entidade, p_depois),
          nullif(p_motivo, ''));
$$;

-- Gatilho: toda mudança nas tabelas financeiras vai para a auditoria,
-- com a ação e o motivo informados pela função que fez a mudança.
create function public.auditar_financeiro()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.auditar(
    coalesce(nullif(current_setting('financeiro.acao', true), ''), lower(tg_op)),
    tg_table_name,
    coalesce(to_jsonb(new) ->> 'id', to_jsonb(old) ->> 'id'),
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end,
    current_setting('financeiro.motivo', true));
  return coalesce(new, old);
end $$;

-- Gatilho: a auditoria não pode ser alterada nem apagada
create function public.bloquear_auditoria()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'A auditoria financeira não pode ser alterada nem apagada.' using errcode = '42501';
end $$;

-- Gatilho: ninguém pela API (anon/authenticated) mexe na isenção direto,
-- nem quem tem o módulo financeiro: tem de ser por definir_isencao(), que audita.
create function public.proteger_isencao()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('anon', 'authenticated') then
    if (tg_op = 'INSERT' and (new.isento_cobranca or new.motivo_isencao is not null))
       or (tg_op = 'UPDATE' and (new.isento_cobranca is distinct from old.isento_cobranca
                                 or new.motivo_isencao is distinct from old.motivo_isencao)) then
      raise exception 'A isenção só pode ser alterada pela área financeira.' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

-- Exige permissão financeira e marca ação/motivo para a auditoria
create function public.exigir_financeiro(p_acao text, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.financeiro_ok() then
    raise exception 'Sem permissão financeira (é preciso o módulo financeiro e o código do celular).'
      using errcode = '42501';
  end if;
  perform set_config('financeiro.acao', p_acao, true);
  perform set_config('financeiro.motivo', coalesce(p_motivo, ''), true);
end $$;

-- ---------------------------------------------------------------------
-- 6. Gatilhos
-- ---------------------------------------------------------------------
create trigger locais_proteger_isencao before insert or update on public.locais
  for each row execute function public.proteger_isencao();

create trigger cobranca_config_atualizado before update on public.cobranca_config
  for each row execute function public.tocar_atualizado_em();
create trigger planos_atualizado before update on public.planos
  for each row execute function public.tocar_atualizado_em();
create trigger contatos_financeiros_atualizado before update on public.contatos_financeiros
  for each row execute function public.tocar_atualizado_em();
create trigger assinaturas_atualizado before update on public.assinaturas
  for each row execute function public.tocar_atualizado_em();
create trigger cobrancas_atualizado before update on public.cobrancas
  for each row execute function public.tocar_atualizado_em();

create trigger cobranca_config_auditoria after insert or update or delete on public.cobranca_config
  for each row execute function public.auditar_financeiro();
create trigger planos_auditoria after insert or update or delete on public.planos
  for each row execute function public.auditar_financeiro();
create trigger contatos_financeiros_auditoria after insert or update or delete on public.contatos_financeiros
  for each row execute function public.auditar_financeiro();
create trigger assinaturas_auditoria after insert or update or delete on public.assinaturas
  for each row execute function public.auditar_financeiro();
create trigger cobrancas_auditoria after insert or update or delete on public.cobrancas
  for each row execute function public.auditar_financeiro();
create trigger pagamentos_auditoria after insert or update or delete on public.pagamentos
  for each row execute function public.auditar_financeiro();
create trigger eventos_integracao_auditoria after insert or update or delete on public.eventos_integracao
  for each row execute function public.auditar_financeiro();

create trigger auditoria_financeira_bloqueio before update or delete on public.auditoria_financeira
  for each row execute function public.bloquear_auditoria();
create trigger auditoria_financeira_bloqueio_truncate before truncate on public.auditoria_financeira
  for each statement execute function public.bloquear_auditoria();

-- ---------------------------------------------------------------------
-- 7. Funções do financeiro (as únicas portas de escrita)
-- ---------------------------------------------------------------------

-- Cria ou edita um plano. Mudar o preço do plano não muda assinaturas já feitas.
create function public.salvar_plano(p_id uuid, p_nome text, p_descricao text, p_valor_centavos integer,
                                    p_meses integer, p_ativo boolean, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public.exigir_financeiro('salvar_plano', p_motivo);
  if p_id is null then
    insert into public.planos (nome, descricao, valor_centavos, meses, ativo)
    values (p_nome, p_descricao, p_valor_centavos, p_meses, coalesce(p_ativo, true))
    returning id into v_id;
  else
    update public.planos
       set nome = p_nome, descricao = p_descricao, valor_centavos = p_valor_centavos,
           meses = p_meses, ativo = coalesce(p_ativo, ativo)
     where id = p_id
    returning id into v_id;
    if v_id is null then raise exception 'Plano não encontrado.'; end if;
  end if;
  return v_id;
end $$;

-- Cria ou edita um contato financeiro (quem paga)
create function public.salvar_contato_financeiro(p_id uuid, p_nome text, p_documento text,
                                                 p_email text, p_whatsapp text, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public.exigir_financeiro('salvar_contato_financeiro', p_motivo);
  if p_id is null then
    insert into public.contatos_financeiros (nome, documento, email, whatsapp)
    values (p_nome, nullif(p_documento, ''), nullif(p_email, ''), nullif(p_whatsapp, ''))
    returning id into v_id;
  else
    update public.contatos_financeiros
       set nome = p_nome, documento = nullif(p_documento, ''), email = nullif(p_email, ''),
           whatsapp = nullif(p_whatsapp, '')
     where id = p_id
    returning id into v_id;
    if v_id is null then raise exception 'Contato não encontrado.'; end if;
  end if;
  return v_id;
end $$;

-- Cria uma assinatura paga. Preço: o informado (personalizado) ou o do plano.
-- Se houver uma cortesia em vigor, ela é encerrada, mas o período dela continua valendo.
create function public.criar_assinatura(p_local_id uuid, p_plano_id uuid, p_valor_centavos integer,
                                        p_meses integer, p_primeiro_vencimento date,
                                        p_contato_id uuid default null, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_hoje date := public.data_cobranca(now());
  v_plano public.planos;
  v_vigente public.assinaturas;
  v_venc date := coalesce(p_primeiro_vencimento, v_hoje);
  v_id uuid;
begin
  perform public.exigir_financeiro('criar_assinatura', p_motivo);
  if not exists (select 1 from public.locais where id = p_local_id) then
    raise exception 'Local não encontrado.';
  end if;
  if p_plano_id is not null then
    select * into v_plano from public.planos where id = p_plano_id;
    if not found then raise exception 'Plano não encontrado.'; end if;
  end if;
  if coalesce(p_valor_centavos, v_plano.valor_centavos) is null
     or coalesce(p_meses, v_plano.meses) is null then
    raise exception 'Informe um plano ou o valor e o período.';
  end if;
  if v_venc < v_hoje then
    raise exception 'O primeiro vencimento não pode ser no passado.';
  end if;

  select * into v_vigente from public.assinaturas
   where local_id = p_local_id and cancelada_em is null for update;
  if found then
    if v_vigente.tipo = 'paga' then
      raise exception 'Este local já tem uma assinatura paga em vigor.';
    end if;
    update public.assinaturas
       set cancelada_em = now(), motivo_cancelamento = 'Cortesia substituída por assinatura paga'
     where id = v_vigente.id;
  end if;

  insert into public.assinaturas (local_id, plano_id, contato_id, tipo, valor_centavos, meses,
                                  dia_vencimento, inicio, vence_em)
  values (p_local_id, p_plano_id, p_contato_id, 'paga',
          coalesce(p_valor_centavos, v_plano.valor_centavos), coalesce(p_meses, v_plano.meses),
          extract(day from v_venc)::smallint, v_hoje, v_venc)
  returning id into v_id;
  return v_id;
end $$;

-- Cortesia: dá N dias de presença sem pagamento (motivo obrigatório).
create function public.conceder_cortesia(p_local_id uuid, p_dias integer, p_motivo text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_hoje date := public.data_cobranca(now());
  v_vigente public.assinaturas;
  v_id uuid;
begin
  perform public.exigir_financeiro('conceder_cortesia', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo da cortesia.'; end if;
  if p_dias is null or p_dias < 1 or p_dias > 365 then raise exception 'A cortesia deve ter de 1 a 365 dias.'; end if;
  if not exists (select 1 from public.locais where id = p_local_id) then raise exception 'Local não encontrado.'; end if;

  select * into v_vigente from public.assinaturas
   where local_id = p_local_id and cancelada_em is null for update;
  if found then
    if v_vigente.tipo = 'paga' then
      raise exception 'Este local já tem assinatura paga: use alterar_vencimento.';
    end if;
    update public.assinaturas set vence_em = greatest(vence_em, v_hoje) + p_dias
     where id = v_vigente.id returning id into v_id;
    return v_id;
  end if;

  insert into public.assinaturas (local_id, tipo, valor_centavos, meses, dia_vencimento, inicio, vence_em)
  values (p_local_id, 'cortesia', 0, 1, extract(day from v_hoje + p_dias)::smallint, v_hoje, v_hoje + p_dias)
  returning id into v_id;
  return v_id;
end $$;

-- Gera uma cobrança (pedido de pagamento). NÃO renova nem muda a visibilidade.
create function public.criar_cobranca(p_assinatura_id uuid, p_vencimento date, p_valor_centavos integer default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_ass public.assinaturas; v_id uuid;
begin
  perform public.exigir_financeiro('criar_cobranca', null);
  select * into v_ass from public.assinaturas where id = p_assinatura_id;
  if not found then raise exception 'Assinatura não encontrada.'; end if;
  if v_ass.tipo <> 'paga' or v_ass.cancelada_em is not null then
    raise exception 'Só assinaturas pagas em vigor recebem cobrança.';
  end if;
  insert into public.cobrancas (assinatura_id, valor_centavos, vencimento)
  values (p_assinatura_id, coalesce(p_valor_centavos, v_ass.valor_centavos), p_vencimento)
  returning id into v_id;
  return v_id;
end $$;

-- Registra um pagamento CONFIRMADO e renova. Idempotente pela chave:
-- a mesma chave duas vezes devolve o mesmo pagamento e não soma período.
create function public.registrar_pagamento(p_assinatura_id uuid, p_valor_centavos integer,
                                           p_pago_em timestamptz, p_forma text, p_chave_idempotencia text,
                                           p_cobranca_id uuid default null, p_motivo text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_existente uuid;
  v_ass public.assinaturas;
  v_cfg public.cobranca_config;
  v_data date;
  v_suspensa boolean;
  v_novo date;
  v_id uuid;
begin
  perform public.exigir_financeiro('registrar_pagamento', p_motivo);

  -- trava a assinatura: dois pagamentos ao mesmo tempo esperam um pelo outro
  select * into v_ass from public.assinaturas where id = p_assinatura_id for update;
  if not found then raise exception 'Assinatura não encontrada.'; end if;

  -- idempotência (conferida depois da trava)
  select id into v_existente from public.pagamentos where chave_idempotencia = p_chave_idempotencia;
  if v_existente is not null then return v_existente; end if;

  if v_ass.tipo <> 'paga' then raise exception 'Cortesia não recebe pagamento: crie uma assinatura paga.'; end if;
  if v_ass.cancelada_em is not null then raise exception 'Assinatura cancelada: crie uma nova.'; end if;
  if p_pago_em is null or p_pago_em > now() + interval '5 minutes' then
    raise exception 'Data do pagamento inválida.';
  end if;
  if p_valor_centavos is null or p_valor_centavos < 0 then raise exception 'Valor inválido.'; end if;
  if p_valor_centavos <> v_ass.valor_centavos and coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Valor diferente do contratado: informe o motivo.';
  end if;

  if p_cobranca_id is not null then
    update public.cobrancas set status = 'paga'
     where id = p_cobranca_id and assinatura_id = p_assinatura_id and status in ('pendente', 'vencida');
    if not found then raise exception 'Cobrança não encontrada, de outra assinatura ou já resolvida.'; end if;
  end if;

  select * into v_cfg from public.cobranca_config;
  v_data := public.data_cobranca(p_pago_em);
  v_suspensa := v_data > v_ass.vence_em + v_cfg.tolerancia_dias;

  if v_suspensa then
    -- depois da suspensão: período novo e completo, a partir do pagamento
    v_novo := public.somar_meses(v_data, v_ass.meses, extract(day from v_data)::integer);
  else
    -- antecipado ou na tolerância: mantém o vencimento original e soma o período
    v_novo := public.somar_meses(v_ass.vence_em, v_ass.meses, v_ass.dia_vencimento);
  end if;

  insert into public.pagamentos (assinatura_id, cobranca_id, chave_idempotencia, valor_centavos, pago_em,
                                 forma, origem, meses, vence_em_antes, vence_em_depois,
                                 renovou_apos_suspensao, registrado_por)
  values (p_assinatura_id, p_cobranca_id, p_chave_idempotencia, p_valor_centavos, p_pago_em,
          p_forma, 'manual', v_ass.meses, v_ass.vence_em, v_novo, v_suspensa, (select auth.uid()))
  returning id into v_id;

  update public.assinaturas
     set vence_em = v_novo,
         dia_vencimento = case when v_suspensa then extract(day from v_data)::smallint else dia_vencimento end
   where id = p_assinatura_id;
  return v_id;
end $$;

-- Estorno com regra própria (não volta o vencimento de qualquer jeito):
--   • se o pagamento estornado foi a ÚLTIMA renovação, o vencimento volta ao que era antes dele;
--   • se já houve renovação depois dele, nada muda sozinho: a assinatura fica
--     marcada para revisão humana (revisao_pendente).
-- Estornar duas vezes não faz nada a mais.
create function public.estornar_pagamento(p_pagamento_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_pag public.pagamentos; v_ass public.assinaturas;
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

  if v_ass.vence_em = v_pag.vence_em_depois
     and not exists (select 1 from public.pagamentos p
                      where p.assinatura_id = v_ass.id and p.id <> v_pag.id
                        and p.estornado_em is null and p.criado_em > v_pag.criado_em) then
    update public.assinaturas
       set vence_em = greatest(v_pag.vence_em_antes, inicio),
           dia_vencimento = case when v_pag.renovou_apos_suspensao
                                 then extract(day from greatest(v_pag.vence_em_antes, inicio))::smallint
                                 else dia_vencimento end
     where id = v_ass.id;
  else
    update public.assinaturas set revisao_pendente = true where id = v_ass.id;
  end if;
end $$;

-- Cancela: não tira o período pago (o local fica até o vencimento, sem tolerância).
create function public.cancelar_assinatura(p_assinatura_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('cancelar_assinatura', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo do cancelamento.'; end if;
  update public.assinaturas set cancelada_em = now(), motivo_cancelamento = p_motivo
   where id = p_assinatura_id and cancelada_em is null;
  if not found then raise exception 'Assinatura não encontrada ou já cancelada.'; end if;
  update public.cobrancas set status = 'cancelada'
   where assinatura_id = p_assinatura_id and status in ('pendente', 'vencida');
end $$;

-- Ajuste manual do vencimento (motivo obrigatório)
create function public.alterar_vencimento(p_assinatura_id uuid, p_novo_vencimento date, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('alterar_vencimento', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo da mudança de vencimento.'; end if;
  update public.assinaturas
     set vence_em = p_novo_vencimento, dia_vencimento = extract(day from p_novo_vencimento)::smallint,
         revisao_pendente = false
   where id = p_assinatura_id and cancelada_em is null and p_novo_vencimento >= inicio;
  if not found then raise exception 'Assinatura não encontrada, cancelada ou data antes do início.'; end if;
end $$;

-- Preço personalizado: muda daqui para a frente. Pagamentos e cobranças antigos ficam como estão.
create function public.alterar_valor_assinatura(p_assinatura_id uuid, p_novo_valor_centavos integer, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('alterar_valor_assinatura', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo da mudança de preço.'; end if;
  update public.assinaturas
     set valor_centavos = p_novo_valor_centavos,
         sincronizar_asaas = (asaas_subscription_id is not null)
   where id = p_assinatura_id and cancelada_em is null and tipo = 'paga';
  if not found then raise exception 'Assinatura paga em vigor não encontrada.'; end if;
end $$;

-- Isenção (pontos turísticos não comerciais e serviços públicos)
create function public.definir_isencao(p_local_id uuid, p_isento boolean, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_antes jsonb; v_depois jsonb;
begin
  perform public.exigir_financeiro('definir_isencao', p_motivo);
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo da isenção.'; end if;
  select jsonb_build_object('isento_cobranca', isento_cobranca, 'motivo_isencao', motivo_isencao)
    into v_antes from public.locais where id = p_local_id for update;
  if not found then raise exception 'Local não encontrado.'; end if;
  update public.locais set isento_cobranca = p_isento,
                           motivo_isencao = case when p_isento then p_motivo end
   where id = p_local_id;
  v_depois := jsonb_build_object('isento_cobranca', p_isento, 'motivo_isencao', case when p_isento then p_motivo end);
  perform public.auditar('definir_isencao', 'locais', p_local_id::text, v_antes, v_depois, p_motivo);
end $$;

-- Liga a cobrança (só admin). Todo local publicado, não isento e sem
-- assinatura em vigor ganha a cortesia de transição (30 dias a partir de agora).
create function public.ativar_cobranca(p_motivo text)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_cfg public.cobranca_config; v_hoje date; v_qtd integer;
begin
  perform public.exigir_financeiro('ativar_cobranca', p_motivo);
  if not public.eh_admin() then raise exception 'Só o admin liga a cobrança.' using errcode = '42501'; end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  select * into v_cfg from public.cobranca_config for update;
  if v_cfg.ativa then raise exception 'A cobrança já está ligada.'; end if;
  v_hoje := public.data_cobranca(now());

  insert into public.assinaturas (local_id, tipo, valor_centavos, meses, dia_vencimento, inicio, vence_em, observacoes)
  select l.id, 'cortesia', 0, 1, extract(day from v_hoje + v_cfg.cortesia_transicao_dias)::smallint,
         v_hoje, v_hoje + v_cfg.cortesia_transicao_dias, 'Cortesia de transição'
    from public.locais l
   where l.status = 'publicado' and not l.isento_cobranca
     and not exists (select 1 from public.assinaturas a where a.local_id = l.id and a.cancelada_em is null);
  get diagnostics v_qtd = row_count;

  update public.cobranca_config set ativa = true, ativada_em = now();
  return v_qtd;
end $$;

-- Desliga a cobrança (só admin): todos os locais publicados voltam a aparecer. Nada é apagado.
create function public.desativar_cobranca(p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.exigir_financeiro('desativar_cobranca', p_motivo);
  if not public.eh_admin() then raise exception 'Só o admin desliga a cobrança.' using errcode = '42501'; end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Informe o motivo.'; end if;
  update public.cobranca_config set ativa = false;
end $$;

-- Guarda um aviso de integração. Só o servidor (service_role) chama.
-- Devolve true se o aviso é novo; false se já tinha chegado (não processar de novo).
create function public.registrar_evento_integracao(p_provedor text, p_evento_id text, p_tipo text, p_payload jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_id bigint;
begin
  perform set_config('financeiro.acao', 'registrar_evento_integracao', true);
  insert into public.eventos_integracao (provedor, evento_id, tipo, payload)
  values (p_provedor, p_evento_id, p_tipo, p_payload)
  on conflict (provedor, evento_id) do nothing
  returning id into v_id;
  return v_id is not null;
end $$;

-- ---------------------------------------------------------------------
-- 8. Regra de visibilidade nas políticas públicas (mesmos nomes de antes)
-- ---------------------------------------------------------------------
alter policy "público lê locais publicados" on public.locais
  using (public.local_visivel_publico(id));

alter policy "público lê traduções de locais publicados" on public.locais_traducoes
  using (public.local_visivel_publico(local_id));

alter policy "público lê fotos de locais publicados" on public.fotos
  using (public.local_visivel_publico(local_id));

alter policy "público lê marcadores visíveis" on public.marcadores
  using (
    ativo
    and exists (select 1 from public.mapas m where m.id = mapa_id and m.ativo)
    and public.local_visivel_publico(local_id)
  );

-- ---------------------------------------------------------------------
-- 9. RLS e permissões das tabelas novas
-- O Supabase libera toda tabela/função nova para anon e authenticated;
-- aqui isso é desfeito explicitamente.
-- ---------------------------------------------------------------------
alter table public.cobranca_config enable row level security;
alter table public.planos enable row level security;
alter table public.contatos_financeiros enable row level security;
alter table public.assinaturas enable row level security;
alter table public.cobrancas enable row level security;
alter table public.pagamentos enable row level security;
alter table public.eventos_integracao enable row level security;
alter table public.auditoria_financeira enable row level security;

revoke all on public.cobranca_config, public.planos, public.contatos_financeiros, public.assinaturas,
              public.cobrancas, public.pagamentos, public.eventos_integracao, public.auditoria_financeira
  from anon, authenticated, service_role;
grant select on public.cobranca_config, public.planos, public.contatos_financeiros, public.assinaturas,
               public.cobrancas, public.pagamentos, public.eventos_integracao, public.auditoria_financeira
  to authenticated;
revoke all on sequence public.eventos_integracao_id_seq, public.auditoria_financeira_id_seq
  from anon, authenticated, service_role;

-- Leitura: só quem tem o financeiro com o código do celular. Escrita: nenhuma política
-- (só as funções acima escrevem).
create policy "financeiro lê configuração" on public.cobranca_config
  for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê planos" on public.planos
  for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê contatos" on public.contatos_financeiros
  for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê assinaturas" on public.assinaturas
  for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê cobranças" on public.cobrancas
  for select to authenticated using (public.financeiro_ok());
create policy "financeiro lê pagamentos" on public.pagamentos
  for select to authenticated using (public.financeiro_ok());
create policy "admin lê eventos de integração" on public.eventos_integracao
  for select to authenticated using (public.financeiro_ok() and public.eh_admin());
create policy "admin lê auditoria financeira" on public.auditoria_financeira
  for select to authenticated using (public.financeiro_ok() and public.eh_admin());

-- Funções: ninguém executa, a não ser o que está liberado abaixo
revoke all on function
  public.financeiro_ok(), public.data_cobranca(timestamptz), public.somar_meses(date, integer, integer),
  public.local_visivel_em(uuid, date), public.local_visivel_publico(uuid),
  public.mascarar_dados_pessoais(text, jsonb), public.auditar(text, text, text, jsonb, jsonb, text),
  public.auditar_financeiro(), public.bloquear_auditoria(), public.proteger_isencao(),
  public.exigir_financeiro(text, text),
  public.salvar_plano(uuid, text, text, integer, integer, boolean, text),
  public.salvar_contato_financeiro(uuid, text, text, text, text, text),
  public.criar_assinatura(uuid, uuid, integer, integer, date, uuid, text),
  public.conceder_cortesia(uuid, integer, text),
  public.criar_cobranca(uuid, date, integer),
  public.registrar_pagamento(uuid, integer, timestamptz, text, text, uuid, text),
  public.estornar_pagamento(uuid, text),
  public.cancelar_assinatura(uuid, text),
  public.alterar_vencimento(uuid, date, text),
  public.alterar_valor_assinatura(uuid, integer, text),
  public.definir_isencao(uuid, boolean, text),
  public.ativar_cobranca(text), public.desativar_cobranca(text),
  public.registrar_evento_integracao(text, text, text, jsonb)
  from public, anon, authenticated, service_role;

-- As políticas públicas precisam desta (só devolve sim/não)
grant execute on function public.local_visivel_publico(uuid) to anon, authenticated, service_role;

-- O painel (logado) pode chamar; cada função confere financeiro_ok() por dentro
grant execute on function
  public.financeiro_ok(),
  public.salvar_plano(uuid, text, text, integer, integer, boolean, text),
  public.salvar_contato_financeiro(uuid, text, text, text, text, text),
  public.criar_assinatura(uuid, uuid, integer, integer, date, uuid, text),
  public.conceder_cortesia(uuid, integer, text),
  public.criar_cobranca(uuid, date, integer),
  public.registrar_pagamento(uuid, integer, timestamptz, text, text, uuid, text),
  public.estornar_pagamento(uuid, text),
  public.cancelar_assinatura(uuid, text),
  public.alterar_vencimento(uuid, date, text),
  public.alterar_valor_assinatura(uuid, integer, text),
  public.definir_isencao(uuid, boolean, text),
  public.ativar_cobranca(text), public.desativar_cobranca(text)
  to authenticated;

-- Só o servidor (futura Edge Function do Asaas)
grant execute on function public.registrar_evento_integracao(text, text, text, jsonb) to service_role;
