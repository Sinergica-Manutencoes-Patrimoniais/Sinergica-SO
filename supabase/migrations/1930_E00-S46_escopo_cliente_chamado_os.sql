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
      ('chamados_interacoes', 'cliente_id'),
      ('os_notas', 'cliente_id'),
      ('requisicoes_servico', 'cliente_id'),
      ('tickets', 'cliente_id'),
      ('cliente_responsaveis', 'cliente_id'),
      ('sso_devolucoes_os_demanda', 'cliente_id')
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
