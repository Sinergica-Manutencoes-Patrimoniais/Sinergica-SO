-- ADR-1719. Todas as alterações entram juntas mesmo no executor sem transação de migration.
do $migration$
begin
perform set_config('lock_timeout', '5s', true);

create table pcm.sso_portal_materiais_por_item_gate (
  id boolean primary key default true check (id),
  habilitado boolean not null default false
);
alter table pcm.sso_portal_materiais_por_item_gate enable row level security;
alter table pcm.sso_portal_materiais_por_item_gate force row level security;
revoke all on pcm.sso_portal_materiais_por_item_gate from public, anon, authenticated, service_role;
insert into pcm.sso_portal_materiais_por_item_gate (id) values (true);

create table pcm.sso_portal_publicacoes_itens_materiais (
  lista_id uuid not null,
  revisao_publicacao integer not null,
  revisao_linhas integer not null,
  primary key (lista_id, revisao_publicacao),
  foreign key (lista_id, revisao_publicacao) references pcm.sso_portal_materiais_publicacoes (lista_id, revisao_lista),
  foreign key (lista_id, revisao_linhas) references pcm.sso_lista_materiais_versoes (lista_id, revisao)
);
alter table pcm.sso_portal_publicacoes_itens_materiais enable row level security;
alter table pcm.sso_portal_publicacoes_itens_materiais force row level security;
revoke all on pcm.sso_portal_publicacoes_itens_materiais from public, anon, authenticated, service_role;

create table pcm.sso_portal_solicitacoes_itens_materiais (
  lista_id uuid not null,
  item_id uuid not null,
  revisao_publicacao integer not null,
  revisao integer not null check (revisao > revisao_publicacao),
  quantidade numeric check (quantidade > 0),
  autor_id uuid not null references config.usuarios (user_id),
  criada_em timestamptz not null default now(),
  primary key (lista_id, item_id),
  foreign key (lista_id, item_id) references pcm.sso_itens_materiais (lista_id, id),
  foreign key (lista_id, revisao_publicacao) references pcm.sso_portal_publicacoes_itens_materiais (lista_id, revisao_publicacao)
);
alter table pcm.sso_portal_solicitacoes_itens_materiais enable row level security;
alter table pcm.sso_portal_solicitacoes_itens_materiais force row level security;
revoke all on pcm.sso_portal_solicitacoes_itens_materiais from public, anon, authenticated, service_role;

create function pcm.sso_portal_exigir_gate_materiais_por_item()
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform 1 from pcm.sso_materiais_por_item_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'portal_materiais_por_item_bloqueado' using errcode = '55000'; end if;
  perform 1 from pcm.sso_portal_materiais_por_item_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'portal_materiais_por_item_bloqueado' using errcode = '55000'; end if;
end;
$$;
revoke all on function pcm.sso_portal_exigir_gate_materiais_por_item() from public, anon, authenticated, service_role;

-- A versão geral mais recente substitui também uma publicação anterior por item.
create function pcm.sso_portal_publicacao_itens_vigente(p_lista_id uuid)
returns table(revisao_publicacao integer, revisao_linhas integer)
language sql stable set search_path = '' as $$
  select m.revisao_publicacao, m.revisao_linhas
  from pcm.sso_portal_publicacoes_itens_materiais m
  where m.lista_id = p_lista_id
    and m.revisao_publicacao = (select max(p.revisao_lista)
      from pcm.sso_portal_materiais_publicacoes p where p.lista_id = p_lista_id)
    and m.revisao_linhas = (select max(v.revisao)
      from pcm.sso_lista_materiais_versoes v where v.lista_id = p_lista_id)
    and coalesce((select e.acao from pcm.portal_material_visibilidade_eventos e
      where e.lista_id = p_lista_id and e.revisao_publicacao = m.revisao_publicacao
      order by e.sequencia desc limit 1), 'publicar') <> 'retirar';
$$;
revoke all on function pcm.sso_portal_publicacao_itens_vigente(uuid) from public, anon, authenticated, service_role;

