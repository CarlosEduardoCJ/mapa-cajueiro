// =====================================================================
// TESTES DAS TELAS DO FINANCEIRO (navegador de verdade + banco local)
// =====================================================================
// Abre o painel num Chrome automático, contra o simulador da API e o
// Postgres local de testes. Confere o que a pessoa vê E o que ficou no banco.
// Também tira as capturas de tela para a revisão visual (pasta capturas/).
// Rodar pelo testar-telas.sh (ele monta o banco e liga o simulador e o site).
// =====================================================================
import { chromium } from 'playwright';
import pg from 'pg';
import fs from 'node:fs';

const SITE = process.env.SITE || 'http://localhost:5199';
const CAPTURAS = new URL('./capturas/', import.meta.url).pathname;
fs.mkdirSync(CAPTURAS, { recursive: true });
const db = new pg.Pool({ host: 'localhost', port: Number(process.env.PGPORT || 54329), user: 'postgres', database: 'mapa_teste' });
const q = async (sql, v) => (await db.query(sql, v)).rows;

const resultados = [];
function ok(passou, nome, detalhe = '') {
  resultados.push({ passou: Boolean(passou), nome, detalhe });
  console.log(`${passou ? 'ok    ' : 'FALHOU'} ${nome}${passou ? '' : `  →  ${detalhe}`}`);
}
const hojeISO = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Fortaleza' }).format(new Date());
const uid = (q2) => `00000000-0000-0000-0000-0000000000${q2}`;
const local = (n) => `00000000-0000-0000-0001-${String(n).padStart(12, '0')}`;

// Sessão de teste (o simulador confia no token; o login real fica para a homologação)
function sessao(quem, aal, comCodigo) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const agora = Math.floor(Date.now() / 1000);
  const factors = comCodigo ? [{ id: `fator-${quem}`, factor_type: 'totp', status: 'verified', friendly_name: 'celular' }] : [];
  const payload = { sub: uid(quem), role: 'authenticated', aud: 'authenticated', aal, email: `${quem}@teste.invalid`,
    amr: [{ method: aal === 'aal2' ? 'totp' : 'password', timestamp: agora }], exp: agora + 86400 * 30, factors };
  const token = `${b64({ alg: 'none', typ: 'JWT' })}.${b64(payload)}.simulado`;
  return {
    access_token: token, refresh_token: 'simulado', token_type: 'bearer', expires_in: 86400 * 30, expires_at: agora + 86400 * 30,
    user: { id: uid(quem), aud: 'authenticated', role: 'authenticated', email: `${quem}@teste.invalid`, factors, app_metadata: {}, user_metadata: {} },
  };
}

async function entrar(contexto, quem, aal = 'aal2', comCodigo = true) {
  const s = sessao(quem, aal, comCodigo);
  await contexto.addInitScript((v) => {
    localStorage.setItem('sb-localhost-auth-token', v);
    localStorage.setItem('idioma', 'pt');
  }, JSON.stringify(s));
}

async function novaPagina(navegador, quem, opcoes = {}) {
  const ctx = await navegador.newContext({ viewport: opcoes.celular ? { width: 390, height: 844 } : { width: 1280, height: 900 }, deviceScaleFactor: 1 });
  if (quem) await entrar(ctx, quem, opcoes.aal, opcoes.comCodigo ?? true);
  const pagina = await ctx.newPage();
  pagina.on('pageerror', (e) => ok(false, `sem erro de JavaScript (${quem})`, e.message));
  return { ctx, pagina };
}

// Espera a confirmação de sucesso (a caixa verde), e não qualquer texto parecido na página
// (ex.: "Nenhum pagamento registrado." contém "pagamento registrado").
async function sucesso(pagina, texto) {
  await pagina.locator('.aviso-ok', { hasText: texto }).first().waitFor();
}

