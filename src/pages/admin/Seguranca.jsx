// /admin/seguranca — segurança da conta: trocar a senha pelo e-mail.
// O login do Neon ainda não tem o código de 6 números no celular. Quando tiver, entra aqui.
import { useState } from 'react';
import { useAuth } from '../../lib/AuthContext.jsx';
import { pedirLinkDeSenha } from '../../lib/senha.js';

export default function Seguranca() {
  const { sessao } = useAuth();
  const email = sessao?.user?.email || '';
  const [enviando, setEnviando] = useState(false);
  const [mensagem, setMensagem] = useState(null);

  async function trocarSenha() {
    setEnviando(true);
    setMensagem(null);
    try {
      await pedirLinkDeSenha(email);
      setMensagem({ tipo: 'ok', texto: `Enviamos um link para ${email}. Abra o e-mail e crie a senha nova.` });
    } catch {
      setMensagem({ tipo: 'erro', texto: 'Não foi possível enviar agora. Tente de novo em alguns minutos.' });
    }
    setEnviando(false);
  }

  return (
    <div style={{ maxWidth: 640 }}>
      <h1 className="titulo-pacifico">Segurança da conta</h1>
      <div className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12, marginBottom: 16 }}>
        <h2 style={{ margin: 0, fontSize: 20 }}>Senha</h2>
        <p style={{ margin: 0 }}>
          Conta: <strong>{email}</strong>
        </p>
        <p style={{ margin: 0 }}>
          Para trocar a senha, enviamos um link para o seu e-mail. Ao trocar, as outras sessões abertas da sua conta são encerradas.
        </p>
        {mensagem ? <div className={mensagem.tipo === 'erro' ? 'aviso aviso-erro' : 'aviso'}>{mensagem.texto}</div> : null}
        <button type="button" className="btn btn-azul" onClick={trocarSenha} disabled={enviando || !email} style={{ alignSelf: 'flex-start' }}>
          {enviando ? 'Enviando…' : 'Enviar link para trocar a senha'}
        </button>
      </div>
      <div className="cartao">
        <h2 style={{ marginTop: 0, fontSize: 20 }}>Código no celular</h2>
        <p style={{ marginBottom: 0 }}>
          O login atual (Neon) ainda não oferece o código de 6 números no celular. Enquanto isso, use uma senha longa, que você não usa em nenhum outro site, e não compartilhe a conta.
        </p>
      </div>
    </div>
  );
}
