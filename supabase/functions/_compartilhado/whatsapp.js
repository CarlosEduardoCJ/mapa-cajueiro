// Envio de avisos. Nesta fase SÓ a simulação funciona por padrão.
//
// Canal "simulacao": nada sai; o banco grava o texto como "simulada".
// Canal "whatsapp_cloud" (API oficial da Meta): só envia com TODOS estes segredos
//   WHATSAPP_PERMITIR_ENVIO=sim        (decisão do responsável; sem isso, nada sai)
//   WHATSAPP_TOKEN, WHATSAPP_PHONE_ID  (da conta comercial do Mapa Cajueiro na Meta)
//   WHATSAPP_API_VERSAO                (ex.: v21.0; conferir a versão vigente)
// Fora da janela de 24 h de conversa, a Meta só aceita MODELOS aprovados: o aviso
// usa modelos_mensagem.modelo_whatsapp. Sem modelo aprovado, não envia.
// Nada de bibliotecas não oficiais, WhatsApp Web automatizado ou disparo em massa.

export function configWhatsapp(env) {
  return {
    permitido: env.WHATSAPP_PERMITIR_ENVIO === 'sim',
    token: env.WHATSAPP_TOKEN || '',
    phoneId: env.WHATSAPP_PHONE_ID || '',
    versao: env.WHATSAPP_API_VERSAO || '',
    urlBase: env.WHATSAPP_API_URL || 'https://graph.facebook.com',   // trocar só em teste local
  };
}

// Devolve { resultado: 'simulada'|'enviada'|'falhou', id_externo?, erro? }
export async function enviarAviso(cfg, aviso) {
  if (aviso.canal === 'simulacao') return { resultado: 'simulada' };
  if (aviso.canal !== 'whatsapp_cloud') return { resultado: 'falhou', erro: 'canal desconhecido' };
  if (!cfg.permitido) return { resultado: 'falhou', erro: 'envio real bloqueado: falta WHATSAPP_PERMITIR_ENVIO=sim (decisão do responsável)' };
  if (!cfg.token || !cfg.phoneId || !cfg.versao) return { resultado: 'falhou', erro: 'faltam as credenciais do WhatsApp Cloud API' };
  if (!aviso.modelo_whatsapp) return { resultado: 'falhou', erro: 'sem modelo aprovado na Meta para este tipo de aviso' };
  if (!/^55\d{10,11}$/.test(aviso.destino_e164)) return { resultado: 'falhou', erro: 'número em formato inválido' };

  const controle = new AbortController();
  const relogio = setTimeout(() => controle.abort(), 10000);
  try {
    const r = await fetch(`${cfg.urlBase}/${cfg.versao}/${cfg.phoneId}/messages`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${cfg.token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        messaging_product: 'whatsapp', to: aviso.destino_e164, type: 'template',
        // o texto completo vai como parâmetro do modelo aprovado (ajustar aos parâmetros reais do modelo)
        template: { name: aviso.modelo_whatsapp, language: { code: 'pt_BR' },
          components: [{ type: 'body', parameters: [{ type: 'text', text: aviso.texto.slice(0, 1000) }] }] },
      }),
      signal: controle.signal,
    });
    const dados = await r.json().catch(() => null);
    if (!r.ok) return { resultado: 'falhou', erro: `WhatsApp recusou: ${dados?.error?.message || r.status}`.slice(0, 300) };
    return { resultado: 'enviada', id_externo: dados?.messages?.[0]?.id || null };
  } catch (e) {
    return { resultado: 'falhou', erro: e.name === 'AbortError' ? 'WhatsApp não respondeu a tempo' : 'não consegui falar com o WhatsApp' };
  } finally {
    clearTimeout(relogio);
  }
}

// Cadastro guarda DDD + número (ex.: 86999999999). O WhatsApp quer 55 + DDD + número.
export function paraE164(numero) {
  const d = String(numero || '').replace(/\D/g, '');
  return d.startsWith('55') && d.length >= 12 ? d : `55${d.replace(/^0+/, '')}`;
}
