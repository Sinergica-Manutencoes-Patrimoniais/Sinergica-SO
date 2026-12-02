-- ADR-1715: origem de inspeção no Backlog de escopo (P-03).
-- Retorno operacional: fechar o gate e desligar a flag; preservar as origens já gravadas.

-- Uma transação na integração GitHub inclui a troca do CHECK e a revogação de grants.
do $migration$
declare
  v_def text := pg_catalog.pg_get_functiondef('pcm.sso_descricao_historica_pendencia(uuid,uuid)'::regprocedure);
  v_marca text := ' select count(*),min(q.item';
  v_inspecao text := $corpo$
 select p.pergunta into v_texto from pcm.sso_pendencias_tecnicas p
 where p.id=p_pendencia_id and p.cliente_id=p_cliente_id and p.inspecao_item_id is not null;
 if found then return v_texto; end if;
$corpo$;
begin
  create table pcm.sso_inspecao_backlog_escopo_gate (
    id boolean primary key default true check (id),
    habilitado boolean not null default false
  );
  alter table pcm.sso_inspecao_backlog_escopo_gate enable row level security;
  alter table pcm.sso_inspecao_backlog_escopo_gate force row level security;
  revoke all on pcm.sso_inspecao_backlog_escopo_gate from public, anon, authenticated, service_role;
  insert into pcm.sso_inspecao_backlog_escopo_gate (id, habilitado) values (true, false);

  alter table pcm.sso_pendencias_tecnicas
    add column inspecao_item_id uuid references pcm.inspecao_itens(id),
    alter column resposta_id drop not null,
    alter column retorno_id drop not null,
    alter column os_id drop not null,
    alter column rotina_id drop not null,
    drop constraint sso_pendencia_origem_exclusiva,
    -- O CHECK novo aceita todas as origens anteriores e comprova a completude de cada origem.
    -- squawk-ignore constraint-missing-not-valid
    add constraint sso_pendencia_origem_exclusiva check (
      num_nonnulls(ocorrencia_id, ocorrencia_grupo_id, ocorrencia_calendario_preparada_id,
                   ocorrencia_visita_preparada_id, inspecao_item_id) = 1
      and ((inspecao_item_id is null and num_nonnulls(resposta_id, retorno_id, os_id, rotina_id) = 4)
        or (inspecao_item_id is not null and num_nonnulls(resposta_id, retorno_id, os_id, rotina_id) = 0))
    );
  -- A origem de inspeção é exclusiva e o vínculo é permanente.
  create unique index sso_pendencia_inspecao_item_unico
    on pcm.sso_pendencias_tecnicas (inspecao_item_id) where inspecao_item_id is not null;

  -- O texto do achado usa a mesma interface da lista e da liberação.
  if position(v_marca in v_def) = 0 then
    raise exception 'descricao_definicao_incompativel' using errcode = '55000';
  end if;
  execute replace(v_def, v_marca, v_inspecao || v_marca);

  create function pcm.sso_guardar_pre_inspecao() returns trigger
  language plpgsql security definer set search_path = '' as $$
  begin
    if coalesce((select g.habilitado from pcm.sso_inspecao_backlog_escopo_gate g where g.id for share), false)
      or exists (select 1 from pcm.sso_pendencias_tecnicas p where p.inspecao_item_id = new.origem_inspecao_item_id) then
      raise exception 'pre_inspecao_congelado' using errcode = '55000';
    end if;
    return new;
  end;
  $$;

  revoke all on function pcm.sso_guardar_pre_inspecao() from public, anon, authenticated, service_role;
  create trigger sso_guardar_pre_inspecao before insert on pcm.ordens_servico
    for each row when (new.origem_inspecao_item_id is not null and new.chamado_id is null)
    execute function pcm.sso_guardar_pre_inspecao();

  create function pcm.sso_gerar_backlog_inspecao(
    p_request_id uuid, p_cliente_id uuid, p_inspecao_id uuid, p_itens jsonb
  ) returns jsonb
  language plpgsql security definer set search_path = '' as $$
  declare
    v_ator uuid := auth.uid();
    v_item pcm.inspecao_itens%rowtype;
    v_cmd pcm.sso_pendencias_comandos%rowtype;
    v_revisao record;
    v_alvo uuid;
    v_pendencia uuid;
    v_composicao uuid;
    v_itens jsonb;
    v_payload jsonb;
    v_resultado jsonb := '[]'::jsonb;
  begin
    if v_ator is null
      or config.sso_acesso_atual('pcm', 'escrita') is distinct from true
      or config.sso_autorizar_acao('cadastro.gerir', p_cliente_id) is distinct from true then
      raise exception 'sem_acesso' using errcode = '42501';
    end if;

    if not coalesce((select g.habilitado from pcm.sso_inspecao_backlog_escopo_gate g where g.id for share), false)
      or not coalesce((select g.habilitado from pcm.sso_pendencias_gate g where g.id for share), false)
      or not coalesce((select g.habilitado from pcm.sso_backlog_composicao_gate g where g.id for share), false) then
      raise exception 'backlog_inspecao_desabilitado' using errcode = '55000';
    end if;

    if p_request_id is null or p_inspecao_id is null
      or jsonb_typeof(p_itens) is distinct from 'array' then
      raise exception 'parametros_invalidos' using errcode = '22023';
    end if;
    if jsonb_array_length(p_itens) not between 1 and 100 or pg_column_size(p_itens) > 1048576 then
      raise exception 'lote_invalido' using errcode = '22023';
    end if;

    select jsonb_agg(i.item order by i.item->>'itemId') into v_itens
      from jsonb_array_elements(p_itens) i(item);
    if (select count(distinct (i.item->>'itemId')::uuid) from jsonb_array_elements(v_itens) i(item))
      <> jsonb_array_length(v_itens) then
      raise exception 'itens_invalidos_ou_duplicados' using errcode = '22023';
    end if;
    v_payload := jsonb_build_object('operacao', 'inspecao_backlog', 'inspecaoId', p_inspecao_id, 'itens', v_itens);

    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('pendencias:' || p_request_id::text, 0));
    select * into v_cmd from pcm.sso_pendencias_comandos where request_id = p_request_id;
    if found then
      if v_cmd.ator_id is distinct from v_ator or v_cmd.cliente_id is distinct from p_cliente_id then
        raise exception 'sem_acesso' using errcode = '42501';
      end if;
      if v_cmd.payload is distinct from v_payload then
        raise exception 'request_id_conflitante' using errcode = '23505';
      end if;
      return v_cmd.resultado;
    end if;

    -- O gatilho de totais da inspeção também trava primeiro os itens e depois o cabeçalho.
    perform i.id from pcm.inspecao_itens i
    join jsonb_array_elements(v_itens) r(item) on i.id = (r.item->>'itemId')::uuid
    where i.inspecao_id = p_inspecao_id and i.client_id = p_cliente_id
    order by i.id for update of i;

    perform 1 from pcm.inspecoes i where i.id = p_inspecao_id and i.client_id = p_cliente_id
      and i.deleted_at is null for update;
    if not found then raise exception 'inspecao_indisponivel' using errcode = '23514'; end if;

    for v_revisao in
      select * from jsonb_to_recordset(v_itens) as r(
        "itemId" uuid, "alvoTipo" text, "alvoId" uuid, gravidade smallint, urgencia smallint,
        tendencia smallint, "dorCliente" smallint, "esforcoHoras" numeric,
        "justificativaEsforco" text, "citacaoNormativa" text
      ) order by r."itemId"
    loop
      if v_revisao.gravidade is null or v_revisao.gravidade not between 1 and 5
        or v_revisao.urgencia is null or v_revisao.urgencia not between 1 and 5
        or v_revisao.tendencia is null or v_revisao.tendencia not between 1 and 5
        or v_revisao."dorCliente" not between 1 and 5
        or v_revisao."esforcoHoras" is null or v_revisao."esforcoHoras" not between 0 and 9999.99
        or length(v_revisao."justificativaEsforco") > 2000 or length(v_revisao."citacaoNormativa") > 2000 then
        raise exception 'classificacao_invalida' using errcode = '22023';
      end if;

      select * into v_item from pcm.inspecao_itens i
      where i.id = v_revisao."itemId" and i.inspecao_id = p_inspecao_id and i.client_id = p_cliente_id;
      if not found or v_item.destino is not null or v_item.resultado is distinct from 'nao_conforme'
        or length(btrim(v_item.descricao)) not between 1 and 1000
        or exists (select 1 from pcm.ordens_servico os where os.client_id = p_cliente_id and os.origem_inspecao_item_id = v_item.id)
        or exists (select 1 from pcm.chamados c where c.cliente_id = p_cliente_id and c.origem_inspecao_item_id = v_item.id) then
        raise exception 'achado_indisponivel' using errcode = '23514';
      end if;

      v_alvo := null;
      case v_revisao."alvoTipo"
        when 'sistema' then
          select s.id into v_alvo from pcm.sistemas s where s.id = v_revisao."alvoId"
            and s.cliente_id = p_cliente_id and s.ativo and s.deleted_at is null for share;
        when 'componente' then
          select e.id into v_alvo from pcm.equipamentos e where e.id = v_revisao."alvoId"
            and e.client_id = p_cliente_id and e.ativo and e.deleted_at is null for share;
        when 'grupo' then
          select g.id into v_alvo from pcm.grupos_quantitativos g where g.id = v_revisao."alvoId"
            and g.cliente_id = p_cliente_id and g.ativo and g.deleted_at is null for share;
        else
          raise exception 'alvo_invalido' using errcode = '22023';
      end case;
      if v_alvo is null then raise exception 'alvo_indisponivel' using errcode = '23514'; end if;

      insert into pcm.sso_pendencias_tecnicas
        (cliente_id, inspecao_item_id, alvo_tipo, alvo_id, pergunta, observacao)
      values (p_cliente_id, v_item.id, v_revisao."alvoTipo", v_alvo, btrim(v_item.descricao),
        concat_ws(E'\n', nullif(v_item.observacoes, ''), nullif(v_item.recomendacao, '')))
      returning id into v_pendencia;

      insert into pcm.sso_backlog_composicoes
        (cliente_id, alvo_tipo, alvo_id, criado_por, gravidade, urgencia, tendencia, dor_cliente)
      values (p_cliente_id, v_revisao."alvoTipo", v_alvo, v_ator,
        v_revisao.gravidade, v_revisao.urgencia, v_revisao.tendencia, v_revisao."dorCliente")
      returning id into v_composicao;

      insert into pcm.sso_backlog_pendencias (composicao_id, pendencia_id, revisao_origem)
      values (v_composicao, v_pendencia, 1);

      update pcm.inspecao_itens set destino = 'backlog', destino_responsavel = 'sinergica',
        gravidade = v_revisao.gravidade, urgencia = v_revisao.urgencia,
        tendencia = v_revisao.tendencia, dor_cliente = v_revisao."dorCliente",
        esforco_horas = v_revisao."esforcoHoras", justificativa_esforco = v_revisao."justificativaEsforco",
        citacao_normativa = v_revisao."citacaoNormativa", updated_at = now(), updated_by = v_ator
      where id = v_item.id;

      insert into audit.events(actor_id, action, entity, entity_id, payload)
      values (v_ator, 'backlog.composto', 'sso_backlog_composicoes', v_composicao,
        jsonb_build_object('requestId', p_request_id, 'clienteId', p_cliente_id,
          'inspecaoId', p_inspecao_id, 'inspecaoItemId', v_item.id, 'pendenciaId', v_pendencia));

      v_resultado := v_resultado || jsonb_build_array(jsonb_build_object(
        'itemId', v_item.id, 'pendenciaId', v_pendencia, 'composicaoId', v_composicao));
    end loop;

    insert into pcm.sso_pendencias_comandos (request_id, ator_id, cliente_id, payload, resultado)
    values (p_request_id, v_ator, p_cliente_id, v_payload, v_resultado);
    return v_resultado;
  end;
  $$;

  revoke all on function pcm.sso_gerar_backlog_inspecao(uuid, uuid, uuid, jsonb)
    from public, anon, authenticated, service_role;
  grant execute on function pcm.sso_gerar_backlog_inspecao(uuid, uuid, uuid, jsonb) to authenticated;
end;
$migration$;
