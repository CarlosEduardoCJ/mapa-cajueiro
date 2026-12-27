// Peças repetidas das telas do Financeiro: etiqueta de situação, janela de diálogo,
// confirmação de operação crítica e o "envio protegido" (contra clique duplo).
import { useEffect, useRef, useState } from 'react';
import { SITUACOES, SITUACOES_COBRANCA, chamar, chaveNova } from '../../../lib/financeiro.js';

export function Etiqueta({ situacao, tipo = 'local' }) {
  const s = (tipo === 'cobranca' ? SITUACOES_COBRANCA : SITUACOES)[situacao];
  if (!s) return <span className="fin-etiqueta">{situacao || '—'}</span>;
  return (
    <span className="fin-etiqueta" style={{ color: s.cor, background: s.fundo }} title={s.explica || ''}>
      {s.rotulo}
    </span>
  );
}

// Janela por cima da tela. Fecha com Esc ou no X (não fecha enquanto envia).
export function Dialogo({ titulo, children, aoFechar, bloqueado = false, largura = 560 }) {
  const ref = useRef(null);
  useEffect(() => {
    function tecla(e) {
      if (e.key === 'Escape' && !bloqueado) aoFechar();
    }
    document.addEventListener('keydown', tecla);
    ref.current?.querySelector('input, select, textarea, button')?.focus();
    return () => document.removeEventListener('keydown', tecla);
  }, [aoFechar, bloqueado]);
  return (
    <div className="modal-fundo" role="dialog" aria-modal="true" aria-label={titulo}>
      <button className="modal-fundo-botao" aria-label="Fechar" onClick={() => !bloqueado && aoFechar()} />
      <div className="modal fin-dialogo" style={{ maxWidth: largura }} ref={ref}>
        <h2 style={{ margin: 0, fontSize: 20, paddingRight: 48 }}>{titulo}</h2>
        <button className="modal-fechar" onClick={aoFechar} disabled={bloqueado} aria-label="Fechar">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18" /></svg>
        </button>
        {children}
      </div>
    </div>
  );
}

// Envio protegido de UMA operação:
//  - a chave nasce quando o formulário abre e é reaproveitada se a pessoa tentar de novo;
//  - o botão fica desligado enquanto o pedido está a caminho (clique duplo não sai);
//  - só diz "pronto" quando o banco confirma.
export function useEnvio() {
  const [chave] = useState(chaveNova);
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState(null);
  const emAndamento = useRef(false);

  async function enviar(funcao, parametros, acao) {
    if (emAndamento.current) return { ok: false, ignorado: true };
    emAndamento.current = true;
    setEnviando(true);
    setErro(null);
    const r = await chamar(funcao, parametros, acao);
    emAndamento.current = false;
    setEnviando(false);
    if (!r.ok) setErro(r);
    return r;
  }
  return { chave, enviando, erro, enviar, limparErro: () => setErro(null) };
}

// Caixa de erro: diferencia "deu erro" de "não sabemos se gravou"
export function ErroEnvio({ erro }) {
  if (!erro) return null;
  return (
    <div className={`aviso ${erro.incerto ? 'aviso-info' : 'aviso-erro'}`} role="alert">
      {erro.incerto ? <strong>Não confirmado. </strong> : <strong>Não foi feito. </strong>}
      {erro.erro}
    </div>
  );
}

// Confirmação explícita: a pessoa precisa digitar a palavra pedida
export function ConfirmacaoDigitada({ palavra = 'CONFIRMAR', valor, aoMudar }) {
  return (
    <label className="campo">
      Para confirmar, digite {palavra}
      <input value={valor} onChange={(e) => aoMudar(e.target.value)} autoComplete="off" spellCheck={false} placeholder={palavra} />
    </label>
  );
}

export function confirmado(valor, palavra = 'CONFIRMAR') {
  return String(valor || '').trim().toUpperCase() === palavra;
}

// Tabela do Financeiro. No computador é uma tabela normal; no celular (até 600 px)
// cada linha vira um cartão, com o nome da coluna ao lado de cada valor (CSS em
// global.css, .fin-tabela). Os nomes vêm do cabeçalho e são copiados para cada
// célula em data-rotulo depois de cada desenho da tela.
export function TabelaRolavel({ children }) {
  const caixa = useRef(null);
  useEffect(() => {
    if (!caixa.current) return;
    for (const tabela of caixa.current.querySelectorAll('table')) {
      const rotulos = [...tabela.querySelectorAll('thead th')].map((th) => th.textContent.trim());
      for (const linha of tabela.querySelectorAll('tbody tr')) {
        [...linha.children].forEach((celula, i) => { celula.dataset.rotulo = rotulos[i] || ''; });
      }
    }
  });
  return <div className="fin-tabela-rolavel" ref={caixa}>{children}</div>;
}

export function Carregando() {
  return <p style={{ color: '#4A6380', margin: 0 }}>Carregando…</p>;
}
