-- MAPA CAJUEIRO — banco no Neon (projeto "mapa-cajueiro-sao-paulo", região São Paulo)
-- Estrutura das tabelas (igual à do Supabase). JÁ APLICADA em 10/12/2026 — não rodar de novo.
-- Sem as 3 ligações com auth.users (as contas de login ficam no Supabase).
-- Os gatilhos de histórico e autoria ficam na migração de segurança, criada DEPOIS da cópia
-- dos dados (senão a cópia geraria registros falsos no histórico).

BEGIN;

CREATE TYPE public."idioma" AS ENUM ('pt', 'en', 'es');

CREATE TYPE public."status_publicacao" AS ENUM ('rascunho', 'publicado', 'inativo');

CREATE TYPE public."tipo_local" AS ENUM ('estabelecimento', 'ponto_turistico');

CREATE TABLE public."banners" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "imagem_path" text NOT NULL,
  "link" text,
  "ordem" integer DEFAULT 0 NOT NULL,
  "ativo" boolean DEFAULT true NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."banners" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."banners" FROM PUBLIC;

CREATE TABLE public."banners_traducoes" (
  "banner_id" uuid NOT NULL,
  "idioma" idioma NOT NULL,
  "titulo" text,
  "subtitulo" text,
  "texto_botao" text
);

ALTER TABLE public."banners_traducoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."banners_traducoes" FROM PUBLIC;

CREATE TABLE public."categorias" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "slug" text NOT NULL,
  "tipo" tipo_local NOT NULL,
  "icone" text,
  "ordem" integer DEFAULT 0 NOT NULL,
  "ativo" boolean DEFAULT true NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."categorias" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."categorias" FROM PUBLIC;

CREATE TABLE public."categorias_traducoes" (
  "categoria_id" uuid NOT NULL,
  "idioma" idioma NOT NULL,
  "nome" text NOT NULL
);

ALTER TABLE public."categorias_traducoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."categorias_traducoes" FROM PUBLIC;

CREATE TABLE public."configuracoes" (
  "chave" text NOT NULL,
  "valor" jsonb NOT NULL,
  "publico" boolean DEFAULT false NOT NULL,
  "descricao" text,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."configuracoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."configuracoes" FROM PUBLIC;

CREATE TABLE public."eventos" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "slug" text NOT NULL,
  "inicio" timestamp with time zone NOT NULL,
  "fim" timestamp with time zone,
  "local_id" uuid,
  "imagem_path" text,
  "status" status_publicacao DEFAULT 'rascunho'::status_publicacao NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."eventos" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."eventos" FROM PUBLIC;

CREATE TABLE public."eventos_traducoes" (
  "evento_id" uuid NOT NULL,
  "idioma" idioma NOT NULL,
  "titulo" text NOT NULL,
  "descricao" text,
  "local_texto" text,
  "revisado" boolean DEFAULT false NOT NULL
);

ALTER TABLE public."eventos_traducoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."eventos_traducoes" FROM PUBLIC;

CREATE TABLE public."fotos" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "local_id" uuid NOT NULL,
  "path" text NOT NULL,
  "legenda" text,
  "ordem" integer DEFAULT 0 NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."fotos" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."fotos" FROM PUBLIC;

CREATE TABLE public."historico" (
  "id" bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  "tabela" text NOT NULL,
  "registro_id" text,
  "acao" text NOT NULL,
  "usuario_id" uuid,
  "antes" jsonb,
  "depois" jsonb,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."historico" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."historico" FROM PUBLIC;

CREATE TABLE public."locais" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "tipo" tipo_local NOT NULL,
  "categoria_id" uuid,
  "slug" text NOT NULL,
  "nome" text NOT NULL,
  "logo_path" text,
  "whatsapp" text,
  "telefone" text,
  "instagram" text,
  "site" text,
  "cardapio_url" text,
  "endereco" text,
  "latitude" numeric(9,6),
  "longitude" numeric(9,6),
  "horario_funcionamento" text,
  "status" status_publicacao DEFAULT 'rascunho'::status_publicacao NOT NULL,
  "destaque" boolean DEFAULT false NOT NULL,
  "eh_demonstracao" boolean DEFAULT false NOT NULL,
  "criado_por" uuid,
  "atualizado_por" uuid,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "destaque_inicio" date,
  "destaque_fim" date
);

ALTER TABLE public."locais" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."locais" FROM PUBLIC;

CREATE TABLE public."locais_traducoes" (
  "local_id" uuid NOT NULL,
  "idioma" idioma NOT NULL,
  "descricao" text,
  "servicos" text[] DEFAULT '{}'::text[] NOT NULL,
  "informacoes_uteis" text,
  "revisado" boolean DEFAULT false NOT NULL
);

ALTER TABLE public."locais_traducoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."locais_traducoes" FROM PUBLIC;

CREATE TABLE public."mapas" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "nome" text NOT NULL,
  "imagem_path" text NOT NULL,
  "largura" integer NOT NULL,
  "altura" integer NOT NULL,
  "ativo" boolean DEFAULT false NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."mapas" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."mapas" FROM PUBLIC;

CREATE TABLE public."marcadores" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "mapa_id" uuid NOT NULL,
  "local_id" uuid NOT NULL,
  "x" numeric(6,5) NOT NULL,
  "y" numeric(6,5) NOT NULL,
  "tamanho" numeric(6,5) DEFAULT 0.04 NOT NULL,
  "ativo" boolean DEFAULT true NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "estilo" text DEFAULT 'logo'::text NOT NULL
);

