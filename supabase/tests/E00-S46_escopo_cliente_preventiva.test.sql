-- E00-S46_escopo_cliente_preventiva.test.sql — pgTAP da F2 (ADR-1713, migration 1937).
-- Preventiva legada (plano → ocorrência → avaliação → achado), Agenda do Técnico e a RPC
-- sso_estados_legadas_inertes: positivo no Cliente A, negativo no B, contraprova com o gate
-- desligado e guarda estrita contra Cliente nulo.
begin;
select plan(32);

-- ---------------------------------------------------------------------------------------------
-- Massa (como postgres)
-- ---------------------------------------------------------------------------------------------
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046200-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f2-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046200-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f2-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('e0046200-0000-4000-8000-000000000001','superadmin','Admin S46 F2',true),
 ('e0046200-0000-4000-8000-000000000002','supervisor','Gestor S46 F2',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0046200-0000-4000-8000-000000000002','pcm','escrita');
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('e0046200-0000-4000-8000-00000000000a','[TESTE] Cliente A S46 F2',true,'e0046200-0000-4000-8000-000000000001'),
 ('e0046200-0000-4000-8000-00000000000b','[TESTE] Cliente B S46 F2',true,'e0046200-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('e0046200-0000-4000-8000-000000000002','plano.gerir','e0046200-0000-4000-8000-00000000000a');

insert into pcm.questionarios(id,auvo_id,nome,ativo) values ('e0046200-0000-4000-8000-0000000000f1',994620001,'[TESTE] Questionário S46 F2',true);
insert into pcm.tipos_tarefa(id,nome,created_by,updated_by) values ('e0046200-0000-4000-8000-0000000000f2','[TESTE] Tipo S46 F2','e0046200-0000-4000-8000-000000000001','e0046200-0000-4000-8000-000000000001');
insert into pcm.funcionarios(id,nome) values ('e0046200-0000-4000-8000-0000000000f3','[TESTE] Técnico S46 F2');
insert into pcm.sistemas(id,cliente_id,nome) values
 ('e0046200-0000-4000-8000-0000000005a0','e0046200-0000-4000-8000-00000000000a','[TESTE] Sistema A'),
 ('e0046200-0000-4000-8000-0000000005b0','e0046200-0000-4000-8000-00000000000b','[TESTE] Sistema B');
insert into pcm.planos_preventivos(id,cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values
 ('e0046200-0000-4000-8000-0000000006a0','e0046200-0000-4000-8000-00000000000a','e0046200-0000-4000-8000-0000000005a0','e0046200-0000-4000-8000-0000000000f1','e0046200-0000-4000-8000-0000000000f2','[TESTE] Plano A',current_date,'meses',1,'e0046200-0000-4000-8000-000000000001'),
 ('e0046200-0000-4000-8000-0000000006b0','e0046200-0000-4000-8000-00000000000b','e0046200-0000-4000-8000-0000000005b0','e0046200-0000-4000-8000-0000000000f1','e0046200-0000-4000-8000-0000000000f2','[TESTE] Plano B',current_date,'meses',1,'e0046200-0000-4000-8000-000000000001');
insert into pcm.ocorrencias_preventivas(id,plano_id,indice,vencimento,chave_externa) values
 ('e0046200-0000-4000-8000-0000000007a0','e0046200-0000-4000-8000-0000000006a0',0,current_date,'s46f2-a'),
 ('e0046200-0000-4000-8000-0000000007b0','e0046200-0000-4000-8000-0000000006b0',0,current_date,'s46f2-b');
insert into pcm.avaliacoes_preventivas(id,ocorrencia_id,chave_origem) values
 ('e0046200-0000-4000-8000-0000000008a0','e0046200-0000-4000-8000-0000000007a0','s46f2-a'),
 ('e0046200-0000-4000-8000-0000000008b0','e0046200-0000-4000-8000-0000000007b0','s46f2-b');
insert into pcm.achados_preventivos(id,avaliacao_id,chave_origem,descricao) values
 ('e0046200-0000-4000-8000-0000000009a0','e0046200-0000-4000-8000-0000000008a0','s46f2-a','[TESTE] achado A'),
 ('e0046200-0000-4000-8000-0000000009b0','e0046200-0000-4000-8000-0000000008b0','s46f2-b','[TESTE] achado B');
-- Achado do A que aponta para OS do B (backlog_os_id): só aparece se a OS for visível.
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values
 ('e0046200-0000-4000-8000-000000000ab0','S46F2-OB','e0046200-0000-4000-8000-00000000000b','[TESTE] OS B','corretiva','solicitacao','media','manual','e0046200-0000-4000-8000-000000000001');
insert into pcm.achados_preventivos(id,avaliacao_id,chave_origem,descricao,decisao,backlog_os_id) values
 ('e0046200-0000-4000-8000-0000000009a1','e0046200-0000-4000-8000-0000000008a0','s46f2-a-osb','[TESTE] achado A com OS do B','backlog','e0046200-0000-4000-8000-000000000ab0');
-- sso_listar_excecoes_materiais_os: OS do A e material.gerir no A. A função só é executável por
-- postgres (chamada pela mediada sso_listar_excecoes_para_intencao, que tem gates próprios); aqui
-- o EXECUTE vai para authenticated só nesta transação, para provar qual guarda decide.
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values
 ('e0046200-0000-4000-8000-000000000aa0','S46F2-OA','e0046200-0000-4000-8000-00000000000a','[TESTE] OS A','corretiva','solicitacao','media','manual','e0046200-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values
 ('e0046200-0000-4000-8000-000000000002','material.gerir','e0046200-0000-4000-8000-00000000000a');
grant execute on function pcm.sso_listar_excecoes_materiais_os(uuid,uuid,uuid,integer,integer) to authenticated;
-- Agenda manual está aposentada (trigger sso_agenda_tecnico_obsoleta): linhas antigas, só leitura.
alter table pcm.agenda_tecnico disable trigger sso_agenda_tecnico_obsoleta;
insert into pcm.agenda_tecnico(funcionario_id,cliente_id,data) values
 ('e0046200-0000-4000-8000-0000000000f3','e0046200-0000-4000-8000-00000000000a',current_date),
 ('e0046200-0000-4000-8000-0000000000f3','e0046200-0000-4000-8000-00000000000b',current_date);
alter table pcm.agenda_tecnico enable trigger sso_agenda_tecnico_obsoleta;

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

-- ---------------------------------------------------------------------------------------------
-- Contraprova: gate desligado (produção hoje) → Gestor vê A e B
-- ---------------------------------------------------------------------------------------------
select pg_temp.como('e0046200-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.planos_preventivos where nome like '[TESTE] Plano %'$$), 2, 'gate desligado: Gestor vê os planos do A e do B (nada muda)');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where chave_origem in ('s46f2-a','s46f2-b')$$), 2, 'gate desligado: Gestor vê os achados do A e do B');
select is(pg_temp.ve($$select 1 from pcm.agenda_tecnico where funcionario_id='e0046200-0000-4000-8000-0000000000f3'$$), 2, 'gate desligado: Gestor vê a agenda do A e do B');
select lives_ok($$select * from pcm.sso_estados_legadas_inertes('e0046200-0000-4000-8000-00000000000b', array['e0046200-0000-4000-8000-0000000007b0']::uuid[])$$, 'gate desligado: RPC consulta o B como antes');
select throws_ok($$select * from pcm.sso_listar_excecoes_materiais_os('e0046200-0000-4000-8000-00000000000b','e0046200-0000-4000-8000-000000000ab0',null,null,10)$$, '42501', 'os_nao_encontrada_ou_sem_acesso', 'gate desligado (contraprova): exceções do B seguem negadas pelo caminho antigo (material.gerir)');
select pg_temp.sair();

update config.sso_escopo_cliente_config set habilitado = true where id;

-- ---------------------------------------------------------------------------------------------
-- Gestor com concessão só no A
-- ---------------------------------------------------------------------------------------------
select pg_temp.como('e0046200-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.planos_preventivos where id='e0046200-0000-4000-8000-0000000006a0'$$), 1, 'planos_preventivos positivo: plano do A visível');
select is(pg_temp.ve($$select 1 from pcm.planos_preventivos where id='e0046200-0000-4000-8000-0000000006b0'$$), 0, 'planos_preventivos negativo: plano do B invisível');
select is(pg_temp.linhas($$update pcm.planos_preventivos set nome='[TESTE] alterado' where id='e0046200-0000-4000-8000-0000000006b0'$$), 0, 'planos_preventivos negativo: UPDATE no plano do B não alcança linha');
select throws_matching($$insert into pcm.planos_preventivos(cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values ('e0046200-0000-4000-8000-00000000000b','e0046200-0000-4000-8000-0000000005b0','e0046200-0000-4000-8000-0000000000f1','e0046200-0000-4000-8000-0000000000f2','[TESTE] novo B',current_date,'meses',1,'e0046200-0000-4000-8000-000000000002')$$, 'row-level security|Sistema não pertence', 'planos_preventivos negativo: não cria plano no B (RLS ou, desde a F3, o trigger de alvo que já não vê o sistema do B)');
select throws_ok($$insert into pcm.planos_preventivos(cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values ('e0046200-0000-4000-8000-00000000000a','e0046200-0000-4000-8000-0000000005b0','e0046200-0000-4000-8000-0000000000f1','e0046200-0000-4000-8000-0000000000f2','[TESTE] A com sistema B',current_date,'meses',1,'e0046200-0000-4000-8000-000000000002')$$, 'P0001', null, 'planos_preventivos negativo: cliente_id=A com sistema do B é recusado (trigger de alvo)');
select lives_ok($$insert into pcm.planos_preventivos(cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by) values ('e0046200-0000-4000-8000-00000000000a','e0046200-0000-4000-8000-0000000005a0','e0046200-0000-4000-8000-0000000000f1','e0046200-0000-4000-8000-0000000000f2','[TESTE] novo A',current_date,'meses',1,'e0046200-0000-4000-8000-000000000002')$$, 'planos_preventivos positivo: cria plano no A');
select throws_matching($$update pcm.planos_preventivos set cliente_id='e0046200-0000-4000-8000-00000000000b', sistema_id='e0046200-0000-4000-8000-0000000005b0' where nome='[TESTE] novo A'$$, 'row-level security|Sistema não pertence', 'planos_preventivos negativo: não move plano do A para o B (RLS ou, desde a F3, o trigger de alvo que já não vê o sistema do B)');

select is(pg_temp.ve($$select 1 from pcm.ocorrencias_preventivas where id='e0046200-0000-4000-8000-0000000007a0'$$), 1, 'ocorrencias_preventivas positivo: ocorrência do A visível');
select is(pg_temp.ve($$select 1 from pcm.ocorrencias_preventivas where id='e0046200-0000-4000-8000-0000000007b0'$$), 0, 'ocorrencias_preventivas negativo: ocorrência do B invisível');
select is(pg_temp.ve($$select 1 from pcm.avaliacoes_preventivas where id='e0046200-0000-4000-8000-0000000008a0'$$), 1, 'avaliacoes_preventivas positivo: avaliação do A visível');
select is(pg_temp.ve($$select 1 from pcm.avaliacoes_preventivas where id='e0046200-0000-4000-8000-0000000008b0'$$), 0, 'avaliacoes_preventivas negativo: avaliação do B invisível');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009a0'$$), 1, 'achados_preventivos positivo: achado do A visível');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009b0'$$), 0, 'achados_preventivos negativo: achado do B invisível');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009a1'$$), 0, 'achados_preventivos negativo: achado do A com backlog_os_id do B fica invisível (OS fora do escopo)');
select is(pg_temp.ve($$select 1 from pcm.agenda_tecnico where funcionario_id='e0046200-0000-4000-8000-0000000000f3' and cliente_id='e0046200-0000-4000-8000-00000000000a'$$), 1, 'agenda_tecnico positivo: agenda do A visível');
select is(pg_temp.ve($$select 1 from pcm.agenda_tecnico where funcionario_id='e0046200-0000-4000-8000-0000000000f3' and cliente_id='e0046200-0000-4000-8000-00000000000b'$$), 0, 'agenda_tecnico negativo: agenda do B invisível');

-- RPC sso_estados_legadas_inertes
select lives_ok($$select * from pcm.sso_estados_legadas_inertes('e0046200-0000-4000-8000-00000000000a', array['e0046200-0000-4000-8000-0000000007a0']::uuid[])$$, 'RPC positivo: consulta a legada do A');
select is((select estado from pcm.sso_estados_legadas_inertes('e0046200-0000-4000-8000-00000000000a', array['e0046200-0000-4000-8000-0000000007a0']::uuid[])), 'normal', 'RPC positivo: estado da legada do A');
select throws_ok($$select * from pcm.sso_estados_legadas_inertes('e0046200-0000-4000-8000-00000000000b', array['e0046200-0000-4000-8000-0000000007b0']::uuid[])$$, '42501', 'sem_acesso', 'RPC negativo: Cliente B fora do escopo recusado pela guarda');
select throws_ok($$select config.sso_exigir_cliente_no_escopo(null)$$, '42501', 'sem_acesso', 'guarda estrita: Cliente nulo em RPC é recusado');
select lives_ok($$select * from pcm.sso_listar_excecoes_materiais_os('e0046200-0000-4000-8000-00000000000a','e0046200-0000-4000-8000-000000000aa0',null,null,10)$$, 'exceções de material positivo: OS do A com material.gerir no A');
select throws_ok($$select * from pcm.sso_listar_excecoes_materiais_os('e0046200-0000-4000-8000-00000000000b','e0046200-0000-4000-8000-000000000ab0',null,null,10)$$, '42501', 'sem_acesso', 'exceções de material negativo: Cliente B barrado pela guarda de escopo, antes da checagem de ação');
select pg_temp.sair();

-- Superadmin (escopo global) vê o B
select pg_temp.como('e0046200-0000-4000-8000-000000000001','superadmin');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where chave_origem in ('s46f2-a','s46f2-b')$$), 2, 'superadmin: vê os achados do A e do B');
select lives_ok($$select * from pcm.sso_estados_legadas_inertes('e0046200-0000-4000-8000-00000000000b', array['e0046200-0000-4000-8000-0000000007b0']::uuid[])$$, 'superadmin: RPC consulta o B');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009a1'$$), 1, 'superadmin (contraprova): vê o achado do A com OS do B');
select pg_temp.sair();

-- Concessão nova no B vale no mesmo JWT; revogada, some
insert into config.sso_concessoes(id,usuario_id,acao,cliente_id) values
 ('e0046200-0000-4000-8000-0000000000c2','e0046200-0000-4000-8000-000000000002','cliente.acessar','e0046200-0000-4000-8000-00000000000b');
select pg_temp.como('e0046200-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009b0'$$), 1, 'cliente.acessar no B: achado do B passa a aparecer');
select pg_temp.sair();
update config.sso_concessoes set ativa=false where id='e0046200-0000-4000-8000-0000000000c2';
select pg_temp.como('e0046200-0000-4000-8000-000000000002','supervisor');
select is(pg_temp.ve($$select 1 from pcm.achados_preventivos where id='e0046200-0000-4000-8000-0000000009b0'$$), 0, 'concessão revogada: achado do B some na hora');
select pg_temp.sair();

select * from finish();
rollback;
