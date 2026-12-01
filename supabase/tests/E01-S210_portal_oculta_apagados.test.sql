-- E01-S210_portal_oculta_apagados.test.sql — pgTAP
-- O síndico não vê registro apagado (deleted_at) do próprio Cliente, vê o não apagado e não vê
-- nada de outro Cliente. A equipe interna continua vendo os apagados (nada muda para ela).
-- Tabelas: ordens_servico, chamados, inspecoes, laudos_spda, pmoc_properties, pmoc_contracts e
-- a view comercial.portal_propostas (proposta e oportunidade).
begin;
select plan(31);

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('00000000-0000-0000-0000-000000210001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sindico-s210@test.local', crypt('x', gen_salt('bf')), now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000210002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'interno-s210@test.local', crypt('x', gen_salt('bf')), now(), '{}', '{}', now(), now())
on conflict (id) do nothing;
insert into config.usuarios (user_id, papel, nome, ativo) values
  ('00000000-0000-0000-0000-000000210001', 'cliente-sindico', 'Síndico S210', true),
  ('00000000-0000-0000-0000-000000210002', 'colaborador', 'Interno S210', true)
on conflict (user_id) do nothing;
insert into pcm.clientes (id, nome, created_by) values
  ('00000000-0000-0000-0000-0000002100a1', '[TESTE] Condomínio A S210', '00000000-0000-0000-0000-000000210002'),
  ('00000000-0000-0000-0000-0000002100b1', '[TESTE] Condomínio B S210', '00000000-0000-0000-0000-000000210002');
insert into config.usuario_cliente (user_id, cliente_id) values
  ('00000000-0000-0000-0000-000000210001', '00000000-0000-0000-0000-0000002100a1');

-- Fixture direta (gatilhos de ciclo/numeração não são o objeto deste teste).
set local session_replication_role = replica;

