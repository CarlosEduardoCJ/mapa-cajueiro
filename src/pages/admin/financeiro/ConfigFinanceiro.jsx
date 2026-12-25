// Configurações do Financeiro: parâmetros comerciais (só leitura), estado do interruptor,
// simulação de quem ficaria oculto e planos de preço.
// A ativação comercial inicial NÃO fica no painel nesta fase (é a última etapa do plano).
import { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useAuth } from '../../../lib/AuthContext.jsx';
import { supabase } from '../../../lib/supabase.js';
import { AVISOS_HABILITADO, ESTADOS_AVISO, PERIODOS, TIPOS_AVISO, centavosParaTexto, dataBR, dataHoraBR, hojeFortaleza, ler, paraCentavos, reais } from '../../../lib/financeiro.js';
import { mensagemAmigavel } from '../../../lib/erros.js';
import { Carregando, ConfirmacaoDigitada, Dialogo, ErroEnvio, Etiqueta, TabelaRolavel, confirmado, useEnvio } from './comum.jsx';

function DialogoInterruptor({ ligar, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [motivo, setMotivo] = useState('');
  const [conf, setConf] = useState('');
  const palavra = ligar ? 'RELIGAR' : 'DESLIGAR';

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar(ligar ? 'religar_cobranca' : 'desligar_cobranca', { p_motivo: motivo.trim() }, ligar ? 'religar a cobrança' : 'desligar a cobrança');
    if (r.ok) aoConcluir(ligar ? 'Cobrança religada. Locais suspensos voltam a ficar ocultos.' : 'Cobrança desligada. Todos os locais publicados voltaram ao site.');
  }

  return (
    <Dialogo titulo={ligar ? 'Religar a cobrança' : 'Desligar a cobrança (emergência)'} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <div className={`aviso ${ligar ? 'aviso-erro' : 'aviso-info'}`}>
          {ligar
            ? 'Ao religar, todo local publicado sem assinatura em dia, cortesia ou isenção sai do site na hora. Não dá cortesia nova. Confira a simulação antes.'
            : 'Ao desligar, todos os locais publicados voltam a aparecer, mesmo os vencidos. Nenhum dado é apagado.'}
        </div>
        <label className="campo">Motivo (obrigatório)<input value={motivo} onChange={(e) => setMotivo(e.target.value)} /></label>
        <ConfirmacaoDigitada palavra={palavra} valor={conf} aoMudar={setConf} />
        <ErroEnvio erro={envio.erro} />
        <div className="fin-botoes">
          <button type="submit" className={`btn ${ligar ? 'btn-perigo-cheio' : 'btn-azul'}`} disabled={envio.enviando || !motivo.trim() || !confirmado(conf, palavra)}>
            {envio.enviando ? 'Enviando…' : ligar ? 'Religar' : 'Desligar'}
          </button>
          <button type="button" className="btn btn-contorno" onClick={aoFechar} disabled={envio.enviando}>Cancelar</button>
        </div>
      </form>
    </Dialogo>
  );
}

function DialogoPlano({ plano, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [nome, setNome] = useState(plano?.nome || '');
  const [valor, setValor] = useState(centavosParaTexto(plano?.valor_centavos));
  const [meses, setMeses] = useState(plano?.meses || 1);
  const [ativo, setAtivo] = useState(plano ? plano.ativo : true);
  const centavos = paraCentavos(valor);

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('fin_salvar_plano', {
      p_chave: envio.chave, p_id: plano?.id || null, p_nome: nome.trim(), p_descricao: null,
      p_valor_centavos: centavos, p_meses: Number(meses), p_ativo: ativo, p_motivo: null,
    }, 'salvar o plano');
    if (r.ok) aoConcluir(plano ? 'Plano atualizado. Assinaturas já feitas mantêm o preço delas.' : 'Plano criado.');
  }

  return (
    <Dialogo titulo={plano ? 'Editar plano' : 'Novo plano'} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <p className="fin-nota" style={{ margin: 0 }}>Plano é só um preço pronto para facilitar. Cada estabelecimento pode ter preço personalizado.</p>
        <label className="campo">Nome<input value={nome} onChange={(e) => setNome(e.target.value)} required /></label>
        <div className="grade-2">
          <label className="campo">Valor (R$)<input inputMode="decimal" value={valor} onChange={(e) => setValor(e.target.value)} /></label>
          <label className="campo">Período
            <select value={meses} onChange={(e) => setMeses(e.target.value)}>
              {PERIODOS.map((p) => <option key={p.meses} value={p.meses}>{p.rotulo}</option>)}
            </select>
          </label>
        </div>
        <label className="caixa-marcar"><input type="checkbox" checked={ativo} onChange={(e) => setAtivo(e.target.checked)} />Disponível para novas assinaturas</label>
        <ErroEnvio erro={envio.erro} />
        <div className="fin-botoes">
          <button type="submit" className="btn btn-azul" disabled={envio.enviando || !nome.trim() || !centavos}>{envio.enviando ? 'Salvando…' : 'Salvar'}</button>
          <button type="button" className="btn btn-contorno" onClick={aoFechar} disabled={envio.enviando}>Cancelar</button>
        </div>
      </form>
    </Dialogo>
  );
}

