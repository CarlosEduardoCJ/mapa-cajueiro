// Configuração do Asaas lida dos SEGREDOS da Edge Function (nunca do Git nem do navegador).
//
//   ASAAS_AMBIENTE        sandbox (padrão) | simulador | producao
//   ASAAS_API_KEY         chave da conta do Asaas daquele ambiente
//   ASAAS_API_URL         só no "simulador" (homologação local): endereço do simulador
//   ASAAS_PERMITIR_PRODUCAO  precisa ser "sim" para falar com o Asaas de VERDADE
//   ASAAS_WEBHOOK_TOKEN   o mesmo "token de autenticação" cadastrado no webhook do Asaas
//   ROTINA_TOKEN          senha da rotina diária (quem chama a asaas-rotina)
//
// Proteções contra usar dinheiro de verdade por engano:
//   • sem ASAAS_AMBIENTE, vale "sandbox" (api-sandbox.asaas.com, sem dinheiro real);
//   • "producao" só com ASAAS_PERMITIR_PRODUCAO=sim, e a chave não pode ser de sandbox;
//   • "sandbox" recusa chave que pareça de produção;
//   • "simulador" só aceita endereço DESTE computador ou da rede interna do Docker.
// Escrito em JavaScript puro (sem Deno nem Node), para ser testado nos dois.

export const URL_SANDBOX = 'https://api-sandbox.asaas.com/v3';
export const URL_PRODUCAO = 'https://api.asaas.com/v3';

function enderecoInterno(url) {
  let u;
  try { u = new URL(url); } catch { return false; }
  if (!['http:', 'https:'].includes(u.protocol)) return false;
  const h = u.hostname;
  return h === 'localhost' || h === 'host.docker.internal' || h === '127.0.0.1' || h === '::1'
    || /^10\./.test(h) || /^192\.168\./.test(h) || /^172\.(1[6-9]|2\d|3[01])\./.test(h);
}

// Devolve { ambiente, url, chave } ou lança um erro com a explicação (sem mostrar a chave)
export function lerConfigAsaas(env) {
  const ambiente = (env.ASAAS_AMBIENTE || 'sandbox').trim();
  const chave = (env.ASAAS_API_KEY || '').trim();
  if (!chave) throw new Error('Falta o segredo ASAAS_API_KEY na Edge Function.');
  if (/\s/.test(chave)) throw new Error('ASAAS_API_KEY tem espaços: confira o segredo.');

  if (ambiente === 'sandbox') {
    if (/_prod_/.test(chave)) throw new Error('A chave parece ser de PRODUÇÃO, mas o ambiente é sandbox. Nada foi enviado.');
    return { ambiente, url: URL_SANDBOX, chave };
  }
  if (ambiente === 'simulador') {
    const url = (env.ASAAS_API_URL || '').trim().replace(/\/+$/, '');
    if (!enderecoInterno(url)) throw new Error('O simulador só pode estar neste computador ou na rede interna do Docker.');
    return { ambiente, url, chave };
  }
  if (ambiente === 'producao') {
    if (env.ASAAS_PERMITIR_PRODUCAO !== 'sim') {
      throw new Error('Asaas de produção bloqueado: falta a autorização ASAAS_PERMITIR_PRODUCAO=sim (decisão do responsável).');
    }
    if (/_hmlg_/.test(chave)) throw new Error('A chave parece ser de SANDBOX, mas o ambiente é produção.');
    return { ambiente, url: URL_PRODUCAO, chave };
  }
  throw new Error(`ASAAS_AMBIENTE inválido: use sandbox, simulador ou producao.`);
}

// Token forte: 32 a 255 caracteres, sem espaço (recomendação do Asaas para o webhook)
export function tokenForte(t) {
  return typeof t === 'string' && t.length >= 32 && t.length <= 255 && !/\s/.test(t);
}

// Compara dois textos sem vazar pelo tempo quantos caracteres batem
export function iguaisSemPressa(a, b) {
  const x = new TextEncoder().encode(String(a ?? ''));
  const y = new TextEncoder().encode(String(b ?? ''));
  let dif = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) dif |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return dif === 0;
}
