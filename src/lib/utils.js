// Funções auxiliares pequenas usadas em várias telas.

// Número oficial de WhatsApp do site (usado como padrão; o valor real vem da tabela configuracoes)
export const WHATSAPP_PADRAO = '5586999933162';

// Deixa o número no formato que o wa.me exige: código do país (55) + DDD + número.
// Muitos cadastros vêm só com DDD ("86 98185-8240") ou com zero na frente ("086..."). Sem o 55,
// o wa.me lê "86" como código de país (China) e abre o número errado.
export function numeroWhatsApp(numero) {
  let n = String(numero || '').replace(/\D/g, '').replace(/^0+/, '');
  if (n.length === 10 || n.length === 11) n = `55${n}`; // DDD + 8 ou 9 dígitos: número brasileiro
  return n;
}

// Monta um link de WhatsApp com mensagem pronta
export function linkWhatsApp(numero, mensagem) {
  const n = numeroWhatsApp(numero);
  if (!n) return '';
  return `https://wa.me/${n}?text=${encodeURIComponent(mensagem)}`;
}

// Links de navegação (Google Maps e Waze) a partir da latitude/longitude reais
export function linkGoogleMaps(lat, lng) {
  return `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`;
}
export function linkWaze(lat, lng) {
  return `https://waze.com/ul?ll=${lat},${lng}&navigate=yes`;
}

// Cria um identificador simples para URLs (ex.: "Pousada do Sol" -> "pousada-do-sol")
export function gerarSlug(texto) {
  return (texto || '')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 80);
}

// Primeira letra do nome, para o círculo quando não há logo
export function inicial(nome) {
  return (nome || '?').trim().charAt(0).toUpperCase();
}

// Link para um site de fora (ex.: site do estabelecimento).
// Se a equipe escreveu sem "https://" (ex.: "agendaservico.com/loja"), o navegador acharia que é uma página
// do nosso site e daria "Página não encontrada". Aqui o "https://" é colocado na frente.
// Só aceita http e https (bloqueia "javascript:" e outros, por segurança). Devolve '' se o endereço não servir.
export function linkExterno(endereco) {
  let texto = String(endereco || '').trim();
  if (!texto) return '';
  if (texto.startsWith('//')) texto = `https:${texto}`;
  else if (!/^[a-z][a-z0-9+.-]*:/i.test(texto)) texto = `https://${texto}`;
  try {
    const url = new URL(texto);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return '';
    if (!url.hostname.includes('.')) return '';
    return url.href;
  } catch {
    return '';
  }
}

// Endereço para mostrar na tela, sem "https://", "www." e a barra do fim
export function textoDoLink(endereco) {
  return String(endereco || '').replace(/^https?:\/\//i, '').replace(/^www\./i, '').replace(/\/$/, '');
}
