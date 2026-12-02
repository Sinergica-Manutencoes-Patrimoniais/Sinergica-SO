#!/usr/bin/env bash
# E00-S34: pilha Supabase LOCAL do caderno de teste de negócio (Fabrício, 01/12/2026), com massa
# fictícia. Produção não é usada para testar: este script nunca fala com projeto remoto.
#
# Uso (da raiz do repo):
#   apps/web/e2e-infra/caderno/subir-caderno-local.sh                 # sobe, migra do zero, semeia, imprime credenciais
#   apps/web/e2e-infra/caderno/subir-caderno-local.sh --jornadas todas # + abre as jornadas condicionais (gates + flags)
#   apps/web/e2e-infra/caderno/subir-caderno-local.sh --jornadas backlog,visita --app   # + sobe o app em :5181
#   apps/web/e2e-infra/caderno/subir-caderno-local.sh --reset          # pilha já de pé: zera o banco e semeia de novo
#   apps/web/e2e-infra/caderno/subir-caderno-local.sh --derrubar       # para a pilha e apaga os volumes
#
# Jornadas (arquivos em ./jornadas/<nome>.gates e .flags): estrutura, levantamento, backlog, plano,
# retorno, chamado-1n, visita, despesas. "rodada" (gates que produção já abriu) entra sempre.
#
# Variáveis: SUPABASE_BIN (padrão supabase), CADERNO_PORTA_APP (5181), CADERNO_EDGE=1 (sobe o
# edge-runtime, para INT-01), CADERNO_REALTIME=1, CADERNO_IGNORAR_CARGA=1, CADERNO_CARGA_MAX (12),
# CADERNO_MEM_MIN_MB (4096). Sempre via scripts/sl/run (CLI 2.114.0 fixado pelo shim).
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$AQUI/../../../.." && pwd)"
# E00-S36: tudo que usa pilha Supabase na VM passa pelo runner (trava anti-produção, CLI fixado em
# .tool-versions via shim, semáforo da VM, trava do projeto e admissão por memória).
# --derrubar só libera recurso: nível a (anti-produção + CLI fixado, sem esperar a fila da VM).
if [[ -z "${SL_NIVEL:-}" ]]; then
  nivel=c; [[ " $* " == *" --derrubar "* ]] && nivel=a
  exec "$RAIZ/scripts/sl/run" --nivel "$nivel" -- "$0" "$@"
fi
SUPABASE_BIN="${SUPABASE_BIN:-supabase}"
PROJECT_ID="sso-caderno"
WORKDIR="$RAIZ/.caderno-local"
DB_CONTAINER="supabase_db_${PROJECT_ID}"
PORTA_APP="${CADERNO_PORTA_APP:-5181}"

# Nenhuma credencial de projeto remoto entra neste processo (a CLI e o psql não têm como achar produção).
unset SUPABASE_ACCESS_TOKEN SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_PROJECT_REF DATABASE_URL \
      PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE VITE_SUPABASE_URL VITE_SUPABASE_ANON_KEY || true

log() { echo "[caderno] $*"; }
falha() { echo "[caderno] ERRO: $*" >&2; exit 1; }

RESET=0; DERRUBAR=0; APP=0; JORNADAS=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --reset) RESET=1 ;;
    --derrubar) DERRUBAR=1 ;;
    --app) APP=1 ;;
    --jornadas) JORNADAS="${2:-}"; shift ;;
    --jornadas=*) JORNADAS="${1#*=}" ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) falha "opção desconhecida: $1" ;;
  esac
  shift
done
[[ "$JORNADAS" == "todas" ]] && JORNADAS="estrutura,levantamento,backlog,plano,retorno,chamado-1n,visita,despesas,origem-campo,escopo-cliente"

parar_app() {  # pelo PID gravado (grupo de processos do setsid); nunca por padrão de texto
  local pid; pid="$(cat "$WORKDIR/app.pid" 2>/dev/null || true)"
  [[ -n "$pid" ]] && kill -- "-$pid" 2>/dev/null || true
  rm -f "$WORKDIR/app.pid"
}

