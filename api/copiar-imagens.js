// Função TEMPORÁRIA da mudança Supabase → Vercel Blob (apagar depois da mudança).
// Copia para o Vercel Blob, no MESMO caminho, todas as imagens que o banco usa.
// Só o admin consegue rodar (conferido no banco com o token do login).
import { put } from '@vercel/blob';

const DADOS = process.env.VITE_NEON_DATA_API_URL;
// Endereço público antigo das imagens no Supabase (bucket "midia")
const ORIGEM = 'https://ltptfodjglcidxpsiada.supabase.co/storage/v1/object/public/midia/';
const ONDE_TEM_IMAGEM = [
  ['locais', 'logo_path'],
  ['fotos', 'path'],
  ['mapas', 'imagem_path'],
  ['banners', 'imagem_path'],
  ['eventos', 'imagem_path'],
  ['noticias', 'imagem_path'],
];

async function consultar(caminho, token, opcoes = {}) {
  const resposta = await fetch(`${DADOS}/${caminho}`, {
    ...opcoes,
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
  });
  if (!resposta.ok) throw new Error(`Banco respondeu ${resposta.status} em ${caminho}`);
  return resposta.json();
}

export async function POST(request) {
  try {
    const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
    if (!token) return Response.json({ erro: 'Entre no painel primeiro.' }, { status: 401 });
    const ehAdmin = await consultar('rpc/eh_admin', token, { method: 'POST', body: '{}' });
    if (ehAdmin !== true) return Response.json({ erro: 'Só o admin pode copiar as imagens.' }, { status: 403 });

    // Junta todos os caminhos de imagem guardados no banco (sem repetir)
    const caminhos = new Set();
    for (const [tabela, coluna] of ONDE_TEM_IMAGEM) {
      const linhas = await consultar(`${tabela}?select=${coluna}`, token);
      for (const linha of linhas) {
        const c = linha[coluna];
        if (c && !c.startsWith('/')) caminhos.add(c);
      }
    }

    return Response.json(await copiar(caminhos));
  } catch (erro) {
    return Response.json({ erro: erro.message }, { status: 500 });
  }
}

// GET TEMPORÁRIO (só durante a mudança): ?chave=...&caminhos=a,b,c
// A chave fica na variável COPIA_IMAGENS_CHAVE da prévia. Sem a variável, recusa tudo.
const CAMINHO_OK = /^(locais|mapas|banners|eventos|noticias)\/[A-Za-z0-9_\-/]+\.(webp|jpe?g|png)$/;
export async function GET(request) {
  const url = new URL(request.url);
  const esperada = process.env.COPIA_IMAGENS_CHAVE;
  if (!esperada || url.searchParams.get('chave') !== esperada) {
    return Response.json({ erro: 'Não autorizado.' }, { status: 401 });
  }
  const lista = (url.searchParams.get('caminhos') || '').split(',').filter((c) => CAMINHO_OK.test(c) && !c.includes('..'));
  return Response.json(await copiar(new Set(lista)));
}

// Copia cada caminho do Supabase para o Vercel Blob (mesmo caminho)
async function copiar(caminhos) {
  {
    const copiadas = [];
    const falhas = [];
    for (const c of caminhos) {
      try {
        const original = await fetch(ORIGEM + c.split('/').map(encodeURIComponent).join('/'));
        if (!original.ok) throw new Error(`Supabase respondeu ${original.status}`);
        const conteudo = Buffer.from(await original.arrayBuffer());
        const salvo = await put(c, conteudo, {
          access: 'public',
          addRandomSuffix: false,
          allowOverwrite: true,
          contentType: original.headers.get('content-type') || 'image/webp',
        });
        copiadas.push(salvo.url);
      } catch (erro) {
        falhas.push(`${c}: ${erro.message}`);
      }
    }
    return { total: caminhos.size, copiadas: copiadas.length, exemplo: copiadas[0] || null, falhas };
  }
}
