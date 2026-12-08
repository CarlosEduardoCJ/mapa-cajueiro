-- Somente em ambiente de migração isolado, após 001_preparacao.sql.

-- Papel de teste sem LOGIN; não publica API e não concede acesso administrativo.

BEGIN;

CREATE ROLE mapa_preview_read NOLOGIN NOINHERIT;

GRANT mapa_preview_read TO CURRENT_USER;

GRANT USAGE ON SCHEMA public TO mapa_preview_read;

GRANT SELECT ON public.banners TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.banners FOR SELECT TO mapa_preview_read USING (ativo);

GRANT SELECT ON public.banners_traducoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.banners_traducoes FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.banners b WHERE b.id = banners_traducoes.banner_id AND b.ativo));

GRANT SELECT ON public.categorias TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.categorias FOR SELECT TO mapa_preview_read USING (ativo);

GRANT SELECT ON public.categorias_traducoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.categorias_traducoes FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.categorias c WHERE c.id = categorias_traducoes.categoria_id AND c.ativo));

GRANT SELECT ON public.configuracoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.configuracoes FOR SELECT TO mapa_preview_read USING (publico);

GRANT SELECT ON public.eventos TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.eventos FOR SELECT TO mapa_preview_read USING (status = 'publicado'::public.status_publicacao);

GRANT SELECT ON public.eventos_traducoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.eventos_traducoes FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.eventos e WHERE e.id = eventos_traducoes.evento_id AND e.status = 'publicado'::public.status_publicacao));

GRANT SELECT ON public.fotos TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.fotos FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.locais l WHERE l.id = fotos.local_id AND l.status = 'publicado'::public.status_publicacao));

GRANT SELECT ON public.locais TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.locais FOR SELECT TO mapa_preview_read USING (status = 'publicado'::public.status_publicacao);

GRANT SELECT ON public.locais_traducoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.locais_traducoes FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.locais l WHERE l.id = locais_traducoes.local_id AND l.status = 'publicado'::public.status_publicacao));

GRANT SELECT ON public.mapas TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.mapas FOR SELECT TO mapa_preview_read USING (ativo);

GRANT SELECT ON public.marcadores TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.marcadores FOR SELECT TO mapa_preview_read USING (ativo AND EXISTS (SELECT 1 FROM public.mapas m WHERE m.id = marcadores.mapa_id AND m.ativo) AND EXISTS (SELECT 1 FROM public.locais l WHERE l.id = marcadores.local_id AND l.status = 'publicado'::public.status_publicacao));

GRANT SELECT ON public.noticias TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.noticias FOR SELECT TO mapa_preview_read USING (status = 'publicado'::public.status_publicacao);

GRANT SELECT ON public.noticias_traducoes TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.noticias_traducoes FOR SELECT TO mapa_preview_read USING (EXISTS (SELECT 1 FROM public.noticias n WHERE n.id = noticias_traducoes.noticia_id AND n.status = 'publicado'::public.status_publicacao));

GRANT SELECT ON public.secoes_inicio TO mapa_preview_read;

CREATE POLICY mapa_preview_public_read ON public.secoes_inicio FOR SELECT TO mapa_preview_read USING (true);

COMMIT;



-- Teste manual: a consulta deve retornar false em todas as colunas de privilégio.

BEGIN;

SET LOCAL ROLE mapa_preview_read;

SELECT current_user, has_table_privilege(current_user, 'public.historico', 'SELECT') AS pode_ler_historico, has_table_privilege(current_user, 'public.perfis', 'SELECT') AS pode_ler_perfis, has_table_privilege(current_user, 'public.permissoes_editor', 'SELECT') AS pode_ler_permissoes, has_table_privilege(current_user, 'public.locais', 'INSERT') AS pode_inserir, has_table_privilege(current_user, 'public.locais', 'UPDATE') AS pode_editar, has_table_privilege(current_user, 'public.locais', 'DELETE') AS pode_excluir;

ROLLBACK;

