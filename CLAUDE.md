# MAPA CAJUEIRO — instruções para o Claude Code

Leia este arquivo inteiro antes de escrever código. Ele resume o contexto do projeto e as decisões já tomadas (atualizado em 07/12/2026; seção 8.2 e hospedagem atualizadas em 19/12/2026; titular dos recebimentos em 26/12/2026). O documento antigo "contexto geral" (que falava em Lovable/Emergent) está **desatualizado**: vale este arquivo.

---

## 0. Situação atual

- O site está **pronto e no ar**: https://mapa-cajueiro-nu.vercel.app (`/pt`, `/en`, `/es`). O responsável considerou o projeto finalizado em 07/12/2026; daqui para frente são **atualizações**.
- Repositório: https://github.com/CarlosEduardoCJ/mapa-cajueiro (**público**, para portfólio). A `main` é protegida: toda mudança entra por **pull request** (sem aprovação obrigatória).
- Fluxo de trabalho: criar branch → commit → PR → a Vercel gera uma **prévia** (`mapa-cajueiro-git-<branch>-eduardo-db95.vercel.app`, exige login da Vercel) → o responsável testa e mescla → a Vercel publica a `main` sozinha.
- GitHub, Supabase e Vercel são contas do responsável. O projeto foi feito numa conta do Claude que **não é dele**; ele vai continuar na conta própria.

## 1. O que é o projeto

Guia turístico digital de **Cajueiro da Praia (Piauí, Brasil)** para turistas e moradores. Não é um site institucional simples.

O coração do produto:
- **Mapa turístico ilustrado e interativo**: logos de estabelecimentos e pontos turísticos sobre uma ilustração da cidade.
- Hospedagem, gastronomia, pontos turísticos, eventos, notícias, busca e filtros.
- **Três idiomas**: português, inglês e espanhol.
- **Painel administrativo (`/admin`)** onde a equipe altera praticamente tudo sem mexer em código.
- **Celular é o dispositivo principal**: carregamento rápido, botões grandes, textos legíveis.

O site público não exige login. Comerciantes **não** têm conta: eles pedem alterações pelo WhatsApp e a equipe faz pelo painel.

## 2. Como trabalhar com o responsável

O responsável (Eduardo / Carlos Eduardo) e a Ana Júlia (front-end) estão **aprendendo**. Eles não têm experiência prévia com programação. A Ana Júlia é consultada antes de mudanças visuais no site.

- Explique as decisões em português simples, sem jargão desnecessário.
- Trabalhe em etapas pequenas; ao fim de cada etapa diga **como testar** e **o que deveria aparecer**.
- Teste de verdade antes de dizer que algo funciona (build/prévia da Vercel e abrir no navegador).
- Não invente que algo foi implementado.
- Mostre riscos e questione premissas frágeis; não concorde automaticamente.
- Antes de mudar uma decisão deste arquivo, explique benefícios, custos, riscos e retrabalho.
- Faça uma pergunta direta quando faltar informação essencial; não faça muitas de uma vez.
- Comente o código em português nos trechos importantes.
- Quando ele disser "só altere X", não mexa em mais nada.

## 3. Decisões tomadas

| Item | Decisão |
|---|---|
| Front-end | **React 19 + Vite 8**, em **JavaScript** (JSX), com CSS próprio usando variáveis (`src/styles/global.css`). Sem TypeScript |
| Rotas | `react-router-dom` 7 |
| Mapa | **Leaflet** + `react-leaflet` com tiles próprios |
| Back-end | **Supabase** (PostgreSQL, Auth, Storage, RLS). **Sem servidor próprio** |
| Hospedagem | **Vercel** (gratuita), publicada a partir do GitHub. O plano Hobby tem restrições de uso comercial: antes de ligar as assinaturas, avaliar Cloudflare Pages ou outra hospedagem que permita uso comercial (sem migrar antes da decisão) |
| Código | GitHub `CarlosEduardoCJ/mapa-cajueiro` |
| Lovable | **Descartado** (não aproveitava o design e não há plano pago). Não sugerir de volta |
| Emergent | Não faz parte da arquitetura |

Não manter dois back-ends. Tudo passa pelo Supabase.

## 4. Supabase (já criado e configurado)

