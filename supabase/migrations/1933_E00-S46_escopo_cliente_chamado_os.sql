-- E00-S46 — Escopo por Cliente, fatia F1: Cliente, Chamado e OS (ADR-1713; fecha ADM-01/CH-0020).
--
-- Policy RESTRICTIVE aditiva em cada tabela de acesso direto: soma com AND às permissivas de
-- módulo que já existem (nada é afrouxado, nenhuma policy reescrita). Nome padrão
-- `escopo_cliente*` — o lint de catálogo (E00-S46_escopo_cliente_lint.test.sql) procura por ele.
--
-- Expressão (initplan: uma avaliação por query, não por linha):
--   col is null                                    -- linha sem Cliente: só a regra de módulo
--   or (select config.sso_escopo_cliente_global()) -- superadmin; gate desligado; sessão de sistema
--   or col = any ((select config.sso_clientes_no_escopo())::uuid[])  -- concessão (ou vínculo do síndico)
-- Filhos sem cliente_id: `exists` no pai — o RLS do pai (já restrito) decide.
--
-- Com o gate desligado (padrão em produção) nada muda: sso_escopo_cliente_global() = true.
--
-- Cliente novo: só quem tem escopo global cria (decisão do dono, 01/12, Pergunta 3).
--
-- Reverso: drop policy if exists <nome> on <tabela>; para cada policy abaixo.

-- ---------------------------------------------------------------------------------------------
-- Cliente
-- ---------------------------------------------------------------------------------------------
drop policy if exists escopo_cliente_leitura on pcm.clientes;
create policy escopo_cliente_leitura on pcm.clientes as restrictive for select to authenticated
  using ((select config.sso_escopo_cliente_global()) or id = any ((select config.sso_clientes_no_escopo())::uuid[]));
drop policy if exists escopo_cliente_alteracao on pcm.clientes;
create policy escopo_cliente_alteracao on pcm.clientes as restrictive for update to authenticated
  using ((select config.sso_escopo_cliente_global()) or id = any ((select config.sso_clientes_no_escopo())::uuid[]))
  with check ((select config.sso_escopo_cliente_global()) or id = any ((select config.sso_clientes_no_escopo())::uuid[]));
drop policy if exists escopo_cliente_exclusao on pcm.clientes;
create policy escopo_cliente_exclusao on pcm.clientes as restrictive for delete to authenticated
  using ((select config.sso_escopo_cliente_global()) or id = any ((select config.sso_clientes_no_escopo())::uuid[]));
drop policy if exists escopo_cliente_criacao on pcm.clientes;
create policy escopo_cliente_criacao on pcm.clientes as restrictive for insert to authenticated
  with check ((select config.sso_escopo_cliente_global()));

-- ---------------------------------------------------------------------------------------------
-- Tabelas com a coluna do Cliente
-- ---------------------------------------------------------------------------------------------
do $$
declare
  r record;
  v_expr text;
begin
  for r in select * from (values
      ('chamados', 'cliente_id'),
      ('ordens_servico', 'client_id'),
      ('tickets', 'cliente_id'),
      ('cliente_responsaveis', 'cliente_id')
    ) t(tabela, coluna)
  loop
    v_expr := format(
      '(%1$I is null or (select config.sso_escopo_cliente_global()) or %1$I = any ((select config.sso_clientes_no_escopo())::uuid[]))',
      r.coluna);
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s',
      r.tabela, v_expr, v_expr);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Filhas com cliente_id PRÓPRIO e pai (Chamado/OS): o cliente_id da linha tem de estar no escopo
-- E ser o mesmo Cliente do pai, e o pai tem de ser visível (RLS do pai, já restrito). Sem isso, um
-- Gestor com escopo só no A gravaria nota/interação/requisição na OS ou no Chamado do B declarando
-- cliente_id = A (achado MÉDIO-1 da revisão adversarial do #192).
-- ---------------------------------------------------------------------------------------------
do $$
declare
  r record;
  v_escopo text;
  v_pais text;
  v_expr text;
begin
  for r in select * from (values
      ('os_notas', 'cliente_id', array['ordens_servico|ordem_servico_id|client_id|n']),
      ('chamados_interacoes', 'cliente_id', array['chamados|chamado_id|cliente_id|n']),
      ('requisicoes_servico', 'cliente_id', array['chamados|chamado_id|cliente_id|s']),
      ('sso_devolucoes_os_demanda', 'cliente_id',
        array['ordens_servico|os_id|client_id|n', 'chamados|chamado_id|cliente_id|n'])
    ) t(tabela, coluna, pais)
  loop
    v_escopo := format(
      '(%1$I is null or (select config.sso_escopo_cliente_global()) or %1$I = any ((select config.sso_clientes_no_escopo())::uuid[]))',
      r.coluna);
    select string_agg(format(
        case when split_part(x, '|', 4) = 's'
          then '(%3$I.%2$I is null or exists (select 1 from pcm.%1$I p where p.id = %3$I.%2$I and p.%4$I = %3$I.%5$I))'
          else '(exists (select 1 from pcm.%1$I p where p.id = %3$I.%2$I and p.%4$I = %3$I.%5$I))' end,
        split_part(x, '|', 1), split_part(x, '|', 2), r.tabela, split_part(x, '|', 3), r.coluna), ' and ')
      into v_pais from unnest(r.pais) x;
    v_expr := '(' || v_escopo || ' and ' || v_pais || ')';
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s',
      r.tabela, v_expr, v_expr);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Filhos sem cliente_id: herdam do pai
-- ---------------------------------------------------------------------------------------------
do $$
declare
  r record;
  v_expr text;
begin
  for r in select * from (values
      ('chamados_eventos', 'chamados', 'chamado_id'),
      ('chamados_anotacoes', 'chamados', 'chamado_id'),
      ('os_status_eventos', 'ordens_servico', 'ordem_servico_id'),
      ('os_equipamentos_auvo', 'ordens_servico', 'ordem_servico_id'),
      ('auvo_task_snapshots', 'ordens_servico', 'ordem_servico_id')
    ) t(tabela, pai, fk)
  loop
    v_expr := format('(exists (select 1 from pcm.%1$I p where p.id = %2$I.%3$I))', r.pai, r.tabela, r.fk);
    execute format('drop policy if exists escopo_cliente on pcm.%I', r.tabela);
    execute format('create policy escopo_cliente on pcm.%I as restrictive for all to authenticated using %s with check %s',
      r.tabela, v_expr, v_expr);
  end loop;
end;
$$;
