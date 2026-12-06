-- E00-S47_gate_sessao_viva_claims.test.sql — pgTAP (migration 1947, ADR-1720).
-- Prova, com JWTs montados pelo PRÓPRIO custom_access_token_hook (como o GoTrue emite):
--  * logout/sessão vencida/sessão alheia/sem session_id/identificador malformado → 401
--    sessao_revogada no próximo request;
--  * papel, módulos (individuais e de grupo) e Cliente do síndico trocados → o gate NÃO devolve
--    erro (front antigo segue funcionando) e reescreve request.jwt.claims com o que o hook
--    emitiria agora; a RLS passa a decidir pelos claims vigentes no mesmo request;
--  * contraprovas: sessão viva sem mudança não é reescrita; anon e service_role passam.
begin;
select plan(34);

insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0047100-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s47-superadmin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0047100-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s47-colaborador@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0047100-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s47-sindico@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0047100-0000-4000-8000-000000000004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s47-membro@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0047100-0000-4000-8000-000000000005','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s47-chefe@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());

insert into config.grupos(id,nome) values ('e0047100-0000-4000-8000-0000000000c1','Grupo S47');
insert into config.grupo_modulos(grupo_id,modulo,nivel) values ('e0047100-0000-4000-8000-0000000000c1','pcm','leitura');
insert into config.usuarios(user_id,papel,nome,ativo,grupo_id) values
 ('e0047100-0000-4000-8000-000000000001','superadmin','Superadmin S47',true,null),
 ('e0047100-0000-4000-8000-000000000002','colaborador','Colaborador S47',true,null),
 ('e0047100-0000-4000-8000-000000000003','cliente-sindico','Síndico S47',true,null),
 ('e0047100-0000-4000-8000-000000000004','colaborador','Membro S47',true,'e0047100-0000-4000-8000-0000000000c1'),
 ('e0047100-0000-4000-8000-000000000005','superadmin','Chefe S47',true,null);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0047100-0000-4000-8000-000000000002','pcm','leitura');
insert into pcm.clientes(id,nome,ativo,created_by) values
 ('e0047100-0000-4000-8000-0000000000d1','Cliente S47 A',true,'e0047100-0000-4000-8000-000000000001'),
 ('e0047100-0000-4000-8000-0000000000d2','Cliente S47 B',true,'e0047100-0000-4000-8000-000000000001');
insert into config.usuario_cliente(user_id,cliente_id) values ('e0047100-0000-4000-8000-000000000003','e0047100-0000-4000-8000-0000000000d1');

insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values
 ('e0047100-0000-4000-8000-0000000000a1','e0047100-0000-4000-8000-000000000002',now(),now(),null),
 ('e0047100-0000-4000-8000-0000000000a2','e0047100-0000-4000-8000-000000000002',now(),now(),null),
 ('e0047100-0000-4000-8000-0000000000a3','e0047100-0000-4000-8000-000000000003',now(),now(),null),
 ('e0047100-0000-4000-8000-0000000000a4','e0047100-0000-4000-8000-000000000002',now(),now(),now() - interval '1 minute'),
 ('e0047100-0000-4000-8000-0000000000a5','e0047100-0000-4000-8000-000000000004',now(),now(),null),
 ('e0047100-0000-4000-8000-0000000000a6','e0047100-0000-4000-8000-000000000001',now(),now(),null),
 ('e0047100-0000-4000-8000-0000000000a7','e0047100-0000-4000-8000-000000000005',now(),now(),null);

-- JWT como o GoTrue emite: claims-base + o que o hook carimba NAQUELE momento.
create function pg_temp.emitir(p_sub text, p_sessao text) returns text language plpgsql as $$
declare
  v_antes text := current_setting('request.jwt.claims', true);
  v_claims text;
begin
  -- No GoTrue o hook roda sem request.jwt.claims (papel do serviço); limpa e restaura.
  perform set_config('request.jwt.claims', '', true);
  v_claims := (config.custom_access_token_hook(jsonb_build_object('user_id', p_sub, 'claims',
    jsonb_build_object('sub',p_sub,'role','authenticated','aud','authenticated','session_id',p_sessao,
      'iat',extract(epoch from now())::bigint - 60))) -> 'claims')::text;
  perform set_config('request.jwt.claims', coalesce(v_antes, ''), true);
  return v_claims;
end;
$$;
-- Roda o gate com os claims dados; devolve 'ok' ou o code do 401.
create function pg_temp.gate(p_claims text, p_papel text default 'authenticated') returns text
language plpgsql as $$
declare
  v_msg text;
begin
  perform set_config('request.jwt.claims', p_claims, true);
  execute format('set local role %I', p_papel);
  begin
    perform public.sso_verificar_sessao();
    reset role;
    return 'ok';
  exception when others then
    reset role;
    v_msg := sqlerrm;
    begin
      return coalesce((v_msg::jsonb) ->> 'code', v_msg);
    exception when others then
      return v_msg;  -- erro que não é o 401 do gate (ex.: cast, contrato do hook)
    end;
  end;
