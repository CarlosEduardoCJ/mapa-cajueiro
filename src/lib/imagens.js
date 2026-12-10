// Imagens do site (logos, fotos, banners, mapa): ficam no Vercel Blob (São Paulo).
// A imagem é comprimida no navegador e vai direto para o Vercel Blob. Antes, a função
// /api/imagens (servidor da Vercel) confere no banco se a pessoa logada tem permissão.
import imageCompression from 'browser-image-compression';
import { upload } from '@vercel/blob/client';
import { neon } from './neon.js';

const TIPOS_PERMITIDOS = ['image/jpeg', 'image/png', 'image/webp'];
const LIMITE_BYTES = 5 * 1024 * 1024; // 5 MB (a função /api/imagens confere de novo)

// Reduz para no máximo 1600 px e converte para WebP.
// Com { semLimiteDeLado: true } (imagem do mapa) o tamanho em pixels NÃO é reduzido: só o peso é ajustado para caber em 5 MB.
export async function comprimirImagem(arquivo, { semLimiteDeLado = false } = {}) {
  if (!TIPOS_PERMITIDOS.includes(arquivo.type)) {
    throw new Error('Use uma imagem JPG, PNG ou WebP.');
  }
  const comprimida = await imageCompression(arquivo, {
    ...(semLimiteDeLado ? { maxSizeMB: 4.8 } : { maxWidthOrHeight: 1600 }),
    fileType: 'image/webp',
    initialQuality: 0.82,
    // Sem "web worker": com ele a biblioteca baixa um script de outro site (cdn.jsdelivr.net),
    // o que a política de segurança (CSP) do site bloqueia e a LGPD do projeto não permite.
    // A compressão roda na própria página; pode travar a tela por 1–2 segundos numa foto grande.
    useWebWorker: false,
  });
  if (comprimida.size > LIMITE_BYTES) {
    throw new Error('A imagem ficou maior que 5 MB. Escolha outra.');
  }
  return comprimida;
}

// Token do login de quem está no painel (a função /api/imagens usa para conferir a permissão)
async function tokenDoLogin() {
  const { data } = await neon.auth.getSession();
  return data?.session?.access_token || '';
}

// Envia uma imagem JÁ comprimida para o caminho informado (ex.: mapas/<id>.webp).
// Se já existir uma imagem no mesmo caminho, ela é substituída.
export async function enviarArquivoPronto(caminho, arquivoPronto) {
  await upload(caminho, arquivoPronto, {
    access: 'public',
    handleUploadUrl: '/api/imagens',
    clientPayload: JSON.stringify({ token: await tokenDoLogin() }),
    contentType: 'image/webp',
  });
  return caminho;
}

// Comprime e envia a imagem; devolve o caminho salvo
export async function enviarImagem(arquivo, caminho) {
  const pronta = await comprimirImagem(arquivo);
  return enviarArquivoPronto(caminho, pronta);
}

// Apaga imagens do Vercel Blob (ex.: fotos removidas de um local)
export async function apagarImagens(caminhos) {
  const resposta = await fetch('/api/imagens', {
    method: 'DELETE',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${await tokenDoLogin()}` },
    body: JSON.stringify({ caminhos }),
  });
  if (!resposta.ok) throw new Error('Não foi possível apagar as imagens.');
}

// Gera um nome único para arquivos de fotos
export function nomeUnico() {
  return crypto.randomUUID();
}
