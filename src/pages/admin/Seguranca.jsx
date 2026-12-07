// /admin/seguranca: ativar ou desativar o código de 6 números (verificação em duas etapas).
// Com o código ativo, a senha sozinha não basta: o banco só libera o painel depois do código.
import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase.js';
import { useAuth } from '../../lib/AuthContext.jsx';

export default function Seguranca() {
  const { atualizarCodigo } = useAuth();
  const [fatores, setFatores] = useState(null); // códigos já ativados (verificados)
  const [novo, setNovo] = useState(null); // { id, qr, segredo } enquanto está ativando
  const [codigo, setCodigo] = useState('');
  const [ocupado, setOcupado] = useState(false);
  const [erro, setErro] = useState('');
  const [ok, setOk] = useState('');

  async function carregar() {
    const { data, error } = await supabase.auth.mfa.listFactors();
    if (error) {
      setErro('Não foi possível carregar. Recarregue a página.');
      return;
    }
    setFatores((data?.totp || []).filter((f) => f.status === 'verified'));
    return data;
  }

  useEffect(() => {
    carregar();
  }, []);

  // Passo 1: pede ao Supabase um QR code novo
  async function comecar() {
    setErro('');
    setOk('');
    setOcupado(true);
    // Tentativas anteriores que não foram terminadas atrapalham: remove antes
    const dados = await carregar();
    for (const f of (dados?.all || []).filter((x) => x.status === 'unverified')) {
      await supabase.auth.mfa.unenroll({ factorId: f.id });
    }
    const { data, error } = await supabase.auth.mfa.enroll({
      factorType: 'totp',
      friendlyName: `Celular ${new Date().toLocaleString('pt-BR')}`,
    });
    setOcupado(false);
    if (error) {
      setErro('Não foi possível começar a ativação. Tente de novo.');
      return;
    }
    setNovo({ id: data.id, qr: data.totp.qr_code, segredo: data.totp.secret });
  }

  // Passo 2: confere o primeiro código digitado; se estiver certo, o código fica ativo
  async function confirmar(e) {
    e.preventDefault();
    setErro('');
    setOcupado(true);
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: novo.id, code: codigo.trim() });
    setOcupado(false);
    if (error) {
      setErro('Código incorreto. Confira se o horário do celular está automático e digite o código que está aparecendo agora.');
      setCodigo('');
      return;
    }
    setNovo(null);
    setCodigo('');
    setOk('Pronto! A partir de agora o painel pede o código do celular depois da senha.');
    await carregar();
    await atualizarCodigo();
  }

  async function cancelar() {
    if (novo) await supabase.auth.mfa.unenroll({ factorId: novo.id });
    setNovo(null);
    setCodigo('');
  }

  async function desativar(f) {
    if (!window.confirm('Desativar o código? Depois disso, só a senha basta para entrar no painel (menos seguro).')) return;
    setErro('');
    setOk('');
    setOcupado(true);
    const { error } = await supabase.auth.mfa.unenroll({ factorId: f.id });
    setOcupado(false);
    if (error) {
      setErro('Não foi possível desativar. Saia, entre de novo com o código e tente outra vez.');
      return;
    }
    // Atualiza o login para o banco perceber a mudança na hora
    await supabase.auth.refreshSession();
    await carregar();
    await atualizarCodigo();
    setOk('Código desativado.');
  }

  return (
    <div style={{ maxWidth: 640 }}>
      <h1 className="titulo-pacifico" style={{ fontSize: 30, marginTop: 0 }}>Segurança da conta</h1>
      <p style={{ color: '#4A6380' }}>
        Com o <strong>código no celular</strong> ativo, quem descobrir sua senha ainda não consegue entrar:
        o painel pede também um código de 6 números que muda a cada 30 segundos no app do seu celular.
      </p>

      {erro ? <div className="aviso aviso-erro" style={{ marginBottom: 16 }}>{erro}</div> : null}
      {ok ? <div className="aviso" style={{ marginBottom: 16 }}>{ok}</div> : null}

      {fatores === null ? <p>Carregando…</p> : null}

      {fatores && fatores.length > 0 && !novo ? (
        <div className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <p style={{ margin: 0, fontWeight: 800, color: '#155F2A' }}>Código no celular: ativo</p>
          {fatores.map((f) => (
            <div key={f.id} style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
              <span>{f.friendly_name || 'Celular'}</span>
              <button className="btn btn-contorno" onClick={() => desativar(f)} disabled={ocupado}>Desativar</button>
            </div>
          ))}
          <p style={{ margin: 0, fontSize: 14, color: '#4A6380' }}>
            Vai trocar de celular? Desative aqui, enquanto ainda tem o celular antigo, e ative de novo no novo.
            Se perder o celular, o código é removido pelo painel do Supabase (Authentication → Users → sua conta).
          </p>
        </div>
      ) : null}

      {fatores && fatores.length === 0 && !novo ? (
        <div className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <p style={{ margin: 0, fontWeight: 800, color: '#8A5A00' }}>Código no celular: desativado</p>
          <ol style={{ margin: 0, paddingLeft: 20, display: 'flex', flexDirection: 'column', gap: 6 }}>
            <li>Instale no celular um app de autenticação gratuito: <strong>Google Authenticator</strong> ou <strong>Microsoft Authenticator</strong>.</li>
            <li>Clique no botão abaixo. Vai aparecer um QR code.</li>
            <li>No app, toque em “+” e escaneie o QR code.</li>
            <li>Digite aqui o código de 6 números que aparecer no app.</li>
          </ol>
          <button className="btn btn-azul" onClick={comecar} disabled={ocupado} style={{ alignSelf: 'flex-start' }}>
            {ocupado ? 'Preparando…' : 'Ativar código no celular'}
          </button>
        </div>
      ) : null}

      {novo ? (
        <form onSubmit={confirmar} className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <p style={{ margin: 0 }}>Escaneie com o app do celular:</p>
          <img src={novo.qr} alt="QR code para o app de autenticação" style={{ width: 220, height: 220, background: '#fff', borderRadius: 12 }} />
          <p style={{ margin: 0, fontSize: 14, color: '#4A6380' }}>
            Não consegue escanear? No app, escolha “inserir chave” e digite: <code style={{ wordBreak: 'break-all' }}>{novo.segredo}</code>
          </p>
          <label className="campo">
            Código que aparece no app
            <input
              value={codigo}
              onChange={(e) => setCodigo(e.target.value.replace(/\D/g, '').slice(0, 6))}
              inputMode="numeric"
              autoComplete="one-time-code"
              placeholder="000000"
              required
              style={{ fontSize: 22, letterSpacing: '.3em', maxWidth: 220 }}
            />
          </label>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <button type="submit" className="btn btn-azul" disabled={ocupado || codigo.length !== 6}>
              {ocupado ? 'Conferindo…' : 'Confirmar e ativar'}
            </button>
            <button type="button" className="btn btn-contorno" onClick={cancelar} disabled={ocupado}>Cancelar</button>
          </div>
        </form>
      ) : null}
    </div>
  );
}
