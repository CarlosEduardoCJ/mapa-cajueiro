// Destaques pagos: como o destaque aparece no site (configuração) e quais locais estão em destaque, com as datas.
// A configuração fica na tabela "configuracoes" (chave "destaque"); o período fica em cada local (destaque_inicio / destaque_fim).
// Quem pode mexer: a configuração exige o módulo "configuracoes"; a lista de locais exige o módulo "locais".
// O banco confere as permissões de verdade (RLS); a tela só esconde o que a pessoa não pode usar.
import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useAuth } from '../../lib/AuthContext.jsx';
import { supabase } from '../../lib/supabase.js';
import { mensagemAmigavel } from '../../lib/erros.js';
import { DESTAQUE_PADRAO, esquecerConfigDestaque, hojeISO, normalizarConfigDestaque, situacaoDestaque } from '../../lib/destaque.js';

const TAMANHOS = [
  { valor: 1, rotulo: 'Igual aos outros' },
  { valor: 1.25, rotulo: 'Um pouco maior' },
  { valor: 1.4, rotulo: 'Maior (recomendado)' },
  { valor: 1.7, rotulo: 'Bem maior' },
];

const SITUACAO = {
  ativo: { rotulo: 'No ar', cor: '#1E7B34', fundo: '#E3F6E7' },
  agendado: { rotulo: 'Agendado', cor: '#1550A8', fundo: '#E4EEFB' },
  vencido: { rotulo: 'Vencido', cor: '#9A2B2B', fundo: '#FBE6E6' },
};

// Mostra uma data do banco (AAAA-MM-DD) como DD/MM/AAAA
function dataBR(iso) {
  if (!iso) return '—';
  const [a, m, d] = iso.split('-');
  return `${d}/${m}/${a}`;
}

// Quantos dias faltam até uma data (0 = hoje)
function diasAte(iso) {
  const alvo = new Date(`${iso}T00:00:00`);
  const hoje = new Date(`${hojeISO()}T00:00:00`);
  return Math.round((alvo - hoje) / 86400000);
}

