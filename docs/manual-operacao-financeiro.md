# Manual de operação do Financeiro

Para quem cuida das assinaturas no painel (`/admin/financeiro`). Escrito pelo Claude em 25/12/2026, a partir do que foi testado na homologação local. Vale **depois** que o módulo for aprovado e publicado; hoje nada disso está ligado no site oficial.

## 1. Quem pode entrar

- Só quem tem o **módulo financeiro** marcado em Usuários e entrou com **senha + código do celular**. Sem o código, a tela pede o código e não mostra nada.
- Ligar avisos, ativar a cobrança e o interruptor de emergência: só **admin**.
- Tudo o que alguém faz fica na auditoria, com nome, hora e motivo. Não dá para apagar a auditoria.

## 2. Rotina de cada dia (5 minutos)

1. **Resumo:** olhar "Pendências da integração". Cada pendência é algo que o sistema não decidiu sozinho (valor diferente, pagamento de cobrança já paga, estorno parcial, contestação). Resolver com o botão e escrever o motivo.
2. **Resumo:** conferir quem está "em tolerância" (vencido há até 3 dias). No 4º dia o local some do site.
3. **Configurações → Avisos por WhatsApp** (se ligado): ver se algum aviso "falhou" ou foi "suprimido" pelo limite.

## 3. Situações comuns

| Situação | O que fazer |
|---|---|
| Estabelecimento novo vai pagar | Responsáveis: cadastrar o contato. Assinaturas: criar a assinatura do local. Cobranças: "Enviar ao Asaas" e mandar o link oficial ao responsável |
| Pagou em dinheiro ou Pix direto | Local → "Registrar pagamento", com a forma e o motivo. Se a cobrança também estava no Asaas, cancelar lá para ninguém pagar duas vezes |
| Pagou pelo Asaas | Nada a fazer. O sistema confere com o Asaas e libera sozinho |
| Pagamento registrado errado | Local → "Estornar", com o motivo. O vencimento volta ao que era |
| Diz que pagou e não liberou | Cobranças → "Conferir no Asaas". Se o Asaas diz pago e o valor bate, libera na hora. Se não bate, vira pendência |
| Quer parar de receber WhatsApp | Responsáveis → "Parar avisos", com o motivo. Os avisos que ainda não saíram são cancelados |
| Local de parceiro ou da prefeitura | Isentar no Local, com o motivo. Isento nunca some |
| Quer cancelar | Assinaturas → cancelar. A cobrança pendente é apagada no Asaas na rotina seguinte |

## 4. Antes de ativar a cobrança (uma vez só, admin)

1. Configurações → **Prévia da ativação comercial**. Ler a lista de quem "sumiria".
2. Resolver cada caso antes (registrar pagamento, isentar, cancelar a assinatura paga para entrar na cortesia, ou tirar do ar).
3. Só então ativar. Se ainda houver quem suma, o sistema pede para digitar **quantos** somem, e o número tem de ser igual ao da prévia.

## 5. Emergência

- **Algo deu errado e locais pagantes sumiram:** Configurações → **Desligar (emergência)** (admin, com motivo). Todos os publicados voltam ao site na hora. Nada é apagado. Depois de corrigir, "Religar" (sem dar cortesia nova).
- **Suspeita de aviso falso do Asaas:** não precisa fazer nada. O sistema nunca libera só pelo aviso: sempre consulta o Asaas antes.
- **Mensagem pedindo para trocar conta bancária, Pix ou quem recebe:** não mudar nada. Falar com o Eduardo por outro canal. Pode ser golpe.

## 6. Cópia de segurança

- Antes de aplicar qualquer migração financeira na produção: fazer uma cópia do banco (`supabase db dump` dos dados, guardada fora do Git).
- O ensaio de cópia e restauração (`scripts/homologacao/ensaio-copia.sh`) mostrou, no banco de testes, que uma cópia completa volta idêntica: 32 tabelas, funções, políticas e gatilhos.
- Cada migração financeira tem um arquivo para desfazer em `supabase/reverter/`, testado para voltar exatamente ao passo anterior.
