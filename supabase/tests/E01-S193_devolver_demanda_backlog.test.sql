-- E01-S193 fatia S4b (T6, ADR-1710): pcm.sso_devolver_demanda_backlog devolve ao Backlog o escopo
-- de um Chamado em Demanda (Caminho A). Prova:
--  * parcial → Pendência volta à ORIGEM da divisão; integral ou origem já liberada → SUCESSORA do
--    Item original (mesma raiz na tela, GUTD copiado), componível e liberável de novo (sem beco);
--  * cada checagem de exclusividade reescrita, com contraprova: Pendência em uso continua
--    indisponível, devolvida volta a ser componível (inclusive recomposta com outras);
--  * regra da S4a (OS não cancelada recusa), idempotência, negados, trilha e travas do vínculo.
begin;
set local app.auvo_sync_write = 'true';
select plan(81);

select ok(not has_function_privilege('anon','pcm.sso_devolver_demanda_backlog(uuid,uuid,uuid,bigint,text)','EXECUTE'),'anon não executa a devolução');
select ok(has_function_privilege('authenticated','pcm.sso_devolver_demanda_backlog(uuid,uuid,uuid,bigint,text)','EXECUTE'),'authenticated executa a devolução (autorização por capacidade dentro)');
select ok(not has_function_privilege('authenticated','pcm.sso_raiz_item_backlog(uuid)','EXECUTE'),'raiz do Item é privada');


insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('19340000-0000-4000-8000-000000000010','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4b@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('19340000-0000-4000-8000-000000000010','superadmin','Operador S193',true);
insert into pcm.clientes(id,nome,ativo,created_by) values ('19340000-0000-4000-8000-000000000020','Cliente S193',true,'19340000-0000-4000-8000-000000000010');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('19340000-0000-4000-8000-000000000010','execucao.validar','19340000-0000-4000-8000-000000000020'),
 ('19340000-0000-4000-8000-000000000010','chamado.escopo.gerir','19340000-0000-4000-8000-000000000020'),
 ('19340000-0000-4000-8000-000000000010','backlog.promover','19340000-0000-4000-8000-000000000020'),
 ('19340000-0000-4000-8000-000000000010','chamado.encerrar','19340000-0000-4000-8000-000000000020');
-- 012: tudo menos chamado.encerrar. 013: tudo menos backlog.promover.
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('19340000-0000-4000-8000-000000000012','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4b-sem-encerrar@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('19340000-0000-4000-8000-000000000013','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4b-sem-promover@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('19340000-0000-4000-8000-000000000012','superadmin','Sem chamado.encerrar',true),
 ('19340000-0000-4000-8000-000000000013','superadmin','Sem backlog.promover',true);
insert into config.sso_concessoes(usuario_id,acao,cliente_id)
 select u, a, '19340000-0000-4000-8000-000000000020' from (values
  ('19340000-0000-4000-8000-000000000012'::uuid,'execucao.validar'),('19340000-0000-4000-8000-000000000012','chamado.escopo.gerir'),('19340000-0000-4000-8000-000000000012','backlog.promover'),
  ('19340000-0000-4000-8000-000000000013','execucao.validar'),('19340000-0000-4000-8000-000000000013','chamado.escopo.gerir'),('19340000-0000-4000-8000-000000000013','chamado.encerrar')) x(u,a);

insert into pcm.sistemas(id,cliente_id,nome) values ('19340000-0000-4000-8000-000000000040','19340000-0000-4000-8000-000000000020','Sistema S193');
insert into pcm.questionarios(id,auvo_id,nome,ativo) values ('19340000-0000-4000-8000-000000000041',193400041,'Questionário S193',true);
insert into pcm.tipos_tarefa(id,nome,auvo_id,created_by,updated_by) values ('19340000-0000-4000-8000-000000000042','Tipo S193',193400042,'19340000-0000-4000-8000-000000000010','19340000-0000-4000-8000-000000000010');
insert into pcm.planos_manutencao(id,cliente_id,nome,created_by) values ('19340000-0000-4000-8000-000000000043','19340000-0000-4000-8000-000000000020','Plano S193','19340000-0000-4000-8000-000000000010');
insert into pcm.plano_versoes(id,plano_id,numero,estado,snapshot,created_by) values ('19340000-0000-4000-8000-000000000044','19340000-0000-4000-8000-000000000043',1,'aprovado',
  '{"rotinas":[{"id":"19340000-0000-4000-8000-000000000045","rotina_logica_id":"19340000-0000-4000-8000-000000000046","alvo_tipo":"sistema","sistema_id":"19340000-0000-4000-8000-000000000040","questionario_id":"19340000-0000-4000-8000-000000000041","questionario":{"id":"19340000-0000-4000-8000-000000000041","perguntas":[{"id":"p1","texto":"Inspecionar extintor"},{"id":"p2","texto":"Verificar sinalização"},{"id":"p3","texto":"Testar iluminação de emergência"},{"id":"p4","texto":"Checar quadro elétrico"}]}}]}'::jsonb,
  '19340000-0000-4000-8000-000000000010');
insert into pcm.rotinas_manutencao(id,rotina_logica_id,plano_id,versao_id,nome,alvo_tipo,sistema_id,modo,created_by) values ('19340000-0000-4000-8000-000000000045','19340000-0000-4000-8000-000000000046','19340000-0000-4000-8000-000000000043','19340000-0000-4000-8000-000000000044','Rotina S193','sistema','19340000-0000-4000-8000-000000000040','calendario','19340000-0000-4000-8000-000000000010');
insert into pcm.planos_preventivos(id,cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values ('19340000-0000-4000-8000-000000000047','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-000000000040','19340000-0000-4000-8000-000000000041','19340000-0000-4000-8000-000000000042','Legado S193','2026-01-01','meses',1,'19340000-0000-4000-8000-000000000010');
insert into pcm.ocorrencias_preventivas(id,plano_id,indice,vencimento,chave_externa) values ('19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000047',0,'2026-01-01','teste-s193-s4b');
insert into pcm.ocorrencias_rotina_preparadas(id,plano_id,versao_id,rotina_id,rotina_logica_id,alvo_tipo,alvo_id,ciclo,vencimento_original,tolerancia_antes,tolerancia_depois,created_by) values ('19340000-0000-4000-8000-000000000090','19340000-0000-4000-8000-000000000043','19340000-0000-4000-8000-000000000044','19340000-0000-4000-8000-000000000045','19340000-0000-4000-8000-000000000046','sistema','19340000-0000-4000-8000-000000000040',0,'2026-01-01',0,0,'19340000-0000-4000-8000-000000000010');
insert into pcm.ciclos_rotina_identidades(id,rotina_logica_id,alvo_tipo,alvo_id,created_by) values ('19340000-0000-4000-8000-000000000091','19340000-0000-4000-8000-000000000046','sistema','19340000-0000-4000-8000-000000000040','19340000-0000-4000-8000-000000000010');
insert into pcm.ocorrencias_rotina_vinculos(ocorrencia_preparada_id,ciclo_id,ocorrencia_legada_id,created_by) values ('19340000-0000-4000-8000-000000000090','19340000-0000-4000-8000-000000000091','19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000010');
insert into pcm.ordens_servico(id,client_id,numero,titulo,categoria,status,prioridade,origem,created_by,ocorrencia_preventiva_id) values ('19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000020','OS-S193-S4B','OS anterior','corretiva','solicitacao','media','manual','19340000-0000-4000-8000-000000000010','19340000-0000-4000-8000-000000000048');
insert into pcm.retorno_os_preparado(id,cliente_id,os_id,versao_id,rotina_id,chave_evento,origem) values ('19340000-0000-4000-8000-00000000004a','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000044','19340000-0000-4000-8000-000000000045','retorno-s193-s4b','manual_declarado');
insert into pcm.respostas_os_preparadas(id,retorno_id,chave_pergunta,resultado,obrigatoria) values
 ('19340000-0000-4000-8000-00000000004b','19340000-0000-4000-8000-00000000004a','p1','nao_ok',true),
 ('19340000-0000-4000-8000-00000000004c','19340000-0000-4000-8000-00000000004a','p2','nao_ok',true),
 ('19340000-0000-4000-8000-00000000004d','19340000-0000-4000-8000-00000000004a','p3','nao_ok',true),
 ('19340000-0000-4000-8000-00000000004e','19340000-0000-4000-8000-00000000004a','p4','nao_ok',true);
insert into pcm.sso_pendencias_tecnicas(id,cliente_id,resposta_id,retorno_id,os_id,ocorrencia_id,rotina_id,alvo_tipo,alvo_id,pergunta) values
 ('19340000-0000-4000-8000-000000000070','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-00000000004b','19340000-0000-4000-8000-00000000004a','19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000045','sistema','19340000-0000-4000-8000-000000000040','p1'),
 ('19340000-0000-4000-8000-000000000071','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-00000000004c','19340000-0000-4000-8000-00000000004a','19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000045','sistema','19340000-0000-4000-8000-000000000040','p2'),
 ('19340000-0000-4000-8000-000000000072','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-00000000004d','19340000-0000-4000-8000-00000000004a','19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000045','sistema','19340000-0000-4000-8000-000000000040','p3'),
 ('19340000-0000-4000-8000-000000000073','19340000-0000-4000-8000-000000000020','19340000-0000-4000-8000-00000000004e','19340000-0000-4000-8000-00000000004a','19340000-0000-4000-8000-000000000049','19340000-0000-4000-8000-000000000048','19340000-0000-4000-8000-000000000045','sistema','19340000-0000-4000-8000-000000000040','p4');

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('19340000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4b-sem@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('19340000-0000-4000-8000-000000000011','colaborador','Sem capacidade S193 S2',true);

select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);


create temp table ids(k text primary key, v uuid);
create function pg_temp.id(text) returns uuid language sql stable as $$ select v from ids where k=$1 $$;
create function pg_temp.crev(uuid) returns bigint language sql stable as $$ select sso_revisao from pcm.chamados where id=$1 $$;
create function pg_temp.rev(uuid) returns integer language sql stable as $$ select revisao from pcm.sso_backlog_composicoes where id=$1 $$;
insert into ids values
 ('cli','19340000-0000-4000-8000-000000000020'),('p1','19340000-0000-4000-8000-000000000070'),('p2','19340000-0000-4000-8000-000000000071'),
 ('p3','19340000-0000-4000-8000-000000000072'),('p4','19340000-0000-4000-8000-000000000073'),('sis','19340000-0000-4000-8000-000000000040'),
 ('ch1','19340000-0000-4000-8000-000000000c01'),('ch2','19340000-0000-4000-8000-000000000c02'),('ch3','19340000-0000-4000-8000-000000000c03'),
 ('ch4','19340000-0000-4000-8000-000000000c04'),('ch5','19340000-0000-4000-8000-000000000c05'),('ch6','19340000-0000-4000-8000-000000000c06'),
 ('chx','19340000-0000-4000-8000-000000000c09'),('dd','19340000-0000-4000-8000-000000000d01');

select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);

-- Gate da devolução fechado (padrão de produção).
update pcm.sso_devolucao_demanda_backlog_gate set habilitado=false where id;
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'x')$$,'55000',null,'gate fechado: recusado (55000)');

