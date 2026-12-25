# Avisos aos estabelecimentos por WhatsApp (Etapa 4)

> **Situação (25/12/2026):** pronto e testado **em simulação** (nenhuma mensagem real sai). O envio real pelo WhatsApp oficial depende da conta comercial do Mapa Cajueiro na Meta, de modelos de mensagem aprovados e da autorização do responsável. Nada aplicado na produção.

## 1. O que faz

Uma rotina diária (Edge Function `avisos-rotina`) calcula, no horário de Fortaleza, quem precisa de aviso e põe numa **caixa de saída** (`notificacoes`):

| Quando | Aviso | Condição |
|---|---|---|
| 3 dias antes do vencimento (configurável) | Lembrete com valor, data e link oficial | Cobrança aberta com link do Asaas |
| No dia do vencimento | Novo aviso | Cobrança ainda aberta |
| 2º dia da tolerância | Um aviso só: "continua no ar até o dia X" | **Só com a cobrança ligada** (desligada, o local não some e o texto enganaria) |
| 1º dia de suspensão | "A divulgação foi suspensa; renove pelo link" | Só com a cobrança ligada e o local realmente sem cobertura |
| Pagamento confirmado (manual ou Asaas) | "Renovada até {data}" | Pagamento dos últimos 2 dias, não estornado |

Textos em `modelos_mensagem` (os do contexto, a adaptar aos modelos aprovados na Meta). Cada aviso diz de qual estabelecimento é (um responsável pode ter vários).

## 2. Proteções

- **Simulação por padrão.** Canal `simulacao`: o texto é gravado como "simulada" e nada sai. O canal `whatsapp_cloud` (API oficial da Meta) só envia com `WHATSAPP_PERMITIR_ENVIO=sim`, `WHATSAPP_TOKEN`, `WHATSAPP_PHONE_ID`, `WHATSAPP_API_VERSAO` e um modelo aprovado. Sem isso, falha com o motivo registrado (testado: N5).
- **Avisos desligados por padrão** (`notificacoes_config.ativa = false`). Só o admin liga, com motivo (auditado).
- **Autorização (LGPD):** só recebe quem autorizou (`aceita_whatsapp`), com a forma de autorização registrada. "Parar avisos" cancela o que ainda não saiu.
- **Sem repetição:** cada aviso tem chave única (tipo + cobrança/pagamento). A rotina pode rodar várias vezes; trocar de simulação para o canal oficial no mesmo dia também não repete.
- **Conferência na hora de enviar:** pagou depois do lembrete gerado → o lembrete é cancelado. Assinatura cancelada, número trocado, estorno, local que voltou → cancelado com o motivo.
- **Custo:** limite por dia e por mês (padrão 50 e 1000). Acima do limite o aviso fica "suprimido" (registrado, não enviado). Campo para o custo por mensagem, a preencher com o preço vigente.
- **Falhas:** até 5 tentativas com espera crescente; depois "falhou".
- **Privacidade:** a caixa guarda só os 4 últimos dígitos; o número inteiro só é lido na hora do envio, pelo servidor. Ninguém lê a caixa direto pela API.
- **Os avisos do próprio Asaas estão desligados** (Etapa 3, `notificationDisabled`), para não mandar duas mensagens sobre a mesma cobrança.
- O WhatsApp **não decide** quem aparece no site nem se houve pagamento.

## 3. Painel (com `VITE_AVISOS_HABILITADO=sim`)

- **Responsáveis:** "Registrar autorização" / "Parar avisos", com o motivo.
- **Configurações → Avisos por WhatsApp:** estado, simulação de qualquer dia (o texto de cada aviso) e os avisos dos últimos 30 dias com a situação.

## 4. Testes

- `supabase/tests/assinaturas_notificacoes.test.sql`: 31 testes (quem recebe, textos, datas, simulação sem gravar, chave única, pagou depois do lembrete, limites, falhas, pedido para sair, modelo desligado).
- `scripts/homologacao/homologar-asaas.mjs` (N1–N5, T5–T6): a Edge Function de verdade no Supabase local, a trava do envio real e as telas.

## 5. O que falta e depende do responsável

1. Número comercial oficial do Mapa Cajueiro e conta na **WhatsApp Business Platform** (Meta), com a verificação da empresa.
2. **Modelos de mensagem aprovados** pela Meta (lembrete, vencimento, tolerância, suspensão, pagamento) e o preço vigente por mensagem (preencher `custo_mensagem_centavos`).
3. Termo de autorização dos comerciantes para receber avisos, e a Política de Privacidade atualizada.
4. "Sair" pelo próprio WhatsApp (resposta automática) exige o webhook da Meta: fica para quando o canal real existir. Hoje a equipe registra o pedido no painel.
5. Só então: segredos na Edge Function do projeto de testes, um teste com um número da equipe e, com aprovação, `WHATSAPP_PERMITIR_ENVIO=sim`.
