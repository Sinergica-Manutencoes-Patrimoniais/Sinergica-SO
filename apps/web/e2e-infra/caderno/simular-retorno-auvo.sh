#!/usr/bin/env bash
# E00-S34: simula o retorno de uma tarefa de campo do Auvo na pilha local do caderno (AUV-02).
# Uso: simular-retorno-auvo.sh "Título da tarefa" [chamado_id] [aberta|em_andamento|concluida]
#   sem chamado_id → OS + Chamado provisório (fila "Campo a conciliar"); com id válido → vincula.
#   Chamado da massa sem OS: cade0000-0000-4000-8000-0000000c1021. Chamado que já tem OS recusa
#   (novo_vinculo_exige_comando_chamado_os: segunda OS exige o comando 1:N).
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_CONTAINER="supabase_db_sso-caderno"
[[ $# -ge 1 ]] || { sed -n '3,5p' "$0"; exit 1; }
[[ "$(docker inspect -f '{{index .Config.Labels "com.supabase.cli.project"}}' "$DB_CONTAINER" 2>/dev/null)" == "sso-caderno" ]] \
  || { echo "[caderno] pilha sso-caderno não está de pé" >&2; exit 1; }
docker exec -i -e PGOPTIONS="-c app.caderno_permitir_seed=sim" "$DB_CONTAINER" \
  psql -U postgres -d postgres -q -v titulo="$1" -v chamado="${2:-}" -v status="${3:-concluida}" \
  <"$AQUI/simular-retorno-auvo.sql"
