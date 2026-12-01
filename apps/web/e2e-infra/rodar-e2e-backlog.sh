#!/usr/bin/env bash
# E01-S193 (fatia S1): roda o E2E do Backlog de escopo contra o Supabase LOCAL, com os gates do
# Backlog abertos SÓ nesse banco e as flags do Backlog ligadas SÓ no dev server da suíte.
# Uso (da raiz do repo): apps/web/e2e-infra/rodar-e2e-backlog.sh [args do playwright]
# Pré-requisito: `supabase start` (Docker). Mesma trava de produção da suíte padrão.
# Atenção: depois de rodar, o banco local fica com os gates do Backlog abertos (é o propósito do
# ambiente isolado). Para voltar ao estado das migrations, `supabase db reset`.
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$AQUI/../../.." && pwd)"
# E00-S36: tudo que usa a pilha Supabase da VM passa pelo runner (trava anti-produção, CLI fixado,
# fila da VM e trava do projeto). /tmp/sinergica-supabase.lock deixou de valer.
if [[ -z "${SL_NIVEL:-}" ]]; then exec "$RAIZ/scripts/sl/run" --nivel c -- "$0" "$@"; fi
SUPABASE_BIN="${SUPABASE_BIN:-supabase}"
SUPABASE_WORKDIR="${SUPABASE_WORKDIR:-$RAIZ}"

status_env="$("$SUPABASE_BIN" --workdir "$SUPABASE_WORKDIR" status -o env 2>/dev/null)" || {
  echo "[E2E] Supabase local não está de pé. Rode 'scripts/sl/run --nivel c -- supabase start' na raiz do repo." >&2
  exit 1
}
API_URL="$(sed -n 's/^API_URL="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' <<<"$status_env")"
ANON_KEY="$(sed -n 's/^ANON_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' <<<"$status_env")"
[[ -n "$API_URL" && -n "$ANON_KEY" ]] || { echo "[E2E] não consegui ler API_URL/ANON_KEY de supabase status" >&2; exit 1; }

PROJECT_ID="$(sed -n 's/^project_id = "\(.*\)"/\1/p' "$SUPABASE_WORKDIR/supabase/config.toml")"
export E2E_DB_CONTAINER="supabase_db_${PROJECT_ID}"
export VITE_SUPABASE_URL="$API_URL"
export VITE_SUPABASE_ANON_KEY="$ANON_KEY"

# A trava roda antes de qualquer escrita: nunca abrir gate ou semear algo que não seja local.
(cd "$RAIZ/apps/web" && node --experimental-strip-types -e '
  import("./e2e-infra/guarda-banco.ts").then(({ verificarBancoE2E }) =>
    verificarBancoE2E({ url: process.env.VITE_SUPABASE_URL, chaveAnon: process.env.VITE_SUPABASE_ANON_KEY }))
    .catch((e) => { console.error(e.message); process.exit(1); });
')

semear() {
  docker exec -i -e PGOPTIONS="-c app.e2e_permitir_seed=sim" "$E2E_DB_CONTAINER" \
    psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q -At
}
echo "[E2E] Supabase local: $API_URL (container $E2E_DB_CONTAINER) — seed fictício + Backlog"
semear <"$AQUI/seed-e2e.sql" >/dev/null
saida="$(semear <"$AQUI/seed-backlog-e2e.sql" | tail -n 1)"
export E2E_BACKLOG_CLIENTE_ID="${saida%%|*}"
export E2E_BACKLOG_CLIENTE_NOME="${saida#*|}"
[[ "$E2E_BACKLOG_CLIENTE_ID" =~ ^[0-9a-f-]{36}$ ]] || { echo "[E2E] seed do Backlog não devolveu o Cliente A" >&2; exit 1; }
echo "[E2E] Cliente A desta rodada: $E2E_BACKLOG_CLIENTE_NOME"

cd "$RAIZ/apps/web"
exec pnpm exec playwright test -c playwright.backlog-isolado.config.ts "$@"