- Projeto: `mapa-cajueiro` — id `ltptfodjglcidxpsiada` — região São Paulo (`sa-east-1`) — plano gratuito. O responsável tem uma **segunda conta própria como dona** da organização no Supabase.
- URL e chave pública ficam em `.env.local` (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`) e nas variáveis de ambiente da Vercel. `.env.local` **não** vai para o GitHub. A chave publishable é pública por natureza (vai para o navegador); quem protege os dados é o RLS.
- **Nunca** use a chave `service_role` (ou secret) no front-end, no código, em segredo do GitHub ou no chat.

### O banco já existe — não recrie

Todas as migrações em `supabase/migrations/` até `20261207180000_codigo_no_celular.sql` **já foram aplicadas** no projeto. Elas estão aqui como registro. **Exceção:** `20261219120000_assinaturas_base.sql` (assinaturas, seção 8.2) **NÃO foi aplicada na produção**: só entra com aprovação do responsável, na etapa combinada. Qualquer mudança nova no banco deve ser uma **nova migração** (novo arquivo com data maior), explicada ao responsável antes de aplicar. Nunca apague tabelas ou dados sem pedir.

### Tabelas (schema `public`)

| Tabela | Para quê |
|---|---|
| `perfis` | Pessoas do `/admin` (id = `auth.users.id`), `papel` = `admin` ou `editor`, `ativo` |
| `permissoes_editor` | Módulos liberados para cada editor: `locais`, `mapa`, `categorias`, `eventos`, `noticias`, `inicio`, `midia`, `traducoes`, `configuracoes` |
| `configuracoes` | Chave/valor (`jsonb`). `publico = true` pode ser lido pelo site. Chaves: `whatsapp_suporte` (`"5586999933162"`), `destaque`, `sobre` |
| `categorias` + `categorias_traducoes` | 15 categorias com `tipo` (`estabelecimento` / `ponto_turistico`), `ordem`, `ativo`: pousadas, hoteis, restaurantes, bares, padarias, cafes, mercantis, lojas, farmacias, servicos, outros (estabelecimentos) e praias, natureza, cultura, passeios (pontos turísticos) |
| `locais` | **Estabelecimentos e pontos turísticos juntos** (campo `tipo`). Contatos (`whatsapp`, `telefone`, `instagram`, `site`, `cardapio_url`), `endereco`, `latitude`/`longitude` reais, `horario_funcionamento`, `status` (`rascunho`/`publicado`/`inativo`), `destaque` + `destaque_inicio`/`destaque_fim`, `eh_demonstracao`, `logo_path`, `criado_por`/`atualizado_por` |
| `locais_traducoes` | Por idioma: `descricao`, `servicos` (array), `informacoes_uteis`, `revisado` |
| `fotos` | Galeria de cada local (`path`, `legenda`, `ordem`) |
| `mapas` | Registro do mapa (`imagem_path`, `largura`, `altura`). **Só um `ativo` por vez**. Continua necessário: os marcadores pertencem ao mapa ativo |
| `marcadores` | Posição **visual** do local no mapa: `x`, `y` entre 0 e 1, `tamanho` (fração da largura), `ativo`, `estilo` (logo ou área invisível) |
| `eventos` + `eventos_traducoes` | Agenda |
| `noticias` + `noticias_traducoes` | Notícias |
| `banners` + `banners_traducoes` | Banners da página inicial |
| `secoes_inicio` | Ordem e visibilidade das seções da página inicial |
| `historico` | Preenchido **automaticamente** por gatilhos em todas as tabelas acima (quem, o quê, antes, depois) |

Gatilhos automáticos: `atualizado_em` em todas; `criado_por`/`atualizado_por` em `locais`; `registrar_historico` em todas.

Conteúdo em 07/12/2026: 18 locais publicados (14 estabelecimentos, 4 pontos turísticos), nenhum de demonstração; traduções EN/ES existem mas **nenhuma revisada** (`revisado = false`).

### Segurança (RLS ligada em todas as tabelas)

- Visitante (`anon`) lê **apenas** o que está publicado/ativo (locais publicados, marcadores ativos de locais publicados no mapa ativo, categorias ativas, configurações públicas etc.).
- Logado (`authenticated`) só altera os módulos permitidos, conferido por `public.eh_admin()` e `public.pode('<modulo>')`. Admin pode tudo.
- `historico` só o admin lê; ninguém escreve direto.
- **Código no celular (MFA/TOTP)**: quem ativa em `/admin/seguranca` passa a precisar do código de 6 números (Google Authenticator / Microsoft Authenticator) depois da senha. A regra está no banco: `eh_admin()` e `pode()` chamam `public.codigo_ok()`, que só libera login `aal2` para contas com código ativo (contas sem código continuam só com a senha). **A conta admin do responsável já usa o código.** Perdeu o celular: remover o fator no painel do Supabase (Authentication → Users → conta → MFA).
- Cadastro público de contas **desligado** no Supabase ("Allow new users to sign up" desmarcado). Manter assim. Hoje só existe uma conta no Auth (a do responsável, admin).
- A interface esconde botões conforme a permissão, mas **a proteção real é o banco**. Nunca confie só na tela.
- "Leaked password protection" do Supabase só existe no plano pago (o aviso do `get_advisors` continua; é esperado). Os avisos de `eh_admin`/`pode` executáveis por `authenticated` também são esperados (a tela usa via RPC).
- Decisão do responsável: **não** aplicar o "reforço de permissões" (revogar grants de escrita do `anon`) — o RLS já bloqueia. Rascunho existiu, não foi aplicado.

### Storage

- Bucket **`midia`**, público para leitura (visitante não lista arquivos). Envio/alteração/remoção só pela equipe logada com permissão.
- Limite de 5 MB por arquivo; apenas `image/jpeg`, `image/png`, `image/webp` (SVG proibido).
- **Comprimir e redimensionar no navegador antes do envio** (`browser-image-compression`, máx. ~1600 px, WebP, `useWebWorker: false` — ver seção 8.0). O plano gratuito tem só 1 GB.
- Caminhos: `locais/<id>/logo.webp`, `locais/<id>/fotos/<uuid>.webp`, `mapas/<id>.webp`, `banners/<id>.webp`, `eventos/<id>.webp`, `noticias/<id>.webp`.

### Contas do painel

A conta do responsável já existe e é admin. O e-mail dela **não** fica escrito aqui (o repositório é público e isso facilitaria golpes). Uma conta nova é criada pelo painel do Supabase (Authentication → Users → convite) — a senha **nunca** passa pelo chat. Depois de aceita, o perfil é criado com (troque `EMAIL_DA_PESSOA`):

```sql
insert into public.perfis (id, nome, papel)
select id, 'Nome da pessoa', 'editor' from auth.users where email = 'EMAIL_DA_PESSOA';
```

Os módulos do editor são liberados em `/admin/usuarios` (Pessoas e acessos).

### Limites do plano gratuito

500 MB de banco, 1 GB de arquivos, projeto **pausa após 1 semana sem uso**, **sem backup automático**.
- Contra a pausa: o GitHub Actions `.github/workflows/manter-supabase-acordado.yml` lê uma configuração pública a cada 3 dias (segredos `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` no repositório; `permissions: {}`). O GitHub desliga robôs agendados após 60 dias sem atividade no repositório — se acontecer, reativar na aba Actions.
- Backup: tela `/admin/backup` ("Cópia de segurança", só admin) baixa um `.json` com todas as tabelas de conteúdo. Fazer cerca de 1 vez por mês e antes de mudanças grandes. **Não inclui as imagens** do Storage nem as contas de login.

## 5. Identidade visual

Referências em `docs/referencias/`:
- `pagina-inicial-aprovada.png` — **topo da página inicial aprovado** (seguir fielmente).
- `colagem-15-telas.png` — referência das ~15 telas.
- `logo.png` / `logo.pdf` — logo oficial "Descubra Cajueiro da Praia".
- `mapa-ilustrado-rascunho.jpg` — primeiro rascunho do mapa (histórico).
- `logos-mapa/` — recortes dos logos que aparecem no rascunho (só referência visual).

Protótipo navegável aprovado: https://claude.ai/artifact/1wwyMuGJQM4ZMwPYLrnr3h (fica na conta antiga do Claude; pode deixar de abrir).

Tokens:
- Azul oceano `#1A5FB4` (escuro `#1550A8`, texto `#18324F`), amarelo sol `#F7C21A`, verde WhatsApp `#25A244`, fundo claro `#F4F9FF`, cartões brancos.
- Fontes: **Pacifico** (títulos de seção) e **Nunito** (textos e botões), **hospedadas no próprio site** com `@fontsource` (importadas em `src/main.jsx`). **Não usar Google Fonts**: ele envia o IP do visitante ao Google (LGPD). Fonte nova = novo pacote `@fontsource/...`.
- Cantos arredondados, sombras suaves, ícones circulares para categorias, botões em pílula com altura mínima de 44 px.
- Cabeçalho: logo, links Início / Sobre a cidade / Turismo / Mapa da cidade / Eventos / Notícias / Contato (ativo sublinhado em amarelo), botões redondos PT/EN/ES, botão verde "Suporte" com ícone do WhatsApp.
- Topo da home: foto aérea da cidade ao fundo (`public/imagens/cidade-aerea.webp`, ou a foto do banner ativo), a **logo completa** (`public/imagens/logo-grande.webp`) no lugar do título escrito, frase curta, botões "Explorar o mapa" (amarelo) e "Falar no WhatsApp" (branco com borda verde), e o mapa ilustrado inclinado com moldura branca à direita (`public/imagens/mapa-ilustrado.webp` — ainda é o desenho antigo; trocar só se pedirem).
- Faixa "O que você procura?" logo abaixo do topo com botões redondos de categoria. (Uma ideia de blocos grandes coloridos estilo "Onde comer / Onde dormir" foi discutida e **cancelada**.)
- Ícones em SVG de traço (sem emoji).

## 6. O mapa interativo (funcionalidade principal)

O mapa público e o editor usam **Leaflet** (`react-leaflet`, `L.CRS.Simple`) com o **mapa ilustrado em tiles** (`src/components/MapaLeaflet.jsx`, `src/lib/tiles.js`):
- Tiles em `public/mapa-tiles/{z}/{x}/{y}.webp` (512 px, zoom 0 a 7, 4.222 arquivos) e `public/mapa-tiles/meta.json` (`larguraUnidades` 256, `alturaUnidades` 193.7953, `tileSize`, `maxZoom`, `maxNativeZoom`, `versao`, `focoExtra` 1.53). O componente lê tudo do `meta.json` — não fixe esses valores no código.
- O desenho atual é o **`mapa-cajueiro-completo.pdf` (dez/2026)**, imagem de 27.627 × 20.914 px, **versão 3** dos tiles. Mesmo enquadramento do desenho anterior (MAPA2), por isso os marcadores não mudaram de lugar. Ele **não** é enviado pelo painel: para mudar o desenho é preciso gerar os tiles de novo (extrair a imagem do PDF, cortar em tiles 512 px WebP). Ao refazer os tiles, **aumente `versao` no `meta.json`** (os tiles ficam 1 ano em cache, ver `vercel.json`).
- Se o desenho mudar de enquadramento, as posições `x`/`y` dos marcadores precisam ser convertidas (ou reposicionadas no editor).
- **Tiles ficam no Git (decisão de 10/12/2026, custo aceito).** Hoje: 89 MB de tiles, repositório com cerca de 224 MB no GitHub, 5 versões do desenho no histórico. O Git só guarda de novo os tiles que mudaram (a troca da versão 3 mudou 313 de 4.222); um redesenho completo soma até ~90 MB para sempre no histórico. **Não** mover para o Storage do Supabase: o plano grátis tem só 5 GB + 5 GB (cache) de tráfego por mês somando banco, login e arquivos, e o mapa consumiria isso rápido, podendo restringir o projeto inteiro. A Vercel entrega os tiles pela CDN dela com cache de 1 ano. Rever se o repositório passar de ~700 MB (o GitHub recomenda menos de 1 GB): opções nesse caso são um armazenamento com tráfego grátis (ex.: Cloudflare R2, exigiria liberar na CSP e citar na Política de Privacidade) ou reduzir o zoom máximo. Ao trocar o desenho, evitar refazer tiles que não mudaram e evitar várias versões de teste no histórico (testar fora do Git e fazer um commit só).
- Tamanho dos logos no mapa público: com o mapa inteiro na tela são pontos pequenos (18 px) e crescem até 46 px ao aproximar (variável `--zr` no CSS). Local em destaque pago fica maior (`--esc-destaque`, padrão 1,4×).
- Tela cheia: no computador e no Android usa a tela cheia do navegador (no Android tenta travar na horizontal). **No iPhone não gira** (decisão do responsável): o mapa cobre a tela em pé. Não girar o Leaflet por CSS (quebra arrasto e pinça). Uma tentativa de "mapa deitado" no celular foi revertida.
- Marcadores são criados com DOM (`textContent`), nunca com HTML vindo do banco.

Dois tipos de coordenada — **não confundir**:
1. `marcadores.x`, `marcadores.y` (0–1): posição no **desenho**.
2. `locais.latitude`, `locais.longitude`: posição **real**, usada no "Como chegar".

Ao clicar num marcador:
1. O mapa faz **zoom suave** até o ponto (`flyTo`). **Nunca afastar**: se a pessoa já está mais perto, só centraliza.
2. O fundo escurece e desfoca.
3. Abre um **modal central** (no computador não ocupa a tela toda; no celular se adapta).
4. Ao fechar, o mapa volta suavemente ao enquadramento anterior.

Modal (`src/components/FichaLocal.jsx`): logo, nome, categoria, selo de destaque (se pago e ativo), galeria, descrição, serviços, endereço, horário (traduzido, ver seção 7), Instagram e site (só se existirem), botões WhatsApp (**só aparece se houver número**; sem número não mostra nada), Instagram, **Google Maps** (`https://www.google.com/maps/dir/?api=1&destination=LAT,LNG`) e **Waze** (`https://waze.com/ul?ll=LAT,LNG&navigate=yes`), e "Atualizar informações deste local" (WhatsApp oficial com mensagem pré-preenchida com o nome do local).

Links do modal (`src/lib/utils.js`):
- `linkWhatsApp` / `numeroWhatsApp`: completa o **55** quando o número tem só DDD + 8 ou 9 dígitos e tira zero da frente (muitos cadastros vêm como `86 9xxxx-xxxx`; sem o 55 o wa.me abria número de outro país).
- `linkExterno`: põe `https://` quando falta e só aceita http/https. Instagram usa a mesma checagem; `@perfil` vira `https://instagram.com/perfil`.

No `/admin`, o **editor do mapa** permite: clicar no mapa para posicionar um local, arrastar para mover, mudar o tamanho (de **1%** a 20% da largura), ativar/desativar e remover marcadores, desfazer/refazer. Com os tiles ativos, o botão de trocar a imagem fica escondido.

## 7. Páginas e rotas

Públicas, com prefixo de idioma: `/pt`, `/en`, `/es` (ex.: `/pt/mapa`, `/en/mapa`).
- Início, Mapa da cidade, Sobre, Turismo, Pontos turísticos, Hospedagem, Gastronomia, Eventos, Notícias, Contato, **Política de Privacidade** (`/:lang/privacidade`, texto em `src/i18n/privacidade.js`) e páginas de detalhe de locais/eventos/notícias.
- Textos da interface em `src/i18n/textos.js` (PT/EN/ES).
- O rodapé **não** tem link para o painel: a equipe entra direto por `/admin/login`.
- Primeira visita: tela de escolha de idioma (3 botões grandes) salva no `localStorage`; seletor também no cabeçalho. Links compartilhados abrem direto no idioma da URL.
- Se faltar tradução, mostrar o português com um aviso curto no idioma escolhido.
- **Horário de funcionamento**: cadastrado em português; `src/lib/horario.js` (`traduzirHorario`) traduz para EN/ES com uma lista fixa de palavras (dias, "fechado", "aberto 24 horas", "e", "a", "a partir das", "até as") e mostra horas como `8:00`. Palavras fora da lista ficam em português. Também tira `**` colado no cadastro.
- SEO: título, descrição e metadados por página (`src/lib/seo.js`).
- **Google**: o site está **liberado para indexação** (sem `noindex` no `index.html`). O `/admin` fica fora das buscas (`public/robots.txt` com `Disallow: /admin` e cabeçalho `X-Robots-Tag: noindex, nofollow`). Propriedade verificada no **Google Search Console** (prefixo de URL `https://mapa-cajueiro-nu.vercel.app/`) pelo arquivo `public/google7e4342b4e0cd628d.html` — **não apagar esse arquivo**. Ideia pendente: criar `sitemap.xml`.

Administrativas (`src/pages/admin/`, menu conforme permissão): Início (Dashboard), Locais, Mapa, Destaques, Categorias, Eventos, Notícias, Página inicial, Sobre a cidade, Configurações, Pessoas e acessos (só admin), Histórico (só admin), Cópia de segurança (só admin), **Segurança da conta** (todos), **Financeiro** (módulo `financeiro` + código do celular; em desenvolvimento, seção 8.2). Login em `/admin/login`; quem tem código ativo vê a tela "Código de acesso" (`CodigoLogin.jsx`) depois da senha.

## 8. Regras do conteúdo

- **Não inventar** avaliações, estrelas, estatísticas, endereços, telefones, eventos ou informações comerciais.
- Dados de teste devem ter `eh_demonstracao = true` e aparecer identificados como demonstração.
- Suporte **só por WhatsApp** (`+55 86 99993-3162`, `https://wa.me/5586999933162`). **Não criar formulário** de contato/suporte nem mensagens internas. O número vem de `configuracoes`, nunca fixo no código.
- **Destaque pago**: o local só fica em destaque com `destaque = true` e hoje dentro de `destaque_inicio`/`destaque_fim` (regra em `src/lib/destaque.js`, função `destaqueAtivo`). Aparência (selo "Destaque"/"Patrocinado", tamanho do logo no mapa, ordem nas listas) vem de `configuracoes`, chave `destaque` (hoje: rótulo "patrocinado", selo ligado, logo 1,4×, primeiro nas listas), editada em `/admin/destaques`. Destaque pago **sempre** aparece com selo para o visitante e nunca ganha estrelas ou avaliação inventada. Preço ainda não definido (faixa conversada: R$ 30 a R$ 90/mês, com teste grátis). Hoje nenhum local está em destaque.
- Traduções EN/ES precisam de revisão humana (campo `revisado`); não apresentar tradução automática como oficial.
- Não inventar fatos históricos sobre a cidade na página Sobre: o texto é editável pelo painel.

## 8.0 Cabeçalhos de segurança (vercel.json)

- O `vercel.json` manda cabeçalhos de segurança para todas as páginas: **CSP** (lista de onde o navegador pode carregar scripts, imagens e conexões), proibição de abrir o site dentro de outro site (`frame-ancestors 'none'` / `X-Frame-Options: DENY`), `nosniff`, `Referrer-Policy`, `Permissions-Policy` (câmera, microfone, localização e pagamento desligados; tela cheia liberada) e `Cross-Origin-Opener-Policy`. HSTS a Vercel já manda.
- A CSP só libera o próprio site e o Supabase (`https://ltptfodjglcidxpsiada.supabase.co`). **Qualquer serviço externo novo** (ex.: captcha Turnstile, outro projeto Supabase, vídeo incorporado) **precisa ser liberado na CSP**, senão o navegador bloqueia. Teste na prévia da Vercel antes de mesclar. (Na prévia aparece um erro da barra de comentários `vercel.live`; é esperado e não existe no site de produção.)
- Não carregar scripts de CDN. A compressão de imagens roda sem web worker justamente para não baixar script do jsdelivr.

## 8.1 LGPD (já implementado — manter)

- Controlador: Carlos Eduardo. Canal do titular: WhatsApp de suporte (vem de `configuracoes`).
- A Política de Privacidade descreve o que o site faz **de verdade**. Se o site passar a coletar algo novo (formulário, estatísticas de visita, cookies de terceiros, mapa ou vídeo de terceiros carregado automaticamente), **atualize a política antes de publicar**.
- Sem cookies de rastreamento nem analytics; por isso não há banner de cookies. Só o idioma (e a sessão do login do painel) ficam no `localStorage`.
- Nada de terceiros carregado sem clique (Google Fonts, Maps, Instagram, WhatsApp só abrem quando a pessoa clica).
- `historico` é apagado automaticamente após 12 meses (tarefa `limpar-historico-antigo` no `pg_cron`, todo dia às 6h17 UTC).
- Contato de comerciante só com autorização do dono; foto de pessoa só com autorização.

## 8.2 Assinaturas dos estabelecimentos (em desenvolvimento)

Detalhes em `docs/assinaturas.md`. Resumo para não errar:

- **Etapa 1 (19/12/2026, revisada no mesmo dia):** estrutura no banco + regra de visibilidade + testes, no branch `assinaturas-etapa-1` (PR #29, rascunho). **Não aplicada na produção.** O interruptor geral (`cobranca_config.ativa`) nasce **desligado**, e desligado o site fica exatamente como antes.
- **Etapa 2 (20/12/2026):** módulo Financeiro no `/admin` (`src/pages/admin/financeiro/`, `src/lib/financeiro.js`) e migração `20261220120000_assinaturas_painel.sql` (não aplicada), no branch `assinaturas-etapa-2` (PR em rascunho, dependente do #29). As telas só mostram o que o banco calcula (`fin_situacao_locais`, `fin_cobrancas`, `fin_resumo`) e escrevem só pelas funções autorizadas; criar/cortesia/cobrança/responsável/plano usam as versões `fin_*` com chave de operação (contra clique duplo). O módulo só aparece com `VITE_FINANCEIRO_HABILITADO=sim` (não existe na prévia nem na produção). A ativação comercial não fica no painel. Homologação num Supabase completo e revisão visual da Ana Júlia: **pendentes**.
- **Homologação (25/12/2026):** feita num Supabase completo e isolado no próprio computador (`scripts/homologacao/`, Docker + Supabase CLI, grátis): 63 testes pela API real e 12 telas com login de verdade (senha + código). Achou e corrigiu um defeito: a ativação e o "desligar cobrança" faziam UPDATE sem WHERE, que o Supabase de verdade recusa (`pg_safeupdate`). **Toda função nova precisa de WHERE em UPDATE/DELETE** (teste S1). Migração `20261225120000_assinaturas_transicao.sql` (não aplicada): prévia da ativação (`fin_previa_ativacao`) e trava — a ativação recusa se alguém sumiria, a não ser que o admin confirme o número da prévia.
- **Ordem aprovada das etapas:** painel financeiro → Asaas Sandbox → notificações → auditoria → piloto com um estabelecimento → só depois a ativação comercial definitiva. Cada etapa depende de aprovação.
- **Antes de qualquer publicação:** validação obrigatória num **Supabase completo e isolado** (Auth, API, RLS e Storage, só dados fictícios). O Postgres local não tem API, Auth real nem Storage (limitações em `docs/assinaturas.md`, seção 11).
- **Regra:** o local aparece se está `publicado` E (cobrança desligada OU isento OU assinatura cobrindo hoje). A tolerância é de 3 dias corridos, no fuso `America/Fortaleza`. Assinatura paga só vale com um pagamento confirmado e não estornado. Quem decide é a função `local_visivel_publico()`, nas 4 políticas públicas (locais, traduções, fotos, marcadores).
- **Períodos:** 1º pagamento conta do dia do pagamento (ou do fim da cortesia que estava valendo), nunca da data-limite; renovação mantém o vencimento; reativação após suspensão começa um período novo; pagamento fora de ordem só soma ao vencimento atual.
- **Nada financeiro na tabela `locais`** (o visitante lê ela inteira pela API). Isenção fica em `isencoes_cobranca`.
- **Ativação × emergência:** `ativacao_comercial_inicial()` acontece uma vez só e é a única que dá cortesia; `desligar_cobranca()` / `religar_cobranca()` são o interruptor de emergência e não dão cortesia nova.
- **A cobrança nunca muda o `status` editorial e nunca apaga dados.** Pagar não republica um local desativado pela equipe. Gratuidade é cortesia: pagamento de valor zero é recusado.
- **Escrita financeira só pelas funções** (`registrar_pagamento`, `conceder_cortesia`, `definir_isencao`…). Elas exigem o módulo `financeiro` **e** o código do celular (`aal2`) e gravam em `auditoria_financeira`, que só recebe acréscimos e mascara dados pessoais. A chave de idempotência repetida com outros dados dá erro.
- **Titular dos recebimentos (26/12/2026):** o responsável, **pessoa física (CPF)**, não uma empresa. Antes do 1º pagamento real: falar com um contador (imposto e nota fiscal) e combinar por escrito com a equipe. O sistema não muda: só a chave do Asaas vem dessa conta.
- **Decisões aprovadas:** cortesia de transição de 30 dias a partir da ativação; preços personalizados por local; Babau Tur é comercial; isenção um a um, para pontos turísticos não comerciais e serviços públicos; destaques continuam separados; prazo de guarda dos registros financeiros a definir com contador.
- **Testes:** `bash scripts/testar-banco-local.sh` num Postgres 17 local, com dados fictícios (136 + 43 do painel + 5 de concorrência + reversão), `bash scripts/testar-protecoes-do-script.sh` e `bash scripts/teste-telas/testar-telas.sh` (telas num Chrome automático contra um simulador da API no banco local; 41 testes). O script só aceita conexão deste computador e só apaga um `mapa_teste` que ele mesmo marcou. **Nunca testar no banco de produção.**
- **Asaas (Etapa 3, branch `assinaturas-etapa-3`, 25/12/2026):** Edge Functions `asaas-webhook`, `asaas-acoes`, `asaas-rotina` e migração `20261226120000_assinaturas_asaas.sql` (não aplicada). Testado com um simulador; o Sandbox de verdade depende da conta e da chave do responsável. Detalhes e decisões em `docs/asaas.md`. Sem `ASAAS_AMBIENTE` vale o Sandbox; produção exige `ASAAS_PERMITIR_PRODUCAO=sim`.
- **Avisos por WhatsApp (Etapa 4, branch `assinaturas-etapa-4`, 25/12/2026):** caixa de saída com chave única, simulação por padrão, só para quem autorizou, limites de custo; Edge Function `avisos-rotina`; migração `20261227120000_assinaturas_notificacoes.sql` (não aplicada). O envio real exige `WHATSAPP_PERMITIR_ENVIO=sim` e a conta oficial na Meta. Detalhes em `docs/avisos.md`. Nada de WhatsApp não oficial. Quando vierem, a chave do Asaas fica só nos segredos das Edge Functions do Supabase (é o único código de servidor permitido) e os avisos do Asaas entram por `registrar_evento_integracao()`. Não contar com os 100 Pix grátis do Asaas para cobranças geradas pela API sem confirmar.
- **Auditoria (Etapa 5, branch `assinaturas-etapa-5`, 25/12/2026):** resultado, custos, hospedagem e o que depende de aprovação em `docs/auditoria-financeiro.md`; rotina da equipe em `docs/manual-operacao-financeiro.md`; rascunho de privacidade (não publicado) em `docs/politica-privacidade-financeiro-rascunho.md`; ensaio de cópia em `scripts/homologacao/ensaio-copia.sh`. Os testes de homologação mexem no banco local: rodar `homologar.mjs` de novo antes de `telas-homologacao.mjs` e antes de `homologar-asaas.mjs`.
- **Antes da ativação comercial:** atualizar a Política de Privacidade (dados de quem paga) e decidir a hospedagem comercial (seção 3).

## 9. GitHub

- Proteção da `main`: "Require a pull request before merging" ligado, **sem** aprovação obrigatória (o próprio autor não consegue aprovar o próprio PR).
- Dependabot (alertas e atualizações de segurança), varredura de segredos e bloqueio de push com segredos: **ligados**.
- Segredos do Actions: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` (só a chave pública).
- Ao abrir PR pela linha de comando nesta configuração, usar a API REST (`gh api repos/CarlosEduardoCJ/mapa-cajueiro/pulls ...`).
- Outros repositórios do responsável: `pi-club` (rede social de clubes escolares do Piauí; PR #1 com README e `.env` fora do GitHub ainda aberto — o `.env` só tinha a chave pública) e `python_exercicios`.

## 10. Ainda não definido (não inventar respostas)

Domínio oficial (quando existir: configurar na Vercel, liberar na CSP se mudar algo, cadastrar no Search Console); preço do destaque pago; responsáveis pelas traduções (com o 3º GT) e revisão EN/ES; editores e permissões; divisão de funções entre as quatro pessoas; data de lançamento oficial; perfil oficial do Instagram; mapa físico impresso (A2 dobrável — fica para depois).

## 11. Manutenção

Quatro pessoas mantêm o projeto após a formatura. Por isso:
- Documentar em `README.md` como rodar, publicar e onde ficam os acessos (sem senhas).
- Mais de um dono: hoje só o Supabase tem segunda conta dona. GitHub e Vercel estão só na conta do responsável (a Vercel gratuita não permite outro membro; se precisar, dá para publicar de novo a partir do GitHub em outra conta).
- Nada de credenciais no repositório.

## 12. Comandos

```bash
npm install        # instala as dependências
npm run dev        # roda o site em http://localhost:5173
npm run build      # gera a versão de produção (rode antes de dizer que terminou)
```

Sempre que mudar dependências no `package.json`, rode `npm install` e envie o `package-lock.json` junto. Pendente: o lock ainda não tem `@fontsource/nunito` e `@fontsource/pacifico` (o Vercel instala sozinho, mas `npm ci` falha).
