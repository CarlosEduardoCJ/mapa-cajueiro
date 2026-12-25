// =====================================================================
// SIMULADOR DO ASAAS (só para testes, neste computador)
// =====================================================================
// Imita as partes da API do Asaas que a integração usa, com o mesmo formato
// de respostas (https://docs.asaas.com/), e permite provocar o que o Asaas de
// verdade faria: pagamento, estorno, cobrança apagada, aviso repetido, aviso
// fora de ordem, API fora do ar, demora, valor diferente.
// NÃO é o Asaas: a integração real com o Sandbox fica pendente até existir a
// chave do Sandbox (conta de testes do Asaas), que é do responsável.
//
//   API imitada (exige o cabeçalho access_token = SIM_CHAVE):
//     POST /v3/customers · GET /v3/customers?externalReference=
//     POST /v3/payments  · GET /v3/payments?externalReference= · GET /v3/payments/:id
//     GET /v3/payments/:id/pixQrCode · DELETE /v3/payments/:id
//   Controle dos testes (exige x-simulador = SIM_CONTROLE):
//     POST /_teste/pagar {id, valor?, forma?, status?}  · POST /_teste/estornar {id, parcial?}
//     POST /_teste/vencer {id} · POST /_teste/falhar {vezes, status?} · POST /_teste/demorar {vezes, ms}
//     POST /_teste/aviso {id, evento, evento_id?}  (manda o webhook para WEBHOOK_URL com o token)
//     GET  /_teste/estado
// =====================================================================
import http from 'node:http';
import crypto from 'node:crypto';

const PORTA = Number(process.env.SIM_PORTA || 54390);
const CHAVE = process.env.SIM_CHAVE || '$aact_hmlg_simulador_ficticio';
const CONTROLE = process.env.SIM_CONTROLE || 'controle-local';
const WEBHOOK_URL = process.env.WEBHOOK_URL || '';
const WEBHOOK_TOKEN = process.env.WEBHOOK_TOKEN || '';

const clientes = new Map();
const cobrancas = new Map();
let falhar = { vezes: 0, status: 500 };
let demorar = { vezes: 0, ms: 0 };
const pedidos = [];   // registro do que a integração pediu (para os testes conferirem)

const hoje = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Fortaleza' }).format(new Date());
const id = (p) => `${p}_${crypto.randomBytes(6).toString('hex')}`;
const json = (res, status, corpo) => { res.writeHead(status, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(corpo)); };
const erro = (res, status, descricao) => json(res, status, { errors: [{ code: 'invalid_action', description: descricao }] });

async function lerCorpo(req) {
  let t = ''; for await (const c of req) t += c; return t ? JSON.parse(t) : {};
}

async function enviarAviso(cob, evento, eventoId) {
  const corpo = { id: eventoId || `evt_${crypto.randomBytes(8).toString('hex')}`, event: evento, dateCreated: new Date().toISOString().replace('T', ' ').slice(0, 19),
    payment: { object: 'payment', ...cob } };
  const r = await fetch(WEBHOOK_URL, { method: 'POST', headers: { 'Content-Type': 'application/json', 'asaas-access-token': WEBHOOK_TOKEN }, body: JSON.stringify(corpo) });
  return { status: r.status, corpo: await r.text(), evento_id: corpo.id };
}

