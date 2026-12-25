-- =====================================================================
-- REVERTER 20261227120000_assinaturas_notificacoes (avisos por WhatsApp)
-- =====================================================================
-- Volta exatamente à Etapa 3. APAGA a caixa de saída, os modelos, a
-- configuração e as colunas de autorização do WhatsApp dos responsáveis.
-- Exporte antes se houver dados reais (a autorização é registro de LGPD).
-- =====================================================================
drop function public.fin_configurar_notificacoes(boolean, text, integer, integer, text);
drop function public.fin_consentimento_whatsapp(uuid, boolean, text);
drop function public.fin_notificacoes(integer);
drop function public.fin_simular_notificacoes(date);
drop function public.integ_resultado_notificacao(bigint, text, text, text);
drop function public.integ_notificacoes_para_enviar(integer);
drop function public.notif_ainda_vale(bigint);
drop function public.integ_gerar_notificacoes();
drop function public.notif_calcular(date);
drop function public.notif_reais(integer);
drop function public.notif_texto(text, jsonb);
drop table public.notificacoes;
drop table public.modelos_mensagem;
drop table public.notificacoes_config;
alter table public.contatos_financeiros
  drop column whatsapp_saiu_em, drop column whatsapp_autorizado_em, drop column aceita_whatsapp;