update pcm.sso_devolucao_demanda_backlog_gate set habilitado=true where id;
update pcm.sso_backlog_composicao_gate set habilitado=true where id;
update pcm.sso_promocao_backlog_gate set habilitado=true where id;
update pcm.chamado_os_gate set habilitado=true where id;
update pcm.sso_backlog_chamado_gate set habilitado=true where id;
update pcm.sso_backlog_parcela_gate set habilitado=true where id;
update pcm.sso_divisao_backlog_gate set habilitado=true where id;
update pcm.sso_ultima_pendencia_gate set habilitado=true where id;
update pcm.sso_retirar_pendencia_composicao_gate set habilitado=true where id;
update pcm.sso_pendencias_sem_parcela_gate set habilitado=true where id;
update pcm.sso_diagnostico_resolucao_gate set habilitado=true where id;
update pcm.sso_historico_vinculo_parcela_gate set habilitado=true where id;
update pcm.sso_diagnostico_composicao_vazia_gate set habilitado=true where id;
update pcm.sso_ciclos_backlog_gate set habilitado=true where id;
update pcm.sso_devolucao_escopo_backlog_gate set habilitado=true where id;
update pcm.sso_guarda_composicao_vazia_gate set habilitado=true where id;
update pcm.sso_diagnostico_devolucao_gate set habilitado=true where id;

-- Item 1 (c1): p1+p2+p3 do sistema. Item 2 (c2): p4, priorizado (GUTD 3/4/5).
insert into ids select 'c1',(pcm.sso_compor_backlog_pendencias(gen_random_uuid(),pg_temp.id('cli'),
  jsonb_build_array(jsonb_build_object('id',pg_temp.id('p1'),'revision',1),jsonb_build_object('id',pg_temp.id('p2'),'revision',1),jsonb_build_object('id',pg_temp.id('p3'),'revision',1)))->>'aggregateId')::uuid;
insert into ids select 'c2',(pcm.sso_compor_backlog_pendencias(gen_random_uuid(),pg_temp.id('cli'),
  jsonb_build_array(jsonb_build_object('id',pg_temp.id('p4'),'revision',1)))->>'aggregateId')::uuid;
select pcm.sso_priorizar_composicao(gen_random_uuid(),pg_temp.id('c2'),pg_temp.rev(pg_temp.id('c2')),3::smallint,4::smallint,5::smallint,null::smallint,'prioridade do Item 2');

-- A) Liberação PARCIAL de p1 → CH1 em Demanda (destino d1 da divisão).
select pcm.sso_liberar_escopo_parcial_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('c1'),pg_temp.rev(pg_temp.id('c1')),
  jsonb_build_array(pg_temp.id('p1')),pg_temp.id('ch1'),'Disjuntor',null,'Liberar só o disjuntor');
insert into ids select 'd1',destino_id from pcm.sso_divisoes_backlog where origem_id=pg_temp.id('c1');

