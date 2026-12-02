-- E00-S46_escopo_cliente_chamado_os.test.sql — pgTAP da F1 (ADR-1713, migration 1930).
-- Reproduz o ADM-01 do caderno: Gestor (supervisor, pcm:escrita) com concessão só no Cliente A
-- não vê o Cliente B nem nada dele, não cria Chamado/OS no B e não move linha do A para o B.
-- Positivo e negativo por tabela; gate desligado = comportamento antigo; revogação imediata.
begin;
select plan(61);

-- ---------------------------------------------------------------------------------------------
-- Massa (como postgres: sem RLS)
-- ---------------------------------------------------------------------------------------------
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046100-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046100-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046100-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46-semconcessao@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046100-0000-4000-8000-000000000004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46-sindico@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('e0046100-0000-4000-8000-000000000001','superadmin','Admin S46',true),
 ('e0046100-0000-4000-8000-000000000002','supervisor','Gestor S46',true),
 ('e0046100-0000-4000-8000-000000000003','colaborador','Sem concessão S46',true),
 ('e0046100-0000-4000-8000-000000000004','cliente-sindico','Síndico A S46',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values
 ('e0046100-0000-4000-8000-000000000002','pcm','escrita'),
 ('e0046100-0000-4000-8000-000000000003','pcm','escrita');
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('e0046100-0000-4000-8000-00000000000a','[TESTE] Cliente A S46',true,'e0046100-0000-4000-8000-000000000001'),
 ('e0046100-0000-4000-8000-00000000000b','[TESTE] Cliente B S46',true,'e0046100-0000-4000-8000-000000000001');
insert into config.usuario_cliente(user_id,cliente_id) values
 ('e0046100-0000-4000-8000-000000000004','e0046100-0000-4000-8000-00000000000a');
insert into config.sso_concessoes(id,usuario_id,acao,cliente_id) values
 ('e0046100-0000-4000-8000-0000000000c1','e0046100-0000-4000-8000-000000000002','chamado.os.criar','e0046100-0000-4000-8000-00000000000a');

insert into pcm.chamados(id,numero,cliente_id,titulo,origem,created_by) values
 ('e0046100-0000-4000-8000-0000000001a0','S46-CA','e0046100-0000-4000-8000-00000000000a','[TESTE] Chamado A','manual','e0046100-0000-4000-8000-000000000001'),
 ('e0046100-0000-4000-8000-0000000001b0','S46-CB','e0046100-0000-4000-8000-00000000000b','[TESTE] Chamado B','manual','e0046100-0000-4000-8000-000000000001');
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by,chamado_id) values
 ('e0046100-0000-4000-8000-0000000002a0','S46-CA','e0046100-0000-4000-8000-00000000000a','[TESTE] OS A','corretiva','solicitacao','media','solicitacao_cliente','e0046100-0000-4000-8000-000000000001','e0046100-0000-4000-8000-0000000001a0'),
 ('e0046100-0000-4000-8000-0000000002b0','S46-CB','e0046100-0000-4000-8000-00000000000b','[TESTE] OS B','corretiva','solicitacao','media','solicitacao_cliente','e0046100-0000-4000-8000-000000000001','e0046100-0000-4000-8000-0000000001b0');
-- OS avulsa (sem Chamado): mover de Cliente não esbarra na guarda de vínculo Chamado×OS.
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values
 ('e0046100-0000-4000-8000-0000000002a1','S46-OA2','e0046100-0000-4000-8000-00000000000a','[TESTE] OS avulsa A','corretiva','solicitacao','media','manual','e0046100-0000-4000-8000-000000000001');
insert into pcm.chamados_eventos(chamado_id,tipo) values
 ('e0046100-0000-4000-8000-0000000001a0','criado'), ('e0046100-0000-4000-8000-0000000001b0','criado');
insert into pcm.chamados_anotacoes(chamado_id,texto,autor_id) values
 ('e0046100-0000-4000-8000-0000000001a0','[TESTE] nota A','e0046100-0000-4000-8000-000000000001'),
 ('e0046100-0000-4000-8000-0000000001b0','[TESTE] nota B','e0046100-0000-4000-8000-000000000001');
