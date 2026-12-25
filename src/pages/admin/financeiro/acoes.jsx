// Janelas das operações financeiras. Cada uma chama UMA função autorizada do banco.
// O banco confere permissão, valores e regras; a tela só ajuda a preencher e mostra a resposta.
// Regras de envio (ver useEnvio): chave única por janela aberta, botão travado enquanto envia,
// "pronto" só depois da confirmação do banco.
import { useRef, useState } from 'react';
import {
  FORMAS, PERIODOS, centavosParaTexto, dataBR, diaParaMomento, hojeFortaleza, paraCentavos, reais,
} from '../../../lib/financeiro.js';
import { ConfirmacaoDigitada, Dialogo, ErroEnvio, confirmado, useEnvio } from './comum.jsx';

function Botoes({ enviando, rotulo, rotuloEnviando = 'Enviando…', desabilitado, aoCancelar, perigo = false }) {
  return (
    <div className="fin-botoes">
      <button type="submit" className={`btn ${perigo ? 'btn-perigo-cheio' : 'btn-azul'}`} disabled={enviando || desabilitado}>
        {enviando ? rotuloEnviando : rotulo}
      </button>
      <button type="button" className="btn btn-contorno" onClick={aoCancelar} disabled={enviando}>Cancelar</button>
    </div>
  );
}

function CampoValor({ valor, aoMudar, rotulo = 'Valor (R$)' }) {
  return (
    <label className="campo">
      {rotulo}
      <input inputMode="decimal" value={valor} onChange={(e) => aoMudar(e.target.value)} placeholder="0,00" />
    </label>
  );
}