if [[ $DERRUBAR -eq 1 ]]; then
  parar_app
  "$SUPABASE_BIN" stop --project-id "$PROJECT_ID" --no-backup
  log "pilha $PROJECT_ID derrubada (volumes apagados)."
  exit 0
fi

# --- CLI: a mesma série do CI (2.114.0, ver ci.yml). A 3.x recusa o config.toml do repo (inbucket).
versao_cli="$("$SUPABASE_BIN" --version 2>/dev/null | head -1)"
[[ "$versao_cli" == 2.* ]] || falha "CLI Supabase $versao_cli; use a 2.114.0 do CI: SUPABASE_BIN=/caminho/da/supabase-2.114.0 $0"
# Wrappers que injetam token de projeto remoto não servem (nada aqui precisa de token). O shim do
# runner (scripts/sl/bin/supabase) é aceito: ele recusa comando remoto e credencial de produção.
bin_cli="$(command -v "$SUPABASE_BIN")"
if [[ "$bin_cli" != "$RAIZ/scripts/sl/bin/supabase" && "$(head -c2 "$bin_cli")" == "#!" ]] \
   && grep -qs "SUPABASE_ACCESS_TOKEN" "$bin_cli"; then
  falha "$SUPABASE_BIN injeta SUPABASE_ACCESS_TOKEN; aponte SUPABASE_BIN para o binário da CLI"
fi

# --- Convivência com outras pilhas (máquina compartilhada) -------------------------------------
# Fila da VM, trava do projeto e memória mínima vêm do scripts/sl/run (acima); aqui, mais a carga.
# Outras pilhas podem estar de pé (E2E, shift-left): esta tem project_id, portas e volumes próprios
# e nunca toca nelas. Só sobe com folga de máquina.
outras="$(docker ps --format '{{.Names}}' | grep '^supabase_db_' | grep -v "_${PROJECT_ID}\$" || true)"
[[ -z "$outras" ]] || log "outras pilhas de pé (não são tocadas): $(echo $outras | tr '\n' ' ')"
if [[ "${CADERNO_IGNORAR_CARGA:-0}" != "1" ]]; then
  carga="$(cut -d' ' -f1 /proc/loadavg)"
  awk -v c="$carga" -v m="${CADERNO_CARGA_MAX:-12}" 'BEGIN{exit !(c < m)}' \
    || falha "carga de 1 min $carga >= ${CADERNO_CARGA_MAX:-12}. Tente depois (ou CADERNO_IGNORAR_CARGA=1)."
  mem_mb="$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo)"
  [[ "$mem_mb" -gt "${CADERNO_MEM_MIN_MB:-4096}" ]] \
    || falha "memória disponível ${mem_mb} MB <= ${CADERNO_MEM_MIN_MB:-4096} MB. Tente depois."
fi

# --- Workdir próprio: mesmas migrations e functions da árvore, project_id e portas próprios ------
head_atual="$(git -C "$RAIZ" rev-parse --short HEAD)"
main_remota="$(git -C "$RAIZ" rev-parse --short origin/main 2>/dev/null || echo '?')"
[[ "$head_atual" == "$main_remota" ]] || log "AVISO: HEAD $head_atual != origin/main $main_remota (migrations desta árvore)."
mkdir -p "$WORKDIR/supabase"
sed -e "s/^project_id = .*/project_id = \"$PROJECT_ID\"/" \
    -e 's/= 55321$/= 57421/; s/= 55322$/= 57422/; s/= 55320$/= 57420/; s/= 54329$/= 57429/; s/= 55323$/= 57423/; s/= 55324$/= 57424/' \
    -e 's/^inspector_port = .*/inspector_port = 8743/' \
    "$RAIZ/supabase/config.toml" >"$WORKDIR/supabase/config.toml"
# Sem seed do config.toml e sem studio: só a massa deste script entra.
python3 - "$WORKDIR/supabase/config.toml" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p, encoding="utf8").read()
def secao(nome, chave, valor):
    global s
    s = re.sub(r"(\[" + re.escape(nome) + r"\][^\[]*?\n" + chave + r" = )[^\n]*", r"\g<1>" + valor, s, count=1)
