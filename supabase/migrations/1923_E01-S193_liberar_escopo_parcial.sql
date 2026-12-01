-- E01-S193 (fatia S2, ADR-proposta Backlog §4.3 M2): "Liberar escopo" parcial em UM passo.
--
-- Hoje a liberação parcial são duas chamadas do front: dividir a composição (0895) e liberar o
-- destino (1860). Se a segunda falhar, sobra uma composição dividida e não liberada. Este wrapper
-- faz as duas na MESMA transação (é uma função só): ou o Chamado nasce em Demanda com a parcela
-- escolhida e o restante fica no Item de Backlog, ou nada muda.
--
-- * Seleção = todas as Pendências da composição → liberação integral (1860) com o mesmo request_id.
-- * Seleção parcial → dividir (0895) + liberar o destino (1860), com request_id, destino e
--   request_id da liberação DERIVADOS do request_id do pedido (md5 → uuid). Um retry com o mesmo
--   pedido cai na idempotência das duas RPCs de base e devolve o mesmo resultado, sem duplicar.
-- * Sem gate próprio: herda os gates de 0895 (divisão) e de 0890/1860 (promoção) e as
--   capacidades exigidas por elas (execucao.validar + chamado.escopo.gerir + backlog.promover).
--   Em produção os gates seguem fechados (runbooks/backlog-aprovado-ativacao.md).
-- * Efeito colateral herdado de 0895 (deliberado lá): o restante perde o GUTD e precisa ser
--   repriorizado.
--
-- Reversão: drop function pcm.sso_liberar_escopo_parcial_backlog(uuid,uuid,uuid,integer,jsonb,uuid,text,text,text);

create function pcm.sso_liberar_escopo_parcial_backlog(
  p_request_id uuid,
  p_cliente_id uuid,
  p_composicao_id uuid,
  p_expected_revision integer,
  p_pendencias jsonb,
  p_chamado_id uuid,
  p_titulo text,
  p_descricao text,
  p_motivo text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_div_request uuid;
  v_destino uuid;
  v_lib_request uuid;
  v_total integer;
  v_selecionadas integer;
  v_na_composicao integer;
  v_resultado jsonb;
begin
  if p_request_id is null or p_cliente_id is null or p_composicao_id is null or p_chamado_id is null
    or jsonb_typeof(p_pendencias) is distinct from 'array' then
    raise exception 'pedido_invalido' using errcode = '22023';
  end if;
  if jsonb_array_length(p_pendencias) not between 1 and 100
    or exists (select 1 from jsonb_array_elements(p_pendencias) x(item)
               where jsonb_typeof(item) is distinct from 'string'
                  or (item #>> '{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
    raise exception 'itens_invalidos' using errcode = '22023';
  end if;
  select count(distinct (item #>> '{}')::uuid) into v_selecionadas from jsonb_array_elements(p_pendencias) x(item);
  if v_selecionadas <> jsonb_array_length(p_pendencias) then
    raise exception 'itens_duplicados' using errcode = '22023';
  end if;

  v_div_request := md5('sso-liberar-parcial:divisao:' || p_request_id::text)::uuid;
  v_destino := md5('sso-liberar-parcial:destino:' || p_request_id::text)::uuid;
  v_lib_request := md5('sso-liberar-parcial:liberacao:' || p_request_id::text)::uuid;

  -- Retry de um pedido parcial já dividido: as duas RPCs de base devolvem o resultado gravado. A
  -- divisão é chamada de novo de propósito: pedido com o mesmo request_id e outra seleção cai em
  -- request_id_conflitante (23505) em vez de liberar o destino antigo calado.
  if exists (select 1 from pcm.sso_divisoes_backlog where request_id = v_div_request) then
    perform pcm.sso_dividir_composicao_backlog(v_div_request, p_cliente_id, p_composicao_id, p_expected_revision, v_destino, p_pendencias, p_motivo);
    v_resultado := pcm.sso_liberar_escopo_backlog(v_lib_request, p_cliente_id, v_destino, 1, p_chamado_id, p_titulo, p_descricao);
    return v_resultado || jsonb_build_object('parcial', true, 'composicaoLiberadaId', v_destino, 'composicaoRestanteId', p_composicao_id);
  end if;
  -- Retry de um pedido integral já liberado.
  if exists (select 1 from pcm.sso_promocoes_backlog where request_id = p_request_id) then
    v_resultado := pcm.sso_liberar_escopo_backlog(p_request_id, p_cliente_id, p_composicao_id, p_expected_revision, p_chamado_id, p_titulo, p_descricao);
    return v_resultado || jsonb_build_object('parcial', false, 'composicaoLiberadaId', p_composicao_id, 'composicaoRestanteId', null);
  end if;

  -- A composição e o pertencimento são conferidos de novo (com lock e capacidade) pelas RPCs de
  -- base; aqui a contagem só decide o caminho. Composição de outro Cliente conta 0 e cai na
  -- recusa da própria RPC de base (composicao_indisponivel).
  select count(*) into v_total
    from pcm.sso_backlog_pendencias b
    join pcm.sso_backlog_composicoes c on c.id = b.composicao_id and c.cliente_id = p_cliente_id
    where b.composicao_id = p_composicao_id;
  select count(*) into v_na_composicao
    from pcm.sso_backlog_pendencias b
    where b.composicao_id = p_composicao_id
      and b.pendencia_id in (select (item #>> '{}')::uuid from jsonb_array_elements(p_pendencias) x(item));

  if v_total > 0 and v_na_composicao = v_total and v_selecionadas = v_total then
    v_resultado := pcm.sso_liberar_escopo_backlog(p_request_id, p_cliente_id, p_composicao_id, p_expected_revision, p_chamado_id, p_titulo, p_descricao);
    return v_resultado || jsonb_build_object('parcial', false, 'composicaoLiberadaId', p_composicao_id, 'composicaoRestanteId', null);
  end if;

  perform pcm.sso_dividir_composicao_backlog(v_div_request, p_cliente_id, p_composicao_id, p_expected_revision, v_destino, p_pendencias, p_motivo);
  v_resultado := pcm.sso_liberar_escopo_backlog(v_lib_request, p_cliente_id, v_destino, 1, p_chamado_id, p_titulo, p_descricao);
  return v_resultado || jsonb_build_object('parcial', true, 'composicaoLiberadaId', v_destino, 'composicaoRestanteId', p_composicao_id);
end;
$$;

revoke all on function pcm.sso_liberar_escopo_parcial_backlog(uuid, uuid, uuid, integer, jsonb, uuid, text, text, text)
  from public, anon, authenticated, service_role;
grant execute on function pcm.sso_liberar_escopo_parcial_backlog(uuid, uuid, uuid, integer, jsonb, uuid, text, text, text)
  to authenticated;

comment on function pcm.sso_liberar_escopo_parcial_backlog(uuid, uuid, uuid, integer, jsonb, uuid, text, text, text) is
  'E01-S193 S2: libera todo ou parte de um Item de Backlog como Chamado em Demanda numa transação só (0895 + 1860), idempotente por request_id.';
