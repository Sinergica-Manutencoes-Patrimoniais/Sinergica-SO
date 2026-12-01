-- E01-S193 fatia S2 (ADR-proposta Backlog §4.3 M2): pcm.sso_liberar_escopo_parcial_backlog libera
-- todo ou parte de um Item de Backlog como Chamado em Demanda numa transação só (0895 + 1860).
-- Prova: parcial cria 1 Chamado demanda com só a parcela escolhida e o resto fica no Item; retry
-- idempotente; falha no meio não deixa divisão órfã; seleção total = liberação integral; negados.
begin;
set local app.auvo_sync_write = 'true';
select plan(24);

select ok(
  not has_function_privilege('anon','pcm.sso_liberar_escopo_parcial_backlog(uuid,uuid,uuid,integer,jsonb,uuid,text,text,text)','EXECUTE'),
  'anon não executa o wrapper'
);
select ok(
  has_function_privilege('authenticated','pcm.sso_liberar_escopo_parcial_backlog(uuid,uuid,uuid,integer,jsonb,uuid,text,text,text)','EXECUTE'),
  'authenticated executa o wrapper (a autorização é por capacidade dentro das RPCs de base)'
);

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

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('19300000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s2-sem@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('19300000-0000-4000-8000-000000000011','colaborador','Sem capacidade S193 S2',true);

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);

-- Gates fechados (padrão de produção): o wrapper não tem atalho.
-- Fechados explicitamente: o teste não depende do estado do banco (o E2E isolado os abre).
update pcm.sso_divisao_backlog_gate set habilitado=false where id;
update pcm.sso_promocao_backlog_gate set habilitado=false where id;
select throws_ok(
  $$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a0','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-000000000050',1,'["19300000-0000-4000-8000-000000000070"]','19300000-0000-4000-8000-0000000000b9','Chamado',null,'Separar')$$,
  '55000', null, 'gates fechados: o wrapper herda a recusa (55000)'
);

update pcm.sso_backlog_composicao_gate set habilitado=true where id;
update pcm.sso_promocao_backlog_gate set habilitado=true where id;
update pcm.chamado_os_gate set habilitado=true where id;
update pcm.sso_backlog_chamado_gate set habilitado=true where id;
update pcm.sso_backlog_parcela_gate set habilitado=true where id;
update pcm.sso_divisao_backlog_gate set habilitado=true where id;

-- Item 1 (050): p1+p2+p3 do mesmo sistema. Item 2 (051): só p4.
select pcm.sso_compor_backlog_pendencias('19300000-0000-4000-8000-000000000050','19300000-0000-4000-8000-000000000020',
  '[{"id":"19300000-0000-4000-8000-000000000070","revision":1},{"id":"19300000-0000-4000-8000-000000000071","revision":1},{"id":"19300000-0000-4000-8000-000000000072","revision":1}]'::jsonb);
select pcm.sso_compor_backlog_pendencias('19300000-0000-4000-8000-000000000051','19300000-0000-4000-8000-000000000020',
  '[{"id":"19300000-0000-4000-8000-000000000073","revision":1}]'::jsonb);
create temp table s2_itens as
  select b.pendencia_id, b.composicao_id from pcm.sso_backlog_pendencias b;
create temp table s2_c as
  select (select composicao_id from s2_itens where pendencia_id='19300000-0000-4000-8000-000000000070') as c1,
         (select composicao_id from s2_itens where pendencia_id='19300000-0000-4000-8000-000000000073') as c2;
grant select on s2_c to authenticated;

