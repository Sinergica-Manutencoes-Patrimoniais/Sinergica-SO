-- E01-S193 S5 (INS-01): o Inspetor registra escopo, e o PCM pode liberá-lo depois.
begin;
set local app.auvo_sync_write = 'true';
select plan(34);

select ok((select relrowsecurity and relforcerowsecurity from pg_class
  where oid = 'pcm.sso_inspecao_backlog_escopo_gate'::regclass), 'Gate com RLS FORCE');
select ok(not has_function_privilege('anon','pcm.sso_gerar_backlog_inspecao(uuid,uuid,uuid,jsonb)','EXECUTE'),
  'Anônimo não pode escrever');
select ok(has_function_privilege('authenticated','pcm.sso_gerar_backlog_inspecao(uuid,uuid,uuid,jsonb)','EXECUTE'),
  'RPC alcançável por sessão autenticada');

insert into auth.users (id, email) values
  ('19350000-0000-4000-8000-000000000001', 'inspetor-ins01@test.invalid'),
  ('19350000-0000-4000-8000-000000000002', 'operador-ins01@test.invalid'),
  ('19350000-0000-4000-8000-000000000003', 'superadmin-ins01@test.invalid'),
  ('19350000-0000-4000-8000-000000000004', 'leitor-ins01@test.invalid');
insert into config.usuarios (user_id, papel, nome, ativo) values
  ('19350000-0000-4000-8000-000000000001', 'colaborador', 'Inspetor', true),
  ('19350000-0000-4000-8000-000000000002', 'colaborador', 'Operador', true),
  ('19350000-0000-4000-8000-000000000003', 'superadmin', 'Gestor PCM', true),
  ('19350000-0000-4000-8000-000000000004', 'colaborador', 'Leitor PCM', true);
insert into config.usuario_modulos (user_id, modulo, nivel) values
  ('19350000-0000-4000-8000-000000000001', 'pcm', 'escrita'), ('19350000-0000-4000-8000-000000000002', 'pcm', 'escrita'),
  ('19350000-0000-4000-8000-000000000004', 'pcm', 'leitura');
insert into pcm.clientes (id, nome, ativo, created_by) values
  ('19350000-0000-4000-8000-000000000011', 'Cliente INS-01', true, '19350000-0000-4000-8000-000000000003'),
  ('19350000-0000-4000-8000-000000000012', 'Outro Cliente INS-01', true, '19350000-0000-4000-8000-000000000003');
insert into config.sso_concessoes (usuario_id, acao, cliente_id) values
  ('19350000-0000-4000-8000-000000000001', 'cadastro.gerir', '19350000-0000-4000-8000-000000000011'),
  ('19350000-0000-4000-8000-000000000003', 'cadastro.gerir', '19350000-0000-4000-8000-000000000011'),
  ('19350000-0000-4000-8000-000000000004', 'cadastro.gerir', '19350000-0000-4000-8000-000000000011'),
  ('19350000-0000-4000-8000-000000000003', 'execucao.validar', '19350000-0000-4000-8000-000000000011'),
  ('19350000-0000-4000-8000-000000000003', 'chamado.escopo.gerir', '19350000-0000-4000-8000-000000000011'),
  ('19350000-0000-4000-8000-000000000003', 'backlog.promover', '19350000-0000-4000-8000-000000000011');
insert into pcm.sistemas (id, cliente_id, nome) values
  ('19350000-0000-4000-8000-000000000031', '19350000-0000-4000-8000-000000000011', 'QD-01'),
  ('19350000-0000-4000-8000-000000000032', '19350000-0000-4000-8000-000000000012', 'QD-01');
insert into pcm.inspecoes (id, client_id, titulo, created_by) values
  ('19350000-0000-4000-8000-000000000021', '19350000-0000-4000-8000-000000000011', 'Diagnóstico inicial', '19350000-0000-4000-8000-000000000001');