ALTER TABLE public."marcadores" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."marcadores" FROM PUBLIC;

CREATE TABLE public."noticias" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "slug" text NOT NULL,
  "publicado_em" timestamp with time zone,
  "imagem_path" text,
  "status" status_publicacao DEFAULT 'rascunho'::status_publicacao NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."noticias" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."noticias" FROM PUBLIC;

CREATE TABLE public."noticias_traducoes" (
  "noticia_id" uuid NOT NULL,
  "idioma" idioma NOT NULL,
  "titulo" text NOT NULL,
  "resumo" text,
  "conteudo" text,
  "revisado" boolean DEFAULT false NOT NULL
);

ALTER TABLE public."noticias_traducoes" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."noticias_traducoes" FROM PUBLIC;

CREATE TABLE public."perfis" (
  "id" uuid NOT NULL,
  "nome" text NOT NULL,
  "papel" text NOT NULL,
  "ativo" boolean DEFAULT true NOT NULL,
  "criado_em" timestamp with time zone DEFAULT now() NOT NULL,
  "atualizado_em" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public."perfis" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."perfis" FROM PUBLIC;

CREATE TABLE public."permissoes_editor" (
  "perfil_id" uuid NOT NULL,
  "modulo" text NOT NULL
);

ALTER TABLE public."permissoes_editor" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."permissoes_editor" FROM PUBLIC;

CREATE TABLE public."secoes_inicio" (
  "chave" text NOT NULL,
  "ordem" integer DEFAULT 0 NOT NULL,
  "visivel" boolean DEFAULT true NOT NULL
);

ALTER TABLE public."secoes_inicio" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public."secoes_inicio" FROM PUBLIC;

ALTER TABLE public."banners" ADD CONSTRAINT "banners_pkey" PRIMARY KEY (id);

ALTER TABLE public."banners_traducoes" ADD CONSTRAINT "banners_traducoes_banner_id_fkey" FOREIGN KEY (banner_id) REFERENCES banners(id) ON DELETE CASCADE;

ALTER TABLE public."banners_traducoes" ADD CONSTRAINT "banners_traducoes_pkey" PRIMARY KEY (banner_id, idioma);

ALTER TABLE public."categorias" ADD CONSTRAINT "categorias_pkey" PRIMARY KEY (id);

ALTER TABLE public."categorias" ADD CONSTRAINT "categorias_slug_check" CHECK ((slug ~ '^[a-z0-9-]+$'::text));

ALTER TABLE public."categorias" ADD CONSTRAINT "categorias_slug_key" UNIQUE (slug);

ALTER TABLE public."categorias_traducoes" ADD CONSTRAINT "categorias_traducoes_categoria_id_fkey" FOREIGN KEY (categoria_id) REFERENCES categorias(id) ON DELETE CASCADE;

ALTER TABLE public."categorias_traducoes" ADD CONSTRAINT "categorias_traducoes_pkey" PRIMARY KEY (categoria_id, idioma);

ALTER TABLE public."configuracoes" ADD CONSTRAINT "configuracoes_pkey" PRIMARY KEY (chave);

ALTER TABLE public."eventos" ADD CONSTRAINT "eventos_check" CHECK (((fim IS NULL) OR (fim >= inicio)));

ALTER TABLE public."eventos" ADD CONSTRAINT "eventos_local_id_fkey" FOREIGN KEY (local_id) REFERENCES locais(id) ON DELETE SET NULL;

ALTER TABLE public."eventos" ADD CONSTRAINT "eventos_pkey" PRIMARY KEY (id);

ALTER TABLE public."eventos" ADD CONSTRAINT "eventos_slug_check" CHECK ((slug ~ '^[a-z0-9-]+$'::text));

ALTER TABLE public."eventos" ADD CONSTRAINT "eventos_slug_key" UNIQUE (slug);

ALTER TABLE public."eventos_traducoes" ADD CONSTRAINT "eventos_traducoes_evento_id_fkey" FOREIGN KEY (evento_id) REFERENCES eventos(id) ON DELETE CASCADE;

ALTER TABLE public."eventos_traducoes" ADD CONSTRAINT "eventos_traducoes_pkey" PRIMARY KEY (evento_id, idioma);

ALTER TABLE public."fotos" ADD CONSTRAINT "fotos_local_id_fkey" FOREIGN KEY (local_id) REFERENCES locais(id) ON DELETE CASCADE;

ALTER TABLE public."fotos" ADD CONSTRAINT "fotos_pkey" PRIMARY KEY (id);

ALTER TABLE public."historico" ADD CONSTRAINT "historico_acao_check" CHECK ((acao = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text])));

