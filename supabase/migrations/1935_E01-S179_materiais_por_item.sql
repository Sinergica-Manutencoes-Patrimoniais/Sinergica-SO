-- ADR-1716. Fechar o gate congela comandos por item; listas adotadas e histórico permanecem.
-- A integração do Supabase executa statements separados sem uma transação comum.
do $migration$
begin
perform set_config('lock_timeout', '5s', true);
create table pcm.sso_materiais_por_item_gate (
  id boolean primary key default true check (id),
  habilitado boolean not null default false
);
alter table pcm.sso_materiais_por_item_gate enable row level security;
alter table pcm.sso_materiais_por_item_gate force row level security;
revoke all on pcm.sso_materiais_por_item_gate from public, anon, authenticated, service_role;
insert into pcm.sso_materiais_por_item_gate (id) values (true);

create table pcm.sso_materiais_por_item_listas (
  lista_id uuid primary key references pcm.listas_materiais (id),
  revisao_projecao integer not null check (revisao_projecao >= 2)
);
alter table pcm.sso_materiais_por_item_listas enable row level security;
alter table pcm.sso_materiais_por_item_listas force row level security;
revoke all on pcm.sso_materiais_por_item_listas from public, anon, authenticated, service_role;

create table pcm.sso_itens_materiais (
  lista_id uuid not null references pcm.sso_materiais_por_item_listas (lista_id),
  id uuid not null default gen_random_uuid(),
  revisao_linhas integer not null,
  posicao integer not null check (posicao >= 0),
  vigente boolean not null default true,
  origens uuid[] not null default '{}',
  linha jsonb not null,
  requerida numeric check (requerida > 0),
  adquirida numeric check (adquirida >= 0 and requerida is not null and adquirida <= requerida),
  aquisicao boolean not null default false,
  informacao text check (informacao in ('informada_disponivel', 'parcial', 'indisponivel')),
  campo text check (campo in ('recebido', 'faltante', 'parcial', 'errado')),
  encerramento text check (encerramento in ('dispensada', 'concluida')),
  primary key (lista_id, id),
  foreign key (lista_id, revisao_linhas) references pcm.sso_lista_materiais_versoes (lista_id, revisao)
);
create unique index sso_itens_materiais_posicao_vigente
  on pcm.sso_itens_materiais (lista_id, posicao) where vigente;
alter table pcm.sso_itens_materiais enable row level security;
alter table pcm.sso_itens_materiais force row level security;
revoke all on pcm.sso_itens_materiais from public, anon, authenticated, service_role;

  alter table pcm.sso_lista_materiais_eventos drop constraint if exists sso_lista_materiais_eventos_tipo_check;
  -- squawk-ignore constraint-missing-not-valid
  alter table pcm.sso_lista_materiais_eventos add constraint sso_lista_materiais_eventos_tipo_check
    check (tipo in ('disponibilidade', 'excecao', 'aquisicao', 'dispensa', 'conclusao', 'conferencia'));

-- A lista é travada pelos escritores antes de incrementar a revisão. Se o comando legado
-- tentar criar uma versão/evento, a guarda aborta também o UPDATE anterior da lista.
create function pcm.sso_guardar_escrita_material_por_item()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'sso_lista_materiais_eventos'
    and to_jsonb(new)->'dados'->>'fonte' = 'portal' then
    return new;
  end if;
  if exists (select 1 from pcm.sso_materiais_por_item_listas m
    where m.lista_id = new.lista_id and m.revisao_projecao <> new.revisao) then
    raise exception 'lista_exige_operacao_por_item' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function pcm.sso_guardar_escrita_material_por_item() from public, anon, authenticated, service_role;
create trigger sso_guardar_escrita_material_por_item before insert on pcm.sso_lista_materiais_eventos
  for each row execute function pcm.sso_guardar_escrita_material_por_item();
create trigger sso_guardar_escrita_material_por_item before insert on pcm.sso_lista_materiais_versoes
  for each row execute function pcm.sso_guardar_escrita_material_por_item();

