// Resumo financeiro: o que entrou, o que falta receber, como estão as assinaturas e o que vence logo.
// Todos os números vêm do banco (fin_resumo e fin_situacao_locais).
import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { SITUACOES, dataBR, hojeFortaleza, ler, reais } from '../../../lib/financeiro.js';
import { Carregando, Etiqueta, TabelaRolavel } from './comum.jsx';

// Períodos prontos (só preenchem as datas; a soma é feita no banco)
function periodo(tipo) {
  const hoje = hojeFortaleza();
  const [a, m] = hoje.split('-').map(Number);
  const iso = (ano, mes, dia) => `${ano}-${String(mes).padStart(2, '0')}-${String(dia).padStart(2, '0')}`;
  const ultimoDia = (ano, mes) => new Date(Date.UTC(ano, mes, 0)).getUTCDate();
  if (tipo === 'mes_passado') {
    const ano = m === 1 ? a - 1 : a;
    const mes = m === 1 ? 12 : m - 1;
    return { inicio: iso(ano, mes, 1), fim: iso(ano, mes, ultimoDia(ano, mes)) };
  }
  if (tipo === 'ano') return { inicio: iso(a, 1, 1), fim: iso(a, 12, 31) };
  return { inicio: iso(a, m, 1), fim: iso(a, m, ultimoDia(a, m)) };
}

const ORDEM_CONTAGEM = ['em_dia', 'em_tolerancia', 'suspensa', 'aguardando_pagamento', 'cortesia', 'isento', 'sem_assinatura', 'cancelada_no_periodo'];

