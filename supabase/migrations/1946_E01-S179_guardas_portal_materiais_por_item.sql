-- ADR-1719. Iguala a validação da leitura por item ao contrato mediado da migration 1382.
do $migration$
begin
perform set_config('lock_timeout', '5s', true);

-- Quantidade requerida pode ser indeterminada antes de qualquer aquisição.
if not exists (
  select 1 from pg_constraint
    where conrelid = 'pcm.sso_itens_materiais'::regclass and conname = 'sso_itens_materiais_quantidade_adquirida_check'
) then
  alter table pcm.sso_itens_materiais
    drop constraint sso_itens_materiais_check,
    add constraint sso_itens_materiais_quantidade_adquirida_check
      check (adquirida is null or (requerida is not null and adquirida between 0 and requerida)) not valid;
end if;

create or replace function pcm.sso_portal_sanitizar_linhas_materiais(p_linhas jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
begin
  if jsonb_typeof(p_linhas) is distinct from 'array' then
    raise exception 'lista_indisponivel' using errcode = '42501';
  end if;
  if jsonb_array_length(p_linhas) > 100 or exists (
    select 1 from jsonb_array_elements(p_linhas) e(linha)
      where jsonb_typeof(e.linha) is distinct from 'object'
        or jsonb_typeof(e.linha->'descricao') is distinct from 'string'
        or coalesce(jsonb_typeof(e.linha->'quantidade'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(e.linha->'unidade'), 'null') not in ('string', 'null')
  ) then
    raise exception 'lista_indisponivel' using errcode = '42501';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'descricao', e.linha->'descricao', 'quantidade', coalesce(e.linha->'quantidade', 'null'::jsonb),
      'unidade', coalesce(e.linha->'unidade', 'null'::jsonb)) order by e.posicao), '[]'::jsonb)
    from jsonb_array_elements(p_linhas) with ordinality e(linha, posicao)
  );
end;
$$;
revoke all on function pcm.sso_portal_sanitizar_linhas_materiais(jsonb) from public, anon, authenticated, service_role;

create or replace function pcm.sso_portal_listar_materiais_por_item(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid)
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
    select l.id, l.ordem_servico_id, l.responsavel, l.estado, l.revisao,
      pcm.sso_portal_sanitizar_linhas_materiais(l.linhas), l.publicado_em,
      l.ultima_informacao_em, case when l.ultima_informacao_por = p_ator_id then p_ator_id end,
      l.excecao_atual, publicos.itens
    from pcm.sso_portal_listar_materiais(p_cliente_id, p_os_id, p_apos) l
    left join lateral (
      select jsonb_agg(
        jsonb_build_object('itemId', i.id, 'estado', pcm.sso_estado_item_material(i),
          'informacao', i.informacao, 'campo', i.campo, 'adquirida', i.adquirida::text,
          'saldo', (i.requerida - coalesce(i.adquirida, 0))::text,
          'solicitado', s.item_id is not null, 'solicitada', s.quantidade::text,
          'podeDeclarar', coalesce(v_pcm_habilitado, false) and l.estado not in ('concluida', 'dispensada')
            and l.responsavel = 'cliente' and i.encerramento is null,
          'podeSolicitar', coalesce(v_pcm_habilitado, false) and l.estado not in ('concluida', 'dispensada')
            and l.responsavel = 'sinergica' and i.encerramento is null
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
end;
$migration$;

-- Valida depois de liberar o lock exclusivo da troca no executor de produção.
do $validar$
begin
  perform set_config('lock_timeout', '5s', true);
  alter table pcm.sso_itens_materiais validate constraint sso_itens_materiais_quantidade_adquirida_check;
end;
$validar$;
