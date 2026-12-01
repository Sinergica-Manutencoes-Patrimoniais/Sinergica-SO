-- E01-S193 (caderno, BKL-01): pcm.sso_textos_perguntas_pendencias devolve o texto do questionário
-- congelado no lugar da chave da pergunta. Permitido, negados, omissão de outro Cliente e null
-- quando o texto não é inequívoco.
begin;
set local app.auvo_sync_write = 'true';
select plan(9);

select ok(not has_function_privilege('anon','pcm.sso_textos_perguntas_pendencias(uuid,uuid[])','EXECUTE'),'anon não executa');
select ok(has_function_privilege('authenticated','pcm.sso_textos_perguntas_pendencias(uuid,uuid[])','EXECUTE'),'authenticated executa (autorização por capacidade)');

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('19300000-0000-4000-8000-000000000010','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-demanda@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('19300000-0000-4000-8000-000000000010','superadmin','Operador S193',true);
insert into pcm.clientes(id,nome,ativo,created_by) values ('19300000-0000-4000-8000-000000000020','Cliente S193',true,'19300000-0000-4000-8000-000000000010');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('19300000-0000-4000-8000-000000000010','execucao.validar','19300000-0000-4000-8000-000000000020'),
 ('19300000-0000-4000-8000-000000000010','chamado.escopo.gerir','19300000-0000-4000-8000-000000000020'),
 ('19300000-0000-4000-8000-000000000010','backlog.promover','19300000-0000-4000-8000-000000000020');

insert into pcm.sistemas(id,cliente_id,nome) values ('19300000-0000-4000-8000-000000000040','19300000-0000-4000-8000-000000000020','Sistema S193');
insert into pcm.questionarios(id,auvo_id,nome,ativo) values ('19300000-0000-4000-8000-000000000041',193000041,'Questionário S193',true);
insert into pcm.tipos_tarefa(id,nome,auvo_id,created_by,updated_by) values ('19300000-0000-4000-8000-000000000042','Tipo S193',193000042,'19300000-0000-4000-8000-000000000010','19300000-0000-4000-8000-000000000010');
insert into pcm.planos_manutencao(id,cliente_id,nome,created_by) values ('19300000-0000-4000-8000-000000000043','19300000-0000-4000-8000-000000000020','Plano S193','19300000-0000-4000-8000-000000000010');
insert into pcm.plano_versoes(id,plano_id,numero,estado,snapshot,created_by) values ('19300000-0000-4000-8000-000000000044','19300000-0000-4000-8000-000000000043',1,'aprovado',
  '{"rotinas":[{"id":"19300000-0000-4000-8000-000000000045","rotina_logica_id":"19300000-0000-4000-8000-000000000046","alvo_tipo":"sistema","sistema_id":"19300000-0000-4000-8000-000000000040","questionario_id":"19300000-0000-4000-8000-000000000041","questionario":{"id":"19300000-0000-4000-8000-000000000041","perguntas":[{"id":"p1","texto":"Inspecionar extintor"},{"id":"p2","texto":"Verificar sinalização"},{"id":"p3","texto":"Testar iluminação de emergência"},{"id":"p4","texto":"Checar quadro elétrico"}]}}]}'::jsonb,
  '19300000-0000-4000-8000-000000000010');
insert into pcm.rotinas_manutencao(id,rotina_logica_id,plano_id,versao_id,nome,alvo_tipo,sistema_id,modo,created_by) values ('19300000-0000-4000-8000-000000000045','19300000-0000-4000-8000-000000000046','19300000-0000-4000-8000-000000000043','19300000-0000-4000-8000-000000000044','Rotina S193','sistema','19300000-0000-4000-8000-000000000040','calendario','19300000-0000-4000-8000-000000000010');
insert into pcm.planos_preventivos(id,cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values ('19300000-0000-4000-8000-000000000047','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-000000000040','19300000-0000-4000-8000-000000000041','19300000-0000-4000-8000-000000000042','Legado S193','2026-01-01','meses',1,'19300000-0000-4000-8000-000000000010');
insert into pcm.ocorrencias_preventivas(id,plano_id,indice,vencimento,chave_externa) values ('19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000047',0,'2026-01-01','teste-s193');
insert into pcm.ocorrencias_rotina_preparadas(id,plano_id,versao_id,rotina_id,rotina_logica_id,alvo_tipo,alvo_id,ciclo,vencimento_original,tolerancia_antes,tolerancia_depois,created_by) values ('19300000-0000-4000-8000-000000000090','19300000-0000-4000-8000-000000000043','19300000-0000-4000-8000-000000000044','19300000-0000-4000-8000-000000000045','19300000-0000-4000-8000-000000000046','sistema','19300000-0000-4000-8000-000000000040',0,'2026-01-01',0,0,'19300000-0000-4000-8000-000000000010');
insert into pcm.ciclos_rotina_identidades(id,rotina_logica_id,alvo_tipo,alvo_id,created_by) values ('19300000-0000-4000-8000-000000000091','19300000-0000-4000-8000-000000000046','sistema','19300000-0000-4000-8000-000000000040','19300000-0000-4000-8000-000000000010');
insert into pcm.ocorrencias_rotina_vinculos(ocorrencia_preparada_id,ciclo_id,ocorrencia_legada_id,created_by) values ('19300000-0000-4000-8000-000000000090','19300000-0000-4000-8000-000000000091','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000010');
insert into pcm.ordens_servico(id,client_id,numero,titulo,categoria,status,prioridade,origem,created_by,ocorrencia_preventiva_id) values ('19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000020','OS-S193','OS anterior','corretiva','solicitacao','media','manual','19300000-0000-4000-8000-000000000010','19300000-0000-4000-8000-000000000048');
insert into pcm.retorno_os_preparado(id,cliente_id,os_id,versao_id,rotina_id,chave_evento,origem) values ('19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000044','19300000-0000-4000-8000-000000000045','retorno-s193','manual_declarado');
insert into pcm.respostas_os_preparadas(id,retorno_id,chave_pergunta,resultado,obrigatoria) values
 ('19300000-0000-4000-8000-00000000004b','19300000-0000-4000-8000-00000000004a','p1','nao_ok',true),
 ('19300000-0000-4000-8000-00000000004c','19300000-0000-4000-8000-00000000004a','p2','nao_ok',true),
 ('19300000-0000-4000-8000-00000000004d','19300000-0000-4000-8000-00000000004a','p3','nao_ok',true),
 ('19300000-0000-4000-8000-00000000004e','19300000-0000-4000-8000-00000000004a','p4','nao_ok',true);
insert into pcm.sso_pendencias_tecnicas(id,cliente_id,resposta_id,retorno_id,os_id,ocorrencia_id,rotina_id,alvo_tipo,alvo_id,pergunta) values
 ('19300000-0000-4000-8000-000000000070','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-00000000004b','19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000045','sistema','19300000-0000-4000-8000-000000000040','p1'),
 ('19300000-0000-4000-8000-000000000071','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-00000000004c','19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000045','sistema','19300000-0000-4000-8000-000000000040','p2'),
 ('19300000-0000-4000-8000-000000000072','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-00000000004d','19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000045','sistema','19300000-0000-4000-8000-000000000040','p3'),
 ('19300000-0000-4000-8000-000000000073','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-00000000004e','19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000045','sistema','19300000-0000-4000-8000-000000000040','p4');

-- Pendência cuja chave não existe no questionário congelado: texto indisponível → null.
insert into pcm.respostas_os_preparadas(id,retorno_id,chave_pergunta,resultado,obrigatoria) values
 ('19300000-0000-4000-8000-00000000004f','19300000-0000-4000-8000-00000000004a','p9','nao_ok',true);
insert into pcm.sso_pendencias_tecnicas(id,cliente_id,resposta_id,retorno_id,os_id,ocorrencia_id,rotina_id,alvo_tipo,alvo_id,pergunta) values
 ('19300000-0000-4000-8000-000000000074','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-00000000004f','19300000-0000-4000-8000-00000000004a','19300000-0000-4000-8000-000000000049','19300000-0000-4000-8000-000000000048','19300000-0000-4000-8000-000000000045','sistema','19300000-0000-4000-8000-000000000040','p9');
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('19300000-0000-4000-8000-000000000012','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-txt-sem@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('19300000-0000-4000-8000-000000000012','superadmin','Sem capacidade texto',true);

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-000000000012","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select * from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-000000000070']::uuid[])$$,
  '42501', null, 'sem execucao.validar no Cliente: recusado (42501)'
);

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);
select is(
  (select texto from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-000000000070']::uuid[])),
  'Inspecionar extintor', 'devolve o texto do questionário congelado, não a chave p1'
);
select is(
  (select count(*)::int from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-000000000070','19300000-0000-4000-8000-000000000071','19300000-0000-4000-8000-000000000072','19300000-0000-4000-8000-000000000073']::uuid[])),
  4, 'lote: uma linha por Pendência pedida'
);
select is(
  (select array_agg(texto order by pendencia_id) from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-000000000073','19300000-0000-4000-8000-000000000071']::uuid[])),
  array['Verificar sinalização','Checar quadro elétrico'], 'cada Pendência com o texto da própria pergunta'
);
select is(
  (select count(*)::int from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-0000000000ff']::uuid[])),
  0, 'Pendência inexistente ou de outro Cliente é omitida (não vaza existência)'
);
select is(
  (select texto from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',array['19300000-0000-4000-8000-000000000074']::uuid[])),
  null, 'texto não inequívoco volta null (o front mostra a chave)'
);
select throws_ok(
  $$select * from pcm.sso_textos_perguntas_pendencias('19300000-0000-4000-8000-000000000020',(select array_agg(gen_random_uuid()) from generate_series(1,101)))$$,
  '22023', null, 'mais de 100 Pendências: recusado'
);

select * from finish();
rollback;
