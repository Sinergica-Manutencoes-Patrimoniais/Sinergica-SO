-- E00-S46_escopo_cliente_estrutura.test.sql — pgTAP da F3 (ADR-1713, migration 1938).
-- Ativos e estrutura: positivo no Cliente A, negativo no B em cada uma das 20 tabelas; escrita no B
-- negada; coerência de Cliente com o pai (padrão MÉDIO-1); contraprova com o gate desligado; superadmin.
begin;
select plan(84);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046300-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f3-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046300-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f3-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('e0046300-0000-4000-8000-000000000001','superadmin','Admin S46 F3',true), ('e0046300-0000-4000-8000-000000000002','supervisor','Gestor S46 F3',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0046300-0000-4000-8000-000000000002','pcm','escrita');
insert into pcm.clientes(id,nome,ativo,auvo_id,created_by) values ('e0046300-0000-4000-8000-00000000000a','[TESTE] Cliente A S46 F3',true,994630001,'e0046300-0000-4000-8000-000000000001'), ('e0046300-0000-4000-8000-00000000000b','[TESTE] Cliente B S46 F3',true,994630002,'e0046300-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) select 'e0046300-0000-4000-8000-000000000002', a, 'e0046300-0000-4000-8000-00000000000a' from unnest(array['cadastro.ler','cadastro.gerir']) a;

insert into pcm.areas(id,cliente_id,nome,created_by) values ('e0046300-0000-4000-8000-000000000100','e0046300-0000-4000-8000-00000000000a','[TESTE] Área A','e0046300-0000-4000-8000-000000000001');
insert into pcm.local_tipos(id,cliente_id,nome) values ('e0046300-0000-4000-8000-000000000101','e0046300-0000-4000-8000-00000000000a','[TESTE] Tipo A');
insert into pcm.locais(id,area_id,nome,created_by) values ('e0046300-0000-4000-8000-000000000102','e0046300-0000-4000-8000-000000000100','[TESTE] Local A','e0046300-0000-4000-8000-000000000001');
insert into pcm.sistemas(id,cliente_id,area_id,local_id,nome) values ('e0046300-0000-4000-8000-000000000103','e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000100','e0046300-0000-4000-8000-000000000102','[TESTE] Sistema A');
insert into pcm.equipamentos(id,client_id,area_id,local_id,nome) values ('e0046300-0000-4000-8000-000000000104','e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000100','e0046300-0000-4000-8000-000000000102','[TESTE] Equip A');
insert into pcm.sistema_itens(sistema_id,item_id) values ('e0046300-0000-4000-8000-000000000103','e0046300-0000-4000-8000-000000000104');
insert into pcm.equipamentos_cache(auvo_equipment_id,auvo_customer_id,nome) values (99463001,994630001,'[TESTE] Cache A');
insert into pcm.ferramentas(id,nome) values ('e0046300-0000-4000-8000-000000000105','[TESTE] Ferramenta A');
insert into pcm.ferramenta_alocacoes_cliente(id,ferramenta_id,cliente_id) values ('e0046300-0000-4000-8000-000000000106','e0046300-0000-4000-8000-000000000105','e0046300-0000-4000-8000-00000000000a');
insert into pcm.inspecoes(id,client_id,titulo,created_by) values ('e0046300-0000-4000-8000-000000000107','e0046300-0000-4000-8000-00000000000a','[TESTE] Inspeção A','e0046300-0000-4000-8000-000000000001');
insert into pcm.inspecao_itens(id,inspecao_id,client_id,sistema,descricao,created_by) values ('e0046300-0000-4000-8000-000000000108','e0046300-0000-4000-8000-000000000107','e0046300-0000-4000-8000-00000000000a','eletrico','[TESTE] Item A','e0046300-0000-4000-8000-000000000001');
insert into pcm.laudos_spda(id,client_id,numero,created_by) values ('e0046300-0000-4000-8000-000000000109','e0046300-0000-4000-8000-00000000000a','S46F3-A','e0046300-0000-4000-8000-000000000001');
insert into pcm.laudo_spda_pontos(id,laudo_id,numero_ponto,localizacao,created_by) values ('e0046300-0000-4000-8000-00000000010a','e0046300-0000-4000-8000-000000000109',1,'[TESTE] Ponto A','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_properties(id,client_id,name,created_by) values ('e0046300-0000-4000-8000-00000000010b','e0046300-0000-4000-8000-00000000000a','[TESTE] Imóvel A','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts(id,property_id,start_date,end_date,created_by) values ('e0046300-0000-4000-8000-00000000010c','e0046300-0000-4000-8000-00000000010b',current_date,current_date+365,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_equipment(id,property_id,tag,created_by) values ('e0046300-0000-4000-8000-00000000010d','e0046300-0000-4000-8000-00000000010b','S46F3-A','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_schedules(id,contract_id,property_id,scheduled_date,maintenance_type,month_ref,year_ref) values ('e0046300-0000-4000-8000-00000000010e','e0046300-0000-4000-8000-00000000010c','e0046300-0000-4000-8000-00000000010b',current_date,'mensal',1,2027);
insert into pcm.pmoc_records(id,contract_id,property_id,executed_date,created_by) values ('e0046300-0000-4000-8000-00000000010f','e0046300-0000-4000-8000-00000000010c','e0046300-0000-4000-8000-00000000010b',current_date,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_microbio_analysis(id,contract_id,property_id,analysis_date,created_by) values ('e0046300-0000-4000-8000-000000000110','e0046300-0000-4000-8000-00000000010c','e0046300-0000-4000-8000-00000000010b',current_date,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_nonconformity_log(id,contract_id,description) values ('e0046300-0000-4000-8000-000000000111','e0046300-0000-4000-8000-00000000010c','[TESTE] NC A');
insert into pcm.areas(id,cliente_id,nome,created_by) values ('e0046300-0000-4000-8000-000000000112','e0046300-0000-4000-8000-00000000000b','[TESTE] Área B','e0046300-0000-4000-8000-000000000001');
insert into pcm.local_tipos(id,cliente_id,nome) values ('e0046300-0000-4000-8000-000000000113','e0046300-0000-4000-8000-00000000000b','[TESTE] Tipo B');
insert into pcm.locais(id,area_id,nome,created_by) values ('e0046300-0000-4000-8000-000000000114','e0046300-0000-4000-8000-000000000112','[TESTE] Local B','e0046300-0000-4000-8000-000000000001');
insert into pcm.sistemas(id,cliente_id,area_id,local_id,nome) values ('e0046300-0000-4000-8000-000000000115','e0046300-0000-4000-8000-00000000000b','e0046300-0000-4000-8000-000000000112','e0046300-0000-4000-8000-000000000114','[TESTE] Sistema B');
insert into pcm.equipamentos(id,client_id,area_id,local_id,nome) values ('e0046300-0000-4000-8000-000000000116','e0046300-0000-4000-8000-00000000000b','e0046300-0000-4000-8000-000000000112','e0046300-0000-4000-8000-000000000114','[TESTE] Equip B');
insert into pcm.sistema_itens(sistema_id,item_id) values ('e0046300-0000-4000-8000-000000000115','e0046300-0000-4000-8000-000000000116');
insert into pcm.equipamentos_cache(auvo_equipment_id,auvo_customer_id,nome) values (99463002,994630002,'[TESTE] Cache B');
insert into pcm.ferramentas(id,nome) values ('e0046300-0000-4000-8000-000000000117','[TESTE] Ferramenta B');
insert into pcm.ferramenta_alocacoes_cliente(id,ferramenta_id,cliente_id) values ('e0046300-0000-4000-8000-000000000118','e0046300-0000-4000-8000-000000000117','e0046300-0000-4000-8000-00000000000b');
insert into pcm.inspecoes(id,client_id,titulo,created_by) values ('e0046300-0000-4000-8000-000000000119','e0046300-0000-4000-8000-00000000000b','[TESTE] Inspeção B','e0046300-0000-4000-8000-000000000001');
insert into pcm.inspecao_itens(id,inspecao_id,client_id,sistema,descricao,created_by) values ('e0046300-0000-4000-8000-00000000011a','e0046300-0000-4000-8000-000000000119','e0046300-0000-4000-8000-00000000000b','eletrico','[TESTE] Item B','e0046300-0000-4000-8000-000000000001');
insert into pcm.laudos_spda(id,client_id,numero,created_by) values ('e0046300-0000-4000-8000-00000000011b','e0046300-0000-4000-8000-00000000000b','S46F3-B','e0046300-0000-4000-8000-000000000001');
insert into pcm.laudo_spda_pontos(id,laudo_id,numero_ponto,localizacao,created_by) values ('e0046300-0000-4000-8000-00000000011c','e0046300-0000-4000-8000-00000000011b',1,'[TESTE] Ponto B','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_properties(id,client_id,name,created_by) values ('e0046300-0000-4000-8000-00000000011d','e0046300-0000-4000-8000-00000000000b','[TESTE] Imóvel B','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts(id,property_id,start_date,end_date,created_by) values ('e0046300-0000-4000-8000-00000000011e','e0046300-0000-4000-8000-00000000011d',current_date,current_date+365,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_equipment(id,property_id,tag,created_by) values ('e0046300-0000-4000-8000-00000000011f','e0046300-0000-4000-8000-00000000011d','S46F3-B','e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_schedules(id,contract_id,property_id,scheduled_date,maintenance_type,month_ref,year_ref) values ('e0046300-0000-4000-8000-000000000120','e0046300-0000-4000-8000-00000000011e','e0046300-0000-4000-8000-00000000011d',current_date,'mensal',1,2027);
insert into pcm.pmoc_records(id,contract_id,property_id,executed_date,created_by) values ('e0046300-0000-4000-8000-000000000121','e0046300-0000-4000-8000-00000000011e','e0046300-0000-4000-8000-00000000011d',current_date,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_microbio_analysis(id,contract_id,property_id,analysis_date,created_by) values ('e0046300-0000-4000-8000-000000000122','e0046300-0000-4000-8000-00000000011e','e0046300-0000-4000-8000-00000000011d',current_date,'e0046300-0000-4000-8000-000000000001');
insert into pcm.pmoc_nonconformity_log(id,contract_id,description) values ('e0046300-0000-4000-8000-000000000123','e0046300-0000-4000-8000-00000000011e','[TESTE] NC B');
-- Legado incoerente (BAIXO-2 da revisão do #209): criado com os triggers desligados.
alter table pcm.sistemas disable trigger user; alter table pcm.equipamentos disable trigger user;
insert into pcm.sistemas(id,cliente_id,area_id,nome) values ('e0046300-0000-4000-8000-000000000124','e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000112','[TESTE] Sistema incoerente');
insert into pcm.equipamentos(id,client_id,local_id,nome) values ('e0046300-0000-4000-8000-000000000125','e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000114','[TESTE] Equip incoerente');
alter table pcm.sistemas enable trigger user; alter table pcm.equipamentos enable trigger user;
-- pcm_equipment nasce pelo espelho de pmoc_equipment (trigger); garante uma linha por lado.
insert into pcm.pcm_equipment(property_id,tag) select 'e0046300-0000-4000-8000-00000000010b','S46F3-PE-A' where not exists (select 1 from pcm.pcm_equipment where property_id='e0046300-0000-4000-8000-00000000010b');
insert into pcm.pcm_equipment(property_id,tag) select 'e0046300-0000-4000-8000-00000000011d','S46F3-PE-B' where not exists (select 1 from pcm.pcm_equipment where property_id='e0046300-0000-4000-8000-00000000011d');

create function pg_temp.como(p_id uuid, p_papel text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub',p_id,'role','authenticated','user_role',p_papel,
    'user_modulos', jsonb_build_object('pcm','escrita'))::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sair() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims','',true); end $$;
create function pg_temp.ve(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute 'select count(*) from (' || p_sql || ') x' into n; return n; end $$;
create function pg_temp.linhas(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute p_sql; get diagnostics n = row_count; return n; end $$;

-- Contraprova: gate desligado → o Gestor vê A e B em todas as tabelas
select pg_temp.como('e0046300-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.areas where id='e0046300-0000-4000-8000-000000000100' or id='e0046300-0000-4000-8000-000000000112'$$) >= 2, true, 'gate desligado: areas do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.local_tipos where id='e0046300-0000-4000-8000-000000000101' or id='e0046300-0000-4000-8000-000000000113'$$) >= 2, true, 'gate desligado: local_tipos do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.locais where id='e0046300-0000-4000-8000-000000000102' or id='e0046300-0000-4000-8000-000000000114'$$) >= 2, true, 'gate desligado: locais do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.sistemas where id='e0046300-0000-4000-8000-000000000103' or id='e0046300-0000-4000-8000-000000000115'$$) >= 2, true, 'gate desligado: sistemas do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.equipamentos where id='e0046300-0000-4000-8000-000000000104' or id='e0046300-0000-4000-8000-000000000116'$$) >= 2, true, 'gate desligado: equipamentos do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.sistema_itens where sistema_id='e0046300-0000-4000-8000-000000000103' or sistema_id='e0046300-0000-4000-8000-000000000115'$$) >= 2, true, 'gate desligado: sistema_itens do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.equipamentos_cache where auvo_equipment_id=99463001 or auvo_equipment_id=99463002$$) >= 2, true, 'gate desligado: equipamentos_cache do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.ferramenta_alocacoes_cliente where id='e0046300-0000-4000-8000-000000000106' or id='e0046300-0000-4000-8000-000000000118'$$) >= 2, true, 'gate desligado: ferramenta_alocacoes_cliente do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.inspecoes where id='e0046300-0000-4000-8000-000000000107' or id='e0046300-0000-4000-8000-000000000119'$$) >= 2, true, 'gate desligado: inspecoes do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.inspecao_itens where id='e0046300-0000-4000-8000-000000000108' or id='e0046300-0000-4000-8000-00000000011a'$$) >= 2, true, 'gate desligado: inspecao_itens do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.laudos_spda where id='e0046300-0000-4000-8000-000000000109' or id='e0046300-0000-4000-8000-00000000011b'$$) >= 2, true, 'gate desligado: laudos_spda do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.laudo_spda_pontos where id='e0046300-0000-4000-8000-00000000010a' or id='e0046300-0000-4000-8000-00000000011c'$$) >= 2, true, 'gate desligado: laudo_spda_pontos do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_properties where id='e0046300-0000-4000-8000-00000000010b' or id='e0046300-0000-4000-8000-00000000011d'$$) >= 2, true, 'gate desligado: pmoc_properties do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_contracts where id='e0046300-0000-4000-8000-00000000010c' or id='e0046300-0000-4000-8000-00000000011e'$$) >= 2, true, 'gate desligado: pmoc_contracts do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_equipment where id='e0046300-0000-4000-8000-00000000010d' or id='e0046300-0000-4000-8000-00000000011f'$$) >= 2, true, 'gate desligado: pmoc_equipment do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pcm_equipment where property_id='e0046300-0000-4000-8000-00000000010b' or property_id='e0046300-0000-4000-8000-00000000011d'$$) >= 2, true, 'gate desligado: pcm_equipment do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_schedules where id='e0046300-0000-4000-8000-00000000010e' or id='e0046300-0000-4000-8000-000000000120'$$) >= 2, true, 'gate desligado: pmoc_schedules do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_records where id='e0046300-0000-4000-8000-00000000010f' or id='e0046300-0000-4000-8000-000000000121'$$) >= 2, true, 'gate desligado: pmoc_records do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_microbio_analysis where id='e0046300-0000-4000-8000-000000000110' or id='e0046300-0000-4000-8000-000000000122'$$) >= 2, true, 'gate desligado: pmoc_microbio_analysis do A e do B visíveis (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.pmoc_nonconformity_log where id='e0046300-0000-4000-8000-000000000111' or id='e0046300-0000-4000-8000-000000000123'$$) >= 2, true, 'gate desligado: pmoc_nonconformity_log do A e do B visíveis (nada muda)');
select pg_temp.sair();
update config.sso_escopo_cliente_config set habilitado = true where id;

-- Gestor com concessão só no A
select pg_temp.como('e0046300-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.areas where id='e0046300-0000-4000-8000-000000000100'$$) >= 1, true, 'areas positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.areas where id='e0046300-0000-4000-8000-000000000112'$$), 0, 'areas negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.local_tipos where id='e0046300-0000-4000-8000-000000000101'$$) >= 1, true, 'local_tipos positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.local_tipos where id='e0046300-0000-4000-8000-000000000113'$$), 0, 'local_tipos negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.locais where id='e0046300-0000-4000-8000-000000000102'$$) >= 1, true, 'locais positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.locais where id='e0046300-0000-4000-8000-000000000114'$$), 0, 'locais negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.sistemas where id='e0046300-0000-4000-8000-000000000103'$$) >= 1, true, 'sistemas positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.sistemas where id='e0046300-0000-4000-8000-000000000115'$$), 0, 'sistemas negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.equipamentos where id='e0046300-0000-4000-8000-000000000104'$$) >= 1, true, 'equipamentos positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.equipamentos where id='e0046300-0000-4000-8000-000000000116'$$), 0, 'equipamentos negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.sistema_itens where sistema_id='e0046300-0000-4000-8000-000000000103'$$) >= 1, true, 'sistema_itens positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.sistema_itens where sistema_id='e0046300-0000-4000-8000-000000000115'$$), 0, 'sistema_itens negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.equipamentos_cache where auvo_equipment_id=99463001$$) >= 1, true, 'equipamentos_cache positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.equipamentos_cache where auvo_equipment_id=99463002$$), 0, 'equipamentos_cache negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.ferramenta_alocacoes_cliente where id='e0046300-0000-4000-8000-000000000106'$$) >= 1, true, 'ferramenta_alocacoes_cliente positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.ferramenta_alocacoes_cliente where id='e0046300-0000-4000-8000-000000000118'$$), 0, 'ferramenta_alocacoes_cliente negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.inspecoes where id='e0046300-0000-4000-8000-000000000107'$$) >= 1, true, 'inspecoes positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.inspecoes where id='e0046300-0000-4000-8000-000000000119'$$), 0, 'inspecoes negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.inspecao_itens where id='e0046300-0000-4000-8000-000000000108'$$) >= 1, true, 'inspecao_itens positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.inspecao_itens where id='e0046300-0000-4000-8000-00000000011a'$$), 0, 'inspecao_itens negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.laudos_spda where id='e0046300-0000-4000-8000-000000000109'$$) >= 1, true, 'laudos_spda positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.laudos_spda where id='e0046300-0000-4000-8000-00000000011b'$$), 0, 'laudos_spda negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.laudo_spda_pontos where id='e0046300-0000-4000-8000-00000000010a'$$) >= 1, true, 'laudo_spda_pontos positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.laudo_spda_pontos where id='e0046300-0000-4000-8000-00000000011c'$$), 0, 'laudo_spda_pontos negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_properties where id='e0046300-0000-4000-8000-00000000010b'$$) >= 1, true, 'pmoc_properties positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_properties where id='e0046300-0000-4000-8000-00000000011d'$$), 0, 'pmoc_properties negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_contracts where id='e0046300-0000-4000-8000-00000000010c'$$) >= 1, true, 'pmoc_contracts positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_contracts where id='e0046300-0000-4000-8000-00000000011e'$$), 0, 'pmoc_contracts negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_equipment where id='e0046300-0000-4000-8000-00000000010d'$$) >= 1, true, 'pmoc_equipment positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_equipment where id='e0046300-0000-4000-8000-00000000011f'$$), 0, 'pmoc_equipment negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pcm_equipment where property_id='e0046300-0000-4000-8000-00000000010b'$$) >= 1, true, 'pcm_equipment positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pcm_equipment where property_id='e0046300-0000-4000-8000-00000000011d'$$), 0, 'pcm_equipment negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_schedules where id='e0046300-0000-4000-8000-00000000010e'$$) >= 1, true, 'pmoc_schedules positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_schedules where id='e0046300-0000-4000-8000-000000000120'$$), 0, 'pmoc_schedules negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_records where id='e0046300-0000-4000-8000-00000000010f'$$) >= 1, true, 'pmoc_records positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_records where id='e0046300-0000-4000-8000-000000000121'$$), 0, 'pmoc_records negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_microbio_analysis where id='e0046300-0000-4000-8000-000000000110'$$) >= 1, true, 'pmoc_microbio_analysis positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_microbio_analysis where id='e0046300-0000-4000-8000-000000000122'$$), 0, 'pmoc_microbio_analysis negativo: B invisível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_nonconformity_log where id='e0046300-0000-4000-8000-000000000111'$$) >= 1, true, 'pmoc_nonconformity_log positivo: A visível');
select is(pg_temp.ve($$select 1 from pcm.pmoc_nonconformity_log where id='e0046300-0000-4000-8000-000000000123'$$), 0, 'pmoc_nonconformity_log negativo: B invisível');
select throws_ok($$insert into pcm.areas(cliente_id,nome,created_by) values ('e0046300-0000-4000-8000-00000000000b','[TESTE] área nova B','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'areas negativo: não cria área no B');
select lives_ok($$insert into pcm.areas(cliente_id,nome,created_by) values ('e0046300-0000-4000-8000-00000000000a','[TESTE] área nova A','e0046300-0000-4000-8000-000000000002')$$, 'areas positivo: cria área no A');
select is(pg_temp.linhas($$update pcm.areas set nome='[TESTE] x' where id='e0046300-0000-4000-8000-000000000112'$$), 0, 'areas negativo: UPDATE no B não alcança linha');
select throws_ok($$insert into pcm.locais(area_id,nome,created_by) values ('e0046300-0000-4000-8000-000000000112','[TESTE] local novo B','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'locais negativo: não cria local em área do B');
select throws_ok($$insert into pcm.inspecoes(client_id,titulo,created_by) values ('e0046300-0000-4000-8000-00000000000b','[TESTE] inspeção nova B','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'inspecoes negativo: não cria inspeção no B');
select throws_ok($$insert into pcm.inspecao_itens(inspecao_id,client_id,sistema,descricao,created_by) values ('e0046300-0000-4000-8000-000000000119','e0046300-0000-4000-8000-00000000000a','eletrico','[TESTE] forjado','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'inspecao_itens negativo: client_id=A não grava item na inspeção do B');
select lives_ok($$insert into pcm.inspecao_itens(inspecao_id,client_id,sistema,descricao,created_by) values ('e0046300-0000-4000-8000-000000000107','e0046300-0000-4000-8000-00000000000a','eletrico','[TESTE] ok','e0046300-0000-4000-8000-000000000002')$$, 'inspecao_itens positivo: grava item na inspeção do A');
select throws_ok($$insert into pcm.laudos_spda(client_id,numero,created_by) values ('e0046300-0000-4000-8000-00000000000b','S46F3-NB','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'laudos_spda negativo: não cria laudo no B');
select throws_ok($$insert into pcm.laudo_spda_pontos(laudo_id,numero_ponto,localizacao,created_by) values ('e0046300-0000-4000-8000-00000000011b',9,'[TESTE] forjado','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'laudo_spda_pontos negativo: não grava ponto no laudo do B');
select throws_ok($$insert into pcm.pmoc_properties(client_id,name,created_by) values ('e0046300-0000-4000-8000-00000000000b','[TESTE] imóvel novo B','e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'pmoc_properties negativo: não cria imóvel no B');
select throws_ok($$insert into pcm.pmoc_contracts(property_id,start_date,end_date,created_by) values ('e0046300-0000-4000-8000-00000000011d',current_date,current_date+30,'e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'pmoc_contracts negativo: não cria contrato em imóvel do B');
select throws_ok($$insert into pcm.pmoc_records(contract_id,property_id,executed_date,created_by) values ('e0046300-0000-4000-8000-00000000011e','e0046300-0000-4000-8000-00000000011d',current_date,'e0046300-0000-4000-8000-000000000002')$$, '42501', null, 'pmoc_records negativo: não registra no contrato do B');
select throws_ok($$insert into pcm.ferramenta_alocacoes_cliente(ferramenta_id,cliente_id) values ('e0046300-0000-4000-8000-000000000105','e0046300-0000-4000-8000-00000000000b')$$, '42501', null, 'ferramenta_alocacoes_cliente negativo: não aloca no B');
select throws_matching($$insert into pcm.sistemas(cliente_id,area_id,nome) values ('e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000112','[TESTE] sistema A com área B')$$, 'row-level security|não pertence|outro_cliente|divergente|incompativel', 'sistemas negativo: cliente_id=A com área do B é recusado');
select throws_matching($$insert into pcm.equipamentos(client_id,local_id,nome) values ('e0046300-0000-4000-8000-00000000000a','e0046300-0000-4000-8000-000000000114','[TESTE] equip A com local B')$$, 'row-level security|não pertence|outro_cliente|divergente|incompativel', 'equipamentos negativo: client_id=A com local do B é recusado');
select throws_matching($$update pcm.equipamentos set client_id='e0046300-0000-4000-8000-00000000000b' where id='e0046300-0000-4000-8000-000000000104'$$, 'row-level security|não pertence|outro_cliente|divergente|incompativel', 'equipamentos negativo: não move equipamento do A para o B');
select throws_matching($$insert into pcm.sistema_itens(sistema_id,item_id) values ('e0046300-0000-4000-8000-000000000115','e0046300-0000-4000-8000-000000000104')$$, 'row-level security|incompativel', 'sistema_itens negativo: não vincula item do A ao sistema do B (RLS ou trigger de integridade)');
select lives_ok($$update pcm.sistemas set nome='[TESTE] Sistema A renomeado' where id='e0046300-0000-4000-8000-000000000103'$$, 'sistemas positivo: renomear sistema coerente do A');
select throws_ok($$update pcm.sistemas set nome='[TESTE] renomeado' where id='e0046300-0000-4000-8000-000000000124'$$, '42501', null, 'BAIXO-2: UPDATE só de nome em sistema legado incoerente (A com área do B) é recusado pela policy, não pelo trigger');
select throws_ok($$update pcm.equipamentos set nome='[TESTE] renomeado' where id='e0046300-0000-4000-8000-000000000125'$$, '42501', null, 'BAIXO-2: UPDATE só de nome em equipamento legado incoerente (A com local do B) é recusado pela policy');
select pg_temp.sair();

-- Superadmin (escopo global) e concessão dada/revogada no mesmo JWT
select pg_temp.como('e0046300-0000-4000-8000-000000000001','superadmin');
select is(pg_temp.ve($$select 1 from pcm.pmoc_nonconformity_log where id='e0046300-0000-4000-8000-000000000111' or id='e0046300-0000-4000-8000-000000000123'$$), 2, 'superadmin: vê A e B');
select is(pg_temp.ve($$select 1 from pcm.sistema_itens where sistema_id='e0046300-0000-4000-8000-000000000103' or sistema_id='e0046300-0000-4000-8000-000000000115'$$), 2, 'superadmin: vínculos de sistema do A e do B');
select pg_temp.sair();
insert into config.sso_concessoes(id,usuario_id,acao,cliente_id) values ('e0046300-0000-4000-8000-0000000000c2','e0046300-0000-4000-8000-000000000002','cliente.acessar','e0046300-0000-4000-8000-00000000000b');
select pg_temp.como('e0046300-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.laudo_spda_pontos where id='e0046300-0000-4000-8000-00000000011c'$$), 1, 'cliente.acessar no B: ponto do laudo do B aparece');
select pg_temp.sair();
update config.sso_concessoes set ativa=false where id='e0046300-0000-4000-8000-0000000000c2';
select pg_temp.como('e0046300-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.laudo_spda_pontos where id='e0046300-0000-4000-8000-00000000011c'$$), 0, 'concessão revogada: some na hora');
select pg_temp.sair();

select * from finish();
rollback;
