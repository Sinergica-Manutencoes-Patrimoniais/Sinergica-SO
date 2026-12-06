-- E00-S27_encerra_sessao_gate_request.test.sql — pgTAP (migration 1924, ADR-1707).
-- Prova: desativar encerra TODAS as sessões (auth.sessions + refresh tokens) e o gate por
-- request (public.sso_verificar_sessao, pre-request do PostgREST) nega o MESMO JWT ainda válido;
-- usuário ativo, síndico ativo, anon e service_role passam (contraprova).
begin;
select plan(23);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0027100-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s27b-superadmin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0027100-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s27b-colaborador@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0027100-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s27b-sindico@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0027100-0000-4000-8000-000000000004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s27b-sem-perfil@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());

insert into config.usuarios(user_id,papel,nome,ativo) values
 ('e0027100-0000-4000-8000-000000000001','superadmin','Superadmin S27b',true),
 ('e0027100-0000-4000-8000-000000000002','colaborador','Colaborador S27b',true),
 ('e0027100-0000-4000-8000-000000000003','cliente-sindico','Síndico S27b',true);

-- Duas sessões do colaborador (dois dispositivos) e uma do síndico, com refresh token cada.
insert into auth.sessions(id,user_id,created_at,updated_at) values
 ('e0027100-0000-4000-8000-0000000000a4','e0027100-0000-4000-8000-000000000001',now(),now()),
 ('e0027100-0000-4000-8000-0000000000a5','e0027100-0000-4000-8000-000000000004',now(),now()),
 ('e0027100-0000-4000-8000-0000000000a1','e0027100-0000-4000-8000-000000000002',now(),now()),
 ('e0027100-0000-4000-8000-0000000000a2','e0027100-0000-4000-8000-000000000002',now(),now()),
 ('e0027100-0000-4000-8000-0000000000a3','e0027100-0000-4000-8000-000000000003',now(),now());
insert into auth.refresh_tokens(instance_id,token,user_id,revoked,created_at,updated_at,session_id) values
 ('00000000-0000-0000-0000-000000000000','s27b-rt-1','e0027100-0000-4000-8000-000000000002',false,now(),now(),'e0027100-0000-4000-8000-0000000000a1'),
 ('00000000-0000-0000-0000-000000000000','s27b-rt-2','e0027100-0000-4000-8000-000000000002',false,now(),now(),'e0027100-0000-4000-8000-0000000000a2'),
 ('00000000-0000-0000-0000-000000000000','s27b-rt-3','e0027100-0000-4000-8000-000000000003',false,now(),now(),'e0027100-0000-4000-8000-0000000000a3');

-- O JWT do colaborador é fixado ANTES da revogação (iat no passado) e nunca trocado.
create temp table jwt_s27b(nome text primary key, claims text) on commit drop;
grant select on jwt_s27b to authenticated, anon, service_role;
insert into jwt_s27b values
 ('colab_antigo', json_build_object('session_id','e0027100-0000-4000-8000-0000000000a1','sub','e0027100-0000-4000-8000-000000000002','role','authenticated','user_role','colaborador','iat',extract(epoch from now())::bigint - 60)::text),
 ('sindico',      json_build_object('session_id','e0027100-0000-4000-8000-0000000000a3','sub','e0027100-0000-4000-8000-000000000003','role','authenticated','user_role','cliente-sindico','user_modulos',json_build_object('area-cliente','leitura'),'iat',extract(epoch from now())::bigint - 60)::text),
 ('sem_perfil',   json_build_object('session_id','e0027100-0000-4000-8000-0000000000a5','sub','e0027100-0000-4000-8000-000000000004','role','authenticated','iat',extract(epoch from now())::bigint - 60)::text),
 ('superadmin',   json_build_object('session_id','e0027100-0000-4000-8000-0000000000a4','sub','e0027100-0000-4000-8000-000000000001','role','authenticated','user_role','superadmin','iat',extract(epoch from now())::bigint - 60)::text),
 ('papel_nulo',   json_build_object('session_id','e0027100-0000-4000-8000-0000000000a5','sub','e0027100-0000-4000-8000-000000000004','role','authenticated','user_role',null,'iat',extract(epoch from now())::bigint - 60)::text),
 ('perfil_apagado', json_build_object('sub','e0027100-0000-4000-8000-000000000005','role','authenticated','user_role','superadmin','iat',extract(epoch from now())::bigint - 60)::text),
 ('anon',         '{"role":"anon"}'),
 ('service',      '{"role":"service_role"}');

-- Pré-condição (contraprova): usuário ativo passa pelo gate com o mesmo JWT.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='colab_antigo'),true);
set local role authenticated;
select lives_ok($$select public.sso_verificar_sessao()$$,'ativo: JWT do colaborador passa pelo gate antes da revogação');
reset role;

-- Trava: superadmin não desativa por UPDATE cru via API (sem motivo nem auditoria).
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='superadmin'),true);
set local role authenticated;
select throws_ok($$update config.usuarios set ativo=false where user_id='e0027100-0000-4000-8000-000000000002'$$,'42501','use_sso_revogar_usuario','UPDATE cru de ativo pela API é recusado: só o comando com motivo');
select throws_ok($$update config.usuarios set sessoes_revogadas_em=now() where user_id='e0027100-0000-4000-8000-000000000002'$$,'42501','use_sso_revogar_usuario','UPDATE cru do carimbo de encerramento também é recusado');
-- Motivo obrigatório no comando.
select throws_ok($$select config.sso_revogar_usuario('e0027100-0000-4000-8000-0000000000b0','e0027100-0000-4000-8000-000000000002','   ')$$,'22023','pedido_invalido','revogar sem motivo é recusado');
reset role;
select is((select count(*)::int from auth.sessions where user_id='e0027100-0000-4000-8000-000000000002'),2,'nada mudou: as duas sessões seguem vivas após as tentativas recusadas');

