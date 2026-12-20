// =====================================================================
// SIMULADOR LOCAL DA API DO SUPABASE (só para testar as telas)
// =====================================================================
// NÃO é o Supabase. É um servidor pequeno que entende o pedaço da API que
// o painel usa e executa tudo no Postgres LOCAL de testes ("mapa_teste"),
// com o papel e o "login" de quem chamou. Assim as telas rodam contra as
// funções, permissões (GRANT) e regras de acesso (RLS) de verdade do banco.
//
// O que ele imita:
//   /rest/v1/<tabela>   leitura com select, eq, in, order, limit, objeto único
//   /rest/v1/rpc/<fn>   chamada de função com parâmetros pelo nome
//   /auth/v1/...        o mínimo para a sessão de teste continuar válida
// O login é SIMULADO: o token diz quem é a pessoa e se usou o código (aal2),
// sem assinatura. Por isso ele só aceita o banco local marcado de testes.
// O que ele NÃO testa: o PostgREST real, o login real (GoTrue/MFA), o Storage.
// Isso continua exigindo a homologação num Supabase completo.
// =====================================================================
import http from 'node:http';
import pg from 'pg';

const PORTA = Number(process.env.SIMULADOR_PORTA || 54321);
// Mesmos formatos da API real: data como "AAAA-MM-DD", contagens como número
pg.types.setTypeParser(1082, (v) => v);          // date
pg.types.setTypeParser(20, (v) => Number(v));    // bigint
const MARCA = 'MAPA_CAJUEIRO_TESTE_LOCAL: pode ser apagado pelo script de testes';
const pool = new pg.Pool({
  host: process.env.PGHOST || 'localhost',
  port: Number(process.env.PGPORT || 54329),
  user: process.env.PGUSER || 'postgres',
  database: 'mapa_teste',
  max: 8,
});

// Segurança: só roda no banco de testes marcado e num servidor sem papéis do Supabase
async function conferirBanco() {
  const { rows } = await pool.query(`
    select shobj_description(d.oid, 'pg_database') as marca,
           coalesce(host(inet_server_addr()), 'socket') as endereco,
           (select count(*) from pg_roles where rolname in ('supabase_admin','supabase_auth_admin')) as supabase
      from pg_database d where d.datname = current_database()`);
  const r = rows[0];
  if (r.marca !== MARCA) throw new Error('Recusado: o banco não tem a marca de testes.');
  if (!['socket', '127.0.0.1', '::1'].includes(r.endereco)) throw new Error('Recusado: o banco não é local.');
  if (Number(r.supabase) > 0) throw new Error('Recusado: este servidor parece um Supabase de verdade.');
}

const IDENT = /^[a-z_][a-z0-9_]*$/;
function ident(nome) {
  if (!IDENT.test(nome)) throw erroApi(400, 'PGRST100', `nome inválido: ${nome}`);
  return `"${nome}"`;
}
function erroApi(status, code, message, details = null) {
  const e = new Error(message);
  Object.assign(e, { status, code, details });
  return e;
}

function lerToken(req) {
  const aut = req.headers.authorization || '';
  const token = aut.startsWith('Bearer ') ? aut.slice(7) : '';
  try {
    const payload = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString());
    if (payload.role === 'authenticated' || payload.role === 'anon') return payload;
  } catch { /* sem token: visitante */ }
  return { role: 'anon' };
}

// Executa SQL com o papel e o token de quem chamou, numa transação
async function comoUsuario(claims, sql, valores) {
  const c = await pool.connect();
  try {
    await c.query('begin');
    await c.query(`set local role ${claims.role === 'authenticated' ? 'authenticated' : 'anon'}`);
    await c.query(`select set_config('request.jwt.claims', $1, true)`, [JSON.stringify(claims)]);
    const r = await c.query(sql, valores);
    await c.query('commit');
    return r;
  } catch (e) {
    await c.query('rollback').catch(() => {});
    throw e;
  } finally {
    c.release();
  }
}

// ---------- /rest/v1/<tabela> (só leitura, que é o que o painel faz direto) ----------
function montarSelect(tabela, params) {
  const colunas = (params.get('select') || '*').split(',').map((s) => s.trim()).filter(Boolean);
  const listaCols = colunas.map((c) => (c === '*' ? '*' : ident(c))).join(', ');
  const onde = [];
  const valores = [];
  for (const [chave, valor] of params.entries()) {
    if (['select', 'order', 'limit', 'offset'].includes(chave)) continue;
    const col = ident(chave);
    if (valor.startsWith('eq.')) { valores.push(valor.slice(3)); onde.push(`${col}::text = $${valores.length}`); }
    else if (valor.startsWith('neq.')) { valores.push(valor.slice(4)); onde.push(`${col}::text <> $${valores.length}`); }
    else if (valor.startsWith('in.(') && valor.endsWith(')')) {
      const itens = valor.slice(4, -1).split(',').map((x) => x.replace(/^"|"$/g, ''));
      valores.push(itens); onde.push(`${col}::text = any($${valores.length}::text[])`);
    } else if (valor.startsWith('is.null')) onde.push(`${col} is null`);
    else throw erroApi(400, 'PGRST100', `filtro não suportado pelo simulador: ${chave}=${valor}`);
  }
  let sql = `select ${listaCols} from public.${ident(tabela)}`;
  if (onde.length) sql += ` where ${onde.join(' and ')}`;
  if (params.get('order')) {
    sql += ' order by ' + params.get('order').split(',').map((o) => {
      const [c, dir, nulls] = o.split('.');
      return `${ident(c)} ${dir === 'desc' ? 'desc' : 'asc'}${nulls === 'nullslast' ? ' nulls last' : nulls === 'nullsfirst' ? ' nulls first' : ''}`;
    }).join(', ');
  }
  if (params.get('limit')) sql += ` limit ${Number(params.get('limit'))}`;
  return { sql, valores };
}

