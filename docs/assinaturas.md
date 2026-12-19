# Assinaturas dos estabelecimentos

> **Situação (19/12/2026): Etapa 1 pronta num branch, NÃO aplicada na produção.**
> A cobrança está **desligada** por padrão. Enquanto ela estiver desligada, o site se comporta exatamente como antes.

Este documento explica o sistema de assinaturas para quem vai manter o projeto. O planejamento completo, com as etapas seguintes, está no doc "Planejamento: assinaturas dos estabelecimentos".

---

## 1. A ideia em uma frase

O banco decide, **a cada leitura**, se um estabelecimento aparece no site, conferindo a assinatura, a tolerância de 3 dias e a isenção. Nenhum robô liga ou desliga locais, nada é apagado e o pagamento só mexe na data de vencimento.

## 2. Decisões aprovadas (19/12/2026)

| Tema | Decisão |
|---|---|
| Titular dos recebimentos | Empresa própria do Mapa Cajueiro (formalização antes da operação real) |
| Cortesia de transição | 30 dias, a partir da ativação comercial |
| Preço | Personalizado por estabelecimento, pelo painel |
| Babau Tur | Estabelecimento comercial, sujeito à assinatura |
| Isenção | Pontos turísticos não comerciais e serviços públicos podem ser isentos, um a um |
| Suspenso | Fica oculto do site público inteiro (listas, busca, mapa, página do local, fotos, traduções) |
| Tolerância | 3 dias corridos depois do vencimento, no fuso `America/Fortaleza` |
| Destaques | Continuam separados das assinaturas |
| Guarda dos registros financeiros | A definir com orientação contábil (a auditoria financeira não é apagada automaticamente) |

## 3. Regra de visibilidade

Função `local_visivel_publico(id)`, usada pelas 4 políticas públicas (`locais`, `locais_traducoes`, `fotos`, `marcadores`):

```
visível = status é 'publicado'                      ← a decisão editorial manda primeiro
          E ( cobrança desligada                     ← interruptor geral
              OU local isento
              OU existe assinatura que cobre a data de hoje (Fortaleza) )
```

Uma assinatura cobre a data quando:

- **em vigor (não cancelada):** hoje ≤ `vence_em` + 3 dias;
- **cancelada:** hoje ≤ `vence_em` (cancelar não tira o período pago, mas não tem tolerância depois);
- **e**, se for do tipo `paga`, tiver **pelo menos um pagamento confirmado e não estornado**. Criar a assinatura não dá tempo grátis: tempo grátis é só por cortesia.

Exemplo: venceu no dia 10 → fica no ar até o fim do dia 13 (horário de Fortaleza) → some às 00:00 do dia 14.

## 4. Regras de pagamento

| Situação | O que acontece |
|---|---|
| Paga antes do vencimento ou dentro da tolerância | Mantém o vencimento original e soma o período (ex.: venc. 10/01, paga 08/01 → novo venc. 10/02) |
| Paga depois da suspensão | Começa um período novo e completo a partir do dia do pagamento (não cobra os dias suspensos) |
| O mesmo pagamento chega duas vezes | Conta uma vez só (`chave_idempotencia` única) |
| Gerou uma cobrança | Nada muda: cobrança é pedido, não é pagamento |
| Valor diferente do contratado | Só aceita com motivo (fica na auditoria) |
| Cancelamento | Mantém o período pago. Cobranças pendentes viram "cancelada" |
| Estorno da última renovação | O vencimento volta ao que era antes dela |
| Estorno de um pagamento antigo (já houve renovação depois) | O vencimento não muda sozinho: a assinatura fica com `revisao_pendente = true` para alguém conferir |
| Mudança de preço | Vale dali para a frente. Pagamentos e cobranças antigos não mudam. Se a assinatura já estiver no Asaas, fica `sincronizar_asaas = true` |
| Local desativado pela equipe (`inativo`/`rascunho`) | Pagar **não** republica |
| Somar meses | Mantém o dia do vencimento: 31/01 + 1 mês = 28/02, depois volta a 31/03 |

## 5. Tabelas novas

| Tabela | Para quê |
|---|---|
| `cobranca_config` | Interruptor geral (`ativa`, começa `false`), tolerância (3), fuso (`America/Fortaleza`), dias da cortesia de transição (30). Uma linha só |
| `planos` | Planos (nome, valor em centavos, 1/3/6/12 meses) |
| `contatos_financeiros` | Quem paga (nome, CPF/CNPJ, e-mail, WhatsApp, id no Asaas). Dados pessoais |
| `assinaturas` | Situação comercial de cada local: `paga` ou `cortesia`, valor, meses, dia e data de vencimento, cancelamento, revisão, ids do Asaas. Só uma em vigor por local |
| `cobrancas` | Pedidos de pagamento (pendente, paga, vencida, cancelada, estornada) |
| `pagamentos` | Dinheiro confirmado. Guarda o vencimento antes e depois, e se renovou após suspensão |
| `eventos_integracao` | Avisos recebidos do Asaas (o mesmo evento não entra duas vezes) |
| `auditoria_financeira` | Registro só de acréscimo de toda mudança financeira (quem, papel, ação, antes, depois, motivo). Dados pessoais mascarados |

Em `locais` entram `isento_cobranca` e `motivo_isencao`.

Relacionamentos: local 1—N assinaturas · plano 1—N assinaturas · contato 1—N assinaturas · assinatura 1—N cobranças · assinatura 1—N pagamentos · cobrança 1—N pagamentos. Valores sempre em **centavos** (número inteiro).

