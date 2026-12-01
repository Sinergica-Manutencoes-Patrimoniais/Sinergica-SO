#!/usr/bin/env bash
# E01-S188: ensaio LOCAL dos scripts de massa do caderno. Nunca aponte para produção.
# Uso: E01-S188_massa_caderno_ensaio.sh <container_db_local>
# Pré-requisito: banco local RECÉM-ZERADO com todas as migrations (supabase db reset). O ensaio
# assume estado inicial vazio (ids fixos nunca usados); numa segunda rodada no mesmo banco os
# passos divergem por desenho (massa_revertida).
set -uo pipefail
DB="${1:?container do banco local}"
AQUI="$(cd "$(dirname "$0")" && pwd)"
ROLLOUT="$AQUI/../manual-rollout"
PSQL=(docker exec -i "$DB" psql -U postgres -v ON_ERROR_STOP=1 -q)
GESTOR='gestor-pcm@massa-caderno.invalid'
SEMCAP='superadmin-sem-concessao@massa-caderno.invalid'
LEITOR='leitor-pcm@massa-caderno.invalid'

preparar() { # $1 arquivo, $2 email, $3 autorizada
  sed -e "s/massa_caderno_ator_email = 'PREENCHER'/massa_caderno_ator_email = '$2'/" \
      -e "s/massa_caderno_autorizada = 'nao'/massa_caderno_autorizada = '$3'/" \
      -e "s/massa_caderno_sindico_email = ''/massa_caderno_sindico_email = '${SINDICO:-}'/" "$1"
}
rodar() { # titulo, arquivo, email, autorizada, esperado(ok|erro:<texto>)
  local titulo="$1" saida rc
  saida="$(preparar "$2" "$3" "$4" | "${PSQL[@]}" 2>&1)"; rc=$?
  echo "### $titulo (rc=$rc)"; echo "$saida" | grep -E "NOTICE|ERROR|OS |Chamado " | sed 's/^/    /'
  case "$5" in
    ok) [ $rc -eq 0 ] && echo "    => PASSOU" || { echo "    => FALHOU (esperava sucesso)"; FALHAS=$((FALHAS+1)); } ;;
    erro:*) if [ $rc -ne 0 ] && grep -q "${5#erro:}" <<<"$saida"; then echo "    => PASSOU (recusou pelo motivo certo)"; else echo "    => FALHOU (esperava ${5#erro:})"; FALHAS=$((FALHAS+1)); fi ;;
  esac
}
sql() { "${PSQL[@]}" -At -c "$1" 2>&1; }
contar() { sql "select (select count(*) from pcm.ordens_servico where id::text like 'cade2026%' and deleted_at is null)||' OS, '||(select count(*) from pcm.chamados where id::text like 'cade2026%' and deleted_at is null)||' Chamados vivos, outbox='||(select count(*) from pcm.auvo_sync_outbox)||', notificações da massa='||(select count(*) from pcm.portal_notificacoes where referencia_id::text like 'cade2026%')"; }
como() { # executa SQL como usuário (uid) com claims do hook
  "${PSQL[@]}" -At 2>&1 <<SQL
begin;
select set_config('request.jwt.claims', (config.custom_access_token_hook(jsonb_build_object('user_id','$1','claims',jsonb_build_object('sub','$1','role','authenticated','aud','authenticated')))->'claims')::text, true);
set local role authenticated;
$2
commit;
SQL
}
FALHAS=0

echo "== fixture local"; (echo "set sso.massa_caderno_fixture_local='sim';"; cat "$AQUI/E01-S188_massa_caderno_fixture.sql") | "${PSQL[@]}" >/dev/null 2>&1 || { echo "fixture falhou"; exit 1; }
echo "estado inicial: $(contar)"

