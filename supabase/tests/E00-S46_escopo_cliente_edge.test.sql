-- E00-S46_escopo_cliente_edge.test.sql — pgTAP da F6 (ADR-1713, migrations 1942 e 1943).
-- Personificação nas RPCs *_servico (service_role com sub = escopo do usuário; sem sub = sistema) e
-- config.sso_registro_no_escopo_do_usuario, usada pelas Edge Functions com service_role.
-- Contraprova: com o gate desligado, tudo segue global/true (nenhuma Edge Function muda).
begin;
select plan(36);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select ('e0046600-0000-4000-8000-00000000000'||n)::uuid,'00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f6-'||n||'@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now() from generate_series(1,4) n;
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('e0046600-0000-4000-8000-000000000001','superadmin','[TESTE] Admin F6',true),
 ('e0046600-0000-4000-8000-000000000002','supervisor','[TESTE] Gestor F6',true),
 ('e0046600-0000-4000-8000-000000000003','colaborador','[TESTE] Inativo F6',true),
 ('e0046600-0000-4000-8000-000000000004','cliente-sindico','[TESTE] Síndico F6',true);
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('e0046600-0000-4000-8000-00000000000a','[TESTE] A F6',true,'e0046600-0000-4000-8000-000000000001'),
 ('e0046600-0000-4000-8000-00000000000b','[TESTE] B F6',true,'e0046600-0000-4000-8000-000000000001');
insert into config.usuario_cliente(user_id,cliente_id) values ('e0046600-0000-4000-8000-000000000004','e0046600-0000-4000-8000-00000000000a');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('e0046600-0000-4000-8000-000000000002','cliente.acessar','e0046600-0000-4000-8000-00000000000a'),
 ('e0046600-0000-4000-8000-000000000003','cliente.acessar',null);
update config.usuarios set ativo = false where user_id = 'e0046600-0000-4000-8000-000000000003';
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values
 ('e0046600-0000-4000-8000-0000000001a0','S46F6-A','e0046600-0000-4000-8000-00000000000a','[TESTE] OS A','corretiva','solicitacao','media','manual','e0046600-0000-4000-8000-000000000001'),
 ('e0046600-0000-4000-8000-0000000001b0','S46F6-B','e0046600-0000-4000-8000-00000000000b','[TESTE] OS B','corretiva','solicitacao','media','manual','e0046600-0000-4000-8000-000000000001');
