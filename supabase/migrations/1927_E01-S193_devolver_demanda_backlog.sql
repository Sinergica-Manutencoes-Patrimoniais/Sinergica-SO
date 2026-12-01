-- E01-S193 (fatia S4b / T6, ADR-1710): devolver ao Backlog o escopo de um Chamado em Demanda.
-- Caminho A (decidido em 01/12/2026): a Pendência volta ao Item de Backlog ORIGINAL (BKL-02, I-3).
--
-- * Liberação PARCIAL (1923): a composição liberada é o destino de uma divisão (0895); as
--   Pendências voltam para a ORIGEM da divisão, se ela ainda estiver no Backlog (sem vínculo de
--   Chamado). Liberação INTEGRAL, ou origem já liberada: as Pendências vão para uma composição
--   SUCESSORA do Item original (mesmo Cliente e ativo, GUTD copiado, composicao_original_id = raiz
--   do Item). A composição liberada fica histórica, com o vínculo ao Chamado cancelado (I-4).
--   Nenhuma PK imutável (sso_backlog_chamado_vinculos, sso_promocoes_backlog) é tocada.
-- * sso_backlog_parcelas ganha a marca de devolução (devolvida_em/por, motivo, request_id). A
--   exclusividade "uma parcela ativa por Pendência" passa a ser índice único PARCIAL
--   (devolvida_em is null); a FK de sso_ciclos_backlog.legado_pendencia_id, que dependia do unique
--   total, vira trigger que exige vínculo ATIVO. Linha de sso_backlog_parcelas nunca é apagada nem
--   alterada fora da devolução (trigger).
-- * Checagens de exclusividade reescritas para ignorar parcela devolvida (create or replace, só a
--   condição muda): 0444, 0583, 0643, 0646, 0653 (2), 0895, 0898, 1106, 0656; e as prévias de
--   devolução por ciclo (0446, 0606, 1125) deixam de oferecer parcela devolvida. As checagens por
--   parcela_id ficam como estão de propósito: a parcela devolvida pertence a um Chamado cancelado e
--   continua consumida (1830/1832 recusam devolvê-la de novo; 1197/1216/1217 recusam OS direta).
-- * Devolução atômica: Chamado em Demanda → parcelas devolvidas → Pendências de volta ao Item →
--   Chamado cancelado com motivo devolvido_backlog. Recusada com OS não cancelada no Chamado
--   (regra da S4a), escopo atendido, parcela sem origem no Backlog ou ciclo de Backlog existente.
-- * Gate próprio fechado (sso_devolucao_demanda_backlog_gate); capacidades execucao.validar +
--   chamado.escopo.gerir + chamado.encerrar + backlog.promover (as duas últimas com concessão
--   individual); revisão esperada do Chamado; idempotente por request_id; trilha + audit.events.
--
-- Reversão (só segura com a trilha vazia, ou seja, gate nunca aberto em produção):
--   drop function pcm.sso_devolver_demanda_backlog(uuid,uuid,uuid,bigint,text);
--   drop function pcm.sso_item_backlog_composicao(uuid,uuid); drop function pcm.sso_raiz_item_backlog(uuid);
--   recriar as 14 funções reescritas a partir das migrations citadas acima;
--   drop trigger sso_conferir_legado_ciclo_backlog on pcm.sso_ciclos_backlog;
--   drop trigger sso_proteger_backlog_parcela on pcm.sso_backlog_parcelas;
--   drop index pcm.sso_backlog_parcelas_pendencia_ativa;
--   alter table pcm.sso_backlog_parcelas add constraint sso_backlog_parcelas_pendencia_id_key unique (pendencia_id);
--   alter table pcm.sso_ciclos_backlog add constraint sso_ciclos_backlog_legado_pendencia_id_fkey
--     foreign key (legado_pendencia_id) references pcm.sso_backlog_parcelas(pendencia_id);
--   drop table pcm.sso_devolucoes_demanda_backlog; drop table pcm.sso_devolucao_demanda_backlog_gate;
--   alter table pcm.sso_backlog_parcelas drop constraint sso_backlog_parcelas_devolucao_completa,
--     drop constraint sso_backlog_parcelas_devolvida_por_fkey,
--     drop column devolvida_em, drop column devolvida_por, drop column devolucao_motivo, drop column devolucao_request_id;
--   alter table pcm.sso_backlog_composicoes drop column composicao_original_id;

-- 1) Marca de devolução e linhagem do Item (aditivas). Colunas novas nascem nulas em todas as
-- linhas: as constraints entram NOT VALID (sem varrer a tabela nem travar escrita, Squawk) e valem
-- para toda escrita nova; as linhas antigas já as satisfazem por serem nulas.
alter table pcm.sso_backlog_parcelas
  add column devolvida_em timestamptz,
  add column devolvida_por uuid,
  add column devolucao_motivo text,
  add column devolucao_request_id uuid;
alter table pcm.sso_backlog_parcelas
  add constraint sso_backlog_parcelas_devolvida_por_fkey foreign key (devolvida_por) references auth.users(id) not valid;
alter table pcm.sso_backlog_parcelas
  add constraint sso_backlog_parcelas_devolucao_completa check (
    (devolvida_em is null and devolvida_por is null and devolucao_motivo is null and devolucao_request_id is null)
    or (devolvida_em is not null and devolvida_por is not null and devolucao_request_id is not null
        and length(btrim(devolucao_motivo)) between 1 and 2000)
  ) not valid;
alter table pcm.sso_backlog_composicoes add column composicao_original_id uuid;
alter table pcm.sso_backlog_composicoes
  add constraint sso_backlog_composicoes_original_fkey foreign key (composicao_original_id)
  references pcm.sso_backlog_composicoes(id) not valid;
comment on column pcm.sso_backlog_composicoes.composicao_original_id is
  'E01-S193 S4b: composição sucessora criada por devolução de Demanda; aponta para a RAIZ do Item de Backlog original (mesmo Item na tela).';

-- 2) Exclusividade parcial + FK de ciclos virando trigger. Num bloco só (atomicidade, FR-006).
do $$
begin
  alter table pcm.sso_ciclos_backlog drop constraint sso_ciclos_backlog_legado_pendencia_id_fkey;
  alter table pcm.sso_backlog_parcelas drop constraint sso_backlog_parcelas_pendencia_id_key;
  create unique index sso_backlog_parcelas_pendencia_ativa on pcm.sso_backlog_parcelas(pendencia_id)
    where devolvida_em is null;
end $$;

create function pcm.sso_conferir_legado_ciclo_backlog() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.legado_pendencia_id is null then return new; end if;
  -- FOR SHARE (não FOR KEY SHARE): a devolução é um UPDATE de devolvida_em, que não é coluna de
  -- chave, e por isso pega só FOR NO KEY UPDATE — que NÃO conflita com FOR KEY SHARE. Com FOR SHARE
  -- a devolução espera este insert terminar (e vice-versa); sem isso um ciclo poderia nascer
  -- apontando um vínculo devolvido ao mesmo tempo (write-skew).
  perform 1 from pcm.sso_backlog_parcelas b
    where b.pendencia_id = new.legado_pendencia_id and b.devolvida_em is null for share;
  if not found then
    raise exception 'legado_pendencia_sem_vinculo_ativo' using errcode = '23503';
  end if;
  return new;
end;
$$;
revoke all on function pcm.sso_conferir_legado_ciclo_backlog() from public, anon, authenticated, service_role;
create trigger sso_conferir_legado_ciclo_backlog before insert or update of legado_pendencia_id on pcm.sso_ciclos_backlog
  for each row execute function pcm.sso_conferir_legado_ciclo_backlog();

