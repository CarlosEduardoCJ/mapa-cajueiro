// Política de Privacidade (LGPD). O texto fica em src/i18n/privacidade.js.
// O canal do titular é o WhatsApp de suporte, que vem das configurações do painel (nunca fixo no código).
import { IconeWhatsApp } from '../components/Icones.jsx';
import { useIdioma } from '../i18n/IdiomaContext.jsx';
import { PRIVACIDADE } from '../i18n/privacidade.js';
import { linkWhatsApp } from '../lib/utils.js';
import { useTitulo } from '../lib/seo.js';

export default function Privacidade() {
  const { lang, numeroSuporte } = useIdioma();
  const p = PRIVACIDADE[lang] || PRIVACIDADE.pt;
  useTitulo(`${p.titulo} — Mapa Cajueiro`);
  const link = linkWhatsApp(numeroSuporte, p.msgWhats);

  return (
    <section className="privacidade">
      <h1 className="titulo-pacifico">{p.titulo}</h1>
      <p className="privacidade-data">{p.atualizada}</p>
      <p className="privacidade-intro">{p.intro}</p>

      <div className="privacidade-canal">
        <h2>{p.canalTitulo}</h2>
        <p>{p.canalTexto}</p>
        {link ? (
          <a href={link} target="_blank" rel="noopener" className="btn btn-verde">
            <IconeWhatsApp size={20} /> {p.canalBotao}
          </a>
        ) : null}
      </div>

      {p.secoes.map((s) => (
        <article key={s.t} className="privacidade-secao">
          <h2>{s.t}</h2>
          {s.p.map((texto, i) => <p key={i}>{texto}</p>)}
          {s.lista ? <ul>{s.lista.map((item, i) => <li key={i}>{item}</li>)}</ul> : null}
          {s.p2 ? s.p2.map((texto, i) => <p key={`b${i}`}>{texto}</p>) : null}
        </article>
      ))}
    </section>
  );
}