create function pcm.sso_portal_publicar_itens_materiais(
  p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_request_id uuid, p_lista_id uuid,
  p_expected_revision integer, p_linhas jsonb
) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_lista pcm.listas_materiais%rowtype;
  v_comando pcm.sso_portal_materiais_comandos%rowtype;
  v_payload jsonb;
  v_resultado jsonb;
  v_linhas jsonb;
  v_snapshot integer;
  v_revisao integer;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'isolamento_nao_suportado' using errcode = '25001';
  end if;
  if p_ator_id is null or auth.uid() is distinct from p_ator_id
    or p_cliente_id is null or p_os_id is null then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  if p_request_id is null or p_lista_id is null or coalesce(p_expected_revision, 0) < 1
    or jsonb_typeof(p_linhas) is distinct from 'array' or octet_length(p_linhas::text) > 65536 then
    raise exception 'parametros_invalidos' using errcode = '22023';
  end if;
  if not pg_try_advisory_xact_lock_shared(hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then
    raise exception 'autorizacao_em_alteracao' using errcode = '55P03';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('portal-material:' || p_request_id::text, 0));
  if config.sso_autorizar_acao('material.gerir', p_cliente_id) is not true then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  perform pcm.sso_portal_exigir_gate_materiais_por_item();
  perform 1 from pcm.sso_publicacao_materiais_mediada_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'publicacao_desabilitada' using errcode = '55000'; end if;
  perform 1 from pcm.portal_material_visibilidade_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'publicacao_desabilitada' using errcode = '55000'; end if;

  select l.* into v_lista from pcm.listas_materiais l
    where l.id = p_lista_id and l.cliente_id = p_cliente_id and l.ordem_servico_id = p_os_id for update;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;
  perform config.sso_exigir_cliente_no_escopo(v_lista.cliente_id);
  perform 1 from pcm.ordens_servico o
    where o.id = v_lista.ordem_servico_id and o.client_id = v_lista.cliente_id and o.deleted_at is null for share;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;

  v_payload := jsonb_build_object('operacao', 'publicar_por_item', 'listaId', p_lista_id,
    'expectedRevision', p_expected_revision, 'linhas', p_linhas);
  select c.* into v_comando from pcm.sso_portal_materiais_comandos c where c.request_id = p_request_id;
  if found then
    if v_comando.ator_id is distinct from p_ator_id or v_comando.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_comando.resultado;
  end if;
  if v_lista.revisao <> p_expected_revision then raise exception 'revisao_obsoleta' using errcode = '40001'; end if;
  select max(v.revisao) into v_snapshot from pcm.sso_lista_materiais_versoes v where v.lista_id = p_lista_id;
  select jsonb_agg(jsonb_build_object(
    'descricao', btrim(i.linha->>'descricao'), 'quantidade', nullif(btrim(i.linha->>'quantidade'), ''),
    'unidade', nullif(btrim(i.linha->>'unidade'), '')) order by i.posicao)
    into v_linhas from pcm.sso_itens_materiais i
    where i.lista_id = p_lista_id and i.vigente and i.revisao_linhas = v_snapshot;
  if v_linhas is null or jsonb_array_length(v_linhas) not between 1 and 100
    or exists (select 1 from jsonb_array_elements(v_linhas) e(linha)
      where coalesce(length(e.linha->>'descricao'), 0) not between 1 and 1000
      or length(e.linha->>'quantidade') > 100 or length(e.linha->>'unidade') > 100) then
    raise exception 'linhas_publicas_invalidas' using errcode = '22023';
  end if;
  if v_linhas <> p_linhas then raise exception 'itens_publicos_divergentes' using errcode = '40001'; end if;

  v_revisao := v_lista.revisao + 1;
  update pcm.listas_materiais set revisao = v_revisao where id = p_lista_id;
  insert into pcm.sso_portal_materiais_publicacoes (lista_id, revisao_lista, linhas, publicado_por)
    values (p_lista_id, v_revisao, v_linhas, p_ator_id);
  insert into pcm.sso_portal_publicacoes_itens_materiais (lista_id, revisao_publicacao, revisao_linhas)
    values (p_lista_id, v_revisao, v_snapshot);
  insert into audit.events (actor_id, action, entity, entity_id, payload)
    values (p_ator_id, 'material.publicado_portal', 'listas_materiais', p_lista_id,
      jsonb_build_object('requestId', p_request_id, 'clienteId', v_lista.cliente_id, 'revision', v_revisao,
        'revisaoLinhas', v_snapshot));
  v_resultado := jsonb_build_object('aggregateId', p_lista_id, 'revision', v_revisao,
    'state', v_lista.estado, 'requestId', p_request_id);
  insert into pcm.sso_portal_materiais_comandos (request_id, ator_id, payload, resultado)
    values (p_request_id, p_ator_id, v_payload, v_resultado);
  return v_resultado;