insert into pcm.inspecao_itens
  (id, inspecao_id, client_id, sistema, descricao, resultado, gravidade, urgencia, tendencia, created_by)
values
  ('19350000-0000-4000-8000-000000000041', '19350000-0000-4000-8000-000000000021', '19350000-0000-4000-8000-000000000011', 'eletrico', 'Isolar circuito exposto', 'nao_conforme', 4, 4, 3, '19350000-0000-4000-8000-000000000001'),
  ('19350000-0000-4000-8000-000000000042', '19350000-0000-4000-8000-000000000021', '19350000-0000-4000-8000-000000000011', 'eletrico', 'Aterramento adequado', 'conforme', null, null, null, '19350000-0000-4000-8000-000000000001');

create function pg_temp.confirmar(p_id uuid default '19350000-0000-4000-8000-000000000051', p_itens jsonb default
  '[{"itemId":"19350000-0000-4000-8000-000000000041","alvoTipo":"sistema","alvoId":"19350000-0000-4000-8000-000000000031","gravidade":4,"urgencia":4,"tendencia":3,"dorCliente":null,"esforcoHoras":2}]'::jsonb)
returns jsonb language sql as $$
  select pcm.sso_gerar_backlog_inspecao(p_id, '19350000-0000-4000-8000-000000000011', '19350000-0000-4000-8000-000000000021', p_itens)
$$;

create function pg_temp.pre(p_item uuid) returns uuid language sql as $$
  insert into pcm.ordens_servico
    (client_id, numero, titulo, categoria, status, prioridade, origem, origem_inspecao_item_id, created_by)
  values ('19350000-0000-4000-8000-000000000011', 'PRE-INS01', 'PRE', 'corretiva', 'solicitacao', 'media', 'vistoria',
    p_item, '19350000-0000-4000-8000-000000000001') returning id
$$;
create function pg_temp.chamado(p_item uuid) returns uuid language sql as $$
  insert into pcm.chamados (cliente_id, numero, titulo, origem, origem_inspecao_item_id, created_by)
  values ('19350000-0000-4000-8000-000000000011', 'CH-INS01', 'Chamado direto', 'inspecao',
    p_item, '19350000-0000-4000-8000-000000000001') returning id
$$;
create function pg_temp.destino(p_item uuid, p_destino text) returns void language sql as $$
  update pcm.inspecao_itens set destino=p_destino where id=p_item
$$;

select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000001","role":"authenticated","user_role":"colaborador"}', true);
set local role authenticated;
select throws_ok('select pg_temp.confirmar()', '55000', 'backlog_inspecao_desabilitado', 'Gate novo fechado');
reset role;
savepoint legado;
select lives_ok($$select pg_temp.pre('19350000-0000-4000-8000-000000000042')$$,
  'Gate fechado permite criar PRE no fluxo legado');
select lives_ok($$select pg_temp.chamado('19350000-0000-4000-8000-000000000042')$$,
  'Gate fechado permite o Chamado direto legado');
rollback to savepoint legado;

update pcm.sso_inspecao_backlog_escopo_gate set habilitado = true where id;
update pcm.sso_pendencias_gate set habilitado = true where id;
update pcm.sso_backlog_composicao_gate set habilitado = true where id;

select throws_ok($$select pg_temp.chamado('19350000-0000-4000-8000-000000000041')$$,
  '55000', 'chamado_inspecao_congelado', 'Gate aberto congela o Chamado direto');
select throws_ok($$select pg_temp.destino('19350000-0000-4000-8000-000000000041', 'chamado')$$,
  '55000', 'destino_inspecao_congelado', 'Gate aberto congela marcação de destino legado');
select throws_ok($$select pg_temp.destino('19350000-0000-4000-8000-000000000041', 'backlog')$$,
  '55000', 'destino_inspecao_congelado', 'Gate aberto exige Pendência para marcar Backlog');

