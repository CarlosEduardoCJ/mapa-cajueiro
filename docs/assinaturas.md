# Assinaturas dos estabelecimentos

> **Situação (20/12/2026):** Etapa 1 (base no banco) no PR #29 e Etapa 2 (painel financeiro) no PR dependente, ambos em rascunho. **Nada aplicado na produção.**
> A cobrança está **desligada** por padrão. Enquanto ela estiver desligada, o site se comporta exatamente como antes.
> **Antes de qualquer publicação** é obrigatória uma validação num Supabase completo e isolado (seção 11). Ela ainda **não foi feita** (seção 14).

Este documento explica o sistema de assinaturas para quem vai manter o projeto. O planejamento completo está no doc "Planejamento: assinaturas dos estabelecimentos".

---

## 1. A ideia em uma frase

O banco decide, **a cada leitura**, se um estabelecimento aparece no site, conferindo a assinatura, a tolerância de 3 dias e a isenção. Nenhum robô liga ou desliga locais, nada é apagado e o pagamento só mexe na data de vencimento.

## 2. Decisões aprovadas (19/12/2026)

| Tema | Decisão |
|---|---|
| Titular dos recebimentos | Empresa própria do Mapa Cajueiro (formalização antes da operação real) |
| Cortesia de transição | 30 dias, a partir da **ativação comercial inicial** (uma vez só) |
| Preço | Personalizado por estabelecimento, pelo painel |
| Babau Tur | Estabelecimento comercial, sujeito à assinatura |
| Isenção | Pontos turísticos não comerciais e serviços públicos podem ser isentos, um a um |
| Gratuidade | Sempre como **cortesia** (com motivo). Pagamento de R$ 0,00 não existe |
| Suspenso | Fica oculto do site público inteiro (listas, busca, mapa, página do local, fotos, traduções) |
| Tolerância | 3 dias corridos depois do vencimento, no fuso `America/Fortaleza` |
| Destaques | Continuam separados das assinaturas |
| Guarda dos registros financeiros | A definir com orientação contábil (a auditoria financeira não é apagada automaticamente) |

## 3. Regra de visibilidade

Função `local_visivel_publico(id)`, usada pelas 4 políticas públicas (`locais`, `locais_traducoes`, `fotos`, `marcadores`):

```
visível = status é 'publicado'                      ← a decisão editorial manda primeiro
          E ( cobrança desligada                     ← interruptor geral
              OU local isento                        ← tabela isencoes_cobranca
              OU existe assinatura que cobre a data de hoje (Fortaleza) )
```

Uma assinatura cobre a data quando:

- **em vigor (não cancelada):** hoje ≤ `vence_em` + 3 dias;
- **cancelada:** hoje ≤ `vence_em` (cancelar não tira o período pago, mas não tem tolerância depois);
- **e**, se for do tipo `paga`, tiver **pelo menos um pagamento confirmado e não estornado**. Criar a assinatura não dá tempo grátis: tempo grátis é só por cortesia.

Exemplo: venceu no dia 10 → fica no ar até o fim do dia 13 (horário de Fortaleza) → some às 00:00 do dia 14.

## 4. Regras de pagamento

Cada pagamento é classificado num destes tipos (coluna `pagamentos.tipo_periodo`):

| Tipo | Quando | Período |
|---|---|---|
| `primeira` | Não há nenhum pagamento válido na assinatura | Começa **no dia do pagamento**. Se havia uma cortesia valendo naquele dia, começa **quando a cortesia acaba** (a cortesia não se perde). Nunca começa na data-limite do 1º vencimento: assim ninguém ganha mais tempo que o contratado |
| `renovacao` | Pago antes do vencimento ou dentro da tolerância | Mantém o vencimento e soma o período (ex.: venc. 10/01, paga 08/01 → novo venc. 10/02) |
| `reativacao` | Pago depois da suspensão (mais de 3 dias após o vencimento) | Período novo e completo a partir do pagamento. Os dias suspensos não são cobrados |
| fora de ordem (`fora_de_ordem = true`) | A data do pagamento é anterior a um pagamento já registrado (ex.: boleto antigo lançado depois) | Conta como renovação: soma um período ao vencimento atual. Nunca recalcula o passado |