end;
$$;
revoke all on function pcm.sso_portal_publicar_itens_materiais(uuid, uuid, uuid, uuid, uuid, integer, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function pcm.sso_portal_publicar_itens_materiais(uuid, uuid, uuid, uuid, uuid, integer, jsonb) to authenticated;

create function pcm.sso_portal_listar_materiais_por_item(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid)
returns table(id uuid, ordem_servico_id uuid, responsavel text, estado text, revisao integer,
  linhas jsonb, publicado_em timestamptz, ultima_informacao_em timestamptz,
  ultima_informacao_por uuid, excecao_atual boolean, itens jsonb)
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_portal_habilitado boolean;
  v_pcm_habilitado boolean;
begin
  if auth.jwt()->>'user_role' is distinct from 'cliente-sindico' then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  perform pcm.sso_exigir_historico_materiais_portal(p_ator_id, p_cliente_id, p_os_id);
  perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  select g.habilitado into v_pcm_habilitado from pcm.sso_materiais_por_item_gate g where g.id for share;
  select g.habilitado into v_portal_habilitado from pcm.sso_portal_materiais_por_item_gate g where g.id for share;
  return query
    select l.id, l.ordem_servico_id, l.responsavel, l.estado, l.revisao, linhas_publicas.linhas, l.publicado_em,
      l.ultima_informacao_em, case when l.ultima_informacao_por = p_ator_id then p_ator_id end,
      l.excecao_atual, publicos.itens
    from pcm.sso_portal_listar_materiais(p_cliente_id, p_os_id, p_apos) l
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
        'descricao', e.linha->'descricao', 'quantidade', coalesce(e.linha->'quantidade', 'null'::jsonb),
        'unidade', coalesce(e.linha->'unidade', 'null'::jsonb)) order by e.posicao), '[]'::jsonb) as linhas
      from jsonb_array_elements(l.linhas) with ordinality e(linha, posicao)
    ) linhas_publicas
    left join lateral (
      select jsonb_agg(
        jsonb_build_object('itemId', i.id, 'estado', pcm.sso_estado_item_material(i),
          'informacao', i.informacao, 'campo', i.campo, 'adquirida', i.adquirida::text,
          'saldo', (i.requerida - coalesce(i.adquirida, 0))::text,
          'solicitado', s.item_id is not null, 'solicitada', s.quantidade::text,
          'podeDeclarar', coalesce(v_pcm_habilitado, false) and l.responsavel = 'cliente' and i.encerramento is null,
          'podeSolicitar', coalesce(v_pcm_habilitado, false) and l.responsavel = 'sinergica' and i.encerramento is null
            and i.campo is distinct from 'recebido' and (i.requerida is null or i.requerida > coalesce(i.adquirida, 0))
            and s.item_id is null)
        order by i.posicao) as itens
      from pcm.sso_portal_publicacao_itens_vigente(l.id) p
      join pcm.sso_itens_materiais i on i.lista_id = l.id and i.vigente and i.revisao_linhas = p.revisao_linhas
      left join pcm.sso_portal_solicitacoes_itens_materiais s on s.lista_id = i.lista_id and s.item_id = i.id
      where v_portal_habilitado
    ) publicos on true
    order by l.id;
