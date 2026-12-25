// Conversa com o banco pela API do próprio Supabase (sem bibliotecas de fora).
// A chave service_role vem do ambiente da Edge Function: nunca do navegador.
export function bancoServidor(env) {
  const url = env.SUPABASE_URL;
  const chave = env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !chave) throw new Error('Faltam SUPABASE_URL ou SUPABASE_SERVICE_ROLE_KEY na Edge Function.');
  return {
    async rpc(funcao, args = {}) {
      const r = await fetch(`${url}/rest/v1/rpc/${funcao}`, {
        method: 'POST',
        headers: { apikey: chave, Authorization: `Bearer ${chave}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(args),
      });
      const texto = await r.text();
      const dados = texto ? JSON.parse(texto) : null;
      if (!r.ok) throw new Error(dados?.message || `Banco recusou ${funcao} (HTTP ${r.status})`);
      return dados;
    },
  };
}

// Confere o login de QUEM chamou (o painel): só passa quem tem o financeiro E
// entrou com o código do celular (aal2). Quem decide é o banco (financeiro_ok).
export async function conferirFinanceiro(env, cabecalhoAutorizacao) {
  const token = (cabecalhoAutorizacao || '').replace(/^Bearer\s+/i, '');
  if (!token || token.split('.').length !== 3) return { ok: false, status: 401, erro: 'Entre no painel de novo.' };
  const chavePublica = env.SUPABASE_ANON_KEY || env.SUPABASE_PUBLISHABLE_KEY;
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/financeiro_ok`, {
    method: 'POST',
    headers: { apikey: chavePublica, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: '{}',
  });
  if (r.status === 401) return { ok: false, status: 401, erro: 'Entre no painel de novo.' };
  const ok = r.ok && (await r.json()) === true;
  return ok ? { ok: true } : { ok: false, status: 403, erro: 'Sem permissão financeira (é preciso o módulo financeiro e o código do celular).' };
}
