-- E00-S46 — Escopo por Cliente, fatia F2: Preventiva e Agenda (ADR-1713).
--
-- 1. Guarda estrita (baixo 2 da revisão do #192): `config.sso_exigir_cliente_no_escopo(null)`
--    passava, porque nulo era "linha sem Cliente". Em RPC, Cliente nulo quase sempre é id que não
--    resolveu (linha inexistente ou de outro lugar); a guarda passa a recusar com o mesmo 42501
--    `sem_acesso`. `sso_cliente_no_escopo(null)` continua true: é a semântica de LINHA (policies).
-- 2. Restritivas `escopo_cliente` em:
--      agenda_tecnico, planos_preventivos                      (coluna cliente_id)
--      ocorrencias_preventivas → planos_preventivos            (filha: exists no pai)
--      avaliacoes_preventivas  → ocorrencias_preventivas       (filha: exists no pai)
--      achados_preventivos     → avaliacoes_preventivas (+ backlog_os_id, se houver, visível)
--    Ativo de outro Cliente em planos_preventivos (o padrão do MÉDIO-1) já é recusado pelo trigger
--    trg_plano_preventivo_validar_alvo (sistema/equipamento têm de ser do cliente_id da linha).
-- 3. `pcm.sso_estados_legadas_inertes` (baseline F2 do lint) passa pela guarda.
-- 4. `pcm.sso_listar_excecoes_materiais_os` (corpo da 1936 do #207, P-07) passa pela guarda.
--
-- Gate desligado (padrão em produção): nada muda; `sso_escopo_cliente_global()` = true.
--
-- Reverso: drop policy escopo_cliente nas 5 tabelas; recriar sso_estados_legadas_inertes e
-- sso_listar_excecoes_materiais_os sem a linha `perform config.sso_exigir_cliente_no_escopo`; recriar sso_exigir_cliente_no_escopo da
-- 1932.

-- ---------------------------------------------------------------------------------------------
-- 1. Guarda estrita
-- ---------------------------------------------------------------------------------------------
create or replace function config.sso_exigir_cliente_no_escopo(p_cliente uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  -- Nulo em RPC = Cliente não resolvido: recusa (nunca "linha sem Cliente").
  if p_cliente is null or not config.sso_cliente_no_escopo(p_cliente) then
    raise exception 'sem_acesso' using errcode = '42501',
      hint = 'Cliente ausente ou fora do escopo do usuário (ADR-1713).';
  end if;
end;
$$;
revoke all on function config.sso_exigir_cliente_no_escopo(uuid) from public, anon;
grant execute on function config.sso_exigir_cliente_no_escopo(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Restritivas
-- ---------------------------------------------------------------------------------------------
drop policy if exists escopo_cliente on pcm.agenda_tecnico;
create policy escopo_cliente on pcm.agenda_tecnico as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]));

drop policy if exists escopo_cliente on pcm.planos_preventivos;
create policy escopo_cliente on pcm.planos_preventivos as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]));

drop policy if exists escopo_cliente on pcm.ocorrencias_preventivas;
create policy escopo_cliente on pcm.ocorrencias_preventivas as restrictive for all to authenticated
  using (exists (select 1 from pcm.planos_preventivos p where p.id = ocorrencias_preventivas.plano_id))
  with check (exists (select 1 from pcm.planos_preventivos p where p.id = ocorrencias_preventivas.plano_id));

drop policy if exists escopo_cliente on pcm.avaliacoes_preventivas;
create policy escopo_cliente on pcm.avaliacoes_preventivas as restrictive for all to authenticated
  using (exists (select 1 from pcm.ocorrencias_preventivas o where o.id = avaliacoes_preventivas.ocorrencia_id))
  with check (exists (select 1 from pcm.ocorrencias_preventivas o where o.id = avaliacoes_preventivas.ocorrencia_id));

drop policy if exists escopo_cliente on pcm.achados_preventivos;
create policy escopo_cliente on pcm.achados_preventivos as restrictive for all to authenticated
  using (exists (select 1 from pcm.avaliacoes_preventivas a where a.id = achados_preventivos.avaliacao_id)
    and (achados_preventivos.backlog_os_id is null
         or exists (select 1 from pcm.ordens_servico o where o.id = achados_preventivos.backlog_os_id)))
  with check (exists (select 1 from pcm.avaliacoes_preventivas a where a.id = achados_preventivos.avaliacao_id)
    and (achados_preventivos.backlog_os_id is null
         or exists (select 1 from pcm.ordens_servico o where o.id = achados_preventivos.backlog_os_id)));