// ---------- /rest/v1/rpc/<fn> ----------
async function chamarFuncao(claims, nome, corpo) {
  if (!IDENT.test(nome)) throw erroApi(404, 'PGRST202', 'função não encontrada');
  const { rows: info } = await pool.query(
    `select p.proretset, t.typname, p.proargnames
       from pg_proc p join pg_type t on t.oid = p.prorettype
      where p.pronamespace = 'public'::regnamespace and p.proname = $1`, [nome]);
  if (!info.length) throw erroApi(404, 'PGRST202', `Could not find the function public.${nome}`);
  const nomes = Object.keys(corpo || {});
  nomes.forEach(ident);
  const args = nomes.map((n, i) => `${ident(n)} => $${i + 1}`).join(', ');
  const valores = nomes.map((n) => {
    const v = corpo[n];
    return v !== null && typeof v === 'object' ? JSON.stringify(v) : v;
  });
  const { proretset, typname } = info[0];
  if (proretset) {
    const r = await comoUsuario(claims, `select * from public.${ident(nome)}(${args})`, valores);
    return r.rows;
  }
  const r = await comoUsuario(claims, `select public.${ident(nome)}(${args}) as r`, valores);
  return typname === 'void' ? null : r.rows[0].r;
}

// Erros do banco no formato da API (o painel lê code e message)
function respostaErro(e) {
  if (e.status) return { status: e.status, corpo: { code: e.code, message: e.message, details: e.details, hint: null } };
  const code = e.code || 'XX000';
  const status = code === '42501' ? 403 : code === '23505' ? 409 : code.startsWith('P0') ? 400 : code === '42883' ? 404 : 400;
  return { status, corpo: { code, message: e.message, details: e.detail || null, hint: e.hint || null } };
}

function cabecalhos(res, status, extra = {}) {
  res.writeHead(status, {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': '*',
    'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS',
    'Access-Control-Expose-Headers': 'Content-Range',
    'Content-Type': 'application/json; charset=utf-8',
    ...extra,
  });
}

async function lerCorpo(req) {
  const partes = [];
  for await (const p of req) partes.push(p);
  const t = Buffer.concat(partes).toString();
  return t ? JSON.parse(t) : {};
}

const servidor = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') { cabecalhos(res, 204); return res.end(); }
  const url = new URL(req.url, `http://localhost:${PORTA}`);
  try {
    const claims = lerToken(req);

    // Auth mínimo: a sessão de teste é criada pelo próprio teste
    if (url.pathname.startsWith('/auth/v1/')) {
      if (url.pathname === '/auth/v1/logout') { cabecalhos(res, 204); return res.end(); }
      if (url.pathname === '/auth/v1/user' && claims.sub) {
        cabecalhos(res, 200);
        return res.end(JSON.stringify({ id: claims.sub, aud: 'authenticated', role: 'authenticated', email: claims.email, factors: claims.factors || [] }));
      }
      throw erroApi(400, 'auth_simulado', 'O login real não existe no simulador (a sessão de teste é criada pelo teste).');
    }

    const rpc = url.pathname.match(/^\/rest\/v1\/rpc\/([a-z0-9_]+)$/);
    if (rpc && req.method === 'POST') {
      const t0 = Date.now();
      const dados = await chamarFuncao(claims, rpc[1], await lerCorpo(req));
      if (process.env.SIMULADOR_LOG) console.log(`${new Date(t0).toISOString()} rpc ${rpc[1]} ok em ${Date.now() - t0} ms`);
      cabecalhos(res, 200);
      return res.end(JSON.stringify(dados));
    }

    const tabela = url.pathname.match(/^\/rest\/v1\/([a-z0-9_]+)$/);
    if (tabela && (req.method === 'GET' || req.method === 'HEAD')) {
      const { sql, valores } = montarSelect(tabela[1], url.searchParams);
      const { rows } = await comoUsuario(claims, sql, valores);
      if ((req.headers.accept || '').includes('vnd.pgrst.object')) {
        if (rows.length !== 1) {
          throw erroApi(406, 'PGRST116', 'JSON object requested, multiple (or no) rows returned', `The result contains ${rows.length} rows`);
        }
        cabecalhos(res, 200);
        return res.end(JSON.stringify(rows[0]));
      }
      cabecalhos(res, 200, { 'Content-Range': `0-${Math.max(rows.length - 1, 0)}/*` });
      return res.end(JSON.stringify(rows));
    }
    throw erroApi(405, 'PGRST000', `O simulador não faz ${req.method} ${url.pathname} (o painel financeiro não grava direto em tabelas).`);
  } catch (e) {
    const { status, corpo } = respostaErro(e);
    cabecalhos(res, status);
    res.end(JSON.stringify(corpo));
  }
});

conferirBanco()
  .then(() => servidor.listen(PORTA, '127.0.0.1', () => console.log(`Simulador da API em http://localhost:${PORTA} (banco local mapa_teste)`)))
  .catch((e) => { console.error(e.message); process.exit(2); });
