-- Retrato do que um VISITANTE (papel anon) consegue ler.
-- Usado para provar que a migração nova, com o interruptor desligado,
-- não muda nada para o público. Saída: uma linha por registro visível.
set role anon;
select 'locais|' || id || '|' || slug || '|' || status from public.locais order by id;
select 'traducoes|' || local_id || '|' || idioma from public.locais_traducoes order by local_id, idioma;
select 'fotos|' || local_id || '|' || path from public.fotos order by local_id, path;
select 'marcadores|' || local_id || '|' || x || '|' || y from public.marcadores order by local_id;
select 'categorias|' || slug from public.categorias order by slug;
select 'configuracoes|' || chave from public.configuracoes order by chave;
select 'mapas|' || id from public.mapas order by id;
reset role;
