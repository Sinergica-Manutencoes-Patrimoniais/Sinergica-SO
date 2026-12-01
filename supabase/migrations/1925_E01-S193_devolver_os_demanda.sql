-- E01-S193 (fatia S4a, ADR-1709 / decisão P-04): adiamento sem nova data. A OS em Planejamento que
-- ainda NÃO foi ao Auvo é cancelada com motivo (histórico preservado) e, se o Chamado não tiver
-- outra OS ativa, o Chamado volta a Demanda para ser replanejado depois com uma OS nova.
--
-- * OS com auvo_task_id é recusada (efeito_remoto_exige_reconciliacao, padrão 1832): é o P-06 do
--   T−24 e fica fora desta etapa.
-- * Gate próprio fechado por padrão (sso_devolucao_demanda_gate); capacidades execucao.validar +
--   chamado.escopo.gerir no Cliente; idempotente por request_id; trilha imutável + audit.events.
-- * pcm.operacao_itens: a OS devolvida deixa de esconder o card do Chamado, que reaparece na
--   coluna Demanda. Só OS registradas em sso_devolucoes_os_demanda (vazia em produção): nenhuma
--   outra OS cancelada muda de comportamento.
--
-- Reversão: recriar pcm.operacao_itens como em 1906;
--           drop function pcm.sso_devolver_os_demanda(uuid,uuid,uuid,text);
--           drop table pcm.sso_devolucoes_os_demanda; drop table pcm.sso_devolucao_demanda_gate;

create table pcm.sso_devolucao_demanda_gate(id boolean primary key default true check(id), habilitado boolean not null default false);
insert into pcm.sso_devolucao_demanda_gate(id, habilitado) values (true, false);
alter table pcm.sso_devolucao_demanda_gate enable row level security;
alter table pcm.sso_devolucao_demanda_gate force row level security;
revoke all on pcm.sso_devolucao_demanda_gate from public, anon, authenticated, service_role;

create table pcm.sso_devolucoes_os_demanda(
  request_id uuid primary key,
  ator_id uuid not null references auth.users(id),
  cliente_id uuid not null references pcm.clientes(id),
  os_id uuid not null unique references pcm.ordens_servico(id),
  chamado_id uuid not null references pcm.chamados(id),
  motivo text not null check (length(motivo) between 1 and 2000),
  chamado_voltou_demanda boolean not null,
  payload jsonb not null,
  resultado jsonb not null,
  criado_em timestamptz not null default now()
);
alter table pcm.sso_devolucoes_os_demanda enable row level security;
alter table pcm.sso_devolucoes_os_demanda force row level security;
revoke all on pcm.sso_devolucoes_os_demanda from public, anon, authenticated, service_role;
-- A view pcm.operacao_itens é security_invoker: quem lê a view precisa enxergar a trilha. Leitura
-- só de quem já lê a OS (mesma regra da OS), nunca escrita.
grant select on pcm.sso_devolucoes_os_demanda to authenticated;
create policy sso_devolucoes_os_demanda_leitura on pcm.sso_devolucoes_os_demanda for select to authenticated
  using (exists (select 1 from pcm.ordens_servico o where o.id = os_id));
create trigger sso_devolucao_os_demanda_imutavel before update or delete on pcm.sso_devolucoes_os_demanda
  for each row execute function pcm.sso_proteger_conferencia_levantamento();

