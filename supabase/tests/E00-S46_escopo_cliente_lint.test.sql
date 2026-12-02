-- E00-S46_escopo_cliente_lint.test.sql — lint de catálogo do escopo por Cliente (ADR-1713).
--
-- Impede regressão: toda tabela de pcm/comercial/financeiro com dado de Cliente (coluna
-- cliente_id/client_id, ou filha por FK de uma) e policy para authenticated precisa de policy
-- RESTRICTIVE `escopo_cliente*` (ou só ter policies por capacidade, sso_autorizar_acao); toda
-- função SECURITY DEFINER executável por authenticated que lê Cliente/Chamado/OS precisa chamar,
-- direta ou indiretamente, a guarda (sso_autorizar_acao, sso_exigir_cliente_no_escopo,
-- sso_clientes_no_escopo…, ou usuario_cliente no Portal).
--
-- As listas abaixo são a BASELINE das fatias seguintes: só podem encolher. Tabela/RPC nova fora
-- da regra quebra este teste — aplique a policy/guarda (padrão em migration 1930 e ADR-1713) em
-- vez de acrescentar aqui. Atendimento fica fora por decisão do dono (01/12): o Zé fala com
-- todos os Clientes.
begin;
select plan(5);

create temp view v_tab as
with recursive t as (
  select c.oid, n.nspname||'.'||c.relname qn from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where c.relkind in ('r','p') and n.nspname in ('pcm','comercial','financeiro')),
pol as (select schemaname||'.'||tablename qn, policyname, permissive, coalesce(qual,'')||' '||coalesce(with_check,'') expr
  from pg_policies where roles && array['authenticated','public']::name[]),
com_policy as (select distinct qn from pol where permissive='PERMISSIVE'),
direto as (select t.oid, t.qn from t join com_policy using (qn)
  where t.qn = 'pcm.clientes' or exists (select 1 from pg_attribute a where a.attrelid=t.oid and a.attname in ('cliente_id','client_id') and not a.attisdropped)),
filho(oid, qn) as (
  select oid, qn from direto
  union
  select t.oid, t.qn from t join com_policy using (qn) join pg_constraint k on k.conrelid=t.oid and k.contype='f'
  join filho f on f.oid=k.confrelid where t.oid <> f.oid),
