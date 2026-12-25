// =====================================================================
// HOMOLOGAÇÃO DA ETAPA 3 (Asaas) NO SUPABASE COMPLETO, COM O SIMULADOR
// =====================================================================
// Roda DEPOIS de homologar.mjs (que deixa o banco local com todas as
// migrações e as contas fictícias). Sobe as Edge Functions de verdade
// (asaas-webhook, asaas-acoes, asaas-rotina) no Edge Runtime do Supabase
// local, apontando para o SIMULADOR do Asaas (simulador-asaas.mjs).
//
// O que NÃO é testado aqui: o Asaas Sandbox de verdade (falta a chave do
// Sandbox, que é do responsável). O simulador imita o formato da API.
//
// Uso:  node scripts/homologacao/homologar-asaas.mjs
// =====================================================================
import { createClient } from '@supabase/supabase-js';
import { execFileSync, spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { lerConfigAsaas, iguaisSemPressa, URL_SANDBOX } from '../../supabase/functions/_compartilhado/config.js';
import { chromium } from 'playwright';

const RAIZ = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const PASTA = process.env.MAPA_HOMOLOG_DIR || path.join(os.homedir(), 'mapa-cajueiro-homologacao');
const SAIDA = path.join(RAIZ, 'scripts/homologacao/resultados');
const SB = path.join(PASTA, 'cli/node_modules/.bin/supabase');
const env = Object.fromEntries(fs.readFileSync(path.join(PASTA, '.env.homologacao'), 'utf8').split('\n')
  .map((l) => l.match(/^([A-Z_0-9]+)="?(.*?)"?$/)).filter(Boolean).map((m) => [m[1], m[2]]));
for (const u of [env.API_URL, env.DB_URL]) {
  if (!['127.0.0.1', 'localhost'].includes(new URL(u).hostname)) { console.error('Recusado: endereço que não é deste computador.'); process.exit(2); }
}
const contas = JSON.parse(fs.readFileSync(path.join(PASTA, '.contas-ficticias.json'), 'utf8'));
const q = (sql) => execFileSync('psql', [env.DB_URL, '-X', '-q', '-At', '-c', sql], { encoding: 'utf8' }).trim();
if (q(`select count(*) from pg_proc where proname = 'integ_aplicar_pagamento'`) !== '1') {
  console.error('O banco de homologação não tem a migração do Asaas. Rode antes: node scripts/homologacao/homologar.mjs'); process.exit(2);
}
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));
const local = (n) => `00000000-0000-0000-0001-${String(n).padStart(12, '0')}`;
const resultados = [];
const ok = (passou, nome, detalhe = '') => {
  resultados.push({ passou: Boolean(passou), nome, detalhe: passou ? '' : String(detalhe).slice(0, 400) });
  console.log(`${passou ? 'ok    ' : 'FALHOU'} ${nome}${passou ? '' : `  →  ${detalhe}`}`);
};

// ---------------------------------------------------------------- simulador + Edge Functions
const projeto = path.basename(PASTA);
const gateway = execFileSync('docker', ['network', 'inspect', `supabase_network_${projeto}`, '-f', '{{(index .IPAM.Config 0).Gateway}}'], { encoding: 'utf8' }).trim();
const segredo = () => crypto.randomBytes(32).toString('base64url');
const WEBHOOK_TOKEN = segredo();
const ROTINA_TOKEN = segredo();
const CONTROLE = segredo();
const FUNCOES = `${env.API_URL}/functions/v1`;
const SIM = `http://${gateway}:54390`;

