// Guarda quem está logado no /admin, o perfil (admin ou editor) e os módulos liberados.
// Atenção: isto só controla a TELA. A proteção de verdade é o banco (RLS).
import { createContext, useContext, useEffect, useState } from 'react';
import { supabase } from './supabase.js';

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [sessao, setSessao] = useState(null);
  const [perfil, setPerfil] = useState(null); // linha da tabela perfis
  const [modulos, setModulos] = useState([]); // módulos liberados (para editores)
  const [carregando, setCarregando] = useState(true);
  // Código de 6 dígitos (verificação em duas etapas): quem ativou precisa digitar o código
  // depois da senha. "precisaCodigo" fica true entre a senha e o código.
  const [precisaCodigo, setPrecisaCodigo] = useState(false);
  const [codigoAtivo, setCodigoAtivo] = useState(false);

  // Lê do próprio login (sem ir ao servidor) se a conta tem o código ativo e se ele já foi digitado
  async function conferirCodigo(temSessao) {
    if (!temSessao) {
      setPrecisaCodigo(false);
      setCodigoAtivo(false);
      return;
    }
    const { data } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    setCodigoAtivo(data?.nextLevel === 'aal2');
    setPrecisaCodigo(data?.nextLevel === 'aal2' && data?.currentLevel !== 'aal2');
  }

  // Busca o perfil e as permissões de quem está logado
  async function carregarPerfil(usuario) {
    if (!usuario) {
      setPerfil(null);
      setModulos([]);
      return;
    }
    const { data: p } = await supabase
      .from('perfis')
      .select('id, nome, papel, ativo')
      .eq('id', usuario.id)
      .maybeSingle();
    const { data: perms } = await supabase
      .from('permissoes_editor')
      .select('modulo')
      .eq('perfil_id', usuario.id);
    setPerfil(p && p.ativo ? p : null);
    setModulos((perms || []).map((x) => x.modulo));
  }

  useEffect(() => {
    if (!supabase) {
      setCarregando(false);
      return;
    }
    supabase.auth.getSession().then(async ({ data }) => {
      setSessao(data.session);
      await Promise.all([carregarPerfil(data.session?.user), conferirCodigo(Boolean(data.session))]);
      setCarregando(false);
    });
    const { data: escuta } = supabase.auth.onAuthStateChange((_evento, nova) => {
      setSessao(nova);
      // O Supabase pede para não esperar outras chamadas dentro deste aviso; por isso o setTimeout
      setTimeout(() => {
        carregarPerfil(nova?.user);
        conferirCodigo(Boolean(nova));
      }, 0);
    });
    return () => escuta.subscription.unsubscribe();
  }, []);

  // Admin pode tudo; editor só os módulos liberados
  function podeUsar(modulo) {
    if (!perfil) return false;
    if (perfil.papel === 'admin') return true;
    return modulos.includes(modulo);
  }

  async function sair() {
    await supabase.auth.signOut();
  }

  // Chamado pelas telas depois de ativar, digitar ou desativar o código
  async function atualizarCodigo() {
    await conferirCodigo(true);
  }

  const valor = { sessao, perfil, carregando, podeUsar, sair, precisaCodigo, codigoAtivo, atualizarCodigo };
  return <AuthContext.Provider value={valor}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  return useContext(AuthContext);
}
