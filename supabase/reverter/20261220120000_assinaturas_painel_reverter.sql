-- =====================================================================
-- REVERSÃO da migração 20261220120000_assinaturas_painel (Etapa 2)
-- =====================================================================
-- Volta ao estado da Etapa 1: tira as funções do painel e a tabela de
-- chaves de operação, e devolve a regra de visibilidade ao texto da Etapa 1
-- (o resultado das duas versões é o mesmo).
-- Não apaga nenhum dado financeiro (assinaturas, cobranças, pagamentos ficam).
-- Fica fora de supabase/migrations/ para nunca rodar sozinha.
-- Para desfazer também a Etapa 1, rode depois o reverter da Etapa 1.
-- =====================================================================

-- 1. Regra de visibilidade como na Etapa 1 (sem depender de local_coberto_em)
create or replace function public.local_visivel_em(p_local_id uuid, p_data date)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.locais l
    cross join public.cobranca_config c
    where l.id = p_local_id
      and l.status = 'publicado'                   -- o editorial manda primeiro
      and (
        not c.ativa                                -- interruptor desligado: igual a hoje
        or exists (select 1 from public.isencoes_cobranca i where i.local_id = l.id)
        or exists (
          select 1 from public.assinaturas a
          where a.local_id = l.id
            and (
              (a.cancelada_em is null and p_data <= a.vence_em + c.tolerancia_dias)
              or (a.cancelada_em is not null and p_data <= a.vence_em)  -- cancelada: até o fim do período pago
            )
            -- assinatura paga só vale com pelo menos um pagamento confirmado e não estornado
            and (a.tipo = 'cortesia'
                 or exists (select 1 from public.pagamentos p
                             where p.assinatura_id = a.id and p.estornado_em is null))
        )
      )
  );
$$;

-- 2. Funções do painel
drop function if exists public.fin_resumo(date, date);
drop function if exists public.fin_cobrancas();
drop function if exists public.fin_situacao_locais(date);
drop function if exists public.fin_vincular_contato(uuid, uuid, text);
drop function if exists public.fin_salvar_plano(text, uuid, text, text, integer, integer, boolean, text);
drop function if exists public.fin_salvar_contato(text, uuid, text, text, text, text, text);
drop function if exists public.fin_criar_cobranca(text, uuid, date, integer);
drop function if exists public.fin_conceder_cortesia(text, uuid, integer, text);
drop function if exists public.fin_criar_assinatura(text, uuid, uuid, integer, integer, date, uuid, text);
drop function if exists public.exigir_financeiro_leitura();
drop function if exists public.operacao_fim(text, text);
drop function if exists public.operacao_inicio(text, text, jsonb);
drop function if exists public.local_coberto_em(uuid, date);

-- 3. Tabela de chaves de operação
drop table if exists public.operacoes_financeiras;