insert into pcm.chamados_interacoes(chamado_id,cliente_id,autor_tipo,mensagem,created_by) values
 ('e0046100-0000-4000-8000-0000000001a0','e0046100-0000-4000-8000-00000000000a','interno','[TESTE] A','e0046100-0000-4000-8000-000000000001'),
 ('e0046100-0000-4000-8000-0000000001b0','e0046100-0000-4000-8000-00000000000b','interno','[TESTE] B','e0046100-0000-4000-8000-000000000001');
insert into pcm.os_notas(ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values
 ('e0046100-0000-4000-8000-0000000002a0','e0046100-0000-4000-8000-00000000000a','interno','[TESTE] A','e0046100-0000-4000-8000-000000000001'),
 ('e0046100-0000-4000-8000-0000000002b0','e0046100-0000-4000-8000-00000000000b','interno','[TESTE] B','e0046100-0000-4000-8000-000000000001');
insert into pcm.os_status_eventos(ordem_servico_id,status_novo) values
 ('e0046100-0000-4000-8000-0000000002a0','s46_teste'), ('e0046100-0000-4000-8000-0000000002b0','s46_teste');
insert into pcm.os_equipamentos_auvo(ordem_servico_id,auvo_equipment_id) values
 ('e0046100-0000-4000-8000-0000000002a0',994600001), ('e0046100-0000-4000-8000-0000000002b0',994600002);
insert into pcm.auvo_task_snapshots(ordem_servico_id,auvo_task_id) values
 ('e0046100-0000-4000-8000-0000000002a0',994600001), ('e0046100-0000-4000-8000-0000000002b0',994600002);
insert into pcm.requisicoes_servico(cliente_id,titulo) values
 ('e0046100-0000-4000-8000-00000000000a','[TESTE] S46 req A'), ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 req B');
insert into pcm.tickets(cliente_id,titulo) values
 ('e0046100-0000-4000-8000-00000000000a','[TESTE] S46 ticket A'), ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 ticket B'),
 (null,'[TESTE] S46 ticket sem cliente');
insert into pcm.cliente_responsaveis(cliente_id,nome) values
 ('e0046100-0000-4000-8000-00000000000a','[TESTE] S46 resp A'), ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 resp B');

update config.sso_escopo_cliente_config set habilitado = true where id;

-- ---------------------------------------------------------------------------------------------
-- Ajudantes
-- ---------------------------------------------------------------------------------------------
create function pg_temp.como(p_id uuid, p_papel text, p_extra jsonb default '{}') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', (jsonb_build_object('sub',p_id,'role','authenticated','user_role',p_papel,
    'user_modulos', jsonb_build_object('pcm','escrita')) || p_extra)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sair() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims','',true); end $$;