-- Contraprovas com p1 EM USO (parcela ativa): as checagens reescritas continuam recusando.
select throws_ok(format($$select pcm.sso_retirar_pendencia_composicao(gen_random_uuid(),%L,%L,%s,'tirar')$$,pg_temp.id('d1'),pg_temp.id('p1'),pg_temp.rev(pg_temp.id('d1'))),'23514',null,'0646 em uso: Pendência com parcela ativa não sai da composição');
select throws_ok(format($$select pcm.sso_dividir_composicao_backlog(gen_random_uuid(),%L,%L,%s,gen_random_uuid(),%L,'dividir')$$,pg_temp.id('cli'),pg_temp.id('d1'),pg_temp.rev(pg_temp.id('d1')),jsonb_build_array(pg_temp.id('p1'))),'23514','composicao_vinculada','0895 em uso: composição com parcela ativa não se divide');
select is((select count(*)::int from pcm.sso_listar_pendencias_sem_parcela(pg_temp.id('d1'),null,100)),0,'0643 em uso: Pendência com parcela ativa não aparece como sem parcela');
select is(pcm.sso_diagnostico_resolucao_pendencia(pg_temp.id('p1'))->>'parcelaVinculada','true','0583 em uso: diagnóstico vê a parcela ativa');
select is((select count(*)::int from pcm.sso_itens_para_vinculo_backlog(pg_temp.id('d1'),'pendencia',null,100)),0,'0444 em uso: Pendência com parcela ativa não é oferecida para vínculo');
select throws_ok(format($$select pcm.sso_compor_backlog_pendencias(gen_random_uuid(),%L,%L)$$,pg_temp.id('cli'),jsonb_build_array(jsonb_build_object('id',pg_temp.id('p1'),'revision',1))),'23514','pendencia_indisponivel','0375 em uso: Pendência não entra em outra composição');

-- Negado: sem capacidade.
select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000011","role":"authenticated","user_role":"colaborador"}',true);
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'adiar')$$,'42501',null,'sem execucao.validar/chamado.escopo.gerir: recusado (42501)');
select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000012","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'adiar')$$,'42501',null,'sem chamado.encerrar (concessão individual): não cancela o Chamado (42501)');
select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000013","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'adiar')$$,'42501',null,'sem backlog.promover (concessão individual): não desfaz a promoção (42501)');
select set_config('request.jwt.claims','{"sub":"19340000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1'))+1,'adiar')$$,'40001','revisao_obsoleta','revisão do Chamado divergente (tela velha): recusado (40001)');

-- Regra da S4a: OS não cancelada no Chamado recusa; cancelada convive.
insert into pcm.ordens_servico(id,client_id,chamado_id,numero,titulo,categoria,status,prioridade,origem,created_by)
 values('19340000-0000-4000-8000-000000000e01',pg_temp.id('cli'),pg_temp.id('ch1'),'OS-S4B-1','OS do disjuntor','corretiva','solicitacao','media','manual','19340000-0000-4000-8000-000000000010');
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'adiar')$$,'23514','chamado_com_os_ativa','OS não cancelada no Chamado: devolução recusada');
update pcm.ordens_servico set status='cancelado' where id='19340000-0000-4000-8000-000000000e01';
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),'19340000-0000-4000-8000-0000000000ff',pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'adiar')$$,'42501',null,'Cliente errado: recusado');

-- Devolução de CH1 → p1 volta à ORIGEM c1.
select is(pcm.sso_devolver_demanda_backlog('19340000-0000-4000-8000-000000000a01',pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'Cliente adiou sem data') - array['pendencias','requestId'],
  jsonb_build_object('chamadoId',pg_temp.id('ch1'),'chamadoStatus','cancelado','composicaoLiberadaId',pg_temp.id('d1'),'composicaoDestinoId',pg_temp.id('c1'),
    'itemBacklogId',pg_temp.id('c1'),'sucessora',false,'osCriada',false,'envioAuvo',false),'parcial: devolve ao Item ORIGINAL (origem da divisão), sem sucessora');
