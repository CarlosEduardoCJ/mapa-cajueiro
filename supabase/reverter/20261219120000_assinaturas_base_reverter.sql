-- =====================================================================
-- REVERSÃO da migração 20261219120000_assinaturas_base
-- =====================================================================
-- Devolve o banco ao estado de antes: políticas públicas com a regra
-- "local publicado", sem tabelas/funções/colunas do financeiro.
--
-- ATENÇÃO: apaga TODOS os dados financeiros (planos, assinaturas,
-- cobranças, pagamentos, auditoria). Antes de rodar em produção com dados
-- reais, exporte essas tabelas. Os locais, fotos, traduções e marcadores
-- NÃO são tocados.
--
-- Fica fora de supabase/migrations/ de propósito, para nunca rodar sozinha.
-- Para usar: rodar como migração nova, com aprovação do responsável.
-- =====================================================================

-- 1. Políticas públicas voltam ao texto original (migração 20261126000003)
alter policy "público lê locais publicados" on public.locais
  using (status = 'publicado');

alter policy "público lê traduções de locais publicados" on public.locais_traducoes
  using (exists (select 1 from public.locais l where l.id = local_id and l.status = 'publicado'));

alter policy "público lê fotos de locais publicados" on public.fotos
  using (exists (select 1 from public.locais l where l.id = local_id and l.status = 'publicado'));

alter policy "público lê marcadores visíveis" on public.marcadores
  using (
    ativo
    and exists (select 1 from public.mapas m where m.id = mapa_id and m.ativo)
    and exists (select 1 from public.locais l where l.id = local_id and l.status = 'publicado')
  );

-- 2. Gatilho da isenção e colunas novas em locais
drop trigger if exists locais_proteger_isencao on public.locais;
alter table public.locais drop column if exists isento_cobranca, drop column if exists motivo_isencao;

-- 3. Tabelas financeiras (ordem: dependentes primeiro)
drop table if exists public.pagamentos;
drop table if exists public.cobrancas;
drop table if exists public.assinaturas;
drop table if exists public.contatos_financeiros;
drop table if exists public.planos;
drop table if exists public.eventos_integracao;
drop table if exists public.auditoria_financeira;
drop table if exists public.cobranca_config;

-- 4. Funções
drop function if exists public.registrar_evento_integracao(text, text, text, jsonb);
drop function if exists public.desativar_cobranca(text);
drop function if exists public.ativar_cobranca(text);
drop function if exists public.definir_isencao(uuid, boolean, text);
drop function if exists public.alterar_valor_assinatura(uuid, integer, text);
drop function if exists public.alterar_vencimento(uuid, date, text);
drop function if exists public.cancelar_assinatura(uuid, text);
drop function if exists public.estornar_pagamento(uuid, text);
drop function if exists public.registrar_pagamento(uuid, integer, timestamptz, text, text, uuid, text);
drop function if exists public.criar_cobranca(uuid, date, integer);
drop function if exists public.conceder_cortesia(uuid, integer, text);
drop function if exists public.criar_assinatura(uuid, uuid, integer, integer, date, uuid, text);
drop function if exists public.salvar_contato_financeiro(uuid, text, text, text, text, text);
drop function if exists public.salvar_plano(uuid, text, text, integer, integer, boolean, text);
drop function if exists public.exigir_financeiro(text, text);
drop function if exists public.proteger_isencao();
drop function if exists public.bloquear_auditoria();
drop function if exists public.auditar_financeiro();
drop function if exists public.auditar(text, text, text, jsonb, jsonb, text);
drop function if exists public.mascarar_dados_pessoais(text, jsonb);
drop function if exists public.local_visivel_publico(uuid);
drop function if exists public.local_visivel_em(uuid, date);
drop function if exists public.somar_meses(date, integer, integer);
drop function if exists public.data_cobranca(timestamptz);
drop function if exists public.financeiro_ok();

-- 5. Módulo "financeiro" sai das permissões
delete from public.permissoes_editor where modulo = 'financeiro';
alter table public.permissoes_editor drop constraint permissoes_editor_modulo_check;
alter table public.permissoes_editor add constraint permissoes_editor_modulo_check
  check (modulo in ('locais', 'mapa', 'categorias', 'eventos', 'noticias', 'inicio',
                    'midia', 'traducoes', 'configuracoes'));
