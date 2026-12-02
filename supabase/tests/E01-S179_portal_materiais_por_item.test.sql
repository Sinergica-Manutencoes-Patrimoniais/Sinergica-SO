begin;
create extension if not exists pgtap with schema extensions;
set local search_path=extensions,public;
set local app.auvo_sync_write='true';
select no_plan();

insert into auth.users (id,aud,role,email,raw_app_meta_data,raw_user_meta_data) values
  ('17908000-0000-4000-8000-000000000001','authenticated','authenticated','pcm-portal-item@test.local','{}','{}'),
  ('17908000-0000-4000-8000-000000000002','authenticated','authenticated','sindico-portal-a@test.local','{}','{}'),
  ('17908000-0000-4000-8000-000000000003','authenticated','authenticated','sindico-portal-b@test.local','{}','{}');
insert into config.usuarios (user_id,papel,nome,ativo) values
  ('17908000-0000-4000-8000-000000000001','supervisor','PCM Portal',true),
  ('17908000-0000-4000-8000-000000000002','cliente-sindico','Síndico A',true),
  ('17908000-0000-4000-8000-000000000003','cliente-sindico','Síndico B',true);
insert into config.usuario_modulos (user_id,modulo,nivel)
values ('17908000-0000-4000-8000-000000000001','pcm','escrita');
insert into pcm.clientes (id,nome,created_by) values
  ('17908000-0000-4000-8000-000000000011','Portal Item A','17908000-0000-4000-8000-000000000001'),
  ('17908000-0000-4000-8000-000000000012','Portal Item B','17908000-0000-4000-8000-000000000001');
insert into config.usuario_cliente (user_id,cliente_id) values
  ('17908000-0000-4000-8000-000000000002','17908000-0000-4000-8000-000000000011'),
  ('17908000-0000-4000-8000-000000000003','17908000-0000-4000-8000-000000000012');
insert into config.sso_concessoes (usuario_id,acao,cliente_id)
values ('17908000-0000-4000-8000-000000000001','material.gerir','17908000-0000-4000-8000-000000000011');
insert into pcm.ordens_servico (id,client_id,numero,titulo,categoria,created_by) values
  ('17908000-0000-4000-8000-000000000021','17908000-0000-4000-8000-000000000011','P07P-A','OS A','corretiva','17908000-0000-4000-8000-000000000001'),
  ('17908000-0000-4000-8000-000000000022','17908000-0000-4000-8000-000000000012','P07P-B','OS B','corretiva','17908000-0000-4000-8000-000000000001');
insert into pcm.listas_materiais (id,cliente_id,ordem_servico_id,responsavel,texto_original,criado_por,revisao) values
  ('17908000-0000-4000-8000-000000000031','17908000-0000-4000-8000-000000000011','17908000-0000-4000-8000-000000000021','cliente',E'2 pincéis\n1 rolo','17908000-0000-4000-8000-000000000001',3),
  ('17908000-0000-4000-8000-000000000032','17908000-0000-4000-8000-000000000011','17908000-0000-4000-8000-000000000021','sinergica','11 anéis','17908000-0000-4000-8000-000000000001',2),
  ('17908000-0000-4000-8000-000000000033','17908000-0000-4000-8000-000000000011','17908000-0000-4000-8000-000000000021','cliente','Lista geral','17908000-0000-4000-8000-000000000001',1);
insert into pcm.sso_lista_materiais_versoes (lista_id,revisao,linhas,criado_por) values
  ('17908000-0000-4000-8000-000000000031',2,
    '[{"descricao":"pincéis","quantidade":"2","unidade":null,"trechosOriginais":["2 pincéis"]},
      {"descricao":"rolo","quantidade":"1","unidade":null,"trechosOriginais":["1 rolo"]}]',
    '17908000-0000-4000-8000-000000000001'),
  ('17908000-0000-4000-8000-000000000032',2,
    '[{"descricao":"anéis","quantidade":"11","unidade":"un","trechosOriginais":["11 anéis"]}]',
    '17908000-0000-4000-8000-000000000001');