| Situação | O que acontece |
|---|---|
| Na criação da assinatura, a "data do 1º vencimento" | É só a **data-limite** para o 1º pagamento. Não dá presença no site e não estica o período |
| O mesmo pagamento chega duas vezes (mesma chave **e** mesmos dados) | Conta uma vez só: devolve o mesmo pagamento |
| A mesma chave chega com **outros dados** (outra assinatura, cobrança, valor, data ou forma) | **Erro.** Nunca devolve o pagamento de outro estabelecimento |
| Gerou uma cobrança | Nada muda: cobrança é pedido, não é pagamento. A cobrança guarda o valor do momento em que foi gerada |
| Pagamento de uma cobrança | É conferido pelo **valor da cobrança**. Um reajuste depois não invalida cobranças antigas |
| Pagamento sem cobrança | É conferido pelo preço atual da assinatura |
| Valor diferente do esperado | Só aceita com motivo (fica na auditoria) |
| Valor zero ou negativo | **Recusado** em pagamento, cobrança, plano e preço de assinatura (também por regra na própria tabela) |
| Cancelamento | Mantém o período pago. Cobranças pendentes viram "cancelada" |
| Estorno do pagamento que define o vencimento atual | O vencimento volta ao do **pagamento válido mais recente que sobrar** (ou ao de antes, se não sobrar nenhum) |
| Estorno de um pagamento antigo (já houve outro depois) | O vencimento não muda sozinho: a assinatura fica com `revisao_pendente = true` para alguém conferir |
| Estornar duas vezes | Não faz nada a mais |
| Mudança de preço | Vale dali para a frente. Pagamentos e cobranças antigos não mudam. Se a assinatura já estiver no Asaas, fica `sincronizar_asaas = true` |
| Local desativado pela equipe (`inativo`/`rascunho`) | Pagar **não** republica |
| Somar meses | Mantém o dia do vencimento: 31/01 + 1 mês = 28/02, depois volta a 31/03 |
| Dois pagamentos ao mesmo tempo | O banco trava a assinatura: um espera o outro e os dois contam certo |

## 5. Ativação comercial × interruptor de emergência

São duas coisas diferentes:

| Função | Quem | O que faz |
|---|---|---|
| `ativacao_comercial_inicial(motivo)` | Só admin, **uma única vez** | Liga a cobrança, registra a data em `cobranca_config.ativacao_comercial_em` e dá a cortesia de transição (30 dias) a todo publicado não isento sem assinatura. Chamar de novo dá erro |
| `desligar_cobranca(motivo)` | Só admin | Interruptor de emergência: todos os publicados voltam ao site na hora. Nada é apagado |
| `religar_cobranca(motivo)` | Só admin | Liga de novo, **sem dar cortesia nova**. Quem estava suspenso continua suspenso |

O banco não aceita `ativa = true` sem `ativacao_comercial_em` preenchida.

## 6. Tabelas novas

| Tabela | Para quê |
|---|---|
| `cobranca_config` | Interruptor (`ativa`, começa `false`), data da ativação comercial, tolerância (3), fuso (`America/Fortaleza`), dias da cortesia de transição (30). Uma linha só |
| `planos` | Planos (nome, valor em centavos > 0, 1/3/6/12 meses) |
| `contatos_financeiros` | Quem paga (nome, CPF/CNPJ, e-mail, WhatsApp, id no Asaas). Dados pessoais |
| `isencoes_cobranca` | Locais isentos e o motivo. Fechada para o visitante e para quem não tem o financeiro |
| `assinaturas` | Situação comercial de cada local: `paga` (valor > 0) ou `cortesia` (valor 0), valor, meses, dia e data de vencimento, cancelamento, revisão, ids do Asaas. Só uma em vigor por local |
| `cobrancas` | Pedidos de pagamento (pendente, paga, vencida, cancelada, estornada), com o valor do momento |
| `pagamentos` | Dinheiro confirmado (valor > 0). Guarda o tipo do período, se veio fora de ordem, início do período, vencimento e dia antes e depois |
| `eventos_integracao` | Avisos recebidos do Asaas (o mesmo evento não entra duas vezes) |
| `auditoria_financeira` | Registro só de acréscimo de toda mudança financeira (quem, papel, ação, antes, depois, motivo). Dados pessoais mascarados |

**A tabela `locais` não ganhou nenhuma coluna.** Como o visitante lê `locais` inteira pela API, nada financeiro fica lá.

