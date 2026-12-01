-- E01-S188 · Reverte a massa de E01-S188-massa-caderno-aplicar.sql.
-- Soft delete (deleted_at) das 2 OS e dos 2 Chamados de ids fixos, como o ATOR autenticado
-- (policy ordens_servico_update / chamados_update; não há policy de DELETE nessas tabelas e nenhuma
-- tela apaga OS ou Chamado). Some das listas, Kanban e Portal, que filtram deleted_at is null.
--
-- NÃO desfaz (por desenho, append-only ou fora do script):
--   - números CH-XXXX consumidos de fn_proximo_numero_chamado;
--   - pcm.os_status_eventos, pcm.chamados_eventos e audit.* (histórico);
--   - (desfaz sim) as notificações do Portal geradas pela massa: apagadas como postgres, só as de
--     referencia_id = ids fixos e cliente Escritório (não têm policy de DELETE para usuário);
--   - avaliação do V-604 em pcm.portal_satisfacao (fica presa a uma OS apagada; o script só conta);
--   - Chamado aberto pelo síndico no V-603 e a conta de síndico (ver LEIAME).
--
-- IDEMPOTENTE: o que já está apagado fica como está. Aborta se algum id fixo existir com
-- cliente ou título diferente do esperado (não apaga o que não é da massa).
--
-- COMO RODAR: igual ao aplicar (PREENCHER o e-mail do ator, autorizada = sim). Basta pcm:escrita
-- ou superadmin; não exige execucao.validar.

begin;
set local sso.massa_caderno_ator_email = 'PREENCHER';
set local sso.massa_caderno_autorizada = 'nao';

do $reverter$
declare
  c_cliente_nome constant text := 'Sinérgica - Escritório';
  c_chamados constant uuid[] := array['cade2026-1201-4000-8000-0000000000a1','cade2026-1201-4000-8000-0000000000a2']::uuid[];
  c_ordens constant uuid[] := array['cade2026-1201-4000-8000-0000000000b1','cade2026-1201-4000-8000-0000000000b2']::uuid[];
  v_email text := current_setting('sso.massa_caderno_ator_email', true);
  v_ator uuid;
  v_papel text;
  v_cliente uuid;
  v_n int;
  v_claims jsonb;
  v_avaliacoes int;
  v_notif int;
begin
  if current_setting('sso.massa_caderno_autorizada', true) is distinct from 'sim' then
    raise exception 'massa_caderno_nao_autorizada: troque sso.massa_caderno_autorizada para sim';
  end if;
  if v_email is null or v_email = '' or v_email = 'PREENCHER' then
    raise exception 'ator_nao_informado: preencha sso.massa_caderno_ator_email';
  end if;
  select u.id into v_ator from auth.users u where lower(u.email) = lower(v_email);
  if v_ator is null then raise exception 'ator_inexistente: %', v_email; end if;
  select cu.papel into v_papel from config.usuarios cu where cu.user_id = v_ator and cu.ativo;
  if v_papel is null or v_papel = 'cliente-sindico' then raise exception 'ator_invalido'; end if;

  select count(*), min(c.id::text)::uuid into v_n, v_cliente
    from pcm.clientes c where c.nome = c_cliente_nome and c.deleted_at is null;
  if v_n <> 1 then raise exception 'cliente_escritorio_ambiguo_ou_ausente: %', v_n; end if;

  -- Só toca o que é da massa: mesmo cliente e título marcado.
  if exists (select 1 from pcm.ordens_servico o where o.id = any(c_ordens)
               and (o.client_id <> v_cliente or o.titulo not like '[TESTE CADERNO]%' or o.auvo_task_id is not null))
     or exists (select 1 from pcm.chamados c where c.id = any(c_chamados)
               and (c.cliente_id <> v_cliente or c.titulo not like '[TESTE CADERNO]%')) then
    raise exception 'massa_divergente: id fixo com cliente/título inesperado ou OS com tarefa Auvo; nada apagado';
  end if;
  select count(*) into v_n from (
    select id from pcm.ordens_servico where id = any(c_ordens) and deleted_at is null
    union all select id from pcm.chamados where id = any(c_chamados) and deleted_at is null) x;
  if v_n = 0 then
    raise notice 'nada_a_reverter: massa ausente ou já revertida';
    return;
  end if;
  select count(*) into v_avaliacoes from pcm.portal_satisfacao where ordem_servico_id = any(c_ordens);

  v_claims := config.custom_access_token_hook(jsonb_build_object(
    'user_id', v_ator,
    'claims', jsonb_build_object('sub', v_ator, 'role', 'authenticated', 'aud', 'authenticated', 'email', v_email)
  )) -> 'claims';
  perform set_config('request.jwt.claims', v_claims::text, true);
  execute 'set local role authenticated';

  if not (auth.jwt() ->> 'user_role' = 'superadmin' or auth.jwt() -> 'user_modulos' ->> 'pcm' = 'escrita') then
    raise exception 'ator_sem_escrita_pcm: papel %', v_papel;
  end if;

  update pcm.ordens_servico set deleted_at = now(), updated_at = now(), updated_by = v_ator
    where id = any(c_ordens) and deleted_at is null;
  get diagnostics v_n = row_count;
  raise notice 'OS apagadas (soft delete): %', v_n;
  update pcm.chamados set deleted_at = now(), updated_at = now(), updated_by = v_ator
    where id = any(c_chamados) and deleted_at is null;
  get diagnostics v_n = row_count;
  raise notice 'Chamados apagados (soft delete): %', v_n;
  raise notice 'Avaliações do Portal presas às OS da massa (mantidas): %', v_avaliacoes;

  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);

  delete from pcm.portal_notificacoes n
    where n.cliente_id = v_cliente and n.referencia_id = any(c_ordens || c_chamados)
      and n.referencia_tipo in ('os_status_eventos', 'chamados_eventos');
  get diagnostics v_notif = row_count;
  raise notice 'Notificações do Portal da massa apagadas: %', v_notif;

  if exists (select 1 from pcm.ordens_servico where id = any(c_ordens) and deleted_at is null)
     or exists (select 1 from pcm.chamados where id = any(c_chamados) and deleted_at is null) then
    raise exception 'reversao_incompleta: algum registro não foi apagado (RLS?); abortado';
  end if;
end
$reverter$;

select 'OS' as registro, o.numero, o.status, o.titulo, o.id, o.deleted_at
  from pcm.ordens_servico o where o.id in ('cade2026-1201-4000-8000-0000000000b1', 'cade2026-1201-4000-8000-0000000000b2')
union all
select 'Chamado', c.numero, c.status, c.titulo, c.id, c.deleted_at
  from pcm.chamados c where c.id in ('cade2026-1201-4000-8000-0000000000a1', 'cade2026-1201-4000-8000-0000000000a2')
order by 1, 2;

commit;
