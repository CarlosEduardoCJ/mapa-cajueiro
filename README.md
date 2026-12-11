# Mapa Cajueiro

Guia turístico digital de Cajueiro da Praia (Piauí): mapa ilustrado interativo, locais, eventos, notícias e painel `/admin` para a equipe.

## Destaques

- **Mapa ilustrado interativo**, como um mapa online: zoom e arrasto no celular, com os logos dos estabelecimentos sobre a ilustração da cidade. Ao tocar num logo, abre os dados do local, com WhatsApp, Google Maps e Waze.
- **Painel de administração** para a equipe alterar locais, fotos, categorias e posições no mapa sem mexer em código.
- **Pensado para o celular** e para três idiomas (português, inglês e espanhol).
- **Privacidade (LGPD):** sem cookies de rastreamento e sem carregar serviços de terceiros sem o clique da pessoa.

## Tecnologias

React, Vite, Leaflet, Neon (banco e login), Vercel Blob (imagens) e Vercel.

## Como rodar no seu computador

1. Instale o Node.js (versão 20 ou mais nova).
2. Na pasta do projeto, copie `.env.example` para `.env.local` e preencha as variáveis (os endereços públicos já estão no modelo; a chave do Vercel Blob vem com `vercel env pull`). O login não funciona em `localhost` enquanto ele estiver bloqueado no Neon (ver `neon/README.md`).
3. Instale as dependências e rode o site:

```bash
npm install
npm run dev
```

Abra http://localhost:5173 no navegador.

## Como publicar (Vercel)

- O projeto é publicado a partir do GitHub (`main`).
- No projeto da Vercel, em Settings → Environment Variables, ficam `VITE_NEON_AUTH_URL`, `VITE_NEON_DATA_API_URL`, `VITE_BLOB_URL` e `BLOB_READ_WRITE_TOKEN` (esta é secreta e só existe no servidor). Banco e login no Neon, imagens no Vercel Blob: detalhes em `neon/README.md`.
- Sem essas variáveis, o site publicado não consegue ler o banco.

## Acessos (sem senhas aqui)

- **Banco e login:** Neon, projeto `mapa-cajueiro-sao-paulo` (região São Paulo). **Imagens:** Vercel Blob, loja `mapa-cajueiro-imagens` (São Paulo). Contas novas: ver `neon/README.md`.
- **Nunca** coloque a chave `service_role` ou senhas neste repositório.

## Estrutura

- `src/pages/` — telas do site público (`Inicio`, `MapaCidade`, `Contato`) e do painel (`src/pages/admin/`).
- `src/lib/` — conexão com o Neon (`neon.js`), envio de imagens (`imagens.js`), login e troca de senha.
- `api/` — funções da Vercel (servidor): `imagens.js` autoriza envio e remoção de imagens; `login-neon.js` repassa o login do painel para o Neon.
- `neon/migracoes/` — migrações já aplicadas no banco do Neon. Mudanças novas no banco entram como nova migração. (`supabase/migrations/` é o histórico do banco antigo.)
- `docs/referencias/` — logo, protótipo aprovado e imagens de referência.

Regras de trabalho e decisões do projeto estão em `CLAUDE.md`.