-- Linha de vínculo nunca some e só muda uma vez: de ativa para devolvida, sem tocar o resto.
-- Substitui o "restrict" que a FK de ciclos dava: vínculo com ciclo não é devolvido.
create function pcm.sso_proteger_backlog_parcela() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'vinculo_backlog_imutavel' using errcode = '23514';
  end if;
  if old.devolvida_em is not null or new.devolvida_em is null
    or (to_jsonb(new) - array['devolvida_em','devolvida_por','devolucao_motivo','devolucao_request_id'])
       is distinct from (to_jsonb(old) - array['devolvida_em','devolvida_por','devolucao_motivo','devolucao_request_id']) then
    raise exception 'vinculo_backlog_imutavel' using errcode = '23514';
  end if;
  if exists (select 1 from pcm.sso_ciclos_backlog c where c.legado_pendencia_id = old.pendencia_id) then
    raise exception 'ciclo_backlog_existente' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function pcm.sso_proteger_backlog_parcela() from public, anon, authenticated, service_role;
create trigger sso_proteger_backlog_parcela before update or delete on pcm.sso_backlog_parcelas
  for each row execute function pcm.sso_proteger_backlog_parcela();

-- 3) Gate e trilha.
create table pcm.sso_devolucao_demanda_backlog_gate(id boolean primary key default true check(id), habilitado boolean not null default false);
insert into pcm.sso_devolucao_demanda_backlog_gate(id, habilitado) values (true, false);
alter table pcm.sso_devolucao_demanda_backlog_gate enable row level security;
alter table pcm.sso_devolucao_demanda_backlog_gate force row level security;
revoke all on pcm.sso_devolucao_demanda_backlog_gate from public, anon, authenticated, service_role;

create table pcm.sso_devolucoes_demanda_backlog(
  request_id uuid primary key,
  ator_id uuid not null references auth.users(id),
  cliente_id uuid not null references pcm.clientes(id),
  chamado_id uuid not null unique references pcm.chamados(id),
  composicao_liberada_id uuid not null references pcm.sso_backlog_composicoes(id),
  composicao_destino_id uuid not null references pcm.sso_backlog_composicoes(id),
  item_original_id uuid not null references pcm.sso_backlog_composicoes(id),
  sucessora boolean not null,
  pendencias jsonb not null,
  motivo text not null check (length(motivo) between 1 and 2000),
  payload jsonb not null,
  resultado jsonb not null,
  criado_em timestamptz not null default now()
);
alter table pcm.sso_devolucoes_demanda_backlog enable row level security;
alter table pcm.sso_devolucoes_demanda_backlog force row level security;
revoke all on pcm.sso_devolucoes_demanda_backlog from public, anon, authenticated, service_role;
create trigger sso_devolucao_demanda_backlog_imutavel before update or delete on pcm.sso_devolucoes_demanda_backlog
  for each row execute function pcm.sso_proteger_conferencia_levantamento();

