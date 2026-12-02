-- E00-S46_escopo_cliente_relatorios_portal.test.sql — pgTAP da F4 (ADR-1713, migration 1940).
-- Relatórios publicados, notificações e satisfação do Portal, orçamentos e decisões (lado interno),
-- RPCs de custo/rentabilidade/auditoria de anexos, e as referências (c), (d), (e) da revisão da F3.
-- Positivo no A, negativo no B, contraprova com o gate desligado.
begin;
select plan(34);
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046400-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f4-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046400-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f4-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046400-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f4-sindico@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('e0046400-0000-4000-8000-000000000001','superadmin','Admin S46 F4',true), ('e0046400-0000-4000-8000-000000000002','supervisor','Gestor S46 F4',true), ('e0046400-0000-4000-8000-000000000003','cliente-sindico','Síndico A S46 F4',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0046400-0000-4000-8000-000000000002','pcm','escrita'), ('e0046400-0000-4000-8000-000000000002','financeiro','leitura');
insert into pcm.clientes(id,nome,ativo,created_by) values ('e0046400-0000-4000-8000-00000000000a','[TESTE] Cliente A S46 F4',true,'e0046400-0000-4000-8000-000000000001'), ('e0046400-0000-4000-8000-00000000000b','[TESTE] Cliente B S46 F4',true,'e0046400-0000-4000-8000-000000000001');
insert into config.usuario_cliente(user_id,cliente_id) values ('e0046400-0000-4000-8000-000000000003','e0046400-0000-4000-8000-00000000000a');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values ('e0046400-0000-4000-8000-000000000002','cliente.acessar','e0046400-0000-4000-8000-00000000000a'), ('e0046400-0000-4000-8000-000000000001','cliente.acessar','e0046400-0000-4000-8000-00000000000a');
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by,check_out_at) values ('e0046400-0000-4000-8000-000000000100','S46F4-A','e0046400-0000-4000-8000-00000000000a','[TESTE] OS A','corretiva','finalizado','media','manual','e0046400-0000-4000-8000-000000000001',now());
insert into pcm.requisicoes_servico(id,cliente_id,titulo) values ('e0046400-0000-4000-8000-000000000101','e0046400-0000-4000-8000-00000000000a','[TESTE] Req A');
insert into pcm.orcamentos_servico(id,requisicao_id,cliente_id,numero,titulo,valor_total_centavos) values ('e0046400-0000-4000-8000-000000000102','e0046400-0000-4000-8000-000000000101','e0046400-0000-4000-8000-00000000000a','S46F4-ORC-A','[TESTE] Orçamento A',100);
insert into pcm.orcamento_decisoes(id,orcamento_id,cliente_id,decisao,autor_user_id) values ('e0046400-0000-4000-8000-000000000103','e0046400-0000-4000-8000-000000000102','e0046400-0000-4000-8000-00000000000a','aprovado','e0046400-0000-4000-8000-000000000001');
insert into pcm.relatorios_cliente_publicados(id,cliente_id,titulo,periodo_inicio,periodo_fim,conteudo,created_by) values ('e0046400-0000-4000-8000-000000000104','e0046400-0000-4000-8000-00000000000a','[TESTE] Relatório A',current_date,current_date,'{}','e0046400-0000-4000-8000-000000000001');
insert into pcm.portal_notificacoes(id,cliente_id,tipo,titulo,mensagem) values ('e0046400-0000-4000-8000-000000000105','e0046400-0000-4000-8000-00000000000a','geral','[TESTE] Aviso A','x');
insert into pcm.portal_satisfacao(id,ordem_servico_id,cliente_id,created_by,csat) values ('e0046400-0000-4000-8000-000000000106','e0046400-0000-4000-8000-000000000100','e0046400-0000-4000-8000-00000000000a','e0046400-0000-4000-8000-000000000001',5);
insert into pcm.os_notas(id,ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046400-0000-4000-8000-000000000107','e0046400-0000-4000-8000-000000000100','e0046400-0000-4000-8000-00000000000a','interno','[TESTE] nota','e0046400-0000-4000-8000-000000000001');
insert into pcm.sso_portal_anexos_publicacoes(id,nota_id,cliente_id,ordem_servico_id,objeto_id,caminho,titulo,ator_id,request_id) values ('e0046400-0000-4000-8000-000000000108','e0046400-0000-4000-8000-000000000107','e0046400-0000-4000-8000-00000000000a','e0046400-0000-4000-8000-000000000100','e0046400-0000-4000-8000-000000000109','s46f4/a','[TESTE] Anexo A','e0046400-0000-4000-8000-000000000001','e0046400-0000-4000-8000-00000000010a');
insert into pcm.areas(id,cliente_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000010b','e0046400-0000-4000-8000-00000000000a','[TESTE] Área A','e0046400-0000-4000-8000-000000000001');
insert into pcm.local_tipos(id,cliente_id,nome) values ('e0046400-0000-4000-8000-00000000010c','e0046400-0000-4000-8000-00000000000a','[TESTE] Tipo A');
insert into pcm.locais(id,area_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000010d','e0046400-0000-4000-8000-00000000010b','[TESTE] Local A','e0046400-0000-4000-8000-000000000001');
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by,check_out_at) values ('e0046400-0000-4000-8000-00000000010e','S46F4-B','e0046400-0000-4000-8000-00000000000b','[TESTE] OS B','corretiva','finalizado','media','manual','e0046400-0000-4000-8000-000000000001',now());
insert into pcm.requisicoes_servico(id,cliente_id,titulo) values ('e0046400-0000-4000-8000-00000000010f','e0046400-0000-4000-8000-00000000000b','[TESTE] Req B');
insert into pcm.orcamentos_servico(id,requisicao_id,cliente_id,numero,titulo,valor_total_centavos) values ('e0046400-0000-4000-8000-000000000110','e0046400-0000-4000-8000-00000000010f','e0046400-0000-4000-8000-00000000000b','S46F4-ORC-B','[TESTE] Orçamento B',100);
insert into pcm.orcamento_decisoes(id,orcamento_id,cliente_id,decisao,autor_user_id) values ('e0046400-0000-4000-8000-000000000111','e0046400-0000-4000-8000-000000000110','e0046400-0000-4000-8000-00000000000b','aprovado','e0046400-0000-4000-8000-000000000001');
insert into pcm.relatorios_cliente_publicados(id,cliente_id,titulo,periodo_inicio,periodo_fim,conteudo,created_by) values ('e0046400-0000-4000-8000-000000000112','e0046400-0000-4000-8000-00000000000b','[TESTE] Relatório B',current_date,current_date,'{}','e0046400-0000-4000-8000-000000000001');
insert into pcm.portal_notificacoes(id,cliente_id,tipo,titulo,mensagem) values ('e0046400-0000-4000-8000-000000000113','e0046400-0000-4000-8000-00000000000b','geral','[TESTE] Aviso B','x');
insert into pcm.portal_satisfacao(id,ordem_servico_id,cliente_id,created_by,csat) values ('e0046400-0000-4000-8000-000000000114','e0046400-0000-4000-8000-00000000010e','e0046400-0000-4000-8000-00000000000b','e0046400-0000-4000-8000-000000000001',5);
insert into pcm.os_notas(id,ordem_servico_id,cliente_id,autor_tipo,mensagem,created_by) values ('e0046400-0000-4000-8000-000000000115','e0046400-0000-4000-8000-00000000010e','e0046400-0000-4000-8000-00000000000b','interno','[TESTE] nota','e0046400-0000-4000-8000-000000000001');
insert into pcm.sso_portal_anexos_publicacoes(id,nota_id,cliente_id,ordem_servico_id,objeto_id,caminho,titulo,ator_id,request_id) values ('e0046400-0000-4000-8000-000000000116','e0046400-0000-4000-8000-000000000115','e0046400-0000-4000-8000-00000000000b','e0046400-0000-4000-8000-00000000010e','e0046400-0000-4000-8000-000000000117','s46f4/b','[TESTE] Anexo B','e0046400-0000-4000-8000-000000000001','e0046400-0000-4000-8000-000000000118');
insert into pcm.areas(id,cliente_id,nome,created_by) values ('e0046400-0000-4000-8000-000000000119','e0046400-0000-4000-8000-00000000000b','[TESTE] Área B','e0046400-0000-4000-8000-000000000001');
insert into pcm.local_tipos(id,cliente_id,nome) values ('e0046400-0000-4000-8000-00000000011a','e0046400-0000-4000-8000-00000000000b','[TESTE] Tipo B');
insert into pcm.locais(id,area_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000011b','e0046400-0000-4000-8000-000000000119','[TESTE] Local B','e0046400-0000-4000-8000-000000000001');
insert into pcm.areas(id,cliente_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000011c','e0046400-0000-4000-8000-00000000000a','[TESTE] Área A2','e0046400-0000-4000-8000-000000000001');
insert into pcm.locais(id,area_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000011d','e0046400-0000-4000-8000-00000000011c','[TESTE] Local A2','e0046400-0000-4000-8000-000000000001');
insert into pcm.pmoc_properties(id,client_id,name,created_by) values ('e0046400-0000-4000-8000-00000000011e','e0046400-0000-4000-8000-00000000000a','[TESTE] Imóvel A','e0046400-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts(id,property_id,start_date,end_date,created_by) values ('e0046400-0000-4000-8000-00000000011f','e0046400-0000-4000-8000-00000000011e',current_date,current_date+365,'e0046400-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts(id,property_id,start_date,end_date,created_by) values ('e0046400-0000-4000-8000-000000000120','e0046400-0000-4000-8000-00000000011e',current_date,current_date+365,'e0046400-0000-4000-8000-000000000001');
insert into pcm.pmoc_schedules(id,contract_id,property_id,scheduled_date,maintenance_type,month_ref,year_ref) values ('e0046400-0000-4000-8000-000000000121','e0046400-0000-4000-8000-000000000120','e0046400-0000-4000-8000-00000000011e',current_date,'mensal',1,2027);

create function pg_temp.como(p_id uuid, p_papel text, p_extra jsonb default '{}') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', (jsonb_build_object('sub',p_id,'role','authenticated','user_role',p_papel,
    'user_modulos', jsonb_build_object('pcm','escrita','financeiro','leitura')) || p_extra)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sair() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims','',true); end $$;
create function pg_temp.ve(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute 'select count(*) from (' || p_sql || ') x' into n; return n; end $$;

-- Contraprova: gate desligado
select pg_temp.como('e0046400-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.relatorios_cliente_publicados where id in ('e0046400-0000-4000-8000-000000000104','e0046400-0000-4000-8000-000000000112')$$), 2, 'gate desligado: relatorios_cliente_publicados do A e do B visíveis');
select is(pg_temp.ve($$select 1 from pcm.portal_notificacoes where id in ('e0046400-0000-4000-8000-000000000105','e0046400-0000-4000-8000-000000000113')$$), 2, 'gate desligado: portal_notificacoes do A e do B visíveis');
select is(pg_temp.ve($$select 1 from pcm.orcamento_decisoes where id in ('e0046400-0000-4000-8000-000000000103','e0046400-0000-4000-8000-000000000111')$$), 2, 'gate desligado: orcamento_decisoes do A e do B visíveis');
select is(pg_temp.ve($$select 1 from pcm.portal_satisfacao where id in ('e0046400-0000-4000-8000-000000000106','e0046400-0000-4000-8000-000000000114')$$), 2, 'gate desligado: portal_satisfacao do A e do B visíveis');
select lives_ok($$select * from financeiro.fn_custo_os_por_cliente_mes('e0046400-0000-4000-8000-00000000000b', current_date)$$, 'gate desligado: custo por OS do B como antes');
select is((select count(*)::int from financeiro.fn_rentabilidade_cliente_mes(1) where cliente_id in ('e0046400-0000-4000-8000-00000000000a','e0046400-0000-4000-8000-00000000000b')), 2, 'gate desligado: rentabilidade traz A e B');
select pg_temp.sair();
update config.sso_escopo_cliente_config set habilitado = true where id;

-- Gestor com escopo só no A
select pg_temp.como('e0046400-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.relatorios_cliente_publicados where id='e0046400-0000-4000-8000-000000000104'$$), 1, 'relatorios_cliente_publicados positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.relatorios_cliente_publicados where id='e0046400-0000-4000-8000-000000000112'$$), 0, 'relatorios_cliente_publicados negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.portal_notificacoes where id='e0046400-0000-4000-8000-000000000105'$$), 1, 'portal_notificacoes positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.portal_notificacoes where id='e0046400-0000-4000-8000-000000000113'$$), 0, 'portal_notificacoes negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.orcamento_decisoes where id='e0046400-0000-4000-8000-000000000103'$$), 1, 'orcamento_decisoes positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.orcamento_decisoes where id='e0046400-0000-4000-8000-000000000111'$$), 0, 'orcamento_decisoes negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.portal_satisfacao where id='e0046400-0000-4000-8000-000000000106'$$), 1, 'portal_satisfacao positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.portal_satisfacao where id='e0046400-0000-4000-8000-000000000114'$$), 0, 'portal_satisfacao negativo: B invisível');
select throws_ok($$insert into pcm.relatorios_cliente_publicados(cliente_id,titulo,periodo_inicio,periodo_fim,conteudo,created_by) values ('e0046400-0000-4000-8000-00000000000b','[TESTE] novo B',current_date,current_date,'{}','e0046400-0000-4000-8000-000000000002')$$, '42501', null, 'relatorios_cliente_publicados negativo: não publica relatório no B');
select lives_ok($$insert into pcm.relatorios_cliente_publicados(cliente_id,titulo,periodo_inicio,periodo_fim,conteudo,created_by) values ('e0046400-0000-4000-8000-00000000000a','[TESTE] novo A',current_date,current_date,'{}','e0046400-0000-4000-8000-000000000002')$$, 'relatorios_cliente_publicados positivo: publica no A');
select lives_ok($$select * from financeiro.fn_custo_os_por_cliente_mes('e0046400-0000-4000-8000-00000000000a', current_date)$$, 'fn_custo_os_por_cliente_mes positivo: A');
select throws_ok($$select * from financeiro.fn_custo_os_por_cliente_mes('e0046400-0000-4000-8000-00000000000b', current_date)$$, '42501', 'sem_acesso', 'fn_custo_os_por_cliente_mes negativo: B fora do escopo');
select is((select count(*)::int from financeiro.fn_custo_os_por_cliente_mes(null, current_date)), 0, 'fn_custo_os_por_cliente_mes: Cliente nulo segue sem linha (consulta)');
select is((select count(*)::int from financeiro.fn_rentabilidade_cliente_mes(1) where cliente_id='e0046400-0000-4000-8000-00000000000a'), 1, 'fn_rentabilidade_cliente_mes positivo: A no agregado');
select is((select count(*)::int from financeiro.fn_rentabilidade_cliente_mes(1) where cliente_id='e0046400-0000-4000-8000-00000000000b'), 0, 'fn_rentabilidade_cliente_mes negativo: B fora do agregado');
select throws_matching($$insert into pcm.locais(area_id,parent_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000010b','e0046400-0000-4000-8000-00000000011d','[TESTE] filho em outra área','e0046400-0000-4000-8000-000000000002')$$, 'row-level security|mesma Área', '(d) locais negativo: pai de outra área recusado (trigger ou policy)');
select throws_ok($$insert into pcm.locais(area_id,tipo_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000010b','e0046400-0000-4000-8000-00000000011a','[TESTE] tipo do B','e0046400-0000-4000-8000-000000000002')$$, '42501', null, '(e) locais negativo: tipo de local do B numa área do A');
select lives_ok($$insert into pcm.locais(area_id,parent_id,tipo_id,nome,created_by) values ('e0046400-0000-4000-8000-00000000010b','e0046400-0000-4000-8000-00000000010d','e0046400-0000-4000-8000-00000000010c','[TESTE] ok','e0046400-0000-4000-8000-000000000002')$$, '(d)(e) positivo: pai da mesma área e tipo do mesmo Cliente');
select lives_ok($$insert into pcm.locais(id,area_id,parent_id,nome,created_by) values ('e0046400-0000-4000-8000-000000000122','e0046400-0000-4000-8000-00000000010b',null,'[TESTE] pai novo','e0046400-0000-4000-8000-000000000002'), ('e0046400-0000-4000-8000-000000000123','e0046400-0000-4000-8000-00000000010b','e0046400-0000-4000-8000-000000000122','[TESTE] filho no mesmo insert','e0046400-0000-4000-8000-000000000002')$$, '(d) positivo: pai e filho no mesmo INSERT (helper volátil)');
select throws_ok($$insert into pcm.pmoc_records(contract_id,property_id,schedule_id,executed_date,created_by) values ('e0046400-0000-4000-8000-00000000011f','e0046400-0000-4000-8000-00000000011e','e0046400-0000-4000-8000-000000000121',current_date,'e0046400-0000-4000-8000-000000000002')$$, '42501', null, '(c) pmoc_records negativo: agenda de outro contrato recusada');
select lives_ok($$insert into pcm.pmoc_records(contract_id,property_id,schedule_id,executed_date,created_by) values ('e0046400-0000-4000-8000-000000000120','e0046400-0000-4000-8000-00000000011e','e0046400-0000-4000-8000-000000000121',current_date,'e0046400-0000-4000-8000-000000000002')$$, '(c) pmoc_records positivo: agenda do mesmo contrato');
select pg_temp.sair();

-- Síndico A: satisfação só da própria OS
select pg_temp.como('e0046400-0000-4000-8000-000000000003','cliente-sindico', '{"cliente_id":"e0046400-0000-4000-8000-00000000000a","user_modulos":{}}');
select throws_matching($$insert into pcm.portal_satisfacao(ordem_servico_id,cliente_id,created_by,csat) values ('e0046400-0000-4000-8000-00000000010e','e0046400-0000-4000-8000-00000000000a','e0046400-0000-4000-8000-000000000003',4)$$, 'row-level security', 'portal_satisfacao negativo: cliente_id=A com OS do B recusado');
select is(pg_temp.ve($$select 1 from pcm.portal_notificacoes where id in ('e0046400-0000-4000-8000-000000000105','e0046400-0000-4000-8000-000000000113')$$), 1, 'síndico: só a notificação do próprio Cliente');
select pg_temp.sair();

-- Tabelas/RPCs só de superadmin (custos, E01-S184): prova com papeis_globais sem superadmin
update config.sso_escopo_cliente_config set papeis_globais = '{}' where id;
select pg_temp.como('e0046400-0000-4000-8000-000000000001','superadmin');
select is(pg_temp.ve($$select 1 from pcm.orcamentos_servico where id='e0046400-0000-4000-8000-000000000102'$$), 1, 'orcamentos_servico positivo: A (concessão cliente.acessar)');
select is(pg_temp.ve($$select 1 from pcm.orcamentos_servico where id='e0046400-0000-4000-8000-000000000110'$$), 0, 'orcamentos_servico negativo: B fora do escopo');
select throws_ok($$insert into pcm.orcamentos_servico(requisicao_id,cliente_id,numero,titulo,valor_total_centavos) values ('e0046400-0000-4000-8000-00000000010f','e0046400-0000-4000-8000-00000000000a','S46F4-X','[TESTE] forjado',1)$$, '42501', null, 'orcamentos_servico negativo: cliente_id=A com requisição do B recusado');
select is((select count(*)::int from pcm.sso_auditoria_anexos_publicados(null,50) where id in ('e0046400-0000-4000-8000-000000000108','e0046400-0000-4000-8000-000000000116')), 1, 'sso_auditoria_anexos_publicados: só a publicação do A');
select pg_temp.sair();
update config.sso_escopo_cliente_config set papeis_globais = array['superadmin'] where id;
select pg_temp.como('e0046400-0000-4000-8000-000000000001','superadmin');
select is((select count(*)::int from pcm.sso_auditoria_anexos_publicados(null,50) where id in ('e0046400-0000-4000-8000-000000000108','e0046400-0000-4000-8000-000000000116')), 2, 'superadmin global (padrão): auditoria traz A e B');
select pg_temp.sair();

select * from finish();
rollback;
