// Troca de senha pelo e-mail (login do Neon). Serve também para o primeiro acesso:
// a conta é criada sem senha e a pessoa define a senha pelo link que chega no e-mail.
// A senha vai direto ao login do Neon; nunca passa por outro lugar.
import { createAuthClient } from '@neon/neon-js/auth';

const urlLogin = import.meta.env.VITE_NEON_AUTH_URL;
let cliente = null;

function auth() {
  if (!cliente) cliente = createAuthClient(urlLogin);
  return cliente;
}

// Envia o e-mail com o link para criar ou trocar a senha
export async function pedirLinkDeSenha(email) {
  const redirectTo = `${window.location.origin}/admin/nova-senha`;
  const a = auth();
  if (typeof a.requestPasswordReset === 'function') {
    await a.requestPasswordReset({ email, redirectTo });
    return;
  }
  const r = await fetch(`${urlLogin}/request-password-reset`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, redirectTo }),
  });
  if (!r.ok) throw new Error('Não foi possível enviar o e-mail.');
}

// Grava a senha nova usando o código ("token") que veio no link do e-mail
export async function definirNovaSenha(token, novaSenha) {
  const a = auth();
  if (typeof a.resetPassword === 'function') {
    await a.resetPassword({ newPassword: novaSenha, token });
    return;
  }
  const r = await fetch(`${urlLogin}/reset-password`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ newPassword: novaSenha, token }),
  });
  if (!r.ok) throw new Error('Link inválido ou vencido.');
}
