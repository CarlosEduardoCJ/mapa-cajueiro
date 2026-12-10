// Seções escondidas no painel (/admin → Página inicial).
// Além de sumir da página inicial, "Eventos" e "Notícias" desmarcados também somem do menu
// do cabeçalho, do rodapé e da faixa "O que você procura?".
import { useEffect, useState } from 'react';
import { supabase } from './supabase.js';

let cache = null; // lê o banco uma vez por visita

async function carregarOcultas() {
  if (!cache) {
    cache = supabase
      .from('secoes_inicio')
      .select('chave, visivel')
      .then(({ data }) => new Set((data || []).filter((s) => s.visivel === false).map((s) => s.chave)))
      .catch(() => new Set());
  }
  return cache;
}

// Devolve o conjunto de chaves escondidas (ex.: "eventos", "noticias")
export function useSecoesOcultas() {
  const [ocultas, setOcultas] = useState(() => new Set());
  useEffect(() => {
    let ativo = true;
    carregarOcultas().then((s) => ativo && setOcultas(s));
    return () => {
      ativo = false;
    };
  }, []);
  return ocultas;
}

// Página do menu ligada a cada seção que pode ser escondida
export const ROTA_DA_SECAO = { eventos: '/eventos', noticias: '/noticias' };
