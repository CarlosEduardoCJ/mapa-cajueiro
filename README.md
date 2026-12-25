# Mapa Cajueiro

Guia turístico digital de Cajueiro da Praia (Piauí): mapa ilustrado interativo, locais, eventos, notícias e painel `/admin` para a equipe.

## Destaques

- **Mapa ilustrado interativo**, como um mapa online: zoom e arrasto no celular, com os logos dos estabelecimentos sobre a ilustração da cidade. Ao tocar num logo, abre os dados do local, com WhatsApp, Google Maps e Waze.
- **Painel de administração** para a equipe alterar locais, fotos, categorias e posições no mapa sem mexer em código.
- **Pensado para o celular** e para três idiomas (português, inglês e espanhol).
- **Privacidade (LGPD):** sem cookies de rastreamento e sem carregar serviços de terceiros sem o clique da pessoa.

## Tecnologias

React, Vite, Leaflet, Supabase (banco, login e arquivos) e Vercel.

## Como rodar no seu computador

1. Instale o Node.js (versão 20 ou mais nova).
2. Na pasta do projeto, copie `.env.example` para `.env.local` e preencha as duas variáveis (os valores estão no painel do Supabase, em Project Settings → API).
3. Instale as dependências e rode o site:

```bash
npm install
npm run dev
```

Abra http://localhost:5173 no navegador.

## Como publicar (Vercel)

- O projeto é publicado a partir do GitHub (`main`).
- No projeto da Vercel, em Settings → Environment Variables, cadastre `VITE_SUPABASE_URL` e `VITE_SUPABASE_PUBLISHABLE_KEY` com os mesmos valores do `.env.local`.
- Sem essas variáveis, o site publicado não consegue ler o banco.

## Acessos (sem senhas aqui)

- **Banco e login:** Supabase, projeto `mapa-cajueiro` (região São Paulo). Novos administradores são convidados pelo painel do Supabase (Authentication → Users).
- **Nunca** coloque a chave `service_role` ou senhas neste repositório.

## Testes do banco (local, sem Docker)

Os testes rodam num Postgres 17 no seu computador, **nunca** no banco de produção, e usam só dados fictícios.

```bash
# 1. Postgres 17.12 (mesma versão da produção), numa pasta FORA do projeto
mkdir ~/pg17 && cd ~/pg17 && npm init -y && npm install @embedded-postgres/linux-x64@17.12.0-beta.19
N=~/pg17/node_modules/@embedded-postgres/linux-x64/native
$N/bin/initdb -D ~/pg17/dados -U postgres --auth=trust -E UTF8
$N/bin/pg_ctl -D ~/pg17/dados -o "-p 54329" -l ~/pg17/log.txt start

# 2. Na pasta do projeto
PGSHARE=$N/share/postgresql bash scripts/testar-banco-local.sh
bash scripts/testar-protecoes-do-script.sh   # confere que o script recusa conexões que não são locais
```

(No Windows ou no Mac, use o pacote `@embedded-postgres` do seu sistema, ou um Postgres 17 instalado. O script só precisa do `psql` e de um Postgres 17 em `localhost:54329`.)

O script monta o banco do zero com as migrações, confere que a migração nova não muda nada para o visitante enquanto a cobrança está desligada, roda os testes (inclusive de concorrência) e testa a reversão. Ele **apaga e recria** o banco `mapa_teste`, por isso só aceita conexão deste computador (recusa `PGSERVICE` e `PGHOST`/`PGHOSTADDR` remotos, e servidores com cara de Supabase) e só apaga um `mapa_teste` que ele mesmo criou e marcou.

### Testes das telas do Financeiro

```bash
cd scripts/teste-telas && npm install && cd ../..      # uma vez
PGSHARE=$N/share/postgresql bash scripts/teste-telas/testar-telas.sh
```

Abre o painel num Chrome automático contra um **simulador da API** que usa o banco local (nunca o Supabase de produção), confere telas e banco e salva capturas em `scripts/teste-telas/capturas/`.

O banco local não tem a API, o login real nem o Storage do Supabase. Por isso existe também a homologação num **Supabase completo e isolado**, no próprio computador (Docker + Supabase CLI, grátis):

```bash
bash scripts/homologacao/montar-supabase-local.sh
node scripts/homologacao/homologar.mjs
node scripts/homologacao/telas-homologacao.mjs   # depois de: cd scripts/homologacao && npm install
```

Detalhes em `docs/assinaturas.md`, seção 15.

## Estrutura

- `src/pages/` — telas do site público (`Inicio`, `MapaCidade`, `Contato`) e do painel (`src/pages/admin/`).
- `src/lib/` — conexão com o Supabase, upload de imagens, login.
- `supabase/migrations/` — registro das migrações. Mudanças novas no banco entram como nova migração.
- `supabase/reverter/` — scripts para desfazer migrações (nunca rodam sozinhos).
- `supabase/tests/` — testes do banco (`local/` tem a imitação do Supabase e os dados fictícios).
- `scripts/testar-banco-local.sh` — roda todos os testes do banco num Postgres local.
- `scripts/testar-protecoes-do-script.sh` — confere as proteções do script acima.
- `scripts/teste-telas/` — testes das telas (simulador da API + Chrome automático).
- `src/pages/admin/financeiro/` — telas do módulo Financeiro.
- `docs/assinaturas.md` — sistema de assinaturas dos estabelecimentos.
- `docs/asaas.md` e `docs/avisos.md` — integração com o Asaas e avisos por WhatsApp (em simulação).
- `docs/auditoria-financeiro.md` — auditoria, custos, hospedagem e o que depende de aprovação; `docs/manual-operacao-financeiro.md` — rotina da equipe.
- `docs/referencias/` — logo, protótipo aprovado e imagens de referência.

Regras de trabalho e decisões do projeto estão em `CLAUDE.md`.
