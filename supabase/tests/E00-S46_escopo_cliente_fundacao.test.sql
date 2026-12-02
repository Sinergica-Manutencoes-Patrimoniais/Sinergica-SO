-- E00-S46_escopo_cliente_fundacao.test.sql — pgTAP da F0 (ADR-1713, migration 1932).
-- Regra de concessão do escopo por Cliente: positivo e negativo para cada origem (papel global,
-- concessão individual, por perfil, global por cliente_id nulo, síndico), gate, revogação
-- imediata, papel do JWT divergente, guarda das RPCs e relatório de impacto.
begin;
select plan(41);

-- Massa: A e B; superadmin, Gestor (supervisor), Operador (colaborador), síndico do A.
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0045000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0045000-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0045000-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-operador@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0045000-0000-4000-8000-000000000004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-sindico@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('e0045000-0000-4000-8000-00000000000a','[TESTE] Cliente A S45',true,'e0045000-0000-4000-8000-000000000001'),
 ('e0045000-0000-4000-8000-00000000000b','[TESTE] Cliente B S45',true,'e0045000-0000-4000-8000-000000000001');
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('e0045000-0000-4000-8000-000000000001','superadmin','Admin S45',true),
 ('e0045000-0000-4000-8000-000000000002','supervisor','Gestor S45',true),
 ('e0045000-0000-4000-8000-000000000003','colaborador','Operador S45',true),
 ('e0045000-0000-4000-8000-000000000004','cliente-sindico','Síndico A S45',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values
 ('e0045000-0000-4000-8000-000000000002','pcm','escrita'),
 ('e0045000-0000-4000-8000-000000000003','pcm','escrita');
insert into config.usuario_cliente(user_id,cliente_id) values
 ('e0045000-0000-4000-8000-000000000004','e0045000-0000-4000-8000-00000000000a');
insert into config.sso_concessoes(id,usuario_id,acao,cliente_id) values
 ('e0045000-0000-4000-8000-0000000000c1','e0045000-0000-4000-8000-000000000002','chamado.encerrar','e0045000-0000-4000-8000-00000000000a');
insert into config.sso_perfis(id,nome) values ('e0045000-0000-4000-8000-0000000000f1','[TESTE] Perfil S45');

create function pg_temp.como(p_id uuid, p_papel text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub',p_id,'role','authenticated','user_role',p_papel)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sair() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims','',true); end $$;
create function pg_temp.gate(p boolean) returns void language sql as $$
  update config.sso_escopo_cliente_config set habilitado = p where id $$;

-- 1. Catálogo e grants
select is((select habilitado from config.sso_escopo_cliente_config where id), false, 'F0: gate nasce desligado (nenhum acesso muda com a migration)');
select is((select papeis_globais from config.sso_escopo_cliente_config where id), array['superadmin']::text[], 'F0: padrão de escopo global = só superadmin (Pergunta 1 em aberto)');
select is((select nivel from config.sso_acoes where codigo='cliente.acessar'), 'leitura', 'F0: ação cliente.acessar existe e é só leitura');
select ok(not has_function_privilege('anon','config.sso_clientes_no_escopo()','EXECUTE'), 'F0: anon não executa sso_clientes_no_escopo');
select ok(not has_function_privilege('authenticated','config.sso_escopo_cliente_calcular(uuid)','EXECUTE'), 'F0: núcleo de cálculo (sem gate/JWT) não é exposto a authenticated');
select ok(not has_table_privilege('authenticated','config.sso_escopo_cliente_config','SELECT'), 'F0: configuração do gate não é legível pela API');
select ok(not has_table_privilege('authenticated','config.sso_escopo_cliente_config','UPDATE'), 'F0: configuração do gate não é alterável pela API');

-- 2. Gate desligado: comportamento de hoje (todos veem todos os Clientes)
select pg_temp.como('e0045000-0000-4000-8000-000000000003','colaborador');
select is(config.sso_escopo_cliente_global(), true, 'gate desligado: Operador sem concessão segue com escopo global (nada muda)');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), true, 'gate desligado: Cliente B no escopo de quem não tem concessão');
select lives_ok($$select config.sso_exigir_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b')$$, 'gate desligado: guarda não recusa');
select pg_temp.sair();
select pg_temp.gate(true);

-- 3. Superadmin: global por papel
select pg_temp.como('e0045000-0000-4000-8000-000000000001','superadmin');
select is(config.sso_escopo_cliente_global(), true, 'positivo: superadmin tem escopo global por papel');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), true, 'positivo: superadmin vê Cliente B sem concessão');
select is(config.sso_autorizar_acao('chamado.encerrar','e0045000-0000-4000-8000-00000000000a'), false, 'escopo global NÃO autoriza ação mediada: papel continua não bastando');
select pg_temp.sair();