Relacionamentos: local 1—N assinaturas · local 1—0..1 isenção · plano 1—N assinaturas · contato 1—N assinaturas · assinatura 1—N cobranças · assinatura 1—N pagamentos · cobrança 1—N pagamentos. Valores sempre em **centavos** (número inteiro).

## 7. Funções (as únicas portas de escrita)

Todas exigem `financeiro_ok()`: o módulo `financeiro` **e** o login com o código do celular (`aal2`).

| Função | O que faz |
|---|---|
| `salvar_plano` | Cria ou edita um plano |
| `salvar_contato_financeiro` | Cria ou edita quem paga |
| `criar_assinatura` | Assinatura paga (preço do plano ou personalizado). Encerra a cortesia em vigor, mas o período dela continua valendo |
| `conceder_cortesia` | Dias grátis, com motivo obrigatório (é a forma de dar gratuidade) |
| `criar_cobranca` | Gera um pedido de pagamento (não renova) |
| `registrar_pagamento` | Pagamento confirmado: renova pelas regras da seção 4 |
| `estornar_pagamento` | Estorno com regra própria |
| `cancelar_assinatura` | Cancela sem tirar o período pago |
| `alterar_vencimento` | Ajuste manual, com motivo (limpa `revisao_pendente`) |
| `alterar_valor_assinatura` | Preço novo daqui para a frente |
| `definir_isencao` | Isenta ou tira a isenção de um local |
| `ativacao_comercial_inicial` / `desligar_cobranca` / `religar_cobranca` | Só admin (seção 5) |
| `registrar_evento_integracao` | Só o servidor (`service_role`), para o futuro webhook do Asaas |

## 8. Segurança

- **Tabelas financeiras com RLS.** O visitante não tem nenhuma permissão nelas. Quem está logado só **lê**, e só com `financeiro_ok()`. Ninguém grava direto pela API, nem o `service_role`.
- **O Supabase libera toda tabela e função nova para `anon` e `authenticated`.** A migração revoga isso uma a uma, e os testes conferem.
- **Isenção numa tabela fechada:** o motivo e a lista de isentos não aparecem na API pública, e só `definir_isencao()` mexe nela (com auditoria). A isenção não sai do `tipo`, então trocar "estabelecimento" por "ponto turístico" não é atalho.
- **Auditoria** à prova de alteração (gatilhos bloqueiam UPDATE, DELETE e TRUNCATE). Ela grava o papel real de quem chamou. CPF, e-mail, nome e WhatsApp ficam mascarados, e o conteúdo dos eventos do Asaas não é copiado.
- **`local_visivel_publico`** é a única função que o visitante executa, e só responde sim ou não.
- Um local com histórico financeiro **não pode ser apagado** (`on delete restrict`), e a suspensão não apaga nada.

## 9. O que o site público precisou mudar

**Nada no código.** As listas, a busca, a página do local, a página de eventos (que mostra o local) e o mapa já pedem ao banco só o que está liberado, e o RLS esconde o suspenso de todas.

**Limites conhecidos:**

- **Imagens:** o bucket `midia` é público. Quem já tiver o endereço exato da logo ou de uma foto de um local suspenso ainda consegue abri-la. Fechar isso exige bucket privado ou links assinados (etapa futura, se valer a pena).
- **Google:** uma página de local suspenso mostra "não encontrado", mas responde 200 (o site é uma SPA). O Google pode demorar a tirá-la das buscas.
- **Equipe logada** vê locais suspensos no site, porque a política "equipe gerencia locais" libera tudo. Teste sempre em janela anônima.
- **Cache:** os dados vêm do Supabase a cada visita (não há cache de dados na Vercel). O efeito é imediato.

## 10. Como testar (banco local, nunca a produção)

Precisa de um Postgres 17 e do `psql`. Sem Docker.

```bash
# Postgres 17.12 (a mesma versão da produção) pelo npm, numa pasta fora do projeto:
npm install @embedded-postgres/linux-x64@17.12.0-beta.19
# iniciar com initdb/pg_ctl dessa pasta na porta 54329 (ver o README)

PGSHARE=<pasta>/native/share/postgresql bash scripts/testar-banco-local.sh
bash scripts/testar-protecoes-do-script.sh    # confere as proteções do script acima
```

O script principal:

