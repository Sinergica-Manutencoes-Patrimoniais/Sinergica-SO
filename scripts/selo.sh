#!/usr/bin/env bash
# E00-S38 — selo antes do "ready" (mesmo desenho do Francescapp: verificar:pr + pr-pronto.sh).
#
#   pnpm selo            # roda a bateria inteira e, se tudo passar, grava o selo do HEAD
#
# O pre-push só checa o que o push afeta (rápido). O selo roda o que a CI roda, aqui na VM, antes
# de tirar o PR de draft: gates estáticos (--tudo), Biome com baseline, typecheck + testes + build
# dos pacotes afetados (turbo), arquitetura, prévia fora do bundle e, se a branch mexe em
# supabase/, o nível b com o pgTAP inteiro. Tudo pelo scripts/sl/run (trava, fila e paralelismo
# pela carga da VM). O selo é o SHA do HEAD em `git rev-parse --git-path sinergica-selo`;
# `scripts/pr-pronto.sh` recusa o `gh pr ready` sem ele.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
RAIZ="$PWD"
selo="$(git rev-parse --git-path sinergica-selo)"
[[ -z "$(git status --porcelain)" ]] || { echo "selo: RECUSADO: há alterações não commitadas (o selo vale para um commit)." >&2; exit 1; }
head="$(git rev-parse HEAD)"
rm -f "$selo"
inicio=$SECONDS

passo() {
  local nome="$1"; shift
  local t=$SECONDS
  echo "▸ $nome"
  if "$@"; then echo "  ✓ $nome ($((SECONDS - t)) s)"; else echo "  ✗ $nome ($((SECONDS - t)) s)" >&2; exit 1; fi
}

git fetch --quiet --no-tags origin "+refs/heads/main:refs/remotes/origin/main" || echo "⚠ selo: sem rede; comparando com a origin/main local" >&2
export VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_ANON_KEY=test-only-public-key
RUN=("$RAIZ/scripts/sl/run" --)

passo "gates estáticos (todos)" "${RUN[@]}" node scripts/gates-estaticos.mjs --tudo --sem-fetch
passo "Biome com baseline" "${RUN[@]}" node scripts/biome-baseline.mjs
# shellcheck disable=SC2016
passo "typecheck + build (turbo, afetados)" "${RUN[@]}" bash -c \
  'pnpm exec turbo run typecheck build --filter="...[origin/main]" --concurrency="$SL_WORKERS"'
# os argumentos depois de `--` vão para o script `test` de cada pacote (vitest run)
passo "testes (turbo, afetados)" "${RUN[@]}" bash -c \
  'pnpm exec turbo run test --filter="...[origin/main]" --concurrency=1 -- --maxWorkers="$SL_WORKERS" --minWorkers=1'
passo "arquitetura (dependency-cruiser)" "${RUN[@]}" pnpm run arch:check
passo "sem prévia simulada no bundle" "${RUN[@]}" pnpm run check:sem-previa-em-producao
if git diff --quiet "$(git merge-base HEAD origin/main)" HEAD -- supabase/; then
  echo "  – banco (nível b): a branch não mexe em supabase/"
elif command -v docker >/dev/null; then
  passo "banco nível b + pgTAP inteiro" "$RAIZ/scripts/sl/run" --nivel b -- node scripts/sl/db.mjs --completo --sem-fetch
else
  echo "selo: RECUSADO: a branch mexe em supabase/ e não há Docker para o pgTAP." >&2; exit 1
fi

[[ "$(git rev-parse HEAD)" == "$head" && -z "$(git status --porcelain)" ]] || { echo "selo: RECUSADO: o HEAD ou a árvore mudaram durante o selo." >&2; exit 1; }
echo "$head" > "$selo"
echo "✓ selo gravado para ${head:0:12} em $((SECONDS - inicio)) s. Publique (git push) e ative com scripts/pr-pronto.sh."