echo; echo "== CONTRAPROVAS (guardas) — nada pode ser criado"
rodar "arquivo como está (PREENCHER/nao)" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" PREENCHER nao erro:massa_caderno_nao_autorizada
rodar "autorizado sem ator" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" PREENCHER sim erro:ator_nao_informado
rodar "ator inexistente" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" ninguem@massa-caderno.invalid sim erro:ator_inexistente
rodar "colaborador pcm:leitura" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$LEITOR" sim erro:ator_sem_escrita_pcm
rodar "superadmin sem execucao.validar" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$SEMCAP" sim erro:ator_sem_execucao_validar_no_escritorio
sql "insert into pcm.clientes (id,nome,tipo,status_comercial,ativo,created_by) values ('f1c00000-0000-4000-8000-0000000000c9','Sinérgica - Escritório','cliente','ativo',true,'f1c00000-0000-4000-8000-000000000001') on conflict (id) do update set deleted_at=null, ativo=true" >/dev/null
rodar "dois clientes 'Sinérgica - Escritório'" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim erro:cliente_escritorio_ambiguo_ou_ausente
sql "update pcm.clientes set deleted_at=now() where id='f1c00000-0000-4000-8000-0000000000c9'" >/dev/null
echo "    (cliente duplicado removido)"
# Quebra de propósito: um gatilho que enfileira a OS no Auvo. O script tem de abortar e não deixar nada.
sql "create function public.e01s188_contraprova_auvo() returns trigger language plpgsql security definer set search_path='' as \$\$ begin insert into pcm.auvo_sync_outbox(entity,row_id,op) values ('ordens_servico',new.id,'create'); return new; end \$\$; create trigger zz_contraprova_auvo after insert on pcm.ordens_servico for each row execute function public.e01s188_contraprova_auvo();" | tail -1
rodar "gatilho que enfileira no Auvo (quebra proposital)" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim erro:outbox_auvo_alterado
sql "drop trigger zz_contraprova_auvo on pcm.ordens_servico; drop function public.e01s188_contraprova_auvo();" | tail -1
# Escritório com conta de Portal de outra pessoa: as notificações iriam por e-mail a ela.
criar_sindico() { sql "insert into auth.users (id,instance_id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change,email_change_token_current,phone_change,phone_change_token,reauthentication_token) values ('$1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','$2','',now(),'{}','{}',now(),now(),'','','','','','','','') on conflict do nothing; select config.provisionar_usuario('$1','cliente-sindico','Síndico (fixture)'); insert into config.usuario_cliente(user_id,cliente_id,created_by) values ('$1','f1c00000-0000-4000-8000-0000000000c1','f1c00000-0000-4000-8000-000000000001') on conflict do nothing;" >/dev/null; }
criar_sindico f1c00000-0000-4000-8000-000000000004 sindico-real@massa-caderno.invalid
rodar "Escritório já tem Portal de outra pessoa" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim erro:escritorio_tem_acesso_portal_nao_declarado
SINDICO=outro@massa-caderno.invalid rodar "idem, informando e-mail diferente" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim erro:escritorio_tem_acesso_portal_nao_declarado
sql "delete from config.usuario_cliente where user_id='f1c00000-0000-4000-8000-000000000004'" >/dev/null
echo "    (vínculo do síndico 'real' removido)"
echo "depois das contraprovas: $(contar)"

echo; echo "== CAMINHO FELIZ"
rodar "aplicar" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim ok
echo "depois de aplicar: $(contar)"
echo "auvo_task_id preenchido: $(sql "select count(*) from pcm.ordens_servico where id::text like 'cade2026%' and auvo_task_id is not null")"
echo "eventos de status: $(sql "select string_agg(coalesce(status_anterior,'∅')||'>'||status_novo, ' ' order by created_at) from pcm.os_status_eventos where ordem_servico_id='cade2026-1201-4000-8000-0000000000b1'")"
rodar "aplicar de novo (idempotência)" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim ok
echo "depois de reaplicar: $(contar)"