escopada as (
  select qn from pol where permissive='RESTRICTIVE' and policyname like 'escopo_cliente%'
    and expr ~ '(sso_clientes_no_escopo|EXISTS)'  -- só o global não basta (baixo 1 da revisão do #192)
  union
  select qn from com_policy c where not exists (select 1 from pol p where p.qn=c.qn and p.permissive='PERMISSIVE' and p.expr !~ 'sso_autorizar_acao'))
select distinct qn from filho where qn not in (select qn from escopada);

create temp view v_rpc as
with recursive f as (
  select p.oid, n.nspname||'.'||p.proname qn, p.prosrc src, p.prosecdef d, p.prorettype
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('pcm','comercial','financeiro','config','public','gestao') and p.prokind='f'),
chama as (select distinct f.qn de, lower(m[1]) para from f, regexp_matches(f.src, '((?:pcm|config|comercial|financeiro|public|gestao)\.[a-z0-9_]+)\s*\(', 'gi') m),
coberta(qn) as (
  select qn from f where src ~ '(sso_autorizar_acao|sso_exigir_cliente_no_escopo|sso_clientes?_no_escopo|sso_escopo_cliente_global|usuario_cliente)'
  union
  select c.de from chama c join coberta k on k.qn = c.para)
select distinct f.qn from f
where f.d and f.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', f.oid, 'EXECUTE')
  and f.src ~* '(cliente_id|client_id|pcm\.clientes|pcm\.chamados|pcm\.ordens_servico)'
  and f.qn not in (select qn from coberta);


create temp table baseline_tabelas(qn text primary key, fatia text not null);
insert into baseline_tabelas values
    ('comercial.contratos', 'F5'),
    ('comercial.oportunidade_eventos', 'F5'),
    ('comercial.oportunidades', 'F5'),
    ('comercial.proposta_decisoes', 'F5'),
    ('comercial.proposta_forcos_piso', 'F5'),
    ('comercial.proposta_itens', 'F5'),
    ('comercial.proposta_versoes', 'F5'),
    ('comercial.propostas', 'F5'),
    ('financeiro.cobrancas', 'F5'),
    ('financeiro.cobrancas_eventos', 'F5'),
    ('financeiro.contratos', 'F5'),
    ('financeiro.extrato_transacoes', 'F5'),
    ('financeiro.lancamentos', 'F5'),
    ('financeiro.lancamentos_eventos', 'F5'),
    ('financeiro.provisoes_imposto', 'F5'),
    ('financeiro.regras_classificacao', 'F5'),
    ('financeiro.regua_envios', 'F5'),
    ('financeiro.transferencias', 'F5'),
    ('pcm.achados_preventivos', 'F2'),
    ('pcm.agenda_tecnico', 'F2'),
    ('pcm.areas', 'F3'),
    ('pcm.avaliacoes_preventivas', 'F2'),
    ('pcm.equipamentos', 'F3'),
    ('pcm.equipamentos_cache', 'F3'),
    ('pcm.ferramenta_alocacoes_cliente', 'F3'),
    ('pcm.inspecao_itens', 'F3'),
    ('pcm.inspecoes', 'F3'),
    ('pcm.laudo_spda_pontos', 'F3'),
    ('pcm.laudos_spda', 'F3'),
    ('pcm.locais', 'F3'),
    ('pcm.local_tipos', 'F3'),
    ('pcm.ocorrencias_preventivas', 'F2'),
    ('pcm.orcamento_decisoes', 'F4'),
    ('pcm.orcamentos_servico', 'F4'),
    ('pcm.pcm_equipment', 'F3'),
    ('pcm.planos_preventivos', 'F2'),
    ('pcm.pmoc_contracts', 'F3'),
    ('pcm.pmoc_equipment', 'F3'),
    ('pcm.pmoc_microbio_analysis', 'F3'),
    ('pcm.pmoc_nonconformity_log', 'F3'),
    ('pcm.pmoc_properties', 'F3'),
    ('pcm.pmoc_records', 'F3'),
    ('pcm.pmoc_schedules', 'F3'),
    ('pcm.portal_notificacoes', 'F4'),
    ('pcm.portal_satisfacao', 'F4'),
    ('pcm.relatorios_cliente_publicados', 'F4'),
    ('pcm.sistema_itens', 'F3'),
    ('pcm.sistemas', 'F3');

create temp table rpcs_isentas(qn text primary key, motivo text not null);
insert into rpcs_isentas values
    ('config.sso_autorizar_acao', 'é a própria guarda de ação por Cliente'),
    ('config.sso_definir_concessao', 'só superadmin (escopo global)'),
    ('config.sso_listar_clientes', 'só superadmin (sso_verificar_consulta_admin), escopo global'),
    ('config.sso_listar_concessoes', 'só superadmin (sso_verificar_consulta_admin), escopo global'),
    ('financeiro.fn_portal_cobrancas', 'Portal: só cliente-sindico, preso ao cliente_id do vínculo'),
    ('financeiro.fn_portal_faturas', 'Portal: só cliente-sindico, preso ao cliente_id do vínculo'),
    ('pcm.portal_marcar_notificacao_lida', 'Portal: só cliente-sindico, preso ao cliente_id do JWT'),
    ('pcm.sso_contar_orfaos_fila_admin', 'só superadmin, escopo global'),
    ('pcm.sso_inventariar_codigos_legados', 'só superadmin, escopo global');

create temp table baseline_rpcs(qn text primary key, fatia text not null);
insert into baseline_rpcs values
    ('comercial.fn_ativar_contrato', 'F5'),
    ('financeiro.fn_criar_plano_faturamento', 'F5'),
    ('financeiro.fn_custo_os_por_cliente_mes', 'F4'),
    ('financeiro.fn_rentabilidade_cliente_mes', 'F4'),
    ('pcm.fn_criar_assessment_pre_venda', 'F5'),
    ('pcm.fn_listar_assessments_conta', 'F5'),
    ('pcm.fn_listar_itens_assessment', 'F5'),
    ('pcm.sso_auditoria_anexos_publicados', 'F4'),
    ('pcm.sso_estados_legadas_inertes', 'F2');

select is_empty($$select qn from v_tab where qn not in (select qn from baseline_tabelas) order by 1$$,
  'toda tabela com dado de Cliente e policy para authenticated tem policy restritiva escopo_cliente (fora da baseline)');
select is_empty($$select qn from v_rpc where qn not in (select qn from baseline_rpcs union select qn from rpcs_isentas) order by 1$$,
  'toda RPC SECURITY DEFINER que lê Cliente/Chamado/OS passa pela guarda de escopo (fora da baseline/isentas)');
select is_empty($$select t from unnest(array['pcm.clientes','pcm.chamados','pcm.ordens_servico','pcm.chamados_eventos',
  'pcm.chamados_anotacoes','pcm.chamados_interacoes','pcm.os_notas','pcm.os_status_eventos','pcm.os_equipamentos_auvo',
  'pcm.auvo_task_snapshots','pcm.requisicoes_servico','pcm.tickets','pcm.cliente_responsaveis','pcm.sso_devolucoes_os_demanda']) t
  where t in (select qn from v_tab)$$, 'F1: Cliente, Chamado, OS e filhos estão escopados');
select is_empty($$select qn from baseline_tabelas where fatia not in ('F2','F3','F4','F5') union all
  select qn from baseline_rpcs where fatia not in ('F2','F3','F4','F5')$$, 'baseline só tem pendências das fatias F2–F5');
-- Diagnóstico (não falha): pendência já resolvida por outra migration — retire da baseline.
select ok(true, 'baseline sem itens obsoletos: ' || coalesce((select string_agg(qn, ', ') from (
  select qn from baseline_tabelas where qn not in (select qn from v_tab)
  union all select qn from baseline_rpcs where qn not in (select qn from v_rpc)) x), 'nenhum'));

select * from finish();
rollback;