const sim = spawn(process.execPath, [path.join(RAIZ, 'scripts/homologacao/simulador-asaas.mjs')], {
  detached: true, stdio: 'ignore',
  env: { ...process.env, SIM_HOST: gateway, SIM_CONTROLE: CONTROLE, WEBHOOK_URL: `${FUNCOES}/asaas-webhook`, WEBHOOK_TOKEN },
});
fs.rmSync(path.join(PASTA, 'supabase/functions'), { recursive: true, force: true });
fs.cpSync(path.join(RAIZ, 'supabase/functions'), path.join(PASTA, 'supabase/functions'), { recursive: true });
const arqEnv = path.join(PASTA, '.env.funcoes');
fs.writeFileSync(arqEnv, [
  'ASAAS_AMBIENTE=simulador', `ASAAS_API_URL=${SIM}/v3`, 'ASAAS_API_KEY=$aact_hmlg_simulador_ficticio',
  `ASAAS_WEBHOOK_TOKEN=${WEBHOOK_TOKEN}`, `ROTINA_TOKEN=${ROTINA_TOKEN}`, 'SITE_ORIGENS=http://localhost:5197', '',
].join('\n'), { mode: 0o600 });
const funcoes = spawn(SB, ['functions', 'serve', '--workdir', PASTA, '--env-file', arqEnv, '--no-verify-jwt'], {
  detached: true, stdio: ['ignore', fs.openSync(path.join(os.tmpdir(), 'mapa-funcoes.log'), 'w'), fs.openSync(path.join(os.tmpdir(), 'mapa-funcoes.log'), 'a')],
  env: { ...process.env, SUPABASE_TELEMETRY_DISABLED: '1', DO_NOT_TRACK: '1' },
});
const encerrar = () => { for (const p of [sim, funcoes]) { try { process.kill(-p.pid); } catch { /* já saiu */ } } };
process.on('exit', encerrar);
for (let i = 0; i < 120; i++) {
  try { if ((await fetch(`${FUNCOES}/asaas-webhook`)).status === 405) break; } catch { /* subindo */ }
  await esperar(1000);
}

const controle = async (rota, corpo) => {
  const r = await fetch(`${SIM}/_teste/${rota}`, { method: corpo ? 'POST' : 'GET', headers: { 'x-simulador': CONTROLE, 'Content-Type': 'application/json' }, body: corpo ? JSON.stringify(corpo) : undefined });
  return r.json();
};
const webhook = (corpo, token = WEBHOOK_TOKEN, extra = {}) => fetch(`${FUNCOES}/asaas-webhook`, {
  method: 'POST', headers: { 'Content-Type': 'application/json', ...(token ? { 'asaas-access-token': token } : {}), ...extra },
  body: typeof corpo === 'string' ? corpo : JSON.stringify(corpo),
});
const rotina = (token = ROTINA_TOKEN) => fetch(`${FUNCOES}/asaas-rotina`, { method: 'POST', headers: { 'x-rotina-token': token } });

