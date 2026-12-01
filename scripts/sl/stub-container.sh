#!/usr/bin/env bash
# E00-S40 (ADR-1711) — sobe o stub das integrações como CONTAINER na rede Docker de uma pilha local.
#
#   scripts/sl/stub-container.sh <project_id da pilha> [subir|derrubar]
#
# Por que container: o UFW da VM recusa conexão de container para porta do host, então o edge-runtime
# não alcança um stub rodando no host. Na mesma rede da pilha, as Edge Functions chamam
#   INTEGRACOES_STUB_URL=http://sl-stub-<project_id>:57490
# (nome de uma parte só = local; ver _shared/integracao-url.ts). Usa o deno fixado em .tool-versions
# (montado só-leitura) dentro da imagem do edge-runtime, já presente na VM. Memória e CPU limitadas.
# Do host, as chamadas ficam em: docker exec sl-stub-<id> … ou pela porta publicada só em 127.0.0.1.
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$AQUI/../.." && pwd)"
PROJETO="${1:?uso: stub-container.sh <project_id> [subir|derrubar]}"
ACAO="${2:-subir}"
NOME="sl-stub-$PROJETO"
REDE="supabase_network_$PROJETO"
PORTA_HOST="${SL_STUB_PORTA_HOST:-0}"   # 0 = porta livre qualquer em 127.0.0.1
IMAGEM="${SL_STUB_IMAGEM:-public.ecr.aws/supabase/edge-runtime:v1.74.3}"

if [[ "$ACAO" == "derrubar" ]]; then
  docker rm -f "$NOME" >/dev/null 2>&1 || true
  echo "[stub] $NOME removido"
  exit 0
fi
docker network inspect "$REDE" >/dev/null 2>&1 || { echo "[stub] rede $REDE não existe: a pilha $PROJETO está de pé?" >&2; exit 1; }
DENO="$(node "$RAIZ/scripts/sl/ferramentas.mjs" --bin deno)"
[[ -n "$DENO" ]] || { echo "[stub] deno fixado não instalado: node scripts/sl/ferramentas.mjs --instalar" >&2; exit 1; }
docker rm -f "$NOME" >/dev/null 2>&1 || true
docker run -d --name "$NOME" --network "$REDE" \
  --label sl.projeto=sinergica --label sl.stub-de="$PROJETO" \
  --memory 256m --cpus 0.5 --restart no \
  -p "127.0.0.1:${PORTA_HOST}:57490" \
  -v "$DENO:/usr/local/bin/deno:ro" -v "$RAIZ/scripts/sl:/stub:ro" \
  -e DENO_DIR=/tmp/deno -e SL_STUB_CONTAINER=1 \
  --entrypoint /usr/local/bin/deno "$IMAGEM" \
  run --allow-net --allow-env /stub/stub-integracoes.mjs --host 0.0.0.0 --porta 57490 >/dev/null
for _ in $(seq 1 30); do
  porta="$(docker port "$NOME" 57490/tcp 2>/dev/null | head -1 | sed 's/.*://')"
  [[ -n "$porta" ]] && curl -fsS "http://127.0.0.1:$porta/__saude" >/dev/null 2>&1 && break
  sleep 0.5
done
[[ -n "${porta:-}" ]] || { docker logs "$NOME" >&2; echo "[stub] não subiu" >&2; exit 1; }
echo "INTEGRACOES_STUB_URL=http://$NOME:57490"
echo "[stub] no host: http://127.0.0.1:$porta/__calls" >&2