-- 4) Raiz do Item de Backlog: a sucessora aponta para a raiz; o destino de uma divisão é parte do
-- Item de origem. A tela agrupa composições pela raiz.
create function pcm.sso_raiz_item_backlog(p_composicao_id uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  with recursive subida(id, original, nivel) as (
    select c.id, c.composicao_original_id, 0 from pcm.sso_backlog_composicoes c where c.id = p_composicao_id
    union all
    select d.origem_id, o.composicao_original_id, s.nivel + 1
      from subida s
      join pcm.sso_divisoes_backlog d on d.destino_id = s.id
      join pcm.sso_backlog_composicoes o on o.id = d.origem_id
      where s.original is null and s.nivel < 1000
  )
  select coalesce(
    (select original from subida where original is not null order by nivel limit 1),
    (select id from subida order by nivel desc limit 1)
  );
$$;
revoke all on function pcm.sso_raiz_item_backlog(uuid) from public, anon, authenticated, service_role;

-- 5) A devolução.
create function pcm.sso_devolver_demanda_backlog(p_request_id uuid, p_cliente_id uuid, p_chamado_id uuid, p_expected_revision bigint, p_motivo text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_ator uuid := auth.uid();
  v_motivo text := nullif(btrim(p_motivo), '');
  v_payload jsonb;
  v_anterior pcm.sso_devolucoes_demanda_backlog%rowtype;
  v_chamado pcm.chamados%rowtype;
  v_liberada pcm.sso_backlog_composicoes%rowtype;
  v_origem pcm.sso_backlog_composicoes%rowtype;
  v_original pcm.sso_backlog_composicoes%rowtype;
  v_origem_id uuid;
  v_destino uuid;
  v_raiz uuid;
  v_sucessora boolean;
  v_p record;
  v_ultima uuid;
  v_pendencias jsonb := '[]'::jsonb;
  v_resultado jsonb;
begin
  if not coalesce((select habilitado from pcm.sso_devolucao_demanda_backlog_gate where id), false) then
    raise exception 'devolucao_backlog_bloqueada' using errcode = '55000';
  end if;
  if v_ator is null or p_request_id is null or p_cliente_id is null or p_chamado_id is null
    or p_expected_revision is null or p_expected_revision < 1
    or v_motivo is null or length(v_motivo) > 2000 then
    raise exception 'pedido_invalido' using errcode = '22023';
  end if;
  -- Cancelar o Chamado exige chamado.encerrar (concessão individual, ADR-1690/1857, como 0623/1832)
  -- e desfazer a promoção exige backlog.promover (concessão individual, 0890), além das
  -- capacidades de mexer no escopo.
  if config.sso_autorizar_acao('execucao.validar', p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir', p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.encerrar', p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('backlog.promover', p_cliente_id) is distinct from true then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  v_payload := jsonb_build_object('clienteId', p_cliente_id, 'chamadoId', p_chamado_id,
    'expectedRevision', p_expected_revision, 'motivo', v_motivo);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('devolucao-demanda-backlog:' || p_request_id::text, 0));
  select * into v_anterior from pcm.sso_devolucoes_demanda_backlog where request_id = p_request_id;
  if found then
    if v_anterior.ator_id is distinct from v_ator or v_anterior.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_anterior.resultado;
  end if;

  -- Ordem de travas: Chamado → composição liberada → Item original → Pendências.
  select * into v_chamado from pcm.chamados
    where id = p_chamado_id and cliente_id = p_cliente_id and deleted_at is null for update;
  if not found then raise exception 'chamado_indisponivel' using errcode = '42501'; end if;
  if v_chamado.status <> 'demanda' then
    raise exception 'chamado_fora_de_demanda' using errcode = '23514';
  end if;
  if v_chamado.sso_revisao <> p_expected_revision then
    raise exception 'revisao_obsoleta' using errcode = '40001';
  end if;
  select c.* into v_liberada from pcm.sso_promocoes_backlog pr
    join pcm.sso_backlog_composicoes c on c.id = pr.composicao_id and c.cliente_id = p_cliente_id
    where pr.chamado_id = p_chamado_id and pr.cliente_id = p_cliente_id
    for update of c;
  if not found then raise exception 'chamado_sem_origem_backlog' using errcode = '23514'; end if;

  -- Regra da S4a: nada que já foi a campo (ou ao Auvo) volta calado. Só OS canceladas convivem.
  perform o.id from pcm.ordens_servico o
    where (o.chamado_id = p_chamado_id or o.id = v_chamado.ordem_servico_id) and o.deleted_at is null
    order by o.id for update;
  if exists (select 1 from pcm.ordens_servico o
      where (o.chamado_id = p_chamado_id or o.id = v_chamado.ordem_servico_id) and o.deleted_at is null
        and o.status <> 'cancelado') then
    raise exception 'chamado_com_os_ativa' using errcode = '23514',
      hint = 'Devolva ou cancele a OS antes (Devolver a Demanda, S4a).';
  end if;
  perform p.id from pcm.chamado_escopo_parcelas p where p.chamado_id = p_chamado_id order by p.id for update;
  if exists (select 1 from pcm.chamado_escopo_parcelas p where p.chamado_id = p_chamado_id and p.situacao <> 'pendente') then
    raise exception 'escopo_ja_atendido' using errcode = '23514';
  end if;
  if exists (select 1 from pcm.chamado_escopo_parcelas p where p.chamado_id = p_chamado_id
      and not exists (select 1 from pcm.sso_backlog_parcelas b where b.parcela_id = p.id and b.chamado_id = p_chamado_id
                        and b.composicao_id = v_liberada.id and b.devolvida_em is null))
    or not exists (select 1 from pcm.sso_backlog_parcelas b where b.chamado_id = p_chamado_id and b.devolvida_em is null) then
    raise exception 'escopo_sem_origem_backlog' using errcode = '23514';
  end if;
  if exists (select 1 from pcm.sso_ciclos_backlog c where c.chamado_id = p_chamado_id) then
    raise exception 'ciclo_backlog_existente' using errcode = '23514';
  end if;

  -- Item original: a origem da divisão (liberação parcial) ou a própria composição (integral).
  select d.origem_id into v_origem_id from pcm.sso_divisoes_backlog d where d.destino_id = v_liberada.id;
  if v_origem_id is not null then
    select * into v_origem from pcm.sso_backlog_composicoes where id = v_origem_id and cliente_id = p_cliente_id for update;
  end if;
  if v_origem.id is not null
    and not exists (select 1 from pcm.sso_backlog_chamado_vinculos v where v.composicao_id = v_origem.id)
    and not exists (select 1 from pcm.sso_backlog_parcelas b where b.composicao_id = v_origem.id and b.devolvida_em is null) then
    v_sucessora := false;
    v_destino := v_origem.id;
    v_original := v_origem;
  else
    -- Integral, ou a origem já foi liberada: sucessora do Item original (mesmo Cliente e ativo,
    -- GUTD do original), mostrada como o mesmo Item pela raiz.
    v_sucessora := true;
    if v_origem.id is not null then v_original := v_origem; else v_original := v_liberada; end if;
    v_raiz := pcm.sso_raiz_item_backlog(v_original.id);
    insert into pcm.sso_backlog_composicoes(cliente_id, alvo_tipo, alvo_id, criado_por,
        gravidade, urgencia, tendencia, dor_cliente, composicao_original_id)
      values (p_cliente_id, v_liberada.alvo_tipo, v_liberada.alvo_id, v_ator,
        v_original.gravidade, v_original.urgencia, v_original.tendencia, v_original.dor_cliente, v_raiz)
      returning id into v_destino;
  end if;
  v_raiz := pcm.sso_raiz_item_backlog(v_destino);

  -- Pendências: travadas, ainda abertas, mesmo ativo do Item.
  for v_p in
    select p.id, p.estado, p.revisao, p.alvo_tipo, p.alvo_id, p.cliente_id
      from pcm.sso_backlog_parcelas b join pcm.sso_pendencias_tecnicas p on p.id = b.pendencia_id
      where b.chamado_id = p_chamado_id and b.devolvida_em is null
      order by p.id for update of p
  loop
    if v_p.cliente_id is distinct from p_cliente_id or v_p.estado <> 'aberta'
      or v_p.alvo_tipo is distinct from v_liberada.alvo_tipo or v_p.alvo_id is distinct from v_liberada.alvo_id
      or not exists (select 1 from pcm.sso_backlog_pendencias bp where bp.composicao_id = v_liberada.id and bp.pendencia_id = v_p.id) then
      raise exception 'pendencia_indisponivel' using errcode = '23514';
    end if;
    -- Pendência alterada enquanto estava no Chamado não volta calada: o PCM confere antes.
    if not exists (select 1 from pcm.sso_backlog_pendencias bp
        where bp.composicao_id = v_liberada.id and bp.pendencia_id = v_p.id and bp.revisao_origem = v_p.revisao) then
      raise exception 'pendencia_alterada' using errcode = '23514';
    end if;
    v_pendencias := v_pendencias || jsonb_build_array(jsonb_build_object('pendenciaId', v_p.id, 'revisao', v_p.revisao));
    v_ultima := v_p.id;
  end loop;

  -- Parcelas marcadas devolvidas ANTES de mover (as guardas de 0653 olham só vínculo ativo).
  update pcm.sso_backlog_parcelas
    set devolvida_em = now(), devolvida_por = v_ator, devolucao_motivo = v_motivo, devolucao_request_id = p_request_id
    where chamado_id = p_chamado_id and devolvida_em is null;
  -- A composição liberada fica vazia e vinculada: exceção registrada no mecanismo da 0653.
  if coalesce((select habilitado from pcm.sso_ultima_pendencia_gate where id), false) then
    insert into pcm.sso_decisoes_ultima_pendencia(request_id, composicao_id, pendencia_id, cliente_id, revisao, motivo, ator_id, transacao)
      values (md5('devolver-demanda-backlog:' || p_request_id::text)::uuid, v_liberada.id, v_ultima, p_cliente_id, v_liberada.revisao,
              left('devolvido_backlog: ' || v_motivo, 2000), v_ator, pg_catalog.txid_current());
  end if;
  for v_p in select (x.item->>'pendenciaId')::uuid as id, (x.item->>'revisao')::integer as revisao
      from jsonb_array_elements(v_pendencias) x(item) order by 1 loop
    delete from pcm.sso_backlog_pendencias where composicao_id = v_liberada.id and pendencia_id = v_p.id;
    insert into pcm.sso_backlog_pendencias(composicao_id, pendencia_id, revisao_origem) values (v_destino, v_p.id, v_p.revisao);
  end loop;
  -- Revisão sobe na liberada (saiu escopo) e no Item original que recebeu (concorrência otimista).
  update pcm.sso_backlog_composicoes set revisao = revisao + 1 where id = v_liberada.id;
  if not v_sucessora then
    update pcm.sso_backlog_composicoes set revisao = revisao + 1 where id = v_destino;
  end if;

  update pcm.chamados set status = 'cancelado', cancelamento_justificativa = 'devolvido_backlog: ' || v_motivo,
      updated_at = now(), updated_by = v_ator
    where id = p_chamado_id;
  insert into pcm.chamados_eventos(chamado_id, tipo, metadata, created_by)
    values (p_chamado_id, 'cancelado', jsonb_build_object('origem', 'devolvido_backlog', 'motivo', v_motivo,
      'requestId', p_request_id, 'composicaoDestinoId', v_destino), v_ator);

  v_resultado := jsonb_build_object('requestId', p_request_id, 'chamadoId', p_chamado_id, 'chamadoStatus', 'cancelado',
    'composicaoLiberadaId', v_liberada.id, 'composicaoDestinoId', v_destino, 'itemBacklogId', v_raiz,
    'sucessora', v_sucessora, 'pendencias', v_pendencias, 'osCriada', false, 'envioAuvo', false);
  insert into pcm.sso_devolucoes_demanda_backlog(request_id, ator_id, cliente_id, chamado_id, composicao_liberada_id,
      composicao_destino_id, item_original_id, sucessora, pendencias, motivo, payload, resultado)
    values (p_request_id, v_ator, p_cliente_id, p_chamado_id, v_liberada.id, v_destino, v_original.id, v_sucessora,
      v_pendencias, v_motivo, v_payload, v_resultado);
  insert into audit.events(actor_id, action, entity, entity_id, payload)
    values (v_ator, 'backlog.demanda_devolvida', 'chamados', p_chamado_id, v_resultado || jsonb_build_object('motivo', v_motivo));
  return v_resultado;
end;
$$;
revoke all on function pcm.sso_devolver_demanda_backlog(uuid, uuid, uuid, bigint, text) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_devolver_demanda_backlog(uuid, uuid, uuid, bigint, text) to authenticated;
comment on function pcm.sso_devolver_demanda_backlog(uuid, uuid, uuid, bigint, text) is
  'E01-S193 S4b (T6): Chamado em Demanda volta ao Backlog — Pendências ao Item original (ou sucessora), parcelas devolvidas, Chamado cancelado com motivo devolvido_backlog.';

-- 6) Leitura para a tela: a que Item pertence a composição e de onde voltou escopo.
create function pcm.sso_item_backlog_composicao(p_cliente_id uuid, p_composicao_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_cliente_id is null or p_composicao_id is null then raise exception 'parametros_invalidos' using errcode = '22023'; end if;
  if config.sso_autorizar_acao('execucao.validar', p_cliente_id) is not true then raise exception 'sem_acesso' using errcode = '42501'; end if;
  if not exists (select 1 from pcm.sso_backlog_composicoes c where c.id = p_composicao_id and c.cliente_id = p_cliente_id) then
    raise exception 'composicao_indisponivel' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'composicaoId', p_composicao_id,
    'itemBacklogId', pcm.sso_raiz_item_backlog(p_composicao_id),
    'liberadaEDevolvida', exists (select 1 from pcm.sso_devolucoes_demanda_backlog d where d.composicao_liberada_id = p_composicao_id),
    'devolucoesRecebidas', coalesce((
      select jsonb_agg(jsonb_build_object('chamadoId', d.chamado_id, 'chamadoNumero', ch.numero, 'motivo', d.motivo,
               'devolvidaEm', d.criado_em, 'sucessora', d.sucessora) order by d.criado_em, d.request_id)
        from pcm.sso_devolucoes_demanda_backlog d join pcm.chamados ch on ch.id = d.chamado_id
        where d.composicao_destino_id = p_composicao_id and d.cliente_id = p_cliente_id), '[]'::jsonb)
  );
