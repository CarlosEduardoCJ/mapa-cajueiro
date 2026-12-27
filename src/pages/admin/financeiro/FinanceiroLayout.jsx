// Moldura do módulo Financeiro: confere o acesso e mostra as abas.
// A tela só esconde; quem barra de verdade é o banco (financeiro_ok: módulo "financeiro"
// + login com o código do celular, aal2). Sem isso, toda função do banco recusa.
import { useEffect, useState } from 'react';
import { Link, NavLink, Outlet } from 'react-router-dom';
import { useAuth } from '../../../lib/AuthContext.jsx';
import { supabase } from '../../../lib/supabase.js';
import { ASAAS_HABILITADO, FINANCEIRO_HABILITADO } from '../../../lib/financeiro.js';

const ABAS = [
  { to: '/admin/financeiro', rotulo: 'Resumo', fim: true },
  { to: '/admin/financeiro/assinaturas', rotulo: 'Assinaturas' },
  { to: '/admin/financeiro/cobrancas', rotulo: 'Cobranças' },
  { to: '/admin/financeiro/responsaveis', rotulo: 'Responsáveis' },
  { to: '/admin/financeiro/configuracoes', rotulo: 'Configurações' },
];

export default function FinanceiroLayout() {
  const { podeUsar } = useAuth();
  const [nivel, setNivel] = useState(null); // 'aal1' | 'aal2'

  useEffect(() => {
    if (!FINANCEIRO_HABILITADO) return;
    supabase.auth.mfa.getAuthenticatorAssuranceLevel().then(({ data }) => setNivel(data?.currentLevel || 'aal1'));
  }, []);

  // Desligado neste ambiente (prévia da Vercel e produção até a liberação): nada é consultado
  if (!FINANCEIRO_HABILITADO) {
    return (
      <div className="aviso aviso-info" style={{ maxWidth: 640 }}>
        O módulo Financeiro ainda não está liberado neste ambiente. Ele está em homologação.
      </div>
    );
  }

  if (!podeUsar('financeiro')) {
    return (
      <div className="aviso aviso-erro" style={{ maxWidth: 640 }}>
        Sua conta não tem acesso ao Financeiro. Peça ao administrador para liberar o módulo em Pessoas e acessos.
      </div>
    );
  }
  if (nivel === null) return <p style={{ color: '#4A6380' }}>Carregando…</p>;
  if (nivel !== 'aal2') {
    return (
      <div className="cartao" style={{ maxWidth: 640, display: 'flex', flexDirection: 'column', gap: 12 }}>
        <h1 className="titulo-pacifico" style={{ fontSize: 30 }}>Financeiro</h1>
        <p style={{ margin: 0 }}>
          O Financeiro só abre para quem entrou com a senha <strong>e</strong> o código do celular.
        </p>
        <Link to="/admin/seguranca" className="btn btn-azul" style={{ alignSelf: 'flex-start' }}>Ativar o código do celular</Link>
        <p style={{ margin: 0, fontSize: 13, color: '#4A6380' }}>Se você já ativou, saia e entre de novo para digitar o código.</p>
      </div>
    );
  }

  return (
    <div className="fin-pagina">
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '4px 16px' }}>
        <h1 className="titulo-pacifico" style={{ fontSize: 34 }}>Financeiro</h1>
        <span style={{ fontSize: 13, color: '#4A6380' }}>Assinaturas dos estabelecimentos · {ASAAS_HABILITADO ? 'pagamentos pelo Asaas ou registrados pela equipe' : 'pagamentos confirmados manualmente'}</span>
      </div>
      <nav className="fin-abas" aria-label="Seções do Financeiro">
        {ABAS.map((a) => (
          <NavLink key={a.to} to={a.to} end={a.fim} className={({ isActive }) => `fin-aba${isActive ? ' ativa' : ''}`}>
            {a.rotulo}
          </NavLink>
        ))}
      </nav>
      <Outlet />
    </div>
  );
}