-- Linhas alcançadas por um UPDATE/DELETE sob o RLS do papel corrente.
create function pg_temp.linhas(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute p_sql; get diagnostics n = row_count; return n; end $$;
create function pg_temp.ve(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute 'select count(*) from (' || p_sql || ') x' into n; return n; end $$;

-- ---------------------------------------------------------------------------------------------
-- Gestor com concessão só no A
-- ---------------------------------------------------------------------------------------------
select pg_temp.como('e0046100-0000-4000-8000-000000000002','supervisor');

-- Cliente
select is(pg_temp.ve($$select 1 from pcm.clientes where id='e0046100-0000-4000-8000-00000000000a'$$), 1, 'clientes positivo: Gestor vê o Cliente A (concessão)');
select is(pg_temp.ve($$select 1 from pcm.clientes where id='e0046100-0000-4000-8000-00000000000b'$$), 0, 'clientes negativo (ADM-01): Gestor não vê o Cliente B nas listas');
select is(pg_temp.linhas($$update pcm.clientes set observacoes = 's46' where id='e0046100-0000-4000-8000-00000000000b'$$), 0, 'clientes negativo: UPDATE no B não alcança nenhuma linha');
select is(pg_temp.linhas($$update pcm.clientes set observacoes = 's46' where id='e0046100-0000-4000-8000-00000000000a'$$), 1, 'clientes positivo: UPDATE no A segue permitido');
select throws_ok($$insert into pcm.clientes(nome,ativo,created_by) values ('[TESTE] S46 novo',true,'e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'clientes negativo: sem escopo global não cria Cliente novo (decisão do dono)');

-- Chamado
select is(pg_temp.ve($$select 1 from pcm.chamados where id='e0046100-0000-4000-8000-0000000001a0'$$), 1, 'chamados positivo: vê Chamado do A');
select is(pg_temp.ve($$select 1 from pcm.chamados where id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'chamados negativo: não vê Chamado do B');
select throws_ok($$insert into pcm.chamados(numero,cliente_id,titulo,origem,created_by) values ('S46-NB','e0046100-0000-4000-8000-00000000000b','[TESTE] novo B','manual','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'chamados negativo (CH-0020): não cria Chamado no B');
select lives_ok($$insert into pcm.chamados(numero,cliente_id,titulo,origem,created_by) values ('S46-NA','e0046100-0000-4000-8000-00000000000a','[TESTE] novo A','manual','e0046100-0000-4000-8000-000000000002')$$, 'chamados positivo: cria Chamado no A');
select throws_ok($$update pcm.chamados set cliente_id='e0046100-0000-4000-8000-00000000000b' where id='e0046100-0000-4000-8000-0000000001a0'$$, '42501', null, 'chamados negativo: não move Chamado do A para o B');
select is(pg_temp.linhas($$update pcm.chamados set titulo='[TESTE] alterado' where id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'chamados negativo: UPDATE no Chamado do B não alcança linha');

-- OS
select is(pg_temp.ve($$select 1 from pcm.ordens_servico where id='e0046100-0000-4000-8000-0000000002a0'$$), 1, 'ordens_servico positivo: vê OS do A');
select is(pg_temp.ve($$select 1 from pcm.ordens_servico where id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'ordens_servico negativo: não vê OS do B');
select throws_ok($$insert into pcm.ordens_servico(numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values ('S46-OB','e0046100-0000-4000-8000-00000000000b','[TESTE] OS nova B','corretiva','solicitacao','media','manual','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'ordens_servico negativo: não cria OS no B');
select is(pg_temp.linhas($$update pcm.ordens_servico set titulo='[TESTE] alterada' where id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'ordens_servico negativo: UPDATE na OS do B não alcança linha');
select throws_ok($$update pcm.ordens_servico set client_id='e0046100-0000-4000-8000-00000000000b' where id='e0046100-0000-4000-8000-0000000002a1'$$, '42501', null, 'ordens_servico negativo: não move OS do A para o B');
select is(pg_temp.ve($$select 1 from pcm.operacao_itens where ordem_servico_id in ('e0046100-0000-4000-8000-0000000002a0','e0046100-0000-4000-8000-0000000002b0')$$), 1, 'Kanban (view operacao_itens, invoker): só a OS do A');

-- Tabelas com cliente_id
select is(pg_temp.ve($$select 1 from pcm.chamados_interacoes where chamado_id='e0046100-0000-4000-8000-0000000001a0'$$), 1, 'chamados_interacoes positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.chamados_interacoes where chamado_id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'chamados_interacoes negativo: B invisível');
select throws_ok($$insert into pcm.chamados_interacoes(chamado_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046100-0000-4000-8000-0000000001b0','e0046100-0000-4000-8000-00000000000b','interno','x','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'chamados_interacoes negativo: não escreve no B');
select is(pg_temp.ve($$select 1 from pcm.os_notas where ordem_servico_id='e0046100-0000-4000-8000-0000000002a0'$$), 1, 'os_notas positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.os_notas where ordem_servico_id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'os_notas negativo: B invisível');
select throws_ok($$insert into pcm.os_notas(ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046100-0000-4000-8000-0000000002b0','e0046100-0000-4000-8000-00000000000b','interno','x','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'os_notas negativo: não escreve no B');
select is(pg_temp.ve($$select 1 from pcm.requisicoes_servico where titulo='[TESTE] S46 req A'$$), 1, 'requisicoes_servico positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.requisicoes_servico where titulo='[TESTE] S46 req B'$$), 0, 'requisicoes_servico negativo: B invisível');
select throws_ok($$insert into pcm.requisicoes_servico(cliente_id,titulo) values ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 req nova B')$$, '42501', null, 'requisicoes_servico negativo: não cria no B');
select is(pg_temp.ve($$select 1 from pcm.tickets where titulo='[TESTE] S46 ticket A'$$), 1, 'tickets positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.tickets where titulo='[TESTE] S46 ticket B'$$), 0, 'tickets negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.tickets where titulo='[TESTE] S46 ticket sem cliente'$$), 1, 'tickets: linha sem Cliente fica só na regra de módulo');
select throws_ok($$insert into pcm.tickets(cliente_id,titulo) values ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 ticket novo B')$$, '42501', null, 'tickets negativo: não cria no B');
select is(pg_temp.ve($$select 1 from pcm.cliente_responsaveis where nome='[TESTE] S46 resp A'$$), 1, 'cliente_responsaveis positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.cliente_responsaveis where nome='[TESTE] S46 resp B'$$), 0, 'cliente_responsaveis negativo: B invisível');
select throws_ok($$insert into pcm.cliente_responsaveis(cliente_id,nome) values ('e0046100-0000-4000-8000-00000000000b','[TESTE] S46 resp novo B')$$, '42501', null, 'cliente_responsaveis negativo: não cria no B');

-- MÉDIO-1 da revisão adversarial: cliente_id da própria linha = A, mas pai (OS/Chamado) do B
select throws_ok($$insert into pcm.os_notas(ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046100-0000-4000-8000-0000000002b0','e0046100-0000-4000-8000-00000000000a','interno','forjada','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'os_notas negativo: cliente_id=A não grava nota na OS do B');
select lives_ok($$insert into pcm.os_notas(ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046100-0000-4000-8000-0000000002a0','e0046100-0000-4000-8000-00000000000a','interno','ok','e0046100-0000-4000-8000-000000000002')$$, 'os_notas positivo: grava nota na OS do A');
select throws_ok($$insert into pcm.chamados_interacoes(chamado_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046100-0000-4000-8000-0000000001b0','e0046100-0000-4000-8000-00000000000a','interno','forjada','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'chamados_interacoes negativo: cliente_id=A não grava no Chamado do B');
select throws_ok($$insert into pcm.requisicoes_servico(cliente_id,titulo,chamado_id) values ('e0046100-0000-4000-8000-00000000000a','[TESTE] S46 req forjada','e0046100-0000-4000-8000-0000000001b0')$$, '42501', null, 'requisicoes_servico negativo: cliente_id=A não aponta para o Chamado do B (insert)');
select throws_ok($$update pcm.requisicoes_servico set chamado_id='e0046100-0000-4000-8000-0000000001b0' where titulo='[TESTE] S46 req A'$$, '42501', null, 'requisicoes_servico negativo: não reaponta requisição do A para o Chamado do B (update)');
select lives_ok($$insert into pcm.requisicoes_servico(cliente_id,titulo,chamado_id) values ('e0046100-0000-4000-8000-00000000000a','[TESTE] S46 req com chamado A','e0046100-0000-4000-8000-0000000001a0')$$, 'requisicoes_servico positivo: aponta para o Chamado do A');

-- Filhos (herdam do pai)
select is(pg_temp.ve($$select 1 from pcm.chamados_eventos where chamado_id='e0046100-0000-4000-8000-0000000001a0' and tipo='criado'$$), 1, 'chamados_eventos positivo: evento do Chamado A visível');
select is(pg_temp.ve($$select 1 from pcm.chamados_eventos where chamado_id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'chamados_eventos negativo: eventos do Chamado B invisíveis');
select throws_ok($$insert into pcm.chamados_eventos(chamado_id,tipo) values ('e0046100-0000-4000-8000-0000000001b0','cancelado')$$, '42501', null, 'chamados_eventos negativo: não grava evento no Chamado B');
select is(pg_temp.ve($$select 1 from pcm.chamados_anotacoes where chamado_id='e0046100-0000-4000-8000-0000000001a0'$$), 1, 'chamados_anotacoes positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.chamados_anotacoes where chamado_id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'chamados_anotacoes negativo: B invisível');
select throws_ok($$insert into pcm.chamados_anotacoes(chamado_id,texto,autor_id) values ('e0046100-0000-4000-8000-0000000001b0','x','e0046100-0000-4000-8000-000000000002')$$, '42501', null, 'chamados_anotacoes negativo: não anota no Chamado B');
select is(pg_temp.ve($$select 1 from pcm.os_status_eventos where ordem_servico_id='e0046100-0000-4000-8000-0000000002a0' and status_novo='s46_teste'$$), 1, 'os_status_eventos positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.os_status_eventos where ordem_servico_id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'os_status_eventos negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.os_equipamentos_auvo where ordem_servico_id='e0046100-0000-4000-8000-0000000002a0'$$), 1, 'os_equipamentos_auvo positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.os_equipamentos_auvo where ordem_servico_id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'os_equipamentos_auvo negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.auvo_task_snapshots where ordem_servico_id='e0046100-0000-4000-8000-0000000002a0'$$), 1, 'auvo_task_snapshots positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.auvo_task_snapshots where ordem_servico_id='e0046100-0000-4000-8000-0000000002b0'$$), 0, 'auvo_task_snapshots negativo: B invisível');
select pg_temp.sair();

-- ---------------------------------------------------------------------------------------------
-- Concessão dada / revogada no meio da sessão (estado atual, não JWT)
-- ---------------------------------------------------------------------------------------------
insert into config.sso_concessoes(id,usuario_id,acao,cliente_id) values
 ('e0046100-0000-4000-8000-0000000000c2','e0046100-0000-4000-8000-000000000002','cliente.acessar','e0046100-0000-4000-8000-00000000000b');
select pg_temp.como('e0046100-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.chamados where id='e0046100-0000-4000-8000-0000000001b0'$$), 1, 'positivo: com cliente.acessar no B, o mesmo JWT passa a ver o Chamado do B');
select pg_temp.sair();
update config.sso_concessoes set ativa=false where id='e0046100-0000-4000-8000-0000000000c2';
select pg_temp.como('e0046100-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.chamados where id='e0046100-0000-4000-8000-0000000001b0'$$), 0, 'negativo: concessão revogada some na hora, mesmo JWT');
select pg_temp.sair();

-- ---------------------------------------------------------------------------------------------
-- Outros perfis
-- ---------------------------------------------------------------------------------------------
select pg_temp.como('e0046100-0000-4000-8000-000000000003','colaborador');
select is(pg_temp.ve($$select 1 from pcm.chamados where id in ('e0046100-0000-4000-8000-0000000001a0','e0046100-0000-4000-8000-0000000001b0')$$), 0, 'negativo: módulo pcm:escrita sem concessão nenhuma não vê Chamado de Cliente algum');
select is(pg_temp.ve($$select 1 from pcm.tickets where titulo='[TESTE] S46 ticket sem cliente'$$), 1, 'sem concessão: ticket sem Cliente segue visível pelo módulo');
select pg_temp.sair();

select pg_temp.como('e0046100-0000-4000-8000-000000000001','superadmin');
select is(pg_temp.ve($$select 1 from pcm.chamados where id in ('e0046100-0000-4000-8000-0000000001a0','e0046100-0000-4000-8000-0000000001b0')$$), 2, 'positivo: superadmin (escopo global) vê A e B sem concessão');
select lives_ok($$insert into pcm.clientes(nome,ativo,created_by) values ('[TESTE] S46 novo pelo admin',true,'e0046100-0000-4000-8000-000000000001')$$, 'positivo: superadmin cria Cliente novo');
select pg_temp.sair();

select pg_temp.como('e0046100-0000-4000-8000-000000000004','cliente-sindico', '{"cliente_id":"e0046100-0000-4000-8000-00000000000a","user_modulos":{}}');
select is(pg_temp.ve($$select 1 from pcm.chamados where id in ('e0046100-0000-4000-8000-0000000001a0','e0046100-0000-4000-8000-0000000001b0')$$), 1, 'síndico: segue vendo só o Chamado do próprio Cliente');
select is(pg_temp.ve($$select 1 from pcm.clientes where id in ('e0046100-0000-4000-8000-00000000000a','e0046100-0000-4000-8000-00000000000b')$$), 1, 'síndico: só o próprio Cliente');
select pg_temp.sair();

-- ---------------------------------------------------------------------------------------------
-- Gate desligado: comportamento anterior (produção até a F8)
-- ---------------------------------------------------------------------------------------------
update config.sso_escopo_cliente_config set habilitado = false where id;
select pg_temp.como('e0046100-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.chamados where id='e0046100-0000-4000-8000-0000000001b0'$$), 1, 'gate desligado: Gestor volta a ver o B (nada muda em produção até ligar)');
select lives_ok($$insert into pcm.clientes(nome,ativo,created_by) values ('[TESTE] S46 novo gate off',true,'e0046100-0000-4000-8000-000000000002')$$, 'gate desligado: criação de Cliente como antes');
select pg_temp.sair();

select * from finish();
rollback;
