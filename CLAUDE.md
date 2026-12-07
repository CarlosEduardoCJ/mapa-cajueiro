# MAPA CAJUEIRO — instruções para o Claude Code

Leia este arquivo inteiro antes de escrever código. Ele resume o contexto do projeto e as decisões já tomadas (atualizado em 04/12/2026).

---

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

O responsável (Eduardo) e a Ana Júlia (front-end) estão **aprendendo**. Eles não têm experiência prévia com programação.

- Explique as decisões em português simples, sem jargão desnecessário.
- Trabalhe em etapas pequenas; ao fim de cada etapa diga **como testar** e **o que deveria aparecer**.
- Teste de verdade antes de dizer que algo funciona (rode o build e abra no navegador).
- Não invente que algo foi implementado.
- Mostre riscos e questione premissas frágeis; não concorde automaticamente.
- Antes de mudar uma decisão deste arquivo, explique benefícios, custos, riscos e retrabalho.
- Faça uma pergunta direta quando faltar informação essencial; não faça muitas de uma vez.
- Comente o código em português nos trechos importantes.

## 3. Decisões tomadas

| Item | Decisão |
|---|---|
| Front-end | **React + Vite**, em **JavaScript** (JSX), com CSS próprio usando variáveis. Sem TypeScript por enquanto, para facilitar o aprendizado |
| Rotas | `react-router-dom` |
| Back-end | **Supabase** (PostgreSQL, Auth, Storage, RLS). **Sem servidor próprio** |
| Hospedagem | **Vercel** (gratuita), publicada a partir do GitHub |
| Código | GitHub da equipe |
| Lovable | **Descartado** (não aproveitava o design e não há plano pago). Não sugerir de volta |
| Emergent | Não faz parte da arquitetura |

Não manter dois back-ends. Tudo passa pelo Supabase.

## 4. Supabase (já criado e configurado)

