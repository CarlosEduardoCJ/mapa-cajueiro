// Ficha financeira de um local: situação, assinatura, ações e histórico completo
// (assinaturas anteriores, pagamentos, cobranças e, para o admin, a auditoria).
import { useCallback, useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { useAuth } from '../../../lib/AuthContext.jsx';
import { supabase } from '../../../lib/supabase.js';
import { FORMAS, SITUACOES, dataBR, dataHoraBR, ler, reais } from '../../../lib/financeiro.js';
import { mensagemAmigavel } from '../../../lib/erros.js';
import { Carregando, Etiqueta, TabelaRolavel } from './comum.jsx';
import {
  DialogoCancelar, DialogoCobranca, DialogoCortesia, DialogoEstorno, DialogoIsencao, DialogoNovaAssinatura,
  DialogoPagamento, DialogoPreco, DialogoResponsavel, DialogoVencimento,
} from './acoes.jsx';

const TIPO_PERIODO = { primeira: '1º pagamento', renovacao: 'Renovação', reativacao: 'Reativação (após suspensão)' };
const NOME_ACAO = {
  criar_assinatura: 'Criou a assinatura', conceder_cortesia: 'Concedeu cortesia', criar_cobranca: 'Gerou cobrança',
  registrar_pagamento: 'Registrou pagamento', estornar_pagamento: 'Registrou estorno', cancelar_assinatura: 'Cancelou a assinatura',
  alterar_vencimento: 'Alterou o vencimento', alterar_valor_assinatura: 'Alterou o preço', definir_isencao: 'Mudou a isenção',
  vincular_contato: 'Mudou o responsável', ativacao_comercial_inicial: 'Ativação comercial', insert: 'Criou', update: 'Alterou',
};

export default function LocalFinanceiro() {
  const { id } = useParams();
  const { perfil } = useAuth();
  const admin = perfil?.papel === 'admin';
  const [local, setLocal] = useState(null);
  const [assinaturas, setAssinaturas] = useState([]);
  const [pagamentos, setPagamentos] = useState([]);
  const [cobrancas, setCobrancas] = useState([]);
  const [contatos, setContatos] = useState([]);
  const [planos, setPlanos] = useState([]);
  const [auditoria, setAuditoria] = useState(null);
  const [erro, setErro] = useState(null);
  const [aviso, setAviso] = useState(null);
  const [dialogo, setDialogo] = useState(null); // { tipo, dados }

  const carregar = useCallback(async () => {
    setErro(null);
    const sit = await ler('fin_situacao_locais');
    if (!sit.ok) return setErro(sit.erro);
    const l = sit.dados.find((x) => x.local_id === id);
    if (!l) return setErro('Local não encontrado.');
    setLocal(l);

    const { data: ass, error: e1 } = await supabase.from('assinaturas').select('*').eq('local_id', id).order('criado_em', { ascending: false });
    if (e1) return setErro(mensagemAmigavel(e1, 'carregar as assinaturas'));
    setAssinaturas(ass || []);
    const ids = (ass || []).map((a) => a.id);
    if (ids.length) {
      const { data: pags, error: e2 } = await supabase.from('pagamentos').select('*').in('assinatura_id', ids).order('pago_em', { ascending: false });
      if (e2) return setErro(mensagemAmigavel(e2, 'carregar os pagamentos'));
      setPagamentos(pags || []);
    } else setPagamentos([]);
    const cob = await ler('fin_cobrancas');
    if (cob.ok) setCobrancas(cob.dados.filter((c) => c.local_id === id));
    const [{ data: cts }, { data: pls }] = await Promise.all([
      supabase.from('contatos_financeiros').select('id, nome').order('nome'),
      supabase.from('planos').select('*').order('nome'),
    ]);
    setContatos(cts || []);
    setPlanos(pls || []);
    if (admin) {
      const alvos = [...ids, id];
      const { data: aud } = await supabase.from('auditoria_financeira')
        .select('id, criado_em, usuario_id, acao, entidade, motivo')
        .in('entidade_id', alvos).order('criado_em', { ascending: false }).limit(100);
      setAuditoria(aud || []);
    }
  }, [id, admin]);

  useEffect(() => { carregar(); }, [carregar]);

  function concluir(texto) {
    setDialogo(null);
    setAviso(texto);
    carregar();
  }
  function abrir(tipo, dados = null) {
    setAviso(null);
    setDialogo({ tipo, dados });
  }

  if (erro) return <div className="aviso aviso-erro">{erro}</div>;
  if (!local) return <Carregando />;

  const vigente = assinaturas.find((a) => !a.cancelada_em) || null;
  const paga = vigente?.tipo === 'paga' ? vigente : null;
  const comum = { localNome: local.local_nome, aoFechar: () => setDialogo(null), aoConcluir: concluir };

  return (
    <div className="fin-coluna">
      <Link to="/admin/financeiro/assinaturas" className="fin-voltar">← Todas as assinaturas</Link>
      {aviso ? <div className="aviso aviso-ok" role="status">{aviso}</div> : null}

      <section className="cartao fin-coluna">
        <div className="fin-linha-titulo">
          <div>
            <h2 style={{ margin: 0 }}>{local.local_nome}</h2>
            <span className="fin-cinza">
              {local.local_tipo === 'ponto_turistico' ? 'Ponto turístico' : 'Estabelecimento'} · {local.local_status === 'publicado' ? 'publicado' : local.local_status}
            </span>
          </div>
          <Etiqueta situacao={local.situacao} />
        </div>
        <p className="fin-nota" style={{ margin: 0 }}>{SITUACOES[local.situacao]?.explica}</p>
        {local.isento ? <div className="aviso aviso-info">Isento. Motivo: {local.motivo_isencao}</div> : null}
        {local.revisao_pendente ? <div className="aviso aviso-erro">Houve estorno de um pagamento antigo. Confira se o vencimento está certo e ajuste em "Alterar vencimento".</div> : null}
        {local.local_status !== 'publicado' ? (
          <div className="aviso aviso-info">Este local não está publicado. Pagar <strong>não</strong> publica: a publicação é decidida em Locais.</div>
        ) : null}

        <dl className="fin-dados">
          <div><dt>Assinatura</dt><dd>{vigente ? (vigente.tipo === 'paga' ? 'Paga' : 'Cortesia') : 'Nenhuma em vigor'}</dd></div>
          {paga ? <div><dt>Preço</dt><dd>{reais(paga.valor_centavos)} · {paga.meses === 1 ? 'mensal' : `a cada ${paga.meses} meses`}</dd></div> : null}
          {vigente ? <div><dt>{paga && !local.tem_pagamento ? 'Data-limite do 1º pagamento' : 'Vencimento'}</dt><dd>{dataBR(vigente.vence_em)}</dd></div> : null}
          <div><dt>Responsável</dt><dd>{local.contato_nome || '—'}</dd></div>
          <div><dt>Se a cobrança fosse ligada hoje</dt><dd>{local.local_status !== 'publicado' ? 'Não aparece (editorial)' : local.ficaria_oculto ? 'Ficaria oculto' : 'Continua no site'}</dd></div>
        </dl>

        <div className="fin-acoes">
          {paga ? <button className="btn btn-azul" onClick={() => abrir('pagamento')}>Registrar pagamento</button> : null}
          {paga ? <button className="btn btn-contorno" onClick={() => abrir('cobranca')}>Gerar cobrança</button> : null}
          {!paga && !local.isento ? <button className="btn btn-azul" onClick={() => abrir('nova')}>Nova assinatura paga</button> : null}
          {!paga && !local.isento ? <button className="btn btn-contorno" onClick={() => abrir('cortesia')}>Conceder cortesia</button> : null}
          {vigente ? <button className="btn btn-contorno" onClick={() => abrir('responsavel')}>Responsável</button> : null}
          {paga ? <button className="btn btn-contorno" onClick={() => abrir('preco')}>Alterar preço</button> : null}
          {vigente ? <button className="btn btn-contorno" onClick={() => abrir('vencimento')}>Alterar vencimento</button> : null}
          {vigente ? <button className="btn btn-perigo" onClick={() => abrir('cancelar')}>Cancelar assinatura</button> : null}
          <button className="btn btn-perigo" onClick={() => abrir('isencao')}>{local.isento ? 'Tirar isenção' : 'Isentar'}</button>
        </div>
      </section>

      <section className="cartao fin-coluna">
        <h2>Pagamentos</h2>
        {pagamentos.length === 0 ? <p className="fin-nota" style={{ margin: 0 }}>Nenhum pagamento registrado.</p> : (
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Pago em</th><th>Valor</th><th>Forma</th><th>Tipo</th><th>Vencimento antes → depois</th><th /></tr></thead>
              <tbody>
                {pagamentos.map((p) => (
                  <tr key={p.id} className={p.estornado_em ? 'fin-linha-estornada' : ''}>
                    <td>{dataHoraBR(p.pago_em)}</td>
                    <td>{reais(p.valor_centavos)}</td>
                    <td>{FORMAS.find((f) => f.valor === p.forma)?.rotulo || p.forma}</td>
                    <td>{TIPO_PERIODO[p.tipo_periodo] || p.tipo_periodo}{p.fora_de_ordem ? ' · fora de ordem' : ''}</td>
                    <td>{dataBR(p.vence_em_antes)} → {dataBR(p.vence_em_depois)}</td>
                    <td>
                      {p.estornado_em
                        ? <span className="fin-texto-vermelho" title={p.motivo_estorno || ''}>Estornado em {dataBR(p.estornado_em)}</span>
                        : <button className="btn btn-perigo admin-btn-pequeno" onClick={() => abrir('estorno', p)}>Estornar</button>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        )}
      </section>

      <section className="cartao fin-coluna">
        <h2>Cobranças</h2>
        {cobrancas.length === 0 ? <p className="fin-nota" style={{ margin: 0 }}>Nenhuma cobrança gerada.</p> : (
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Vencimento</th><th>Valor</th><th>Situação</th><th>Pago em</th><th /></tr></thead>
              <tbody>
                {cobrancas.map((c) => (
                  <tr key={c.cobranca_id}>
                    <td>{dataBR(c.vencimento)}</td>
                    <td>{reais(c.valor_centavos)}</td>
                    <td><Etiqueta situacao={c.situacao} tipo="cobranca" /></td>
                    <td>{c.pago_em ? dataHoraBR(c.pago_em) : '—'}</td>
                    <td>
                      {paga && c.assinatura_id === paga.id && (c.situacao === 'pendente' || c.situacao === 'vencida')
                        ? <button className="btn btn-azul admin-btn-pequeno" onClick={() => abrir('pagamento', c.cobranca_id)}>Registrar pagamento</button> : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        )}
      </section>

      <section className="cartao fin-coluna">
        <h2>Histórico de assinaturas</h2>
        {assinaturas.length === 0 ? <p className="fin-nota" style={{ margin: 0 }}>Nenhuma assinatura.</p> : (
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Criada em</th><th>Tipo</th><th>Valor</th><th>Início</th><th>Vencimento</th><th>Encerramento</th></tr></thead>
              <tbody>
                {assinaturas.map((a) => (
                  <tr key={a.id}>
                    <td>{dataHoraBR(a.criado_em)}</td>
                    <td>{a.tipo === 'paga' ? 'Paga' : 'Cortesia'}{a.observacoes ? <div className="fin-cinza">{a.observacoes}</div> : null}</td>
                    <td>{a.tipo === 'paga' ? reais(a.valor_centavos) : '—'}</td>
                    <td>{dataBR(a.inicio)}</td>
                    <td>{dataBR(a.vence_em)}</td>
                    <td>{a.cancelada_em ? <>{dataBR(a.cancelada_em)}<div className="fin-cinza">{a.motivo_cancelamento}</div></> : 'Em vigor'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        )}
      </section>

      {admin ? (
        <section className="cartao fin-coluna">
          <h2>Auditoria (só administradores)</h2>
          {auditoria === null ? <Carregando /> : auditoria.length === 0 ? <p className="fin-nota" style={{ margin: 0 }}>Nada registrado.</p> : (
            <ul className="fin-lista">
              {auditoria.map((r) => (
                <li key={r.id}>
                  <strong>{dataHoraBR(r.criado_em)}</strong> · {NOME_ACAO[r.acao] || r.acao}
                  {r.motivo ? <> · <em>{r.motivo}</em></> : null}
                </li>
              ))}
            </ul>
          )}
        </section>
      ) : null}

      {dialogo?.tipo === 'nova' ? <DialogoNovaAssinatura local={local} planos={planos} contatos={contatos} aoFechar={comum.aoFechar} aoConcluir={concluir} /> : null}
      {dialogo?.tipo === 'pagamento' ? <DialogoPagamento {...comum} assinatura={paga} cobrancas={cobrancas.filter((c) => c.assinatura_id === paga.id)} cobrancaInicial={dialogo.dados} /> : null}
      {dialogo?.tipo === 'cobranca' ? <DialogoCobranca {...comum} assinatura={paga} /> : null}
      {dialogo?.tipo === 'cortesia' ? <DialogoCortesia local={local} aoFechar={comum.aoFechar} aoConcluir={concluir} /> : null}
      {dialogo?.tipo === 'vencimento' ? <DialogoVencimento {...comum} assinatura={vigente} /> : null}
      {dialogo?.tipo === 'preco' ? <DialogoPreco {...comum} assinatura={paga} /> : null}
      {dialogo?.tipo === 'cancelar' ? <DialogoCancelar {...comum} assinatura={vigente} /> : null}
      {dialogo?.tipo === 'estorno' ? <DialogoEstorno {...comum} pagamento={dialogo.dados} /> : null}
      {dialogo?.tipo === 'isencao' ? <DialogoIsencao local={local} aoFechar={comum.aoFechar} aoConcluir={concluir} /> : null}
      {dialogo?.tipo === 'responsavel' ? <DialogoResponsavel {...comum} assinatura={vigente} contatos={contatos} /> : null}
    </div>
  );
}