// ---------------------------------------------------------------------
// Nova assinatura paga
// ---------------------------------------------------------------------
export function DialogoNovaAssinatura({ local, planos, contatos, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const ativos = (planos || []).filter((p) => p.ativo);
  const [planoId, setPlanoId] = useState('');
  const [valor, setValor] = useState('');
  const [meses, setMeses] = useState(1);
  const [limite, setLimite] = useState(hojeFortaleza());
  const [contatoId, setContatoId] = useState('');

  function escolherPlano(id) {
    setPlanoId(id);
    const p = ativos.find((x) => x.id === id);
    if (p) { setValor(centavosParaTexto(p.valor_centavos)); setMeses(p.meses); }
  }

  async function enviar(e) {
    e.preventDefault();
    const centavos = paraCentavos(valor);
    const r = await envio.enviar('fin_criar_assinatura', {
      p_chave: envio.chave, p_local_id: local.local_id, p_plano_id: planoId || null,
      p_valor_centavos: centavos, p_meses: Number(meses), p_primeiro_vencimento: limite,
      p_contato_id: contatoId || null, p_motivo: null,
    }, 'criar a assinatura');
    if (r.ok) aoConcluir('Assinatura criada. Ela só deixa o local coberto depois do primeiro pagamento confirmado.');
  }

  const centavos = paraCentavos(valor);
  return (
    <Dialogo titulo={`Nova assinatura · ${local.local_nome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        {local.situacao === 'cortesia' ? (
          <div className="aviso aviso-info">A cortesia atual é encerrada, mas os dias dela continuam valendo. O período pago começa quando a cortesia acabar.</div>
        ) : null}
        {ativos.length ? (
          <label className="campo">
            Plano (opcional)
            <select value={planoId} onChange={(e) => escolherPlano(e.target.value)}>
              <option value="">Preço personalizado</option>
              {ativos.map((p) => <option key={p.id} value={p.id}>{p.nome} · {reais(p.valor_centavos)}</option>)}
            </select>
          </label>
        ) : null}
        <div className="grade-2">
          <CampoValor valor={valor} aoMudar={setValor} />
          <label className="campo">
            Período
            <select value={meses} onChange={(e) => setMeses(e.target.value)}>
              {PERIODOS.map((p) => <option key={p.meses} value={p.meses}>{p.rotulo}</option>)}
            </select>
          </label>
        </div>
        <label className="campo">
          Data-limite para o 1º pagamento
          <input type="date" value={limite} min={hojeFortaleza()} onChange={(e) => setLimite(e.target.value)} />
          <span className="fin-ajuda">Não dá dias grátis: o período conta a partir do dia em que o pagamento for confirmado.</span>
        </label>
        <label className="campo">
          Responsável financeiro (opcional)
          <select value={contatoId} onChange={(e) => setContatoId(e.target.value)}>
            <option value="">Nenhum por enquanto</option>
            {(contatos || []).map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
          </select>
        </label>
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Criar assinatura" desabilitado={!centavos} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Registrar pagamento confirmado (manual)
// ---------------------------------------------------------------------
export function DialogoPagamento({ assinatura, localNome, cobrancas, cobrancaInicial, aoFechar, aoConcluir }) {
  const envio = useEnvio(); // a chave desta janela é a chave de idempotência do pagamento
  const abertas = (cobrancas || []).filter((c) => c.situacao === 'pendente' || c.situacao === 'vencida');
  const [cobrancaId, setCobrancaId] = useState(cobrancaInicial || '');
  const cobranca = abertas.find((c) => c.cobranca_id === cobrancaId);
  const [valor, setValor] = useState(centavosParaTexto(cobranca ? cobranca.valor_centavos : assinatura.valor_centavos));
  const [dia, setDia] = useState(hojeFortaleza());
  const [forma, setForma] = useState('pix');
  const [motivo, setMotivo] = useState('');
  const [revisando, setRevisando] = useState(false);
  const [entrou, setEntrou] = useState(false);
  // O momento do pagamento é fixado na 1ª tentativa e reaproveitado se a pessoa tentar de novo
  // (a mesma chave precisa chegar com os mesmos dados, senão o banco recusa).
  const momento = useRef(null);

  function escolherCobranca(id) {
    setCobrancaId(id);
    const c = abertas.find((x) => x.cobranca_id === id);
    setValor(centavosParaTexto(c ? c.valor_centavos : assinatura.valor_centavos));
  }

  const centavos = paraCentavos(valor);
  const esperado = cobranca ? cobranca.valor_centavos : assinatura.valor_centavos;
  const diferente = centavos !== null && centavos !== esperado;

  function momentoDo(d) {
    if (!momento.current || momento.current.dia !== d) momento.current = { dia: d, valor: diaParaMomento(d) };
    return momento.current.valor;
  }

  async function enviar(e) {
    e.preventDefault();
    if (!revisando) { setRevisando(true); return; }
    const r = await envio.enviar('registrar_pagamento', {
      p_assinatura_id: assinatura.id, p_valor_centavos: centavos, p_pago_em: momentoDo(dia),
      p_forma: forma, p_chave_idempotencia: envio.chave, p_cobranca_id: cobrancaId || null,
      p_motivo: motivo.trim() || null,
    }, 'registrar o pagamento');
    if (r.ok) aoConcluir('Pagamento registrado. O vencimento foi atualizado pelo banco.');
  }

  return (
    <Dialogo titulo={`Registrar pagamento · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        {!revisando ? (
          <>
            <div className="aviso aviso-info">Registre só dinheiro que <strong>já entrou</strong> na conta. Uma cobrança gerada não é pagamento.</div>
            {abertas.length ? (
              <label className="campo">
                É o pagamento de uma cobrança?
                <select value={cobrancaId} onChange={(e) => escolherCobranca(e.target.value)}>
                  <option value="">Não (pagamento avulso)</option>
                  {abertas.map((c) => <option key={c.cobranca_id} value={c.cobranca_id}>Vence {dataBR(c.vencimento)} · {reais(c.valor_centavos)}{c.situacao === 'vencida' ? ' · vencida' : ''}</option>)}
                </select>
              </label>
            ) : null}
            <div className="grade-2">
              <CampoValor valor={valor} aoMudar={setValor} rotulo="Valor recebido (R$)" />
              <label className="campo">
                Dia do pagamento
                <input type="date" value={dia} max={hojeFortaleza()} onChange={(e) => setDia(e.target.value)} />
              </label>
            </div>
            <label className="campo">
              Forma
              <select value={forma} onChange={(e) => setForma(e.target.value)}>
                {FORMAS.map((f) => <option key={f.valor} value={f.valor}>{f.rotulo}</option>)}
              </select>
            </label>
            <label className="campo">
              Motivo {diferente ? '(obrigatório: valor diferente do esperado)' : '(opcional)'}
              <input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder={diferente ? `Esperado: ${reais(esperado)}` : ''} />
            </label>
          </>
        ) : (
          <div className="fin-revisao">
            <p><strong>Confira antes de registrar:</strong></p>
            <ul>
              <li>Estabelecimento: <strong>{localNome}</strong></li>
              <li>Valor: <strong>{reais(centavos)}</strong>{diferente ? ` (esperado ${reais(esperado)})` : ''}</li>
              <li>Pago em <strong>{dataBR(dia)}</strong> por <strong>{FORMAS.find((f) => f.valor === forma)?.rotulo}</strong></li>
              <li>{cobranca ? `Paga a cobrança que vence em ${dataBR(cobranca.vencimento)}` : 'Pagamento avulso (sem cobrança)'}</li>
            </ul>
            <label className="caixa-marcar">
              <input type="checkbox" checked={entrou} onChange={(e) => setEntrou(e.target.checked)} />
              Confirmo que este dinheiro já está na conta
            </label>
          </div>
        )}
        <ErroEnvio erro={envio.erro} />
        <div className="fin-botoes">
          <button type="submit" className="btn btn-azul" disabled={envio.enviando || !centavos || (diferente && !motivo.trim()) || (revisando && !entrou)}>
            {envio.enviando ? 'Registrando…' : revisando ? 'Registrar pagamento' : 'Revisar'}
          </button>
          {revisando ? <button type="button" className="btn btn-contorno" onClick={() => setRevisando(false)} disabled={envio.enviando}>Voltar</button> : null}
          <button type="button" className="btn btn-contorno" onClick={aoFechar} disabled={envio.enviando}>Cancelar</button>
        </div>
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Gerar cobrança interna (não renova nada)
// ---------------------------------------------------------------------
export function DialogoCobranca({ assinatura, localNome, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [vencimento, setVencimento] = useState(assinatura.vence_em >= hojeFortaleza() ? assinatura.vence_em : hojeFortaleza());
  const [valor, setValor] = useState(centavosParaTexto(assinatura.valor_centavos));
  const centavos = paraCentavos(valor);

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('fin_criar_cobranca', {
      p_chave: envio.chave, p_assinatura_id: assinatura.id, p_vencimento: vencimento, p_valor_centavos: centavos,
    }, 'gerar a cobrança');
    if (r.ok) aoConcluir('Cobrança gerada. Ela fica pendente até um pagamento ser registrado.');
  }

  return (
    <Dialogo titulo={`Gerar cobrança · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <p className="fin-nota" style={{ margin: 0 }}>Cobrança é um pedido de pagamento interno: não renova a assinatura. Nada é enviado ao comerciante por aqui.</p>
        <div className="grade-2">
          <CampoValor valor={valor} aoMudar={setValor} />
          <label className="campo">
            Vencimento
            <input type="date" value={vencimento} onChange={(e) => setVencimento(e.target.value)} />
          </label>
        </div>
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Gerar cobrança" desabilitado={!centavos || !vencimento} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Cortesia (dias grátis, com motivo)
// ---------------------------------------------------------------------
export function DialogoCortesia({ local, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [dias, setDias] = useState(30);
  const [motivo, setMotivo] = useState('');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('fin_conceder_cortesia', {
      p_chave: envio.chave, p_local_id: local.local_id, p_dias: Number(dias), p_motivo: motivo.trim(),
    }, 'conceder a cortesia');
    if (r.ok) aoConcluir(`Cortesia de ${dias} dias registrada.`);
  }

  return (
    <Dialogo titulo={`Conceder cortesia · ${local.local_nome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <p className="fin-nota" style={{ margin: 0 }}>Gratuidade sempre entra como cortesia. Se já houver uma cortesia, os dias são somados ao fim dela.</p>
        <label className="campo">
          Quantos dias
          <input type="number" min="1" max="365" value={dias} onChange={(e) => setDias(e.target.value)} />
        </label>
        <label className="campo">
          Motivo (obrigatório)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Ex.: parceria no evento de janeiro" />
        </label>
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Conceder cortesia" desabilitado={!motivo.trim() || !(Number(dias) >= 1)} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Alterar vencimento (crítica: confirmação digitada)
// ---------------------------------------------------------------------
export function DialogoVencimento({ assinatura, localNome, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [data, setData] = useState(assinatura.vence_em);
  const [motivo, setMotivo] = useState('');
  const [conf, setConf] = useState('');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('alterar_vencimento', {
      p_assinatura_id: assinatura.id, p_novo_vencimento: data, p_motivo: motivo.trim(),
    }, 'alterar o vencimento');
    if (r.ok) aoConcluir(`Vencimento alterado para ${dataBR(data)}.`);
  }

  return (
    <Dialogo titulo={`Alterar vencimento · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <div className="aviso aviso-info">Ajuste manual. O vencimento atual é <strong>{dataBR(assinatura.vence_em)}</strong>. Fica registrado na auditoria, com o seu nome e o motivo.</div>
        <label className="campo">
          Novo vencimento
          <input type="date" value={data} min={assinatura.inicio} onChange={(e) => setData(e.target.value)} />
        </label>
        <label className="campo">
          Motivo (obrigatório)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        <ConfirmacaoDigitada valor={conf} aoMudar={setConf} />
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Alterar vencimento" desabilitado={!motivo.trim() || !data || !confirmado(conf)} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Alterar preço (daqui para a frente)
// ---------------------------------------------------------------------
export function DialogoPreco({ assinatura, localNome, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [valor, setValor] = useState(centavosParaTexto(assinatura.valor_centavos));
  const [motivo, setMotivo] = useState('');
  const centavos = paraCentavos(valor);

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('alterar_valor_assinatura', {
      p_assinatura_id: assinatura.id, p_novo_valor_centavos: centavos, p_motivo: motivo.trim(),
    }, 'alterar o preço');
    if (r.ok) aoConcluir(`Preço alterado para ${reais(centavos)}. Cobranças e pagamentos antigos não mudam.`);
  }

  return (
    <Dialogo titulo={`Alterar preço · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <p className="fin-nota" style={{ margin: 0 }}>Preço atual: {reais(assinatura.valor_centavos)}. O novo preço vale para as próximas cobranças.</p>
        <CampoValor valor={valor} aoMudar={setValor} rotulo="Novo preço (R$)" />
        <label className="campo">
          Motivo (obrigatório)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Alterar preço" desabilitado={!centavos || !motivo.trim()} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Cancelar assinatura (crítica)
// ---------------------------------------------------------------------
export function DialogoCancelar({ assinatura, localNome, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [motivo, setMotivo] = useState('');
  const [conf, setConf] = useState('');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('cancelar_assinatura', { p_assinatura_id: assinatura.id, p_motivo: motivo.trim() }, 'cancelar a assinatura');
    if (r.ok) aoConcluir('Assinatura cancelada. O local continua coberto até o fim do período já pago.');
  }

  return (
    <Dialogo titulo={`Cancelar assinatura · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <div className="aviso aviso-erro">
          Não dá para desfazer. O período pago continua valendo até <strong>{dataBR(assinatura.vence_em)}</strong>, sem os 3 dias de tolerância depois.
          Cobranças pendentes viram "cancelada". Os dados do local não são apagados.
        </div>
        <label className="campo">
          Motivo (obrigatório)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        <ConfirmacaoDigitada valor={conf} aoMudar={setConf} />
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Cancelar assinatura" perigo desabilitado={!motivo.trim() || !confirmado(conf)} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Estornar pagamento (crítica)
// ---------------------------------------------------------------------
export function DialogoEstorno({ pagamento, localNome, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [motivo, setMotivo] = useState('');
  const [conf, setConf] = useState('');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('estornar_pagamento', { p_pagamento_id: pagamento.id, p_motivo: motivo.trim() }, 'registrar o estorno');
    if (r.ok) aoConcluir('Estorno registrado. O banco ajustou o vencimento ou marcou a assinatura para revisão.');
  }

  return (
    <Dialogo titulo={`Estornar pagamento · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <div className="aviso aviso-erro">
          Estorno do pagamento de <strong>{reais(pagamento.valor_centavos)}</strong> feito em <strong>{dataBR(pagamento.pago_em)}</strong>.
          Se foi o pagamento que definiu o vencimento atual, o vencimento volta ao do último pagamento válido.
          Se houve outro pagamento depois, a assinatura fica marcada para alguém conferir.
        </div>
        <label className="campo">
          Justificativa (obrigatória)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Ex.: Pix devolvido pelo banco" />
        </label>
        <ConfirmacaoDigitada valor={conf} aoMudar={setConf} />
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Registrar estorno" perigo desabilitado={!motivo.trim() || !confirmado(conf)} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Isenção (crítica)
// ---------------------------------------------------------------------
export function DialogoIsencao({ local, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const isentar = !local.isento;
  const [motivo, setMotivo] = useState('');
  const [conf, setConf] = useState('');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('definir_isencao', { p_local_id: local.local_id, p_isento: isentar, p_motivo: motivo.trim() }, isentar ? 'isentar o local' : 'tirar a isenção');
    if (r.ok) aoConcluir(isentar ? 'Local isento: ele não precisa de assinatura para aparecer.' : 'Isenção retirada: o local passa a seguir a regra da assinatura.');
  }

  return (
    <Dialogo titulo={`${isentar ? 'Isentar' : 'Tirar a isenção de'} · ${local.local_nome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <div className={`aviso ${isentar ? 'aviso-info' : 'aviso-erro'}`}>
          {isentar
            ? 'Isenção é só para pontos turísticos não comerciais e serviços públicos. O local fica no site sem assinatura.'
            : 'Sem a isenção, o local precisa de assinatura ou cortesia. Com a cobrança ligada, ele pode sair do site na hora.'}
        </div>
        <label className="campo">
          Motivo (obrigatório)
          <input value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        <ConfirmacaoDigitada valor={conf} aoMudar={setConf} />
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo={isentar ? 'Isentar' : 'Tirar a isenção'} perigo={!isentar} desabilitado={!motivo.trim() || !confirmado(conf)} aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}

// ---------------------------------------------------------------------
// Vincular responsável financeiro
// ---------------------------------------------------------------------
export function DialogoResponsavel({ assinatura, localNome, contatos, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [contatoId, setContatoId] = useState(assinatura.contato_id || '');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('fin_vincular_contato', { p_assinatura_id: assinatura.id, p_contato_id: contatoId || null, p_motivo: null }, 'vincular o responsável');
    if (r.ok) aoConcluir(contatoId ? 'Responsável vinculado.' : 'Responsável desvinculado.');
  }

  return (
    <Dialogo titulo={`Responsável financeiro · ${localNome}`} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <label className="campo">
          Quem paga por este estabelecimento
          <select value={contatoId} onChange={(e) => setContatoId(e.target.value)}>
            <option value="">Nenhum</option>
            {(contatos || []).map((c) => <option key={c.id} value={c.id}>{c.nome}</option>)}
          </select>
          <span className="fin-ajuda">Um responsável pode ter vários estabelecimentos. Cadastre pessoas novas em Financeiro → Responsáveis.</span>
        </label>
        <ErroEnvio erro={envio.erro} />
        <Botoes enviando={envio.enviando} rotulo="Salvar" aoCancelar={aoFechar} />
      </form>
    </Dialogo>
  );
}
