#!/bin/sh
# E00-S38 — tira o PR de draft só com o selo do HEAD (`pnpm selo`), árvore limpa e HEAD publicado.
# Uso: scripts/pr-pronto.sh [argumentos do gh pr ready]. Nunca use `gh pr ready` direto.
set -eu
cd "$(git rev-parse --show-toplevel)"
head=$(git rev-parse HEAD)
selo=$(git rev-parse --git-path sinergica-selo)
recusar() {
  echo "pr-pronto: RECUSADO: $1" >&2
  exit 1
}
[ -z "$(git status --porcelain)" ] || recusar "há alterações não commitadas."
[ -f "$selo" ] || recusar "sem selo; rode pnpm selo."
[ "$(cat "$selo")" = "$head" ] || recusar "o selo é de $(cut -c1-12 "$selo"), não do HEAD $(echo "$head" | cut -c1-12); rode pnpm selo."
remoto=$(git rev-parse '@{upstream}' 2>/dev/null) || recusar "branch sem upstream; faça push antes."
[ "$remoto" = "$head" ] || recusar "o HEAD não é o que está no remoto; faça push antes."
exec gh pr ready "$@"
