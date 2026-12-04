// Mapa em "tiles" (pedaços) para o Leaflet. Os tiles ficam em public/mapa-tiles/{z}/{x}/{y}.webp
// e o arquivo meta.json diz o tamanho do mapa em "unidades" (largura 256 e altura 193,7953), o tamanho de cada tile (512 px) e os níveis de zoom.
//
// No Leaflet com L.CRS.Simple: lng vai de 0 a larguraUnidades (da esquerda para a direita) e
// lat vai de -alturaUnidades a 0 (de baixo para cima). Os marcadores do banco guardam x e y
// "normalizados" (0 a 1, com 0,0 no canto superior esquerdo). A conversão é:
//   lat = -(y * alturaUnidades)      lng = x * larguraUnidades
//   x = lng / larguraUnidades        y = -lat / alturaUnidades
import { useEffect, useState } from 'react';

// O "?v=" muda quando o mapa é refeito: os tiles ficam guardados no navegador por 1 ano (vercel.json),
// e a versão nova do meta.json faz o navegador buscar os tiles novos.
export const URL_TILES = '/mapa-tiles/{z}/{x}/{y}.webp?v={versao}';
export const URL_META = '/mapa-tiles/meta.json';
// Versão "deitada" (girada 90° no sentido horário), usada na tela cheia com o celular em pé.
// O meta.json dela tem "girado": true e as conversões abaixo giram as posições sozinhas
// (o banco continua guardando x e y do mapa normal).
export const URL_TILES_GIRADO = '/mapa-tiles-girado/{z}/{x}/{y}.webp?v={versao}';
export const URL_META_GIRADO = '/mapa-tiles-girado/meta.json';
export const COR_FUNDO_MAPA = '#298FD3';

const limitar01 = (v) => Math.min(1, Math.max(0, v));

// Posição do banco (x, y de 0 a 1) -> [lat, lng] do Leaflet
export function paraLatLng(x, y, meta) {
  // mapa girado 90° no sentido horário: o ponto (x, y) do mapa normal vai para (1 - y, x)
  const [gx, gy] = meta.girado ? [1 - Number(y), Number(x)] : [Number(x), Number(y)];
  return [-(gy * meta.alturaUnidades), gx * meta.larguraUnidades];
}

// [lat, lng] do Leaflet -> posição para salvar no banco (x, y de 0 a 1)
export function deLatLng(lat, lng, meta) {
  const gx = limitar01(lng / meta.larguraUnidades);
  const gy = limitar01(-lat / meta.alturaUnidades);
  // volta do mapa girado para o mapa normal: (gx, gy) -> (gy, 1 - gx)
  return meta.girado ? { x: gy, y: 1 - gx } : { x: gx, y: gy };
}

// Limites do mapa no formato do Leaflet: [[sul, oeste], [norte, leste]]
export function limitesDoMapa(meta) {
  return [
    [-meta.alturaUnidades, 0],
    [0, meta.larguraUnidades],
  ];
}

// Lê o meta.json uma vez só e guarda (todas as telas usam o mesmo)
const promessas = {};
function carregarMeta(url) {
  if (!promessas[url]) {
    promessas[url] = fetch(url)
      .then((r) => (r.ok ? r.json() : null))
      .then((m) => (m && m.larguraUnidades > 0 && m.alturaUnidades > 0 ? m : null))
      .catch(() => null);
  }
  return promessas[url];
}

// Hook: { meta, carregando }. Se o meta.json não existir ou falhar, meta fica null
// (aí as telas usam a imagem única do mapa, como antes).
// useMetaTiles(true) lê o meta.json da versão girada.
export function useMetaTiles(girado = false) {
  const [estado, setEstado] = useState({ meta: null, carregando: true });
  useEffect(() => {
    let vivo = true;
    carregarMeta(girado ? URL_META_GIRADO : URL_META).then((meta) => {
      if (vivo) setEstado({ meta, carregando: false });
    });
    return () => {
      vivo = false;
    };
  }, [girado]);
  return estado;
}
