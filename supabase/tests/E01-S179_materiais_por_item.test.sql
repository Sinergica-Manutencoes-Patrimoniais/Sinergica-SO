begin;
create extension if not exists pgtap with schema extensions;
set local search_path=extensions,public;
set local app.auvo_sync_write='true';
select no_plan();

insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data)
values ('17907000-0000-4000-8000-000000000001','authenticated','authenticated','p07@test.local','{}','{}');
insert into config.usuarios(user_id,papel,nome,ativo)
values ('17907000-0000-4000-8000-000000000001','supervisor','PCM P07',true);
insert into config.usuario_modulos(user_id,modulo,nivel)
values ('17907000-0000-4000-8000-000000000001','pcm','escrita');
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

set local role authenticated;
select is(
  (select count(*)::integer from jsonb_array_elements(
    pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens') e where e->>'informacao' is null),
  3,'cada item novo permanece sem informação');
select is(pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',4,'disponibilidade',
  (select jsonb_build_object('situacao','informada_disponivel','itens',jsonb_agg(e->'itemId'))
   from jsonb_array_elements(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens') e)
  )->>'state','informada_disponivel','disponibilidade informada para três itens');
select is(pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',5,'excecao',
  (select jsonb_build_object('motivo','faltante','descricao','Pincéis e lixas em falta','itens',jsonb_agg(e->'itemId'))
   from jsonb_array_elements(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens') e
   where e->>'descricao' in ('pincéis','lixas'))
  )->>'state','parcial','MAT-01: falta em dois itens deriva Parcial');
select is((pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->2)->>'estado',
  'informada_disponivel','MAT-01: rolo preservado');
select is((pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->0)->>'informacao',
  'informada_disponivel','falta mantém declaração anterior na mesma linha');
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',5,'editar','{"linhas":[]}')$$,
  '40001','revisao_obsoleta','edição concorrente é recusada');
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',6,'aquisicao',
  jsonb_build_object('itens',jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->0->'itemId')))$$,
  '23514','aquisicao_exige_responsavel_sinergica','lista do Cliente não aceita aquisição');
select is(pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000021',6,'editar',
  (select jsonb_build_object('linhas',jsonb_agg(
    e.item - 'estado' - 'informacao' - 'campo' - 'aquisicao' - 'requerida' - 'adquirida' - 'saldo' order by e.posicao desc))
   from jsonb_array_elements(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens')
    with ordinality e(item,posicao))
  )->>'state','parcial','reordenar mantém os estados');
select is((pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->0)->>'descricao',
  'rolo','ordem nova é persistida');
select is((pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->2)->>'campo',
  'faltante','identidade e conferência acompanham a linha');

select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',2,'adotar','{}')$$,
  'adota lista Sinérgica');
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',3,'conferencia',
  jsonb_build_object('itens',jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')->'itens'->0->'itemId')))$$,
  '22023','itens_invalidos','recusa item de outra lista');
select is(pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',3,'aquisicao',
  jsonb_build_object('adquirida','10','itens',jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->'itens'->0->'itemId'))
  )->>'state','parcial','MAT-02: compra de 10/11 deixa item parcial');
select is((pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->'itens'->0)->>'saldo',
  '1','MAT-02: saldo numérico de uma unidade');
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',4,'aquisicao',
  jsonb_build_object('adquirida','12','itens',jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->'itens'->0->'itemId')))$$,
  '22023','quantidade_adquirida_invalida','quantidade maior que o pedido recusada');
select throws_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',4,'aquisicao',
  jsonb_build_object('adquirida','9','itens',jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->'itens'->0->'itemId')))$$,
  '23514','correcao_aquisicao_exige_motivo','reduzir quantidade requer motivo');
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',4,'aquisicao',
  jsonb_build_object('adquirida','9','observacao','Corrigido após contar','itens',
    jsonb_build_array(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->'itens'->0->'itemId')))$$,
  'correção com motivo aceita');
reset role;
select is((select status from pcm.ordens_servico where id='17907000-0000-4000-8000-000000000011'),
  'solicitacao','exceção não altera status da OS');
select is((select count(*)::integer from financeiro.sso_material_declaracoes where lista_id='17907000-0000-4000-8000-000000000022'),
  0,'aquisição não cria declaração financeira');

insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data)
values ('17907000-0000-4000-8000-000000000004','authenticated','authenticated','p07-sindico@test.local','{}','{}');
insert into config.usuarios(user_id,papel,nome,ativo)
values ('17907000-0000-4000-8000-000000000004','cliente-sindico','Síndico P07',true);
insert into config.usuario_cliente(user_id,cliente_id)
values ('17907000-0000-4000-8000-000000000004','17907000-0000-4000-8000-000000000002');
insert into pcm.sso_portal_materiais_publicacoes(lista_id,revisao_lista,linhas,publicado_por)
values ('17907000-0000-4000-8000-000000000021',7,'[]','17907000-0000-4000-8000-000000000001');
set local request.jwt.claims='{"sub":"17907000-0000-4000-8000-000000000004","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select is(pcm.sso_portal_informar_material('17907000-0000-4000-8000-000000000041',
  '17907000-0000-4000-8000-000000000021',7,'informada_disponivel')->>'state',
  'informada_disponivel','recibo legado devolve situação declarada no Portal');
select throws_ok($$select pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000021')$$,
  '42501','lista_nao_encontrada_ou_sem_acesso','síndico não recebe projeção interna dos itens');
reset role;
select is((select estado from pcm.listas_materiais where id='17907000-0000-4000-8000-000000000021'),
  'parcial','declaração geral não substitui a projeção');
select is((select dados->>'fonte' from pcm.sso_lista_materiais_eventos where
  lista_id='17907000-0000-4000-8000-000000000021' and revisao=8),'portal','declaração geral identificada na trilha');

update pcm.sso_materiais_por_item_gate set habilitado=false;
set local request.jwt.claims='{"sub":"17907000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select is(pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')->>'adotada',
  'true','fechar gate mantém leitura da lista adotada');
select throws_ok($$select pcm.sso_salvar_linhas_materiais_mediada(gen_random_uuid(),'17907000-0000-4000-8000-000000000022',5,'[]')$$,
  '55000','lista_exige_operacao_por_item','fechar gate não volta ao escritor legado');
reset role;
update config.sso_concessoes set ativa=false where usuario_id='17907000-0000-4000-8000-000000000001' and acao='material.gerir';
set local role authenticated;
select throws_ok($$select pcm.sso_consultar_itens_materiais('17907000-0000-4000-8000-000000000022')$$,
  '42501','lista_nao_encontrada_ou_sem_acesso','revogação remove acesso à situação por item');
reset role;
select * from finish();
rollback;