http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  try {
    // ------------------------------------------------ controle dos testes
    if (url.pathname.startsWith('/_teste/')) {
      if (req.headers['x-simulador'] !== CONTROLE) return erro(res, 401, 'controle sem senha');
      const b = req.method === 'POST' ? await lerCorpo(req) : {};
      const cob = b.id ? cobrancas.get(b.id) : null;
      switch (url.pathname) {
        case '/_teste/estado': return json(res, 200, { clientes: [...clientes.values()], cobrancas: [...cobrancas.values()], pedidos });
        case '/_teste/falhar': falhar = { vezes: b.vezes || 1, status: b.status || 500 }; return json(res, 200, falhar);
        case '/_teste/demorar': demorar = { vezes: b.vezes || 1, ms: b.ms || 15000 }; return json(res, 200, demorar);
        case '/_teste/pagar':
          if (!cob) return erro(res, 404, 'cobrança não existe');
          Object.assign(cob, { status: b.status || 'RECEIVED', billingType: b.forma || 'PIX', value: b.valor ?? cob.value,
            paymentDate: hoje(), clientPaymentDate: hoje(), confirmedDate: hoje() });
          return json(res, 200, cob);
        case '/_teste/estornar':
          if (!cob) return erro(res, 404, 'cobrança não existe');
          if (b.parcial) cob.refunds = [{ value: 10 }]; else cob.status = 'REFUNDED';
          return json(res, 200, cob);
        case '/_teste/vencer': if (cob) cob.status = 'OVERDUE'; return json(res, 200, cob);
        case '/_teste/aviso':
          if (!cob) return erro(res, 404, 'cobrança não existe');
          return json(res, 200, await enviarAviso(cob, b.evento, b.evento_id));
        default: return erro(res, 404, 'controle desconhecido');
      }
    }

    // ------------------------------------------------ API imitada
    if (req.headers.access_token !== CHAVE) return erro(res, 401, 'A chave de API fornecida é inválida');
    pedidos.push(`${req.method} ${url.pathname}`);
    if (demorar.vezes > 0) { demorar.vezes--; await new Promise((r) => setTimeout(r, demorar.ms)); }
    if (falhar.vezes > 0) { falhar.vezes--; return erro(res, falhar.status, 'falha simulada do Asaas'); }

    if (url.pathname === '/v3/customers' && req.method === 'POST') {
      const b = await lerCorpo(req);
      if (!b.name || !b.cpfCnpj) return erro(res, 400, 'nome e CPF/CNPJ são obrigatórios');
      const c = { object: 'customer', id: id('cus'), name: b.name, cpfCnpj: b.cpfCnpj, email: b.email ?? null,
        mobilePhone: b.mobilePhone ?? null, externalReference: b.externalReference ?? null, notificationDisabled: Boolean(b.notificationDisabled), deleted: false };
      clientes.set(c.id, c); return json(res, 200, c);
    }
    if (url.pathname === '/v3/customers' && req.method === 'GET') {
      const ref = url.searchParams.get('externalReference');
      const data = [...clientes.values()].filter((c) => !ref || c.externalReference === ref);
      return json(res, 200, { object: 'list', hasMore: false, totalCount: data.length, limit: 10, offset: 0, data });
    }
    if (url.pathname === '/v3/payments' && req.method === 'POST') {
      const b = await lerCorpo(req);
      if (!clientes.has(b.customer)) return erro(res, 400, 'cliente não encontrado');
      if (!(Number(b.value) > 0)) return erro(res, 400, 'valor inválido');
      if (!['UNDEFINED', 'BOLETO', 'PIX', 'CREDIT_CARD'].includes(b.billingType)) return erro(res, 400, 'billingType inválido');
      const p = { object: 'payment', id: id('pay'), dateCreated: hoje(), customer: b.customer, subscription: null,
        value: Number(b.value), netValue: Number(b.value), status: 'PENDING', billingType: b.billingType, dueDate: b.dueDate,
        description: b.description ?? null, externalReference: b.externalReference ?? null, paymentDate: null, clientPaymentDate: null,
        confirmedDate: null, invoiceUrl: null, bankSlipUrl: null, deleted: false, refunds: null };
      p.invoiceUrl = `https://sandbox.asaas.com/i/${p.id.slice(4)}`;
      p.bankSlipUrl = `https://sandbox.asaas.com/b/pdf/${p.id.slice(4)}`;
      cobrancas.set(p.id, p); return json(res, 200, p);
    }
    if (url.pathname === '/v3/payments' && req.method === 'GET') {
      const ref = url.searchParams.get('externalReference');
      const data = [...cobrancas.values()].filter((c) => !ref || c.externalReference === ref);
      return json(res, 200, { object: 'list', hasMore: false, totalCount: data.length, limit: 10, offset: 0, data });
    }
    const m = url.pathname.match(/^\/v3\/payments\/([^/]+)(\/pixQrCode)?$/);
    if (m) {
      const cob = cobrancas.get(decodeURIComponent(m[1]));
      if (!cob) return erro(res, 404, 'cobrança não encontrada');
      if (m[2]) return json(res, 200, { encodedImage: 'iVBORw0KGgo=', payload: `00020126580014br.gov.bcb.pix0136${cob.id}5204000053039865802BR`, expirationDate: `${cob.dueDate} 23:59:59` });
      if (req.method === 'GET') return json(res, 200, cob);
      if (req.method === 'DELETE') {
        if (!['PENDING', 'OVERDUE'].includes(cob.status)) return erro(res, 400, 'só cobranças pendentes podem ser removidas');
        cob.deleted = true; return json(res, 200, { deleted: true, id: cob.id });
      }
    }
    return erro(res, 404, 'rota não imitada pelo simulador');
  } catch (e) {
    return erro(res, 500, e.message);
  }
}).listen(PORTA, process.env.SIM_HOST || '127.0.0.1', () => console.log(`Simulador do Asaas em ${process.env.SIM_HOST || '127.0.0.1'}:${PORTA}`));
