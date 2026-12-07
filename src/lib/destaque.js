// Destaque pago: regras em um lugar só.
// Um local está "em destaque" quando a caixinha destaque está marcada E hoje está dentro do período
// (destaque_inicio / destaque_fim; datas vazias = sem limite daquele lado).
// A aparência (selo, tamanho do logo, ordem) vem da tabela configuracoes, chave "destaque", editada em /admin/destaques.
import { useEffect, useState } from 'react';
import { supabase } from './supabase.js';

// Valores usados se a configuração ainda não existir no banco
export const DESTAQUE_PADRAO = {
  rotulo: 'destaque', // 'destaque' ou 'patrocinado' (texto do selo)
  mostrar_selo: true,
  tamanho_mapa: 1.4, // quantas vezes o logo fica maior no mapa (1 = igual aos outros)
  primeiro_nas_listas: true,
};

// Junta o que veio do banco com os valores padrão e garante números e textos válidos
export function normalizarConfigDestaque(valor) {
  const v = valor && typeof valor === 'object' ? valor : {};
  const tamanho = Number(v.tamanho_mapa);
  return {
    rotulo: v.rotulo === 'patrocinado' ? 'patrocinado' : 'destaque',
    mostrar_selo: v.mostrar_selo !== false,
    tamanho_mapa: Number.isFinite(tamanho) ? Math.min(2, Math.max(1, tamanho)) : DESTAQUE_PADRAO.tamanho_mapa,
    primeiro_nas_listas: v.primeiro_nas_listas !== false,
  };
}

// Lê a configuração uma vez por visita (todas as telas compartilham o mesmo pedido)
let pedido = null;
export function carregarConfigDestaque() {
  if (!supabase) return Promise.resolve(DESTAQUE_PADRAO);
  if (!pedido) {
    pedido = supabase
      .from('configuracoes')
      .select('valor')
      .eq('chave', 'destaque')
      .maybeSingle()
      .then(({ data }) => normalizarConfigDestaque(data?.valor))
      .catch(() => DESTAQUE_PADRAO);
  }
  return pedido;
}
// Depois de salvar no painel, esquece a cópia guardada
export function esquecerConfigDestaque() {
  pedido = null;
}

export function useConfigDestaque() {
  const [config, setConfig] = useState(DESTAQUE_PADRAO);
  useEffect(() => {
    let vivo = true;
    carregarConfigDestaque().then((c) => vivo && setConfig(c));
    return () => {
      vivo = false;
    };
  }, []);
  return config;
}

// Data de hoje no formato do banco (AAAA-MM-DD), no fuso do aparelho
export function hojeISO(data = new Date()) {
  const a = data.getFullYear();
  const m = String(data.getMonth() + 1).padStart(2, '0');
  const d = String(data.getDate()).padStart(2, '0');
  return `${a}-${m}-${d}`;
}

// Situação do destaque de um local: 'sem', 'agendado', 'ativo' ou 'vencido'
export function situacaoDestaque(local, hoje = hojeISO()) {
  if (!local?.destaque) return 'sem';
  if (local.destaque_inicio && local.destaque_inicio > hoje) return 'agendado';
  if (local.destaque_fim && local.destaque_fim < hoje) return 'vencido';
  return 'ativo';
}

export function destaqueAtivo(local, hoje) {
  return situacaoDestaque(local, hoje) === 'ativo';
}

// Coloca os locais em destaque primeiro (se a configuração pedir), mantendo a ordem do resto
export function ordenarComDestaque(lista, config = DESTAQUE_PADRAO) {
  if (!config.primeiro_nas_listas) return lista;
  const hoje = hojeISO();
  return [...lista].sort((a, b) => Number(destaqueAtivo(b, hoje)) - Number(destaqueAtivo(a, hoje)));
}