1. confere que a conexão é **deste computador** e que o servidor não é um Supabase (seção 10.1);
2. monta um banco vazio com uma imitação mínima do Supabase (`supabase/tests/local/00_imitacao_supabase.sql`), as migrações que já estão em produção e dados **fictícios**;
3. tira um retrato do que o visitante vê, aplica a migração nova e confere que o retrato é **idêntico** (interruptor desligado);
4. roda os **136 testes** de `supabase/tests/assinaturas.test.sql` e os **43** de `supabase/tests/assinaturas_painel.test.sql` (cada arquivo numa transação desfeita no fim). Os casos das correções da revisão de 19/12 têm o prefixo `R1` a `R7`;
5. roda os **5 testes de concorrência** de `supabase/tests/assinaturas_concorrencia.sh` (duas sessões ao mesmo tempo: dois pagamentos, o mesmo pagamento duas vezes, a mesma chave em dois estabelecimentos, dois estornos, a mesma cortesia do painel duas vezes);
6. reverte a Etapa 2 e confere que volta exatamente à Etapa 1; depois reverte a Etapa 1 e confere que a estrutura e os dados públicos voltam a ser os de antes.

A estrutura local foi comparada com a da produção em 19/12/2026 (consulta só de leitura): **716 itens iguais** (colunas, regras, índices, políticas, funções, gatilhos, permissões, RLS e tipos).

**Prova contrária (19/12/2026):** cada correção da revisão foi desfeita, uma por vez, numa cópia separada. Os testes acusaram as 10 versões defeituosas (preço atual na cobrança, ativação repetível, isenção legível, 1º período pela data-limite, valor zero, idempotência fraca, estorno antigo, sem fora de ordem, sem trava, cortesia sem conferir o início).

### 10.1 Proteções do script

O script **apaga e recria** o banco `mapa_teste`. Por isso ele:

- recusa `PGSERVICE` e `PGSERVICEFILE` (podem apontar para outro servidor);
- recusa `PGHOST` (inclusive listas com vírgula) e `PGHOSTADDR` que não sejam `localhost`, `127.0.0.1`, `::1` ou pasta de socket;
- depois de conectar, confere que o servidor respondeu por um endereço local e que **não** tem os papéis internos do Supabase (`supabase_admin` etc.);
- só apaga `mapa_teste` se ele tiver a **marca** que o próprio script põe ao criá-lo (comentário no banco). Um `mapa_teste` sem a marca nunca é apagado;
- usa nome de banco fixo, que não pode ser trocado por variável.

`scripts/testar-protecoes-do-script.sh` confere os 8 casos (hosts remotos, serviço, banco sem marca, servidor com cara de Supabase).

## 11. Limitações do Postgres local e validação obrigatória antes da publicação

O banco local testa as **regras do Postgres** (tabelas, funções, RLS, permissões, gatilhos, travas). Ele **não** tem:

| O que falta no local | Consequência |
|---|---|
| **API do Supabase (PostgREST)** | Não testa as chamadas reais `/rest/v1` e `/rpc`, nem como a API expõe colunas, filtros e erros |
| **Auth real (GoTrue)** | O "login" é imitado com `request.jwt.claims`. Não testa token de verdade, expiração, MFA real (`aal2`) nem o fluxo do código no celular |
| **Storage** | As políticas do bucket `midia` e o acesso às imagens de um suspenso não são testados |
| **Papéis e permissões completos do Supabase** | Só `anon`, `authenticated`, `service_role` e `authenticator` são imitados, com as permissões padrão copiadas da produção. Os papéis internos e gatilhos de evento do Supabase não existem |
| **pg_cron, Realtime, Edge Functions** | O pg_cron é falso (só guarda o agendamento). Realtime e Edge Functions não existem |
| **Rede e carga reais** | Os testes de concorrência usam duas sessões no mesmo computador |

**Regra:** antes de aplicar esta migração na produção (e antes de qualquer publicação das etapas seguintes), é **obrigatória** uma validação num **Supabase completo e isolado**, com Auth, API, RLS e Storage, e só com dados fictícios. Opções a decidir na hora (nenhuma foi criada):

- **Supabase CLI** (`supabase start`) num computador com Docker (por exemplo, o do responsável). Custo zero;
- um **segundo projeto Supabase gratuito**, só para testes (confirmar antes o limite de projetos grátis da organização e apagar os dados ao fim).

