#!/usr/bin/env bash
# E01-S193 S4b (ADR-1710) — prova de concorrência com DUAS sessões: o trigger
# sso_conferir_legado_ciclo_backlog trava o vínculo ativo em FOR SHARE, e a devolução
# (UPDATE de devolvida_em → FOR NO KEY UPDATE) ESPERA o insert do ciclo terminar.
# Contraprova: a mesma linha travada em FOR KEY SHARE NÃO bloqueia o UPDATE (por isso a troca).
#
# Só em banco LOCAL descartável (grava e apaga uma linha fictícia). Uso, com a pilha de pé:
#   scripts/sl/run --nivel c -- supabase/tests/manual_E01-S193_concorrencia_ciclo_devolucao.sh supabase_db_<project_id>
# A linha fictícia entra com session_replication_role=replica (sem as FKs, que exigiriam a cadeia
# inteira); para o trigger disparar nesse modo ele é posto em ENABLE ALWAYS durante a prova e
# volta a ENABLE no fim.
set -euo pipefail
CONTAINER="${1:?uso: $0 supabase_db_<project_id>}"
[[ "$CONTAINER" == supabase_db_* ]] || { echo "recusado: só container local supabase_db_*" >&2; exit 2; }
psql_() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qAt "$@"; }

P=19349000-0000-4000-8000-000000000001
ATOR=19349000-0000-4000-8000-000000000002
falhou=0

psql_ <<SQL
set session_replication_role = replica;
insert into pcm.sso_backlog_parcelas(pendencia_id, parcela_id, composicao_id, chamado_id, cliente_id, ator_id, request_id, payload)
values ('$P', gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), '$ATOR', gen_random_uuid(), '{}');
alter table pcm.sso_ciclos_backlog enable always trigger sso_conferir_legado_ciclo_backlog;
SQL

limpar() {
  psql_ <<SQL || true
set session_replication_role = replica;
delete from pcm.sso_backlog_parcelas where pendencia_id = '$P';
alter table pcm.sso_ciclos_backlog enable trigger sso_conferir_legado_ciclo_backlog;
SQL
}
trap limpar EXIT

# Espera a sessão A chegar ao pg_sleep (já com a trava), sem depender de tempo fixo.
esperar_a() {
  for _ in $(seq 1 60); do
    [[ "$(psql_ -c "select count(*) from pg_stat_activity where state = 'active' and query like '%pg_sleep(8)%' and pid <> pg_backend_pid()")" == 1 ]] && return 0
    sleep 0.5
  done
  echo "sessão A não chegou ao pg_sleep" >&2; return 1
}

# Sessão B: a devolução, com lock_timeout curto. Imprime BLOQUEOU ou PASSOU; sempre desfaz.
devolver() {
  local saida
  # Captura antes do grep: com pipefail, o exit do psql derrubaria o pipeline e mascararia o resultado.
  saida="$(psql_ <<SQL 2>&1 || true
set session_replication_role = replica;
set lock_timeout = '1500ms';
begin;
update pcm.sso_backlog_parcelas set devolvida_em = now(), devolvida_por = '$ATOR',
  devolucao_motivo = 'prova', devolucao_request_id = gen_random_uuid()
  where pendencia_id = '$P' and devolvida_em is null;
rollback;
SQL
)"
  if grep -q "lock timeout" <<<"$saida"; then echo BLOQUEOU; else echo PASSOU; fi
}

# 1) Sessão A insere o ciclo (o trigger trava o vínculo em FOR SHARE) e segura a transação.
psql_ <<SQL &
set session_replication_role = replica;
begin;
insert into pcm.sso_ciclos_backlog(id, pendencia_id, cliente_id, composicao_id, chamado_id, parcela_id, legado_pendencia_id, estado)
  select gen_random_uuid(), pendencia_id, cliente_id, composicao_id, chamado_id, parcela_id, pendencia_id, 'concluido'
  from pcm.sso_backlog_parcelas where pendencia_id = '$P';
select pg_sleep(8);
rollback;
SQL
esperar_a
r1=$(devolver); wait
echo "trigger (FOR SHARE) + devolução concorrente: $r1 (esperado BLOQUEOU)"
[[ "$r1" == BLOQUEOU ]] || falhou=1

# 2) Contraprova: a mesma linha em FOR KEY SHARE (o que o trigger fazia antes) não bloqueia.
psql_ <<SQL &
begin;
select 1 from pcm.sso_backlog_parcelas where pendencia_id = '$P' for key share;
select pg_sleep(8);
rollback;
SQL
esperar_a
r2=$(devolver); wait
echo "FOR KEY SHARE + devolução concorrente: $r2 (esperado PASSOU — não serializa)"
[[ "$r2" == PASSOU ]] || falhou=1

[[ $falhou -eq 0 ]] && echo "OK: FOR SHARE serializa ciclo × devolução; FOR KEY SHARE não." || { echo "FALHOU" >&2; exit 1; }
