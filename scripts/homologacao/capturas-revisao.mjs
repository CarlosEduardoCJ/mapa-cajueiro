// =====================================================================
// CAPTURAS PARA A REVISÃO VISUAL (Ana Júlia)
// =====================================================================
// Roda DEPOIS de homologar.mjs e homologar-asaas.mjs (o banco local fica com
// cobranças, pendências e avisos fictícios). Entra como admin fictício com
// senha + código e fotografa cada tela do Financeiro no computador e no
// celular, com o Asaas e os avisos ligados NA TELA (o envio continua em
// simulação). Junta tudo num PDF em resultados/capturas/revisao/.
// Uso: CHROME_CDP=http://127.0.0.1:9222 node scripts/homologacao/capturas-revisao.mjs
// =====================================================================
import { chromium } from 'playwright';
import { execFileSync, spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const RAIZ = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const PASTA = process.env.MAPA_HOMOLOG_DIR || path.join(os.homedir(), 'mapa-cajueiro-homologacao');
const SAIDA = path.join(RAIZ, 'scripts/homologacao/resultados');
const CAPTURAS = path.join(SAIDA, 'capturas', 'revisao');
fs.mkdirSync(CAPTURAS, { recursive: true });
const PORTA = 5198;
const SITE = `http://localhost:${PORTA}`;

const env = Object.fromEntries(fs.readFileSync(path.join(PASTA, '.env.homologacao'), 'utf8').split('\n')
  .map((l) => l.match(/^([A-Z_0-9]+)="?(.*?)"?$/)).filter(Boolean).map((m) => [m[1], m[2]]));
for (const u of [env.API_URL, env.DB_URL]) {
  if (!['127.0.0.1', 'localhost'].includes(new URL(u).hostname)) { console.error('Recusado: endereço que não é deste computador.'); process.exit(2); }
}
const contas = JSON.parse(fs.readFileSync(path.join(PASTA, '.contas-ficticias.json'), 'utf8'));
const q = (sql) => execFileSync('psql', [env.DB_URL, '-X', '-q', '-At', '-c', sql], { encoding: 'utf8' }).trim();
const local = (n) => `00000000-0000-0000-0001-${String(n).padStart(12, '0')}`;

function base32(t) {
  const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'; let bits = '';
  for (const c of t.replace(/=+$/, '').toUpperCase()) bits += a.indexOf(c).toString(2).padStart(5, '0');
  const b = []; for (let i = 0; i + 8 <= bits.length; i += 8) b.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(b);
}
function totp(segredo) {
  const msg = Buffer.alloc(8); msg.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30000)));
  const h = crypto.createHmac('sha1', base32(segredo)).update(msg).digest(); const o = h[h.length - 1] & 0xf;
  return String((h.readUInt32BE(o) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

const resultados = [];
const ok = (passou, nome, detalhe = '') => {
  resultados.push({ passou: Boolean(passou), nome, detalhe: passou ? '' : String(detalhe).slice(0, 300) });
  console.log(`${passou ? 'ok    ' : 'FALHOU'} ${nome}${passou ? '' : `  →  ${detalhe}`}`);
};

// Site de desenvolvimento apontando SÓ para o Supabase local (sem nenhuma chave da produção)
const site = spawn('npx', ['vite', '--port', String(PORTA), '--strictPort'], {
  cwd: RAIZ, detached: true, stdio: 'ignore',
  env: { ...process.env, VITE_SUPABASE_URL: env.API_URL, VITE_SUPABASE_PUBLISHABLE_KEY: env.PUBLISHABLE_KEY || env.ANON_KEY, VITE_FINANCEIRO_HABILITADO: 'sim', VITE_ASAAS_HABILITADO: 'sim', VITE_AVISOS_HABILITADO: 'sim' },
});
const encerrar = () => { try { process.kill(-site.pid); } catch { /* já saiu */ } };
process.on('exit', encerrar);
for (let i = 0; i < 60; i++) { try { if ((await fetch(SITE)).ok) break; } catch { /* subindo */ } await new Promise((r) => setTimeout(r, 500)); }

const navegador = process.env.CHROME_CDP ? await chromium.connectOverCDP(process.env.CHROME_CDP) : await chromium.launch();
async function entrar(quem, { comCodigo }) {
  const ctx = await navegador.newContext({ viewport: { width: 1280, height: 900 } });
  const pagina = await ctx.newPage();
  await pagina.goto(`${SITE}/admin/login`);
  await pagina.locator('input[type=email]').fill(`${quem}@homologacao.invalid`);
  await pagina.locator('input[type=password]').fill(contas.senha);
  await pagina.locator('button[type=submit]').click();
  if (comCodigo) {
    await pagina.getByText('Código de acesso').waitFor();
    // o mesmo código não vale duas vezes: se recusar, espera o próximo (30 s)
    for (let tentativa = 0; tentativa < 3; tentativa++) {
      await pagina.getByPlaceholder('000000').fill(totp(contas.totp[quem]));
      await pagina.locator('button[type=submit]').click();
      const saiu = await pagina.getByText('Código de acesso').waitFor({ state: 'detached', timeout: 8000 }).then(() => true).catch(() => false);
      if (saiu) break;
      const erro = await pagina.locator('.aviso-erro').first().innerText().catch(() => '');
      console.log(`       (código recusado: ${erro.slice(0, 120)}; esperando o próximo)`);
      await pagina.waitForTimeout(31000);
    }
  }
  return { ctx, pagina };
}

const TELAS = [
  ['Resumo', '/admin/financeiro', 'Visão geral: quem está em dia, em tolerância, suspenso; pendências da integração.'],
  ['Assinaturas', '/admin/financeiro/assinaturas', 'Lista dos locais com a situação calculada pelo banco.'],
  ['Ficha de um local', '/admin/financeiro/local/' + local(9), 'Assinatura, pagamentos, cortesias e as ações (registrar pagamento, estornar, isentar).'],
  ['Cobranças', '/admin/financeiro/cobrancas', 'Cobranças com a situação no Asaas, link oficial e "Conferir no Asaas".'],
  ['Responsáveis', '/admin/financeiro/responsaveis', 'Contatos financeiros e a autorização para avisos por WhatsApp.'],
  ['Configurações', '/admin/financeiro/configuracoes', 'Planos, prévia da ativação, avisos por WhatsApp e o botão de emergência.'],
];
const TAMANHOS = [['computador', { width: 1280, height: 900 }], ['celular', { width: 390, height: 844 }]];
const feitas = [];
let codigo = null;
try {
  const { ctx, pagina: p } = await entrar('a1', { comCodigo: true });
  await p.waitForURL(/\/admin(\/)?$/).catch(() => {});
  for (const [quem, tamanho] of TAMANHOS) {
    await p.setViewportSize(tamanho);
    for (const [i, [titulo, rota, explicacao]] of TELAS.entries()) {
      await p.goto(`${SITE}${rota}`);
      await p.waitForLoadState('networkidle').catch(() => {});
      await p.waitForTimeout(1500);
      const arquivo = path.join(CAPTURAS, `${quem}-${String(i + 1).padStart(2, '0')}.png`);
      await p.screenshot({ path: arquivo, fullPage: true });
      const largura = await p.evaluate(() => ({ pagina: document.documentElement.scrollWidth, tela: window.innerWidth, topo: document.querySelector('.admin-topo')?.getBoundingClientRect().height || 0 }));
      if (largura.pagina > largura.tela) console.log(`atenção: ${quem} ${titulo} passa da largura da tela (${largura.pagina} > ${largura.tela})`);
      if (quem === 'celular' && largura.topo > 80) console.log(`atenção: ${quem} ${titulo} o topo do painel ficou alto (${Math.round(largura.topo)} px)`);
      const texto = await p.locator('body').innerText().catch(() => '');
      if (/Erro|não foi possível/i.test(texto.slice(0, 4000))) console.log(`atenção: ${quem} ${titulo} mostra uma mensagem de erro`);
      feitas.push({ quem, titulo, explicacao, arquivo });
      console.log(`ok ${quem} ${titulo}`);
    }
  }
  await ctx.close();
} catch (e) {
  codigo = 1; console.error('erro:', e.message);
} finally {
  await navegador.close().catch(() => {});
  encerrar();
}
fs.writeFileSync(path.join(CAPTURAS, 'lista.json'), JSON.stringify(feitas, null, 2));
process.exit(codigo ?? (feitas.length === TELAS.length * TAMANHOS.length ? 0 : 1));
