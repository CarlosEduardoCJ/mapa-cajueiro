// Lista de links do menu. O cabeçalho (computador e celular) e o rodapé usam esta mesma lista.
// "grupo" é um item com submenu (o Turismo).
// "ocultas": seções desmarcadas no painel; Eventos e Notícias somem do menu quando estão desmarcadas.
export function itensMenu(t, ocultas = new Set()) {
  const itens = [
    { rota: '/', rotulo: t.navInicio },
    { rota: '/sobre', rotulo: t.navSobre },
    {
      rotulo: t.navTurismo,
      grupo: [
        { rota: '/turismo', rotulo: t.navPontos },
        { rota: '/hospedagem', rotulo: t.hospTitulo },
        { rota: '/gastronomia', rotulo: t.gastroTitulo },
      ],
    },
    { rota: '/mapa', rotulo: t.navMapa },
    { rota: '/eventos', rotulo: t.eventos },
    { rota: '/noticias', rotulo: t.noticias },
    { rota: '/contato', rotulo: t.navContato },
  ];
  return itens.filter((item) => !(item.rota === '/eventos' && ocultas.has('eventos')) && !(item.rota === '/noticias' && ocultas.has('noticias')));
}
