// Função da Vercel (roda no servidor, não no navegador) para as imagens do Vercel Blob.
// POST: autoriza um envio (o arquivo vai direto do navegador para o Vercel Blob).
// DELETE: apaga imagens.
// Antes de tudo, pergunta ao banco (Neon) se a pessoa logada pode mexer em imagens,
// usando o token do login dela. A chave do Vercel Blob (BLOB_READ_WRITE_TOKEN) só existe aqui.
import { handleUpload } from '@vercel/blob/client';
import { del } from '@vercel/blob';

const DADOS = process.env.VITE_NEON_DATA_API_URL;
const IMAGENS = process.env.VITE_BLOB_URL;
const TIPOS = ['image/webp', 'image/jpeg', 'image/png'];
const LIMITE_BYTES = 5 * 1024 * 1024;
// Só as pastas que o site usa; nada de ".." nem caminhos estranhos
const CAMINHO_OK = /^(locais|mapas|banners|eventos|noticias)\/[A-Za-z0-9_\-/]+\.(webp|jpe?g|png)$/;

function caminhoValido(caminho) {
  return typeof caminho === 'string' && CAMINHO_OK.test(caminho) && !caminho.includes('..');
}

// Pergunta ao banco (regra pode_imagens) com o token de quem está logado
async function podeImagens(token) {
  if (!token || !DADOS) return false;
  const resposta = await fetch(`${DADOS}/rpc/pode_imagens`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: '{}',
  });
  if (!resposta.ok) return false;
  return (await resposta.json()) === true;
}

export async function POST(request) {
  try {
    const corpo = await request.json();
    const resposta = await handleUpload({
      body: corpo,
      request,
      onBeforeGenerateToken: async (caminho, clientPayload) => {
        const { token } = JSON.parse(clientPayload || '{}');
        if (!caminhoValido(caminho)) throw new Error('Caminho de imagem inválido.');
        if (!(await podeImagens(token))) throw new Error('Sem permissão para enviar imagens.');
        return {
          allowedContentTypes: TIPOS,
          maximumSizeInBytes: LIMITE_BYTES,
          addRandomSuffix: false, // o caminho fica exatamente o que o site gravou no banco
          allowOverwrite: true, // trocar o logo de um local usa o mesmo caminho
        };
      },
    });
    return Response.json(resposta);
  } catch (erro) {
    return Response.json({ erro: erro.message }, { status: 400 });
  }
}

export async function DELETE(request) {
  try {
    const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
    if (!(await podeImagens(token))) return Response.json({ erro: 'Sem permissão.' }, { status: 403 });
    const { caminhos } = await request.json();
    const lista = (Array.isArray(caminhos) ? caminhos : []).filter(caminhoValido);
    if (lista.length) await del(lista.map((c) => `${IMAGENS}/${c}`));
    return Response.json({ apagadas: lista.length });
  } catch (erro) {
    return Response.json({ erro: erro.message }, { status: 400 });
  }
}