select is((select status||'|'||cancelamento_justificativa from pcm.chamados where id=pg_temp.id('ch1')),'cancelado|devolvido_backlog: Cliente adiou sem data','Chamado sai de Demanda: cancelado com motivo devolvido_backlog');
select is((select count(*)::int from pcm.sso_backlog_pendencias where composicao_id=pg_temp.id('c1')),3,'p1 está de novo no Item original (3 Pendências)');
select is((select count(*)::int from pcm.sso_backlog_pendencias where composicao_id=pg_temp.id('d1')),0,'a composição liberada fica histórica e vazia');
select is((select devolucao_motivo||'|'||(devolvida_por)::text from pcm.sso_backlog_parcelas where chamado_id=pg_temp.id('ch1')),'Cliente adiou sem data|19340000-0000-4000-8000-000000000010','parcela marcada devolvida, com quem e motivo');
select ok(exists(select 1 from pcm.sso_backlog_chamado_vinculos where composicao_id=pg_temp.id('d1') and chamado_id=pg_temp.id('ch1')),'I-4: vínculo histórico com o Chamado cancelado preservado');
select is((select count(*)::int from audit.events where action='backlog.demanda_devolvida' and entity_id=pg_temp.id('ch1')),1,'audit.events registra a devolução');
select is((select (select count(*) from pcm.sso_backlog_pendencias where pendencia_id=pg_temp.id('p1'))+(select count(*) from pcm.sso_backlog_parcelas where pendencia_id=pg_temp.id('p1') and devolvida_em is null))::int,1,'I-3: p1 em exatamente um lugar ativo');
select is(pcm.sso_devolver_demanda_backlog('19340000-0000-4000-8000-000000000a01',pg_temp.id('cli'),pg_temp.id('ch1'),(select (payload->>'expectedRevision')::bigint from pcm.sso_devolucoes_demanda_backlog where request_id='19340000-0000-4000-8000-000000000a01'),'Cliente adiou sem data')->>'composicaoDestinoId',pg_temp.id('c1')::text,'retry idempotente devolve o mesmo resultado');
select throws_ok($$select pcm.sso_devolver_demanda_backlog('19340000-0000-4000-8000-000000000a01',pg_temp.id('cli'),pg_temp.id('ch1'),(select (payload->>'expectedRevision')::bigint from pcm.sso_devolucoes_demanda_backlog where request_id='19340000-0000-4000-8000-000000000a01'),'outro motivo')$$,'23505',null,'mesmo request_id com outro motivo: conflito');
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch1'),pg_temp.crev(pg_temp.id('ch1')),'de novo')$$,'23514','chamado_fora_de_demanda','segunda devolução do mesmo Chamado: recusada');

-- Depois da devolução: as checagens reescritas deixam de ver a parcela devolvida.
select is((select string_agg(situacao,',') from pcm.sso_listar_pendencias_sem_parcela(pg_temp.id('c1'),null,100) where pendencia_id=pg_temp.id('p1')),'sem_parcela','0643 devolvida: p1 volta a aparecer sem parcela');
select is(pcm.sso_diagnostico_resolucao_pendencia(pg_temp.id('p1'))->>'parcelaVinculada','false','0583 devolvida: diagnóstico ignora a parcela devolvida');
select throws_ok($$select pcm.sso_declarar_evento_vinculo_parcela(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('p1'),0,'origem_declarada','origem')$$,'42501','vinculo_indisponivel','0898 devolvida: não declara evento sobre o vínculo devolvido');
select throws_ok($$select pcm.sso_inicializar_ciclo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('p1'),gen_random_uuid())$$,'42501','vinculo_indisponivel','1106 devolvida: não inicializa ciclo sobre o vínculo devolvido');
select ok(not exists(select 1 from pcm.sso_listar_composicoes_vazias_vinculadas(pg_temp.id('cli'),null,100) where composicao_id=pg_temp.id('d1')),'0656: composição liberada e devolvida não é anomalia de composição vazia');
select is((select count(*)::int from pcm.sso_prever_devolucao_backlog(pg_temp.id('d1'),null,100)),0,'0446 devolvida: prévia de devolução não oferece a parcela já devolvida');
select is((select count(*)::int from pcm.sso_diagnostico_devolucao_parcial(pg_temp.id('d1'),null,100)),0,'0606 devolvida: diagnóstico não oferece a parcela já devolvida');
select is((select count(*)::int from pcm.sso_candidatos_devolucao_ciclo(pg_temp.id('cli'),pg_temp.id('d1'),null,50)),0,'1125 devolvida: candidatos de ciclo não oferecem a parcela já devolvida');
select throws_ok(format($$select pcm.sso_devolver_parcela_chamado_backlog(gen_random_uuid(),%L,%L,%L,'sistema',%L,'de novo')$$,pg_temp.id('cli'),pg_temp.id('ch1'),(select parcela_id from pcm.sso_backlog_parcelas where chamado_id=pg_temp.id('ch1')),pg_temp.id('sis')),'23505','parcela_ja_devolvida','1830/1832: a parcela devolvida continua consumida (não volta duas vezes)');
select throws_ok($$delete from pcm.sso_backlog_parcelas where chamado_id=pg_temp.id('ch1')$$,'23514','vinculo_backlog_imutavel','vínculo devolvido não se apaga');
select throws_ok($$update pcm.sso_backlog_parcelas set payload='{}' where chamado_id=pg_temp.id('ch1')$$,'23514','vinculo_backlog_imutavel','vínculo devolvido não se altera');

