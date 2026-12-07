// Tradução automática do horário de funcionamento.
// O horário é cadastrado em português no painel (ex.: "Seg. a sex.: 8h–12h; Dom.: fechado").
// Aqui trocamos só as palavras conhecidas (dias da semana, "fechado", "e", "a"...)
// por uma lista fixa, sem serviço externo. O que não estiver na lista continua em português.

// "Letra" inclui acentos, para não trocar pedaços de palavras (ex.: "a" dentro de "sábado")
const ANTES = '(?<![\\p{L}])';
const DEPOIS = '(?![\\p{L}])';

// Cada regra: expressão em português → [inglês, espanhol]. A ordem importa: frases antes de palavras soltas.
const REGRAS = [
  ['aberto 24 horas', ['open 24 hours', 'abierto 24 horas']],
  ['todos os dias', ['every day', 'todos los días']],
  ['a partir d[ao]s?', ['from', 'desde las']],
  ['até [àa]s?', ['until', 'hasta las']],
  ['feriados?', ['holidays', 'festivos']],
  ['fechad[oa]', ['closed', 'cerrado']],
  ['segunda(?:-feira)?\\.?|seg\\.?', ['Mon', 'lun.']],
  ['terça(?:-feira)?\\.?|ter\\.?', ['Tue', 'mar.']],
  ['quarta(?:-feira)?\\.?|qua\\.?', ['Wed', 'mié.']],
  ['quinta(?:-feira)?\\.?|qui\\.?', ['Thu', 'jue.']],
  ['sexta(?:-feira)?\\.?|sex\\.?', ['Fri', 'vie.']],
  ['sábado\\.?|sáb\\.?|sab\\.?', ['Sat', 'sáb.']],
  ['domingo\\.?|dom\\.?', ['Sun', 'dom.']],
  ['às|as|a', ['to', 'a']],
  ['e', ['and', 'y']],
].map(([pt, trad]) => [new RegExp(ANTES + '(?:' + pt + ')' + DEPOIS, 'giu'), trad]);

// "8h" → "8:00", "5h30" → "5:30", "11:30h" → "11:30"
function horasNoFormatoInternacional(texto) {
  return texto.replace(/(\d{1,2})(?::(\d{2}))?h(\d{2})?(?![\p{L}])/gu, (_, h, m1, m2) => `${h}:${m1 || m2 || '00'}`);
}

// Mantém a maiúscula do original: "Seg." vira "Lun." no começo; "fechado" vira "cerrado"
function manterMaiuscula(original, novo) {
  if (original === original.toUpperCase() && original.length > 1) return novo.toUpperCase();
  if (original[0] === original[0].toUpperCase() && original[0] !== original[0].toLowerCase()) {
    return novo[0].toUpperCase() + novo.slice(1);
  }
  return novo;
}

export function traduzirHorario(texto, idioma) {
  if (!texto) return texto;
  // Tira o negrito em Markdown (**...**) que às vezes vem colado no cadastro
  let saida = texto.replace(/\*\*/g, '').trim();
  if (idioma !== 'en' && idioma !== 'es') return saida;
  const i = idioma === 'en' ? 0 : 1;
  for (const [regra, trad] of REGRAS) {
    saida = saida.replace(regra, (achado) => manterMaiuscula(achado, trad[i]));
  }
  return horasNoFormatoInternacional(saida);
}