select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000004","role":"authenticated","user_role":"colaborador"}', true);
set local role authenticated;
select throws_ok('select pg_temp.confirmar()', '42501', 'sem_acesso', 'cadastro.gerir sem escrita no PCM é insuficiente');
reset role;
select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000002","role":"authenticated","user_role":"colaborador"}', true);
set local role authenticated;
select throws_ok('select pg_temp.confirmar()', '42501', 'sem_acesso', 'PCM sem concessão no Cliente recusado');
reset role;
select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000001","role":"authenticated","user_role":"colaborador"}', true);
set local role authenticated;
select throws_ok($$select pcm.sso_gerar_backlog_inspecao('19350000-0000-4000-8000-000000000051', '19350000-0000-4000-8000-000000000012', '19350000-0000-4000-8000-000000000021', '[]')$$,
  '42501', 'sem_acesso', 'Inspetor não pode registrar escopo de outro Cliente');
select throws_ok($$select pg_temp.confirmar('19350000-0000-4000-8000-000000000051', '[{"itemId":"19350000-0000-4000-8000-000000000041","alvoTipo":"sistema","alvoId":"19350000-0000-4000-8000-000000000032","gravidade":4,"urgencia":4,"tendencia":3,"dorCliente":null,"esforcoHoras":2}]')$$,
  '23514', 'alvo_indisponivel', 'Ativo de outro Cliente recusado');
select throws_ok($$select pg_temp.confirmar('19350000-0000-4000-8000-000000000051', '[{"itemId":"19350000-0000-4000-8000-000000000041","alvoTipo":"sistema","alvoId":"19350000-0000-4000-8000-000000000031","gravidade":4,"urgencia":4,"tendencia":3,"dorCliente":null,"esforcoHoras":2},{"itemId":"19350000-0000-4000-8000-000000000042","alvoTipo":"sistema","alvoId":"19350000-0000-4000-8000-000000000031","gravidade":4,"urgencia":4,"tendencia":3,"dorCliente":null,"esforcoHoras":2}]')$$,
  '23514', 'achado_indisponivel', 'Achado conforme recusa o lote inteiro');
reset role;
select is((select count(*) from pcm.sso_pendencias_tecnicas where cliente_id = '19350000-0000-4000-8000-000000000011'),
  0::bigint, 'Erro no segundo achado desfaz o primeiro');
select throws_ok($$insert into pcm.ordens_servico
  (client_id, numero, titulo, categoria, status, prioridade, origem, origem_inspecao_item_id, created_by)
  values ('19350000-0000-4000-8000-000000000011', 'PRE-INS01', 'PRE', 'corretiva', 'solicitacao', 'media', 'vistoria',
    '19350000-0000-4000-8000-000000000041', '19350000-0000-4000-8000-000000000001')$$, '55000', 'pre_inspecao_congelado', 'Writer legado congelado pelo gate');

set local role authenticated;
select lives_ok('select pg_temp.confirmar()', 'Inspetor autorizado confirma sem execucao.validar');
select is(jsonb_array_length(pg_temp.confirmar()), 1, 'Repetição do pedido devolve o mesmo resultado');
select throws_ok($$select pg_temp.confirmar('19350000-0000-4000-8000-000000000052')$$, '23514', 'achado_indisponivel',
  'Novo pedido para o achado não cria duplicata');
select throws_ok($$select pg_temp.confirmar('19350000-0000-4000-8000-000000000051', '[{"itemId":"19350000-0000-4000-8000-000000000041","alvoTipo":"sistema","alvoId":"19350000-0000-4000-8000-000000000031","gravidade":5,"urgencia":4,"tendencia":3,"dorCliente":null,"esforcoHoras":2}]')$$,
  '23505', 'request_id_conflitante', 'Mesmo request_id com GUT diferente é recusado');
