// Segunda etapa do login: depois da senha, quem ativou o código digita os 6 números do app do celular.
// Sem este código o banco não deixa a conta mexer em nada (regra nas funções eh_admin e pode).
import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase.js';
import { useAuth } from '../../lib/AuthContext.jsx';

export default function CodigoLogin() {
  const { sair, atualizarCodigo } = useAuth();
  const [fatorId, setFatorId] = useState(null);
  const [codigo, setCodigo] = useState('');
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState('');

  // Descobre qual app/celular foi cadastrado (o primeiro verificado)
  useEffect(() => {
    supabase.auth.mfa.listFactors().then(({ data, error }) => {
      if (error) {
        setErro('Não foi possível carregar a verificação. Recarregue a página.');
        return;
      }
      const fator = (data?.totp || []).find((f) => f.status === 'verified');
      setFatorId(fator?.id || null);
    });
  }, []);

  async function confirmar(e) {
    e.preventDefault();
    if (!fatorId) return;
    setErro('');
    setEnviando(true);
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: fatorId, code: codigo.trim() });
    setEnviando(false);
    if (error) {
      setErro('Código incorreto ou vencido. Confira o app e digite o código que está aparecendo agora.');
      setCodigo('');
      return;
    }
    await atualizarCodigo();
  }

  return (
    <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24, background: '#DDEEFC' }}>
      <form onSubmit={confirmar} className="cartao" style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <img src="/imagens/logo.png" alt="Mapa Cajueiro" style={{ width: '100%', maxWidth: 220, margin: '0 auto' }} />
        <h1 className="titulo-pacifico" style={{ textAlign: 'center', fontSize: 28 }}>Código de acesso</h1>
        <p style={{ margin: 0, color: '#4A6380', textAlign: 'center' }}>
          Abra o app de autenticação no seu celular e digite o código de 6 números do <strong>Mapa Cajueiro</strong>.
        </p>

        <label className="campo">
          Código
          <input
            value={codigo}
            onChange={(e) => setCodigo(e.target.value.replace(/\D/g, '').slice(0, 6))}
            inputMode="numeric"
            autoComplete="one-time-code"
            placeholder="000000"
            required
            autoFocus
            style={{ fontSize: 24, letterSpacing: '.3em', textAlign: 'center' }}
          />
        </label>

        {erro ? <div className="aviso aviso-erro">{erro}</div> : null}

        <button type="submit" className="btn btn-azul" disabled={enviando || codigo.length !== 6 || !fatorId}>
          {enviando ? 'Conferindo…' : 'Entrar'}
        </button>
        <button type="button" className="btn btn-contorno" onClick={sair}>Sair</button>

        <p style={{ margin: 0, fontSize: 13, color: '#4A6380' }}>
          Perdeu o celular? O administrador remove o código pelo painel do Supabase (Authentication → Users → sua conta → MFA).
        </p>
      </form>
    </div>
  );
}
