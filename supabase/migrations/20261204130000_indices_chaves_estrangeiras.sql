-- JÁ APLICADA no projeto em 04/12/2026 (fica aqui como registro).
-- Índices para as ligações entre tabelas apontadas pelo Supabase (consultas mais rápidas quando houver mais dados)
create index if not exists eventos_local_idx on public.eventos (local_id);
create index if not exists locais_criado_por_idx on public.locais (criado_por);
create index if not exists locais_atualizado_por_idx on public.locais (atualizado_por);
create index if not exists marcadores_local_idx on public.marcadores (local_id);