-- Revogação pelo comando, chamada pela API como superadmin.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='superadmin'),true);
set local role authenticated;
select lives_ok($$select config.sso_revogar_usuario('e0027100-0000-4000-8000-0000000000b1','e0027100-0000-4000-8000-000000000002','Desligamento S27b')$$,'superadmin revoga pelo comando com motivo');
reset role;

select is((select count(*)::int from auth.sessions where user_id='e0027100-0000-4000-8000-000000000002'),0,'AC-2: as DUAS sessões (dois dispositivos) foram encerradas');
select is((select count(*)::int from auth.refresh_tokens where user_id='e0027100-0000-4000-8000-000000000002'),0,'refresh tokens caíram junto: nenhum dispositivo renova o token');
select is((select count(*)::int from auth.sessions where user_id='e0027100-0000-4000-8000-000000000003'),1,'contraprova: sessão do síndico (outro usuário) intacta');
select ok((select sessoes_revogadas_em is not null from config.usuarios where user_id='e0027100-0000-4000-8000-000000000002'),'carimbo de encerramento gravado');
select is((select (payload->>'sessoesEncerradas')::int from audit.events where action='usuario.sessoes_encerradas' and entity_id='e0027100-0000-4000-8000-000000000002'),2,'AC-3: audit.events registra o encerramento (2 sessões) com o ator');
select is((select payload->>'motivo' from audit.events where action='usuario.revogado' and entity_id='e0027100-0000-4000-8000-000000000002'),'Desligamento S27b','AC-3: motivo auditado no evento de revogação');

-- AC-1: o MESMO JWT, ainda não expirado, é negado no próximo request.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='colab_antigo'),true);
set local role authenticated;
select throws_like($$select public.sso_verificar_sessao()$$,'%sessao_revogada%','AC-1: desativado com JWT ainda válido é negado pelo gate (401 sessao_revogada)');
reset role;

-- Contraprovas do gate: síndico ativo, anon, service_role e usuário sem perfil não são afetados.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='sindico'),true);
set local role authenticated;
select lives_ok($$select public.sso_verificar_sessao()$$,'síndico ativo: nada muda');
reset role;
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='anon'),true);
set local role anon;
select lives_ok($$select public.sso_verificar_sessao()$$,'anon passa sem consulta');
reset role;
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='service'),true);
set local role service_role;
select lives_ok($$select public.sso_verificar_sessao()$$,'service_role (integrações) nunca é derrubado pelo gate');
reset role;
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='sem_perfil'),true);
set local role authenticated;
select lives_ok($$select public.sso_verificar_sessao()$$,'usuário sem linha em config.usuarios: nada a revogar');
reset role;

-- AC-6: reativar devolve acesso só com login novo; o JWT antigo continua morto.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='superadmin'),true);
set local role authenticated;
select lives_ok($$select config.sso_reativar_usuario('e0027100-0000-4000-8000-0000000000b2','e0027100-0000-4000-8000-000000000002','Retorno S27b')$$,'AC-6: reativação pelo comando, auditada');
reset role;
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='colab_antigo'),true);
set local role authenticated;
select throws_like($$select public.sso_verificar_sessao()$$,'%sessao_revogada%','JWT emitido antes do encerramento segue negado mesmo após reativar');
reset role;
-- E00-S47: login novo = sessão nova (a revogação apagou as antigas).
insert into auth.sessions(id,user_id,created_at,updated_at) values ('e0027100-0000-4000-8000-0000000000a6','e0027100-0000-4000-8000-000000000002',now(),now());
select set_config('request.jwt.claims',json_build_object('session_id','e0027100-0000-4000-8000-0000000000a6','sub','e0027100-0000-4000-8000-000000000002','role','authenticated','user_role','colaborador','iat',extract(epoch from clock_timestamp())::bigint + 5)::text,true);
set local role authenticated;
select lives_ok($$select public.sso_verificar_sessao()$$,'login novo depois de reativar passa');
reset role;

-- Revisão adversarial: JWT com papel carimbado e SEM linha em config.usuarios (perfil apagado
-- depois do login) falha fechado; o token do hook para quem nunca teve perfil (papel nulo) passa.
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='perfil_apagado'),true);
set local role authenticated;
select throws_like($$select public.sso_verificar_sessao()$$,'%sessao_revogada%','perfil apagado com user_role carimbado no JWT é negado (falha fechado)');
reset role;
select set_config('request.jwt.claims',(select claims from jwt_s27b where nome='papel_nulo'),true);
set local role authenticated;
select lives_ok($$select public.sso_verificar_sessao()$$,'sem perfil e user_role nulo (como o hook emite): nada a revogar, passa');
reset role;

-- Revisão adversarial: o gate só existe se o PostgREST o chama. Um reset futuro de
-- pgrst.db_pre_request desligaria tudo com a CI verde — este teste quebra nesse caso.
select ok(
  exists (select 1 from pg_roles r
          where r.rolname = 'authenticator'
            and 'pgrst.db_pre_request=public.sso_verificar_sessao' = any(r.rolconfig)),
  'authenticator tem pgrst.db_pre_request = public.sso_verificar_sessao (gate ligado)');

select * from finish();
rollback;