secao("db.seed", "enabled", "false")
secao("studio", "enabled", "false")
open(p, "w", encoding="utf8").write(s)
PY
ln -sfn "$RAIZ/supabase/migrations" "$WORKDIR/supabase/migrations"
ln -sfn "$RAIZ/supabase/functions" "$WORKDIR/supabase/functions"

EXCLUIR="studio,imgproxy,logflare,vector,supavisor,postgres-meta"
[[ "${CADERNO_REALTIME:-0}" == "1" ]] || EXCLUIR="$EXCLUIR,realtime"
[[ "${CADERNO_EDGE:-0}" == "1" ]] || EXCLUIR="$EXCLUIR,edge-runtime"

if docker ps --format '{{.Names}}' | grep -qx "$DB_CONTAINER"; then
  if [[ $RESET -eq 1 ]]; then
    log "pilha de pé: zerando o banco e reaplicando as migrations ($head_atual)…"
    "$SUPABASE_BIN" --workdir "$WORKDIR" db reset --local
  else
    log "pilha já de pé (use --reset para massa limpa)."
  fi
else
  log "subindo a pilha mínima $PROJECT_ID (sem $EXCLUIR) e aplicando as migrations ($head_atual)…"
  "$SUPABASE_BIN" --workdir "$WORKDIR" start -x "$EXCLUIR"
fi

