-- E00-S46 — Escopo por Cliente, fatia F3: ativos e estrutura (ADR-1713).
--
-- Restritivas `escopo_cliente` (somam com AND às policies atuais; nada é reescrito):
--   a) coluna do Cliente (nulo = linha sem Cliente, só regra de módulo):
--      areas, local_tipos, ferramenta_alocacoes_cliente, inspecoes, laudos_spda,
--      pmoc_properties (client_id),
--      sistemas e equipamentos — estes dois com coerência no WITH CHECK: área e local informados
--      têm de ser do mesmo Cliente da linha (padrão do MÉDIO-1 do #192). A leitura fica só pelo
--      escopo, para não esconder legado; as consultas de consistência do PR mostram que hoje não
--      há linha incoerente.
--   b) Cliente próprio + pai: inspecao_itens (client_id no escopo e igual ao da inspeção).
--   c) só pelo pai (exists, RLS do pai decide): locais → areas; laudo_spda_pontos → laudos_spda;
--      sistema_itens → sistemas e equipamentos; pcm_equipment, pmoc_contracts, pmoc_equipment →
--      pmoc_properties; pmoc_microbio_analysis, pmoc_records, pmoc_schedules → pmoc_contracts e
--      pmoc_properties (records↔schedules se referenciam: a FK cruzada não entra, para não haver
--      recursão de policy; contrato e imóvel já decidem); pmoc_nonconformity_log → contrato/equipamento/registro, quando informados;
--      equipamentos_cache → clientes pelo auvo_id (auvo_customer_id é o id do Auvo, bigint).
--
-- As leituras de equipamentos/sistemas/sistema_itens também têm a restritiva por capacidade de
-- cadastro (sso_estrutura_cliente_permite_leitura), com gate próprio; as duas somam.
--
-- Gate desligado (padrão em produção): nada muda; `sso_escopo_cliente_global()` = true.
--
-- Reverso: drop policy if exists escopo_cliente on <tabela>; para as 20 tabelas.

do $$
declare
  r record;
  v_escopo text;
begin
  -- a) coluna do Cliente, leitura e escrita pela mesma expressão
  for r in select * from (values
      ('areas', 'cliente_id'),
      ('local_tipos', 'cliente_id'),
      ('ferramenta_alocacoes_cliente', 'cliente_id'),
      ('inspecoes', 'client_id'),
      ('laudos_spda', 'client_id'),
      ('pmoc_properties', 'client_id')
    ) t(tabela, coluna)
  loop
    v_escopo := format(
      '(%1$I is null or (select config.sso_escopo_cliente_global()) or %1$I = any ((select config.sso_clientes_no_escopo())::uuid[]))',
      r.coluna);
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s',
      r.tabela, v_escopo, v_escopo);
  end loop;
end;
$$;

-- a) sistemas e equipamentos: escopo na leitura; escopo + coerência de área/local na escrita
drop policy if exists escopo_cliente on pcm.sistemas;
create policy escopo_cliente on pcm.sistemas as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check (((select config.sso_escopo_cliente_global()) or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and (sistemas.area_id is null or exists (select 1 from pcm.areas a where a.id = sistemas.area_id and a.cliente_id = sistemas.cliente_id))
    and (sistemas.local_id is null or exists (select 1 from pcm.locais l join pcm.areas a on a.id = l.area_id
                                             where l.id = sistemas.local_id and a.cliente_id = sistemas.cliente_id)));

drop policy if exists escopo_cliente on pcm.equipamentos;
create policy escopo_cliente on pcm.equipamentos as restrictive for all to authenticated
  using (client_id is null or (select config.sso_escopo_cliente_global()) or client_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check ((client_id is null or (select config.sso_escopo_cliente_global()) or client_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and (equipamentos.area_id is null or exists (select 1 from pcm.areas a where a.id = equipamentos.area_id and a.cliente_id = equipamentos.client_id))
    and (equipamentos.local_id is null or exists (select 1 from pcm.locais l join pcm.areas a on a.id = l.area_id
                                                 where l.id = equipamentos.local_id and a.cliente_id = equipamentos.client_id)));

-- equipamentos_cache: espelho do Auvo, chave do cliente é clientes.auvo_id (bigint)
drop policy if exists escopo_cliente on pcm.equipamentos_cache;
create policy escopo_cliente on pcm.equipamentos_cache as restrictive for all to authenticated
  using (equipamentos_cache.auvo_customer_id is null
    or exists (select 1 from pcm.clientes c where c.auvo_id = equipamentos_cache.auvo_customer_id))
  with check (equipamentos_cache.auvo_customer_id is null
    or exists (select 1 from pcm.clientes c where c.auvo_id = equipamentos_cache.auvo_customer_id));

-- b) inspecao_itens: Cliente próprio no escopo e igual ao da inspeção (visível)
drop policy if exists escopo_cliente on pcm.inspecao_itens;
create policy escopo_cliente on pcm.inspecao_itens as restrictive for all to authenticated
  using (((select config.sso_escopo_cliente_global()) or client_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and exists (select 1 from pcm.inspecoes i where i.id = inspecao_itens.inspecao_id and i.client_id = inspecao_itens.client_id))
  with check (((select config.sso_escopo_cliente_global()) or client_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
    and exists (select 1 from pcm.inspecoes i where i.id = inspecao_itens.inspecao_id and i.client_id = inspecao_itens.client_id));

-- c) só pelo pai. Cada item: pai|fk|obrigatório(s/n). Fk opcional nula não restringe.
do $$
declare
  r record;
  v_expr text;
begin
  for r in select * from (values
      ('locais', array['areas|area_id|s']),
      ('laudo_spda_pontos', array['laudos_spda|laudo_id|s']),
      ('sistema_itens', array['sistemas|sistema_id|s', 'equipamentos|item_id|s']),
      ('pcm_equipment', array['pmoc_properties|property_id|s', 'pmoc_equipment|pmoc_equipment_id|n']),
      ('pmoc_contracts', array['pmoc_properties|property_id|s']),
      ('pmoc_equipment', array['pmoc_properties|property_id|s']),
      ('pmoc_microbio_analysis', array['pmoc_contracts|contract_id|s', 'pmoc_properties|property_id|s']),
      ('pmoc_records', array['pmoc_contracts|contract_id|s', 'pmoc_properties|property_id|s']),
      ('pmoc_schedules', array['pmoc_contracts|contract_id|s', 'pmoc_properties|property_id|s']),
      ('pmoc_nonconformity_log', array['pmoc_contracts|contract_id|n', 'pmoc_equipment|equipment_id|n', 'pmoc_records|record_id|n'])
    ) t(tabela, pais)
  loop
    select '(' || string_agg(format(
        case when split_part(x, '|', 3) = 's'
          then '(exists (select 1 from pcm.%1$I p where p.id = %3$I.%2$I))'
          else '(%3$I.%2$I is null or exists (select 1 from pcm.%1$I p where p.id = %3$I.%2$I))' end,
        split_part(x, '|', 1), split_part(x, '|', 2), r.tabela), ' and ') || ')'
      into v_expr from unnest(r.pais) x;
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s',
      r.tabela, v_expr, v_expr);
  end loop;
end;
$$;