create function pcm.sso_devolver_os_demanda(p_request_id uuid, p_cliente_id uuid, p_os_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_ator uuid := auth.uid();
  v_motivo text := nullif(btrim(p_motivo), '');
  v_payload jsonb;
  v_anterior pcm.sso_devolucoes_os_demanda%rowtype;
  v_os pcm.ordens_servico%rowtype;
  v_chamado pcm.chamados%rowtype;
  v_outras integer;
  v_voltou boolean;
  v_resultado jsonb;
begin
  if not coalesce((select habilitado from pcm.sso_devolucao_demanda_gate where id), false) then
    raise exception 'devolucao_demanda_bloqueada' using errcode = '55000';
  end if;
  if v_ator is null or p_request_id is null or p_cliente_id is null or p_os_id is null
    or v_motivo is null or length(v_motivo) > 2000 then
    raise exception 'pedido_invalido' using errcode = '22023';
  end if;
  if config.sso_autorizar_acao('execucao.validar', p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir', p_cliente_id) is distinct from true then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  v_payload := jsonb_build_object('clienteId', p_cliente_id, 'osId', p_os_id, 'motivo', v_motivo);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('devolucao-os-demanda:' || p_request_id::text, 0));
  select * into v_anterior from pcm.sso_devolucoes_os_demanda where request_id = p_request_id;
  if found then
    if v_anterior.ator_id is distinct from v_ator or v_anterior.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_anterior.resultado;
  end if;

  select * into v_os from pcm.ordens_servico
    where id = p_os_id and client_id = p_cliente_id and deleted_at is null for update;
  if not found then raise exception 'os_indisponivel' using errcode = '42501'; end if;
  if v_os.auvo_task_id is not null then
    raise exception 'efeito_remoto_exige_reconciliacao' using errcode = '23514',
      hint = 'A OS já tem tarefa no Auvo: reconcilie antes de devolver (P-06 do T−24).';
  end if;
  if v_os.status <> 'planejamento' or v_os.chamado_id is null then
    raise exception 'os_fora_de_planejamento' using errcode = '23514';
  end if;
  select * into v_chamado from pcm.chamados
    where id = v_os.chamado_id and cliente_id = p_cliente_id and deleted_at is null for update;
  if not found or v_chamado.status not in ('aberto', 'convertido_os') then
    raise exception 'chamado_indisponivel' using errcode = '23514';
  end if;

  update pcm.ordens_servico set status = 'cancelado', updated_at = now(), updated_by = v_ator where id = v_os.id;
  select count(*) into v_outras from pcm.ordens_servico o
    where o.chamado_id = v_chamado.id and o.id <> v_os.id and o.deleted_at is null
      and o.status not in ('finalizado', 'cancelado');
  v_voltou := v_outras = 0;
  if v_voltou then
    update pcm.chamados set status = 'demanda', updated_at = now(), updated_by = v_ator where id = v_chamado.id;
  end if;

  v_resultado := jsonb_build_object('requestId', p_request_id, 'osId', v_os.id, 'osStatus', 'cancelado',
    'chamadoId', v_chamado.id, 'chamadoStatus', case when v_voltou then 'demanda' else v_chamado.status end,
    'chamadoVoltouDemanda', v_voltou, 'envioAuvo', false);
  insert into pcm.sso_devolucoes_os_demanda(request_id, ator_id, cliente_id, os_id, chamado_id, motivo, chamado_voltou_demanda, payload, resultado)
    values (p_request_id, v_ator, p_cliente_id, v_os.id, v_chamado.id, v_motivo, v_voltou, v_payload, v_resultado);
  insert into audit.events(actor_id, action, entity, entity_id, payload)
    values (v_ator, 'os.devolvida_demanda', 'ordens_servico', v_os.id, v_resultado || jsonb_build_object('motivo', v_motivo));
  return v_resultado;
end;
$$;
revoke all on function pcm.sso_devolver_os_demanda(uuid, uuid, uuid, text) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_devolver_os_demanda(uuid, uuid, uuid, text) to authenticated;
comment on function pcm.sso_devolver_os_demanda(uuid, uuid, uuid, text) is
  'E01-S193 S4a (P-04): OS em Planejamento sem Auvo é cancelada com motivo e o Chamado volta a Demanda se não houver outra OS ativa.';

create or replace view pcm.operacao_itens
with (security_invoker = on) as
select
  o.id::text as item_id, 'ordem_servico'::text as item_tipo,
  o.id as ordem_servico_id, o.chamado_id, o.client_id as cliente_id,
  c.nome as cliente_nome, o.numero, o.titulo, o.categoria, o.origem,
  o.status, o.prioridade, o.gravidade, o.urgencia, o.tendencia,
  o.dor_cliente, o.score_pcm, o.origem_inspecao_item_id, o.auvo_task_id,
  o.auvo_sync_status, o.auvo_sync_error, o.created_at,
  o.tecnico_funcionario_id, f.nome as tecnico_nome, o.data_agendada,
  o.check_in_at, o.check_out_at, o.tipo_os, o.pmoc_schedule_id,
  o.auvo_detalhes ->> 'orientacao' as orientacao,
  -- Coluna introduzida por 1858 (E01-S192). `create or replace view` NÃO pode remover coluna
  -- existente (42P16) — omiti-la aqui fazia esta migration falhar inteira no deploy.
  o.ocorrencia_preventiva_id
from pcm.ordens_servico o
join pcm.clientes c on c.id = o.client_id
left join pcm.funcionarios f on f.id = o.tecnico_funcionario_id
where o.deleted_at is null
  and pcm.normalizar_titulo_ponto_visita(o.titulo) not in ('inicio visita', 'fim visita')
union all
select
  'chamado-aberto:' || ch.id::text as item_id, 'chamado_aberto'::text as item_tipo,
  null::uuid as ordem_servico_id, ch.id as chamado_id, ch.cliente_id,
  c.nome as cliente_nome, ch.numero, ch.titulo, 'corretiva'::text as categoria,
  ch.origem, ch.status as status, 'normal'::text as prioridade,
  null::int as gravidade, null::int as urgencia, null::int as tendencia,
  null::int as dor_cliente, 0::int as score_pcm, null::uuid as origem_inspecao_item_id,
  null::bigint as auvo_task_id, null::text as auvo_sync_status,
  null::text as auvo_sync_error, ch.created_at, null::uuid as tecnico_funcionario_id,
  null::text as tecnico_nome, null::timestamptz as data_agendada,
  null::timestamptz as check_in_at, null::timestamptz as check_out_at,
  null::text as tipo_os, null::uuid as pmoc_schedule_id, null::text as orientacao,
  null::uuid as ocorrencia_preventiva_id
from pcm.chamados ch
join pcm.clientes c on c.id = ch.cliente_id
where ch.deleted_at is null
  and ch.status in ('aberto', 'demanda')
  and not exists (
    select 1 from pcm.ordens_servico vinculada
    where vinculada.client_id = ch.cliente_id
      and vinculada.deleted_at is null
      and pcm.normalizar_titulo_ponto_visita(vinculada.titulo) not in ('inicio visita', 'fim visita')
      -- E01-S193 S4a: a OS devolvida a Demanda (cancelada por sso_devolver_os_demanda) não esconde
      -- o card do Chamado, que volta à coluna Demanda. Só as registradas na tabela de devoluções:
      -- nenhuma outra OS cancelada muda de comportamento.
      and not exists (select 1 from pcm.sso_devolucoes_os_demanda d where d.os_id = vinculada.id)
      and (
        vinculada.chamado_id = ch.id
        or (
          vinculada.id = ch.ordem_servico_id and vinculada.chamado_id is null
          and not exists (
            select 1 from pcm.chamados outro
            where outro.id <> ch.id and outro.cliente_id = ch.cliente_id
              and outro.deleted_at is null and outro.ordem_servico_id = vinculada.id
          )
        )
      )
  );
