// =====================================================================
// asaas-acoes: o painel pede ações no Asaas (Edge Function do Supabase)
// =====================================================================
// (Arquivo .ts por exigência do Supabase, escrito em JavaScript simples.)
// Só para quem tem o módulo financeiro E entrou com o código do celular
// (o banco confere com financeiro_ok, usando o login de quem chamou).
// Ações: enviar_cobranca | consultar_cobranca | cancelar_cobranca
// A chave do Asaas fica só aqui, nos segredos. A tela nunca a vê.
// =====================================================================
import { lerConfigAsaas } from '../_compartilhado/config.js';
import { clienteAsaas, ErroAsaas } from '../_compartilhado/asaas.js';
import { bancoServidor, conferirFinanceiro } from '../_compartilhado/banco.js';
import { cancelarNoAsaas, consultarEAplicar, enviarCobranca } from '../_compartilhado/operacoes.js';

const env = Deno.env.toObject();
const ORIGENS = (env.SITE_ORIGENS || '').split(',').map((o) => o.trim()).filter(Boolean);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function cabecalhos(req) {
  const origem = req.headers.get('origin');
  const h = { 'Content-Type': 'application/json', Vary: 'Origin' };
  if (origem && ORIGENS.includes(origem)) {
    h['Access-Control-Allow-Origin'] = origem;
    h['Access-Control-Allow-Headers'] = 'authorization, apikey, content-type, x-client-info';
    h['Access-Control-Allow-Methods'] = 'POST, OPTIONS';
  }
  return h;
}

Deno.serve(async (req) => {
  const h = cabecalhos(req);
  const resp = (status, corpo) => new Response(JSON.stringify(corpo), { status, headers: h });
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: h });
  if (req.method !== 'POST') return resp(405, { ok: false, erro: 'Use POST.' });

  const acesso = await conferirFinanceiro(env, req.headers.get('authorization')).catch(() => ({ ok: false, status: 503, erro: 'Não consegui conferir o login.' }));
  if (!acesso.ok) return resp(acesso.status, { ok: false, erro: acesso.erro });

  let pedido;
  try { pedido = await req.json(); } catch { return resp(400, { ok: false, erro: 'Pedido inválido.' }); }
  const { acao, cobranca_id: cobrancaId } = pedido || {};
  if (!UUID.test(String(cobrancaId || ''))) return resp(400, { ok: false, erro: 'Cobrança inválida.' });

  let db, asaas;
  try {
    db = bancoServidor(env);
    asaas = clienteAsaas(lerConfigAsaas(env));
  } catch (e) {
    return resp(503, { ok: false, erro: e.message });
  }

  try {
    if (acao === 'enviar_cobranca') {
      const r = await enviarCobranca(db, asaas, cobrancaId);
      if (r.em_andamento) return resp(409, { ok: false, erro: 'Esta cobrança já está sendo enviada. Espere um pouco e atualize.' });
      return resp(200, { ok: true, ...r });
    }
    const dados = await db.rpc('integ_dados_cobranca', { p_cobranca_id: cobrancaId }).catch(() => null);
    const paymentId = dados?.asaas_payment_id;
    if (!paymentId) return resp(400, { ok: false, erro: 'Esta cobrança não está no Asaas (ou já foi resolvida).' });
    if (acao === 'consultar_cobranca') return resp(200, { ok: true, resultado: await consultarEAplicar(db, asaas, paymentId, 'CONSULTA_PAINEL') });
    if (acao === 'cancelar_cobranca') return resp(200, { ok: true, resultado: await cancelarNoAsaas(db, asaas, paymentId) });
    return resp(400, { ok: false, erro: 'Ação desconhecida.' });
  } catch (e) {
    // falha no meio do caminho: a tela mostra "não confirmado", nunca "pronto"
    const status = e instanceof ErroAsaas ? 502 : 500;
    return resp(status, { ok: false, nao_confirmado: true, erro: e.message });
  }
});
