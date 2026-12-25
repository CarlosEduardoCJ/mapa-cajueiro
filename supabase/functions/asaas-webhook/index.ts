// =====================================================================
// asaas-webhook: recebe os avisos do Asaas (Edge Function do Supabase)
// =====================================================================
// (Arquivo .ts por exigência do Supabase, escrito em JavaScript simples.)
// Publicar SEM exigir login do Supabase (o Asaas não tem login): a proteção
// é o token do webhook, conferido aqui.  supabase functions deploy asaas-webhook --no-verify-jwt
//
// 1. confere o token (cabeçalho asaas-access-token) e o tamanho do aviso;
// 2. GUARDA o aviso (o mesmo id entra uma vez só) e responde 200 logo;
// 3. depois, consulta a cobrança NA API do Asaas e aplica pelo banco.
//    O conteúdo do aviso nunca vira pagamento: um aviso falso ou repetido
//    só faz o sistema conferir de novo o que o Asaas diz.
// Se o passo 3 falhar, o aviso fica "erro" e a rotina tenta de novo.
// =====================================================================
import { iguaisSemPressa, lerConfigAsaas, tokenForte } from '../_compartilhado/config.js';
import { clienteAsaas } from '../_compartilhado/asaas.js';
import { bancoServidor } from '../_compartilhado/banco.js';
import { processarEvento } from '../_compartilhado/operacoes.js';

const env = Deno.env.toObject();
const LIMITE_BYTES = 64 * 1024;
const resposta = (status, corpo) => new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method !== 'POST') return resposta(405, { erro: 'Use POST.' });

  const esperado = env.ASAAS_WEBHOOK_TOKEN;
  if (!tokenForte(esperado)) return resposta(503, { erro: 'Webhook sem token configurado.' });
  if (!iguaisSemPressa(req.headers.get('asaas-access-token'), esperado)) return resposta(401, { erro: 'Token inválido.' });

  const tamanho = Number(req.headers.get('content-length') || 0);
  if (tamanho > LIMITE_BYTES) return resposta(413, { erro: 'Aviso grande demais.' });
  const texto = await req.text();
  if (texto.length > LIMITE_BYTES) return resposta(413, { erro: 'Aviso grande demais.' });

  let aviso;
  try { aviso = JSON.parse(texto); } catch { return resposta(400, { erro: 'JSON inválido.' }); }
  if (typeof aviso?.id !== 'string' || typeof aviso?.event !== 'string') return resposta(400, { erro: 'Aviso sem id ou sem event.' });

  let db, asaas;
  try {
    db = bancoServidor(env);
    asaas = clienteAsaas(lerConfigAsaas(env));
  } catch (e) {
    return resposta(503, { erro: e.message });          // 503: o Asaas tenta de novo depois
  }

  // guarda SÓ o necessário do aviso (sem dados pessoais desnecessários)
  const guardar = { id: aviso.id, event: aviso.event, dateCreated: aviso.dateCreated ?? null,
    payment: aviso.payment ? { id: aviso.payment.id ?? null, status: aviso.payment.status ?? null } : null };
  let registro;
  try {
    [registro] = await db.rpc('integ_receber_evento', { p_evento_id: aviso.id, p_tipo: aviso.event, p_payload: guardar });
  } catch (e) {
    return resposta(500, { erro: 'Não consegui guardar o aviso.' });   // o Asaas reenvia
  }

  // aviso repetido já resolvido: só confirma o recebimento
  if (!registro.novo && !['pendente', 'erro'].includes(registro.estado)) return resposta(200, { recebido: true, repetido: true });

  const trabalho = processarEvento(db, asaas, { id: registro.id, tipo: aviso.event, asaas_payment_id: guardar.payment?.id });
  // responde já e termina o trabalho em segundo plano (recomendação do Asaas)
  // @ts-ignore EdgeRuntime existe no Supabase
  if (typeof EdgeRuntime !== 'undefined' && EdgeRuntime.waitUntil) EdgeRuntime.waitUntil(trabalho);
  else await trabalho;
  return resposta(200, { recebido: true });
});
