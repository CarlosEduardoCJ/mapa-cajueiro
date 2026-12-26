# Integração com o Asaas (Etapa 3)

> **Situação (25/12/2026):** código pronto e testado contra um **simulador** do Asaas, num Supabase completo e isolado (44 de 44). **Ainda não foi testado no Asaas Sandbox de verdade**: falta a conta de testes do Asaas e a chave dela, que são do responsável (seção 6). Nada foi aplicado na produção e nenhum dinheiro real foi usado.

## 1. A ideia

O **Asaas** é a fonte da verdade sobre o **dinheiro**. O **banco do Mapa Cajueiro** é a fonte da verdade sobre a **cobertura** (quem aparece no site). Um pagamento só vale depois que a **API do Asaas confirma** e o banco registra pelas **mesmas regras** do painel (Etapa 1). O local volta ou some pela regra de visibilidade de sempre: nada liga ou desliga logo.

```
Painel: cria a cobrança no banco → "Enviar ao Asaas"
   → Edge Function asaas-acoes (confere financeiro + código do celular)
   → Asaas cria o cliente (uma vez) e a cobrança (Pix ou boleto, quem paga escolhe) → link oficial
Cliente paga → Asaas avisa → Edge Function asaas-webhook
   → confere o token → GUARDA o aviso (o mesmo id entra uma vez) → responde 200
   → CONSULTA a cobrança na API do Asaas → banco confere cobrança, cliente, valor e situação
   → registra o pagamento (origem "asaas") → a regra do banco mostra o local de novo
Todo dia → Edge Function asaas-rotina
   → gera as cobranças do próximo ciclo → reprocessa avisos que falharam → concilia com o Asaas
```

## 2. Decisões (padrões escolhidos pelo Claude em 25/12/2026, a confirmar)

| Tema | Decisão | Por quê |
|---|---|---|
| Cobrança recorrente | **Uma cobrança avulsa por ciclo**, gerada pela rotina 10 dias antes do vencimento. **Não** usa o objeto "assinatura" do Asaas | O banco já calcula períodos, tolerância, suspensão e reativação. Uma assinatura no Asaas geraria cobranças sozinha, inclusive durante a suspensão, e duplicaria a regra |
| Formas de pagamento | `billingType: UNDEFINED`: quem paga escolhe Pix ou boleto na página oficial do Asaas | Sem dados de cartão no Mapa Cajueiro. Cartão e Pix Automático ficam para depois |
| Quando libera | No primeiro de `PAYMENT_CONFIRMED` ou `PAYMENT_RECEIVED`, sempre **depois de consultar a API** (situação `CONFIRMED`, `RECEIVED` ou `RECEIVED_IN_CASH`) | Pix chega direto como `RECEIVED`; boleto passa por `CONFIRMED` (pago, compensando). Os dois avisos da mesma cobrança contam **uma vez** (chave `asaas:<id>`) |
| Valor, cliente ou referência diferente | **Não libera**. Abre uma pendência para uma pessoa | Regra do contexto: divergência vira pendência, não ativação |
| Estorno total (`REFUNDED`) | Estorna o pagamento pela regra da Etapa 1 (o vencimento volta) | Mesma regra do painel |
| Estorno parcial | Não muda o período. Marca `revisao_pendente` e abre pendência | Não há regra para "meio período" |
| Contestação (chargeback) | Pendência + `revisao_pendente`, sem tirar o período ainda. Se o cliente ganhar, chega `REFUNDED` e o período volta sozinho | O dinheiro ainda está em disputa |
| Cobrança apagada no Asaas | Aqui vira `cancelada`. **Não** é estorno de dinheiro | Contexto: apagar cobrança ≠ estornar pagamento |
| Suspenso | A rotina **não** gera cobrança para assinatura suspensa (vencida há mais de 3 dias). Reativar é pelo painel: gerar a cobrança e enviar | Não acumula mensalidades de período sem serviço |
| Cancelamento | A cobrança pendente é apagada no Asaas na rotina seguinte | Não cobrar o que não será prestado |
| Reajuste | Cobrança já emitida mantém o valor; a próxima do ciclo sai com o preço novo | Contexto: preservar as emitidas. Como não há "assinatura" no Asaas, não existe sincronização pendente (`sincronizar_asaas` não se aplica a este modelo) |
| Avisos do próprio Asaas (e-mail/SMS/WhatsApp do Asaas) | **Desligados** ao criar o cliente (`notificationDisabled: true`) | Os avisos serão do Mapa Cajueiro (Etapa 4). Ligar os dois juntos duplicaria mensagens e custos |
| Pagamento manual de uma cobrança que está no Asaas | Continua possível pelo painel (ex.: dinheiro em mãos). Se depois o Asaas também confirmar, a cobrança já está "paga" e vira pendência, sem crédito duplo | Segurança contra pagamento em dobro |

## 3. Segurança

