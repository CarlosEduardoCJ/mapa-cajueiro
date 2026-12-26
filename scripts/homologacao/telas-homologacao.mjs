// =====================================================================
// TELAS DO FINANCEIRO CONTRA O SUPABASE COMPLETO (login de verdade)
// =====================================================================
// Roda DEPOIS de homologar.mjs (ele deixa o banco local pronto, com contas
// fictícias e o código do celular ativado). Abre o site em modo de
// desenvolvimento apontando para o Supabase LOCAL e faz, num Chrome
// automático: login com senha + código de 6 números (Auth real), assinatura
// e pagamento pela tela (API real), resposta perdida, e as contas sem código.
//
// Uso:  node scripts/homologacao/telas-homologacao.mjs
//       CHROME_CDP=http://127.0.0.1:9222 usa um Chrome já aberto (ex.: Docker).
// Capturas em scripts/homologacao/resultados/capturas/ (dados fictícios).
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
const CAPTURAS = path.join(SAIDA, 'capturas');
fs.mkdirSync(CAPTURAS, { recursive: true });
const PORTA = 5197;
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
  env: { ...process.env, VITE_SUPABASE_URL: env.API_URL, VITE_SUPABASE_PUBLISHABLE_KEY: env.PUBLISHABLE_KEY || env.ANON_KEY, VITE_FINANCEIRO_HABILITADO: 'sim' },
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
const captura = (p, nome) => p.screenshot({ path: path.join(CAPTURAS, `${nome}.png`), fullPage: true });