-- 0895 devolvida: c1 divide de novo separando p1; o destino é liberado → CH2 (reliberação sem beco).
select lives_ok(format($$select pcm.sso_dividir_composicao_backlog(gen_random_uuid(),%L,%L,%s,%L,%L,'separar p1')$$,pg_temp.id('cli'),pg_temp.id('c1'),pg_temp.rev(pg_temp.id('c1')),pg_temp.id('dd'),jsonb_build_array(pg_temp.id('p1'))),'0895 devolvida: Pendência devolvida volta a ser divisível');
select is(pcm.sso_liberar_escopo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('dd'),1,pg_temp.id('ch2'),'Disjuntor de novo',null)->>'status','demanda','reliberação: p1 vai a um Chamado novo em Demanda');
select is((select count(*)::int||'/'||count(*) filter (where devolvida_em is null) from pcm.sso_backlog_parcelas where pendencia_id=pg_temp.id('p1')),'2/1','índice único parcial: 1 vínculo ativo + 1 devolvido');
select is((select count(*)::int from pcm.sso_itens_para_vinculo_backlog(pg_temp.id('dd'),'pendencia',null,100)),0,'0444 em uso de novo: p1 não é oferecida');
select is((select count(*)::int from pcm.sso_prever_devolucao_backlog(pg_temp.id('dd'),null,100)),1,'0446 contraprova: a parcela ATIVA continua na prévia');
select is((select count(*)::int from pcm.sso_diagnostico_devolucao_parcial(pg_temp.id('dd'),null,100)),1,'0606 contraprova: a parcela ATIVA continua no diagnóstico');
select is((select count(*)::int from pcm.sso_candidatos_devolucao_ciclo(pg_temp.id('cli'),pg_temp.id('dd'),null,50)),1,'1125 contraprova: a parcela ATIVA continua candidata');
select is(pcm.sso_declarar_evento_vinculo_parcela(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('p1'),0,'origem_declarada','origem')->>'evento','origem_declarada','0898 ativa: declara sobre o vínculo novo');
select is((select parcela_id from pcm.sso_eventos_vinculo_parcela where pendencia_id=pg_temp.id('p1')),(select parcela_id from pcm.sso_backlog_parcelas where pendencia_id=pg_temp.id('p1') and devolvida_em is null),'0898 ativa: o evento aponta a parcela ATIVA, não a devolvida');
select lives_ok($$select pcm.sso_inicializar_ciclo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('p1'),'19340000-0000-4000-8000-000000000f01')$$,'1106 ativa: ciclo inicializa sobre o vínculo novo');
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch2'),pg_temp.crev(pg_temp.id('ch2')),'adiar')$$,'23514','ciclo_backlog_existente','Chamado com ciclo de Backlog: devolução recusada (fora deste caminho)');

-- B) Liberação INTEGRAL de c2 (p4) → CH3; devolução → SUCESSORA do Item original.
select pcm.sso_liberar_escopo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('c2'),pg_temp.rev(pg_temp.id('c2')),pg_temp.id('ch3'),'Aterramento',null);
select is((select count(*)::int from pcm.sso_listar_pendencias_sem_parcela(pg_temp.id('c2'),null,100)),0,'0643 em uso (integral): nada sem parcela');
insert into ids select 's2',(pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch3'),pg_temp.crev(pg_temp.id('ch3')),'Sem verba este mês')->>'composicaoDestinoId')::uuid;
select throws_ok($$insert into pcm.sso_ciclos_backlog(id,pendencia_id,cliente_id,composicao_id,chamado_id,parcela_id,legado_pendencia_id,estado)
  select gen_random_uuid(),pendencia_id,cliente_id,composicao_id,chamado_id,parcela_id,pendencia_id,'concluido' from pcm.sso_backlog_parcelas where chamado_id=pg_temp.id('ch3')$$,
  '23503','legado_pendencia_sem_vinculo_ativo','FK de ciclos virou trigger: legado só aponta vínculo ativo');
select is((select sucessora from pcm.sso_devolucoes_demanda_backlog where chamado_id=pg_temp.id('ch3')),true,'integral: Pendência vai para a sucessora (C fica histórica)');
select is((select composicao_original_id from pcm.sso_backlog_composicoes where id=pg_temp.id('s2')),pg_temp.id('c2'),'sucessora aponta o Item original');
select is((select array[gravidade,urgencia,tendencia]::int[] from pcm.sso_backlog_composicoes where id=pg_temp.id('s2')),array[3,4,5],'sucessora herda o GUTD do Item original');
select is((select alvo_tipo||'|'||alvo_id from pcm.sso_backlog_composicoes where id=pg_temp.id('s2')),'sistema|'||pg_temp.id('sis'),'sucessora: mesmo Cliente e ativo');
select is(pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('s2'))->>'itemBacklogId',pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('c2'))->>'itemBacklogId','tela: sucessora e Item original têm o mesmo itemBacklogId (agrupados)');
select is(pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('c2'))->>'liberadaEDevolvida','true','tela: o Item original aparece como liberado e devolvido (histórico)');
select is(jsonb_array_length(pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('s2'))->'devolucoesRecebidas'),1,'tela: a sucessora mostra de que Chamado o escopo voltou');
select ok(exists(select 1 from pcm.sso_decisoes_ultima_pendencia where composicao_id=pg_temp.id('c2')),'0653: a composição liberada esvaziou pela exceção registrada (guarda ligada)');
select is((select count(*)::int from pcm.sso_listar_pendencias_sem_parcela(pg_temp.id('s2'),null,100)),1,'0643 devolvida (integral): p4 aparece sem parcela na sucessora');
-- Sem beco: a sucessora libera de novo e devolve de novo (sucessora da sucessora, mesmo Item).
select is(pcm.sso_liberar_escopo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('s2'),pg_temp.rev(pg_temp.id('s2')),pg_temp.id('ch4'),'Aterramento de novo',null)->>'status','demanda','sucessora é liberável de novo (sem beco)');
insert into ids select 's3',(pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch4'),pg_temp.crev(pg_temp.id('ch4')),'Adiado de novo')->>'composicaoDestinoId')::uuid;
select is((select composicao_original_id from pcm.sso_backlog_composicoes where id=pg_temp.id('s3')),pg_temp.id('c2'),'sucessora da sucessora aponta a MESMA raiz');
select is(pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('s3'))->>'itemBacklogId',pg_temp.id('c2')::text,'tela: terceira geração segue no mesmo Item');