insert into pcm.sso_lista_materiais_eventos (lista_id,revisao,tipo,dados,ator_id)
values ('17908000-0000-4000-8000-000000000031',3,'disponibilidade',
  '{"situacao":"informada_disponivel"}','17908000-0000-4000-8000-000000000002');
insert into pcm.sso_portal_materiais_publicacoes (lista_id,revisao_lista,linhas,publicado_por) values
  ('17908000-0000-4000-8000-000000000031',3,'[{"descricao":"Texto público anterior","quantidade":null,"unidade":null}]','17908000-0000-4000-8000-000000000001'),
  ('17908000-0000-4000-8000-000000000033',1,'[{"descricao":"Lista geral","quantidade":null,"unidade":null}]','17908000-0000-4000-8000-000000000001');

create function pg_temp.id(n int) returns uuid language sql immutable as $$
  select ('17908000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid;
$$;
create function pg_temp.publicar(n int, rev int, linhas jsonb, req uuid default gen_random_uuid()) returns jsonb language sql as $$
  select pcm.sso_portal_publicar_itens_materiais(pg_temp.id(1),pg_temp.id(11),pg_temp.id(21),req,pg_temp.id(n),rev,linhas);
$$;
create function pg_temp.lista(n int) returns jsonb language sql as $$
  select to_jsonb(l) from pcm.sso_portal_listar_materiais_por_item(auth.uid(),pg_temp.id(11),pg_temp.id(21),null) l
    where l.id=pg_temp.id(n);
$$;
create function pg_temp.operar(n int, rev int, item uuid, situacao text, req uuid default gen_random_uuid()) returns jsonb language sql as $$
  select pcm.sso_portal_operar_item_material(auth.uid(),pg_temp.id(11),pg_temp.id(21),req,pg_temp.id(n),rev,item,situacao);
$$;

update config.sso_escopo_cliente_config set habilitado=true;
update pcm.sso_materiais_por_item_gate set habilitado=true;
update pcm.portal_material_visibilidade_gate set habilitado=true;
update pcm.sso_publicacao_materiais_mediada_gate set habilitado=true;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),pg_temp.id(31),3,'adotar','{}')$$);
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),pg_temp.id(32),2,'adotar','{}')$$);
select throws_ok($$select pg_temp.publicar(32,3,'[]')$$,'55000','portal_materiais_por_item_bloqueado','gate por item inicia fechado');
reset role;
update pcm.sso_portal_materiais_por_item_gate set habilitado=true;
set local role authenticated;
select throws_ok($$select pg_temp.publicar(32,3,'[{"descricao":"outra coisa","quantidade":"11","unidade":"un"}]')$$,
  '40001','itens_publicos_divergentes','publicação não cria associação ambígua');
select is(pg_temp.publicar(31,4,'[{"descricao":"pincéis","quantidade":"2","unidade":null},{"descricao":"rolo","quantidade":"1","unidade":null}]',pg_temp.id(41))->>'revision',
  '5','publicação vincula a versão confirmada');
select is(pg_temp.publicar(31,4,'[{"descricao":"pincéis","quantidade":"2","unidade":null},{"descricao":"rolo","quantidade":"1","unidade":null}]',pg_temp.id(41))->>'revision',
  '5','replay da publicação');