create function pcm.sso_quantidade_item_material(p_texto text)
returns numeric language sql immutable set search_path = '' as $$
  select case when p_texto ~ '^[0-9]{1,12}([,.][0-9]{1,6})?$'
    then nullif(replace(p_texto, ',', '.')::numeric, 0) end;
$$;
revoke all on function pcm.sso_quantidade_item_material(text) from public, anon, authenticated, service_role;

create function pcm.sso_estado_item_material(p_item pcm.sso_itens_materiais)
returns text language sql immutable set search_path = '' as $$
  select case
    when (p_item).encerramento is not null then (p_item).encerramento
    when (p_item).campo = 'recebido' then 'informada_disponivel'
    when (p_item).campo = 'parcial' then 'parcial'
    when (p_item).campo in ('faltante', 'errado') then 'indisponivel'
    when (p_item).adquirida = (p_item).requerida then 'informada_disponivel'
    when (p_item).adquirida > 0 then 'parcial'
    when (p_item).informacao in ('informada_disponivel', 'parcial') then (p_item).informacao
    when (p_item).aquisicao then 'aguardando_aquisicao'
    else coalesce((p_item).informacao, 'levantada')
  end;
$$;
revoke all on function pcm.sso_estado_item_material(pcm.sso_itens_materiais) from public, anon, authenticated, service_role;

create function pcm.sso_projetar_estado_lista_materiais(p_lista_id uuid)
returns text language sql stable set search_path = '' as $$
  select case
    when count(*) = 0 then 'levantada'
    when bool_and(estado = 'dispensada') then 'dispensada'
    when bool_and(estado in ('concluida', 'dispensada')) then 'concluida'
    when bool_and(estado in ('informada_disponivel', 'concluida')) then 'informada_disponivel'
    when bool_or(estado in ('informada_disponivel', 'parcial', 'concluida', 'dispensada')) then 'parcial'
    when bool_or(estado = 'aguardando_aquisicao') then 'aguardando_aquisicao'
    when bool_and(estado = 'indisponivel') then 'indisponivel'
    else 'levantada'
  end
  from (
    select pcm.sso_estado_item_material(i) as estado
    from pcm.sso_itens_materiais i where i.lista_id = p_lista_id and i.vigente
  ) situacoes;
$$;
revoke all on function pcm.sso_projetar_estado_lista_materiais(uuid) from public, anon, authenticated, service_role;

create function pcm.sso_consultar_itens_materiais(p_lista_id uuid)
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
    ) order by i.posicao), '[]'::jsonb)
    into v_itens from pcm.sso_itens_materiais i where i.lista_id = p_lista_id and i.vigente;
  return jsonb_build_object(
    'adotada', exists (select 1 from pcm.sso_materiais_por_item_listas m where m.lista_id = p_lista_id),
    'habilitada', coalesce((select g.habilitado from pcm.sso_materiais_por_item_gate g where g.id), false),
    'revisao', v_lista.revisao, 'itens', v_itens
  );
end;
$$;
revoke all on function pcm.sso_consultar_itens_materiais(uuid) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_consultar_itens_materiais(uuid) to authenticated;

create function pcm.sso_item_material_tem_registro(p_item pcm.sso_itens_materiais)
returns boolean language sql immutable set search_path = '' as $$
  select (p_item).aquisicao or num_nonnulls(
    (p_item).informacao, (p_item).campo, (p_item).encerramento, (p_item).adquirida
  ) > 0;
$$;
revoke all on function pcm.sso_item_material_tem_registro(pcm.sso_itens_materiais)
  from public, anon, authenticated, service_role;

-- Cada entrada contém os campos do snapshot e, para linhas vigentes conservadas, itemId.
-- Origens explícitas ligam itens novos à divisão, junção ou substituição.
create function pcm.sso_editar_itens_materiais(
  p_lista pcm.listas_materiais, p_revisao integer, p_linhas jsonb, p_motivo text, p_ator uuid
) returns uuid[] language plpgsql set search_path = '' as $$
declare
  v_entrada jsonb;
  v_linha jsonb;
  v_posicao integer;
  v_item pcm.sso_itens_materiais%rowtype;
  v_id uuid;
  v_citados uuid[] := '{}';
  v_originais uuid[];
  v_origens uuid[];
  v_snapshot jsonb;
  v_requerida numeric;
  v_aposentados uuid[];