export default function Resumo() {
  const [tipoPeriodo, setTipoPeriodo] = useState('mes');
  const [datas, setDatas] = useState(() => periodo('mes'));
  const [resumo, setResumo] = useState(null);
  const [locais, setLocais] = useState(null);
  const [erro, setErro] = useState(null);

  useEffect(() => {
    let vivo = true;
    setResumo(null);
    ler('fin_resumo', { p_inicio: datas.inicio, p_fim: datas.fim }).then((r) => {
      if (!vivo) return;
      if (r.ok) setResumo(r.dados);
      else setErro(r.erro);
    });
    return () => { vivo = false; };
  }, [datas]);

  useEffect(() => {
    ler('fin_situacao_locais').then((r) => (r.ok ? setLocais(r.dados) : setErro(r.erro)));
  }, []);

  const publicados = useMemo(() => (locais || []).filter((l) => l.local_status === 'publicado'), [locais]);
  const contagem = useMemo(() => {
    const c = {};
    publicados.forEach((l) => { c[l.situacao] = (c[l.situacao] || 0) + 1; });
    return c;
  }, [publicados]);
  // Próximos 15 dias (o banco já calcula quantos dias faltam)
  const proximos = useMemo(
    () => publicados
      .filter((l) => l.assinatura_id && !l.cancelada_em && l.dias_para_vencer !== null && l.dias_para_vencer >= 0 && l.dias_para_vencer <= 15)
      .sort((x, y) => x.dias_para_vencer - y.dias_para_vencer),
    [publicados],
  );
  const atencao = (locais || []).filter((l) => l.revisao_pendente || l.sincronizar_asaas);
  const ocultosSeLigada = publicados.filter((l) => l.ficaria_oculto).length;

  function escolherPeriodo(tipo) {
    setTipoPeriodo(tipo);
    if (tipo !== 'outro') setDatas(periodo(tipo));
  }

  return (
    <div className="fin-coluna">
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}

      {resumo && !resumo.cobranca_ativa ? (
        <div className="aviso aviso-info">
          <strong>A cobrança está desligada no site.</strong> Nenhum estabelecimento é ocultado agora, mesmo vencido.
          {locais ? <> Se ela fosse ligada hoje, <strong>{ocultosSeLigada}</strong> {ocultosSeLigada === 1 ? 'publicado ficaria oculto' : 'publicados ficariam ocultos'} (veja em <Link to="/admin/financeiro/configuracoes">Configurações → Simulação</Link>).</> : null}
        </div>
      ) : null}

      <section className="cartao fin-coluna">
        <div className="fin-linha-titulo">
          <h2>Dinheiro</h2>
          <div className="fin-periodo">
            <select value={tipoPeriodo} onChange={(e) => escolherPeriodo(e.target.value)} aria-label="Período">
              <option value="mes">Este mês</option>
              <option value="mes_passado">Mês passado</option>
              <option value="ano">Este ano</option>
              <option value="outro">Outras datas…</option>
            </select>
            {tipoPeriodo === 'outro' ? (
              <>
                <input type="date" value={datas.inicio} onChange={(e) => setDatas((d) => ({ ...d, inicio: e.target.value }))} aria-label="De" />
                <input type="date" value={datas.fim} onChange={(e) => setDatas((d) => ({ ...d, fim: e.target.value }))} aria-label="Até" />
              </>
            ) : null}
          </div>
        </div>
        {!resumo ? <Carregando /> : (
          <div className="grade-numeros">
            <div className="fin-numero fin-numero-verde">
              <span>Recebido no período</span>
              <strong>{reais(resumo.recebido_centavos)}</strong>
              <small>{resumo.pagamentos_no_periodo} {resumo.pagamentos_no_periodo === 1 ? 'pagamento confirmado' : 'pagamentos confirmados'} ({dataBR(resumo.inicio)} a {dataBR(resumo.fim)})</small>
            </div>
            <div className="fin-numero">
              <span>A receber (no prazo)</span>
              <strong>{reais(resumo.a_receber_centavos)}</strong>
              <small>Cobranças pendentes que ainda não venceram</small>
            </div>
            <div className="fin-numero fin-numero-vermelho">
              <span>Cobranças vencidas</span>
              <strong>{reais(resumo.vencido_centavos)}</strong>
              <small><Link to="/admin/financeiro/cobrancas?situacao=vencida">Ver as cobranças vencidas</Link></small>
            </div>
            <div className="fin-numero">
              <span>Estornado no período</span>
              <strong>{reais(resumo.estornado_centavos)}</strong>
              <small>Não entra no "recebido"</small>
            </div>
          </div>
        )}
      </section>

      <section className="cartao fin-coluna">
        <h2>Assinaturas dos estabelecimentos publicados</h2>
        {!locais ? <Carregando /> : (
          <div className="fin-contagens">
            {ORDEM_CONTAGEM.filter((s) => contagem[s]).map((s) => (
              <Link key={s} to={`/admin/financeiro/assinaturas?situacao=${s}`} className="fin-contagem" style={{ borderColor: SITUACOES[s].fundo }}>
                <strong style={{ color: SITUACOES[s].cor }}>{contagem[s]}</strong>
                <span>{SITUACOES[s].rotulo}</span>
              </Link>
            ))}
            {publicados.length === 0 ? <p style={{ margin: 0, color: '#4A6380' }}>Nenhum local publicado.</p> : null}
          </div>
        )}
        <p className="fin-nota">
          <strong>Vencidas</strong> = em tolerância (venceu há até 3 dias, ainda aparece) + suspensas (venceu há mais de 3 dias).
        </p>
      </section>

      <section className="cartao fin-coluna">
        <h2>Vence nos próximos 15 dias</h2>
        {!locais ? <Carregando /> : proximos.length === 0 ? (
          <p style={{ margin: 0, color: '#4A6380' }}>Nada vence nos próximos 15 dias.</p>
        ) : (
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Estabelecimento</th><th>Situação</th><th>Vence em</th><th>Valor</th><th>Responsável</th></tr></thead>
              <tbody>
                {proximos.map((l) => (
                  <tr key={l.local_id}>
                    <td><Link to={`/admin/financeiro/local/${l.local_id}`}><strong>{l.local_nome}</strong></Link></td>
                    <td><Etiqueta situacao={l.situacao} /></td>
                    <td>{dataBR(l.vence_em)} <span className="fin-cinza">({l.dias_para_vencer === 0 ? 'hoje' : `em ${l.dias_para_vencer} ${l.dias_para_vencer === 1 ? 'dia' : 'dias'}`})</span></td>
                    <td>{l.assinatura_tipo === 'cortesia' ? 'Cortesia' : reais(l.valor_centavos)}</td>
                    <td>{l.contato_nome || <span className="fin-cinza">—</span>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        )}
      </section>

      {atencao.length ? (
        <section className="cartao fin-coluna">
          <h2>Precisa de atenção</h2>
          <ul className="fin-lista">
            {atencao.map((l) => (
              <li key={l.local_id}>
                <Link to={`/admin/financeiro/local/${l.local_id}`}><strong>{l.local_nome}</strong></Link>
                {l.revisao_pendente ? ' · houve estorno de um pagamento antigo: confira o vencimento' : ''}
                {l.sincronizar_asaas ? ' · preço mudou e precisa ser atualizado no Asaas' : ''}
              </li>
            ))}
          </ul>
        </section>
      ) : null}
    </div>
  );
}