reset role;
select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000003","role":"authenticated","user_role":"superadmin"}', true);
set local role authenticated;
select throws_ok('select pg_temp.confirmar()', '42501', 'sem_acesso', 'Outro usuário autorizado não recupera o recibo');
reset role;
update pcm.sso_inspecao_backlog_escopo_gate set habilitado = false where id;
select throws_ok('select pg_temp.confirmar()', '55000', 'backlog_inspecao_desabilitado', 'Fechar o gate recusa a confirmação mesmo com recibo');
select throws_ok($$select pg_temp.pre('19350000-0000-4000-8000-000000000041')$$,
  '55000', 'pre_inspecao_congelado', 'Fechar o gate mantém a guarda de OS PRE para Pendência existente');
select throws_ok($$select pg_temp.chamado('19350000-0000-4000-8000-000000000041')$$,
  '55000', 'chamado_inspecao_congelado', 'Fechar o gate não reabre o Chamado direto de achado encaminhado');
select throws_ok($$select pg_temp.destino('19350000-0000-4000-8000-000000000041', null)$$,
  '55000', 'destino_inspecao_congelado', 'Fechar o gate não permite limpar o destino Backlog');
select throws_ok($$select pg_temp.destino('19350000-0000-4000-8000-000000000041', 'chamado')$$,
  '55000', 'destino_inspecao_congelado', 'Fechar o gate não permite trocar o destino por Chamado');
select is((select count(*) from pcm.sso_pendencias_tecnicas where inspecao_item_id = '19350000-0000-4000-8000-000000000041'),
  1::bigint, 'Uma Pendência vinculada ao item fonte');
select is((select num_nonnulls(resposta_id, retorno_id, os_id) from pcm.sso_pendencias_tecnicas
  where inspecao_item_id='19350000-0000-4000-8000-000000000041'), 0,
  'A Pendência de inspeção não fabrica resposta, retorno nem OS de origem');
select is((select array[c.gravidade,c.urgencia,c.tendencia]
  from pcm.sso_backlog_composicoes c join pcm.sso_backlog_pendencias b on b.composicao_id=c.id
  join pcm.sso_pendencias_tecnicas p on p.id=b.pendencia_id where p.inspecao_item_id='19350000-0000-4000-8000-000000000041'),
  array[4,4,3]::smallint[], 'GUT confirmado no Item de Backlog');
select is((select destino from pcm.inspecao_itens where id='19350000-0000-4000-8000-000000000041'), 'backlog',
  'Achado marcado como encaminhado');
select is((select count(*) from pcm.chamados where cliente_id='19350000-0000-4000-8000-000000000011')
  + (select count(*) from pcm.ordens_servico where client_id='19350000-0000-4000-8000-000000000011'), 0::bigint,
  'Zero Chamados e OS após confirmação');

savepoint religar;
select pg_temp.chamado(null);
select throws_ok($$update pcm.chamados set origem_inspecao_item_id='19350000-0000-4000-8000-000000000041'
  where numero='CH-INS01'$$,
  '55000', 'chamado_inspecao_congelado', 'Chamado pré-existente também não pode ganhar a origem do achado');
rollback to savepoint religar;

update pcm.sso_promocao_backlog_gate set habilitado = true where id;
update pcm.chamado_os_gate set habilitado = true where id;
update pcm.sso_backlog_chamado_gate set habilitado = true where id;
update pcm.sso_backlog_parcela_gate set habilitado = true where id;
select set_config('request.jwt.claims', '{"sub":"19350000-0000-4000-8000-000000000003","role":"authenticated","user_role":"superadmin"}', true);
select lives_ok($$select pcm.sso_liberar_escopo_backlog('19350000-0000-4000-8000-000000000053', '19350000-0000-4000-8000-000000000011',
  (select id from pcm.sso_backlog_composicoes where cliente_id='19350000-0000-4000-8000-000000000011'),
  1, '19350000-0000-4000-8000-000000000061', 'Escopo da inspeção', null)$$, 'PCM libera o escopo de origem Inspeção');
select is((select status from pcm.chamados where id='19350000-0000-4000-8000-000000000061'), 'demanda',
  'O Chamado só nasce em Demanda quando o PCM libera o Item');

select * from finish();
rollback;
