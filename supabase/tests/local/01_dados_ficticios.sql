-- =====================================================================
-- DADOS FICTÍCIOS para o banco LOCAL de testes. Nada aqui é real:
-- nomes, e-mails e números são inventados. Nunca rode na produção.
-- =====================================================================

-- Pessoas do painel (ids fáceis de ler nos testes)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin.com.codigo@teste.invalid'),
  ('00000000-0000-0000-0000-0000000000a2', 'admin.sem.codigo@teste.invalid'),
  ('00000000-0000-0000-0000-0000000000e1', 'editor.locais@teste.invalid'),
  ('00000000-0000-0000-0000-0000000000f1', 'editor.financeiro@teste.invalid'),
  ('00000000-0000-0000-0000-0000000000f2', 'financeiro.sem.codigo@teste.invalid');

-- Quem já ativou o código no celular
insert into auth.mfa_factors (user_id, status) values
  ('00000000-0000-0000-0000-0000000000a1', 'verified'),
  ('00000000-0000-0000-0000-0000000000f1', 'verified');

insert into public.perfis (id, nome, papel) values
  ('00000000-0000-0000-0000-0000000000a1', 'Admin com código', 'admin'),
  ('00000000-0000-0000-0000-0000000000a2', 'Admin sem código', 'admin'),
  ('00000000-0000-0000-0000-0000000000e1', 'Editor de locais', 'editor'),
  ('00000000-0000-0000-0000-0000000000f1', 'Editor financeiro', 'editor'),
  ('00000000-0000-0000-0000-0000000000f2', 'Financeiro sem código', 'editor');

insert into public.permissoes_editor (perfil_id, modulo) values
  ('00000000-0000-0000-0000-0000000000e1', 'locais'),
  ('00000000-0000-0000-0000-0000000000e1', 'mapa'),
  ('00000000-0000-0000-0000-0000000000f1', 'locais'),
  ('00000000-0000-0000-0000-0000000000f2', 'locais');
-- (o módulo 'financeiro' dos editores f1 e f2 é liberado pelos testes,
--  porque ele só passa a existir depois da migração nova)

-- Mapa ativo
insert into public.mapas (id, nome, imagem_path, largura, altura, ativo) values
  ('00000000-0000-0000-0000-00000000aaaa', 'Mapa de teste', 'mapas/teste.webp', 1000, 800, true);

-- 20 locais fictícios: 1 a 14 estabelecimentos publicados, 15 a 18 pontos
-- turísticos publicados, 19 rascunho e 20 inativo (os dois estabelecimentos).
insert into public.locais (id, slug, nome, tipo, categoria_id, status, whatsapp, latitude, longitude)
select
  ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid,
  'local-teste-' || n,
  'Local Teste ' || lpad(n::text, 2, '0'),
  case when n between 15 and 18 then 'ponto_turistico'::public.tipo_local else 'estabelecimento'::public.tipo_local end,
  (select id from public.categorias where slug = case when n between 15 and 18 then 'natureza' else 'lojas' end),
  case n when 19 then 'rascunho'::public.status_publicacao when 20 then 'inativo'::public.status_publicacao
         else 'publicado'::public.status_publicacao end,
  case when n % 3 = 0 then null else '8600000' || lpad(n::text, 4, '0') end,
  -2.93 - n / 1000.0, -41.36 - n / 1000.0
from generate_series(1, 20) n;

insert into public.locais_traducoes (local_id, idioma, descricao)
select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, i.idioma, 'Descrição fictícia ' || n || ' (' || i.idioma || ')'
from generate_series(1, 20) n
cross join (values ('pt'::public.idioma), ('en'::public.idioma)) i(idioma);

insert into public.fotos (local_id, path, ordem)
select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, 'locais/teste-' || n || '/fotos/' || f || '.webp', f
from generate_series(1, 20) n cross join generate_series(1, 2) f;

-- Um marcador por local; o do local 7 está desativado no mapa.
insert into public.marcadores (mapa_id, local_id, x, y, ativo)
select '00000000-0000-0000-0000-00000000aaaa', ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid,
       n / 25.0, n / 30.0, n <> 7
from generate_series(1, 20) n;