## 6. Funções (as únicas portas de escrita)

Todas exigem `financeiro_ok()`: o módulo `financeiro` **e** o login com o código do celular (`aal2`).

| Função | O que faz |
|---|---|
| `salvar_plano` | Cria ou edita um plano |
| `salvar_contato_financeiro` | Cria ou edita quem paga |
| `criar_assinatura` | Assinatura paga (preço do plano ou personalizado). Encerra a cortesia em vigor, mas o período dela continua valendo |
| `conceder_cortesia` | Dias grátis, com motivo obrigatório |
| `criar_cobranca` | Gera um pedido de pagamento (não renova) |
| `registrar_pagamento` | Pagamento confirmado: renova pelas regras da seção 4 |
| `estornar_pagamento` | Estorno com regra própria |
| `cancelar_assinatura` | Cancela sem tirar o período pago |
| `alterar_vencimento` | Ajuste manual, com motivo |
| `alterar_valor_assinatura` | Preço novo daqui para a frente |
| `definir_isencao` | Isenta ou tira a isenção de um local |
| `ativar_cobranca` / `desativar_cobranca` | Só admin. Ativar dá a cortesia de transição a todo publicado não isento sem assinatura |
| `registrar_evento_integracao` | Só o servidor (`service_role`), para o futuro webhook do Asaas |

## 7. Segurança

- **Tabelas financeiras com RLS.** O visitante não tem nenhuma permissão nelas. Quem está logado só **lê**, e só com `financeiro_ok()`. Ninguém grava direto pela API, nem o `service_role`.
- **O Supabase libera toda tabela e função nova para `anon` e `authenticated`.** A migração revoga isso uma a uma, e os testes conferem.
- **Isenção protegida por gatilho:** ninguém pela API muda `isento_cobranca` ou `motivo_isencao` por INSERT ou UPDATE, nem quem tem o módulo financeiro. Só `definir_isencao()`, que audita. A isenção não sai do `tipo`, então trocar "estabelecimento" por "ponto turístico" não é atalho.
- **Auditoria** à prova de alteração (gatilhos bloqueiam UPDATE, DELETE e TRUNCATE). Ela grava o papel real de quem chamou. CPF, e-mail, nome e WhatsApp ficam mascarados, e o conteúdo dos eventos do Asaas não é copiado.
- **`local_visivel_publico`** é a única função que o visitante executa, e só responde sim ou não.
- Um local com histórico financeiro **não pode ser apagado** (`on delete restrict`), e a suspensão não apaga nada.

## 8. O que o site público precisou mudar

**Nada no código.** As listas, a busca, a página do local, a página de eventos (que mostra o local) e o mapa já pedem ao banco só o que está liberado, e o RLS esconde o suspenso de todas.

**Limites conhecidos:**

- **Imagens:** o bucket `midia` é público. Quem já tiver o endereço exato da logo ou de uma foto de um local suspenso ainda consegue abri-la. Fechar isso exige bucket privado ou links assinados (fica para uma etapa futura, se valer a pena).
- **Google:** uma página de local suspenso mostra "não encontrado", mas responde 200 (o site é uma SPA). O Google pode demorar a tirá-la das buscas.
- **Equipe logada** vê locais suspensos no site, porque a política "equipe gerencia locais" libera tudo. Teste sempre em janela anônima.
- **Cache:** os dados vêm do Supabase a cada visita (não há cache de dados na Vercel). O efeito é imediato.

## 9. Como testar (banco local, nunca a produção)

Precisa de um Postgres 17 e do `psql`. Sem Docker.

```bash
# Postgres 17.12 (a mesma versão da produção) pelo npm, numa pasta fora do projeto:
npm install @embedded-postgres/linux-x64@17.12.0-beta.19
# iniciar com initdb/pg_ctl dessa pasta na porta 54329 (ver o README)

PGSHARE=<pasta>/native/share/postgresql bash scripts/testar-banco-local.sh
```

O script:

1. monta um banco vazio com uma imitação mínima do Supabase (`supabase/tests/local/00_imitacao_supabase.sql`), as migrações que já estão em produção e dados **fictícios**;
2. tira um retrato do que o visitante vê, aplica a migração nova e confere que o retrato é **idêntico** (interruptor desligado);
3. roda os 92 testes de `supabase/tests/assinaturas.test.sql` (tudo dentro de uma transação desfeita no fim);
4. aplica a reversão e confere que a estrutura e os dados públicos voltam a ser os de antes.

A estrutura local foi comparada com a da produção em 19/12/2026 (consulta só de leitura): **716 itens iguais** (colunas, regras, índices, políticas, funções, gatilhos, permissões, RLS e tipos).

## 10. Reverter

- **Desligar a cobrança** (sem mexer no banco): `desativar_cobranca('motivo')`. Todos os publicados voltam na hora, e os dados ficam guardados.
- **Desfazer a migração:** `supabase/reverter/20261219120000_assinaturas_base_reverter.sql`. Apaga as tabelas financeiras (**exporte antes** se houver dados reais) e devolve as políticas ao texto original. Fica fora de `supabase/migrations/` para nunca rodar sozinha.

## 11. Próximas etapas (dependem de aprovação)

2. Painel financeiro (telas). 3. Transição (planos, isenções, aviso aos comerciantes). 4. Ligar a cobrança. 5. Asaas no sandbox (Edge Functions). 6. Asaas em produção. 7. WhatsApp.

Antes da etapa 4, avaliar a hospedagem: o plano Hobby da Vercel tem restrições de uso comercial. Cloudflare Pages ou outra opção que permita uso comercial.
