-- E01-S193 fatia S0 (invariante I-2): OS sem Chamado, ou com Chamado em demanda/cancelado, não
-- entra em 'planejamento' — nem por UPDATE direto, nem pelo lote manual. Contraprova no fim: sem o
-- trigger, a mesma transição passa (o teste não é verde por acidente de fixture).
begin;
select plan(17);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('19300000-0000-4000-8000-0000000000a1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s0-pcm@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('19300000-0000-4000-8000-0000000000a1','superadmin','PCM S193 S0',true);
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('19300000-0000-4000-8000-0000000000c1','[TESTE] Cliente S193 S0',true,'19300000-0000-4000-8000-0000000000a1');

insert into pcm.chamados(id,numero,cliente_id,titulo,origem,status,created_by) values
 ('19300000-0000-4000-8000-0000000000d1','CH-TESTE-S193-ABERTO','19300000-0000-4000-8000-0000000000c1','Chamado aberto','manual','aberto','19300000-0000-4000-8000-0000000000a1'),
 ('19300000-0000-4000-8000-0000000000d2','CH-TESTE-S193-DEMANDA','19300000-0000-4000-8000-0000000000c1','Chamado em demanda','manual','demanda','19300000-0000-4000-8000-0000000000a1'),
 ('19300000-0000-4000-8000-0000000000d3','CH-TESTE-S193-CANCELADO','19300000-0000-4000-8000-0000000000c1','Chamado a cancelar','manual','aberto','19300000-0000-4000-8000-0000000000a1');

insert into pcm.ordens_servico(id,client_id,chamado_id,numero,titulo,categoria,status,auvo_task_id,created_by) values
 -- pré-chamado (PRE-): sem Chamado, sem tarefa Auvo
 ('19300000-0000-4000-8000-0000000000e1','19300000-0000-4000-8000-0000000000c1',null,'PRE-S193-1','Pré-chamado','corretiva','solicitacao',null,'19300000-0000-4000-8000-0000000000a1'),
 -- status legado 'backlog' sem Chamado (matriz 1905 aceita backlog → planejamento)
 ('19300000-0000-4000-8000-0000000000e2','19300000-0000-4000-8000-0000000000c1',null,'PRE-S193-2','Backlog legado','corretiva','backlog',null,'19300000-0000-4000-8000-0000000000a1'),
 -- OS sem Chamado importada do Auvo (perfil real de produção: CH-/OS- com auvo_task_id)
 ('19300000-0000-4000-8000-0000000000e3','19300000-0000-4000-8000-0000000000c1',null,'OS-S193-AUVO','Importada do Auvo','corretiva','em_execucao',990193001,'19300000-0000-4000-8000-0000000000a1'),
 -- com Chamado aberto: caminho feliz
 ('19300000-0000-4000-8000-0000000000e4','19300000-0000-4000-8000-0000000000c1','19300000-0000-4000-8000-0000000000d1','OS-S193-OK','Com Chamado','corretiva','solicitacao',null,'19300000-0000-4000-8000-0000000000a1'),
 ('19300000-0000-4000-8000-0000000000e5','19300000-0000-4000-8000-0000000000c1','19300000-0000-4000-8000-0000000000d2','OS-S193-DEM','Chamado em demanda','corretiva','solicitacao',null,'19300000-0000-4000-8000-0000000000a1'),
 ('19300000-0000-4000-8000-0000000000e6','19300000-0000-4000-8000-0000000000c1','19300000-0000-4000-8000-0000000000d3','OS-S193-CAN','Chamado cancelado','corretiva','solicitacao',null,'19300000-0000-4000-8000-0000000000a1'),
 -- já em planejamento sem Chamado (linha existente): a guarda não a toca
 ('19300000-0000-4000-8000-0000000000e7','19300000-0000-4000-8000-0000000000c1',null,'PRE-S193-3','Já planejada','corretiva','planejamento',null,'19300000-0000-4000-8000-0000000000a1');

update pcm.chamados set status='cancelado', cancelamento_justificativa='[TESTE] S193 S0'
 where id='19300000-0000-4000-8000-0000000000d3';

-- 1–5: UPDATE direto (caminho PostgREST/service) recusado
select throws_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e1'$$,
  '23514', 'os_sem_chamado_nao_planeja', 'AC-S0-1: pré-chamado (sem Chamado) não entra em planejamento'
);
select throws_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e2'$$,
  '23514', 'os_sem_chamado_nao_planeja', 'AC-S0-1: status legado backlog sem Chamado não entra em planejamento'
);
select throws_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e3'$$,
  '23514', 'os_sem_chamado_nao_planeja', 'AC-S0-1: OS importada do Auvo sem Chamado também é recusada (espelha o front)'
);
select throws_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e5'$$,
  '23514', 'os_sem_chamado_nao_planeja', 'AC-S0-2: OS com Chamado em demanda não entra em planejamento'
);
select throws_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e6'$$,
  '23514', 'os_sem_chamado_nao_planeja', 'AC-S0-2: OS com Chamado cancelado não entra em planejamento'
);