end;
$$;
-- Claims que a transação enxerga DEPOIS do gate (o que a RLS usa).
create function pg_temp.apos(p_claims text) returns jsonb language plpgsql as $$
begin
  if pg_temp.gate(p_claims) <> 'ok' then return null; end if;
  return current_setting('request.jwt.claims', true)::jsonb;
end;
$$;

create temp table jwt_s47(nome text primary key, claims text) on commit drop;
insert into jwt_s47 values
 ('colab_a1', pg_temp.emitir('e0047100-0000-4000-8000-000000000002','e0047100-0000-4000-8000-0000000000a1')),
 ('colab_a2', pg_temp.emitir('e0047100-0000-4000-8000-000000000002','e0047100-0000-4000-8000-0000000000a2')),
 ('colab_a4', pg_temp.emitir('e0047100-0000-4000-8000-000000000002','e0047100-0000-4000-8000-0000000000a4')),
 ('colab_alheia', pg_temp.emitir('e0047100-0000-4000-8000-000000000002','e0047100-0000-4000-8000-0000000000a3')),
 ('sindico', pg_temp.emitir('e0047100-0000-4000-8000-000000000003','e0047100-0000-4000-8000-0000000000a3')),
 ('membro', pg_temp.emitir('e0047100-0000-4000-8000-000000000004','e0047100-0000-4000-8000-0000000000a5')),
 ('superadmin', pg_temp.emitir('e0047100-0000-4000-8000-000000000001','e0047100-0000-4000-8000-0000000000a6')),
 ('chefe', pg_temp.emitir('e0047100-0000-4000-8000-000000000005','e0047100-0000-4000-8000-0000000000a7'));
create function pg_temp.j(p_nome text) returns text language sql as $$ select claims from jwt_s47 where nome = p_nome $$;

select is((pg_temp.j('colab_a1')::jsonb) -> 'user_modulos', '{"pcm":"leitura"}'::jsonb, 'pré-condição: o hook real emite os módulos do colaborador');

-- ── Contraprovas ────────────────────────────────────────────────────────────────────────────────
select is(pg_temp.gate(pg_temp.j('colab_a1')), 'ok', 'sessão viva, nada mudou: passa');
select is(pg_temp.apos(pg_temp.j('colab_a1')), pg_temp.j('colab_a1')::jsonb, 'nada mudou: claims não são reescritos');
select is(pg_temp.gate(pg_temp.j('sindico')), 'ok', 'síndico com sessão viva: passa');
select is(pg_temp.gate(pg_temp.j('superadmin')), 'ok', 'superadmin: passa');
select is(pg_temp.gate('{"role":"anon"}','anon'), 'ok', 'anon passa sem consulta');
select is(pg_temp.gate('{"role":"service_role"}','service_role'), 'ok', 'service_role nunca é derrubado');

-- ── Lacuna 2a: sessão ───────────────────────────────────────────────────────────────────────────
select is(pg_temp.gate(pg_temp.j('colab_a4')), 'sessao_revogada', 'sessão vencida (not_after no passado) é negada');
select is(pg_temp.gate(pg_temp.j('colab_alheia')), 'sessao_revogada', 'session_id de OUTRO usuário é negado');
select is(pg_temp.gate(((pg_temp.j('colab_a1')::jsonb) - 'session_id')::text), 'sessao_revogada', 'JWT autenticado sem session_id é negado (falha fechada)');
select is(pg_temp.gate(jsonb_set(pg_temp.j('colab_a1')::jsonb,'{session_id}','"nao-e-uuid"')::text), 'sessao_revogada', 'session_id malformado vira 401, não erro de cast');
select is(pg_temp.gate(jsonb_set(pg_temp.j('colab_a1')::jsonb,'{sub}','"x"')::text), 'sessao_revogada', 'sub malformado vira 401, não erro de cast');
delete from auth.sessions where id = 'e0047100-0000-4000-8000-0000000000a1';  -- "Sair" no dispositivo a1
select is(pg_temp.gate(pg_temp.j('colab_a1')), 'sessao_revogada', 'logout: o MESMO access token, ainda não expirado, é negado');
select is(pg_temp.gate(pg_temp.j('colab_a2')), 'ok', 'logout de um dispositivo (escopo local) não derruba o outro');

-- ── Lacuna 2b: claims vigentes, sem erro ────────────────────────────────────────────────────────
select set_config('request.jwt.claims', pg_temp.j('superadmin'), true);
set local role authenticated;
select lives_ok($$update config.usuarios set papel = 'supervisor' where user_id = 'e0047100-0000-4000-8000-000000000002'$$,'superadmin troca o papel do colaborador pela API');
reset role;
select is(pg_temp.gate(pg_temp.j('colab_a2')), 'ok', 'papel trocado: o token antigo NÃO recebe erro (front antigo segue funcionando)');
select is(pg_temp.apos(pg_temp.j('colab_a2')) ->> 'user_role', 'supervisor', 'papel trocado: o request enxerga o papel vigente');
select is(pg_temp.apos(pg_temp.j('colab_a2')) - array['user_role'], (pg_temp.j('colab_a2')::jsonb) - array['user_role'], 'só o claim que mudou é reescrito (sub, session_id, iat intactos)');

insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0047100-0000-4000-8000-000000000002','financeiro','escrita');
select is(pg_temp.apos(pg_temp.j('colab_a2')) -> 'user_modulos', '{"pcm":"leitura","financeiro":"escrita"}'::jsonb, 'módulo concedido vale no próximo request');
delete from config.usuario_modulos where user_id = 'e0047100-0000-4000-8000-000000000002' and modulo = 'pcm';
select is(pg_temp.apos(pg_temp.j('colab_a2')) -> 'user_modulos', '{"financeiro":"escrita"}'::jsonb, 'módulo retirado deixa de valer no próximo request');

insert into config.grupo_modulos(grupo_id,modulo,nivel) values ('e0047100-0000-4000-8000-0000000000c1','comercial','leitura');
select is(pg_temp.apos(pg_temp.j('membro')) -> 'user_modulos', '{"pcm":"leitura","comercial":"leitura"}'::jsonb, 'módulo novo no grupo vale para o membro');
update config.grupos set ativo = false where id = 'e0047100-0000-4000-8000-0000000000c1';
select is(pg_temp.apos(pg_temp.j('membro')) -> 'user_modulos', '{}'::jsonb, 'grupo desativado: o membro perde os módulos do grupo');

update config.usuario_cliente set cliente_id = 'e0047100-0000-4000-8000-0000000000d2' where user_id = 'e0047100-0000-4000-8000-000000000003';
select is(pg_temp.apos(pg_temp.j('sindico')) ->> 'cliente_id', 'e0047100-0000-4000-8000-0000000000d2', 'Cliente do síndico trocado vale no próximo request');

-- ── Efeito na RLS, no mesmo request ─────────────────────────────────────────────────────────────
select set_config('request.jwt.claims', pg_temp.j('chefe'), true);
set local role authenticated;
select ok((select count(*) from pcm.clientes where id::text like 'e0047100-%') = 2, 'antes: superadmin vê os Clientes pelo papel do JWT');
reset role;
update config.usuarios set papel = 'colaborador' where user_id = 'e0047100-0000-4000-8000-000000000005';
select is(pg_temp.gate(pg_temp.j('chefe')), 'ok', 'rebaixado: o gate não devolve erro...');
set local role authenticated;
select is((select count(*)::int from pcm.clientes where id::text like 'e0047100-%'), 0, '...e a RLS do MESMO token já decide pelo papel vigente (não vê mais)');
select is(public.sso_claims_vigentes() ->> 'user_role', 'colaborador', 'sso_claims_vigentes() devolve o papel vigente (uso das Edge Functions)');
reset role;

-- ── Rollback parcial: RPC das Edges falha fechada sem o gate da 1947 ─────────────────────────────
select set_config('sso.claims_vigentes', '', true);
select set_config('request.jwt.claims', pg_temp.j('superadmin'), true);
set local role authenticated;
select throws_ok($$select public.sso_claims_vigentes()$$, 'P0001', 'sso_claims_vigentes_sem_gate',
  'sem o gate novo neste request (ex.: corpo da 1924 de volta), sso_claims_vigentes recusa em vez de devolver claims antigos');
reset role;
select is(pg_temp.gate(pg_temp.j('superadmin')), 'ok', 'gate novo roda...');
set local role authenticated;
select is(public.sso_claims_vigentes() ->> 'user_role', 'superadmin', '...e então a RPC responde');
reset role;

-- ── Sem drift e contrato com o PostgREST ────────────────────────────────────────────────────────
select is(
  (select array_agg(k order by k) from jsonb_object_keys(pg_temp.emitir('e0047100-0000-4000-8000-000000000003','e0047100-0000-4000-8000-0000000000a3')::jsonb) k
    where k not in ('sub','role','aud','session_id','iat')),
  array['cliente_id','user_modulos','user_role'],
  'o hook carimba exatamente estes claims de autorização (se mudar, revisar ADR-1720 e as Edge Functions)');
select ok(
  exists (select 1 from pg_roles r
          where r.rolname = 'authenticator'
            and 'pgrst.db_pre_request=public.sso_verificar_sessao' = any(r.rolconfig)),
  'authenticator segue com pgrst.db_pre_request = public.sso_verificar_sessao');
select ok(
  (select p.prosecdef and has_table_privilege(p.proowner, 'auth.sessions', 'select')
          and has_function_privilege(p.proowner, 'config.custom_access_token_hook(jsonb)', 'execute')
     from pg_proc p where p.oid = 'public.sso_verificar_sessao()'::regprocedure),
  'gate é security definer e o DONO efetivo lê auth.sessions e executa o hook');

-- ── Contrato do hook: saída que muda a identidade interrompe (não segue com os claims antigos) ──
create or replace function config.custom_access_token_hook(event jsonb) returns jsonb language sql stable as $$
  select jsonb_set(event, '{claims,sub}', '"00000000-0000-4000-8000-000000000000"')
$$;
select is(pg_temp.gate(pg_temp.j('superadmin')), 'sso_gate_contrato_hook', 'hook que troca sub: o gate interrompe o request');

select * from finish();
rollback;