-- ---------------------------------------------------------------------------------------------
-- 3. sso_estados_legadas_inertes: mesmo corpo da versão vigente + guarda de escopo
-- ---------------------------------------------------------------------------------------------
create or replace function pcm.sso_estados_legadas_inertes(p_cliente uuid, p_legadas uuid[])
 returns table(legada_id uuid, estado text)
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_id uuid;v_leg pcm.ocorrencias_preventivas%rowtype;v_res jsonb;v_n integer;
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001';end if;
 if auth.uid() is null or not (coalesce(auth.jwt()->>'user_role','')='superadmin' or coalesce(auth.jwt()->'user_modulos'->>'pcm','') in ('leitura','escrita')) then raise exception 'sem_acesso' using errcode='42501';end if;
 if p_cliente is null or p_legadas is null or cardinality(p_legadas) not between 1 and 100 or array_position(p_legadas,null) is not null then raise exception 'parametros_invalidos' using errcode='22023';end if;
 -- E00-S46 F2: Cliente fora do escopo do usuário não é consultado (ADR-1713).
 perform config.sso_exigir_cliente_no_escopo(p_cliente);
 if (select count(distinct x) from unnest(p_legadas) x)<>cardinality(p_legadas) then raise exception 'ids_duplicados' using errcode='22023';end if;
 perform 1 from pcm.ocorrencias_preventivas l join pcm.planos_preventivos p on p.id=l.plano_id and p.cliente_id=p_cliente where l.id=any(p_legadas) and l.origem='legado' for share of l,p nowait;
 select count(*) into v_n from pcm.ocorrencias_preventivas l join pcm.planos_preventivos p on p.id=l.plano_id and p.cliente_id=p_cliente where l.id=any(p_legadas) and l.origem='legado';
 if v_n<>cardinality(p_legadas) then raise exception 'ocorrencia_indisponivel' using errcode='42501';end if;
 foreach v_id in array p_legadas loop
  select * into v_leg from pcm.ocorrencias_preventivas where id=v_id for share nowait;
  if not exists(select 1 from pcm.sso_declaracoes_legada_inerte x where x.legada_id=v_id and x.cliente_id=p_cliente) then
   legada_id:=v_id;estado:='normal';return next;continue;
  end if;
  v_res:=pcm.sso_reserva_rascunho_vigente(v_leg.plano_id,v_leg.indice,null,null);
  if v_res is null or v_res->>'decisao' is distinct from 'somente_sso' or v_res->>'clienteId' is distinct from p_cliente::text
   or not exists(select 1 from pcm.sso_declaracoes_legada_inerte x where x.legada_id=v_id and x.cliente_id=p_cliente and x.escolha_request_id=(v_res->>'escolhaRequestId')::uuid) then
   raise exception 'declaracao_exige_reconciliacao' using errcode='23514';end if;
  legada_id:=v_id;estado:='substituida';return next;
 end loop;
end; $function$;

-- ---------------------------------------------------------------------------------------------
-- 4. sso_listar_excecoes_materiais_os: corpo vigente (1936_E01-S179, #207) + guarda de escopo.
--    Já exigia sso_autorizar_acao('material.gerir', cliente), que implica o Cliente no escopo;
--    a guarda explícita é defesa em profundidade e mantém a RPC na regra do lint.
-- ---------------------------------------------------------------------------------------------
create or replace function pcm.sso_listar_excecoes_materiais_os(p_cliente_id uuid,p_os_id uuid,p_apos_lista uuid,p_apos_revisao integer,p_limite integer)
returns table(lista_id uuid,revisao integer,motivo text,descricao text,revisao_linhas integer,posicao integer,ator_id uuid,criado_em timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if p_cliente_id is null or p_os_id is null or p_limite is null or p_limite not between 1 and 100 or ((p_apos_lista is null)<>(p_apos_revisao is null)) or (p_apos_revisao is not null and p_apos_revisao<1) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  -- E00-S46 F2: guarda de escopo por Cliente (defesa em profundidade sobre material.gerir).
  perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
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
