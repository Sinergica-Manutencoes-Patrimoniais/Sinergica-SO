begin;
create extension if not exists pgtap with schema extensions;
set local search_path=extensions,public;
set local app.auvo_sync_write='true';
select no_plan();

insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data)
values ('17907000-0000-4000-8000-000000000001','authenticated','authenticated','p07@test.local','{}','{}');
insert into config.usuarios(user_id,papel,nome,ativo)
values ('17907000-0000-4000-8000-000000000001','supervisor','PCM P07',true);
insert into pcm.clientes(id,nome,created_by) values
  ('17907000-0000-4000-8000-000000000002','P07 Cliente A','17907000-0000-4000-8000-000000000001'),
  ('17907000-0000-4000-8000-000000000003','P07 Cliente B','17907000-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
  ('17907000-0000-4000-8000-000000000001','material.gerir','17907000-0000-4000-8000-000000000002');
insert into pcm.ordens_servico(id,client_id,numero,titulo,categoria,created_by) values
  ('17907000-0000-4000-8000-000000000011','17907000-0000-4000-8000-000000000002','P07-A','OS A','corretiva','17907000-0000-4000-8000-000000000001'),
  ('17907000-0000-4000-8000-000000000012','17907000-0000-4000-8000-000000000003','P07-B','OS B','corretiva','17907000-0000-4000-8000-000000000001');
insert into pcm.listas_materiais(id,cliente_id,ordem_servico_id,responsavel,texto_original,criado_por,revisao,estado) values
  ('17907000-0000-4000-8000-000000000021','17907000-0000-4000-8000-000000000002','17907000-0000-4000-8000-000000000011','cliente',E'2 pincéis\n4 lixas\n1 rolo','17907000-0000-4000-8000-000000000001',3,'informada_disponivel'),
  ('17907000-0000-4000-8000-000000000022','17907000-0000-4000-8000-000000000002','17907000-0000-4000-8000-000000000011','sinergica','11 anéis','17907000-0000-4000-8000-000000000001',2,'levantada'),
  ('17907000-0000-4000-8000-000000000023','17907000-0000-4000-8000-000000000003','17907000-0000-4000-8000-000000000012','cliente','Item B','17907000-0000-4000-8000-000000000001',1,'levantada');
insert into pcm.sso_lista_materiais_versoes(lista_id,revisao,linhas,criado_por) values
  ('17907000-0000-4000-8000-000000000021',2,
    '[{"descricao":"pincéis","quantidade":"2","unidade":null,"trechosOriginais":["2 pincéis"]},
      {"descricao":"lixas","quantidade":"4","unidade":null,"trechosOriginais":["4 lixas"]},
      {"descricao":"rolo","quantidade":"1","unidade":null,"trechosOriginais":["1 rolo"]}]',
    '17907000-0000-4000-8000-000000000001'),
  ('17907000-0000-4000-8000-000000000022',2,
    '[{"descricao":"anéis","quantidade":"11","unidade":null,"trechosOriginais":["11 anéis"]}]',
    '17907000-0000-4000-8000-000000000001');
insert into pcm.sso_lista_materiais_eventos(lista_id,revisao,tipo,dados,ator_id)
values ('17907000-0000-4000-8000-000000000021',3,'disponibilidade','{"situacao":"informada_disponivel"}','17907000-0000-4000-8000-000000000001');

update config.sso_escopo_cliente_config set habilitado=true;
set local request.jwt.claims='{"sub":"17907000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',3,'adotar','{}')$$,
  '55000','materiais_por_item_bloqueados','gate começa fechado');
reset role;
update pcm.sso_materiais_por_item_gate set habilitado=true;
set local role authenticated;
select throws_ok($$select pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000023')$$,
  '42501','lista_nao_encontrada_ou_sem_acesso','Cliente B fora do escopo');
select throws_ok($$select * from pcm.sso_itens_materiais$$,'42501',null,'API sem grant direto');
select is(pcm.sso_operar_itens_materiais('17907000-0000-4000-8000-000000000031','17907000-0000-4000-8000-000000000021',3,'adotar','{}')->>'state',
  'levantada','adota sem atribuir declaração legada aos itens');
select is(pcm.sso_operar_itens_materiais('17907000-0000-4000-8000-000000000031','17907000-0000-4000-8000-000000000021',3,'adotar','{}')->>'revision',
  '4','retry volta ao recibo anterior');
select throws_ok($$select pcm.sso_informar_material_mediado(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',4,'disponibilidade','{"situacao":"informada_disponivel"}')$$,
  '55000','lista_exige_operacao_por_item','escritor legado não altera a projeção');
reset role;
select is((select dados from pcm.sso_lista_materiais_eventos where lista_id='17907000-0000-4000-8000-000000000021' and revisao=3),
  '{"situacao":"informada_disponivel"}'::jsonb,'evento anterior intacto');
select * from finish();
rollback;
