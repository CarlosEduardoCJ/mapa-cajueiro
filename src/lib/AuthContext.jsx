// Guarda quem está logado no /admin, o perfil (admin ou editor) e os módulos liberados.
// Atenção: isto só controla a TELA. A proteção de verdade é o banco (RLS).
// O login é o do Neon (e-mail e senha). O código no celular ainda não existe no login do Neon.
import { createContext, useContext, useEffect, useState } from 'react';
import { neon } from './neon.js';

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [sessao, setSessao] = useState(null);
  const [perfil, setPerfil] = useState(null); // linha da tabela perfis
  const [modulos, setModulos] = useState([]); // módulos liberados (para editores)
  const [carregando, setCarregando] = useState(true);

  // Busca o perfil e as permissões de quem está logado
  async function carregarPerfil(usuario) {
    if (!usuario) {
      setPerfil(null);
      setModulos([]);
      return;
    }
    const { data: p } = await neon
      .from('perfis')
      .select('id, nome, papel, ativo')
      .eq('id', usuario.id)
      .maybeSingle();
    const { data: perms } = await neon
      .from('permissoes_editor')
      .select('modulo')
      .eq('perfil_id', usuario.id);
    setPerfil(p && p.ativo ? p : null);
    setModulos((perms || []).map((x) => x.modulo));
  }

  useEffect(() => {
    if (!neon) {
      setCarregando(false);
      return;
    }
    neon.auth.getSession().then(async ({ data }) => {
      const atual = data?.session ?? null;
      setSessao(atual);
      await carregarPerfil(atual?.user);
      setCarregando(false);
    });
    const { data: escuta } = neon.auth.onAuthStateChange((_evento, nova) => {
      setSessao(nova ?? null);
      // Não esperar outras chamadas dentro deste aviso; por isso o setTimeout
      setTimeout(() => {
        carregarPerfil(nova?.user);
      }, 0);
    });
    return () => escuta?.subscription?.unsubscribe();
  }, []);

  // Admin pode tudo; editor só os módulos liberados
  function podeUsar(modulo) {
    if (!perfil) return false;
    if (perfil.papel === 'admin') return true;
    return modulos.includes(modulo);
  }

  async function sair() {
    await neon.auth.signOut();
  }

  const valor = { sessao, perfil, carregando, podeUsar, sair };
  return <AuthContext.Provider value={valor}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  return useContext(AuthContext);
}
