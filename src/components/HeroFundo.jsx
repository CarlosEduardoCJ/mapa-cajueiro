// Foto aérea de Cajueiro da Praia no topo da página inicial (usada quando não há banner cadastrado no painel).
// A camada escura (hero-escurecer) fica por cima da foto para os títulos continuarem fáceis de ler.
export default function HeroFundo() {
  return (
    <>
      <img
        src="/imagens/cidade-aerea.webp"
        alt=""
        aria-hidden="true"
        className="hero-fundo"
        style={{ objectFit: 'cover', objectPosition: 'center 60%' }}
      />
      <div className="hero-escurecer" aria-hidden="true" />
    </>
  );
}
