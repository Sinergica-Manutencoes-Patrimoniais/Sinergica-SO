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
-- da regra quebra este teste — aplique a policy/guarda (padrão em migration 1933 e ADR-1713) em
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
    and expr ~ '(sso_clientes_no_escopo|sso_linha_no_escopo|EXISTS)'  -- só o global não basta (baixo 1 da revisão do #192); F5 usa o helper sso_linha_no_escopo
  union
  select qn from com_policy c where not exists (select 1 from pol p where p.qn=c.qn and p.permissive='PERMISSIVE' and p.expr !~ 'sso_autorizar_acao'))
select distinct qn from filho where qn not in (select qn from escopada);

-- RPC com dado de Cliente = cita cliente_id/client_id/pcm.clientes OU qualquer tabela que já tem
-- policy escopo_cliente (o conjunto vem do catálogo e cresce com as fatias). Schemas marketing e
-- growth entram (MÉDIO-3 da revisão do #214); atendimento fica fora por decisão do dono.
create temp view v_rpc as
with recursive esc as (
  select string_agg(distinct regexp_replace(schemaname||'.'||tablename, '\.', '\.'), '|') padrao
  from pg_policies where policyname like 'escopo_cliente%'),
f as (
  select p.oid, n.nspname||'.'||p.proname qn, p.prosrc src, p.prosecdef d, p.prorettype
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('pcm','comercial','financeiro','config','public','gestao','marketing','growth') and p.prokind='f'),
chama as (select distinct f.qn de, lower(m[1]) para from f, regexp_matches(f.src, '((?:pcm|config|comercial|financeiro|public|gestao|marketing|growth)\.[a-z0-9_]+)\s*\(', 'gi') m),
coberta(qn) as (
  select qn from f where src ~ '(sso_autorizar_acao|sso_exigir_cliente_no_escopo|sso_clientes_no_escopo|usuario_cliente)'
  union
  select c.de from chama c join coberta k on k.qn = c.para)
select distinct f.qn from f, esc
where f.d and f.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', f.oid, 'EXECUTE')
  and (f.src ~* '(cliente_id|client_id|pcm\.clientes)' or f.src ~* ('\m(' || esc.padrao || ')\M'))
  and f.qn not in (select qn from coberta);


create temp table baseline_tabelas(qn text primary key, fatia text not null);
-- baseline_tabelas: vazia desde a F5 (E00-S46). Não acrescente linhas: aplique a regra.

create temp table rpcs_isentas(qn text primary key, motivo text not null);
insert into rpcs_isentas values
    ('config.sso_autorizar_acao', 'é a própria guarda de ação por Cliente'),
    ('config.sso_definir_concessao', 'só superadmin (escopo global)'),
    ('config.sso_listar_clientes', 'só superadmin (sso_verificar_consulta_admin), escopo global'),
    ('config.sso_listar_concessoes', 'só superadmin (sso_verificar_consulta_admin), escopo global'),
    ('financeiro.fn_portal_cobrancas', 'Portal: só cliente-sindico, preso ao cliente_id do vínculo'),
    ('financeiro.fn_portal_faturas', 'Portal: só cliente-sindico, preso ao cliente_id do vínculo'),
    ('config.sso_linha_do_cliente', 'oráculo booleano documentado (F5): só diz se o registro de id conhecido é do Cliente de id conhecido; usado no WITH CHECK de comercial/financeiro.contratos'),
    ('config.sso_local_pai_mesma_area', 'oráculo booleano documentado (F4): só diz se um local de id conhecido está numa área de id conhecido; usado na policy de locais'),
    ('financeiro.fn_aliquota_efetiva_atual', 'devolve só a alíquota efetiva da empresa (agregado fiscal de todas as receitas), nenhum dado por Cliente'),
    ('marketing.fn_receita_por_campanha', 'Marketing: pergunta ao dono para a F8 (fica fora como o Atendimento ou entra?), ADR-1713'),
    ('pcm.portal_marcar_notificacao_lida', 'Portal: só cliente-sindico, preso ao cliente_id do JWT'),
    ('pcm.sso_contar_orfaos_fila_admin', 'só superadmin, escopo global'),
    ('pcm.sso_inventariar_codigos_legados', 'só superadmin, escopo global');

create temp table baseline_rpcs(qn text primary key, fatia text not null);
-- baseline_rpcs: vazia desde a F5 (E00-S46). Não acrescente linhas: aplique a regra.

select is_empty($$select qn from v_tab where qn not in (select qn from baseline_tabelas) order by 1$$,
  'toda tabela com dado de Cliente e policy para authenticated tem policy restritiva escopo_cliente (fora da baseline)');
select is_empty($$select qn from v_rpc where qn not in (select qn from baseline_rpcs union select qn from rpcs_isentas) order by 1$$,
  'toda RPC SECURITY DEFINER que lê Cliente/Chamado/OS passa pela guarda de escopo (fora da baseline/isentas)');
select is_empty($$select t from unnest(array['pcm.clientes','pcm.chamados','pcm.ordens_servico','pcm.chamados_eventos',
  'pcm.chamados_anotacoes','pcm.chamados_interacoes','pcm.os_notas','pcm.os_status_eventos','pcm.os_equipamentos_auvo',
  'pcm.auvo_task_snapshots','pcm.requisicoes_servico','pcm.tickets','pcm.cliente_responsaveis','pcm.sso_devolucoes_os_demanda',
  'pcm.agenda_tecnico','pcm.planos_preventivos','pcm.ocorrencias_preventivas','pcm.avaliacoes_preventivas','pcm.achados_preventivos',
  'pcm.areas','pcm.equipamentos','pcm.equipamentos_cache','pcm.ferramenta_alocacoes_cliente','pcm.inspecao_itens','pcm.inspecoes','pcm.laudo_spda_pontos','pcm.laudos_spda','pcm.locais','pcm.local_tipos','pcm.pcm_equipment','pcm.pmoc_contracts','pcm.pmoc_equipment','pcm.pmoc_microbio_analysis','pcm.pmoc_nonconformity_log','pcm.pmoc_properties','pcm.pmoc_records','pcm.pmoc_schedules','pcm.sistema_itens','pcm.sistemas',
  'pcm.relatorios_cliente_publicados','pcm.portal_notificacoes','pcm.orcamento_decisoes','pcm.orcamentos_servico','pcm.portal_satisfacao',
  'comercial.contratos','comercial.oportunidade_eventos','comercial.oportunidades','comercial.proposta_decisoes','comercial.proposta_forcos_piso','comercial.proposta_itens','comercial.proposta_versoes','comercial.propostas','financeiro.cobrancas','financeiro.cobrancas_eventos','financeiro.contratos','financeiro.extrato_transacoes','financeiro.lancamentos','financeiro.lancamentos_eventos','financeiro.provisoes_imposto','financeiro.regras_classificacao','financeiro.regua_envios','financeiro.transferencias']) t
  where t in (select qn from v_tab)$$, 'F1–F5: todas as tabelas do inventário (PCM, Comercial e Financeiro) estão escopadas');
select is_empty($$select qn from baseline_tabelas union all select qn from baseline_rpcs$$, 'baseline zerada: nenhuma tabela ou RPC pendente');
-- Diagnóstico (não falha): pendência já resolvida por outra migration — retire da baseline.
select ok(true, 'baseline sem itens obsoletos: ' || coalesce((select string_agg(qn, ', ') from (
  select qn from baseline_tabelas where qn not in (select qn from v_tab)
  union all select qn from baseline_rpcs where qn not in (select qn from v_rpc)) x), 'nenhum'));

select * from finish();
rollback;