end;
$$;
revoke all on function pcm.sso_portal_listar_materiais_por_item(uuid, uuid, uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_portal_listar_materiais_por_item(uuid, uuid, uuid, uuid) to authenticated;

-- p_situacao nula identifica a solicitação de fornecimento, válida só para lista Sinérgica.
create function pcm.sso_portal_operar_item_material(
  p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_request_id uuid, p_lista_id uuid,
  p_expected_revision integer, p_item_id uuid, p_situacao text
) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_lista pcm.listas_materiais%rowtype;
  v_item pcm.sso_itens_materiais%rowtype;
  v_comando pcm.sso_portal_materiais_comandos%rowtype;
  v_publicacao integer;
  v_snapshot integer;
  v_revisao integer;
  v_estado text;
  v_saldo numeric;
  v_payload jsonb;
  v_resultado jsonb;
  v_operacao text := case when p_situacao is null then 'solicitar' else 'declarar' end;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'isolamento_nao_suportado' using errcode = '25001';
  end if;
  if p_ator_id is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_os_id is null then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  if p_request_id is null or p_lista_id is null or p_item_id is null or coalesce(p_expected_revision, 0) < 1
    or (p_situacao is not null and p_situacao not in ('informada_disponivel', 'parcial', 'indisponivel')) then
    raise exception 'parametros_invalidos' using errcode = '22023';
  end if;
  if not pg_try_advisory_xact_lock_shared(hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then
    raise exception 'autorizacao_em_alteracao' using errcode = '55P03';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('portal-material:' || p_request_id::text, 0));
  -- Trava o vínculo antes dos gates. A OS é travada depois da lista, como no PCM.
  perform 1 from config.usuario_cliente uc join config.usuarios u on u.user_id = uc.user_id
    where uc.user_id = p_ator_id and uc.cliente_id = p_cliente_id and u.ativo
      and u.papel = 'cliente-sindico' and auth.jwt()->>'user_role' = u.papel for share of uc, u;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;
  perform pcm.sso_portal_exigir_gate_materiais_por_item();
  perform 1 from pcm.portal_material_visibilidade_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;
  select l.* into v_lista from pcm.listas_materiais l
    where l.id = p_lista_id and l.cliente_id = p_cliente_id and l.ordem_servico_id = p_os_id for update;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;
  perform config.sso_exigir_cliente_no_escopo(v_lista.cliente_id);
  perform 1 from pcm.ordens_servico o
    where o.id = v_lista.ordem_servico_id and o.client_id = v_lista.cliente_id and o.deleted_at is null for share;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;
  select p.revisao_publicacao, p.revisao_linhas into v_publicacao, v_snapshot
    from pcm.sso_portal_publicacao_itens_vigente(p_lista_id) p;
  if not found or (v_operacao = 'declarar' and v_lista.responsavel <> 'cliente')
    or (v_operacao = 'solicitar' and v_lista.responsavel <> 'sinergica') then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  select i.* into v_item from pcm.sso_itens_materiais i
    where i.lista_id = p_lista_id and i.id = p_item_id and i.vigente and i.revisao_linhas = v_snapshot;
  if not found then raise exception 'sem_acesso' using errcode = '42501'; end if;

  v_payload := jsonb_build_object('operacao', v_operacao || '_por_item', 'listaId', p_lista_id,
    'itemId', p_item_id, 'expectedRevision', p_expected_revision, 'situacao', p_situacao);
  select c.* into v_comando from pcm.sso_portal_materiais_comandos c where c.request_id = p_request_id;
  if found then
    if v_comando.ator_id is distinct from p_ator_id or v_comando.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_comando.resultado;
  end if;
  if v_lista.revisao <> p_expected_revision then raise exception 'revisao_obsoleta' using errcode = '40001'; end if;
  if v_item.encerramento is not null or v_lista.estado in ('concluida', 'dispensada') then
    raise exception 'item_material_encerrado' using errcode = '23514';
  end if;
  v_revisao := v_lista.revisao + 1;
  v_estado := v_lista.estado;
  if v_operacao = 'declarar' then
    update pcm.sso_itens_materiais set informacao = p_situacao where lista_id = p_lista_id and id = p_item_id;
    update pcm.sso_materiais_por_item_listas set revisao_projecao = v_revisao where lista_id = p_lista_id;
    v_estado := pcm.sso_projetar_estado_lista_materiais(p_lista_id);
    insert into pcm.sso_lista_materiais_eventos (lista_id, revisao, tipo, dados, ator_id)
      values (p_lista_id, v_revisao, 'disponibilidade', jsonb_build_object('situacao', p_situacao,
        'fonte', 'cliente', 'origem', 'portal', 'itens', jsonb_build_array(jsonb_build_object(
          'itemId', v_item.id, 'revisaoLinhas', v_item.revisao_linhas,
          'posicao', v_item.posicao, 'descricao', left(v_item.linha->>'descricao', 200)))), p_ator_id);
  else
    v_saldo := v_item.requerida - coalesce(v_item.adquirida, 0);
    if v_saldo <= 0 or v_item.campo = 'recebido' then
      raise exception 'item_sem_saldo_pendente' using errcode = '23514';
    end if;
    insert into pcm.sso_portal_solicitacoes_itens_materiais
      (lista_id, item_id, revisao_publicacao, revisao, quantidade, autor_id)
      values (p_lista_id, p_item_id, v_publicacao, v_revisao, v_saldo, p_ator_id)
      on conflict (lista_id, item_id) do nothing;
    if not found then raise exception 'solicitacao_material_existente' using errcode = '23514'; end if;
  end if;
  update pcm.listas_materiais set estado = v_estado, revisao = v_revisao where id = p_lista_id;
  insert into audit.events (actor_id, action, entity, entity_id, payload)
    values (p_ator_id, 'material.portal_por_item.' || v_operacao, 'listas_materiais', p_lista_id,
      jsonb_build_object('requestId', p_request_id, 'clienteId', v_lista.cliente_id, 'revision', v_revisao,
        'itemId', p_item_id, 'revisaoPublicacao', v_publicacao, 'situacao', p_situacao, 'quantidade', v_saldo));
  v_resultado := jsonb_build_object('aggregateId', p_lista_id, 'revision', v_revisao,
    'itemId', p_item_id, 'requestId', p_request_id, 'operacao', v_operacao);
  insert into pcm.sso_portal_materiais_comandos (request_id, ator_id, payload, resultado)
    values (p_request_id, p_ator_id, v_payload, v_resultado);
  return v_resultado;
end;
$$;
revoke all on function pcm.sso_portal_operar_item_material(uuid, uuid, uuid, uuid, uuid, integer, uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function pcm.sso_portal_operar_item_material(uuid, uuid, uuid, uuid, uuid, integer, uuid, text) to authenticated;

-- A tentativa legada é desfeita antes de gravar novo evento geral em publicação por item.
-- O escritor legado já tem a trava da lista. Recibos anteriores não inserem eventos.
create function pcm.sso_guardar_declaracao_geral_portal()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.dados->>'fonte' = 'portal'
    and exists (select 1 from pcm.sso_portal_materiais_por_item_gate g where g.id and g.habilitado)
    and exists (select 1 from pcm.portal_material_visibilidade_gate g where g.id and g.habilitado)
    and exists (select 1 from pcm.sso_portal_publicacao_itens_vigente(new.lista_id)) then
    raise exception 'lista_exige_operacao_por_item' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function pcm.sso_guardar_declaracao_geral_portal() from public, anon, authenticated, service_role;
create trigger sso_guardar_declaracao_geral_portal
  before insert on pcm.sso_lista_materiais_eventos for each row
  when (new.tipo = 'disponibilidade' and new.dados->>'fonte' = 'portal')
  execute function pcm.sso_guardar_declaracao_geral_portal();

create or replace function pcm.sso_consultar_itens_materiais(p_lista_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_lista pcm.listas_materiais%rowtype;
  v_itens jsonb;
begin
  select l.* into v_lista from pcm.listas_materiais l join pcm.ordens_servico os
    on os.id = l.ordem_servico_id and os.client_id = l.cliente_id and os.deleted_at is null
    where l.id = p_lista_id;
  if not found or config.sso_autorizar_acao('material.gerir', v_lista.cliente_id) is not true then
    raise exception 'lista_nao_encontrada_ou_sem_acesso' using errcode = '42501';
  end if;
  perform config.sso_exigir_cliente_no_escopo(v_lista.cliente_id);
  select coalesce(jsonb_agg(
    i.linha || jsonb_build_object(
      'itemId', i.id, 'estado', pcm.sso_estado_item_material(i), 'informacao', i.informacao,
      'campo', i.campo, 'aquisicao', i.aquisicao, 'requerida', i.requerida::text,
      'adquirida', i.adquirida::text, 'saldo', (i.requerida - i.adquirida)::text
    ) || case when s.item_id is null then '{}'::jsonb else jsonb_build_object(
        'solicitada', s.quantidade::text) end order by i.posicao), '[]'::jsonb)
    into v_itens from pcm.sso_itens_materiais i
    left join pcm.sso_portal_solicitacoes_itens_materiais s on s.lista_id = i.lista_id and s.item_id = i.id
    where i.lista_id = p_lista_id and i.vigente;
  return jsonb_build_object(
    'adotada', exists (select 1 from pcm.sso_materiais_por_item_listas m where m.lista_id = p_lista_id),
    'habilitada', coalesce((select g.habilitado from pcm.sso_materiais_por_item_gate g where g.id), false),
    'revisao', v_lista.revisao, 'itens', v_itens
  );
end;
$$;

end;
$migration$;