-- 4. Gestor: concessão individual só no A
select pg_temp.como('e0045000-0000-4000-8000-000000000002','supervisor');
select is(config.sso_escopo_cliente_global(), false, 'negativo: supervisor não tem escopo global por papel');
select is(config.sso_clientes_no_escopo(), array['e0045000-0000-4000-8000-00000000000a']::uuid[], 'positivo: escopo do Gestor = Clientes com concessão (A)');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000a'), true, 'positivo: Gestor tem A no escopo');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), false, 'negativo (ADM-01): Gestor sem concessão em B não tem B no escopo');
select throws_ok($$select config.sso_exigir_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b')$$, '42501', 'sem_acesso', 'negativo: guarda recusa B com 42501 sem_acesso');
select lives_ok($$select config.sso_exigir_cliente_no_escopo('e0045000-0000-4000-8000-00000000000a')$$, 'positivo: guarda aceita A');
select throws_ok($$select config.sso_exigir_cliente_no_escopo(null)$$, '42501', 'sem_acesso', 'guarda estrita (F2): Cliente nulo em RPC é recusado, nunca vira "sem Cliente"');
select is(config.sso_cliente_no_escopo(null), true, 'semântica de linha: sso_cliente_no_escopo(null) segue true (policies)');
select pg_temp.sair();

-- 5. Concessão por perfil (qualquer ação, inclusive cliente.acessar); perfil/vínculo inativos não contam
insert into config.sso_concessoes(id,perfil_id,acao,cliente_id) values
 ('e0045000-0000-4000-8000-0000000000c2','e0045000-0000-4000-8000-0000000000f1','cliente.acessar','e0045000-0000-4000-8000-00000000000b');
insert into config.sso_usuario_perfis(usuario_id,perfil_id) values ('e0045000-0000-4000-8000-000000000003','e0045000-0000-4000-8000-0000000000f1');
select pg_temp.como('e0045000-0000-4000-8000-000000000003','colaborador');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), true, 'positivo: concessão cliente.acessar pelo perfil põe B no escopo');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000a'), false, 'negativo: Operador sem concessão em A');
select is(config.sso_autorizar_acao('chamado.encerrar','e0045000-0000-4000-8000-00000000000b'), false, 'cliente.acessar só dá escopo: não autoriza nenhuma ação mediada');
select pg_temp.sair();
update config.sso_usuario_perfis set ativo=false where usuario_id='e0045000-0000-4000-8000-000000000003';
select pg_temp.como('e0045000-0000-4000-8000-000000000003','colaborador');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), false, 'negativo: vínculo ao perfil inativo tira o escopo na hora');
select pg_temp.sair();
update config.sso_usuario_perfis set ativo=true where usuario_id='e0045000-0000-4000-8000-000000000003';
update config.sso_perfis set ativo=false where id='e0045000-0000-4000-8000-0000000000f1';
select pg_temp.como('e0045000-0000-4000-8000-000000000003','colaborador');
select is(config.sso_cliente_no_escopo('e0045000-0000-4000-8000-00000000000b'), false, 'negativo: perfil inativo tira o escopo na hora');
select pg_temp.sair();