select is(pg_temp.publicar(32,3,'[{"descricao":"anéis","quantidade":"11","unidade":"un"}]')->>'revision','4');
select set_config('test.p07_item_cliente',pcm.sso_consultar_itens_materiais(pg_temp.id(31))->'itens'->0->>'itemId',true);
select set_config('test.p07_item_compra',pcm.sso_consultar_itens_materiais(pg_temp.id(32))->'itens'->0->>'itemId',true);
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000002","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select is(pg_temp.lista(31)->'itens'->0->>'estado','levantada','não reclassifica declaração antiga');
select is(pg_temp.lista(33)->>'itens',null,'lista geral conserva contrato');
select is(pg_temp.lista(31)->>'ultima_informacao_por',pg_temp.id(2)::text,'indicação de autoria própria');
select throws_ok($$select * from pcm.sso_portal_solicitacoes_itens_materiais$$,'42501',null,'nenhum acesso direto à tabela');
select is(pg_temp.operar(31,5,current_setting('test.p07_item_cliente')::uuid,'informada_disponivel',pg_temp.id(42))->>'revision','6');
select is(pg_temp.operar(31,5,current_setting('test.p07_item_cliente')::uuid,'informada_disponivel',pg_temp.id(42))->>'revision','6','replay idempotente');
select throws_ok($$select pg_temp.operar(31,5,current_setting('test.p07_item_cliente')::uuid,'parcial',pg_temp.id(42))$$,
  '23505','request_id_conflitante','ID não aceita alteração');
select is(pg_temp.lista(31)->'itens'->1->>'estado','levantada','a declaração não altera o rolo');
select throws_ok($$select pg_temp.operar(31,6,current_setting('test.p07_item_compra')::uuid,'parcial')$$,
  '42501','sem_acesso','não mistura itens de listas');
select throws_ok($$select pg_temp.operar(31,5,current_setting('test.p07_item_cliente')::uuid,'parcial')$$,
  '40001','revisao_obsoleta','revisão vencida não escreve');
select throws_ok($$select pcm.sso_portal_informar_material_mediado(pg_temp.id(2),pg_temp.id(11),pg_temp.id(21),gen_random_uuid(),pg_temp.id(31),6,'parcial')$$,
  '55000','lista_exige_operacao_por_item','lista itemizada não aceita nova declaração geral');
select lives_ok($$select pcm.sso_portal_informar_material_mediado(pg_temp.id(2),pg_temp.id(11),pg_temp.id(21),gen_random_uuid(),pg_temp.id(33),1,'parcial')$$,
  'lista geral mantém escrita');
select is(pg_temp.operar(32,4,current_setting('test.p07_item_compra')::uuid,null,pg_temp.id(43))->>'revision','5','Síndico solicita diretamente');
select is(pg_temp.operar(32,4,current_setting('test.p07_item_compra')::uuid,null,pg_temp.id(43))->>'revision','5','replay da solicitação');
select is(pg_temp.lista(32)->'itens'->0->>'solicitada','11','quantidade solicitada vem do saldo canônico');
select throws_ok($$select pg_temp.operar(32,5,current_setting('test.p07_item_compra')::uuid,null)$$,
  '23514','solicitacao_material_existente','novo request não duplica solicitação');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select is(pcm.sso_consultar_itens_materiais(pg_temp.id(32))->'itens'->0->>'solicitada','11','PCM consulta a solicitação');
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),pg_temp.id(32),5,'aquisicao',
  jsonb_build_object('itens',jsonb_build_array(current_setting('test.p07_item_compra')),'adquirida','10','observacao','nota interna R$ 123'))$$);
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),pg_temp.id(31),6,'excecao',
  jsonb_build_object('itens',jsonb_build_array(current_setting('test.p07_item_cliente')),'motivo','faltante','descricao','falta em campo'))$$);
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000002","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select is(pg_temp.lista(32)->'itens'->0->>'saldo','1','Portal vê saldo após aquisição');
select ok(pg_temp.lista(32)::text not like '%nota interna%','nota de compra permanece interna');
select ok(pg_temp.lista(31)::text not like '%trechosOriginais%','trilha interna permanece interna');
select is(pg_temp.operar(31,7,current_setting('test.p07_item_cliente')::uuid,'informada_disponivel')->>'revision','8');
select is(pg_temp.lista(31)->'itens'->0->>'estado','indisponivel','campo mantém precedência');
select throws_ok($$select * from pcm.sso_portal_listar_materiais_por_item(auth.uid(),pg_temp.id(12),pg_temp.id(22),null)$$,
  '42501','sem_acesso','proíbe leitura do Cliente B');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000003","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select throws_ok($$select pg_temp.operar(32,4,current_setting('test.p07_item_compra')::uuid,null,pg_temp.id(43))$$,
  '42501','sem_acesso','Cliente B não recebe recibo de A');