-- Negado: sem capacidade.
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-000000000011","role":"authenticated","user_role":"colaborador"}',true);
select throws_ok(
  format($$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a1','19300000-0000-4000-8000-000000000020',%L,1,'["19300000-0000-4000-8000-000000000070"]','19300000-0000-4000-8000-0000000000b8','Chamado',null,'Separar')$$, (select c1 from s2_c)),
  '42501', null, 'sem execucao.validar/chamado.escopo.gerir/backlog.promover: recusado (42501)'
);
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-000000000010","role":"authenticated","user_role":"superadmin"}',true);

-- Parcial: liberar só p1 do Item 1.
select lives_ok(
  format($$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a2','19300000-0000-4000-8000-000000000020',%L,1,'["19300000-0000-4000-8000-000000000070"]','19300000-0000-4000-8000-000000000061','Disjuntor',null,'Liberar só o disjuntor')$$, (select c1 from s2_c)),
  'parcial: liberar 1 de 3 Pendências numa chamada só'
);
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-000000000061'),'demanda','parcial: Chamado nasce em Demanda');
select is((select count(*)::int from pcm.chamado_escopo_parcelas where chamado_id='19300000-0000-4000-8000-000000000061'),1,'parcial: só a Pendência escolhida vira parcela');
select is((select count(*)::int from pcm.sso_backlog_pendencias where composicao_id=(select c1 from s2_c)),2,'parcial: as outras 2 continuam no Item de Backlog');
select ok(not exists(select 1 from pcm.sso_backlog_chamado_vinculos where composicao_id=(select c1 from s2_c)),'parcial: o Item restante não fica vinculado ao Chamado');
select is((select count(*)::int from pcm.ordens_servico where chamado_id='19300000-0000-4000-8000-000000000061'),0,'I-1/I-2: liberar não cria OS');

-- Retry idempotente.
select is(
  pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a2','19300000-0000-4000-8000-000000000020',(select c1 from s2_c),1,'["19300000-0000-4000-8000-000000000070"]','19300000-0000-4000-8000-000000000061','Disjuntor',null,'Liberar só o disjuntor')->>'chamadoId',
  '19300000-0000-4000-8000-000000000061', 'retry: mesmo pedido devolve o mesmo Chamado'
);
select is((select count(*)::int from pcm.sso_divisoes_backlog where origem_id=(select c1 from s2_c)),1,'retry: não duplica a divisão');
select is((select count(*)::int from pcm.chamados where cliente_id='19300000-0000-4000-8000-000000000020'),1,'retry: não duplica o Chamado');
select throws_ok(
  format($$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a2','19300000-0000-4000-8000-000000000020',%L,1,'["19300000-0000-4000-8000-000000000071"]','19300000-0000-4000-8000-000000000061','Disjuntor',null,'Liberar só o disjuntor')$$, (select c1 from s2_c)),
  '23505', null, 'retry com o mesmo request_id e outra seleção é recusado, não libera calado'
);

-- Falha no meio: divisão aberta, promoção fechada → nada muda (sem divisão órfã).
update pcm.sso_promocao_backlog_gate set habilitado=false where id;
select throws_ok(
  format($$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a3','19300000-0000-4000-8000-000000000020',%L,2,'["19300000-0000-4000-8000-000000000071"]','19300000-0000-4000-8000-0000000000b7','Diagrama',null,'Liberar o diagrama')$$, (select c1 from s2_c)),
  '55000', null, 'falha na liberação depois da divisão: o pedido inteiro é recusado'
);
select is((select count(*)::int from pcm.sso_divisoes_backlog where origem_id=(select c1 from s2_c)),1,'falha no meio: nenhuma divisão órfã gravada');
select is((select count(*)::int from pcm.sso_backlog_pendencias where composicao_id=(select c1 from s2_c)),2,'falha no meio: o Item continua com as 2 Pendências');
update pcm.sso_promocao_backlog_gate set habilitado=true where id;

-- Seleção total do Item 2 = liberação integral (sem divisão).
select is(
  pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a4','19300000-0000-4000-8000-000000000020',(select c2 from s2_c),1,'["19300000-0000-4000-8000-000000000073"]','19300000-0000-4000-8000-000000000062','Aterramento',null,'Liberar tudo')->>'parcial',
  'false', 'seleção total vira liberação integral'
);
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-000000000062'),'demanda','integral: Chamado em Demanda');
select is((select count(*)::int from pcm.sso_divisoes_backlog where origem_id=(select c2 from s2_c)),0,'integral: não divide');

-- Pendência que não está no Item é recusada pela divisão.
select throws_ok(
  format($$select pcm.sso_liberar_escopo_parcial_backlog('19300000-0000-4000-8000-0000000000a5','19300000-0000-4000-8000-000000000020',%L,2,'["19300000-0000-4000-8000-000000000073"]','19300000-0000-4000-8000-0000000000b6','Fora',null,'Fora do item')$$, (select c1 from s2_c)),
  '23514', null, 'Pendência fora do Item é recusada (item_indisponivel)'
);

-- Contraprova do problema que o wrapper resolve: as duas chamadas separadas (como o front fazia)
-- deixam a divisão gravada quando a liberação falha.
update pcm.sso_promocao_backlog_gate set habilitado=false where id;
select lives_ok(
  format($$select pcm.sso_dividir_composicao_backlog('19300000-0000-4000-8000-0000000000a6','19300000-0000-4000-8000-000000000020',%L,2,'19300000-0000-4000-8000-0000000000c6','["19300000-0000-4000-8000-000000000071"]','Separar')$$, (select c1 from s2_c)),
  'contraprova: a divisão sozinha passa'
);
select throws_ok(
  $$select pcm.sso_liberar_escopo_backlog('19300000-0000-4000-8000-0000000000a7','19300000-0000-4000-8000-000000000020','19300000-0000-4000-8000-0000000000c6',1,'19300000-0000-4000-8000-0000000000b5','Diagrama',null)$$,
  '55000', null, 'contraprova: a liberação separada falha depois'
);
select is((select count(*)::int from pcm.sso_divisoes_backlog where origem_id=(select c1 from s2_c)),2,'contraprova: em duas chamadas, a divisão fica órfã (o que o wrapper evita)');

select * from finish();
rollback;