insert into financeiro.lancamentos(id,cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento) values
 ('e0046600-0000-4000-8000-0000000002a0','e0046600-0000-4000-8000-00000000000a','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date),
 ('e0046600-0000-4000-8000-0000000002b0','e0046600-0000-4000-8000-00000000000b','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date),
 ('e0046600-0000-4000-8000-0000000002c0',null,'entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date);
insert into pcm.pmoc_properties(id,client_id,name,created_by) values
 ('e0046600-0000-4000-8000-0000000003a0','e0046600-0000-4000-8000-00000000000a','[TESTE] Imóvel A','e0046600-0000-4000-8000-000000000001'),
 ('e0046600-0000-4000-8000-0000000003b0','e0046600-0000-4000-8000-00000000000b','[TESTE] Imóvel B','e0046600-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts(id,property_id,start_date,end_date,created_by) values
 ('e0046600-0000-4000-8000-0000000004a0','e0046600-0000-4000-8000-0000000003a0',current_date,current_date+1,'e0046600-0000-4000-8000-000000000001'),
 ('e0046600-0000-4000-8000-0000000004b0','e0046600-0000-4000-8000-0000000003b0',current_date,current_date+1,'e0046600-0000-4000-8000-000000000001');
insert into pcm.pmoc_records(id,contract_id,property_id,executed_date,created_by) values
 ('e0046600-0000-4000-8000-0000000005a0','e0046600-0000-4000-8000-0000000004a0','e0046600-0000-4000-8000-0000000003a0',current_date,'e0046600-0000-4000-8000-000000000001'),
 ('e0046600-0000-4000-8000-0000000005b0','e0046600-0000-4000-8000-0000000004b0','e0046600-0000-4000-8000-0000000003b0',current_date,'e0046600-0000-4000-8000-000000000001');

create function pg_temp.f(p_usuario text, p_tipo text, p_id text) returns boolean language sql as $$
  select config.sso_registro_no_escopo_do_usuario(p_usuario::uuid, p_tipo, p_id::uuid) $$;

-- Grants
select ok(not has_function_privilege('authenticated','config.sso_registro_no_escopo_do_usuario(uuid,text,uuid)','EXECUTE'), 'registro_no_escopo_do_usuario: authenticated não executa (só service_role)');
select ok(has_function_privilege('service_role','config.sso_registro_no_escopo_do_usuario(uuid,text,uuid)','EXECUTE'), 'registro_no_escopo_do_usuario: service_role executa');

-- Contraprova: gate desligado → tudo true / global (Edge Functions sem mudança)
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','os','e0046600-0000-4000-8000-0000000001b0'), true, 'gate desligado: OS do B liberada para o Gestor do A (como hoje)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','global',null), true, 'gate desligado: ação global liberada (como hoje)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','lancamento','e0046600-0000-4000-8000-0000000002b0'), true, 'gate desligado: lançamento do B liberado (como hoje)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','pmoc_record','e0046600-0000-4000-8000-0000000005b0'), true, 'gate desligado: registro PMOC do B liberado (como hoje)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','cliente','e0046600-0000-4000-8000-00000000000b'), true, 'gate desligado: Cliente B liberado (como hoje)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000004','os','e0046600-0000-4000-8000-0000000001b0'), true, 'gate desligado: nem o síndico muda aqui');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','os','e0046600-0000-4000-8000-0000000009ff'), true, 'gate desligado: registro inexistente segue para o 404 de sempre');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000003','os','e0046600-0000-4000-8000-0000000001b0'), true, 'gate desligado: nem o usuário inativo muda aqui (a Edge já recusa no requireAuth/gate por request)');
set local role service_role;
select set_config('request.jwt.claims', '{"sub":"e0046600-0000-4000-8000-000000000002","user_role":"supervisor"}', true);
select set_config('request.jwt.claim.sub', 'e0046600-0000-4000-8000-000000000002', true);
select is(config.sso_escopo_cliente_global(), true, 'gate desligado: personificação segue global');
select set_config('request.jwt.claims', '', true);
select set_config('request.jwt.claim.sub', '', true);
reset role;

update config.sso_escopo_cliente_config set habilitado = true where id;

-- Personificação nas *_servico
set local role service_role;
select is(config.sso_escopo_cliente_global(), true, 'service_role sem sub: sessão de sistema (global)');
select set_config('request.jwt.claims', '{"sub":"e0046600-0000-4000-8000-000000000002","user_role":"supervisor"}', true);
select set_config('request.jwt.claim.sub', 'e0046600-0000-4000-8000-000000000002', true);
select is(config.sso_escopo_cliente_global(), false, 'service_role personificando o Gestor: NÃO é sistema');
select is(config.sso_clientes_no_escopo(), array['e0046600-0000-4000-8000-00000000000a']::uuid[], 'personificação: escopo = Clientes do usuário personificado');
select is(config.sso_cliente_no_escopo('e0046600-0000-4000-8000-00000000000b'), false, 'personificação: Cliente B fora do escopo');
select throws_ok($$select config.sso_exigir_cliente_no_escopo('e0046600-0000-4000-8000-00000000000b')$$, '42501', 'sem_acesso', 'personificação: guarda recusa o B');
select lives_ok($$select config.sso_exigir_cliente_no_escopo('e0046600-0000-4000-8000-00000000000a')$$, 'personificação: guarda aceita o A');
select set_config('request.jwt.claims', '{"sub":"e0046600-0000-4000-8000-000000000002","user_role":"superadmin"}', true);
select is(config.sso_escopo_cliente_global(), false, 'personificação com papel divergente do banco: não herda escopo global');
select set_config('request.jwt.claims', '{"sub":"e0046600-0000-4000-8000-000000000001","user_role":"superadmin"}', true);
select set_config('request.jwt.claim.sub', 'e0046600-0000-4000-8000-000000000001', true);
select is(config.sso_escopo_cliente_global(), true, 'personificação do superadmin: global');
select set_config('request.jwt.claims', '', true);
select set_config('request.jwt.claim.sub', '', true);
select is(config.sso_escopo_cliente_global(), true, 'personificação desfeita: volta a ser sessão de sistema');
reset role;

-- sso_registro_no_escopo_do_usuario com o gate ligado
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','os','e0046600-0000-4000-8000-0000000001a0'), true, 'os positivo: A');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','os','e0046600-0000-4000-8000-0000000001b0'), false, 'os negativo: B');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','lancamento','e0046600-0000-4000-8000-0000000002a0'), true, 'lancamento positivo: A');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','lancamento','e0046600-0000-4000-8000-0000000002b0'), false, 'lancamento negativo: B');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','lancamento','e0046600-0000-4000-8000-0000000002c0'), true, 'lancamento sem Cliente: só módulo');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','pmoc_record','e0046600-0000-4000-8000-0000000005a0'), true, 'pmoc_record positivo: A');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','pmoc_record','e0046600-0000-4000-8000-0000000005b0'), false, 'pmoc_record negativo: B');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','cliente','e0046600-0000-4000-8000-00000000000b'), false, 'cliente negativo: B');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','os','e0046600-0000-4000-8000-0000000009ff'), false, 'BAIXO-3: registro inexistente = mesmo resultado que outro Cliente (false), sem oráculo');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000001','os','e0046600-0000-4000-8000-0000000009ff'), true, 'escopo global: inexistente segue para o 404 de sempre (sem consulta)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','global',null), false, 'global negativo: Gestor sem escopo global');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000001','global',null), true, 'global positivo: superadmin');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000001','os','e0046600-0000-4000-8000-0000000001b0'), true, 'superadmin: OS do B');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000003','os','e0046600-0000-4000-8000-0000000001a0'), false, 'usuário inativo: false mesmo com concessão global');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000004','os','e0046600-0000-4000-8000-0000000001a0'), false, 'síndico: false (Edge interna não é caminho do Portal)');
select is(pg_temp.f('e0046600-0000-4000-8000-000000000002','tipo_invalido','e0046600-0000-4000-8000-0000000001a0'), false, 'tipo desconhecido: false');

select * from finish();
rollback;
