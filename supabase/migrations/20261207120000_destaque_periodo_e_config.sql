-- Destaque pago: período do destaque e configuração de como ele aparece no site.
-- Só acrescenta (não apaga nada). O site antigo continua funcionando sem usar as colunas novas.

-- 1) Período do destaque em cada local (vazio = sem data de início / sem data de fim)
alter table public.locais
  add column if not exists destaque_inicio date,
  add column if not exists destaque_fim date;

alter table public.locais
  add constraint locais_destaque_periodo_valido
  check (destaque_inicio is null or destaque_fim is null or destaque_fim >= destaque_inicio);

comment on column public.locais.destaque_inicio is 'Primeiro dia em que o destaque aparece no site (vazio = já vale)';
comment on column public.locais.destaque_fim is 'Último dia do destaque (vazio = sem data para acabar)';

-- 2) Como o destaque aparece no site (editado no painel, em /admin/destaques).
--    publico = true: o site precisa ler para mostrar o selo e o tamanho do logo.
insert into public.configuracoes (chave, valor, publico, descricao)
values (
  'destaque',
  '{"rotulo": "destaque", "mostrar_selo": true, "tamanho_mapa": 1.4, "primeiro_nas_listas": true}'::jsonb,
  true,
  'Como os locais em destaque aparecem no site (selo, tamanho do logo no mapa, ordem nas listas)'
)
on conflict (chave) do nothing;

-- Para desfazer (só se for preciso):
--   alter table public.locais drop constraint locais_destaque_periodo_valido;
--   alter table public.locais drop column destaque_inicio, drop column destaque_fim;
--   delete from public.configuracoes where chave = 'destaque';
