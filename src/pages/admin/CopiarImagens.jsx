// /admin/copiar-imagens — TELA TEMPORÁRIA da mudança Supabase → Vercel Blob.
// Copia de uma vez as imagens que ainda estão no Supabase. Só o admin consegue usar.
// Depois da mudança, apagar este arquivo, a rota no App.jsx e api/copiar-imagens.js.
import { useState } from 'react';
import { neon } from '../../lib/neon.js';

export default function CopiarImagens() {
  const [rodando, setRodando] = useState(false);
  const [resultado, setResultado] = useState(null);

  async function copiar() {
    setRodando(true);
    setResultado(null);
    try {
      const { data } = await neon.auth.getSession();
      const resposta = await fetch('/api/copiar-imagens', {
        method: 'POST',
        headers: { Authorization: `Bearer ${data?.session?.access_token || ''}` },
      });
      setResultado(await resposta.json());
    } catch (e) {
      setResultado({ erro: e.message });
    }
    setRodando(false);
  }

  return (
    <div style={{ maxWidth: 720 }}>
      <h1 className="titulo-pacifico">Copiar imagens do Supabase</h1>
      <div className="cartao" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <p style={{ margin: 0 }}>
          Copia para o Vercel Blob todas as imagens usadas pelo site (logos, fotos, mapas, banners, eventos e notícias). Pode rodar mais de uma vez: o que já foi copiado é substituído pela mesma imagem.
        </p>
        <button type="button" className="btn btn-azul" onClick={copiar} disabled={rodando} style={{ alignSelf: 'flex-start' }}>
          {rodando ? 'Copiando… (pode levar 1 minuto)' : 'Copiar imagens'}
        </button>
        {resultado ? (
          <pre style={{ whiteSpace: 'pre-wrap', background: '#F4F9FF', padding: 12, borderRadius: 8, margin: 0 }}>
            {JSON.stringify(resultado, null, 2)}
          </pre>
        ) : null}
      </div>
    </div>
  );
}
