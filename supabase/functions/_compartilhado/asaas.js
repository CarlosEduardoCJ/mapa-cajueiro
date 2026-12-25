// Cliente da API do Asaas (só no servidor). Toda chamada tem tempo limite e
// nunca mostra a chave nos erros. Documentação: https://docs.asaas.com/
export class ErroAsaas extends Error {
  constructor(mensagem, status) { super(mensagem); this.status = status; }
}

export function clienteAsaas({ url, chave }, { tempoLimiteMs = 10000 } = {}) {
  async function pedir(metodo, caminho, corpo) {
    const controle = new AbortController();
    const relogio = setTimeout(() => controle.abort(), tempoLimiteMs);
    let resposta;
    try {
      resposta = await fetch(`${url}${caminho}`, {
        method: metodo,
        headers: { access_token: chave, 'Content-Type': 'application/json', 'User-Agent': 'MapaCajueiro/1.0' },
        body: corpo ? JSON.stringify(corpo) : undefined,
        signal: controle.signal,
      });
    } catch (e) {
      throw new ErroAsaas(e.name === 'AbortError' ? 'O Asaas não respondeu a tempo.' : 'Não consegui falar com o Asaas.', 0);
    } finally {
      clearTimeout(relogio);
    }
    const texto = await resposta.text();
    let dados = null;
    try { dados = texto ? JSON.parse(texto) : null; } catch { /* resposta sem JSON */ }
    if (!resposta.ok) {
      const motivo = dados?.errors?.map((e) => e.description).join('; ') || `HTTP ${resposta.status}`;
      throw new ErroAsaas(`O Asaas recusou: ${motivo}`.slice(0, 300), resposta.status);
    }
    return dados;
  }
  const enc = encodeURIComponent;
  return {
    // clientes
    buscarClientePorReferencia: async (ref) => (await pedir('GET', `/customers?externalReference=${enc(ref)}`))?.data?.[0] || null,
    criarCliente: (c) => pedir('POST', '/customers', c),
    // cobranças
    buscarCobrancaPorReferencia: async (ref) => (await pedir('GET', `/payments?externalReference=${enc(ref)}`))?.data?.find((p) => !p.deleted) || null,
    criarCobranca: (c) => pedir('POST', '/payments', c),
    consultarCobranca: (id) => pedir('GET', `/payments/${enc(id)}`),
    pixCopiaECola: async (id) => (await pedir('GET', `/payments/${enc(id)}/pixQrCode`))?.payload || null,
    apagarCobranca: (id) => pedir('DELETE', `/payments/${enc(id)}`),
  };
}