-- 6–7: linha existente e escrita que não é transição para planejamento seguem livres
select lives_ok(
  $$update pcm.ordens_servico set titulo='Já planejada (editada)' where id='19300000-0000-4000-8000-0000000000e7'$$,
  'AC-S0-4: OS já em planejamento sem Chamado continua editável (guarda só olha transição)'
);
select lives_ok(
  $$update pcm.ordens_servico set status='cancelado' where id='19300000-0000-4000-8000-0000000000e2'$$,
  'AC-S0-4: pré-chamado pode ir para outro status (cancelado) — só planejamento é barrado'
);

-- 8–14: lote manual (fn_operacao_alterar_status_lote), como o PCM no Kanban
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000000a1","role":"authenticated","user_role":"superadmin"}',true);

select is(
  (select sucesso from pcm.fn_operacao_alterar_status_lote(array['19300000-0000-4000-8000-0000000000e1'::uuid],'planejamento')),
  false, 'AC-S0-3: lote recusa pré-chamado → planejamento'
);
select is(
  (select erro from pcm.fn_operacao_alterar_status_lote(array['19300000-0000-4000-8000-0000000000e1'::uuid],'planejamento')),
  'os_sem_chamado_nao_planeja', 'AC-S0-3: erro nomeado chega ao chamador do lote'
);
select is(
  (select sucesso from pcm.fn_operacao_alterar_status_lote(array['19300000-0000-4000-8000-0000000000e5'::uuid],'planejamento')),
  false, 'AC-S0-3: lote recusa OS de Chamado em demanda → planejamento'
);
select is(
  (select array_agg(sucesso order by id) from pcm.fn_operacao_alterar_status_lote(
     array['19300000-0000-4000-8000-0000000000e1'::uuid,'19300000-0000-4000-8000-0000000000e4'::uuid],'planejamento')),
  array[false,true], 'AC-S0-3: lote misto — a recusa de uma não trava a OS com Chamado aberto'
);
select is(
  (select status from pcm.ordens_servico where id='19300000-0000-4000-8000-0000000000e4'),
  'planejamento', 'AC-S0-5: OS com Chamado aberto entra em planejamento'
);
select is(
  (select status from pcm.ordens_servico where id='19300000-0000-4000-8000-0000000000e1'),
  'solicitacao', 'AC-S0-3: pré-chamado recusado continua em solicitacao, sem estado parcial'
);
select is(
  (select count(*)::int from pcm.os_status_eventos where ordem_servico_id='19300000-0000-4000-8000-0000000000e1' and status_novo='planejamento'),
  0, 'AC-S0-3: nenhum evento de entrada em planejamento gravado para a recusa'
);

reset role;

-- 15: a guarda é security definer e não fica exposta como RPC
select ok(
  not has_function_privilege('authenticated','pcm.sso_os_sem_chamado_nao_planeja()','execute'),
  'função da guarda não é executável por authenticated'
);

-- 16–17: contraprova — sem o trigger, a mesma transição passaria (prova que o verde vem da guarda).
-- O drop é desfeito pelo rollback final (não usar savepoint: rollback to savepoint apagaria os
-- resultados que o pgTAP guarda em tabela temporária).
drop trigger a_sso_os_sem_chamado_nao_planeja on pcm.ordens_servico;
select lives_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000000e1'$$,
  'contraprova: sem a guarda, pré-chamado entraria em planejamento'
);
select is(
  (select status from pcm.ordens_servico where id='19300000-0000-4000-8000-0000000000e1'),
  'planejamento', 'contraprova: a transição de fato acontece sem a guarda'
);

select * from finish();
rollback;