-- C) Recomposta com outras: p4 (2 parcelas devolvidas) sai da sucessora e é composta com p3.
select lives_ok(format($$select pcm.sso_retirar_pendencia_composicao(gen_random_uuid(),%L,%L,%s,'recompor')$$,pg_temp.id('s3'),pg_temp.id('p4'),pg_temp.rev(pg_temp.id('s3'))),'0646 devolvida: Pendência devolvida sai da composição');
-- 0444 devolvida: p4 sozinha num Item vinculado a um Chamado aberto existente é oferecida para vínculo.
insert into ids select 'c6',(pcm.sso_compor_backlog_pendencias(gen_random_uuid(),pg_temp.id('cli'),jsonb_build_array(jsonb_build_object('id',pg_temp.id('p4'),'revision',1)))->>'aggregateId')::uuid;
insert into pcm.chamados(id,numero,cliente_id,titulo,origem,status,created_by) values(pg_temp.id('chx'),'CH-S4B-X',pg_temp.id('cli'),'Chamado existente','manual','aberto','19340000-0000-4000-8000-000000000010');
select pcm.sso_vincular_backlog_chamado(gen_random_uuid(),pg_temp.id('c6'),pg_temp.rev(pg_temp.id('c6')),pg_temp.id('chx'),(select sso_revisao from pcm.chamados where id=pg_temp.id('chx')));
select is((select array_agg(id) from pcm.sso_itens_para_vinculo_backlog(pg_temp.id('c6'),'pendencia',null,100)),array[pg_temp.id('p4')],'0444 devolvida: p4 é oferecida para vínculo');
select lives_ok(format($$select pcm.sso_retirar_ultima_pendencia_vinculada(gen_random_uuid(),%L,%L,%s,'recompor')$$,pg_temp.id('c6'),pg_temp.id('p4'),pg_temp.rev(pg_temp.id('c6'))),'0653: última Pendência sai do Item vinculado sem parcela ativa');
select ok(exists(select 1 from pcm.sso_listar_composicoes_vazias_vinculadas(pg_temp.id('cli'),null,100) where composicao_id=pg_temp.id('c6')),'0656 contraprova: composição vazia vinculada SEM devolução continua listada');
select lives_ok(format($$select pcm.sso_retirar_pendencia_composicao(gen_random_uuid(),%L,%L,%s,'recompor')$$,pg_temp.id('c1'),pg_temp.id('p3'),pg_temp.rev(pg_temp.id('c1'))),'p3 sai do Item 1');
insert into ids select 'c5',(pcm.sso_compor_backlog_pendencias(gen_random_uuid(),pg_temp.id('cli'),
  jsonb_build_array(jsonb_build_object('id',pg_temp.id('p3'),'revision',1),jsonb_build_object('id',pg_temp.id('p4'),'revision',1)))->>'aggregateId')::uuid;
select is((select count(*)::int from pcm.sso_backlog_pendencias where composicao_id=pg_temp.id('c5')),2,'0375: Pendência devolvida é recomposta com outra');

