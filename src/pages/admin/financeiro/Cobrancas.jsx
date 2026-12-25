// Cobranças internas: pendentes, vencidas, pagas, canceladas e estornadas.
// "Vencida" é calculado pelo banco (pendente com vencimento já passado).
import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { supabase } from '../../../lib/supabase.js';
import { ASAAS_HABILITADO, SITUACOES_ASAAS, SITUACOES_COBRANCA, acaoAsaas, dataBR, dataHoraBR, ler, reais } from '../../../lib/financeiro.js';
import { Carregando, Etiqueta, TabelaRolavel } from './comum.jsx';
import { DialogoPagamento } from './acoes.jsx';

export default function Cobrancas() {
  const [params, setParams] = useSearchParams();
  const situacao = params.get('situacao') || 'abertas';
  const [cobrancas, setCobrancas] = useState(null);
  const [erro, setErro] = useState(null);
  const [aviso, setAviso] = useState(null);
  const [pagando, setPagando] = useState(null); // { cobranca, assinatura }
  const [asaas, setAsaas] = useState({});        // cobranca_id → dados do Asaas
  const [enviando, setEnviando] = useState(null); // cobranca_id em envio (trava o botão)

  const carregar = useCallback(async () => {
    const r = await ler('fin_cobrancas');
    if (r.ok) setCobrancas(r.dados); else setErro(r.erro);
    if (ASAAS_HABILITADO) {
      const a = await ler('fin_cobrancas_integracao');
      if (a.ok) setAsaas(Object.fromEntries(a.dados.map((x) => [x.cobranca_id, x])));
    }
  }, []);

  // Envia ao Asaas ou confere a situação lá. "Pronto" só depois da confirmação do servidor.
  async function pedirAsaas(acao, c) {
    if (enviando) return;
    setErro(null); setAviso(null); setEnviando(c.cobranca_id);
    const r = await acaoAsaas(acao, c.cobranca_id);
    setEnviando(null);
    if (r.ok) setAviso(acao === 'enviar_cobranca' ? `Cobrança de ${c.local_nome} está no Asaas. O link de pagamento está na lista.` : 'Situação conferida no Asaas.');
    else setErro(r.erro);
    carregar();
  }
  useEffect(() => { carregar(); }, [carregar]);

  const lista = useMemo(() => (cobrancas || []).filter((c) =>
    situacao === 'todas' ? true : situacao === 'abertas' ? (c.situacao === 'pendente' || c.situacao === 'vencida') : c.situacao === situacao),
  [cobrancas, situacao]);
  const totalLista = lista.reduce((s, c) => s + c.valor_centavos, 0);

  async function abrirPagamento(c) {
    setAviso(null);
    const { data, error } = await supabase.from('assinaturas').select('*').eq('id', c.assinatura_id).maybeSingle();
    if (error || !data) return setErro('Não foi possível abrir a assinatura desta cobrança.');
    if (data.cancelada_em) return setErro('A assinatura desta cobrança foi cancelada.');
    setPagando({ cobranca: c, assinatura: data });
  }

  return (
    <div className="fin-coluna">
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
      {aviso ? <div className="aviso aviso-ok" role="status">{aviso}</div> : null}
      <div className="barra-filtros">
        <select value={situacao} onChange={(e) => setParams({ situacao: e.target.value }, { replace: true })} aria-label="Situação da cobrança">
          <option value="abertas">Em aberto (pendentes e vencidas)</option>
          {Object.entries(SITUACOES_COBRANCA).map(([k, v]) => <option key={k} value={k}>{v.rotulo}</option>)}
          <option value="todas">Todas</option>
        </select>
      </div>
      <p className="fin-nota">Para gerar uma cobrança nova, abra o estabelecimento em Assinaturas.</p>
      {!cobrancas ? <Carregando /> : lista.length === 0 ? <p className="fin-nota">Nenhuma cobrança nesta situação.</p> : (
        <>
          <p className="fin-nota">{lista.length} {lista.length === 1 ? 'cobrança' : 'cobranças'} · total {reais(totalLista)}</p>
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Estabelecimento</th><th>Vencimento</th><th>Valor</th><th>Situação</th><th>Pago em</th>{ASAAS_HABILITADO ? <th>Asaas</th> : null}<th /></tr></thead>
              <tbody>
                {lista.map((c) => (
                  <tr key={c.cobranca_id}>
                    <td><Link to={`/admin/financeiro/local/${c.local_id}`}><strong>{c.local_nome}</strong></Link></td>
                    <td>{dataBR(c.vencimento)}</td>
                    <td>{reais(c.valor_centavos)}</td>
                    <td><Etiqueta situacao={c.situacao} tipo="cobranca" /></td>
                    <td>{c.pago_em ? dataHoraBR(c.pago_em) : '—'}</td>
                    {ASAAS_HABILITADO ? (
                      <td>
                        {/^https:\/\//.test(asaas[c.cobranca_id]?.link_pagamento || '') ? (
                          <div className="fin-coluna" style={{ gap: 4 }}>
                            <a href={asaas[c.cobranca_id].link_pagamento} target="_blank" rel="noopener noreferrer">Link de pagamento</a>
                            <span className="fin-nota" style={{ margin: 0 }}>{SITUACOES_ASAAS[asaas[c.cobranca_id].asaas_status] || asaas[c.cobranca_id].asaas_status || '—'}</span>
                            {c.situacao === 'pendente' || c.situacao === 'vencida'
                              ? <button className="btn btn-contorno admin-btn-pequeno" disabled={enviando === c.cobranca_id} onClick={() => pedirAsaas('consultar_cobranca', c)}>{enviando === c.cobranca_id ? 'Conferindo…' : 'Conferir no Asaas'}</button> : null}
                          </div>
                        ) : c.situacao === 'pendente' || c.situacao === 'vencida' ? (
                          <button className="btn btn-contorno admin-btn-pequeno" disabled={enviando === c.cobranca_id} onClick={() => pedirAsaas('enviar_cobranca', c)}>
                            {enviando === c.cobranca_id ? 'Enviando…' : 'Enviar ao Asaas'}
                          </button>
                        ) : '—'}
                        {asaas[c.cobranca_id]?.erro_integracao ? <div className="aviso aviso-erro" style={{ marginTop: 4 }}>{asaas[c.cobranca_id].erro_integracao}</div> : null}
                      </td>
                    ) : null}
                    <td>{c.situacao === 'pendente' || c.situacao === 'vencida'
                      ? <button className="btn btn-azul admin-btn-pequeno" onClick={() => abrirPagamento(c)}>Registrar pagamento</button> : null}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        </>
      )}
      {pagando ? (
        <DialogoPagamento
          assinatura={pagando.assinatura}
          localNome={pagando.cobranca.local_nome}
          cobrancas={(cobrancas || []).filter((x) => x.assinatura_id === pagando.assinatura.id)}
          cobrancaInicial={pagando.cobranca.cobranca_id}
          aoFechar={() => setPagando(null)}
          aoConcluir={(t) => { setPagando(null); setAviso(t); carregar(); }}
        />
      ) : null}
    </div>
  );
}
