# Auditoria do módulo financeiro (Etapa 5)

Feita pelo Claude em 25/12/2026, na branch `assinaturas-etapa-5`, com **dados fictícios** e só em ambientes locais deste computador. **Nada foi aplicado na produção.** A produção foi lida (sem alterar) só para comparar a estrutura: continua sem nenhuma tabela financeira.

O que **não** foi testado de verdade, porque depende de conta ou aprovação: o Asaas Sandbox (usamos um simulador que segue a documentação), o WhatsApp da Meta (só simulação), e um projeto Supabase hospedado (o projeto de testes segue "restaurando"; usamos o Supabase completo rodando localmente). Auth com código do celular (TOTP), PostgREST, Storage e as Edge Functions foram testados **de verdade** nesse Supabase local.

## 1. Resultado das baterias (25/12/2026)

| Bateria | Onde | Resultado |
|---|---|---|
| Regras da Etapa 1 (`assinaturas.test.sql`) | Postgres 17.12 local | 137/137 |
| Transição e trava da ativação | Postgres 17.12 local | 22/22 |
| Painel (`assinaturas_painel.test.sql`) | Postgres 17.12 local | 43/43 |
| Asaas no banco | Postgres 17.12 local | 55/55 |
| Avisos (WhatsApp em simulação) | Postgres 17.12 local | 31/31 |
| Concorrência (pagamentos e avisos ao mesmo tempo) | Postgres 17.12 local | 6/6 |
| Cada migração financeira desfeita volta exatamente ao passo anterior | Postgres 17.12 local | ok (5 migrações) |
| O que o visitante sem login vê (comparação antes/depois) | Postgres 17.12 local | idêntico (125 linhas) |
| Proteções do script de testes | local | 8/8 |
| Telas do painel com API simulada | navegador | 42/42 |
| Homologação (Auth real com TOTP, API real, advisors) | Supabase completo local | 63/63 |
| Telas com login real + site público em pt, en e es | Supabase completo local + navegador | 15/15 |
| Edge Functions + simulador do Asaas + telas + avisos | Supabase completo local + navegador | 51/51 |
| Cópia e restauração do banco | Supabase completo local | idêntica |

Os arquivos de resultado ficam em `scripts/homologacao/resultados/`.

## 2. Itens da auditoria pedidos no contexto

| Item | Como foi verificado | Situação |
|---|---|---|
| **Segurança das funções** | Consulta no catálogo do banco de homologação | Nenhuma função `SECURITY DEFINER` sem `search_path` fixo. O visitante sem login (`anon`) só executa `local_visivel_publico` e duas funções de gatilho que já existiam. As funções `integ_*` só o servidor (`service_role`) executa |
| **RLS** | Catálogo | Ligado em todas as 32 tabelas do `public`. As tabelas financeiras só têm políticas de leitura, para quem tem `financeiro_ok()` (módulo + código do celular). A caixa de avisos (`notificacoes`) não tem política nenhuma: só se lê pelas funções |
| **UPDATE/DELETE sem WHERE** | Teste S1 varre todas as funções | Nenhum. Esse defeito existia na Etapa 1 e foi corrigido: o Supabase real recusa UPDATE sem WHERE (`pg_safeupdate`) e a ativação e o interruptor de emergência teriam falhado na produção |
| **Comparação de visibilidade** | Antes/depois das migrações, pela API anônima e no navegador em 3 idiomas | O que o visitante vê não muda enquanto a cobrança está desligada. Local oculto pela regra abre "não encontrado" em pt, en e es |
| **Idempotência** | Testes no banco + K6 + A9 + T1 | `PAYMENT_CONFIRMED` e `PAYMENT_RECEIVED` da mesma cobrança contam uma vez; aviso repetido do Asaas não credita de novo; clique duplo cria uma assinatura e um pagamento só |
| **Estornos** | Testes no banco e pelo webhook simulado | Estorno total devolve o vencimento anterior; parcial e contestação viram pendência para uma pessoa, sem mexer no período |
| **Conciliação** | `asaas-rotina` com o simulador | Cobrança paga no Asaas sem aviso recebido é achada e liberada pela consulta; valor ou referência diferente vira pendência, nunca liberação |
| **Dados pessoais** | Catálogo + código | Dados de contato só em `contatos_financeiros`, lidos só com o financeiro + código do celular. O webhook guarda só id, tipo e situação, sem dados pessoais. A caixa de avisos guarda só os 4 últimos dígitos do número. Nenhum dado de cartão passa pelo site |
| **Segredos** | Teste S1 (`git grep`, inclusive arquivos não versionados) | Nenhuma chave no código. Chave do Asaas e token do WhatsApp só nos segredos das Edge Functions |
| **Backup e reversão** | `ensaio-copia.sh` + reversores | Cópia completa restaurada num banco novo: 32 tabelas com o mesmo conteúdo, 78 funções, 47 políticas, 46 gatilhos. Cada migração financeira tem reversor testado |
| **Dinheiro real por engano** | Testes G1–G7 e N5 | Sem configuração, vale o Sandbox. Produção do Asaas exige `ASAAS_PERMITIR_PRODUCAO=sim` e chave com o prefixo certo. WhatsApp real exige `WHATSAPP_PERMITIR_ENVIO=sim` e modelo aprovado |

