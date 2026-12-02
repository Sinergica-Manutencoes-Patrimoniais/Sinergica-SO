-- FIN-01: autorização da consulta de Cliente com o JWT ainda ativo após revogação.
begin;
set local app.auvo_sync_write = 'true';
select plan(20);

update financeiro.sso_relatorio_despesas_mediado_gate set habilitado = true where id;
update pcm.sso_resumo_despesa_gate set habilitado = true where id;
update financeiro.sso_faturamento_gate set habilitado = true where id;
update financeiro.sso_modo_faturamento_gate set habilitado = true where id;
update financeiro.sso_servico_extra_gate set habilitado = true where id;
update financeiro.sso_leitura_fato_servico_gate set habilitado = true where id;

insert into auth.users (id, aud, role, email) values
 ('18200100-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'fin01-a@test.local'),
 ('18200100-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'fin01-b@test.local'),
 ('18200100-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'fin01-sem-capacidade@test.local');

insert into config.usuarios (user_id, papel, nome, ativo) values
 ('18200100-0000-4000-8000-000000000001', 'colaborador', 'Financeiro A', true),
 ('18200100-0000-4000-8000-000000000002', 'colaborador', 'Financeiro B', true),
 ('18200100-0000-4000-8000-000000000003', 'colaborador', 'Financeiro sem capacidade', true);

insert into config.usuario_modulos (user_id, modulo, nivel) values
 ('18200100-0000-4000-8000-000000000001', 'financeiro', 'escrita'),
 ('18200100-0000-4000-8000-000000000002', 'financeiro', 'escrita'),
 ('18200100-0000-4000-8000-000000000003', 'financeiro', 'escrita');

insert into pcm.clientes (id, nome, ativo, created_by) values
 ('18200100-0000-4000-8000-00000000000a', 'Cliente A FIN-01', true, '18200100-0000-4000-8000-000000000001'),
 ('18200100-0000-4000-8000-00000000000b', 'Cliente B FIN-01', true, '18200100-0000-4000-8000-000000000001'),
 ('18200100-0000-4000-8000-00000000000c', 'Cliente C FIN-01', true, '18200100-0000-4000-8000-000000000001');

insert into config.sso_concessoes (usuario_id, acao, cliente_id) values
 ('18200100-0000-4000-8000-000000000001', 'faturavel.efetivar', '18200100-0000-4000-8000-00000000000a'),
 ('18200100-0000-4000-8000-000000000001', 'faturavel.efetivar', '18200100-0000-4000-8000-00000000000c'),
 ('18200100-0000-4000-8000-000000000002', 'faturavel.efetivar', '18200100-0000-4000-8000-00000000000b');

insert into config.sso_concessoes (usuario_id, acao, cliente_id) values ('18200100-0000-4000-8000-000000000001', 'custo.ler', '18200100-0000-4000-8000-00000000000a');

insert into financeiro.itens_faturaveis (id, cliente_id, origem_tipo, origem_id, valor_original_centavos, competencia) values
 ('18200100-0000-4000-8000-00000000004a','18200100-0000-4000-8000-00000000000a',
  'teste_sintetico','18200100-0000-4000-8000-00000000005a',1200,'2026-12-01'),
 ('18200100-0000-4000-8000-00000000004b','18200100-0000-4000-8000-00000000000b',
  'teste_sintetico','18200100-0000-4000-8000-00000000005b',9876,'2026-12-01');

set local role authenticated;
set local request.jwt.claims = '{"sub":"18200100-0000-4000-8000-000000000001","role":"authenticated","user_role":"colaborador","user_modulos":{"financeiro":"escrita"}}';

select lives_ok($$ select financeiro.sso_relatorio_despesas_faturaveis_mediado('18200100-0000-4000-8000-000000000001','18200100-0000-4000-8000-00000000000a','2026-12-01','2026-12-31') $$,
  'Financeiro autorizado consulta relatório sem acesso de escrita no PCM');
select is(financeiro.sso_relatorio_despesas_faturaveis_mediado(
  '18200100-0000-4000-8000-000000000001','18200100-0000-4000-8000-00000000000a','2026-12-01','2026-12-31'
  ) #>> '{faturaveis,originalCentavos}', '1200', 'total do Cliente A exclui valores do Cliente B');
select throws_ok($$ select financeiro.sso_relatorio_despesas_faturaveis_mediado('18200100-0000-4000-8000-000000000001','18200100-0000-4000-8000-00000000000b','2026-12-01','2026-12-31') $$, '42501', 'sem_acesso', 'relatório bloqueia outro Cliente');
select throws_ok($$ select financeiro.sso_relatorio_despesas_faturaveis_mediado('18200100-0000-4000-8000-000000000001','18200100-0000-4000-8000-00000000000c','2026-12-01','2026-12-31') $$, '42501', 'sem_acesso', 'capacidade de faturar sem leitura de custos não libera relatório');
select throws_ok($$ select financeiro.sso_relatorio_despesas_faturaveis_mediado('18200100-0000-4000-8000-00000000000b','18200100-0000-4000-8000-00000000000a','2026-12-01','2026-12-31') $$, '42501', 'sem_acesso', 'relatório vincula ator ao JWT');
select lives_ok($$ select * from financeiro.sso_listar_origens_proposta_faturavel('18200100-0000-4000-8000-00000000000a', 'modo') $$,
  'Financeiro autorizado pode consultar a origem de proposta');
select throws_ok($$ select * from financeiro.sso_listar_origens_proposta_faturavel('18200100-0000-4000-8000-00000000000b', 'modo') $$, '42501', 'sem_acesso', 'catálogo bloqueia outro Cliente');
select throws_ok($$ select * from financeiro.sso_listar_origens_proposta_faturavel('18200100-0000-4000-8000-00000000000a', 'linhas') $$, '42501', 'sem_acesso', 'catálogo por linha exige autorização de orçamento no Cliente');

select is_empty($$ select * from financeiro.sso_listar_servicos_extra_mediado(
  '18200100-0000-4000-8000-00000000000a', null, 20) $$,
  'Financeiro autorizado recebe lista vazia de declarações sem falha de SQL');
select throws_ok($$ select * from financeiro.sso_listar_servicos_extra_mediado(
  '18200100-0000-4000-8000-00000000000b', null, 20) $$,
  '42501', 'sem_acesso', 'lista de declarações rejeita outro Cliente');
select is_empty($$
 select id from pcm.clientes where id = '18200100-0000-4000-8000-00000000000a'
 $$, 'RLS do PCM continua ocultando o cadastro para o usuário exclusivo de Financeiro');
select results_eq($$
 select * from financeiro.sso_listar_clientes_faturaveis()
 $$, $$
 values ('18200100-0000-4000-8000-00000000000a'::uuid, 'Cliente A FIN-01'::text),
        ('18200100-0000-4000-8000-00000000000c'::uuid, 'Cliente C FIN-01'::text)
 $$, 'Financeiro sem PCM recebe exclusivamente ID e nome dos Clientes concedidos');
select results_eq($$
 select * from financeiro.sso_listar_clientes_faturaveis(null, 1)
 $$, $$
 values ('18200100-0000-4000-8000-00000000000a'::uuid, 'Cliente A FIN-01'::text)
 $$, 'primeira página respeita o limite');
select results_eq($$
 select * from financeiro.sso_listar_clientes_faturaveis('18200100-0000-4000-8000-00000000000a', 1)
 $$, $$
 values ('18200100-0000-4000-8000-00000000000c'::uuid, 'Cliente C FIN-01'::text)
 $$, 'cursor exclui o Cliente já exibido e pula Clientes fora do escopo');
select throws_ok($$
 select * from financeiro.sso_listar_clientes_faturaveis(null, 101)
 $$, '22023', null, 'limite acima de 100 é recusado');

reset role;
update config.sso_concessoes set ativa = false
 where usuario_id = '18200100-0000-4000-8000-000000000001'
   and acao = 'faturavel.efetivar' and cliente_id = '18200100-0000-4000-8000-00000000000a';
set local role authenticated;
select throws_ok($$
 select * from financeiro.sso_listar_origens_proposta_faturavel('18200100-0000-4000-8000-00000000000a', 'modo')
 $$, '42501', 'sem_acesso', 'o mesmo JWT perde acesso ao catálogo após revogação');
select results_eq($$
 select * from financeiro.sso_listar_clientes_faturaveis()
 $$, $$
 values ('18200100-0000-4000-8000-00000000000c'::uuid, 'Cliente C FIN-01'::text)
 $$, 'Cliente revogado some imediatamente com o mesmo JWT');
set local request.jwt.claims = '{"sub":"18200100-0000-4000-8000-000000000003","role":"authenticated","user_role":"colaborador","user_modulos":{"financeiro":"escrita"}}';
select is_empty($$
 select * from financeiro.sso_listar_clientes_faturaveis()
 $$, 'Financeiro sem a capacidade recebe lista vazia');

set local role service_role;
select throws_ok($$
 select * from financeiro.sso_listar_clientes_faturaveis()
 $$, '42501', null, 'service_role não recebe execução');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$
 select * from financeiro.sso_listar_clientes_faturaveis()
 $$, '42501', null, 'anon não executa a RPC');

select * from finish();
rollback;