// Avisos por WhatsApp: estado, simulação de uma data e últimos avisos (só leitura nesta fase)
function CartaoAvisos() {
  const [cfg, setCfg] = useState(null);
  const [data, setData] = useState(hojeFortaleza());
  const [simulacao, setSimulacao] = useState(null);
  const [ultimos, setUltimos] = useState(null);
  const [erro, setErro] = useState(null);
  useEffect(() => {
    supabase.from('notificacoes_config').select('*').maybeSingle().then(({ data: d, error }) => (error ? setErro(mensagemAmigavel(error, 'carregar os avisos')) : setCfg(d)));
    ler('fin_notificacoes', { p_dias: 30 }).then((r) => (r.ok ? setUltimos(r.dados) : setErro(r.erro)));
  }, []);
  useEffect(() => {
    setSimulacao(null);
    ler('fin_simular_notificacoes', { p_data: data }).then((r) => (r.ok ? setSimulacao(r.dados) : setErro(r.erro)));
  }, [data]);
  return (
    <section className="cartao fin-coluna">
      <div className="fin-linha-titulo">
        <h2>Avisos por WhatsApp</h2>
        <label className="fin-periodo">Simular o dia <input type="date" value={data} onChange={(e) => setData(e.target.value)} /></label>
      </div>
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
      {cfg ? (
        <p className="fin-nota" style={{ margin: 0 }}>
          Avisos {cfg.ativa ? <strong>ligados</strong> : <strong>desligados</strong>} · canal {cfg.canal === 'simulacao' ? 'simulação (nada é enviado)' : 'WhatsApp oficial'} ·
          lembrete {cfg.dias_lembrete_antes} dias antes · limite {cfg.limite_diario} por dia e {cfg.limite_mensal} por mês.
          Só recebe quem autorizou (veja Responsáveis).
        </p>
      ) : <Carregando />}
      {!simulacao ? <Carregando /> : simulacao.length === 0 ? <div className="aviso aviso-ok">Nenhum aviso em {dataBR(data)}.</div> : (
        <TabelaRolavel>
          <table className="fin-tabela">
            <thead><tr><th>Estabelecimento</th><th>Aviso</th><th>Para</th><th>Texto</th></tr></thead>
            <tbody>
              {simulacao.map((a, i) => (
                <tr key={`${a.local_nome}-${a.tipo}-${i}`}>
                  <td><strong>{a.local_nome}</strong></td><td>{TIPOS_AVISO[a.tipo]}</td><td>final {a.destino_final}</td><td>{a.texto}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </TabelaRolavel>
      )}
      {ultimos?.length ? (
        <>
          <h3 style={{ margin: 0 }}>Últimos 30 dias</h3>
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Quando</th><th>Estabelecimento</th><th>Aviso</th><th>Situação</th></tr></thead>
              <tbody>
                {ultimos.map((n) => (
                  <tr key={n.id}>
                    <td>{dataHoraBR(n.criada_em)}</td><td>{n.local_nome}</td><td>{TIPOS_AVISO[n.tipo]}</td>
                    <td>{ESTADOS_AVISO[n.estado]}{n.motivo ? <div className="fin-cinza">{n.motivo}</div> : null}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        </>
      ) : null}
    </section>
  );
}

export default function ConfigFinanceiro() {
  const { perfil } = useAuth();
  const admin = perfil?.papel === 'admin';
  const [config, setConfig] = useState(null);
  const [planos, setPlanos] = useState(null);
  const [dataSim, setDataSim] = useState(hojeFortaleza());
  const [simulacao, setSimulacao] = useState(null);
  const [previa, setPrevia] = useState(null);
  const [erro, setErro] = useState(null);
  const [aviso, setAviso] = useState(null);
  const [dialogo, setDialogo] = useState(null);

  const carregar = useCallback(async () => {
    const { data, error } = await supabase.from('cobranca_config').select('*').maybeSingle();
    if (error) return setErro(mensagemAmigavel(error, 'carregar as configurações'));
    setConfig(data);
    const { data: pls } = await supabase.from('planos').select('*').order('nome');
    setPlanos(pls || []);
  }, []);
  useEffect(() => { carregar(); }, [carregar]);

  useEffect(() => {
    if (!dataSim) return;
    setSimulacao(null);
    ler('fin_situacao_locais', { p_data: dataSim }).then((r) => (r.ok ? setSimulacao(r.dados) : setErro(r.erro)));
  }, [dataSim, aviso]);

  // Prévia da ativação comercial (só antes dela): quem ganha cortesia e quem sumiria
  useEffect(() => {
    if (!config || config.ativacao_comercial_em) return;
    ler('fin_previa_ativacao', {}).then((r) => (r.ok ? setPrevia(r.dados) : setErro(r.erro)));
  }, [config, aviso]);
  const sumiriam = (previa || []).filter((l) => l.na_ativacao === 'sumiria');
  const ganhamCortesia = (previa || []).filter((l) => l.na_ativacao === 'ganha_cortesia').length;

  function concluir(t) { setDialogo(null); setAviso(t); carregar(); }
  const ocultos = (simulacao || []).filter((l) => l.ficaria_oculto);

  return (
    <div className="fin-coluna">
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
      {aviso ? <div className="aviso aviso-ok" role="status">{aviso}</div> : null}

      <section className="cartao fin-coluna">
        <h2>Interruptor da cobrança</h2>
        {!config ? <Carregando /> : (
          <>
            <div className={`fin-interruptor ${config.ativa ? 'ligado' : 'desligado'}`}>
              <strong>{config.ativa ? 'LIGADA' : 'DESLIGADA'}</strong>
              <span>
                {config.ativa
                  ? 'Locais publicados sem assinatura em dia, cortesia ou isenção estão ocultos no site.'
                  : 'Nenhum local é ocultado por causa da cobrança. O site está exatamente como antes das assinaturas.'}
              </span>
            </div>
            <p className="fin-nota" style={{ margin: 0 }}>
              Ativação comercial: {config.ativacao_comercial_em ? `feita em ${dataHoraBR(config.ativacao_comercial_em)}` : 'ainda não feita. Ela é a última etapa do plano e não fica disponível no painel nesta fase.'}
            </p>
            {admin && config.ativa ? <div><button className="btn btn-azul" onClick={() => { setAviso(null); setDialogo({ tipo: 'interruptor', ligar: false }); }}>Desligar (emergência)</button></div> : null}
            {admin && !config.ativa && config.ativacao_comercial_em ? <div><button className="btn btn-perigo" onClick={() => { setAviso(null); setDialogo({ tipo: 'interruptor', ligar: true }); }}>Religar a cobrança</button></div> : null}
            {!admin ? <p className="fin-nota" style={{ margin: 0 }}>Só administradores ligam ou desligam a cobrança.</p> : null}
          </>
        )}
      </section>

      <section className="cartao fin-coluna">
        <h2>Parâmetros comerciais</h2>
        {!config ? <Carregando /> : (
          <dl className="fin-dados">
            <div><dt>Tolerância depois do vencimento</dt><dd>{config.tolerancia_dias} dias corridos</dd></div>
            <div><dt>Fuso das datas</dt><dd>{config.fuso === 'America/Fortaleza' ? 'Horário de Fortaleza (Piauí)' : config.fuso}</dd></div>
            <div><dt>Cortesia de transição</dt><dd>{config.cortesia_transicao_dias} dias, dados uma única vez na ativação comercial</dd></div>
          </dl>
        )}
        <p className="fin-nota" style={{ margin: 0 }}>Estes valores foram aprovados pelo responsável e mudam só por migração no banco, com nova aprovação.</p>
      </section>

      <section className="cartao fin-coluna">
        <div className="fin-linha-titulo">
          <h2>Simulação: quem ficaria oculto</h2>
          <label className="fin-periodo">Na data <input type="date" value={dataSim} onChange={(e) => setDataSim(e.target.value)} /></label>
        </div>
        <p className="fin-nota" style={{ margin: 0 }}>Mostra o que aconteceria <strong>se a cobrança estivesse ligada</strong> nessa data, com a mesma regra que o site usa. Não muda nada.</p>
        {!simulacao ? <Carregando /> : ocultos.length === 0 ? (
          <div className="aviso aviso-ok">Nenhum local publicado ficaria oculto em {dataBR(dataSim)}.</div>
        ) : (
          <>
            <div className="aviso aviso-erro"><strong>{ocultos.length}</strong> {ocultos.length === 1 ? 'local publicado ficaria oculto' : 'locais publicados ficariam ocultos'} em {dataBR(dataSim)}.</div>
            <TabelaRolavel>
              <table className="fin-tabela">
                <thead><tr><th>Estabelecimento</th><th>Situação nessa data</th><th>Vencimento</th></tr></thead>
                <tbody>
                  {ocultos.map((l) => (
                    <tr key={l.local_id}>
                      <td><Link to={`/admin/financeiro/local/${l.local_id}`}><strong>{l.local_nome}</strong></Link></td>
                      <td><Etiqueta situacao={l.situacao} /></td>
                      <td>{l.vence_em ? dataBR(l.vence_em) : '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </TabelaRolavel>
          </>
        )}
      </section>

      {config && !config.ativacao_comercial_em ? (
        <section className="cartao fin-coluna">
          <h2>Prévia da ativação comercial</h2>
          <p className="fin-nota" style={{ margin: 0 }}>
            O que aconteceria se a ativação comercial fosse feita <strong>hoje</strong>. A ativação não esconde ninguém por acidente:
            se algum local sumiria, ela só acontece com o número confirmado.
          </p>
          {!previa ? <Carregando /> : sumiriam.length === 0 ? (
            <div className="aviso aviso-ok">Ninguém sumiria hoje. {ganhamCortesia} {ganhamCortesia === 1 ? 'local ganharia' : 'locais ganhariam'} a cortesia de transição.</div>
          ) : (
            <>
              <div className="aviso aviso-erro">
                <strong>{sumiriam.length}</strong> {sumiriam.length === 1 ? 'local sumiria do site' : 'locais sumiriam do site'} na ativação.
                Regularize antes: registre o pagamento, cancele a assinatura paga (aí ele ganha a cortesia de transição) ou isente.
              </div>
              <TabelaRolavel>
                <table className="fin-tabela">
                  <thead><tr><th>Estabelecimento</th><th>Por quê</th><th>Vencimento</th></tr></thead>
                  <tbody>
                    {sumiriam.map((l) => (
                      <tr key={l.local_id}>
                        <td><Link to={`/admin/financeiro/local/${l.local_id}`}><strong>{l.local_nome}</strong></Link></td>
                        <td>{l.motivo}</td>
                        <td>{l.vence_em ? dataBR(l.vence_em) : '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TabelaRolavel>
            </>
          )}
        </section>
      ) : null}

      <section className="cartao fin-coluna">
        <div className="fin-linha-titulo">
          <h2>Planos</h2>
          <button className="btn btn-contorno admin-btn-pequeno" onClick={() => { setAviso(null); setDialogo({ tipo: 'plano', plano: null }); }}>Novo plano</button>
        </div>
        {!planos ? <Carregando /> : planos.length === 0 ? <p className="fin-nota" style={{ margin: 0 }}>Nenhum plano. Assinaturas podem usar preço personalizado.</p> : (
          <TabelaRolavel>
            <table className="fin-tabela">
              <thead><tr><th>Plano</th><th>Valor</th><th>Período</th><th>Situação</th><th /></tr></thead>
              <tbody>
                {planos.map((p) => (
                  <tr key={p.id}>
                    <td><strong>{p.nome}</strong></td>
                    <td>{reais(p.valor_centavos)}</td>
                    <td>{PERIODOS.find((x) => x.meses === p.meses)?.rotulo}</td>
                    <td>{p.ativo ? 'Disponível' : 'Fora de uso'}</td>
                    <td><button className="btn btn-contorno admin-btn-pequeno" onClick={() => { setAviso(null); setDialogo({ tipo: 'plano', plano: p }); }}>Editar</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TabelaRolavel>
        )}
      </section>

      {AVISOS_HABILITADO ? <CartaoAvisos /> : null}

      {dialogo?.tipo === 'interruptor' ? <DialogoInterruptor ligar={dialogo.ligar} aoFechar={() => setDialogo(null)} aoConcluir={concluir} /> : null}
      {dialogo?.tipo === 'plano' ? <DialogoPlano plano={dialogo.plano} aoFechar={() => setDialogo(null)} aoConcluir={concluir} /> : null}
    </div>
  );
}
