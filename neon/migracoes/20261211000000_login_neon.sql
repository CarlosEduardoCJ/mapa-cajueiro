-- MAPA CAJUEIRO — banco no Neon: login passa a ser o do Neon (Neon Auth), sem Supabase.
-- JÁ APLICADA em 10/12/2026 — não rodar de novo.
-- Decisão do responsável (10/12/2026): login do Neon com e-mail e senha. O login do Neon
-- ainda não tem o código de 6 números no celular; quando tiver, voltar a exigir aqui.

-- 1) Sem código no celular por enquanto: a função continua existindo (eh_admin e pode chamam
--    ela) e hoje sempre libera. Para voltar a exigir o código, é só mudar esta função.
create or replace function public.codigo_ok() returns boolean
  language sql stable security definer set search_path = '' as $$
  select true;
$$;

-- 2) Quem pode enviar e apagar imagens (Vercel Blob). Mesma regra que o Supabase usava no
--    bucket "midia". A função da Vercel (api/imagens.js) pergunta isto ao banco com o
--    token de quem está logado.
create or replace function public.pode_imagens() returns boolean
  language sql stable security definer set search_path = '' as $$
  select public.pode('midia') or public.pode('locais') or public.pode('mapa')
      or public.pode('eventos') or public.pode('noticias') or public.pode('inicio');
$$;
revoke all on function public.pode_imagens() from public;
grant execute on function public.pode_imagens() to authenticated;

-- 3) A conta admin ganhou um id novo no login do Neon. Os gatilhos ficam desligados durante a
--    troca para não mudar datas de atualização nem criar registros falsos no histórico.
--    id antigo (Supabase): 638ede80-f3ed-4541-a828-8b534391baca
--    id novo (Neon Auth):  bbfc3e56-2cbe-42ae-a923-9f3815411905
alter table public.perfis disable trigger user;
alter table public.locais disable trigger user;
update public.perfis set id = 'bbfc3e56-2cbe-42ae-a923-9f3815411905'
  where id = '638ede80-f3ed-4541-a828-8b534391baca';
update public.locais set criado_por = 'bbfc3e56-2cbe-42ae-a923-9f3815411905'
  where criado_por = '638ede80-f3ed-4541-a828-8b534391baca';
update public.locais set atualizado_por = 'bbfc3e56-2cbe-42ae-a923-9f3815411905'
  where atualizado_por = '638ede80-f3ed-4541-a828-8b534391baca';
update public.historico set usuario_id = 'bbfc3e56-2cbe-42ae-a923-9f3815411905'
  where usuario_id = '638ede80-f3ed-4541-a828-8b534391baca';
alter table public.perfis enable trigger user;
alter table public.locais enable trigger user;
