-- FIN-01 / ADR-1714: catálogo e relatório com origens reais da massa isolada do teste.
begin;
set local app.auvo_sync_write = 'true';
select plan(10);

update comercial.sso_origem_operacional_gate set habilitado = true where id;
update comercial.sso_itens_publicos_gate set habilitado = true where id;
update financeiro.sso_modo_faturamento_gate set habilitado = true where id;
update financeiro.sso_proposta_faturavel_gate set habilitado = true where id;
update financeiro.sso_servico_extra_gate set habilitado = true where id;
update financeiro.sso_relatorio_despesas_mediado_gate set habilitado = true where id;
update pcm.sso_resumo_despesa_gate set habilitado = true where id;
update financeiro.sso_faturamento_gate set habilitado = true where id;

insert into auth.users (id, aud, role, email) values
 ('18200200-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'fin01-catalogo@test.local');
insert into config.usuarios (user_id, papel, nome, ativo) values
 ('18200200-0000-4000-8000-000000000001', 'colaborador', 'Operador do catálogo', true);
insert into config.usuario_modulos (user_id, modulo, nivel)
select '18200200-0000-4000-8000-000000000001', m, 'escrita'
from unnest(array['financeiro','comercial','pcm']) as m;

-- Ambos os Clientes têm OS e lista com propostas nas duas modalidades. O mesmo ator tem
-- autorização em A e B, então uma escolha de Cliente continua sendo um filtro obrigatório.
create temp table origens_catalogo on commit drop as
select
  '18200200-0000-4000-8000-000000000001'::uuid as ator,
  ('18200200-0000-4000-8000-00000000000' || letra)::uuid as cliente,
  ('18200200-0000-4000-8000-00000000001' || letra)::uuid as chamado,
  ('18200200-0000-4000-8000-00000000002' || letra)::uuid as os,
  ('18200200-0000-4000-8000-00000000003' || letra)::uuid as lista,
  ('18200200-0000-4000-8000-00000000004' || letra)::uuid as integral,
  ('18200200-0000-4000-8000-00000000005' || letra)::uuid as por_linhas,
  ('18200200-0000-4000-8000-00000000006' || letra)::uuid as linha_a,
  ('18200200-0000-4000-8000-00000000007' || letra)::uuid as linha_b,
  'CH-FIN01-' || upper(letra) as numero
from (values ('a'), ('b')) as clientes(letra);

insert into pcm.clientes (id, nome, ativo, created_by)
select cliente, numero, true, ator from origens_catalogo;

insert into config.sso_concessoes (usuario_id, acao, cliente_id)
select ator, acao, cliente
from origens_catalogo
cross join unnest(array['faturavel.efetivar','orcamento.emitir','despesa_visita.gerir']) as acao;

insert into pcm.chamados (id, numero, cliente_id, titulo, created_by)
select chamado, numero, cliente, 'Chamado FIN-01', ator from origens_catalogo;
insert into pcm.ordens_servico (id, client_id, chamado_id, numero, titulo, categoria, status, updated_at, created_by)
select os, cliente, chamado, numero, 'OS FIN-01', 'corretiva', 'em_execucao', now(), ator from origens_catalogo;
insert into pcm.listas_materiais (id, cliente_id, ordem_servico_id, responsavel, texto_original, criado_por)
select lista, cliente, os, 'sinergica', 'Materiais FIN-01', ator from origens_catalogo;

insert into comercial.propostas (id, tipo, status, preco_centavos, created_by)
select proposta, 'simples', 'aceita', 1200, ator
from origens_catalogo cross join lateral (values (integral), (por_linhas)) as propostas(proposta);
insert into comercial.proposta_origens_operacionais (proposta_id, ordem_servico_id, lista_materiais_id, criado_por)
select proposta, os, lista, ator
from origens_catalogo cross join lateral (values (integral), (por_linhas)) as propostas(proposta);
insert into comercial.sso_orcamento_publicacoes (proposta_id, versao, payload_publico, autor_id)
select proposta, 1, '{"preco_centavos":1200}', ator
from origens_catalogo cross join lateral (values (integral), (por_linhas)) as propostas(proposta);
insert into comercial.sso_portal_proposta_comandos (request_id, ator_id, payload, resultado)
select gen_random_uuid(), ator, jsonb_build_object('propostaId', proposta, 'versao', 1, 'decisao', 'aceita'),
  '{"state":"aceita"}'
from origens_catalogo cross join lateral (values (integral), (por_linhas)) as propostas(proposta);
insert into comercial.sso_itens_publicos_proposta (proposta_id, versao, itens, request_id, ator_id)
select por_linhas, 1, jsonb_build_array(
  jsonb_build_object('id', linha_b, 'descricao', 'Inspeção', 'quantidade', 2, 'precoUnitarioCentavos', 300),
  jsonb_build_object('id', linha_a, 'descricao', 'Montagem', 'quantidade', 1, 'precoUnitarioCentavos', 600)
), gen_random_uuid(), ator
from origens_catalogo;
insert into financeiro.sso_modo_faturamento_propostas (proposta_id, cliente_id, modo, motivo, request_id, ator_id)
select proposta, cliente, modo, 'Teste FIN-01', gen_random_uuid(), ator
from origens_catalogo cross join lateral (values (integral, 'integral'), (por_linhas, 'linhas')) as propostas(proposta, modo);

insert into financeiro.itens_faturaveis (id, cliente_id, origem_tipo, origem_id, valor_original_centavos, competencia)
select gen_random_uuid(), cliente, 'teste_sintetico', os, 2500, '2026-12-01'
from origens_catalogo where numero = 'CH-FIN01-A';

set local role authenticated;
set local request.jwt.claims = '{"sub":"18200200-0000-4000-8000-000000000001","role":"authenticated","user_role":"colaborador"}';

select results_eq($$
  select id, os_id, os_numero, valor_centavos, linhas
  from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000a', 'integral')
$$, $$
  values ('18200200-0000-4000-8000-00000000004a'::uuid, '18200200-0000-4000-8000-00000000002a'::uuid,
    'CH-FIN01-A'::text, '1200'::text, '[]'::jsonb)
$$, 'integral retorna só a proposta e a OS do Cliente A');
select results_eq($$
  select id from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000b', 'integral')
$$, $$ values ('18200200-0000-4000-8000-00000000004b'::uuid) $$,
  'a proposta integral excluída do A está elegível na consulta do B');
select results_eq($$
  select id from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000b', 'linhas')
$$, $$ values ('18200200-0000-4000-8000-00000000005b'::uuid) $$,
  'a proposta por linhas excluída do A está elegível na consulta do B');
select results_eq($$
  select id, os_id, valor_centavos, linhas
  from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000a', 'linhas')
$$, $$
  values ('18200200-0000-4000-8000-00000000005a'::uuid, '18200200-0000-4000-8000-00000000002a'::uuid, null::text,
    '[
      {"id":"18200200-0000-4000-8000-00000000007a","descricao":"Inspeção","quantidade":2},
      {"id":"18200200-0000-4000-8000-00000000006a","descricao":"Montagem","quantidade":1}
    ]'::jsonb)
$$, 'orcamento.emitir libera apenas as linhas do Cliente A e os campos mínimos em ordem');

reset role;
update comercial.sso_itens_publicos_gate set habilitado = false where id;
set local role authenticated;
select throws_ok($$
  select * from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000a', 'linhas')
$$, '55000', 'indisponivel', 'catálogo por linhas respeita o gate de itens públicos');
select results_eq($$
  select id from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000a', 'integral')
$$, $$ values ('18200200-0000-4000-8000-00000000004a'::uuid) $$,
  'gate de itens fechado preserva a disponibilidade do catálogo integral');

reset role;
update config.sso_concessoes set ativa = false
where usuario_id = '18200200-0000-4000-8000-000000000001'
  and cliente_id = '18200200-0000-4000-8000-00000000000a' and acao = 'orcamento.emitir';
set local role authenticated;
select ok(config.sso_autorizar_acao('custo.ler', '18200200-0000-4000-8000-00000000000a') is not true,
  'a sessão do relatório não tem capacidade de leitura de custos');
select is(financeiro.sso_relatorio_despesas_faturaveis_mediado(
  '18200200-0000-4000-8000-000000000001','18200200-0000-4000-8000-00000000000a','2026-12-01','2026-12-31'
  ) #>> '{faturaveis,originalCentavos}', '2500',
  'despesa_visita.gerir ainda libera o relatório com a capacidade de faturar');

reset role;
select ok(not has_function_privilege('anon',
  'financeiro.sso_listar_origens_proposta_faturavel(uuid,text,text,uuid)', 'execute'),
  'anon não tem privilégio de execução no catálogo');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$
  select * from financeiro.sso_listar_origens_proposta_faturavel('18200200-0000-4000-8000-00000000000a', 'integral')
$$, '42501', null, 'a chamada anônima ao catálogo é recusada');

select * from finish();
rollback;
