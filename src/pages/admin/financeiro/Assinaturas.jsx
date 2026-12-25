// Lista de todos os locais com a situação comercial calculada pelo banco.
// Clicar num local abre a ficha financeira dele (pagamentos, cobranças, ações, histórico).
import { useEffect, useMemo, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { SITUACOES, dataBR, ler, reais } from '../../../lib/financeiro.js';
import { Carregando, Etiqueta, TabelaRolavel } from './comum.jsx';

const STATUS_LOCAL = { publicado: 'Publicado', rascunho: 'Rascunho', inativo: 'Inativo' };

export default function Assinaturas() {
  const [params, setParams] = useSearchParams();
  const [locais, setLocais] = useState(null);
  const [erro, setErro] = useState(null);
  const [busca, setBusca] = useState('');
  const situacao = params.get('situacao') || '';
  const status = params.get('status') ?? 'publicado';

  useEffect(() => {
    ler('fin_situacao_locais').then((r) => (r.ok ? setLocais(r.dados) : setErro(r.erro)));
  }, []);

  function filtrar(chave, valor) {
    const p = new URLSearchParams(params);
    if (valor) p.set(chave, valor); else p.delete(chave);
    if (chave === 'status' && !valor) p.set('status', '');
    setParams(p, { replace: true });
  }

  const lista = useMemo(() => {
    const termo = busca.trim().toLowerCase();
    return (locais || []).filter((l) =>
      (!situacao || l.situacao === situacao) &&
      (!status || l.local_status === status) &&
      (!termo || l.local_nome.toLowerCase().includes(termo) || (l.contato_nome || '').toLowerCase().includes(termo)));
  }, [locais, situacao, status, busca]);

  return (
    <div className="fin-coluna">
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
      <div className="barra-filtros">
        <input type="search" placeholder="Buscar estabelecimento ou responsável" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label="Buscar" />
        <select value={situacao} onChange={(e) => filtrar('situacao', e.target.value)} aria-label="Situação">
          <option value="">Todas as situações</option>
          {Object.entries(SITUACOES).map(([k, v]) => <option key={k} value={k}>{v.rotulo}</option>)}
        </select>
        <select value={status} onChange={(e) => filtrar('status', e.target.value)} aria-label="Publicação">
          <option value="publicado">Só publicados</option>
          <option value="">Todos (inclusive rascunhos e inativos)</option>
          <option value="rascunho">Rascunhos</option>
          <option value="inativo">Inativos</option>
        </select>
      </div>

      {!locais ? <Carregando /> : (
        <>
          <p className="fin-nota">{lista.length} {lista.length === 1 ? 'estabelecimento' : 'estabelecimentos'}</p>
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead>
                <tr><th>Estabelecimento</th><th>Situação</th><th>Vencimento</th><th>Valor</th><th>Responsável</th><th>Se a cobrança fosse ligada</th></tr>
              </thead>
              <tbody>
                {lista.map((l) => (
                  <tr key={l.local_id}>
                    <td>
                      <Link to={`/admin/financeiro/local/${l.local_id}`}><strong>{l.local_nome}</strong></Link>
                      <div className="fin-cinza">
                        {l.local_tipo === 'ponto_turistico' ? 'Ponto turístico' : 'Estabelecimento'}
                        {l.local_status !== 'publicado' ? ` · ${STATUS_LOCAL[l.local_status] || l.local_status}` : ''}
                      </div>
                      {l.eh_demonstracao ? <span className="etiqueta-demo">Demonstração</span> : null}
                    </td>
                    <td>
                      <Etiqueta situacao={l.situacao} />
                      {l.revisao_pendente ? <div className="fin-alerta-pequeno">Revisar vencimento</div> : null}
                    </td>
                    <td>{l.vence_em ? dataBR(l.vence_em) : <span className="fin-cinza">—</span>}</td>
                    <td>{l.assinatura_tipo === 'paga' ? reais(l.valor_centavos) : <span className="fin-cinza">—</span>}</td>
                    <td>{l.contato_nome || <span className="fin-cinza">—</span>}</td>
                    <td>
                      {l.local_status !== 'publicado' ? <span className="fin-cinza">Não aparece (editorial)</span>
                        : l.ficaria_oculto ? <span className="fin-texto-vermelho">Ficaria oculto</span>
                          : <span className="fin-texto-verde">Continua no site</span>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        </>
      )}
    </div>
  );
}
