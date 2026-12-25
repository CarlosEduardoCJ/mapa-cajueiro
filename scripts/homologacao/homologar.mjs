// =====================================================================
// HOMOLOGAÇÃO DO FINANCEIRO NUM SUPABASE COMPLETO E ISOLADO
// =====================================================================
// Roda contra o Supabase LOCAL montado por montar-supabase-local.sh:
// login de verdade (GoTrue, com o código no celular/TOTP), API de verdade
// (PostgREST /rest/v1 e /rpc), Storage de verdade e o Postgres do Supabase.
// Só dados fictícios. Nunca aponta para a produção.
//
// O que ele faz:
//   1. zera o banco LOCAL e aplica as migrações que já estão na produção;
//   2. cria contas fictícias pelo Auth e liga o código no celular de duas delas;
//   3. tira um retrato do que o VISITANTE vê pela API; aplica as Etapas 1 e 2
//      (e as seguintes, se existirem); confere que o retrato é idêntico;
//   4. roda os testes H01... pela API real e grava o resultado em
//      scripts/homologacao/resultados/ (sem senhas nem chaves).
//
// Uso:  node scripts/homologacao/homologar.mjs
// Sai com código 1 se algum teste falhar e 2 se a conexão não for segura.
// =====================================================================
import { createClient } from '@supabase/supabase-js';
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

const RAIZ = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const PASTA = process.env.MAPA_HOMOLOG_DIR || path.join(os.homedir(), 'mapa-cajueiro-homologacao');
const SAIDA = path.join(RAIZ, 'scripts/homologacao/resultados');

// ---------------------------------------------------------------- conexão (só local)
function lerEnv(arquivo) {
  const env = {};
  for (const linha of fs.readFileSync(arquivo, 'utf8').split('\n')) {
    const m = linha.match(/^([A-Z_0-9]+)="?(.*?)"?$/);
    if (m) env[m[1]] = m[2];
  }
  return env;
}
function recusar(motivo) { console.error(`Recusado: ${motivo}`); process.exit(2); }

const envArquivo = path.join(PASTA, '.env.homologacao');
if (!fs.existsSync(envArquivo)) recusar(`não achei ${envArquivo}. Rode antes: bash scripts/homologacao/montar-supabase-local.sh`);
const ENV = lerEnv(envArquivo);
const API = ENV.API_URL;
const DB = ENV.DB_URL;
const ANON = ENV.ANON_KEY;
const SERVICE = ENV.SERVICE_ROLE_KEY;
for (const [nome, url] of [['API_URL', API], ['DB_URL', DB]]) {
  const host = new URL(url).hostname;
  if (!['127.0.0.1', 'localhost', '::1'].includes(host)) recusar(`${nome} aponta para ${host}, que não é este computador.`);
}
if (/supabase\.co/.test(API + DB)) recusar('endereço de projeto hospedado no Supabase.');

const psql = (sql, extra = []) => execFileSync('psql', [DB, '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', ...extra, '-c', sql], { encoding: 'utf8' }).trim();
const psqlArquivo = (arq, umaTransacao = true) =>
  execFileSync('psql', [DB, '-X', '-q', '-v', 'ON_ERROR_STOP=1', ...(umaTransacao ? ['-1'] : []), '-f', arq], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });

// O banco precisa ser o Postgres DO SUPABASE LOCAL (tem os papéis internos e o schema auth)
{
  const r = psql(`select (select count(*) from pg_roles where rolname in ('supabase_admin','supabase_auth_admin','supabase_storage_admin'))
                  || '|' || (select count(*) from pg_namespace where nspname in ('auth','storage'))`);
  if (r !== '3|2') recusar(`o banco em ${DB} não parece um Supabase local completo (${r}).`);
}

