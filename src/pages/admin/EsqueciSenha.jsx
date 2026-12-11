// /admin/esqueci-senha — pede o link para criar ou trocar a senha (também é o primeiro acesso).
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { pedirLinkDeSenha } from '../../lib/senha.js';

export default function EsqueciSenha() {
  const [email, setEmail] = useState('');
  const [enviando, setEnviando] = useState(false);
  const [enviado, setEnviado] = useState(false);
  const [erro, setErro] = useState('');

  async function enviar(e) {
    e.preventDefault();
    setErro('');
    setEnviando(true);
    try {
      await pedirLinkDeSenha(email.trim());
      setEnviado(true);
    } catch {
      setErro('Não foi possível enviar agora. Tente de novo em alguns minutos.');
    }
    setEnviando(false);
  }

  return (
    <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24, background: '#DDEEFC' }}>
      <form onSubmit={enviar} className="cartao" style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <h1 className="titulo-pacifico" style={{ textAlign: 'center', fontSize: 28 }}>Criar ou trocar a senha</h1>
        {enviado ? (
          // Mesma mensagem exista ou não a conta, para não revelar quais e-mails são da equipe
          <div className="aviso">
            Se este e-mail for de uma conta da equipe, chega em alguns minutos um link para criar a senha. Olhe também o spam. O link vale por pouco tempo.
          </div>
        ) : (
          <>
            <p style={{ margin: 0 }}>Digite o e-mail da sua conta. Vamos mandar um link para você criar uma senha nova.</p>
            <label className="campo">
              E-mail
              <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="username" />
            </label>
            {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
            <button type="submit" className="btn btn-azul" disabled={enviando}>
              {enviando ? 'Enviando…' : 'Enviar link'}
            </button>
          </>
        )}
        <Link to="/admin/login" style={{ textAlign: 'center' }}>Voltar para o login</Link>
      </form>
    </div>
  );
}