// ---------------------------------------------------------------- logins de verdade
const opcoes = { auth: { persistSession: false, autoRefreshToken: false } };
function base32(t) { const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'; let b = ''; for (const c of t.replace(/=+$/, '').toUpperCase()) b += a.indexOf(c).toString(2).padStart(5, '0'); const o = []; for (let i = 0; i + 8 <= b.length; i += 8) o.push(parseInt(b.slice(i, i + 8), 2)); return Buffer.from(o); }
function totp(s) { const m = Buffer.alloc(8); m.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30000))); const h = crypto.createHmac('sha1', base32(s)).update(m).digest(); const o = h[h.length - 1] & 0xf; return String((h.readUInt32BE(o) & 0x7fffffff) % 1e6).padStart(6, '0'); }
async function entrar(quem, comCodigo) {
  const c = createClient(env.API_URL, env.ANON_KEY, opcoes);
  const { error } = await c.auth.signInWithPassword({ email: `${quem}@homologacao.invalid`, password: contas.senha });
  if (error) throw error;
  if (comCodigo) {
    const { data: f } = await c.auth.mfa.listFactors();
    for (let i = 0; i < 3; i++) {
      const { data: d } = await c.auth.mfa.challenge({ factorId: f.totp[0].id });
      const { error: e } = await c.auth.mfa.verify({ factorId: f.totp[0].id, challengeId: d.id, code: totp(contas.totp[quem]) });
      if (!e) break; await esperar(31000);
    }
  }
  const { data } = await c.auth.getSession();
  return { c, token: data.session.access_token };
}
const acao = (token, corpo) => fetch(`${FUNCOES}/asaas-acoes`, {
  method: 'POST', headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}`, apikey: env.ANON_KEY } : {}) },
  body: JSON.stringify(corpo),
});
const visitante = createClient(env.API_URL, env.ANON_KEY, opcoes);
async function visitanteVe(n) {
  const id = local(n);
  const r = await Promise.all([visitante.from('locais').select('id').eq('id', id), visitante.from('marcadores').select('local_id').eq('local_id', id),
    visitante.from('fotos').select('local_id').eq('local_id', id), visitante.from('locais_traducoes').select('local_id').eq('local_id', id)]);
  const v = r.map((x) => (x.data?.length || 0) > 0);
  return { todas: v.every(Boolean), nenhuma: v.every((x) => !x) };
}
const pagamentosDe = (ass) => q(`select count(*) || '|' || count(*) filter (where origem = 'asaas' and estornado_em is null) from public.pagamentos where assinatura_id = '${ass}'`);
const esperarEvento = async (eventoId) => {
  for (let i = 0; i < 40; i++) {
    const e = q(`select estado || '|' || coalesce(resultado, '') from public.eventos_integracao where evento_id = '${eventoId}'`);
    if (e && !e.startsWith('pendente')) return e;
    await esperar(500);
  }
  return q(`select estado || '|' || coalesce(resultado, '') from public.eventos_integracao where evento_id = '${eventoId}'`);
};

try {
  // =================================================================== proteções da configuração (sem rede)
  const lanca = (f) => { try { f(); return false; } catch { return true; } };
  ok(lerConfigAsaas({ ASAAS_API_KEY: '$aact_hmlg_x' }).url === URL_SANDBOX, 'G1 sem ambiente configurado, vale o Sandbox (sem dinheiro real)');
  ok(lanca(() => lerConfigAsaas({ ASAAS_AMBIENTE: 'producao', ASAAS_API_KEY: '$aact_prod_x' })), 'G2 produção sem a autorização ASAAS_PERMITIR_PRODUCAO=sim é recusada');
  ok(lanca(() => lerConfigAsaas({ ASAAS_AMBIENTE: 'sandbox', ASAAS_API_KEY: '$aact_prod_x' })), 'G3 Sandbox com chave de produção é recusado');
  ok(lanca(() => lerConfigAsaas({ ASAAS_AMBIENTE: 'producao', ASAAS_PERMITIR_PRODUCAO: 'sim', ASAAS_API_KEY: '$aact_hmlg_x' })), 'G4 produção com chave de Sandbox é recusada');
  ok(lanca(() => lerConfigAsaas({ ASAAS_AMBIENTE: 'simulador', ASAAS_API_URL: 'https://api.asaas.com/v3', ASAAS_API_KEY: 'x' })), 'G5 o "simulador" não aceita o endereço do Asaas de verdade');
  ok(lanca(() => lerConfigAsaas({})), 'G6 sem chave, nada é enviado');
  ok(!iguaisSemPressa('abc', 'abd') && iguaisSemPressa('abc', 'abc'), 'G7 comparação do token sem vazar pelo tempo');

  // =================================================================== webhook: quem pode falar
  ok((await fetch(`${FUNCOES}/asaas-webhook`)).status === 405, 'W1 webhook só aceita POST');
  ok((await webhook({ id: 'evt_x', event: 'PAYMENT_RECEIVED' }, null)).status === 401, 'W2 aviso sem o token é recusado');
  ok((await webhook({ id: 'evt_x', event: 'PAYMENT_RECEIVED' }, 'token-errado-'.repeat(4))).status === 401, 'W3 aviso com token errado é recusado');
  ok((await webhook('{"id":"evt_grande","event":"PAYMENT_RECEIVED","x":"' + 'a'.repeat(70000) + '"}')).status === 413, 'W4 aviso grande demais é recusado');
  ok((await webhook('isto não é json')).status === 400, 'W5 aviso que não é JSON é recusado');
  ok(q(`select count(*) from public.eventos_integracao where evento_id in ('evt_x', 'evt_grande')`) === '0', 'W6 nenhum aviso recusado foi guardado');

  // =================================================================== painel: quem pode pedir
  const f1 = await entrar('f1', true);
  const f2 = await entrar('f2', false);
  const e1 = await entrar('e1', false);
  const ass1 = q(`select id from public.assinaturas where local_id = '${local(1)}' and cancelada_em is null and tipo = 'paga'`);
  const contato = q(`select contato_id from public.assinaturas where id = '${ass1}'`);
  const novaCobranca = async (ass, venc) => (await f1.c.rpc('fin_criar_cobranca', { p_chave: crypto.randomUUID(), p_assinatura_id: ass, p_vencimento: venc || q('select public.data_cobranca(now())'), p_valor_centavos: null })).data;
  const cob1 = await novaCobranca(ass1);
  ok((await acao(null, { acao: 'enviar_cobranca', cobranca_id: cob1 })).status === 401, 'A1 sem login, a função do painel recusa');
  ok((await acao(f2.token, { acao: 'enviar_cobranca', cobranca_id: cob1 })).status === 403, 'A2 com o módulo mas sem o código (aal1): recusa');
  ok((await acao(e1.token, { acao: 'enviar_cobranca', cobranca_id: cob1 })).status === 403, 'A3 editor sem o financeiro: recusa');
  ok(q(`select count(*) from public.cobrancas where id = '${cob1}' and asaas_payment_id is not null`) === '0', 'A4 as recusas não mandaram nada ao Asaas');

  const env1 = await (await acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob1 })).json();
  const est1 = await controle('estado');
  const pay1 = q(`select asaas_payment_id from public.cobrancas where id = '${cob1}'`);
  const noSim = est1.cobrancas.find((c) => c.id === pay1);
  ok(env1.ok && env1.link_pagamento && noSim?.externalReference === cob1 && noSim.value === 50,
    'A5 financeiro com código envia a cobrança: o Asaas recebe valor, vencimento e a referência certa; volta o link oficial', JSON.stringify(env1));
  ok(est1.clientes.length === 1 && est1.clientes[0].notificationDisabled === true && q(`select asaas_customer_id is not null from public.contatos_financeiros where id = '${contato}'`) === 't',
    'A6 o responsável vira cliente no Asaas uma vez, com os avisos do Asaas desligados (os avisos são da Etapa 4)');
  ok(q(`select pix_copia_cola like '000201%' from public.cobrancas where id = '${cob1}'`) === 't', 'A7 o Pix copia e cola fica guardado na cobrança');
  const env1b = await (await acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob1 })).json();
  ok(env1b.ja_enviada && (await controle('estado')).cobrancas.length === 1, 'A8 enviar de novo não cria outra cobrança no Asaas');
  // clique duplo de verdade: dois envios ao mesmo tempo
  const nova9 = await f1.c.rpc('fin_criar_assinatura', { p_chave: crypto.randomUUID(), p_local_id: local(9), p_plano_id: null, p_valor_centavos: 6000,
    p_meses: 1, p_primeiro_vencimento: q('select public.data_cobranca(now())'), p_contato_id: contato, p_motivo: null });
  const ass9 = nova9.data;
  if (!ass9) throw new Error(`preparação do Local 09: ${nova9.error?.message}`);
  const cob9 = await novaCobranca(ass9);
  await Promise.all([acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob9 }), acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob9 })]);
  ok((await controle('estado')).cobrancas.filter((c) => c.externalReference === cob9).length === 1, 'A9 dois envios ao mesmo tempo (clique duplo): uma cobrança só no Asaas');

  // =================================================================== pagamentos pelo webhook
  ok((await visitanteVe(1)).nenhuma, 'P0 (preparação) o Local 01 está suspenso para o visitante');
  let r = await (await controle('aviso', { id: pay1, evento: 'PAYMENT_RECEIVED', evento_id: 'evt_falso_1' }));
  ok(r.status === 200 && (await esperarEvento('evt_falso_1')).endsWith('|atualizada') && pagamentosDe(ass1).endsWith('|0'),
    'P1 aviso "pago" com token certo, mas o Asaas diz que NÃO foi pago: nada é liberado', JSON.stringify(r));
  await controle('pagar', { id: pay1 });
  r = await controle('aviso', { id: pay1, evento: 'PAYMENT_RECEIVED', evento_id: 'evt_pago_1' });
  ok((await esperarEvento('evt_pago_1')) === 'processado|pago', 'P2 pagamento confirmado pela API: registrado');
  ok((await visitanteVe(1)).todas, 'P3 o Local 01 volta para o visitante sozinho (lista, mapa, fotos, traduções)');
  r = await controle('aviso', { id: pay1, evento: 'PAYMENT_RECEIVED', evento_id: 'evt_pago_1' });
  ok(r.status === 200 && JSON.parse(r.corpo).repetido === true, 'P4 o mesmo aviso reenviado é reconhecido como repetido');
  await controle('aviso', { id: pay1, evento: 'PAYMENT_CONFIRMED', evento_id: 'evt_pago_1b' });
  ok((await esperarEvento('evt_pago_1b')) === 'processado|ja_registrado' && pagamentosDe(ass1).endsWith('|1'), 'P5 CONFIRMED depois de RECEIVED (outro aviso): conta uma vez só');
  await controle('estornar', { id: pay1 });
  await controle('aviso', { id: pay1, evento: 'PAYMENT_REFUNDED', evento_id: 'evt_estorno_1' });
  ok((await esperarEvento('evt_estorno_1')) === 'processado|estornado' && (await visitanteVe(1)).nenhuma, 'P6 estorno no Asaas: o pagamento é estornado e o local volta a ficar suspenso');

  // valor diferente
  const ass10 = q(`select id from public.assinaturas where local_id = '${local(1)}' and cancelada_em is null and tipo = 'paga'`);
  const cob1b = await novaCobranca(ass10);
  await acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob1b });
  const pay1b = q(`select asaas_payment_id from public.cobrancas where id = '${cob1b}'`);
  await controle('pagar', { id: pay1b, valor: 1 });
  await controle('aviso', { id: pay1b, evento: 'PAYMENT_RECEIVED', evento_id: 'evt_valor_1' });
  ok((await esperarEvento('evt_valor_1')) === 'revisao|revisao' && (await visitanteVe(1)).nenhuma
    && q(`select count(*) from public.pendencias_integracao where tipo = 'valor_diferente' and asaas_payment_id = '${pay1b}'`) === '1',
    'V1 pago com valor diferente: NÃO libera e abre pendência para uma pessoa');

  // =================================================================== falhas e nova tentativa
  const cob9b = cob9;
  const pay9 = q(`select asaas_payment_id from public.cobrancas where id = '${cob9b}'`);
  await controle('pagar', { id: pay9 });
  await controle('falhar', { vezes: 1, status: 500 });
  await controle('aviso', { id: pay9, evento: 'PAYMENT_RECEIVED', evento_id: 'evt_falha_9' });
  ok((await esperarEvento('evt_falha_9')).startsWith('erro|'), 'F1 API do Asaas fora do ar ao conferir: o aviso fica "erro" (guardado para tentar de novo)');
  q(`update public.eventos_integracao set proxima_tentativa = now() - interval '1 second' where evento_id = 'evt_falha_9'`);   // só no banco de teste
  await controle('demorar', { vezes: 1, ms: 12000 });
  let rot = await (await rotina()).json();
  ok(q(`select estado from public.eventos_integracao where evento_id = 'evt_falha_9'`) === 'erro'
    && q(`select tentativas from public.eventos_integracao where evento_id = 'evt_falha_9'`) === '2', 'F2 Asaas demorou mais que o limite: a tentativa conta e a espera cresce', JSON.stringify(rot));
  q(`update public.eventos_integracao set proxima_tentativa = now() - interval '1 second' where evento_id = 'evt_falha_9'`);
  rot = await (await rotina()).json();
  ok(q(`select estado || '|' || resultado from public.eventos_integracao where evento_id = 'evt_falha_9'`) === 'processado|ja_registrado'
    || q(`select estado || '|' || resultado from public.eventos_integracao where evento_id = 'evt_falha_9'`) === 'processado|pago',
    'F3 a rotina reprocessa o aviso e o pagamento entra uma vez', JSON.stringify(rot));
  ok(pagamentosDe(ass9).endsWith('|1'), 'F4 um pagamento só, mesmo com falha, demora e conciliação');

  // =================================================================== rotina
  ok((await rotina('errado'.repeat(8))).status === 401 && (await fetch(`${FUNCOES}/asaas-rotina`, { method: 'POST' })).status === 401, 'R1 a rotina recusa quem não tem o token');
  // aviso perdido: pagou no Asaas e o webhook nunca chegou
  const cob1c = await novaCobranca(ass1);
  q(`update public.cobrancas set status = 'cancelada' where id = '${cob1b}'`);   // a de valor errado foi tratada à mão (teste)
  await acao(f1.token, { acao: 'enviar_cobranca', cobranca_id: cob1c });
  const pay1c = q(`select asaas_payment_id from public.cobrancas where id = '${cob1c}'`);
  await controle('pagar', { id: pay1c, forma: 'BOLETO', status: 'CONFIRMED' });
  rot = await (await rotina()).json();
  ok(q(`select count(*) from public.pagamentos where chave_idempotencia = 'asaas:${pay1c}' and forma = 'boleto'`) === '1' && (await visitanteVe(1)).todas,
    'R2 aviso perdido: a conciliação diária acha o pagamento na API e reativa o local', JSON.stringify(rot));
  // ciclo: assinatura que vence em 5 dias, com responsável, sem cobrança → a rotina gera e envia
  q(`update public.assinaturas set vence_em = public.data_cobranca(now()) + 5 where id = '${ass9}'`);   // passagem do tempo (teste)
  const antes = (await controle('estado')).cobrancas.length;
  rot = await (await rotina()).json();
  const geradaCiclo = q(`select count(*) from public.cobrancas where assinatura_id = '${ass9}' and vencimento = public.data_cobranca(now()) + 5 and asaas_payment_id is not null`);
  ok(rot.geradas >= 1 && geradaCiclo === '1' && (await controle('estado')).cobrancas.length === antes + 1, 'R3 a rotina gera a cobrança do próximo ciclo e manda ao Asaas', JSON.stringify(rot));
  rot = await (await rotina()).json();
  ok(rot.geradas === 0 && q(`select count(*) from public.cobrancas where assinatura_id = '${ass9}' and vencimento = public.data_cobranca(now()) + 5`) === '1',
    'R4 rodar a rotina de novo não gera o mesmo ciclo duas vezes');
  // cancelou a assinatura aqui: a cobrança pendente é apagada no Asaas
  const payCiclo = q(`select asaas_payment_id from public.cobrancas where assinatura_id = '${ass9}' and vencimento = public.data_cobranca(now()) + 5`);
  await f1.c.rpc('cancelar_assinatura', { p_assinatura_id: ass9, p_motivo: 'teste: comerciante desistiu' });
  rot = await (await rotina()).json();
  ok((await controle('estado')).cobrancas.find((c) => c.id === payCiclo)?.deleted === true, 'R5 assinatura cancelada: a cobrança que esperava pagamento é apagada no Asaas', JSON.stringify(rot));

  // =================================================================== telas do painel com o Asaas (login de verdade)
  {
    const PORTA = 5197;
    const site = spawn('npx', ['vite', '--port', String(PORTA), '--strictPort'], { cwd: RAIZ, detached: true, stdio: 'ignore',
      env: { ...process.env, VITE_SUPABASE_URL: env.API_URL, VITE_SUPABASE_PUBLISHABLE_KEY: env.PUBLISHABLE_KEY || env.ANON_KEY,
             VITE_FINANCEIRO_HABILITADO: 'sim', VITE_ASAAS_HABILITADO: 'sim', VITE_AVISOS_HABILITADO: 'sim' } });
    process.on('exit', () => { try { process.kill(-site.pid); } catch { /* já saiu */ } });
    for (let i = 0; i < 60; i++) { try { if ((await fetch(`http://localhost:${PORTA}`)).ok) break; } catch { /* subindo */ } await esperar(500); }
    const navegador = process.env.CHROME_CDP ? await chromium.connectOverCDP(process.env.CHROME_CDP) : await chromium.launch();
    try {
      const ctx = await navegador.newContext({ viewport: { width: 1280, height: 900 } });
      const p = await ctx.newPage();
      await p.goto(`http://localhost:${PORTA}/admin/login`);
      await p.locator('input[type=email]').fill('f1@homologacao.invalid');
      await p.locator('input[type=password]').fill(contas.senha);
      await p.locator('button[type=submit]').click();
      await p.getByText('Código de acesso').waitFor();
      for (let i = 0; i < 3; i++) {
        await p.getByPlaceholder('000000').fill(totp(contas.totp.f1));
        await p.locator('button[type=submit]').click();
        if (await p.getByText('Código de acesso').waitFor({ state: 'detached', timeout: 8000 }).then(() => true).catch(() => false)) break;
        await p.waitForTimeout(31000);
      }
      // uma cobrança nova, ainda fora do Asaas, para enviar pela tela
      const ass1b = q(`select id from public.assinaturas where local_id = '${local(1)}' and cancelada_em is null and tipo = 'paga'`);
      const cobTela = await novaCobranca(ass1b, q(`select public.data_cobranca(now()) + 20`));
      await p.goto(`http://localhost:${PORTA}/admin/financeiro/cobrancas`);
      await p.getByRole('button', { name: 'Enviar ao Asaas' }).first().waitFor();
      await p.getByRole('button', { name: 'Enviar ao Asaas' }).first().dblclick();
      await p.locator('.aviso-ok', { hasText: 'está no Asaas' }).first().waitFor({ timeout: 20000 });
      ok(q(`select asaas_payment_id is not null from public.cobrancas where id = '${cobTela}'`) === 't'
         && (await controle('estado')).cobrancas.filter((c) => c.externalReference === cobTela).length === 1,
        'T1 pela tela (login com código), "Enviar ao Asaas" com clique duplo cria UMA cobrança e mostra o link');
      ok(await p.getByRole('link', { name: 'Link de pagamento' }).first().isVisible(), 'T2 a lista de cobranças mostra o link oficial de pagamento');
      await p.screenshot({ path: path.join(SAIDA, 'capturas', 'hm-05-cobrancas-asaas.png'), fullPage: true });
      await p.goto(`http://localhost:${PORTA}/admin/financeiro`);
      await p.getByText('Pendências da integração com o Asaas').waitFor({ timeout: 15000 });
      ok(await p.getByText('Valor pago diferente do cobrado').first().isVisible(), 'T3 o resumo mostra as pendências da integração (ex.: valor diferente)');
      await p.screenshot({ path: path.join(SAIDA, 'capturas', 'hm-06-pendencias.png'), fullPage: true });
      await p.getByRole('button', { name: 'Resolver' }).first().click();
      await p.getByLabel('O que foi feito (obrigatório)').fill('teste: conferido no simulador');
      await p.getByRole('button', { name: 'Marcar como resolvida' }).click();
      await p.locator('.aviso-ok', { hasText: 'Pendência marcada como resolvida.' }).waitFor();
      ok(q(`select count(*) from public.pendencias_integracao where resolucao = 'teste: conferido no simulador'`) === '1', 'T4 resolver a pendência pela tela grava quem e o quê');
      // Etapa 4: autorização do WhatsApp e simulação dos avisos, pela tela
      await p.goto(`http://localhost:${PORTA}/admin/financeiro/responsaveis`);
      await p.getByRole('button', { name: 'Registrar autorização' }).first().click();
      await p.getByLabel('Como autorizou (obrigatório)').fill('teste: autorizou por escrito');
      await p.getByRole('button', { name: 'Confirmar' }).click();
      await p.locator('.aviso-ok', { hasText: 'Autorização registrada.' }).waitFor();
      ok(q(`select aceita_whatsapp from public.contatos_financeiros where id = '${contato}'`) === 't', 'T5 a autorização do WhatsApp é registrada pela tela, com o motivo');
      await p.goto(`http://localhost:${PORTA}/admin/financeiro/configuracoes`);
      await p.getByText('Avisos por WhatsApp').waitFor();
      await p.getByText('Pagamento confirmado').first().waitFor({ timeout: 10000 }).catch(() => {});
      ok(await p.getByText('Pagamento confirmado').first().isVisible(), 'T6 a simulação mostra o aviso de pagamento de hoje, com o texto');
      await p.screenshot({ path: path.join(SAIDA, 'capturas', 'hm-07-avisos.png'), fullPage: true });
      await ctx.close();
    } finally {
      await navegador.close().catch(() => {});
      try { process.kill(-site.pid); } catch { /* já saiu */ }
    }
  }

  // =================================================================== Etapa 4: rotina de avisos (simulação)
  if (q(`select count(*) from pg_proc where proname = 'integ_gerar_notificacoes'`) === '1') {
    const avisos = (token = ROTINA_TOKEN) => fetch(`${FUNCOES}/avisos-rotina`, { method: 'POST', headers: { 'x-rotina-token': token } });
    ok((await avisos('x'.repeat(40))).status === 401, 'N1 a rotina de avisos recusa quem não tem o token');
    const a1 = await entrar('a1', true);
    let rr = await a1.c.rpc('fin_configurar_notificacoes', { p_ativa: true, p_canal: 'simulacao', p_limite_diario: 50, p_limite_mensal: 1000, p_motivo: 'homologação: simulação' });
    ok(!rr.error, 'N2 o admin liga os avisos em SIMULAÇÃO', rr.error?.message);
    let res = await (await avisos()).json();
    ok(res.geradas >= 1 && res.simuladas >= 1 && res.enviadas === 0 && q(`select count(*) from public.notificacoes where estado = 'simulada'`) === String(res.simuladas),
      'N3 a rotina gera os avisos de hoje e só SIMULA (nada é enviado)', JSON.stringify(res));
    res = await (await avisos()).json();
    ok(res.geradas === 0 && res.simuladas === 0, 'N4 rodar de novo não repete nenhum aviso', JSON.stringify(res));
    // canal oficial sem a autorização: nada sai, fica registrado o motivo
    rr = await a1.c.rpc('fin_configurar_notificacoes', { p_ativa: true, p_canal: 'whatsapp_cloud', p_limite_diario: 50, p_limite_mensal: 1000, p_motivo: 'homologação: trava do envio real' });
    const assL1 = q(`select id from public.assinaturas where local_id = '${local(1)}' and cancelada_em is null and tipo = 'paga'`);
    await f1.c.rpc('registrar_pagamento', { p_assinatura_id: assL1, p_valor_centavos: 5000, p_pago_em: new Date().toISOString(), p_forma: 'dinheiro', p_chave_idempotencia: crypto.randomUUID(), p_cobranca_id: null, p_motivo: null });
    res = await (await avisos()).json();
    ok(res.enviadas === 0 && res.falharam === 1 && res.erros.some((e) => /envio real bloqueado/.test(e)),
      'N5 canal oficial sem WHATSAPP_PERMITIR_ENVIO=sim: NADA sai e o motivo fica registrado', JSON.stringify(res));
    await a1.c.rpc('fin_configurar_notificacoes', { p_ativa: false, p_canal: 'simulacao', p_limite_diario: 50, p_limite_mensal: 1000, p_motivo: 'homologação: fim' });
  }

  // =================================================================== segredos
  let versionado = '';
  try {   // procura também nos arquivos ainda não versionados; "nada achado" faz o git sair com código 1
    versionado = execFileSync('git', ['-C', RAIZ, 'grep', '--untracked', '-n', '-I', '-E', '\\$aact_(prod|hmlg)_[A-Za-z0-9]{10,}'], { encoding: 'utf8' }).trim();
  } catch (e) { if (e.status !== 1) throw e; }
  ok(versionado.split('\n').every((l) => /simulador_ficticio|aact_hmlg_x|aact_prod_x/.test(l) || l === ''), 'S1 nenhuma chave do Asaas no Git (só as fictícias dos testes)', versionado);
} catch (e) {
  ok(false, 'erro inesperado', e.stack || e.message);
} finally {
  encerrar();
}

const falhas = resultados.filter((x) => !x.passou);
fs.mkdirSync(SAIDA, { recursive: true });
fs.writeFileSync(path.join(SAIDA, 'homologacao-asaas.json'), JSON.stringify({ data: new Date().toISOString(),
  ambiente: 'Supabase local completo + Edge Functions reais + SIMULADOR do Asaas (não é o Sandbox)',
  passaram: resultados.length - falhas.length, total: resultados.length, resultados }, null, 2) + '\n');
console.log(`\n${resultados.length - falhas.length} de ${resultados.length} testes da integração com o Asaas (simulador) passaram.`);
process.exit(falhas.length ? 1 : 0);
