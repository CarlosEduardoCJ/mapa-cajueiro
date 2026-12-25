// Responsáveis financeiros (quem paga). Um responsável pode ter vários estabelecimentos.
// Dados pessoais: só a equipe financeira vê; a auditoria guarda tudo mascarado.
import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../../../lib/supabase.js';
import { ler } from '../../../lib/financeiro.js';
import { mensagemAmigavel } from '../../../lib/erros.js';
import { Carregando, Dialogo, ErroEnvio, TabelaRolavel, useEnvio } from './comum.jsx';

function soDigitos(t) { return String(t || '').replace(/\D/g, ''); }

function DialogoContato({ contato, aoFechar, aoConcluir }) {
  const envio = useEnvio();
  const [nome, setNome] = useState(contato?.nome || '');
  const [documento, setDocumento] = useState(contato?.documento || '');
  const [email, setEmail] = useState(contato?.email || '');
  const [whatsapp, setWhatsapp] = useState(contato?.whatsapp || '');

  async function enviar(e) {
    e.preventDefault();
    const r = await envio.enviar('fin_salvar_contato', {
      p_chave: envio.chave, p_id: contato?.id || null, p_nome: nome.trim(),
      p_documento: soDigitos(documento) || null, p_email: email.trim() || null, p_whatsapp: soDigitos(whatsapp) || null, p_motivo: null,
    }, 'salvar o responsável');
    if (r.ok) aoConcluir(contato ? 'Responsável atualizado.' : 'Responsável cadastrado.');
  }

  return (
    <Dialogo titulo={contato ? 'Editar responsável' : 'Novo responsável financeiro'} aoFechar={aoFechar} bloqueado={envio.enviando}>
      <form onSubmit={enviar} className="fin-coluna">
        <p className="fin-nota" style={{ margin: 0 }}>Use só dados autorizados pelo próprio responsável (LGPD). CPF/CNPJ e contatos são opcionais nesta fase.</p>
        <label className="campo">Nome<input value={nome} onChange={(e) => setNome(e.target.value)} required /></label>
        <div className="grade-2">
          <label className="campo">CPF ou CNPJ (só números)<input inputMode="numeric" value={documento} onChange={(e) => setDocumento(e.target.value)} /></label>
          <label className="campo">WhatsApp (com DDD)<input inputMode="tel" value={whatsapp} onChange={(e) => setWhatsapp(e.target.value)} placeholder="86999999999" /></label>
        </div>
        <label className="campo">E-mail<input type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></label>
        <ErroEnvio erro={envio.erro} />
        <div className="fin-botoes">
          <button type="submit" className="btn btn-azul" disabled={envio.enviando || !nome.trim()}>{envio.enviando ? 'Salvando…' : 'Salvar'}</button>
          <button type="button" className="btn btn-contorno" onClick={aoFechar} disabled={envio.enviando}>Cancelar</button>
        </div>
      </form>
    </Dialogo>
  );
}

export default function Responsaveis() {
  const [contatos, setContatos] = useState(null);
  const [locais, setLocais] = useState([]);
  const [erro, setErro] = useState(null);
  const [aviso, setAviso] = useState(null);
  const [editando, setEditando] = useState(undefined); // undefined = fechado, null = novo

  const carregar = useCallback(async () => {
    const { data, error } = await supabase.from('contatos_financeiros').select('*').order('nome');
    if (error) return setErro(mensagemAmigavel(error, 'carregar os responsáveis'));
    setContatos(data || []);
    const r = await ler('fin_situacao_locais');
    if (r.ok) setLocais(r.dados);
  }, []);
  useEffect(() => { carregar(); }, [carregar]);

  const porContato = useMemo(() => {
    const m = {};
    locais.filter((l) => l.contato_id).forEach((l) => { (m[l.contato_id] ||= []).push(l); });
    return m;
  }, [locais]);

  return (
    <div className="fin-coluna">
      {erro ? <div className="aviso aviso-erro">{erro}</div> : null}
      {aviso ? <div className="aviso aviso-ok" role="status">{aviso}</div> : null}
      <div>
        <button className="btn btn-azul" onClick={() => { setAviso(null); setEditando(null); }}>Novo responsável</button>
      </div>
      <p className="fin-nota" style={{ margin: 0 }}>Para ligar um responsável a um estabelecimento, abra o estabelecimento em Assinaturas e clique em "Responsável".</p>
      {!contatos ? <Carregando /> : contatos.length === 0 ? <p className="fin-nota">Nenhum responsável cadastrado.</p> : (
        <TabelaRolavel>
          <table className="fin-tabela">
            <thead><tr><th>Nome</th><th>Contato</th><th>Estabelecimentos</th><th /></tr></thead>
            <tbody>
              {contatos.map((c) => (
                <tr key={c.id}>
                  <td><strong>{c.nome}</strong>{c.documento ? <div className="fin-cinza">Documento final {c.documento.slice(-2)}</div> : null}</td>
                  <td>{c.whatsapp || c.email || <span className="fin-cinza">—</span>}</td>
                  <td>
                    {(porContato[c.id] || []).length === 0 ? <span className="fin-cinza">Nenhum</span>
                      : (porContato[c.id]).map((l) => <div key={l.local_id}><Link to={`/admin/financeiro/local/${l.local_id}`}>{l.local_nome}</Link></div>)}
                  </td>
                  <td><button className="btn btn-contorno admin-btn-pequeno" onClick={() => { setAviso(null); setEditando(c); }}>Editar</button></td>
                </tr>
              ))}
            </tbody>
          </table>
        </TabelaRolavel>
      )}
      {editando !== undefined ? (
        <DialogoContato contato={editando} aoFechar={() => setEditando(undefined)} aoConcluir={(t) => { setEditando(undefined); setAviso(t); carregar(); }} />
      ) : null}
    </div>
  );
}
