// Função da Vercel: repassa o login da EQUIPE (/admin) para o Neon pelo próprio site.
// Por quê: o login do Neon guarda a sessão num cookie. Se o navegador falasse direto com o
// Neon (outro endereço), o Safari/iPhone bloquearia esse cookie e a sessão se perderia.
// Passando por aqui, o cookie fica com o endereço do site.
// O site público (visitante) NÃO passa por aqui: fala direto com o Neon (ver src/lib/neon.js).
// Endereço público do site: /neondb/auth/... (o vercel.json manda para esta função).
const NEON_LOGIN = 'https://ep-plain-morning-b6r1jn9y.neonauth.c-2.sa-east-1.aws.neon.tech/neondb/auth';

// Só estes cabeçalhos seguem para o Neon (nada de cabeçalhos internos da Vercel)
const CABECALHOS_IDA = ['content-type', 'accept', 'authorization', 'user-agent', 'x-neon-client-info'];
// Estes não podem ser copiados na volta (o corpo já chega descompactado)
const CABECALHOS_FORA = ['set-cookie', 'content-encoding', 'content-length', 'transfer-encoding', 'connection'];

// Só os cookies do login do Neon seguem (nunca outros cookies do site ou da Vercel)
function cookiesDoLogin(cabecalho) {
  return (cabecalho || '')
    .split(';')
    .map((c) => c.trim())
    .filter((c) => /^(__Secure-|__Host-)?(neon-auth|better-auth)[.\w-]*=/i.test(c))
    .join('; ');
}

async function repassar(request) {
  const url = new URL(request.url);
  const caminho = url.searchParams.get('c') || '';
  url.searchParams.delete('c');
  if (caminho.includes('..')) return Response.json({ erro: 'Caminho inválido.' }, { status: 400 });

  const ida = new Headers();
  for (const nome of CABECALHOS_IDA) {
    const valor = request.headers.get(nome);
    if (valor) ida.set(nome, valor);
  }
  const cookies = cookiesDoLogin(request.headers.get('cookie'));
  if (cookies) ida.set('cookie', cookies);
  // O Neon confere a origem; o navegador não manda Origin em todo pedido do próprio site
  ida.set('origin', request.headers.get('origin') || url.origin);

  const comCorpo = !['GET', 'HEAD'].includes(request.method);
  const resposta = await fetch(`${NEON_LOGIN}/${caminho}${url.search}`, {
    method: request.method,
    headers: ida,
    body: comCorpo ? await request.arrayBuffer() : undefined,
    redirect: 'manual',
  });

  const volta = new Headers();
  resposta.headers.forEach((valor, nome) => {
    if (!CABECALHOS_FORA.includes(nome.toLowerCase())) volta.set(nome, valor);
  });
  // O cookie fica no endereço do site: se o Neon mandar "Domain=...", tiramos
  for (const cookie of resposta.headers.getSetCookie()) {
    volta.append('set-cookie', cookie.replace(/;\s*domain=[^;]*/gi, ''));
  }
  volta.set('cache-control', 'no-store');
  return new Response(resposta.body, { status: resposta.status, headers: volta });
}

export const GET = repassar;
export const POST = repassar;
export const PUT = repassar;
export const PATCH = repassar;
export const DELETE = repassar;
