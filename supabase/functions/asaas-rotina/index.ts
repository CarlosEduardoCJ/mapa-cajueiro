// =====================================================================
// asaas-rotina: trabalho diário da integração (Edge Function do Supabase)
// =====================================================================
// (Arquivo .ts por exigência do Supabase, escrito em JavaScript simples.)
// Chamada 1 vez por dia (pg_cron + pg_net, ou GitHub Actions) com o
// cabeçalho x-rotina-token. Publicar com --no-verify-jwt (o token é a proteção).
//   1. gera no banco as cobranças do próximo ciclo e as envia ao Asaas;
//   2. reenvia ao Asaas cobranças pendentes que ainda não foram (falha anterior);
//   3. reprocessa avisos que falharam (com espera crescente, até 10 vezes);
//   4. CONCILIA: consulta no Asaas cada cobrança ligada e aplica o que a API diz
//      (pega pagamento cujo aviso se perdeu) e apaga lá o que foi cancelado aqui.
// Nada aqui liga ou desliga local: a visibilidade sai da regra do banco.
// Limite de itens por rodada para não sobrecarregar a API (sem polling intenso).
// =====================================================================
import { iguaisSemPressa, lerConfigAsaas, tokenForte } from '../_compartilhado/config.js';
import { clienteAsaas } from '../_compartilhado/asaas.js';
import { bancoServidor } from '../_compartilhado/banco.js';
import { cancelarNoAsaas, consultarEAplicar, enviarCobranca, processarEvento } from '../_compartilhado/operacoes.js';

const env = Deno.env.toObject();
const MAX_ITENS = Number(env.ROTINA_MAX_ITENS || 100);
const resp = (status, corpo) => new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method !== 'POST') return resp(405, { erro: 'Use POST.' });
  if (!tokenForte(env.ROTINA_TOKEN)) return resp(503, { erro: 'Rotina sem token configurado.' });
  if (!iguaisSemPressa(req.headers.get('x-rotina-token'), env.ROTINA_TOKEN)) return resp(401, { erro: 'Token inválido.' });

  let db, asaas;
  try { db = bancoServidor(env); asaas = clienteAsaas(lerConfigAsaas(env)); } catch (e) { return resp(503, { erro: e.message }); }

  const resumo = { geradas: 0, enviadas: 0, falhas_envio: 0, eventos: {}, conciliadas: {}, apagadas_no_asaas: 0, erros: [] };
  const anotar = (obj, chave) => { obj[chave] = (obj[chave] || 0) + 1; };
  let orcamento = MAX_ITENS;

  // 1. cobranças do próximo ciclo
  try { resumo.geradas = (await db.rpc('integ_gerar_cobrancas_ciclo', { p_dias: Number(env.DIAS_ANTES_COBRANCA || 10) })).length; }
  catch (e) { resumo.erros.push(`gerar: ${e.message}`); }

  // 3. avisos que falharam (antes da conciliação, para usar o que já chegou)
  try {
    for (const ev of await db.rpc('integ_eventos_para_reprocessar', { p_limite: Math.max(1, orcamento) })) {
      if (orcamento-- <= 0) break;
      anotar(resumo.eventos, await processarEvento(db, asaas, ev));
    }
  } catch (e) { resumo.erros.push(`eventos: ${e.message}`); }

  // 2 e 4. enviar o que falta e conciliar o que já está lá
  let lista = [];
  try { lista = await db.rpc('integ_cobrancas_para_conciliar', { p_dias: 45 }); } catch (e) { resumo.erros.push(`lista: ${e.message}`); }
  for (const c of lista) {
    if (orcamento-- <= 0) { resumo.erros.push('limite de itens da rodada atingido; o resto fica para a próxima'); break; }
    try {
      if (!c.enviada) {
        if (['pendente', 'vencida'].includes(c.status)) { await enviarCobranca(db, asaas, c.cobranca_id); resumo.enviadas++; }
      } else if (c.status === 'cancelada' && ['PENDING', 'OVERDUE'].includes(c.asaas_status)) {
        await cancelarNoAsaas(db, asaas, c.asaas_payment_id); resumo.apagadas_no_asaas++;
      } else {
        anotar(resumo.conciliadas, await consultarEAplicar(db, asaas, c.asaas_payment_id, 'CONCILIACAO'));
      }
    } catch (e) {
      resumo.falhas_envio++;
      resumo.erros.push(`${c.cobranca_id}: ${e.message}`.slice(0, 200));
    }
  }
  return resp(200, resumo);
});