begin
  if jsonb_typeof(p_linhas) is distinct from 'array'
    or jsonb_array_length(p_linhas) not between 1 and 1000 then
    raise exception 'linhas_invalidas' using errcode = '22023';
  end if;
  select coalesce(array_agg(i.id), '{}') into v_originais from pcm.sso_itens_materiais i
    where i.lista_id = p_lista.id and i.vigente;
  select coalesce(jsonb_agg(e.linha - 'itemId' - 'origens' order by e.posicao), '[]'::jsonb)
    into v_snapshot from jsonb_array_elements(p_linhas) with ordinality e(linha, posicao);
  insert into pcm.sso_lista_materiais_versoes (lista_id, revisao, linhas, criado_por)
    values (p_lista.id, p_revisao, v_snapshot, p_ator);
  update pcm.sso_itens_materiais set vigente = false where lista_id = p_lista.id and vigente;

  for v_entrada, v_posicao in
    select e.linha, (e.posicao - 1)::integer
      from jsonb_array_elements(p_linhas) with ordinality e(linha, posicao)
  loop
    v_linha := v_entrada - 'itemId' - 'origens';
    if jsonb_typeof(v_linha) is distinct from 'object'
      or v_linha - 'descricao' - 'quantidade' - 'unidade' - 'trechosOriginais' <> '{}'::jsonb
      or jsonb_typeof(v_linha->'descricao') is distinct from 'string'
      or length(btrim(v_linha->>'descricao')) not between 1 and 4000
      or coalesce(jsonb_typeof(v_linha->'quantidade'), '') not in ('string', 'null')
      or coalesce(jsonb_typeof(v_linha->'unidade'), '') not in ('string', 'null')
      or (jsonb_typeof(v_linha->'quantidade') = 'string' and length(btrim(v_linha->>'quantidade')) not between 1 and 200)
      or (jsonb_typeof(v_linha->'unidade') = 'string' and length(btrim(v_linha->>'unidade')) not between 1 and 200)
      or jsonb_typeof(v_linha->'trechosOriginais') is distinct from 'array' then
      raise exception 'linha_invalida' using errcode = '22023';
    end if;
    if jsonb_array_length(v_linha->'trechosOriginais') not between 1 and 1000 or exists (
      select 1 from jsonb_array_elements(v_linha->'trechosOriginais') t(trecho)
      where jsonb_typeof(t.trecho) <> 'string' or not exists (
        select 1 from regexp_split_to_table(p_lista.texto_original, E'\r\n|\n|\r') f(trecho)
        where f.trecho = t.trecho #>> '{}' and length(btrim(f.trecho)) > 0
      )
    ) then raise exception 'evidencia_invalida' using errcode = '22023'; end if;
    v_id := (v_entrada->>'itemId')::uuid;
    v_requerida := pcm.sso_quantidade_item_material(v_linha->>'quantidade');
    select coalesce(array_agg(distinct o.id::uuid), '{}') into v_origens
      from jsonb_array_elements_text(coalesce(v_entrada->'origens', '[]'::jsonb)) o(id);
    if not v_origens <@ v_originais then
      raise exception 'origem_item_invalida' using errcode = '22023';
    end if;
    if v_id is not null then
      if not v_id = any(v_originais) or v_id = any(v_citados) or cardinality(v_origens) > 0 then
        raise exception 'item_material_invalido' using errcode = '22023';
      end if;
      v_citados := array_append(v_citados, v_id);
      select i.* into strict v_item from pcm.sso_itens_materiais i
        where i.lista_id = p_lista.id and i.id = v_id;
      if v_item.linha->>'quantidade' is distinct from v_linha->>'quantidade'
        and pcm.sso_item_material_tem_registro(v_item) then
        raise exception 'quantidade_exige_reconciliacao' using errcode = '23514';
      end if;
      if v_item.linha->>'descricao' is distinct from v_linha->>'descricao'
        or v_item.linha->>'unidade' is distinct from v_linha->>'unidade' then
        v_origens := array[v_id];
        v_id := null;
      end if;
    end if;
    if v_id is null then
      insert into pcm.sso_itens_materiais (lista_id, revisao_linhas, posicao, linha, requerida, origens)
        values (p_lista.id, p_revisao, v_posicao, v_linha, v_requerida, v_origens);
    else
      update pcm.sso_itens_materiais set vigente = true, revisao_linhas = p_revisao,
        posicao = v_posicao, linha = v_linha, requerida = v_requerida
        where lista_id = p_lista.id and id = v_id;
    end if;
  end loop;
  select coalesce(array_agg(i.id order by i.id), '{}') into v_aposentados
    from pcm.sso_itens_materiais i where i.lista_id = p_lista.id and i.id = any(v_originais)
      and not i.vigente;
  if p_motivo is null and exists (
    select 1 from pcm.sso_itens_materiais i where i.lista_id = p_lista.id
      and i.id = any(v_aposentados) and pcm.sso_item_material_tem_registro(i)
  ) then
    raise exception 'aposentar_item_exige_motivo' using errcode = '23514';
  end if;
  return v_aposentados;
