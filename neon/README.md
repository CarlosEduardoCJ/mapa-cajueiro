# Banco no Neon

Desde dezembro de 2026, as **tabelas** do site (locais, categorias, mapa, eventos, notícias, histórico...) estão sendo levadas do Supabase para o **Neon**.
O **login da equipe** (com o código no celular) e as **imagens** continuam no Supabase.

## Por que login e imagens ficaram no Supabase

- **Login:** o login do Neon (Neon Auth) ainda não tem o código de 6 números no celular. Levar o login agora faria a conta admin perder essa proteção.
- **Imagens:** o armazenamento de arquivos do Neon não existe na região de São Paulo e exigiria um servidor só para enviar imagens.

Quando o Neon tiver o código no celular, dá para rever.

## Onde fica

| O quê | Onde |
|---|---|
| Projeto Neon | `mapa-cajueiro-sao-paulo` (id `broad-union-65974320`), região **São Paulo** (`aws-sa-east-1`), plano grátis |
| Branch / banco | `main` (`br-rapid-union-b6d7gows`) / `neondb` |
| Data API (o endereço que o site usa) | `https://ep-plain-morning-b6r1jn9y.apirest.c-2.sa-east-1.aws.neon.tech/neondb/rest/v1` |
| Estrutura e regras | `neon/migracoes/` (já aplicadas, ficam como registro) |
| Chaves públicas que o Neon aceita | `public/neon-jwks.json` (servido em `/neon-jwks.json`) |

Existe também um projeto Neon antigo, `mapa-cajueiro` (`winter-bird-96135334`, nos EUA), de uma tentativa anterior. Ele **não é usado** pelo site e pode ser apagado pelo responsável no painel do Neon.

## Como funciona o acesso

A Data API do Neon só aceita pedidos com um token assinado (JWT). O Neon confere a assinatura com as chaves de `public/neon-jwks.json`:

1. **Chave do Supabase:** quem está logado manda o token do próprio login do Supabase. O token diz quem é a pessoa (`sub`) e se ela entrou com o código (`aal2`).
2. **Chave do visitante:** quem não está logado manda o **token público de visitante** (`VITE_NEON_TOKEN_VISITANTE`). Ele vale até 2036 e só dá o papel `anonymous`, que **só lê o que está publicado**. É público como a chave publishable do Supabase. A chave secreta usada para assinar foi descartada; para trocar o token, gere uma chave nova, troque a parte pública no `neon-jwks.json` e o token na Vercel.

Quem protege os dados é o banco (RLS), igual ao Supabase: `neon/migracoes/20261210233000_seguranca.sql`.

Diferença importante: **no Neon, toda alteração exige login com o código no celular** (no Supabase, conta sem código podia alterar só com a senha). Hoje só existe a conta do responsável, que já usa o código.

### Cuidado: troca de chaves do Supabase

Se alguém trocar as chaves de assinatura do Supabase (Settings → JWT Keys → rotacionar), o Neon para de aceitar o login da equipe até a chave nova ser copiada para `public/neon-jwks.json` (pegar em `https://ltptfodjglcidxpsiada.supabase.co/auth/v1/.well-known/jwks.json`). O site continua no ar para os visitantes; só o painel não grava. Não rotacione sem planejar.

## Variáveis de ambiente

| Variável | Valor |
|---|---|
| `VITE_NEON_DATA_API_URL` | o endereço da Data API (tabela acima) |
| `VITE_NEON_TOKEN_VISITANTE` | o token público de visitante (está nas variáveis da Vercel) |

Com as duas, as tabelas vêm do Neon. **Sem elas, tudo vem do Supabase** (`src/lib/supabase.js`).

## Passo a passo da troca

1. ✅ Banco criado em São Paulo, estrutura aplicada, dados copiados e conferidos (18 tabelas idênticas ao Supabase em 10/12/2026).
2. ✅ Regras de segurança aplicadas e testadas (visitante, admin com código, admin só com senha, pessoa estranha).
3. ⬜ Mesclar o PR que publica `public/neon-jwks.json` (não muda nada no site).
4. ⬜ Recriar a Data API do Neon apontando para `https://mapa-cajueiro-nu.vercel.app/neon-jwks.json`.
5. ⬜ Colocar as duas variáveis na Vercel só para **Preview** e testar uma prévia: visitante, login com código, salvar algo, histórico.
6. ⬜ Antes da troca: conferir de novo Supabase × Neon e copiar o que mudou no Supabase desde 10/12.
7. ⬜ Colocar as variáveis também em **Production** e publicar de novo.

**Voltar atrás:** apagar as duas variáveis em Production e publicar de novo. Atenção: o que for salvo no Neon depois da troca não volta sozinho para o Supabase.

## Pessoas novas no painel

A conta é criada no Supabase (Authentication → Users → convite), como antes. Depois:

1. No Supabase, pegue o id: `select id from auth.users where email = 'EMAIL_DA_PESSOA';`
2. No **Neon** (SQL Editor do projeto), crie o perfil:
   ```sql
   insert into public.perfis (id, nome, papel) values ('ID_DA_PESSOA', 'Nome da pessoa', 'editor');
   ```
3. Libere os módulos em `/admin/usuarios`.
4. Se a pessoa for **enviar imagens**, crie o mesmo perfil e as permissões também no Supabase (as regras das imagens ficam lá).
5. A pessoa precisa ativar o código no celular em `/admin/seguranca` antes de conseguir alterar dados.

## Histórico (LGPD)

Apagado depois de 12 meses. No Neon, a limpeza roda **sempre que entra um registro novo no histórico** (o banco "dorme" quando ninguém usa, e tarefas agendadas não rodariam dormindo).

## Plano grátis do Neon

1 GB de banco por projeto, 100 horas de computação por mês, 5 GB de tráfego por mês. O banco **não pausa**: quando fica parado, dorme depois de 5 minutos e acorda sozinho no próximo acesso (o primeiro acesso pode demorar um pouco mais). Dá para voltar o banco a qualquer momento das **últimas 6 horas** (restauração do painel do Neon). Continue fazendo a "Cópia de segurança" mensal em `/admin/backup`.