ALTER TABLE public."historico" ADD CONSTRAINT "historico_pkey" PRIMARY KEY (id);

ALTER TABLE public."locais" ADD CONSTRAINT "locais_categoria_id_fkey" FOREIGN KEY (categoria_id) REFERENCES categorias(id) ON DELETE SET NULL;

ALTER TABLE public."locais" ADD CONSTRAINT "locais_destaque_periodo_valido" CHECK (((destaque_inicio IS NULL) OR (destaque_fim IS NULL) OR (destaque_fim >= destaque_inicio)));

ALTER TABLE public."locais" ADD CONSTRAINT "locais_latitude_check" CHECK (((latitude >= ('-90'::integer)::numeric) AND (latitude <= (90)::numeric)));

ALTER TABLE public."locais" ADD CONSTRAINT "locais_longitude_check" CHECK (((longitude >= ('-180'::integer)::numeric) AND (longitude <= (180)::numeric)));

ALTER TABLE public."locais" ADD CONSTRAINT "locais_pkey" PRIMARY KEY (id);

ALTER TABLE public."locais" ADD CONSTRAINT "locais_slug_check" CHECK ((slug ~ '^[a-z0-9-]+$'::text));

ALTER TABLE public."locais" ADD CONSTRAINT "locais_slug_key" UNIQUE (slug);

ALTER TABLE public."locais" ADD CONSTRAINT "locais_whatsapp_check" CHECK (((whatsapp IS NULL) OR (whatsapp ~ '^[0-9]{10,15}$'::text)));

ALTER TABLE public."locais_traducoes" ADD CONSTRAINT "locais_traducoes_local_id_fkey" FOREIGN KEY (local_id) REFERENCES locais(id) ON DELETE CASCADE;

ALTER TABLE public."locais_traducoes" ADD CONSTRAINT "locais_traducoes_pkey" PRIMARY KEY (local_id, idioma);

ALTER TABLE public."mapas" ADD CONSTRAINT "mapas_altura_check" CHECK ((altura > 0));

ALTER TABLE public."mapas" ADD CONSTRAINT "mapas_largura_check" CHECK ((largura > 0));

ALTER TABLE public."mapas" ADD CONSTRAINT "mapas_pkey" PRIMARY KEY (id);

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_estilo_check" CHECK ((estilo = ANY (ARRAY['logo'::text, 'area'::text])));

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_local_id_fkey" FOREIGN KEY (local_id) REFERENCES locais(id) ON DELETE CASCADE;

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_mapa_id_fkey" FOREIGN KEY (mapa_id) REFERENCES mapas(id) ON DELETE CASCADE;

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_mapa_id_local_id_key" UNIQUE (mapa_id, local_id);

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_pkey" PRIMARY KEY (id);

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_tamanho_check" CHECK (((tamanho > (0)::numeric) AND (tamanho <= 0.2)));

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_x_check" CHECK (((x >= (0)::numeric) AND (x <= (1)::numeric)));