end;
$$;
revoke all on function pcm.sso_editar_itens_materiais(pcm.listas_materiais, integer, jsonb, text, uuid)
  from public, anon, authenticated, service_role;

create function pcm.sso_operar_itens_materiais(
  p_request_id uuid, p_lista_id uuid, p_expected_revision integer, p_operacao text, p_dados jsonb
) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_ator uuid := auth.uid();
  v_lista pcm.listas_materiais%rowtype;
  v_snapshot pcm.sso_lista_materiais_versoes%rowtype;
  v_comando pcm.sso_lista_materiais_comandos%rowtype;
  v_payload jsonb;
  v_resultado jsonb;
  v_revisao integer;
  v_estado text;
  v_adotada boolean;
  v_itens uuid[];
  v_alvos jsonb;
  v_adquirida numeric;
  v_situacao text := p_dados->>'situacao';
  v_motivo text := p_dados->>'motivo';
  v_chaves text[];
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'isolamento_nao_suportado' using errcode = '25001';
  end if;
  if v_ator is null or p_request_id is null or p_lista_id is null
    or coalesce(p_expected_revision, 0) < 1 or p_operacao is null
    or jsonb_typeof(p_dados) is distinct from 'object' or octet_length(p_dados::text) > 300000 then
    raise exception 'parametros_invalidos' using errcode = '22023';
  end if;
  if not pg_try_advisory_xact_lock_shared(hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then
    raise exception 'autorizacao_em_alteracao' using errcode = '55P03';
  end if;
  perform 1 from pcm.sso_materiais_por_item_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'materiais_por_item_bloqueados' using errcode = '55000'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text, 0));
  select l.* into v_lista from pcm.listas_materiais l where l.id = p_lista_id for update;
  if not found or config.sso_autorizar_acao('material.gerir', v_lista.cliente_id) is not true then
    raise exception 'lista_nao_encontrada_ou_sem_acesso' using errcode = '42501';
  end if;
  perform config.sso_exigir_cliente_no_escopo(v_lista.cliente_id);
  perform 1 from pcm.ordens_servico os where os.id = v_lista.ordem_servico_id
    and os.client_id = v_lista.cliente_id and os.deleted_at is null for share;
  if not found then raise exception 'lista_nao_encontrada_ou_sem_acesso' using errcode = '42501'; end if;

  v_payload := jsonb_build_object('operacao', 'por_item:' || p_operacao, 'listaId', p_lista_id,
    'expectedRevision', p_expected_revision, 'dados', p_dados);
  select c.* into v_comando from pcm.sso_lista_materiais_comandos c where c.request_id = p_request_id;
  if found then
    if v_comando.ator_id is distinct from v_ator or v_comando.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_comando.resultado;
  end if;
  if v_lista.revisao <> p_expected_revision then raise exception 'revisao_obsoleta' using errcode = '40001'; end if;
  if v_lista.estado = 'concluida' then raise exception 'lista_materiais_concluida' using errcode = '23514'; end if;
  v_revisao := v_lista.revisao + 1;
  select exists (select 1 from pcm.sso_materiais_por_item_listas m where m.lista_id = p_lista_id) into v_adotada;
  if p_operacao = 'adotar' then
    if p_dados <> '{}'::jsonb or v_adotada or v_lista.estado = 'dispensada' then
      raise exception 'adocao_material_invalida' using errcode = '23514';
    end if;
    select s.* into v_snapshot from pcm.sso_lista_materiais_versoes s
      where s.lista_id = p_lista_id and s.revisao <= v_lista.revisao order by s.revisao desc limit 1;
    if not found or jsonb_array_length(v_snapshot.linhas) = 0 then
      raise exception 'confirme_linhas_antes_da_adocao' using errcode = '23514';
    end if;
    insert into pcm.sso_materiais_por_item_listas (lista_id, revisao_projecao) values (p_lista_id, v_revisao);
    insert into pcm.sso_itens_materiais (lista_id, revisao_linhas, posicao, linha, requerida)
      select p_lista_id, v_snapshot.revisao, (e.posicao - 1)::integer, e.linha,
        pcm.sso_quantidade_item_material(e.linha->>'quantidade')
      from jsonb_array_elements(v_snapshot.linhas) with ordinality e(linha, posicao);
  else
    if not v_adotada then raise exception 'adote_a_lista_antes_de_operar' using errcode = '23514'; end if;
    if v_lista.estado = 'dispensada'
      and (p_operacao <> 'excecao' or v_motivo is distinct from 'novo_levantamento') then
      raise exception 'lista_materiais_dispensada' using errcode = '23514';
    end if;
    update pcm.sso_materiais_por_item_listas set revisao_projecao = v_revisao where lista_id = p_lista_id;
    if p_operacao = 'editar' then
      if p_dados - 'linhas' - 'motivo' <> '{}'::jsonb or (p_dados ? 'motivo'
        and (jsonb_typeof(p_dados->'motivo') <> 'string' or length(btrim(v_motivo)) not between 1 and 4000)) then
        raise exception 'parametros_invalidos' using errcode = '22023';
      end if;
      v_itens := pcm.sso_editar_itens_materiais(v_lista, v_revisao, p_dados->'linhas', btrim(v_motivo), v_ator);
    else
      v_chaves := case p_operacao
        when 'disponibilidade' then array['itens', 'situacao']
        when 'excecao' then array['itens', 'motivo', 'descricao']
        when 'aquisicao' then array['itens', 'adquirida', 'observacao']
        when 'dispensa' then array['itens', 'motivo']
        when 'conferencia' then array['itens', 'observacao']
        when 'conclusao' then array['itens', 'observacao']
      end;
      if v_chaves is null or p_dados - v_chaves <> '{}'::jsonb
        or jsonb_typeof(p_dados->'itens') is distinct from 'array' then
        raise exception 'parametros_invalidos' using errcode = '22023';
      end if;
      if jsonb_array_length(p_dados->'itens') not between 1 and 1000 then
        raise exception 'itens_invalidos' using errcode = '22023';
      end if;
      select array_agg(distinct e.id::uuid) into v_itens from jsonb_array_elements_text(p_dados->'itens') e(id);
      select jsonb_agg(jsonb_build_object('itemId', i.id, 'revisaoLinhas', i.revisao_linhas,
        'posicao', i.posicao, 'descricao', left(i.linha->>'descricao', 200)) order by i.posicao) into v_alvos
        from pcm.sso_itens_materiais i where i.lista_id = p_lista_id and i.vigente and i.id = any(v_itens);
      if coalesce(jsonb_array_length(v_alvos), 0) <> jsonb_array_length(p_dados->'itens') then
        raise exception 'itens_invalidos' using errcode = '22023';
      end if;
      if v_lista.estado = 'dispensada' and cardinality(v_itens) <> (
        select count(*) from pcm.sso_itens_materiais i where i.lista_id = p_lista_id and i.vigente
      ) then
        raise exception 'novo_levantamento_exige_todos_itens' using errcode = '23514';
      end if;
      if exists (select 1 from jsonb_each_text(p_dados - 'itens') e
        where jsonb_typeof(p_dados->e.key) <> 'string'
          or length(btrim(e.value)) not between 1 and 4000) then
        raise exception 'parametros_invalidos' using errcode = '22023';
      end if;
      if exists (select 1 from pcm.sso_itens_materiais i where i.lista_id = p_lista_id
        and i.id = any(v_itens) and (i.encerramento = 'concluida'
          or (i.encerramento = 'dispensada' and not
            (p_operacao = 'excecao' and v_motivo is not distinct from 'novo_levantamento')))) then
        raise exception 'item_material_encerrado' using errcode = '23514';
      end if;

      case p_operacao
        when 'disponibilidade' then
          if coalesce(v_situacao, '') not in ('informada_disponivel', 'parcial', 'indisponivel') then
            raise exception 'disponibilidade_invalida' using errcode = '22023';
          end if;
          update pcm.sso_itens_materiais set informacao = v_situacao where lista_id = p_lista_id and id = any(v_itens);
        when 'conferencia' then
          update pcm.sso_itens_materiais set campo = 'recebido' where lista_id = p_lista_id and id = any(v_itens);
        when 'excecao' then
          if coalesce(v_motivo, '') not in ('faltante', 'parcial', 'errado', 'novo_levantamento')
            or p_dados->>'descricao' is null or length(btrim(p_dados->>'descricao')) not between 1 and 4000 then
            raise exception 'excecao_invalida' using errcode = '22023';
          end if;
          if v_motivo = 'novo_levantamento' then
            update pcm.sso_itens_materiais set campo = null, informacao = null,
              encerramento = null, aquisicao = false, adquirida = null
              where lista_id = p_lista_id and id = any(v_itens);
          else
            update pcm.sso_itens_materiais set campo = v_motivo where lista_id = p_lista_id and id = any(v_itens);
          end if;
        when 'aquisicao' then
          if v_lista.responsavel <> 'sinergica' then
            raise exception 'aquisicao_exige_responsavel_sinergica' using errcode = '23514';
          end if;
          if p_dados ? 'adquirida' then
            if jsonb_typeof(p_dados->'adquirida') <> 'string'
              or coalesce(p_dados->>'adquirida', '') !~ '^[0-9]{1,12}([,.][0-9]{1,6})?$'
              or cardinality(v_itens) <> 1 then
              raise exception 'quantidade_adquirida_invalida' using errcode = '22023';
            end if;
            v_adquirida := replace(p_dados->>'adquirida', ',', '.')::numeric;
            if exists (select 1 from pcm.sso_itens_materiais i where i.lista_id = p_lista_id
              and i.id = any(v_itens) and (i.requerida is null or v_adquirida > i.requerida)) then
              raise exception 'quantidade_adquirida_invalida' using errcode = '22023';
            end if;
            if nullif(btrim(p_dados->>'observacao'), '') is null and exists (
              select 1 from pcm.sso_itens_materiais i where i.lista_id = p_lista_id
                and i.id = any(v_itens) and i.adquirida > v_adquirida
            ) then raise exception 'correcao_aquisicao_exige_motivo' using errcode = '23514'; end if;
          end if;
          update pcm.sso_itens_materiais set aquisicao = true, adquirida = coalesce(v_adquirida, adquirida)
            where lista_id = p_lista_id and id = any(v_itens);
        when 'dispensa' then
          if coalesce(length(btrim(v_motivo)), 0) not between 1 and 4000 then
            raise exception 'dispensa_invalida' using errcode = '22023';
          end if;
          update pcm.sso_itens_materiais set encerramento = 'dispensada'
            where lista_id = p_lista_id and id = any(v_itens);
        when 'conclusao' then
          if exists (select 1 from pcm.sso_itens_materiais i where i.lista_id = p_lista_id
            and i.id = any(v_itens) and pcm.sso_estado_item_material(i) <> 'informada_disponivel') then
            raise exception 'item_material_nao_disponivel' using errcode = '23514';
          end if;
          update pcm.sso_itens_materiais set encerramento = 'concluida'
            where lista_id = p_lista_id and id = any(v_itens);
      end case;

      insert into pcm.sso_lista_materiais_eventos (lista_id, revisao, tipo, dados, ator_id)
        values (p_lista_id, v_revisao, p_operacao, (p_dados - 'itens')
          || jsonb_build_object('itens', v_alvos, 'fonte', case
            when p_operacao = 'disponibilidade' then v_lista.responsavel
            when p_operacao in ('excecao', 'conferencia') then 'campo'
            when p_operacao = 'aquisicao' then 'sinergica'
            else 'pcm' end), v_ator);
    end if;
  end if;
  v_estado := pcm.sso_projetar_estado_lista_materiais(p_lista_id);
  update pcm.listas_materiais set estado = v_estado, revisao = v_revisao where id = p_lista_id;
  insert into audit.events (actor_id, action, entity, entity_id, payload)
    values (v_ator, 'material.por_item.' || p_operacao, 'listas_materiais', p_lista_id,
      jsonb_build_object('requestId', p_request_id, 'clienteId', v_lista.cliente_id,
        'revision', v_revisao, 'itens', v_itens, 'motivo', v_motivo));
  v_resultado := jsonb_build_object('aggregateId', p_lista_id, 'revision', v_revisao,
    'state', v_estado, 'requestId', p_request_id);
  insert into pcm.sso_lista_materiais_comandos (request_id, ator_id, payload, resultado)
    values (p_request_id, v_ator, v_payload, v_resultado);
  return v_resultado;
