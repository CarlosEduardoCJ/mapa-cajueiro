// =====================================================================
// avisos-rotina: gera e envia os avisos do dia (Edge Function do Supabase)
// =====================================================================
// (Arquivo .ts por exigência do Supabase, escrito em JavaScript simples.)
// Chamada 1 vez por dia com o cabeçalho x-rotina-token (publicar com --no-verify-jwt).
//   1. integ_gerar_notificacoes(): põe na caixa os avisos de hoje (chave única);
//   2. integ_notificacoes_para_enviar(): o banco confere de novo se cada aviso
//      ainda vale e os limites de custo, e libera os que podem sair;
//   3. envia pelo canal (por padrão SIMULAÇÃO: nada sai) e grava o resultado.
// O WhatsApp nunca decide quem aparece no site nem se houve pagamento.
// =====================================================================
import { iguaisSemPressa, tokenForte } from '../_compartilhado/config.js';
import { bancoServidor } from '../_compartilhado/banco.js';
import { configWhatsapp, enviarAviso, paraE164 } from '../_compartilhado/whatsapp.js';

const env = Deno.env.toObject();
const resp = (status, corpo) => new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method !== 'POST') return resp(405, { erro: 'Use POST.' });
  if (!tokenForte(env.ROTINA_TOKEN)) return resp(503, { erro: 'Rotina sem token configurado.' });
  if (!iguaisSemPressa(req.headers.get('x-rotina-token'), env.ROTINA_TOKEN)) return resp(401, { erro: 'Token inválido.' });

  let db;
  try { db = bancoServidor(env); } catch (e) { return resp(503, { erro: e.message }); }
  const cfg = configWhatsapp(env);
  const resumo = { geradas: 0, simuladas: 0, enviadas: 0, falharam: 0, erros: [] };

  try { resumo.geradas = await db.rpc('integ_gerar_notificacoes'); } catch (e) { resumo.erros.push(`gerar: ${e.message}`); }
  let fila = [];
  try { fila = await db.rpc('integ_notificacoes_para_enviar', { p_limite: Number(env.AVISOS_MAX_POR_RODADA || 50) }); }
  catch (e) { resumo.erros.push(`fila: ${e.message}`); }

  for (const aviso of fila) {
    const r = await enviarAviso(cfg, { ...aviso, destino_e164: paraE164(aviso.destino) });
    try {
      await db.rpc('integ_resultado_notificacao', { p_id: aviso.id, p_resultado: r.resultado, p_id_externo: r.id_externo || null, p_erro: r.erro || null });
    } catch (e) { resumo.erros.push(`resultado ${aviso.id}: ${e.message}`); }
    if (r.resultado === 'simulada') resumo.simuladas++;
    else if (r.resultado === 'enviada') resumo.enviadas++;
    else { resumo.falharam++; resumo.erros.push(`${aviso.id}: ${r.erro}`); }
  }
  return resp(200, resumo);
});
