-- E01-S193 fatia S4a (P-04, ADR-1709): pcm.sso_devolver_os_demanda — OS em Planejamento sem Auvo é
-- cancelada com motivo e o Chamado volta a Demanda (se não houver outra OS ativa); o card do
-- Chamado reaparece na coluna Demanda. Permitido e negados, idempotência, 1:N e contraprova.
begin;
set local app.auvo_sync_write = 'true';
select plan(17);

select ok(not has_function_privilege('anon','pcm.sso_devolver_os_demanda(uuid,uuid,uuid,text)','EXECUTE'),'anon não executa');
select ok(has_function_privilege('authenticated','pcm.sso_devolver_os_demanda(uuid,uuid,uuid,text)','EXECUTE'),'authenticated executa (autorização por capacidade)');

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('19300000-0000-4000-8000-0000000004a1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4-pcm@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('19300000-0000-4000-8000-0000000004a2','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s4-sem@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('19300000-0000-4000-8000-0000000004a1','superadmin','PCM S193 S4',true),
 ('19300000-0000-4000-8000-0000000004a2','superadmin','Sem capacidade S193 S4',true);
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('19300000-0000-4000-8000-0000000004c1','[TESTE] Cliente S193 S4',true,'19300000-0000-4000-8000-0000000004a1');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('19300000-0000-4000-8000-0000000004a1','execucao.validar','19300000-0000-4000-8000-0000000004c1'),
 ('19300000-0000-4000-8000-0000000004a1','chamado.escopo.gerir','19300000-0000-4000-8000-0000000004c1');

-- Chamado A: 1 OS em Planejamento (vai ser devolvida). Chamado B: 2 OS em Planejamento (1:N).
-- Chamado C: aberto com OS cancelada por outro caminho (contraprova da view).
insert into pcm.chamados(id,numero,cliente_id,titulo,origem,status,created_by) values
 ('19300000-0000-4000-8000-0000000004d1','CH-S193-S4-A','19300000-0000-4000-8000-0000000004c1','Chamado A','manual','aberto','19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004d2','CH-S193-S4-B','19300000-0000-4000-8000-0000000004c1','Chamado B','manual','aberto','19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004d3','CH-S193-S4-C','19300000-0000-4000-8000-0000000004c1','Chamado C','manual','aberto','19300000-0000-4000-8000-0000000004a1');
-- Segunda OS do mesmo Chamado (1:N) exige o token da guarda de múltiplas OS, como o comando faz.
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000004a1","role":"authenticated","user_role":"superadmin"}',true);
insert into pcm.sso_guarda_multiplas_os_tokens(txid,ator_id,chamado_id,cliente_id,os_id) values
 (txid_current(),'19300000-0000-4000-8000-0000000004a1','19300000-0000-4000-8000-0000000004d2','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e3'),
 (txid_current(),'19300000-0000-4000-8000-0000000004a1','19300000-0000-4000-8000-0000000004d3','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e5');
insert into pcm.ordens_servico(id,client_id,chamado_id,numero,titulo,categoria,status,auvo_task_id,created_by) values
 ('19300000-0000-4000-8000-0000000004e1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004d1','OS-S193-S4-A','OS A','corretiva','planejamento',null,'19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004e2','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004d2','OS-S193-S4-B1','OS B1','corretiva','planejamento',null,'19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004e3','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004d2','OS-S193-S4-B2','OS B2','corretiva','planejamento',null,'19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004e4','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004d3','OS-S193-S4-C','OS C','corretiva','planejamento',990193401,'19300000-0000-4000-8000-0000000004a1'),
 ('19300000-0000-4000-8000-0000000004e5','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004d3','OS-S193-S4-C2','OS C2','corretiva','solicitacao',null,'19300000-0000-4000-8000-0000000004a1');
update pcm.chamados set status='convertido_os', ordem_servico_id='19300000-0000-4000-8000-0000000004e1' where id='19300000-0000-4000-8000-0000000004d1';
update pcm.chamados set status='convertido_os', ordem_servico_id='19300000-0000-4000-8000-0000000004e2' where id='19300000-0000-4000-8000-0000000004d2';
update pcm.sso_devolucao_demanda_gate set habilitado=false where id;

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000004a1","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e1','Cliente pediu adiar')$$,
  '55000', null, 'gate fechado (padrão de produção): recusado (55000)'
);
update pcm.sso_devolucao_demanda_gate set habilitado=true where id;

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000004a2","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e1','Cliente pediu adiar')$$,
  '42501', null, 'sem execucao.validar/chamado.escopo.gerir: recusado (42501), papel não basta'
);
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000004a1","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f2','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e4','Adiar')$$,
  '23514', 'efeito_remoto_exige_reconciliacao', 'OS com tarefa Auvo: recusada, exige reconciliação'
);
select throws_ok(
  $$select pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f3','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e5','Adiar')$$,
  '23514', 'os_fora_de_planejamento', 'OS fora de Planejamento: recusada'
);

-- Permitido.
select is(
  (pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e1','Cliente pediu adiar')->>'chamadoVoltouDemanda'),
  'true', 'Chamado sem outra OS ativa volta a Demanda'
);
reset role;
select is((select status from pcm.ordens_servico where id='19300000-0000-4000-8000-0000000004e1'),'cancelado','a OS é cancelada (histórico preservado, não apagada)');
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-0000000004d1'),'demanda','o Chamado está em Demanda');
select is((select motivo from pcm.sso_devolucoes_os_demanda where os_id='19300000-0000-4000-8000-0000000004e1'),'Cliente pediu adiar','motivo registrado na trilha');
select is((select count(*)::int from audit.events where action='os.devolvida_demanda' and entity_id='19300000-0000-4000-8000-0000000004e1'),1,'audit.events registra a devolução');
select is((select count(*)::int from pcm.operacao_itens where item_id='chamado-aberto:19300000-0000-4000-8000-0000000004d1' and status='demanda'),1,'o card do Chamado reaparece na coluna Demanda');

-- Idempotência.
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000004a1","role":"authenticated","user_role":"superadmin"}',true);
select is(
  (pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e1','Cliente pediu adiar')->>'osId'),
  '19300000-0000-4000-8000-0000000004e1', 'retry com o mesmo pedido devolve o mesmo resultado'
);
select throws_ok(
  $$select pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f1','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e1','Outro motivo')$$,
  '23505', null, 'mesmo request_id com outro conteúdo: recusado'
);

-- 1:N: com outra OS ativa, o Chamado não volta a Demanda.
select is(
  (pcm.sso_devolver_os_demanda('19300000-0000-4000-8000-0000000004f4','19300000-0000-4000-8000-0000000004c1','19300000-0000-4000-8000-0000000004e2','Adiar parte')->>'chamadoVoltouDemanda'),
  'false', '1:N: com outra OS ativa, o Chamado fica como está'
);
reset role;
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-0000000004d2'),'convertido_os','1:N: o Chamado segue convertido_os');

-- Contraprova da view: OS cancelada por outro caminho continua escondendo o card (nada muda fora da trilha).
update pcm.ordens_servico set status='cancelado' where id='19300000-0000-4000-8000-0000000004e5';
update pcm.ordens_servico set auvo_task_id=null, status='cancelado' where id='19300000-0000-4000-8000-0000000004e4';
select is((select count(*)::int from pcm.operacao_itens where item_id='chamado-aberto:19300000-0000-4000-8000-0000000004d3'),0,'contraprova: OS cancelada fora da devolução não faz o card do Chamado reaparecer');

select * from finish();
rollback;