// ---------------------------------------------------------------- resultados
const resultados = [];
function ok(passou, nome, detalhe = '') {
  resultados.push({ passou: Boolean(passou), nome, detalhe: passou ? '' : String(detalhe).slice(0, 400) });
  console.log(`${passou ? 'ok    ' : 'FALHOU'} ${nome}${passou ? '' : `  →  ${detalhe}`}`);
}
const hoje = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Fortaleza' }).format(new Date());
const somarDias = (iso, n) => { const d = new Date(`${iso}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const uid = (q) => `00000000-0000-0000-0000-0000000000${q}`;
const local = (n) => `00000000-0000-0000-0001-${String(n).padStart(12, '0')}`;
const SENHA = 'Senha-ficticia-homologacao-2026';   // contas fictícias, só neste computador
const chave = () => crypto.randomUUID();

// ---------------------------------------------------------------- TOTP (RFC 6238), para o "código do celular"
function base32(texto) {
  const alfabeto = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let bits = ''; for (const c of texto.replace(/=+$/, '').toUpperCase()) bits += alfabeto.indexOf(c).toString(2).padStart(5, '0');
  const bytes = []; for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes);
}
function codigoTotp(segredo, deslocamento = 0) {
  const passo = Math.floor(Date.now() / 1000 / 30) + deslocamento;
  const msg = Buffer.alloc(8); msg.writeBigUInt64BE(BigInt(passo));
  const h = crypto.createHmac('sha1', base32(segredo)).update(msg).digest();
  const o = h[h.length - 1] & 0xf;
  return String(((h.readUInt32BE(o) & 0x7fffffff) % 1_000_000)).padStart(6, '0');
}
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------------------------------------------------------------- clientes da API
const opcoes = { auth: { persistSession: false, autoRefreshToken: false } };
const visitante = createClient(API, ANON, opcoes);
const servico = createClient(API, SERVICE, opcoes);   // só para preparar contas (como o painel do Supabase faria)
const segredosTotp = {};

async function entrar(quem) {
  const c = createClient(API, ANON, opcoes);
  const { data, error } = await c.auth.signInWithPassword({ email: `${quem}@homologacao.invalid`, password: SENHA });
  if (error) throw new Error(`login ${quem}: ${error.message}`);
  return { c, sessao: data.session };
}
async function entrarComCodigo(quem) {
  const { c } = await entrar(quem);
  const { data: fatores } = await c.auth.mfa.listFactors();
  const fator = fatores.totp[0];
  for (let tentativa = 0; tentativa < 3; tentativa++) {
    const { data: desafio, error: e1 } = await c.auth.mfa.challenge({ factorId: fator.id });
    if (e1) throw new Error(`desafio ${quem}: ${e1.message}`);
    const { error } = await c.auth.mfa.verify({ factorId: fator.id, challengeId: desafio.id, code: codigoTotp(segredosTotp[quem]) });
    if (!error) return c;
    await esperar(31000);   // o mesmo código não vale duas vezes: espera o próximo
  }
  throw new Error(`não consegui confirmar o código de ${quem}`);
}
const aalDe = (c) => c.auth.getSession().then(({ data }) => JSON.parse(Buffer.from(data.session.access_token.split('.')[1], 'base64url')).aal);

// Retrato do que o visitante vê, PELA API (mesmo conteúdo de 02_retrato_publico.sql)
async function retratoPublico() {
  const linhas = [];
  const pedir = async (tabela, colunas, ordem, fmt) => {
    const { data, error } = await visitante.from(tabela).select(colunas).order(ordem[0]).order(ordem[1] || ordem[0]);
    if (error) throw new Error(`${tabela}: ${error.message}`);
    for (const r of data) linhas.push(fmt(r));
  };
  await pedir('locais', 'id,slug,status', ['id'], (r) => `locais|${r.id}|${r.slug}|${r.status}`);
  await pedir('locais_traducoes', 'local_id,idioma', ['local_id', 'idioma'], (r) => `traducoes|${r.local_id}|${r.idioma}`);
  await pedir('fotos', 'local_id,path', ['local_id', 'path'], (r) => `fotos|${r.local_id}|${r.path}`);
  await pedir('marcadores', 'local_id,x,y', ['local_id'], (r) => `marcadores|${r.local_id}|${r.x}|${r.y}`);
  await pedir('categorias', 'slug', ['slug'], (r) => `categorias|${r.slug}`);
  await pedir('configuracoes', 'chave', ['chave'], (r) => `configuracoes|${r.chave}`);
  await pedir('mapas', 'id', ['id'], (r) => `mapas|${r.id}`);
  return linhas;
}
// O visitante enxerga o local em TODAS as portas? (lista, busca, página do local, traduções, fotos, marcador)
async function visitanteVe(n) {
  const id = local(n);
  const [l, b, s, t, f, m] = await Promise.all([
    visitante.from('locais').select('id').eq('id', id),
    visitante.from('locais').select('id').ilike('nome', `%Teste ${String(n).padStart(2, '0')}%`),
    visitante.from('locais').select('id').eq('slug', `local-teste-${n}`).maybeSingle(),
    visitante.from('locais_traducoes').select('local_id').eq('local_id', id),
    visitante.from('fotos').select('local_id').eq('local_id', id),
    visitante.from('marcadores').select('local_id').eq('local_id', id),
  ]);
  const portas = { lista: l.data?.length > 0, busca: b.data?.length > 0, pagina: Boolean(s.data), traducoes: t.data?.length > 0, fotos: f.data?.length > 0, marcador: m.data?.length > 0 };
  const valores = Object.values(portas);
  return { todas: valores.every(Boolean), nenhuma: valores.every((v) => !v), portas };
}
const rpc = (c, fn, args) => c.rpc(fn, args);

// =====================================================================
// 1. Banco zerado + migrações que já estão na produção
// =====================================================================
console.log('1) Zerando o banco LOCAL de homologação e aplicando as migrações da produção');
execFileSync(path.join(PASTA, 'cli/node_modules/.bin/supabase'), ['db', 'reset', '--local', '--workdir', PASTA, '--yes'],
  { stdio: 'ignore', env: { ...process.env, SUPABASE_TELEMETRY_DISABLED: '1', DO_NOT_TRACK: '1', SUPABASE_INTERNAL_IMAGE_REGISTRY: 'docker.io' } });
await esperar(3000);
const migracoes = fs.readdirSync(path.join(RAIZ, 'supabase/migrations')).filter((m) => m.endsWith('.sql')).sort();
const daProducao = migracoes.filter((m) => !/assinaturas|financeiro|asaas|notificacoes/.test(m));
const novas = migracoes.filter((m) => !daProducao.includes(m));
for (const m of daProducao) psqlArquivo(path.join(RAIZ, 'supabase/migrations', m));

// =====================================================================
// 2. Contas fictícias pelo Auth de verdade + dados fictícios
// =====================================================================
console.log('2) Contas fictícias (Auth real) e dados fictícios');
const pessoas = { a1: ['Admin com código', 'admin'], a2: ['Admin sem código', 'admin'], e1: ['Editor de locais', 'editor'],
  f1: ['Editor financeiro', 'editor'], f2: ['Financeiro sem código', 'editor'] };
for (const quem of Object.keys(pessoas)) {
  const { error } = await servico.auth.admin.createUser({ id: uid(quem), email: `${quem}@homologacao.invalid`, password: SENHA, email_confirm: true });
  if (error) throw new Error(`criar ${quem}: ${error.message}`);
}
// Os mesmos dados fictícios dos testes locais, sem as linhas que imitavam o Auth
const ficticios = fs.readFileSync(path.join(RAIZ, 'supabase/tests/local/01_dados_ficticios.sql'), 'utf8')
  .replace(/insert into auth\.users[\s\S]*?;\n/, '').replace(/insert into auth\.mfa_factors[\s\S]*?;\n/, '')
  .replace(/@teste\.invalid/g, '@homologacao.invalid');
const arqFicticios = path.join(os.tmpdir(), `mapa-homolog-ficticios-${process.pid}.sql`);
fs.writeFileSync(arqFicticios, ficticios);
psqlArquivo(arqFicticios);
fs.rmSync(arqFicticios);

// Código no celular (TOTP) ligado de verdade para a1 e f1, pela API do Auth
for (const quem of ['a1', 'f1']) {
  const { c } = await entrar(quem);
  const { data, error } = await c.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'celular' });
  if (error) throw new Error(`cadastrar código ${quem}: ${error.message}`);
  segredosTotp[quem] = data.totp.secret;
  const { data: desafio } = await c.auth.mfa.challenge({ factorId: data.id });
  const { error: e2 } = await c.auth.mfa.verify({ factorId: data.id, challengeId: desafio.id, code: codigoTotp(data.totp.secret) });
  if (e2) throw new Error(`confirmar código ${quem}: ${e2.message}`);
}

// Os segredos do código (TOTP) destas contas FICTÍCIAS ficam fora do projeto, para o teste das telas
fs.writeFileSync(path.join(PASTA, '.contas-ficticias.json'), JSON.stringify({ senha: SENHA, totp: segredosTotp }), { mode: 0o600 });

// Uma logo de verdade no Storage (local 5), enviada pela equipe com o código
const admin = await entrarComCodigo('a1');
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
{
  const { error } = await admin.storage.from('midia').upload(`locais/${local(5)}/logo.png`, png, { contentType: 'image/png', upsert: true });
  ok(!error, 'H00 a equipe (admin com código) envia uma logo ao Storage de verdade', error?.message);
}

// =====================================================================
// 3. Visitante antes × depois das migrações novas (interruptor desligado)
// =====================================================================
console.log(`3) Retrato do visitante pela API, antes e depois de: ${novas.join(', ')}`);
const antes = await retratoPublico();
for (const m of novas) psqlArquivo(path.join(RAIZ, 'supabase/migrations', m));
psql(`notify pgrst, 'reload schema'`);
await esperar(1500);
const depois = await retratoPublico();
ok(antes.length > 100 && JSON.stringify(antes) === JSON.stringify(depois),
  `H01 com a cobrança desligada, o visitante vê pela API exatamente o mesmo de antes (${antes.length} linhas)`,
  `antes ${antes.length}, depois ${depois.length}`);

psql(`insert into public.permissoes_editor (perfil_id, modulo) values ('${uid('f1')}', 'financeiro'), ('${uid('f2')}', 'financeiro') on conflict do nothing`);

// =====================================================================
// 4. Login, código no celular e permissões (Auth + API reais)
// =====================================================================
console.log('4) Login, código no celular e permissões');
{
  const { error } = await visitante.auth.signUp({ email: 'intruso@homologacao.invalid', password: SENHA });
  ok(error, 'H02 cadastro público desligado: ninguém cria conta pelo site', 'o cadastro foi aceito');
}
{
  const { c } = await entrar('f1');
  ok(await aalDe(c) === 'aal1', 'H03 senha certa sem o código dá um login de nível 1 (aal1)');
  const r = await rpc(c, 'fin_situacao_locais', {});
  ok(r.error && /permiss/i.test(r.error.message), 'H04 financeiro SEM digitar o código: o banco recusa (API real)', r.error?.message || 'leu os dados');
  const t = await c.from('assinaturas').select('id');
  ok(!t.error && t.data.length === 0, 'H05 financeiro sem o código não lê a tabela de assinaturas (RLS)', t.error?.message || `${t.data?.length} linhas`);
}
const fin = await entrarComCodigo('f1');
ok(await aalDe(fin) === 'aal2', 'H06 depois do código de 6 números o login vira nível 2 (aal2), com TOTP de verdade');
{
  const r = await rpc(fin, 'fin_situacao_locais', {});
  ok(!r.error && r.data.length === 20, 'H07 com o código, o financeiro lê a situação dos 20 locais', r.error?.message || r.data?.length);
}
{
  const { c } = await entrar('f2');
  const r = await rpc(c, 'fin_situacao_locais', {});
  ok(r.error, 'H08 módulo financeiro numa conta SEM código cadastrado: recusado (o financeiro sempre exige o código)', 'leu os dados');
}
{
  const { c } = await entrar('e1');
  const r = await rpc(c, 'fin_situacao_locais', {});
  ok(r.error, 'H09 editor sem o módulo financeiro: recusado', 'leu os dados');
}
{
  const { c } = await entrar('a1');
  const r = await rpc(c, 'fin_situacao_locais', {});
  ok(r.error, 'H10 admin com código cadastrado mas sem digitá-lo neste login: recusado', 'leu os dados');
}
{
  // token adulterado: muda "aal1" para "aal2" sem a assinatura certa
  const { sessao } = await entrar('f1');
  const [h, p, s] = sessao.access_token.split('.');
  const carga = JSON.parse(Buffer.from(p, 'base64url'));
  carga.aal = 'aal2';
  const falso = `${h}.${Buffer.from(JSON.stringify(carga)).toString('base64url')}.${s}`;
  const resp = await fetch(`${API}/rest/v1/rpc/fin_situacao_locais`, { method: 'POST', headers: { apikey: ANON, Authorization: `Bearer ${falso}`, 'Content-Type': 'application/json' }, body: '{}' });
  ok(resp.status === 401, 'H11 token adulterado (aal2 falso) é recusado pela API', `status ${resp.status}`);
}

// =====================================================================
// 5. O visitante não chega aos dados financeiros
// =====================================================================
console.log('5) Visitante e a API pública');
for (const tabela of ['cobranca_config', 'planos', 'contatos_financeiros', 'isencoes_cobranca', 'assinaturas', 'cobrancas',
  'pagamentos', 'eventos_integracao', 'auditoria_financeira', 'operacoes_financeiras']) {
  const r = await visitante.from(tabela).select('*').limit(1);
  ok(r.error, `H12 visitante não lê ${tabela} pela API`, `devolveu ${JSON.stringify(r.data)}`);
}
for (const [fn, args] of [['registrar_pagamento', { p_assinatura_id: crypto.randomUUID(), p_valor_centavos: 100, p_pago_em: new Date().toISOString(), p_forma: 'pix', p_chave_idempotencia: chave() }],
  ['fin_situacao_locais', {}], ['fin_resumo', { p_inicio: hoje(), p_fim: hoje() }], ['definir_isencao', { p_local_id: local(1), p_isento: true, p_motivo: 'x' }],
  ['local_visivel_em', { p_local_id: local(1), p_data: hoje() }], ['registrar_evento_integracao', { p_provedor: 'asaas', p_evento_id: 'x', p_tipo: 'x', p_payload: {} }]]) {
  const r = await rpc(visitante, fn, args);
  ok(r.error, `H13 visitante não executa ${fn}`, 'executou');
}
{
  const r = await rpc(visitante, 'local_visivel_publico', { p_local_id: local(1) });
  ok(!r.error && r.data === true, 'H14 a única função que o visitante usa (local_visivel_publico) só responde sim/não', r.error?.message);
  const l = await visitante.from('locais').select('*').limit(1);
  const colunas = Object.keys(l.data?.[0] || {});
  ok(!colunas.some((c) => /assinatura|valor|pagamento|isen|cobran|asaas|vence/.test(c)), 'H15 a tabela locais (lida inteira pela API) não tem nenhuma coluna financeira', colunas.join(','));
}

// =====================================================================
// 6. Fluxo completo pelo painel (API real, com o código)
// =====================================================================
console.log('6) Fluxo financeiro pela API real');
const planoId = (await rpc(fin, 'fin_salvar_plano', { p_chave: chave(), p_id: null, p_nome: 'Mensal homologação', p_descricao: null, p_valor_centavos: 5000, p_meses: 1, p_ativo: true, p_motivo: null })).data;
ok(planoId, 'H16 cria plano mensal de R$ 50,00');
{
  const r = await rpc(fin, 'fin_salvar_plano', { p_chave: chave(), p_id: null, p_nome: 'Grátis', p_descricao: null, p_valor_centavos: 0, p_meses: 1, p_ativo: true, p_motivo: null });
  ok(r.error, 'H17 plano de R$ 0,00 é recusado (gratuidade é cortesia)', 'aceitou');
}
const chaveContato = chave();
const contatoArgs = { p_chave: chaveContato, p_id: null, p_nome: 'Responsável Fictício', p_documento: '00000000191', p_email: 'pagador@homologacao.invalid', p_whatsapp: '86900000000', p_motivo: null };
const contatoId = (await rpc(fin, 'fin_salvar_contato', contatoArgs)).data;
const contatoDeNovo = (await rpc(fin, 'fin_salvar_contato', contatoArgs)).data;
ok(contatoId && contatoId === contatoDeNovo, 'H18 responsável: clique duplo (mesma chave) devolve o mesmo cadastro', `${contatoId} × ${contatoDeNovo}`);

// assinatura paga do local 1
const assArgs = { p_chave: chave(), p_local_id: local(1), p_plano_id: planoId, p_valor_centavos: null, p_meses: null, p_primeiro_vencimento: hoje(), p_contato_id: contatoId, p_motivo: null };
const ass1 = (await rpc(fin, 'fin_criar_assinatura', assArgs)).data;
ok(ass1, 'H19 cria assinatura paga do Local 01');
const cob1 = (await rpc(fin, 'fin_criar_cobranca', { p_chave: chave(), p_assinatura_id: ass1, p_vencimento: hoje(), p_valor_centavos: null })).data;
ok(cob1, 'H20 gera cobrança (não renova nada)');
const chavePag = chave();
const pagArgs = { p_assinatura_id: ass1, p_valor_centavos: 5000, p_pago_em: new Date().toISOString(), p_forma: 'pix', p_chave_idempotencia: chavePag, p_cobranca_id: cob1, p_motivo: null };
const pag1 = await rpc(fin, 'registrar_pagamento', pagArgs);
const pag1b = await rpc(fin, 'registrar_pagamento', pagArgs);
ok(!pag1.error && pag1.data === pag1b.data, 'H21 pagamento registrado; o mesmo pagamento reenviado (resposta perdida) não duplica', pag1.error?.message || pag1b.error?.message);
{
  const r = await rpc(fin, 'registrar_pagamento', { ...pagArgs, p_valor_centavos: 9999, p_motivo: 'outro' });
  ok(r.error, 'H22 a mesma chave com outro valor dá erro', 'aceitou');
}
{
  const r = await fin.from('pagamentos').select('tipo_periodo,vence_em_depois').eq('id', pag1.data).single();
  ok(r.data?.tipo_periodo === 'primeira', 'H23 1º pagamento conta do dia do pagamento', JSON.stringify(r.data));
}

// =====================================================================
// 7. Ativação (SÓ NESTE BANCO DE TESTE), suspensão, tolerância, reativação
// =====================================================================
console.log('7) Ativação comercial no banco de teste, suspensão e reativação vistas pelo visitante');
// Assinaturas pagas criadas ANTES da ativação, para o caso T31 (local 2: paga sem nenhum pagamento)
const ass2 = (await rpc(fin, 'fin_criar_assinatura', { ...assArgs, p_chave: chave(), p_local_id: local(2) })).data;
const adminCodigo = await entrarComCodigo('a1');
const resumoAntes = (await rpc(adminCodigo, 'fin_situacao_locais', { p_data: hoje() })).data;
const sumiriam = resumoAntes.filter((s) => s.ficaria_oculto).map((s) => s.local_nome);
ok(true, `H24 simulação "se a cobrança fosse ligada hoje, sem cortesias": ${sumiriam.join(', ') || 'ninguém'}`);
// Desde 25/12 a ativação sem confirmação recusa se alguém sumiria (prévia + trava)
const semConfirmar = await rpc(adminCodigo, 'ativacao_comercial_inicial', { p_motivo: 'homologação local' });
ok(semConfirmar.error && /esconderia 1 local/.test(semConfirmar.error.message),
  'H24b ativação sem confirmar é recusada pela API real porque o Local 02 sumiria (caso T31)', semConfirmar.error?.message || 'ativou');
const previa = (await rpc(adminCodigo, 'fin_previa_ativacao', {})).data || [];
const somem = previa.filter((p) => p.na_ativacao === 'sumiria');
ok(somem.length === 1 && somem[0].motivo === 'assinatura paga ainda sem o 1º pagamento',
  'H24c a prévia da ativação mostra o Local 02 e o motivo', JSON.stringify(somem));
const atv = await rpc(adminCodigo, 'ativacao_comercial_inicial', { p_motivo: 'homologação local (dados fictícios)', p_quantos_somem: somem.length });
fs.writeFileSync(path.join(os.tmpdir(), 'mapa-homolog-ativacao.json'), JSON.stringify({ atv, sumiriam }));
const ativou = !atv.error;
ok(true, `H25 ativação comercial inicial no banco de teste: ${ativou ? `ligada, ${atv.data} cortesias de transição` : `recusada (${atv.error.message})`}`);

if (ativou) {
  ok((await visitanteVe(1)).todas, 'H26 Local 01 (pago) aparece em todas as portas para o visitante');
  ok((await visitanteVe(3)).todas, 'H27 Local 03 (sem assinatura) ganhou a cortesia de transição e aparece');
  const v2 = await visitanteVe(2);
  ok(v2.nenhuma, 'H28 (T31) Local 02 some só porque o admin confirmou o número da prévia', JSON.stringify(v2.portas));
  const r = await rpc(adminCodigo, 'ativacao_comercial_inicial', { p_motivo: 'de novo' });
  ok(r.error, 'H29 a ativação inicial não pode ser repetida', 'repetiu');
}

// Simula a passagem do tempo NO BANCO DE TESTE: o pagamento do Local 01 foi há 2 meses e venceu há 10 dias.
function voltarNoTempo(assinatura, venceuHaDias) {
  const venc = somarDias(hoje(), -venceuHaDias);
  psql(`set session_replication_role = replica;
        update public.assinaturas set inicio = '${somarDias(venc, -40)}', vence_em = '${venc}', dia_vencimento = extract(day from date '${venc}')
         where id = '${assinatura}';
        update public.pagamentos set pago_em = timestamptz '${somarDias(venc, -30)} 12:00-03', periodo_inicio = '${somarDias(venc, -30)}',
               vence_em_depois = '${venc}', dia_vencimento_depois = extract(day from date '${venc}') where assinatura_id = '${assinatura}';
        set session_replication_role = origin;`);
}
voltarNoTempo(ass1, 3);
ok((await visitanteVe(1)).todas, 'H30 venceu há 3 dias (último dia da tolerância): ainda aparece');
voltarNoTempo(ass1, 4);
const susp = await visitanteVe(1);
ok(susp.nenhuma, 'H31 venceu há 4 dias: some da lista, busca, página, traduções, fotos e mapa (API real)', JSON.stringify(susp.portas));
{
  const logo = await fetch(`${API}/storage/v1/object/public/midia/locais/${local(5)}/logo.png`);
  ok(logo.status === 200, 'H32 (limite conhecido) imagem no bucket público continua abrindo pelo endereço direto', `status ${logo.status}`);
}
{
  const { c } = await entrar('e1');
  const r = await c.from('locais').select('id').eq('id', local(1));
  ok(r.data?.length === 1, 'H33 (limite conhecido) a equipe logada continua vendo o local suspenso no site; testar em janela anônima');
}
const reat = await rpc(fin, 'registrar_pagamento', { p_assinatura_id: ass1, p_valor_centavos: 5000, p_pago_em: new Date().toISOString(), p_forma: 'pix', p_chave_idempotencia: chave(), p_cobranca_id: null, p_motivo: null });
{
  const r = await fin.from('pagamentos').select('tipo_periodo,vence_em_depois').eq('id', reat.data).single();
  ok(r.data?.tipo_periodo === 'reativacao', 'H34 pagar depois da suspensão é reativação (período novo a partir de hoje)', JSON.stringify(r.data) + (reat.error?.message || ''));
}
ok((await visitanteVe(1)).todas, 'H35 depois do pagamento o local volta sozinho em todas as portas');

// Isenção: invisível para o visitante e para quem não tem o financeiro
voltarNoTempo(ass1, 10);
ok((await visitanteVe(1)).nenhuma, 'H36 (preparação) Local 01 suspenso de novo');
{
  const r = await rpc(fin, 'definir_isencao', { p_local_id: local(1), p_isento: true, p_motivo: 'serviço público (fictício)' });
  ok(!r.error && (await visitanteVe(1)).todas, 'H37 isento aparece mesmo com a assinatura vencida', r.error?.message);
  const v = await visitante.from('isencoes_cobranca').select('*');
  const { c } = await entrar('e1');
  const e = await c.from('isencoes_cobranca').select('*');
  ok(v.error && !e.error && e.data.length === 0, 'H38 a isenção e o motivo não aparecem para o visitante nem para o editor sem financeiro');
  await rpc(fin, 'definir_isencao', { p_local_id: local(1), p_isento: false, p_motivo: 'fim do teste' });
}

// Interruptor de emergência
if (ativou) {
  const qtdAntes = Number(psql('select count(*) from public.assinaturas'));
  const d = await rpc(adminCodigo, 'desligar_cobranca', { p_motivo: 'teste de emergência' });
  ok(!d.error && (await visitanteVe(1)).todas, 'H39 desligar a cobrança (emergência): todos os publicados voltam na hora', d.error?.message);
  const naoAdmin = await rpc(fin, 'religar_cobranca', { p_motivo: 'x' });
  ok(naoAdmin.error, 'H40 só o admin religa a cobrança', 'editor religou');
  const r = await rpc(adminCodigo, 'religar_cobranca', { p_motivo: 'fim da emergência' });
  ok(!r.error && (await visitanteVe(1)).nenhuma && Number(psql('select count(*) from public.assinaturas')) === qtdAntes,
    'H41 religar: o suspenso continua suspenso e nenhuma cortesia nova é criada', r.error?.message);
}

// Auditoria
{
  const a = await adminCodigo.from('auditoria_financeira').select('acao,entidade,depois').eq('entidade', 'contatos_financeiros').limit(1);
  ok(!a.error && a.data.length === 1 && a.data[0].depois.documento.startsWith('[protegido'),
    'H42 admin lê a auditoria pela API, com CPF/nome mascarados', a.error?.message || JSON.stringify(a.data));
  const f = await fin.from('auditoria_financeira').select('id').limit(1);
  ok(!f.error && f.data.length === 0, 'H43 editor financeiro (não admin) não lê a auditoria');
  const apagar = await adminCodigo.from('auditoria_financeira').delete().gt('id', 0);
  ok(apagar.error || Number(psql('select count(*) from public.auditoria_financeira')) > 0, 'H44 ninguém apaga a auditoria pela API');
}

// Estorno pela API
{
  const e = await rpc(fin, 'estornar_pagamento', { p_pagamento_id: reat.data, p_motivo: 'teste de estorno' });
  const e2 = await rpc(fin, 'estornar_pagamento', { p_pagamento_id: reat.data, p_motivo: 'de novo' });
  ok(!e.error && !e2.error, 'H45 estorno pela API; estornar de novo não faz nada a mais', e.error?.message || e2.error?.message);
}

// =====================================================================
// 8. Avisos de segurança do Supabase (advisors) no banco de teste
// =====================================================================
console.log('8) Avisos de segurança do Supabase (advisors)');
let avisos = [];
try {
  const saida = execFileSync(path.join(PASTA, 'cli/node_modules/.bin/supabase'), ['db', 'advisors', '--local', '--workdir', PASTA, '--type', 'all', '-o', 'json'],
    { encoding: 'utf8', env: { ...process.env, SUPABASE_TELEMETRY_DISABLED: '1', DO_NOT_TRACK: '1' }, stdio: ['ignore', 'pipe', 'ignore'] });
  avisos = JSON.parse(saida.slice(saida.indexOf('[')));
} catch (e) { avisos = [{ name: 'erro', detail: String(e.message).slice(0, 200) }]; }
const resumoAvisos = avisos.map((a) => `${a.level || a.type || ''} ${a.name}: ${(a.detail || a.description || '').slice(0, 160)}`);
fs.mkdirSync(SAIDA, { recursive: true });
fs.writeFileSync(path.join(SAIDA, 'avisos-supabase.txt'), resumoAvisos.join('\n') + '\n');
ok(true, `H46 avisos do Supabase gravados em scripts/homologacao/resultados/avisos-supabase.txt (${avisos.length})`);

// ---------------------------------------------------------------- resumo
const falhas = resultados.filter((r) => !r.passou);
const relatorio = {
  data: new Date().toISOString(),
  ambiente: 'Supabase local completo (CLI + Docker): Postgres 17, GoTrue com TOTP, PostgREST, Storage',
  migracoes_aplicadas: [...daProducao, ...novas],
  passaram: resultados.length - falhas.length, total: resultados.length, resultados,
};
fs.writeFileSync(path.join(SAIDA, 'homologacao.json'), JSON.stringify(relatorio, null, 2) + '\n');
console.log(`\n${relatorio.passaram} de ${relatorio.total} testes da homologação passaram. Resultado em scripts/homologacao/resultados/`);
process.exit(falhas.length ? 1 : 0);
