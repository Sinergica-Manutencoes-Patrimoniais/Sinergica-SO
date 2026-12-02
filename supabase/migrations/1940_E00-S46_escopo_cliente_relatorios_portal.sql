-- E00-S46 — Escopo por Cliente, fatia F4: relatórios, cockpit e Portal (lado interno) (ADR-1713),
-- mais os WITH CHECK de referência (c), (d) e (e) da revisão adversarial da F3 (#209).
--
-- 1. Restritivas `escopo_cliente`:
--      relatorios_cliente_publicados, portal_notificacoes, orcamento_decisoes   (cliente_id)
--      orcamentos_servico   cliente_id; na escrita, requisição e OS (se houver) do mesmo Cliente
--      portal_satisfacao    cliente_id; na escrita, OS do mesmo Cliente
--    A coerência com o pai fica só no WITH CHECK: as leituras de orçamento/decisão já têm as
--    restritivas de custo do E01-S184 e um `exists` no pai mudaria quem lê hoje (com o gate
--    desligado). As consultas de consistência do PR mostram que não há linha incoerente.
--    orcamento_decisoes não tem escrita pela API (só SELECT), então não leva WITH CHECK de pai.
-- 2. RPCs da baseline F4:
--      financeiro.fn_custo_os_por_cliente_mes   guarda de escopo no Cliente pedido
--      financeiro.fn_rentabilidade_cliente_mes  agregado só com Clientes no escopo
--      pcm.sso_auditoria_anexos_publicados      lista só publicações de Clientes no escopo
-- 3. Referências da revisão da F3 (só escrita):
--      (c) pmoc_records.schedule_id → agenda do mesmo contrato
--      (d) locais.parent_id → local pai da mesma área (helper SECURITY DEFINER: uma policy de
--          locais lendo locais entraria em recursão; o trigger fn_locais_valida_hierarquia já
--          recusa — a policy é a segunda barreira)
--      (e) locais.tipo_id → tipo de local do mesmo Cliente da área
--
-- Gate desligado (padrão em produção): nada muda; `sso_escopo_cliente_global()` = true.
--
-- Reverso: drop policy escopo_cliente nas 5 tabelas do item 1; recriar as 3 RPCs pelas versões
-- vigentes antes desta migration; recriar escopo_cliente de locais e pmoc_records como na 1938;
-- drop function config.sso_local_pai_mesma_area(uuid, uuid).

-- ---------------------------------------------------------------------------------------------
-- 1. Restritivas
-- ---------------------------------------------------------------------------------------------
do $$
declare r record; v text;
begin
  for r in select * from (values ('relatorios_cliente_publicados'), ('portal_notificacoes'), ('orcamento_decisoes')) t(tabela)
  loop
    v := '((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))';
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s', r.tabela, v, v);
  end loop;
end;
$$;

drop policy if exists escopo_cliente on pcm.orcamentos_servico;
create policy escopo_cliente on pcm.orcamentos_servico as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check (((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and exists (select 1 from pcm.requisicoes_servico q where q.id = orcamentos_servico.requisicao_id and q.cliente_id = orcamentos_servico.cliente_id)
    and (orcamentos_servico.ordem_servico_id is null
         or exists (select 1 from pcm.ordens_servico o where o.id = orcamentos_servico.ordem_servico_id and o.client_id = orcamentos_servico.cliente_id)));

drop policy if exists escopo_cliente on pcm.portal_satisfacao;
create policy escopo_cliente on pcm.portal_satisfacao as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check (((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and exists (select 1 from pcm.ordens_servico o where o.id = portal_satisfacao.ordem_servico_id and o.client_id = portal_satisfacao.cliente_id));

-- ---------------------------------------------------------------------------------------------
-- 2. RPCs (corpo vigente + escopo)
-- ---------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION financeiro.fn_custo_os_por_cliente_mes(p_cliente_id uuid, p_mes date)
 RETURNS TABLE(os_id uuid, numero text, data date, tecnico_funcionario_id uuid, horas numeric, custo_hora_centavos numeric, custo_mo_centavos bigint, despesa_centavos bigint, valorado boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'financeiro', 'pcm', 'pg_temp'
AS $function$
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'financeiro') in ('leitura', 'escrita'),
    false
  ) is not true then
    raise exception 'permission denied for function fn_custo_os_por_cliente_mes' using errcode = '42501';
  end if;
  -- E00-S46 F4: Cliente fora do escopo é recusado. Cliente nulo continua sem linha (consulta, não
  -- comando: o where os.client_id = null não devolve nada), então a guarda só roda com Cliente.
  if p_cliente_id is not null then
    perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  end if;

  return query
  with despesas_por_task as (
    select auvo_task_id, sum(valor_centavos) as total_despesa_centavos
    from pcm.despesas
    where auvo_task_id is not null
    group by auvo_task_id
  )
  select
    os.id as os_id,
    os.numero,
    coalesce(os.check_out_at::date, os.data_agendada::date) as data,
    os.tecnico_funcionario_id,
    financeiro._fn_horas_auvo(os.auvo_detalhes) as horas,
    financeiro._fn_custo_hora_centavos_funcionario(
      os.tecnico_funcionario_id, coalesce(os.check_out_at::date, os.data_agendada::date)
    ) as custo_hora_centavos,
    round(
      financeiro._fn_horas_auvo(os.auvo_detalhes)
      * coalesce(financeiro._fn_custo_hora_centavos_funcionario(
          os.tecnico_funcionario_id, coalesce(os.check_out_at::date, os.data_agendada::date)
        ), 0)
    )::bigint as custo_mo_centavos,
    coalesce(desp.total_despesa_centavos, 0) as despesa_centavos,
    financeiro._fn_custo_hora_centavos_funcionario(
      os.tecnico_funcionario_id, coalesce(os.check_out_at::date, os.data_agendada::date)
    ) is not null as valorado
  from pcm.ordens_servico os
  left join despesas_por_task desp on desp.auvo_task_id = os.auvo_task_id
  where os.status = 'finalizado'
    and os.deleted_at is null
    and os.client_id = p_cliente_id
    and date_trunc('month', coalesce(os.check_out_at::date, os.data_agendada::date))::date = date_trunc('month', p_mes)::date
  order by data;
end;
$function$;

CREATE OR REPLACE FUNCTION financeiro.fn_rentabilidade_cliente_mes(p_meses integer DEFAULT 12)
 RETURNS TABLE(cliente_id uuid, mes date, receita_centavos bigint, custo_mo_centavos bigint, custo_despesas_centavos bigint, horas_totais numeric, horas_valoradas numeric, margem_centavos bigint, margem_percentual numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'financeiro', 'pcm', 'pg_temp'
AS $function$
declare
  v_desde date := (date_trunc('month', current_date) - (greatest(p_meses, 1) - 1 || ' month')::interval)::date;
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'financeiro') in ('leitura', 'escrita'),
    false
  ) is not true then
    raise exception 'permission denied for function fn_rentabilidade_cliente_mes' using errcode = '42501';
  end if;

  return query
  with despesas_por_task as (
    select auvo_task_id, sum(valor_centavos) as total_despesa_centavos
    from pcm.despesas
    where auvo_task_id is not null
    group by auvo_task_id
  ),
  os_custo as (
    select
      os.client_id,
      date_trunc('month', coalesce(os.check_out_at::date, os.data_agendada::date))::date as mes,
      financeiro._fn_horas_auvo(os.auvo_detalhes) as horas,
      financeiro._fn_custo_hora_centavos_funcionario(
        os.tecnico_funcionario_id,
        coalesce(os.check_out_at::date, os.data_agendada::date)
      ) as custo_hora_centavos,
      coalesce(desp.total_despesa_centavos, 0) as despesa_centavos
    from pcm.ordens_servico os
    left join despesas_por_task desp on desp.auvo_task_id = os.auvo_task_id
    where os.status = 'finalizado'
      and os.deleted_at is null
      and coalesce(os.check_out_at::date, os.data_agendada::date) >= v_desde
      and os.client_id is not null
  ),
  custo_agregado as (
    select
      oc.client_id,
      oc.mes,
      sum(oc.horas) as horas_totais,
      sum(oc.horas) filter (where oc.custo_hora_centavos is not null) as horas_valoradas,
      round(sum(oc.horas * coalesce(oc.custo_hora_centavos, 0)))::bigint as custo_mo_centavos,
      sum(oc.despesa_centavos)::bigint as custo_despesas_centavos
    from os_custo oc
    group by oc.client_id, oc.mes
  ),
  receita_agregada as (
    select
      l.cliente_id as client_id,
      date_trunc('month', l.data_competencia)::date as mes,
      sum(l.valor_centavos) as receita_centavos
    from financeiro.lancamentos l
    where l.tipo = 'entrada' and l.status = 'realizado' and l.cliente_id is not null
      and l.data_competencia >= v_desde
    group by l.cliente_id, date_trunc('month', l.data_competencia)
  )
  select
    coalesce(ca.client_id, ra.client_id) as cliente_id,
    coalesce(ca.mes, ra.mes) as mes,
    coalesce(ra.receita_centavos, 0) as receita_centavos,
    coalesce(ca.custo_mo_centavos, 0) as custo_mo_centavos,
    coalesce(ca.custo_despesas_centavos, 0) as custo_despesas_centavos,
    coalesce(ca.horas_totais, 0) as horas_totais,
    coalesce(ca.horas_valoradas, 0) as horas_valoradas,
    coalesce(ra.receita_centavos, 0) - coalesce(ca.custo_mo_centavos, 0) - coalesce(ca.custo_despesas_centavos, 0) as margem_centavos,
    case
      when coalesce(ra.receita_centavos, 0) > 0
        then round(
          ((coalesce(ra.receita_centavos, 0) - coalesce(ca.custo_mo_centavos, 0) - coalesce(ca.custo_despesas_centavos, 0))::numeric
            / ra.receita_centavos) * 100, 1)
      else null
    end as margem_percentual
  from custo_agregado ca
  full outer join receita_agregada ra on ra.client_id = ca.client_id and ra.mes = ca.mes
  -- E00-S46 F4: o agregado conta só Clientes no escopo do usuário (ADR-1713).
  where config.sso_escopo_cliente_global()
     or coalesce(ca.client_id, ra.client_id) = any (config.sso_clientes_no_escopo())
  order by 1, 2;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_auditoria_anexos_publicados(p_apos uuid DEFAULT NULL::uuid, p_limite integer DEFAULT 50)
 RETURNS TABLE(id uuid, cliente_id uuid, ordem_servico_id uuid, titulo text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not config.s184_pode_ver_custos() then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  if p_limite is null or p_limite not between 1 and 200 then
    raise exception 'paginacao_invalida' using errcode = '22023';
  end if;
  return query
    select p.id, p.cliente_id, p.ordem_servico_id, p.titulo, p.criado_em
      from pcm.sso_portal_anexos_publicacoes p
      where not exists (select 1 from pcm.sso_portal_anexos_revogacoes r where r.publicacao_id = p.id)
        and (p_apos is null or p.id > p_apos)
        -- E00-S46 F4: só publicações de Clientes no escopo do usuário (ADR-1713).
        and (config.sso_escopo_cliente_global() or p.cliente_id = any (config.sso_clientes_no_escopo()))
      order by p.id
      limit p_limite;
end;
$function$;

-- ---------------------------------------------------------------------------------------------
-- 3. Referências da revisão da F3
-- ---------------------------------------------------------------------------------------------
-- (d) helper: só responde sim/não para o par (local pai, área) informado. Oráculo booleano aceito:
--     precisa de EXECUTE para authenticated (a policy roda com o papel do usuário), e só confirma se
--     um local cujo id a pessoa já tem pertence a uma área cujo id ela já tem — não devolve nome,
--     Cliente nem linha. VOLATILE de propósito:
--     num INSERT de várias linhas, o pai pode ser uma linha anterior do mesmo comando, que uma
--     função STABLE (snapshot do comando) não enxerga.
create or replace function config.sso_local_pai_mesma_area(p_parent uuid, p_area uuid)
returns boolean language sql volatile security definer set search_path = '' as $f$
  select p_parent is null or exists (select 1 from pcm.locais l where l.id = p_parent and l.area_id = p_area);
$f$;
revoke all on function config.sso_local_pai_mesma_area(uuid, uuid) from public, anon;
grant execute on function config.sso_local_pai_mesma_area(uuid, uuid) to authenticated, service_role;

drop policy if exists escopo_cliente on pcm.locais;
create policy escopo_cliente on pcm.locais as restrictive for all to authenticated
  using (exists (select 1 from pcm.areas p where p.id = locais.area_id))
  with check (exists (select 1 from pcm.areas p where p.id = locais.area_id)
    and config.sso_local_pai_mesma_area(locais.parent_id, locais.area_id)
    and (locais.tipo_id is null
         or exists (select 1 from pcm.local_tipos t join pcm.areas a on a.id = locais.area_id
                    where t.id = locais.tipo_id and t.cliente_id = a.cliente_id)));

-- (c) só do lado de pmoc_records: pmoc_schedules não referencia pmoc_records na policy (recursão).
drop policy if exists escopo_cliente on pcm.pmoc_records;
create policy escopo_cliente on pcm.pmoc_records as restrictive for all to authenticated
  using (exists (select 1 from pcm.pmoc_contracts p where p.id = pmoc_records.contract_id)
    and exists (select 1 from pcm.pmoc_properties p where p.id = pmoc_records.property_id))
  with check (exists (select 1 from pcm.pmoc_contracts p where p.id = pmoc_records.contract_id)
    and exists (select 1 from pcm.pmoc_properties p where p.id = pmoc_records.property_id)
    and (pmoc_records.schedule_id is null
         or exists (select 1 from pcm.pmoc_schedules s where s.id = pmoc_records.schedule_id and s.contract_id = pmoc_records.contract_id)));
