// Selo "Destaque" / "Patrocinado" mostrado nos cartões e na ficha dos locais em destaque.
// Deixa claro para o visitante que a posição é paga (o site não inventa recomendações).
import { useIdioma } from '../i18n/IdiomaContext.jsx';
import { destaqueAtivo, useConfigDestaque } from '../lib/destaque.js';

export default function SeloDestaque({ local }) {
  const { t } = useIdioma();
  const config = useConfigDestaque();
  if (!config.mostrar_selo || !destaqueAtivo(local)) return null;
  return (
    <span className="etiqueta-destaque">
      <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
        <path d="M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9L12 3z" />
      </svg>
      {config.rotulo === 'patrocinado' ? t.seloPatrocinado : t.seloDestaque}
    </span>
  );
}