status_env="$("$SUPABASE_BIN" --workdir "$WORKDIR" status -o env 2>/dev/null)" || falha "supabase status falhou"
API_URL="$(sed -n 's/^API_URL="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' <<<"$status_env")"
ANON_KEY="$(sed -n 's/^ANON_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' <<<"$status_env")"
MAIL_URL="$(sed -n 's/^\(INBUCKET\|MAILPIT\)_URL="\{0,1\}\([^"]*\)"\{0,1\}$/\2/p' <<<"$status_env" | head -1)"
[[ -n "$API_URL" && -n "$ANON_KEY" ]] || falha "não consegui ler API_URL/ANON_KEY"

# --- Trava anti-produção (a mesma da suíte E2E) antes de qualquer escrita -----------------------
(cd "$RAIZ/apps/web" && VITE_SUPABASE_URL="$API_URL" VITE_SUPABASE_ANON_KEY="$ANON_KEY" node --experimental-strip-types -e '
  import("./e2e-infra/guarda-banco.ts").then(({ verificarBancoE2E }) =>
    verificarBancoE2E({ url: process.env.VITE_SUPABASE_URL, chaveAnon: process.env.VITE_SUPABASE_ANON_KEY }))
    .catch((e) => { console.error(e.message); process.exit(1); });
') || falha "trava anti-produção recusou $API_URL"
[[ "$(docker inspect -f '{{index .Config.Labels "com.supabase.cli.project"}}' "$DB_CONTAINER")" == "$PROJECT_ID" ]] \
  || falha "container $DB_CONTAINER não é da pilha $PROJECT_ID"

psql_local() {
  docker exec -i -e PGOPTIONS="-c app.caderno_permitir_seed=sim" "$DB_CONTAINER" \
    psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q "$@"
}

log "aplicando a massa fictícia…"
psql_local <"$AQUI/seed-caderno.sql"

abrir_gates() {  # $1 = arquivo .gates (um gate por linha; # comenta)
  local lista; lista="$(grep -vE '^\s*(#|$)' "$1" | paste -sd, -)"
  [[ -n "$lista" ]] || return 0
  psql_local -At -v gates="$lista" <"$AQUI/abrir-gates.sql"
}
log "gates da rodada (os que produção já abriu)…"
abrir_gates "$AQUI/jornadas/rodada.gates"
FLAGS_EXTRA=()
IFS=',' read -r -a lista_j <<<"$JORNADAS"
for j in "${lista_j[@]}"; do
  [[ -z "$j" ]] && continue
  [[ -f "$AQUI/jornadas/$j.gates" ]] || falha "jornada desconhecida: $j"
  log "jornada condicional '$j': gates + flags (só nesta pilha)…"
  abrir_gates "$AQUI/jornadas/$j.gates"
  while read -r f; do [[ -n "$f" ]] && FLAGS_EXTRA+=("$f"); done < <(grep -vE '^\s*(#|$)' "$AQUI/jornadas/$j.flags")
done

# --- Ambiente do app: URL/chave locais + flags de produção (netlify.toml) + flags das jornadas ---
ENV_APP="$WORKDIR/app.env"
{
  echo "# gerado por subir-caderno-local.sh em $(date -Iseconds) — pilha LOCAL $PROJECT_ID"
  echo "VITE_SUPABASE_URL=$API_URL"
  echo "VITE_SUPABASE_ANON_KEY=$ANON_KEY"
  (cd "$RAIZ/apps/web" && node --experimental-strip-types -e '
    import("./e2e-infra/flags-producao.ts").then(({ lerFlagsDeProducao }) => {
      for (const [k, v] of Object.entries(lerFlagsDeProducao(process.argv[1]))) console.log(`${k}=${v}`);
    });' "$RAIZ/netlify.toml")
  for f in "${FLAGS_EXTRA[@]}"; do echo "$f=true"; done
} >"$ENV_APP"

if [[ $APP -eq 1 ]]; then
  parar_app
  log "subindo o app em http://127.0.0.1:$PORTA_APP (log em $WORKDIR/app.log)…"
  # As variáveis do processo têm prioridade sobre os .env do Vite: o .env.local de produção não vale aqui.
  # setsid: grupo próprio, parado por parar_app. Os fds de trava do runner são fechados abaixo, para o
  # app (que fica de pé) não segurar a fila da VM nem a trava do projeto depois que o script sai.
  (
    cd "$RAIZ/apps/web"; set -a; . "$ENV_APP"; set +a
    setsid bash -c 'for f in /proc/$$/fd/*; do n=${f##*/}; (( n > 2 )) && eval "exec $n>&-"; done 2>/dev/null
      echo $$ >"$1"; shift; exec "$@"' _ "$WORKDIR/app.pid" \
      pnpm exec vite --host 127.0.0.1 --port "$PORTA_APP" --strictPort </dev/null >"$WORKDIR/app.log" 2>&1 &
  )
fi

cat <<EOF

================ Pilha local do caderno (sso-caderno) ================
API (Supabase local) : $API_URL
E-mails (simulados)  : ${MAIL_URL:-mailpit da pilha} — nada sai da máquina
App                  : $( [[ $APP -eq 1 ]] && echo "http://127.0.0.1:$PORTA_APP" || echo "rode com --app, ou: cd apps/web && set -a && . $ENV_APP && set +a && pnpm exec vite --port $PORTA_APP" )
Jornadas condicionais: ${JORNADAS:-nenhuma (só rodada)}
Senha de todos       : caderno-local-somente   (só vale nesta pilha)

Perfil                  E-mail                                    Escopo
Administrador           caderno-admin@sinergica.invalid           superadmin; todas as capacidades no Cliente A
Gestor PCM              caderno-gestor-pcm@sinergica.invalid      supervisor; capacidades no A e no C, nada no B
Operador PCM            caderno-operador-pcm@sinergica.invalid    colaborador PCM; SEM capacidades sensíveis
Inspetor                caderno-inspetor@sinergica.invalid        colaborador PCM; cadastro no A
Financeiro              caderno-financeiro@sinergica.invalid      colaborador Financeiro; faturável/custo no A
Comercial               caderno-comercial@sinergica.invalid       colaborador Comercial; orçamento no A
Conta a revogar         caderno-revogavel@sinergica.invalid       colaborador PCM leitura (ADM-01)
Síndico Cliente A       caderno-sindico-a@condominio-a.invalid    portal do Cliente A
Síndico Cliente B       caderno-sindico-b@condominio-b.invalid    portal do Cliente B

Mapa caso → dados → perfil: apps/web/e2e-infra/caderno/MAPA.md
Simular retorno do Auvo  : apps/web/e2e-infra/caderno/simular-retorno-auvo.sh "Título" [chamado_id]
Derrubar ao terminar     : apps/web/e2e-infra/caderno/subir-caderno-local.sh --derrubar
======================================================================
EOF