insert into pcm.ordens_servico (id, client_id, numero, titulo, categoria, status, created_by, deleted_at) values
  ('00000000-0000-0000-0000-0000002110a1', '00000000-0000-0000-0000-0000002100a1', 'OS-S210-A1', '[TESTE] A viva', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000210002', null),
  ('00000000-0000-0000-0000-0000002110a2', '00000000-0000-0000-0000-0000002100a1', 'OS-S210-A2', '[TESTE] A apagada', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000210002', now()),
  ('00000000-0000-0000-0000-0000002110b1', '00000000-0000-0000-0000-0000002100b1', 'OS-S210-B1', '[TESTE] B viva', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000210002', null);

insert into pcm.chamados (id, cliente_id, numero, titulo, origem, status, deleted_at) values
  ('00000000-0000-0000-0000-0000002120a1', '00000000-0000-0000-0000-0000002100a1', 'CH-S210-A1', '[TESTE] A vivo', 'manual', 'aberto', null),
  ('00000000-0000-0000-0000-0000002120a2', '00000000-0000-0000-0000-0000002100a1', 'CH-S210-A2', '[TESTE] A apagado', 'manual', 'aberto', now()),
  ('00000000-0000-0000-0000-0000002120b1', '00000000-0000-0000-0000-0000002100b1', 'CH-S210-B1', '[TESTE] B vivo', 'manual', 'aberto', null);

insert into pcm.inspecoes (id, client_id, titulo, created_by, e_assessment, deleted_at) values
  ('00000000-0000-0000-0000-0000002130a1', '00000000-0000-0000-0000-0000002100a1', '[TESTE] A viva', '00000000-0000-0000-0000-000000210002', true, null),
  ('00000000-0000-0000-0000-0000002130a2', '00000000-0000-0000-0000-0000002100a1', '[TESTE] A apagada', '00000000-0000-0000-0000-000000210002', true, now()),
  ('00000000-0000-0000-0000-0000002130b1', '00000000-0000-0000-0000-0000002100b1', '[TESTE] B viva', '00000000-0000-0000-0000-000000210002', true, null);

insert into pcm.laudos_spda (id, client_id, numero, created_by, deleted_at) values
  ('00000000-0000-0000-0000-0000002140a1', '00000000-0000-0000-0000-0000002100a1', 'SPDA-S210-A1', '00000000-0000-0000-0000-000000210002', null),
  ('00000000-0000-0000-0000-0000002140a2', '00000000-0000-0000-0000-0000002100a1', 'SPDA-S210-A2', '00000000-0000-0000-0000-000000210002', now()),
  ('00000000-0000-0000-0000-0000002140b1', '00000000-0000-0000-0000-0000002100b1', 'SPDA-S210-B1', '00000000-0000-0000-0000-000000210002', null);

insert into pcm.pmoc_properties (id, client_id, name, created_by, deleted_at) values
  ('00000000-0000-0000-0000-0000002150a1', '00000000-0000-0000-0000-0000002100a1', '[TESTE] A viva', '00000000-0000-0000-0000-000000210002', null),
  ('00000000-0000-0000-0000-0000002150a2', '00000000-0000-0000-0000-0000002100a1', '[TESTE] A apagada', '00000000-0000-0000-0000-000000210002', now()),
  ('00000000-0000-0000-0000-0000002150b1', '00000000-0000-0000-0000-0000002100b1', '[TESTE] B viva', '00000000-0000-0000-0000-000000210002', null);

insert into pcm.pmoc_contracts (id, property_id, start_date, end_date, created_by, deleted_at) values
  ('00000000-0000-0000-0000-0000002160a1', '00000000-0000-0000-0000-0000002150a1', current_date, current_date + 365, '00000000-0000-0000-0000-000000210002', null),
  ('00000000-0000-0000-0000-0000002160a2', '00000000-0000-0000-0000-0000002150a1', current_date, current_date + 365, '00000000-0000-0000-0000-000000210002', now()),
  ('00000000-0000-0000-0000-0000002160b1', '00000000-0000-0000-0000-0000002150b1', current_date, current_date + 365, '00000000-0000-0000-0000-000000210002', null);

insert into comercial.etapas_funil (id, nome, ordem, cor, tipo) values
  ('00000000-0000-0000-0000-0000002170e1', 'Etapa Aberta Teste S210', 9210, '#000000', 'aberta');
insert into comercial.oportunidades (id, cliente_id, etapa_id, titulo, deleted_at) values
  ('00000000-0000-0000-0000-0000002170c1', '00000000-0000-0000-0000-0000002100a1', '00000000-0000-0000-0000-0000002170e1', '[TESTE] A viva', null),
  ('00000000-0000-0000-0000-0000002170c2', '00000000-0000-0000-0000-0000002100a1', '00000000-0000-0000-0000-0000002170e1', '[TESTE] A apagada', now()),
  ('00000000-0000-0000-0000-0000002170c3', '00000000-0000-0000-0000-0000002100b1', '00000000-0000-0000-0000-0000002170e1', '[TESTE] B viva', null);
insert into comercial.propostas (id, oportunidade_id, tipo, status, custo_total_centavos, piso_centavos, preco_sugerido_centavos, preco_centavos, valido_ate, deleted_at) values
  ('00000000-0000-0000-0000-0000002170a1', '00000000-0000-0000-0000-0000002170c1', 'simples', 'enviada', 10000, 10638, 12766, 12766, current_date + 30, null),
  ('00000000-0000-0000-0000-0000002170a2', '00000000-0000-0000-0000-0000002170c1', 'simples', 'enviada', 10000, 10638, 12766, 12766, current_date + 30, now()),
  ('00000000-0000-0000-0000-0000002170a3', '00000000-0000-0000-0000-0000002170c2', 'simples', 'enviada', 10000, 10638, 12766, 12766, current_date + 30, null),
  ('00000000-0000-0000-0000-0000002170b1', '00000000-0000-0000-0000-0000002170c3', 'simples', 'enviada', 10000, 10638, 12766, 12766, current_date + 30, null);

set local session_replication_role = origin;

-- ───────────── síndico do Cliente A (claims como o custom_access_token_hook emite) ─────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000210001","role":"authenticated","user_role":"cliente-sindico","cliente_id":"00000000-0000-0000-0000-0000002100a1","user_modulos":{"area-cliente":"leitura"}}';

select ok(exists(select 1 from pcm.ordens_servico where id = '00000000-0000-0000-0000-0000002110a1'), 'OS: síndico vê a não apagada do próprio Cliente');
select ok(not exists(select 1 from pcm.ordens_servico where id = '00000000-0000-0000-0000-0000002110a2'), 'OS: síndico não vê a apagada do próprio Cliente');
select ok(not exists(select 1 from pcm.ordens_servico where id = '00000000-0000-0000-0000-0000002110b1'), 'OS: síndico não vê de outro Cliente');

select ok(exists(select 1 from pcm.chamados where id = '00000000-0000-0000-0000-0000002120a1'), 'Chamado: síndico vê o não apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.chamados where id = '00000000-0000-0000-0000-0000002120a2'), 'Chamado: síndico não vê o apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.chamados where id = '00000000-0000-0000-0000-0000002120b1'), 'Chamado: síndico não vê de outro Cliente');

select ok(exists(select 1 from pcm.inspecoes where id = '00000000-0000-0000-0000-0000002130a1'), 'Assessment: síndico vê o não apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.inspecoes where id = '00000000-0000-0000-0000-0000002130a2'), 'Assessment: síndico não vê o apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.inspecoes where id = '00000000-0000-0000-0000-0000002130b1'), 'Assessment: síndico não vê de outro Cliente');

select ok(exists(select 1 from pcm.laudos_spda where id = '00000000-0000-0000-0000-0000002140a1'), 'Laudo SPDA: síndico vê o não apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.laudos_spda where id = '00000000-0000-0000-0000-0000002140a2'), 'Laudo SPDA: síndico não vê o apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.laudos_spda where id = '00000000-0000-0000-0000-0000002140b1'), 'Laudo SPDA: síndico não vê de outro Cliente');