async function captura(pagina, nome) {
  await pagina.waitForTimeout(250);
  await pagina.screenshot({ path: `${CAPTURAS}${nome}.png`, fullPage: true });
}

// Usa o Chrome instalado no computador, se houver (ou o do Playwright: npx playwright install chromium).
// CHROME_CDP=http://127.0.0.1:9222 usa um Chrome já aberto (por exemplo, num contêiner Docker).
const chrome = process.env.CHROME || ['/usr/bin/google-chrome', '/usr/bin/chromium'].find((c) => fs.existsSync(c));
const navegador = process.env.CHROME_CDP
  ? await chromium.connectOverCDP(process.env.CHROME_CDP)
  : await chromium.launch(chrome ? { executablePath: chrome } : {});
try {
  await q(`insert into public.permissoes_editor (perfil_id, modulo) values ($1, 'financeiro') on conflict do nothing`, [uid('f1')]);

  // ---------------------------------------------------------------- módulo desligado (como na prévia da Vercel e na produção)
  {
    const SEM = process.env.SITE_SEM_FINANCEIRO || 'http://localhost:5198';
    const { ctx, pagina } = await novaPagina(navegador, 'a1');
    const pedidos = [];
    pagina.on('request', (r) => { if (/rpc\/fin_|cobranca_config|assinaturas|pagamentos/.test(r.url())) pedidos.push(r.url()); });
    await pagina.goto(`${SEM}/admin`);
    await pagina.waitForSelector('.admin-navegacao');
    ok(!(await pagina.locator('.admin-navegacao', { hasText: 'Assinaturas e pagamentos' }).count()), 'T0a sem VITE_FINANCEIRO_HABILITADO o menu não mostra o Financeiro (nem para o admin)');
    await pagina.goto(`${SEM}/admin/financeiro`);
    await pagina.getByText('ainda não está liberado').waitFor({ timeout: 8000 }).catch(() => {});
    ok(await pagina.getByText('ainda não está liberado').isVisible(), 'T0b o endereço direto mostra "ainda não está liberado"');
    await pagina.goto(`${SEM}/admin/usuarios`);
    await pagina.waitForTimeout(800);
    ok(pedidos.length === 0, 'T0c com o módulo desligado, nenhuma consulta financeira sai do navegador', pedidos.join(' '));
    await ctx.close();
  }

  // ---------------------------------------------------------------- acesso
  {
    const { ctx, pagina } = await novaPagina(navegador, 'e1', { aal: 'aal1', comCodigo: false });
    await pagina.goto(`${SITE}/admin`);
    await pagina.waitForSelector('.admin-navegacao');
    ok(!(await pagina.locator('.admin-navegacao', { hasText: 'Assinaturas e pagamentos' }).count()), 'T1 editor sem financeiro não vê o item Financeiro no menu');
    await pagina.goto(`${SITE}/admin/financeiro`);
    await pagina.getByText('Sua conta não tem acesso ao Financeiro').waitFor({ timeout: 8000 }).catch(() => {});
    ok(await pagina.getByText('Sua conta não tem acesso ao Financeiro').isVisible(), 'T2 editor sem financeiro que abre o endereço direto vê "sem acesso"');
    await ctx.close();
  }
  {
    const { ctx, pagina } = await novaPagina(navegador, 'f1', { aal: 'aal1', comCodigo: true });
    await pagina.goto(`${SITE}/admin/financeiro`);
    // conta com código ativo e sem digitar: o painel inteiro pede o código antes
    await pagina.getByText(/código/i).first().waitFor({ timeout: 8000 }).catch(() => {});
    await captura(pagina, '00-pede-codigo');
    ok(await pagina.getByText(/código/i).first().isVisible() && !(await pagina.getByText('Recebido no período').count()), 'T3 financeiro que não digitou o código não chega ao Financeiro');
    await ctx.close();
  }

  // ---------------------------------------------------------------- resumo (admin com código)
  const { ctx, pagina } = await novaPagina(navegador, 'a1');
  await pagina.goto(`${SITE}/admin/financeiro`);
  await pagina.getByText('Recebido no período').waitFor();
  ok(await pagina.getByText('A cobrança está desligada no site').isVisible(), 'T4 o resumo avisa que a cobrança está desligada');
  ok(await pagina.locator('.fin-numero', { hasText: 'Recebido no período' }).getByText('R$ 0,00').isVisible(), 'T5 recebido começa em R$ 0,00 (vem do banco)');
  await captura(pagina, '01-resumo-vazio');

  // ---------------------------------------------------------------- nova assinatura
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(1)}`);
  await pagina.getByRole('button', { name: 'Nova assinatura paga' }).click();
  await pagina.getByLabel('Valor (R$)').fill('50,00');
  await captura(pagina, '02-nova-assinatura');
  await pagina.getByRole('button', { name: 'Criar assinatura' }).dblclick();
  await sucesso(pagina, 'Assinatura criada.');
  const ass1 = await q(`select id from public.assinaturas where local_id = $1 and tipo = 'paga'`, [local(1)]);
  ok(ass1.length === 1, 'T6 criar assinatura com clique duplo: uma só no banco', `achei ${ass1.length}`);
  await pagina.locator('.fin-etiqueta', { hasText: 'Aguardando 1º pagamento' }).first().waitFor({ timeout: 8000 }).catch(() => {});
  ok(await pagina.locator('.fin-etiqueta', { hasText: 'Aguardando 1º pagamento' }).first().isVisible(), 'T7 a situação mostrada é a do banco: aguardando 1º pagamento');

  // ---------------------------------------------------------------- pagamento: revisão, clique duplo
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).first().click();
  await pagina.getByRole('button', { name: 'Revisar' }).click();
  const registrar = pagina.getByRole('button', { name: 'Registrar pagamento' }).last();
  ok(await registrar.isDisabled(), 'T8 sem marcar "o dinheiro já está na conta", o botão fica desligado');
  await pagina.getByLabel('Confirmo que este dinheiro já está na conta').check();
  await captura(pagina, '03-pagamento-revisao');
  await registrar.dblclick();
  await sucesso(pagina, 'Pagamento registrado.');
  const pags1 = await q(`select count(*)::int n from public.pagamentos where assinatura_id = $1`, [ass1[0].id]);
  ok(pags1[0].n === 1, 'T9 pagamento com clique duplo: um só no banco', `achei ${pags1[0].n}`);
  await pagina.locator('.fin-etiqueta', { hasText: 'Em dia' }).first().waitFor({ timeout: 8000 }).catch(() => {});
  ok(await pagina.locator('.fin-etiqueta', { hasText: 'Em dia' }).first().isVisible(), 'T10 depois de pagar, a situação vira "Em dia"');
  await captura(pagina, '04-ficha-local');

  // ---------------------------------------------------------------- pagamento com a resposta perdida (internet caiu)
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).first().click();
  await pagina.getByRole('button', { name: 'Revisar' }).click();
  await pagina.getByLabel('Confirmo que este dinheiro já está na conta').check();
  let derrubar = true;
  await pagina.route('**/rest/v1/rpc/registrar_pagamento', async (rota) => {
    if (derrubar) { derrubar = false; await rota.fetch(); return rota.abort('connectionreset'); } // o servidor gravou, a resposta se perdeu
    return rota.continue();
  });
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().click();
  await pagina.getByText('Não confirmado.').waitFor();
  ok(!(await pagina.getByText('Pagamento registrado.').count()), 'T11 resposta perdida: a tela NÃO diz que deu certo');
  await captura(pagina, '05-pagamento-nao-confirmado');
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().click();
  await sucesso(pagina, 'Pagamento registrado.');
  const pags2 = await q(`select count(*)::int n from public.pagamentos where assinatura_id = $1`, [ass1[0].id]);
  ok(pags2[0].n === 2, 'T12 tentar de novo com a mesma chave: o 2º pagamento entra uma vez só (não três)', `achei ${pags2[0].n}`);
  await pagina.unroute('**/rest/v1/rpc/registrar_pagamento');

  // ---------------------------------------------------------------- cobrança + pagamento pela lista de cobranças
  await pagina.getByRole('button', { name: 'Gerar cobrança' }).click();
  await pagina.getByRole('button', { name: 'Gerar cobrança' }).last().dblclick();
  await sucesso(pagina, 'Cobrança gerada.');
  const cobs = await q(`select count(*)::int n from public.cobrancas where assinatura_id = $1`, [ass1[0].id]);
  ok(cobs[0].n === 1, 'T13 gerar cobrança com clique duplo: uma só', `achei ${cobs[0].n}`);
  await pagina.goto(`${SITE}/admin/financeiro/cobrancas`);
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).first().click();
  await pagina.getByRole('button', { name: 'Revisar' }).click();
  ok(await pagina.getByText('Paga a cobrança que vence em').isVisible(), 'T14 pagar a partir da cobrança já vem ligado a ela');
  await pagina.getByLabel('Confirmo que este dinheiro já está na conta').check();
  await pagina.getByRole('button', { name: 'Registrar pagamento' }).last().click();
  await sucesso(pagina, 'Pagamento registrado.');
  const cobPaga = await q(`select status from public.cobrancas where assinatura_id = $1`, [ass1[0].id]);
  ok(cobPaga[0].status === 'paga', 'T15 a cobrança fica "paga" no banco');
  await pagina.selectOption('select[aria-label="Situação da cobrança"]', 'todas');
  await captura(pagina, '06-cobrancas');

  // ---------------------------------------------------------------- estorno com confirmação digitada
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(1)}`);
  await pagina.getByRole('button', { name: 'Estornar' }).first().click();
  await pagina.getByLabel('Justificativa (obrigatória)').fill('teste: Pix devolvido');
  const botaoEstorno = pagina.getByRole('button', { name: 'Registrar estorno' });
  ok(await botaoEstorno.isDisabled(), 'T16 estorno: sem digitar CONFIRMAR o botão fica desligado');
  await pagina.getByLabel(/Para confirmar, digite CONFIRMAR/).fill('confirmar');
  await captura(pagina, '07-estorno');
  await botaoEstorno.click();
  await sucesso(pagina, 'Estorno registrado.');
  const est = await q(`select count(*)::int n from public.pagamentos where assinatura_id = $1 and estornado_em is not null`, [ass1[0].id]);
  ok(est[0].n === 1, 'T17 estorno gravado no banco com a justificativa');
  const audEst = await q(`select count(*)::int n from public.auditoria_financeira where acao = 'estornar_pagamento' and motivo = 'teste: Pix devolvido' and entidade = 'pagamentos'`);
  ok(audEst[0].n === 1, 'T18 estorno aparece na auditoria com a justificativa');

  // ---------------------------------------------------------------- erro do banco aparece como erro
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(2)}`);
  await pagina.getByRole('button', { name: 'Nova assinatura paga' }).click();
  await pagina.getByLabel('Valor (R$)').fill('60,00');
  // enquanto a janela está aberta, outra pessoa cria uma assinatura paga para o mesmo local
  const claimsA1 = JSON.stringify({ sub: uid('a1'), role: 'authenticated', aal: 'aal2' });
  await db.query(`begin; select set_config('request.jwt.claims', '${claimsA1}', true); set local role authenticated;
                  select public.criar_assinatura('${local(2)}', null, 4500, 1, current_date + 1); commit;`);
  await pagina.getByRole('button', { name: 'Criar assinatura' }).click();
  await pagina.getByText('Não foi feito.').waitFor();
  ok(await pagina.getByText('já tem uma assinatura paga em vigor').isVisible(), 'T19 erro do banco aparece com a mensagem dele, sem "pronto"');
  ok(!(await pagina.getByText('Assinatura criada.').count()), 'T20 nenhuma mensagem de sucesso falsa');
  await captura(pagina, '08-erro-do-banco');
  await pagina.getByRole('button', { name: 'Cancelar' }).last().click();

  // ---------------------------------------------------------------- responsável com dois estabelecimentos
  await pagina.goto(`${SITE}/admin/financeiro/responsaveis`);
  await pagina.getByRole('button', { name: 'Novo responsável' }).click();
  await pagina.getByLabel('Nome').fill('Responsável Fictício');
  await pagina.getByRole('button', { name: 'Salvar' }).dblclick();
  await sucesso(pagina, 'Responsável cadastrado.');
  const cts = await q(`select id from public.contatos_financeiros`);
  ok(cts.length === 1, 'T21 cadastrar responsável com clique duplo: um só', `achei ${cts.length}`);
  for (const n of [1, 2]) {
    await pagina.goto(`${SITE}/admin/financeiro/local/${local(n)}`);
    await pagina.getByRole('button', { name: 'Responsável' }).click();
    await pagina.getByLabel('Quem paga por este estabelecimento').selectOption({ label: 'Responsável Fictício' });
    await pagina.getByRole('button', { name: 'Salvar' }).click();
    await sucesso(pagina, 'Responsável vinculado.');
  }
  await pagina.goto(`${SITE}/admin/financeiro/responsaveis`);
  await pagina.getByText('Local Teste 02').waitFor();
  ok(await pagina.locator('tr', { hasText: 'Responsável Fictício' }).getByRole('link').count() === 2, 'T22 um responsável aparece com os dois estabelecimentos');
  await captura(pagina, '09-responsaveis');

  // ---------------------------------------------------------------- cortesia e isenção
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(3)}`);
  await pagina.getByRole('button', { name: 'Conceder cortesia' }).click();
  await pagina.getByLabel('Quantos dias').fill('20');
  await pagina.getByLabel('Motivo (obrigatório)').fill('teste: parceria');
  await pagina.getByRole('button', { name: 'Conceder cortesia' }).last().dblclick();
  await sucesso(pagina, 'Cortesia de 20 dias registrada.');
  const cort = await q(`select (vence_em - inicio) dias from public.assinaturas where local_id = $1 and tipo = 'cortesia'`, [local(3)]);
  ok(cort.length === 1 && Number(cort[0].dias) === 20, 'T23 cortesia com clique duplo: 20 dias, não 40', JSON.stringify(cort));
  await pagina.goto(`${SITE}/admin/financeiro/local/${local(16)}`);
  await pagina.getByRole('button', { name: 'Isentar' }).click();
  await pagina.getByLabel('Motivo (obrigatório)').fill('teste: ponto turístico natural');
  await pagina.getByLabel(/Para confirmar/).fill('CONFIRMAR');
  await pagina.getByRole('button', { name: 'Isentar' }).last().click();
  await sucesso(pagina, 'Local isento');
  ok((await q(`select count(*)::int n from public.isencoes_cobranca where local_id = $1`, [local(16)]))[0].n === 1, 'T24 isenção gravada pela função do banco');

  // ---------------------------------------------------------------- listas e configurações
  await pagina.goto(`${SITE}/admin/financeiro/assinaturas`);
  await pagina.getByText('Local Teste 01').first().waitFor();
  const linhas = await pagina.locator('.fin-tabela tbody tr').count();
  ok(linhas === 18, 'T25 a lista mostra os 18 publicados (filtro padrão)', `vi ${linhas}`);
  await captura(pagina, '10-assinaturas');
  await pagina.goto(`${SITE}/admin/financeiro/configuracoes`);
  await pagina.getByText('DESLIGADA').waitFor();
  ok(!(await pagina.getByRole('button', { name: /Religar/ }).count()), 'T26 sem ativação comercial, não há botão de religar (a ativação não fica no painel)');
  const sim = await q(`select count(*)::int n from public.locais l where l.status = 'publicado' and not public.local_coberto_em(l.id, public.data_cobranca(now()))`);
  ok(await pagina.getByText(new RegExp(`${sim[0].n} locais publicados ficariam ocultos`)).isVisible(), 'T27 a simulação mostra o mesmo número que o banco calcula', `banco: ${sim[0].n}`);
  // prévia da ativação (25/12): o mesmo número de "sumiria" que o banco calcula
  await pagina.getByText('Prévia da ativação comercial').waitFor();
  const somemBanco = await q(`select count(*)::int n from public.locais l join public.assinaturas a on a.local_id = l.id and a.cancelada_em is null
                               where l.status = 'publicado' and not exists (select 1 from public.isencoes_cobranca i where i.local_id = l.id)
                                 and not public.local_coberto_em(l.id, public.data_cobranca(now()))`);
  const textoPrevia = somemBanco[0].n === 0 ? /Ninguém sumiria hoje/ : new RegExp(`${somemBanco[0].n}\\s*(local sumiria|locais sumiriam) do site`);
  ok(await pagina.getByText(textoPrevia).first().isVisible(), 'T27b a prévia da ativação mostra quantos sumiriam, igual ao banco', `banco: ${somemBanco[0].n}`);
  await captura(pagina, '11-configuracoes');
  await pagina.goto(`${SITE}/admin/financeiro`);
  await pagina.getByText('Recebido no período').waitFor();
  await pagina.waitForTimeout(400);
  ok(await pagina.locator('.fin-numero', { hasText: 'Recebido no período' }).getByText('R$ 100,00').isVisible(), 'T28 resumo: recebido = 3 pagamentos − 1 estornado = R$ 100,00');
  await captura(pagina, '12-resumo');
  await ctx.close();

  // ---------------------------------------------------------------- celular
  {
    const { ctx: c2, pagina: p2 } = await novaPagina(navegador, 'a1', { celular: true });
    for (const [rota, nome] of [['', 'm1-resumo'], ['/assinaturas', 'm2-assinaturas'], [`/local/${local(1)}`, 'm3-ficha'], ['/configuracoes', 'm4-configuracoes']]) {
      await p2.goto(`${SITE}/admin/financeiro${rota}`);
      await p2.locator('.fin-pagina').waitFor();
      await p2.waitForTimeout(500);
      await captura(p2, nome);
    }
    const larguraOk = await p2.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);
    ok(larguraOk, 'T29 no celular a página não rola de lado (só as tabelas rolam dentro do cartão)');
    await c2.close();
  }

  // ---------------------------------------------------------------- ocultação e reativação, pela API (como o visitante)
  {
    const API = 'http://localhost:54321';
    const tokenA1 = sessao('a1', 'aal2', true).access_token;
    const rpc = async (fn, corpo) => {
      const r = await fetch(`${API}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${tokenA1}` }, body: JSON.stringify(corpo) });
      const j = await r.json();
      if (!r.ok) throw new Error(`${fn}: ${j.message}`);
      return j;
    };
    // o visitante (sem login) pede a lista de locais e os marcadores do mapa
    const visitante = async (tabela) => (await (await fetch(`${API}/rest/v1/${tabela}?select=${tabela === 'locais' ? 'id' : 'local_id'}`)).json()).map((x) => x.id || x.local_id);

    ok((await visitante('locais')).length === 18, 'T30 cobrança desligada: o visitante vê os 18 publicados');
    // desde 25/12 a ativação pede o número de locais que somem (o mesmo da prévia)
    const somem = (await rpc('fin_previa_ativacao', {})).filter((l) => l.na_ativacao === 'sumiria').length;
    await rpc('ativacao_comercial_inicial', { p_motivo: 'teste: ativar na homologação local', p_quantos_somem: somem });
    const situacao = await rpc('fin_situacao_locais', {});
    const esperado = situacao.filter((l) => l.visivel).map((l) => l.local_id).sort();
    const visto = (await visitante('locais')).sort();
    ok(JSON.stringify(esperado) === JSON.stringify(visto), 'T31 cobrança ligada: o visitante vê exatamente o que o painel diz que aparece', `painel ${esperado.length} × visitante ${visto.length}`);
    const ocultosNaAtivacao = situacao.filter((l) => l.local_status === 'publicado' && !l.visivel).map((l) => l.local_nome);
    console.log(`       (na ativação ficaram ocultos: ${ocultosNaAtivacao.join(', ') || 'nenhum'})`);

    // a cortesia do local 5 "venceu há 5 dias" → suspenso
    await q(`update public.assinaturas set inicio = public.data_cobranca(now()) - 40, vence_em = public.data_cobranca(now()) - 5
              where local_id = $1 and cancelada_em is null`, [local(5)]);
    ok(!(await visitante('locais')).includes(local(5)) && !(await visitante('marcadores')).includes(local(5)), 'T32 suspenso: some da lista e do mapa para o visitante');
    ok((await q(`select count(*)::int n from public.fotos where local_id = $1`, [local(5)]))[0].n === 2, 'T33 suspenso: as fotos continuam guardadas (nada é apagado)');

    // reativa: assinatura paga + pagamento confirmado
    const ass5 = await rpc('fin_criar_assinatura', { p_chave: 'teste-reativar-l05', p_local_id: local(5), p_plano_id: null, p_valor_centavos: 5000, p_meses: 1, p_primeiro_vencimento: hojeISO(), p_contato_id: null, p_motivo: null });
    ok(!(await visitante('locais')).includes(local(5)), 'T34 só criar a assinatura não reativa');
    await rpc('registrar_pagamento', { p_assinatura_id: ass5, p_valor_centavos: 5000, p_pago_em: new Date().toISOString(), p_forma: 'pix', p_chave_idempotencia: 'teste-reativar-pag-l05', p_cobranca_id: null, p_motivo: null });
    ok((await visitante('locais')).includes(local(5)) && (await visitante('marcadores')).includes(local(5)), 'T35 pagamento confirmado: volta na hora para a lista e o mapa');

    await rpc('desligar_cobranca', { p_motivo: 'teste: emergência' });
    ok((await visitante('locais')).length === 18, 'T36 desligar na emergência: os 18 publicados voltam');
    const cortesiasAntes = (await q(`select count(*)::int n from public.assinaturas where tipo = 'cortesia'`))[0].n;
    await rpc('religar_cobranca', { p_motivo: 'teste: religar' });
    const cortesiasDepois = (await q(`select count(*)::int n from public.assinaturas where tipo = 'cortesia'`))[0].n;
    ok(cortesiasAntes === cortesiasDepois, 'T37 religar não cria cortesia nova', `${cortesiasAntes} → ${cortesiasDepois}`);
    const esperado2 = (await rpc('fin_situacao_locais', {})).filter((l) => l.visivel).map((l) => l.local_id).sort();
    const visto2 = (await visitante('locais')).sort();
    ok(JSON.stringify(esperado2) === JSON.stringify(visto2) && visto2.includes(local(5)),
       'T38 depois de religar: o visitante vê o que o painel diz, e o local que pagou continua no ar', `painel ${esperado2.length} × visitante ${visto2.length}`);
  }
} finally {
  await navegador.close();
  await db.end();
}

const falhas = resultados.filter((r) => !r.passou).length;
console.log(`\n${resultados.length - falhas} de ${resultados.length} testes de tela passaram. Capturas em scripts/teste-telas/capturas/`);
process.exit(falhas ? 1 : 0);