O que conferir lá: login com código no celular (`aal2`) bloqueando e liberando o financeiro; as chamadas `/rpc` do painel; o visitante pela API pública (lista, busca, página do local, mapa); a isenção invisível pela API; os avisos do `get_advisors`; o Storage.

## 12. Reverter

- **Desligar a cobrança** (sem mexer no banco): `desligar_cobranca('motivo')`. Todos os publicados voltam na hora, e os dados ficam guardados.
- **Desfazer a Etapa 2:** `supabase/reverter/20261220120000_assinaturas_painel_reverter.sql`. Tira as funções do painel e a tabela de chaves de operação; não apaga dados financeiros. Volta exatamente à estrutura da Etapa 1 (o script de testes confere).
- **Desfazer a Etapa 1:** `supabase/reverter/20261219120000_assinaturas_base_reverter.sql` (depois do da Etapa 2). Apaga as tabelas financeiras (**exporte antes** se houver dados reais) e devolve as políticas ao texto original. Os dois ficam fora de `supabase/migrations/` para nunca rodar sozinhos.

## 13. Ordem aprovada das etapas (cada uma depende de aprovação)

1. ~~**Base no banco**~~ (estrutura, regra de visibilidade, interruptor desligado, testes). PR #29.
2. ~~**Painel financeiro**~~ (telas no `/admin`, seção 14). PR dependente do #29. Falta a homologação num Supabase completo e a revisão visual da Ana Júlia.
3. **Asaas Sandbox** (Edge Functions e webhook, só no ambiente de testes do Asaas).
4. **Notificações** (WhatsApp e avisos de vencimento).
5. **Auditoria** (revisão das regras, da segurança e dos registros, inclusive com orientação contábil).
6. **Piloto com um estabelecimento.**
7. **Ativação comercial definitiva** (`ativacao_comercial_inicial`).

Portões que valem para todas: validação num Supabase completo e isolado antes de qualquer publicação (seção 11); Política de Privacidade atualizada (dados de quem paga) e hospedagem comercial decidida (o plano Hobby da Vercel tem restrições de uso comercial; avaliar Cloudflare Pages ou outra) **antes da ativação comercial**; não contar com os 100 Pix grátis do Asaas para cobranças geradas pela API sem confirmar.

## 14. Etapa 2: painel financeiro (20/12/2026)

Menu **Financeiro → Assinaturas e pagamentos** (`/admin/financeiro`). Só aparece para quem tem o módulo `financeiro`, e só abre com o login feito com o código do celular (`aal2`). Quem barra de verdade é o banco: sem isso, toda função recusa.

| Aba | O que tem |
|---|---|
| Resumo | Recebido no período (só pagamentos confirmados e não estornados), a receber, cobranças vencidas, estornado; contagem por situação; o que vence em 15 dias; o que precisa de atenção (estorno antigo, preço a sincronizar) |
| Assinaturas | Todos os locais com a situação calculada pelo banco e "se a cobrança fosse ligada". Clicar abre a **ficha financeira** do local |
| Ficha do local | Registrar pagamento (com revisão e "o dinheiro já está na conta"), gerar cobrança, nova assinatura (preço personalizado ou plano), cortesia, isenção, responsável, alterar preço, alterar vencimento, cancelar, estornar; histórico de pagamentos, cobranças e assinaturas; auditoria (só admin) |
| Cobranças | Pendentes, vencidas, pagas, canceladas e estornadas; registrar pagamento a partir da cobrança |
| Responsáveis | Cadastro de quem paga; um responsável com vários estabelecimentos |
| Configurações | Parâmetros (só leitura), estado do interruptor, desligar/religar (só admin), **simulação** de quem ficaria oculto numa data, planos |

**Regras ficam no banco.** A tela não calcula vencimento, tolerância, situação nem quem fica oculto: ela mostra o que as funções devolvem.

**Migração `20261220120000_assinaturas_painel`** (não aplicada na produção):

- `local_coberto_em(local, data)`: a parte "coberto?" da regra (isenção ou assinatura válida). `local_visivel_em` passou a usá-la, com o mesmo resultado (os 136 testes da Etapa 1 rodam com ela). A simulação usa a mesma função que o site.
- Leituras: `fin_situacao_locais(data)`, `fin_cobrancas()`, `fin_resumo(inicio, fim)`. Exigem permissão financeira.
- Funções com **chave de operação** (contra clique duplo e reenvio): `fin_criar_assinatura`, `fin_conceder_cortesia`, `fin_criar_cobranca`, `fin_salvar_contato`, `fin_salvar_plano`. A mesma chave com os mesmos dados devolve o mesmo resultado; com outros dados, dá erro. A tabela `operacoes_financeiras` guarda só um resumo (hash) dos dados, nunca CPF ou nome. `registrar_pagamento` já tinha sua própria chave.
- `fin_vincular_contato(assinatura, responsável)`.