try {
  // ---------------------------------------------------------------- admin: senha + código de verdade
  {
    const ctx = await navegador.newContext({ viewport: { width: 1280, height: 900 } });
    const pagina = await ctx.newPage();
    await pagina.goto(`${SITE}/admin/login`);
    await pagina.locator('input[type=email]').fill('a1@homologacao.invalid');
    await pagina.locator('input[type=password]').fill(contas.senha);
    await pagina.locator('button[type=submit]').click();
    await pagina.getByText('Código de acesso').waitFor();
    ok(true, 'B1 senha certa leva à tela "Código de acesso" (Auth real com TOTP)');
    await captura(pagina, 'hm-01-codigo');
    await pagina.getByPlaceholder('000000').fill('000000');
    await pagina.locator('button[type=submit]').click();
    await pagina.waitForTimeout(1500);
    ok(/\/admin\/login|codigo/i.test(pagina.url()) || await pagina.getByText('Código de acesso').isVisible(), 'B2 código errado não entra');
    await ctx.close();
  }
  const { ctx: ctxA, pagina } = await entrar('a1', { comCodigo: true });
  ok(!(await pagina.getByText('Código de acesso').count()), 'B3 com o código certo, o admin entra no painel');
  await pagina.goto(`${SITE}/admin/financeiro`);
  await pagina.getByText('Recebido no período').waitFor();
  ok(true, 'B4 o Financeiro abre com o login de nível 2 (aal2) verdadeiro');
  await captura(pagina, 'hm-02-resumo');

  // ---------------------------------------------------------------- assinatura e pagamento pela tela (API real)
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(9)}`);
  await pagina.getByRole('button', { name: 'Nova assinatura paga' }).click();
  await pagina.getByLabel('Valor (R$)').fill('70,00');
  await pagina.getByRole('button', { name: 'Criar assinatura' }).dblclick();
  await pagina.locator('.aviso-ok', { hasText: 'Assinatura criada.' }).first().waitFor();
  ok(q(`select count(*) from public.assinaturas where local_id = '${local(9)}' and tipo = 'paga'`) === '1', 'B5 assinatura criada pela tela, com clique duplo: uma só');

  await pagina.getByRole('button', { name: 'Registrar pagamento' }).first().click();
  await pagina.getByRole('button', { name: 'Revisar' }).click();
  await pagina.getByLabel('Confirmo que este dinheiro já está na conta').check();
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().dblclick();
  await pagina.locator('.aviso-ok', { hasText: 'Pagamento registrado.' }).first().waitFor();
  const pag = q(`select count(*) || '|' || min(origem) || '|' || min(registrado_por::text) from public.pagamentos p join public.assinaturas a on a.id = p.assinatura_id where a.local_id = '${local(9)}'`);
  ok(pag === '1|manual|00000000-0000-0000-0000-0000000000a1', 'B6 pagamento pela tela: um só, origem manual, registrado pelo admin (auth.uid real)', pag);
  await pagina.locator('.fin-etiqueta', { hasText: 'Em dia' }).first().waitFor({ timeout: 8000 }).catch(() => {});
  ok(await pagina.locator('.fin-etiqueta', { hasText: 'Em dia' }).first().isVisible(), 'B7 a situação vira "Em dia" (calculada pelo banco)');
  await captura(pagina, 'hm-03-ficha');

  // resposta perdida, agora com a API real
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).first().click();
  await pagina.getByRole('button', { name: 'Revisar' }).click();
  await pagina.getByLabel('Confirmo que este dinheiro já está na conta').check();
  let derrubar = true;
  await pagina.route('**/rest/v1/rpc/registrar_pagamento', async (rota) => {
    if (derrubar) { derrubar = false; await rota.fetch(); return rota.abort('connectionreset'); }
    return rota.continue();
  });
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().click();
  await pagina.getByText('Não confirmado.').waitFor();
  ok(!(await pagina.getByText('Pagamento registrado.').count()), 'B8 resposta perdida com a API real: a tela diz "Não confirmado", nunca "pronto"');
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().click();
  await pagina.locator('.aviso-ok', { hasText: 'Pagamento registrado.' }).first().waitFor();
  ok(q(`select count(*) from public.pagamentos p join public.assinaturas a on a.id = p.assinatura_id where a.local_id = '${local(9)}'`) === '2',
    'B9 tentar de novo grava o 2º pagamento uma vez só');
  await ctxA.close();

  // ---------------------------------------------------------------- contas sem o código
  {
    const { ctx, pagina: p } = await entrar('f1', { comCodigo: false });
    await p.getByText('Código de acesso').waitFor({ timeout: 8000 }).catch(() => {});
    ok(await p.getByText('Código de acesso').isVisible(), 'B10 quem tem o código ativado é levado à tela do código depois da senha');
    await ctx.close();
  }
  {
    const { ctx, pagina: p } = await entrar('f2', { comCodigo: false });
    await p.waitForURL(/\/admin(\/)?$/).catch(() => {});
    await p.goto(`${SITE}/admin/financeiro`);
    await p.getByText('O Financeiro só abre para quem entrou com a senha').waitFor({ timeout: 8000 }).catch(() => {});
    ok(await p.getByText('O Financeiro só abre para quem entrou com a senha').isVisible(), 'B11 conta com o módulo mas sem código: a tela pede o código e não mostra dados');
    await captura(p, 'hm-04-sem-codigo');
    await ctx.close();
  }
  {
    const { ctx, pagina: p } = await entrar('e1', { comCodigo: false });
    await p.waitForURL(/\/admin(\/)?$/).catch(() => {});
    const menu = await p.getByRole('link', { name: /Financeiro/ }).count();
    ok(menu === 0, 'B12 editor sem o módulo financeiro não vê o menu Financeiro');
    await ctx.close();
  }
  {
    // B13: o site público nos 3 idiomas segue a regra de visibilidade do banco.
    // Para um local visível e um oculto (pela regra local_visivel_publico, lida na hora),
    // o visitante sem login abre a página do local em pt, en e es.
    const linhas = q(`select l.slug || '|' || l.nome || '|' || public.local_visivel_publico(l.id) from locais l where l.status = 'publicado' order by l.slug`).split('\n').map((x) => x.split('|'));
    const visivel = linhas.find((x) => x[2] === 'true');
    const oculto = linhas.find((x) => x[2] === 'false');
    const naoAchou = { pt: 'Conteúdo não encontrado.', en: 'Content not found.', es: 'Contenido no encontrado.' };
    if (!visivel || !oculto) ok(false, 'B13 site público nos 3 idiomas', 'o banco não tem um local visível e um oculto para comparar');
    for (const idioma of (visivel && oculto ? ['pt', 'en', 'es'] : [])) {
      const ctx = await navegador.newContext({ viewport: { width: 1280, height: 900 } });
      await ctx.addInitScript((i) => window.localStorage.setItem('mc_lang', i), idioma);
      const p = await ctx.newPage();
      const erros = []; p.on('pageerror', (e) => erros.push(e.message));
      await p.goto(`${SITE}/${idioma}/locais/${visivel[0]}`);
      await p.getByText(visivel[1]).first().waitFor({ timeout: 10000 }).catch(() => {});
      const textoVisivel = await p.locator('main').innerText().catch(() => '');
      await p.goto(`${SITE}/${idioma}/locais/${oculto[0]}`);
      await p.getByText(naoAchou[idioma]).waitFor({ timeout: 10000 }).catch(() => {});
      const textoOculto = await p.locator('main').innerText().catch(() => '');
      const lang = await p.evaluate(() => document.documentElement.lang).catch(() => '');
      ok(textoVisivel.includes(visivel[1]) && !textoVisivel.includes(naoAchou[idioma]) && textoOculto.includes(naoAchou[idioma]) && !textoOculto.includes(oculto[1]) && erros.length === 0,
        `B13-${idioma} site público em ${idioma}: o local visível abre e o oculto mostra "não encontrado"`,
        `visível ok=${textoVisivel.includes(visivel[1])}, oculto ok=${textoOculto.includes(naoAchou[idioma])}, lang=${lang}, erros=${erros.join('; ')}`);
      if (idioma === 'en') await captura(p, 'hm-05-oculto-en');
      await ctx.close();
    }
  }
} catch (e) {
  ok(false, 'erro inesperado', e.message);
  for (const c of navegador.contexts()) for (const p of c.pages()) {
    await p.screenshot({ path: path.join(CAPTURAS, 'erro.png'), fullPage: true }).catch(() => {});
    console.log('   página no erro:', p.url(), (await p.locator('body').innerText().catch(() => '')).slice(0, 600).replace(/\n+/g, ' | '));
  }
} finally {
  await navegador.close().catch(() => {});
  encerrar();
}

const falhas = resultados.filter((r) => !r.passou);
fs.writeFileSync(path.join(SAIDA, 'telas-homologacao.json'), JSON.stringify({ data: new Date().toISOString(), passaram: resultados.length - falhas.length, total: resultados.length, resultados }, null, 2) + '\n');
console.log(`\n${resultados.length - falhas.length} de ${resultados.length} testes de tela da homologação passaram.`);
process.exit(falhas.length ? 1 : 0);