end;
$$;
revoke all on function pcm.sso_item_backlog_composicao(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_item_backlog_composicao(uuid, uuid) to authenticated;

-- 7) Checagens de exclusividade que passam a ignorar parcela devolvida (só a condição muda).
-- pcm.sso_itens_para_vinculo_backlog (última definição: 0444_E01-S174_seletores_vinculo.sql)
create or replace function pcm.sso_itens_para_vinculo_backlog(p_composicao_id uuid,p_tipo text,p_apos uuid,p_limite integer)
returns table(id uuid,descricao text) language plpgsql stable security definer set search_path='' as $$
-- 1927: a coluna de retorno "id" colidia com pcm.sso_backlog_composicoes.id (42702 em toda chamada desde a 0444).
#variable_conflict use_column
declare v_b pcm.sso_backlog_composicoes%rowtype;v_v pcm.sso_backlog_chamado_vinculos%rowtype;
begin
  if p_composicao_id is null or p_tipo is null or p_tipo not in ('pendencia','parcela') or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_b from pcm.sso_backlog_composicoes where id=p_composicao_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_b.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_b.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_v from pcm.sso_backlog_chamado_vinculos where composicao_id=p_composicao_id;
  if not found then raise exception 'vinculo_indisponivel' using errcode='23514'; end if;
  if p_tipo='pendencia' then
    return query select p.id,p.pergunta from pcm.sso_pendencias_tecnicas p join pcm.sso_backlog_pendencias b on b.pendencia_id=p.id
      where b.composicao_id=p_composicao_id and p.cliente_id=v_b.cliente_id and p.estado='aberta' and p.revisao=b.revisao_origem
        and not exists(select 1 from pcm.sso_backlog_parcelas x where x.pendencia_id=p.id and x.devolvida_em is null) and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
  else
    return query select p.id,p.descricao from pcm.chamado_escopo_parcelas p where p.chamado_id=v_v.chamado_id and p.situacao='pendente'
      and not exists(select 1 from pcm.sso_backlog_parcelas x where x.parcela_id=p.id) and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
  end if;
end;
$$;