export default function Destaques() {
  const { podeUsar } = useAuth();
  const podeConfig = podeUsar('configuracoes');
  const podeLocais = podeUsar('locais');

  const [config, setConfig] = useState(null);
  const [locais, setLocais] = useState(null);
  const [mensagem, setMensagem] = useState(null);
  const [salvando, setSalvando] = useState(false);

  useEffect(() => {
    supabase
      .from('configuracoes')
      .select('valor')
      .eq('chave', 'destaque')
      .maybeSingle()
      .then(({ data }) => setConfig(normalizarConfigDestaque(data?.valor ?? DESTAQUE_PADRAO)));
    if (podeLocais) {
      supabase
        .from('locais')
        .select('id, nome, status, destaque_inicio, destaque_fim, destaque, eh_demonstracao')
        .eq('destaque', true)
        .order('nome')
        .then(({ data, error }) => {
          if (error) setMensagem({ tipo: 'erro', texto: mensagemAmigavel(error, 'carregar os locais em destaque') });
          setLocais(data || []);
        });
    }
  }, [podeLocais]);

  function mudar(campo, valor) {
    setConfig((c) => ({ ...c, [campo]: valor }));
  }

  async function salvar(e) {
    e.preventDefault();
    setSalvando(true);
    setMensagem(null);
    const { error } = await supabase.from('configuracoes').upsert({
      chave: 'destaque',
      valor: normalizarConfigDestaque(config),
      publico: true,
      descricao: 'Como os locais em destaque aparecem no site (selo, tamanho do logo no mapa, ordem nas listas)',
    });
    setSalvando(false);
    esquecerConfigDestaque();
    setMensagem(error ? { tipo: 'erro', texto: mensagemAmigavel(error, 'salvar') } : { tipo: 'ok', texto: 'Configuração do destaque salva. O site já mostra assim para quem abrir a página de novo.' });
  }

  const hoje = hojeISO();
  const lista = (locais || []).map((l) => ({ ...l, situacao: situacaoDestaque(l, hoje) }));
  const vencendo = lista.filter((l) => l.situacao === 'ativo' && l.destaque_fim && diasAte(l.destaque_fim) <= 7);

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 18, maxWidth: 900 }}>
      <h1 className="titulo-pacifico" style={{ fontSize: 34 }}>Destaques</h1>
      <p style={{ margin: 0, fontSize: 14, color: '#4A6380' }}>
        Locais em destaque ganham um selo, um logo maior no mapa e aparecem primeiro nas listas. Para colocar ou tirar um local do destaque, e escolher as datas, abra o local em
        {' '}<strong>Locais → aba Publicação</strong>.
      </p>
      {mensagem ? <div className={`aviso ${mensagem.tipo === 'erro' ? 'aviso-erro' : 'aviso-ok'}`}>{mensagem.texto}</div> : null}

      {podeLocais ? (
        <section className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <h2 style={{ margin: 0, fontSize: 20 }}>Locais em destaque</h2>
          {vencendo.length > 0 ? (
            <div className="aviso aviso-info">
              Vence em até 7 dias: {vencendo.map((l) => `${l.nome} (${dataBR(l.destaque_fim)})`).join(', ')}. Combine a renovação com o comerciante pelo WhatsApp.
            </div>
          ) : null}
          {locais === null ? <p style={{ color: '#4A6380', margin: 0 }}>Carregando…</p> : null}
          {locais && lista.length === 0 ? <p style={{ color: '#4A6380', margin: 0 }}>Nenhum local marcado como destaque ainda.</p> : null}
          {lista.length > 0 ? (
            <div style={{ overflowX: 'auto' }}>
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 14 }}>
                <thead>
                  <tr style={{ textAlign: 'left', color: '#4A6380' }}>
                    <th style={{ padding: '8px 6px' }}>Local</th>
                    <th style={{ padding: '8px 6px' }}>Começa</th>
                    <th style={{ padding: '8px 6px' }}>Termina</th>
                    <th style={{ padding: '8px 6px' }}>Situação</th>
                    <th style={{ padding: '8px 6px' }} />
                  </tr>
                </thead>
                <tbody>
                  {lista.map((l) => {
                    const s = SITUACAO[l.situacao];
                    return (
                      <tr key={l.id} style={{ borderTop: '1px solid #E3ECF7' }}>
                        <td style={{ padding: '10px 6px', fontWeight: 700 }}>
                          {l.nome}
                          {l.status !== 'publicado' ? <span style={{ marginLeft: 6, fontSize: 12, color: '#7A5600' }}>(não publicado)</span> : null}
                          {l.eh_demonstracao ? <span className="etiqueta-demo" style={{ marginLeft: 6 }}>Demonstração</span> : null}
                        </td>
                        <td style={{ padding: '10px 6px' }}>{dataBR(l.destaque_inicio)}</td>
                        <td style={{ padding: '10px 6px' }}>{l.destaque_fim ? dataBR(l.destaque_fim) : 'Sem data'}</td>
                        <td style={{ padding: '10px 6px' }}>
                          <span style={{ fontSize: 12, fontWeight: 800, color: s.cor, background: s.fundo, borderRadius: 999, padding: '3px 10px' }}>{s.rotulo}</span>
                        </td>
                        <td style={{ padding: '10px 6px', textAlign: 'right' }}>
                          <Link to={`/admin/locais/${l.id}`} className="btn btn-contorno admin-btn-pequeno">Editar</Link>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : null}
        </section>
      ) : null}

      {config ? (
        <form onSubmit={salvar} className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
          <h2 style={{ margin: 0, fontSize: 20 }}>Como o destaque aparece no site</h2>
          {!podeConfig ? <p style={{ margin: 0, fontSize: 13, color: '#7A5600' }}>Só quem tem acesso a Configurações pode mudar esta parte.</p> : null}

          <fieldset disabled={!podeConfig} style={{ border: 0, padding: 0, margin: 0, display: 'flex', flexDirection: 'column', gap: 14 }}>
            <label className="caixa-marcar">
              <input type="checkbox" checked={config.mostrar_selo} onChange={(e) => mudar('mostrar_selo', e.target.checked)} />
              Mostrar o selo nos cartões e na ficha do local
            </label>

            <div className="campo">
              Texto do selo
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 16, marginTop: 6 }}>
                <label className="caixa-marcar">
                  <input type="radio" name="rotulo" checked={config.rotulo === 'destaque'} onChange={() => mudar('rotulo', 'destaque')} />
                  <span className="etiqueta-destaque">Destaque</span>
                </label>
                <label className="caixa-marcar">
                  <input type="radio" name="rotulo" checked={config.rotulo === 'patrocinado'} onChange={() => mudar('rotulo', 'patrocinado')} />
                  <span className="etiqueta-destaque">Patrocinado</span>
                </label>
              </div>
              <span style={{ fontSize: 12, color: '#4A6380', marginTop: 4 }}>
                Em inglês e espanhol aparece a tradução (Featured / Sponsored, Destacado / Patrocinado). Como o destaque é pago, o selo avisa o visitante.
              </span>
            </div>

            <label className="campo">
              Tamanho do logo no mapa
              <select value={String(config.tamanho_mapa)} onChange={(e) => mudar('tamanho_mapa', Number(e.target.value))}>
                {TAMANHOS.some((t) => t.valor === config.tamanho_mapa) ? null : <option value={String(config.tamanho_mapa)}>{config.tamanho_mapa}x</option>}
                {TAMANHOS.map((t) => (
                  <option key={t.valor} value={String(t.valor)}>{t.rotulo}</option>
                ))}
              </select>
            </label>

            <label className="caixa-marcar">
              <input type="checkbox" checked={config.primeiro_nas_listas} onChange={(e) => mudar('primeiro_nas_listas', e.target.checked)} />
              Mostrar os locais em destaque primeiro nas listas (página inicial, hospedagem, gastronomia, turismo)
            </label>
          </fieldset>

          {podeConfig ? (
            <div>
              <button type="submit" className="btn btn-azul" disabled={salvando}>{salvando ? 'Salvando…' : 'Salvar'}</button>
            </div>
          ) : null}
        </form>
      ) : null}
    </div>
  );
}