reset role;
insert into pcm.portal_material_visibilidade_eventos
  (lista_id,revisao_publicacao,sequencia,acao,motivo,request_id,ator_id)
values (pg_temp.id(32),4,1,'retirar','Teste retirada',gen_random_uuid(),pg_temp.id(1));
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000002","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select is(pg_temp.lista(32),null,'lista retirada deixa de ser visível');
select throws_ok($$select pg_temp.operar(32,4,current_setting('test.p07_item_compra')::uuid,null,pg_temp.id(43))$$,
  '42501','sem_acesso','retirada bloqueia replay');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select lives_ok($$select pcm.sso_operar_itens_materiais(gen_random_uuid(),pg_temp.id(31),8,'editar',
  jsonb_build_object('motivo','Troca no levantamento','linhas',jsonb_build_array(
    jsonb_build_object('descricao','pincéis finos','quantidade','2','unidade',null,'trechosOriginais',jsonb_build_array('2 pincéis'),
      'origens',jsonb_build_array(current_setting('test.p07_item_cliente'))),
    (pcm.sso_consultar_itens_materiais(pg_temp.id(31))->'itens'->1)
      - array['estado','informacao','campo','aquisicao','requerida','adquirida','saldo']
  )))$$,'mudança de levantamento aposenta o item publicado');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000002","role":"authenticated","user_role":"cliente-sindico"}';
set local role authenticated;
select is(pg_temp.lista(31),null,'edição exige nova publicação');
select throws_ok($$select pg_temp.operar(31,9,current_setting('test.p07_item_cliente')::uuid,'parcial')$$,
  '42501','sem_acesso','recusa ação sobre item aposentado');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select lives_ok($$select pg_temp.publicar(31,9,
  '[{"descricao":"pincéis finos","quantidade":"2","unidade":null},{"descricao":"rolo","quantidade":"1","unidade":null}]')$$,
  'PCM confirma o novo snapshot');
reset role;
set local request.jwt.claims='{"sub":"17908000-0000-4000-8000-000000000002","role":"authenticated","user_role":"cliente-sindico"}';
update pcm.sso_portal_materiais_por_item_gate set habilitado=false;
set local role authenticated;
select is(pg_temp.lista(31)->>'itens',null,'gate fechado retorna a visão geral');
select throws_ok($$select pg_temp.operar(31,10,current_setting('test.p07_item_cliente')::uuid,'parcial')$$,
  '55000','portal_materiais_por_item_bloqueado','gate fechado bloqueia a escrita');
reset role;
delete from config.usuario_cliente where user_id=pg_temp.id(2) and cliente_id=pg_temp.id(11);
set local role authenticated;
select throws_ok($$select pg_temp.lista(31)$$,'42501','sem_acesso','vínculo revogado bloqueia leitura');
select throws_ok($$select pg_temp.operar(31,5,current_setting('test.p07_item_cliente')::uuid,'informada_disponivel',pg_temp.id(42))$$,
  '42501','sem_acesso','vínculo revogado bloqueia replay');
reset role;
set local role anon;
select throws_ok($$select * from pcm.sso_portal_listar_materiais_por_item(null,pg_temp.id(11),pg_temp.id(21),null)$$,
  '42501',null,'anon não executa leitura');
reset role;
select is((select dados from pcm.sso_lista_materiais_eventos where lista_id=pg_temp.id(31) and revisao=3),
  '{"situacao":"informada_disponivel"}'::jsonb,'histórico original intacto');
select is((select count(*)::int from pcm.sso_portal_solicitacoes_itens_materiais where lista_id=pg_temp.id(32)),1,'um registro para o fornecimento');
select * from finish();
rollback;