end;
$$;
revoke all on function pcm.sso_operar_itens_materiais(uuid, uuid, integer, text, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function pcm.sso_operar_itens_materiais(uuid, uuid, integer, text, jsonb) to authenticated;

-- Preserve o recibo, o vínculo do síndico e o escopo geral da declaração.
create or replace function pcm.sso_portal_informar_material(p_request_id uuid, p_lista_id uuid,
  p_expected_revision integer, p_situacao text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_lista pcm.listas_materiais%rowtype; v_comando pcm.sso_portal_materiais_comandos%rowtype;
  v_payload jsonb; v_resultado jsonb; v_por_item boolean;
begin
  if auth.uid() is null or p_request_id is null or p_lista_id is null or p_expected_revision is null
    or p_expected_revision < 1 or p_situacao is null
    or p_situacao not in ('informada_disponivel', 'parcial', 'indisponivel') then
    raise exception 'parametros_invalidos' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('portal-material:' || p_request_id::text, 0));
  select * into v_lista from pcm.listas_materiais where id = p_lista_id for update;
  if not found or v_lista.responsavel <> 'cliente' or not exists (
    select 1 from config.usuario_cliente uc join config.usuarios u on u.user_id = uc.user_id
    where uc.user_id = auth.uid() and uc.cliente_id = v_lista.cliente_id and u.ativo and u.papel = 'cliente-sindico'
  ) or not exists (select 1 from pcm.sso_portal_materiais_publicacoes p where p.lista_id = p_lista_id
    and p.revisao_lista = (select max(ultima.revisao_lista) from pcm.sso_portal_materiais_publicacoes ultima where ultima.lista_id=p_lista_id)
    and p.revisao_lista >= coalesce((select max(v.revisao) from pcm.sso_lista_materiais_versoes v where v.lista_id = p_lista_id), 1)
    and (not coalesce((select habilitado from pcm.portal_material_visibilidade_gate where id),false)
      or coalesce((select e.acao from pcm.portal_material_visibilidade_eventos e where e.lista_id=p.lista_id and e.revisao_publicacao=p.revisao_lista order by e.sequencia desc limit 1),'publicar') <> 'retirar'))
    or not exists (select 1 from pcm.ordens_servico o where o.id = v_lista.ordem_servico_id
      and o.client_id = v_lista.cliente_id and o.deleted_at is null) then
    raise exception 'lista_nao_encontrada_ou_sem_acesso' using errcode = '42501'; end if;
  v_payload := jsonb_build_object('operacao', 'informar', 'listaId', p_lista_id,
    'expectedRevision', p_expected_revision, 'situacao', p_situacao);
  select * into v_comando from pcm.sso_portal_materiais_comandos where request_id = p_request_id;
  if found then
    if v_comando.ator_id is distinct from auth.uid() or v_comando.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505'; end if;
    return v_comando.resultado;
  end if;
  if v_lista.revisao <> p_expected_revision then raise exception 'revisao_obsoleta' using errcode = '40001'; end if;
  select exists (select 1 from pcm.sso_materiais_por_item_listas m where m.lista_id = p_lista_id) into v_por_item;
  update pcm.listas_materiais set estado = case when v_por_item then estado else p_situacao end, revisao = revisao + 1
    where id = p_lista_id returning * into v_lista;
  insert into pcm.sso_lista_materiais_eventos(lista_id, revisao, tipo, dados, ator_id)
    values (p_lista_id, v_lista.revisao, 'disponibilidade', jsonb_build_object('situacao', p_situacao)
      || case when v_por_item then jsonb_build_object('fonte', 'portal') else '{}'::jsonb end, auth.uid());
  insert into audit.events(actor_id, action, entity, entity_id, payload)
    values (auth.uid(), 'material.disponibilidade_portal', 'listas_materiais', p_lista_id,
      jsonb_build_object('requestId', p_request_id, 'clienteId', v_lista.cliente_id, 'revision', v_lista.revisao));
  v_resultado := jsonb_build_object('aggregateId', p_lista_id, 'revision', v_lista.revisao,
    'state', v_lista.estado, 'requestId', p_request_id)
    || case when v_por_item then jsonb_build_object('situacaoDeclarada', p_situacao) else '{}'::jsonb end;
  insert into pcm.sso_portal_materiais_comandos(request_id, ator_id, payload, resultado)
    values (p_request_id, auth.uid(), v_payload, v_resultado);
  return v_resultado;
end;
$$;

-- Mantém o contrato da consulta da OS e identifica os itens da exceção.
create or replace function pcm.sso_listar_excecoes_materiais_os(p_cliente_id uuid,p_os_id uuid,p_apos_lista uuid,p_apos_revisao integer,p_limite integer)
returns table(lista_id uuid,revisao integer,motivo text,descricao text,revisao_linhas integer,posicao integer,ator_id uuid,criado_em timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if p_cliente_id is null or p_os_id is null or p_limite is null or p_limite not between 1 and 100 or ((p_apos_lista is null)<>(p_apos_revisao is null)) or (p_apos_revisao is not null and p_apos_revisao<1) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_acao('material.gerir',p_cliente_id) is not true or not exists(select 1 from pcm.ordens_servico o where o.id=p_os_id and o.client_id=p_cliente_id and o.deleted_at is null) then raise exception 'os_nao_encontrada_ou_sem_acesso' using errcode='42501'; end if;
  return query select l.id, e.revisao, e.dados->>'motivo',
    concat_ws(' · ', e.dados->>'descricao', 'Itens: ' || alvos.nomes),
    case when unico.dados->>'revisaoLinhas' ~ '^[0-9]{1,9}$' then (unico.dados->>'revisaoLinhas')::integer end,
    case when unico.dados->>'posicao' ~ '^[0-9]{1,4}$' then (unico.dados->>'posicao')::integer end,
    e.ator_id, e.criado_em
    from pcm.listas_materiais l join pcm.sso_lista_materiais_eventos e
      on e.lista_id = l.id and e.tipo = 'excecao'
    cross join lateral (select case when jsonb_typeof(e.dados->'itens') = 'array'
      then e.dados->'itens' else '[]'::jsonb end as itens) escopo
    cross join lateral (select case when jsonb_array_length(escopo.itens) = 1
      then escopo.itens->0 else e.dados end as dados) unico
    cross join lateral (
      select string_agg(x.item->>'descricao', ', ' order by x.posicao) as nomes
      from jsonb_array_elements(escopo.itens) with ordinality x(item, posicao)
    ) alvos
    where l.cliente_id = p_cliente_id and l.ordem_servico_id = p_os_id
      and (p_apos_lista is null or (l.id, e.revisao) > (p_apos_lista, p_apos_revisao))
    order by l.id, e.revisao limit p_limite;
end;
$$;
end;
$migration$;
