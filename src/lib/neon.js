// Conexão com o Neon (São Paulo): banco de dados (tabelas) e login da equipe.
// Usamos o cliente "compatível com Supabase" do Neon. Por isso as consultas continuam
// escritas do mesmo jeito: neon.from('locais').select(...), neon.auth.signInWithPassword(...).
// Os endereços ficam em .env.local (na Vercel, nas variáveis de ambiente do projeto).
import { createClient } from '@neon/neon-js/supabase';

// Endereço do login:
// - Painel (/admin): passa pelo próprio site (/neondb/auth → api/login-neon.js), para o cookie
//   da sessão da equipe ser do nosso endereço (o Safari bloqueia cookie de outro site).
// - Site público: o visitante fala direto com o Neon só para pegar o token anônimo (sem cookie).
const naEquipe = typeof window !== 'undefined' && window.location.pathname.startsWith('/admin');
export const urlLogin = naEquipe ? `${window.location.origin}/neondb/auth` : import.meta.env.VITE_NEON_AUTH_URL;
const urlDados = import.meta.env.VITE_NEON_DATA_API_URL; // termina em /rest/v1
const urlImagens = import.meta.env.VITE_BLOB_URL; // endereço público das imagens (Vercel Blob)

// Se a configuração faltar, mostramos um aviso claro em vez de uma tela quebrada.
export const configuracaoOk = Boolean(urlLogin && urlDados);

// allowAnonymous: quem não está logado (visitante) recebe um token anônimo do Neon.
// Esse token só lê o que está publicado: as regras ficam no banco (RLS).
export const neon = configuracaoOk
  ? createClient({
      auth: { url: urlLogin, allowAnonymous: true },
      dataApi: { url: urlDados },
    })
  : null;

// Monta o endereço de uma imagem.
// - Caminho que começa com "/" é um arquivo do próprio site (pasta public), ex.: /demo/mapa.jpg
// - Caminho sem "/" é uma imagem guardada no Vercel Blob, ex.: locais/<id>/logo.webp
export function urlImagem(caminho) {
  if (!caminho) return '';
  if (caminho.startsWith('/')) return caminho;
  if (!urlImagens) return '';
  return `${urlImagens}/${caminho}`;
}