- **A chave do Asaas fica só nos segredos das Edge Functions.** Nunca no Git, no site, no chat ou em capturas.
- **Proteção contra dinheiro real por engano** (`supabase/functions/_compartilhado/config.js`): sem configuração vale o **Sandbox**; "produção" exige `ASAAS_PERMITIR_PRODUCAO=sim`; o Sandbox recusa chave com cara de produção e vice-versa; o "simulador" só aceita endereço deste computador.
- **Webhook:** token forte (32 a 255 caracteres) no cabeçalho `asaas-access-token`, comparado sem vazar pelo tempo; limite de 64 KB; guarda só id, tipo, data e id/situação da cobrança (sem dados pessoais). Um aviso falso ou repetido nunca vira pagamento: o sistema sempre consulta a API antes.
- **Painel:** `asaas-acoes` confere o login com `financeiro_ok()` (módulo financeiro + código do celular), com o token de quem chamou. CORS só para os endereços em `SITE_ORIGENS`.
- **Banco:** as funções `integ_*` só o servidor (`service_role`) executa; os núcleos de pagamento/estorno ninguém chama direto; a tabela de pendências é só leitura para o financeiro. Tudo vai para a auditoria (com o papel `service_role` e a ação `integracao_*`).
- **Clique duplo e envios ao mesmo tempo:** trava `enviando_desde` + busca no Asaas pela referência externa antes de criar (cliente e cobrança). Testado (A9, T1).
- **Falhas:** aviso que falha fica `erro` e é reprocessado com espera crescente (1 min, 2, 4… até 6 h). Depois de 10 falhas vai para uma pessoa. Nunca é descartado como resolvido.

## 4. Arquivos

| Arquivo | O quê |
|---|---|
| `supabase/migrations/20261226120000_assinaturas_asaas.sql` | Colunas novas em `cobrancas` e `eventos_integracao`, tabela `pendencias_integracao`, núcleos de pagamento/estorno, funções `integ_*` e `fin_*` |
| `supabase/reverter/20261226120000_assinaturas_asaas_reverter.sql` | Desfaz exatamente (o script de testes confere) |
| `supabase/functions/asaas-webhook/` | Recebe os avisos |
| `supabase/functions/asaas-acoes/` | Ações do painel: `enviar_cobranca`, `consultar_cobranca`, `cancelar_cobranca` |
| `supabase/functions/asaas-rotina/` | Rotina diária: gerar ciclo, reprocessar, conciliar |
| `supabase/functions/_compartilhado/` | Configuração com as travas, cliente da API, banco, operações |
| `supabase/tests/assinaturas_asaas.test.sql` | 54 testes das regras no banco |
| `supabase/tests/assinaturas_concorrencia.sh` (K6) | CONFIRMED e RECEIVED ao mesmo tempo contam uma vez |
| `scripts/homologacao/simulador-asaas.mjs` | Simulador da API do Asaas (só para testes) |
| `scripts/homologacao/homologar-asaas.mjs` | 44 testes com as Edge Functions de verdade, o simulador e o painel no navegador |

Painel: com `VITE_ASAAS_HABILITADO=sim` (além de `VITE_FINANCEIRO_HABILITADO=sim`), a aba **Cobranças** ganha "Enviar ao Asaas", o link oficial, a situação no Asaas e "Conferir no Asaas"; o **Resumo** mostra as pendências da integração. Sem a variável, nada muda.

## 5. Como testar (local, grátis)

```bash
bash scripts/homologacao/montar-supabase-local.sh
node scripts/homologacao/homologar.mjs           # banco zerado com todas as migrações
node scripts/homologacao/homologar-asaas.mjs     # Edge Functions + simulador + painel
```

Cada bateria mexe no banco local. Para rodar `telas-homologacao.mjs`, rode `homologar.mjs` antes de novo (ele zera o banco).

## 6. O que falta e depende do responsável

1. **Conta no Asaas Sandbox** (https://sandbox.asaas.com): é uma conta nova, em nome do responsável. Depois, gerar a **chave de API do Sandbox** e cadastrar o **webhook** apontando para a função `asaas-webhook` do projeto de **testes**, com um token forte.
2. **Um projeto Supabase de testes no ar** (o projeto de testes continuava "restaurando" em 25/12), para publicar as Edge Functions e receber o webhook do Sandbox. O Supabase local não recebe avisos da internet.
3. Com 1 e 2: `supabase secrets set ASAAS_AMBIENTE=sandbox ASAAS_API_KEY=... ASAAS_WEBHOOK_TOKEN=... ROTINA_TOKEN=... SITE_ORIGENS=...` no projeto de **testes**, `supabase functions deploy asaas-webhook --no-verify-jwt`, idem `asaas-rotina`, e `asaas-acoes` normal. Repetir os testes com o Sandbox (pagamento simulado pelo painel do Sandbox).
4. Agendar a rotina (só no projeto de testes, por enquanto): pg_cron + pg_net chamando `asaas-rotina` 1 vez por dia com o cabeçalho `x-rotina-token`, ou um GitHub Actions.
5. Antes de dinheiro real: conta do responsável (**pessoa física, CPF**, decisão de 26/12/2026) no Asaas, orientação de contador, taxas confirmadas (Pix, boleto), Política de Privacidade atualizada, hospedagem comercial (Vercel Hobby tem restrição de uso comercial) e aprovação.

Pontos a confirmar no Sandbox (o simulador segue a documentação, mas não é o Asaas): o formato exato de `GET /payments/{id}` de uma cobrança apagada (o código espera `deleted: true`), o prefixo das chaves (`$aact_hmlg_` no Sandbox e `$aact_prod_` na produção), e se a conta permite `billingType: UNDEFINED`.
