import { neon } from '@neondatabase/serverless';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');
  if (req.method !== 'GET') { res.setHeader('Allow', 'GET'); return res.status(405).json({error:'Método não permitido'}); }
  const url = process.env.NEON_PREVIEW_DATABASE_URL;
  if (!url) return res.status(503).json({error:'Conexão Neon ainda não configurada no ambiente de prévia.',code:'NOT_CONFIGURED'});
  try {
    const parsed = new URL(url);
    if (decodeURIComponent(parsed.username) !== 'mapa_preview_web' || parsed.hostname !== 'ep-frosty-star-amovpcrv.c-5.us-east-1.aws.neon.tech' || parsed.pathname !== '/neondb') return res.status(503).json({error:'É necessária a conexão restrita de teste do Neon.',code:'INVALID_ROLE'});
    const sql = neon(url);
    const [role, locais, categorias, traducoes, fotos, marcadores, mapas] = await sql.transaction([
      sql`SELECT current_user AS role, has_table_privilege(current_user, 'public.historico', 'SELECT') AS history_access, has_table_privilege(current_user, 'public.perfis', 'SELECT') AS profile_access, has_table_privilege(current_user, 'public.locais', 'INSERT,UPDATE,DELETE') AS write_access`,
      sql`SELECT id, nome, tipo, categoria_id, logo_path, status FROM public.locais ORDER BY nome LIMIT 100`,
      sql`SELECT c.id, c.slug, t.nome FROM public.categorias c LEFT JOIN public.categorias_traducoes t ON t.categoria_id=c.id AND t.idioma='pt' ORDER BY c.ordem LIMIT 100`,
      sql`SELECT local_id, idioma, descricao FROM public.locais_traducoes ORDER BY local_id, idioma LIMIT 300`,
      sql`SELECT local_id, path, legenda FROM public.fotos ORDER BY ordem LIMIT 300`,
      sql`SELECT local_id, x, y, tamanho, estilo FROM public.marcadores LIMIT 300`,
      sql`SELECT nome, largura, altura FROM public.mapas LIMIT 10`
    ], {readOnly:true});
    if(role[0]?.role!=='mapa_preview_web'||role[0]?.history_access||role[0]?.profile_access||role[0]?.write_access) return res.status(503).json({error:'Privilégios incompatíveis com a prévia.',code:'UNSAFE_ROLE'});
    return res.status(200).json({backend:'Neon PostgreSQL',readOnly:true,checkedAt:new Date().toISOString(),locais,categorias,traducoes,fotos,marcadores,mapas});
  } catch { return res.status(502).json({error:'Não foi possível consultar o Neon. Confira a conexão e os privilégios do papel de teste.',code:'DB_ERROR'}); }
}