**Na tela:**

- cada janela gera uma chave quando abre e a reaproveita se a pessoa tentar de novo;
- o botão trava enquanto o pedido vai;
- "pronto" só aparece depois que o banco confirma;
- se a resposta se perde (internet), a tela diz **"Não confirmado"** e pede para clicar de novo, sem duplicar;
- operações críticas pedem que a pessoa digite CONFIRMAR: estorno, cancelamento, isenção, alterar vencimento. Desligar e religar a cobrança pedem DESLIGAR ou RELIGAR.

**Desligado por padrão:** o módulo só aparece onde a variável de ambiente `VITE_FINANCEIRO_HABILITADO` vale `sim`. Na prévia da Vercel e na produção ela não existe, então as telas não aparecem nem consultam o banco de produção (testes T0a a T0c, com a versão de produção do site). Ligar só depois da homologação, com aprovação.

**Pagamento "de hoje":** vai com o horário do momento (dias anteriores vão como meio-dia em Fortaleza), e esse horário é fixado na 1ª tentativa para que tentar de novo use exatamente os mesmos dados. Um teste rodado de manhã achou o erro: antes, o pagamento de hoje era enviado como meio-dia e o banco o recusava como data futura até as 12h.

**Fora do painel nesta fase:** a ativação comercial inicial (última etapa do plano), Asaas e WhatsApp.

### 14.1 Testes da Etapa 2

| O quê | Onde | Resultado (20/12/2026) |
|---|---|---|
| Regras do banco do painel | `supabase/tests/assinaturas_painel.test.sql` | 43 de 43 |
| Concorrência (K5: a mesma cortesia duas vezes ao mesmo tempo) | `supabase/tests/assinaturas_concorrencia.sh` | 5 de 5 |
| Telas num Chrome automático | `scripts/teste-telas/` | 41 de 41 (3 rodadas seguidas, de manhã e à tarde) |
| Prova contrária | 6 defeitos colocados na migração da Etapa 2 | 6 de 6 acusados |

Os testes de tela rodam contra um **simulador da API** (`scripts/teste-telas/simulador-api.mjs`). Ele executa cada pedido no Postgres local com o papel e o "login" de quem chamou, então usa as permissões e o RLS reais do banco. Eles conferem: acesso, clique duplo, resposta perdida, erro do banco sem falso "pronto", confirmações digitadas, responsável com dois locais, simulação igual ao banco, e **ocultação e reativação vistas pelo visitante** (T30 a T38). Capturas em `scripts/teste-telas/capturas/`, para a revisão visual.

```bash
cd scripts/teste-telas && npm install && cd ../..
PGSHARE=<pasta share do Postgres> bash scripts/teste-telas/testar-telas.sh
```

### 14.2 Limitações e pendências

- **Homologação num Supabase completo ainda não feita.** O simulador não é o PostgREST nem o login real (GoTrue/MFA) nem o Storage. A organização do Supabase não tem vaga grátis. O projeto escolhido para homologação ("karlloseduardo80@gmail.com's Project") continuava em "restaurando" em 22/12/2026, cerca de 3 dias depois, e não pôde ser lido. A rede do ambiente de desenvolvimento do Claude bloqueia os programas do Supabase.
- **Decisão para a ativação comercial:** um local com **assinatura paga ainda sem o 1º pagamento** no dia da ativação **some do site na hora**, porque a ativação só dá cortesia a quem não tem assinatura (visto no teste T31). Se o piloto deixar uma assinatura assim, ela precisa ser paga ou virar cortesia antes da ativação. A simulação mostra esses casos antes.
- **Piloto financeiro:** com o interruptor desligado, o painel funciona normalmente (registrar pagamentos, cobranças, histórico) e nada some do site. É assim que o piloto com um estabelecimento roda, sem interruptor por local.
- **Revisão visual da Ana Júlia:** pendente. As telas usam as cores, fontes, cartões e botões em pílula do painel.