-- pcm.sso_diagnostico_resolucao_pendencia (última definição: 0583_E01-S173_diagnostico_resolucao.sql)
create or replace function pcm.sso_diagnostico_resolucao_pendencia(p_pendencia_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_p pcm.sso_pendencias_tecnicas%rowtype;v_parcela boolean;v_os boolean;v_finalizada boolean;
begin
  if not coalesce((select habilitado from pcm.sso_diagnostico_resolucao_gate where id),false) then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
  if auth.uid() is null or p_pendencia_id is null then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_p from pcm.sso_pendencias_tecnicas where id=p_pendencia_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_p.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_p.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select exists(select 1 from pcm.sso_backlog_parcelas b where b.pendencia_id=v_p.id and b.cliente_id=v_p.cliente_id and b.devolvida_em is null) into v_parcela;
  select exists(select 1 from pcm.sso_backlog_parcelas b join pcm.sso_atribuicoes_parcela a on a.parcela_id=b.parcela_id and a.cliente_id=b.cliente_id and a.chamado_id=b.chamado_id join pcm.ordens_servico o on o.id=a.os_id and o.client_id=b.cliente_id and o.chamado_id=b.chamado_id and o.deleted_at is null where b.pendencia_id=v_p.id and b.cliente_id=v_p.cliente_id and b.devolvida_em is null),
    exists(select 1 from pcm.sso_backlog_parcelas b join pcm.sso_atribuicoes_parcela a on a.parcela_id=b.parcela_id and a.cliente_id=b.cliente_id and a.chamado_id=b.chamado_id join pcm.ordens_servico o on o.id=a.os_id and o.client_id=b.cliente_id and o.chamado_id=b.chamado_id and o.deleted_at is null and o.status='finalizado' where b.pendencia_id=v_p.id and b.cliente_id=v_p.cliente_id and b.devolvida_em is null)
    into v_os,v_finalizada;
  return jsonb_build_object('pendenciaId',v_p.id,'revision',v_p.revisao,'estado',v_p.estado,'parcelaVinculada',v_parcela,'osAtribuida',v_os,'osFinalizada',v_finalizada);
end;
$$;

-- pcm.sso_listar_pendencias_sem_parcela (última definição: 0643_E01-S174_pendencias_sem_parcela.sql)
create or replace function pcm.sso_listar_pendencias_sem_parcela(p_composicao_id uuid,p_apos uuid,p_limite integer)
returns table(pendencia_id uuid,pergunta text,estado text,revisao_atual integer,revisao_origem integer,situacao text) language plpgsql stable security definer set search_path='' as $$
declare v_c pcm.sso_backlog_composicoes%rowtype;
begin
  if not coalesce((select habilitado from pcm.sso_pendencias_sem_parcela_gate where id),false) then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
  if auth.uid() is null or p_composicao_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_c from pcm.sso_backlog_composicoes where id=p_composicao_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_c.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_c.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select p.id,p.pergunta,p.estado,p.revisao,b.revisao_origem,case when p.estado<>'aberta' then 'estado_nao_aberto' when p.revisao<>b.revisao_origem then 'revisao_alterada' else 'sem_parcela' end
    from pcm.sso_backlog_pendencias b join pcm.sso_pendencias_tecnicas p on p.id=b.pendencia_id and p.cliente_id=v_c.cliente_id
    where b.composicao_id=p_composicao_id and not exists(select 1 from pcm.sso_backlog_parcelas x where x.pendencia_id=p.id and x.devolvida_em is null) and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
end;
$$;

-- pcm.sso_retirar_pendencia_composicao (última definição: 0646_E01-S174_retirar_pendencia_composicao.sql)
create or replace function pcm.sso_retirar_pendencia_composicao(p_request_id uuid,p_composicao_id uuid,p_pendencia_id uuid,p_revision integer,p_motivo text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_ator uuid:=auth.uid();v_c pcm.sso_backlog_composicoes%rowtype;v_p pcm.sso_pendencias_tecnicas%rowtype;v_b pcm.sso_backlog_pendencias%rowtype;v_ant pcm.sso_retiradas_pendencia_composicao%rowtype;v_payload jsonb;v_resultado jsonb;
begin
  if not coalesce((select habilitado from pcm.sso_retirar_pendencia_composicao_gate where id),false) then raise exception 'retirada_desabilitada' using errcode='55000'; end if;
  if v_ator is null or p_request_id is null or p_composicao_id is null or p_pendencia_id is null or p_revision is null or p_revision<1 or p_motivo is null or length(btrim(p_motivo)) not between 1 and 2000 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  v_payload:=jsonb_build_object('composicaoId',p_composicao_id,'pendenciaId',p_pendencia_id,'revision',p_revision,'motivo',btrim(p_motivo));
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('retirada-composicao:'||p_request_id::text,0));
  select * into v_c from pcm.sso_backlog_composicoes where id=p_composicao_id for update;
  if not found or config.sso_autorizar_acao('execucao.validar',v_c.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_c.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_ant from pcm.sso_retiradas_pendencia_composicao where request_id=p_request_id;
  if found then
    if v_ant.ator_id is distinct from v_ator or v_ant.payload is distinct from v_payload then raise exception 'request_id_conflitante' using errcode='23505'; end if;return v_ant.resultado;
  end if;
  if v_c.revisao<>p_revision then raise exception 'revisao_obsoleta' using errcode='40001'; end if;
  select * into v_p from pcm.sso_pendencias_tecnicas where id=p_pendencia_id and cliente_id=v_c.cliente_id for update;
  if not found then raise exception 'pendencia_indisponivel' using errcode='23514'; end if;
  select * into v_b from pcm.sso_backlog_pendencias where composicao_id=p_composicao_id and pendencia_id=p_pendencia_id for update;
  if not found or exists(select 1 from pcm.sso_backlog_parcelas where pendencia_id=p_pendencia_id and devolvida_em is null) then raise exception 'pendencia_vinculada_ou_indisponivel' using errcode='23514'; end if;
  delete from pcm.sso_backlog_pendencias where composicao_id=p_composicao_id and pendencia_id=p_pendencia_id;
  update pcm.sso_backlog_composicoes set revisao=revisao+1 where id=p_composicao_id returning * into v_c;
  v_resultado:=jsonb_build_object('composicaoId',p_composicao_id,'pendenciaId',p_pendencia_id,'revision',v_c.revisao,'requestId',p_request_id);
  insert into pcm.sso_retiradas_pendencia_composicao(composicao_id,pendencia_id,cliente_id,revisao_origem,revisao_composicao,motivo,ator_id,request_id,payload,resultado) values(p_composicao_id,p_pendencia_id,v_c.cliente_id,v_b.revisao_origem,v_c.revisao,btrim(p_motivo),v_ator,p_request_id,v_payload,v_resultado);
  insert into audit.events(actor_id,action,entity,entity_id,payload) values(v_ator,'backlog.pendencia_retirada','sso_backlog_composicoes',p_composicao_id,v_resultado||jsonb_build_object('clienteId',v_c.cliente_id,'revisaoOrigem',v_b.revisao_origem,'motivo',btrim(p_motivo)));
  return v_resultado;
end;
$$;

-- pcm.sso_guardar_ultima_pendencia (última definição: 0653_E01-S174_protecao_ultima_pendencia.sql)
create or replace function pcm.sso_guardar_ultima_pendencia() returns trigger language plpgsql security definer set search_path='' as $$
declare v_c pcm.sso_backlog_composicoes%rowtype;
begin
 if not coalesce((select habilitado from pcm.sso_ultima_pendencia_gate where id),false) then return old; end if;
 select * into v_c from pcm.sso_backlog_composicoes where id=old.composicao_id for update;
 if exists(select 1 from pcm.sso_backlog_chamado_vinculos where composicao_id=old.composicao_id)
    and not exists(select 1 from pcm.sso_backlog_pendencias where composicao_id=old.composicao_id and pendencia_id<>old.pendencia_id) then
   if exists(select 1 from pcm.sso_backlog_parcelas where composicao_id=old.composicao_id and devolvida_em is null)
      or not exists(select 1 from pcm.sso_decisoes_ultima_pendencia d where d.composicao_id=old.composicao_id and d.pendencia_id=old.pendencia_id and d.cliente_id=v_c.cliente_id and d.revisao=v_c.revisao and d.ator_id=auth.uid() and d.transacao=pg_catalog.txid_current()) then
     raise exception 'ultima_pendencia_vinculada_protegida' using errcode='23514';
   end if;
 end if;
 return old;
end; $$;

-- pcm.sso_retirar_ultima_pendencia_vinculada (última definição: 0653_E01-S174_protecao_ultima_pendencia.sql)
create or replace function pcm.sso_retirar_ultima_pendencia_vinculada(p_request_id uuid,p_composicao_id uuid,p_pendencia_id uuid,p_revision integer,p_motivo text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_c pcm.sso_backlog_composicoes%rowtype; v_d pcm.sso_decisoes_ultima_pendencia%rowtype; v_resultado jsonb;
begin
 if not coalesce((select habilitado from pcm.sso_ultima_pendencia_gate where id),false) then raise exception 'protecao_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_request_id is null or p_composicao_id is null or p_pendencia_id is null or p_revision is null or p_revision<1 or p_motivo is null or length(btrim(p_motivo)) not between 1 and 2000 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('ultima-pendencia:'||p_request_id::text,0));
 select * into v_c from pcm.sso_backlog_composicoes where id=p_composicao_id for update;
 if not found or config.sso_autorizar_acao('execucao.validar',v_c.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_c.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
 select * into v_d from pcm.sso_decisoes_ultima_pendencia where request_id=p_request_id;
 if found then
   if v_d.ator_id is distinct from auth.uid() or v_d.composicao_id is distinct from p_composicao_id or v_d.pendencia_id is distinct from p_pendencia_id or v_d.revisao is distinct from p_revision or v_d.motivo is distinct from btrim(p_motivo) then raise exception 'request_id_conflitante' using errcode='23505'; end if;
   return pcm.sso_retirar_pendencia_composicao(p_request_id,p_composicao_id,p_pendencia_id,p_revision,p_motivo);
 end if;
 if v_c.revisao<>p_revision then raise exception 'revisao_obsoleta' using errcode='40001'; end if;
 if not exists(select 1 from pcm.sso_backlog_chamado_vinculos where composicao_id=p_composicao_id) or not exists(select 1 from pcm.sso_backlog_pendencias where composicao_id=p_composicao_id and pendencia_id=p_pendencia_id) or exists(select 1 from pcm.sso_backlog_pendencias where composicao_id=p_composicao_id and pendencia_id<>p_pendencia_id) or exists(select 1 from pcm.sso_backlog_parcelas where composicao_id=p_composicao_id and devolvida_em is null) then raise exception 'excecao_indisponivel' using errcode='23514'; end if;
 insert into pcm.sso_decisoes_ultima_pendencia(request_id,composicao_id,pendencia_id,cliente_id,revisao,motivo,ator_id,transacao) values(p_request_id,p_composicao_id,p_pendencia_id,v_c.cliente_id,p_revision,btrim(p_motivo),auth.uid(),pg_catalog.txid_current());
 v_resultado:=pcm.sso_retirar_pendencia_composicao(p_request_id,p_composicao_id,p_pendencia_id,p_revision,p_motivo);
 insert into audit.events(actor_id,action,entity,entity_id,payload) values(auth.uid(),'backlog.ultima_pendencia_retirada','sso_backlog_composicoes',p_composicao_id,jsonb_build_object('requestId',p_request_id,'pendenciaId',p_pendencia_id,'clienteId',v_c.cliente_id,'revisao',p_revision,'motivo',btrim(p_motivo)));
 return v_resultado;
end; $$;

-- pcm.sso_dividir_composicao_backlog (última definição: 0895_E01-S174_dividir_composicao.sql)
create or replace function pcm.sso_dividir_composicao_backlog(p_request_id uuid,p_cliente_id uuid,p_origem_id uuid,p_expected_revision integer,p_destino_id uuid,p_itens jsonb,p_motivo text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid();v_ant pcm.sso_divisoes_backlog%rowtype;v_origem pcm.sso_backlog_composicoes%rowtype;v_item jsonb;v_p pcm.sso_pendencias_tecnicas%rowtype;v_b pcm.sso_backlog_pendencias%rowtype;v_itens jsonb;v_movimentos jsonb:='[]'::jsonb;v_prioridade_anterior jsonb;v_total integer;v_payload jsonb;v_resultado jsonb;v_motivo text:=nullif(btrim(p_motivo),'');
begin
 if not coalesce((select habilitado from pcm.sso_divisao_backlog_gate where id),false) then raise exception 'divisao_backlog_bloqueada' using errcode='55000'; end if;
 if v_actor is null or p_request_id is null or p_cliente_id is null or p_origem_id is null or p_destino_id is null or p_destino_id=p_origem_id or p_expected_revision is null or p_expected_revision<1 or jsonb_typeof(p_itens) is distinct from 'array' or v_motivo is null or length(v_motivo)>2000 then raise exception 'pedido_invalido' using errcode='22023'; end if;
 if jsonb_array_length(p_itens) not between 1 and 99 or exists(select 1 from jsonb_array_elements(p_itens) x(item) where jsonb_typeof(item) is distinct from 'string' or (item #>> '{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then raise exception 'itens_invalidos' using errcode='22023'; end if;
 if (select count(distinct (item #>> '{}')::uuid) from jsonb_array_elements(p_itens) x(item))<>jsonb_array_length(p_itens) then raise exception 'itens_duplicados' using errcode='22023'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 select jsonb_agg(to_jsonb((item #>> '{}')::uuid) order by (item #>> '{}')::uuid) into v_itens from jsonb_array_elements(p_itens) x(item);
 v_payload:=jsonb_build_object('clienteId',p_cliente_id,'origemId',p_origem_id,'expectedRevision',p_expected_revision,'destinoId',p_destino_id,'itens',v_itens,'motivo',v_motivo);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('divisao-backlog:'||p_request_id::text,0));
 select * into v_ant from pcm.sso_divisoes_backlog where request_id=p_request_id;
 if found then if v_ant.ator_id is distinct from v_actor or v_ant.payload is distinct from v_payload then raise exception 'request_id_conflitante' using errcode='23505'; end if;return v_ant.resultado; end if;
 select * into v_origem from pcm.sso_backlog_composicoes where id=p_origem_id and cliente_id=p_cliente_id for update;
 if not found then raise exception 'composicao_indisponivel' using errcode='42501'; end if;
 if v_origem.revisao<>p_expected_revision then raise exception 'revisao_obsoleta' using errcode='40001'; end if;
 v_prioridade_anterior:=jsonb_build_object('gravidade',v_origem.gravidade,'urgencia',v_origem.urgencia,'tendencia',v_origem.tendencia,'dorCliente',v_origem.dor_cliente);
 if exists(select 1 from pcm.sso_backlog_chamado_vinculos where composicao_id=p_origem_id) or exists(select 1 from pcm.sso_backlog_parcelas where composicao_id=p_origem_id and devolvida_em is null) then raise exception 'composicao_vinculada' using errcode='23514'; end if;
 select count(*) into v_total from pcm.sso_backlog_pendencias where composicao_id=p_origem_id;
 if v_total<=jsonb_array_length(v_itens) or v_total>100 then raise exception 'divisao_nao_parcial' using errcode='23514'; end if;
 for v_item in select item from jsonb_array_elements(v_itens) x(item) order by (item #>> '{}')::uuid loop
   select * into v_p from pcm.sso_pendencias_tecnicas where id=(v_item #>> '{}')::uuid and cliente_id=p_cliente_id for update;
   select * into v_b from pcm.sso_backlog_pendencias where composicao_id=p_origem_id and pendencia_id=(v_item #>> '{}')::uuid for update;
   if v_p.id is null or v_b.pendencia_id is null or v_p.estado<>'aberta' or v_p.revisao<>v_b.revisao_origem or v_p.alvo_tipo is distinct from v_origem.alvo_tipo or v_p.alvo_id is distinct from v_origem.alvo_id or exists(select 1 from pcm.sso_backlog_parcelas where pendencia_id=v_p.id and devolvida_em is null) then raise exception 'item_indisponivel' using errcode='23514'; end if;
   v_movimentos:=v_movimentos||jsonb_build_array(jsonb_build_object('pendenciaId',v_p.id,'revisaoOrigem',v_b.revisao_origem));
 end loop;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 insert into pcm.sso_backlog_composicoes(id,cliente_id,alvo_tipo,alvo_id,criado_por) values(p_destino_id,p_cliente_id,v_origem.alvo_tipo,v_origem.alvo_id,v_actor);
 for v_item in select item from jsonb_array_elements(v_itens) x(item) order by (item #>> '{}')::uuid loop
   select * into v_b from pcm.sso_backlog_pendencias where composicao_id=p_origem_id and pendencia_id=(v_item #>> '{}')::uuid;
   delete from pcm.sso_backlog_pendencias where composicao_id=p_origem_id and pendencia_id=v_b.pendencia_id;
   insert into pcm.sso_backlog_pendencias(composicao_id,pendencia_id,revisao_origem) values(p_destino_id,v_b.pendencia_id,v_b.revisao_origem);
 end loop;
 update pcm.sso_backlog_composicoes set gravidade=null,urgencia=null,tendencia=null,dor_cliente=null,revisao=revisao+1 where id=p_origem_id returning * into v_origem;
 v_resultado:=jsonb_build_object('requestId',p_request_id,'origemId',p_origem_id,'origemRevision',v_origem.revisao,'destinoId',p_destino_id,'destinoRevision',1,'itens',v_itens,'chamadoCriado',false,'osCriada',false);
 insert into pcm.sso_divisoes_backlog(request_id,cliente_id,origem_id,destino_id,revisao_origem,itens,motivo,ator_id,payload,resultado) values(p_request_id,p_cliente_id,p_origem_id,p_destino_id,v_origem.revisao,v_movimentos,v_motivo,v_actor,v_payload,v_resultado);
 insert into audit.events(actor_id,action,entity,entity_id,payload) values(v_actor,'backlog.composicao_dividida','sso_backlog_composicoes',p_origem_id,v_resultado||jsonb_build_object('motivo',v_motivo,'prioridadeAnterior',v_prioridade_anterior));
 return v_resultado;
end; $$;

-- pcm.sso_declarar_evento_vinculo_parcela (última definição: 0898_E01-S174_historico_vinculo_parcela.sql)
create or replace function pcm.sso_declarar_evento_vinculo_parcela(p_request_id uuid,p_cliente_id uuid,p_pendencia_id uuid,p_expected_revision integer,p_evento text,p_motivo text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid();v_vinculo pcm.sso_backlog_parcelas%rowtype;v_ant pcm.sso_eventos_vinculo_parcela%rowtype;v_ultimo pcm.sso_eventos_vinculo_parcela%rowtype;v_payload jsonb;v_motivo text:=nullif(btrim(p_motivo),'');v_rev integer;
begin
 if not coalesce((select habilitado from pcm.sso_historico_vinculo_parcela_gate where id),false) then raise exception 'historico_vinculo_bloqueado' using errcode='55000'; end if;
 if v_actor is null or p_request_id is null or p_cliente_id is null or p_pendencia_id is null or p_expected_revision is null or p_expected_revision<0 or p_evento is null or p_evento not in ('origem_declarada','encerramento_declarado','reentrada_declarada') or v_motivo is null or length(v_motivo)>2000 then raise exception 'pedido_invalido' using errcode='22023'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 v_payload:=jsonb_build_object('clienteId',p_cliente_id,'pendenciaId',p_pendencia_id,'expectedRevision',p_expected_revision,'evento',p_evento,'motivo',v_motivo);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('historico-vinculo-parcela:'||p_request_id::text,0));
 select * into v_ant from pcm.sso_eventos_vinculo_parcela where request_id=p_request_id;
 if found then if v_ant.ator_id is distinct from v_actor or v_ant.payload is distinct from v_payload then raise exception 'request_id_conflitante' using errcode='23505'; end if; return jsonb_build_object('requestId',p_request_id,'revisao',v_ant.revisao,'evento',v_ant.evento,'vinculoAlterado',false,'devolucaoAutorizada',false); end if;
 select * into v_vinculo from pcm.sso_backlog_parcelas where pendencia_id=p_pendencia_id and cliente_id=p_cliente_id and devolvida_em is null;
 if not found then raise exception 'vinculo_indisponivel' using errcode='42501'; end if;
 perform 1 from pcm.chamados where id=v_vinculo.chamado_id and cliente_id=p_cliente_id and deleted_at is null for update;
 if not found then raise exception 'chamado_indisponivel' using errcode='23514'; end if;
 perform 1 from pcm.sso_backlog_composicoes where id=v_vinculo.composicao_id and cliente_id=p_cliente_id for update;
 if not found then raise exception 'composicao_indisponivel' using errcode='23514'; end if;
 perform 1 from pcm.chamado_escopo_parcelas where id=v_vinculo.parcela_id and chamado_id=v_vinculo.chamado_id for update;
 if not found then raise exception 'parcela_indisponivel' using errcode='23514'; end if;
 perform 1 from pcm.sso_pendencias_tecnicas where id=p_pendencia_id and cliente_id=p_cliente_id for update;
 if not found or not exists(select 1 from pcm.sso_backlog_parcelas v where v.request_id=v_vinculo.request_id and v.pendencia_id=p_pendencia_id and v.cliente_id=p_cliente_id and v.parcela_id=v_vinculo.parcela_id and v.chamado_id=v_vinculo.chamado_id and v.composicao_id=v_vinculo.composicao_id) then raise exception 'vinculo_alterado' using errcode='40001'; end if;
 select * into v_ultimo from pcm.sso_eventos_vinculo_parcela where pendencia_id=p_pendencia_id order by revisao desc limit 1;
 v_rev:=coalesce(v_ultimo.revisao,0);
 if v_rev<>p_expected_revision then raise exception 'revisao_obsoleta' using errcode='40001'; end if;
 if (v_rev=0 and p_evento<>'origem_declarada') or (v_rev>0 and (v_ultimo.vinculo_request_id is distinct from v_vinculo.request_id or not ((v_ultimo.evento in ('origem_declarada','reentrada_declarada') and p_evento='encerramento_declarado') or (v_ultimo.evento='encerramento_declarado' and p_evento='reentrada_declarada')))) then raise exception 'transicao_invalida' using errcode='23514'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 insert into pcm.sso_eventos_vinculo_parcela(request_id,cliente_id,pendencia_id,parcela_id,composicao_id,chamado_id,vinculo_request_id,revisao,evento,motivo,ator_id,payload) values(p_request_id,p_cliente_id,p_pendencia_id,v_vinculo.parcela_id,v_vinculo.composicao_id,v_vinculo.chamado_id,v_vinculo.request_id,v_rev+1,p_evento,v_motivo,v_actor,v_payload);
 insert into audit.events(actor_id,action,entity,entity_id,payload) values(v_actor,'backlog.historico_vinculo_declarado','sso_backlog_composicoes',v_vinculo.composicao_id,v_payload||jsonb_build_object('revisao',v_rev+1,'vinculoRequestId',v_vinculo.request_id));
 return jsonb_build_object('requestId',p_request_id,'revisao',v_rev+1,'evento',p_evento,'vinculoAlterado',false,'devolucaoAutorizada',false);
end; $$;

-- pcm.sso_inicializar_ciclo_backlog (última definição: 1106_E01-S174_ciclos_vinculo_privados.sql)
create or replace function pcm.sso_inicializar_ciclo_backlog(p_request_id uuid,p_cliente_id uuid,p_pendencia_id uuid,p_ciclo_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_ator uuid:=auth.uid();v_payload jsonb;v_composicao_id uuid;v_evento pcm.sso_ciclos_backlog_eventos%rowtype;
  v_link pcm.sso_backlog_parcelas%rowtype;v_c pcm.chamados%rowtype;v_p pcm.chamado_escopo_parcelas%rowtype;
begin
  perform 1 from pcm.sso_ciclos_backlog_gate where id and habilitado for share;
  if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
  if v_ator is null or p_request_id is null or p_cliente_id is null or p_pendencia_id is null or p_ciclo_id is null then
    raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then
    raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then
    raise exception 'sem_acesso' using errcode='42501'; end if;
  v_payload:=jsonb_build_object('clienteId',p_cliente_id,'pendenciaId',p_pendencia_id,'cicloId',p_ciclo_id);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('ciclo-backlog:'||p_request_id::text,0));
  select * into v_evento from pcm.sso_ciclos_backlog_eventos where request_id=p_request_id;
  if found then
    if v_evento.ator_id is distinct from v_ator or v_evento.payload is distinct from v_payload then raise exception 'request_id_conflitante' using errcode='23505'; end if;
    return jsonb_build_object('requestId',p_request_id,'cicloId',p_ciclo_id,'estadoInicial','em_tratamento','devolvido',false);
  end if;
  select * into v_link from pcm.sso_backlog_parcelas where pendencia_id=p_pendencia_id and cliente_id=p_cliente_id and devolvida_em is null;
  if not found then raise exception 'vinculo_indisponivel' using errcode='42501'; end if;
  v_composicao_id:=v_link.composicao_id;
  select * into v_c from pcm.chamados where id=v_link.chamado_id and cliente_id=p_cliente_id and deleted_at is null for update;
  if not found then raise exception 'chamado_indisponivel' using errcode='42501'; end if;
  perform 1 from pcm.sso_backlog_composicoes where id=v_link.composicao_id and cliente_id=p_cliente_id for update;
  if not found then raise exception 'composicao_indisponivel' using errcode='23514'; end if;
  select * into v_link from pcm.sso_backlog_parcelas where pendencia_id=p_pendencia_id and cliente_id=p_cliente_id and devolvida_em is null for update;
  select * into v_p from pcm.chamado_escopo_parcelas where id=v_link.parcela_id and chamado_id=v_c.id for update;
  if v_link.pendencia_id is null or v_link.composicao_id is distinct from v_composicao_id or v_link.chamado_id is distinct from v_c.id or v_p.id is null or v_p.situacao<>'pendente'
    or not exists(select 1 from pcm.sso_backlog_pendencias b join pcm.sso_pendencias_tecnicas p on p.id=b.pendencia_id
      where b.composicao_id=v_link.composicao_id and b.pendencia_id=p_pendencia_id and p.cliente_id=p_cliente_id) then
    raise exception 'vinculo_ou_parcela_incompativel' using errcode='23514'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then
    raise exception 'sem_acesso' using errcode='42501'; end if;
  insert into pcm.sso_ciclos_backlog(id,pendencia_id,cliente_id,composicao_id,chamado_id,parcela_id,legado_pendencia_id,estado)
    values(p_ciclo_id,p_pendencia_id,p_cliente_id,v_link.composicao_id,v_c.id,v_p.id,p_pendencia_id,'em_tratamento');
  insert into pcm.sso_ciclos_backlog_eventos(ciclo_id,revisao,tipo,ator_id,request_id,payload)
    values(p_ciclo_id,1,'legado_inicializado',v_ator,p_request_id,v_payload);
  insert into audit.events(actor_id,action,entity,entity_id,payload) values(v_ator,'backlog.ciclo_legado_inicializado','sso_ciclos_backlog',p_ciclo_id,v_payload||jsonb_build_object('requestId',p_request_id));
  return jsonb_build_object('requestId',p_request_id,'cicloId',p_ciclo_id,'estadoInicial','em_tratamento','devolvido',false);
end; $$;

-- pcm.sso_listar_composicoes_vazias_vinculadas (última definição: 0656_E01-S174_diagnostico_composicao_vazia.sql)
create or replace function pcm.sso_listar_composicoes_vazias_vinculadas(p_cliente_id uuid,p_apos uuid,p_limite integer)
returns table(composicao_id uuid,chamado_id uuid,revisao integer,retiradas_registradas bigint,parcelas_vinculadas bigint)
language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce((select habilitado from pcm.sso_diagnostico_composicao_vazia_gate where id),false) then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select c.id,v.chamado_id,c.revisao,
   (select count(*) from pcm.sso_retiradas_pendencia_composicao r where r.composicao_id=c.id and r.cliente_id=p_cliente_id),
   (select count(*) from pcm.sso_backlog_parcelas b where b.composicao_id=c.id and b.cliente_id=p_cliente_id and b.devolvida_em is null)
 from pcm.sso_backlog_composicoes c join pcm.sso_backlog_chamado_vinculos v on v.composicao_id=c.id and v.cliente_id=c.cliente_id
 where c.cliente_id=p_cliente_id and (p_apos is null or c.id>p_apos) and not exists(select 1 from pcm.sso_backlog_pendencias b where b.composicao_id=c.id) and not exists(select 1 from pcm.sso_devolucoes_demanda_backlog d where d.composicao_liberada_id=c.id)
 order by c.id limit p_limite;
end; $$;

-- pcm.sso_prever_devolucao_backlog (última definição: 0446_E01-S174_previa_devolucao.sql): prévia/candidatos não oferecem parcela devolvida.
create or replace function pcm.sso_prever_devolucao_backlog(p_composicao_id uuid,p_apos uuid,p_limite integer)
returns table(pendencia_id uuid,parcela_id uuid,descricao text,situacao text,os_atendimento_id uuid,ordens_nao_finalizadas bigint,elegibilidade text,motivos text[])
language plpgsql stable security definer set search_path='' as $$
declare v_v pcm.sso_backlog_chamado_vinculos%rowtype;v_nao_finalizadas bigint;
begin
  if p_composicao_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_v from pcm.sso_backlog_chamado_vinculos where composicao_id=p_composicao_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_v.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_v.cliente_id) is not true
    or not exists(select 1 from pcm.chamados c where c.id=v_v.chamado_id and c.cliente_id=v_v.cliente_id and c.deleted_at is null) then raise exception 'sem_acesso' using errcode='42501'; end if;
  select count(*) into v_nao_finalizadas from pcm.ordens_servico o where o.chamado_id=v_v.chamado_id and o.client_id=v_v.cliente_id and o.deleted_at is null and o.status is distinct from 'finalizado';
  return query select p.pendencia_id,p.parcela_id,c.descricao,c.situacao,c.os_atendimento_id,v_nao_finalizadas,'nao_comprovada'::text,
    array_remove(array['suspensao_do_chamado_nao_comprovada','atribuicao_de_trabalho_a_parcela_nao_comprovada',
      case when c.situacao='atendida' then 'parcela_registrada_atendida' end,
      case when v_nao_finalizadas>0 then 'ha_os_nao_finalizada_no_chamado' end],null)
    from pcm.sso_backlog_parcelas p join pcm.chamado_escopo_parcelas c on c.id=p.parcela_id and c.chamado_id=p.chamado_id and p.devolvida_em is null
    where p.composicao_id=p_composicao_id and p.chamado_id=v_v.chamado_id and p.cliente_id=v_v.cliente_id and (p_apos is null or p.pendencia_id>p_apos)
    order by p.pendencia_id limit p_limite;
end;
$$;

-- pcm.sso_diagnostico_devolucao_parcial (última definição: 0606_E01-S174_diagnostico_devolucao_parcial.sql): prévia/candidatos não oferecem parcela devolvida.
create or replace function pcm.sso_diagnostico_devolucao_parcial(p_composicao_id uuid,p_apos uuid,p_limite integer)
returns table(pendencia_id uuid,parcela_id uuid,situacao text,suspensao_declarada boolean,os_atribuida boolean,interrupcao_declarada boolean,prova_parada_disponivel boolean)
language plpgsql stable security definer set search_path='' as $$
declare v_v pcm.sso_backlog_chamado_vinculos%rowtype;
begin
  if not coalesce((select habilitado from pcm.sso_diagnostico_devolucao_gate where id),false) then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
  if auth.uid() is null or p_composicao_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_v from pcm.sso_backlog_chamado_vinculos where composicao_id=p_composicao_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_v.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_v.cliente_id) is not true or not exists(select 1 from pcm.chamados c where c.id=v_v.chamado_id and c.cliente_id=v_v.cliente_id and c.deleted_at is null) then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select b.pendencia_id,b.parcela_id,p.situacao,
    exists(select 1 from pcm.sso_suspensoes_chamado s where s.chamado_id=b.chamado_id and s.cliente_id=b.cliente_id and s.estado='suspenso'),
    exists(select 1 from pcm.sso_atribuicoes_parcela a where a.parcela_id=b.parcela_id and a.chamado_id=b.chamado_id and a.cliente_id=b.cliente_id),
    exists(select 1 from pcm.sso_interrupcoes_parcela i join pcm.sso_atribuicoes_parcela a on a.parcela_id=i.parcela_id and a.os_id=i.os_id and a.chamado_id=i.chamado_id and a.cliente_id=i.cliente_id where i.parcela_id=b.parcela_id and i.chamado_id=b.chamado_id and i.cliente_id=b.cliente_id and i.estado='declarada'),false
    from pcm.sso_backlog_parcelas b join pcm.chamado_escopo_parcelas p on p.id=b.parcela_id and p.chamado_id=b.chamado_id where b.composicao_id=p_composicao_id and b.devolvida_em is null and b.cliente_id=v_v.cliente_id and b.chamado_id=v_v.chamado_id and (p_apos is null or b.pendencia_id>p_apos) order by b.pendencia_id limit p_limite;
end;
$$;

-- pcm.sso_candidatos_devolucao_ciclo (última definição: 1125_E01-S174_candidatos_devolucao_privados.sql): prévia/candidatos não oferecem parcela devolvida.
create or replace function pcm.sso_candidatos_devolucao_ciclo(p_cliente_id uuid,p_composicao_id uuid,p_apos uuid,p_limite integer)
returns table(pendencia_id uuid,parcela_id uuid,chamado_id uuid,situacao text,ciclo_id uuid,ciclo_estado text,ciclo_revisao integer,
  suspensao_estado text,suspensao_revisao integer,os_id uuid,os_status text,interrupcao_estado text,interrupcao_revisao integer,
  reconciliacao_id uuid,reconciliacao_estado text,reconciliacao_suspensao_revisao integer,reconciliacao_interrupcao_revisao integer,
  prova_parada_disponivel boolean)
language plpgsql volatile security definer set search_path='' as $$
begin
  if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_diagnostico_devolucao_gate where id and habilitado for share;
  if not found then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_ciclos_backlog_gate where id and habilitado for share;
  if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or p_composicao_id is null or p_limite is null or p_limite not between 1 and 50
    or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  if not exists(select 1 from pcm.sso_backlog_chamado_vinculos v join pcm.chamados c on c.id=v.chamado_id and c.cliente_id=v.cliente_id and c.deleted_at is null
    where v.composicao_id=p_composicao_id and v.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select b.pendencia_id,b.parcela_id,b.chamado_id,p.situacao,ci.id,ci.estado,ci.revisao,s.estado,s.revisao,
    a.os_id,o.status::text,i.estado,i.revisao,re.id,re.estado,re.suspensao_revision,re.interrupcao_revision,false
  from pcm.sso_backlog_parcelas b
  join pcm.chamado_escopo_parcelas p on p.id=b.parcela_id and p.chamado_id=b.chamado_id and b.devolvida_em is null
  join pcm.sso_backlog_chamado_vinculos v on v.composicao_id=b.composicao_id and v.chamado_id=b.chamado_id and v.cliente_id=b.cliente_id
  left join pcm.sso_ciclos_backlog ci on ci.legado_pendencia_id=b.pendencia_id and ci.cliente_id=b.cliente_id and ci.parcela_id=b.parcela_id and ci.chamado_id=b.chamado_id
  left join pcm.sso_suspensoes_chamado s on s.chamado_id=b.chamado_id and s.cliente_id=b.cliente_id
  left join pcm.sso_atribuicoes_parcela a on a.parcela_id=b.parcela_id and a.chamado_id=b.chamado_id and a.cliente_id=b.cliente_id
  left join pcm.ordens_servico o on o.id=a.os_id and o.chamado_id=b.chamado_id and o.client_id=b.cliente_id and o.deleted_at is null
  left join pcm.sso_interrupcoes_parcela i on i.parcela_id=b.parcela_id and i.chamado_id=b.chamado_id and i.cliente_id=b.cliente_id and i.os_id=o.id
  left join lateral (select rr.id,rr.estado,rr.suspensao_revision,rr.interrupcao_revision from pcm.sso_reconciliacoes_parcela rr
    where rr.parcela_id=b.parcela_id and rr.cliente_id=b.cliente_id and rr.os_id=o.id order by rr.revisao desc limit 1) re on true
  where b.cliente_id=p_cliente_id and b.composicao_id=p_composicao_id and (p_apos is null or b.pendencia_id>p_apos)
  order by b.pendencia_id limit p_limite;
end; $$;