## 3. Pontos de atenção encontrados (não são falhas de segurança)

1. **`npm ci` falha** porque o `package-lock.json` está desatualizado (`@fontsource/nunito`). Já acontecia na `main`. Usei `npm install --package-lock=false` nos testes. Vale regenerar o lock num PR próprio.
2. **Avisos de desempenho do Supabase** (`multiple_permissive_policies`, 17 no total) em tabelas que já existiam. Nenhum aviso de segurança.
3. **Guarda dos textos dos avisos:** o sistema não apaga avisos antigos. Falta decidir o prazo (ver o rascunho da privacidade).
4. **O simulador não é o Asaas.** Três pontos a confirmar no Sandbox estão em `docs/asaas.md`, seção 6.

## 4. Custos estimados

Preços da página do Asaas consultada em 25/12/2026 (confirmar na conta antes de usar):

- Pix: R$ 1,99 por cobrança (R$ 0,99 nos 3 primeiros meses, na promoção da página).
- Boleto: R$ 1,99 por cobrança (R$ 0,99 na promoção).
- Sem mensalidade.
- Avisos do próprio Asaas (WhatsApp R$ 0,55, e-mail/SMS R$ 0,99): **desligados** no código, então R$ 0.

| Estabelecimentos pagando por mês (1 cobrança cada) | Taxa normal (R$ 1,99) | Na promoção (R$ 0,99) |
|---|---|---|
| 10 | R$ 19,90 | R$ 9,90 |
| 30 | R$ 59,70 | R$ 29,70 |
| 60 | R$ 119,40 | R$ 59,40 |

Por estabelecimento, a taxa é R$ 1,99 por mês no plano mensal; no plano anual, uma cobrança por ano. O preço dos planos ainda não foi definido, por isso não calculei margem.

WhatsApp pela Meta: o preço por mensagem **não foi conferido**. O painel tem o campo `custo_mensagem_centavos` e limites de 50 por dia e 1000 por mês para segurar o gasto.

Supabase e Vercel: hoje no plano grátis. A hospedagem precisa mudar antes de cobrar (seção 5).

## 5. Hospedagem compatível com comércio

Os Termos da Vercel, seção 4, dizem: "You shall only use the Services under a Hobby plan for your personal or non-commercial use." Cobrar assinatura de estabelecimentos é uso comercial, então o plano Hobby não serve depois da ativação.

Opções para decidir (nenhuma foi contratada ou migrada):

| Opção | Custo | Observação |
|---|---|---|
| Vercel Pro | pago (preço a confirmar na página da Vercel) | Não muda nada no código nem no fluxo de publicação |
| Cloudflare Pages, plano grátis | R$ 0 | Limites conferidos na documentação: 500 publicações por mês, 1 por vez, 20.000 arquivos, 25 MiB por arquivo. **Os termos de uso comercial do plano grátis não foram conferidos**: ler antes de decidir. Exige trocar o fluxo de publicação |

## 6. Documentos desta etapa

- `docs/manual-operacao-financeiro.md`: rotina diária, situações comuns, ativação, emergência e cópia.
- `docs/politica-privacidade-financeiro-rascunho.md`: acréscimos à Política de Privacidade (**não publicado**).
- `scripts/homologacao/ensaio-copia.sh`: ensaio de cópia e restauração.

## 7. O que precisa do Eduardo antes da produção

**Contas (cada uma é nova e no nome dele ou da empresa):**
1. Asaas **Sandbox**, para testar a integração de verdade.
2. Um projeto Supabase de testes no ar (o atual segue "restaurando"), para publicar as Edge Functions e receber o webhook.
3. WhatsApp Business Platform da Meta, com número oficial e modelos aprovados (só quando for usar avisos reais).

**Decisões (padrões que o Claude escolheu e estão a confirmar):**
4. Trava da ativação: não ativa se alguém sumiria, a menos que o admin confirme o número.
5. Uma cobrança avulsa por ciclo, em vez da "assinatura" do Asaas.
6. Liberar no primeiro de `CONFIRMED` ou `RECEIVED`, sempre depois de consultar a API.
7. Hospedagem comercial (seção 5), preço dos planos, prazos de guarda e texto da privacidade.
8. ~~Formalização da empresa titular da conta de recebimento.~~ Decidido em 26/12/2026: o titular é o responsável, pessoa física (CPF). Falta: orientação de contador (imposto e nota fiscal) e acordo por escrito com a equipe.

**Aprovações:**
9. Mesclar os PRs na ordem (Etapa 1 → 5) e aplicar as migrações na produção, com cópia antes. A cobrança entra **desligada**: o site público não muda até a ativação.
10. Revisão visual das telas pela Ana Júlia.
