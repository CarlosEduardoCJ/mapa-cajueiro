# Banco, login e imagens (sem Supabase)

Desde dezembro de 2026 o site **não usa mais o Supabase** (decisão do responsável, 10/12/2026):

| O quê | Onde | Região |
|---|---|---|
| Banco de dados (tabelas, regras de segurança, histórico) | **Neon**, projeto `mapa-cajueiro-sao-paulo` (`broad-union-65974320`), branch `main`, banco `neondb` | São Paulo |
| Login da equipe (e-mail e senha) | **Neon Auth** (no mesmo projeto) | São Paulo |
| Imagens (logos, fotos, mapas, banners) | **Vercel Blob**, loja `mapa-cajueiro-imagens` (`store_kAH2ODycqnsYca6d`) | São Paulo (`gru1`) |
| Site | Vercel | — |

Existe também um projeto Neon antigo, `mapa-cajueiro` (`winter-bird-96135334`, nos EUA), de uma tentativa anterior. Ele **não é usado** e pode ser apagado pelo responsável no painel do Neon.

## Como as peças conversam

- O site usa o cliente do Neon "compatível com Supabase" (`@neon/neon-js/supabase`, em `src/lib/neon.js`). Por isso as consultas continuam escritas como antes: `neon.from('locais').select(...)`.
- **Visitante:** o cliente pega sozinho um token anônimo do Neon (`allowAnonymous`). Esse token só lê o que está publicado.
- **Login do painel pelo próprio site:** no `/admin`, o login usa o endereço `/neondb/auth` do próprio site, e a função `api/login-neon.js` repassa ao Neon (só os cabeçalhos e cookies do login). Assim o cookie da sessão é do nosso endereço, porque o Safari bloqueia cookie de outro site. O site público não passa por ali: o visitante pega o token anônimo direto no Neon (`VITE_NEON_AUTH_URL`), sem cookie.
- **Equipe:** entra com e-mail e senha (Neon Auth). O token do login vai junto em cada consulta, e o banco confere o módulo de cada pessoa (`pode()`/`eh_admin()`).
- **Imagens:** o navegador comprime a imagem e manda direto para o Vercel Blob. Antes, a função `api/imagens.js` (servidor da Vercel) pergunta ao banco se a pessoa pode mexer em imagens (`pode_imagens()`). A chave do Blob (`BLOB_READ_WRITE_TOKEN`) só existe no servidor.
- Quem protege os dados é o banco (RLS): `neon/migracoes/`.

## Código no celular

O login do Neon **ainda não tem** o código de 6 números no celular (o Neon diz que vem "em breve"). Até lá a conta fica protegida só pela senha: use senha longa e única. Quando o Neon lançar, mudar `public.codigo_ok()` (`neon/migracoes/20261211000000_login_neon.sql`) e criar a tela de ativação em `/admin/seguranca`.

## Variáveis de ambiente (Vercel → Settings → Environment Variables)

| Variável | Para quê |
|---|---|
| `VITE_NEON_AUTH_URL` | endereço do login do Neon (usado direto só pelo site público, para o token anônimo) |
| `VITE_NEON_DATA_API_URL` | endereço da Data API (o banco) |
| `VITE_BLOB_URL` | endereço público das imagens |
| `BLOB_READ_WRITE_TOKEN` | chave do Vercel Blob. **Secreta, só no servidor.** Criada sozinha pela Vercel |

Os valores públicos estão em `.env.example`.

## Contas do painel

- Cadastro público **desligado** no Neon Auth. Uma conta nova é criada no painel do Neon (projeto → Auth → Users → criar usuário, sem senha).
- Depois, no SQL Editor do Neon, crie o perfil com o id da conta:
  ```sql
  insert into public.perfis (id, nome, papel)
  select id::uuid, 'Nome da pessoa', 'editor' from neon_auth."user" where email = 'EMAIL_DA_PESSOA';
  ```
- A pessoa entra em `/admin/esqueci-senha`, recebe um link no e-mail e cria a senha. Os módulos são liberados em `/admin/usuarios`.
- Os e-mails saem pelo serviço compartilhado do Neon (`auth@mail.myneon.app`). Se começarem a cair no spam, configurar um e-mail próprio no Neon (Auth → Email).

## Endereços autorizados no login

O Neon Auth só aceita voltar para endereços cadastrados (Auth → Configuration → Trusted domains): o site (`https://mapa-cajueiro-nu.vercel.app`) e a prévia da branch `banco-neon`. **Para testar outra prévia com login, cadastre o endereço dela.** `localhost` está bloqueado (para rodar o login no computador, libere em Auth → Configuration enquanto testa e desligue depois).

## Histórico (LGPD)

Apagado depois de 12 meses. No Neon a limpeza roda **sempre que entra um registro novo no histórico** (o banco "dorme" quando ninguém usa, e tarefas agendadas não rodariam dormindo).

## Planos grátis

- **Neon:** 1 GB de banco por projeto, 100 horas de computação por mês, 5 GB de tráfego. O banco não pausa: dorme depois de 5 minutos parado e acorda sozinho (o primeiro acesso demora um pouco mais). Dá para voltar o banco a qualquer momento das últimas 6 horas no painel do Neon.
- **Vercel Blob (Hobby):** limite de armazenamento e de tráfego mensal; ver em Vercel → Storage. As imagens já chegam comprimidas (WebP, até 1600 px).
- Continue fazendo a "Cópia de segurança" mensal em `/admin/backup` (não inclui as imagens nem as contas).

## A mudança, passo a passo

1. ✅ Banco em São Paulo: estrutura, dados copiados e conferidos (18 tabelas idênticas ao Supabase em 10/12/2026), regras de segurança testadas.
2. ✅ Login do Neon ligado (cadastro público desligado) e conta do responsável criada sem senha. Perfil, autoria e histórico passaram para o id novo.
3. ✅ Loja de imagens no Vercel Blob (São Paulo) ligada ao projeto.
4. ✅ Imagens copiadas do Supabase para o Vercel Blob em 10/12/2026 (21 arquivos, nenhuma falha). Se alguma imagem mudar no Supabase antes da troca, rodar de novo em `/admin/copiar-imagens` (só o admin).
4b. ⬜ Na prévia: criar a senha em `/admin/esqueci-senha` e entrar.
5. ⬜ Testar a prévia: site público (PT/EN/ES), mapa, fichas, login, salvar algo, enviar e apagar imagem, histórico.
6. ⬜ Antes de mesclar: copiar para o Neon o que mudou no Supabase desde 10/12.
7. ⬜ Mesclar o PR. Depois: apagar `api/copiar-imagens.js` e a tela `/admin/copiar-imagens`; apagar os segredos `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` do GitHub e as variáveis `VITE_SUPABASE_*` e `COPIA_IMAGENS_CHAVE` da Vercel; pausar e, mais tarde, apagar o projeto do Supabase.

**Voltar atrás antes de apagar o Supabase:** reverter o PR. O que for salvo no Neon depois da troca não volta sozinho para o Supabase.

## Migrações aplicadas (`neon/migracoes/`)

1. `20261210230000_estrutura.sql` — tabelas, iguais às do Supabase.
2. `20261210233000_seguranca.sql` — regras de acesso, histórico, autoria.
3. `20261211000000_login_neon.sql` — login do Neon, regra das imagens, conta admin com id novo.
