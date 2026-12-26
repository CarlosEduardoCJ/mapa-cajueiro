# RASCUNHO: acréscimos à Política de Privacidade para o módulo financeiro

> **Não publicado.** Texto preparado pelo Claude em 25/12/2026 para revisão do Eduardo (e, se possível, de alguém com conhecimento jurídico). A página pública `/privacidade` (texto em `src/i18n/privacidade.js`, atualizada em 4/12/2026) **não foi alterada**. Só entra no site quando o módulo financeiro for ligado, com aprovação, e depois de traduzir para inglês e espanhol.
>
> Os trechos entre colchetes dependem de decisões que ainda não existem (prazos). O titular já foi decidido em 26/12/2026: o responsável, Carlos Eduardo, pessoa física, que já é o controlador na política atual.

## Onde encaixa

A política atual tem 10 seções. A proposta é acrescentar uma seção nova depois da 3 ("Estabelecimentos e pontos turísticos") e ajustar as seções 6, 7 e 9.

## Seção nova: "3A. Assinatura dos estabelecimentos"

Quando um estabelecimento contrata a divulgação paga no Mapa Cajueiro, guardamos os dados necessários para cobrar e para avisar sobre a assinatura:

- nome do responsável financeiro, e-mail e número de WhatsApp;
- CPF ou CNPJ, quando for preciso para emitir a cobrança;
- plano contratado, datas de vencimento, cobranças, pagamentos, estornos e cortesias;
- registro de quem da equipe fez cada operação e quando (auditoria).

**Para que usamos:** cobrar a assinatura, confirmar pagamentos, manter o local publicado enquanto a assinatura estiver em dia e avisar sobre vencimentos.

**Base legal (LGPD, art. 7º):** execução do contrato com o estabelecimento (inciso V) e cumprimento de obrigação legal, como guarda de registros fiscais (inciso II). Os avisos por WhatsApp dependem de **autorização** do responsável (inciso I), que pode ser retirada a qualquer momento.

**O que não guardamos:** dados de cartão. O pagamento é feito na página oficial da empresa de pagamentos, não no Mapa Cajueiro.

## Ajuste na seção 6 ("Com quem os dados são compartilhados")

Acrescentar:

- **Empresa de pagamentos [Asaas Gestão Financeira Instituição de Pagamento S.A., a confirmar]:** recebe nome, documento, e-mail e telefone do responsável financeiro e o valor de cada cobrança, para emitir Pix ou boleto e confirmar o pagamento.
- **WhatsApp (Meta), só se o responsável autorizar:** recebe o número e o texto do aviso (lembrete, vencimento, confirmação de pagamento).
- **Supabase** (banco de dados, já citado) guarda esses dados com acesso restrito.

## Ajuste na seção 7 ("Por quanto tempo guardamos")

Acrescentar:

- cobranças, pagamentos e auditoria financeira: **[5 anos após o fim da assinatura, a confirmar com contador]**, por obrigação fiscal;
- dados de contato do responsável: enquanto houver assinatura ativa e, depois, pelo mesmo prazo fiscal, só o necessário para comprovar a cobrança;
- textos dos avisos de WhatsApp: **[12 meses, a decidir]**. Hoje o sistema guarda o texto e só os 4 últimos dígitos do número.

## Ajuste na seção 9 ("Segurança")

Acrescentar:

- o painel financeiro só abre para quem tem a permissão do módulo financeiro **e** entrou com senha mais o código do celular (verificação em duas etapas);
- cada operação financeira fica registrada com quem fez, quando e o motivo;
- a chave da empresa de pagamentos fica só no servidor, nunca no site.

## Texto da autorização para avisos por WhatsApp (para o painel e o contrato)

> "Autorizo o Mapa Cajueiro a me enviar, pelo WhatsApp no número informado, avisos sobre a assinatura do meu estabelecimento (lembrete de vencimento, cobrança vencida, confirmação de pagamento). Posso pedir para parar a qualquer momento, pelo próprio WhatsApp ou falando com a equipe."

O painel já registra a data, quem registrou e a forma da autorização (`fin_consentimento_whatsapp`).

## Decisões que faltam

1. ~~Empresa titular (CNPJ) que aparece como responsável pelos dados.~~ Decidido em 26/12/2026: o controlador continua sendo Carlos Eduardo, pessoa física. Não citar CPF na política pública.
2. Prazos de guarda (com contador).
3. Se a Política de Privacidade passa a ter uma versão para o contrato de assinatura.
4. Tradução para inglês e espanhol depois do texto aprovado.