-- D) Origem já liberada: parcial p4 de c5 → CH5; resto de c5 (p3) integral → CH6; devolver CH5 → sucessora.
select pcm.sso_liberar_escopo_parcial_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('c5'),pg_temp.rev(pg_temp.id('c5')),jsonb_build_array(pg_temp.id('p4')),pg_temp.id('ch5'),'Aterramento 3',null,'parte');
select pcm.sso_liberar_escopo_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('c5'),pg_temp.rev(pg_temp.id('c5')),pg_temp.id('ch6'),'Identificação',null);
insert into ids select 's5',(pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch5'),pg_temp.crev(pg_temp.id('ch5')),'Adiado')->>'composicaoDestinoId')::uuid;
select is((select sucessora::text||'|'||item_original_id::text from pcm.sso_devolucoes_demanda_backlog where chamado_id=pg_temp.id('ch5')),'true|'||pg_temp.id('c5'),'origem já liberada: sucessora do Item original (c5)');
select is(pcm.sso_item_backlog_composicao(pg_temp.id('cli'),pg_temp.id('s5'))->>'itemBacklogId',pg_temp.id('c5')::text,'tela: sucessora agrupada no Item c5');
select is((select status from pcm.chamados where id=pg_temp.id('ch6')),'demanda','o outro Chamado do Item segue em Demanda');
-- Contraprova: p3 em uso (CH6) segue indisponível.
select throws_ok(format($$select pcm.sso_retirar_pendencia_composicao(gen_random_uuid(),%L,%L,%s,'tirar')$$,pg_temp.id('c5'),pg_temp.id('p3'),pg_temp.rev(pg_temp.id('c5'))),'23514',null,'0646/0653 em uso: p3 com parcela ativa não sai');
select throws_ok(format($$select pcm.sso_retirar_ultima_pendencia_vinculada(gen_random_uuid(),%L,%L,%s,'tirar')$$,pg_temp.id('c5'),pg_temp.id('p3'),pg_temp.rev(pg_temp.id('c5'))),'23514','excecao_indisponivel','0653 em uso: exceção da última Pendência recusada com parcela ativa');
select is(pcm.sso_diagnostico_resolucao_pendencia(pg_temp.id('p3'))->>'parcelaVinculada','true','0583 em uso: p3 tem parcela ativa');

-- Pendência alterada enquanto estava no Chamado não volta calada.
update pcm.sso_pendencias_tecnicas set revisao=revisao+1 where id=pg_temp.id('p3');
select throws_ok($$select pcm.sso_devolver_demanda_backlog(gen_random_uuid(),pg_temp.id('cli'),pg_temp.id('ch6'),pg_temp.crev(pg_temp.id('ch6')),'adiar')$$,'23514','pendencia_alterada','revisão da Pendência divergente: devolução recusada');
select is((select status from pcm.chamados where id=pg_temp.id('ch6')),'demanda','recusa não muda nada: CH6 segue em Demanda');

-- FK de ciclos virou trigger com FOR SHARE: a linha do vínculo ativo fica travada em modo que
-- conflita com o UPDATE da devolução (FOR NO KEY UPDATE). FOR KEY SHARE não conflitaria.
create extension if not exists pgrowlocks with schema extensions;
insert into pcm.sso_ciclos_backlog(id,pendencia_id,cliente_id,composicao_id,chamado_id,parcela_id,legado_pendencia_id,estado)
  select '19340000-0000-4000-8000-000000000f02',pendencia_id,cliente_id,composicao_id,chamado_id,parcela_id,pendencia_id,'concluido'
  from pcm.sso_backlog_parcelas where chamado_id=pg_temp.id('ch6') and devolvida_em is null;
select ok((select 'For Share'=any(r.modes) from extensions.pgrowlocks('pcm.sso_backlog_parcelas') r
  join pcm.sso_backlog_parcelas b on b.ctid=r.locked_row where b.chamado_id=pg_temp.id('ch6') and b.devolvida_em is null),
  'trigger de ciclos trava o vínculo ativo em FOR SHARE');
select ok((select not ('For Key Share'=any(r.modes)) from extensions.pgrowlocks('pcm.sso_backlog_parcelas') r
  join pcm.sso_backlog_parcelas b on b.ctid=r.locked_row where b.chamado_id=pg_temp.id('ch6') and b.devolvida_em is null),
  'contraprova: não é FOR KEY SHARE (que não serializa com o UPDATE de devolvida_em)');

-- I-1/I-2: nenhum passo cria OS nem fala com o Auvo.
select is((select count(*)::int from pcm.ordens_servico where client_id=pg_temp.id('cli') and id<>'19340000-0000-4000-8000-000000000e01' and id<>'19340000-0000-4000-8000-000000000049'),0,'nenhuma OS criada pela devolução ou reliberação');
select is((select count(*)::int from pcm.sso_devolucoes_demanda_backlog where cliente_id=pg_temp.id('cli')),4,'trilha: 4 devoluções (CH1, CH3, CH4, CH5)');

select * from finish();
rollback;