ALTER TABLE public."marcadores" ADD CONSTRAINT "marcadores_y_check" CHECK (((y >= (0)::numeric) AND (y <= (1)::numeric)));

ALTER TABLE public."noticias" ADD CONSTRAINT "noticias_pkey" PRIMARY KEY (id);

ALTER TABLE public."noticias" ADD CONSTRAINT "noticias_slug_check" CHECK ((slug ~ '^[a-z0-9-]+$'::text));

ALTER TABLE public."noticias" ADD CONSTRAINT "noticias_slug_key" UNIQUE (slug);

ALTER TABLE public."noticias_traducoes" ADD CONSTRAINT "noticias_traducoes_noticia_id_fkey" FOREIGN KEY (noticia_id) REFERENCES noticias(id) ON DELETE CASCADE;

ALTER TABLE public."noticias_traducoes" ADD CONSTRAINT "noticias_traducoes_pkey" PRIMARY KEY (noticia_id, idioma);

ALTER TABLE public."perfis" ADD CONSTRAINT "perfis_papel_check" CHECK ((papel = ANY (ARRAY['admin'::text, 'editor'::text])));

ALTER TABLE public."perfis" ADD CONSTRAINT "perfis_pkey" PRIMARY KEY (id);

ALTER TABLE public."permissoes_editor" ADD CONSTRAINT "permissoes_editor_modulo_check" CHECK ((modulo = ANY (ARRAY['locais'::text, 'mapa'::text, 'categorias'::text, 'eventos'::text, 'noticias'::text, 'inicio'::text, 'midia'::text, 'traducoes'::text, 'configuracoes'::text])));

ALTER TABLE public."permissoes_editor" ADD CONSTRAINT "permissoes_editor_perfil_id_fkey" FOREIGN KEY (perfil_id) REFERENCES perfis(id) ON DELETE CASCADE;

ALTER TABLE public."permissoes_editor" ADD CONSTRAINT "permissoes_editor_pkey" PRIMARY KEY (perfil_id, modulo);

ALTER TABLE public."secoes_inicio" ADD CONSTRAINT "secoes_inicio_pkey" PRIMARY KEY (chave);

CREATE INDEX eventos_local_idx ON public.eventos USING btree (local_id);

CREATE INDEX fotos_local_idx ON public.fotos USING btree (local_id, ordem);

CREATE INDEX historico_tabela_idx ON public.historico USING btree (tabela, criado_em DESC);

CREATE INDEX locais_atualizado_por_idx ON public.locais USING btree (atualizado_por);

CREATE INDEX locais_categoria_idx ON public.locais USING btree (categoria_id);

CREATE INDEX locais_criado_por_idx ON public.locais USING btree (criado_por);

CREATE INDEX locais_status_idx ON public.locais USING btree (status);

CREATE UNIQUE INDEX mapas_um_ativo ON public.mapas USING btree (ativo) WHERE ativo;

CREATE INDEX marcadores_local_idx ON public.marcadores USING btree (local_id);

CREATE FUNCTION public.tocar_atualizado_em() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$ BEGIN NEW.atualizado_em := now(); RETURN NEW; END $$;

REVOKE ALL ON FUNCTION public.tocar_atualizado_em() FROM PUBLIC;

CREATE TRIGGER "categorias_atualizado" BEFORE UPDATE ON public."categorias" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "configuracoes_atualizado" BEFORE UPDATE ON public."configuracoes" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "eventos_atualizado" BEFORE UPDATE ON public."eventos" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "locais_atualizado" BEFORE UPDATE ON public."locais" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "mapas_atualizado" BEFORE UPDATE ON public."mapas" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "marcadores_atualizado" BEFORE UPDATE ON public."marcadores" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "noticias_atualizado" BEFORE UPDATE ON public."noticias" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

CREATE TRIGGER "perfis_atualizado" BEFORE UPDATE ON public."perfis" FOR EACH ROW EXECUTE FUNCTION public.tocar_atualizado_em();

COMMIT;