select ok(exists(select 1 from pcm.pmoc_properties where id = '00000000-0000-0000-0000-0000002150a1'), 'Imóvel PMOC: síndico vê o não apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.pmoc_properties where id = '00000000-0000-0000-0000-0000002150a2'), 'Imóvel PMOC: síndico não vê o apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.pmoc_properties where id = '00000000-0000-0000-0000-0000002150b1'), 'Imóvel PMOC: síndico não vê de outro Cliente');

select ok(exists(select 1 from pcm.pmoc_contracts where id = '00000000-0000-0000-0000-0000002160a1'), 'Contrato PMOC: síndico vê o não apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.pmoc_contracts where id = '00000000-0000-0000-0000-0000002160a2'), 'Contrato PMOC: síndico não vê o apagado do próprio Cliente');
select ok(not exists(select 1 from pcm.pmoc_contracts where id = '00000000-0000-0000-0000-0000002160b1'), 'Contrato PMOC: síndico não vê de outro Cliente');

select ok(exists(select 1 from comercial.portal_propostas where id = '00000000-0000-0000-0000-0000002170a1'), 'Proposta: síndico vê a não apagada do próprio Cliente');
select ok(not exists(select 1 from comercial.portal_propostas where id = '00000000-0000-0000-0000-0000002170a2'), 'Proposta: síndico não vê a proposta apagada');
select ok(not exists(select 1 from comercial.portal_propostas where id = '00000000-0000-0000-0000-0000002170a3'), 'Proposta: síndico não vê proposta de oportunidade apagada');
select ok(not exists(select 1 from comercial.portal_propostas where id = '00000000-0000-0000-0000-0000002170b1'), 'Proposta: síndico não vê de outro Cliente');

-- ─────────── equipe interna (sem claim cliente_id): nada muda, apagado segue visível ───────────
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000210002","role":"authenticated","user_role":"colaborador","user_modulos":{"pcm":"leitura"}}';

select ok(exists(select 1 from pcm.ordens_servico where id = '00000000-0000-0000-0000-0000002110a2'), 'OS: equipe interna segue vendo a apagada');
select ok(exists(select 1 from pcm.chamados where id = '00000000-0000-0000-0000-0000002120a2'), 'Chamado: equipe interna segue vendo o apagado');
select ok(exists(select 1 from pcm.inspecoes where id = '00000000-0000-0000-0000-0000002130a2'), 'Assessment: equipe interna segue vendo o apagado');
select ok(exists(select 1 from pcm.laudos_spda where id = '00000000-0000-0000-0000-0000002140a2'), 'Laudo SPDA: equipe interna segue vendo o apagado');
select ok(exists(select 1 from pcm.pmoc_properties where id = '00000000-0000-0000-0000-0000002150a2'), 'Imóvel PMOC: equipe interna segue vendo o apagado');
select ok(exists(select 1 from pcm.pmoc_contracts where id = '00000000-0000-0000-0000-0000002160a2'), 'Contrato PMOC: equipe interna segue vendo o apagado');
select ok(exists(select 1 from pcm.ordens_servico where id = '00000000-0000-0000-0000-0000002110b1'), 'OS: equipe interna segue vendo todos os Clientes');

-- ─────────── anon: nada ───────────
reset role;
set local role anon;
set local request.jwt.claims = '{}';
select throws_ok($$ select 1 from pcm.ordens_servico $$, '42501', null, 'anon: sem acesso a ordens_servico');
reset role;

-- A policy nova é restritiva (só estreita, não concede).
select is((select permissive from pg_policies where schemaname = 'pcm' and tablename = 'ordens_servico' and policyname = 'portal_oculta_apagado'), 'RESTRICTIVE', 'portal_oculta_apagado é RESTRICTIVE');

select * from finish();
rollback;