- Projeto: `mapa-cajueiro` — id `ltptfodjglcidxpsiada` — região São Paulo (`sa-east-1`) — plano gratuito.
- URL e chave pública ficam em `.env.local` (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`). `.env.local` **não** vai para o GitHub.
- **Nunca** use a chave `service_role` (ou secret) no front-end nem a coloque no código.

### O banco já existe — não recrie

Todas as migrações em `supabase/migrations/` **já foram aplicadas** no projeto. Elas estão aqui como registro e documentação. Qualquer mudança nova no banco deve ser uma **nova migração** (novo arquivo com data maior), explicada ao responsável antes de aplicar. Nunca apague tabelas ou dados sem pedir.

### Tabelas (schema `public`)

| Tabela | Para quê |
|---|---|
| `perfis` | Pessoas do `/admin` (id = `auth.users.id`), `papel` = `admin` ou `editor`, `ativo` |
| `permissoes_editor` | Módulos liberados para cada editor: `locais`, `mapa`, `categorias`, `eventos`, `noticias`, `inicio`, `midia`, `traducoes`, `configuracoes` |
| `configuracoes` | Chave/valor (`jsonb`). `publico = true` pode ser lido pelo site. Já tem `whatsapp_suporte = "5586999933162"` |
| `categorias` + `categorias_traducoes` | Categorias com `tipo` (`estabelecimento` / `ponto_turistico`), `ordem`, `ativo`. 15 já cadastradas, só em PT |
| `locais` | **Estabelecimentos e pontos turísticos juntos** (campo `tipo`). Contatos, endereço, `latitude`/`longitude` reais, `status` (`rascunho`/`publicado`/`inativo`), `destaque` + `destaque_inicio`/`destaque_fim` (período do destaque pago), `eh_demonstracao`, `logo_path` |
| `locais_traducoes` | Por idioma: `descricao`, `servicos` (array), `informacoes_uteis`, `revisado` |
| `fotos` | Galeria de cada local (`path`, `ordem`) |
| `mapas` | Imagem do mapa ilustrado (`imagem_path`, `largura`, `altura`). **Só um `ativo` por vez** |
| `marcadores` | Posição **visual** do local no mapa: `x`, `y` entre 0 e 1, `tamanho` (fração da largura), `ativo` |
| `eventos` + `eventos_traducoes` | Agenda |
| `noticias` + `noticias_traducoes` | Notícias |
| `banners` + `banners_traducoes` | Banners da página inicial |
| `secoes_inicio` | Ordem e visibilidade das seções da página inicial |
| `historico` | Preenchido **automaticamente** por gatilhos em todas as tabelas acima (quem, o quê, antes, depois) |

Gatilhos automáticos: `atualizado_em` em todas; `criado_por`/`atualizado_por` em `locais`.

### Segurança (RLS ligada em todas as tabelas)

- Visitante (`anon`) lê **apenas** o que está publicado/ativo (locais publicados, marcadores ativos de locais publicados no mapa ativo, categorias ativas, configurações públicas etc.).
- Logado (`authenticated`) só altera os módulos permitidos, conferido por `public.eh_admin()` e `public.pode('<modulo>')`. Admin pode tudo.
- `historico` só o admin lê; ninguém escreve direto.
- **Código no celular (MFA/TOTP)**: quem ativa em `/admin/seguranca` passa a precisar do código de 6 números depois da senha. A regra está no banco: `eh_admin()` e `pode()` chamam `public.codigo_ok()`, que só libera login `aal2` para contas com código ativo (contas sem código continuam com a senha). Perdeu o celular: remover o fator no painel do Supabase (Authentication → Users → conta → MFA).
- A interface pode esconder botões conforme a permissão (chamando `eh_admin` / `pode` via RPC), mas **a proteção real é o banco**. Nunca confie só na tela.

### Storage

- Bucket **`midia`**, público para leitura. Envio/alteração/remoção só pela equipe logada com permissão.
- Limite de 5 MB por arquivo; apenas `image/jpeg`, `image/png`, `image/webp` (SVG proibido).
- **Comprimir e redimensionar no navegador antes do envio** (`browser-image-compression`, máx. ~1600 px, WebP). O plano gratuito tem só 1 GB. O desenho do mapa **não** passa pelo Storage (ver seção 6).
- Organizar caminhos: `locais/<id>/logo.webp`, `locais/<id>/fotos/<uuid>.webp`, `mapas/<id>.webp`, `banners/<id>.webp`, `eventos/<id>.webp`, `noticias/<id>.webp`.

### Primeiro administrador

A conta do responsável já existe e é admin. O e-mail dela **não** fica escrito aqui (o repositório é público e isso facilitaria golpes). Uma conta nova é criada pelo painel do Supabase (Authentication → Users → convite) — a senha **nunca** passa pelo chat. Depois de aceita, o perfil é criado com (troque `EMAIL_DA_PESSOA`):

```sql
insert into public.perfis (id, nome, papel)
select id, 'Nome da pessoa', 'editor' from auth.users where email = 'EMAIL_DA_PESSOA';
```

O cadastro público de contas está **desligado** no Supabase (Authentication → Sign In / Providers → "Allow new users to sign up" desmarcado). Manter assim.

### Limites do plano gratuito

500 MB de banco, 1 GB de arquivos, projeto **pausa após 1 semana sem uso**, **sem backup automático** (criar rotina de exportação na entrega 5).

## 5. Identidade visual

Referências em `docs/referencias/`:
- `pagina-inicial-aprovada.png` — **topo da página inicial aprovado** (seguir fielmente).
- `colagem-15-telas.png` — referência das ~15 telas.
- `logo.png` / `logo.pdf` — logo oficial "Descubra Cajueiro da Praia".
- `mapa-ilustrado-rascunho.jpg` — primeiro rascunho do mapa (histórico; o mapa atual é o da seção 6).
- `logos-mapa/` — recortes dos logos que aparecem no rascunho (só referência visual).

Protótipo navegável aprovado: https://claude.ai/artifact/1wwyMuGJQM4ZMwPYLrnr3h

Tokens:
- Azul oceano `#1A5FB4` (escuro `#1550A8`, texto `#18324F`), amarelo sol `#F7C21A`, verde WhatsApp `#25A244`, fundo claro `#F4F9FF`, cartões brancos.
- Fontes: **Pacifico** (títulos de seção) e **Nunito** (textos e botões), **hospedadas no próprio site** com `@fontsource` (importadas em `src/main.jsx`). **Não usar Google Fonts**: ele envia o IP do visitante ao Google (LGPD). Fonte nova = novo pacote `@fontsource/...`.
- Cantos arredondados, sombras suaves, ícones circulares para categorias, botões em pílula com altura mínima de 44 px.
- Cabeçalho: logo, links Início / Mapa da cidade / Contato (ativo sublinhado em amarelo), botões redondos PT/EN/ES, botão verde "Suporte" com ícone do WhatsApp.
- Topo da home: foto aérea da cidade ao fundo (`public/imagens/cidade-aerea.webp`, ou a foto do banner ativo), a **logo completa** (`public/imagens/logo-grande.webp`) no lugar do título escrito, frase curta, botões "Explorar o mapa" (amarelo) e "Falar no WhatsApp" (branco com borda verde), e o mapa ilustrado inclinado com moldura branca à direita (`public/imagens/mapa-ilustrado.webp`).
- Ícones em SVG de traço (sem emoji).

## 6. O mapa interativo (funcionalidade principal)

O mapa público e o editor usam **Leaflet** (`react-leaflet`, `L.CRS.Simple`) com o **mapa ilustrado em tiles**:
- Tiles em `public/mapa-tiles/{z}/{x}/{y}.webp` (512 px, zoom 0 a 7) e `public/mapa-tiles/meta.json` (tamanho em unidades, `tileSize`, `maxZoom`, `maxNativeZoom`, `versao`, `focoExtra`). O componente lê tudo do `meta.json` — não fixe esses valores no código.
- O desenho é o **MAPA2** (cidade inteira), gerado em alta resolução (27.627 × 20.914 px). Ele **não** é enviado pelo painel: para mudar o desenho é preciso gerar os tiles de novo. Ao refazer os tiles, **aumente `versao` no `meta.json`** (os tiles ficam 1 ano em cache no navegador, ver `vercel.json`).
- Se o desenho mudar de enquadramento, as posições `x`/`y` dos marcadores precisam ser convertidas (ou reposicionadas no editor).
- Tamanho dos logos no mapa público: com o mapa inteiro na tela são pontos pequenos (18 px) e crescem até 46 px ao aproximar (variável `--zr` no CSS).
- Tela cheia: no computador e no Android usa a tela cheia do navegador (no Android tenta travar na horizontal). **No iPhone não gira** (decisão do responsável): o mapa cobre a tela em pé. Não girar o Leaflet por CSS (quebra arrasto e pinça).
- A tabela `mapas` continua necessária: os marcadores pertencem ao mapa **ativo**, mesmo que a imagem dele não seja mais mostrada.

Dois tipos de coordenada — **não confundir**:
1. `marcadores.x`, `marcadores.y` (0–1): posição no **desenho** (fração da largura e da altura do mapa ilustrado).
2. `locais.latitude`, `locais.longitude`: posição **real**, usada no "Como chegar".

Ao clicar num marcador:
1. O mapa faz **zoom suave** até o ponto (`flyTo` do Leaflet). **Nunca afastar**: se a pessoa já está mais perto, só centraliza.
2. O fundo escurece e desfoca.
3. Abre um **modal central** (no computador não ocupa a tela toda; no celular se adapta).
4. Ao fechar, o mapa volta suavemente ao enquadramento anterior.

Modal: logo, nome, categoria, galeria, descrição, serviços, WhatsApp, telefone, Instagram e site (só se existirem), endereço, botões **Google Maps** (`https://www.google.com/maps/dir/?api=1&destination=LAT,LNG`) e **Waze** (`https://waze.com/ul?ll=LAT,LNG&navigate=yes`), e "Atualizar informações deste local" (WhatsApp oficial com mensagem pré-preenchida com o nome do local).

No `/admin`, o **editor do mapa** permite: clicar no mapa para posicionar um local, arrastar para mover, mudar o tamanho, ativar/desativar e remover marcadores, desfazer/refazer. Com os tiles ativos, o botão de trocar a imagem fica escondido (só aparece se não houver mapa ativo no banco).

O mapa deve funcionar bem no celular (pinça/arrasto ou zoom por botões).

## 7. Páginas e rotas

Públicas, com prefixo de idioma: `/pt`, `/en`, `/es` (ex.: `/pt/mapa`, `/en/mapa`).
- Início, Mapa da cidade, Sobre, Turismo, Pontos turísticos, Hospedagem, Gastronomia, Eventos, Notícias, Contato, **Política de Privacidade** (`/:lang/privacidade`, texto em `src/i18n/privacidade.js`) e páginas de detalhe de locais/eventos/notícias.
- O rodapé **não** tem link para o painel: a equipe entra direto por `/admin/login`.
- Primeira visita: tela de escolha de idioma (3 botões grandes) salva no navegador; seletor também no cabeçalho. A tela de idioma não pode impedir a indexação (links compartilhados abrem direto no idioma da URL).
- Se faltar tradução, mostrar o português com um aviso curto no idioma escolhido.
- SEO: título, descrição e metadados por página.

Administrativas: `/admin` (login), com Dashboard, Locais, Mapa e marcadores, Categorias, Eventos, Notícias, Página inicial e banners, Imagens, Traduções, Usuários e permissões, Histórico, Configurações. Rotas privadas protegidas; menus conforme permissão.

## 8. Regras do conteúdo

- **Não inventar** avaliações, estrelas, estatísticas, endereços, telefones, eventos ou informações comerciais.
- Dados de teste devem ter `eh_demonstracao = true` e aparecer identificados como demonstração.
- Os nomes do mapa de rascunho (Óptica Lu, Mercantil, CL, Mix Utilidades, Consult Farma, Diva, padaria) **não** são estabelecimentos confirmados.
- Suporte **só por WhatsApp** (`+55 86 99993-3162`, `https://wa.me/5586999933162`). **Não criar formulário** de contato/suporte nem mensagens internas. O número vem de `configuracoes`, nunca fixo no código.
- **Destaque pago**: o local só fica em destaque com `destaque = true` e hoje dentro de `destaque_inicio`/`destaque_fim` (regra em `src/lib/destaque.js`, função `destaqueAtivo`). Aparência (selo "Destaque"/"Patrocinado", tamanho do logo no mapa, ordem nas listas) vem de `configuracoes`, chave `destaque`, editada em `/admin/destaques`. Destaque pago **sempre** aparece com selo para o visitante (não esconder que é pago) e nunca ganha estrelas ou avaliação inventada.
- Traduções EN/ES precisam de revisão humana (campo `revisado`); não apresentar tradução automática como oficial.
- Não inventar fatos históricos sobre a cidade na página Sobre: deixar o texto editável pelo painel.

## 8.0 Cabeçalhos de segurança (vercel.json)

- O `vercel.json` manda cabeçalhos de segurança para todas as páginas: **CSP** (lista de onde o navegador pode carregar scripts, imagens e conexões), proibição de abrir o site dentro de outro site (`frame-ancestors 'none'` / `X-Frame-Options`), `nosniff`, `Referrer-Policy` e `Permissions-Policy`.
- A CSP só libera o próprio site e o Supabase (`https://ltptfodjglcidxpsiada.supabase.co`). **Qualquer serviço externo novo** (ex.: captcha Turnstile, outro projeto Supabase, vídeo incorporado) **precisa ser liberado na CSP**, senão o navegador bloqueia. Teste na prévia da Vercel antes de mesclar.
- Não carregar scripts de CDN. A compressão de imagens roda sem web worker justamente para não baixar script do jsdelivr.

## 8.1 LGPD (já implementado — manter)

- Controlador: Carlos Eduardo. Canal do titular: WhatsApp de suporte (vem de `configuracoes`).
- A Política de Privacidade descreve o que o site faz **de verdade**. Se o site passar a coletar algo novo (formulário, estatísticas de visita, cookies de terceiros, mapa ou vídeo de terceiros carregado automaticamente), **atualize a política antes de publicar**.
- Sem cookies de rastreamento nem analytics; por isso não há banner de cookies. Só o idioma fica no `localStorage`.
- Nada de terceiros carregado sem clique (Google Fonts, Maps, Instagram, WhatsApp só abrem quando a pessoa clica).
- `historico` é apagado automaticamente após 12 meses (tarefa `limpar-historico-antigo` no `pg_cron`).
- Contato de comerciante só com autorização do dono; foto de pessoa só com autorização.

## 9. Ordem das entregas

Cada entrega precisa funcionar de ponta a ponta antes da próxima.

1. **Base + fluxo completo de um local**
   - Projeto Vite + React, Supabase client, rotas, layout com cabeçalho/rodapé.
   - `/admin` com login (Supabase Auth) e proteção de rota.
   - Cadastro de local: nome, tipo, categoria, descrição, contatos, endereço, lat/lng, logo, 2–3 fotos, status.
   - Editor do mapa: subir a imagem do mapa e posicionar o marcador clicando.
   - Mapa público lendo do banco, com zoom + modal + Google Maps/Waze + WhatsApp.
   - **Teste de aceitação** (só aprovar com dados reais do banco, não estáticos): admin entra → cadastra uma pousada de demonstração com logo e fotos → informa lat/lng → posiciona o marcador → publica → a pousada aparece no site → clicar no marcador aproxima o mapa e abre o modal com os dados corretos → WhatsApp e navegação externa abrem → fechar volta ao enquadramento.
   - Publicar na Vercel.
2. Página inicial igual ao protótipo, com dados do banco; busca e filtros reais; Contato.
3. Três idiomas, URLs por idioma, tela de escolha, fallback para PT.
4. Hospedagem, Gastronomia, Turismo, Pontos turísticos, Eventos, Notícias, Sobre (páginas + cadastros).
5. Usuários e permissões de editor, histórico, banners e seções da home, configurações, rotina de backup, revisão de segurança (`get_advisors`) e desempenho.

## 10. Ainda não definido (não inventar respostas)

Domínio oficial; lista de estabelecimentos participantes e seus dados; posições finais dos locais no mapa; responsáveis pelas traduções (com o 3º GT); editores e permissões; divisão de funções entre as quatro pessoas; política de backup; data de lançamento; perfil oficial do Instagram.

## 11. Manutenção

Quatro pessoas mantêm o projeto após a formatura. Por isso:
- Documentar em `README.md` como rodar, publicar e onde ficam os acessos (sem senhas).
- Mais de um dono no GitHub, no Supabase e na Vercel.
- Nada de credenciais no repositório.

## 12. Comandos

```bash
npm install        # instala as dependências
npm run dev        # roda o site em http://localhost:5173
npm run build      # gera a versão de produção (rode antes de dizer que terminou)
```

Sempre que mudar dependências no `package.json`, rode `npm install` e envie o `package-lock.json` junto. Pendente: o lock ainda não tem `@fontsource/nunito` e `@fontsource/pacifico` (o Vercel instala sozinho, mas `npm ci` falha).