-- 6. Revogação da concessão / usuário inativo / JWT com papel antigo
update config.sso_concessoes set ativa=false where id='e0045000-0000-4000-8000-0000000000c1';
select pg_temp.como('e0045000-0000-4000-8000-000000000002','supervisor');
select is(config.sso_clientes_no_escopo(), '{}'::uuid[], 'negativo: concessão revogada sai do escopo na mesma sessão (estado atual, não JWT)');
select pg_temp.sair();
update config.sso_concessoes set ativa=true where id='e0045000-0000-4000-8000-0000000000c1';
select pg_temp.como('e0045000-0000-4000-8000-000000000002','superadmin');
select is(config.sso_escopo_cliente_global(), false, 'negativo: JWT com papel diferente do banco não herda escopo global');
select is(config.sso_clientes_no_escopo(), '{}'::uuid[], 'negativo: JWT com papel divergente não tem escopo nenhum');
select pg_temp.sair();
update config.usuarios set ativo=false where user_id='e0045000-0000-4000-8000-000000000001';
select pg_temp.como('e0045000-0000-4000-8000-000000000001','superadmin');
select is(config.sso_escopo_cliente_global(), false, 'negativo: superadmin inativo perde o escopo global');
select pg_temp.sair();
update config.usuarios set ativo=true where user_id='e0045000-0000-4000-8000-000000000001';

-- 7. Concessão global (cliente_id nulo)
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values ('e0045000-0000-4000-8000-000000000002','cliente.acessar',null);
select pg_temp.como('e0045000-0000-4000-8000-000000000002','supervisor');
select is(config.sso_escopo_cliente_global(), true, 'positivo: concessão com cliente_id nulo dá escopo global');
select pg_temp.sair();
delete from config.sso_concessoes where usuario_id='e0045000-0000-4000-8000-000000000002' and cliente_id is null;

-- 8. Síndico: escopo = usuario_cliente
select pg_temp.como('e0045000-0000-4000-8000-000000000004','cliente-sindico');
select is(config.sso_escopo_cliente_global(), false, 'negativo: síndico nunca tem escopo global');
select is(config.sso_clientes_no_escopo(), array['e0045000-0000-4000-8000-00000000000a']::uuid[], 'positivo: escopo do síndico = Cliente do vínculo (usuario_cliente)');
select pg_temp.sair();

-- 9. Papéis globais configuráveis (resposta da Pergunta 1) e auditados
select pg_temp.gate(true);
update config.sso_escopo_cliente_config set papeis_globais = array['superadmin','supervisor'] where id;
select pg_temp.como('e0045000-0000-4000-8000-000000000002','supervisor');
select is(config.sso_escopo_cliente_global(), true, 'parametrizável: incluir supervisor em papeis_globais dá escopo global ao Gestor');
select pg_temp.sair();
select ok((select count(*) from audit.events where action='escopo_cliente.config_alterada') >= 2, 'mudança de gate/papéis globais fica em audit.events');
select throws_ok($$update config.sso_escopo_cliente_config set papeis_globais = array['cliente-sindico'] where id$$, '23514', null, 'síndico nunca entra em papeis_globais');
update config.sso_escopo_cliente_config set papeis_globais = array['superadmin'] where id;

-- 10. Sessão de sistema (cron/migration/service_role) não é escopada
select is(config.sso_escopo_cliente_global(), true, 'sessão de sistema (sem role authenticated) segue global com o gate ligado');
select set_config('request.jwt.claims','',true);
set local role authenticated;
select is(config.sso_escopo_cliente_global(), false, 'authenticated sem claims NÃO vira sessão de sistema');
reset role;

-- 11. Relatório de impacto: só superadmin
select pg_temp.como('e0045000-0000-4000-8000-000000000001','superadmin');
select is((select clientes_perdidos > 0 from config.sso_relatorio_impacto_escopo_cliente() where usuario_id='e0045000-0000-4000-8000-000000000002'), true, 'relatório: Gestor aparece perdendo Clientes (B e os demais sem concessão)');
select is((select clientes_perdidos from config.sso_relatorio_impacto_escopo_cliente() where usuario_id='e0045000-0000-4000-8000-000000000001'), 0, 'relatório: superadmin não perde nada');
select pg_temp.sair();
select pg_temp.como('e0045000-0000-4000-8000-000000000002','supervisor');
select throws_ok($$select * from config.sso_relatorio_impacto_escopo_cliente()$$, '42501', 'sem_acesso', 'negativo: relatório de impacto recusado para não-superadmin');
select pg_temp.sair();

select * from finish();
rollback;
