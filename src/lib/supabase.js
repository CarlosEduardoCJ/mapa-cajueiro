// Conexões do site.
// - Supabase: login da equipe (com o código no celular) e imagens (bucket "midia").
// - Neon (São Paulo): as tabelas (locais, categorias, mapa, eventos...), quando as variáveis
//   VITE_NEON_DATA_API_URL e VITE_NEON_TOKEN_VISITANTE existem. Sem elas, as tabelas
//   continuam vindo do Supabase. É assim que dá para voltar atrás rápido: basta tirar as
//   duas variáveis na Vercel e publicar de novo.
// As chaves ficam em .env.local (na Vercel, nas variáveis de ambiente do projeto).
import { createClient } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL;
const chave = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
const neonUrl = import.meta.env.VITE_NEON_DATA_API_URL; // termina em /rest/v1
const neonTokenVisitante = import.meta.env.VITE_NEON_TOKEN_VISITANTE; // público, só leitura

// Se a configuração faltar, mostramos um aviso claro em vez de uma tela quebrada.
export const configuracaoOk = Boolean(url && chave);

export const supabase = configuracaoOk ? createClient(url, chave) : null;

// true quando as tabelas vêm do Neon
export const bancoNeon = Boolean(supabase && neonUrl && neonTokenVisitante);

if (bancoNeon) {
  // A Data API do Neon fala a mesma "língua" do Supabase (PostgREST), então usamos o mesmo
  // cliente apontando para ela. O cliente monta o endereço como <base>/rest/v1.
  const base = neonUrl.replace(/\/rest\/v1\/?$/, '');
  const neon = createClient(base, neonTokenVisitante, {
    // Em cada pedido: quem está logado manda o próprio token do Supabase (o Neon confere a
    // assinatura com a chave pública do Supabase, publicada em /neon-jwks.json);
    // o visitante manda o token público de visitante, que só permite ler o que está publicado.
    accessToken: async () => {
      const { data } = await supabase.auth.getSession();
      return data?.session?.access_token ?? neonTokenVisitante;
    },
    global: { fetch: fetchNeon },
  });
  // Daqui para frente, supabase.from(...) e supabase.rpc(...) vão para o Neon.
  // O resto (supabase.auth e supabase.storage) continua no Supabase.
  supabase.from = (tabela) => neon.from(tabela);
  supabase.rpc = (funcao, argumentos, opcoes) => neon.rpc(funcao, argumentos, opcoes);
}

// O Neon não usa a chave do Supabase nem a identificação da biblioteca: tiramos esses
// cabeçalhos para o navegador não precisar pedir licença extra (CORS) ao Neon.
function fetchNeon(entrada, opcoes = {}) {
  const cabecalhos = new Headers(opcoes.headers);
  cabecalhos.delete('apikey');
  cabecalhos.delete('x-client-info');
  return fetch(entrada, { ...opcoes, headers: cabecalhos });
}

// Nome do bucket de imagens (criado no banco pelas migrações)
export const BUCKET_MIDIA = 'midia';

// Monta o endereço de uma imagem.
// - Caminho que começa com "/" é um arquivo do próprio site (pasta public), ex.: /demo/mapa.jpg
// - Caminho sem "/" é uma imagem guardada no bucket "midia" do Supabase, ex.: locais/<id>/logo.webp
export function urlImagem(caminho) {
  if (!caminho) return '';
  if (caminho.startsWith('/')) return caminho;
  if (!url) return '';
  return `${url}/storage/v1/object/public/${BUCKET_MIDIA}/${caminho}`;
}