echo; echo "== SIMULAÇÃO DOS CASOS (regras do servidor)"
G=f1c00000-0000-4000-8000-000000000001
echo "V-103 mover OS finalizada para Planejamento: $(como $G "select erro from pcm.fn_operacao_alterar_status_lote(array['cade2026-1201-4000-8000-0000000000b1'::uuid],'planejamento');" | grep -v '^$' | grep -v set_config | tail -1)"
echo "V-104 superadmin sem concessão finaliza OS B: $(como f1c00000-0000-4000-8000-000000000002 "select erro from pcm.fn_operacao_alterar_status_lote(array['cade2026-1201-4000-8000-0000000000b2'::uuid],'finalizado');" | tail -1)"
# Síndico de teste (só local): vínculo como a Edge Function config-gerenciar-usuario faria.
criar_sindico f1c00000-0000-4000-8000-000000000005 sindico-teste@massa-caderno.invalid
SI=f1c00000-0000-4000-8000-000000000005
echo "V-601 síndico vê OS da massa: $(como $SI "select string_agg(status, ',' order by status) from pcm.ordens_servico where id::text like 'cade2026%';" | tail -1)"
echo "V-604 síndico avalia OS finalizada: $(como $SI "insert into pcm.portal_satisfacao(cliente_id,ordem_servico_id,csat,nps,comentario,created_by) values ('f1c00000-0000-4000-8000-0000000000c1','cade2026-1201-4000-8000-0000000000b1',4,8,'[TESTE CADERNO 12/2026]',auth.uid()) returning 'aceita';" | grep -E 'aceita|ERROR' | tail -1)"
echo "V-604 segunda avaliação da mesma OS: $(como $SI "insert into pcm.portal_satisfacao(cliente_id,ordem_servico_id,csat,nps,comentario,created_by) values ('f1c00000-0000-4000-8000-0000000000c1','cade2026-1201-4000-8000-0000000000b1',5,9,'x',auth.uid()) returning 'aceita';" | grep -E 'aceita|ERROR' | tail -1)"
echo "V-605 síndico avalia OS em Validação PCM: $(como $SI "insert into pcm.portal_satisfacao(cliente_id,ordem_servico_id,csat,nps,comentario,created_by) values ('f1c00000-0000-4000-8000-0000000000c1','cade2026-1201-4000-8000-0000000000b2',4,8,'x',auth.uid()) returning 'aceita';" | grep -E 'aceita|ERROR' | tail -1)"
echo "V-104 gestor com concessão finaliza OS B: $(como $G "select sucesso from pcm.fn_operacao_alterar_status_lote(array['cade2026-1201-4000-8000-0000000000b2'::uuid],'finalizado');" | tail -1)"
echo "V-601 síndico vê notificações da massa: $(como $SI "select count(*) from pcm.portal_notificacoes where referencia_id::text like 'cade2026%';" | tail -1)"
SINDICO=sindico-teste@massa-caderno.invalid rodar "aplicar depois dos testes (não recria nem mexe)" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim ok

echo; echo "== REVERSÃO"
rodar "reverter sem autorização" "$ROLLOUT/E01-S188-massa-caderno-reverter.sql" "$GESTOR" nao erro:massa_caderno_nao_autorizada
rodar "reverter com colaborador pcm:leitura" "$ROLLOUT/E01-S188-massa-caderno-reverter.sql" "$LEITOR" sim erro:ator_sem_escrita_pcm
rodar "reverter" "$ROLLOUT/E01-S188-massa-caderno-reverter.sql" "$GESTOR" sim ok
echo "depois de reverter: $(contar)"
# Mesma consulta do Portal (supabase-portal-adapter.ts:87-95): sem filtro de deleted_at.
echo "ACHADO pré-existente: síndico, pela consulta do Portal, ainda vê OS/Chamados da massa apagados: $(como $SI "select (select count(*) from pcm.ordens_servico where id::text like 'cade2026%')||' OS, '||(select count(*) from pcm.chamados where id::text like 'cade2026%')||' Chamados';" | tail -1)"
rodar "reverter de novo (idempotência)" "$ROLLOUT/E01-S188-massa-caderno-reverter.sql" "$GESTOR" sim ok
rodar "aplicar depois de revertida" "$ROLLOUT/E01-S188-massa-caderno-aplicar.sql" "$GESTOR" sim erro:massa_revertida

echo; [ "$FALHAS" -eq 0 ] && echo "RESULTADO: todos os passos como esperado" || echo "RESULTADO: $FALHAS passo(s) fora do esperado"
exit "$FALHAS"
