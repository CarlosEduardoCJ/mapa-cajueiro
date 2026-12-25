#!/usr/bin/env bash
# =====================================================================
# Monta um SUPABASE COMPLETO E ISOLADO neste computador (homologação)
# =====================================================================
# Sobe com o Supabase CLI e o Docker: Postgres 17, Auth (GoTrue, com o código
# no celular/TOTP ligado), API (PostgREST), Storage e Edge Functions.
# Fica tudo NESTE computador, com dados fictícios. Não fala com a produção,
# não cria conta em lugar nenhum e não custa nada.
#
# Precisa: Docker rodando e Node 18+.
# Uso:     bash scripts/homologacao/montar-supabase-local.sh
#          (depois: node scripts/homologacao/homologar.mjs)
#
# A pasta de trabalho fica FORA do projeto (padrão: ~/mapa-cajueiro-homologacao),
# para o Supabase CLI não confundir com as migrações do projeto.
# As chaves que o CLI mostra são as chaves FIXAS de desenvolvimento local
# (as mesmas em qualquer computador); não são chaves da produção.
# =====================================================================
set -euo pipefail

PASTA="${MAPA_HOMOLOG_DIR:-$HOME/mapa-cajueiro-homologacao}"
mkdir -p "$PASTA"
cd "$PASTA"

# Supabase CLI numa pasta própria (não entra no package.json do site)
if [ ! -x "$PASTA/cli/node_modules/.bin/supabase" ]; then
  mkdir -p "$PASTA/cli"
  (cd "$PASTA/cli" && npm init -y >/dev/null && npm install --no-audit --no-fund supabase@3)
fi
SB="$PASTA/cli/node_modules/.bin/supabase"

if [ ! -f "$PASTA/supabase/config.jsonc" ] && [ ! -f "$PASTA/supabase/config.toml" ]; then
  "$SB" init --yes
fi

# Igual à produção: código no celular (TOTP) ligado e cadastro público DESLIGADO.
# Endereço do site de homologação: http://localhost:5197
node - "$PASTA" <<'NODE'
const fs = require('fs'); const path = require('path');
const pasta = process.argv[2];
const jsonc = path.join(pasta, 'supabase', 'config.jsonc');
const toml = path.join(pasta, 'supabase', 'config.toml');
if (fs.existsSync(jsonc)) {
  let s = fs.readFileSync(jsonc, 'utf8');
  s = s.replace(/("totp":\s*\{\s*"enroll_enabled":\s*)false(,\s*"verify_enabled":\s*)false/, '$1true$2true');
  s = s.replace(/"enable_signup":\s*true/, '"enable_signup": false');
  s = s.replace(/"site_url":\s*"[^"]*"/, '"site_url": "http://localhost:5197"');
  fs.writeFileSync(jsonc, s);
  if (!/"enroll_enabled":\s*true/.test(s) || !/"enable_signup":\s*false/.test(s)) {
    console.error('Não consegui ajustar o config.jsonc (TOTP ligado e cadastro desligado). Ajuste à mão.'); process.exit(1);
  }
} else if (fs.existsSync(toml)) {
  let s = fs.readFileSync(toml, 'utf8');
  s = s.replace(/\[auth\.mfa\.totp\]\s*\nenroll_enabled = false\s*\nverify_enabled = false/, '[auth.mfa.totp]\nenroll_enabled = true\nverify_enabled = true');
  s = s.replace(/^enable_signup = true/m, 'enable_signup = false');
  s = s.replace(/^site_url = ".*"/m, 'site_url = "http://localhost:5197"');
  fs.writeFileSync(toml, s);
}
NODE

# As imagens vêm do Docker Hub (algumas redes bloqueiam o registro padrão da AWS).
export SUPABASE_INTERNAL_IMAGE_REGISTRY="${SUPABASE_INTERNAL_IMAGE_REGISTRY:-docker.io}"
export SUPABASE_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1
"$SB" start

# Endereços e chaves LOCAIS para o script de homologação (ficam fora do projeto)
"$SB" status -o env > "$PASTA/.env.homologacao"
echo
echo "Supabase de homologação no ar. Dados de conexão em $PASTA/.env.homologacao"
echo "Próximo passo: node scripts/homologacao/homologar.mjs"
