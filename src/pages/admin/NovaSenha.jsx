// /admin/nova-senha?token=... — página aberta pelo link do e-mail para gravar a senha nova.
import { useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { definirNovaSenha } from '../../lib/senha.js';

const MINIMO = 10; // senha com pelo menos 10 caracteres

export default function NovaSenha() {
  const [parametros] = useSearchParams();
  const token = parametros.get('token') || '';
  const [senha, setSenha] = useState('');
  const [confirmacao, setConfirmacao] = useState('');
  const [enviando, setEnviando] = useState(false);
  const [pronto, setPronto] = useState(false);
  const [erro, setErro] = useState('');

  async function gravar(e) {
    e.preventDefault();
    setErro('');
    if (senha.length < MINIMO) {
      setErro(`Use pelo menos ${MINIMO} caracteres.`);
      return;
    }
    if (senha !== confirmacao) {
      setErro('As duas senhas não são iguais.');
      return;
    }
    setEnviando(true);
    try {
      await definirNovaSenha(token, senha);
      setPronto(true);
    } catch {
      setErro('Este link é inválido ou já venceu. Peça um link novo.');
    }
    setEnviando(false);
  }

  return (
    <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24, background: '#DDEEFC' }}>
      <form onSubmit={gravar} className="cartao" style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <h1 className="titulo-pacifico" style={{ textAlign: 'center', fontSize: 28 }}>Senha nova</h1>
        {!token ? (
          <div className="aviso aviso-erro">Abra esta página pelo link que chegou no seu e-mail.</div>
        ) : pronto ? (
          <div className="aviso">Senha gravada. Agora é só entrar com o e-mail e a senha nova.</div>
        ) : (
          <>
            <label className="campo">
              Senha nova (mínimo {MINIMO} caracteres)
              <input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} required autoComplete="new-password" />
            </label>
            <label className="campo">
              Repita a senha
              <input type="password" value={confirmacao} onChange={(e) => setConfirmacao(e.target.value)} required autoComplete="new-password" />
            </label>
            {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
            <button type="submit" className="btn btn-azul" disabled={enviando}>
              {enviando ? 'Gravando…' : 'Gravar senha'}
            </button>
          </>
        )}
        <Link to={pronto ? '/admin/login' : '/admin/esqueci-senha'} style={{ textAlign: 'center' }}>
          {pronto ? 'Ir para o login' : 'Pedir um link novo'}
        </Link>
      </form>
    </div>
  );
}
