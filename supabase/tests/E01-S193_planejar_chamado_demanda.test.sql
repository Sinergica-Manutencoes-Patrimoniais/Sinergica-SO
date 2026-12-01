-- E01-S193 fatia S3 (OS-01 p.2 / BKL-02 p.1): planejar o Chamado em Demanda é criar a OS dele pela
-- interface mediada (1037) sobre o núcleo da 1861, que já aceita Chamado em 'demanda' e cria a OS
-- em 'planejamento'. Sem RPC nova (a sso_planejar_chamado_demanda do ADR-proposta ficou
-- desnecessária). Aqui: permitido e os negados que faltavam (sem chamado.os.criar, gates fechados,
-- Cliente errado), e a convivência com a guarda I-2 (1919).
begin;
set local app.auvo_sync_write = 'true';
select plan(10);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('19300000-0000-4000-8000-0000000003a1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s3-pcm@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('19300000-0000-4000-8000-0000000003a2','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s193-s3-sem@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('19300000-0000-4000-8000-0000000003a1','superadmin','PCM S193 S3',true),
 ('19300000-0000-4000-8000-0000000003a2','superadmin','Sem chamado.os.criar S193 S3',true);
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('19300000-0000-4000-8000-0000000003c1','[TESTE] Cliente A S193 S3',true,'19300000-0000-4000-8000-0000000003a1'),
 ('19300000-0000-4000-8000-0000000003c2','[TESTE] Cliente B S193 S3',true,'19300000-0000-4000-8000-0000000003a1');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('19300000-0000-4000-8000-0000000003a1','chamado.os.criar','19300000-0000-4000-8000-0000000003c1');
insert into pcm.chamados(id,numero,cliente_id,titulo,origem,status,created_by) values
 ('19300000-0000-4000-8000-0000000003d1','CH-TESTE-S193-S3','19300000-0000-4000-8000-0000000003c1','Chamado em demanda','manual','demanda','19300000-0000-4000-8000-0000000003a1');

-- Fechados explicitamente: o teste não depende do estado do banco (o E2E isolado os abre).
update pcm.sso_criacao_os_mediada_gate set habilitado=false where id;
update pcm.chamado_os_gate set habilitado=false where id;

select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000003a1","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_criar_os_chamado_autorizado('19300000-0000-4000-8000-0000000003e1',1,'19300000-0000-4000-8000-0000000003d1','19300000-0000-4000-8000-0000000003c1','19300000-0000-4000-8000-0000000003f1','OS da demanda',null,'corretiva')$$,
  '55000', null, 'gate da criação mediada fechado (padrão de produção): recusado (55000)'
);
update pcm.sso_criacao_os_mediada_gate set habilitado=true where id;
select throws_ok(
  $$select pcm.sso_criar_os_chamado_autorizado('19300000-0000-4000-8000-0000000003e1',1,'19300000-0000-4000-8000-0000000003d1','19300000-0000-4000-8000-0000000003c1','19300000-0000-4000-8000-0000000003f1','OS da demanda',null,'corretiva')$$,
  '55000', null, 'chamado_os_gate fechado: o núcleo recusa (55000) mesmo com a interface aberta'
);
update pcm.chamado_os_gate set habilitado=true where id;

-- Negado: papel sem a concessão chamado.os.criar no Cliente.
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000003a2","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_criar_os_chamado_autorizado('19300000-0000-4000-8000-0000000003e2',1,'19300000-0000-4000-8000-0000000003d1','19300000-0000-4000-8000-0000000003c1','19300000-0000-4000-8000-0000000003f2','OS da demanda',null,'corretiva')$$,
  '42501', null, 'sem chamado.os.criar: recusado (42501), papel não basta'
);
-- Negado: Cliente errado para o Chamado.
select set_config('request.jwt.claims','{"sub":"19300000-0000-4000-8000-0000000003a1","role":"authenticated","user_role":"superadmin"}',true);
select throws_ok(
  $$select pcm.sso_criar_os_chamado_autorizado('19300000-0000-4000-8000-0000000003e3',1,'19300000-0000-4000-8000-0000000003d1','19300000-0000-4000-8000-0000000003c2','19300000-0000-4000-8000-0000000003f3','OS da demanda',null,'corretiva')$$,
  '42501', null, 'Chamado de outro Cliente: recusado (42501)'
);
select is((select count(*)::int from pcm.ordens_servico where chamado_id='19300000-0000-4000-8000-0000000003d1'),0,'nenhuma recusa deixou OS');
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-0000000003d1'),'demanda','nenhuma recusa tirou o Chamado de Demanda');

-- Permitido: planejar = criar a OS do Chamado em Demanda.
select is(
  pcm.sso_criar_os_chamado_autorizado('19300000-0000-4000-8000-0000000003e4',1,'19300000-0000-4000-8000-0000000003d1','19300000-0000-4000-8000-0000000003c1','19300000-0000-4000-8000-0000000003f4','OS da demanda',null,'corretiva')->>'osId',
  '19300000-0000-4000-8000-0000000003f4', 'com concessão e gates abertos: a OS nasce'
);
select is((select status||'|'||coalesce(auvo_task_id::text,'sem-auvo') from pcm.ordens_servico where id='19300000-0000-4000-8000-0000000003f4'),
  'planejamento|sem-auvo', 'a OS nasce em Planejamento, sem tarefa Auvo (a abertura no Auvo segue sob demanda)');
select is((select status from pcm.chamados where id='19300000-0000-4000-8000-0000000003d1'),'convertido_os','o Chamado sai de Demanda na mesma transação');

-- Convivência com a guarda I-2 (1919): a OS nasce por INSERT com Chamado; depois de criada, a
-- mesma OS pode voltar e entrar em Planejamento de novo, porque tem Chamado vivo fora de Demanda.
reset role;
update pcm.ordens_servico set status='solicitacao' where id='19300000-0000-4000-8000-0000000003f4';
select lives_ok(
  $$update pcm.ordens_servico set status='planejamento' where id='19300000-0000-4000-8000-0000000003f4'$$,
  'guarda I-2: OS com Chamado convertido entra em Planejamento'
);

select * from finish();
rollback;
